//
//  NotificationStore.swift
//  Stridewell
//

import UIKit
import UserNotifications
import Observation

@Observable
final class NotificationStore {

    // MARK: - Deep Link

    enum DeepLink: String {
        case planChange  = "plan_change"
        case home        = "home"
        case chat        = "chat"
        case planReveal  = "plan_reveal"
        case reflection  = "reflection_reminder"
        case goalRecap   = "goal_recap"
        case nextPlan    = "next_plan"
    }

    var pendingDeepLink: DeepLink? = nil

    /// Cycle whose recap a tapped "recap ready" push opens. HomeScreen consumes it.
    var pendingRecapCycleId: String? = nil

    /// Build a tapped "next plan ready" push points at. Empty when the push
    /// carried no request id. MainContainerView consumes it.
    var pendingNextPlanRequestId: String? = nil

    /// Queues the screen a tapped push asks for. `payload` is the push's userInfo,
    /// which carries the ids a deep link needs, such as `cycle_id`.
    func receive(deepLink raw: String, payload: [AnyHashable: Any]?) {
        guard let deepLink = DeepLink(rawValue: raw) else { return }
        if deepLink == .goalRecap, let cycleId = payload?["cycle_id"] as? String, !cycleId.isEmpty {
            pendingRecapCycleId = cycleId
        }
        if deepLink == .nextPlan {
            pendingNextPlanRequestId = payload?["request_id"] as? String ?? ""
        }
        pendingDeepLink = deepLink
    }

    // MARK: - Permission

    /// Requests APNs permission if not yet determined.
    /// If already authorized, calls registerForRemoteNotifications() to ensure a fresh
    /// token is delivered on every launch (token rotation is automatic on iOS).
    func requestPermission() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        switch settings.authorizationStatus {
        case .notDetermined:
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            if granted {
                UIApplication.shared.registerForRemoteNotifications()
            }
        case .authorized, .provisional, .ephemeral:
            // Re-register on each launch so the backend always has the latest token
            UIApplication.shared.registerForRemoteNotifications()
        case .denied:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Actions

    func clearDeepLink() {
        pendingDeepLink = nil
    }
}
