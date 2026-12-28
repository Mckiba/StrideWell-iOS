//
//  RunSettingsSheet.swift
//  Stridewell
//
//  Opened from the start screen: what the app does during a run.
//

import SwiftUI

struct RunSettingsSheet: View {

    let settings: RecordSettings
    let format: RunFormat
    let showsCalories: Bool
    let onSetCues: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editsPage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("Run settings")
                    .font(.sofiaSans(size: 26, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(RecordTextButtonStyle())
            }
            row("Spoken cues", "Hear each \(format.distanceWord), halfway, your goal, and when your pace is off plan. Music gets quieter while it speaks.",
                isOn: Binding(get: { settings.speaksCues }, set: onSetCues))
            separator
            row("Auto-pause", "Stops the timer when you stand still and starts it again when you move.",
                isOn: Binding(get: { settings.autoPauses }, set: { settings.autoPauses = $0 }))
            separator
            Button { editsPage = true } label: {
                HStack(spacing: 12) {
                    text("Your page", pageCaption)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(RecordColor.label)
                }
                .contentShape(Rectangle())
            }
        }
        .foregroundStyle(RecordColor.text)
        .padding(EdgeInsets(top: 28, leading: 24, bottom: 8, trailing: 24))
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(430)])
        .presentationDragIndicator(.visible)
        .presentationBackground(RecordColor.background)
        .presentationCornerRadius(36)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .fullScreenCover(isPresented: $editsPage) {
            RunPageEditor(settings: settings, format: format, showsCalories: showsCalories)
        }
    }

    private var pageCaption: String {
        let names = settings.fields.compactMap { $0 }.map(format.name)
        return names.isEmpty ? "Pick up to four numbers to see together while you run." : names.joined(separator: ", ")
    }

    private var separator: some View {
        Rectangle().fill(RecordColor.separator).frame(height: 1)
    }

    private func row(_ title: String, _ caption: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { text(title, caption) }
            .tint(RecordColor.blue)
    }

    private func text(_ title: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.sofiaSans(size: 18, weight: .semibold))
            Text(caption)
                .font(.sofiaSans(size: 16))
                .foregroundStyle(RecordColor.label)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#if DEBUG
private var sheetPreview: some View {
    Color.gray.sheet(isPresented: .constant(true)) {
        RunSettingsSheet(settings: RecordSettings(defaults: UserDefaults(suiteName: "preview")!),
                         format: RunFormat(unit: .imperial), showsCalories: true, onSetCues: { _ in })
    }
}

#Preview("Light") { sheetPreview }
#Preview("Dark") { sheetPreview.preferredColorScheme(.dark) }
#endif
