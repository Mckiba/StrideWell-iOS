//
//  SettingsScreen.swift
//  Stridewell
//

import SwiftUI

struct SettingsScreen: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.authStore) private var authStore
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.weatherStore) private var weatherStore
    @Environment(\.homeCardsStore) private var homeCardsStore
    @Environment(\.recordRunStore) private var recordRunStore

    @State private var showDisconnectAlert = false
    @State private var showDeleteStep1 = false
    @State private var showDeleteStep2 = false
    @State private var showSignOutAlert = false

    var body: some View {
        ZStack {
            HeatmapBackgroundView(userId: authStore.userId ?? "")
            StormOverlayView(condition: weatherStore.activeCondition)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            ScrollView {
                VStack(spacing: Spacing.lg) {
                    connectedAccountsSection
                    trainingPreferencesSection
                    coachingNotificationsSection
                    SettingsWeatherAttributionSection()
                    accountSection
                    #if DEBUG
                    SettingsDebugSection(
                        weatherCardsLocation: Binding(
                            get: { homeCardsStore.debugLocation },
                            set: { homeCardsStore.debugLocation = $0 }
                        )
                    )
                    #endif
                }
                .padding(.horizontal, Spacing.md)
                .padding(.vertical, Spacing.md)
            }
        }
        .navigationBarTitleDisplayMode(.large)
        .task { await settingsStore.loadStravaStatus(apiClient: apiClient) }
        .task { await settingsStore.loadCoachHeartRate(apiClient: apiClient) }
        .onAppear { health.checkPermission() }
        .alert("Disconnect Strava?", isPresented: $showDisconnectAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Disconnect", role: .destructive) {
                Task { await settingsStore.disconnectStrava(apiClient: apiClient) }
            }
        } message: {
            Text("Your run data will remain, but new activities won't sync.")
        }
        .alert("You have a run that hasn't uploaded", isPresented: $showSignOutAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Sign Out", role: .destructive) { settingsStore.signOut(authStore: authStore) }
        } message: {
            Text("It stays on this phone and uploads the next time you sign in.")
        }
        .alert("Delete Account?", isPresented: $showDeleteStep1) {
            Button("Cancel", role: .cancel) {}
            Button("Delete My Account", role: .destructive) { showDeleteStep2 = true }
        } message: {
            Text("This will permanently delete your account, training plan, all run data, and conversation history.")
        }
        .alert("This cannot be undone", isPresented: $showDeleteStep2) {
            Button("Cancel", role: .cancel) {}
            Button("Permanently Delete", role: .destructive) {
                Task {
                    let userId = authStore.userId
                    let success = await settingsStore.executeDeleteAccount(apiClient: apiClient)
                    if success {
                        recordRunStore.uploads.removeAll(for: userId)
                        health.removeWaiting(for: userId)
                        settingsStore.signOut(authStore: authStore)
                    }
                }
            }
        } message: {
            Text("All data will be permanently removed from our servers.")
        }
    }

    // MARK: - Sections

    private var health: HealthExport { recordRunStore.health }

    private var connectedAccountsSection: some View {
        SettingsConnectedAccountsSection(
            stravaState: settingsStore.stravaState,
            onConnect: { Task { await connectStrava() } },
            onReconnect: { Task { await connectStrava() } },
            onDisconnect: { showDisconnectAlert = true },
            onRetry: { Task { await settingsStore.loadStravaStatus(apiClient: apiClient) } },
            health: health.shownChoice,
            onChangeHealth: { isOn in Task { await health.setOn(isOn) } }
        )
    }

    private var trainingPreferencesSection: some View {
        SettingsTrainingPreferencesSection(
            unitSystem: Binding(
                get: { settingsStore.unitSystem },
                set: { newValue in
                    Task { await settingsStore.setUnitSystem(newValue, apiClient: apiClient) }
                }
            ),
            reflectionReminders: Binding(
                get: { settingsStore.reflectionReminders },
                set: { settingsStore.reflectionReminders = $0 }
            ),
            planUpdateAlerts: Binding(
                get: { settingsStore.planUpdateAlerts },
                set: { settingsStore.planUpdateAlerts = $0 }
            ),
            appTheme: Binding(
                get: { settingsStore.appTheme },
                set: { settingsStore.appTheme = $0 }
            ),
            estimatesCalories: Binding(
                get: { settingsStore.estimatesCalories },
                set: { settingsStore.estimatesCalories = $0 }
            ),
            weightKg: Binding(
                get: { settingsStore.weightKg },
                set: { settingsStore.weightKg = $0 }
            ),
            readHealthWeight: health.readWeight,
            coachReadsHeartRate: coachReadsHeartRate,
            coachHeartRateFailed: settingsStore.coachHeartRateFailed,
            onSetCoachHeartRate: { allowed in
                Task { await settingsStore.setCoachHeartRate(allowed, apiClient: apiClient) }
            },
            weatherPreview: Binding(
                get: { weatherStore.debugCondition },
                set: { weatherStore.debugCondition = $0 }
            )
        )
    }

    private var coachReadsHeartRate: Bool? {
        switch settingsStore.coachHeartRate {
        case .allowed:            return true
        case .refused:            return false
        case .unknown, .notAsked: return nil
        }
    }

    private var accountSection: some View {
        SettingsAccountSection(
            isSigningOut: false,
            deleteState: settingsStore.deleteState,
            onSignOut: {
                let waiting = recordRunStore.uploads.runs(for: authStore.userId)
                if waiting.contains(where: { $0.rejection == nil }) {
                    showSignOutAlert = true
                } else {
                    settingsStore.signOut(authStore: authStore)
                }
            },
            onDeleteAccount: { showDeleteStep1 = true }
        )
    }

    private var coachingNotificationsSection: some View {
        SettingsCoachingNotificationsSection(
            proactiveEnabled: Binding(
                get: { settingsStore.proactiveEnabled },
                set: { enabled in
                    Task { await settingsStore.setProactiveEnabled(enabled, apiClient: apiClient) }
                }
            ),
            trainingMilestoneEnabled: Binding(
                get: { settingsStore.proactiveTrainingMilestone },
                set: { enabled in
                    Task { await settingsStore.setProactiveTrainingMilestone(enabled, apiClient: apiClient) }
                }
            ),
            trainingConcernEnabled: Binding(
                get: { settingsStore.proactiveTrainingConcern },
                set: { enabled in
                    Task { await settingsStore.setProactiveTrainingConcern(enabled, apiClient: apiClient) }
                }
            ),
            upcomingEventEnabled: Binding(
                get: { settingsStore.proactiveUpcomingEvent },
                set: { enabled in
                    Task { await settingsStore.setProactiveUpcomingEvent(enabled, apiClient: apiClient) }
                }
            ),
            reengagementEnabled: Binding(
                get: { settingsStore.proactiveReengagement },
                set: { enabled in
                    Task { await settingsStore.setProactiveReengagement(enabled, apiClient: apiClient) }
                }
            ),
            planFollowupEnabled: Binding(
                get: { settingsStore.proactivePlanFollowup },
                set: { enabled in
                    Task { await settingsStore.setProactivePlanFollowup(enabled, apiClient: apiClient) }
                }
            ),
            quietHoursEnabled: Binding(
                get: { settingsStore.proactiveQuietHoursEnabled },
                set: { enabled in
                    Task { await settingsStore.setProactiveQuietHoursEnabled(enabled, apiClient: apiClient) }
                }
            ),
            quietHoursStart: Binding(
                get: { settingsStore.proactiveQuietHoursStart },
                set: { start in
                    Task { await settingsStore.setProactiveQuietHoursStart(start, apiClient: apiClient) }
                }
            ),
            quietHoursEnd: Binding(
                get: { settingsStore.proactiveQuietHoursEnd },
                set: { end in
                    Task { await settingsStore.setProactiveQuietHoursEnd(end, apiClient: apiClient) }
                }
            ),
            timezone: settingsStore.proactiveTimezone,
            syncError: settingsStore.proactiveSyncError
        )
    }

    // MARK: - OAuth

    private func connectStrava() async {
        settingsStore.setConnecting()
        guard let code = await StravaOAuthHelper.authenticate(uploads: settingsStore.uploadsToStrava) else {
            await settingsStore.loadStravaStatus(apiClient: apiClient)
            return
        }
        await settingsStore.exchangeStravaCode(code, apiClient: apiClient)
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        SettingsScreen()
    }
}
