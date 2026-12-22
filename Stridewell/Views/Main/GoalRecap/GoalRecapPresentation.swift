//
//  GoalRecapPresentation.swift
//  Stridewell
//
//  Display strings and chart data derived from a goal recap. Kept free of
//  SwiftUI so the rules can be unit tested.
//

import Foundation

struct GoalRecapPresentation {

    let recap: GoalRecap
    let unit: UnitSystem
    /// The result just recorded on the recap screen, if any.
    var recordedResult: RaceResultResponse? = nil

    private var stats: RecapStats? { recap.stats }

    // MARK: - Header

    /// "PLAN COMPLETE" until a race result is in, then "GOAL COMPLETED".
    var kicker: String {
        if recap.isEndedEarly { return "Goal ended early" }
        return recap.isResultPending || recap.race_result == "did_not_race" ? "Plan complete" : "Goal completed"
    }

    var title: String {
        if let label = recap.goal_label, !label.isEmpty { return label }
        if let label = stats?.goal.label, !label.isEmpty { return label }
        return recap.isRace ? "Race goal" : "Training block"
    }

    /// "March 7, 2026 · 10-week plan". A goal ended early has no finish to date it
    /// by, so it shows when it ran: "Jun 1 - Jul 5, 2026 - 5 weeks".
    var subtitle: String {
        if recap.isEndedEarly {
            let dates = DateUtils.dateRange(from: recap.start_date, to: recap.end_date)
            return "\(dates) - \(weeks) \(weeks == 1 ? "week" : "weeks")"
        }
        let date = DateUtils.longDate(stats?.goal.race_date ?? recap.end_date)
        return "\(date) · \(weeks)-week plan"
    }

    var weeks: Int {
        if let weeks = stats?.period.weeks { return weeks }
        guard let start = DateUtils.parse(recap.start_date),
              let end = DateUtils.parse(recap.end_date) else { return 1 }
        let days = Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0
        return max(1, Int((Double(days + 1) / 7).rounded()))
    }

    // MARK: - Race Result

    /// What the race result card shows. Nil for goals without a race and for
    /// goals ended before theirs.
    var raceCard: RaceCard? {
        guard recap.isRace, !recap.isEndedEarly else { return nil }
        switch recap.race_result {
        case "pending":
            return .entry
        case "did_not_race":
            return .didNotRace(headline: recap.headline, message: recap.message)
        case "detected", "manual":
            guard let goal = stats?.goal else { return .loading }
            // A saved result reaches the stats only when the recap is rebuilt.
            if goal.race_result == "pending" {
                if let finish = recordedResult?.finish_time_s {
                    return .finished(FinishedRace(recordedFinish: finish, goal: goal, unit: unit))
                }
                if recap.isPending { return .loading }
            }
            return .finished(FinishedRace(goal: goal, unit: unit))
        default:
            return nil
        }
    }

    enum RaceCard: Equatable {
        case entry
        case loading
        case didNotRace(headline: String, message: String)
        case finished(FinishedRace)
    }

    struct FinishedRace: Equatable {
        let finishTime: String
        let margin: String?
        let distance: String?
        let avgPace: String?
        let goalTime: String?

        init(goal: RecapStats.Goal, unit: UnitSystem) {
            finishTime = goal.finish_time_s.map { FormatUtils.raceTime($0) } ?? "--"
            margin = goal.margin_s.map { Self.marginText($0) }
            distance = goal.distance_m.map { FormatUtils.distance($0, unit: unit) }
            avgPace = goal.avg_pace_s_per_km.map { FormatUtils.pace($0, unit: unit) }
            goalTime = goal.goal_time_s.map { FormatUtils.raceTime($0) }
        }

        /// A finish time saved before the recap is rebuilt, set against the goal's
        /// distance and time the way the rebuilt stats will be.
        init(recordedFinish finish: Int, goal: RecapStats.Goal, unit: UnitSystem) {
            finishTime = FormatUtils.raceTime(finish)
            margin = goal.goal_time_s.map { Self.marginText($0 - finish) }
            distance = goal.distance_m.map { FormatUtils.distance($0, unit: unit) }
            avgPace = goal.distance_m.flatMap { metres in
                metres > 0 ? FormatUtils.pace(Double(finish) / (metres / 1000), unit: unit) : nil
            }
            goalTime = goal.goal_time_s.map { FormatUtils.raceTime($0) }
        }

        /// "3:48 under goal", "1:05 over goal" or "Right on goal".
        static func marginText(_ seconds: Int) -> String {
            if seconds == 0 { return "Right on goal" }
            return "\(FormatUtils.raceTime(abs(seconds))) \(seconds > 0 ? "under" : "over") goal"
        }
    }

    // MARK: - Plan In Numbers

    struct Tile: Equatable {
        let value: String
        let label: String
    }

    struct DetailRow: Equatable {
        let label: String
        let value: String
    }

    /// Total distance, runs, time on feet and workouts done. The distance is the
    /// plan-attributable figure the home card shows; extra running is a row below.
    var tiles: [Tile] {
        guard let stats else { return [] }
        let volume = stats.volume
        let hasExtra = volume.extra_distance_m >= 50
        return [
            Tile(value: FormatUtils.distance(volume.plan_distance_m, unit: unit),
                 label: hasExtra ? "Plan distance" : "Total distance"),
            Tile(value: "\(volume.runs)", label: volume.runs == 1 ? "Run" : "Runs"),
            Tile(value: FormatUtils.hoursMinutes(volume.total_time_s), label: "Time on feet"),
            Tile(value: stats.consistency.completion_rate.map { "\(Int(($0 * 100).rounded()))%" } ?? "--",
                 label: "Workouts done"),
        ]
    }

    var detailRows: [DetailRow] {
        guard let stats else { return [] }
        var rows: [DetailRow] = []
        let volume = stats.volume
        if volume.extra_distance_m >= 50 {
            rows.append(DetailRow(label: "Extra running", value: FormatUtils.distance(volume.extra_distance_m, unit: unit)))
        }
        if let biggest = volume.biggest_week, biggest.distance_m > 0 {
            var value = FormatUtils.distance(biggest.distance_m, unit: unit)
            if let index = volume.weekly.firstIndex(where: { $0.week_start == biggest.week_start }) {
                value += " (week \(index + 1))"
            }
            rows.append(DetailRow(label: "Biggest week", value: value))
        }
        let streak = stats.consistency.longest_streak
        if streak > 0 {
            rows.append(DetailRow(label: "Longest streak", value: "\(streak) \(streak == 1 ? "workout" : "workouts")"))
        }
        if !recap.isEndedEarly {
            rows.append(DetailRow(label: "Plan adjustments", value: "\(stats.adjustments.count)"))
        }
        return rows
    }

    // MARK: - Weekly Mileage

    struct WeekBar: Equatable, Identifiable {
        let weekStart: String
        let label: String
        let distanceM: Double
        let isTaper: Bool
        let isRaceWeek: Bool
        var id: String { weekStart }
    }

    /// One bar per week. For race goals the weeks after the biggest week are the
    /// taper, and the week holding race day is labelled "Race". A goal ended early
    /// reached neither.
    var weekBars: [WeekBar] {
        guard let weekly = stats?.volume.weekly, !weekly.isEmpty else { return [] }
        let peakIndex = weekly.indices.max { weekly[$0].distance_m < weekly[$1].distance_m } ?? 0
        let reachedRace = recap.isRace && !recap.isEndedEarly
        let raceDate = reachedRace ? stats?.goal.race_date : nil
        return weekly.enumerated().map { index, week in
            let isRaceWeek = raceDate.map { Self.week(week.week_start, contains: $0) } ?? false
            return WeekBar(
                weekStart: week.week_start,
                label: isRaceWeek ? "Race" : "\(index + 1)",
                distanceM: week.distance_m,
                isTaper: reachedRace && index > peakIndex,
                isRaceWeek: isRaceWeek
            )
        }
    }

    var hasTaper: Bool { weekBars.contains { $0.isTaper } }

    /// "Built from 21 to 38 miles a week.", or for a goal ended early "Five weeks
    /// of running."
    var weeklyTitle: String? {
        let values = weekBars.map { FormatUtils.distanceValue($0.distanceM, unit: unit) }
        guard let peak = values.max(), peak > 0 else { return nil }
        if recap.isEndedEarly { return Self.weeksOfRunning(values.count) }
        let first = Int((values.first { $0 > 0 } ?? 0).rounded())
        let top = Int(peak.rounded())
        let unitWord = unit == .imperial ? "miles" : "km"
        return first < top
            ? "Built from \(first) to \(top) \(unitWord) a week."
            : "Peaked at \(top) \(unitWord) a week."
    }

    private static func weeksOfRunning(_ weeks: Int) -> String {
        let count = NumberFormatter.localizedString(from: NSNumber(value: weeks), number: .spellOut)
        return "\(count.prefix(1).uppercased())\(count.dropFirst()) \(weeks == 1 ? "week" : "weeks") of running."
    }

    private static func week(_ weekStart: String, contains date: String) -> Bool {
        guard let start = DateUtils.parse(weekStart),
              let end = Calendar.current.date(byAdding: .day, value: 7, to: start) else { return false }
        return date >= weekStart && date < DateUtils.format(end)
    }

    // MARK: - Fitness Gains

    var fitnessRows: [DetailRow] {
        guard let stats else { return [] }
        var rows: [DetailRow] = []
        let fitness = stats.fitness
        if let start = fitness.threshold_pace_start_s_per_km, let end = fitness.threshold_pace_end_s_per_km {
            rows.append(DetailRow(label: "Threshold pace", value: paceChange(start, end)))
        }
        if let start = fitness.easy_pace_start_s_per_km, let end = fitness.easy_pace_end_s_per_km {
            rows.append(DetailRow(label: "Easy pace", value: paceChange(start, end)))
        }
        if let first = stats.long_runs.first_m, let longest = stats.long_runs.longest_m {
            let start = String(format: "%.1f", FormatUtils.distanceValue(first, unit: unit))
            rows.append(DetailRow(label: "Longest run",
                                  value: "\(start) \u{2192} \(FormatUtils.distance(longest, unit: unit))"))
        }
        return rows
    }

    var fitnessTitle: String {
        let fitness = stats?.fitness
        let threshold = Self.improved(fitness?.threshold_pace_start_s_per_km, fitness?.threshold_pace_end_s_per_km)
        let easy = Self.improved(fitness?.easy_pace_start_s_per_km, fitness?.easy_pace_end_s_per_km)
        switch (threshold, easy) {
        case (true, true):  return recap.isEndedEarly ? "Faster than you started." : "Faster at every effort."
        case (true, false): return "Faster at threshold pace."
        case (false, true): return "Easy runs got faster."
        default:
            if let first = stats?.long_runs.first_m, let longest = stats?.long_runs.longest_m, longest > first {
                return "Your long run grew."
            }
            return "Fitness held steady."
        }
    }

    private func paceChange(_ start: Double, _ end: Double) -> String {
        "\(FormatUtils.paceClock(start, unit: unit)) \u{2192} \(FormatUtils.pace(end, unit: unit))"
    }

    /// A pace improved when it dropped by at least a second per kilometre.
    private static func improved(_ start: Double?, _ end: Double?) -> Bool {
        guard let start, let end else { return false }
        return start - end >= 1
    }

    // MARK: - Ask Your Coach

    var askCoachTitle: String {
        recap.isRace ? "Want to talk about race day?" : "Want to talk about this block?"
    }

    var askCoachMessage: String {
        recap.isRace ? "Let's talk about my race." : "Let's talk about my last training block."
    }
}
