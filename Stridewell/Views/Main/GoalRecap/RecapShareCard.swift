//
//  RecapShareCard.swift
//  Stridewell
//
//  What the shared recap image says, from the recap's stats. Kept free of
//  SwiftUI so the rules can be unit tested.
//

import Foundation

struct RecapShareCard: Equatable {

    enum Style: Equatable {
        /// A race with a finish time.
        case race
        /// A fitness block, or a race without a finish time.
        case training
    }

    struct Stat: Equatable {
        let value: String
        let label: String
    }

    struct Bar: Equatable {
        /// Share of the biggest week, 0 to 1.
        let height: Double
        let isTaper: Bool
        let isRaceWeek: Bool
    }

    let style: Style
    /// "Goal completed", "Plan complete" or "Block complete".
    let status: String
    let headline: String
    /// "3:48 under goal" or "8 weeks of building fitness". Nil when the goal
    /// time was missed or never set.
    let detail: String?
    let title: String
    let dates: String
    let bars: [Bar]
    let stats: [Stat]

    /// Nil when there is nothing to share yet: no stats, a goal ended early, or a
    /// race result that is missing or not in the stats yet.
    init?(recap: GoalRecap, unit: UnitSystem) {
        guard let recapStats = recap.stats, !recap.isEndedEarly, !recap.isResultPending,
              recapStats.goal.race_result != "pending" else { return nil }

        let presentation = GoalRecapPresentation(recap: recap, unit: unit)
        let goal = recapStats.goal
        let volume = recapStats.volume
        let weeks = Stat(value: "\(presentation.weeks)", label: presentation.weeks == 1 ? "week" : "weeks")
        let runs = Stat(value: "\(volume.runs)", label: volume.runs == 1 ? "run" : "runs")
        let distance = FormatUtils.shortDistance(volume.plan_distance_m, unit: unit)
        let perUnit = unit == .metric ? "per km" : "per mile"
        let weekBars = presentation.weekBars
        let peak = weekBars.map(\.distanceM).max() ?? 0

        let finishTime = recap.isRace && recap.race_result != "did_not_race" ? goal.finish_time_s : nil

        title = presentation.title
        // Only a race card tells the taper and race week apart.
        bars = peak > 0 ? weekBars.map {
            Bar(height: $0.distanceM / peak,
                isTaper: finishTime != nil && $0.isTaper && !$0.isRaceWeek,
                isRaceWeek: finishTime != nil && $0.isRaceWeek)
        } : []

        if let finish = finishTime {
            style = .race
            status = presentation.kicker
            headline = FormatUtils.raceTime(finish)
            detail = goal.goal_met == true
                ? goal.margin_s.map { GoalRecapPresentation.FinishedRace.marginText($0) }
                : nil
            dates = DateUtils.longDate(goal.race_date ?? recap.end_date)
            stats = [
                weeks,
                Stat(value: distance, label: "trained"),
                runs,
                goal.avg_pace_s_per_km.map { Stat(value: FormatUtils.paceClock($0, unit: unit), label: perUnit) },
            ].compactMap { $0 }
        } else {
            style = .training
            status = recap.isRace ? presentation.kicker : "Block complete"
            headline = distance
            detail = "\(weeks.value) \(weeks.label) of \(recap.isRace ? "training" : "building fitness")"
            dates = DateUtils.longDateRange(from: recapStats.period.start_date, to: recapStats.period.end_date)
            let biggest = volume.biggest_week.flatMap { $0.distance_m > 0 ? $0.distance_m : nil }
            let gain = Self.easyPaceGain(recapStats.fitness, unit: unit)
            stats = [
                weeks,
                runs,
                biggest.map { Stat(value: FormatUtils.shortDistance($0, unit: unit), label: "biggest week") },
                gain.map { Stat(value: "\($0) sec", label: "faster \(perUnit)") },
            ].compactMap { $0 }
        }
    }

    /// Seconds the easy pace dropped by per unit. Nil under a second.
    private static func easyPaceGain(_ fitness: RecapStats.Fitness, unit: UnitSystem) -> Int? {
        guard let start = fitness.easy_pace_start_s_per_km, let end = fitness.easy_pace_end_s_per_km else { return nil }
        let gain = Int(((start - end) * (unit == .metric ? 1 : 1.609344)).rounded())
        return gain >= 1 ? gain : nil
    }

    /// The card read out in place of its picture.
    var summary: String {
        ([status, headline, detail, title, dates].compactMap { $0 } + stats.map { "\($0.value) \($0.label)" })
            .joined(separator: ", ")
    }
}
