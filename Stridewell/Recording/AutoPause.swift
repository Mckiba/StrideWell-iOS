//
//  AutoPause.swift
//  Stridewell
//
//  Notices from GPS when the athlete stops and when they set off again. It makes
//  no system calls, so a recording can be replayed.
//

import Foundation

nonisolated struct AutoPause: Sendable {

    enum Limits {
        /// Metres per second. Slower than this is standing.
        static let stopSpeed = 0.5
        /// Seconds of standing before the run pauses.
        static let stopTime = 3.0
        /// Metres per second. At least this is moving.
        static let goSpeed = 0.8
        /// Moving fixes in a row before the run carries on.
        static let goFixes = 2
        /// Metres away from the stop that count as moving at any speed.
        static let leftBehind = 15.0
        /// Seconds without a fix after which the ones before it say nothing.
        static let gap = 5.0
    }

    enum Change: Equatable {
        /// Standing since `at`, a few seconds ago.
        case stopped(at: Double)
        /// Moving again, with the fixes since they set off.
        case moving([LocationFix])
    }

    /// Where they stand; nil while moving.
    private var stop: LocationFix?
    /// Standing before setting off doesn't pause a run.
    private var hasMoved = false
    private var stillSince: Double?
    private var moving: [LocationFix] = []
    private var latest: Double?

    mutating func add(_ fix: LocationFix) -> Change? {
        guard fix.accuracy >= 0, fix.accuracy <= RunTracker.Limits.accuracy else { return nil }
        if let latest, fix.t - latest > Limits.gap {
            stillSince = nil
            moving = []
        }
        latest = fix.t
        if let stop { return whileStopped(at: stop, fix) }
        return whileMoving(fix)
    }

    private mutating func whileMoving(_ fix: LocationFix) -> Change? {
        if fix.speed >= Limits.goSpeed { hasMoved = true }
        // A negative speed is an unknown one.
        guard fix.speed >= 0, fix.speed < Limits.stopSpeed else {
            stillSince = nil
            return nil
        }
        let since = stillSince ?? fix.t
        stillSince = since
        guard hasMoved, fix.t - since >= Limits.stopTime else { return nil }
        stop = fix
        moving = []
        return .stopped(at: since)
    }

    private mutating func whileStopped(at stop: LocationFix, _ fix: LocationFix) -> Change? {
        let distance = RunTracker.metres(stop.latitude, stop.longitude, fix.latitude, fix.longitude)
        if fix.speed >= Limits.goSpeed { moving.append(fix) } else { moving = [] }

        let hasLeft = distance >= max(Limits.leftBehind, fix.accuracy * 1.5)
        let isMoving = moving.count >= Limits.goFixes && distance >= RunTracker.shortestStep(fix.accuracy)
        guard hasLeft || isMoving else { return nil }
        let fixes = moving.isEmpty ? [fix] : moving
        self = AutoPause()
        hasMoved = true
        latest = fix.t
        return .moving(fixes)
    }
}
