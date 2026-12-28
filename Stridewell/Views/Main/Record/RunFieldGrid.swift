//
//  RunFieldGrid.swift
//  Stridewell
//
//  The athlete's own page: four numbers divided by a cross. The editor fills
//  the same four places before a run.
//

import SwiftUI

struct RunFieldGrid<Cell: View>: View {
    @ViewBuilder let cell: (Int) -> Cell

    var body: some View {
        VStack(spacing: 0) {
            row(0, 1)
            line.frame(height: 1)
            row(2, 3)
        }
    }

    private func row(_ left: Int, _ right: Int) -> some View {
        HStack(spacing: 0) {
            cell(left).frame(maxWidth: .infinity, maxHeight: .infinity)
            line.frame(width: 1)
            cell(right).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var line: some View { RecordColor.handle.accessibilityHidden(true) }
}

/// One of the four numbers during a run.
struct RunFieldCell: View {
    let stat: RunStat

    var body: some View {
        VStack(spacing: 4) {
            RunStatValue(stat: stat, size: 50, unitSize: 20)
            Text(stat.label)
                .font(.sofiaSans(size: 20, weight: .semibold))
        }
        .foregroundStyle(RecordColor.text)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Editor

struct RunPageEditor: View {

    let settings: RecordSettings
    let format: RunFormat
    /// Calories need a weight, which is set in Settings.
    let showsCalories: Bool
    var showsHeartRate = false

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your page")
                .font(.sofiaSans(size: 26, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text("Pick up to four numbers to see together while you run.")
                .font(.sofiaSans(size: 17))
                .foregroundStyle(RecordColor.label)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .padding(.bottom, 20)
            RunFieldGrid { place($0) }
            Button("Done") { dismiss() }
                .buttonStyle(RecordPillStyle())
                .padding(.top, 24)
        }
        .foregroundStyle(RecordColor.text)
        .padding(EdgeInsets(top: 28, leading: 24, bottom: 8, trailing: 24))
        .background(RecordColor.background)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func place(_ index: Int) -> some View {
        let field = settings.fields[index]
        return Menu {
            Picker("Number", selection: Binding(get: { field }, set: { settings.setField($0, at: index) })) {
                ForEach(choices) { Text(format.name($0)).tag(RunField?.some($0)) }
            }
            if field != nil {
                Button("Remove", systemImage: "trash", role: .destructive) { settings.setField(nil, at: index) }
            }
        } label: {
            Group {
                if let field {
                    Text(format.name(field))
                        .font(.sofiaSans(size: 24, weight: .bold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 34, weight: .light))
                }
            }
            .foregroundStyle(RecordColor.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel(field.map { "\(format.name($0)), change" } ?? "Add a number")
    }

    private var choices: [RunField] {
        RunField.allCases.filter { field in
            switch field {
            case .calories:  return showsCalories
            case .heartRate: return showsHeartRate
            default:         return true
            }
        }
    }
}

// MARK: - Previews

#if DEBUG
private func previewSettings(_ fields: [RunField?]) -> RecordSettings {
    let settings = RecordSettings(defaults: UserDefaults(suiteName: "preview")!)
    fields.enumerated().forEach { settings.setField($1, at: $0) }
    return settings
}

#Preview("Empty") {
    RunPageEditor(settings: previewSettings([nil, nil, nil, nil]), format: RunFormat(unit: .imperial), showsCalories: true)
}
#Preview("Filled in") {
    RunPageEditor(settings: previewSettings([.lapPace, .averagePace, .cadence, nil]), format: RunFormat(unit: .imperial),
                  showsCalories: false)
        .preferredColorScheme(.dark)
}
#Preview("During a run") {
    RunFieldGrid { place in
        let field: RunField = [.lapPace, .averagePace, .cadence, .estimatedFinish][place]
        RunFieldCell(stat: RunFormat(unit: .imperial).stat(field, .sample, nil, weightKg: nil))
    }
    .background(RecordColor.background)
}
#endif
