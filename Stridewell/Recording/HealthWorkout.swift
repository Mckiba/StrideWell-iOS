//
//  HealthWorkout.swift
//  Stridewell
//
//  A recorded run the way Apple Health stores one: stretches of distance and
//  energy, heart rate readings, pauses and the route.
//

import Foundation

nonisolated struct HealthWorkout: Equatable, Sendable {

    struct Stretch: Equatable, Sendable {
        let start: Date
        let end: Date
        let distance: Double
        /// Kilocalories; nil while the athlete has calories off.
        let energy: Double?
    }

    struct Reading: Equatable, Sendable {
        let time: Date
        let bpm: Int
    }

    struct Place: Equatable, Sendable {
        let time: Date
        let latitude: Double
        let longitude: Double
        let altitude: Double?
    }

    let id: String
    let isWalk: Bool
    let timezone: String
    let start: Date
    let end: Date
    let climbed: Double?
    let pauses: [DateInterval]
    let stretches: [Stretch]
    let heartRate: [Reading]
    let route: [Place]

    /// Seconds a stretch of distance covers, unless a pause ends it.
    private static let stretchLength = 10.0
    /// Seconds until the same heart rate is written down again.
    private static let heartRateGap = 5.0
}

nonisolated extension HealthWorkout {

    /// Nil when the run has no length.
    init?(_ run: RecordedRunRequest) {
        let track = run.track
        guard let start = try? Date(run.started_at, strategy: .iso8601) else { return nil }
        let length = max(Double(run.elapsed_time_s), track.t.last ?? 0)
        guard length > 0 else { return nil }

        id = run.id
        isWalk = run.sport_type == RecordedSport.walk.rawValue
        timezone = run.timezone
        self.start = start
        end = start + length
        climbed = run.elevation_gain_m
        pauses = run.pauses.compactMap { pause in
            guard pause.count == 2, pause[1] > pause[0] else { return nil }
            return DateInterval(start: start + pause[0], end: start + pause[1])
        }
        stretches = Self.stretches(run, from: start)
        route = track.t.indices.map {
            Place(time: start + track.t[$0], latitude: track.lat[$0], longitude: track.lng[$0], altitude: track.alt?[$0])
        }

        var readings: [Reading] = []
        for (t, bpm) in zip(track.t, track.hr ?? []) {
            guard let bpm else { continue }
            let time = start + t
            if let last = readings.last, last.bpm == bpm, time.timeIntervalSince(last.time) < Self.heartRateGap { continue }
            readings.append(Reading(time: time, bpm: bpm))
        }
        heartRate = readings
    }

    /// Together they are exactly as long as the run.
    private static func stretches(_ run: RecordedRunRequest, from start: Date) -> [Stretch] {
        let t = run.track.t, distance = run.track.dist
        guard let total = distance.last, total > 0 else { return [] }

        var stretches: [Stretch] = []
        var pauses = run.pauses[...]
        var first = 0
        var counted = 0.0
        for i in t.indices.dropFirst() {
            while let pause = pauses.first, pause[1] <= t[i - 1] { pauses.removeFirst() }
            // The way from the point before to this one has a pause in it.
            let isAfterPause = pauses.first.map { $0[0] < t[i] && $0[1] > t[i - 1] } ?? false
            if isAfterPause { first = i }
            let isLast = i == t.count - 1
            let endsBeforePause = !isLast && pauses.first.map { $0[0] < t[i + 1] && $0[1] > t[i] } ?? false
            guard isLast || endsBeforePause || t[i] - t[first] >= stretchLength,
                  t[i] > t[first], distance[i] > counted else { continue }
            let metres = distance[i] - counted
            stretches.append(Stretch(
                start: start + t[first], end: start + t[i], distance: metres,
                energy: run.calories_kcal.map { Double($0) * metres / total }
            ))
            counted = distance[i]
            first = i
        }
        return stretches
    }
}
