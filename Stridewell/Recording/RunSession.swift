//
//  RunSession.swift
//  Stridewell
//
//  What a recording is for: its sport, the workout it was started from or the
//  goal it was given, and the target that follows from them.
//

import Foundation

// MARK: - Sport

nonisolated enum RecordedSport: String, Codable, CaseIterable, Identifiable, Sendable {
    case run
    case trailRun = "trail_run"
    case walk

    var id: String { rawValue }

    var label: String {
        switch self {
        case .run:      return "Run"
        case .trailRun: return "Trail Run"
        case .walk:     return "Walk"
        }
    }

    var symbol: String {
        switch self {
        case .run:      return "figure.run"
        case .trailRun: return "figure.hiking"
        case .walk:     return "figure.walk"
        }
    }

    /// "run" or "walk", for sentences about the recording.
    var noun: String { self == .walk ? "walk" : "run" }
}

// MARK: - Goal

/// A distance in metres or a time in seconds, set by hand before a run.
nonisolated struct RunGoal: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case distance
        case time
    }

    let kind: Kind
    let value: Double
}

// MARK: - Workout

/// The planned workout a run was started from, copied so the recording still
/// knows its target after the plan changes or the app restarts.
nonisolated struct RunWorkout: Codable, Equatable, Sendable {
    struct PaceRange: Codable, Equatable, Sendable {
        let min: Double
        let max: Double
    }

    let planDate: String
    let label: String
    let type: String
    let distance: Double?
    let duration: Double?
    /// Seconds per kilometre, fastest first.
    let paceRange: PaceRange?
    /// True on race day, when the pace follows from the athlete's goal time.
    var isGoalPace: Bool?
}

// MARK: - Session

nonisolated struct RunSession: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let userId: String
    let startedAt: Date
    let timezone: String
    let sport: RecordedSport
    let workout: RunWorkout?
    let goal: RunGoal?
    /// Metres per automatic lap.
    let lapLength: Double

    /// What the run counts down to: a distance if there is one, otherwise a time.
    var target: RunGoal? {
        guard let workout else { return goal }
        if let distance = workout.distance, distance > 0 {
            return RunGoal(kind: .distance, value: distance)
        }
        if let duration = workout.duration, duration > 0 {
            return RunGoal(kind: .time, value: duration)
        }
        return nil
    }

    /// Nil without a planned pace to keep to.
    var paceTarget: PaceTarget? { sport == .walk ? nil : workout?.paceTarget }

    var title: String { workout?.label ?? sport.label }
}
