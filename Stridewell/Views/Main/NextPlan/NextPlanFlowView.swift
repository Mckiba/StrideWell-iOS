//
//  NextPlanFlowView.swift
//  Stridewell
//
//  The full-screen next plan flow, after a goal ends or in place of the active
//  one: the race goal form, the building screen while the plan is built, and
//  the reveal with its confirm action. Closing it mid-build is fine; reopening
//  resumes where the build stands.
//

import SwiftUI

struct NextPlanFlowView: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.planStore) private var planStore
    @Environment(\.nextPlanStore) private var store

    /// The copy when "confirm" was tapped. Confirming replaces the current goal,
    /// which would otherwise change the text while the flow closes.
    @State private var copyAtConfirm: NextPlanFlowCopy? = nil

    var body: some View {
        NavigationStack {
            NextPlanFlowContent(
                step: store.step,
                copy: copyAtConfirm ?? .make(status: store.status, goal: planStore.goalSummary),
                reveal: store.reveal,
                confirmError: store.confirmError,
                onRetry: { Task { await store.retry(apiClient: apiClient, planStore: planStore) } },
                onConfirm: confirm,
                onReloadReveal: { Task { await store.loadReveal(apiClient: apiClient) } }
            )
            .task(id: store.pollKey) {
                guard store.pollKey != nil else { return }
                await store.pollUntilSettled(apiClient: apiClient, planStore: planStore)
            }
            .task(id: revealKey) {
                guard revealKey != nil, needsRevealLoad else { return }
                await store.loadReveal(apiClient: apiClient)
            }
            .task {
                // Opened by a push before Home has loaded: the copy depends on the goal.
                guard planStore.goalSummary == nil else { return }
                await store.refreshGoalSummary(apiClient: apiClient, planStore: planStore)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { store.close() }
                        .disabled(isBusy)
                }
            }
        }
        .interactiveDismissDisabled(isBusy)
    }

    private func confirm() {
        copyAtConfirm = .make(status: store.status, goal: planStore.goalSummary)
        Task {
            await store.confirm(apiClient: apiClient, planStore: planStore)
            if store.confirmError != nil { copyAtConfirm = nil }
        }
    }

    /// The plan the reveal shows, while the reveal is on screen.
    private var revealKey: String? {
        store.step == .reveal ? store.revealPlanVersionId : nil
    }

    private var needsRevealLoad: Bool {
        switch store.reveal {
        case .loaded, .confirming: return false
        case .loading, .error:     return true
        }
    }

    private var isBusy: Bool {
        if store.isSubmitting && store.step == .raceGoal { return true }
        if case .confirming = store.reveal, store.step == .reveal { return true }
        return false
    }
}

// MARK: - Content

/// One step of the flow. Holds no state, so previews can show every step.
struct NextPlanFlowContent: View {

    let step: NextPlanStore.Step
    var copy: NextPlanFlowCopy = .afterGoal
    var reveal: NextPlanStore.RevealState = .loading
    var confirmError: String? = nil
    var onRetry: () -> Void = {}
    var onConfirm: () -> Void = {}
    var onReloadReveal: () -> Void = {}

    var body: some View {
        switch step {
        case .raceGoal:
            GoalScreen(mode: .nextRace)
                .navigationBarTitleDisplayMode(.inline)
        case .building:
            PlanBuildingContent(errorMessage: nil, title: copy.buildingTitle, message: copy.buildingMessage)
                .navigationTitle(copy.navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
        case .failed(let message, let retry):
            // A status check that failed says nothing about the build itself.
            let isStillBuilding = retry == .poll
            PlanBuildingContent(errorMessage: message,
                                title: isStillBuilding ? copy.buildingTitle : copy.failedTitle,
                                message: isStillBuilding ? copy.buildingMessage : copy.failedMessage,
                                retryTitle: retry.title, onRetry: onRetry)
                .navigationTitle(copy.navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
        case .reveal:
            PlanRevealContent(screenState: revealState, confirmError: confirmError, closing: copy.closing,
                              onConfirm: onConfirm, onRetry: onReloadReveal)
                .navigationTitle(copy.navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var revealState: PlanRevealContent.ScreenState {
        switch reveal {
        case .loading:               return .loading
        case .loaded(let plan):      return .loaded(plan)
        case .confirming(let plan):  return .confirming(plan)
        case .error(let message):    return .error(message)
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Building") {
    NavigationStack { NextPlanFlowContent(step: .building) }
}

#Preview("Failed") {
    NavigationStack {
        NextPlanFlowContent(step: .failed(message: "We couldn't build your plan. Try again in a moment.",
                                          retry: .resubmit(.fitness)))
    }
}

#Preview("Reveal") {
    NavigationStack { NextPlanFlowContent(step: .reveal, reveal: .loaded(.sampleNextPlan)) }
}

#Preview("Reveal, confirm failed") {
    NavigationStack {
        NextPlanFlowContent(step: .reveal, reveal: .loaded(.sampleNextPlan),
                            confirmError: "This plan can't be started any more.")
    }
}

private func duringGoal(_ status: NextPlanStatus) -> NextPlanFlowCopy {
    .make(status: status, goal: .sampleActiveRace)
}

#Preview("During a goal: building") {
    NavigationStack {
        NextPlanFlowContent(step: .building, copy: duringGoal(.sampleSameRace(status: "building")))
    }
}

#Preview("During a goal: failed") {
    NavigationStack {
        NextPlanFlowContent(step: .failed(message: "The build didn't finish. Try again in a moment.",
                                          retry: .resubmit(.fitness)),
                            copy: duringGoal(.sampleSameRace(status: "failed")))
    }
}

#Preview("During a goal: same race") {
    NavigationStack {
        NextPlanFlowContent(step: .reveal, copy: duringGoal(.sampleSameRace(status: "ready")),
                            reveal: .loaded(.sampleNextPlan))
    }
}

#Preview("During a goal: new goal") {
    NavigationStack {
        NextPlanFlowContent(step: .reveal,
                            copy: duringGoal(NextPlanStatus(status: "ready", choice: "fitness", plan_version_id: "pv")),
                            reveal: .loaded(.sampleNextPlan))
    }
}

extension PlanVersionResponse {
    /// First week of a plan built after a half marathon, opening with kept recovery days.
    static let sampleNextPlan = PlanVersionResponse(
        plan_version_id: "pv_next",
        source: .architect,
        start_date: "2026-03-10",
        horizon_days: 84,
        phase_label: "base",
        coaching_notes: "Your first days keep the easy recovery running from after the race. Structured training starts once your legs are fresh.",
        rationale_bullets: [
            "Builds from the 38 miles you peaked at, not from scratch",
            "Tempo runs start at the bottom of the pace range, as your review suggested",
        ],
        warning_flags: nil,
        weeks: [
            PlanVersionWeek(
                week_number: 1,
                start_date: "2026-03-09",
                days: [
                    PlanDay(date: "2026-03-10", workout: Workout(type: .recovery, label: "Recovery Run", description: "Very easy, short", target_distance_m: 4000, target_duration_s: 1800, target_pace_s_per_km: 400, intensity: .very_easy, notes: nil), notes: nil),
                    PlanDay(date: "2026-03-11", workout: Workout(type: .rest, label: "Rest Day", description: nil, target_distance_m: nil, target_duration_s: nil, target_pace_s_per_km: nil, intensity: .very_easy, notes: nil), notes: nil),
                    PlanDay(date: "2026-03-12", workout: Workout(type: .easy, label: "Easy Run", description: "Relaxed pace", target_distance_m: 6000, target_duration_s: 2100, target_pace_s_per_km: 360, intensity: .easy, notes: nil), notes: nil),
                ]
            )
        ]
    )
}
#endif
