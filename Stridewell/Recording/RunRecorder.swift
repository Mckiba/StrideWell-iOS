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
    func update(_ session: RunSession, metrics: RunMetrics, isPaused: Bool, reachedTarget: Bool)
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
    @ObservationIgnored private let files: RunFiles
    @ObservationIgnored private let lockScreen: RunLockScreen?
    @ObservationIgnored private let now: () -> Date

    @ObservationIgnored private var writer: RunFileWriter?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var targetMessage: Task<Void, Never>?
    @ObservationIgnored private var hasReachedTarget = false
    @ObservationIgnored private var lastFixAt: Date?
    @ObservationIgnored private var lastTickAt = 0.0
    @ObservationIgnored private var pathCount = 0
    @ObservationIgnored private var isLocating = false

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
        now: @escaping () -> Date = Date.init
    ) {
        self.sensors = sensors
        self.files = files
        self.lockScreen = lockScreen
        self.now = now
        locationAccess = sensors.locationAccess
        sensors.onReading = { [weak self] in self?.receive($0) }
        sensors.onAccessChange = { [weak self] in self?.accessChanged() }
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
        stopTimer()
        signal = .searching
        lastFixAt = nil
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
        openFile { try files.startRun(session) }
        phase = .running
        record()
        lockScreen?.show(session, metrics: metrics, isPaused: false)
    }

    private func record() {
        isLocating = false
        sensors.startRecording()
        startTimer()
    }

    // MARK: - During the run

    func pause() {
        guard phase == .running else { return }
        add(.pause(t: elapsed))
        phase = .paused
        writer?.sync()
        refresh()
        updateLockScreen()
    }

    func resume() {
        switch phase {
        case .paused:
            add(.resume(t: elapsed, sensorsRestarted: false))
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
        } else if phase == .paused, elapsed - (tracker?.pausedAt ?? 0) >= Self.resumeDelay {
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
        phase = .ready
    }

    private func stopRecording() {
        targetMessage?.cancel()
        showsTargetReached = false
        stopTimer()
        sensors.stop()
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
        rebuildPath()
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
            let next = GPSSignal(accuracy: fix.accuracy)
            if signal != next { signal = next }
        }

        guard phase == .running, let session else { return }
        let t = reading.date.timeIntervalSince(session.startedAt)
        guard t >= 0 else { return }
        switch reading.value {
        case .fix(var fix):
            fix.t = t
            add(.fix(fix))
            refresh()
        case .altitude(let metres):
            add(.altitude(t: t, relative: metres))
        case .cadence(let spm):
            add(.cadence(t: t, spm: spm))
        }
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
        if phase == .running, !hasReachedTarget, progress?.isReached == true { reachTarget() }
    }

    private func reachTarget() {
        hasReachedTarget = true
        showsTargetReached = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if let session {
            lockScreen?.update(session, metrics: metrics, isPaused: false, reachedTarget: true)
        }
        targetMessage = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.showsTargetReached = false
        }
    }

    private func updateLockScreen() {
        guard let session else { return }
        lockScreen?.update(session, metrics: metrics, isPaused: phase == .paused, reachedTarget: false)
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
