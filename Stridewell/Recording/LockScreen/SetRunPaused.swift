//
//  SetRunPaused.swift
//  Stridewell
//
//  The pause and resume button on the lock screen. iOS runs it inside the app.
//

import AppIntents

/// Names the state it wants, so pressing Pause twice leaves the run paused.
struct SetRunPaused: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or Resume Run"
    static let isDiscoverable = false

    /// Set by the app at launch; nil in the extension. Returns once the lock
    /// screen has the change.
    static var action: ((Bool) async -> Void)?

    @Parameter(title: "Paused") var isPaused: Bool

    init() {}

    init(isPaused: Bool) {
        self.isPaused = isPaused
    }

    func perform() async throws -> some IntentResult {
        await Self.action?(isPaused)
        return .result()
    }
}
