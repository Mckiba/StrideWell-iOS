//
//  RouteModels.swift
//  Stridewell
//
//  Routes to run: asking for suggestions, and the ones the athlete saved.
//

import CoreLocation
import Foundation

/// A suggested or saved route. The app gives a suggestion its id when it
/// arrives, and saving it keeps that id.
nonisolated struct PlannedRoute: Codable, Equatable, Identifiable, Sendable {
    let id: String
    var name: String
    let description: String
    /// "Seattle, Washington".
    var place: String?
    let distance_m: Double
    let climb_m: Double
    let duration_s: Double
    let polyline: String
    /// Metres above sea level at even distances from the start to the finish.
    let elevation_m: [Double]
    /// Missing until the route is saved.
    var created_at: String?
}

nonisolated enum RouteTerrain: String, Codable, CaseIterable, Identifiable, Sendable {
    case flat, rolling, hilly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .flat:    return "Flat"
        case .rolling: return "Rolling"
        case .hilly:   return "Hilly"
        }
    }
}

nonisolated enum RouteSurface: String, Codable, CaseIterable, Identifiable, Sendable {
    case any, paved, trails

    var id: String { rawValue }

    var label: String {
        switch self {
        case .any:    return "Any surface"
        case .paved:  return "Paved"
        case .trails: return "Trails"
        }
    }
}

// MARK: - Suggestions

/// POST /routes/suggest
nonisolated struct SuggestRoutesRequest: Codable, Equatable, Sendable {

    struct Place: Codable, Equatable, Sendable {
        let lat: Double
        let lng: Double

        init(_ coordinate: CLLocationCoordinate2D) {
            lat = coordinate.latitude
            lng = coordinate.longitude
        }

        var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }
    }

    /// During a run: where it started, and the ground covered since.
    struct ReturnTo: Codable, Equatable, Sendable {
        let lat: Double
        let lng: Double
        let covered: [[Double]]
    }

    let start: Place
    let target: RunGoal
    /// Chooses the terrain and surface when they are missing.
    var workout_type: String?
    var terrain: RouteTerrain?
    var surface: RouteSurface?
    var return_to: ReturnTo?
}

nonisolated struct RouteSuggestions: Decodable, Sendable {

    enum Status: String, Decodable, Sendable {
        case pending, found, none, failed, replaced
        case shortestWayBack = "shortest_way_back"
        case outsideMap = "outside_map"
    }

    struct Route: Decodable, Sendable {
        let name: String
        let description: String
        let distance_m: Double
        let climb_m: Double
        let duration_s: Double
        let polyline: String
        let elevation_m: [Double]
    }

    let id: String
    let status: Status
    let routes: [Route]
    /// Where suggested routes work, for a place outside the map.
    let message: String?
    /// What the search uses; only in the first answer.
    let terrain: RouteTerrain?
    let surface: RouteSurface?
}

// MARK: - Saved routes

nonisolated struct SavedRoutesResponse: Decodable, Sendable {
    let routes: [PlannedRoute]
}

nonisolated struct SavedRouteResponse: Decodable, Sendable {
    let route: PlannedRoute
}

/// POST /routes
nonisolated struct SaveRouteRequest: Encodable, Sendable {
    let id: String
    let name: String
    let description: String
    let place: String?
    let distance_m: Double
    let climb_m: Double
    let duration_s: Double
    let polyline: String
    let elevation_m: [Double]

    init(_ route: PlannedRoute) {
        id = route.id
        name = route.name
        description = route.description
        place = route.place
        distance_m = route.distance_m
        climb_m = route.climb_m
        duration_s = route.duration_s
        polyline = route.polyline
        elevation_m = route.elevation_m
    }
}

nonisolated extension PlannedRoute {
    init(_ route: RouteSuggestions.Route) {
        self.init(id: UUID().uuidString.lowercased(), name: route.name, description: route.description,
                  distance_m: route.distance_m, climb_m: route.climb_m, duration_s: route.duration_s,
                  polyline: route.polyline, elevation_m: route.elevation_m)
    }
}
