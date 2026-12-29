//
//  RunWeightSheet.swift
//  Stridewell
//
//  Asks for body weight, which calorie estimates need.
//

import SwiftUI

struct RunWeightSheet: View {
    let unit: UnitSystem
    /// Nil on a device without Apple Health.
    let readHealth: (() async -> Double?)?
    let onSave: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var isReading = false
    @State private var foundNothing = false
    @FocusState private var isFocused: Bool

    init(weightKg: Double?, unit: UnitSystem, readHealth: (() async -> Double?)? = nil,
         onSave: @escaping (Double) -> Void) {
        self.unit = unit
        self.readHealth = readHealth
        self.onSave = onSave
        _text = State(initialValue: weightKg.map { Self.shown($0, unit) } ?? "")
    }

    private static func shown(_ kg: Double, _ unit: UnitSystem) -> String {
        String(format: "%.0f", unit == .metric ? kg : kg / FormatUtils.kgPerPound)
    }

    /// Nil while the number can't be a body weight.
    private var weightKg: Double? {
        guard let number = Double(text.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let kg = unit == .metric ? number : number * FormatUtils.kgPerPound
        return (25...300).contains(kg) ? kg : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Your weight")
                    .font(.sofiaSans(size: 26, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: {
                    Text("Cancel")
                        .font(.sofiaSans(size: 17, weight: .semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("0", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($isFocused)
                    .font(.sofiaSans(size: 60, weight: .bold))
                    .multilineTextAlignment(.trailing)
                    .fixedSize()
                    .accessibilityLabel("Weight in \(unit == .metric ? "kilograms" : "pounds")")
                Text(unit == .metric ? "kg" : "lb")
                    .font(.sofiaSans(size: 24, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            if let readHealth { healthButton(readHealth) }
            Text(foundNothing
                 ? "Apple Health gave no weight. Type it in, or check there that Stridewell may read it."
                 : "Used to estimate calories. Your weight stays on this phone.")
                .font(.sofiaSans(size: 16))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: "Save", isEnabled: weightKg != nil, size: .large) {
                guard let weightKg else { return }
                onSave(weightKg)
                dismiss()
            }
        }
        .padding(24)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(readHealth == nil ? 320 : 390)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(.systemBackground))
        .onAppear { isFocused = true }
    }

    private func healthButton(_ read: @escaping () async -> Double?) -> some View {
        Button {
            isReading = true
            Task {
                let kg = await read()
                if let kg { text = Self.shown(kg, unit) }
                foundNothing = kg == nil
                isReading = false
            }
        } label: {
            Text("Use weight from Apple Health")
                .font(.sofiaSans(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .disabled(isReading)
    }
}

#Preview("Empty") { RunWeightSheet(weightKg: nil, unit: .imperial) { _ in } }
#Preview("Filled in") { RunWeightSheet(weightKg: 70, unit: .metric) { _ in }.preferredColorScheme(.dark) }
#Preview("Apple Health") { RunWeightSheet(weightKg: nil, unit: .imperial, readHealth: { 70 }) { _ in } }
