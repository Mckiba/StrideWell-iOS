//
//  YourGoalSamples.swift
//  Stridewell
//
//  Sample active goals and requested plans for previews.
//

#if DEBUG
import Foundation

extension GoalSummary {

    /// Week 6 of 12 for a marathon with a goal time.
    static let sampleActiveRace = GoalSummary.sampleActive()

    static let sampleActiveFitness = GoalSummary.sampleActive(isRace: false, weeksElapsed: 2, totalWeeks: 8,
                                                              runs: 9, distanceM: 61_000)

    /// A race goal in its first week, before the first run.
    static let sampleActiveNoRuns = GoalSummary.sampleActive(weeksElapsed: 0, runs: 0, distanceM: 0)

    static func sampleActive(
        isRace: Bool = true,
        weeksElapsed: Int = 5,
        totalWeeks: Int = 12,
        runs: Int = 22,
        distanceM: Double = 238_183
    ) -> GoalSummary {
        GoalSummary(
            goal_type: isRace ? "race" : "fitness",
            goal_race_date: isRace ? "2027-05-02" : nil,
            goal_race_distance_m: isRace ? 42_195 : nil,
            goal_race_distance_label: isRace ? "Marathon" : nil,
            plan_start_date: "2027-02-08",
            horizon_days: totalWeeks * 7,
            weeks_elapsed: weeksElapsed,
            weeks_remaining: totalWeeks - weeksElapsed,
            runs_completed: runs,
            runs_planned_to_date: runs + 2,
            distance_completed_m: distanceM,
            cycle_id: "cyc_active",
            cycle_kind: "goal",
            cycle_status: "active",
            cycle_goal_type: isRace ? "race" : "fitness",
            goal_label: isRace ? "Vancouver Marathon" : "Fitness",
            goal_time_s: isRace ? 13_500 : nil,
            end_date: isRace ? "2027-05-02" : "2027-04-04",
            days_until_end: 46,
            is_final_week: false,
            completion: nil
        )
    }
}

extension NextPlanStatus {

    /// The sample race moved two weeks later.
    static func sampleSameRace(status: String) -> NextPlanStatus {
        NextPlanStatus(status: status, request_id: "req_1", choice: "race",
                       plan_version_id: status == "ready" ? "pv_next" : nil,
                       same_race: true, race_date: "2027-05-16", race_distance_m: 42_195,
                       race_name: "Vancouver Marathon", goal_time_s: 13_500)
    }
}
#endif
