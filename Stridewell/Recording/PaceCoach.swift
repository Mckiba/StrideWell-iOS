//
//  PaceCoach.swift
//  Stridewell
//
//  Compares the pace of a run with its plan. Its margins keep the answer from
//  flickering.
//

import Foundation

/// The pace a run is held to, in seconds per kilometre.
nonisolated struct PaceTarget: Equatable, Sendable {
    let fastest: Double
    let slowest: Double
    /// Only on race day. On other days slower is fine.
    let isRace: Bool
}

nonisolated extension RunWorkout {

    /// Nil when one pace doesn't fit the whole run, as with intervals and hills,
    /// and on race day without a goal time.
    var paceTarget: PaceTarget? {
        guard let paceRange, paceRange.min > 0 else { return nil }
        switch type {
        case "easy", "recovery", "long_run", "tempo":
            return PaceTarget(fastest: paceRange.min, slowest: paceRange.max, isRace: false)
        case "race" where isGoalPace == true:
            return PaceTarget(fastest: paceRange.min, slowest: paceRange.max, isRace: true)
        default:
            return nil
        }
    }
}

nonisolated struct PaceCoach: Equatable, Sendable {

    enum Advice: Equatable, Sendable {
        case onPace
        case easeOff
        case pickItUp
        /// Slower than planned on a day when that is fine.
        case slower
    }

    enum Limits {
        /// Seconds of moving before the first advice.
        static let quiet = 180.0
        /// Seconds of running that the pace is averaged over.
        static let window = 45.0
        static let shortestWindow = 30.0
        /// How far outside the plan the pace may go before anything is said.
        static let slack = 0.03
    }

    let target: PaceTarget
    /// Nil during the first minutes and while the pace is unknown.
    private(set) var advice: Advice?

    init(target: PaceTarget) {
        self.target = target
    }

    mutating func update(pace: Double?, moving: Double) {
        guard let pace, moving >= Limits.quiet else {
            advice = nil
            return
        }
        let tooSlow: Advice = target.isRace ? .pickItUp : .slower
        // Once outside, the pace has to come all the way back.
        let fastest = target.fastest * (advice == .easeOff ? 1 : 1 - Limits.slack)
        let slowest = target.slowest * (advice == tooSlow ? 1 : 1 + Limits.slack)
        advice = pace < fastest ? .easeOff : pace > slowest ? tooSlow : .onPace
    }
}
