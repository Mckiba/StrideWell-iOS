//
//  PastPlansScreen.swift
//  Stridewell
//
//  Completed goals and goals ended early, newest first, opened from the Plan
//  tab. A row opens that goal's recap.
//

import SwiftUI

struct PastPlansScreen: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.authStore) private var authStore
    @Environment(\.planStore) private var planStore
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.connectivityStore) private var connectivityStore

    @State private var store = PastPlansStore()
    @State private var recapCycleId: String? = nil

    var body: some View {
        ZStack {
            HeatmapBackgroundView(userId: authStore.userId ?? "")

            switch store.state(plans: planStore.pastPlans) {
            case .loading:
                ScrollView { PastPlansSkeleton() }
                    .scrollDisabled(true)
            case .empty:
                ScrollView {
                    PastPlansEmptyView()
                        .containerRelativeFrame(.vertical)
                }
                .refreshable { await store.load(apiClient: apiClient, planStore: planStore) }
            case .error(let message):
                ErrorStateView(message: message) {
                    Task { await store.retry(apiClient: apiClient, planStore: planStore) }
                }
            case .loaded(let plans):
                ScrollView {
                    VStack(spacing: Spacing.md) {
                        if connectivityStore.isOffline {
                            OfflineBannerView(lastFetchDate: planStore.lastFetched(for: PlanStore.pastPlansKey))
                        }
                        PastPlansList(plans: plans, unit: settingsStore.unitSystem) { recapCycleId = $0 }
                    }
                    .padding(.horizontal, Spacing.md + Spacing.xs)
                    .padding(.vertical, Spacing.md)
                }
                .refreshable { await store.load(apiClient: apiClient, planStore: planStore) }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Past plans")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $recapCycleId) { cycleId in
            GoalRecapScreen(cycleId: cycleId, isArchived: true)
        }
        // Runs again on the way back from a recap, where a race result may have been added.
        .task { await store.load(apiClient: apiClient, planStore: planStore) }
        .task(id: PastPlansStore.needsPolling(planStore.pastPlans)) {
            guard PastPlansStore.needsPolling(planStore.pastPlans) else { return }
            await store.pollWhilePending(apiClient: apiClient, planStore: planStore)
        }
    }
}

// MARK: - List

struct PastPlansList: View {
    let plans: [PastPlan]
    let unit: UnitSystem
    var onOpen: (String) -> Void = { _ in }

    var body: some View {
        LazyVStack(spacing: Spacing.md) {
            ForEach(plans) { plan in
                let row = PastPlanPresentation(plan: plan, unit: unit)
                if row.opensRecap {
                    Button { onOpen(plan.cycle_id) } label: { PastPlanRow(row: row) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the recap")
                } else {
                    PastPlanRow(row: row)
                        .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

struct PastPlanRow: View {
    let row: PastPlanPresentation

    var body: some View {
        CardView {
            HStack(spacing: Spacing.sm + Spacing.xs) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.title)
                        .font(.sofiaSans(size: 18, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(row.dates)
                        .font(.sofiaSans(size: 14))
                        .foregroundStyle(AppColor.textSecondary)
                        .padding(.top, 3)
                    if row.outcome != nil || row.action != nil {
                        outcome
                            .padding(.top, Spacing.sm + Spacing.xs)
                    }
                    if let numbers = row.numbers {
                        Text(numbers)
                            .font(.sofiaSans(size: 14))
                            .foregroundStyle(AppColor.textSecondary)
                            .padding(.top, 3)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if row.opensRecap {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: CornerRadius.md))
    }

    /// The outcome and what is left to do, which drops below when they don't fit.
    private var outcome: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.sm + Spacing.xs) { outcomeParts }
            VStack(alignment: .leading, spacing: Spacing.xs) { outcomeParts }
        }
    }

    @ViewBuilder
    private var outcomeParts: some View {
        if let outcome = row.outcome {
            Text(outcome)
                .font(.sofiaSans(size: 16, weight: .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let action = row.action {
            Text(action)
                .font(.sofiaSans(size: 16, weight: .semibold))
                .foregroundStyle(AppColor.accent)
        }
    }
}

// MARK: - Loading and Empty

private struct PastPlansSkeleton: View {
    var body: some View {
        VStack(spacing: Spacing.md) {
            ForEach(0..<3, id: \.self) { _ in
                SkeletonBlock(height: 124, cornerRadius: CornerRadius.md)
            }
        }
        .padding(.horizontal, Spacing.md + Spacing.xs)
        .padding(.vertical, Spacing.md)
        .accessibilityElement()
        .accessibilityLabel("Loading past plans")
    }
}

private struct PastPlansEmptyView: View {
    var body: some View {
        VStack(spacing: Spacing.sm) {
            Text("No past plans yet")
                .font(.sofiaSans(size: 22, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)
            Text("When you finish or end a goal, it is saved here with its recap.")
                .font(.sofiaSans(size: 16))
                .foregroundStyle(AppColor.textSecondary)
                .frame(maxWidth: 270)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Spacing.md + Spacing.xs)
    }
}

// MARK: - Previews

#if DEBUG
extension PastPlan {

    static func sample(
        id: String,
        status: String = "completed",
        goalType: String = "race",
        label: String? = "Lake Sammamish Half",
        start: String = "2026-10-05",
        end: String = "2026-12-13",
        outcome: String?,
        raceResult: String? = "detected",
        goalMet: Bool? = nil,
        recapStatus: String? = "ready",
        distanceM: Double? = 502_115,
        runs: Int? = 48
    ) -> PastPlan {
        PastPlan(cycle_id: id, status: status, goal_type: goalType, goal_label: label, goal_race_date: nil,
                 goal_race_distance_m: nil, start_date: start, end_date: end, completed_at: nil,
                 outcome_label: outcome, race_result: raceResult, finish_time_s: nil, goal_met: goalMet,
                 recap_status: recapStatus, distance_m: distanceM, runs: runs)
    }

    static let samples: [PastPlan] = [
        .sample(id: "met", outcome: "Finished in 1:36:12", goalMet: true),
        .sample(id: "fitness", goalType: "fitness", label: "Fitness", start: "2026-08-03", end: "2026-09-27",
                outcome: "Block complete", raceResult: nil, distanceM: 228_527, runs: 29),
        .sample(id: "ended", status: "ended_early", label: "Seattle 10K", start: "2026-06-01", end: "2026-07-05",
                outcome: "Ended early", raceResult: nil, distanceM: 98_170, runs: 14),
    ]

    static let otherSamples: [PastPlan] = [
        .sample(id: "missed", label: "Portland Marathon", start: "2026-07-13", end: "2026-10-04",
                outcome: "Finished in 3:58:40", goalMet: false, distanceM: 646_956, runs: 61),
        .sample(id: "pending", outcome: "Result pending", raceResult: "pending"),
        .sample(id: "postponed", outcome: "Race postponed", raceResult: "did_not_race", distanceM: 463_491, runs: 45),
        .sample(id: "building", status: "ended_early", label: "Seattle 10K", start: "2026-06-01", end: "2026-07-05",
                outcome: "Ended early", raceResult: nil, recapStatus: "pending", distanceM: nil, runs: nil),
        .sample(id: "no_recap", label: "Winter 5K", start: "2025-12-01", end: "2026-01-04",
                outcome: "Race complete", recapStatus: nil, distanceM: nil, runs: nil),
    ]
}

private struct ListPreview: View {
    let plans: [PastPlan]
    var unit: UnitSystem = .imperial

    var body: some View {
        ScrollView {
            PastPlansList(plans: plans, unit: unit)
                .padding(Spacing.md + Spacing.xs)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

#Preview("Past plans") {
    ListPreview(plans: PastPlan.samples)
}

#Preview("Other rows, metric") {
    ListPreview(plans: PastPlan.otherSamples, unit: .metric)
}

#Preview("Loading") {
    PastPlansSkeleton()
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Nothing yet") {
    PastPlansEmptyView()
        .frame(maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Error") {
    ErrorStateView(message: "No internet connection. Please check your network.") {}
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Dark") {
    ListPreview(plans: PastPlan.samples + PastPlan.otherSamples)
        .preferredColorScheme(.dark)
}

#Preview("Large text") {
    ListPreview(plans: PastPlan.samples)
        .dynamicTypeSize(.accessibility2)
}
#endif
