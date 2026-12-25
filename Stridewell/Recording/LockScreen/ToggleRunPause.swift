//
//  ToggleRunPause.swift
//  Stridewell
//
//  The pause and resume button on the lock screen. iOS runs it inside the app.
//

import AppIntents

struct ToggleRunPause: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or Resume Run"
    static let isDiscoverable = false

    /// Set by the app at launch; nil in the extension.
    static var toggle: (() -> Void)?

    func perform() async throws -> some IntentResult {
        Self.toggle?()
        return .result()
    }
}
