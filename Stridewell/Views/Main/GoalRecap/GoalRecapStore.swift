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

    /// The result recorded on this screen. The recap keeps its old stats until
    /// it is rebuilt, so the race card shows this in the meantime.
    private(set) var recordedResult: RaceResultResponse? = nil

    /// Bumped by every load and every recorded result. A response is applied
    /// only if nothing newer started while it was in flight, so a slow, older
    /// response can't replace a newer one.
    private var generation = 0

    init(cycleId: String) {
        self.cycleId = cycleId
    }

    var recap: GoalRecap? {
        if case .loaded(let recap) = state { return recap }
        return nil
    }

    /// True while the recap is being built or rebuilt.
    var needsPolling: Bool { recap?.isPending == true }

    /// False for a blank cycle id, which no recap can have.
    private var hasCycle: Bool { !cycleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // MARK: - Loading

    func load(apiClient: APIClient) async {
        guard hasCycle else {
            state = .empty
            return
        }
        generation += 1
        let current = generation
        let result = await apiClient.goalRecap(cycleId: cycleId)
        guard current == generation else { return }

        switch result {
        case .success(let recap):
            state = .loaded(recap)
        case .failure(let status, let message):
            // Keep what is on screen when a refresh fails.
            guard recap == nil else { return }
            state = status == 404 ? .empty : .error(message)
        }
    }

    /// Reloads with back-off until the recap is no longer pending, or the task
    /// is cancelled. `interval` is the first wait and the step it grows by.
    func pollWhilePending(apiClient: APIClient, interval: Duration = .seconds(3)) async {
        await Polling.exponentialBackoff(initial: interval, max: interval * 5, step: interval) {
            await self.load(apiClient: apiClient)
            return !self.needsPolling
        }
    }

    /// Tells the server the recap was opened. A failure is ignored: the next
    /// visit sends it again.
    func markSeen(apiClient: APIClient) async {
        guard hasCycle else { return }
        _ = await apiClient.markRecapSeen(cycleId: cycleId)
    }

    // MARK: - Race Result

    /// Records the race result, then refreshes the goal summary and the recap.
    /// Returns an error message, or nil on success.
    func submit(_ result: RaceResultRequest, apiClient: APIClient, planStore: PlanStore) async -> String? {
        isSubmitting = true
        defer { isSubmitting = false }

        switch await apiClient.recordRaceResult(cycleId: cycleId, result) {
        case .success(let response):
            recordedResult = response
            // Recaps fetched before the save are out of date.
            generation += 1
            await refreshGoalSummary(apiClient: apiClient, planStore: planStore)
            await load(apiClient: apiClient)
            return nil
        case .failure(let status, let message):
            // 409: the result is already in, from another device or a synced run,
            // so Home and the recap are behind.
            if status == 409 {
                await refreshGoalSummary(apiClient: apiClient, planStore: planStore)
                await load(apiClient: apiClient)
            }
            return Self.errorMessage(status: status, fallback: message)
        }
    }

    /// Updates the goal card and widget on Home. A failure keeps what Home has.
    private func refreshGoalSummary(apiClient: APIClient, planStore: PlanStore) async {
        if case .success(let summary) = await apiClient.goalSummary() {
            planStore.setGoalSummary(summary)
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
