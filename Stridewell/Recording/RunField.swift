//
//  RunField.swift
//  Stridewell
//
//  The numbers an athlete can put on their own page.
//

import Foundation

nonisolated enum RunField: String, CaseIterable, Identifiable, Sendable {
    case pace, averagePace, lapPace, lastLapPace
    case distance, time, remaining, estimatedFinish
    case heartRate, cadence, climbed, descended, calories
    case timeOfDay

    var id: String { rawValue }

    /// Left to right, then top to bottom.
    static let places = 4
}
