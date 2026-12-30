//
//  RunFormatTests.swift
//  StridewellTests
//
//  The words and numbers a run is described with: against its plan, against a
//  goal, and on the lock screen.
//

import XCTest
@testable import Stridewell

@MainActor
final class RunFormatTests: XCTestCase {

    private let miles = RunFormat(unit: .imperial)
    private let km = RunFormat(unit: .metric)

    private func metrics(_ distance: Double, _ moving: Double) -> RunMetrics {
        RunMetrics(moving: moving, elapsed: moving, distance: distance, averagePace: moving / distance * 1000)
    }

    private func workout(distance: Double? = nil, duration: Double? = nil, pace: (Double, Double)? = nil) -> RunWorkout {
        RunWorkout(planDate: "2026-02-23", label: "Easy Run", type: "easy", distance: distance, duration: duration,
                   paceRange: pace.map { RunWorkout.PaceRange(min: $0.0, max: $0.1) })
    }

    // MARK: - Against the plan

    func testVerdictOnADistanceWorkout() {
        let plan = workout(distance: 10_000, pace: (330, 350))
        XCTAssertEqual(km.verdict(plan, metrics(10_050, 3400)).text, "Full distance, inside your pace range.")
        XCTAssertEqual(km.verdict(plan, metrics(10_050, 3000)).text, "Full distance, faster than your pace range.")
        XCTAssertEqual(km.verdict(plan, metrics(10_050, 3800)).text, "Full distance, slower than your pace range.")

        let nearly = km.verdict(plan, metrics(9_850, 3350))
        XCTAssertTrue(nearly.isDone, "GPS alone can be this far out")
        let short = km.verdict(plan, metrics(8_000, 2720))
        XCTAssertFalse(short.isDone)
        XCTAssertEqual(short.text, "2.00 km short of the plan.")
    }

    func testVerdictOnATimedWorkoutAndOneWithoutTargets() {
        let timed = workout(duration: 1800, pace: (340, 340))
        XCTAssertEqual(km.verdict(timed, metrics(5294, 1800)).text, "Full time, at the planned pace.")
        XCTAssertEqual(km.verdict(timed, metrics(4000, 1500)).text, "5:00 short of the plan.")
        XCTAssertEqual(km.verdict(workout(), metrics(4000, 1500)).text, "Workout done.")
    }

    func testAPaceOnTheEdgeOfTheRangeIsInside() {
        let plan = workout(distance: 1000, pace: (329.4, 347.6))
        XCTAssertEqual(km.verdict(plan, metrics(1000, 329)).text, "Full distance, inside your pace range.")
        XCTAssertEqual(km.verdict(plan, metrics(1000, 348)).text, "Full distance, inside your pace range.")
    }

    // MARK: - Against a goal

    func testVerdictOnAGoal() {
        let far = RunGoal(kind: .distance, value: 5 * 1609.344)
        XCTAssertEqual(miles.verdict(far, metrics(8100, 2700)).text, "You reached 5 mi.")
        XCTAssertEqual(miles.verdict(far, metrics(4 * 1609.344, 2100)).text, "1.00 mi short of 5 mi.")

        let long = RunGoal(kind: .time, value: 1800)
        XCTAssertTrue(miles.verdict(long, metrics(5000, 1800)).isDone)
        XCTAssertEqual(miles.verdict(long, metrics(5000, 1710)).text, "1:30 short of 30 min.")
    }

    func testTimesInWords() {
        let words = [45, 60, 75].map { km.workoutTitle(workout(duration: $0 * 60)) }
        XCTAssertEqual(words, ["Easy Run, 45 min", "Easy Run, 1 hr", "Easy Run, 1 hr 15 min"])
        XCTAssertEqual(km.targetReached(RunGoal(kind: .time, value: 1800)), "30 min done")
    }

    func testRemainingTurnsIntoExtraPastTheTarget() {
        let goal = RunGoal(kind: .distance, value: 5000)
        let before = RunProgress(target: goal, metrics: metrics(4000, 1200))
        XCTAssertEqual(km.remaining(before)?.label, "Remaining")
        XCTAssertEqual(km.remaining(before)?.value, "1.00")
        XCTAssertEqual(km.estimatedFinish(before)?.value, "25:00")

        // 1.23 done and 3.77 left, never 3.76.
        XCTAssertEqual(km.remaining(RunProgress(target: goal, metrics: metrics(1234, 400)))?.value, "3.77")

        let after = RunProgress(target: goal, metrics: metrics(5250, 1575))
        XCTAssertEqual(km.remaining(after)?.label, "Extra")
        XCTAssertEqual(km.remaining(after)?.value, "0.25")
        XCTAssertNil(km.estimatedFinish(after))
    }

    // MARK: - Lock screen

    func testLockScreenContent() {
        let session = RunSession(
            id: UUID(), userId: "u1", startedAt: Date(), timezone: "UTC", sport: .run, workout: nil,
            goal: RunGoal(kind: .distance, value: 5000), lapLength: 1000
        )
        let now = Date(timeIntervalSince1970: 1_798_200_000)
        let running = RunLiveActivity.content(session, metrics: metrics(4000, 1200), isPaused: false, now: now)
        XCTAssertEqual(running.state.timerStart, now.addingTimeInterval(-1200))
        XCTAssertEqual(running.state.distance, "4.00")
        XCTAssertEqual(running.state.pace, "5:00")
        XCTAssertEqual(running.state.progress ?? 0, 0.8, accuracy: 0.001)
        XCTAssertEqual(running.state.remaining, "1.00 km left")
        XCTAssertGreaterThan(running.staleDate ?? now, now)

        let past = RunLiveActivity.content(session, metrics: metrics(5500, 1650), isPaused: true, now: now)
        XCTAssertEqual(past.state.time, "27:30")
        XCTAssertEqual(past.state.remaining, "0.50 km extra")
    }

    // MARK: - Weight

    func testWeightInBothUnits() {
        XCTAssertEqual(FormatUtils.weight(70), "70 kg")
        XCTAssertEqual(FormatUtils.weight(70, unit: .imperial), "154 lb")
    }

    // MARK: - On the run's page

    func testElevationFollowsTheUnit() {
        XCTAssertEqual(FormatUtils.elevation(42, unit: .metric), "42 m")
        XCTAssertEqual(FormatUtils.elevation(42, unit: .imperial), "138 ft")
        XCTAssertEqual(FormatUtils.elevation(-4, unit: .imperial), "-13 ft")
        XCTAssertEqual(StreamChartType.elevation.yAxisLabel(.metric), "m")
        XCTAssertEqual(StreamChartType.elevation.yAxisLabel(.imperial), "ft")
        XCTAssertEqual(StreamChartType.heartRate.yAxisLabel(.imperial), "bpm")
    }

    func testDifferenceFromThePlanFollowsTheUnit() {
        XCTAssertEqual(FormatUtils.distanceDelta(152, unit: .metric), "+152 m")
        XCTAssertEqual(FormatUtils.distanceDelta(152, unit: .imperial), "+0.09 mi")
        XCTAssertEqual(FormatUtils.distanceDelta(-1609.344, unit: .imperial), "-1.00 mi")
        XCTAssertEqual(FormatUtils.distanceDelta(-3, unit: .imperial), "0 mi", "never -0.00")
        XCTAssertEqual(FormatUtils.paceDelta(-8.4, unit: .metric), "-8 s/km")
        XCTAssertEqual(FormatUtils.paceDelta(-8, unit: .imperial), "-13 s/mi")
        XCTAssertEqual(FormatUtils.paceDelta(0.2, unit: .imperial), "0 s/mi")
    }
}
