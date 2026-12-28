//
//  RunHeartRateTests.swift
//  StridewellTests
//
//  Heart rate in a recorded run: averages, the upload, the recorder, what the
//  screens show, and the coach's permission.
//

import XCTest
@testable import Stridewell

@MainActor
final class RunHeartRateTests: XCTestCase {

    private var clock = Date(timeIntervalSince1970: 1_798_200_000)

    override func setUp() {
        super.setUp()
        clock = Date(timeIntervalSince1970: 1_798_200_000)
        StubURLProtocol.reset()
    }

    override func tearDown() {
        StubURLProtocol.reset()
        super.tearDown()
    }

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2
    /// simulator, so stores made here stay alive for the whole run.
    private static var kept: [AnyObject] = []

    private func keep<Store: AnyObject>(_ store: Store) -> Store {
        Self.kept.append(store)
        return store
    }

    // MARK: - Averages

    /// North at 4 m/s, one fix a second, with a reading a second from `bpm`.
    private func events(_ seconds: ClosedRange<Int>, bpm: (Int) -> Int?) -> [RunEvent] {
        seconds.flatMap { second -> [RunEvent] in
            let t = Double(second)
            let fix = RunEvent.fix(LocationFix(t: t, latitude: t * 4 / 111_195.08, longitude: 0, accuracy: 5,
                                               altitude: 10, altitudeAccuracy: 3, speed: 4))
            return (bpm(second).map { [.heartRate(t: t, bpm: $0)] } ?? []) + [fix]
        }
    }

    private func tracker(_ events: [RunEvent]) -> RunTracker { RunTracker(lapLength: 1000, events: events) }

    func testAverageAndHighestForTheRunAndEachLap() {
        let run = tracker(events(0...500) { $0 < 250 ? 140 : 160 } + [.finish(t: 500)])
        let metrics = run.metrics(at: 500)
        XCTAssertEqual(metrics.averageHeartRate, 150)
        XCTAssertEqual(metrics.maxHeartRate, 160)
        XCTAssertNil(metrics.heartRate, "Over")
        XCTAssertEqual(run.laps.map(\.averageHeartRate), [140, 160])
        XCTAssertEqual(run.laps.map(\.maxHeartRate), [140, 160])
    }

    func testReadingsCountForTheTimeTheyHeld() {
        // Every 4 seconds at 120, then every second at 180, for equally long.
        let run = tracker(events(0...200) { $0 < 100 ? ($0.isMultiple(of: 4) ? 120 : nil) : 180 })
        XCTAssertEqual(run.metrics(at: 200).averageHeartRate, 150)
    }

    func testASensorThatCoveredLittleDoesNotSpeakForTheRun() {
        let late = tracker(events(0...500) { $0 > 300 ? 150 : nil } + [.finish(t: 500)])
        XCTAssertNil(late.metrics(at: 500).averageHeartRate)
        XCTAssertNil(late.metrics(at: 500).maxHeartRate)
        XCTAssertEqual(late.laps.map(\.averageHeartRate), [nil, 150], "It covered most of the second lap")
        let most = tracker(events(0...500) { $0 > 200 ? 150 : nil } + [.finish(t: 500)])
        XCTAssertEqual(most.metrics(at: 500).averageHeartRate, 150)
    }

    func testAnOldReadingIsNotShownOrStored() {
        let run = tracker(events(0...100) { $0 <= 50 ? 150 : nil })
        XCTAssertEqual(tracker(events(0...50) { _ in 150 }).metrics(at: 55).heartRate, 150)
        XCTAssertNil(run.metrics(at: 100).heartRate)
        XCTAssertNil(run.points.last?.heartRate)
        XCTAssertEqual(run.points.first?.heartRate, 150)
    }

    func testAPauseIsLeftOut() {
        let run = tracker(events(0...100) { _ in 150 } + [.pause(t: 100)]
            + (101...200).map { .heartRate(t: Double($0), bpm: 90) }
            + [.resume(t: 200, sensorsRestarted: false)] + events(201...300) { _ in 150 })
        XCTAssertEqual(run.metrics(at: 300).averageHeartRate, 150)
        XCTAssertEqual(run.metrics(at: 300).maxHeartRate, 150)
    }

    func testARunWithoutGPSKeepsItsHeartRate() {
        let run = tracker((0...600).map { .heartRate(t: Double($0), bpm: 135) } + [.finish(t: 600)])
        XCTAssertEqual(run.metrics(at: 600).averageHeartRate, 135)
    }

    // MARK: - Upload

    private func request(_ run: RunTracker) -> RecordedRunRequest {
        let session = RunSession(id: UUID(), userId: "user_1", startedAt: clock, timezone: "America/New_York",
                                 sport: .run, workout: nil, goal: nil, lapLength: 1000)
        return RecordedRunRequest(session: session, tracker: run, weightKg: nil)
    }

    func testTheUploadCarriesHeartRateWithItsGaps() throws {
        let sent = request(tracker(events(0...500) { $0 < 30 ? nil : 152 } + [.finish(t: 500)]))
        XCTAssertEqual(sent.avg_hr_bpm, 152)
        XCTAssertEqual(sent.max_hr_bpm, 152)
        XCTAssertEqual(sent.laps.map(\.avg_hr_bpm), [152, 152])
        let hr = try XCTUnwrap(sent.track.hr)
        XCTAssertEqual(hr.count, sent.track.t.count)
        XCTAssertNil(try XCTUnwrap(hr.first))
        XCTAssertEqual(hr.last, 152)

        let json = try JSONEncoder().encode(sent)
        XCTAssertEqual(try JSONDecoder().decode(RecordedRunRequest.self, from: json), sent)
        XCTAssertTrue(String(decoding: json, as: UTF8.self).contains(#""hr":[null,"#))
        if let path = ProcessInfo.processInfo.environment["RUN_REQUEST_DIR"] {
            try json.write(to: URL(filePath: path).appending(path: "heart.json"))
        }
    }

    func testARunWithoutASensorSendsNoHeartRateFields() throws {
        let json = try JSONEncoder().encode(request(tracker(events(0...500) { _ in nil } + [.finish(t: 500)])))
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("hr"))
    }

    // MARK: - Recorder

    private final class FakeRadio: HeartRateRadio {
        var onEvent: ((HeartRateEvent) -> Void)?
        var connects = 0
        var disconnects = 0
        func turnOn() { onEvent?(.access(.on)) }
        func startScan() {}
        func stopScan() {}
        func connect(_ id: UUID) {
            connects += 1
            onEvent?(.connected(id))
        }
        func disconnect(_ id: UUID) { disconnects += 1 }
    }

    private func makeRecorder(_ radio: FakeRadio, files: RunFiles, defaults: UserDefaults) -> RunRecorder {
        let sensor = keep(HeartRateSensor(radio: keep(radio), defaults: defaults))
        return keep(RunRecorder(sensors: keep(NoSensors()), files: files, settings: keep(RecordSettings(defaults: defaults)),
                                heartRate: sensor, now: { [unowned self] in clock }))
    }

    private func makeFiles() -> RunFiles {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return RunFiles(directory: directory)
    }

    func testTheSensorStaysOnThroughARunAndAfterTheAppWasClosed() {
        let files = makeFiles(), defaults = UserDefaults(suiteName: UUID().uuidString)!
        let radio = FakeRadio()
        let recorder = makeRecorder(radio, files: files, defaults: defaults)
        recorder.heartRate.choose(HeartRateDevice(id: UUID(), name: "Strap"))
        recorder.heartRate.rest()

        recorder.startLocating()
        XCTAssertTrue(recorder.heartRate.isConnected, "On the start screen")
        radio.onEvent?(.measured(90))
        recorder.start(RunSetup(userId: "user_1", sport: .run, workout: nil, goal: nil, lapLength: 1000))
        XCTAssertNil(recorder.metrics.heartRate, "Readings before the start are not part of the run")
        XCTAssertTrue(recorder.heartRate.isConnected)
        for _ in 1...20 {
            clock.addTimeInterval(1)
            radio.onEvent?(.measured(150))
            recorder.tick()
        }
        XCTAssertEqual(recorder.metrics.heartRate, 150)
        XCTAssertEqual(recorder.metrics.averageHeartRate, 150)

        recorder.pause()
        clock.addTimeInterval(1)
        radio.onEvent?(.measured(100))
        XCTAssertEqual(recorder.metrics.averageHeartRate, 150)
        XCTAssertTrue(recorder.heartRate.isConnected, "Paused")
        recorder.resume()

        // Closed and opened again.
        let second = FakeRadio()
        let later = makeRecorder(second, files: files, defaults: defaults)
        clock.addTimeInterval(60)
        later.recover(userId: "user_1")
        XCTAssertEqual(later.metrics.averageHeartRate, 150)
        XCTAssertEqual(second.connects, 0)
        later.resume()
        XCTAssertTrue(later.heartRate.isConnected)
        later.finish()
        XCTAssertFalse(later.heartRate.isConnected)
        XCTAssertEqual(second.disconnects, 1)
    }

    func testALostSensorNeverStopsTheRun() {
        let radio = FakeRadio()
        let recorder = makeRecorder(radio, files: makeFiles(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let strap = HeartRateDevice(id: UUID(), name: "Strap")
        recorder.heartRate.choose(strap)
        recorder.start(RunSetup(userId: "user_1", sport: .run, workout: nil, goal: nil, lapLength: 1000))
        radio.onEvent?(.measured(150))
        radio.onEvent?(.access(.off))
        clock.addTimeInterval(6)
        recorder.tick()
        XCTAssertEqual(recorder.phase, .running)
        XCTAssertNil(recorder.metrics.heartRate)
        radio.onEvent?(.access(.on))
        radio.onEvent?(.measured(155))
        recorder.tick()
        XCTAssertEqual(recorder.metrics.heartRate, 155)
    }

    func testSigningOutForgetsTheSensor() {
        let recorder = makeRecorder(FakeRadio(), files: makeFiles(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        recorder.heartRate.choose(HeartRateDevice(id: UUID(), name: "Strap"))
        keep(RecordRunStore(recorder: recorder, uploads: keep(RunUploadStore(files: makeFiles())))).signedOut()
        XCTAssertNil(recorder.heartRate.device)
    }

    // MARK: - On screen

    func testHeartRateIsShownOnlyWithASensor() {
        let format = RunFormat(unit: .imperial)
        XCTAssertNil(format.heartRate(RunMetrics(), hasSensor: false))
        XCTAssertEqual(format.heartRate(RunMetrics(), hasSensor: true), RunStat(label: "Heart Rate", value: "--"))
        XCTAssertEqual(format.heartRate(RunMetrics(heartRate: 148), hasSensor: true),
                       RunStat(label: "Heart Rate", value: "148", unit: "bpm"))
        XCTAssertNil(format.averageHeartRate(RunMetrics()))
        XCTAssertEqual(format.averageHeartRate(.sample), RunStat(label: "Avg. HR", value: "145", unit: "bpm"))
        XCTAssertEqual(format.maxHeartRate(.sample), RunStat(label: "Max HR", value: "162", unit: "bpm"))
    }

    // MARK: - The coach's permission

    private func makeClient() -> APIClient {
        APIClient(tokenProvider: { nil }, onUnauthorized: {}, baseURL: URL(string: "http://stub.local")!,
                  session: StubURLProtocol.makeSession())
    }

    func testReadsTheAnswer() async {
        let store = keep(SettingsStore(stravaState: .loading))
        XCTAssertEqual(store.coachHeartRate, .unknown)
        for (body, expected) in [("null", SettingsStore.CoachHeartRate.notAsked), ("true", .allowed), ("false", .refused)] {
            StubURLProtocol.handler = { request in
                XCTAssertEqual(request.url!.path, "/profile/coach-heart-rate")
                return .status(200, body: #"{"allowed":\#(body)}"#)
            }
            await store.loadCoachHeartRate(apiClient: makeClient())
            XCTAssertEqual(store.coachHeartRate, expected)
        }
        StubURLProtocol.handler = { _ in .failure(.notConnectedToInternet) }
        await store.loadCoachHeartRate(apiClient: makeClient())
        XCTAssertEqual(store.coachHeartRate, .refused, "What is known stays")
        store.forgetAthlete()
        XCTAssertEqual(store.coachHeartRate, .unknown)
    }

    func testAnAnswerThatWasNotSavedIsNotShown() async {
        let store = keep(SettingsStore(stravaState: .loading))
        StubURLProtocol.handler = { _ in .status(200, body: #"{"allowed":null}"#) }
        await store.loadCoachHeartRate(apiClient: makeClient())
        StubURLProtocol.handler = { _ in .failure(.notConnectedToInternet) }
        await store.setCoachHeartRate(false, apiClient: makeClient())
        XCTAssertEqual(store.coachHeartRate, .notAsked)
        XCTAssertTrue(store.coachHeartRateFailed)
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            return .status(200, body: #"{"allowed":false}"#)
        }
        await store.setCoachHeartRate(false, apiClient: makeClient())
        XCTAssertEqual(store.coachHeartRate, .refused)
        XCTAssertFalse(store.coachHeartRateFailed)
    }
}
