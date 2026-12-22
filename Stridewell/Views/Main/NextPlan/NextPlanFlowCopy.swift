//
//  NextPlanFlowCopy.swift
//  Stridewell
//
//  What the next plan flow says around a build. After a goal ends there is
//  nothing to lose; during one, the current plan stays until the athlete
//  confirms, and every step says so.
//

import Foundation

struct NextPlanFlowCopy: Equatable {

    let navigationTitle: String
    let buildingTitle: String
    let buildingMessage: String
    let failedTitle: String
    let failedMessage: String
    /// What confirming changes, shown under "Ready to switch?". Nil after a goal
    /// has ended, when the reveal only offers to start training.
    let closing: String?

    /// The copy after a completed or ended goal.
    static let afterGoal = NextPlanFlowCopy(
        navigationTitle: "Your next plan",
        buildingTitle: "Building your next plan",
        buildingMessage: "Your coach is building your next plan from what you just accomplished. This can take a minute. You can close this screen and we'll let you know when it's ready.",
        failedTitle: "Building your next plan",
        failedMessage: "Your coach is building your next plan from what you just accomplished. This can take a minute. You can close this screen and we'll let you know when it's ready.",
        closing: nil
    )

    /// `status` is the build the flow follows and `goal` the current goal
    /// summary, so the copy is the same after a relaunch.
    static func make(status: NextPlanStatus?, goal: GoalSummary?) -> NextPlanFlowCopy {
        guard let goal, goal.isGoalActive else { return .afterGoal }
        let isSameRace = status?.isSameRace == true
        return NextPlanFlowCopy(
            navigationTitle: isSameRace ? "Your updated plan" : "Your next plan",
            buildingTitle: isSameRace ? "Updating your plan" : "Building your next plan",
            buildingMessage: "Your current plan stays until you confirm the new one. This can take a minute. You can close this screen and we'll let you know when it's ready.",
            failedTitle: "We couldn't build your plan",
            failedMessage: "Your current plan is unchanged.",
            closing: closing(status: status, goal: goal)
        )
    }

    // MARK: - Closing

    private static func closing(status: NextPlanStatus?, goal: GoalSummary) -> String {
        guard let status, status.isSameRace else {
            // A goal without a run is not kept in past plans.
            return goal.runs_completed > 0
                ? "\(goal.goalName) ends here and moves to past plans."
                : "\(goal.goalName) ends here."
        }
        return [raceChange(status: status, goal: goal), weeksStillCount(goal.weeks_elapsed)]
            .compactMap { $0 }
            .joined(separator: " ")
    }

    /// The new date when it moved, otherwise the new goal time.
    private static func raceChange(status: NextPlanStatus, goal: GoalSummary) -> String? {
        if let date = status.race_date, date != goal.goal_race_date {
            return "Your race moves to \(DateUtils.monthDay(date))."
        }
        guard status.goal_time_s != goal.goal_time_s else { return nil }
        guard let goalTime = status.goal_time_s else { return "Your plan no longer has a goal time." }
        return "Your goal time is now \(FormatUtils.raceTime(goalTime))."
    }

    private static func weeksStillCount(_ weeks: Int) -> String? {
        switch weeks {
        case ..<1: return nil
        case 1:    return "The week you have trained still counts."
        default:   return "The \(weeks) weeks you have trained still count."
        }
    }
}
