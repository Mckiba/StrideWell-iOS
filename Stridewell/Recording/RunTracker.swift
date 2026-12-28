//
//  RunTracker.swift
//  Stridewell
//
//  Turns recording events into a run: distance, pace, climbing, cadence, heart
//  rate, laps and the track. It makes no system calls, so a recording can be replayed.
//

import Foundation

// MARK: - Results

nonisolated struct TrackPoint: Equatable, Sendable {
    let t: Double
    let latitude: Double
    let longitude: Double
    /// Metres run so far.
    let distance: Double
    let cadence: Double?
    let heartRate: Int?
    let gpsAltitude: Double?
    let barometer: Double?
    /// Changes when the barometer starts from zero again.
    let barometerRun: Int
    /// Changes at each pause or GPS jump: no line joins two stretches.
    let stretch: Int
}

nonisolated struct RunLap: Equatable, Sendable {
    var distance: Double
    var elapsed: Double
    var moving: Double
    var gain: Double?
    var loss: Double?
    var cadence: Double?
    var averageHeartRate: Int?
    var maxHeartRate: Int?

    /// Seconds per kilometre.
    var pace: Double? { distance > 0 ? moving / (distance / 1000) : nil }
}

nonisolated struct RunMetrics: Equatable, Sendable {
    /// Seconds with the timer running.
    var moving = 0.0
    /// Seconds since the start, pauses included.
    var elapsed = 0.0
    /// Length of the current pause.
    var pausedFor: Double?
    var distance = 0.0
    /// Seconds per kilometre; nil when standing still or without GPS.
    var currentPace: Double?
    var averagePace: Double?
    /// The lap being run.
    var lapPace: Double?
    var lastLapPace: Double?
    var gain: Double?
    var loss: Double?
    var cadence: Double?
    var averageCadence: Double?
    var heartRate: Int?
    var averageHeartRate: Int?
    var maxHeartRate: Int?
}

// MARK: - Tracker

nonisolated struct RunTracker: Sendable {

    enum Limits {
        /// Metres. Fixes less certain than this are dropped.
        static let accuracy = 30.0
        /// Metres per second. Anything faster is a GPS jump.
        static let topSpeed = 12.0
        /// Metres per second. Slower than this is standing still.
        static let stillSpeed = 0.4
        /// Jumps in a row before the new place is believed.
        static let jumps = 5
        /// Seconds of running that current pace is averaged over.
        static let paceWindow = 20.0
        /// Seconds without a fix before current pace is hidden.
        static let fixAge = 10.0
        /// Seconds without a step count before cadence is hidden.
        static let cadenceAge = 12.0
        /// Seconds a heart rate reading counts for.
        static let heartRateAge = 5.0
        /// Share of the moving time a sensor must cover to describe it.
        static let heartRateCoverage = 0.5
        /// Seconds of running before there is a current pace.
        static let shortestPaceWindow = 5.0
        /// Metres before an average pace means anything.
        static let paceDistance = 20.0
        /// Metres into a lap before its pace means anything.
        static let lapPaceDistance = 100.0
        /// Metres. A shorter last lap is joined to the one before it.
        static let shortLap = 20.0
    }

    let lapLength: Double

    private(set) var points: [TrackPoint] = []
    private(set) var laps: [RunLap] = []
    private(set) var pauses: [ClosedRange<Double>] = []
    private(set) var distance = 0.0
    private(set) var pausedAt: Double?
    private(set) var finishedAt: Double?
    /// Time of the latest event.
    private(set) var latest = 0.0

    // Position
    private var stretch = 0
    private var stretchStart = 0.0
    private var stretchIsEmpty = true
    private var lastFix: LocationFix?
    private var waiting: LocationFix?
    private var anchorAccuracy = 0.0
    private var jumps = 0

    // Climbing
    private var barometerClimb = ClimbCounter(threshold: 2)
    private var gpsClimb = ClimbCounter(threshold: 6)
    private var barometer: Double?
    private var barometerRun = 0
    private(set) var usesBarometer = false
    private var recentGPSAltitudes: [Double] = []
    private var usesGPSAltitude = false

    // Cadence
    private var cadence: (t: Double, spm: Double)?
    private var steps = StepTotal()
    private var lapSteps = StepTotal()

    // Heart rate
    private var heartRate: (t: Double, bpm: Int)?
    /// From when the reading still has to be counted; nil while paused.
    private var uncountedFrom: Double?
    private var beats = BeatTotal()
    private var lapBeats = BeatTotal()

    // Current lap
    private var lapStart = LapStart()

    private struct StepTotal: Sendable {
        var weighted = 0.0
        var seconds = 0.0
        var average: Double? { seconds > 0 ? weighted / seconds : nil }

        mutating func add(_ spm: Double, for duration: Double) {
            weighted += spm * duration
            seconds += duration
        }
    }

    private struct BeatTotal: Sendable {
        var weighted = 0.0
        var seconds = 0.0
        var highest = 0

        mutating func add(_ bpm: Int, for duration: Double) {
            weighted += Double(bpm) * duration
            seconds += duration
            highest = max(highest, bpm)
        }

        /// Nil when a sensor was on for too little of it, so a strap that
        /// connects near the end doesn't speak for the whole run.
        func result(moving: Double) -> (average: Int, highest: Int)? {
            guard seconds > 0, seconds >= moving * Limits.heartRateCoverage else { return nil }
            return (Int((weighted / seconds).rounded()), highest)
        }
    }

    private struct LapStart: Sendable {
        var t = 0.0
        var moving = 0.0
        var distance = 0.0
        var gain = 0.0
        var loss = 0.0
    }

    init(lapLength: Double) {
        self.lapLength = lapLength
    }

    init(lapLength: Double, events: [RunEvent]) {
        self.init(lapLength: lapLength)
        events.forEach { apply($0) }
    }

    // MARK: - Events

    mutating func apply(_ event: RunEvent) {
        guard finishedAt == nil else { return }

        switch event {
        case .fix(let fix):
            add(fix)
        case .altitude(_, let relative):
            barometer = relative
            guard pausedAt == nil else { break }
            usesBarometer = true
            barometerClimb.add(relative)
        case .cadence(let t, let spm):
            if let spm, spm > 0, spm <= 300 { cadence = (t, spm) } else { cadence = nil }
        case .heartRate(let t, let bpm):
            countBeats(until: t)
            heartRate = (t, bpm)
            uncountedFrom = pausedAt == nil ? t : nil
        case .tick:
            break
        case .pause(let t):
            pause(at: t)
        case .resume(let t, let sensorsRestarted):
            resume(at: t, sensorsRestarted: sensorsRestarted)
        case .finish(let t):
            finish(at: max(t, latest))
        }
        latest = max(latest, event.t)
    }

    /// An automatic pause is noticed a few seconds after the stop, so `t` can be
    /// earlier than other events. It is never earlier than the last point.
    private mutating func pause(at t: Double) {
        guard pausedAt == nil else { return }
        settle()
        countBeats(until: t)
        uncountedFrom = nil
        pausedAt = max(t, stretchStart, points.last?.t ?? 0)
        cadence = nil
    }

    private mutating func resume(at t: Double, sensorsRestarted: Bool) {
        guard let start = pausedAt else { return }
        pausedAt = nil
        if t > start { pauses.append(start...t) }
        startStretch(at: max(t, start))
        barometerClimb.startAgain()
        gpsClimb.startAgain()
        recentGPSAltitudes = []
        if sensorsRestarted {
            barometer = nil
            barometerRun += 1
        }
    }

    private mutating func finish(at t: Double) {
        settle()
        countBeats(until: t)
        uncountedFrom = nil
        // A run finished from a pause ended when the pause began.
        let end = pausedAt ?? t
        pausedAt = nil
        closeLastLap(at: end)
        finishedAt = end
    }

    // MARK: - Position

    private mutating func add(_ fix: LocationFix) {
        guard pausedAt == nil,
              fix.accuracy >= 0, fix.accuracy <= Limits.accuracy,
              fix.t >= stretchStart, fix.t > (lastFix?.t ?? -1) else { return }

        guard !stretchIsEmpty, let last = points.last else {
            accept(fix, step: 0)
            return
        }

        let step = Self.metres(from: last, to: fix)

        // The first fix of a stretch can be rough. Until the run has moved, a
        // much better one replaces it.
        if last.distance == distanceAtStretchStart, points.count == firstPointOfStretch + 1,
           anchorAccuracy > 15, fix.accuracy < anchorAccuracy * 0.6 {
            points.removeLast()
            accept(fix, step: 0)
            return
        }

        if step > Limits.topSpeed * max(fix.t - last.t, 1) {
            jumps += 1
            if jumps >= Limits.jumps {
                startStretch(at: fix.t)
                accept(fix, step: 0)
            }
            return
        }

        jumps = 0
        lastFix = fix
        addGPSAltitude(fix)

        let isStill = fix.speed >= 0 && fix.speed < Limits.stillSpeed
        if isStill {
            waiting = nil
        } else if step >= Self.shortestStep(fix.accuracy) {
            accept(fix, step: step)
        } else {
            waiting = fix
        }
    }

    /// Metres to move before a fix counts. Uncertain fixes wander, and adding up
    /// the wandering makes a run read long.
    static func shortestStep(_ accuracy: Double) -> Double {
        min(max(accuracy * 0.5, 3), 10)
    }

    private mutating func accept(_ fix: LocationFix, step: Double) {
        let from = stretchIsEmpty ? nil : points.last
        if from == nil {
            stretchIsEmpty = false
            firstPointOfStretch = points.count
            distanceAtStretchStart = distance
            addGPSAltitude(fix)
        }
        lastFix = fix
        waiting = nil
        jumps = 0
        anchorAccuracy = fix.accuracy

        let spm = cadence(at: fix.t)
        if let from, let spm {
            steps.add(spm, for: fix.t - from.t)
            lapSteps.add(spm, for: fix.t - from.t)
        }

        let before = distance
        distance += step
        while let from, step > 0, distance >= lapStart.distance + lapLength {
            let end = lapStart.distance + lapLength
            let share = (end - before) / step
            closeLap(at: from.t + (fix.t - from.t) * share, distance: end)
        }

        points.append(TrackPoint(
            t: fix.t,
            latitude: fix.latitude,
            longitude: fix.longitude,
            distance: distance,
            cadence: spm,
            heartRate: heartRate(at: fix.t),
            gpsAltitude: fix.altitudeAccuracy > 0 ? fix.altitude : nil,
            barometer: barometer,
            barometerRun: barometerRun,
            stretch: stretch
        ))
    }

    private var firstPointOfStretch = 0
    private var distanceAtStretchStart = 0.0

    /// Counts the last few metres that were too short to count on their own.
    private mutating func settle() {
        guard let fix = waiting, let last = points.last, !stretchIsEmpty else { return }
        accept(fix, step: Self.metres(from: last, to: fix))
    }

    private mutating func startStretch(at t: Double) {
        stretch += 1
        stretchStart = t
        stretchIsEmpty = true
        waiting = nil
        jumps = 0
    }

    // MARK: - Altitude

    /// GPS altitude is rough, so it is averaged over the last few fixes.
    private mutating func addGPSAltitude(_ fix: LocationFix) {
        guard fix.altitudeAccuracy > 0, fix.altitudeAccuracy <= 15 else { return }
        recentGPSAltitudes.append(fix.altitude)
        if recentGPSAltitudes.count > 10 { recentGPSAltitudes.removeFirst() }
        guard recentGPSAltitudes.count >= 5 else { return }
        usesGPSAltitude = true
        gpsClimb.add(recentGPSAltitudes.reduce(0, +) / Double(recentGPSAltitudes.count))
    }

    var gain: Double? {
        usesBarometer ? barometerClimb.gain : usesGPSAltitude ? gpsClimb.gain : nil
    }

    var loss: Double? {
        usesBarometer ? barometerClimb.loss : usesGPSAltitude ? gpsClimb.loss : nil
    }

    // MARK: - Laps

    private mutating func closeLap(at t: Double, distance end: Double) {
        let moving = movingTime(at: t)
        countBeats(until: t)
        let heart = lapBeats.result(moving: moving - lapStart.moving)
        laps.append(RunLap(
            distance: end - lapStart.distance,
            elapsed: t - lapStart.t,
            moving: moving - lapStart.moving,
            gain: gain.map { max($0 - lapStart.gain, 0) },
            loss: loss.map { max($0 - lapStart.loss, 0) },
            cadence: lapSteps.average,
            averageHeartRate: heart?.average,
            maxHeartRate: heart?.highest
        ))
        lapStart = LapStart(t: t, moving: moving, distance: end, gain: gain ?? 0, loss: loss ?? 0)
        lapSteps = StepTotal()
        lapBeats = BeatTotal()
    }

    private mutating func closeLastLap(at end: Double) {
        let rest = distance - lapStart.distance
        if rest < Limits.shortLap, var last = laps.last {
            last.distance += rest
            last.elapsed += end - lapStart.t
            last.moving += movingTime(at: end) - lapStart.moving
            laps[laps.count - 1] = last
        } else if rest > 0 {
            closeLap(at: end, distance: distance)
        }
    }

    // MARK: - Metrics

    /// Seconds with the timer running, up to `t`.
    func movingTime(at t: Double) -> Double {
        let end = min(t, finishedAt ?? pausedAt ?? t)
        let paused = pauses.reduce(0) { total, pause in
            total + max(0, min(pause.upperBound, end) - min(pause.lowerBound, end))
        }
        return max(0, end - paused)
    }

    func metrics(at now: Double) -> RunMetrics {
        let t = finishedAt ?? max(now, latest)
        var metrics = RunMetrics()
        metrics.elapsed = finishedAt ?? t
        metrics.moving = movingTime(at: t)
        metrics.pausedFor = pausedAt.map { t - $0 }
        metrics.distance = distance
        // From the whole seconds the athlete sees, which are also the ones uploaded.
        metrics.averagePace = distance >= Limits.paceDistance ? metrics.moving.rounded(.down) / (distance / 1000) : nil
        metrics.currentPace = pace(at: t, over: Limits.paceWindow, atLeast: Limits.shortestPaceWindow)
        let lapDistance = distance - lapStart.distance
        metrics.lapPace = finishedAt == nil && lapDistance >= Limits.lapPaceDistance
            ? (metrics.moving - lapStart.moving) / (lapDistance / 1000) : nil
        metrics.lastLapPace = laps.last?.pace
        metrics.gain = gain
        metrics.loss = loss
        metrics.cadence = pausedAt == nil && finishedAt == nil ? cadence(at: t) : nil
        metrics.averageCadence = steps.average
        metrics.heartRate = finishedAt == nil ? heartRate(at: t) : nil
        let heart = beats.result(moving: metrics.moving)
        metrics.averageHeartRate = heart?.average
        metrics.maxHeartRate = heart?.highest
        return metrics
    }

    /// Average pace of the last `window` seconds, or nil with less than `shortest`
    /// of them. A pause starts it again.
    func pace(at t: Double, over window: Double, atLeast shortest: Double) -> Double? {
        guard pausedAt == nil, finishedAt == nil, let lastFix, !stretchIsEmpty, let last = points.last,
              t - lastFix.t <= Limits.fixAge else { return nil }

        var first = last
        for point in points.reversed() {
            guard point.stretch == last.stretch else { break }
            first = point
            if point.t <= lastFix.t - window { break }
        }
        let seconds = lastFix.t - first.t
        guard seconds >= shortest else { return nil }
        let speed = (last.distance - first.distance) / seconds
        return speed >= 0.5 ? 1000 / speed : nil
    }

    private func cadence(at t: Double) -> Double? {
        guard let cadence, t - cadence.t <= Limits.cadenceAge else { return nil }
        return cadence.spm
    }

    // MARK: - Heart rate

    /// Counts the last reading for the time it held.
    private mutating func countBeats(until t: Double) {
        guard let heartRate, let from = uncountedFrom else { return }
        let end = min(t, heartRate.t + Limits.heartRateAge)
        guard end > from else { return }
        beats.add(heartRate.bpm, for: end - from)
        lapBeats.add(heartRate.bpm, for: end - from)
        uncountedFrom = end
    }

    private func heartRate(at t: Double) -> Int? {
        guard let heartRate, t - heartRate.t <= Limits.heartRateAge else { return nil }
        return heartRate.bpm
    }

    // MARK: - Altitude profile

    /// Height above sea level at each point: the barometer's shape, moved to the
    /// height GPS reports on average. Without a barometer, GPS alone.
    func altitudes() -> [Double?] {
        var offsets: [Int: (sum: Double, count: Double)] = [:]
        for point in points {
            guard let gps = point.gpsAltitude, let barometer = point.barometer else { continue }
            let total = offsets[point.barometerRun] ?? (0, 0)
            offsets[point.barometerRun] = (total.sum + gps - barometer, total.count + 1)
        }
        return points.map { point in
            if let barometer = point.barometer, let offset = offsets[point.barometerRun] {
                return barometer + offset.sum / offset.count
            }
            return usesBarometer ? nil : point.gpsAltitude
        }
    }

    // MARK: - Geometry

    private static func metres(from point: TrackPoint, to fix: LocationFix) -> Double {
        metres(point.latitude, point.longitude, fix.latitude, fix.longitude)
    }

    static func metres(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Double {
        let radius = 6_371_008.8
        let toRadians = Double.pi / 180
        let dLat = (lat2 - lat1) * toRadians
        let dLng = (lng2 - lng1) * toRadians
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * toRadians) * cos(lat2 * toRadians) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * radius * asin(min(1, a.squareRoot()))
    }
}

// MARK: - Progress

/// How a run stands against its target.
nonisolated struct RunProgress: Equatable, Sendable {
    let target: RunGoal
    /// Metres or seconds left; negative once the target is passed.
    let remaining: Double
    /// Seconds to reach a distance target, or metres by the end of a time
    /// target, at the average pace so far.
    let estimatedFinish: Double?

    var isReached: Bool { remaining <= 0 }
    /// 0 to 1.
    var fraction: Double { min(max(1 - remaining / target.value, 0), 1) }

    init(target: RunGoal, metrics: RunMetrics) {
        self.target = target
        switch target.kind {
        case .distance:
            remaining = target.value - metrics.distance
            estimatedFinish = metrics.averagePace.map { $0 * target.value / 1000 }
        case .time:
            remaining = target.value - metrics.moving
            estimatedFinish = metrics.averagePace.flatMap { $0 > 0 ? target.value / $0 * 1000 : nil }
        }
    }
}

nonisolated enum Calories {
    /// About one kilocalorie per kilogram per kilometre.
    static func estimate(distance: Double, weightKg: Double) -> Int {
        Int((weightKg * distance / 1000).rounded())
    }
}
