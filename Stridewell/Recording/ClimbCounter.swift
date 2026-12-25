//
//  ClimbCounter.swift
//  Stridewell
//
//  Adds up climbing and descending from altitude readings. A change of
//  direction only counts once it is bigger than `threshold`, so sensor noise on
//  a flat road stays at zero.
//

import Foundation

nonisolated struct ClimbCounter: Sendable {

    private enum Direction { case unknown, up, down }

    let threshold: Double
    private(set) var gain = 0.0
    private(set) var loss = 0.0

    private var direction = Direction.unknown
    private var low = 0.0
    private var high = 0.0
    private var hasReading = false

    init(threshold: Double) {
        self.threshold = threshold
    }

    mutating func add(_ altitude: Double) {
        guard hasReading else {
            low = altitude
            high = altitude
            hasReading = true
            return
        }

        switch direction {
        case .unknown:
            low = min(low, altitude)
            high = max(high, altitude)
            if altitude - low >= threshold {
                gain += altitude - low
                high = altitude
                direction = .up
            } else if high - altitude >= threshold {
                loss += high - altitude
                low = altitude
                direction = .down
            }
        case .up:
            if altitude > high {
                gain += altitude - high
                high = altitude
            } else if high - altitude >= threshold {
                loss += high - altitude
                low = altitude
                direction = .down
            }
        case .down:
            if altitude < low {
                loss += low - altitude
                low = altitude
            } else if altitude - low >= threshold {
                gain += altitude - low
                high = altitude
                direction = .up
            }
        }
    }

    /// Forgets where the last reading was but keeps the totals, so height
    /// changed during a pause is not counted.
    mutating func startAgain() {
        direction = .unknown
        hasReading = false
    }
}
