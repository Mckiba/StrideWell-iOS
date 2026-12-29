//
//  RunHealthTests.swift
//  StridewellTests
//
//  Recorded runs in Apple Health: what is sent, the switch, and runs that wait.
//

import HealthKit
import XCTest
@testable import Stridewell

@MainActor
final class RunHealthTests: XCTestCase {

    private final class FakeLibrary: HealthLibrary {
        var isAvailable = true
        var canAddWorkouts = false
        var answer = true
        var asked = 0
        var error: Error?
        var added: [HealthWorkout] = []
        var weight: Double?

        func askToAddWorkouts() async {
            asked += 1
            canAddWorkouts = answer
        }

        func add(_ workout: HealthWorkout) async throws {
            await Task.yield()
            if let error { throw error }
            added.append(workout)
        }

        func latestWeight() async -> Double? { weight }
    }

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2
    /// simulator, so stores made here stay alive for the whole run.
    private static var kept: [AnyObject] = []

    private let library = FakeLibrary()
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private lazy var files = RunFiles(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))

    override func tearDown() {
        try? FileManager.default.removeItem(at: files.directory)
        super.tearDown()
    }

    private func makeExport() -> HealthExport {
        let export = HealthExport(library: library, files: files, defaults: defaults)
        Self.kept += [export, library]
        return export
    }

    private let start = Date(timeIntervalSince1970: 1_798_200_000)

    /// North at 4 m/s with a stop from 100 to 160 seconds.
    private func makeRun(id: UUID = UUID(), userId: String = "user_1", seconds: Int = 300, hasGPS: Bool = true,
                     sport: RecordedSport = .run, weightKg: Double? = 70) -> PendingRun {
        var events: [RunEvent] = []
        for second in 0...seconds {
            let t = Double(second)
            if second == 100 { events.append(.pause(t: t)) }
            if second == 160 { events.append(.resume(t: t, sensorsRestarted: false)) }
            guard !(100..<160).contains(second) else { continue }
            let ran = second < 100 ? t : t - 60
            events.append(.heartRate(t: t, bpm: second < 100 ? 140 : 160))
            events.append(hasGPS ? .fix(LocationFix(t: t, latitude: ran * 4 / 111_195.08, longitude: 0, accuracy: 5,
                                                    altitude: 10, altitudeAccuracy: 3, speed: 4)) : .tick(t: t))
        }
        events.append(.finish(t: Double(seconds)))
        let session = RunSession(id: id, userId: userId, startedAt: start, timezone: "America/New_York", sport: sport,
                                 workout: nil, goal: nil, lapLength: 1000)
        return PendingRun(session: session, tracker: RunTracker(lapLength: 1000, events: events), weightKg: weightKg)
    }

    // MARK: - What Health gets

    func testAWorkoutAddsUpToTheRun() throws {
        let request = makeRun().request
        let workout = try XCTUnwrap(HealthWorkout(request))
        XCTAssertEqual(workout.id, request.id)
        XCTAssertEqual(workout.start, start)
        XCTAssertEqual(workout.end, start + 300)
        XCTAssertFalse(workout.isWalk)
        XCTAssertEqual(workout.pauses, [DateInterval(start: start + 100, end: start + 160)])
        XCTAssertEqual(workout.stretches.reduce(0) { $0 + $1.distance }, request.distance_m, accuracy: 0.2)
        XCTAssertEqual(workout.stretches.reduce(0) { $0 + $1.energy! }, Double(request.calories_kcal!), accuracy: 0.01)
        XCTAssertEqual(workout.route.count, request.track.t.count)
        XCTAssertEqual(Set(workout.heartRate.map(\.bpm)), [140, 160])
        XCTAssertLessThan(workout.heartRate.count, 60, "The same heart rate isn't repeated every second")
    }

    func testNothingIsPlacedInsideAPauseOrOutsideTheRun() throws {
        let workout = try XCTUnwrap(HealthWorkout(makeRun().request))
        let pause = workout.pauses[0]
        for stretch in workout.stretches {
            XCTAssertLessThan(stretch.start, stretch.end)
            XCTAssertTrue(stretch.end <= pause.start || stretch.start >= pause.end)
            XCTAssertTrue(stretch.start >= workout.start && stretch.end <= workout.end)
        }
        for (earlier, later) in zip(workout.stretches, workout.stretches.dropFirst()) {
            XCTAssertLessThanOrEqual(earlier.end, later.start)
        }
        XCTAssertTrue(workout.heartRate.allSatisfy { $0.time <= workout.end })
    }

    func testARunWithoutGPSOrCaloriesIsStillAWorkout() throws {
        let workout = try XCTUnwrap(HealthWorkout(makeRun(hasGPS: false, sport: .walk, weightKg: nil).request))
        XCTAssertTrue(workout.isWalk)
        XCTAssertTrue(workout.stretches.isEmpty)
        XCTAssertTrue(workout.route.isEmpty)
        XCTAssertEqual(workout.end, start + 300)
        XCTAssertTrue(try XCTUnwrap(HealthWorkout(makeRun(weightKg: nil).request)).stretches.allSatisfy { $0.energy == nil })
    }

    // MARK: - The switch

    func testItIsOffUntilTurnedOnAndThenRemembered() async {
        let export = makeExport()
        XCTAssertEqual(export.choice, .off)
        await export.add(makeRun())
        XCTAssertTrue(library.added.isEmpty)
        XCTAssertEqual(library.asked, 0, "iOS asks only when the athlete turns it on")

        await export.setOn(true)
        XCTAssertEqual(export.choice, .on)
        XCTAssertEqual(makeExport().choice, .on)
        await export.setOn(false)
        XCTAssertEqual(makeExport().choice, .off)
    }

    func testARefusalIsShownAndNotRemembered() async {
        library.answer = false
        let export = makeExport()
        await export.setOn(true)
        XCTAssertEqual(export.choice, .refused)
        XCTAssertEqual(makeExport().choice, .off)
    }

    func testAPermissionTakenBackIsNoticed() async {
        let export = makeExport()
        await export.setOn(true)
        library.canAddWorkouts = false
        export.checkPermission()
        XCTAssertEqual(export.choice, .refused)
        library.canAddWorkouts = true
        await export.setOn(true)
        XCTAssertEqual(export.choice, .on)
    }

    // MARK: - Runs that wait

    func testARunThatFailedIsAddedLaterForTheSameAthleteOnly() async {
        let export = makeExport()
        await export.setOn(true)
        library.error = HKError(.errorDatabaseInaccessible)
        let run = makeRun()
        await export.add(run)
        XCTAssertTrue(library.added.isEmpty)

        library.error = nil
        let later = makeExport()
        await later.addWaiting(for: "user_2")
        XCTAssertTrue(library.added.isEmpty)
        later.forget()
        XCTAssertEqual(later.choice, .off)
        await later.addWaiting(for: "user_1")
        await later.addWaiting(for: "user_1")
        XCTAssertEqual(library.added.map(\.id), [run.id])
    }

    func testARunHealthWillNeverTakeIsNotKept() async {
        let export = makeExport()
        await export.setOn(true)
        library.error = HKError(.errorAuthorizationDenied)
        await export.add(makeRun())
        XCTAssertTrue(files.pendingRuns().isEmpty)
    }

    func testTwoCallsAtOnceAddARunOnce() async {
        let export = makeExport()
        await export.setOn(true)
        let run = makeRun()
        async let first: Void = export.add(run)
        async let second: Void = export.addWaiting(for: "user_1")
        _ = await (first, second)
        await export.addWaiting(for: "user_1")
        XCTAssertEqual(library.added.map(\.id), [run.id])
    }

    func testDeletingTheAccountDropsItsWaitingRuns() async {
        let export = makeExport()
        await export.setOn(true)
        library.error = HKError(.errorDatabaseInaccessible)
        await export.add(makeRun(userId: "user_1"))
        await export.add(makeRun(userId: "user_2"))
        export.removeWaiting(for: "user_1")
        XCTAssertEqual(files.pendingRuns().map(\.userId), ["user_2"])
    }

    // MARK: - Saving

    private func save(addsToHealth: Bool) async -> HealthExport {
        let export = makeExport()
        await export.setOn(true)
        let runFiles = RunFiles(directory: files.directory.appending(path: "Runs"))
        var clock = start
        let recorder = RunRecorder(sensors: NoSensors(), files: runFiles, settings: RecordSettings(defaults: defaults),
                                   now: { clock })
        let store = RecordRunStore(recorder: recorder, uploads: RunUploadStore(files: runFiles), health: export)
        Self.kept += [recorder, recorder.settings, recorder.heartRate, store.uploads, store]
        store.start(userId: "user_1", workout: nil, unit: .metric)
        clock += 60
        recorder.finish()
        await store.save(weightKg: nil, addsToHealth: addsToHealth, wait: .milliseconds(200)) {}
        try? await Task.sleep(for: .milliseconds(200))
        return export
    }

    func testSavingARunAddsItOnlyWhenAsked() async {
        _ = await save(addsToHealth: false)
        XCTAssertTrue(library.added.isEmpty)
        _ = await save(addsToHealth: true)
        XCTAssertEqual(library.added.map { $0.end.timeIntervalSince($0.start) }, [60])
    }

    func testSigningOutTurnsItOff() async {
        let export = await save(addsToHealth: false)
        (Self.kept.last { $0 is RecordRunStore } as? RecordRunStore)?.signedOut()
        XCTAssertEqual(export.choice, .off)
    }
}
