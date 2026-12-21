//
//  NextPlanStore.swift
//  Stridewell
//
//  The "What's next" flow after a completed goal: records the choice, follows
//  the plan build, reveals the plan and confirms it. One flow at a time, shown
//  full screen above the tabs, so the recap, the Plan tab and the "next plan
//  ready" push all open the same one.
//

import Foundation

@Observable
final class NextPlanStore {

    // MARK: - Flow

    /// What the flow screen shows.
    enum Step: Equatable {
        /// The race goal form.
        case raceGoal
        /// The choice is being sent, or the plan is being built.
        case building
        case failed(message: String, retry: Retry)
        /// The built plan, waiting to be confirmed.
        case reveal
    }

    /// What "Try again" does on a failed build.
    enum Retry: Equatable {
        /// Sends the same choice again.
        case resubmit(NextPlanRequest)
        /// Checks the build again.
        case poll
        /// Back to the race goal form, for a race whose details are gone.
        case raceGoal
        /// Closes the flow so the athlete can choose again.
        case choose

        var title: String {
            switch self {
            case .resubmit, .poll: return "Try again"
            case .raceGoal:        return "Pick your race"
            case .choose:          return "Back"
            }
        }
    }

    enum RevealState {
        case loading
        case loaded(PlanVersionResponse)
        case confirming(PlanVersionResponse)
        case error(String)
    }

    /// Latest known build: drives the resume prompts on the recap and the Plan tab.
    private(set) var status: NextPlanStatus? = nil

    var isPresented = false
    private(set) var step: Step = .building

    /// The race goal form, kept while the flow is closed so a retry can reuse it.
    var raceDraft = RaceGoalDraft()
    /// Client-side check or the server's 400 message, shown on the race form.
    private(set) var raceError: String? = nil
    private(set) var isSubmitting = false

    /// The build the building screen follows. Polling runs while it is set.
    private(set) var pollingRequestId: String? = nil
    private var pollFailures = 0

    /// Identifies the polling the building screen should run, or nil for none.
    /// Changes whenever polling has to start again.
    var pollKey: String? { step == .building ? pollingRequestId : nil }

    private(set) var revealPlanVersionId: String? = nil
    private(set) var reveal: RevealState = .loading
    private(set) var confirmError: String? = nil

    /// Set once a new plan is confirmed. Home and the Plan tab react to it.
    private(set) var confirmedPlanVersionId: String? = nil

    /// The last race or fitness choice sent, for "Try again" after a failed build.
    private var lastRequest: NextPlanRequest? = nil

    // MARK: - Starting

    /// Opens the race goal form.
    func beginRace(prefill: RaceGoalDraft) {
        raceDraft = prefill
        raceError = nil
        step = .raceGoal
        isPresented = true
    }

    /// Sends the race goal form, after checking it.
    func submitRace(apiClient: APIClient, planStore: PlanStore, today: Date = Date()) async {
        if let error = raceDraft.validationError(today: today) {
            raceError = error
            return
        }
        await submit(raceDraft.request, apiClient: apiClient, planStore: planStore)
    }

    /// Starts an 8-week fitness block.
    func beginFitness(apiClient: APIClient, planStore: PlanStore) async {
        step = .building
        isPresented = true
        await submit(.fitness, apiClient: apiClient, planStore: planStore)
    }

    /// Records "Recover and maintain". Returns an error message, or nil on success.
    func recordMaintain(apiClient: APIClient, planStore: PlanStore) async -> String? {
        isSubmitting = true
        defer { isSubmitting = false }
        switch await apiClient.requestNextPlan(.maintain) {
        case .success:
            // A maintain choice replaces a plan that was waiting for confirmation.
            await refreshStatus(apiClient: apiClient)
            return nil
        case .failure(let code, let message):
            if code == 409, let open = await refreshStatus(apiClient: apiClient), open.isOpen {
                return "Your next plan is already being built."
            }
            if code == 409 { await refreshGoalSummary(apiClient: apiClient, planStore: planStore) }
            return Self.errorMessage(status: code, fallback: message)
        }
    }

    /// Opens the flow where the open build stands: the building screen while it
    /// runs, the reveal once it is ready. Returns false when there is none.
    @discardableResult
    func resume() -> Bool {
        guard let status, status.isOpen else { return false }
        follow(status)
        isPresented = true
        return true
    }

    func close() {
        isPresented = false
    }

    // MARK: - Status

    /// Fetches the latest build. A failure keeps what is known.
    @discardableResult
    func refreshStatus(apiClient: APIClient) async -> NextPlanStatus? {
        guard case .success(let latest) = await apiClient.nextPlanStatus() else { return nil }
        status = latest
        return latest
    }

    /// Opens the reveal for a "next plan ready" push. Returns false, and leaves
    /// the flow closed, when that build is no longer waiting for confirmation.
    @discardableResult
    func openFromPush(requestId: String?, apiClient: APIClient) async -> Bool {
        guard let latest = await refreshStatus(apiClient: apiClient), latest.isReady else { return false }
        if let requestId, !requestId.isEmpty, latest.request_id != requestId { return false }
        follow(latest)
        isPresented = true
        return true
    }

    /// Checks the build until it is ready or failed, or the task is cancelled.
    /// `interval` is the first wait and the step it grows by.
    func pollUntilSettled(apiClient: APIClient, planStore: PlanStore, interval: Duration = .seconds(3)) async {
        pollFailures = 0
        if await checkBuild(apiClient: apiClient, planStore: planStore) { return }
        await Polling.exponentialBackoff(initial: interval, max: interval * 5, step: interval) {
            await self.checkBuild(apiClient: apiClient, planStore: planStore)
        }
    }

    /// One status check. Returns true when polling should stop.
    private func checkBuild(apiClient: APIClient, planStore: PlanStore) async -> Bool {
        let result = await apiClient.nextPlanStatus()
        guard !Task.isCancelled, step == .building else { return true }
        switch result {
        case .success(let latest):
            pollFailures = 0
            status = latest
            switch latest.status {
            case "building":
                return false
            case "ready" where latest.plan_version_id != nil:
                follow(latest)
            case "failed":
                step = .failed(message: "We couldn't build your plan. Try again in a moment.",
                               retry: retryForFailedBuild(choice: latest.choice))
            case "confirmed":
                // Confirmed from another device.
                await finishConfirmed(planVersionId: latest.plan_version_id, apiClient: apiClient, planStore: planStore)
            default:
                step = .failed(message: "This plan is no longer available. Choose what's next again.", retry: .choose)
            }
            return true
        case .failure(_, let message):
            pollFailures += 1
            guard pollFailures >= 3 else { return false }
            step = .failed(message: message, retry: .poll)
            return true
        }
    }

    // MARK: - Retry

    func retry(apiClient: APIClient, planStore: PlanStore) async {
        guard case .failed(_, let retry) = step else { return }
        switch retry {
        case .resubmit(let request):
            step = .building
            await submit(request, apiClient: apiClient, planStore: planStore)
        case .poll:
            step = .building
            pollingRequestId = pollingRequestId ?? status?.request_id ?? UUID().uuidString
        case .raceGoal:
            raceError = nil
            step = .raceGoal
        case .choose:
            close()
        }
    }

    // MARK: - Reveal

    func loadReveal(apiClient: APIClient) async {
        guard let planVersionId = revealPlanVersionId else {
            reveal = .error("We couldn't find your new plan. Please try again.")
            return
        }
        reveal = .loading
        switch await apiClient.planVersion(id: planVersionId, weeks: 1) {
        case .success(let plan):
            reveal = .loaded(plan)
        case .failure(_, let message):
            reveal = .error(message)
        }
    }

    /// Starts the revealed plan, refreshes the plan and goal state, and closes the flow.
    func confirm(apiClient: APIClient, planStore: PlanStore) async {
        guard let planVersionId = revealPlanVersionId, case .loaded(let plan) = reveal else { return }
        confirmError = nil
        reveal = .confirming(plan)
        switch await apiClient.confirmNextPlan(planVersionId: planVersionId) {
        case .success(let response):
            await finishConfirmed(planVersionId: response.plan_version_id, apiClient: apiClient, planStore: planStore)
        case .failure(let code, let message):
            reveal = .loaded(plan)
            confirmError = Self.confirmErrorMessage(status: code, fallback: message)
            if [400, 404, 409].contains(code) {
                await refreshStatus(apiClient: apiClient)
                await refreshGoalSummary(apiClient: apiClient, planStore: planStore)
            }
        }
    }

    // MARK: - Reset

    /// Clears everything on sign-out.
    func reset() {
        status = nil
        isPresented = false
        step = .building
        raceDraft = RaceGoalDraft()
        raceError = nil
        isSubmitting = false
        pollingRequestId = nil
        pollFailures = 0
        revealPlanVersionId = nil
        reveal = .loading
        confirmError = nil
        confirmedPlanVersionId = nil
        lastRequest = nil
    }

    // MARK: - Private

    private func submit(_ request: NextPlanRequest, apiClient: APIClient, planStore: PlanStore) async {
        isSubmitting = true
        defer { isSubmitting = false }
        raceError = nil
        lastRequest = request
        // Nothing to follow until the server has the new request.
        pollingRequestId = nil

        switch await apiClient.requestNextPlan(request) {
        case .success(let response):
            let requestId = response.request_id ?? UUID().uuidString
            status = NextPlanStatus(status: "building", request_id: requestId, choice: request.choice)
            pollingRequestId = requestId
            step = .building
        case .failure(let code, let message):
            // 409 while a build runs: follow that build instead of failing.
            if code == 409, let open = await refreshStatus(apiClient: apiClient), open.isOpen {
                follow(open)
                return
            }
            // Otherwise 409 means the athlete already moved on to a new plan.
            if code == 409 { await refreshGoalSummary(apiClient: apiClient, planStore: planStore) }
            let text = Self.errorMessage(status: code, fallback: message)
            if step == .raceGoal {
                raceError = text
            } else {
                let retry: Retry = [0, 503].contains(code) || code >= 500 ? .resubmit(request) : .choose
                step = .failed(message: text, retry: retry)
            }
        }
    }

    /// Shows where a build stands: the building screen or the reveal.
    private func follow(_ latest: NextPlanStatus) {
        if latest.isReady, let planVersionId = latest.plan_version_id {
            if revealPlanVersionId != planVersionId {
                revealPlanVersionId = planVersionId
                reveal = .loading
            }
            confirmError = nil
            pollingRequestId = nil
            step = .reveal
        } else {
            pollingRequestId = latest.request_id ?? UUID().uuidString
            step = .building
        }
    }

    private func retryForFailedBuild(choice: String?) -> Retry {
        if let lastRequest, lastRequest.choice == (choice ?? lastRequest.choice) {
            return .resubmit(lastRequest)
        }
        return choice == NextPlanChoice.race.rawValue ? .raceGoal : .resubmit(.fitness)
    }

    private func finishConfirmed(planVersionId: String?, apiClient: APIClient, planStore: PlanStore) async {
        await refreshPlan(apiClient: apiClient, planStore: planStore)
        if let previous = status {
            status = NextPlanStatus(status: "confirmed", request_id: previous.request_id, choice: previous.choice,
                                    plan_version_id: planVersionId ?? previous.plan_version_id,
                                    cycle_id: previous.cycle_id, created_at: previous.created_at)
        }
        pollingRequestId = nil
        lastRequest = nil
        isPresented = false
        confirmedPlanVersionId = planVersionId ?? revealPlanVersionId ?? UUID().uuidString
    }

    /// Loads the new plan into the shared plan state: this week, today and the
    /// goal summary, which hides the goal widget.
    private func refreshPlan(apiClient: APIClient, planStore: PlanStore) async {
        async let summaryResult = apiClient.goalSummary()
        async let weekResult = apiClient.planWeek(start: DateUtils.mondayString(containing: Date()))
        async let todayResult = apiClient.planToday()
        let summary = await summaryResult
        let week = await weekResult
        let today = await todayResult

        if case .success(let week) = week {
            planStore.setWeekData(week)
            planStore.cacheWeek(week)
        }
        // The athlete reviewed this plan in the reveal, so it is not news.
        planStore.markPlanChangeSeen()
        if case .success(let day) = today { planStore.setTodayPlanDay(day) }
        if case .success(let summary) = summary { planStore.setGoalSummary(summary) }
    }

    private func refreshGoalSummary(apiClient: APIClient, planStore: PlanStore) async {
        if case .success(let summary) = await apiClient.goalSummary() {
            planStore.setGoalSummary(summary)
        }
    }

    static func errorMessage(status: Int, fallback: String) -> String {
        switch status {
        case 400: return fallback
        case 409: return "You've already started your next plan."
        case 503: return "We couldn't start building your plan. Try again in a moment."
        default:  return fallback
        }
    }

    static func confirmErrorMessage(status: Int, fallback: String) -> String {
        switch status {
        case 400, 404, 409: return "This plan can't be started any more."
        default:            return fallback
        }
    }
}
