//
//  RecapShareTests.swift
//  StridewellTests
//
//  The recap of a goal ended early, and the card "Share recap" makes from a
//  completed goal's recap.
//

import XCTest
@testable import Stridewell

@MainActor
final class RecapShareTests: XCTestCase {

    // MARK: - Ended Early

    func testEndedGoalShowsNumbersOnly() {
        let recap = GoalRecap.sampleEndedEarly
        let ended = GoalRecapPresentation(recap: recap, unit: .imperial)
        XCTAssertTrue(recap.isEndedEarly)
        XCTAssertEqual(ended.kicker, "Goal ended early")
        XCTAssertEqual(ended.subtitle, "Jun 1 - Jul 5, 2026 - 5 weeks")
        XCTAssertNil(ended.raceCard)
        XCTAssertEqual(ended.weeklyTitle, "Five weeks of running.")
        XCTAssertFalse(ended.hasTaper)
        XCTAssertEqual(ended.weekBars.map(\.label), ["1", "2", "3", "4", "5"])
        XCTAssertEqual(ended.fitnessTitle, "Faster than you started.")
        XCTAssertEqual(ended.detailRows.map(\.label), ["Biggest week", "Longest streak"])
        XCTAssertNil(RecapShareCard(recap: recap, unit: .imperial))
    }

    func testCycleStatusDecodes() throws {
        func recap(_ cycleStatus: String?, raceResult: String = "pending") throws -> GoalRecap {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(GoalRecap.sampleResultPending))
                                     as? [String: Any])
            json["cycle_status"] = cycleStatus
            json["race_result"] = raceResult
            return try JSONDecoder().decode(GoalRecap.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let ended = try recap("ended_early")
        XCTAssertTrue(ended.isEndedEarly)
        XCTAssertFalse(ended.isResultPending, "a goal ended early waits for no result")

        // An older server leaves it out, and a new value is no reason to hide anything.
        for status in [nil, "completed", "paused"] as [String?] {
            XCTAssertFalse(try recap(status).isEndedEarly)
            XCTAssertTrue(try recap(status).isResultPending)
        }
    }

    // MARK: - Share Card

    func testRaceCard() throws {
        let card = try XCTUnwrap(RecapShareCard(recap: .sampleReady, unit: .imperial))
        XCTAssertEqual(card.style, .race)
        XCTAssertEqual(card.status, "Goal completed")
        XCTAssertEqual(card.headline, "1:36:12")
        XCTAssertEqual(card.detail, "3:48 under goal")
        XCTAssertEqual(card.title, "Lake Sammamish Half Marathon")
        XCTAssertEqual(card.dates, "March 7, 2026")
        XCTAssertEqual(card.stats, [.init(value: "10", label: "weeks"), .init(value: "285 mi", label: "trained"),
                                    .init(value: "46", label: "runs"), .init(value: "7:21", label: "per mile")])
        XCTAssertEqual(card.bars.count, 10)
        XCTAssertEqual(card.bars.map(\.height).max(), 1)
        XCTAssertEqual(card.bars.map(\.isTaper), Array(repeating: false, count: 8) + [true, false])
        XCTAssertEqual(card.bars.last?.isRaceWeek, true)

        let metric = try XCTUnwrap(RecapShareCard(recap: .sampleReady, unit: .metric))
        XCTAssertEqual(metric.stats[1].value, "459 km")
        XCTAssertEqual(metric.stats[3], .init(value: "4:34", label: "per km"))
    }

    func testMissedGoalLeavesOutTheMargin() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(GoalRecap.sampleReady))
                                 as? [String: Any])
        var stats = try XCTUnwrap(json["stats"] as? [String: Any])
        var goal = try XCTUnwrap(stats["goal"] as? [String: Any])
        goal["goal_met"] = false
        goal["margin_s"] = -65
        stats["goal"] = goal
        json["stats"] = stats
        let missed = try JSONDecoder().decode(GoalRecap.self, from: JSONSerialization.data(withJSONObject: json))
        let card = try XCTUnwrap(RecapShareCard(recap: missed, unit: .metric))
        XCTAssertEqual(card.style, .race)
        XCTAssertNil(card.detail)
    }

    func testFitnessBlockCard() throws {
        let card = try XCTUnwrap(RecapShareCard(recap: .sampleFitness, unit: .imperial))
        XCTAssertEqual(card.style, .training)
        XCTAssertEqual(card.status, "Block complete")
        XCTAssertEqual(card.headline, "144 mi")
        XCTAssertEqual(card.detail, "8 weeks of building fitness")
        XCTAssertEqual(card.dates, "January 5 - March 1, 2026")
        // The easy pace got slower, so there is no gain to show.
        XCTAssertEqual(card.stats, [.init(value: "8", label: "weeks"), .init(value: "32", label: "runs"),
                                    .init(value: "22 mi", label: "biggest week")])
    }

    func testRaceThatWasNotRun() throws {
        let card = try XCTUnwrap(RecapShareCard(recap: .samplePostponed, unit: .imperial))
        XCTAssertEqual(card.style, .training)
        XCTAssertEqual(card.status, "Plan complete")
        XCTAssertEqual(card.detail, "10 weeks of training")
        XCTAssertEqual(card.stats.last, .init(value: "29 sec", label: "faster per mile"))
        XCTAssertFalse(card.bars.contains { $0.isTaper || $0.isRaceWeek })
        XCTAssertEqual(RecapShareCard(recap: .samplePostponed, unit: .metric)?.stats.last,
                       .init(value: "18 sec", label: "faster per km"))
    }

    func testNothingToShareYet() {
        XCTAssertNil(RecapShareCard(recap: .sampleResultPending, unit: .metric))
        XCTAssertNil(RecapShareCard(recap: .sampleBuilding, unit: .metric))
        XCTAssertNil(RecapShareCard(recap: .sampleWriting, unit: .metric), "the stats don't have the result yet")
        XCTAssertNotNil(RecapShareCard(recap: .sampleNoNarrative, unit: .metric))
    }

    func testImageIs1080By1350() throws {
        for recap in [GoalRecap.sampleReady, .sampleFitness] {
            let card = try XCTUnwrap(RecapShareCard(recap: recap, unit: .imperial))
            let image = try XCTUnwrap(RecapShareImage(card: card))
            let decoded = try XCTUnwrap(UIImage(data: image.png)?.cgImage)
            XCTAssertEqual(decoded.width, 1080)
            XCTAssertEqual(decoded.height, 1350)
        }
    }
}
