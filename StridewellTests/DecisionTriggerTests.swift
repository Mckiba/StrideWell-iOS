//
//  DecisionTriggerTests.swift
//  StridewellTests
//
//  A decision must decode whatever its trigger is, including ones added later.
//

import XCTest
@testable import Stridewell

@MainActor
final class DecisionTriggerTests: XCTestCase {

    private func decodeTrigger(_ raw: String) throws -> DecisionTrigger {
        let json = """
        {
          "decision_record": {
            "decision_id": "dec_1",
            "user_id": "usr_1",
            "created_at": "2026-02-15T18:00:00Z",
            "trigger": "\(raw)",
            "from_plan_version_id": "pv_1",
            "to_plan_version_id": "pv_2",
            "diff_summary": ["Recovery week added"],
            "rationale_bullets": ["Your race is done"],
            "signals_used": null,
            "guardrails_applied": null
          }
        }
        """
        let response = try JSONDecoder().decode(LatestDecisionResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.decision_record.diff_summary, ["Recovery week added"])
        return response.decision_record.trigger
    }

    func testEveryKnownTriggerDecodes() throws {
        let known = [
            "new_activity", "missed_workout", "reflection_submitted", "user_requested_recalc",
            "fatigue_flag", "injury_flag", "fitness_profile_updated", "onboarding",
            "block_review_drift", "block_review_replan", "modified_workout",
            "cycle_completed", "maintenance_extended",
        ]
        for raw in known {
            let trigger = try decodeTrigger(raw)
            XCTAssertNotEqual(trigger, .unknown, raw)
            XCTAssertEqual(trigger.rawValue, raw)
        }
    }

    func testUnrecognisedTriggerDecodesAsUnknown() throws {
        XCTAssertEqual(try decodeTrigger("some_future_trigger"), .unknown)
    }
}
