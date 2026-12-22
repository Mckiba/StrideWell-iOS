//
//  PastPlanPresentation.swift
//  Stridewell
//
//  What one row of the past plans list shows. Kept free of SwiftUI so the
//  rules can be unit tested.
//

import Foundation

struct PastPlanPresentation: Equatable {

    let title: String
    /// "Oct 5 - Dec 13, 2026".
    let dates: String
    /// The server's one-line outcome, plus "goal met" when it was.
    let outcome: String?
    /// "Add result" while the race result is missing.
    let action: String?
    /// "312 mi, 48 runs", or that the numbers are still being added up.
    let numbers: String?
    /// The row opens the goal's recap.
    let opensRecap: Bool

    init(plan: PastPlan, unit: UnitSystem) {
        title = Self.nonEmpty(plan.goal_label) ?? (plan.goal_type == "race" ? "Race goal" : "Training block")
        dates = DateUtils.dateRange(from: plan.start_date, to: plan.end_date)
        let label = Self.nonEmpty(plan.outcome_label)
        outcome = plan.goal_met == true ? label.map { "\($0), goal met" } ?? "Goal met" : label
        opensRecap = plan.recap_status != nil

        // Only the recap takes a result, so without one there is nothing to add it to.
        action = plan.race_result == "pending" && plan.recap_status != nil ? "Add result" : nil

        if let distance = plan.distance_m {
            var parts = [FormatUtils.shortDistance(distance, unit: unit)]
            if let runs = plan.runs { parts.append("\(runs) \(runs == 1 ? "run" : "runs")") }
            numbers = parts.joined(separator: ", ")
        } else {
            numbers = plan.recap_status == "pending"
                ? "Adding up your \(unit == .metric ? "kilometers" : "miles")"
                : nil
        }
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }
}
