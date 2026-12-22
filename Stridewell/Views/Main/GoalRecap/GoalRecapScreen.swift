//
//  GoalRecapScreen.swift
//  Stridewell
//
//  Goal recap of a completed plan, pushed from the home widget or the
//  "recap ready" push. Shows the stats as soon as they exist, asks for the race
//  result when it is pending and polls while the recap is being built. While
//  the athlete recovers after this goal, it ends with "What's next?".
//

import SwiftUI

struct GoalRecapScreen: View {

    let cycleId: String

    @Environment(\.apiClient) private var apiClient
    @Environment(\.planStore) private var planStore
    @Environment(\.chatStore) private var chatStore
    @Environment(\.authStore) private var authStore

    @State private var store: GoalRecapStore
    @State private var retryTrigger = false
    @State private var showLinkRun = false
    @State private var showFinishTime = false
    @State private var showDidNotRace = false

    init(cycleId: String) {
        self.cycleId = cycleId
        _store = State(initialValue: GoalRecapStore(cycleId: cycleId))
    }

    var body: some View {
        ZStack {
            HeatmapBackgroundView(userId: authStore.userId ?? "")

            switch store.state {
            case .loading:
                LoadingStateView(message: "Loading your recap...")
            case .empty:
                EmptyStateView(title: "No recap yet",
                               subtitle: "Your recap appears here once your plan is complete.")
            case .error(let message):
                ErrorStateView(message: message) { retryTrigger.toggle() }
            case .loaded(let recap):
                ScrollView {
                    GoalRecapContent(
                        recap: recap,
                        recordedResult: store.recordedResult,
                        isSubmitting: store.isSubmitting,
                        onLinkRun: { showLinkRun = true },
                        onEnterFinishTime: { showFinishTime = true },
                        onDidNotRace: { showDidNotRace = true },
                        onAskCoach: askCoach,
                        onRetry: { retryTrigger.toggle() },
                        showsWhatsNext: planStore.goalSummary?.isRecovering(after: cycleId) == true
                    )
                }
                .refreshable { await store.load(apiClient: apiClient) }
                .scrollContentBackground(.hidden)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: retryTrigger) { await store.load(apiClient: apiClient) }
        .task { await store.markSeen(apiClient: apiClient) }
        .task(id: store.needsPolling) {
            guard store.needsPolling else { return }
            await store.pollWhilePending(apiClient: apiClient)
        }
        .sheet(isPresented: $showLinkRun) {
            LinkRunSheet(raceDate: raceDate) { run in
                await store.submit(.run(run.id), apiClient: apiClient, planStore: planStore)
            }
        }
        .sheet(isPresented: $showFinishTime) {
            FinishTimeSheet(goalTimeSeconds: store.recap?.stats?.goal.goal_time_s) { seconds in
                await store.submit(.finishTime(seconds), apiClient: apiClient, planStore: planStore)
            }
        }
        .confirmationDialog("What happened on race day?", isPresented: $showDidNotRace, titleVisibility: .visible) {
            ForEach(DidNotRaceReason.allCases) { reason in
                Button(reason.label) {
                    Task {
                        store.alertMessage = await store.submit(.didNotRace(reason),
                                                                apiClient: apiClient, planStore: planStore)
                    }
                }
            }
        }
        .alert("Couldn't save your result", isPresented: alertBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.alertMessage ?? "")
        }
    }

    private var raceDate: String? {
        store.recap?.stats?.goal.race_date ?? store.recap?.end_date
    }

    private var alertBinding: Binding<Bool> {
        Binding(get: { store.alertMessage != nil }, set: { if !$0 { store.alertMessage = nil } })
    }

    private func askCoach() {
        guard let recap = store.recap else { return }
        chatStore.pendingInitialMessage = GoalRecapPresentation(recap: recap, unit: .metric).askCoachMessage
        NotificationCenter.default.post(name: .switchToChat, object: nil)
    }
}

// MARK: - Content

/// The recap sections for one recap. Holds no state, so previews can show
/// every case.
struct GoalRecapContent: View {

    let recap: GoalRecap
    var recordedResult: RaceResultResponse? = nil
    var isSubmitting = false
    var onLinkRun: () -> Void = {}
    var onEnterFinishTime: () -> Void = {}
    var onDidNotRace: () -> Void = {}
    var onAskCoach: () -> Void = {}
    var onRetry: () -> Void = {}
    /// Ends the recap with "What's next?". Only while the athlete is on the
    /// recovery cycle after this goal.
    var showsWhatsNext = false

    @Environment(\.settingsStore) private var settingsStore

    private var presentation: GoalRecapPresentation {
        GoalRecapPresentation(recap: recap, unit: settingsStore.unitSystem, recordedResult: recordedResult)
    }

    var body: some View {
        let presentation = presentation
        VStack(alignment: .leading, spacing: Spacing.md) {
            RecapHeader(presentation: presentation)
                .padding(.bottom, Spacing.xs)

            if let card = presentation.raceCard {
                RaceResultCard(card: card,
                               isSubmitting: isSubmitting,
                               onLinkRun: onLinkRun,
                               onEnterFinishTime: onEnterFinishTime,
                               onDidNotRace: onDidNotRace)
            }

            if recap.stats != nil {
                PlanInNumbersCard(tiles: presentation.tiles, rows: presentation.detailRows)
                if let title = presentation.weeklyTitle {
                    WeeklyMileageCard(title: title, bars: presentation.weekBars)
                }
                let fitnessRows = presentation.fitnessRows
                if !fitnessRows.isEmpty {
                    FitnessGainsCard(title: presentation.fitnessTitle, rows: fitnessRows)
                }
            } else if recap.isFailed {
                failedCard
            } else {
                statsPlaceholder
            }

            if !(recap.isFailed && recap.stats == nil) {
                CoachReviewCard(state: recap.reviewState,
                                fallbackHeadline: recap.headline,
                                fallbackMessage: recap.message)
            }

            AskCoachCard(title: presentation.askCoachTitle, action: onAskCoach)

            if showsWhatsNext {
                WhatsNextContainer(recap: recap)
                    .padding(.top, Spacing.md)
            }
        }
        .padding(.horizontal, Spacing.md + Spacing.xs)
        .padding(.vertical, Spacing.md)
    }

    /// Stands in for the stats while the first build runs.
    private var statsPlaceholder: some View {
        RecapSectionCard(label: "Your plan in numbers") {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text("Crunching the numbers from your plan.")
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(AppColor.textSecondary)
                SkeletonBlock(height: 120, cornerRadius: CornerRadius.sm)
            }
        }
    }

    private var failedCard: some View {
        RecapSectionCard(label: "Your recap", title: "We couldn't build your recap.") {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text("Try again in a little while.")
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(AppColor.textSecondary)
                Button("Try again", action: onRetry)
                    .buttonStyle(.bordered)
            }
        }
    }
}

// MARK: - Previews

private struct RecapPreview: View {
    let recap: GoalRecap
    var unit: UnitSystem = .imperial
    var recordedResult: RaceResultResponse? = nil
    var showsWhatsNext = true

    var body: some View {
        ScrollView {
            GoalRecapContent(recap: recap, recordedResult: recordedResult, showsWhatsNext: showsWhatsNext)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .environment(\.settingsStore, .preview(unit))
    }
}

#Preview("Ready, imperial") {
    RecapPreview(recap: .sampleReady)
}

#Preview("Ready, metric") {
    RecapPreview(recap: .sampleReady, unit: .metric)
}

#Preview("Result pending") {
    RecapPreview(recap: .sampleResultPending)
}

#Preview("Writing review") {
    RecapPreview(recap: .sampleWriting)
}

#Preview("Result just saved") {
    RecapPreview(recap: .sampleWriting, recordedResult: .sample)
}

#Preview("Review not written") {
    RecapPreview(recap: .sampleNoNarrative)
}

#Preview("Postponed") {
    RecapPreview(recap: .samplePostponed)
}

#Preview("Building") {
    RecapPreview(recap: .sampleBuilding)
}

#Preview("After the next plan started") {
    RecapPreview(recap: .sampleReady, showsWhatsNext: false)
}

#Preview("Non-race block, metric") {
    RecapPreview(recap: .sampleFitness, unit: .metric)
}

#Preview("Dark") {
    RecapPreview(recap: .sampleReady)
        .preferredColorScheme(.dark)
}
