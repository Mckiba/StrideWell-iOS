//
//  RunVoice.swift
//  Stridewell
//
//  Speaks during a run, over music that plays more quietly meanwhile.
//

import AVFoundation

protocol RunVoice: AnyObject {
    func say(_ words: String)
    func stop()
}

final class PhoneVoice: NSObject, RunVoice {

    private let synthesizer = AVSpeechSynthesizer()
    /// Audio is switched on and off away from the main thread, one change after
    /// another.
    private var lastChange: Task<Void, Never>?
    /// Remarks asked for and not finished yet.
    private var waiting = 0
    /// Goes up when told to stop, so a remark from before stays unsaid.
    private var round = 0

    /// Tries at taking over the audio, which can fail with the phone locked.
    nonisolated private static let attempts = 3

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func say(_ words: String) {
        waiting += 1
        let round = round
        change { [weak self] in
            // Fails while something else needs the audio, such as a phone call.
            guard await Self.turnOn(), let self, self.round == round else {
                self?.finished()
                return
            }
            speak(words)
        }
    }

    func stop() {
        round += 1
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func speak(_ words: String) {
        let utterance = AVSpeechUtterance(string: words)
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        utterance.voice = AVSpeechSynthesisVoice(language: language.hasPrefix("en") ? language : "en-US")
        synthesizer.speak(utterance)
    }

    private func finished() {
        waiting = max(waiting - 1, 0)
        guard waiting == 0 else { return }
        change { [weak self] in
            // Something new to say keeps the audio on.
            guard self?.waiting == 0 else { return }
            await Self.turnOff()
        }
    }

    private func change(_ change: @escaping () async -> Void) {
        let previous = lastChange
        lastChange = Task {
            await previous?.value
            await change()
        }
    }

    // MARK: - Audio

    @concurrent nonisolated private static func turnOn() async -> Bool {
        let audio = AVAudioSession.sharedInstance()
        for attempt in 1...attempts {
            do {
                try audio.setCategory(.playback, mode: .voicePrompt,
                                      options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
                try audio.setActive(true)
                return true
            } catch {
                if attempt < attempts { try? await Task.sleep(for: .milliseconds(500)) }
            }
        }
        return false
    }

    /// Lets the athlete's music go back to its own volume.
    @concurrent nonisolated private static func turnOff() async {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

// MARK: - AVSpeechSynthesizerDelegate

extension PhoneVoice: AVSpeechSynthesizerDelegate {

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in finished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in finished() }
    }
}
