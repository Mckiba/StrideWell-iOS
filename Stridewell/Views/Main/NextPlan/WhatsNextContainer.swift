//
//  WhatsNextContainer.swift
//  Stridewell
//
//  Connects the "What's next?" section to the next plan flow. Used at the
//  bottom of the goal recap and on the Plan tab's "Choose your next goal"
//  screen, so both behave the same.
//

import SwiftUI

struct WhatsNextContainer: View {

    /// The recap of the completed goal. Nil when it could not be loaded: the
    /// options still work, without the coach's pick.
    let recap: GoalRecap?

    @Environment(\.apiClient) private var apiClient
    @Environment(\.planStore) private var planStore
    @Environment(\.nextPlanStore) private var nextPlanStore

    @State private var selection: NextPlanChoice? = nil
    @State private var maintainRecorded = false
    @State private var errorMessage: String? = nil
    @State private var isRecordingMaintain = false
    /// The athlete chose to replace a ready plan with another choice.
    @State private var choosingAgain = false

    private var presentation: NextPlanPresentation { NextPlanPresentation(recap: recap) }

    private var mode: WhatsNextSection.Mode {
        guard let status = nextPlanStore.status else { return .choose }
        if status.isBuilding { return .building }
        if status.isReady && !choosingAgain { return .ready }
        return .choose
    }

    var body: some View {
        WhatsNextSection(
            presentation: presentation,
            mode: mode,
            selection: $selection,
            isWorking: isRecordingMaintain || (nextPlanStore.isSubmitting && !nextPlanStore.isPresented),
            maintainRecorded: maintainRecorded,
            errorMessage: errorMessage,
            onContinue: continueWithSelection,
            onResume: { nextPlanStore.resume() },
            onChooseAgain: { choosingAgain = true }
        )
        .task { await nextPlanStore.refreshStatus(apiClient: apiClient) }
        .onChange(of: presentation.suggestion, initial: true) { _, suggestion in
            if selection == nil { selection = suggestion }
        }
        .onChange(of: selection) { _, _ in errorMessage = nil }
        .onChange(of: nextPlanStore.status?.request_id) { _, _ in choosingAgain = false }
    }

    private func continueWithSelection() {
        errorMessage = nil
        switch selection {
        case .race:
            nextPlanStore.beginRace(prefill: presentation.raceDraft)
        case .fitness:
            Task { await nextPlanStore.beginFitness(apiClient: apiClient, planStore: planStore) }
        case .maintain:
            Task {
                isRecordingMaintain = true
                let error = await nextPlanStore.recordMaintain(apiClient: apiClient, planStore: planStore)
                isRecordingMaintain = false
                errorMessage = error
                maintainRecorded = error == nil
            }
        case nil:
            break
        }
    }
}

// MARK: - Plan Tab

/// "Choose your next goal" from the Plan tab: the same options as the recap,
/// with the coach's pick from the completed goal's recap when it loads.
struct NextGoalScreen: View {

    let cycleId: String

    @Environment(\.apiClient) private var apiClient
    @Environment(\.authStore) private var authStore

    @State private var store: GoalRecapStore
    @State private var loaded = false

    init(cycleId: String) {
        self.cycleId = cycleId
        _store = State(initialValue: GoalRecapStore(cycleId: cycleId))
    }

    var body: some View {
        ZStack {
            HeatmapBackgroundView(userId: authStore.userId ?? "")
            if loaded {
                ScrollView {
                    WhatsNextContainer(recap: store.recap)
                        .padding(.horizontal, Spacing.md + Spacing.xs)
                        .padding(.vertical, Spacing.md)
                }
                .scrollContentBackground(.hidden)
            } else {
                LoadingStateView(message: "Loading your options...")
            }
        }
        .navigationTitle("Choose your next goal")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.load(apiClient: apiClient)
            loaded = true
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Recap section") {
    ScrollView {
        WhatsNextContainer(recap: .sampleReady)
            .padding(Spacing.md + Spacing.xs)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .environment(\.nextPlanStore, NextPlanStore())
}

#Preview("Without a recap") {
    ScrollView {
        WhatsNextContainer(recap: nil)
            .padding(Spacing.md + Spacing.xs)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .environment(\.nextPlanStore, NextPlanStore())
}
#endif
