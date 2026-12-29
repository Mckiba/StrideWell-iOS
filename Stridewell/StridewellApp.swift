//
//  StridewellApp.swift
//  Stridewell
//
//  Created by McKiba Williams on 2/20/26.
//

import SwiftUI
import MapboxMaps

// MARK: - Environment Keys

extension EnvironmentValues {
    @Entry var authStore: AuthStore = EnvironmentDefaults.authStore
    @Entry var apiClient: APIClient = EnvironmentDefaults.apiClient
    @Entry var onboardingStore: OnboardingStore = EnvironmentDefaults.onboardingStore
    @Entry var onboardingCoordinator: OnboardingCoordinator = EnvironmentDefaults.onboardingCoordinator
    @Entry var planStore: PlanStore = EnvironmentDefaults.planStore
    @Entry var chatStore: ChatStore = EnvironmentDefaults.chatStore
    @Entry var settingsStore: SettingsStore = EnvironmentDefaults.settingsStore
    @Entry var notificationStore: NotificationStore = EnvironmentDefaults.notificationStore
    @Entry var locationStore: LocationStore = EnvironmentDefaults.locationStore
    @Entry var heatmapViewModel: HeatmapViewModel? = nil
    @Entry var weatherStore: WeatherStore = EnvironmentDefaults.weatherStore
    @Entry var activitiesStore: ActivitiesStore = EnvironmentDefaults.activitiesStore
    @Entry var activitySummaryStore: ActivitySummaryStore = EnvironmentDefaults.activitySummaryStore
    @Entry var activityStore: ActivityStore = EnvironmentDefaults.activityStore
    @Entry var connectivityStore: ConnectivityStore = EnvironmentDefaults.connectivityStore
    @Entry var homeCardsStore: HomeCardsStore = EnvironmentDefaults.homeCardsStore
    @Entry var nextPlanStore: NextPlanStore = EnvironmentDefaults.nextPlanStore
    @Entry var recordRunStore: RecordRunStore = EnvironmentDefaults.recordRunStore
    @Entry var routesStore: RoutesStore = EnvironmentDefaults.routesStore
}

/// Built once. SwiftUI reads a key's default each time `.environment(_:_:)` sets that key,
/// so a default written as `Store()` would build and discard a store on every update.
private enum EnvironmentDefaults {
    static let authStore = AuthStore()
    static let apiClient = APIClient(tokenProvider: { nil }, onUnauthorized: {})
    static let onboardingStore = OnboardingStore()
    static let onboardingCoordinator = OnboardingCoordinator()
    static let planStore = PlanStore()
    static let chatStore = ChatStore()
    static let settingsStore = SettingsStore()
    static let notificationStore = NotificationStore()
    static let locationStore = LocationStore()
    static let weatherStore = WeatherStore()
    static let activitiesStore = ActivitiesStore()
    static let activitySummaryStore = ActivitySummaryStore()
    static let activityStore = ActivityStore()
    static let connectivityStore = ConnectivityStore()
    static let homeCardsStore = HomeCardsStore()
    static let nextPlanStore = NextPlanStore()
    static let recordRunStore = RecordRunStore(recorder: RunRecorder(sensors: NoSensors(), settings: RecordSettings()), uploads: RunUploadStore())
    static let routesStore = RoutesStore()
}

// MARK: - Password Reset State

/// Carries the Supabase recovery token received via deep link.
/// Passed to ResetPasswordScreen so it can authenticate the update call.
struct PendingReset: Identifiable {
    let id = UUID()
    let accessToken: String
    let userId: String
}

// MARK: - Entry Point

@main
enum AppEntry {
    static func main() {
        #if DEBUG
        // Unit tests run inside the app process. Skip the real UI there: on iOS 26.2,
        // releasing a main-actor store while XCTest waits on an async test aborts.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            UnitTestHostApp.main()
            return
        }
        #endif
        StridewellApp.main()
    }
}

#if DEBUG
/// Empty host for unit tests. Creates no stores and makes no network calls.
private struct UnitTestHostApp: App {
    var body: some Scene {
        WindowGroup { EmptyView() }
    }
}
#endif

// MARK: - App

struct StridewellApp: App {

    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @Environment(\.scenePhase) private var scenePhase

    @State private var authStore: AuthStore
    @State private var onboardingStore = OnboardingStore()
    @State private var planStore = PlanStore()
    @State private var chatStore = ChatStore()
    @State private var settingsStore = SettingsStore()
    @State private var notificationStore = NotificationStore()
    @State private var locationStore = LocationStore()
    @State private var weatherStore = WeatherStore()
    @State private var activitiesStore = ActivitiesStore()
    @State private var activitySummaryStore = ActivitySummaryStore()
    @State private var activityStore = ActivityStore()
    @State private var connectivityStore = ConnectivityStore()
    @State private var homeCardsStore = HomeCardsStore()
    @State private var nextPlanStore = NextPlanStore()
    @State private var recordRunStore: RecordRunStore
    @State private var routesStore = RoutesStore()
    @State private var pendingReset: PendingReset?
    private let apiClient: APIClient
    private let heatmapViewModel: HeatmapViewModel

    init() {
        MapboxOptions.accessToken = Config.mapboxPublicToken

        let store = AuthStore()
        let client = APIClient(
            tokenProvider: { store.token },
            refreshTokenProvider: { store.refreshToken },
            accessTokenExpiryProvider: { store.accessTokenExpiresAt },
            accountProvider: { store.userId },
            onSessionRefreshed: { session in
                store.updateSession(
                    accessToken: session.access_token,
                    refreshToken: session.refresh_token,
                    expiresAt: session.expires_at
                )
            },
            onUnauthorized: { store.handle401() }
        )
        _authStore = State(wrappedValue: store)
        let recorder = RunRecorder(sensors: PhoneSensors(), lockScreen: RunLiveActivity(), voice: PhoneVoice(),
                                   settings: RecordSettings())
        SetRunPaused.action = { await recorder.setPaused($0) }
        _recordRunStore = State(wrappedValue: RecordRunStore(recorder: recorder, uploads: RunUploadStore()))
        apiClient = client
        heatmapViewModel = HeatmapViewModel(apiClient: client)
    }

    var body: some Scene {
        WindowGroup {
            RootView(authStore: authStore, onboardingStore: onboardingStore)
                .task {
                    // Every user-scoped store is torn down here so sign-out, the
                    // unrecoverable-401 path and an account switch behave identically.
                    authStore.onSignedOut = { previousUserId in
                        chatStore.reset()
                        planStore.reset()
                        onboardingStore.reset()
                        activityStore.reset()
                        activitiesStore.reset()
                        activitySummaryStore.reset()
                        homeCardsStore.reset()
                        nextPlanStore.reset()
                        recordRunStore.signedOut()
                        routesStore.reset(userId: previousUserId)
                        settingsStore.forgetAthlete()
                        URLCache.shared.removeAllCachedResponses()
                        if let previousUserId {
                            HeatmapCache().clearAll(userId: previousUserId)
                        }
                        heatmapViewModel.reset()
                    }

                    // Validate the stored JWT and refresh onboarding status on every cold
                    // launch. A 401 triggers onUnauthorized → clears auth → RootView re-routes.
                    guard authStore.isAuthenticated else { return }
                    if case .success(let me) = await apiClient.me() {
                        if me.onboarding_status == .complete || me.onboarding_status == .skipped {
                            onboardingStore.markComplete()
                        }
                    }
                }
                .preferredColorScheme(settingsStore.appTheme.colorScheme)
                .environment(\.authStore, authStore)
                .environment(\.apiClient, apiClient)
                .environment(\.onboardingStore, onboardingStore)
                .environment(\.planStore, planStore)
                .environment(\.chatStore, chatStore)
                .environment(\.settingsStore, settingsStore)
                .environment(\.notificationStore, notificationStore)
                .environment(\.locationStore, locationStore)
                .environment(\.heatmapViewModel, heatmapViewModel)
                .environment(\.weatherStore, weatherStore)
                .environment(\.activitiesStore, activitiesStore)
                .environment(\.activitySummaryStore, activitySummaryStore)
                .environment(\.activityStore, activityStore)
                .environment(\.connectivityStore, connectivityStore)
                .environment(\.homeCardsStore, homeCardsStore)
                .environment(\.nextPlanStore, nextPlanStore)
                .environment(\.recordRunStore, recordRunStore)
                .environment(\.routesStore, routesStore)
                .onReceive(NotificationCenter.default.publisher(for: .apnsTokenReceived)) { notification in
                    guard let token = notification.object as? String,
                          authStore.isAuthenticated else { return }
                    Task { _ = await apiClient.registerDeviceToken(token) }
                }
                .onChange(of: scenePhase) { _, phase in
                    // On foreground, proactively refresh the (possibly just-expired)
                    // session before screens fan out their data requests, and re-assert
                    // the device token so pushes keep flowing.
                    guard phase == .active, authStore.isAuthenticated else { return }
                    Task {
                        await apiClient.ensureFreshSession()
                        registerCachedDeviceToken()
                        await uploadRecordedRuns()
                    }
                }
                .onChange(of: authStore.userId) { _, userId in
                    // Re-register the cached APNs token right after a login — the
                    // delegate callback that first delivered it won't fire again.
                    guard userId != nil else { return }
                    registerCachedDeviceToken()
                    Task { await uploadRecordedRuns() }
                }
                .onChange(of: connectivityStore.isOffline) { _, isOffline in
                    if !isOffline { Task { await uploadRecordedRuns() } }
                }
                .onReceive(NotificationCenter.default.publisher(for: .foregroundPushReceived)) { notification in
                    guard let userInfo = notification.object as? [AnyHashable: Any],
                          let deepLink = userInfo["deep_link"] as? String else { return }
                    if deepLink == "home", let runId = userInfo["run_id"] as? String {
                        let summary = (userInfo["aps"] as? [String: Any])
                            .flatMap { $0["alert"] as? [String: Any] }
                            .flatMap { $0["body"] as? String } ?? ""
                        activityStore.setLastSyncedRun(runId: runId, summary: summary)
                    }
                    if deepLink == "plan_change", let pvId = userInfo["plan_version_id"] as? String {
                        planStore.setCurrentPlanVersionId(pvId)
                    }
                    if deepLink == NotificationStore.DeepLink.nextPlan.rawValue {
                        // The build finished: the recap and Plan tab offer to review it.
                        Task { await nextPlanStore.refreshStatus(apiClient: apiClient) }
                    }
                    if deepLink == NotificationStore.DeepLink.goalRecap.rawValue {
                        // The recap is ready, so the home widget's copy may have changed.
                        Task {
                            if case .success(let summary) = await apiClient.goalSummary() {
                                planStore.setGoalSummary(summary)
                            }
                        }
                    }
                }
                .onOpenURL { url in
                    handleDeepLink(url)
                }
                .fullScreenCover(item: $pendingReset) { pending in
                    ResetPasswordScreen(recovery: pending)
                        .environment(\.authStore, authStore)
                        .environment(\.apiClient, apiClient)
                        .environment(\.onboardingStore, onboardingStore)
                }
        }
    }

    // MARK: - Push Token

    /// Registers the cached APNs token with the backend if the user is signed in.
    /// The upsert is keyed on the token, so repeated calls are idempotent and also
    /// re-point the token at the currently authenticated user.
    private func registerCachedDeviceToken() {
        guard authStore.isAuthenticated, let token = PushTokenStore.cachedToken else { return }
        Task { _ = await apiClient.registerDeviceToken(token) }
    }

    // MARK: - Recorded Runs

    /// Sends runs that are still only on this phone.
    private func uploadRecordedRuns() async {
        guard authStore.isAuthenticated else { return }
        await recordRunStore.uploads.upload(apiClient: apiClient, userId: { authStore.userId })
    }

    // MARK: - Deep Link Handler

    private func handleDeepLink(_ url: URL) {
        // Only handle stridewell://auth/... links
        guard url.scheme == Config.appScheme, url.host == "auth" else { return }

        // The recovery tokens come in the URL fragment: #access_token=...&type=recovery
        let fragment = url.fragment ?? ""
        var params: [String: String] = [:]
        for pair in fragment.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                let key   = String(kv[0])
                let value = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                params[key] = value
            }
        }

        guard params["type"] == "recovery", let accessToken = params["access_token"] else { return }

        // Decode the user ID from the JWT payload (middle base64 segment, "sub" claim)
        let userId = jwtSubject(from: accessToken) ?? ""
        pendingReset = PendingReset(accessToken: accessToken, userId: userId)
    }

    /// Extracts the `sub` claim from a JWT without verifying the signature.
    private func jwtSubject(from token: String) -> String? {
        let segments = token.split(separator: ".")
        guard segments.count >= 2 else { return nil }
        var base64 = String(segments[1])
        // Pad to a multiple of 4
        let remainder = base64.count % 4
        if remainder != 0 { base64 += String(repeating: "=", count: 4 - remainder) }
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sub  = json["sub"] as? String else { return nil }
        return sub
    }
}
