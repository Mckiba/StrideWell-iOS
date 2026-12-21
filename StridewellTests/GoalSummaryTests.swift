//
//  GoalSummaryTests.swift
//  StridewellTests
//
//  Goal summary decoding with and without the training cycle fields, and the
//  card state each response maps to.
//

import XCTest
@testable import Stridewell

@MainActor
final class GoalSummaryTests: XCTestCase {

    private func decode(goalType: String = "race", cycleFields: String = "") throws -> GoalSummary {
        let json = """
        {
          "goal_type": "\(goalType)",
          "goal_race_date": "2026-03-07",
          "goal_race_distance_m": 21097.5,
          "goal_race_distance_label": "Half marathon",
          "plan_start_date": "2025-12-28",
          "horizon_days": 70,
          "weeks_elapsed": 10,
          "weeks_remaining": 0,
          "runs_completed": 42,
          "runs_planned_to_date": 45,
          "distance_completed_m": 458985.2
          \(cycleFields)
        }
        """
        return try JSONDecoder().decode(GoalSummary.self, from: Data(json.utf8))
    }

    private func completed(
        raceResult: String,
        finishTime: String,
        recapStatus: String = "null",
        dismissed: Bool = false
    ) -> String {
        """
        , "cycle_id": "cyc_1", "cycle_kind": "recovery", "cycle_status": "completed",
        "cycle_goal_type": "race", "goal_label": "Lake Sammamish Half", "goal_time_s": 6000,
        "end_date": "2026-03-07", "days_until_end": 0, "is_final_week": false,
        "completion": {
          "cycle_id": "cyc_1", "completed_at": "2026-03-07 18:00:00+00", "recap_status": \(recapStatus),
          "race_result": \(raceResult), "finish_time_s": \(finishTime), "goal_met": null,
          "headline": "Headline", "message": "Message", "distance_m": 458985.2, "dismissed": \(dismissed)
        }
        """
    }

    private func finalWeek(days: Int) -> String {
        """
        , "cycle_status": "active", "days_until_end": \(days), "is_final_week": true, "completion": null
        """
    }

    func testDecodesWithoutCycleFields() throws {
        let summary = try decode()
        XCTAssertEqual(summary.goalName, "Half marathon")
        XCTAssertNil(summary.completion)
        XCTAssertEqual(summary.phase, .active)
    }

    func testDetectedRaceShowsFinishTime() throws {
        let summary = try decode(cycleFields: completed(raceResult: "\"detected\"", finishTime: "5772"))
        XCTAssertEqual(summary.goalName, "Lake Sammamish Half")
        XCTAssertEqual(summary.completion?.completed_at, "2026-03-07 18:00:00+00")
        XCTAssertEqual(summary.phase, .raceFinished(timeSeconds: 5772))
    }

    func testPendingAndNonRaceCompletion() throws {
        XCTAssertEqual(
            try decode(cycleFields: completed(raceResult: "\"pending\"", finishTime: "null")).phase,
            .resultPending
        )
        XCTAssertEqual(
            try decode(goalType: "fitness", cycleFields: completed(raceResult: "null", finishTime: "null")).phase,
            .completed
        )
        XCTAssertEqual(
            try decode(cycleFields: completed(raceResult: "\"did_not_race\"", finishTime: "null")).phase,
            .completed
        )
    }

    func testGoalCardOpensTheRecapOnceOneExists() throws {
        let dismissed = try decode(cycleFields: completed(
            raceResult: "\"detected\"", finishTime: "5772", recapStatus: "\"ready\"", dismissed: true
        ))
        XCTAssertNil(dismissed.widgetCompletion)
        XCTAssertEqual(dismissed.recapCompletion?.cycle_id, "cyc_1")

        let building = try decode(cycleFields: completed(
            raceResult: "\"pending\"", finishTime: "null", recapStatus: "\"pending\""
        ))
        XCTAssertEqual(building.recapCompletion?.cycle_id, "cyc_1")

        let noRecap = try decode(cycleFields: completed(raceResult: "\"detected\"", finishTime: "5772"))
        XCTAssertNil(noRecap.recapCompletion)

        XCTAssertNil(try decode(cycleFields: finalWeek(days: 3)).recapCompletion)
    }

    func testFinalWeek() throws {
        XCTAssertEqual(
            try decode(cycleFields: finalWeek(days: 6)).phase,
            .finalWeek(isRace: true, daysLeft: 6)
        )
        XCTAssertEqual(
            try decode(goalType: "fitness", cycleFields: finalWeek(days: 0)).phase,
            .finalWeek(isRace: false, daysLeft: 0)
        )
    }

    func testRaceTimeFormat() {
        XCTAssertEqual(FormatUtils.raceTime(5772), "1:36:12")
        XCTAssertEqual(FormatUtils.raceTime(3600), "1:00:00")
        XCTAssertEqual(FormatUtils.raceTime(2710), "45:10")
    }
}
