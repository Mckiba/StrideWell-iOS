//
//  GoalRecapComponents.swift
//  Stridewell
//
//  Building blocks shared by the goal recap sections and the goal screen: the
//  screen header, the section card, its label and title, label/value detail
//  rows and tappable action rows.
//

import SwiftUI

// MARK: - Screen Header

/// Kicker, large title and an optional line under it.
struct ScreenHeader: View {
    let kicker: String
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(kicker)
                .textCase(.uppercase)
                .font(.sofiaSans(size: 13, weight: .semibold))
                .foregroundStyle(AppColor.textSecondary)
            Text(title)
                .font(.sofiaSans(size: 34, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle {
                Text(subtitle)
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Section Card

/// A recap section: small uppercase label, optional title, then content.
struct RecapSectionCard<Content: View>: View {
    let label: String
    var title: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        CardView(padding: Spacing.md + Spacing.xs) {
            VStack(alignment: .leading, spacing: Spacing.md) {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    RecapLabel(text: label)
                    if let title {
                        Text(title)
                            .font(.sofiaSans(size: 22, weight: .bold))
                            .foregroundStyle(AppColor.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                content()
            }
        }
    }
}

/// Small uppercase label above a section or a detail value.
struct RecapLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .textCase(.uppercase)
            .font(.sofiaSans(size: 12, weight: .semibold))
            .foregroundStyle(AppColor.textSecondary)
    }
}

// MARK: - Detail Row

/// "BIGGEST WEEK ........ 38.2 mi (week 8)".
struct RecapDetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            RecapLabel(text: label)
            Spacer(minLength: Spacing.sm)
            Text(value)
                .font(.sofiaSans(size: 17))
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Stat

/// Centered value over a caption, as in the race result and plan in numbers.
struct RecapStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Text(value)
                .font(.largeStatValue)
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(.sofiaSans(size: 13))
                .foregroundStyle(AppColor.textSecondary)
        }
    }
}

// MARK: - Action Row

/// Title, subtitle and a trailing arrow. Used for the race result options and
/// the ask-your-coach row.
struct RecapActionRow: View {
    let title: String
    let subtitle: String
    var systemImage: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 20))
                        .foregroundStyle(AppColor.textPrimary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.sofiaSans(size: 16, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(subtitle)
                        .font(.sofiaSans(size: 14))
                        .foregroundStyle(AppColor.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Spacing.sm)
                Image(systemName: "arrow.right")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)
            }
            .padding(.vertical, Spacing.sm + 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Preview

#Preview {
    ScrollView {
        VStack(spacing: Spacing.md) {
            RecapSectionCard(label: "Your plan in numbers") {
                VStack(spacing: Spacing.sm + 2) {
                    RecapDetailRow(label: "Biggest week", value: "38.2 mi (week 8)")
                    RecapDetailRow(label: "Longest streak", value: "23 workouts")
                    RecapDetailRow(label: "Plan adjustments", value: "3")
                }
            }
            RecapSectionCard(label: "Fitness gains", title: "Faster at every effort.") {
                HStack {
                    RecapStat(value: "13.1 mi", label: "Distance")
                    Spacer()
                    RecapStat(value: "1:40:00", label: "Goal time")
                }
            }
            CardView(padding: Spacing.md + Spacing.xs) {
                RecapActionRow(title: "Want to talk about race day?", subtitle: "Ask your coach",
                               systemImage: "message") {}
            }
        }
        .padding(Spacing.md + Spacing.xs)
    }
    .background(Color(uiColor: .systemGroupedBackground))
}
