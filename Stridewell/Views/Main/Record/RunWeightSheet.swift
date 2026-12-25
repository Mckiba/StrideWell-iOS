//
//  RunWeightSheet.swift
//  Stridewell
//
//  Asks for body weight, which calorie estimates need.
//

import SwiftUI

struct RunWeightSheet: View {
    let unit: UnitSystem
    let onSave: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(weightKg: Double?, unit: UnitSystem, onSave: @escaping (Double) -> Void) {
        self.unit = unit
        self.onSave = onSave
        let shown = weightKg.map { unit == .metric ? $0 : $0 / FormatUtils.kgPerPound }
        _text = State(initialValue: shown.map { String(format: "%.0f", $0) } ?? "")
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
            Text("Used to estimate calories. Your weight stays on this phone.")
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
        .presentationDetents([.height(320)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(.systemBackground))
        .onAppear { isFocused = true }
    }
}

#Preview("Empty") { RunWeightSheet(weightKg: nil, unit: .imperial) { _ in } }
#Preview("Filled in") { RunWeightSheet(weightKg: 70, unit: .metric) { _ in }.preferredColorScheme(.dark) }
