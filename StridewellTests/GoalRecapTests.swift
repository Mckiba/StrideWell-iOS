//
//  GoalRecapTests.swift
//  StridewellTests
//
//  Goal recap decoding, the race result request body, the rules that turn
//  stats into display strings, the recap endpoints and the recap push link.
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
    }

    func testMissingRecapShowsEmptyState() async {
        StubURLProtocol.handler = { _ in .status(404, body: #"{"error":"Recap not found"}"#) }
        let store = keep(GoalRecapStore(cycleId: "cyc_1"))
        await store.load(apiClient: makeClient())
        guard case .empty = store.state else { return XCTFail("expected the empty state") }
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
