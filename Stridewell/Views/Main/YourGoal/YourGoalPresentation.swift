//
//  YourGoalPresentation.swift
//  Stridewell
//
//  What the "Your goal" card and screen show for the active goal. Kept free of
//  SwiftUI so the rules can be unit tested.
//

import Foundation

/// The ways to change an active goal.
enum GoalChangeOption: String, Identifiable {
    /// The same race on a new date or with a new goal time.
    case sameRace
    case newRace
    case fitness

    var id: String { rawValue }
}

struct YourGoalPresentation {

    let summary: GoalSummary
    let unit: UnitSystem

    // MARK: - Goal

    /// The week being trained, counted from 1.
    private var week: Int { min(summary.weeks_elapsed + 1, max(summary.totalWeeks, 1)) }

    /// "May 2 - Week 6 of 12", or only the week without a race.
    var cardCaption: String {
        let week = "Week \(week) of \(max(summary.totalWeeks, 1))"
        guard summary.isRace, let date = summary.goal_race_date else { return week }
        return "\(DateUtils.shortMonthDay(date)) - \(week)"
    }

    /// "May 2, 2027 - goal 3:45:00". Nil without a race.
    var subtitle: String? {
        guard summary.isRace, let date = summary.goal_race_date else { return nil }
        let day = DateUtils.longDate(date)
        return summary.goal_time_s.map { "\(day) - goal \(FormatUtils.raceTime($0))" } ?? day
    }

    struct Stat: Equatable {
        let value: String
        let label: String
    }

    var stats: [Stat] {
        [
            Stat(value: "\(week) of \(max(summary.totalWeeks, 1))", label: "Week"),
            Stat(value: FormatUtils.shortDistance(summary.distance_completed_m, unit: unit), label: "So far"),
            Stat(value: "\(summary.runs_completed)", label: summary.runs_completed == 1 ? "Run" : "Runs"),
        ]
    }

    // MARK: - Options

    var options: [GoalChangeOption] {
        summary.isRace && summary.goal_race_date != nil ? [.sameRace, .newRace, .fitness] : [.newRace, .fitness]
    }

    func title(for option: GoalChangeOption) -> String {
        switch option {
        case .sameRace: return "Move the date or goal time"
        case .newRace:  return "Train for a different race"
        case .fitness:  return summary.isRace ? "Build fitness instead" : "Start a new 8-week block"
        }
    }

    func message(for option: GoalChangeOption) -> String {
        switch option {
        case .sameRace:
            return "Same race. Your plan is rebuilt from today, and the weeks you have done still count."
        case .newRace:
            return "Pick a race and get a new plan." + pastPlansSentence
        case .fitness:
            return "An 8-week block with no race." + pastPlansSentence
        }
    }

    /// A goal without a run is not kept, so it isn't promised.
    private var pastPlansSentence: String {
        summary.runs_completed > 0 ? " This goal moves to past plans." : ""
    }

    /// The race form filled in with the current race. Nil without a race date.
    var sameRaceDraft: RaceGoalDraft? {
        guard summary.isRace, let date = summary.goal_race_date.flatMap({ DateUtils.parse($0) }) else { return nil }
        var draft = RaceGoalDraft(date: date, goalTimeS: summary.goal_time_s, name: summary.goalName,
                                  isSameRace: true)
        if let distance = summary.goal_race_distance_m {
            draft.distanceM = distance
            draft.isDistanceFixed = true
        }
        return draft
    }

    // MARK: - Ending

    /// "Your plan switches to easy running. Your 148 miles stay in past plans."
    /// A goal without a run is not kept, so its distance is left out.
    var endMessage: String {
        let switches = "Your plan switches to easy running."
        guard summary.runs_completed > 0, summary.distance_completed_m > 0 else { return switches }
        let number = FormatUtils.shortDistanceNumber(summary.distance_completed_m, unit: unit)
        let isOne = number == "1"
        let unitWord = unit == .metric ? "km" : (isOne ? "mile" : "miles")
        return "\(switches) Your \(number) \(unitWord) \(isOne ? "stays" : "stay") in past plans."
    }

    // MARK: - Requested Plan

    /// The goal row on the Plan tab: the goal, or the plan that is being built
    /// or waiting to be confirmed in its place.
    struct Row: Equatable {
        let title: String
        let caption: String
        /// The row opens a requested plan rather than the goal's options.
        let opensPlan: Bool
    }

    func row(status: NextPlanStatus?) -> Row {
        guard let status, status.isOpen else {
            return Row(title: summary.goalName, caption: cardCaption, opensPlan: false)
        }
        let plan = status.isSameRace ? "Your updated plan" : "Your next plan"
        return status.isReady
            ? Row(title: "\(plan) is ready", caption: "Review it before you switch", opensPlan: true)
            : Row(title: "\(plan) is being built", caption: "We'll let you know when it's ready", opensPlan: true)
    }
}
