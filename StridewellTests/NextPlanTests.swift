//
//  NextPlanTests.swift
//  StridewellTests
//
//  The "What's next" flow: request bodies, race form checks, the options'
//  presentation, and the next plan store (status polling, error mapping,
//  resuming a build, the "next plan ready" push and confirmation).
//

import XCTest
@testable import Stridewell

@MainActor
final class NextPlanTests: XCTestCase {

    private let baseURL = URL(string: "http://stub.local")!

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
        // The goal summary is kept on disk, and an active goal changes how a
        // rejected choice is handled.
        keep(PlanStore()).reset()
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

    // MARK: - Fixtures

    nonisolated private static func statusJSON(_ status: String, id: String = "req_1", choice: String = "fitness",
                                   planVersionId: String? = nil) -> String {
        let version = planVersionId.map { "\"\($0)\"" } ?? "null"
        return """
        { "request_id": "\(id)", "choice": "\(choice)", "status": "\(status)",
          "plan_version_id": \(version), "cycle_id": "cyc_next", "created_at": "2026-12-21T10:00:00Z" }
        """
    }

    nonisolated private static let buildingJSON = statusJSON("building")
    nonisolated private static let readyJSON = statusJSON("ready", planVersionId: "pv_next")
    nonisolated private static let accepted = #"{"choice":"fitness","request_id":"req_1","status":"building"}"#

    nonisolated private static func goalSummaryJSON(kind: String) -> String {
        """
        {
          "goal_type": "race", "goal_race_date": "2026-03-07", "goal_race_distance_m": 21097.5,
          "goal_race_distance_label": "Half marathon", "plan_start_date": "2025-12-28", "horizon_days": 70,
          "weeks_elapsed": 10, "weeks_remaining": 0, "runs_completed": 42, "runs_planned_to_date": 45,
          "distance_completed_m": 458985.2, "cycle_id": "cyc_1", "cycle_kind": "\(kind)",
          "cycle_status": "completed", "cycle_goal_type": "race", "goal_label": "Lake Sammamish Half",
          "goal_time_s": 6000, "end_date": "2026-03-07", "days_until_end": 0, "is_final_week": false,
          "completion": \(kind == "recovery" ? """
          { "cycle_id": "cyc_1", "completed_at": "2026-03-07 18:00:00+00", "recap_status": "ready",
            "race_result": "detected", "finish_time_s": 5772, "goal_met": true, "headline": "You crushed it.",
            "message": "Nice.", "distance_m": 458985.2, "dismissed": false }
          """ : "null")
        }
        """
    }

    nonisolated private static let planVersionJSON = """
    { "plan_version_id": "pv_next", "source": "architect", "start_date": "2026-12-21", "horizon_days": 84,
      "phase_label": "base_building", "coaching_notes": "Easy start.", "rationale_bullets": [],
      "warning_flags": [], "weeks": [] }
    """

    nonisolated private static let planWeekJSON = """
    { "plan_version_id": "pv_next", "start_date": "2026-12-21", "days": [] }
    """

    /// The JSON body of a stubbed request. Runs on the URL loading thread.
    nonisolated private static func body(of request: URLRequest) -> [String: Any] {
        guard let stream = request.httpBodyStream else {
            return (request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func encoded(_ request: NextPlanRequest) throws -> [String: Any] {
        let data = try JSONEncoder().encode(request)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: - Request Bodies

    func testBodiesCarryOnlyTheirChoiceKeys() throws {
        XCTAssertEqual(try encoded(.maintain) as NSDictionary, ["choice": "maintain"])
        XCTAssertEqual(try encoded(.fitness) as NSDictionary, ["choice": "fitness"])

        let bare = try encoded(.race(date: "2027-04-10", distanceM: 21097, goalTimeS: nil, name: nil))
        XCTAssertEqual(bare as NSDictionary, ["choice": "race", "race_date": "2027-04-10", "race_distance_m": 21097])

        let full = try encoded(.race(date: "2027-04-10", distanceM: 42195, goalTimeS: 12_600, name: "Big Sur"))
        XCTAssertEqual(full["goal_time_s"] as? Int, 12_600)
        XCTAssertEqual(full["race_name"] as? String, "Big Sur")
    }

    func testRaceDraftTrimsTheName() {
        var draft = RaceGoalDraft()
        draft.name = "   "
        XCTAssertNil(draft.request.race_name)
        draft.name = "  Lake Sammamish Half "
        XCTAssertEqual(draft.request.race_name, "Lake Sammamish Half")
        draft.name = String(repeating: "x", count: 140)
        XCTAssertEqual(draft.request.race_name?.count, RaceGoalDraft.maxNameLength)
    }

    func testDecodesStatus() throws {
        let none = try JSONDecoder().decode(NextPlanStatus.self, from: Data(#"{"status":"none"}"#.utf8))
        XCTAssertEqual(none.status, "none")
        XCTAssertFalse(none.isOpen)

        let ready = try JSONDecoder().decode(NextPlanStatus.self, from: Data(Self.readyJSON.utf8))
        XCTAssertTrue(ready.isReady)
        XCTAssertTrue(ready.isOpen)
        XCTAssertEqual(ready.plan_version_id, "pv_next")

        // Ready without a plan version is not something to reveal.
        let readyWithoutPlan = NextPlanStatus(status: "ready", request_id: "req_1")
        XCTAssertFalse(readyWithoutPlan.isReady)
    }

    // MARK: - Race Date

    func testRaceDateMustBeAfterTodayAndWithinAYear() throws {
        let calendar = Calendar.current
        let today = try XCTUnwrap(DateUtils.parse("2026-12-21")).addingTimeInterval(15 * 3600)
        func draft(daysAhead: Int) -> RaceGoalDraft {
            var draft = RaceGoalDraft()
            draft.date = calendar.date(byAdding: .day, value: daysAhead, to: today)!
            return draft
        }
        XCTAssertEqual(draft(daysAhead: 0).validationError(today: today), "Pick a race date after today.")
        XCTAssertEqual(draft(daysAhead: -3).validationError(today: today), "Pick a race date after today.")
        XCTAssertNil(draft(daysAhead: 1).validationError(today: today))
        XCTAssertNil(draft(daysAhead: 365).validationError(today: today))
        XCTAssertEqual(draft(daysAhead: 366).validationError(today: today), "Pick a race date within the next year.")

        var tooFast = draft(daysAhead: 30)
        tooFast.goalTimeS = 300
        XCTAssertNotNil(tooFast.validationError(today: today))
        tooFast.goalTimeS = 1500
        XCTAssertNil(tooFast.validationError(today: today))
    }

    // MARK: - Presentation

    func testCoachsPickIsPreselected() {
        let ready = NextPlanPresentation(recap: .sampleReady)
        XCTAssertEqual(ready.suggestion, .race)
        XCTAssertEqual(ready.subtitle,
                       "Your coach suggests a new race. Your fitness is fresh. You can change course any time.")
    }

    func testNothingIsPreselectedWhileTheResultIsPending() {
        let pending = NextPlanPresentation(recap: .sampleResultPending)
        XCTAssertNil(pending.suggestion)
        XCTAssertEqual(pending.subtitle,
                       "Pick a direction now, or wait for your coach's suggestion once your race is in.")

        let noReview = NextPlanPresentation(recap: .sampleNoNarrative)
        XCTAssertNil(noReview.suggestion)
        XCTAssertNil(NextPlanPresentation(recap: nil).suggestion)
    }

    func testPostponedRacePrefillsTheForm() {
        let draft = NextPlanPresentation(recap: .samplePostponed).raceDraft
        XCTAssertEqual(draft.distanceM, 21097, "21097.5 snaps to the Half option")
        XCTAssertEqual(draft.goalTimeS, 6000)
        XCTAssertEqual(draft.name, "Lake Sammamish Half Marathon")

        // A race that was run starts from a blank form.
        let blank = NextPlanPresentation(recap: .sampleReady).raceDraft
        XCTAssertNil(blank.goalTimeS)
        XCTAssertEqual(blank.name, "")

        XCTAssertTrue(NextPlanPresentation.isDistanceLabel("Half marathon"))
        XCTAssertTrue(NextPlanPresentation.isDistanceLabel("21.1 km"))
        XCTAssertFalse(NextPlanPresentation.isDistanceLabel("Lake Sammamish Half"))
    }

    func testRecoveryAfterTheGoal() throws {
        let recovering = try JSONDecoder().decode(GoalSummary.self, from: Data(Self.goalSummaryJSON(kind: "recovery").utf8))
        XCTAssertTrue(recovering.isRecovering)
        XCTAssertTrue(recovering.isRecovering(after: "cyc_1"))
        XCTAssertFalse(recovering.isRecovering(after: "cyc_other"))

        let moved = try JSONDecoder().decode(GoalSummary.self, from: Data(Self.goalSummaryJSON(kind: "goal").utf8))
        XCTAssertFalse(moved.isRecovering(after: "cyc_1"))
    }

    // MARK: - Store: Building

    func testFitnessBuildsThenRevealsWhenReady() async {
        let statuses = ResponseSequence([Self.buildingJSON, Self.buildingJSON, Self.readyJSON])
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/next":
                return .status(202, body: Self.accepted)
            case "/cycles/next/status":
                return .status(200, body: statuses.next())
            default:
                return .status(404, body: "{}")
            }
        }
        let store = keep(NextPlanStore())
        let client = makeClient()
        let planStore = keep(PlanStore())

        await store.beginFitness(apiClient: client, planStore: planStore)
        XCTAssertTrue(store.isPresented)
        XCTAssertEqual(store.step, .building)
        XCTAssertEqual(store.pollKey, "req_1")
        XCTAssertEqual(store.status?.isBuilding, true)

        await store.pollUntilSettled(apiClient: client, planStore: planStore, interval: .milliseconds(10))
        XCTAssertEqual(store.step, .reveal)
        XCTAssertEqual(store.revealPlanVersionId, "pv_next")
        XCTAssertNil(store.pollKey)
        XCTAssertEqual(StubURLProtocol.paths(),
                       ["/cycles/next", "/cycles/next/status", "/cycles/next/status", "/cycles/next/status"])
    }

    func testFailedBuildRetriesTheSameChoice() async {
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/next": return .status(202, body: Self.accepted)
            case "/cycles/next/status": return .status(200, body: Self.statusJSON("failed"))
            default: return .status(404, body: "{}")
            }
        }
        let store = keep(NextPlanStore())
        let client = makeClient()
        let planStore = keep(PlanStore())

        await store.beginFitness(apiClient: client, planStore: planStore)
        await store.pollUntilSettled(apiClient: client, planStore: planStore, interval: .milliseconds(10))
        guard case .failed(_, let retry) = store.step else { return XCTFail("expected the failed step") }
        XCTAssertEqual(retry, .resubmit(.fitness))
        XCTAssertNil(store.pollKey)

        var posted: [String: Any] = [:]
        StubURLProtocol.reset()
        StubURLProtocol.handler = { request in
            if request.url?.path == "/cycles/next" { posted = Self.body(of: request) }
            return .status(202, body: Self.accepted)
        }
        await store.retry(apiClient: client, planStore: planStore)
        XCTAssertEqual(StubURLProtocol.paths(), ["/cycles/next"])
        XCTAssertEqual(posted as NSDictionary, ["choice": "fitness"])
        XCTAssertEqual(store.step, .building)
        XCTAssertEqual(store.pollKey, "req_1")
    }

    func testFailedRaceBuildAfterRelaunchReturnsToTheForm() async {
        StubURLProtocol.handler = { _ in .status(200, body: Self.statusJSON("building", choice: "race")) }
        let store = keep(NextPlanStore())
        let client = makeClient()
        let planStore = keep(PlanStore())
        await store.refreshStatus(apiClient: client)
        XCTAssertTrue(store.resume())

        StubURLProtocol.handler = { _ in .status(200, body: Self.statusJSON("failed", choice: "race")) }
        await store.pollUntilSettled(apiClient: client, planStore: planStore, interval: .milliseconds(10))
        guard case .failed(_, let retry) = store.step else { return XCTFail("expected the failed step") }
        XCTAssertEqual(retry, .raceGoal)
        await store.retry(apiClient: client, planStore: planStore)
        XCTAssertEqual(store.step, .raceGoal)
    }

    func testPollingGivesUpAfterThreeNetworkFailures() async {
        let store = keep(NextPlanStore())
        let client = makeClient()
        let planStore = keep(PlanStore())
        StubURLProtocol.handler = { request in
            request.url?.path == "/cycles/next" ? .status(202, body: Self.accepted) : .failure(.notConnectedToInternet)
        }
        await store.beginFitness(apiClient: client, planStore: planStore)
        await store.pollUntilSettled(apiClient: client, planStore: planStore, interval: .milliseconds(10))
        guard case .failed(let message, let retry) = store.step else { return XCTFail("expected the failed step") }
        XCTAssertEqual(retry, .poll)
        XCTAssertEqual(message, "No internet connection. Please check your network.")
        XCTAssertEqual(StubURLProtocol.paths().filter { $0 == "/cycles/next/status" }.count, 3)

        // Retrying checks the same build again rather than posting a new one.
        await store.retry(apiClient: client, planStore: planStore)
        XCTAssertEqual(store.step, .building)
        XCTAssertEqual(store.pollKey, "req_1")
    }

    func testPollingStopsWhenCancelled() async throws {
        StubURLProtocol.handler = { request in
            request.url?.path == "/cycles/next" ? .status(202, body: Self.accepted) : .status(200, body: Self.buildingJSON)
        }
        let store = keep(NextPlanStore())
        let client = makeClient()
        let planStore = keep(PlanStore())
        await store.beginFitness(apiClient: client, planStore: planStore)

        let polling = Task { await store.pollUntilSettled(apiClient: client, planStore: planStore, interval: .milliseconds(10)) }
        try await waitUntil { StubURLProtocol.paths().count >= 3 }
        polling.cancel()
        await polling.value
        let requests = StubURLProtocol.paths().count
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(StubURLProtocol.paths().count, requests)
        XCTAssertEqual(store.step, .building)
    }

    // MARK: - Store: Watching a Build

    /// A store that knows about a running build, with the flow closed.
    private func storeWithRunningBuild(_ client: APIClient) async -> NextPlanStore {
        StubURLProtocol.handler = { _ in .status(200, body: Self.buildingJSON) }
        let store = keep(NextPlanStore())
        await store.refreshStatus(apiClient: client)
        StubURLProtocol.reset()
        return store
    }

    func testWatchingFollowsABuildWithoutOpeningTheFlow() async {
        let client = makeClient()
        for (settled, isReady) in [(Self.readyJSON, true), (Self.statusJSON("failed"), false)] {
            let store = await storeWithRunningBuild(client)
            XCTAssertNotNil(store.watchKey)

            let statuses = ResponseSequence([Self.buildingJSON, Self.buildingJSON, settled])
            StubURLProtocol.handler = { _ in .status(200, body: statuses.next()) }
            await store.watchBuild(apiClient: client, planStore: keep(PlanStore()), interval: .milliseconds(10))
            XCTAssertEqual(store.status?.isReady, isReady)
            XCTAssertEqual(store.status?.isBuilding, false)
            XCTAssertNil(store.watchKey)
            XCTAssertFalse(store.isPresented)
            XCTAssertEqual(StubURLProtocol.paths(), Array(repeating: "/cycles/next/status", count: 3))
        }
    }

    func testWatchingKeepsGoingWhenChecksFail() async {
        let client = makeClient()
        let store = await storeWithRunningBuild(client)
        StubURLProtocol.handler = { _ in
            StubURLProtocol.paths().count <= 4 ? .failure(.notConnectedToInternet) : .status(200, body: Self.readyJSON)
        }
        await store.watchBuild(apiClient: client, planStore: keep(PlanStore()), interval: .milliseconds(5))
        XCTAssertEqual(store.status?.isReady, true)
        XCTAssertEqual(StubURLProtocol.paths().count, 5)
    }

    func testWatchingLeavesTheBuildToTheOpenFlow() async throws {
        let client = makeClient()
        let planStore = keep(PlanStore())
        let store = await storeWithRunningBuild(client)
        StubURLProtocol.handler = { _ in .status(200, body: Self.buildingJSON) }

        XCTAssertTrue(store.resume())
        XCTAssertNil(store.watchKey, "the building screen checks it")
        await store.watchBuild(apiClient: client, planStore: planStore, interval: .milliseconds(10))
        XCTAssertEqual(StubURLProtocol.paths(), [])

        store.close()
        XCTAssertNotNil(store.watchKey)

        // Leaving the tab cancels the task.
        let watching = Task { await store.watchBuild(apiClient: client, planStore: planStore, interval: .milliseconds(10)) }
        try await waitUntil { StubURLProtocol.paths().count >= 2 }
        watching.cancel()
        await watching.value
        let requests = StubURLProtocol.paths().count
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(StubURLProtocol.paths().count, requests)
        XCTAssertEqual(store.status?.isBuilding, true)
    }

    func testWatchingReloadsTheGoalWhenThePlanWasConfirmedElsewhere() async {
        let client = makeClient()
        let planStore = keep(PlanStore())
        let store = await storeWithRunningBuild(client)
        StubURLProtocol.handler = { request in
            request.url?.path == "/plan/goal-summary"
                ? .status(200, body: Self.goalSummaryJSON(kind: "goal"))
                : .status(200, body: Self.statusJSON("confirmed"))
        }
        await store.watchBuild(apiClient: client, planStore: planStore, interval: .milliseconds(10))
        XCTAssertEqual(store.status?.status, "confirmed")
        XCTAssertEqual(planStore.goalSummary?.isGoalActive, true)
        XCTAssertNil(store.confirmedPlanVersionId, "the athlete stays on the Plan tab")
    }

    // MARK: - Store: Errors

    func testBuildAlreadyRunningFollowsIt() async {
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/next":
                return .status(409, body: #"{"error":"A plan is already being built"}"#)
            case "/cycles/next/status":
                return .status(200, body: Self.statusJSON("building", id: "req_earlier"))
            default:
                return .status(404, body: "{}")
            }
        }
        let store = keep(NextPlanStore())
        await store.beginFitness(apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertEqual(store.step, .building)
        XCTAssertEqual(store.pollKey, "req_earlier")
        XCTAssertEqual(StubURLProtocol.paths(), ["/cycles/next", "/cycles/next/status"])
    }

    func testConflictOffRecoveryRefreshesTheGoalSummary() async {
        let summary = Self.goalSummaryJSON(kind: "goal")
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/next": return .status(409, body: #"{"error":"There is no completed goal to follow"}"#)
            case "/cycles/next/status": return .status(200, body: Self.statusJSON("confirmed", planVersionId: "pv_next"))
            case "/plan/goal-summary": return .status(200, body: summary)
            default: return .status(404, body: "{}")
            }
        }
        let store = keep(NextPlanStore())
        let planStore = keep(PlanStore())
        await store.beginFitness(apiClient: makeClient(), planStore: planStore)
        XCTAssertEqual(store.step, .failed(message: "You've already started your next plan.", retry: .choose))
        XCTAssertEqual(planStore.goalSummary?.cycle_kind, "goal")
        XCTAssertEqual(StubURLProtocol.paths(), ["/cycles/next", "/cycles/next/status", "/plan/goal-summary"])
    }

    func testRaceFormShowsTheServersRejection() async throws {
        var posted: [String: Any] = [:]
        StubURLProtocol.handler = { request in
            posted = Self.body(of: request)
            return .status(400, body: #"{"error":"The race date must be after today and within a year"}"#)
        }
        let store = keep(NextPlanStore())
        var draft = RaceGoalDraft()
        draft.distanceM = 10000
        draft.date = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 40, to: Date()))
        store.beginRace(prefill: draft)
        XCTAssertEqual(store.step, .raceGoal)

        await store.submitRace(apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertEqual(store.step, .raceGoal)
        XCTAssertEqual(store.raceError, "The race date must be after today and within a year")
        XCTAssertEqual(posted["choice"] as? String, "race")
        XCTAssertEqual(posted["race_distance_m"] as? Double, 10000)
        XCTAssertEqual(posted["race_date"] as? String, DateUtils.format(draft.date))
        XCTAssertNil(posted["goal_time_s"])
        XCTAssertNil(posted["race_name"])
    }

    func testRaceFormChecksTheDateBeforeSending() async {
        StubURLProtocol.handler = { _ in .status(202, body: Self.accepted) }
        let store = keep(NextPlanStore())
        var draft = RaceGoalDraft()
        draft.date = Date()
        store.beginRace(prefill: draft)
        await store.submitRace(apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertEqual(store.raceError, "Pick a race date after today.")
        XCTAssertEqual(StubURLProtocol.paths(), [])
    }

    func testRaceAcceptedMovesToBuilding() async throws {
        StubURLProtocol.handler = { _ in .status(202, body: #"{"choice":"race","request_id":"req_race","status":"building"}"#) }
        let store = keep(NextPlanStore())
        var draft = RaceGoalDraft(goalTimeS: 6000, name: "Spring Half")
        draft.date = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 90, to: Date()))
        store.beginRace(prefill: draft)
        await store.submitRace(apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertNil(store.raceError)
        XCTAssertEqual(store.step, .building)
        XCTAssertEqual(store.pollKey, "req_race")
        XCTAssertEqual(store.status?.choice, "race")
    }

    func testUnavailableQueueOffersARetry() async {
        StubURLProtocol.handler = { _ in .status(503, body: #"{"error":"Could not start building the plan, try again"}"#) }
        let store = keep(NextPlanStore())
        await store.beginFitness(apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertEqual(store.step, .failed(message: "We couldn't start building your plan. Try again in a moment.",
                                           retry: .resubmit(.fitness)))
    }

    func testErrorMessages() {
        XCTAssertEqual(NextPlanStore.errorMessage(status: 400, fallback: "The race date must be after today and within a year"),
                       "The race date must be after today and within a year")
        XCTAssertEqual(NextPlanStore.errorMessage(status: 409, fallback: "x"), "You've already started your next plan.")
        XCTAssertEqual(NextPlanStore.errorMessage(status: 503, fallback: "x"),
                       "We couldn't start building your plan. Try again in a moment.")
        XCTAssertEqual(NextPlanStore.errorMessage(status: 0, fallback: "Offline"), "Offline")
        XCTAssertEqual(NextPlanStore.confirmErrorMessage(status: 409, fallback: "x"), "This plan can't be started any more.")
        XCTAssertEqual(NextPlanStore.confirmErrorMessage(status: 500, fallback: "Server error"), "Server error")
    }

    // MARK: - Store: Maintain

    func testMaintainIsRecorded() async {
        var posted: [String: Any] = [:]
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/next":
                posted = Self.body(of: request)
                return .status(200, body: #"{"choice":"maintain","status":"recorded"}"#)
            default:
                return .status(200, body: #"{"status":"none"}"#)
            }
        }
        let store = keep(NextPlanStore())
        let error = await store.recordMaintain(apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertNil(error)
        XCTAssertFalse(store.isPresented)
        XCTAssertEqual(posted as NSDictionary, ["choice": "maintain"])
        XCTAssertEqual(StubURLProtocol.paths(), ["/cycles/next", "/cycles/next/status"])
    }

    func testMaintainWhileBuilding() async {
        StubURLProtocol.handler = { request in
            request.url?.path == "/cycles/next"
                ? .status(409, body: #"{"error":"A plan is already being built"}"#)
                : .status(200, body: Self.buildingJSON)
        }
        let store = keep(NextPlanStore())
        let error = await store.recordMaintain(apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertEqual(error, "Your next plan is already being built.")
        XCTAssertEqual(store.status?.isBuilding, true)
    }

    // MARK: - Store: Resume

    func testResumeOpensWhereTheBuildStands() async {
        let store = keep(NextPlanStore())
        let client = makeClient()

        StubURLProtocol.handler = { _ in .status(200, body: #"{"status":"none"}"#) }
        await store.refreshStatus(apiClient: client)
        XCTAssertFalse(store.resume())
        XCTAssertFalse(store.isPresented)

        StubURLProtocol.handler = { _ in .status(200, body: Self.buildingJSON) }
        await store.refreshStatus(apiClient: client)
        XCTAssertTrue(store.resume())
        XCTAssertEqual(store.step, .building)
        XCTAssertEqual(store.pollKey, "req_1")

        store.close()
        StubURLProtocol.handler = { _ in .status(200, body: Self.readyJSON) }
        await store.refreshStatus(apiClient: client)
        XCTAssertTrue(store.resume())
        XCTAssertTrue(store.isPresented)
        XCTAssertEqual(store.step, .reveal)
        XCTAssertEqual(store.revealPlanVersionId, "pv_next")
    }

    func testStatusFailureKeepsWhatIsKnown() async {
        let store = keep(NextPlanStore())
        let client = makeClient()
        StubURLProtocol.handler = { _ in .status(200, body: Self.readyJSON) }
        await store.refreshStatus(apiClient: client)
        StubURLProtocol.handler = { _ in .failure(.timedOut) }
        let latest = await store.refreshStatus(apiClient: client)
        XCTAssertNil(latest)
        XCTAssertEqual(store.status?.isReady, true)
    }

    // MARK: - Store: Push

    func testPushOpensTheReadyPlan() async {
        StubURLProtocol.handler = { _ in .status(200, body: Self.readyJSON) }
        let store = keep(NextPlanStore())
        let opened = await store.openFromPush(requestId: "req_1", apiClient: makeClient())
        XCTAssertTrue(opened)
        XCTAssertTrue(store.isPresented)
        XCTAssertEqual(store.step, .reveal)

        // A push without a request id opens whatever plan is ready.
        let anyReady = keep(NextPlanStore())
        let openedWithoutId = await anyReady.openFromPush(requestId: "", apiClient: makeClient())
        XCTAssertTrue(openedWithoutId)
    }

    func testPushForAPlanNoLongerReadyStaysClosed() async {
        let client = makeClient()

        StubURLProtocol.handler = { _ in .status(200, body: Self.statusJSON("confirmed", planVersionId: "pv_next")) }
        let confirmed = keep(NextPlanStore())
        let openedConfirmed = await confirmed.openFromPush(requestId: "req_1", apiClient: client)
        XCTAssertFalse(openedConfirmed)
        XCTAssertFalse(confirmed.isPresented)

        // A newer build replaced the one the push was about.
        StubURLProtocol.handler = { _ in .status(200, body: Self.statusJSON("ready", id: "req_2", planVersionId: "pv_2")) }
        let replaced = keep(NextPlanStore())
        let openedReplaced = await replaced.openFromPush(requestId: "req_1", apiClient: client)
        XCTAssertFalse(openedReplaced)
        XCTAssertFalse(replaced.isPresented)

        StubURLProtocol.handler = { _ in .status(500, body: #"{"error":"boom"}"#) }
        let offline = keep(NextPlanStore())
        let openedOffline = await offline.openFromPush(requestId: "req_1", apiClient: client)
        XCTAssertFalse(openedOffline)
    }

    func testNextPlanPushQueuesTheRequest() {
        let store = keep(NotificationStore())
        store.receive(deepLink: "next_plan", payload: ["deep_link": "next_plan", "request_id": "req_7"])
        XCTAssertEqual(store.pendingDeepLink, .nextPlan)
        XCTAssertEqual(store.pendingNextPlanRequestId, "req_7")

        let withoutId = keep(NotificationStore())
        withoutId.receive(deepLink: "next_plan", payload: [:])
        XCTAssertEqual(withoutId.pendingNextPlanRequestId, "")
    }

    // MARK: - Store: Confirm

    func testConfirmStartsThePlanAndRefreshesHome() async throws {
        let summary = Self.goalSummaryJSON(kind: "goal")
        var confirmBody: [String: Any] = [:]
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/next/status":
                return .status(200, body: Self.readyJSON)
            case "/plan/version/pv_next":
                return .status(200, body: Self.planVersionJSON)
            case "/cycles/next/confirm":
                confirmBody = Self.body(of: request)
                return .status(200, body: #"{"status":"confirmed","cycle_id":"cyc_next","plan_version_id":"pv_next"}"#)
            case "/plan/goal-summary":
                return .status(200, body: summary)
            case "/plan/week":
                return .status(200, body: Self.planWeekJSON)
            case "/plan/today":
                return .status(404, body: #"{"error":"No plan day"}"#)
            default:
                return .status(404, body: "{}")
            }
        }
        let store = keep(NextPlanStore())
        let planStore = keep(PlanStore())
        let client = makeClient()
        let opened = await store.openFromPush(requestId: "req_1", apiClient: client)
        XCTAssertTrue(opened)
        await store.loadReveal(apiClient: client)
        guard case .loaded = store.reveal else { return XCTFail("expected the plan") }

        await store.confirm(apiClient: client, planStore: planStore)
        XCTAssertEqual(confirmBody as NSDictionary, ["plan_version_id": "pv_next"])
        XCTAssertEqual(store.confirmedPlanVersionId, "pv_next")
        XCTAssertFalse(store.isPresented)
        XCTAssertEqual(store.status?.status, "confirmed")
        XCTAssertNil(store.confirmError)
        XCTAssertEqual(planStore.goalSummary?.cycle_kind, "goal")
        XCTAssertEqual(planStore.currentPlanVersionId, "pv_next")
        XCTAssertFalse(planStore.hasPlanChanged)
        XCTAssertEqual(Set(StubURLProtocol.paths().suffix(4)),
                       ["/cycles/next/confirm", "/plan/goal-summary", "/plan/week", "/plan/today"])
    }

    func testConfirmRejectedKeepsTheReveal() async {
        let summary = Self.goalSummaryJSON(kind: "goal")
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/next/status": return .status(200, body: Self.readyJSON)
            case "/plan/version/pv_next": return .status(200, body: Self.planVersionJSON)
            case "/cycles/next/confirm": return .status(409, body: #"{"error":"There is no completed goal to follow"}"#)
            case "/plan/goal-summary": return .status(200, body: summary)
            default: return .status(404, body: "{}")
            }
        }
        let store = keep(NextPlanStore())
        let planStore = keep(PlanStore())
        let client = makeClient()
        _ = await store.openFromPush(requestId: nil, apiClient: client)
        await store.loadReveal(apiClient: client)
        await store.confirm(apiClient: client, planStore: planStore)

        XCTAssertEqual(store.confirmError, "This plan can't be started any more.")
        guard case .loaded = store.reveal else { return XCTFail("expected the plan to stay on screen") }
        XCTAssertNil(store.confirmedPlanVersionId)
        XCTAssertTrue(store.isPresented)
        XCTAssertEqual(planStore.goalSummary?.cycle_kind, "goal")
    }

    func testBuildConfirmedElsewhereFinishesTheFlow() async {
        let summary = Self.goalSummaryJSON(kind: "goal")
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/next": return .status(202, body: Self.accepted)
            case "/cycles/next/status": return .status(200, body: Self.statusJSON("confirmed", planVersionId: "pv_next"))
            case "/plan/goal-summary": return .status(200, body: summary)
            case "/plan/week": return .status(200, body: Self.planWeekJSON)
            default: return .status(404, body: "{}")
            }
        }
        let store = keep(NextPlanStore())
        let planStore = keep(PlanStore())
        let client = makeClient()
        await store.beginFitness(apiClient: client, planStore: planStore)
        await store.pollUntilSettled(apiClient: client, planStore: planStore, interval: .milliseconds(10))
        XCTAssertEqual(store.confirmedPlanVersionId, "pv_next")
        XCTAssertFalse(store.isPresented)
    }

    // MARK: - Helpers

    private func waitUntil(_ condition: () -> Bool) async throws {
        var tries = 0
        while !condition(), tries < 200 {
            try await Task.sleep(for: .milliseconds(10))
            tries += 1
        }
        XCTAssertTrue(condition(), "timed out waiting")
    }
}

/// Hands out scripted bodies in order, repeating the last one, across the URL
/// loading threads.
private final class ResponseSequence: @unchecked Sendable {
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
