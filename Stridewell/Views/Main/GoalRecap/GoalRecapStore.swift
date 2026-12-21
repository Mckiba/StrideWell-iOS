//
//  GoalRecapStore.swift
//  Stridewell
//
//  State of one goal recap screen: loads the recap, polls while it is being
//  built and records the race result.
//

import Foundation

@Observable
final class GoalRecapStore {

    let cycleId: String

    private(set) var state: LoadableState<GoalRecap> = .loading
    private(set) var isSubmitting = false
    /// Error from recording "I didn't race", shown as an alert. The sheets show
    /// their own errors inline.
    var alertMessage: String? = nil

    init(cycleId: String) {
        self.cycleId = cycleId
    }

    var recap: GoalRecap? {
        if case .loaded(let recap) = state { return recap }
        return nil
    }

    /// True while the recap is being built or rebuilt.
    var needsPolling: Bool { recap?.isPending == true }

    // MARK: - Loading

    func load(apiClient: APIClient) async {
        switch await apiClient.goalRecap(cycleId: cycleId) {
        case .success(let recap):
            state = .loaded(recap)
        case .failure(let status, let message):
            // Keep what is on screen when a refresh fails.
            guard recap == nil else { return }
            state = status == 404 ? .empty : .error(message)
        }
    }

    /// Reloads with back-off until the recap is no longer pending, or the task is cancelled.
    func pollWhilePending(apiClient: APIClient) async {
        await Polling.exponentialBackoff {
            await self.load(apiClient: apiClient)
            return !self.needsPolling
        }
    }

    // MARK: - Race Result

    /// Records the race result, then refreshes the goal summary and the recap.
    /// Returns an error message, or nil on success.
    func submit(_ result: RaceResultRequest, apiClient: APIClient, planStore: PlanStore) async -> String? {
        isSubmitting = true
        defer { isSubmitting = false }

        switch await apiClient.recordRaceResult(cycleId: cycleId, result) {
        case .success:
            if case .success(let summary) = await apiClient.goalSummary() {
                planStore.setGoalSummary(summary)
            }
            await load(apiClient: apiClient)
            return nil
        case .failure(let status, let message):
            // The result may already be in, from another device or a synced run.
            if status == 409 { await load(apiClient: apiClient) }
            return Self.errorMessage(status: status, fallback: message)
        }
    }

    static func errorMessage(status: Int, fallback: String) -> String {
        switch status {
        case 400: return "That result wasn't accepted. Check it and try again."
        case 404: return "We couldn't find this plan."
        case 409: return "Your race result is already recorded."
        case 422: return "We couldn't find that run. Pick another one."
        default:  return fallback
        }
    }
}
