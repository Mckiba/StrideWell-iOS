//
//  RunSamples.swift
//  Stridewell
//
//  Made-up runs for previews.
//

#if DEBUG
import CoreLocation
import Foundation

extension RunWorkout {
    static let sample = RunWorkout(
        planDate: "2026-02-23", label: "Easy Run", type: "easy", distance: 9656, duration: nil,
        paceRange: PaceRange(min: 329, max: 348)
    )
}

extension RunMetrics {
    static let sample = RunMetrics(
        moving: 1852, elapsed: 1894, pausedFor: 42, distance: 5504, currentPace: 334, averagePace: 336.5,
        lapPace: 331, lastLapPace: 338,
        gain: 28.7, loss: 21, cadence: 171, averageCadence: 172, heartRate: 148, averageHeartRate: 145, maxHeartRate: 162
    )
}

extension RunSession {
    static let sample = RunSession(
        id: UUID(), userId: "user_1", startedAt: Date(timeIntervalSince1970: 1_771_856_040),
        timezone: "America/New_York", sport: .run, workout: .sample, goal: nil, lapLength: 1609.344
    )
}

extension PlannedRoute {
    /// Nearly six miles around a lake and a park.
    static let sample: PlannedRoute = {
        let line = (0...120).map { step -> CLLocationCoordinate2D in
            let angle = Double(step) / 120 * 2 * .pi
            let radius = 0.0128 * (1 + 0.16 * sin(2 * angle) + 0.08 * cos(5 * angle))
            return CLLocationCoordinate2D(latitude: 47.672 + radius * cos(angle), longitude: -122.342 + radius * 1.3 * sin(angle))
        }
        let elevation = (0...96).map { step -> Double in
            let mile = Double(step)
            return 58 + 9 * sin(mile / 9) * exp(-mile / 60) + 3 * cos(mile / 5)
        }
        return PlannedRoute(
            id: "sample", name: "Woodland Park Loop", description: "Flat, quiet streets and park paths",
            place: "Seattle, WA", distance_m: 9511, climb_m: 31.7, duration_s: 3190, polyline: PolylineEncoder.encode(line),
            elevation_m: elevation,
            created_at: "2026-12-21T18:04:00.000Z"
        )
    }()
}

extension RunTracker {
    /// Six miles around a loop at an easy pace, with a hill.
    static let sample: RunTracker = {
        var events: [RunEvent] = []
        for second in stride(from: 0.0, through: 3265, by: 5) {
            let angle = second / 3265 * 2 * .pi
            let radius = 0.0137 * (1 + 0.12 * sin(3 * angle))
            events.append(.altitude(t: second, relative: 25 * sin(2 * angle)))
            events.append(.cadence(t: second, spm: 172))
            events.append(.heartRate(t: second, bpm: 145 + Int(8 * sin(2 * angle))))
            events.append(.fix(LocationFix(
                t: second, latitude: 40.785 + radius * cos(angle), longitude: -73.963 + radius * 1.35 * sin(angle),
                accuracy: 5, altitude: 60 + 25 * sin(2 * angle), altitudeAccuracy: 3, speed: 3
            )))
        }
        return RunTracker(lapLength: 1609.344, events: events + [.finish(t: 3265)])
    }()
}
#endif
