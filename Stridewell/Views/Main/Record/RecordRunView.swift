//
//  RecordRunView.swift
//  Stridewell
//
//  The recorder over the whole app, from the start screen to the saved run.
//  RecordScreen is the Record page, which only shows the start screen.
//

import SwiftUI
import UIKit

struct RecordScreen: View {

    @Environment(\.recordRunStore) private var store

    var body: some View {
        RunStartView(workout: nil)
            // The app turns dark with it, for light text in the status bar.
            .onAppear { store.showsRecordPage = true }
            .onDisappear { store.showsRecordPage = false }
            // On iPhone the page opens from More, which has its own back button.
            .toolbarVisibility(UIDevice.current.userInterfaceIdiom == .phone ? .hidden : .automatic, for: .tabBar)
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
        .preferredColorScheme(.dark)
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
                    save()
                })
            case .finished:
                RunSummaryView(onSave: save)
            case .recovered(let closedAt):
                RunRecoveredView(closedAt: closedAt)
            }
        }
    }

    private func save() {
        Task {
            await store.save(weightKg: settingsStore.calorieWeightKg) {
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
