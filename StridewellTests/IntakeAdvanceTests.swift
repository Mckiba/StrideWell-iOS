//
//  IntakeAdvanceTests.swift
//  StridewellTests
//
//  Covers when a guided intake screen moves on: after every reply, and on the
//  goal screen once the race details are set, skipped or given in chat.
//

import XCTest
@testable import Stridewell

@MainActor
final class IntakeAdvanceTests: XCTestCase {

    private let raceFields = ["goal_type", "goal_race_date", "goal_race_distance_m"]

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
    }

    override func tearDown() {
        StubURLProtocol.reset()
        super.tearDown()
    }

    private func makeModel() -> IntakeChatModel {
        let api = APIClient(
            tokenProvider: { "access_token" },
            refreshTokenProvider: { "refresh_token" },
            accessTokenExpiryProvider: { Int(Date().timeIntervalSince1970) + 3600 },
            onSessionRefreshed: { _ in },
            onUnauthorized: {},
            baseURL: URL(string: "http://stub.local")!,
            session: StubURLProtocol.makeSession()
        )
        return IntakeChatModel(api: api, conversationId: "conv_1", screenContext: "goal")
    }

    private func reply(confirmed: [String]) -> StubURLProtocol.Response {
        let fields = confirmed.map { "\"\($0)\"" }.joined(separator: ",")
        return .status(200, body: """
        {"conversation_id":"conv_1",\
        "reply":{"id":"msg_1","role":"assistant","content":"Got it.","agent_used":"coach",\
        "created_at":"2026-12-22T22:19:37Z"},\
        "onboarding_state":{"status":"interview","intake_complete":false,"plan_building":false,\
        "first_plan_version_id":null,"confirmed_fields":[\(fields)]}}
        """)
    }

    // MARK: - Turns

    func testRepeatingAConfirmedAnswerStillCountsAsATurn() async {
        let response = reply(confirmed: raceFields)
        StubURLProtocol.handler = { _ in response }
        let model = makeModel()

        await model.send("Half marathon, March 16, 2027")
        let fieldsAfterChat = model.confirmedFields
        XCTAssertEqual(model.completedTurns, 1)

        await model.send("My goal is a Half on 2027-03-16.")

        XCTAssertEqual(model.confirmedFields, fieldsAfterChat)
        XCTAssertEqual(model.completedTurns, 2)
    }

    func testAFailedSendDoesNotCountUntilTheRetrySucceeds() async {
        StubURLProtocol.handler = { _ in .status(500, body: #"{"error":"Server error"}"#) }
        let model = makeModel()

        await model.send("My goal is a Half on 2027-03-16.")
        XCTAssertEqual(model.completedTurns, 0)

        let response = reply(confirmed: raceFields)
        StubURLProtocol.handler = { _ in response }
        await model.retry()
        XCTAssertEqual(model.completedTurns, 1)
    }

    // MARK: - Goal screen

    func testRaceWaitsForItsDetails() {
        XCTAssertFalse(OnboardingFlow.isGoalReady(confirmed: ["goal_type"], isRace: true, raceHandled: false))
        XCTAssertFalse(OnboardingFlow.isGoalReady(confirmed: ["goal_type", "goal_race_date"],
                                                  isRace: true, raceHandled: false))
    }

    func testRaceDetailsGivenInChatAreEnough() {
        XCTAssertTrue(OnboardingFlow.isGoalReady(confirmed: raceFields, isRace: true, raceHandled: false))
    }

    func testSettingOrSkippingRaceDetailsIsEnough() {
        XCTAssertTrue(OnboardingFlow.isGoalReady(confirmed: ["goal_type"], isRace: true, raceHandled: true))
    }

    func testOtherGoalsNeedOnlyTheGoalType() {
        XCTAssertTrue(OnboardingFlow.isGoalReady(confirmed: ["goal_type"], isRace: false, raceHandled: false))
        XCTAssertFalse(OnboardingFlow.isGoalReady(confirmed: [], isRace: false, raceHandled: true))
    }
}
