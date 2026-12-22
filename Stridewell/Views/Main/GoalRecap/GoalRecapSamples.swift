//
//  GoalRecapSamples.swift
//  Stridewell
//
//  Sample recaps for previews: a half marathon run under goal, the same plan
//  waiting for its result, a non-race block and a 10K goal ended early.
//

#if DEBUG
import Foundation

extension GoalRecap {

    /// Race finished under goal with the coach's review written.
    static let sampleReady = GoalRecap.sample()

    /// Race result not in yet: stats only.
    static let sampleResultPending = GoalRecap.sample(
        status: "ready",
        raceResult: "pending",
        headline: "How did race day go?",
        message: "Add your result to finish your recap.",
        finishTime: nil,
        narrative: nil
    )

    /// Result just recorded; the coach is writing the review. The stats still
    /// hold the values from before the result was in.
    static let sampleWriting = GoalRecap.sample(
        status: "pending",
        raceResult: "manual",
        statsRaceResult: "pending",
        finishTime: nil,
        narrative: nil
    )

    /// Ready, but the review could not be written.
    static let sampleNoNarrative = GoalRecap.sample(narrative: nil)

    /// Race postponed.
    static let samplePostponed = GoalRecap.sample(
        raceResult: "did_not_race",
        didNotRaceReason: "postponed",
        headline: "Race postponed.",
        message: "Your training block is done. Pick a new race date when you are ready.",
        finishTime: nil
    )

    /// First build still running: no stats yet.
    static let sampleBuilding = GoalRecap.sample(status: "pending", raceResult: "detected", narrative: nil, hasStats: false)

    /// Eight-week block without a race.
    static let sampleFitness = GoalRecap(
        cycle_id: "cyc_2",
        status: "ready",
        goal_label: "Base building",
        goal_type: "fitness",
        start_date: "2026-01-05",
        end_date: "2026-03-01",
        completed_at: "2026-03-02 09:00:00+00",
        race_result: nil,
        did_not_race_reason: nil,
        headline: "Block complete.",
        message: "8 weeks of training in the books.",
        stats: .sample(goalType: "fitness", weeklyMiles: [14.0, 15.5, 17.2, 14.8, 18.6, 20.1, 21.4, 22.0], finishTime: nil),
        narrative: .sampleFitness,
        seen_at: nil,
        dismissed_at: nil
    )

    /// A 10K goal ended after five weeks: numbers only.
    static let sampleEndedEarly = GoalRecap.sampleEnded(status: "ready", hasStats: true)

    /// Just ended, with the numbers still being added up.
    static let sampleEndedEarlyBuilding = GoalRecap.sampleEnded(status: "pending", hasStats: false)

    private static func sampleEnded(status: String, hasStats: Bool) -> GoalRecap {
        GoalRecap(
            cycle_id: "cyc_3",
            cycle_status: "ended_early",
            status: status,
            goal_label: "Seattle 10K",
            goal_type: "race",
            start_date: "2026-06-01",
            end_date: "2026-07-05",
            completed_at: "2026-07-05 18:00:00+00",
            race_result: nil,
            did_not_race_reason: nil,
            headline: "Goal ended early.",
            message: "5 weeks of training in the books.",
            stats: hasStats ? .sampleEnded : nil,
            narrative: nil,
            seen_at: nil,
            dismissed_at: nil
        )
    }

    static func sample(
        status: String = "ready",
        raceResult: String = "detected",
        statsRaceResult: String? = nil,
        didNotRaceReason: String? = nil,
        headline: String = "You crushed it.",
        message: String = "You finished in 1:36:12, 3:48 under your goal.",
        finishTime: Int? = 5772,
        narrative: RecapNarrative? = .sample,
        hasStats: Bool = true
    ) -> GoalRecap {
        GoalRecap(
            cycle_id: "cyc_1",
            status: status,
            goal_label: "Lake Sammamish Half Marathon",
            goal_type: "race",
            start_date: "2025-12-28",
            end_date: "2026-03-07",
            completed_at: "2026-03-07 18:00:00+00",
            race_result: raceResult,
            did_not_race_reason: didNotRaceReason,
            headline: headline,
            message: message,
            stats: hasStats ? .sample(raceResult: statsRaceResult ?? raceResult, finishTime: finishTime) : nil,
            narrative: narrative,
            seen_at: nil,
            dismissed_at: nil
        )
    }
}

extension RaceResultResponse {

    /// The sample race's finish time, just entered.
    static let sample = RaceResultResponse(
        cycle_id: "cyc_1",
        race_result: "manual",
        did_not_race_reason: nil,
        finish_time_s: 5772,
        goal_met: true,
        recap_status: "pending",
        headline: "You crushed it.",
        message: "You finished in 1:36:12, 3:48 under your goal."
    )
}

extension RecapStats {

    private static let metresPerMile = 1609.344

    /// Five weeks towards a race that was never run.
    static let sampleEnded: RecapStats = {
        let weeklyMiles = [10.0, 12.0, 14.0, 13.0, 12.0]
        let start = DateUtils.parse("2026-06-01")!
        let weekly = weeklyMiles.enumerated().map { index, miles in
            let weekStart = Calendar.current.date(byAdding: .day, value: index * 7, to: start)!
            return Week(week_start: DateUtils.format(weekStart),
                        distance_m: miles * metresPerMile,
                        plan_distance_m: miles * metresPerMile)
        }
        return RecapStats(
            goal: Goal(label: "Seattle 10K", goal_type: "race", race_date: "2026-08-09", distance_m: 10_000,
                       goal_time_s: nil, race_result: nil, did_not_race_reason: nil, finish_time_s: nil,
                       goal_met: nil, margin_s: nil, avg_pace_s_per_km: nil, goal_pace_s_per_km: nil,
                       splits: [], negative_split: nil),
            period: Period(start_date: "2026-06-01", end_date: "2026-07-05", weeks: 5),
            volume: Volume(total_distance_m: 61 * metresPerMile, plan_distance_m: 61 * metresPerMile,
                           extra_distance_m: 0, total_time_s: 34_080, runs: 14, elevation_gain_m: 310,
                           weekly: weekly,
                           biggest_week: BiggestWeek(week_start: weekly[2].week_start,
                                                     distance_m: weekly[2].distance_m)),
            consistency: Consistency(planned_sessions: 20, completed_sessions: 14, completion_rate: 0.7,
                                     longest_streak: 6, weeks_on_target: 3),
            long_runs: LongRuns(first_m: 4 * metresPerMile, longest_m: 6.2 * metresPerMile),
            fitness: Fitness(threshold_pace_start_s_per_km: 301.4, threshold_pace_end_s_per_km: 297.0,
                             easy_pace_start_s_per_km: 360.4, easy_pace_end_s_per_km: 352.9),
            adjustments: Adjustments(count: 1, by_trigger: ["missed_session": 1])
        )
    }()

    static func sample(
        goalType: String = "race",
        raceResult: String? = "detected",
        weeklyMiles: [Double] = [22.4, 25.1, 27.6, 24.0, 30.3, 32.5, 35.0, 38.2, 30.1, 20.0],
        finishTime: Int? = 5772
    ) -> RecapStats {
        let isRace = goalType == "race"
        let start = DateUtils.parse(isRace ? "2025-12-28" : "2026-01-05")!
        let weekly = weeklyMiles.enumerated().map { index, miles in
            let weekStart = Calendar.current.date(byAdding: .day, value: index * 7, to: start)!
            return Week(week_start: DateUtils.format(weekStart),
                        distance_m: miles * metresPerMile,
                        plan_distance_m: miles * metresPerMile)
        }
        let biggest = weekly.max { $0.distance_m < $1.distance_m }!
        let total = weeklyMiles.reduce(0, +) * metresPerMile
        let hasTime = isRace && finishTime != nil

        return RecapStats(
            goal: Goal(
                label: isRace ? "Lake Sammamish Half Marathon" : "Base building",
                goal_type: goalType,
                race_date: isRace ? "2026-03-07" : nil,
                distance_m: isRace ? 21_097.5 : nil,
                goal_time_s: isRace ? 6000 : nil,
                race_result: raceResult,
                did_not_race_reason: nil,
                finish_time_s: hasTime ? finishTime : nil,
                goal_met: hasTime ? true : nil,
                margin_s: hasTime ? 6000 - (finishTime ?? 0) : nil,
                avg_pace_s_per_km: hasTime ? 274.0 : nil,
                goal_pace_s_per_km: isRace ? 284.4 : nil,
                splits: [],
                negative_split: hasTime ? true : nil
            ),
            period: Period(start_date: weekly.first!.week_start,
                           end_date: isRace ? "2026-03-07" : "2026-03-01",
                           weeks: weekly.count),
            volume: Volume(
                total_distance_m: total,
                plan_distance_m: total,
                extra_distance_m: 0,
                total_time_s: isRace ? 154_020 : 98_400,
                runs: isRace ? 46 : 32,
                elevation_gain_m: 2_140,
                weekly: weekly,
                biggest_week: BiggestWeek(week_start: biggest.week_start, distance_m: biggest.distance_m)
            ),
            consistency: Consistency(
                planned_sessions: 48,
                completed_sessions: 44,
                completion_rate: 44.0 / 48.0,
                longest_streak: 23,
                weeks_on_target: 9
            ),
            long_runs: LongRuns(first_m: 6 * metresPerMile, longest_m: (isRace ? 12 : 10) * metresPerMile),
            fitness: Fitness(
                threshold_pace_start_s_per_km: 301.4,
                threshold_pace_end_s_per_km: 280.9,
                easy_pace_start_s_per_km: 379.0,
                easy_pace_end_s_per_km: isRace ? 361.0 : 380.2
            ),
            adjustments: Adjustments(count: 3, by_trigger: ["missed_session": 2, "fatigue": 1])
        )
    }
}

extension RecapNarrative {

    static let sample = RecapNarrative(
        headline: "Consistency got you to the line.",
        summary: "You finished 44 of 48 workouts and never skipped a long run. That steady volume is why race pace still felt controlled at mile 10.",
        went_well: [
            "Every long run done, building from 6 to 12 miles.",
            "Even pacing on race day. Your last 5K was your fastest.",
        ],
        to_work_on: [
            "Tempo days started too fast. Holding back early will pay off in the next block.",
        ],
        carry_forward: ["Start tempo runs at the bottom of the pace range."],
        next_step_suggestion: NextStep(choice: "race", reason: "Your fitness is fresh.")
    )

    static let sampleFitness = RecapNarrative(
        headline: "A solid base to build on.",
        summary: "Eight weeks of steady running with your volume up every block.",
        went_well: ["Weekly volume grew without a missed long run."],
        to_work_on: ["Easy days drifted quick. Keep them conversational."],
        carry_forward: ["Keep easy runs easy."],
        next_step_suggestion: NextStep(choice: "race", reason: "You are ready for a goal race.")
    )
}

extension SettingsStore {
    /// Settings with a fixed unit system, for previews.
    static func preview(_ unit: UnitSystem) -> SettingsStore {
        SettingsStore(stravaState: .disconnected, unitSystem: unit)
    }
}
#endif
