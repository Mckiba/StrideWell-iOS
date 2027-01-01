//
//  RoutesStoreTests.swift
//  StridewellTests
//
//  Searching for routes, the saved ones kept on the phone, and how it is worded.
//

import CoreLocation
import XCTest
@testable import Stridewell

@MainActor
final class RoutesStoreTests: XCTestCase {

    private var files: RouteFiles!

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
        files = RouteFiles(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }

    override func tearDown() {
        StubURLProtocol.reset()
        try? FileManager.default.removeItem(at: files.directory)
        super.tearDown()
    }

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2
    /// simulator, so stores made here stay alive for the whole run.
    private static var kept: [AnyObject] = []

    private func makeStore() -> RoutesStore {
        let store = RoutesStore(files: files)
        Self.kept.append(store)
        return store
    }

    private func makeClient() -> APIClient {
        APIClient(tokenProvider: { nil }, onUnauthorized: {}, baseURL: URL(string: "http://stub.local")!,
                  session: StubURLProtocol.makeSession())
    }

    private let request = SuggestRoutesRequest(
        start: .init(CLLocationCoordinate2D(latitude: 47.68, longitude: -122.33)),
        target: RunGoal(kind: .distance, value: 9656), workout_type: "long_run"
    )

    private static func suggested(_ name: String) -> String {
        """
        {"name":"\(name)","description":"Mostly paved","distance_m":9500,"climb_m":32,"duration_s":3200,
         "polyline":"_ibE_seK_seK_seK","elevation_m":[10,12]}
        """
    }

    private static func saved(_ id: String) -> String {
        """
        {"id":"\(id)","name":"Lake","description":"","place":"Seattle, Washington","distance_m":4500,"climb_m":8,
         "duration_s":1500,"polyline":"_ibE_seK_seK_seK","elevation_m":[10,12],"created_at":"2026-12-29T17:00:00.000Z"}
        """
    }

    private func search(_ answers: [StubURLProtocol.Response], terrain: String = "rolling") async -> RoutesStore {
        var left = answers
        StubURLProtocol.handler = { request in
            request.httpMethod == "POST"
                ? .status(202, body: #"{"id":"s1","status":"pending","routes":[],"terrain":"\#(terrain)","surface":"any"}"#)
                : left.count > 1 ? left.removeFirst() : left[0]
        }
        let store = makeStore()
        await store.suggest(request, apiClient: makeClient(), wait: .milliseconds(1))
        return store
    }

    private func answer(_ status: String, _ routes: [String] = []) -> StubURLProtocol.Response {
        .status(200, body: "{\"id\":\"s1\",\"status\":\"\(status)\",\"routes\":[\(routes.joined(separator: ","))]}")
    }

    // MARK: - Searching

    func testRoutesArriveOnceTheSearchIsDone() async {
        let store = await search([answer("pending"), answer("pending"), answer("found", [Self.suggested("A"), Self.suggested("B")])])
        XCTAssertEqual(store.search.routes.map(\.name), ["A", "B"])
        XCTAssertEqual(store.terrain, .rolling)
        XCTAssertEqual(store.surface, .any)
        XCTAssertEqual(Set(store.search.routes.map(\.id)).count, 2)
        XCTAssertEqual(StubURLProtocol.paths().count, 4)
    }

    func testEveryOtherOutcome() async {
        let none = await search([answer("none")]), outside = await search([answer("outside_map")])
        XCTAssertEqual(none.search, .none)
        XCTAssertEqual(outside.search, .outsideMap(nil))
        let failed = await search([answer("failed")]), replaced = await search([answer("replaced")])
        XCTAssertEqual(failed.search, .failed(nil))
        XCTAssertEqual(replaced.search, .failed(nil))
        let back = await search([answer("shortest_way_back", [Self.suggested("Straight back")])])
        guard case .shortestWayBack(let route) = back.search else { return XCTFail("\(back.search)") }
        XCTAssertEqual(route.name, "Straight back")
    }

    func testOutsideTheMapSaysWhereRoutesWork() async {
        let says = "Suggested routes work in Idaho, Oregon, and Washington for now."
        let store = await search([.status(200, body: #"{"id":"s1","status":"outside_map","routes":[],"message":"\#(says)"}"#)])
        XCTAssertEqual(store.search, .outsideMap(says))
        XCTAssertEqual(RouteMessage.outsideMap(says) {}.message, "\(says) Your saved routes still work anywhere.")
        XCTAssertEqual(RouteMessage.outsideMap(nil) {}.message,
                       "Suggested routes don't cover this place yet. Your saved routes still work anywhere.")
    }

    func testOneLostAnswerDoesNotEndTheSearch() async {
        let store = await search([answer("pending"), .failure(.timedOut), answer("found", [Self.suggested("A")])])
        XCTAssertEqual(store.search.routes.count, 1)
    }

    func testARefusedRequestSaysWhy() async {
        StubURLProtocol.handler = { _ in .status(400, body: #"{"error":"Too far from the start"}"#) }
        let store = makeStore()
        await store.suggest(request, apiClient: makeClient())
        XCTAssertEqual(store.search, .failed("Too far from the start"))
    }

    func testANewSearchTakesOverFromTheLast() async {
        StubURLProtocol.handler = { request in
            if request.httpMethod == "POST" {
                return .status(202, body: #"{"id":"s1","status":"pending","routes":[],"terrain":"flat","surface":"any"}"#)
            }
            return .status(200, body: #"{"id":"s1","status":"pending","routes":[]}"#)
        }
        let store = makeStore(), client = makeClient()
        let first = Task { await store.suggest(request, apiClient: client, wait: .milliseconds(20)) }
        try? await Task.sleep(for: .milliseconds(100))
        var shorter = request
        shorter.terrain = .hilly
        StubURLProtocol.handler = { request in
            request.httpMethod == "POST"
                ? .status(202, body: #"{"id":"s2","status":"pending","routes":[],"terrain":"hilly","surface":"any"}"#)
                : .status(200, body: "{\"id\":\"s2\",\"status\":\"found\",\"routes\":[\(Self.suggested("Hills"))]}")
        }
        first.cancel()
        await store.suggest(shorter, apiClient: client, wait: .milliseconds(1))
        await first.value
        XCTAssertEqual(store.search.routes.map(\.name), ["Hills"])
        XCTAssertEqual(store.request, shorter)
    }

    func testTheRequestIsWhatTheBackendReads() throws {
        var request = request
        request.return_to = .init(lat: 47.7, lng: -122.3, covered: [[47.7, -122.3]])
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? NSDictionary
        XCTAssertEqual(json, [
            "start": ["lat": 47.68, "lng": -122.33], "target": ["kind": "distance", "value": 9656],
            "workout_type": "long_run", "return_to": ["lat": 47.7, "lng": -122.3, "covered": [[47.7, -122.3]]]
        ])
    }

    // MARK: - Saved

    func testSavedRoutesAreKeptOnThePhone() async {
        StubURLProtocol.handler = { _ in .status(200, body: "{\"routes\":[\(Self.saved("r1"))]}") }
        let store = makeStore()
        await store.loadSaved(userId: "ann", apiClient: makeClient())
        XCTAssertEqual(store.saved.map(\.id), ["r1"])

        StubURLProtocol.handler = { _ in .failure(.notConnectedToInternet) }
        let offline = makeStore()
        await offline.loadSaved(userId: "ann", apiClient: makeClient())
        XCTAssertEqual(offline.saved, store.saved)
        XCTAssertTrue(offline.hasLoadedSaved)

        let someoneElse = makeStore()
        await someoneElse.loadSaved(userId: "bob", apiClient: makeClient())
        XCTAssertTrue(someoneElse.saved.isEmpty)
        XCTAssertFalse(someoneElse.hasLoadedSaved)

        offline.reset(userId: "ann")
        XCTAssertNil(files.routes(for: "ann"))
        XCTAssertTrue(offline.saved.isEmpty)
    }

    func testSavingAndRemoving() async {
        StubURLProtocol.handler = { request in
            switch request.httpMethod {
            case "POST":   return .status(201, body: "{\"route\":\(Self.saved("r2"))}")
            case "DELETE": return .status(204, body: "")
            default:       return .status(200, body: "{\"routes\":[\(Self.saved("r1"))]}")
            }
        }
        let store = makeStore(), client = makeClient()
        await store.loadSaved(userId: "ann", apiClient: client)
        let new = PlannedRoute(id: "r2", name: "Lake", description: "", distance_m: 4500, climb_m: 8, duration_s: 1500,
                               polyline: "_ibE_seK_seK_seK", elevation_m: [10, 12])
        let problem = await store.save(new, apiClient: client)
        XCTAssertNil(problem)
        XCTAssertEqual(store.saved.map(\.id), ["r2", "r1"])
        XCTAssertTrue(store.isSaved(new))
        let removed = await store.remove(new, apiClient: client)
        XCTAssertTrue(removed)
        XCTAssertEqual(files.routes(for: "ann")?.map(\.id), ["r1"])
    }

    /// Answers the first request for the saved routes late, with what was there when it was sent.
    private func answerLate(first: [String], then next: [String]) {
        nonisolated(unsafe) var isFirst = true
        StubURLProtocol.handler = { request in
            switch request.httpMethod {
            case "POST":   return .status(201, body: "{\"route\":\(Self.saved("r2"))}")
            case "DELETE": return .status(204, body: "")
            default:
                defer { isFirst = false }
                let routes = (isFirst ? first : next).map(Self.saved).joined(separator: ",")
                let answer = StubURLProtocol.Response.status(200, body: "{\"routes\":[\(routes)]}")
                return isFirst ? .delayed(0.4, answer) : answer
            }
        }
    }

    func testARouteSavedWhileTheListLoadsStays() async {
        answerLate(first: ["r1"], then: ["r2", "r1"])
        let store = makeStore(), client = makeClient()
        let loading = Task { await store.loadSaved(userId: "ann", apiClient: client) }
        try? await Task.sleep(for: .milliseconds(100))
        let new = PlannedRoute(id: "r2", name: "Lake", description: "", distance_m: 4500, climb_m: 8, duration_s: 1500,
                               polyline: "_ibE_seK_seK_seK", elevation_m: [10, 12])
        _ = await store.save(new, apiClient: client)
        XCTAssertEqual(store.saved.map(\.id), ["r2"], "Saved before the list arrived")
        await loading.value
        XCTAssertEqual(store.saved.map(\.id), ["r2", "r1"])
        XCTAssertEqual(files.routes(for: "ann")?.map(\.id), ["r2", "r1"])
    }

    func testARouteRemovedWhileTheListLoadsStaysAway() async throws {
        StubURLProtocol.handler = { _ in .status(200, body: "{\"routes\":[\(Self.saved("r2")),\(Self.saved("r1"))]}") }
        let earlier = makeStore(), client = makeClient()
        await earlier.loadSaved(userId: "ann", apiClient: client)

        answerLate(first: ["r2", "r1"], then: ["r2"])
        let store = makeStore()
        let loading = Task { await store.loadSaved(userId: "ann", apiClient: client) }
        try? await Task.sleep(for: .milliseconds(100))
        let old = try XCTUnwrap(store.saved.last)
        let removed = await store.remove(old, apiClient: client)
        XCTAssertTrue(removed)
        await loading.value
        XCTAssertEqual(store.saved.map(\.id), ["r2"])
        XCTAssertEqual(files.routes(for: "ann")?.map(\.id), ["r2"])
    }

    func testProblemsWhenSaving() async {
        let store = makeStore(), client = makeClient()
        let route = PlannedRoute(id: "r", name: "Lake", description: "", distance_m: 1, climb_m: 0, duration_s: 1,
                                 polyline: "", elevation_m: [])
        StubURLProtocol.handler = { _ in .status(409, body: #"{"error":"You can save up to 200 routes"}"#) }
        var problem = await store.save(route, apiClient: client)
        XCTAssertEqual(problem, "You can save up to 200 routes")
        StubURLProtocol.handler = { _ in .failure(.notConnectedToInternet) }
        problem = await store.save(route, apiClient: client)
        XCTAssertEqual(problem, "Check your connection and try again.")
        let removed = await store.remove(route, apiClient: client)
        XCTAssertFalse(removed)
    }

    // MARK: - Places

    func testPlacesAreReadAndTheAthletesPositionIsRounded() async throws {
        nonisolated(unsafe) var query = ""
        StubURLProtocol.handler = { request in
            query = request.url?.query() ?? ""
            return .status(200, body: """
            {"type":"FeatureCollection","features":[{"type":"Feature","properties":{"name":"Green Lake Park","mapbox_id":"p1",
             "coordinates":{"latitude":47.679,"longitude":-122.34},"context":{"place":{"name":"Seattle"},"region":{"name":"Washington"}}}}]}
            """)
        }
        let search = PlaceSearch(token: "t", session: StubURLProtocol.makeSession())
        let places = await search.places(named: "green lake", near: CLLocationCoordinate2D(latitude: 47.67891, longitude: -122.32654))
        XCTAssertEqual(places?.first?.name, "Green Lake Park")
        XCTAssertEqual(places?.first?.area, "Seattle, Washington")
        XCTAssertTrue(query.contains("proximity=-122.33,47.68"), query)
        StubURLProtocol.handler = { _ in .failure(.notConnectedToInternet) }
        let offline = await search.places(named: "green", near: nil)
        XCTAssertNil(offline)
    }

    func testTheSavedCopyCarriesTheAthletesName() async throws {
        StubURLProtocol.handler = { _ in .status(200, body: #"{"routes":[\#(Self.saved("r1"))]}"#) }
        let store = makeStore()
        await store.loadSaved(userId: "u1", apiClient: makeClient())
        var suggested = try XCTUnwrap(store.saved.first)
        suggested.name = "Green Lake Trail"
        XCTAssertEqual(store.named(suggested).name, "Lake")
        XCTAssertEqual(store.named(.sample).name, PlannedRoute.sample.name)
    }

    func testSavedRoutesThatCannotBeLoaded() async {
        StubURLProtocol.handler = { _ in .status(500, body: "{}") }
        let store = makeStore()
        await store.loadSaved(userId: "u1", apiClient: makeClient())
        XCTAssertTrue(store.couldNotLoadSaved)
        XCTAssertFalse(store.hasLoadedSaved)

        StubURLProtocol.handler = { _ in .status(200, body: #"{"routes":[]}"#) }
        await store.loadSaved(userId: "u1", apiClient: makeClient())
        XCTAssertFalse(store.couldNotLoadSaved)
        XCTAssertTrue(store.hasLoadedSaved)
    }

    func testClearingTheSearchForgetsWhatItWasFor() async {
        let store = await search([answer("found", [Self.suggested("Lake")])])
        XCTAssertTrue(store.search.isAnswered)
        XCTAssertNotNil(store.request)
        store.clearSearch()
        XCTAssertEqual(store.search, .idle)
        XCTAssertNil(store.request)
        XCTAssertNil(store.terrain)
        XCTAssertFalse(RoutesStore.Search.failed(nil).isAnswered)
        XCTAssertTrue(RoutesStore.Search.outsideMap(nil).isAnswered)
    }

    // MARK: - What to look for

    private func workout(distance: Double?, duration: Double? = nil) -> RunWorkout {
        RunWorkout(planDate: "2026-12-29", label: "Long Run", type: "long_run", distance: distance, duration: duration,
                   paceRange: nil)
    }

    func testTheLengthComesFromTheWorkoutTheGoalOrTheAthlete() throws {
        let goal = RunGoal(kind: .time, value: 1800)
        XCTAssertNil(RouteWish(workout: nil, goal: nil).target)
        XCTAssertEqual(RouteWish(workout: nil, goal: goal).target, goal)
        XCTAssertEqual(RouteWish(workout: workout(distance: 12_000, duration: 3600), goal: nil).target,
                       RunGoal(kind: .distance, value: 12_000))
        XCTAssertEqual(RouteWish(workout: workout(distance: nil, duration: 3600), goal: nil).target,
                       RunGoal(kind: .time, value: 3600))

        var wish = RouteWish(workout: workout(distance: 12_000), goal: nil)
        XCTAssertTrue(wish.isForWorkout)
        wish.length = 5000
        XCTAssertFalse(wish.isForWorkout)
        wish.surface = .paved
        XCTAssertNil(wish.request(from: nil))
        let origin = RouteOrigin(kind: .here, coordinate: CLLocationCoordinate2D(latitude: 47.68, longitude: -122.33))
        let request = try XCTUnwrap(wish.request(from: origin))
        XCTAssertEqual(request.target, RunGoal(kind: .distance, value: 5000))
        XCTAssertEqual(request.workout_type, "long_run")
        XCTAssertEqual(request.surface, .paved)
        XCTAssertNil(request.terrain)
        XCTAssertNil(request.return_to)
    }

    func testTheWayBackIsAsLongAsTheDistanceLeft() throws {
        let path = [[CLLocationCoordinate2D(latitude: 47.68, longitude: -122.33),
                     CLLocationCoordinate2D(latitude: 47.690004, longitude: -122.33)]]
        var metrics = RunMetrics()
        metrics.distance = 2000
        metrics.moving = 600
        metrics.averagePace = 300
        func trip(_ target: RunGoal?) -> RunReturnTrip {
            RunReturnTrip(path: path, position: path[0][1], progress: target.map { RunProgress(target: $0, metrics: metrics) },
                          metrics: metrics)
        }

        let byDistance = try XCTUnwrap(trip(RunGoal(kind: .distance, value: 5000)).request(workoutType: "easy"))
        XCTAssertEqual(byDistance.target, RunGoal(kind: .distance, value: 3000))
        XCTAssertEqual(byDistance.start.lat, 47.690004)
        XCTAssertEqual(byDistance.return_to?.lat, 47.68)
        XCTAssertEqual(byDistance.return_to?.covered, [[47.68, -122.33], [47.69, -122.33]])
        // 600 seconds left at 300 a kilometre.
        XCTAssertEqual(trip(RunGoal(kind: .time, value: 1200)).left, 2000)

        // Nothing left to run asks for the shortest way back.
        for target in [nil, RunGoal(kind: .distance, value: 1500)] {
            XCTAssertNil(trip(target).left)
            XCTAssertEqual(trip(target).request(workoutType: nil)?.target.value, 1)
        }
        XCTAssertNil(RunReturnTrip(path: [], position: nil, progress: nil, metrics: metrics).request(workoutType: nil))
    }

    func testLongRunsSendFewerPlaces() {
        let path = [(0..<9001).map { CLLocationCoordinate2D(latitude: 47 + Double($0) / 100_000, longitude: -122) }]
        let trip = RunReturnTrip(path: path, position: nil, progress: nil, metrics: RunMetrics())
        XCTAssertLessThanOrEqual(trip.covered.count, 2000)
        XCTAssertGreaterThan(trip.covered.count, 1000)
        XCTAssertEqual(trip.covered.first?.first, 47)
    }

    // MARK: - Wording

    func testRouteLengthsInWords() {
        let miles = RunFormat(unit: .imperial)
        XCTAssertEqual(miles.loopLength(RunGoal(kind: .distance, value: 9656.064)), "6-mile")
        XCTAssertEqual(miles.loopLength(RunGoal(kind: .time, value: 2700)), "45-minute")
        XCTAssertEqual(miles.savedCount(1), "1 saved route")
        XCTAssertEqual(miles.savedCount(3), "3 saved routes")
        XCTAssertEqual(miles.shortestWayBack(4989, left: nil), "The shortest way back is 3.1 miles")
        XCTAssertEqual(miles.shortestWayBack(4989, left: 4184), "The shortest way back is 3.1 miles, 0.5 more than you have left")
        XCTAssertEqual(miles.shortestWayBack(4989, left: 4960), "The shortest way back is 3.1 miles")
        XCTAssertEqual(miles.shortestWayBack(4989, left: 8000), "The shortest way back is 3.1 miles")
    }

    func testLeftToTheGoalBesideTheRoute() {
        var metrics = RunMetrics()
        metrics.distance = 1609.344
        let left = RunFormat(unit: .imperial).leftToGoal(
            RunProgress(target: RunGoal(kind: .distance, value: 4828.032), metrics: metrics)
        )
        XCTAssertEqual(left?.label, "Left to goal")
        XCTAssertEqual(left?.value, "2.00")
        XCTAssertNil(RunFormat(unit: .imperial).leftToGoal(nil))
    }

    func testDistancesAndDirections() {
        let miles = RunFormat(unit: .imperial), km = RunFormat(unit: .metric)
        XCTAssertEqual(miles.away(58), "190 ft")
        XCTAssertEqual(miles.away(161), "0.1 mi")
        XCTAssertEqual(km.away(58), "60 m")
        XCTAssertEqual(km.away(1250), "1.2 km")
        XCTAssertEqual(miles.toStart(161, direction: 10, heading: 350), "0.1 mi to the start, straight ahead")
        XCTAssertEqual(RunFormat.way(90, heading: 0), "to your right")
        XCTAssertEqual(RunFormat.way(270, heading: 0), "to your left")
        XCTAssertEqual(RunFormat.way(170, heading: 350), "behind you")
        XCTAssertEqual(RunFormat.way(350, heading: nil), "to the north")
        XCTAssertEqual(miles.offRoute(58, from: "Woodland Park Loop"), "You're 190 ft from Woodland Park Loop.")
    }
}
