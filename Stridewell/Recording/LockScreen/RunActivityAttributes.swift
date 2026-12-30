//
//  RunActivityAttributes.swift
//  Stridewell
//
//  What the lock screen shows about a run. Numbers arrive as text, formatted by
//  the app, so the extension needs none of its code.
//

import ActivityKit
import Foundation

nonisolated struct RunActivityAttributes: ActivityAttributes {

    struct ContentState: Codable, Hashable {
        var isPaused: Bool
        /// When the timer would have started if there had been no pauses.
        var timerStart: Date
        /// The timer at this update, for when it isn't running.
        var time: String
        var distance: String
        var pace: String
        /// 0 to 1; nil without a target.
        var progress: Double?
        var remaining: String?
        /// Missing in cards from before routes.
        var isOffRoute: Bool?
    }

    let title: String
    /// "Miles" or "Kilometers".
    let distanceName: String
}
