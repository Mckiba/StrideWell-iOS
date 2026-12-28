//
//  RecordedRunModels.swift
//  Stridewell
//
//  POST /runs: saving a run recorded in the app.
//

import Foundation

nonisolated struct RecordedRunRequest: Codable, Equatable, Sendable {

    struct WorkoutLink: Codable, Equatable, Sendable {
        let plan_date: String
    }

    struct Lap: Codable, Equatable, Sendable {
        let distance_m: Double
        let elapsed_time_s: Int
        let moving_time_s: Int
        let elevation_gain_m: Double?
        let avg_cadence_spm: Int?
        var avg_hr_bpm: Int? = nil
        var max_hr_bpm: Int? = nil
    }

    /// One value per point in every array.
    struct Track: Codable, Equatable, Sendable {
        let t: [Double]
        let lat: [Double]
        let lng: [Double]
        let dist: [Double]
        let alt: [Double?]?
        let cadence: [Double?]?
        /// What measured `alt`: "barometer" or "gps".
        var alt_source: String? = nil
        /// Beats per minute.
        var hr: [Int?]? = nil
    }

    let id: String
    let started_at: String
    let timezone: String
    let sport_type: String
    let distance_m: Double
    let elapsed_time_s: Int
    let moving_time_s: Int
    let elevation_gain_m: Double?
    let elevation_loss_m: Double?
    let avg_cadence_spm: Int?
    /// Missing when a sensor covered less than half of the run.
    var avg_hr_bpm: Int? = nil
    var max_hr_bpm: Int? = nil
    let calories_kcal: Int?
    let workout: WorkoutLink?
    let goal: RunGoal?
    let laps: [Lap]
    let pauses: [[Double]]
    let track: Track
    /// Missing when the athlete did not ask for it.
    var upload_to_strava: Bool? = nil
}

struct RecordedRunResponse: Codable {
    let run: Run
    /// The plan day of the run's date, which another run may have completed.
    let plan_day: PlanDay?

    /// False on a rest day, which a run is linked to without completing anything.
    var completedWorkout: Bool {
        guard run.plan_day_date != nil, let plan_day, plan_day.workout.type != .rest else { return false }
        return plan_day.status == .completed || plan_day.status == .modified
    }
}

// MARK: - From a recording

nonisolated extension RecordedRunRequest {

    /// The backend takes no more points than this.
    static let maxPoints = 100_000
    static let maxPauses = 5_000

    init(session: RunSession, tracker: RunTracker, weightKg: Double?, uploadsToStrava: Bool = false) {
        let metrics = tracker.metrics(at: tracker.finishedAt ?? tracker.latest)
        let altitudes = tracker.altitudes()
        let kept = Self.kept(count: tracker.points.count, limit: Self.maxPoints)
        let points = kept.map { tracker.points[$0] }
        let hasAltitude = altitudes.contains { $0 != nil }
        let hasCadence = points.contains { $0.cadence != nil }

        id = session.id.uuidString.lowercased()
        started_at = session.startedAt.formatted(.iso8601)
        timezone = session.timezone
        sport_type = session.sport.rawValue
        distance_m = Self.round(metrics.distance, 1)
        elapsed_time_s = Int(metrics.elapsed)
        moving_time_s = Int(metrics.moving)
        elevation_gain_m = metrics.gain.map { Self.round($0, 1) }
        elevation_loss_m = metrics.loss.map { Self.round($0, 1) }
        avg_cadence_spm = metrics.averageCadence.map { Int($0.rounded()) }
        avg_hr_bpm = metrics.averageHeartRate
        max_hr_bpm = metrics.maxHeartRate
        calories_kcal = weightKg.map { Calories.estimate(distance: metrics.distance, weightKg: $0) }
        workout = session.workout.map { WorkoutLink(plan_date: $0.planDate) }
        goal = session.workout == nil ? session.goal : nil
        laps = tracker.laps.map { lap in
            Lap(
                distance_m: Self.round(lap.distance, 1),
                elapsed_time_s: Int(lap.elapsed.rounded()),
                moving_time_s: Int(lap.moving.rounded()),
                elevation_gain_m: lap.gain.map { Self.round($0, 1) },
                avg_cadence_spm: lap.cadence.map { Int($0.rounded()) },
                avg_hr_bpm: lap.averageHeartRate,
                max_hr_bpm: lap.maxHeartRate
            )
        }
        pauses = tracker.pauses.prefix(Self.maxPauses).map {
            [Self.round($0.lowerBound, 1), Self.round($0.upperBound, 1)]
        }
        track = Track(
            t: points.map { Self.round($0.t, 1) },
            lat: points.map { Self.round($0.latitude, 6) },
            lng: points.map { Self.round($0.longitude, 6) },
            dist: points.map { Self.round($0.distance, 1) },
            alt: hasAltitude ? kept.map { index in altitudes[index].map { Self.round($0, 1) } } : nil,
            cadence: hasCadence ? points.map { $0.cadence.map { $0.rounded() } } : nil,
            alt_source: hasAltitude ? (tracker.usesBarometer ? "barometer" : "gps") : nil,
            hr: points.contains { $0.heartRate != nil } ? points.map(\.heartRate) : nil
        )
        upload_to_strava = uploadsToStrava ? true : nil
    }

    /// Evenly spaced indexes, always with the first and the last.
    static func kept(count: Int, limit: Int) -> [Int] {
        guard count > limit, limit > 1 else { return Array(0..<count) }
        return (0..<limit).map { $0 * (count - 1) / (limit - 1) }
    }

    private static func round(_ value: Double, _ places: Int) -> Double {
        let scale = pow(10, Double(places))
        return (value * scale).rounded() / scale
    }
}
