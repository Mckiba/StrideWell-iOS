//
//  NextPlanPresentation.swift
//  Stridewell
//
//  What the "What's next?" options show for a completed goal: the coach's
//  pick, the line under the title and the race form's starting values. Kept
//  free of SwiftUI so the rules can be unit tested.
//

import Foundation

struct NextPlanPresentation: Equatable {

    /// The coach's suggestion, badged and pre-selected. Nil while the race
    /// result is pending or when the review has none.
    let suggestion: NextPlanChoice?
    let subtitle: String
    /// Starting values for the race form.
    let raceDraft: RaceGoalDraft

    init(recap: GoalRecap?) {
        let isResultPending = recap?.isResultPending == true
        let next = isResultPending ? nil : recap?.narrative?.next_step_suggestion
        suggestion = next.flatMap { NextPlanChoice(rawValue: $0.choice) }
        subtitle = Self.subtitle(isResultPending: isResultPending, suggestion: suggestion, reason: next?.reason)
        raceDraft = Self.raceDraft(for: recap)
    }

    /// "Your coach suggests a new race. Your fitness is fresh. You can change course any time."
    private static func subtitle(isResultPending: Bool, suggestion: NextPlanChoice?, reason: String?) -> String {
        if isResultPending {
            return "Pick a direction now, or wait for your coach's suggestion once your race is in."
        }
        guard let suggestion else { return "Choose what comes next. You can change course any time." }
        let pick: String
        switch suggestion {
        case .race:     pick = "a new race"
        case .fitness:  pick = "another training block"
        case .maintain: pick = "easy running for now"
        }
        var parts = ["Your coach suggests \(pick)."]
        if let reason = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
            parts.append(reason.hasSuffix(".") || reason.hasSuffix("!") ? reason : reason + ".")
        }
        parts.append("You can change course any time.")
        return parts.joined(separator: " ")
    }

    /// A postponed race starts the form with its distance, target time and name.
    /// The date is left for the athlete: the old one has passed.
    static func raceDraft(for recap: GoalRecap?) -> RaceGoalDraft {
        var draft = RaceGoalDraft()
        guard let recap, recap.isRace, recap.did_not_race_reason == "postponed" else { return draft }
        let goal = recap.stats?.goal
        if let distance = goal?.distance_m, distance > 0 {
            // The recap holds the exact distance, such as 21097.5 for a half.
            let standard = RaceGoalDraft.standardDistances.first { abs($0.meters - distance) / $0.meters < 0.02 }
            draft.distanceM = standard?.meters ?? distance
        }
        draft.goalTimeS = goal?.goal_time_s
        if let label = recap.goal_label ?? goal?.label, !isDistanceLabel(label) { draft.name = label }
        return draft
    }

    /// True for the labels the server falls back to when a race has no name,
    /// such as "Half marathon" or "21.1 km", which make poor race names.
    static func isDistanceLabel(_ label: String) -> Bool {
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let fallbacks: Set<String> = ["race", "5k", "10k", "15k", "half marathon", "marathon"]
        return fallbacks.contains(text) || text.range(of: #"^\d+(\.\d+)? km$"#, options: .regularExpression) != nil
    }
}
