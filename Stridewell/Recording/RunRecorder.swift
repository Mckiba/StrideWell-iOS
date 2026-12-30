//
//  RunRecorder.swift
//  Stridewell
//
//  Records one run at a time: owns the sensors, the timer and the file the run
//  is written to, and publishes the numbers the screens show. RunTracker does
//  the calculations.
//

import CoreLocation
import Foundation
import UIKit

/// What the athlete chose on the start screen.
struct RunSetup: Equatable {
    let userId: String
    let sport: RecordedSport
    let workout: RunWorkout?
    let goal: RunGoal?
    var route: PlannedRoute?
    /// Metres per automatic lap.
    let lapLength: Double
}

enum GPSSignal: Equatable {
    case searching
    case weak
    case fair
    case strong

    init(accuracy: Double) {
        switch accuracy {
        case ..<0:    self = .searching
        case ...12:   self = .strong
        case ...30:   self = .fair
        default:      self = .weak
        }
    }

    var isGoodEnough: Bool { self == .strong || self == .fair }
}

/// Shows the run on the lock screen.
protocol RunLockScreen: AnyObject {
    func show(_ session: RunSession, metrics: RunMetrics, isPaused: Bool)
    func update(_ session: RunSession, metrics: RunMetrics, isPaused: Bool, isOffRoute: Bool, reachedTarget: Bool)
    /// Tells the athlete they are away from their route, while the app isn't open.
    func warnOffRoute(_ session: RunSession, route: String, distance: Double)
    func clearOffRoute()
    func end()
    /// Waits until every change so far has gone out.
    func settle() async
}

@Observable
final class RunRecorder {

    enum Phase: Equatable {
        case ready
        case running
        case paused
        /// Ended, not saved or discarded yet.
        case finished
        /// Found after the app was closed during a run.
        case recovered(closedAt: Date)
    }

    // MARK: - State

    private(set) var phase = Phase.ready
    /// The run being recorded; nil until it starts.
    private(set) var session: RunSession?
    private(set) var metrics = RunMetrics()
    private(set) var signal = GPSSignal.searching
    private(set) var locationAccess: LocationAccess
    /// Lines to draw on the map. Nothing joins one to the next.
    private(set) var path: [[CLLocationCoordinate2D]] = []
    /// True for a few seconds after the target is reached.
    private(set) var showsTargetReached = false
    /// Standing still, with the timer stopped until the athlete moves.
    private(set) var isAutoPaused = false
    /// How the pace compares with the plan; nil when there is nothing to say.
    private(set) var advice: PaceCoach.Advice?
    /// Where the athlete is; the screens ask for it when they need it.
    @ObservationIgnored private(set) var position: CLLocationCoordinate2D?

    /// The route being followed.
    private(set) var route: PlannedRoute?
    /// Its line, which a loop run the other way round turns over.
    private(set) var routeLine: RouteLine?
    private(set) var routeProgress: RouteProgress?
    /// The athlete knows they are off the route. Ends when they are back on it.
    private(set) var isOffRouteMuted = false
    /// True for a few seconds at the end of the route.
    private(set) var showsRouteFinished = false

    /// False when the phone could not write the run down, for example when it is full.
    private(set) var isWritingToDisk = true

    @ObservationIgnored private(set) var tracker: RunTracker?

    var progress: RunProgress? {
        session?.target.map { RunProgress(target: $0, metrics: metrics) }
    }

    /// True while leaving would lose track of a run.
    var isActive: Bool { phase != .ready }

    // MARK: - Dependencies

    @ObservationIgnored let sensors: RunSensors
    @ObservationIgnored let settings: RecordSettings
    @ObservationIgnored let heartRate: HeartRateSensor
    @ObservationIgnored private let voice: RunVoice?
    @ObservationIgnored private let files: RunFiles
    @ObservationIgnored private let lockScreen: RunLockScreen?
    @ObservationIgnored private let now: () -> Date

    @ObservationIgnored private var writer: RunFileWriter?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var targetMessage: Task<Void, Never>?
    @ObservationIgnored private var routeMessage: Task<Void, Never>?
    @ObservationIgnored private var follower: RouteFollower?
    @ObservationIgnored private var hasReachedTarget = false
    @ObservationIgnored private var lastFixAt: Date?
    @ObservationIgnored private var lastTickAt = 0.0
    @ObservationIgnored private var pathCount = 0
    @ObservationIgnored private var isLocating = false
    @ObservationIgnored private var autoPause = AutoPause()
    @ObservationIgnored private var coach: PaceCoach?
    @ObservationIgnored private var cues = RunCues()
    /// When the timer last stopped on screen, in seconds since the start.
    @ObservationIgnored private var stoppedAt = 0.0

    /// Seconds between marks in the file that say the run was still going.
    private static let tickInterval = 5.0
    /// Seconds after which the last fix says nothing about the signal now.
    private static let signalAge = 10.0
    /// Seconds after a pause in which the lock screen can't resume.
    private static let resumeDelay = 2.0

    init(
        sensors: RunSensors,
        files: RunFiles = RunFiles(),
        lockScreen: RunLockScreen? = nil,
        voice: RunVoice? = nil,
        settings: RecordSettings,
        heartRate: HeartRateSensor = HeartRateSensor(),
        now: @escaping () -> Date = Date.init
    ) {
        self.sensors = sensors
        self.files = files
        self.lockScreen = lockScreen
        self.voice = voice
        self.settings = settings
        self.heartRate = heartRate
        self.now = now
        locationAccess = sensors.locationAccess
        sensors.onReading = { [weak self] in self?.receive($0) }
        sensors.onAccessChange = { [weak self] in self?.accessChanged() }
        heartRate.onReading = { [weak self] in self?.receive(bpm: $0) }
    }

    // MARK: - Access

    private func accessChanged() {
        locationAccess = sensors.locationAccess
        locate()
    }

    func askForPreciseLocation() async {
        await sensors.askForPreciseLocation()
        accessChanged()
    }

    // MARK: - Before the run

    /// Finds the position for the start screen, as soon as the athlete allows it.
    func startLocating() {
        guard phase == .ready else { return }
        isLocating = true
        accessChanged()
        heartRate.connect()
    }

    private func locate() {
        guard isLocating, locationAccess == .precise || locationAccess == .approximate else { return }
        sensors.startLocating()
        startTimer()
    }

    func stopLocating() {
        guard phase == .ready, isLocating else { return }
        isLocating = false
        sensors.stop()
        heartRate.rest()
        stopTimer()
        forgetPosition()
    }

    private func forgetPosition() {
        signal = .searching
        lastFixAt = nil
        position = nil
    }

    func start(_ setup: RunSetup) {
        guard phase == .ready else { return }
        closeForgottenRun()
        let session = RunSession(
            id: UUID(),
            userId: setup.userId,
            startedAt: now(),
            timezone: TimeZone.current.identifier,
            sport: setup.sport,
            workout: setup.workout,
            goal: setup.goal,
            lapLength: setup.lapLength
        )
        self.session = session
        tracker = RunTracker(lapLength: setup.lapLength)
        metrics = RunMetrics()
        path = []
        pathCount = 0
        hasReachedTarget = false
        lastTickAt = 0
        coach = session.paceTarget.map { PaceCoach(target: $0) }
        cues = RunCues()
        openFile { try files.startRun(session) }
        phase = .running
        if let route = setup.route { follow(route) }
        record()
        lockScreen?.show(session, metrics: metrics, isPaused: false)
    }

    private func record() {
        isLocating = false
        autoPause = AutoPause()
        sensors.startRecording()
        heartRate.connect()
        startTimer()
    }

    // MARK: - During the run

    func pause() {
        guard phase == .running else { return }
        // After an automatic pause this one changes nothing but the screen.
        add(.pause(t: elapsed))
        isAutoPaused = false
        phase = .paused
        stoppedAt = elapsed
        writer?.sync()
        refresh()
        updateLockScreen()
    }

    func resume() {
        switch phase {
        case .paused,
             .running where isAutoPaused:
            add(.resume(t: elapsed, sensorsRestarted: false))
            isAutoPaused = false
            autoPause = AutoPause()
            phase = .running
        case .recovered:
            openFile { try files.continueRun() }
            // The time the app was closed is a pause.
            add(.pause(t: tracker?.latest ?? 0))
            add(.resume(t: elapsed, sensorsRestarted: true))
            phase = .running
            record()
            if let session { lockScreen?.show(session, metrics: metrics, isPaused: false) }
        default:
            return
        }
        refresh()
        updateLockScreen()
    }

    /// For the button on the lock screen. The card shows a pause late, so a
    /// second press right after one must not resume the run.
    func setPaused(_ paused: Bool) async {
        if paused {
            pause()
        } else if phase == .paused || isAutoPaused, elapsed - stoppedAt >= Self.resumeDelay {
            resume()
        } else {
            // The button has already flipped; put it back.
            updateLockScreen()
        }
        await lockScreen?.settle()
    }

    func finish() {
        switch phase {
        case .running, .paused:
            add(.finish(t: elapsed))
        case .recovered:
            openFile { try files.continueRun() }
            add(.finish(t: tracker?.latest ?? 0))
        default:
            return
        }
        stopRecording()
        refresh()
        phase = .finished
    }

    /// Deletes the run, or lets go of one that has been saved.
    func clear() {
        files.removeActiveRun()
        leave()
    }

    /// Stops without ending the run. Its file stays, to be recovered later.
    func leave() {
        stopRecording()
        session = nil
        tracker = nil
        metrics = RunMetrics()
        path = []
        pathCount = 0
        showsTargetReached = false
        dropRoute()
        forgetPosition()
        phase = .ready
    }

    private func stopRecording() {
        targetMessage?.cancel()
        showsTargetReached = false
        routeMessage?.cancel()
        showsRouteFinished = false
        if route != nil { lockScreen?.clearOffRoute() }
        isAutoPaused = false
        advice = nil
        voice?.stop()
        stopTimer()
        sensors.stop()
        heartRate.rest()
        isLocating = false
        writer?.sync()
        writer = nil
        lockScreen?.end()
    }

    // MARK: - After the app was closed

    /// Picks up a run the app was closed in the middle of. Another athlete's run
    /// is left alone until they sign in again.
    func recover(userId: String) {
        guard phase == .ready else { return }
        lockScreen?.end()
        guard let found = files.unfinishedRun(), found.session.userId == userId else { return }
        stopLocating()
        let tracker = RunTracker(lapLength: found.session.lapLength, events: found.events)
        session = found.session
        self.tracker = tracker
        hasReachedTarget = false
        refresh(at: tracker.latest)
        hasReachedTarget = progress?.isReached == true
        coach = found.session.paceTarget.map { PaceCoach(target: $0) }
        cues = RunCues(laps: tracker.laps.count, progress: progress)
        rebuildPath()
        recoverRoute(found.session)
        phase = tracker.finishedAt == nil
            ? .recovered(closedAt: found.session.startedAt.addingTimeInterval(tracker.latest))
            : .finished
    }

    /// A run another athlete left unfinished on this phone is saved for them, so
    /// that starting a new one does not write over it.
    private func closeForgottenRun() {
        guard let found = files.unfinishedRun() else { return }
        var tracker = RunTracker(lapLength: found.session.lapLength, events: found.events)
        tracker.apply(.finish(t: tracker.latest))
        try? files.save(PendingRun(session: found.session, tracker: tracker, weightKg: nil))
    }

    // MARK: - Readings

    private var elapsed: Double {
        guard let session else { return 0 }
        return max(0, now().timeIntervalSince(session.startedAt))
    }

    private func receive(_ reading: SensorReading) {
        if case .fix(let fix) = reading.value, now().timeIntervalSince(reading.date) < Self.signalAge {
            lastFixAt = reading.date
            if fix.accuracy >= 0 { position = CLLocationCoordinate2D(latitude: fix.latitude, longitude: fix.longitude) }
            let next = GPSSignal(accuracy: fix.accuracy)
            if signal != next { signal = next }
        }

        guard phase == .running, let session else { return }
        let t = reading.date.timeIntervalSince(session.startedAt)
        guard t >= 0 else { return }
        switch reading.value {
        case .fix(var fix):
            fix.t = t
            if !isAutoPaused { add(.fix(fix)) }
            followRoute(fix)
            refresh()
            watchForStops(fix)
        case .altitude(let metres):
            add(.altitude(t: t, relative: metres))
        case .cadence(let spm):
            add(.cadence(t: t, spm: spm))
        }
    }

    private func receive(bpm: Int) {
        guard phase == .running else { return }
        add(.heartRate(t: elapsed, bpm: bpm))
    }

    private func watchForStops(_ fix: LocationFix) {
        guard settings.autoPauses || isAutoPaused else { return }
        switch autoPause.add(fix) {
        case .stopped(let t):
            add(.pause(t: t))
            isAutoPaused = true
            stoppedAt = elapsed
            advice = nil
        case .moving(let fixes):
            add(.resume(t: fixes.first?.t ?? elapsed, sensorsRestarted: false))
            fixes.forEach { add(.fix($0)) }
            isAutoPaused = false
        case nil:
            return
        }
        refresh()
        updateLockScreen()
    }

    private func add(_ event: RunEvent) {
        tracker?.apply(event)
        extendPath()
        do {
            try writer?.append(event)
        } catch {
            isWritingToDisk = false
        }
    }

    private func openFile(_ open: () throws -> RunFileWriter) {
        writer = nil
        do {
            writer = try open()
            isWritingToDisk = true
        } catch {
            isWritingToDisk = false
        }
    }

    // MARK: - Every second

    private func startTimer() {
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    func tick() {
        if let lastFixAt, now().timeIntervalSince(lastFixAt) > Self.signalAge, signal != .searching {
            signal = .searching
        }
        guard phase == .running || phase == .paused else { return }
        if elapsed - lastTickAt >= Self.tickInterval {
            lastTickAt = elapsed
            add(.tick(t: elapsed))
            updateLockScreen()
        }
        refresh()
    }

    private func refresh(at t: Double? = nil) {
        guard let tracker else { return }
        metrics = tracker.metrics(at: t ?? elapsed)
        guard phase == .running, !isAutoPaused else { return }
        if !hasReachedTarget, progress?.isReached == true { reachTarget() }
        coachPace(tracker)
        speak(tracker)
    }

    /// Past the target the plan is done, so the pace is up to the athlete.
    private func coachPace(_ tracker: RunTracker) {
        let pace = hasReachedTarget ? nil : tracker.pace(
            at: elapsed, over: PaceCoach.Limits.window, atLeast: PaceCoach.Limits.shortestWindow
        )
        coach?.update(pace: pace, moving: metrics.moving)
        if advice != coach?.advice { advice = coach?.advice }
    }

    // MARK: - Spoken cues

    /// Follows the run with cues off too, so turning them on doesn't bring up
    /// what has passed.
    private func speak(_ tracker: RunTracker) {
        guard let session else { return }
        let words = cues.next(session: session, laps: tracker.laps, metrics: metrics, progress: progress, advice: advice)
        if let words, settings.speaksCues { voice?.say(words) }
    }

    /// Says so when turned on, which lets the athlete check the volume.
    func setSpeaksCues(_ speaks: Bool) {
        settings.speaksCues = speaks
        speaks ? voice?.say("Spoken cues are on.") : voice?.stop()
    }

    private func reachTarget() {
        hasReachedTarget = true
        showsTargetReached = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if let session {
            lockScreen?.update(session, metrics: metrics, isPaused: false, isOffRoute: warnsOffRoute, reachedTarget: true)
        }
        targetMessage = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.showsTargetReached = false
        }
    }

    private func updateLockScreen() {
        guard let session else { return }
        lockScreen?.update(session, metrics: metrics, isPaused: phase == .paused || isAutoPaused,
                           isOffRoute: warnsOffRoute, reachedTarget: false)
    }

    // MARK: - Route

    private var warnsOffRoute: Bool { routeProgress?.isOffRoute == true && !isOffRouteMuted }

    /// Follows this route from here on, or none. Recording carries on.
    func follow(_ route: PlannedRoute?) {
        guard let session else { return }
        if self.route != nil { lockScreen?.clearOffRoute() }
        dropRoute()
        files.removeRoute()
        guard let route, let line = route.line else { return updateLockScreen() }
        files.saveRoute(FollowedRoute(runId: session.id, route: route, since: elapsed))
        begin(route, RouteFollower(line: line))
        if let position {
            // The follower wants two positions in a row before it says it is on the route.
            for _ in 0..<2 { _ = follower?.add(position, accuracy: 0, t: elapsed) }
        }
        showRoute()
        updateLockScreen()
    }

    func muteOffRoute() {
        guard routeProgress?.isOffRoute == true else { return }
        isOffRouteMuted = true
        lockScreen?.clearOffRoute()
        updateLockScreen()
    }

    private func followRoute(_ fix: LocationFix) {
        let coordinate = CLLocationCoordinate2D(latitude: fix.latitude, longitude: fix.longitude)
        guard follower != nil else { return }
        let event = follower?.add(coordinate, accuracy: fix.accuracy, t: fix.t)
        showRoute()
        switch event {
        case .leftRoute:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            if let session, let route, case .offRoute(let distance) = routeProgress?.phase {
                lockScreen?.warnOffRoute(session, route: route.name, distance: distance)
            }
            updateLockScreen()
        case .returned:
            isOffRouteMuted = false
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            lockScreen?.clearOffRoute()
            updateLockScreen()
        case .finished:
            finishRoute()
        case .joined, nil:
            break
        }
    }

    private func finishRoute() {
        showsRouteFinished = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        routeMessage = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.showsRouteFinished = false
        }
    }

    private func begin(_ route: PlannedRoute, _ follower: RouteFollower) {
        self.route = route
        self.follower = follower
        showRoute()
    }

    private func showRoute() {
        guard let follower else { return }
        if routeLine != follower.line { routeLine = follower.line }
        if routeProgress != follower.progress { routeProgress = follower.progress }
    }

    private func dropRoute() {
        routeMessage?.cancel()
        showsRouteFinished = false
        isOffRouteMuted = false
        route = nil
        routeLine = nil
        routeProgress = nil
        follower = nil
    }

    /// Goes over the recorded points again to find the place on the route.
    private func recoverRoute(_ session: RunSession) {
        guard let kept = files.route(for: session), let line = kept.route.line else { return }
        var follower = RouteFollower(line: line)
        for point in tracker?.points ?? [] where point.t >= kept.since {
            _ = follower.add(CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
                             accuracy: 0, t: point.t)
        }
        begin(kept.route, follower)
    }

    // MARK: - Path

    private func extendPath() {
        guard let points = tracker?.points, points.count != pathCount else { return }
        guard points.count == pathCount + 1, points.count > 1, !path.isEmpty, let last = points.last,
              points[points.count - 2].stretch == last.stretch else {
            rebuildPath()
            return
        }
        path[path.count - 1].append(CLLocationCoordinate2D(latitude: last.latitude, longitude: last.longitude))
        pathCount = points.count
    }

    private func rebuildPath() {
        let points = tracker?.points ?? []
        path = Self.lines(points)
        pathCount = points.count
    }

    static func lines(_ points: [TrackPoint]) -> [[CLLocationCoordinate2D]] {
        var lines: [[CLLocationCoordinate2D]] = []
        var stretch: Int?
        for point in points {
            if point.stretch != stretch {
                lines.append([])
                stretch = point.stretch
            }
            lines[lines.count - 1].append(CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
        }
        return lines
    }
}

// MARK: - Finished run

extension PendingRun {
    init(session: RunSession, tracker: RunTracker, weightKg: Double?, uploadsToStrava: Bool = false) {
        let coordinates = tracker.points.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
        self.init(
            userId: session.userId,
            title: session.title,
            polyline: PolylineEncoder.encode(coordinates),
            request: RecordedRunRequest(session: session, tracker: tracker, weightKg: weightKg,
                                        uploadsToStrava: uploadsToStrava),
            rejection: nil
        )
    }
}
