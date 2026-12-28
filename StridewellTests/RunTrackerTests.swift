//
//  RunTrackerTests.swift
//  StridewellTests
//
//  Replays made-up runs through the tracker: distance and pace, GPS filtering,
//  pauses, laps, climbing, cadence, targets, and the request sent to the backend.
//

import CoreLocation
import XCTest
@testable import Stridewell

final class RunTrackerTests: XCTestCase {

    // MARK: - Made-up runs

    private static let metresPerDegree = 111_195.08

    /// A fix `north` metres from the start.
    private func fix(_ t: Double, north: Double, east: Double = 0, accuracy: Double = 5,
                     altitude: Double = 50, altitudeAccuracy: Double = 3, speed: Double = 3) -> RunEvent {
        .fix(LocationFix(
            t: t,
            latitude: north / Self.metresPerDegree,
            longitude: east / Self.metresPerDegree,
            accuracy: accuracy, altitude: altitude, altitudeAccuracy: altitudeAccuracy, speed: speed
        ))
    }

    /// One fix a second, due north at a steady speed.
    private func straight(from start: Int = 0, seconds: Int, speed: Double = 3, startingAt north: Double = 0) -> [RunEvent] {
        (0...seconds).map { fix(Double(start + $0), north: north + Double($0) * speed, speed: speed) }
    }

    private func track(_ events: [RunEvent], lap: Double = 1000) -> RunTracker {
        RunTracker(lapLength: lap, events: events)
    }

    /// The same numbers on every run.
    private struct Noise: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    // MARK: - Distance and pace

    func testSteadyRunMeasuresDistanceTimeAndPace() {
        let metrics = track(straight(seconds: 600)).metrics(at: 600)
        XCTAssertEqual(metrics.distance, 1800, accuracy: 4)
        XCTAssertEqual(metrics.moving, 600)
        XCTAssertEqual(metrics.averagePace!, 333.3, accuracy: 1)
        XCTAssertEqual(metrics.currentPace!, 333.3, accuracy: 15)
    }

    /// Ten laps of a 400 m track, with the slowly drifting error a phone has.
    func testMeasuredCourseIsWithinTwoPercent() {
        for seed in UInt64(1)...5 {
            var noise = Noise(state: seed)
            let radius = 400 / (2 * Double.pi)
            var driftNorth = 0.0, driftEast = 0.0
            var events: [RunEvent] = []
            for second in 0...1200 {
                driftNorth = driftNorth * 0.97 + Double.random(in: -0.6...0.6, using: &noise)
                driftEast = driftEast * 0.97 + Double.random(in: -0.6...0.6, using: &noise)
                let angle = Double(second) * (4000.0 / 1200) / radius
                events.append(fix(Double(second), north: radius * cos(angle) + driftNorth,
                                  east: radius * sin(angle) + driftEast, accuracy: 6, speed: 3.3))
            }
            events.append(.finish(t: 1200))
            XCTAssertEqual(track(events).distance, 4000, accuracy: 80, "seed \(seed)")
        }
    }

    func testStandingStillAddsNoDistanceAndHidesPace() {
        var noise = Noise(state: 7)
        var events = straight(seconds: 60)
        for second in 61...180 {
            events.append(fix(Double(second), north: 180 + Double.random(in: -4...4, using: &noise),
                              east: Double.random(in: -4...4, using: &noise), speed: 0.1))
        }
        let metrics = track(events).metrics(at: 180)
        XCTAssertEqual(metrics.distance, 180, accuracy: 4)
        XCTAssertNil(metrics.currentPace)
        XCTAssertNotNil(metrics.averagePace)
    }

    func testPaceFollowsAChangeOfSpeed() {
        let events = straight(seconds: 120, speed: 2.5) + straight(from: 121, seconds: 60, speed: 5, startingAt: 305)
        XCTAssertEqual(track(events).metrics(at: 181).currentPace!, 200, accuracy: 10)
    }

    func testPaceIsHiddenWhenFixesStop() {
        let tracker = track(straight(seconds: 60))
        XCTAssertNotNil(tracker.metrics(at: 65).currentPace)
        XCTAssertNil(tracker.metrics(at: 75).currentPace)
        XCTAssertEqual(tracker.metrics(at: 75).moving, 75)
    }

    // MARK: - Bad fixes

    func testUncertainAndRepeatedFixesAreDropped() {
        var events = straight(seconds: 60)
        events.append(fix(61, north: 400, accuracy: 45))
        events.append(fix(61, north: 400, accuracy: -1))
        events.append(fix(30, north: 90))
        XCTAssertEqual(track(events).distance, 180, accuracy: 4)
    }

    func testAJumpIsDroppedAndTheRunCarriesOn() {
        var events = straight(seconds: 60)
        events.append(fix(61, north: 183, east: 90))
        events += straight(from: 62, seconds: 60, startingAt: 186)
        XCTAssertEqual(track(events).distance, 366, accuracy: 6)
    }

    func testALastingJumpStartsANewLineWithoutTheGap() {
        let events = straight(seconds: 60) + straight(from: 61, seconds: 60, startingAt: 5183)
        let tracker = track(events)
        XCTAssertEqual(tracker.distance, 180 + 180, accuracy: 20)
        XCTAssertEqual(Set(tracker.points.map(\.stretch)).count, 2)
    }

    func testABetterFixReplacesARoughStart() {
        let events = [fix(0, north: 28, east: 0, accuracy: 28, speed: -1), fix(1, north: 0, accuracy: 6, speed: 0)]
            + straight(from: 2, seconds: 60)
        XCTAssertEqual(track(events).distance, 180, accuracy: 4)
    }

    func testATunnelIsBridged() {
        let events = straight(seconds: 60) + straight(from: 120, seconds: 60, startingAt: 360)
        XCTAssertEqual(track(events).distance, 540, accuracy: 5)
    }

    // MARK: - Pauses

    func testPauseStopsTimeAndDistance() {
        var events = straight(seconds: 100)
        events.append(.pause(t: 100))
        events += straight(from: 101, seconds: 98, startingAt: 303)
        events.append(.resume(t: 200, sensorsRestarted: false))
        events += straight(from: 201, seconds: 100, startingAt: 900)
        let tracker = track(events)
        let metrics = tracker.metrics(at: 301)
        XCTAssertEqual(metrics.distance, 600, accuracy: 6)
        XCTAssertEqual(metrics.moving, 201)
        XCTAssertEqual(metrics.elapsed, 301)
        XCTAssertEqual(tracker.pauses, [100...200])
    }

    func testPausedMetrics() {
        let tracker = track(straight(seconds: 100) + [.pause(t: 100), .tick(t: 142)])
        let metrics = tracker.metrics(at: 142)
        XCTAssertEqual(metrics.pausedFor, 42)
        XCTAssertEqual(metrics.moving, 100)
        XCTAssertNil(metrics.currentPace)
    }

    func testAFixFromBeforeResumingIsIgnored() {
        var events = straight(seconds: 100)
        events += [.pause(t: 100), .resume(t: 200, sensorsRestarted: false), fix(199.5, north: 305)]
        events += straight(from: 201, seconds: 10, startingAt: 600)
        XCTAssertEqual(track(events).distance, 330, accuracy: 6)
    }

    /// The time spent looking at the paused screen is not part of the run.
    func testFinishingFromAPauseEndsTheRunAtThePause() {
        let tracker = track(straight(seconds: 600) + [.pause(t: 600), .tick(t: 700), .finish(t: 725)])
        let metrics = tracker.metrics(at: 9999)
        XCTAssertEqual(metrics.elapsed, 600)
        XCTAssertEqual(metrics.moving, 600)
        XCTAssertTrue(tracker.pauses.isEmpty)
    }

    // MARK: - Laps

    func testLapsAreCutAtEachKilometre() {
        let tracker = track(straight(seconds: 800) + [.finish(t: 800)])
        XCTAssertEqual(tracker.laps.count, 3)
        XCTAssertEqual(tracker.laps[0].distance, 1000)
        XCTAssertEqual(tracker.laps[0].moving, 333.3, accuracy: 1)
        XCTAssertEqual(tracker.laps[2].distance, 400, accuracy: 3)
        XCTAssertEqual(tracker.laps.reduce(0) { $0 + $1.distance }, tracker.distance, accuracy: 0.01)
        XCTAssertEqual(tracker.laps.reduce(0) { $0 + $1.moving }, 800, accuracy: 0.01)
    }

    func testATinyLastLapJoinsTheOneBefore() {
        let tracker = track(straight(seconds: 336) + [.finish(t: 336)])
        XCTAssertEqual(tracker.laps.count, 1)
        XCTAssertEqual(tracker.laps[0].distance, 1008, accuracy: 1)
        XCTAssertEqual(tracker.laps[0].moving, 336, accuracy: 0.01)
    }

    func testAPauseCountsInALapsElapsedTimeOnly() {
        var events = straight(seconds: 100) + [.pause(t: 100), .resume(t: 160, sensorsRestarted: false)]
        events += straight(from: 160, seconds: 300, startingAt: 300)
        let lap = track(events).laps[0]
        XCTAssertEqual(lap.elapsed - lap.moving, 60, accuracy: 0.01)
    }

    // MARK: - Climbing

    func testBarometerClimbIgnoresWobbles() {
        var events: [RunEvent] = []
        for second in 0...600 {
            let hill = second <= 300 ? Double(second) * 0.1 : 30 - Double(second - 300) * 0.05
            events.append(.altitude(t: Double(second), relative: hill + (second.isMultiple(of: 2) ? 0.4 : -0.4)))
        }
        let tracker = track(events)
        XCTAssertEqual(tracker.gain!, 30, accuracy: 1.5)
        XCTAssertEqual(tracker.loss!, 15, accuracy: 1.5)
    }

    func testFlatGroundHasNoClimb() {
        let events = (0...600).map { RunEvent.altitude(t: Double($0), relative: sin(Double($0)) * 0.8) }
        XCTAssertEqual(track(events).gain, 0)
    }

    func testHeightChangedDuringAPauseIsNotClimbed() {
        let events: [RunEvent] = [.altitude(t: 0, relative: 0), .altitude(t: 5, relative: 0), .pause(t: 10),
                                  .altitude(t: 20, relative: 40), .resume(t: 30, sensorsRestarted: false),
                                  .altitude(t: 31, relative: 40), .altitude(t: 40, relative: 45)]
        XCTAssertEqual(track(events).gain, 5)
    }

    func testGPSAltitudeIsUsedWithoutABarometer() {
        let events = (0...300).map { fix(Double($0), north: Double($0) * 3, altitude: 50 + Double($0) * 0.1) }
        XCTAssertEqual(track(events).gain!, 30, accuracy: 3)
    }

    func testNoAltitudeMeansNoClimbRatherThanZero() {
        let events = (0...60).map { fix(Double($0), north: Double($0) * 3, altitudeAccuracy: -1) }
        XCTAssertNil(track(events).gain)
    }

    func testAltitudesSitAtGPSHeightAfterTheBarometerRestarts() {
        var events: [RunEvent] = []
        for second in 0...50 {
            events += [.altitude(t: Double(second), relative: Double(second) * 0.1),
                       fix(Double(second), north: Double(second) * 4, altitude: 100 + Double(second) * 0.1)]
        }
        events += [.pause(t: 50), .resume(t: 90, sensorsRestarted: true)]
        for second in 91...140 {
            let step = Double(second - 91)
            events += [.altitude(t: Double(second), relative: step * 0.1),
                       fix(Double(second), north: 300 + step * 4, altitude: 105 + step * 0.1)]
        }
        let altitudes = track(events).altitudes().compactMap { $0 }
        XCTAssertEqual(altitudes.first!, 100, accuracy: 0.5)
        XCTAssertEqual(altitudes.last!, 110, accuracy: 0.5)
    }

    // MARK: - Cadence

    func testCadenceIsShownAveragedAndThenGoesStale() {
        var events: [RunEvent] = []
        for second in 0...100 {
            if second.isMultiple(of: 5) { events.append(.cadence(t: Double(second), spm: second < 50 ? 160 : 180)) }
            events.append(fix(Double(second), north: Double(second) * 3))
        }
        let tracker = track(events)
        XCTAssertEqual(tracker.metrics(at: 101).cadence, 180)
        XCTAssertEqual(tracker.metrics(at: 101).averageCadence!, 170, accuracy: 1)
        XCTAssertNil(tracker.metrics(at: 120).cadence)
        XCTAssertNil(track(straight(seconds: 60)).metrics(at: 60).averageCadence)
    }

    // MARK: - Targets

    private func session(workout: RunWorkout? = nil, goal: RunGoal? = nil) -> RunSession {
        RunSession(id: UUID(uuidString: "0F8FAD5B-D9CB-469F-A165-70867728950E")!, userId: "user_1",
                   startedAt: Date(timeIntervalSince1970: 1_798_200_000), timezone: "America/Los_Angeles",
                   sport: .run, workout: workout, goal: goal, lapLength: 1000)
    }

    private func workout(distance: Double?, duration: Double?) -> RunWorkout {
        RunWorkout(planDate: "2026-12-25", label: "Easy Run", type: "easy", distance: distance,
                   duration: duration, paceRange: nil)
    }

    func testAWorkoutsDistanceIsTheTargetBeforeItsTime() {
        XCTAssertEqual(session(workout: workout(distance: 5000, duration: 1800)).target?.kind, .distance)
        XCTAssertEqual(session(workout: workout(distance: nil, duration: 1800)).target?.kind, .time)
        XCTAssertNil(session(workout: workout(distance: nil, duration: nil)).target)
        XCTAssertNil(session().target)
    }

    func testDistanceProgress() {
        let metrics = track(straight(seconds: 600)).metrics(at: 600)
        let progress = RunProgress(target: RunGoal(kind: .distance, value: 3000), metrics: metrics)
        XCTAssertEqual(progress.remaining, 1200, accuracy: 4)
        XCTAssertEqual(progress.estimatedFinish!, 1000, accuracy: 3)
        XCTAssertFalse(progress.isReached)

        let past = RunProgress(target: RunGoal(kind: .distance, value: 1500), metrics: metrics)
        XCTAssertEqual(past.remaining, -300, accuracy: 4)
        XCTAssertTrue(past.isReached)
        XCTAssertEqual(past.fraction, 1)
    }

    func testTimeProgressEstimatesADistance() {
        let metrics = track(straight(seconds: 600)).metrics(at: 600)
        let progress = RunProgress(target: RunGoal(kind: .time, value: 1800), metrics: metrics)
        XCTAssertEqual(progress.remaining, 1200)
        XCTAssertEqual(progress.estimatedFinish!, 5400, accuracy: 15)
    }

    // MARK: - Files

    func testEveryEventSurvivesBeingWrittenAndRead() {
        let events: [RunEvent] = [
            fix(1.25, north: 120, east: -40), .altitude(t: 2, relative: -3.5), .cadence(t: 3, spm: 172),
            .cadence(t: 4, spm: nil), .heartRate(t: 4.5, bpm: 148), .tick(t: 5), .pause(t: 6), .resume(t: 7, sensorsRestarted: true),
            .resume(t: 8, sensorsRestarted: false), .finish(t: 9)
        ]
        let read = events.compactMap { RunEvent(line: Substring($0.line)) }
        XCTAssertEqual(read.count, events.count)
        XCTAssertEqual(read.map(\.line), events.map(\.line))
        XCTAssertEqual(read.dropFirst(), events.dropFirst())
        for bad in ["", "f,1,2", "x,1", "f,1,,3,4,5,6,7", "p,", "r,5", "h,5", "h,5,", "h,5,14.5"] {
            XCTAssertNil(RunEvent(line: Substring(bad)), bad)
        }
    }

    private func makeFiles() -> RunFiles {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return RunFiles(directory: directory)
    }

    func testAKilledRunIsReadBackUpToTheLastWholeLine() throws {
        let files = makeFiles()
        XCTAssertNil(files.unfinishedRun())
        let session = session(goal: RunGoal(kind: .time, value: 1800))
        let writer = try files.startRun(session)
        let events = straight(seconds: 300)
        try events.forEach { try writer.append($0) }

        // Cut the file in the middle of its last line.
        let url = files.directory.appending(path: "active.run")
        let data = try Data(contentsOf: url)
        try data.dropLast(9).write(to: url)

        let found = try XCTUnwrap(files.unfinishedRun())
        XCTAssertEqual(found.session, session)
        XCTAssertEqual(found.events.count, events.count - 1)

        // Carrying on after the cut keeps every later line.
        let next = try files.continueRun()
        try next.append(.pause(t: 299))
        try next.append(.resume(t: 900, sensorsRestarted: true))
        let resumed = try XCTUnwrap(files.unfinishedRun())
        XCTAssertEqual(resumed.events.suffix(2), [.pause(t: 299), .resume(t: 900, sensorsRestarted: true)])
        let metrics = RunTracker(lapLength: 1000, events: resumed.events).metrics(at: 910)
        XCTAssertEqual(metrics.moving, 309, accuracy: 0.01)
        XCTAssertEqual(metrics.distance, 897, accuracy: 6)

        files.removeActiveRun()
        XCTAssertNil(files.unfinishedRun())
    }

    // MARK: - Request

    /// Two pauses, a hill, cadence and a cold barometer: every field filled in.
    private func fullRun() -> [RunEvent] {
        var events: [RunEvent] = []
        var north = 0.0
        for second in 0...1500 {
            let t = Double(second)
            if second == 400 { events.append(.pause(t: t)) }
            if second == 460 { events.append(.resume(t: t, sensorsRestarted: false)) }
            if second == 900 { events.append(.pause(t: t)) }
            if second == 1000 { events.append(.resume(t: t, sensorsRestarted: true)) }
            let paused = (400..<460).contains(second) || (900..<1000).contains(second)
            if !paused { north += 3 }
            if second > 5 { events.append(.altitude(t: t, relative: 20 * sin(t / 200))) }
            if second > 10, second.isMultiple(of: 3) { events.append(.cadence(t: t, spm: 168 + Double(second % 9))) }
            events.append(fix(t, north: north, altitude: 60 + 20 * sin(t / 200)))
        }
        return events + [.pause(t: 1500), .finish(t: 1530)]
    }

    func testRequestAddsUp() throws {
        let session = session(workout: workout(distance: 4000, duration: nil), goal: RunGoal(kind: .time, value: 60))
        let request = RecordedRunRequest(session: session, tracker: track(fullRun()), weightKg: 70)
        XCTAssertEqual(request.id, "0f8fad5b-d9cb-469f-a165-70867728950e")
        XCTAssertEqual(request.started_at, "2026-12-25T12:00:00Z")
        XCTAssertEqual(request.workout?.plan_date, "2026-12-25")
        XCTAssertNil(request.goal, "A goal is not sent with a workout")
        XCTAssertEqual(request.elapsed_time_s, 1500)
        XCTAssertEqual(request.moving_time_s, 1340)
        XCTAssertEqual(request.pauses, [[400, 460], [900, 1000]])
        XCTAssertEqual(request.calories_kcal!, Int((request.distance_m * 0.07).rounded()), accuracy: 1)
        XCTAssertEqual(request.track.dist.last!, request.distance_m, accuracy: 0.1)
        XCTAssertEqual(request.laps.reduce(0) { $0 + $1.distance_m }, request.distance_m, accuracy: 1)
        for count in [request.track.lat.count, request.track.lng.count, request.track.dist.count,
                      request.track.alt!.count, request.track.cadence!.count] {
            XCTAssertEqual(count, request.track.t.count)
        }
        XCTAssertEqual(request.track.t, request.track.t.sorted())
        XCTAssertEqual(request.track.dist, request.track.dist.sorted())
        XCTAssertLessThanOrEqual(request.moving_time_s, request.elapsed_time_s)

        try writeForBackendCheck(request, name: "full")
    }

    func testRequestWithNoMotionAccessLeavesFieldsOut() throws {
        let events = (0...400).map { fix(Double($0), north: Double($0) * 3, altitudeAccuracy: -1) } + [.finish(t: 400)]
        let request = RecordedRunRequest(session: session(goal: RunGoal(kind: .distance, value: 5000)),
                                         tracker: track(events), weightKg: nil)
        XCTAssertNil(request.elevation_gain_m)
        XCTAssertNil(request.avg_cadence_spm)
        XCTAssertNil(request.calories_kcal)
        XCTAssertNil(request.track.alt)
        XCTAssertNil(request.track.cadence)
        XCTAssertEqual(request.goal, RunGoal(kind: .distance, value: 5000))
        try writeForBackendCheck(request, name: "bare")
    }

    func testARunWithNoGPSCanStillBeSaved() throws {
        let tracker = track([.tick(t: 60), .tick(t: 1800), .finish(t: 1800)])
        let request = RecordedRunRequest(session: session(), tracker: tracker, weightKg: nil)
        XCTAssertEqual(request.distance_m, 0)
        XCTAssertEqual(request.moving_time_s, 1800)
        XCTAssertTrue(request.track.t.isEmpty)
        try writeForBackendCheck(request, name: "nogps")
    }

    func testAVeryLongTrackIsThinned() {
        let kept = RecordedRunRequest.kept(count: 250_001, limit: 100_000)
        XCTAssertEqual(kept.count, 100_000)
        XCTAssertEqual(kept.first, 0)
        XCTAssertEqual(kept.last, 250_000)
        XCTAssertEqual(Set(kept).count, kept.count)
        XCTAssertEqual(RecordedRunRequest.kept(count: 0, limit: 10), [])
    }

    func testPolylineRoundTrip() {
        let points = track(fullRun()).points.map {
            CLLocationCoordinate2D(latitude: $0.latitude + 47.6, longitude: $0.longitude - 122.3)
        }
        let decoded = PolylineDecoder.decode(PolylineEncoder.encode(points))
        XCTAssertEqual(decoded.count, points.count)
        for (a, b) in zip(points, decoded) {
            XCTAssertEqual(a.latitude, b.latitude, accuracy: 0.000006)
            XCTAssertEqual(a.longitude, b.longitude, accuracy: 0.000006)
        }
    }

    /// Set RUN_REQUEST_DIR to keep the request bodies, to run them through the
    /// backend's own checks.
    private func writeForBackendCheck(_ request: RecordedRunRequest, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["RUN_REQUEST_DIR"] else { return }
        try JSONEncoder().encode(request).write(to: URL(filePath: path).appending(path: "\(name).json"))
    }
}
