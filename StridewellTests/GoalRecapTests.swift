//
//  GoalRecapTests.swift
//  StridewellTests
//
//  Goal recap decoding, the race result request body, the rules that turn
//  stats into display strings, the recap endpoints, the recap store (polling,
//  stale responses, a saved result during the rebuild) and the recap push link.
//

import XCTest
@testable import Stridewell

@MainActor
final class GoalRecapTests: XCTestCase {

    // MARK: - Fixtures

    private static let statsJSON = """
    {
      "goal": {
        "label": "Lake Sammamish Half", "goal_type": "race", "race_date": "2026-03-07",
        "distance_m": 21097.5, "goal_time_s": 6000, "race_result": "detected", "did_not_race_reason": null,
        "finish_time_s": 5772, "goal_met": true, "margin_s": 228, "avg_pace_s_per_km": 274.0,
        "goal_pace_s_per_km": 284.4,
        "splits": [{ "lap": 1, "distance_m": 1000, "duration_s": 275, "pace_s_per_km": 275 }],
        "negative_split": true
      },
      "period": { "start_date": "2026-02-08", "end_date": "2026-03-07", "weeks": 4 },
      "volume": {
        "total_distance_m": 120000, "plan_distance_m": 112000, "extra_distance_m": 8000,
        "total_time_s": 40000, "runs": 16, "elevation_gain_m": 300,
        "weekly": [
          { "week_start": "2026-02-08", "distance_m": 30000, "plan_distance_m": 28000 },
          { "week_start": "2026-02-15", "distance_m": 40000, "plan_distance_m": 38000 },
          { "week_start": "2026-02-22", "distance_m": 28000, "plan_distance_m": 26000 },
          { "week_start": "2026-03-01", "distance_m": 22000, "plan_distance_m": 20000 }
        ],
        "biggest_week": { "week_start": "2026-02-15", "distance_m": 40000 }
      },
      "consistency": {
        "planned_sessions": 16, "completed_sessions": 15, "completion_rate": 0.9375,
        "longest_streak": 9, "weeks_on_target": 3
      },
      "long_runs": { "first_m": 9656, "longest_m": 19312 },
      "fitness": {
        "threshold_pace_start_s_per_km": 301.4, "threshold_pace_end_s_per_km": 280.9,
        "easy_pace_start_s_per_km": 379.0, "easy_pace_end_s_per_km": 361.0
      },
      "adjustments": { "count": 3, "by_trigger": { "missed_session": 2, "fatigue": 1 } }
    }
    """

    private static let narrativeJSON = """
    {
      "headline": "Consistency got you to the line.", "summary": "Steady weeks.",
      "went_well": ["Every long run done."], "to_work_on": ["Tempo pacing."],
      "carry_forward": ["Start tempo runs easier."],
      "next_step_suggestion": { "choice": "race", "reason": "Fitness is fresh." }
    }
    """

    /// Stats as the server keeps them after a result is saved and before the
    /// recap is rebuilt: still without the race result.
    private static let staleStatsJSON = statsJSON
        .replacingOccurrences(of: #""race_result": "detected""#, with: #""race_result": "pending""#)
        .replacingOccurrences(
            of: #""finish_time_s": 5772, "goal_met": true, "margin_s": 228, "avg_pace_s_per_km": 274.0"#,
            with: #""finish_time_s": null, "goal_met": null, "margin_s": null, "avg_pace_s_per_km": null"#
        )

    /// The response to a saved finish time.
    private static let savedResultJSON = """
    {
      "cycle_id": "cyc_1", "race_result": "manual", "did_not_race_reason": null, "finish_time_s": 5772,
      "goal_met": true, "recap_status": "pending", "headline": "You crushed it.",
      "message": "You finished in 1:36:12, 3:48 under your goal."
    }
    """

    private func recapJSON(
        status: String = "ready",
        goalType: String = "race",
        raceResult: String = "\"detected\"",
        stats: String = statsJSON,
        narrative: String = narrativeJSON
    ) -> String {
        """
        {
          "cycle_id": "cyc_1", "status": "\(status)", "goal_label": "Lake Sammamish Half",
          "goal_type": "\(goalType)", "start_date": "2026-02-08", "end_date": "2026-03-07",
          "completed_at": "2026-03-07 18:00:00+00", "race_result": \(raceResult),
          "did_not_race_reason": null, "headline": "You crushed it.",
          "message": "You finished in 1:36:12, 3:48 under your goal.",
          "stats": \(stats), "narrative": \(narrative), "seen_at": null, "dismissed_at": null
        }
        """
    }

    private func decode(_ json: String) throws -> GoalRecap {
        try JSONDecoder().decode(GoalRecap.self, from: Data(json.utf8))
    }

    // MARK: - Decoding

    func testDecodesReadyRecap() throws {
        let recap = try decode(recapJSON())
        XCTAssertEqual(recap.stats?.volume.weekly.count, 4)
        XCTAssertEqual(recap.stats?.adjustments.by_trigger["missed_session"], 2)
        XCTAssertEqual(recap.stats?.goal.splits.first?.lap, 1)
        XCTAssertEqual(recap.reviewState, .written(recap.narrative!))
    }

    func testReviewStates() throws {
        // Result pending: stats only, the review waits for the result.
        let awaiting = try decode(recapJSON(raceResult: "\"pending\"", narrative: "null"))
        XCTAssertEqual(awaiting.reviewState, .awaitingResult)
        XCTAssertNil(awaiting.narrative)

        // First build: no stats yet.
        let building = try decode(recapJSON(status: "pending", raceResult: "\"pending\"", stats: "null", narrative: "null"))
        XCTAssertNil(building.stats)
        XCTAssertEqual(building.reviewState, .awaitingResult)

        // Result just recorded: rebuilding.
        let writing = try decode(recapJSON(status: "pending", raceResult: "\"manual\"", narrative: "null"))
        XCTAssertEqual(writing.reviewState, .writing)

        // Ready without a narrative: the review could not be written.
        let unavailable = try decode(recapJSON(narrative: "null"))
        XCTAssertEqual(unavailable.reviewState, .unavailable)

        // Failed.
        let failed = try decode(recapJSON(status: "failed", stats: "null", narrative: "null"))
        XCTAssertTrue(failed.isFailed)
        XCTAssertEqual(failed.reviewState, .unavailable)
    }

    // MARK: - Request Body

    func testRaceResultBodyHasExactlyOneKey() throws {
        func body(_ request: RaceResultRequest) throws -> [String: Any] {
            let data = try JSONEncoder().encode(request)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let run = try body(.run("run_42"))
        XCTAssertEqual(run.count, 1)
        XCTAssertEqual(run["run_id"] as? String, "run_42")

        let time = try body(.finishTime(5772))
        XCTAssertEqual(time.count, 1)
        XCTAssertEqual(time["finish_time_s"] as? Int, 5772)

        let dnr = try body(.didNotRace(.dnf))
        XCTAssertEqual(dnr.count, 1)
        XCTAssertEqual(dnr["did_not_race"] as? String, "dnf")

        XCTAssertFalse(RaceResultRequest.finishTimeRange.contains(59))
        XCTAssertTrue(RaceResultRequest.finishTimeRange.contains(172_800))
        XCTAssertFalse(RaceResultRequest.finishTimeRange.contains(172_801))
    }

    // MARK: - Presentation

    func testRaceCardAndHeader() throws {
        let ready = GoalRecapPresentation(recap: try decode(recapJSON()), unit: .imperial)
        XCTAssertEqual(ready.kicker, "Goal completed")
        XCTAssertEqual(ready.weeks, 4)
        guard case .finished(let race) = ready.raceCard else { return XCTFail("expected a finished race") }
        XCTAssertEqual(race.finishTime, "1:36:12")
        XCTAssertEqual(race.margin, "3:48 under goal")
        XCTAssertEqual(race.distance, "13.1 mi")
        XCTAssertEqual(race.avgPace, "7:21 /mi")
        XCTAssertEqual(race.goalTime, "1:40:00")

        let pending = GoalRecapPresentation(recap: try decode(recapJSON(raceResult: "\"pending\"")), unit: .metric)
        XCTAssertEqual(pending.kicker, "Plan complete")
        XCTAssertEqual(pending.raceCard, .entry)

        let block = GoalRecapPresentation(recap: try decode(recapJSON(goalType: "fitness", raceResult: "null")), unit: .metric)
        XCTAssertNil(block.raceCard)

        XCTAssertEqual(GoalRecapPresentation.FinishedRace.marginText(-65), "1:05 over goal")
        XCTAssertEqual(GoalRecapPresentation.FinishedRace.marginText(0), "Right on goal")
    }

    func testPlanInNumbersShowsPlanDistanceAndExtraRunning() throws {
        let metric = GoalRecapPresentation(recap: try decode(recapJSON()), unit: .metric)
        XCTAssertEqual(metric.tiles.map(\.value), ["112.0 km", "16", "11h 6m", "94%"])
        XCTAssertEqual(metric.tiles.first?.label, "Plan distance")
        XCTAssertEqual(metric.detailRows, [
            .init(label: "Extra running", value: "8.0 km"),
            .init(label: "Biggest week", value: "40.0 km (week 2)"),
            .init(label: "Longest streak", value: "9 workouts"),
            .init(label: "Plan adjustments", value: "3"),
        ])
    }

    func testWeeklyBarsMarkTaperAndRaceWeek() throws {
        let race = GoalRecapPresentation(recap: try decode(recapJSON()), unit: .metric)
        XCTAssertEqual(race.weekBars.map(\.label), ["1", "2", "3", "Race"])
        XCTAssertEqual(race.weekBars.map(\.isTaper), [false, false, true, true])
        XCTAssertEqual(race.weekBars.map(\.isRaceWeek), [false, false, false, true])
        XCTAssertEqual(race.weeklyTitle, "Built from 30 to 40 km a week.")

        let imperial = GoalRecapPresentation(recap: try decode(recapJSON()), unit: .imperial)
        XCTAssertEqual(imperial.weeklyTitle, "Built from 19 to 25 miles a week.")

        let block = GoalRecapPresentation(recap: try decode(recapJSON(goalType: "fitness", raceResult: "null")), unit: .metric)
        XCTAssertFalse(block.hasTaper)
        XCTAssertEqual(block.weekBars.map(\.label), ["1", "2", "3", "4"])
    }

    func testFitnessGainsInUserUnits() throws {
        let imperial = GoalRecapPresentation(recap: try decode(recapJSON()), unit: .imperial)
        XCTAssertEqual(imperial.fitnessTitle, "Faster at every effort.")
        XCTAssertEqual(imperial.fitnessRows, [
            .init(label: "Threshold pace", value: "8:05 \u{2192} 7:32 /mi"),
            .init(label: "Easy pace", value: "10:10 \u{2192} 9:41 /mi"),
            .init(label: "Longest run", value: "6.0 \u{2192} 12.0 mi"),
        ])
        let metric = GoalRecapPresentation(recap: try decode(recapJSON()), unit: .metric)
        XCTAssertEqual(metric.fitnessRows.first?.value, "5:01 \u{2192} 4:41 /km")
    }

    // MARK: - Run Picker

    func testRunsAroundRaceDayComeFirst() {
        func run(_ id: String, _ start: String) -> Run {
            Run(id: id, provider: "strava", sport_type: "Run", title: nil, start_time: start,
                distance_m: 5000, duration_s: 1500, avg_pace_s_per_km: 300, elevation_gain_m: 0, route: nil)
        }
        let runs = [
            run("after", "2026-03-09T12:00:00Z"),
            run("race", "2026-03-07T12:00:00Z"),
            run("before", "2026-03-06T12:00:00Z"),
            run("old", "2026-02-20T12:00:00Z"),
        ]
        let groups = RunGroups(runs: runs, raceDate: "2026-03-07")
        XCTAssertEqual(groups.nearRace.map(\.id), ["race", "before", "after"])
        XCTAssertEqual(groups.other.map(\.id), ["old"])
        XCTAssertEqual(RunGroups(runs: runs, raceDate: nil).other.count, 4)
    }

    // MARK: - Endpoints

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

    func testSeenAndDismissAcceptNoContent() async {
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            return .status(204, body: "")
        }
        let client = makeClient()
        let seen = await client.markRecapSeen(cycleId: "cyc_1")
        let dismissed = await client.dismissRecap(cycleId: "cyc_1")
        XCTAssertTrue(seen.isOk)
        XCTAssertTrue(dismissed.isOk)
        XCTAssertEqual(StubURLProtocol.paths(), ["/cycles/cyc_1/recap/seen", "/cycles/cyc_1/recap/dismiss"])
    }

    func testAlreadyRecordedResultReloadsTheRecap() async {
        let recap = recapJSON()
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/cyc_1/race-result":
                return .status(409, body: #"{"error":"The race result is already recorded"}"#)
            case "/cycles/cyc_1/recap":
                return .status(200, body: recap)
            default:
                return .status(404, body: "{}")
            }
        }
        let store = keep(GoalRecapStore(cycleId: "cyc_1"))
        let message = await store.submit(.finishTime(5772), apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertEqual(message, "Your race result is already recorded.")
        XCTAssertEqual(store.recap?.race_result, "detected")
        XCTAssertFalse(store.isSubmitting)
        // Home's goal card and widget are behind too.
        XCTAssertEqual(StubURLProtocol.paths(),
                       ["/cycles/cyc_1/race-result", "/plan/goal-summary", "/cycles/cyc_1/recap"])
    }

    func testRejectedResultMakesNoOtherRequest() async {
        StubURLProtocol.handler = { _ in .status(400, body: #"{"error":"finish_time_s out of range"}"#) }
        let store = keep(GoalRecapStore(cycleId: "cyc_1"))
        let message = await store.submit(.finishTime(5772), apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertEqual(message, "That result wasn't accepted. Check it and try again.")
        XCTAssertNil(store.recordedResult)
        XCTAssertEqual(StubURLProtocol.paths(), ["/cycles/cyc_1/race-result"])
    }

    func testMissingRecapShowsEmptyState() async {
        StubURLProtocol.handler = { _ in .status(404, body: #"{"error":"Recap not found"}"#) }
        let store = keep(GoalRecapStore(cycleId: "cyc_1"))
        await store.load(apiClient: makeClient())
        guard case .empty = store.state else { return XCTFail("expected the empty state") }
    }

    // MARK: - Store

    func testStaleStatsFixtureHasNoResult() throws {
        let goal = try XCTUnwrap(decode(recapJSON(stats: Self.staleStatsJSON)).stats?.goal)
        XCTAssertEqual(goal.race_result, "pending")
        XCTAssertNil(goal.finish_time_s)
        XCTAssertNil(goal.avg_pace_s_per_km)
    }

    func testRecordedResultShowsUntilTheRecapIsRebuilt() async throws {
        let rebuilding = recapJSON(status: "pending", raceResult: "\"manual\"",
                                   stats: Self.staleStatsJSON, narrative: "null")
        let saved = Self.savedResultJSON
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/cyc_1/race-result": return .status(200, body: saved)
            case "/cycles/cyc_1/recap": return .status(200, body: rebuilding)
            default: return .status(404, body: "{}")
            }
        }
        let store = keep(GoalRecapStore(cycleId: "cyc_1"))
        let message = await store.submit(.finishTime(5772), apiClient: makeClient(), planStore: keep(PlanStore()))
        XCTAssertNil(message)
        XCTAssertTrue(store.needsPolling)
        XCTAssertEqual(StubURLProtocol.paths(),
                       ["/cycles/cyc_1/race-result", "/plan/goal-summary", "/cycles/cyc_1/recap"])
        let recap = try XCTUnwrap(store.recap)

        let withSaved = GoalRecapPresentation(recap: recap, unit: .imperial, recordedResult: store.recordedResult)
        guard case .finished(let race) = withSaved.raceCard else { return XCTFail("expected the saved time") }
        XCTAssertEqual(race.finishTime, "1:36:12")
        XCTAssertEqual(race.margin, "3:48 under goal")
        XCTAssertEqual(race.avgPace, "7:20 /mi")
        XCTAssertEqual(race.goalTime, "1:40:00")

        // Opened again later, without the saved result: the card waits for the rebuild.
        XCTAssertEqual(GoalRecapPresentation(recap: recap, unit: .imperial).raceCard, .loading)

        // A failed rebuild keeps the saved time.
        let failed = try decode(recapJSON(status: "failed", raceResult: "\"manual\"",
                                          stats: Self.staleStatsJSON, narrative: "null"))
        XCTAssertEqual(
            GoalRecapPresentation(recap: failed, unit: .imperial, recordedResult: store.recordedResult).raceCard,
            withSaved.raceCard
        )

        // Once rebuilt, the stats take over.
        let rebuilt = try decode(recapJSON(raceResult: "\"manual\""))
        let final = GoalRecapPresentation(recap: rebuilt, unit: .imperial, recordedResult: store.recordedResult)
        guard case .finished(let rebuiltRace) = final.raceCard else { return XCTFail("expected the rebuilt time") }
        XCTAssertEqual(rebuiltRace.avgPace, "7:21 /mi")
    }

    func testRecapFetchedBeforeTheSaveIsDiscarded() async throws {
        let beforeSave = recapJSON(raceResult: "\"pending\"", stats: Self.staleStatsJSON, narrative: "null")
        let afterSave = recapJSON(status: "pending", raceResult: "\"manual\"",
                                  stats: Self.staleStatsJSON, narrative: "null")
        let saved = Self.savedResultJSON
        let recapRequests = RequestCounter()
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/cycles/cyc_1/race-result":
                return .status(200, body: saved)
            case "/cycles/cyc_1/recap":
                // The first fetch leaves before the save and lands after it.
                return recapRequests.next() == 1
                    ? .delayed(0.5, .status(200, body: beforeSave))
                    : .status(200, body: afterSave)
            default:
                return .status(404, body: "{}")
            }
        }
        let client = makeClient()
        let store = keep(GoalRecapStore(cycleId: "cyc_1"))
        let slowLoad = Task { await store.load(apiClient: client) }
        try await waitUntil { StubURLProtocol.paths().count == 1 }

        _ = await store.submit(.finishTime(5772), apiClient: client, planStore: keep(PlanStore()))
        XCTAssertEqual(store.recap?.race_result, "manual")

        await slowLoad.value
        XCTAssertEqual(store.recap?.race_result, "manual")
        XCTAssertNotEqual(GoalRecapPresentation(recap: try XCTUnwrap(store.recap), unit: .metric).raceCard, .entry)
    }

    func testPollingStopsOnceTheRecapIsBuilt() async {
        let building = recapJSON(status: "pending", raceResult: "\"manual\"",
                                 stats: Self.staleStatsJSON, narrative: "null")
        let ready = recapJSON(raceResult: "\"manual\"")
        let recapRequests = RequestCounter()
        StubURLProtocol.handler = { _ in .status(200, body: recapRequests.next() < 3 ? building : ready) }

        let store = keep(GoalRecapStore(cycleId: "cyc_1"))
        await store.pollWhilePending(apiClient: makeClient(), interval: .milliseconds(10))
        XCTAssertEqual(StubURLProtocol.paths().count, 3)
        XCTAssertEqual(store.recap?.status, "ready")
        XCTAssertFalse(store.needsPolling)
    }

    func testPollingStopsWhenTheRebuildFails() async {
        let failed = recapJSON(status: "failed", raceResult: "\"manual\"",
                               stats: Self.staleStatsJSON, narrative: "null")
        StubURLProtocol.handler = { _ in .status(200, body: failed) }

        let store = keep(GoalRecapStore(cycleId: "cyc_1"))
        await store.pollWhilePending(apiClient: makeClient(), interval: .milliseconds(10))
        XCTAssertEqual(StubURLProtocol.paths().count, 1)
        XCTAssertFalse(store.needsPolling)
    }

    func testPollingStopsWhenCancelled() async throws {
        let building = recapJSON(status: "pending", raceResult: "\"manual\"",
                                 stats: Self.staleStatsJSON, narrative: "null")
        StubURLProtocol.handler = { _ in .status(200, body: building) }
        let client = makeClient()
        let store = keep(GoalRecapStore(cycleId: "cyc_1"))

        let polling = Task { await store.pollWhilePending(apiClient: client, interval: .milliseconds(10)) }
        try await waitUntil { StubURLProtocol.paths().count >= 2 }
        polling.cancel()
        await polling.value

        let requests = StubURLProtocol.paths().count
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(StubURLProtocol.paths().count, requests)
        XCTAssertTrue(store.needsPolling)
    }

    func testErrorMessages() {
        XCTAssertEqual(GoalRecapStore.errorMessage(status: 400, fallback: "Bad"),
                       "That result wasn't accepted. Check it and try again.")
        XCTAssertEqual(GoalRecapStore.errorMessage(status: 404, fallback: "Missing"), "We couldn't find this plan.")
        XCTAssertEqual(GoalRecapStore.errorMessage(status: 409, fallback: "Taken"),
                       "Your race result is already recorded.")
        XCTAssertEqual(GoalRecapStore.errorMessage(status: 422, fallback: "Bad run"),
                       "We couldn't find that run. Pick another one.")
        XCTAssertEqual(GoalRecapStore.errorMessage(status: 500, fallback: "Server error"), "Server error")
    }

    func testMarkSeenAndBlankCycle() async {
        StubURLProtocol.handler = { _ in .status(204, body: "") }
        let client = makeClient()

        await keep(GoalRecapStore(cycleId: "cyc_1")).markSeen(apiClient: client)
        XCTAssertEqual(StubURLProtocol.paths(), ["/cycles/cyc_1/recap/seen"])

        StubURLProtocol.reset()
        let blank = keep(GoalRecapStore(cycleId: " "))
        await blank.load(apiClient: client)
        await blank.markSeen(apiClient: client)
        guard case .empty = blank.state else { return XCTFail("expected the empty state") }
        XCTAssertEqual(StubURLProtocol.paths(), [])
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        var tries = 0
        while !condition(), tries < 200 {
            try await Task.sleep(for: .milliseconds(10))
            tries += 1
        }
        XCTAssertTrue(condition(), "timed out waiting")
    }

    // MARK: - Push

    func testRecapPushQueuesTheCycle() {
        let store = keep(NotificationStore())
        store.receive(deepLink: "goal_recap", payload: ["deep_link": "goal_recap", "cycle_id": "cyc_9"])
        XCTAssertEqual(store.pendingDeepLink, .goalRecap)
        XCTAssertEqual(store.pendingRecapCycleId, "cyc_9")

        let withoutCycle = keep(NotificationStore())
        withoutCycle.receive(deepLink: "goal_recap", payload: [:])
        XCTAssertEqual(withoutCycle.pendingDeepLink, .goalRecap)
        XCTAssertNil(withoutCycle.pendingRecapCycleId)

        let unknown = keep(NotificationStore())
        unknown.receive(deepLink: "something_new", payload: nil)
        XCTAssertNil(unknown.pendingDeepLink)
    }
}

/// Counts requests across the URL loading threads.
private final class RequestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
}
