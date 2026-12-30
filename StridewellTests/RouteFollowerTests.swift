//
//  RouteFollowerTests.swift
//  StridewellTests
//
//  Where the athlete is on a route: loops, either way round, joined partway or
//  cut short, and when they count as off it. Made-up routes near 47.68, -122.33.
//

import CoreLocation
import XCTest
@testable import Stridewell

@MainActor
final class RouteFollowerTests: XCTestCase {

    // MARK: - Made-up routes

    /// Metres east and north of a fixed point.
    private func at(_ x: Double, _ y: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: 47.68 + y / 111_195.08,
                               longitude: -122.33 + x / (111_195.08 * cos(47.68 * .pi / 180)))
    }

    private func line(_ corners: [(Double, Double)], elevation: [Double] = [10, 10], climb: Double = 0) -> RouteLine {
        let length = zip(corners, corners.dropFirst()).reduce(0) { $0 + hypot($1.1.0 - $1.0.0, $1.1.1 - $1.0.1) }
        return RouteLine(coordinates: corners.map { at($0.0, $0.1) }, elevation: elevation, length: length, climb: climb)!
    }

    /// 1 km on each side: 4 km round.
    private var square: RouteLine { line([(0, 0), (1000, 0), (1000, 1000), (0, 1000), (0, 0)]) }

    /// Runs past these places at 3 m/s with a reading every second.
    @discardableResult
    private func run(_ follower: inout RouteFollower, _ places: [(Double, Double)], from t: Double = 0,
                     noise: Double = 0) -> [RouteFollower.Event] {
        var events: [RouteFollower.Event] = [], time = t, step = 0
        for (a, b) in zip(places, places.dropFirst()) {
            let distance = hypot(b.0 - a.0, b.1 - a.1)
            for metre in stride(from: 0.0, through: distance, by: 3) {
                let share = metre / distance
                step += 1
                let x = a.0 + (b.0 - a.0) * share + noise * sin(Double(step) * 1.7)
                let y = a.1 + (b.1 - a.1) * share + noise * cos(Double(step) * 2.3)
                time += 1
                if let event = follower.add(at(x, y), accuracy: 8, t: time) { events.append(event) }
            }
        }
        return events
    }

    // MARK: - Following

    func testLoopFromStartToFinish() {
        var follower = RouteFollower(line: square)
        XCTAssertEqual(run(&follower, [(0, 0), (1000, 0)]), [.joined])
        XCTAssertEqual(follower.progress.left, 3000, accuracy: 10)
        XCTAssertEqual(run(&follower, [(1000, 0), (1000, 1000), (0, 1000)]), [])
        XCTAssertEqual(follower.progress.left, 1000, accuracy: 10)
        XCTAssertEqual(run(&follower, [(0, 1000), (0, 0)]), [.finished])
        XCTAssertEqual(follower.progress.left, 0)
        XCTAssertEqual(follower.phase, .finished)
    }

    func testNoisyPositionsStillFinishOnce() {
        var follower = RouteFollower(line: square)
        let events = run(&follower, [(0, 0), (1000, 0), (1000, 1000), (0, 1000), (0, 0), (0, 300)], noise: 12)
        XCTAssertEqual(events, [.joined, .finished])
    }

    func testLoopRunTheOtherWayRound() {
        var follower = RouteFollower(line: square)
        run(&follower, [(0, 0), (0, 50)])
        XCTAssertEqual(follower.progress.left, 4000, accuracy: 60)
        run(&follower, [(0, 50), (0, 500)])
        XCTAssertEqual(follower.progress.left, 3500, accuracy: 10)
        XCTAssertEqual(run(&follower, [(0, 500), (0, 1000), (1000, 1000), (1000, 0), (0, 0)]), [.finished])
    }

    func testTurningBackNearTheStartIsNotAFinish() {
        var follower = RouteFollower(line: square)
        XCTAssertEqual(run(&follower, [(0, 0), (300, 0), (0, 0), (300, 0)]), [.joined])
        XCTAssertEqual(follower.progress.left, 3700, accuracy: 40)
    }

    func testTurningForHomeCountsDownToTheStart() {
        var follower = RouteFollower(line: square)
        run(&follower, [(0, 0), (900, 0), (500, 0)])
        XCTAssertEqual(follower.progress.left, 500, accuracy: 10)
        XCTAssertEqual(run(&follower, [(500, 0), (0, 0)]), [.finished])
    }

    func testLoopJoinedPartwayEndsWhereItWasJoined() {
        var follower = RouteFollower(line: square)
        XCTAssertEqual(run(&follower, [(1300, 500), (1000, 500)]), [.joined])
        run(&follower, [(1000, 500), (1000, 1000)])
        XCTAssertEqual(follower.progress.left, 3500, accuracy: 60)
        XCTAssertEqual(run(&follower, [(1000, 1000), (0, 1000), (0, 0), (1000, 0), (1000, 500)]), [.finished])
    }

    func testJoiningJustBeforeTheStartOfALoop() {
        var follower = RouteFollower(line: square)
        run(&follower, [(0, 100), (0, 0), (500, 0)])
        XCTAssertEqual(follower.progress.left, 3500, accuracy: 10)
    }

    /// Out 800 m, round a 1 km block and back the same way.
    func testPartsRunInBothDirectionsAreKeptApart() {
        let route = line([(0, 0), (800, 0), (800, 250), (1050, 250), (1050, 0), (800, 0), (0, 0)])
        var follower = RouteFollower(line: route)
        run(&follower, [(0, 0), (700, 0)], noise: 6)
        XCTAssertEqual(follower.progress.left, route.length - 700, accuracy: 15)
        run(&follower, [(700, 0), (800, 0), (800, 250), (1050, 250), (1050, 0), (800, 0), (400, 0)], from: 300, noise: 6)
        XCTAssertEqual(follower.progress.left, 400, accuracy: 15)
        XCTAssertEqual(run(&follower, [(400, 0), (0, 0)], from: 1100, noise: 6), [.finished])
    }

    /// A 200 m spur has to be run to its end and back.
    func testDeadEndInTheMiddle() {
        let route = line([(0, 0), (1000, 0), (1000, -200), (1000, 0), (2000, 0), (2000, 900), (0, 900), (0, 0)])
        var follower = RouteFollower(line: route)
        run(&follower, [(0, 0), (1000, 0), (1000, -190), (1000, 0), (1200, 0)], noise: 5)
        XCTAssertEqual(follower.progress.left, route.length - 1600, accuracy: 20)
    }

    func testShortcutMovesOnToTheNextPart() {
        var follower = RouteFollower(line: square)
        let events = run(&follower, [(0, 0), (500, 0), (500, 1000), (0, 1000)])
        XCTAssertEqual(events, [.joined, .leftRoute, .returned])
        XCTAssertEqual(follower.progress.left, 1000, accuracy: 15)
        XCTAssertEqual(run(&follower, [(0, 1000), (0, 0)], from: 800), [.finished])
    }

    /// A one-way route can't be turned round: its end is where the run started.
    func testWayBackKeepsItsDirection() {
        let route = line([(0, 0), (1000, 0), (1000, 1500)])
        var follower = RouteFollower(line: route)
        run(&follower, [(0, 0), (600, 0), (300, 0)])
        XCTAssertEqual(follower.progress.left, 2200, accuracy: 10)
        XCTAssertEqual(run(&follower, [(300, 0), (1000, 0), (1000, 1500)], from: 400), [.finished])
    }

    // MARK: - Off route

    func testLeavingAndComingBack() {
        var follower = RouteFollower(line: square)
        run(&follower, [(0, 0), (500, 0)])
        XCTAssertEqual(run(&follower, [(500, 0), (500, -45)], from: 200), [])
        XCTAssertEqual(run(&follower, [(500, -45), (500, -100)], from: 220), [.leftRoute])
        guard case .offRoute(let distance) = follower.phase else { return XCTFail("Not off the route") }
        XCTAssertEqual(distance, 99, accuracy: 3)
        XCTAssertEqual(follower.progress.left, 3500, accuracy: 10)
        XCTAssertEqual(run(&follower, [(500, -100), (500, 0)], from: 300), [.returned])
        XCTAssertEqual(follower.phase, .following)
    }

    func testAJumpInTheReadingsIsNotOffRoute() {
        var follower = RouteFollower(line: square)
        run(&follower, [(0, 0), (500, 0)])
        for second in 1...4 { XCTAssertNil(follower.add(at(500, -200), accuracy: 10, t: 300 + Double(second))) }
        XCTAssertNil(follower.add(at(503, 0), accuracy: 10, t: 305))
        XCTAssertEqual(follower.phase, .following)
    }

    func testUnsureReadingsAreIgnored() {
        var follower = RouteFollower(line: square)
        run(&follower, [(0, 0), (500, 0)])
        for second in 1...60 { XCTAssertNil(follower.add(at(500, -200), accuracy: 45, t: 300 + Double(second))) }
        XCTAssertEqual(follower.phase, .following)
    }

    // MARK: - Before the route

    func testTheWayToTheStart() {
        var follower = RouteFollower(line: square)
        run(&follower, [(-600, 0), (-300, 0)])
        guard case .toStart(let distance, let direction) = follower.phase else { return XCTFail("Joined too early") }
        XCTAssertEqual(distance, 300, accuracy: 5)
        XCTAssertEqual(direction, 90, accuracy: 1)
        XCTAssertEqual(follower.progress.heading ?? 0, 90, accuracy: 1)
        XCTAssertEqual(follower.progress.left, 4000, accuracy: 1)
    }

    // MARK: - Climb

    func testClimbLeftFollowsTheRoute() {
        // Up 40 m on the first side, down on the third.
        let route = line([(0, 0), (1000, 0), (1000, 1000), (0, 1000), (0, 0)], elevation: [10, 50, 50, 10, 10], climb: 36)
        XCTAssertEqual(route.climb(from: 0), 36, accuracy: 0.01)
        XCTAssertEqual(route.climb(from: 500), 18, accuracy: 0.01)
        XCTAssertEqual(route.climb(from: 1500), 0)
        XCTAssertEqual(route.elevation(at: 500) ?? 0, 30, accuracy: 0.01)
        XCTAssertEqual(route.reversed().climb(from: 1500), 18, accuracy: 0.01)
        let turned = route.starting(at: 2000)
        XCTAssertEqual(turned.elevation.first ?? 0, 50, accuracy: 0.01)
        XCTAssertEqual(turned.climb(from: 0), 36, accuracy: 0.01)
        XCTAssertEqual(turned.length, route.length)
    }

    // MARK: - Under a finger on the elevation graph

    func testPlacesAlongTheRoute() {
        func check(_ along: Double, _ x: Double, _ y: Double, line: UInt = #line) {
            let place = square.coordinate(at: along), expected = at(x, y)
            XCTAssertEqual(place.latitude, expected.latitude, accuracy: 1e-6, line: line)
            XCTAssertEqual(place.longitude, expected.longitude, accuracy: 1e-6, line: line)
        }
        check(0, 0, 0)
        check(250, 250, 0)
        check(1000, 1000, 0)
        check(1600, 1000, 600)
        check(3500, 0, 500)
        check(4000, 0, 0)
        check(-50, 0, 0)
        check(4300, 0, 0)
    }

    /// The route may say it is a little longer than its line, and the graph goes by the route.
    func testPlacesGoByTheLengthOfTheRoute() {
        let route = RouteLine(coordinates: [at(0, 0), at(900, 0)], elevation: [10, 30], length: 1000, climb: 20)!
        XCTAssertEqual(route.coordinate(at: 500).longitude, at(450, 0).longitude, accuracy: 1e-6)
        XCTAssertEqual(route.elevation(at: 500) ?? 0, 20, accuracy: 0.01)
    }

    func testHeightAtAPlaceInWords() {
        let route = line([(0, 0), (4000, 0)], elevation: [50, 64])
        XCTAssertEqual(RunFormat(unit: .imperial).height(on: route, at: 2000), "187 ft at 1.24 mi")
        XCTAssertEqual(RunFormat(unit: .metric).height(on: route, at: 4000), "64 m at 4.00 km")
        XCTAssertNil(RunFormat(unit: .metric).height(on: line([(0, 0), (4000, 0)], elevation: []), at: 4000))
    }

    func testALineNeedsTwoPlaces() {
        XCTAssertNil(RouteLine(coordinates: [at(0, 0)], elevation: [], length: 100, climb: 0))
        XCTAssertNil(RouteLine(coordinates: [at(0, 0), at(0, 0)], elevation: [], length: 100, climb: 0))
    }
}
