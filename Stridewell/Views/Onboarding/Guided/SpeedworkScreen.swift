//
//  SpeedworkScreen.swift
//  Stridewell
//
//  Captures whether the athlete has done structured speed work. The coordinator skips
//  this screen when that answer was already given earlier.
//

import SwiftUI

struct SpeedworkScreen: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.onboardingStore) private var onboardingStore
    @Environment(\.onboardingCoordinator) private var coordinator

    @State private var model: IntakeChatModel?
    @State private var selection: Bool? = nil

    init(previewModel: IntakeChatModel? = nil) {
        _model = State(initialValue: previewModel)
    }

    var body: some View {
        Group {
            if let model {
                GuidedScreenScaffold(
                    title: "The Work",
                    model: model,
                    image: "speedwork"
                ) {
                    HStack(spacing: Spacing.sm) {
                        OnboardingChip(label: "I've done speed work", isSelected: selection == true) {
                            select(true)
                        }
                        OnboardingChip(label: "I haven't", isSelected: selection == false) {
                            select(false)
                        }
                    }
                }
                .onChange(of: model.completedTurns) {
                    onboardingStore.applyConfirmedFields(model.confirmedFields)
                    if OnboardingFlow.isSatisfied(.speedwork, confirmed: model.confirmedFields) {
                        coordinator.advance(using: onboardingStore, planBuilding: model.planBuilding)
                    }
                }
                .onChange(of: model.planBuilding) { _, building in
                    if building { coordinator.advance(using: onboardingStore, planBuilding: true) }
                }
            } else {
                ProgressView().task { setupModel() }
            }
        }
    }

    private func setupModel() {
        guard let conversationId = onboardingStore.conversationId else { return }
        selection = onboardingStore.partialIntake?.has_done_speedwork
        model = IntakeChatModel(
            api: apiClient,
            conversationId: conversationId,
            screenContext: OnboardingFlow.screenContext(for: .speedwork)
        )
    }

    private func select(_ value: Bool) {
        selection = value
        let text = value
            ? "I've done structured speed workouts before."
            : "I haven't done structured speed workouts."
        Task { await model?.send(text, structured: StructuredFields(has_done_speedwork: value)) }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        SpeedworkScreen(previewModel: .preview(
            screenContext: "speedwork",
            coachLine: "Have you done structured speed work before?"
        ))
    }
    .environment(\.onboardingStore, OnboardingStore.preview())
    .environment(\.onboardingCoordinator, OnboardingCoordinator())
}
#endif
