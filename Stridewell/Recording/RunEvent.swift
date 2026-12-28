//
//  RunEvent.swift
//  Stridewell
//
//  Everything that can happen during a recording, in order. The recorder feeds
//  events to a RunTracker and appends each one to a file; replaying the file
//  rebuilds the run. Times are seconds since the start.
//

import Foundation

nonisolated struct LocationFix: Equatable, Sendable {
    var t: Double
    var latitude: Double
    var longitude: Double
    /// Metres; negative when the position is invalid.
    var accuracy: Double
    var altitude: Double
    /// Metres; negative when the altitude is invalid.
    var altitudeAccuracy: Double
    /// Metres per second; negative when unknown.
    var speed: Double
}

nonisolated enum RunEvent: Equatable, Sendable {
    case fix(LocationFix)
    /// Barometer reading, relative to where the sensor was switched on.
    case altitude(t: Double, relative: Double)
    /// Steps per minute counting both feet; nil when not stepping.
    case cadence(t: Double, spm: Double?)
    /// Beats per minute from the athlete's sensor.
    case heartRate(t: Double, bpm: Int)
    /// Proof of life, so a run with no GPS still knows how long it lasted.
    case tick(t: Double)
    case pause(t: Double)
    /// `sensorsRestarted` is true after the app was closed: the barometer
    /// counts from zero again.
    case resume(t: Double, sensorsRestarted: Bool)
    case finish(t: Double)

    var t: Double {
        switch self {
        case .fix(let fix):          return fix.t
        case .altitude(let t, _):    return t
        case .cadence(let t, _):     return t
        case .heartRate(let t, _):   return t
        case .tick(let t):           return t
        case .pause(let t):          return t
        case .resume(let t, _):      return t
        case .finish(let t):         return t
        }
    }
}

// MARK: - File format

/// One event per line: a letter, then its numbers, separated by commas.
nonisolated extension RunEvent {

    var line: String {
        switch self {
        case .fix(let f):
            return ["f", Self.text(f.t), Self.text(f.latitude, 6), Self.text(f.longitude, 6),
                    Self.text(f.accuracy), Self.text(f.altitude), Self.text(f.altitudeAccuracy),
                    Self.text(f.speed)].joined(separator: ",")
        case .altitude(let t, let relative):
            return "a,\(Self.text(t)),\(Self.text(relative))"
        case .cadence(let t, let spm):
            return "c,\(Self.text(t)),\(spm.map { Self.text($0) } ?? "")"
        case .heartRate(let t, let bpm):
            return "h,\(Self.text(t)),\(bpm)"
        case .tick(let t):
            return "t,\(Self.text(t))"
        case .pause(let t):
            return "p,\(Self.text(t))"
        case .resume(let t, let restarted):
            return "r,\(Self.text(t)),\(restarted ? 1 : 0)"
        case .finish(let t):
            return "e,\(Self.text(t))"
        }
    }

    /// Nil for a line that was cut short when the app was killed.
    init?(line: Substring) {
        let parts = line.split(separator: ",", omittingEmptySubsequences: false)
        guard let kind = parts.first else { return nil }
        let numbers = parts.dropFirst().map { Double($0) }
        guard let first = numbers.first, let t = first, t.isFinite else { return nil }

        switch kind {
        case "f":
            let values = numbers.compactMap { $0 }
            guard values.count == 7 else { return nil }
            self = .fix(LocationFix(t: t, latitude: values[1], longitude: values[2], accuracy: values[3],
                                    altitude: values[4], altitudeAccuracy: values[5], speed: values[6]))
        case "a":
            guard numbers.count == 2, let relative = numbers[1] else { return nil }
            self = .altitude(t: t, relative: relative)
        case "c":
            guard numbers.count == 2 else { return nil }
            self = .cadence(t: t, spm: numbers[1])
        case "h":
            guard numbers.count == 2, let bpm = numbers[1].flatMap({ Int(exactly: $0) }) else { return nil }
            self = .heartRate(t: t, bpm: bpm)
        case "t": self = .tick(t: t)
        case "p": self = .pause(t: t)
        case "r":
            guard numbers.count == 2, let restarted = numbers[1] else { return nil }
            self = .resume(t: t, sensorsRestarted: restarted == 1)
        case "e": self = .finish(t: t)
        default: return nil
        }
    }

    private static func text(_ value: Double, _ places: Int = 2) -> String {
        String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
