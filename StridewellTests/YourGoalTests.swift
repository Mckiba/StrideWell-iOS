//
//  YourGoalTests.swift
//  StridewellTests
//
//  Changing or ending the active goal: the "Your goal" card and screen, the
//  same-race request, what the flow says during a goal, and the store's
//  handling of a rejected, failed or confirmed change.
//

import XCTest
@testable import Stridewell

@MainActor
final class YourGoalTests: XCTestCase {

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

    private func planStore(goal: GoalSummary? = .sampleActiveRace) -> PlanStore {
        let store = keep(PlanStore())
        store.reset()
        if let goal { store.setGoalSummary(goal) }
        return store
    }

    // MARK: - Fixtures

    nonisolated private static func statusJSON(_ status: String, created: String = "2026-12-21 10:00:00.123+00",
                                               planVersionId: String? = nil) -> String {
        let version = planVersionId.map { "\"\($0)\"" } ?? "null"
        return """
        { "request_id": "req_1", "choice": "race", "status": "\(status)", "plan_version_id": \(version),
          "cycle_id": null, "created_at": "\(created)", "same_race": true, "race_date": "2027-05-16",
          "race_distance_m": 42195, "race_name": "Vancouver Marathon", "goal_time_s": 13500 }
        """
    }

    /// The summary once a goal has ended: easy running, with no completed goal.
    nonisolated private static let recoveryJSON = """
    { "goal_type": "fitness", "goal_race_date": null, "goal_race_distance_m": null, "goal_race_distance_label": null,
      "plan_start_date": "2026-12-21", "horizon_days": 28, "weeks_elapsed": 0, "weeks_remaining": 4,
      "runs_completed": 0, "runs_planned_to_date": 0, "distance_completed_m": 0, "cycle_id": "cyc_recovery",
      "cycle_kind": "recovery", "cycle_status": "active", "cycle_goal_type": "fitness",
      "goal_label": "Easy maintenance", "goal_time_s": null, "end_date": null, "days_until_end": null,
      "is_final_week": false, "completion": null }
    """

    nonisolated private static let planWeekJSON = """
    { "plan_version_id": "pv_easy", "start_date": "2026-12-21", "days": [] }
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

    private func encoded(_ request: NextPlanRequest) throws -> NSDictionary {
        let data = try JSONEncoder().encode(request)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    // MARK: - Card

    func testCardShowsTheRaceDateAndWeek() {
        let race = YourGoalPresentation(summary: .sampleActiveRace, unit: .imperial)
        XCTAssertEqual(race.row(status: nil),
                       .init(title: "Vancouver Marathon", caption: "May 2 - Week 6 of 12", opensPlan: false))

        let block = YourGoalPresentation(summary: .sampleActiveFitness, unit: .imperial)
        XCTAssertEqual(block.row(status: nil).caption, "Week 3 of 8")

        // The last day of a plan has every week behind it.
        let done = YourGoalPresentation(summary: .sampleActive(weeksElapsed: 12), unit: .imperial)
        XCTAssertEqual(done.cardCaption, "May 2 - Week 12 of 12")
    }

    func testCardShowsARequestedPlan() {
        let race = YourGoalPresentation(summary: .sampleActiveRace, unit: .imperial)
        XCTAssertEqual(race.row(status: .sampleSameRace(status: "building")),
                       .init(title: "Your updated plan is being built", caption: "We'll let you know when it's ready",
                             opensPlan: true))
        XCTAssertEqual(race.row(status: .sampleSameRace(status: "ready")).title, "Your updated plan is ready")

        let next = NextPlanStatus(status: "ready", choice: "fitness", plan_version_id: "pv_next")
        XCTAssertEqual(race.row(status: next),
                       .init(title: "Your next plan is ready", caption: "Review it before you switch", opensPlan: true))

        for closed in ["none", "failed", "confirmed", "superseded", "paused"] {
            XCTAssertEqual(race.row(status: .sampleSameRace(status: closed)).title, "Vancouver Marathon", closed)
        }
    }

    // MARK: - Screen

    func testHeaderAndStats() {
        let race = YourGoalPresentation(summary: .sampleActiveRace, unit: .imperial)
        XCTAssertEqual(race.subtitle, "May 2, 2027 - goal 3:45:00")
        XCTAssertEqual(race.stats, [.init(value: "6 of 12", label: "Week"), .init(value: "148 mi", label: "So far"),
                                    .init(value: "22", label: "Runs")])

        let block = YourGoalPresentation(summary: .sampleActive(isRace: false, runs: 1, distanceM: 8_000), unit: .metric)
        XCTAssertNil(block.subtitle)
        XCTAssertEqual(block.stats[1].value, "8 km")
        XCTAssertEqual(block.stats[2], .init(value: "1", label: "Run"))
    }

    func testOptionsForARaceAndABlock() {
        let race = YourGoalPresentation(summary: .sampleActiveRace, unit: .imperial)
        XCTAssertEqual(race.options, [.sameRace, .newRace, .fitness])
        XCTAssertEqual(race.options.map(race.title),
                       ["Move the date or goal time", "Train for a different race", "Build fitness instead"])
        XCTAssertEqual(race.message(for: .fitness), "An 8-week block with no race. This goal moves to past plans.")

        let block = YourGoalPresentation(summary: .sampleActiveFitness, unit: .imperial)
        XCTAssertEqual(block.options.map(block.title), ["Train for a different race", "Start a new 8-week block"])
        XCTAssertNil(block.sameRaceDraft)
    }

    func testAGoalWithoutRunsIsNotPromisedToPastPlans() {
        let empty = YourGoalPresentation(summary: .sampleActiveNoRuns, unit: .imperial)
        XCTAssertEqual(empty.message(for: .newRace), "Pick a race and get a new plan.")
        XCTAssertEqual(empty.endMessage, "Your plan switches to easy running.")
    }

    func testEndMessageNamesTheDistance() {
        XCTAssertEqual(YourGoalPresentation(summary: .sampleActiveRace, unit: .imperial).endMessage,
                       "Your plan switches to easy running. Your 148 miles stay in past plans.")
        XCTAssertEqual(YourGoalPresentation(summary: .sampleActiveRace, unit: .metric).endMessage,
                       "Your plan switches to easy running. Your 238 km stay in past plans.")
        XCTAssertEqual(YourGoalPresentation(summary: .sampleActive(runs: 1, distanceM: 1609.344), unit: .imperial).endMessage,
                       "Your plan switches to easy running. Your 1 mile stays in past plans.")
    }

    // MARK: - Same Race Request

    func testSameRaceKeepsTheDistanceAndLeavesOutTheName() throws {
        var draft = try XCTUnwrap(YourGoalPresentation(summary: .sampleActiveRace, unit: .metric).sameRaceDraft)
        XCTAssertTrue(draft.isDistanceFixed)
        draft.date = try XCTUnwrap(DateUtils.parse("2027-05-16"))
        XCTAssertEqual(try encoded(draft.request), ["choice": "race", "same_race": true, "race_date": "2027-05-16",
                                                    "race_distance_m": 42195, "goal_time_s": 13500])

        draft.goalTimeS = nil
        XCTAssertNil(try encoded(draft.request)["goal_time_s"])

        // A new race never carries the key.
        draft.isSameRace = false
        XCTAssertNil(try encoded(draft.request)["same_race"])
    }

    func testExactRaceDistanceIsSentUnchanged() throws {
        var summary = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(GoalSummary.sampleActiveRace))
                                    as? [String: Any])
        summary["goal_race_distance_m"] = 21097.5
        let half = try JSONDecoder().decode(GoalSummary.self, from: JSONSerialization.data(withJSONObject: summary))
        let draft = try XCTUnwrap(YourGoalPresentation(summary: half, unit: .metric).sameRaceDraft)
        XCTAssertEqual(draft.request.race_distance_m, 21097.5)
        XCTAssertEqual(draft.distanceName(unit: .metric), "Half")

        var odd = draft
        odd.distanceM = 16_093
        XCTAssertEqual(odd.distanceName(unit: .imperial), "10.0 mi")
    }

    // MARK: - Status

    func testDecodesTheRequestedRace() throws {
        let status = try JSONDecoder().decode(NextPlanStatus.self, from: Data(Self.statusJSON("building").utf8))
        XCTAssertTrue(status.isSameRace)
        XCTAssertEqual(NextPlanRequest(status: status),
                       .sameRace(date: "2027-05-16", distanceM: 42195, goalTimeS: 13500))

        // An older server sends none of the race fields.
        let bare = try JSONDecoder().decode(NextPlanStatus.self,
                                            from: Data(#"{"status":"failed","choice":"race","extra":1}"#.utf8))
        XCTAssertFalse(bare.isSameRace)
        XCTAssertNil(NextPlanRequest(status: bare))
        XCTAssertNil(NextPlanRequest(status: NextPlanStatus(status: "ready", choice: "triathlon")))
    }

    func testOnlyARecentFailureIsOffered() throws {
        let failed = try JSONDecoder().decode(NextPlanStatus.self, from: Data(Self.statusJSON("failed").utf8))
        let built = try XCTUnwrap(DateUtils.parseServerTimestamp("2026-12-21 10:00:00.123+00"))
        XCTAssertTrue(failed.isRecentFailure(now: built.addingTimeInterval(3600)))
        XCTAssertFalse(failed.isRecentFailure(now: built.addingTimeInterval(4 * 24 * 3600)))
        XCTAssertFalse(NextPlanStatus.sampleSameRace(status: "ready").isRecentFailure(now: built))
        XCTAssertFalse(NextPlanStatus(status: "failed", choice: "fitness").isRecentFailure(now: built), "no date")
    }

    func testServerTimestamps() {
        let expected = ISO8601DateFormatter().date(from: "2026-12-21T10:00:00Z")
        for text in ["2026-12-21 10:00:00+00", "2026-12-21 10:00:00.123456+00", "2026-12-21T10:00:00Z",
                     "2026-12-21 12:00:00+02:00"] {
            XCTAssertEqual(DateUtils.parseServerTimestamp(text), expected, text)
        }
        XCTAssertNil(DateUtils.parseServerTimestamp("yesterday"))
    }

    // MARK: - Flow Copy

    private func closing(_ status: NextPlanStatus?, goal: GoalSummary = .sampleActiveRace) -> String? {
        NextPlanFlowCopy.make(status: status, goal: goal).closing
    }

    func testClosingSentences() {
        XCTAssertEqual(closing(.sampleSameRace(status: "ready")),
                       "Your race moves to May 16. The 5 weeks you have trained still count.")

        let sameDay = { (goalTime: Int?) in
            NextPlanStatus(status: "ready", choice: "race", plan_version_id: "pv", same_race: true,
                           race_date: "2027-05-02", race_distance_m: 42195, goal_time_s: goalTime)
        }
        XCTAssertEqual(closing(sameDay(13_200)), "Your goal time is now 3:40:00. The 5 weeks you have trained still count.")
        XCTAssertEqual(closing(sameDay(nil)), "Your plan no longer has a goal time. The 5 weeks you have trained still count.")

        XCTAssertEqual(closing(.sampleSameRace(status: "ready"), goal: .sampleActive(weeksElapsed: 1)),
                       "Your race moves to May 16. The week you have trained still counts.")
        XCTAssertEqual(closing(.sampleSameRace(status: "ready"), goal: .sampleActive(weeksElapsed: 0)),
                       "Your race moves to May 16.")

        let fitness = NextPlanStatus(status: "ready", choice: "fitness", plan_version_id: "pv")
        XCTAssertEqual(closing(fitness), "Vancouver Marathon ends here and moves to past plans.")
        XCTAssertEqual(closing(fitness, goal: .sampleActiveNoRuns), "Vancouver Marathon ends here.")
    }

    func testCopyDuringAGoalSaysTheCurrentPlanStays() throws {
        let update = NextPlanFlowCopy.make(status: .sampleSameRace(status: "building"), goal: .sampleActiveRace)
        XCTAssertEqual(update.buildingTitle, "Updating your plan")
        XCTAssertTrue(update.buildingMessage.hasPrefix("Your current plan stays until you confirm the new one."))
        XCTAssertEqual(update.failedMessage, "Your current plan is unchanged.")

        // After a goal there is no current plan to keep.
        let recovery = try JSONDecoder().decode(GoalSummary.self, from: Data(Self.recoveryJSON.utf8))
        XCTAssertEqual(NextPlanFlowCopy.make(status: nil, goal: recovery), .afterGoal)
        XCTAssertNil(NextPlanFlowCopy.afterGoal.closing)
    }

    // MARK: - Store: Changing

    func testConflictDuringAGoalShowsTheServersText() async throws {
        let summary = try XCTUnwrap(String(data: JSONEncoder().encode(GoalSummary.sampleActiveFitness), encoding: .utf8))
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/next": return .status(409, body: #"{"error":"This is not the race the current plan is for"}"#)
            case "/cycles/next/status": return .status(200, body: #"{"status":"none"}"#)
            case "/plan/goal-summary": return .status(200, body: summary)
            default: return .status(404, body: "{}")
            }
        }
        let store = keep(NextPlanStore())
        let planStore = planStore()
        var draft = try XCTUnwrap(YourGoalPresentation(summary: .sampleActiveRace, unit: .metric).sameRaceDraft)
        draft.date = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 90, to: Date()))
        store.beginRace(prefill: draft)
        await store.submitRace(apiClient: makeClient(), planStore: planStore)

        XCTAssertEqual(store.step, .raceGoal)
        XCTAssertEqual(store.raceError, "This is not the race the current plan is for")
        XCTAssertEqual(planStore.goalSummary?.goalName, "Fitness", "what is on screen catches up")
    }

    func testFailedBuildDuringAGoalRetriesFromTheStatus() async {
        StubURLProtocol.handler = { _ in .status(200, body: Self.statusJSON("building")) }
        let store = keep(NextPlanStore())
        let client = makeClient()
        let planStore = planStore()
        await store.refreshStatus(apiClient: client)
        XCTAssertTrue(store.resume())

        StubURLProtocol.handler = { _ in .status(200, body: Self.statusJSON("failed")) }
        await store.pollUntilSettled(apiClient: client, planStore: planStore, interval: .milliseconds(10))
        let expected = NextPlanRequest.sameRace(date: "2027-05-16", distanceM: 42195, goalTimeS: 13500)
        guard case .failed(_, let retry) = store.step else { return XCTFail("expected the failed step") }
        XCTAssertEqual(retry, .resubmit(expected))
        XCTAssertTrue(planStore.isGoalActive, "a failed build leaves the goal alone")
    }

    func testRetryingAFailedBuildAfterARelaunchSendsTheSameRequest() async {
        StubURLProtocol.handler = { _ in .status(200, body: Self.statusJSON("failed")) }
        let store = keep(NextPlanStore())
        let client = makeClient()
        await store.refreshStatus(apiClient: client)

        var posted: [String: Any] = [:]
        StubURLProtocol.handler = { request in
            posted = Self.body(of: request)
            return .status(202, body: #"{"choice":"race","request_id":"req_2","status":"building"}"#)
        }
        await store.retryFailedBuild(apiClient: client, planStore: planStore())
        XCTAssertEqual(posted as NSDictionary, ["choice": "race", "same_race": true, "race_date": "2027-05-16",
                                                "race_distance_m": 42195, "goal_time_s": 13500])
        XCTAssertTrue(store.isPresented)
        XCTAssertEqual(store.step, .building)
        XCTAssertEqual(store.pollKey, "req_2")
        XCTAssertEqual(store.status?.race_date, "2027-05-16", "the closing sentence needs it")
    }

    // MARK: - Store: Ending

    func testEndingAGoalReloadsThePlan() async {
        var method: String? = nil
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/cyc_active/end":
                method = request.httpMethod
                return .status(200, body: """
                    {"cycle_id":"cyc_active","status":"ended_early","recovery_cycle_id":"cyc_recovery","plan_version_id":"pv_easy"}
                    """)
            case "/plan/goal-summary": return .status(200, body: Self.recoveryJSON)
            case "/plan/week": return .status(200, body: Self.planWeekJSON)
            case "/plan/today": return .status(404, body: #"{"error":"No plan day"}"#)
            case "/cycles/next/status": return .status(200, body: #"{"status":"none"}"#)
            default: return .status(404, body: "{}")
            }
        }
        let store = keep(NextPlanStore())
        let planStore = planStore()
        let error = await store.endGoal(cycleId: "cyc_active", apiClient: makeClient(), planStore: planStore)
        XCTAssertNil(error)
        XCTAssertEqual(method, "POST")
        XCTAssertEqual(store.endedGoalCycleId, "cyc_active")
        XCTAssertFalse(planStore.isGoalActive)
        XCTAssertEqual(planStore.goalSummary?.isRecovering, true)
        XCTAssertEqual(planStore.currentPlanVersionId, "pv_easy")
        XCTAssertFalse(planStore.hasPlanChanged)
        XCTAssertEqual(Set(StubURLProtocol.paths()),
                       ["/cycles/cyc_active/end", "/plan/goal-summary", "/plan/week", "/plan/today", "/cycles/next/status"])
    }

    func testAGoalThatCannotBeEndedSaysWhy() async {
        StubURLProtocol.handler = { request in
            request.url?.path == "/plan/goal-summary"
                ? .status(200, body: Self.recoveryJSON)
                : .status(409, body: #"{"error":"This goal is not active"}"#)
        }
        let store = keep(NextPlanStore())
        let planStore = planStore()
        let conflict = await store.endGoal(cycleId: "cyc_active", apiClient: makeClient(), planStore: planStore)
        XCTAssertEqual(conflict, "This goal is not active")
        XCTAssertNil(store.endedGoalCycleId)
        XCTAssertFalse(planStore.isGoalActive, "the ended goal leaves the screen")

        // Offline nothing changes.
        StubURLProtocol.reset()
        StubURLProtocol.handler = { _ in .failure(.notConnectedToInternet) }
        planStore.setGoalSummary(.sampleActiveRace)
        let offline = await store.endGoal(cycleId: "cyc_active", apiClient: makeClient(), planStore: planStore)
        XCTAssertNotNil(offline)
        XCTAssertTrue(planStore.isGoalActive)
        XCTAssertEqual(StubURLProtocol.paths(), ["/cycles/cyc_active/end"])
    }
}
