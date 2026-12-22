//
//  CardStat.swift
//  Stridewell
//
//  Shared stat subviews used by ActivityCard and WorkoutCard.
//

import SwiftUI

struct CardStat: View {
    let label: String
    let value: String
    /// When non-nil, both label and value render in this colour — used by the
    /// Missed plan-day card variant to grey out the whole stat in one go.
    /// Default nil preserves the existing two-tier rendering (secondary
    /// label, primary value).
    var color: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.activityStatLabel)
                .foregroundStyle(color ?? AppColor.textSecondary)
                .lineLimit(1)
            Text(value)
                .font(.activityStatValue)
                .foregroundStyle(color ?? AppColor.textPrimary)
                .lineLimit(1)
        }
    }
}

/// Stats across the width of a card. The gaps give way before the text does.
struct CardStatRow: View {
    let stats: [(label: String, value: String)]
    var color: Color? = nil

    var body: some View {
        HStack(spacing: 0) {
            ForEach(stats.indices, id: \.self) { index in
                if index > 0 { Spacer(minLength: Spacing.sm) }
                CardStat(label: stats[index].label, value: stats[index].value, color: color)
            }
        }
        .minimumScaleFactor(0.7)
        // Without this the text also shrinks when the card is short on height.
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ActivityStat: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.largeStatValue)
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(1)
            Text(label)
                .font(.activityTimestamp)
                .foregroundStyle(AppColor.textSecondary)
                .lineLimit(1)
        }
    }
}

#Preview("Stat row") {
    VStack(alignment: .leading, spacing: Spacing.lg) {
        ForEach([210.0, 266.0, 340.0], id: \.self) { width in
            CardStatRow(stats: [("DISTANCE", "20.9 km"), ("TIME", "2:03:04"), ("TARGET PACE", "6:30 /km")])
                .frame(width: width)
        }
        CardStatRow(stats: [("DISTANCE", "20.9 km"), ("TIME", "2:03:04"), ("TARGET PACE", "6:30 /km")])
            .frame(width: 340)
            .dynamicTypeSize(.accessibility2)
    }
    .padding()
}
