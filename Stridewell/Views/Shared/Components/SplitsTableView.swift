//
//  SplitsTableView.swift
//  Stridewell
//
//  Splits table used in RunDetailScreen, per mile or per kilometer.
//

import SwiftUI

struct SplitsTableView: View {

    let splits: [RunSplit]
    let unit: UnitSystem

    var body: some View {
        if splits.isEmpty {
            EmptyStateView(
                title: "No splits",
                subtitle: "Splits will appear here once the run has GPS data."
            )
        } else {
            // The largest text sizes can be too wide for a phone.
            ViewThatFits(in: .horizontal) {
                table
                table.dynamicTypeSize(...DynamicTypeSize.accessibility3)
                table.dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
    }

    private var table: some View {
        Grid(horizontalSpacing: Spacing.sm, verticalSpacing: 0) {
            headerRow
            Divider()
            ForEach(splits) { split in
                splitRow(split)
                if split.id != splits.last?.id {
                    Divider().padding(.leading, Spacing.md)
                }
            }
        }
    }

    /// Read from the splits, since they keep the unit the run was recorded in.
    private var isPerKilometer: Bool {
        let longest = splits.map(\.distance_m).max() ?? 0
        return abs(longest - 1_000) < 20 || (unit == .metric && longest < 1_000)
    }

    private var headerRow: some View {
        row(Text(isPerKilometer ? "KM" : "MILE"), Text("PACE"), Text("ELEV"))
            .font(.cardCaption)
            .foregroundStyle(.secondary)
    }

    private func splitRow(_ split: RunSplit) -> some View {
        row(
            Text("\(split.index)"),
            Text(FormatUtils.pace(split.avg_pace_s_per_km, unit: unit)),
            Text(elevationLabel(split.elevation_gain_m)).foregroundStyle(.secondary)
        )
        .font(.activityTimestamp)
    }

    /// Each column is as wide as its longest text, so it grows with the text size.
    private func row(_ split: Text, _ pace: Text, _ elevation: Text) -> some View {
        GridRow {
            split
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, Spacing.md)
            pace
                .frame(minWidth: 80, alignment: .trailing)
                .fixedSize()
                .gridColumnAlignment(.trailing)
            elevation
                .frame(minWidth: 52, alignment: .trailing)
                .fixedSize()
                .gridColumnAlignment(.trailing)
                .padding(.trailing, Spacing.md)
        }
        .padding(.vertical, Spacing.sm)
    }

    private func elevationLabel(_ gain: Double?) -> String {
        guard let gain, gain != 0 else { return "—" }
        return "\(gain > 0 ? "+" : "")\(FormatUtils.elevation(gain, unit: unit))"
    }
}

// MARK: - Previews

private let previewSplits: [RunSplit] = [
    RunSplit(index: 1, distance_m: 1609.344, duration_s: 479, avg_pace_s_per_km: 298, avg_hr_bpm: 162, avg_cadence_spm: 178, elevation_gain_m: 12.0, source: "lap"),
    RunSplit(index: 2, distance_m: 1609.344, duration_s: 461, avg_pace_s_per_km: 286, avg_hr_bpm: 168, avg_cadence_spm: 182, elevation_gain_m: nil, source: "lap"),
    RunSplit(index: 3, distance_m: 1609.344, duration_s: 445, avg_pace_s_per_km: 277, avg_hr_bpm: 174, avg_cadence_spm: 185, elevation_gain_m: -4.0, source: "lap"),
    RunSplit(index: 4, distance_m: 1609.344, duration_s: 431, avg_pace_s_per_km: 268, avg_hr_bpm: 179, avg_cadence_spm: 188, elevation_gain_m: nil, source: "lap"),
]

#Preview("With splits") {
    SplitsTableView(splits: previewSplits, unit: .imperial)
        .padding(.vertical)
}

#Preview("Largest text") {
    SplitsTableView(splits: previewSplits, unit: .imperial)
        .padding(.vertical)
        .dynamicTypeSize(.accessibility5)
}

#Preview("Empty") {
    SplitsTableView(splits: [], unit: .metric)
        .padding()
}
