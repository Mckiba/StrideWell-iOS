//
//  GoalRecapSections.swift
//  Stridewell
//
//  The sections of the goal recap screen, top to bottom: header, race result,
//  plan in numbers, weekly mileage, fitness gains, coach's review and the
//  ask-your-coach row.
//

import SwiftUI

// MARK: - Header

struct RecapHeader: View {
    let presentation: GoalRecapPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(presentation.kicker)
                .textCase(.uppercase)
                .font(.sofiaSans(size: 13, weight: .semibold))
                .foregroundStyle(AppColor.textSecondary)
            Text(presentation.title)
                .font(.sofiaSans(size: 34, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(presentation.subtitle)
                .font(.sofiaSans(size: 16))
                .foregroundStyle(AppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Race Result

struct RaceResultCard: View {
    let card: GoalRecapPresentation.RaceCard
    var isSubmitting = false
    var onLinkRun: () -> Void = {}
    var onEnterFinishTime: () -> Void = {}
    var onDidNotRace: () -> Void = {}

    var body: some View {
        switch card {
        case .entry:
            entry
        case .loading:
            RecapSectionCard(label: "Race result") {
                SkeletonBlock(width: 160, height: 44)
            }
        case .didNotRace(let headline, let message):
            RecapSectionCard(label: "Race result", title: headline) {
                bodyText(message)
            }
        case .finished(let race):
            finished(race)
        }
    }

    private var entry: some View {
        RecapSectionCard(label: "Race result", title: "How did race day go?") {
            VStack(alignment: .leading, spacing: 0) {
                bodyText("We couldn't find your race on Strava. Add your result and your coach will finish the recap.")
                    .padding(.bottom, Spacing.sm)
                Divider()
                RecapActionRow(title: "Link a run", subtitle: "Pick your race from recent activities",
                               action: onLinkRun)
                Divider()
                RecapActionRow(title: "Enter my finish time", subtitle: "Ran without a watch? Type it in",
                               action: onEnterFinishTime)
                Divider()
                RecapActionRow(title: "I didn't race", subtitle: "Postponed, skipped or didn't finish",
                               action: onDidNotRace)
            }
            .disabled(isSubmitting)
            .overlay {
                if isSubmitting { ProgressView() }
            }
        }
    }

    private func finished(_ race: GoalRecapPresentation.FinishedRace) -> some View {
        RecapSectionCard(label: "Race result") {
            VStack(alignment: .leading, spacing: Spacing.md) {
                HStack(alignment: .center, spacing: Spacing.sm) {
                    Text(race.finishTime)
                        .font(.sofiaSans(size: 48, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: Spacing.sm)
                    if let margin = race.margin {
                        Text(margin)
                            .font(.sofiaSans(size: 13, weight: .semibold))
                            .foregroundStyle(AppColor.accent)
                            .fixedSize()
                            .padding(.horizontal, Spacing.sm + Spacing.xs)
                            .padding(.vertical, 6)
                            .background(AppColor.accent.opacity(0.12), in: Capsule())
                    }
                }
                Divider()
                HStack(alignment: .top) {
                    let stats = [
                        race.distance.map { ($0, "Distance") },
                        race.avgPace.map { ($0, "Avg pace") },
                        race.goalTime.map { ($0, "Goal time") },
                    ].compactMap { $0 }
                    ForEach(stats.indices, id: \.self) { index in
                        if index > 0 { Spacer(minLength: Spacing.sm) }
                        RecapStat(value: stats[index].0, label: stats[index].1)
                    }
                }
            }
        }
    }

    private func bodyText(_ text: String) -> some View {
        Text(text)
            .font(.sofiaSans(size: 16))
            .foregroundStyle(AppColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Plan In Numbers

struct PlanInNumbersCard: View {
    let tiles: [GoalRecapPresentation.Tile]
    let rows: [GoalRecapPresentation.DetailRow]

    var body: some View {
        RecapSectionCard(label: "Your plan in numbers") {
            VStack(spacing: Spacing.md) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Spacing.lg) {
                    ForEach(tiles.indices, id: \.self) { index in
                        RecapStat(value: tiles[index].value, label: tiles[index].label)
                    }
                }
                .padding(.vertical, Spacing.sm)
                if !rows.isEmpty {
                    Divider()
                    VStack(spacing: Spacing.sm + 2) {
                        ForEach(rows.indices, id: \.self) { index in
                            RecapDetailRow(label: rows[index].label, value: rows[index].value)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Weekly Mileage

struct WeeklyMileageCard: View {
    let title: String
    let bars: [GoalRecapPresentation.WeekBar]

    var body: some View {
        RecapSectionCard(label: "Weekly mileage", title: title) {
            VStack(alignment: .leading, spacing: Spacing.md) {
                ActivityVolumeChart(
                    range: .all,
                    buckets: bars.map {
                        RunSummaryBucket(key: $0.weekStart, distance_m: $0.distanceM, run_count: 0, run_id: nil)
                    },
                    loadRun: { _ in nil },
                    onOpenRun: { _ in },
                    configuration: chartConfiguration
                )
                .padding(.top, Spacing.md)
                if bars.contains(where: \.isTaper) {
                    HStack(spacing: Spacing.md) {
                        legendItem("Build", color: AppColor.accent)
                        legendItem("Taper", color: AppColor.accent.opacity(0.4))
                    }
                }
            }
        }
    }

    private var chartConfiguration: ActivityVolumeChart.Configuration {
        let labels = Dictionary(uniqueKeysWithValues: bars.map { ($0.weekStart, $0.label) })
        return ActivityVolumeChart.Configuration(
            axisLabel: { labels[$0] ?? "" },
            emphasizedKeys: Set(bars.filter(\.isRaceWeek).map(\.weekStart)),
            mutedKeys: Set(bars.filter(\.isTaper).map(\.weekStart)),
            labelsPeak: true,
            showsGrid: false,
            isInteractive: false
        )
    }

    private func legendItem(_ label: String, color: Color) -> some View {
        HStack(spacing: Spacing.xs + 2) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 10, height: 10)
            Text(label)
                .font(.sofiaSans(size: 13))
                .foregroundStyle(AppColor.textSecondary)
        }
    }
}

// MARK: - Fitness Gains

struct FitnessGainsCard: View {
    let title: String
    let rows: [GoalRecapPresentation.DetailRow]

    var body: some View {
        RecapSectionCard(label: "Fitness gains", title: title) {
            VStack(spacing: Spacing.sm + 2) {
                ForEach(rows.indices, id: \.self) { index in
                    RecapDetailRow(label: rows[index].label, value: rows[index].value)
                }
            }
        }
    }
}

// MARK: - Coach's Review

struct CoachReviewCard: View {
    let state: GoalRecap.ReviewState
    /// Shown in place of the review when it could not be written.
    let fallbackHeadline: String
    let fallbackMessage: String

    var body: some View {
        switch state {
        case .written(let narrative):
            RecapSectionCard(label: "Coach's review", title: narrative.headline) {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    bodyText(narrative.summary)
                    Divider()
                    list("Went well", items: narrative.went_well)
                    list("To work on", items: narrative.to_work_on)
                }
            }
        case .awaitingResult:
            RecapSectionCard(label: "Coach's review") {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    bodyText("Your coach writes this up once your race result is in.")
                    placeholderLines { width in
                        RoundedRectangle(cornerRadius: 6)
                            .fill(AppColor.progressTrackEmpty)
                            .frame(width: width, height: 12)
                    }
                }
            }
        case .writing:
            RecapSectionCard(label: "Coach's review") {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    bodyText("Your coach is writing your review.")
                    placeholderLines { width in SkeletonBlock(width: width, height: 12) }
                }
            }
        case .unavailable:
            RecapSectionCard(label: "Coach's review", title: fallbackHeadline) {
                bodyText(fallbackMessage)
            }
        }
    }

    private func bodyText(_ text: String) -> some View {
        Text(text)
            .font(.sofiaSans(size: 16))
            .foregroundStyle(AppColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func list(_ label: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            RecapLabel(text: label)
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(AppColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Three lines of decreasing length standing in for text.
    private func placeholderLines<Line: View>(@ViewBuilder _ line: @escaping (CGFloat?) -> Line) -> some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: Spacing.sm + 2) {
                line(proxy.size.width)
                line(proxy.size.width * 0.86)
                line(proxy.size.width * 0.55)
            }
        }
        .frame(height: 12 * 3 + (Spacing.sm + 2) * 2)
    }
}

// MARK: - Ask Your Coach

struct AskCoachCard: View {
    let title: String
    let action: () -> Void

    var body: some View {
        CardView(padding: Spacing.md + Spacing.xs) {
            RecapActionRow(title: title, subtitle: "Ask your coach", systemImage: "message", action: action)
                .padding(.vertical, -Spacing.xs)
        }
    }
}

// MARK: - Previews

private struct SectionPreview<Content: View>: View {
    var unit: UnitSystem = .imperial
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) { content() }
                .padding(Spacing.md + Spacing.xs)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .environment(\.settingsStore, .preview(unit))
    }
}

#Preview("Header") {
    SectionPreview {
        RecapHeader(presentation: GoalRecapPresentation(recap: .sampleReady, unit: .imperial))
        RecapHeader(presentation: GoalRecapPresentation(recap: .sampleResultPending, unit: .imperial))
        RecapHeader(presentation: GoalRecapPresentation(recap: .sampleFitness, unit: .metric))
    }
}

#Preview("Race result") {
    SectionPreview {
        let recaps: [GoalRecap] = [.sampleReady, .sampleResultPending, .samplePostponed, .sampleBuilding]
        ForEach(recaps.indices, id: \.self) { index in
            if let card = GoalRecapPresentation(recap: recaps[index], unit: .imperial).raceCard {
                RaceResultCard(card: card)
            }
        }
        if let card = GoalRecapPresentation(recap: .sampleReady, unit: .metric).raceCard {
            RaceResultCard(card: card)
        }
    }
}

#Preview("Plan in numbers") {
    SectionPreview {
        let imperial = GoalRecapPresentation(recap: .sampleReady, unit: .imperial)
        let metric = GoalRecapPresentation(recap: .sampleFitness, unit: .metric)
        PlanInNumbersCard(tiles: imperial.tiles, rows: imperial.detailRows)
        PlanInNumbersCard(tiles: metric.tiles, rows: metric.detailRows)
    }
}

#Preview("Weekly mileage, imperial") {
    SectionPreview(unit: .imperial) {
        let race = GoalRecapPresentation(recap: .sampleReady, unit: .imperial)
        WeeklyMileageCard(title: race.weeklyTitle ?? "", bars: race.weekBars)
        let block = GoalRecapPresentation(recap: .sampleFitness, unit: .imperial)
        WeeklyMileageCard(title: block.weeklyTitle ?? "", bars: block.weekBars)
    }
}

#Preview("Weekly mileage, metric") {
    SectionPreview(unit: .metric) {
        let race = GoalRecapPresentation(recap: .sampleReady, unit: .metric)
        WeeklyMileageCard(title: race.weeklyTitle ?? "", bars: race.weekBars)
    }
}

#Preview("Fitness gains") {
    SectionPreview {
        let imperial = GoalRecapPresentation(recap: .sampleReady, unit: .imperial)
        FitnessGainsCard(title: imperial.fitnessTitle, rows: imperial.fitnessRows)
        let metric = GoalRecapPresentation(recap: .sampleFitness, unit: .metric)
        FitnessGainsCard(title: metric.fitnessTitle, rows: metric.fitnessRows)
    }
}

#Preview("Coach's review") {
    SectionPreview {
        let recaps: [GoalRecap] = [.sampleReady, .sampleResultPending, .sampleWriting, .sampleNoNarrative]
        ForEach(recaps.indices, id: \.self) { index in
            CoachReviewCard(state: recaps[index].reviewState,
                            fallbackHeadline: recaps[index].headline,
                            fallbackMessage: recaps[index].message)
        }
    }
}

#Preview("Ask your coach") {
    SectionPreview {
        AskCoachCard(title: "Want to talk about race day?") {}
        AskCoachCard(title: "Want to talk about this block?") {}
    }
}
