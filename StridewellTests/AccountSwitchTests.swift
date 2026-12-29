//
//  AccountSwitchTests.swift
//  StridewellTests
//
//  One person's data must not reach the next account on the phone, whether they
//  signed out or a password reset link signed someone else in.
//

import XCTest
@testable import Stridewell

@MainActor
final class AccountSwitchTests: XCTestCase {

    private struct Probe: Decodable {
        let ok: Bool
    }

    /// The signed-in account, shared with the client under test.
    private final class Account: @unchecked Sendable {
        var userId: String? = "first"
        var token: String? = "first_token"
        var expiresAt = Int(Date().timeIntervalSince1970) + 3600
        var unauthorizedCount = 0
        var refreshedUserIds: [String] = []

        func switchToNext() {
            userId = "next"
            token = "next_token"
        }
    }

    private var account = Account()
    private var savedSession: (token: String?, refresh: String?, expiry: Int?, userId: String?)

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2
    /// simulator, so stores made here stay alive for the whole run.
    private static var keptStores: [AnyObject] = []

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
        account = Account()
        savedSession = (KeychainStore.loadToken(), KeychainStore.loadRefreshToken(),
                        KeychainStore.loadAccessTokenExpiry(), KeychainStore.loadUserId())
        KeychainStore.clearAll()
    }

    override func tearDown() {
        StubURLProtocol.reset()
        KeychainStore.clearAll()
        if let token = savedSession.token { KeychainStore.saveToken(token) }
        if let refresh = savedSession.refresh { KeychainStore.saveRefreshToken(refresh) }
        if let expiry = savedSession.expiry { KeychainStore.saveAccessTokenExpiry(expiry) }
        if let userId = savedSession.userId { KeychainStore.saveUserId(userId) }
        super.tearDown()
    }

    private func keep<Store: AnyObject>(_ store: Store) -> Store {
        Self.keptStores.append(store)
        return store
    }

    private func session(for userId: String) throws -> AuthSessionResponse {
        try JSONDecoder().decode(AuthSessionResponse.self, from: Data(Self.sessionJSON(userId).utf8))
    }

    nonisolated private static func sessionJSON(_ userId: String) -> String {
        """
        {"token":"\(userId)_token","access_token":"\(userId)_token","refresh_token":"\(userId)_refresh",\
        "expires_at":4102444800,"token_type":"bearer","user_id":"\(userId)"}
        """
    }

    private func makeClient() -> APIClient {
        let account = self.account
        return APIClient(
            tokenProvider: { account.token },
            refreshTokenProvider: { "refresh_token" },
            accessTokenExpiryProvider: { account.expiresAt },
            accountProvider: { account.userId },
            onSessionRefreshed: { account.refreshedUserIds.append($0.user_id) },
            onUnauthorized: { account.unauthorizedCount += 1 },
            baseURL: URL(string: "http://stub.local")!,
            session: StubURLProtocol.makeSession()
        )
    }

    private func waitForRequest(to path: String) async throws {
        for _ in 0..<300 {
            if StubURLProtocol.paths().contains(path) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for \(path)")
    }

    // MARK: - Signing In

    func testSigningInAsSomeoneElseClearsTheFirstAccountBeforeTheSwitch() throws {
        let store = keep(AuthStore())
        try store.signIn(session: session(for: "first"))
        var cleared: [String?] = []
        var userIdWhenCleared: String?
        store.onSignedOut = { previousUserId in
            cleared.append(previousUserId)
            userIdWhenCleared = store.userId
        }

        try store.signIn(session: session(for: "next"))

        XCTAssertEqual(cleared, ["first"])
        XCTAssertEqual(userIdWhenCleared, "first")
        XCTAssertEqual(store.userId, "next")
        XCTAssertEqual(store.token, "next_token")
        XCTAssertEqual(KeychainStore.loadUserId(), "next")
    }

    func testSigningInAgainAsTheSamePersonKeepsTheirData() throws {
        let store = keep(AuthStore())
        try store.signIn(session: session(for: "first"))
        var clearCount = 0
        store.onSignedOut = { _ in clearCount += 1 }

        try store.signIn(session: session(for: "first"))

        XCTAssertEqual(clearCount, 0)
        XCTAssertEqual(store.userId, "first")
    }

    func testSigningInWhileSignedOutClearsNothing() throws {
        let store = keep(AuthStore())
        var clearCount = 0
        store.onSignedOut = { _ in clearCount += 1 }

        try store.signIn(session: session(for: "first"))

        XCTAssertEqual(clearCount, 0)
    }

    // MARK: - Late Replies

    func testReplyForThePreviousAccountIsDropped() async throws {
        StubURLProtocol.handler = { _ in .delayed(0.2, .status(200, body: #"{"ok":true}"#)) }
        let client = makeClient()
        let request = Task { () -> ApiResult<Probe> in await client.get(path: "/probe") }
        try await waitForRequest(to: "/probe")

        account.switchToNext()

        if case .success = await request.value { XCTFail("The first account's reply reached the next one") }
    }

    func testLate401ForThePreviousAccountLeavesTheNextSignedIn() async throws {
        StubURLProtocol.handler = { request in
            request.url?.path == APIEndpoints.refreshSession
                ? .status(401, body: "{}")
                : .delayed(0.2, .status(401, body: "{}"))
        }
        let client = makeClient()
        let request = Task { () -> ApiResult<Probe> in await client.get(path: "/probe") }
        try await waitForRequest(to: "/probe")

        account.switchToNext()
        _ = await request.value

        XCTAssertEqual(account.unauthorizedCount, 0)
        XCTAssertEqual(StubURLProtocol.paths(), ["/probe"])
    }

    func testRefreshForThePreviousAccountIsNotStored() async throws {
        account.expiresAt = 0
        StubURLProtocol.handler = { _ in .delayed(0.2, .status(200, body: Self.sessionJSON("first"))) }
        let client = makeClient()
        let refresh = Task { await client.ensureFreshSession() }
        try await waitForRequest(to: APIEndpoints.refreshSession)

        account.switchToNext()
        await refresh.value

        XCTAssertEqual(account.refreshedUserIds, [])
        XCTAssertEqual(StubURLProtocol.paths().count, 1)
    }

    func testChatStaysEmptyWhenASendEndsAfterItWasCleared() {
        let chat = keep(ChatStore())
        chat.reset()
        chat.beginSending("How was my run?")

        chat.reset()
        chat.finishSending(success: false, errorMessage: "Late")

        XCTAssertEqual(chat.screenState, .empty)
    }
}
