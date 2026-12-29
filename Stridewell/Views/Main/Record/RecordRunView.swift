//
//  RecordRunView.swift
//  Stridewell
//
//  The recorder over the whole app, from the start screen to the saved run.
//  RecordScreen is the Record page, which only shows the start screen.
//

import SwiftUI

struct RecordScreen: View {

    var body: some View {
        RunStartView(workout: nil)
            // Keeps the buttons clear of the tab bar.
            .safeAreaPadding(.bottom, 12)
    }
}

struct RecordRunView: View {

    @Environment(\.recordRunStore) private var store
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.apiClient) private var apiClient
    @Environment(\.authStore) private var authStore

    /// Kept here so a pause brings the athlete back to the same page.
    @State private var livePage = RunLivePage.map

    private var recorder: RunRecorder { store.recorder }

    var body: some View {
        ZStack {
            RecordColor.background.ignoresSafeArea()
            content
        }
        .interactiveDismissDisabled()
        .onAppear { AppDelegate.isPortraitOnly = true }
        .onDisappear { AppDelegate.isPortraitOnly = false }
    }

    @ViewBuilder
    private var content: some View {
        if let saved = store.saved {
            RunSavedView(saved: saved, onDone: showActivities)
        } else {
            switch recorder.phase {
            case .ready:
                // Empty while the cover closes after a run without a workout.
                if let workout = store.workout {
                    RunStartView(workout: workout, onClose: { store.close() })
                }
            case .running:
                RunLiveView(page: $livePage)
            case .paused:
                RunPausedView(onSave: {
                    recorder.finish()
                    // Too short to send without asking. The run's page still can.
                    save(uploadsToStrava: false, addsToHealth: false)
                })
            case .finished:
                RunSummaryView(onSave: { save(uploadsToStrava: $0, addsToHealth: true) })
            case .recovered(let closedAt):
                RunRecoveredView(closedAt: closedAt)
            }
        }
    }

    private func save(uploadsToStrava: Bool, addsToHealth: Bool) {
        Task {
            await store.save(weightKg: settingsStore.calorieWeightKg, uploadsToStrava: uploadsToStrava,
                             addsToHealth: addsToHealth) {
                await store.uploads.upload(apiClient: apiClient, userId: { authStore.userId })
            }
        }
    }

    private func showActivities() {
        store.close()
        NotificationCenter.default.post(name: .switchToActivities, object: nil)
    }
}

#Preview {
    RecordScreen()
}
