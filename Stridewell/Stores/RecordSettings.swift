//
//  RecordSettings.swift
//  Stridewell
//
//  How the athlete likes to record, remembered on the phone.
//

import Foundation

@Observable
final class RecordSettings {

    var speaksCues: Bool {
        didSet { defaults.set(speaksCues, forKey: Self.cuesKey) }
    }

    var autoPauses: Bool {
        didSet { defaults.set(autoPauses, forKey: Self.autoPauseKey) }
    }

    /// The athlete's own page: four places, some of them maybe empty.
    private(set) var fields: [RunField?]

    @ObservationIgnored private let defaults: UserDefaults

    private static let cuesKey = "Record.speaksCues"
    private static let autoPauseKey = "Record.autoPauses"
    private static let fieldsKey = "Record.fields"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        speaksCues = defaults.bool(forKey: Self.cuesKey)
        autoPauses = defaults.bool(forKey: Self.autoPauseKey)
        let saved = defaults.stringArray(forKey: Self.fieldsKey) ?? []
        fields = (0..<RunField.places).map { saved.indices.contains($0) ? RunField(rawValue: saved[$0]) : nil }
    }

    /// A number that is already on the page moves to its new place.
    func setField(_ field: RunField?, at place: Int) {
        guard fields.indices.contains(place) else { return }
        if let field, let old = fields.firstIndex(of: field) { fields[old] = fields[place] }
        fields[place] = field
        defaults.set(fields.map { $0?.rawValue ?? "" }, forKey: Self.fieldsKey)
    }
}
