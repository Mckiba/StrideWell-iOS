//
//  RouteLine.swift
//  Stridewell
//
//  The line of a route, measured in metres from its start: which part of it is
//  nearest, how high it is there and how much climbing is left.
//

import CoreLocation
import Foundation

/// A class so the screens can tell a changed line without comparing its points.
nonisolated final class RouteLine: Sendable, Equatable {

    /// Metres east and north of the line's first point.
    struct Point: Equatable, Sendable {
        var x: Double
        var y: Double

        func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }
    }

    struct Match: Equatable, Sendable {
        /// Metres from the start of the line.
        var along: Double
        /// Metres between the line and the point looked up.
        var distance: Double
    }

    let coordinates: [CLLocationCoordinate2D]
    /// Metres above sea level at even distances.
    let elevation: [Double]
    /// Metres, as the route says it.
    let length: Double
    /// Ends where it starts.
    let isLoop: Bool

    private let points: [Point]
    /// Distance from the start at each point; the last one is `length`.
    private let marks: [Double]
    /// Turns the bumps in `elevation` into the climb the route promises.
    private let climbScale: Double

    /// Metres between the two ends of a loop.
    private static let loopGap = 60.0

    static func == (lhs: RouteLine, rhs: RouteLine) -> Bool { lhs === rhs }

    /// Nil without a line to follow.
    convenience init?(coordinates: [CLLocationCoordinate2D], elevation: [Double], length: Double, climb: Double) {
        let raw = Self.rise(elevation)
        self.init(coordinates, elevation: elevation, length: length, climbScale: raw > 0 ? min(climb / raw, 1) : 0)
    }

    private init?(_ coordinates: [CLLocationCoordinate2D], elevation: [Double], length: Double, climbScale: Double) {
        guard let first = coordinates.first, coordinates.count > 1, length > 0 else { return nil }
        let points = coordinates.map { Self.project($0, from: first) }
        var marks = [0.0]
        for index in 1..<points.count {
            marks.append(marks[index - 1] + points[index].distance(to: points[index - 1]))
        }
        guard let drawn = marks.last, drawn > 0 else { return nil }
        self.coordinates = coordinates
        self.elevation = elevation
        self.length = length
        self.climbScale = climbScale
        self.points = points
        self.marks = marks.map { $0 * length / drawn }
        isLoop = length > 5 * Self.loopGap && points[points.count - 1].distance(to: points[0]) <= Self.loopGap
    }

    // MARK: - Places on the line

    func project(_ coordinate: CLLocationCoordinate2D) -> Point {
        Self.project(coordinate, from: coordinates[0])
    }

    var start: Point { points[0] }

    /// The nearest place on the whole line.
    func nearest(to here: Point) -> Match {
        best(to: here, in: 0...length) { $0.distance } ?? Match(along: 0, distance: here.distance(to: points[0]))
    }

    /// The best place on part of the line, by the caller's own measure. On a loop
    /// the range may run past either end.
    func best(to here: Point, in range: ClosedRange<Double>, cost: (Match) -> Double) -> Match? {
        var best: (match: Match, cost: Double)?
        for turn in isLoop ? [-length, 0, length] : [0] {
            for index in 1..<points.count {
                let from = marks[index - 1] + turn, to = marks[index] + turn
                guard to >= range.lowerBound, from <= range.upperBound, to > from else { continue }
                let a = points[index - 1], b = points[index]
                let dx = b.x - a.x, dy = b.y - a.y
                let square = dx * dx + dy * dy
                guard square > 0 else { continue }
                let low = max(0, (range.lowerBound - from) / (to - from))
                let high = min(1, (range.upperBound - from) / (to - from))
                let share = min(max(((here.x - a.x) * dx + (here.y - a.y) * dy) / square, low), high)
                let place = Point(x: a.x + dx * share, y: a.y + dy * share)
                let match = Match(along: from + (to - from) * share, distance: here.distance(to: place))
                let value = cost(match)
                if best == nil || value < best!.cost { best = (match, value) }
            }
        }
        return best?.match
    }

    func coordinate(at along: Double) -> CLLocationCoordinate2D {
        guard along > 0 else { return coordinates[0] }
        guard let next = marks.firstIndex(where: { $0 > along }) else { return coordinates[coordinates.count - 1] }
        let share = (along - marks[next - 1]) / (marks[next] - marks[next - 1])
        let a = coordinates[next - 1], b = coordinates[next]
        return CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * share,
                                      longitude: a.longitude + (b.longitude - a.longitude) * share)
    }

    // MARK: - Height

    func elevation(at along: Double) -> Double? {
        guard let last = elevation.last else { return nil }
        let place = min(max(along / length, 0), 1) * Double(elevation.count - 1)
        let index = Int(place)
        guard index + 1 < elevation.count else { return last }
        return elevation[index] + (elevation[index + 1] - elevation[index]) * (place - Double(index))
    }

    /// Metres of climbing from here to the end.
    func climb(from along: Double) -> Double {
        guard elevation.count > 1, let here = elevation(at: along) else { return 0 }
        let place = min(max(along / length, 0), 1) * Double(elevation.count - 1)
        return Self.rise([here] + elevation[min(Int(place) + 1, elevation.count)...]) * climbScale
    }

    private static func rise(_ heights: [Double]) -> Double {
        zip(heights, heights.dropFirst()).reduce(0) { $0 + max($1.1 - $1.0, 0) }
    }

    // MARK: - Other ways round

    func reversed() -> RouteLine {
        RouteLine(coordinates.reversed(), elevation: elevation.reversed(), length: length, climbScale: climbScale) ?? self
    }

    /// The same loop, starting and ending here.
    func starting(at along: Double) -> RouteLine {
        guard isLoop, along > 0, along < length, let next = marks.firstIndex(where: { $0 > along }) else { return self }
        let here = coordinate(at: along)
        let count = elevation.count
        let turned = count > 1 ? (0..<count).map { index in
            let place = along + length * Double(index) / Double(count - 1)
            return elevation(at: place > length ? place - length : place) ?? 0
        } : elevation
        return RouteLine([here] + coordinates[next...] + coordinates[..<next] + [here],
                         elevation: turned, length: length, climbScale: climbScale) ?? self
    }

    private static func project(_ coordinate: CLLocationCoordinate2D, from origin: CLLocationCoordinate2D) -> Point {
        let metres = 111_195.08
        return Point(x: (coordinate.longitude - origin.longitude) * metres * cos(origin.latitude * .pi / 180),
                     y: (coordinate.latitude - origin.latitude) * metres)
    }
}

extension PlannedRoute {
    var coordinates: [CLLocationCoordinate2D] { PolylineDecoder.decode(polyline) }

    var line: RouteLine? {
        RouteLine(coordinates: coordinates, elevation: elevation_m, length: distance_m, climb: climb_m)
    }
}
