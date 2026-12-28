//
//  RunTimeTests.swift
//  StridewellTests
//
//  The time shown beside a run's pace leaves out pauses, as the pace does.
//

import XCTest
@testable import Stridewell

@MainActor
final class RunTimeTests: XCTestCase {

    private func run(_ extra: String = "") throws -> Run {
        try JSONDecoder().decode(Run.self, from: Data(#"""
        {"id":"r1","provider":"stridewell","sport_type":"run","title":null,"start_time":"2026-02-23T14:14:00Z",
         "distance_m":2000,"duration_s":900,"avg_pace_s_per_km":300,"elevation_gain_m":0,"route":null\#(extra)}
        """#.utf8))
    }

    private func detail(_ extra: String = "") throws -> RunDetail {
        try JSONDecoder().decode(RunDetail.self, from: Data(#"""
        {"id":"r1","provider":"strava","sport_type":"run","start_time":"2026-02-23T14:14:00Z","timezone":"UTC",
         "distance_m":2000,"duration_s":900,"avg_pace_s_per_km":300\#(extra)}
        """#.utf8))
    }

    func testTimeLeavesOutPauses() throws {
        XCTAssertEqual(try run(#","moving_time_s":600"#).runningTime, 600)
        XCTAssertEqual(try detail(#","moving_time_s":600,"elapsed_time_s":900"#).runningTime, 600)
    }

    func testAServerWithoutMovingTimeStillShowsATime() throws {
        for extra in ["", #","moving_time_s":null"#] {
            XCTAssertEqual(try run(extra).runningTime, 900)
            XCTAssertEqual(try detail(extra).runningTime, 900)
        }
    }

    func testMovingTimeIsKeptForOfflineUse() throws {
        let saved = try JSONEncoder().encode(run(#","moving_time_s":600"#))
        XCTAssertEqual(try JSONDecoder().decode(Run.self, from: saved).runningTime, 600)
    }

    func testARaceCountsPausesInTheTimeAndThePace() throws {
        let race = try run(#","moving_time_s":600"#).timedAsRace
        XCTAssertEqual(race.runningTime, 900)
        XCTAssertEqual(race.avg_pace_s_per_km, 450)
    }

    func testAWaitingRunsTimeMatchesItsPace() throws {
        var events: [RunEvent] = []
        for second in stride(from: 0.0, through: 900, by: 1) {
            if second == 300 { events.append(.pause(t: second)) }
            if second == 420 { events.append(.resume(t: second, sensorsRestarted: false)) }
            let moved = second < 300 ? second : max(300, second - 120)
            events.append(.fix(LocationFix(
                t: second, latitude: 40.785 + moved * 3 / 111_195, longitude: -73.963,
                accuracy: 5, altitude: 0, altitudeAccuracy: -1, speed: 3
            )))
        }
        let tracker = RunTracker(lapLength: 1000, events: events + [.finish(t: 900)])
        let waiting = PendingRun(session: .sample, tracker: tracker, weightKg: nil)
        XCTAssertEqual(waiting.request.elapsed_time_s, 900)
        XCTAssertEqual(waiting.request.moving_time_s, 780)

        let shown = WaitingRunCard(run: waiting) {}.preview
        XCTAssertEqual(shown.runningTime, waiting.request.moving_time_s)
        XCTAssertEqual(try XCTUnwrap(shown.avg_pace_s_per_km) * shown.distance_m / 1000,
                       Double(shown.runningTime), accuracy: 0.5)
    }
}
