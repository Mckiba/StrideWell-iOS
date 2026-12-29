//
//  RouteFollower.swift
//  Stridewell
//
//  Works out where the athlete is on their route from one position to the next:
//  still on the way to it, following it, off it or finished.
//

import CoreLocation
import Foundation

nonisolated struct RouteProgress: Equatable, Sendable {

    enum Phase: Equatable, Sendable {
        /// Not on the route yet. The direction is in degrees from north.
        case toStart(distance: Double, direction: Double)
        case following
        /// Metres from the nearest part of the route.
        case offRoute(distance: Double)
        case finished
    }

    var phase: Phase
    /// Metres along the line. Never less than zero.
    var along: Double
    /// Metres to the end of the line.
    var left: Double
    var climbLeft: Double
    /// Degrees from north; nil until the athlete has moved.
    var heading: Double?

    var isOffRoute: Bool {
        if case .offRoute = phase { return true }
        return false
    }
}

nonisolated struct RouteFollower: Sendable {

    enum Event: Equatable, Sendable {
        case joined
        case leftRoute
        case returned
        case finished
    }

    /// Metres and seconds.
    enum Limits {
        /// AllTrails warns at the same distance.
        static let offRoute = 50.0
        /// Closer than the limit, so standing at its edge doesn't switch back and forth.
        static let backOnRoute = 35.0
        static let offRouteAfter = 5.0
        /// Readings less sure than this say nothing about being on a street.
        static let accuracy = 30.0
        /// How far around the last place the next one is looked for.
        static let behind = 150.0
        static let ahead = 300.0
        /// How much nearer another part of the line must be before jumping to it.
        static let jump = 25.0
        static let jumpAfter = 3
        /// Running this far back along a loop means running it the other way round.
        static let turnedRound = 100.0
        static let finish = 25.0
    }

    /// Changes when a loop is joined partway or run the other way round.
    private(set) var line: RouteLine
    private(set) var phase: RouteProgress.Phase
    private(set) var heading: Double?

    /// Metres from the start. On a loop it is below zero just before the start.
    private var along = 0.0
    /// The furthest since the athlete last turned round.
    private var furthest = 0.0
    /// Ground covered on the route in either direction.
    private var covered = 0.0
    private var coveredMark = 0.0
    private var nearCount = 0
    private var jumpCount = 0
    private var offSince: Double?
    private var headingFrom: RouteLine.Point?

    init(line: RouteLine) {
        self.line = line
        phase = .toStart(distance: 0, direction: 0)
    }

    var progress: RouteProgress {
        let along = max(along, 0)
        return RouteProgress(
            phase: phase,
            along: phase == .finished ? line.length : along,
            left: phase == .finished ? 0 : max(line.length - along, 0),
            climbLeft: phase == .finished ? 0 : line.climb(from: along),
            heading: heading
        )
    }

    mutating func add(_ coordinate: CLLocationCoordinate2D, accuracy: Double, t: Double) -> Event? {
        guard phase != .finished, accuracy >= 0, accuracy <= Limits.accuracy else { return nil }
        let here = line.project(coordinate)
        updateHeading(here)
        let nearest = line.nearest(to: here)

        if case .toStart = phase { return approach(here, nearest) }

        if nearest.distance > Limits.offRoute {
            let since = offSince ?? t
            offSince = since
            guard phase.isOff || t - since >= Limits.offRouteAfter else { return nil }
            let event = phase.isOff ? nil : Event.leftRoute
            phase = .offRoute(distance: nearest.distance)
            return event
        }

        offSince = nil
        var event: Event?
        if phase.isOff {
            guard nearest.distance <= Limits.backOnRoute else {
                phase = .offRoute(distance: nearest.distance)
                return nil
            }
            phase = .following
            event = .returned
        }
        advance(here, nearest)
        if isAtEnd {
            phase = .finished
            return .finished
        }
        return event
    }

    // MARK: - Getting to the route

    private mutating func approach(_ here: RouteLine.Point, _ nearest: RouteLine.Match) -> Event? {
        let start = line.start
        phase = .toStart(distance: here.distance(to: start), direction: Self.bearing(from: here, to: start))
        nearCount = nearest.distance <= Limits.offRoute ? nearCount + 1 : 0
        guard nearCount >= 2 else { return nil }

        // Where the line passes twice, the athlete is at the earlier one.
        let place = line.best(to: here, in: 0...line.length) { match in
            match.distance <= nearest.distance + 15 ? match.along : .infinity
        }
        along = place?.along ?? 0
        if line.isLoop {
            if along > line.length - Limits.behind {
                along -= line.length
            } else if along > Limits.behind {
                // Joined partway round: the loop ends where it was joined.
                line = line.starting(at: along)
                headingFrom = nil
                along = 0
            }
        }
        furthest = along
        coveredMark = along
        phase = .following
        return .joined
    }

    // MARK: - Along the route

    private mutating func advance(_ here: RouteLine.Point, _ nearest: RouteLine.Match) {
        let last = along
        // Going on is likelier than going back, which decides between the two
        // sides of an out-and-back.
        let close = line.best(to: here, in: (last - Limits.behind)...(last + Limits.ahead)) { match in
            match.distance + 0.1 * max(last - match.along, 0) + 0.02 * max(match.along - last, 0)
        }
        if let close, close.distance <= nearest.distance + Limits.jump {
            jumpCount = 0
            move(to: close.along)
        } else {
            jumpCount += 1
            guard jumpCount >= Limits.jumpAfter else { return }
            jumpCount = 0
            // A shortcut: the next part of the line that passes here.
            let length = line.length
            let next = line.best(to: here, in: 0...length) { match in
                guard match.distance <= nearest.distance + 15 else { return .infinity }
                return match.along >= last ? match.along - last : length + last - match.along
            }
            along = next?.along ?? nearest.along
            furthest = along
            coveredMark = along
        }
    }

    private mutating func move(to place: Double) {
        along = place
        // Small steps are mostly GPS noise.
        if abs(along - coveredMark) >= 10 {
            covered += abs(along - coveredMark)
            coveredMark = along
        }
        furthest = max(furthest, along)
        guard line.isLoop else { return }

        if furthest - along >= Limits.turnedRound {
            line = line.reversed()
            headingFrom = nil
            along = line.length - along
            if along > line.length { along -= line.length }
            furthest = along
            coveredMark = along
        } else if along >= line.length - Limits.finish, !hasCoveredEnough {
            // Past the start without having been round.
            along -= line.length
            furthest = along
            coveredMark = along
        }
    }

    private var isAtEnd: Bool { along >= line.length - Limits.finish && hasCoveredEnough }

    /// Being at the end of a loop means nothing at its start.
    private var hasCoveredEnough: Bool {
        covered >= (line.isLoop ? line.length * 0.3 : min(line.length * 0.3, 50))
    }

    // MARK: - Direction

    private mutating func updateHeading(_ here: RouteLine.Point) {
        guard let from = headingFrom else {
            headingFrom = here
            return
        }
        guard from.distance(to: here) >= 10 else { return }
        heading = Self.bearing(from: from, to: here)
        headingFrom = here
    }

    private static func bearing(from: RouteLine.Point, to: RouteLine.Point) -> Double {
        let degrees = atan2(to.x - from.x, to.y - from.y) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }
}

private nonisolated extension RouteProgress.Phase {
    var isOff: Bool {
        if case .offRoute = self { return true }
        return false
    }
}
