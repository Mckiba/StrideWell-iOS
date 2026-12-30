//
//  RouteWish.swift
//  Stridewell
//
//  What kind of route to look for and from where: the workout or goal, until
//  the athlete chooses something else.
//

import CoreLocation

struct RouteWish: Equatable {
    let workout: RunWorkout?
    let goal: RunGoal?
    /// Metres, once the athlete has picked a length.
    var length: Double?
    /// Nil leaves these to the workout.
    var terrain: RouteTerrain?
    var surface: RouteSurface?

    /// Nil when nothing says how long the run is.
    var target: RunGoal? {
        length.map { RunGoal(kind: .distance, value: $0) } ?? workoutTarget ?? goal
    }

    /// The length is the workout's own.
    var isForWorkout: Bool { length == nil && workoutTarget != nil }

    private var workoutTarget: RunGoal? {
        if let distance = workout?.distance, distance > 0 { return RunGoal(kind: .distance, value: distance) }
        if let duration = workout?.duration, duration > 0 { return RunGoal(kind: .time, value: duration) }
        return nil
    }

    func request(from origin: RouteOrigin?) -> SuggestRoutesRequest? {
        guard let target, let origin else { return nil }
        return SuggestRoutesRequest(start: .init(origin.coordinate), target: target, workout_type: workout?.type,
                                    terrain: terrain, surface: surface)
    }
}

/// Where the loops start.
struct RouteOrigin: Equatable {
    enum Kind: Equatable {
        case here
        case place(String)
        /// The middle of the map after the athlete moved it.
        case area
    }

    let kind: Kind
    let coordinate: CLLocationCoordinate2D

    /// "near you", "near Ravenna Park".
    var words: String {
        switch kind {
        case .here:            return "near you"
        case .place(let name): return "near \(name)"
        case .area:            return "in this area"
        }
    }

    static func == (lhs: RouteOrigin, rhs: RouteOrigin) -> Bool {
        lhs.kind == rhs.kind && lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
    }
}
