//
//  StravaUploadTests.swift
//  StridewellTests
//
//  Sending recorded runs to Strava: the switch, the permission, and what the
//  phone sends and reads.
//

import XCTest
@testable import Stridewell

@MainActor
final class StravaUploadTests: XCTestCase {

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
    }

    override func tearDown() {
        StubURLProtocol.reset()
        UserDefaults.standard.removeObject(forKey: "Settings.uploadsToStrava")
        super.tearDown()
    }

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2 simulator.
    private static var kept: [AnyObject] = []

    private func makeStore(uploadsToStrava: Bool = false) -> SettingsStore {
        let store = SettingsStore(stravaState: .loading, uploadsToStrava: uploadsToStrava)
        Self.kept.append(store)
        return store
    }

    private func makeClient() -> APIClient {
        APIClient(tokenProvider: { nil }, onUnauthorized: {}, baseURL: URL(string: "http://stub.local")!,
                  session: StubURLProtocol.makeSession())
    }

    /// Strava's permission, which connecting again can change.
    private func answer(canUpload: Bool?, connected: Bool = true, afterConnecting: Bool? = nil) {
        nonisolated(unsafe) var current = canUpload
        nonisolated(unsafe) var isConnected = connected
        StubURLProtocol.handler = { request in
            if request.url!.path == "/auth/strava-status" {
                let field = current.map { #","can_upload":\#($0)"# } ?? ""
                return .status(200, body: #"{"connected":\#(isConnected),"expires_at":null,"scope":null\#(field)}"#)
            }
            current = afterConnecting
            isConnected = true
            return .status(200, body: #"{"connected":true}"#)
        }
    }

    // MARK: - The switch

    func testItIsOffUntilTurnedOnAndThenRemembered() async {
        answer(canUpload: true)
        let store = makeStore()
        XCTAssertEqual(store.stravaUploadChoice, .off)

        await store.setUploadsToStrava(true, apiClient: makeClient()) {
            XCTFail("Permission is there, so nothing to ask")
            return nil
        }
        XCTAssertEqual(store.stravaUploadChoice, .on)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "Settings.uploadsToStrava"))

        await store.setUploadsToStrava(false, apiClient: makeClient()) { nil }
        XCTAssertEqual(store.stravaUploadChoice, .off)
        XCTAssertFalse(UserDefaults.standard.bool(forKey: "Settings.uploadsToStrava"))
    }

    func testTurningItOnAsksForPermission() async {
        for connected in [true, false] {
            answer(canUpload: false, connected: connected, afterConnecting: true)
            let store = makeStore()
            await store.setUploadsToStrava(true, apiClient: makeClient()) {
                XCTAssertEqual(store.stravaUploadChoice, .asking)
                return "code"
            }
            XCTAssertEqual(store.stravaUploadChoice, .on)
        }
    }

    func testSayingNoTurnsItOffAgain() async {
        // The page was closed, or the box for uploads was unticked.
        for code in [nil, "code"] {
            answer(canUpload: false, afterConnecting: false)
            let store = makeStore()
            await store.setUploadsToStrava(true, apiClient: makeClient()) { code }
            XCTAssertEqual(store.stravaUploadChoice, .refused)
            XCTAssertFalse(store.uploadsToStrava)
        }
    }

    func testABackendWithoutUploadsLeavesItOff() async {
        answer(canUpload: nil, afterConnecting: nil)
        let store = makeStore()
        await store.setUploadsToStrava(true, apiClient: makeClient()) { "code" }
        XCTAssertFalse(store.uploadsToStrava)
    }

    func testItStaysOnWithoutAConnection() async {
        StubURLProtocol.handler = { _ in .failure(.notConnectedToInternet) }
        let store = makeStore()
        await store.setUploadsToStrava(true, apiClient: makeClient()) {
            XCTFail("Strava's page can't load either")
            return nil
        }
        XCTAssertEqual(store.stravaUploadChoice, .on)
    }

    func testARememberedSwitchShowsWhenPermissionIsGone() async {
        answer(canUpload: false)
        let store = makeStore(uploadsToStrava: true)
        XCTAssertEqual(store.stravaUploadChoice, .on)
        await store.loadStravaStatus(apiClient: makeClient())
        XCTAssertEqual(store.stravaUploadChoice, .refused)
    }

    func testSigningOutForgetsIt() {
        let store = makeStore(uploadsToStrava: true)
        store.forgetAthlete()
        XCTAssertEqual(store.stravaUploadChoice, .off)
    }

    func testOnlyUploadsAskToAddRuns() throws {
        func item(_ name: String, uploads: Bool) throws -> String? {
            let url = try XCTUnwrap(Config.stravaAuthURL(uploads: uploads))
            return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
        }
        XCTAssertEqual(try item("scope", uploads: false), "activity:read_all")
        XCTAssertEqual(try item("scope", uploads: true), "activity:read_all,activity:write")
        XCTAssertEqual(try item("approval_prompt", uploads: true), "force")
    }

    // MARK: - What is sent

    private func tracker(barometer: Bool) -> RunTracker {
        var events: [RunEvent] = []
        for t in stride(from: 0.0, through: 120, by: 1) {
            if barometer { events.append(.altitude(t: t, relative: t / 60)) }
            events.append(.fix(LocationFix(t: t, latitude: 40 + t * 0.00003, longitude: -73,
                                           accuracy: 5, altitude: 60, altitudeAccuracy: 3, speed: 3)))
        }
        return RunTracker(lapLength: 1000, events: events + [.finish(t: 120)])
    }

    private func json(_ request: RecordedRunRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
    }

    func testTheRequestSaysWhetherToUploadAndWhatMeasuredHeight() throws {
        let on = try json(RecordedRunRequest(session: .sample, tracker: tracker(barometer: true), weightKg: nil,
                                             uploadsToStrava: true))
        XCTAssertEqual(on["upload_to_strava"] as? Bool, true)
        XCTAssertEqual((on["track"] as? [String: Any])?["alt_source"] as? String, "barometer")

        let off = try json(RecordedRunRequest(session: .sample, tracker: tracker(barometer: false), weightKg: nil))
        XCTAssertNil(off["upload_to_strava"])
        XCTAssertEqual((off["track"] as? [String: Any])?["alt_source"] as? String, "gps")
    }

    func testARunSavedByAnEarlierVersionStillOpens() throws {
        let run = PendingRun(session: .sample, tracker: tracker(barometer: true), weightKg: nil, uploadsToStrava: true)
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(run)) as? [String: Any])
        var request = try XCTUnwrap(file["request"] as? [String: Any])
        var track = try XCTUnwrap(request["track"] as? [String: Any])
        track["alt_source"] = nil
        request["track"] = track
        request["upload_to_strava"] = nil
        file["request"] = request

        let opened = try JSONDecoder().decode(PendingRun.self, from: JSONSerialization.data(withJSONObject: file))
        XCTAssertEqual(opened.id, run.id)
        XCTAssertNil(opened.request.upload_to_strava)
    }

    // MARK: - What is read

    func testTheRunPageReadsTheUpload() throws {
        func detail(_ upload: String) throws -> RunDetail {
            try JSONDecoder().decode(RunDetail.self, from: Data(#"""
            {"id":"r1","provider":"stridewell","sport_type":"run","start_time":"2026-02-23T14:14:00Z",
             "timezone":"UTC","distance_m":5000,"duration_s":1500\#(upload)}
            """#.utf8))
        }
        XCTAssertNil(try detail("").strava_upload)
        XCTAssertNil(try detail(#","strava_upload":null"#).strava_upload)
        XCTAssertEqual(
            try detail(#","strava_upload":{"status":"failed","error":"permission","activity_url":null}"#).strava_upload,
            StravaUpload(status: "failed", error: "permission")
        )
    }

    func testUploadingASavedRun() async {
        StubURLProtocol.handler = { _ in
            .status(202, body: #"{"strava_upload":{"status":"pending","error":null,"activity_url":null}}"#)
        }
        guard case .success(let response) = await makeClient().uploadToStrava(runId: "r1") else {
            return XCTFail("Expected an answer")
        }
        XCTAssertEqual(response.strava_upload.status, "pending")
        XCTAssertEqual(StubURLProtocol.paths(), ["/runs/r1/strava-upload"])
    }
}
