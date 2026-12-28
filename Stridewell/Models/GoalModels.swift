//
//  GoalModels.swift
//  Stridewell
//
//  Response model for GET /plan/goal-summary and computed helpers
//  used by GoalCardView. 
//

import Foundation

struct GoalSummary: Codable {
    let goal_type: String                    // "race" | "fitness"
    let goal_race_date: String?              // "YYYY-MM-DD" — nil for fitness goals
    let goal_race_distance_m: Double?        // metres — nil for fitness goals
    let goal_race_distance_label: String?    // server-formatted label, e.g. "Half marathon"
    let plan_start_date: String              // "YYYY-MM-DD"
    let horizon_days: Int
    let weeks_elapsed: Int
    let weeks_remaining: Int
    let runs_completed: Int
    let runs_planned_to_date: Int
    let distance_completed_m: Double         // plan-attributable distance only

    // Training cycle fields. Nil when the server doesn't track a cycle.
    let cycle_id: String?
    let cycle_kind: String?                  // "goal" | "recovery"
    let cycle_status: String?                // "active" | "completed" | "ended_early"
    let cycle_goal_type: String?             // "race" | "fitness" | "base_building" | "return_to_running"
    let goal_label: String?                  // race name or goal, e.g. "Lake Sammamish Half"
    let goal_time_s: Int?
    let end_date: String?                    // "YYYY-MM-DD"
    let days_until_end: Int?                 // 0 on the end day and after completion
    let is_final_week: Bool?                 // 0 to 6 days left in an active goal
    var completion: GoalCompletion?          // nil until the goal is completed

    // MARK: - Computed

    /// Human-readable goal label. Prefers the server-rendered labels; falls back
    /// to a local lookup when the server didn't provide one.
    var goalName: String {
        if let label = goal_label, !label.isEmpty { return label }
        if let label = goal_race_distance_label, !label.isEmpty { return label }
        guard goal_type == "race", let dist = goal_race_distance_m else { return "Training Goal" }
        switch dist {
        case ..<5500:          return "5K"
        case 5500..<9000:      return "8K"
        case 9000..<11000:     return "10K"
        case 11000..<16000:    return "15K"
        case 16000..<19000:    return "10 Mile"
        case 19000..<23000:    return "Half Marathon"
        case 23000..<38000:    return "30K"
        default:               return "Marathon"
        }
    }

    /// Total weeks in the plan (derived from horizon_days).
    var totalWeeks: Int {
        Int(ceil(Double(horizon_days) / 7.0))
    }

    /// Weeks elapsed (server-computed, clamped). Kept as a property name iOS
    /// callers already use.
    var weeksCompleted: Int { weeks_elapsed }

    /// 0.0–1.0 fill value for the progress bar.
    var weekProgress: Double {
        totalWeeks > 0 ? Double(weeks_elapsed) / Double(totalWeeks) : 0
    }

    /// Plan-attributable run completion as a 0.0–1.0 ratio.
    var runProgress: Double {
        runs_planned_to_date > 0
            ? min(1.0, Double(runs_completed) / Double(runs_planned_to_date))
            : 0
    }

    /// The completed goal the home widget shows, until the athlete dismisses it.
    var widgetCompletion: GoalCompletion? {
        guard let completion, !completion.dismissed else { return nil }
        return completion
    }

    /// The completed goal whose recap the goal card opens, also after the widget
    /// is dismissed. Nil while the plan runs and for plans that ended without a recap.
    var recapCompletion: GoalCompletion? {
        guard let completion, completion.recap_status != nil else { return nil }
        return completion
    }

    /// True while the athlete is on the recovery cycle after a completed or ended
    /// goal, choosing what comes next.
    var isRecovering: Bool { cycle_kind == "recovery" }

    /// True while a goal is being trained for, so it can be changed or ended.
    var isGoalActive: Bool { cycle_kind == "goal" }

    var isRace: Bool { goal_type == "race" }

    /// Seconds per kilometre that meet the goal time of a race on `date`
    /// ("YYYY-MM-DD").
    func racePace(on date: String) -> Double? {
        guard isRace, goal_race_date == date, let goal_time_s, goal_time_s > 0,
              let goal_race_distance_m, goal_race_distance_m > 0 else { return nil }
        return Double(goal_time_s) / (goal_race_distance_m / 1000)
    }

    /// True while the recovery cycle that follows the completed goal `cycleId`
    /// is the athlete's current one.
    func isRecovering(after cycleId: String) -> Bool {
        isRecovering && completion?.cycle_id == cycleId
    }

    /// Where the goal is in its lifecycle. Completion wins over the countdown.
    var phase: GoalPhase {
        if let completion {
            switch completion.race_result {
            case "pending":
                return .resultPending
            case "detected", "manual":
                return .raceFinished(timeSeconds: completion.finish_time_s)
            default:
                return .completed
            }
        }
        if is_final_week == true, let days = days_until_end {
            return .finalWeek(isRace: goal_type == "race", daysLeft: days)
        }
        return .active
    }

    /// Race date formatted as "March 7th" for display.
    var formattedRaceDate: String? {
        guard let dateStr = goal_race_date,
              let date = DateUtils.parse(dateStr) else { return nil }
        let day = Calendar.current.component(.day, from: date)
        let monthName = GoalSummary.monthFormatter.string(from: date)
        let ordinal = GoalSummary.ordinalFormatter.string(from: NSNumber(value: day)) ?? "\(day)"
        return "\(monthName) \(ordinal)"
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMMM"
        return f
    }()

    private static let ordinalFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        return f
    }()
}

/// Outcome of a completed goal, shown until the next plan starts.
struct GoalCompletion: Codable {
    let cycle_id: String
    let completed_at: String?                // server timestamp, "2026-02-15 18:00:00+00"
    let recap_status: String?                // "pending" | "ready" | "failed", nil without a recap
    let race_result: String?                 // "detected" | "manual" | "pending" | "did_not_race" — nil for non-race goals
    let finish_time_s: Int?
    let goal_met: Bool?                      // nil without both a finish time and a goal time
    let headline: String
    let message: String
    let distance_m: Double                   // same value as distance_completed_m
    var dismissed: Bool                      // widget closed, or 14 days since completion
}

/// Display state of the goal card.
enum GoalPhase: Equatable {
    case active
    case finalWeek(isRace: Bool, daysLeft: Int)
    case raceFinished(timeSeconds: Int?)
    case resultPending
    /// Completed with no race result to show.
    case completed
}
