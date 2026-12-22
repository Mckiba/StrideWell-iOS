//
//  PastPlansTests.swift
//  StridewellTests
//
//  The past plans list: decoding, what a row shows, and loading with and
//  without a kept list.
//

import XCTest
@testable import Stridewell

@MainActor
final class PastPlansTests: XCTestCase {

    private let baseURL = URL(string: "http://stub.local")!

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
    }

    override func tearDown() {
        StubURLProtocol.reset()
        super.tearDown()
    }

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2
    /// simulator, so stores made here stay alive for the whole run.
    private static var keptStores: [AnyObject] = []

    private func keep<Store: AnyObject>(_ store: Store) -> Store {
        Self.keptStores.append(store)
        return store
    }

    private func makeClient() -> APIClient {
        APIClient(tokenProvider: { nil }, onUnauthorized: {}, baseURL: baseURL, session: StubURLProtocol.makeSession())
    }

    private func emptyPlanStore() -> PlanStore {
        let store = keep(PlanStore())
        store.reset()
        return store
    }

    nonisolated private static func listJSON(recapStatus: String = "ready", distance: String = "502115") -> String {
        """
        { "cycles": [
          { "cycle_id": "cyc_1", "status": "completed", "goal_type": "race", "goal_label": "Lake Sammamish Half",
            "goal_race_date": "2026-12-13", "goal_race_distance_m": 21097.5, "start_date": "2026-10-05",
            "end_date": "2026-12-13", "completed_at": "2026-12-13 18:00:00+00", "outcome_label": "Finished in 1:36:12",
            "race_result": "detected", "finish_time_s": 5772, "goal_met": true,
            "recap_status": "\(recapStatus)", "distance_m": \(distance), "runs": 48 }
        ] }
        """
    }

    private func row(_ plan: PastPlan, unit: UnitSystem = .imperial) -> PastPlanPresentation {
        PastPlanPresentation(plan: plan, unit: unit)
    }

    // MARK: - Decoding

    func testDecodesTheList() throws {
        let plans = try JSONDecoder().decode(PastPlansResponse.self, from: Data(Self.listJSON().utf8)).cycles
        XCTAssertEqual(plans.map(\.id), ["cyc_1"])
        XCTAssertEqual(plans.first?.goal_met, true)
    }

    func testUnknownValuesStillDecodeAndShow() throws {
        let json = """
        { "cycles": [ { "cycle_id": "cyc_9", "status": "paused", "goal_type": "ultra", "goal_label": null,
          "start_date": "2026-01-05", "end_date": "2026-03-01", "outcome_label": "Moved to the trails",
          "race_result": "disputed", "recap_status": "archived", "distance_m": null, "runs": null, "extra": [1] } ],
          "next_page": null }
        """
        let plan = try XCTUnwrap(JSONDecoder().decode(PastPlansResponse.self, from: Data(json.utf8)).cycles.first)
        let row = row(plan)
        XCTAssertEqual(row.title, "Training block")
        XCTAssertEqual(row.outcome, "Moved to the trails", "server copy is shown as is")
        XCTAssertNil(row.action)
        XCTAssertNil(row.numbers)
        XCTAssertTrue(row.opensRecap)
    }

    // MARK: - Rows

    func testRowForAMetGoal() {
        let met = row(.samples[0])
        XCTAssertEqual(met.title, "Lake Sammamish Half")
        XCTAssertEqual(met.dates, "Oct 5 - Dec 13, 2026")
        XCTAssertEqual(met.outcome, "Finished in 1:36:12, goal met")
        XCTAssertNil(met.action)
        XCTAssertEqual(met.numbers, "312 mi, 48 runs")
        XCTAssertTrue(met.opensRecap)
        XCTAssertEqual(row(.samples[0], unit: .metric).numbers, "502 km, 48 runs")
    }

    func testGoalMetIsPartOfTheOutcome() {
        XCTAssertEqual(row(.sample(id: "a", outcome: "Finished in 3:58:40", goalMet: false)).outcome, "Finished in 3:58:40")
        XCTAssertEqual(row(.sample(id: "a", outcome: "Finished in 3:58:40", goalMet: nil)).outcome, "Finished in 3:58:40")
        XCTAssertEqual(row(.sample(id: "a", outcome: nil, goalMet: true)).outcome, "Goal met")
    }

    func testAddResultOnlyWhereItCanBeAdded() {
        let pending = row(.sample(id: "a", outcome: "Result pending", raceResult: "pending"))
        XCTAssertEqual(pending.outcome, "Result pending")
        XCTAssertEqual(pending.action, "Add result")
        XCTAssertNil(row(.sample(id: "a", outcome: "Result pending", raceResult: "pending", recapStatus: nil)).action,
                     "nothing opens to add it in")
        XCTAssertNil(row(.sample(id: "a", outcome: "Finished in 3:58:40", goalMet: false)).action)
    }

    func testNumbersWhileTheRecapIsBuilt() {
        let building = PastPlan.sample(id: "a", outcome: nil, recapStatus: "pending", distanceM: nil, runs: nil)
        XCTAssertEqual(row(building).numbers, "Adding up your miles")
        XCTAssertEqual(row(building, unit: .metric).numbers, "Adding up your kilometers")
        XCTAssertNil(row(.sample(id: "a", outcome: nil, recapStatus: "failed", distanceM: nil, runs: nil)).numbers)
        XCTAssertEqual(row(.sample(id: "a", outcome: nil, distanceM: 8_047, runs: 1)).numbers, "5 mi, 1 run")

        let withoutRecap = row(.sample(id: "a", outcome: nil, recapStatus: nil, distanceM: nil, runs: nil))
        XCTAssertNil(withoutRecap.numbers)
        XCTAssertFalse(withoutRecap.opensRecap)
    }

    func testDateRanges() {
        XCTAssertEqual(DateUtils.dateRange(from: "2025-12-28", to: "2026-03-07"), "Dec 28, 2025 - Mar 7, 2026")
        XCTAssertEqual(DateUtils.longDateRange(from: "2026-08-03", to: "2026-09-27"), "August 3 - September 27, 2026")
        XCTAssertEqual(DateUtils.dateRange(from: "soon", to: "2026-03-07"), "soon - 2026-03-07")
    }

    func testShortDistances() {
        XCTAssertEqual(FormatUtils.shortDistance(238_183, unit: .imperial), "148 mi")
        XCTAssertEqual(FormatUtils.shortDistance(1_204_300, unit: .metric), "1,204 km")
        XCTAssertEqual(FormatUtils.shortDistance(9_978, unit: .imperial), "6.2 mi")
        XCTAssertEqual(FormatUtils.shortDistance(9_970, unit: .metric), "10 km")
        XCTAssertEqual(FormatUtils.shortDistance(5_000, unit: .metric), "5 km")
    }

    // MARK: - Loading

    func testAsksForCompletedCyclesAndKeepsThem() async {
        var query: String? = nil
        StubURLProtocol.handler = { request in
            query = request.url?.query
            return .status(200, body: Self.listJSON())
        }
        let store = keep(PastPlansStore())
        let planStore = emptyPlanStore()
        guard case .loading = store.state(plans: planStore.pastPlans) else { return XCTFail("expected loading") }

        await store.load(apiClient: makeClient(), planStore: planStore)
        XCTAssertEqual(StubURLProtocol.paths(), ["/cycles"])
        XCTAssertEqual(query, "status=completed")
        XCTAssertEqual(planStore.pastPlans?.count, 1)
        XCTAssertNotNil(planStore.lastFetched(for: PlanStore.pastPlansKey))

        // Kept for the next launch, and dropped on sign-out.
        XCTAssertEqual(keep(PlanStore()).pastPlans?.map(\.id), ["cyc_1"])
        planStore.reset()
        XCTAssertNil(keep(PlanStore()).pastPlans)
    }

    func testEmptyList() async {
        StubURLProtocol.handler = { _ in .status(200, body: #"{"cycles":[]}"#) }
        let store = keep(PastPlansStore())
        let planStore = emptyPlanStore()
        await store.load(apiClient: makeClient(), planStore: planStore)
        guard case .empty = store.state(plans: planStore.pastPlans) else { return XCTFail("expected the empty state") }
        planStore.reset()
    }

    func testOfflineShowsTheKeptListOrAnError() async {
        StubURLProtocol.handler = { _ in .failure(.notConnectedToInternet) }
        let store = keep(PastPlansStore())
        let planStore = emptyPlanStore()
        await store.load(apiClient: makeClient(), planStore: planStore)
        guard case .error(let message) = store.state(plans: planStore.pastPlans) else {
            return XCTFail("expected an error without a kept list")
        }
        XCTAssertEqual(message, "No internet connection. Please check your network.")

        planStore.setPastPlans(PastPlan.samples)
        await store.load(apiClient: makeClient(), planStore: planStore)
        guard case .loaded(let plans) = store.state(plans: planStore.pastPlans) else {
            return XCTFail("expected the kept list")
        }
        XCTAssertEqual(plans.count, 3)
        planStore.reset()
    }

    func testPollsUntilEveryRecapIsBuilt() async {
        let bodies = Bodies([Self.listJSON(recapStatus: "pending", distance: "null"), Self.listJSON()])
        StubURLProtocol.handler = { _ in .status(200, body: bodies.next()) }
        let store = keep(PastPlansStore())
        let planStore = emptyPlanStore()
        planStore.setPastPlans(PastPlan.otherSamples)
        XCTAssertTrue(PastPlansStore.needsPolling(planStore.pastPlans))
        await store.pollWhilePending(apiClient: makeClient(), planStore: planStore, interval: .milliseconds(10))
        XCTAssertEqual(StubURLProtocol.paths().count, 2)
        XCTAssertFalse(PastPlansStore.needsPolling(planStore.pastPlans))
        planStore.reset()
    }
}

/// Hands out scripted bodies in order, repeating the last one.
private final class Bodies: @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [String]

    init(_ bodies: [String]) {
        self.bodies = bodies
    }

    func next() -> String {
        lock.lock()
        defer { lock.unlock() }
        return bodies.count > 1 ? bodies.removeFirst() : bodies[0]
    }
}
