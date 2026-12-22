//
//  PastPlansStore.swift
//  Stridewell
//
//  State of the past plans screen. The list itself is kept in PlanStore, so it
//  shows at once the next time and offline.
//

import Foundation

@Observable
final class PastPlansStore {

    /// Why the last load failed. Only shown when there is no list to show.
    private(set) var errorMessage: String? = nil

    /// What the screen shows for the list the app has.
    func state(plans: [PastPlan]?) -> LoadableState<[PastPlan]> {
        if let plans { return plans.isEmpty ? .empty : .loaded(plans) }
        if let errorMessage { return .error(errorMessage) }
        return .loading
    }

    func load(apiClient: APIClient, planStore: PlanStore) async {
        switch await apiClient.pastPlans() {
        case .success(let response):
            errorMessage = nil
            planStore.setPastPlans(response.cycles)
        case .failure(_, let message):
            guard !Task.isCancelled else { return }
            errorMessage = message
        }
    }

    /// Loads again after an error, from the loading state.
    func retry(apiClient: APIClient, planStore: PlanStore) async {
        errorMessage = nil
        await load(apiClient: apiClient, planStore: planStore)
    }

    /// True while a recap is being built, so its distance is on the way.
    static func needsPolling(_ plans: [PastPlan]?) -> Bool {
        plans?.contains { $0.recap_status == "pending" } == true
    }

    /// Reloads with back-off until every recap is built, or the task is
    /// cancelled. `interval` is the first wait and the step it grows by.
    func pollWhilePending(apiClient: APIClient, planStore: PlanStore, interval: Duration = .seconds(3)) async {
        await Polling.exponentialBackoff(initial: interval, max: interval * 5, step: interval) {
            await self.load(apiClient: apiClient, planStore: planStore)
            return !Self.needsPolling(planStore.pastPlans)
        }
    }
}
