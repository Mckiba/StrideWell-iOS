//
//  RunSourceTests.swift
//  StridewellTests
//
//  Where a run says it was recorded, and which card a run gets in Activities.
//

import XCTest
@testable import Stridewell

@MainActor
final class RunSourceTests: XCTestCase {

    private let runJSON = """
    "id": "r1", "sport_type": "run", "title": "Morning Run", "start_time": "2026-03-08T15:00:00Z",
    "distance_m": 5000, "duration_s": 1620, "avg_pace_s_per_km": 324, "elevation_gain_m": 12, "route": null
    """

    /// Destroying a store inside a test crashes the iOS 26 simulator.
    private static var kept: [AnyObject] = []

    private func keep<T: AnyObject>(_ object: T) -> T {
        Self.kept.append(object)
        return object
    }

    private func decode(_ extra: String) throws -> Run {
        try JSONDecoder().decode(Run.self, from: Data("{\(runJSON), \(extra)}".utf8))
    }

    private func text(_ provider: String, _ device: String?) -> String? {
        RunSource(provider: provider, device: device)?.text
    }

    // MARK: - Source

    func testNamesWhereARunWasRecorded() {
        XCTAssertEqual(text("stridewell", nil), "Stridewell")
        XCTAssertEqual(text("strava", "Garmin Forerunner 265"), "Garmin Forerunner 265 via Strava")
        XCTAssertEqual(text("strava", "Garmin"), "Garmin via Strava")
        XCTAssertEqual(text("strava", nil), "Strava")
        XCTAssertEqual(text("strava", "Strava App"), "Strava")
        XCTAssertNil(text("manual", nil))
    }

    func testReadsTheDeviceAndAllowsForAServerWithoutIt() throws {
        XCTAssertEqual(try decode(#""provider": "strava", "device_name": "Garmin Forerunner 265""#).device_name,
                       "Garmin Forerunner 265")
        XCTAssertNil(try decode(#""provider": "strava", "device_name": null"#).device_name)
        XCTAssertNil(try decode(#""provider": "strava""#).device_name)
    }

    // MARK: - Card

    func testARunOnARestDayIsShownAsAnActivity() throws {
        let run = try decode(#""provider": "stridewell", "plan_day_date": "2026-03-08""#)
        let store = keep(ActivitySummaryStore())
        XCTAssertNil(store.workoutDay(for: run))

        store.planDaysByRunId = [run.id: day(.rest, run)]
        XCTAssertNil(store.workoutDay(for: run))

        store.planDaysByRunId = [run.id: day(.easy, run)]
        XCTAssertEqual(store.workoutDay(for: run)?.workout.type, .easy)
    }

    private func day(_ type: WorkoutType, _ run: Run) -> PlanDay {
        PlanDay(date: "2026-03-08",
                workout: Workout(type: type, label: "Day", description: nil, target_distance_m: nil,
                                 target_duration_s: nil, target_pace_s_per_km: nil, intensity: nil, notes: nil),
                notes: nil, status: .modified, runId: run.id, linkedRun: run)
    }
}
