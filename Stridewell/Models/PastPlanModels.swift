//
//  PastPlanModels.swift
//  Stridewell
//
//  Completed goals and goals ended early (GET /cycles?status=completed), and
//  the response to ending the active goal (POST /cycles/:id/end).
//

import Foundation

struct PastPlansResponse: Codable {
    let cycles: [PastPlan]
}

struct PastPlan: Codable, Equatable, Identifiable {
    let cycle_id: String
    let status: String?                      // "completed" | "ended_early"
    let goal_type: String?
    let goal_label: String?
    let goal_race_date: String?              // "YYYY-MM-DD"
    let goal_race_distance_m: Double?
    let start_date: String                   // "YYYY-MM-DD"
    let end_date: String                     // "YYYY-MM-DD"
    let completed_at: String?
    let outcome_label: String?               // server copy, shown as is
    let race_result: String?                 // "detected" | "manual" | "pending" | "did_not_race"
    let finish_time_s: Int?
    let goal_met: Bool?
    let recap_status: String?                // "pending" | "ready" | "failed", nil without a recap
    let distance_m: Double?                  // plan-attributable; nil until the recap is ready
    let runs: Int?                           // nil until the recap is ready

    var id: String { cycle_id }
}

struct EndGoalResponse: Codable, Equatable {
    let cycle_id: String
    let status: String                       // "ended_early"
    let recovery_cycle_id: String?
    let plan_version_id: String?
}
