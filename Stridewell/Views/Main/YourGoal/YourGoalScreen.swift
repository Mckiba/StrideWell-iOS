//
//  YourGoalScreen.swift
//  Stridewell
//
//  The active goal, opened from the Plan tab: change it, which starts the next
//  plan flow, or end it. While a requested plan is being built, waits to be
//  confirmed or has failed, a card about it stands in for the options.
//

import SwiftUI

struct YourGoalScreen: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.authStore) private var authStore
    @Environment(\.planStore) private var planStore
    @Environment(\.nextPlanStore) private var nextPlanStore
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.connectivityStore) private var connectivityStore

    @State private var selection: GoalChangeOption? = nil
    /// The athlete chose to replace a ready or failed plan with another choice.
    @State private var choosingAgain = false
    @State private var loadError: String? = nil
    @State private var retryTrigger = false
    @State private var isEnding = false
    @State private var showEndConfirmation = false
    @State private var endError: String? = nil

    var body: some View {
        ZStack {
            HeatmapBackgroundView(userId: authStore.userId ?? "")

            if let summary = planStore.goalSummary {
                if summary.isGoalActive {
                    content(summary)
                } else if isEnding {
                    // The goal has just ended; the Plan tab closes this screen.
                    LoadingStateView(message: "Ending your goal...")
                } else {
                    EmptyStateView(title: "No active goal",
                                   subtitle: "Choose your next goal on the Plan tab.")
                }
            } else if let loadError {
                ErrorStateView(message: loadError) { retryTrigger.toggle() }
            } else {
                LoadingStateView(message: "Loading your goal...")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: retryTrigger) { await load() }
        .task(id: nextPlanStore.watchKey) {
            await nextPlanStore.watchBuild(apiClient: apiClient, planStore: planStore)
        }
        .onChange(of: nextPlanStore.status?.request_id) { _, _ in choosingAgain = false }
        .alert("End this goal?", isPresented: $showEndConfirmation) {
            Button("Keep training", role: .cancel) {}
            Button("End goal", role: .destructive, action: end)
        } message: {
            if let summary = planStore.goalSummary {
                Text(YourGoalPresentation(summary: summary, unit: settingsStore.unitSystem).endMessage)
            }
        }
        .alert("Couldn't end your goal", isPresented: endErrorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(endError ?? "")
        }
    }

    private func content(_ summary: GoalSummary) -> some View {
        let presentation = YourGoalPresentation(summary: summary, unit: settingsStore.unitSystem)
        return ScrollView {
            VStack(spacing: 0) {
                if connectivityStore.isOffline {
                    OfflineBannerView(lastFetchDate: nil)
                }
                YourGoalContent(
                    presentation: presentation,
                    mode: mode,
                    selection: Binding(get: { selection ?? presentation.options.first }, set: { selection = $0 }),
                    isWorking: nextPlanStore.isSubmitting && !nextPlanStore.isPresented,
                    isEnding: isEnding,
                    onContinue: { change(selection ?? presentation.options.first, presentation) },
                    onResume: { nextPlanStore.resume() },
                    onRetry: {
                        Task { await nextPlanStore.retryFailedBuild(apiClient: apiClient, planStore: planStore) }
                    },
                    onChooseAgain: { choosingAgain = true },
                    onEnd: { showEndConfirmation = true }
                )
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await load() }
    }

    private var mode: YourGoalContent.Mode {
        guard let status = nextPlanStore.status else { return .choose }
        if status.isBuilding { return .building(isSameRace: status.isSameRace) }
        if choosingAgain { return .choose }
        if status.isReady { return .ready(isSameRace: status.isSameRace) }
        return status.isRecentFailure() ? .failed : .choose
    }

    private var endErrorBinding: Binding<Bool> {
        Binding(get: { endError != nil }, set: { if !$0 { endError = nil } })
    }

    // MARK: - Actions

    private func load() async {
        loadError = nil
        async let status = nextPlanStore.refreshStatus(apiClient: apiClient)
        async let summaryError = nextPlanStore.refreshGoalSummary(apiClient: apiClient, planStore: planStore)
        _ = await status
        loadError = await summaryError
    }

    private func change(_ option: GoalChangeOption?, _ presentation: YourGoalPresentation) {
        switch option {
        case .sameRace:
            if let draft = presentation.sameRaceDraft { nextPlanStore.beginRace(prefill: draft) }
        case .newRace:
            nextPlanStore.beginRace(prefill: RaceGoalDraft())
        case .fitness:
            Task { await nextPlanStore.beginFitness(apiClient: apiClient, planStore: planStore) }
        case nil:
            break
        }
    }

    private func end() {
        guard let cycleId = planStore.goalSummary?.cycle_id else { return }
        Task {
            isEnding = true
            endError = await nextPlanStore.endGoal(cycleId: cycleId, apiClient: apiClient, planStore: planStore)
            isEnding = false
        }
    }
}

// MARK: - Content

/// The goal and what can be done with it. Holds no state, so previews can show
/// every case.
struct YourGoalContent: View {

    enum Mode: Equatable {
        case choose
        /// A requested plan is being built.
        case building(isSameRace: Bool)
        /// A requested plan is ready to review.
        case ready(isSameRace: Bool)
        /// The last requested plan could not be built.
        case failed
    }

    let presentation: YourGoalPresentation
    var mode: Mode = .choose
    @Binding var selection: GoalChangeOption?
    var isWorking = false
    var isEnding = false
    var onContinue: () -> Void = {}
    var onResume: () -> Void = {}
    var onRetry: () -> Void = {}
    var onChooseAgain: () -> Void = {}
    var onEnd: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            ScreenHeader(kicker: "Your goal", title: presentation.summary.goalName, subtitle: presentation.subtitle)
            statsCard
            switch mode {
            case .choose:                       options
            case .building(let isSameRace):     buildingCard(isSameRace)
            case .ready(let isSameRace):        readyCard(isSameRace)
            case .failed:                       failedCard
            }
            endButton
        }
        .padding(.horizontal, Spacing.md + Spacing.xs)
        .padding(.vertical, Spacing.md)
        .disabled(isEnding)
    }

    private var statsCard: some View {
        CardView {
            HStack(alignment: .top, spacing: Spacing.md) {
                ForEach(presentation.stats, id: \.label) { stat in
                    RecapStat(value: stat.value, label: stat.label)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: - Options

    private var options: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("What would you like to change?")
                    .font(.sofiaSans(size: 22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("You keep your current plan until you confirm a new one.")
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(AppColor.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Spacing.xs)

            VStack(spacing: Spacing.sm + Spacing.xs) {
                ForEach(presentation.options) { option in
                    NextStepOptionCard(title: presentation.title(for: option),
                                       message: presentation.message(for: option),
                                       isSelected: selection == option) {
                        selection = option
                    }
                }
            }
            .disabled(isWorking)

            WhatsNextButton(title: "Continue", isEnabled: selection != nil && !isEnding, isLoading: isWorking,
                            action: onContinue)
        }
    }

    // MARK: - Requested Plan

    private func planName(_ isSameRace: Bool) -> String {
        isSameRace ? "Your updated plan" : "Your next plan"
    }

    private func buildingCard(_ isSameRace: Bool) -> some View {
        OpenPlanCard(
            title: "\(planName(isSameRace)) is being built.",
            message: "Your current plan stays until you confirm the new one. We'll let you know when it's ready.",
            actionTitle: "View progress",
            action: onResume
        )
    }

    private func readyCard(_ isSameRace: Bool) -> some View {
        OpenPlanCard(
            title: "\(planName(isSameRace)) is ready.",
            message: "Your current plan stays until you confirm the new one.",
            actionTitle: "Review your plan",
            action: onResume,
            secondaryTitle: "Choose something else",
            secondaryAction: onChooseAgain
        )
    }

    private var failedCard: some View {
        OpenPlanCard(
            title: "We couldn't build your plan.",
            message: "Your current plan is unchanged.",
            actionTitle: "Try again",
            action: onRetry,
            secondaryTitle: "Choose something else",
            secondaryAction: onChooseAgain
        )
    }

    // MARK: - End

    private var endButton: some View {
        Button(action: onEnd) {
            ZStack {
                Text("End this goal")
                    .font(.sofiaSans(size: 17, weight: .semibold))
                    .foregroundStyle(AppColor.destructive)
                    .opacity(isEnding ? 0 : 1)
                if isEnding { ProgressView() }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Previews

#if DEBUG
private struct YourGoalPreview: View {
    var summary: GoalSummary = .sampleActiveRace
    var mode: YourGoalContent.Mode = .choose
    var unit: UnitSystem = .imperial
    var isEnding = false
    @State private var selection: GoalChangeOption? = nil

    var body: some View {
        let presentation = YourGoalPresentation(summary: summary, unit: unit)
        ScrollView {
            YourGoalContent(
                presentation: presentation,
                mode: mode,
                selection: Binding(get: { selection ?? presentation.options.first }, set: { selection = $0 }),
                isEnding: isEnding
            )
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

#Preview("Race") {
    YourGoalPreview()
}

#Preview("Fitness, metric") {
    YourGoalPreview(summary: .sampleActiveFitness, unit: .metric)
}

#Preview("No runs yet") {
    YourGoalPreview(summary: .sampleActiveNoRuns)
}

#Preview("Building") {
    YourGoalPreview(mode: .building(isSameRace: true))
}

#Preview("Ready") {
    YourGoalPreview(mode: .ready(isSameRace: false))
}

#Preview("Failed") {
    YourGoalPreview(mode: .failed)
}

#Preview("Ending") {
    YourGoalPreview(isEnding: true)
}

#Preview("Dark") {
    YourGoalPreview()
        .preferredColorScheme(.dark)
}

#Preview("Large text") {
    YourGoalPreview()
        .dynamicTypeSize(.accessibility2)
}
#endif
