//
//  RunSourceTests.swift
//  StridewellTests
//
//  Where a run says it was recorded.
//

import XCTest
@testable import Stridewell

@MainActor
final class RunSourceTests: XCTestCase {

    private let runJSON = """
    "id": "r1", "sport_type": "run", "title": "Morning Run", "start_time": "2026-03-08T15:00:00Z",
    "distance_m": 5000, "duration_s": 1620, "avg_pace_s_per_km": 324, "elevation_gain_m": 12, "route": null
    """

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
}
