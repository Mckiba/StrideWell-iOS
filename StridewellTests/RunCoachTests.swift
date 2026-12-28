//
//  RunCoachTests.swift
//  StridewellTests
//
//  What the app does during a run: pausing by itself, comparing the pace with
//  the plan, and what it says out loud.
//

import CoreLocation
import XCTest
@testable import Stridewell

@MainActor
final class RunCoachTests: XCTestCase {

    private func fix(_ t: Double, north: Double, speed: Double, accuracy: Double = 5) -> LocationFix {
        LocationFix(t: t, latitude: north / 111_195.08, longitude: 0, accuracy: accuracy,
                    altitude: 10, altitudeAccuracy: 3, speed: speed)
    }

    /// Feeds one fix a second, moving at each fix's own speed.
    private func feed(_ autoPause: inout AutoPause, speeds: [Double], from t: Double = 0,
                      north: Double = 0) -> [AutoPause.Change] {
        var north = north
        return speeds.enumerated().compactMap { index, speed in
            north += max(speed, 0)
            return autoPause.add(fix(t + Double(index), north: north, speed: speed))
        }
    }

    // MARK: - Auto-pause

    func testStoppingPausesFromTheMomentOfTheStop() {
        var autoPause = AutoPause()
        let changes = feed(&autoPause, speeds: [3, 3, 3, 0.2, 0.1, 0, 0, 0, 0])
        XCTAssertEqual(changes, [.stopped(at: 3)])
    }

    func testStandingBeforeSettingOffDoesNotPause() {
        var autoPause = AutoPause()
        XCTAssertEqual(feed(&autoPause, speeds: Array(repeating: 0, count: 30)), [])
    }

    func testAShortSlowdownDoesNotPause() {
        var autoPause = AutoPause()
        XCTAssertEqual(feed(&autoPause, speeds: [3, 3, 0.3, 0.2, 0.3, 3, 3, 0.4, 2, 3]), [])
    }

    func testWalkingDoesNotPause() {
        var autoPause = AutoPause()
        XCTAssertEqual(feed(&autoPause, speeds: Array(repeating: 1.1, count: 60) + Array(repeating: 0.6, count: 60)), [])
    }

    func testSettingOffCarriesOnFromTheFirstStep() {
        var autoPause = AutoPause()
        _ = feed(&autoPause, speeds: [3, 3, 0, 0, 0, 0])
        let changes = feed(&autoPause, speeds: [0, 0.1, 2.5, 3, 3], from: 6, north: 6)
        guard case .moving(let fixes) = changes.first else { return XCTFail("Still paused") }
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(fixes.map(\.t), [8, 9])
    }

    func testOneFastReadingWhileStandingDoesNotCarryOn() {
        var autoPause = AutoPause()
        _ = feed(&autoPause, speeds: [3, 3, 0, 0, 0, 0])
        for t in 6..<40 {
            XCTAssertNil(autoPause.add(fix(Double(t), north: 6 + Double(t % 3), speed: t % 5 == 0 ? 1.5 : 0.2)))
        }
    }

    func testCreepingAwayCarriesOnWithoutAnySpeed() {
        var autoPause = AutoPause()
        _ = feed(&autoPause, speeds: [3, 3, 0, 0, 0, 0])
        var carriedOnAt: Double?
        for second in 1...60 where carriedOnAt == nil {
            if autoPause.add(fix(5 + Double(second), north: 6 + Double(second) * 0.6, speed: -1)) != nil {
                carriedOnAt = Double(second)
            }
        }
        XCTAssertEqual(carriedOnAt!, 25, accuracy: 2)
    }

    func testNoSignalOrUnknownSpeedDoesNotPause() {
        var autoPause = AutoPause()
        XCTAssertEqual(feed(&autoPause, speeds: [3, 3, 3, -1, -1, -1, -1, -1, -1]), [])
        // One slow fix on each side of a tunnel.
        XCTAssertNil(autoPause.add(fix(20, north: 40, speed: 0.1)))
        XCTAssertNil(autoPause.add(fix(80, north: 40, speed: 0.1)))
        // Fixes too rough to trust.
        for t in 81..<100 { XCTAssertNil(autoPause.add(fix(Double(t), north: 40, speed: 0, accuracy: 60))) }
    }

    func testAPauseNoticedLateStopsTheClockAtTheStop() {
        var tracker = RunTracker(lapLength: 1000)
        for t in 0...100 { tracker.apply(.fix(fix(Double(t), north: Double(t) * 3, speed: 3))) }
        for t in 101...104 { tracker.apply(.fix(fix(Double(t), north: 300, speed: 0))) }
        tracker.apply(.tick(t: 104))
        tracker.apply(.pause(t: 101))
        XCTAssertEqual(tracker.metrics(at: 130).moving, 101, accuracy: 0.01)
        tracker.apply(.tick(t: 160))
        tracker.apply(.resume(t: 158, sensorsRestarted: false))
        for t in 158...258 { tracker.apply(.fix(fix(Double(t), north: 300 + Double(t - 158) * 3, speed: 3))) }
        let metrics = tracker.metrics(at: 258)
        XCTAssertEqual(tracker.pauses, [101...158])
        XCTAssertEqual(metrics.moving, 201, accuracy: 0.01)
        XCTAssertEqual(metrics.distance, 600, accuracy: 4)
    }

    // MARK: - Pace against the plan

    private func workout(_ type: String, _ min: Double? = 330, _ max: Double? = 350, isGoalPace: Bool? = nil) -> RunWorkout {
        RunWorkout(planDate: "2026-12-26", label: "Workout", type: type, distance: 10_000, duration: nil,
                   paceRange: min.map { .init(min: $0, max: max ?? $0) }, isGoalPace: isGoalPace)
    }

    private func session(_ workout: RunWorkout? = nil, goal: RunGoal? = nil, sport: RecordedSport = .run,
                         lap: Double = 1609.344) -> RunSession {
        RunSession(id: UUID(), userId: "user_1", startedAt: Date(timeIntervalSince1970: 0), timezone: "UTC",
                   sport: sport, workout: workout, goal: goal, lapLength: lap)
    }

    func testOnlyRunsWithOnePaceAreCoached() {
        for type in ["easy", "recovery", "long_run", "tempo"] {
            XCTAssertEqual(workout(type).paceTarget, PaceTarget(fastest: 330, slowest: 350, isRace: false), type)
        }
        for type in ["intervals", "hills", "race"] { XCTAssertNil(workout(type).paceTarget, type) }
        XCTAssertNil(workout("easy", nil).paceTarget)
        XCTAssertEqual(workout("race", 320, 320, isGoalPace: true).paceTarget?.isRace, true)
        XCTAssertNil(session(workout("easy"), sport: .walk).paceTarget)
        XCTAssertNil(session(goal: RunGoal(kind: .distance, value: 5000)).paceTarget)
    }

    func testNothingIsSaidInTheFirstMinutes() {
        var coach = PaceCoach(target: workout("easy").paceTarget!)
        coach.update(pace: 250, moving: 179)
        XCTAssertNil(coach.advice)
        coach.update(pace: 250, moving: 180)
        XCTAssertEqual(coach.advice, .easeOff)
        coach.update(pace: nil, moving: 200)
        XCTAssertNil(coach.advice)
    }

    func testAdviceDoesNotFlickerAtTheEdge() {
        var coach = PaceCoach(target: workout("easy").paceTarget!)
        var advice: [PaceCoach.Advice?] = []
        for pace in [335.0, 325, 321, 319, 322, 328, 329, 331, 326] {
            coach.update(pace: pace, moving: 600)
            advice.append(coach.advice)
        }
        XCTAssertEqual(advice, [.onPace, .onPace, .onPace, .easeOff, .easeOff, .easeOff, .easeOff, .onPace, .onPace])
    }

    func testSlowIsFineExceptOnRaceDay() {
        var easy = PaceCoach(target: workout("easy").paceTarget!)
        easy.update(pace: 420, moving: 600)
        XCTAssertEqual(easy.advice, .slower)
        var race = PaceCoach(target: workout("race", 330, 330, isGoalPace: true).paceTarget!)
        race.update(pace: 345, moving: 600)
        XCTAssertEqual(race.advice, .pickItUp)
        race.update(pace: 332, moving: 610)
        XCTAssertEqual(race.advice, .pickItUp)
        race.update(pace: 330, moving: 620)
        XCTAssertEqual(race.advice, .onPace)
    }

    func testARacePaceComesFromTheGoalTime() throws {
        func goal(_ time: String, date: String = "2026-12-26") throws -> GoalSummary {
            try JSONDecoder().decode(GoalSummary.self, from: Data("""
            { "goal_type": "race", "goal_race_date": "\(date)", "goal_race_distance_m": 42195,
              "plan_start_date": "2026-09-01", "horizon_days": 116, "weeks_elapsed": 16, "weeks_remaining": 0,
              "runs_completed": 40, "runs_planned_to_date": 48, "distance_completed_m": 500000, "goal_time_s": \(time) }
            """.utf8))
        }
        let today = DateUtils.parse("2026-12-26")!
        func day(_ type: WorkoutType) -> PlanDay {
            PlanDay(date: "2026-12-26", workout: Workout(type: type, label: "Marathon", target_distance_m: 42195,
                                                         target_pace_s_per_km: 290), notes: nil, status: .planned)
        }
        let race = RunWorkout(startable: day(.race), goal: try goal("14400"), now: today)
        XCTAssertEqual(race!.paceTarget!.fastest, 341.3, accuracy: 0.1)
        XCTAssertEqual(race?.paceTarget?.isRace, true)

        for other in [try goal("null"), try goal("14400", date: "2026-12-27")] {
            let race = RunWorkout(startable: day(.race), goal: other, now: today)
            XCTAssertEqual(race?.paceRange, .init(min: 290, max: 290), "The plan's pace is still shown")
            XCTAssertNil(race?.paceTarget, "But never coached")
        }
        XCTAssertEqual(RunWorkout(startable: day(.easy), goal: try goal("14400"), now: today)?.paceTarget?.fastest, 290)
    }

    func testAWorkoutSavedByAnEarlierVersionStillOpens() throws {
        let old = #"{"planDate":"2026-12-26","label":"Easy Run","type":"easy","distance":8000,"paceRange":{"min":330,"max":350}}"#
        XCTAssertNil(try JSONDecoder().decode(RunWorkout.self, from: Data(old.utf8)).isGoalPace)
    }

    // MARK: - Spoken cues

    private func said(_ cues: inout RunCues, _ session: RunSession, laps: [Double], moving: Double, distance: Double,
                      advice: PaceCoach.Advice? = nil) -> String? {
        let metrics = RunMetrics(moving: moving, elapsed: moving, distance: distance,
                                 averagePace: moving / (distance / 1000))
        let laps = laps.map { RunLap(distance: session.lapLength, elapsed: $0, moving: $0) }
        return cues.next(session: session, laps: laps, metrics: metrics,
                         progress: session.target.map { RunProgress(target: $0, metrics: metrics) }, advice: advice)
    }

    func testMilesHalfwayAndTheGoal() {
        let session = session(goal: RunGoal(kind: .distance, value: 1609.344 * 4))
        var cues = RunCues()
        XCTAssertNil(said(&cues, session, laps: [], moving: 300, distance: 900))
        XCTAssertEqual(said(&cues, session, laps: [543], moving: 543, distance: 1610), "1 mile. 9 minutes 3 seconds.")
        XCTAssertNil(said(&cues, session, laps: [543], moving: 544, distance: 1613))
        XCTAssertEqual(said(&cues, session, laps: [543, 540], moving: 1083, distance: 3219),
                       "2 miles. 18 minutes 3 seconds. Last mile, 9 minutes. Halfway. 2 miles to go.")
        XCTAssertEqual(said(&cues, session, laps: [543, 540, 541], moving: 1624, distance: 4829),
                       "3 miles. 27 minutes 4 seconds. Last mile, 9 minutes 1 second.")
        XCTAssertEqual(said(&cues, session, laps: [543, 540, 541, 520], moving: 2144, distance: 6438),
                       "4 miles done. 35 minutes 44 seconds. Last mile, 8 minutes 40 seconds.")
        XCTAssertNil(said(&cues, session, laps: [543, 540, 541, 520], moving: 2145, distance: 6441))
        XCTAssertEqual(said(&cues, session, laps: [543, 540, 541, 520, 600], moving: 3744, distance: 8047),
                       "5 miles. 1 hour 2 minutes 24 seconds. Last mile, 10 minutes.")
    }

    func testATimeGoalInKilometres() {
        let session = session(goal: RunGoal(kind: .time, value: 2700), lap: 1000)
        var cues = RunCues()
        XCTAssertEqual(said(&cues, session, laps: [330], moving: 330, distance: 1000), "1 kilometer. 5 minutes 30 seconds.")
        XCTAssertEqual(said(&cues, session, laps: [330], moving: 1350, distance: 1990), "Halfway. 22 minutes 30 seconds to go.")
        XCTAssertEqual(said(&cues, session, laps: [330], moving: 2700, distance: 8210), "45 minutes done. 8.2 kilometers.")
    }

    func testPaceRemarksAreFarApart() {
        let easy = session(workout("easy", 330.9, 350))
        var cues = RunCues()
        XCTAssertEqual(said(&cues, easy, laps: [], moving: 200, distance: 700, advice: .easeOff),
                       "Ease off. Aim for 8 minutes 53 seconds a mile, or slower.")
        XCTAssertNil(said(&cues, easy, laps: [], moving: 439, distance: 1500, advice: .easeOff))
        XCTAssertNotNil(said(&cues, easy, laps: [], moving: 440, distance: 1550, advice: .easeOff))
        XCTAssertNil(said(&cues, easy, laps: [], moving: 900, distance: 1600, advice: .slower))
        XCTAssertNil(said(&cues, easy, laps: [], moving: 901, distance: 1600, advice: .onPace))

        let race = session(workout("race", 300, 300, isGoalPace: true), lap: 1000)
        XCTAssertEqual(said(&cues, race, laps: [], moving: 1200, distance: 1900, advice: .pickItUp),
                       "Pick it up. Your goal pace is 5 minutes a kilometer.")
    }

    func testARecoveredRunDoesNotRepeatItself() {
        let session = session(goal: RunGoal(kind: .distance, value: 5000), lap: 1000)
        let metrics = RunMetrics(moving: 1200, elapsed: 1200, distance: 3600, averagePace: 333)
        var cues = RunCues(laps: 3, progress: RunProgress(target: session.target!, metrics: metrics))
        XCTAssertNil(said(&cues, session, laps: [330, 330, 330], moving: 1201, distance: 3603))
        XCTAssertEqual(said(&cues, session, laps: [330, 330, 330, 340], moving: 1330, distance: 4001),
                       "4 kilometers. 22 minutes 10 seconds. Last kilometer, 5 minutes 40 seconds.")
    }

    // MARK: - Settings and the athlete's page

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2
    /// simulator, so these stay alive for the whole run.
    private static var kept: [RecordSettings] = []

    private func makeSettings(_ defaults: UserDefaults) -> RecordSettings {
        let settings = RecordSettings(defaults: defaults)
        Self.kept.append(settings)
        return settings
    }

    func testSettingsAreRemembered() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let settings = makeSettings(defaults)
        XCTAssertFalse(settings.speaksCues)
        XCTAssertFalse(settings.autoPauses)
        XCTAssertEqual(settings.fields, [nil, nil, nil, nil])
        settings.speaksCues = true
        settings.autoPauses = true
        settings.setField(.cadence, at: 0)
        settings.setField(.pace, at: 3)

        let later = makeSettings(defaults)
        XCTAssertTrue(later.speaksCues)
        XCTAssertTrue(later.autoPauses)
        XCTAssertEqual(later.fields, [.cadence, nil, nil, .pace])
        later.setField(.pace, at: 0)
        XCTAssertEqual(later.fields, [.pace, nil, nil, .cadence], "The two swap places")
        later.setField(nil, at: 0)
        XCTAssertEqual(later.fields, [nil, nil, nil, .cadence])

        defaults.set(["cadence", "from_a_newer_version", "", "climbed", "pace"], forKey: "Record.fields")
        XCTAssertEqual(makeSettings(defaults).fields, [.cadence, nil, nil, .climbed])
    }

    func testEveryNumberHasANameAndAPlaceholder() {
        let format = RunFormat(unit: .imperial)
        for field in RunField.allCases {
            XCTAssertFalse(format.stat(field, RunMetrics(), nil, weightKg: nil).value.isEmpty, field.rawValue)
        }
        XCTAssertEqual(format.stat(.climbed, RunMetrics(), nil, weightKg: nil), RunStat(label: "Climbed", value: "--"))
        XCTAssertEqual(format.stat(.lapPace, .sample, nil, weightKg: nil), RunStat(label: "This Mile", value: "8:53", unit: "/mi"))
        XCTAssertEqual(RunFormat(unit: .metric).name(.lastLapPace), "Last Km")
        XCTAssertEqual(format.paceTarget(workout("easy").paceTarget!), "8:51 to 9:23 /mi")
    }

    func testTheLapsPaceStartsAgainWithEachLap() {
        var tracker = RunTracker(lapLength: 1000)
        for t in 0...200 { tracker.apply(.fix(fix(Double(t), north: Double(t) * 4, speed: 4))) }
        XCTAssertEqual(tracker.metrics(at: 200).lapPace!, 250, accuracy: 2)
        XCTAssertNil(tracker.metrics(at: 200).lastLapPace)
        for t in 201...260 { tracker.apply(.fix(fix(Double(t), north: Double(t) * 4, speed: 4))) }
        XCTAssertNil(tracker.metrics(at: 260).lapPace, "Too early in the second lap")
        XCTAssertEqual(tracker.metrics(at: 260).lastLapPace!, 250, accuracy: 2)
        for t in 261...400 { tracker.apply(.fix(fix(Double(t), north: 1040 + Double(t - 260) * 2.5, speed: 2.5))) }
        XCTAssertEqual(tracker.metrics(at: 400).lapPace!, 385, accuracy: 6)
    }
}
