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
    @Entry var authStore: AuthStore = __countDefault(AuthStore())
    @Entry var apiClient: APIClient = __countDefault(APIClient(tokenProvider: { nil }, onUnauthorized: {}))
    @Entry var onboardingStore: OnboardingStore = __countDefault(OnboardingStore())
    @Entry var onboardingCoordinator: OnboardingCoordinator = __countDefault(OnboardingCoordinator())
    @Entry var planStore: PlanStore = __countDefault(PlanStore())
    @Entry var chatStore: ChatStore = __countDefault(ChatStore())
    @Entry var settingsStore: SettingsStore = __countDefault(SettingsStore())
    @Entry var notificationStore: NotificationStore = __countDefault(NotificationStore())
    @Entry var locationStore: LocationStore = __countDefault(LocationStore())
    @Entry var heatmapViewModel: HeatmapViewModel? = nil
    @Entry var weatherStore: WeatherStore = __countDefault(WeatherStore())
    @Entry var activitiesStore: ActivitiesStore = __countDefault(ActivitiesStore())
    @Entry var activitySummaryStore: ActivitySummaryStore = __countDefault(ActivitySummaryStore())
    @Entry var activityStore: ActivityStore = __countDefault(ActivityStore())
    @Entry var connectivityStore: ConnectivityStore = __countDefault(ConnectivityStore())
    @Entry var homeCardsStore: HomeCardsStore = __countDefault(HomeCardsStore())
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
        apiClient = client
        heatmapViewModel = HeatmapViewModel(apiClient: client)
    }

    var body: some Scene {
        WindowGroup {
            RootView(authStore: authStore, onboardingStore: onboardingStore)
                .task {
                    // Every user-scoped store is torn down here so the explicit
                    // sign-out and the unrecoverable-401 path behave identically.
                    authStore.onSignedOut = { previousUserId in
                        chatStore.reset()
                        planStore.reset()
                        onboardingStore.reset()
                        activityStore.reset()
                        activitiesStore.reset()
                        activitySummaryStore.reset()
                        homeCardsStore.reset()
                        if let previousUserId {
                            HeatmapCache().clearAll(userId: previousUserId)
                        }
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
                    }
                }
                .onChange(of: authStore.isAuthenticated) { _, isAuthenticated in
                    // Re-register the cached APNs token right after a login — the
                    // delegate callback that first delivered it won't fire again.
                    if isAuthenticated { registerCachedDeviceToken() }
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

func __countDefault<T>(_ v: T) -> T { FileHandle.standardError.write(Data("DEFAULT \(T.self)\n".utf8)); return v }
