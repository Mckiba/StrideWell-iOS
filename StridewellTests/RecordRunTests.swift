//
//  RecordRunTests.swift
//  StridewellTests
//
//  Recording a run from start to upload: the recorder's states, recovery after
//  the app is closed, the upload queue, and which workouts can be started.
//

import CoreLocation
import XCTest
@testable import Stridewell

@MainActor
final class RecordRunTests: XCTestCase {

    private var files: RunFiles!
    private var clock = Date(timeIntervalSince1970: 1_798_200_000)

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
        clock = Date(timeIntervalSince1970: 1_798_200_000)
        files = RunFiles(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }

    override func tearDown() {
        StubURLProtocol.reset()
        try? FileManager.default.removeItem(at: files.directory)
        super.tearDown()
    }

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2
    /// simulator, so stores made here stay alive for the whole run.
    private static var kept: [AnyObject] = []

    private func keep<Store: AnyObject>(_ store: Store) -> Store {
        Self.kept.append(store)
        return store
    }

    // MARK: - Fakes

    private final class FakeSensors: RunSensors {
        var onReading: ((SensorReading) -> Void)?
        var onAccessChange: (() -> Void)?
        var locationAccess = LocationAccess.precise
        var shouldAskForMotion = false
        var isRecording = false
        var isLocating = false
        func askForLocation() {}
        func askForPreciseLocation() async { locationAccess = .precise }
        func askForMotion() async {}
        func startLocating() { isLocating = true }
        func startRecording() { isRecording = true }
        func stop() { (isLocating, isRecording) = (false, false) }
    }

    private final class FakeLockScreen: RunLockScreen {
        var log: [String] = []
        var updates: [Bool] = []
        func show(_ session: RunSession, metrics: RunMetrics, isPaused: Bool) { log.append("show") }
        var offRoute: [Bool] = []
        func update(_ session: RunSession, metrics: RunMetrics, isPaused: Bool, isOffRoute: Bool, reachedTarget: Bool) {
            updates.append(isPaused)
            offRoute.append(isOffRoute)
            if reachedTarget { log.append("reached") }
        }
        func warnOffRoute(_ session: RunSession, route: String, distance: Double) { log.append("off \(route)") }
        func clearOffRoute() { log.append("clear") }
        func end() { log.append("end") }
        func settle() async { log.append("settle") }
    }

    private func makeRecorder(_ sensors: FakeSensors = FakeSensors(), lockScreen: RunLockScreen? = nil,
                              voice: RunVoice? = nil, settings: RecordSettings? = nil) -> RunRecorder {
        _ = keep(sensors)
        let settings = settings ?? makeSettings()
        return keep(RunRecorder(sensors: sensors, files: files, lockScreen: lockScreen, voice: voice, settings: settings,
                                now: { [unowned self] in clock }))
    }

    private func makeSettings(cues: Bool = false, autoPause: Bool = false) -> RecordSettings {
        let settings = keep(RecordSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        settings.speaksCues = cues
        settings.autoPauses = autoPause
        return settings
    }

    private func makeClient() -> APIClient {
        APIClient(tokenProvider: { nil }, onUnauthorized: {}, baseURL: URL(string: "http://stub.local")!,
                  session: StubURLProtocol.makeSession())
    }

    private func setup(goal: RunGoal? = nil, workout: RunWorkout? = nil, route: PlannedRoute? = nil,
                       userId: String = "user_1") -> RunSetup {
        RunSetup(userId: userId, sport: .run, workout: workout, goal: goal, route: route, lapLength: 1000)
    }

    private func begin(_ recorder: RunRecorder, _ setup: RunSetup) {
        recorder.start(setup)
        XCTAssertEqual(recorder.phase, .running)
    }

    /// Runs north at 3 m/s, one fix a second, moving the clock along.
    private func run(_ sensors: FakeSensors, seconds: Int, from north: Double = 0) {
        for second in 1...seconds {
            clock.addTimeInterval(1)
            sensors.onReading?(SensorReading(date: clock, value: .fix(LocationFix(
                t: 0, latitude: (north + Double(second) * 3) / 111_195.08, longitude: 0,
                accuracy: 5, altitude: 10, altitudeAccuracy: 3, speed: 3
            ))))
        }
    }

    /// Runs east instead, away from a route that goes north.
    private func runEast(_ sensors: FakeSensors, seconds: Int, north: Double, from east: Double = 0) {
        for second in 1...seconds {
            clock.addTimeInterval(1)
            sensors.onReading?(SensorReading(date: clock, value: .fix(LocationFix(
                t: 0, latitude: north / 111_195.08, longitude: (east + Double(second) * 3) / 111_195.08,
                accuracy: 5, altitude: 10, altitudeAccuracy: 3, speed: 3
            ))))
        }
    }

    private func north(_ name: String, metres: Double) -> PlannedRoute {
        PlannedRoute(id: name, name: name, description: "", distance_m: metres, climb_m: 0, duration_s: metres / 3,
                     polyline: PolylineEncoder.encode([
                        CLLocationCoordinate2D(latitude: 0, longitude: 0),
                        CLLocationCoordinate2D(latitude: metres / 111_195.08, longitude: 0)
                     ]), elevation_m: [10, 10])
    }

    // MARK: - Following a route

    func testARouteIsFollowedFromTheStartAndCanBeSwitched() {
        let sensors = FakeSensors(), recorder = makeRecorder(sensors)
        begin(recorder, setup(route: north("Long", metres: 2000)))
        run(sensors, seconds: 100)
        XCTAssertEqual(recorder.routeProgress?.left ?? 0, 1700, accuracy: 5)

        recorder.follow(north("Short", metres: 900))
        XCTAssertEqual(recorder.route?.name, "Short")
        XCTAssertEqual(recorder.phase, .running)
        XCTAssertEqual(recorder.routeProgress?.left ?? 0, 600, accuracy: 5)
        XCTAssertEqual(recorder.metrics.distance, 300, accuracy: 10)

        recorder.follow(nil)
        XCTAssertNil(recorder.route)
        XCTAssertNil(recorder.routeLine)
        XCTAssertNil(recorder.routeProgress)
        run(sensors, seconds: 10, from: 300)
        XCTAssertEqual(recorder.metrics.distance, 330, accuracy: 10)
    }

    func testLeavingTheRouteWarnsOnceAndCanBeMuted() {
        let lock = FakeLockScreen(), sensors = FakeSensors(), recorder = makeRecorder(sensors, lockScreen: lock)
        begin(recorder, setup(route: north("Lake", metres: 3000)))
        run(sensors, seconds: 100)
        runEast(sensors, seconds: 60, north: 300)
        XCTAssertTrue(recorder.routeProgress?.isOffRoute == true)
        XCTAssertEqual(lock.log.filter { $0 == "off Lake" }.count, 1)
        XCTAssertEqual(lock.offRoute.last, true)

        recorder.muteOffRoute()
        XCTAssertTrue(recorder.isOffRouteMuted)
        XCTAssertEqual(lock.offRoute.last, false)
        XCTAssertEqual(lock.log.last, "clear")
        runEast(sensors, seconds: 90, north: 300, from: 180)
        XCTAssertEqual(lock.log.filter { $0 == "off Lake" }.count, 1)

        run(sensors, seconds: 5, from: 330)
        XCTAssertFalse(recorder.isOffRouteMuted, "Muted until back on the route")
        XCTAssertFalse(recorder.routeProgress?.isOffRoute == true)
    }

    func testTheEndOfTheRouteDoesNotEndTheRun() {
        let sensors = FakeSensors(), recorder = makeRecorder(sensors)
        begin(recorder, setup(route: north("Short", metres: 600)))
        run(sensors, seconds: 205)
        XCTAssertTrue(recorder.showsRouteFinished)
        XCTAssertEqual(recorder.phase, .running)
        recorder.pause()
        recorder.finish()
        XCTAssertFalse(recorder.showsRouteFinished)
    }

    func testARecoveredRunIsStillOnItsRoute() {
        let sensors = FakeSensors(), recorder = makeRecorder(sensors)
        begin(recorder, setup())
        run(sensors, seconds: 50)
        recorder.follow(north("Lake", metres: 3000))
        run(sensors, seconds: 100, from: 150)

        let next = makeRecorder()
        next.recover(userId: "user_1")
        XCTAssertEqual(next.route?.name, "Lake")
        XCTAssertEqual(next.routeProgress?.left ?? 0, 2550, accuracy: 12)

        next.clear()
        let last = makeRecorder()
        last.recover(userId: "user_1")
        XCTAssertNil(last.route)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.directory.appending(path: "active-route.json").path))
    }

    // MARK: - Recorder

    func testStartingRecordsAtOnce() {
        let sensors = FakeSensors()
        let recorder = makeRecorder(sensors)
        recorder.start(setup())
        XCTAssertEqual(recorder.phase, .running)
        XCTAssertEqual(recorder.session?.startedAt, clock)
        XCTAssertTrue(sensors.isRecording)
        XCTAssertNotNil(files.unfinishedRun())
    }

    func testASecondTapOnStartKeepsTheRun() {
        let recorder = makeRecorder()
        recorder.start(setup())
        let id = recorder.session?.id
        clock.addTimeInterval(1)
        recorder.start(setup())
        XCTAssertEqual(recorder.session?.id, id)
    }

    func testARunFromStartToFinish() async {
        let sensors = FakeSensors()
        let lock = FakeLockScreen()
        let recorder = makeRecorder(sensors, lockScreen: lock)
        begin(recorder, setup())
        XCTAssertTrue(sensors.isRecording)
        run(sensors, seconds: 400)
        XCTAssertEqual(recorder.metrics.distance, 1197, accuracy: 5)
        XCTAssertEqual(recorder.metrics.moving, 400, accuracy: 0.1)
        XCTAssertEqual(recorder.signal, .strong)
        XCTAssertEqual(recorder.path.count, 1)

        recorder.pause()
        XCTAssertEqual(recorder.phase, .paused)
        clock.addTimeInterval(42)
        recorder.tick()
        XCTAssertEqual(recorder.metrics.pausedFor!, 42, accuracy: 0.1)
        XCTAssertEqual(recorder.metrics.moving, 400, accuracy: 0.1)

        recorder.resume()
        run(sensors, seconds: 100, from: 3000)
        XCTAssertEqual(recorder.metrics.distance, 1494, accuracy: 8)
        XCTAssertEqual(recorder.path.count, 2, "No line across the pause")

        recorder.pause()
        clock.addTimeInterval(30)
        recorder.finish()
        XCTAssertEqual(recorder.phase, .finished)
        XCTAssertFalse(sensors.isRecording)
        XCTAssertEqual(recorder.metrics.elapsed, 542, accuracy: 0.1)
        XCTAssertEqual(lock.log, ["show", "end"])

        recorder.clear()
        XCTAssertEqual(recorder.phase, .ready)
        XCTAssertNil(files.unfinishedRun())
    }

    func testLocatingStartsWhenLocationIsTurnedOnWithTheScreenOpen() {
        let sensors = FakeSensors()
        sensors.locationAccess = .off
        let recorder = makeRecorder(sensors)

        recorder.startLocating()
        XCTAssertFalse(sensors.isLocating)

        sensors.locationAccess = .precise
        sensors.onAccessChange?()
        XCTAssertTrue(sensors.isLocating)

        recorder.stopLocating()
        sensors.onAccessChange?()
        XCTAssertFalse(sensors.isLocating)
    }

    func testADiscardedRunLeavesNoPositionBehind() async {
        let sensors = FakeSensors()
        let recorder = makeRecorder(sensors)
        begin(recorder, setup())
        run(sensors, seconds: 3)
        XCTAssertNotNil(recorder.position)

        recorder.pause()
        recorder.clear()
        XCTAssertNil(recorder.position)
        XCTAssertEqual(recorder.signal, .searching)
        XCTAssertFalse(sensors.isLocating)

        recorder.startLocating()
        XCTAssertTrue(sensors.isLocating)
        run(sensors, seconds: 1)
        XCTAssertNotNil(recorder.position)
        XCTAssertEqual(recorder.signal, .strong)
    }

    func testSignalFadesWithoutFixes() async {
        let sensors = FakeSensors()
        let recorder = makeRecorder(sensors)
        begin(recorder, setup())
        run(sensors, seconds: 3)
        XCTAssertEqual(recorder.signal, .strong)
        clock.addTimeInterval(11)
        recorder.tick()
        XCTAssertEqual(recorder.signal, .searching)
    }

    func testReachingTheGoalIsAnnouncedOnceAndRecordingCarriesOn() async {
        let sensors = FakeSensors()
        let lock = FakeLockScreen()
        let recorder = makeRecorder(sensors, lockScreen: lock)
        begin(recorder, setup(goal: RunGoal(kind: .distance, value: 300)))
        run(sensors, seconds: 90)
        XCTAssertFalse(recorder.showsTargetReached)
        run(sensors, seconds: 60, from: 270)
        XCTAssertTrue(recorder.showsTargetReached)
        XCTAssertEqual(lock.log.filter { $0 == "reached" }.count, 1)
        XCTAssertEqual(recorder.phase, .running)
        XCTAssertLessThan(recorder.progress!.remaining, 0)
    }

    // MARK: - Auto-pause

    private func stand(_ sensors: FakeSensors, seconds: Int, at north: Double) {
        for _ in 1...seconds {
            clock.addTimeInterval(1)
            sensors.onReading?(SensorReading(date: clock, value: .fix(LocationFix(
                t: 0, latitude: north / 111_195.08, longitude: 0,
                accuracy: 5, altitude: 10, altitudeAccuracy: 3, speed: 0
            ))))
        }
    }

    func testStandingStillPausesAndMovingCarriesOn() async {
        let sensors = FakeSensors()
        let lock = FakeLockScreen()
        let recorder = makeRecorder(sensors, lockScreen: lock, settings: makeSettings(autoPause: true))
        begin(recorder, setup())
        run(sensors, seconds: 100)
        stand(sensors, seconds: 60, at: 300)
        XCTAssertTrue(recorder.isAutoPaused)
        XCTAssertEqual(recorder.phase, .running)
        XCTAssertEqual(lock.updates.last, true)
        XCTAssertEqual(recorder.metrics.moving, 101, accuracy: 0.1)
        XCTAssertNil(recorder.metrics.currentPace)

        run(sensors, seconds: 100, from: 300)
        XCTAssertFalse(recorder.isAutoPaused)
        XCTAssertEqual(lock.updates.last, false)
        XCTAssertEqual(recorder.metrics.moving, 200, accuracy: 0.1)
        XCTAssertEqual(recorder.metrics.elapsed, 260, accuracy: 0.1)
        XCTAssertEqual(recorder.metrics.distance, 594, accuracy: 5)

        // The file gives the same run.
        let later = makeRecorder()
        later.recover(userId: "user_1")
        XCTAssertEqual(later.metrics.moving, 200, accuracy: 0.1)
        XCTAssertEqual(later.metrics.distance, recorder.metrics.distance, accuracy: 0.5)
    }

    func testStandingStillKeepsTimingWithoutAutoPause() async {
        let sensors = FakeSensors()
        let recorder = makeRecorder(sensors)
        begin(recorder, setup())
        run(sensors, seconds: 100)
        stand(sensors, seconds: 60, at: 300)
        XCTAssertFalse(recorder.isAutoPaused)
        XCTAssertEqual(recorder.metrics.moving, 160, accuracy: 0.1)
    }

    func testPausingByHandDuringAnAutomaticPause() async {
        let sensors = FakeSensors()
        let recorder = makeRecorder(sensors, settings: makeSettings(autoPause: true))
        begin(recorder, setup())
        run(sensors, seconds: 100)
        stand(sensors, seconds: 20, at: 300)
        recorder.pause()
        XCTAssertEqual(recorder.phase, .paused)
        XCTAssertFalse(recorder.isAutoPaused)
        run(sensors, seconds: 30, from: 300)
        XCTAssertEqual(recorder.phase, .paused, "Moving doesn't end a pause made by hand")
        XCTAssertEqual(recorder.metrics.moving, 101, accuracy: 0.1)

        recorder.resume()
        stand(sensors, seconds: 20, at: 390)
        XCTAssertFalse(recorder.isAutoPaused, "Waits until they have moved")
        recorder.pause()
        recorder.finish()
        XCTAssertEqual(recorder.metrics.moving, 121, accuracy: 0.1)
        XCTAssertEqual(recorder.tracker?.pauses.count, 1)
    }

    func testTheLockScreenButtonDuringAnAutomaticPause() async {
        let sensors = FakeSensors()
        let recorder = makeRecorder(sensors, settings: makeSettings(autoPause: true))
        begin(recorder, setup())
        run(sensors, seconds: 100)
        stand(sensors, seconds: 4, at: 300)
        XCTAssertTrue(recorder.isAutoPaused)
        clock.addTimeInterval(1)
        await recorder.setPaused(false)
        XCTAssertTrue(recorder.isAutoPaused, "The press was meant for the Pause button that was there")
        clock.addTimeInterval(2)
        await recorder.setPaused(false)
        XCTAssertFalse(recorder.isAutoPaused)
        XCTAssertEqual(recorder.phase, .running)
        XCTAssertNil(recorder.metrics.pausedFor)
        await recorder.setPaused(true)
        XCTAssertEqual(recorder.phase, .paused)
    }

    // MARK: - Coaching

    private final class FakeVoice: RunVoice {
        var said: [String] = []
        var stops = 0
        func say(_ words: String) { said.append(words) }
        func stop() { stops += 1 }
    }

    func testCuesAreSpokenOnlyWhenTurnedOn() async {
        let sensors = FakeSensors()
        let voice = FakeVoice()
        let recorder = makeRecorder(sensors, voice: voice)
        begin(recorder, setup(goal: RunGoal(kind: .distance, value: 6000)))
        run(sensors, seconds: 700)
        XCTAssertEqual(voice.said, [])

        recorder.setSpeaksCues(true)
        XCTAssertEqual(voice.said, ["Spoken cues are on."])
        voice.said = []
        run(sensors, seconds: 320, from: 2100)
        XCTAssertEqual(voice.said.count, 1, "\(voice.said)")
        XCTAssertTrue(voice.said[0].hasPrefix("3 kilometers. 16 minutes 4"), voice.said[0])
        XCTAssertTrue(voice.said[0].hasSuffix("Halfway. 3 kilometers to go."), voice.said[0])

        recorder.setSpeaksCues(false)
        XCTAssertEqual(voice.stops, 1)
        voice.said = []
        run(sensors, seconds: 1100, from: 3060)
        XCTAssertEqual(voice.said, [])
        XCTAssertTrue(recorder.progress!.isReached)
    }

    func testRunningTooFastIsShownAndSaidUntilThePlanIsDone() async {
        let sensors = FakeSensors()
        let voice = FakeVoice()
        let recorder = makeRecorder(sensors, voice: voice, settings: makeSettings(cues: true))
        let workout = RunWorkout(planDate: "2026-12-26", label: "Easy Run", type: "easy", distance: 1200, duration: nil,
                                 paceRange: .init(min: 380, max: 400))
        begin(recorder, setup(workout: workout))
        run(sensors, seconds: 170)
        XCTAssertNil(recorder.advice)
        run(sensors, seconds: 30, from: 510)
        XCTAssertEqual(recorder.advice, .easeOff)
        XCTAssertEqual(voice.said.last, "Ease off. Aim for 6 minutes 20 seconds a kilometer, or slower.")
        recorder.pause()
        clock.addTimeInterval(20)
        recorder.resume()
        run(sensors, seconds: 10, from: 700)
        XCTAssertNil(recorder.advice, "Too early after a pause")
        run(sensors, seconds: 250, from: 730)
        XCTAssertTrue(recorder.progress!.isReached)
        XCTAssertNil(recorder.advice)
        XCTAssertEqual(voice.said.filter { $0.contains("Ease off") }.count, 1, "\(voice.said)")
    }

    func testNoPaceAdviceWhileAutoPaused() async {
        let sensors = FakeSensors()
        let recorder = makeRecorder(sensors, settings: makeSettings(autoPause: true))
        let workout = RunWorkout(planDate: "2026-12-26", label: "Easy Run", type: "easy", distance: 5000, duration: nil,
                                 paceRange: .init(min: 380, max: 400))
        begin(recorder, setup(workout: workout))
        run(sensors, seconds: 200)
        XCTAssertEqual(recorder.advice, .easeOff)
        stand(sensors, seconds: 20, at: 600)
        XCTAssertTrue(recorder.isAutoPaused)
        XCTAssertNil(recorder.advice)
        run(sensors, seconds: 60, from: 600)
        XCTAssertEqual(recorder.advice, .easeOff)
    }

    // MARK: - Lock screen button

    func testPressingPauseTwiceOnTheLockScreenLeavesTheRunPaused() async {
        let sensors = FakeSensors()
        let lock = FakeLockScreen()
        let recorder = makeRecorder(sensors, lockScreen: lock)
        begin(recorder, setup())
        run(sensors, seconds: 60)

        await recorder.setPaused(true)
        clock.addTimeInterval(0.7)
        await recorder.setPaused(true)
        XCTAssertEqual(recorder.phase, .paused)
        clock.addTimeInterval(65)
        recorder.tick()
        XCTAssertEqual(recorder.metrics.moving, 60, accuracy: 0.1)
        XCTAssertEqual(recorder.tracker?.pauses.count, 0, "Still in the first pause")
        XCTAssertEqual(lock.log.filter { $0 == "settle" }.count, 2, "Each press waits for the card")
    }

    func testResumeOnTheLockScreenIsIgnoredRightAfterAPause() async {
        let sensors = FakeSensors()
        let lock = FakeLockScreen()
        let recorder = makeRecorder(sensors, lockScreen: lock)
        begin(recorder, setup())
        run(sensors, seconds: 60)

        await recorder.setPaused(true)
        clock.addTimeInterval(0.9)
        lock.updates = []
        await recorder.setPaused(false)
        XCTAssertEqual(recorder.phase, .paused)
        XCTAssertEqual(lock.updates, [true], "The button goes back to paused")

        clock.addTimeInterval(1.2)
        await recorder.setPaused(false)
        XCTAssertEqual(recorder.phase, .running)
        await recorder.setPaused(false)
        XCTAssertEqual(recorder.phase, .running)
        clock.addTimeInterval(0.5)
        await recorder.setPaused(true)
        XCTAssertEqual(recorder.phase, .paused, "Pausing always works")
    }

    func testTheLockScreenButtonDoesNothingWithoutARun() async {
        let recorder = makeRecorder()
        await recorder.setPaused(true)
        XCTAssertEqual(recorder.phase, .ready)
        await recorder.setPaused(false)
        XCTAssertEqual(recorder.phase, .ready)
    }

    func testTheLockScreenButtonPassesOnWhatItAsksFor() async throws {
        let action = SetRunPaused.action
        defer { SetRunPaused.action = action }
        var asked: [Bool] = []
        SetRunPaused.action = { asked.append($0) }
        _ = try await SetRunPaused(isPaused: true).perform()
        _ = try await SetRunPaused(isPaused: false).perform()
        XCTAssertEqual(asked, [true, false])
    }

    // MARK: - Recovery

    func testAClosedAppLosesNothingAndTheGapIsAPause() async throws {
        let sensors = FakeSensors()
        let first = makeRecorder(sensors)
        begin(first, setup(goal: RunGoal(kind: .distance, value: 5000)))
        run(sensors, seconds: 600)
        let before = first.metrics
        sensors.onReading = nil  // The app is gone.

        clock.addTimeInterval(900)
        let newSensors = FakeSensors()
        let second = makeRecorder(newSensors)
        second.recover(userId: "someone_else")
        XCTAssertEqual(second.phase, .ready, "Another athlete's run stays hidden")
        second.recover(userId: "user_1")
        guard case .recovered(let closedAt) = second.phase else { return XCTFail("Not recovered") }
        XCTAssertEqual(clock.timeIntervalSince(closedAt), 900, accuracy: 1)
        XCTAssertEqual(second.metrics.distance, before.distance, accuracy: 0.5)
        XCTAssertEqual(second.metrics.moving, before.moving, accuracy: 0.5)
        XCTAssertEqual(second.progress?.target.value, 5000)

        second.resume()
        XCTAssertTrue(newSensors.isRecording)
        run(newSensors, seconds: 100, from: 9000)
        XCTAssertEqual(second.metrics.distance, before.distance + 297, accuracy: 6)
        XCTAssertEqual(second.metrics.moving, 700, accuracy: 1.5)
        XCTAssertEqual(second.metrics.elapsed, 1600, accuracy: 1.5)
        XCTAssertEqual(second.path.count, 2)

        // Closed a second time, everything is still there.
        newSensors.onReading = nil
        let third = makeRecorder()
        third.recover(userId: "user_1")
        XCTAssertEqual(third.metrics.distance, second.metrics.distance, accuracy: 0.5)
        third.finish()
        XCTAssertEqual(third.phase, .finished)
        XCTAssertEqual(third.metrics.elapsed, 1600, accuracy: 1.5)
    }

    func testAppClosedOnThePausedAndSummaryScreens() async {
        let sensors = FakeSensors()
        let first = makeRecorder(sensors)
        begin(first, setup())
        run(sensors, seconds: 300)
        first.pause()
        clock.addTimeInterval(60)
        first.tick()

        let second = makeRecorder()
        second.recover(userId: "user_1")
        guard case .recovered = second.phase else { return XCTFail("Not recovered") }
        XCTAssertEqual(second.metrics.moving, 300, accuracy: 0.5)
        second.finish()
        XCTAssertEqual(second.metrics.elapsed, 300, accuracy: 0.5, "The run ended at the pause")

        let third = makeRecorder()
        third.recover(userId: "user_1")
        XCTAssertEqual(third.phase, .finished, "Back on the summary")
    }

    func testStartingDoesNotWriteOverAnotherAthletesRun() async {
        let sensors = FakeSensors()
        let first = makeRecorder(sensors)
        begin(first, setup(userId: "user_1"))
        run(sensors, seconds: 200)
        sensors.onReading = nil

        let second = makeRecorder()
        second.recover(userId: "user_2")
        begin(second, setup(userId: "user_2"))
        let kept = files.pendingRuns()
        XCTAssertEqual(kept.map(\.userId), ["user_1"])
        XCTAssertEqual(kept[0].request.distance_m, 597, accuracy: 5)
    }

    // MARK: - Saving and uploading

    nonisolated private static let response = response(planDayDate: "\"2026-12-25\"")

    nonisolated private static func response(planDayDate: String, type: String = "easy", status: String = "completed") -> String { """
    { "run": { "id": "db_run", "provider": "stridewell", "sport_type": "run", "title": "Easy Run",
        "start_time": "2026-12-25T12:00:00Z", "distance_m": 1200, "duration_s": 400,
        "avg_pace_s_per_km": 333, "elevation_gain_m": 0, "route": null,
        "plan_day_date": \(planDayDate) },
      "plan_day": { "date": "2026-12-25", "status": "\(status)", "run_id": "db_run", "notes": null,
        "workout": { "type": "\(type)", "label": "Workout" } } }
    """ }

    private func makeFlow(_ sensors: FakeSensors = FakeSensors()) -> RecordRunStore {
        keep(RecordRunStore(recorder: makeRecorder(sensors), uploads: keep(RunUploadStore(files: files))))
    }

    private func finishedFlow() async -> RecordRunStore {
        let sensors = FakeSensors()
        let store = makeFlow(sensors)
        begin(store.recorder, setup())
        store.isPresented = true
        run(sensors, seconds: 400)
        store.recorder.pause()
        store.recorder.finish()
        return store
    }

    func testSavingUploadsAndClearsThePhone() async {
        StubURLProtocol.handler = { _ in .status(201, body: Self.response) }
        let store = await finishedFlow()
        let client = makeClient()
        await store.save(weightKg: 70) { await store.uploads.upload(apiClient: client, userId: { "user_1" }) }
        XCTAssertEqual(StubURLProtocol.paths(), ["/runs"])
        XCTAssertEqual(store.uploads.uploaded[store.saved!.id]?.run.id, "db_run")
        XCTAssertEqual(store.uploads.uploaded[store.saved!.id]?.completedWorkout, true)
        XCTAssertEqual(store.uploads.uploadCount, 1)
        XCTAssertTrue(files.pendingRuns().isEmpty)
        XCTAssertNil(files.unfinishedRun())
        XCTAssertEqual(store.recorder.phase, .ready)
        store.close()
        XCTAssertFalse(store.isPresented)
    }

    func testASecondRunDoesNotCompleteTheWorkoutAgain() async {
        StubURLProtocol.handler = { _ in .status(201, body: Self.response(planDayDate: "null")) }
        let store = await finishedFlow()
        let client = makeClient()
        await store.save(weightKg: nil) { await store.uploads.upload(apiClient: client, userId: { "user_1" }) }
        XCTAssertEqual(store.uploads.uploaded[store.saved!.id]?.plan_day?.status, .completed)
        XCTAssertEqual(store.uploads.uploaded[store.saved!.id]?.completedWorkout, false)
    }

    func testARunOnARestDayCompletesNoWorkout() async {
        StubURLProtocol.handler = { _ in
            .status(201, body: Self.response(planDayDate: "\"2026-12-25\"", type: "rest", status: "modified"))
        }
        let store = await finishedFlow()
        let client = makeClient()
        await store.save(weightKg: nil) { await store.uploads.upload(apiClient: client, userId: { "user_1" }) }
        XCTAssertEqual(store.uploads.uploaded[store.saved!.id]?.plan_day?.status, .modified)
        XCTAssertEqual(store.uploads.uploaded[store.saved!.id]?.completedWorkout, false)
    }

    func testARunSavedOfflineUploadsLaterWithTheSameId() async {
        StubURLProtocol.handler = { _ in .failure(.notConnectedToInternet) }
        let store = await finishedFlow()
        let client = makeClient()
        await store.save(weightKg: nil) { await store.uploads.upload(apiClient: client, userId: { "user_1" }) }
        let id = store.saved!.id
        XCTAssertEqual(store.uploads.runs(for: "user_1").map(\.id), [id])
        XCTAssertNil(store.uploads.runs[0].rejection)

        // The app opens again later, with a connection.
        let later = keep(RunUploadStore(files: files))
        XCTAssertEqual(later.runs.map(\.id), [id])
        await later.upload(apiClient: client, userId: { "user_2" })
        XCTAssertEqual(later.runs.count, 1, "Never sent to another account")
        StubURLProtocol.handler = { _ in .status(200, body: Self.response) }
        await later.upload(apiClient: client, userId: { "user_1" })
        XCTAssertTrue(later.runs.isEmpty)
        XCTAssertNotNil(later.uploaded[id])
    }

    func testARefusedRunIsKeptButNotSentAgain() async {
        StubURLProtocol.handler = { _ in .status(400, body: #"{"error":"The track does not add up"}"#) }
        let store = await finishedFlow()
        let client = makeClient()
        await store.save(weightKg: nil) { await store.uploads.upload(apiClient: client, userId: { "user_1" }) }
        await store.uploads.upload(apiClient: client, userId: { "user_1" })
        XCTAssertEqual(StubURLProtocol.paths().count, 1)
        XCTAssertEqual(files.pendingRuns().first?.rejection, "The track does not add up")
        store.uploads.remove(store.saved!.id)
        XCTAssertTrue(files.pendingRuns().isEmpty)
    }

    func testAServerErrorIsTriedAgain() async {
        StubURLProtocol.handler = { _ in .status(503, body: "{}") }
        let store = await finishedFlow()
        let client = makeClient()
        await store.save(weightKg: nil) { await store.uploads.upload(apiClient: client, userId: { "user_1" }) }
        XCTAssertEqual(StubURLProtocol.paths().count, 1)
        await store.uploads.upload(apiClient: client, userId: { "user_1" })
        XCTAssertEqual(StubURLProtocol.paths().count, 2)
        XCTAssertEqual(store.uploads.runs.count, 1)
    }

    func testASlowConnectionDoesNotHoldUpTheLastScreen() async {
        StubURLProtocol.handler = { _ in .delayed(3, .status(201, body: Self.response)) }
        let store = await finishedFlow()
        let client = makeClient()
        let started = Date()
        await store.save(weightKg: nil, wait: .milliseconds(100)) {
            await store.uploads.upload(apiClient: client, userId: { "user_1" })
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        XCTAssertNotNil(store.saved)
    }

    func testAFullPhoneKeepsTheRunOnTheSummary() async throws {
        let store = await finishedFlow()
        // A file where the folder of waiting runs should be.
        try Data().write(to: files.directory.appending(path: "Pending"))
        await store.save(weightKg: nil) {}
        XCTAssertTrue(store.saveFailed)
        XCTAssertNil(store.saved)
        XCTAssertEqual(store.recorder.phase, .finished)
        XCTAssertNotNil(files.unfinishedRun())
    }

    func testDiscardingDeletesTheRun() async {
        let store = await finishedFlow()
        store.discard()
        XCTAssertFalse(store.isPresented)
        XCTAssertNil(files.unfinishedRun())
        XCTAssertTrue(files.pendingRuns().isEmpty)
    }

    func testSigningOutMidRunKeepsItForTheNextSignIn() async {
        let sensors = FakeSensors()
        let store = makeFlow(sensors)
        begin(store.recorder, setup())
        run(sensors, seconds: 120)
        store.signedOut()
        XCTAssertFalse(sensors.isRecording)
        XCTAssertFalse(store.isPresented)
        store.recover(userId: "user_1")
        XCTAssertTrue(store.isPresented)
        XCTAssertEqual(store.recorder.metrics.distance, 357, accuracy: 5)
    }

    // MARK: - Start screen

    func testAWorkoutIgnoresTheGoalAndLapsFollowTheUnits() async {
        let store = makeFlow()
        store.goal = RunGoal(kind: .time, value: 1800)
        let workout = RunWorkout(planDate: "2026-12-25", label: "Tempo", type: "tempo", distance: 8000,
                                 duration: nil, paceRange: nil)
        store.start(userId: "user_1", workout: workout, unit: .imperial)
        XCTAssertNil(store.recorder.session?.goal)
        XCTAssertEqual(store.recorder.session?.lapLength, 1609.344)
        XCTAssertTrue(store.isPresented)
        store.discard()
        XCTAssertFalse(store.isPresented)

        store.goal = RunGoal(kind: .time, value: 1800)
        store.start(userId: "user_1", workout: nil, unit: .metric)
        XCTAssertEqual(store.recorder.session?.goal, RunGoal(kind: .time, value: 1800))
        XCTAssertEqual(store.recorder.session?.lapLength, 1000)
    }

    func testOnlyTodaysUnfinishedRunsCanBeStarted() {
        let today = DateUtils.parse("2026-12-25")!
        func day(_ date: String = "2026-12-25", _ type: WorkoutType = .easy, _ status: PlanDay.Status? = .planned) -> PlanDay {
            PlanDay(date: date, workout: Workout(type: type, label: "Easy Run", target_distance_m: 9656,
                                                 target_pace_s_per_km: 330), notes: nil, status: status)
        }
        let workout = RunWorkout(startable: day(), now: today)
        XCTAssertEqual(workout?.planDate, "2026-12-25")
        XCTAssertEqual(workout?.paceRange, .init(min: 330, max: 330))
        XCTAssertNotNil(RunWorkout(startable: day("2026-12-25", .race, nil), now: today))
        XCTAssertNotNil(RunWorkout(startable: day("2026-12-25", .recovery), now: today))
        XCTAssertNil(RunWorkout(startable: day("2026-12-26"), now: today))
        XCTAssertNil(RunWorkout(startable: day("2026-12-24"), now: today))
        XCTAssertNil(RunWorkout(startable: day("2026-12-25", .rest), now: today))
        XCTAssertNil(RunWorkout(startable: day("2026-12-25", .cross_train), now: today))
        XCTAssertNil(RunWorkout(startable: day("2026-12-25", .easy, .completed), now: today))
        XCTAssertNil(RunWorkout(startable: day("2026-12-25", .easy, .modified), now: today))
        XCTAssertNil(RunWorkout(startable: nil, now: today))
    }

    func testOpeningAWorkoutWaitsForItsPageToClose() {
        let store = makeFlow()
        store.openChosenWorkout()
        XCTAssertFalse(store.isPresented)
        store.chooseWorkout(RunWorkout(planDate: "2026-12-25", label: "Easy Run", type: "easy",
                                       distance: nil, duration: 1800, paceRange: nil))
        XCTAssertFalse(store.isPresented)
        store.openChosenWorkout()
        XCTAssertTrue(store.isPresented)
        XCTAssertEqual(store.workout?.label, "Easy Run")
        store.close()
        XCTAssertNil(store.workout)
    }
}
