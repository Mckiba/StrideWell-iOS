//
//  PlanScreen.swift
//  Stridewell
//
//  M8: Full training plan with week navigation, day detail sheet,
//  and in-memory caching for instant adjacent-week navigation.
//

import SwiftUI

struct PlanScreen: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.planStore) private var planStore
    @Environment(\.authStore) private var authStore
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.connectivityStore) private var connectivityStore
    @Environment(\.nextPlanStore) private var nextPlanStore
    @Environment(\.recordRunStore) private var recordRunStore

    @State private var screenState: LoadableState<Void> = .loading
    @State private var retryTrigger = false
    @State private var selectedMonday: Date = DateUtils.mondayOfWeek(containing: Date())
    @State private var displayedWeek: PlanWeekResponse? = nil
    @State private var weekRuns: [Run] = []
    @State private var selectedDay: PlanDay? = nil
    @State private var selectedRun: Run? = nil
    @State private var showPlanChange = false
    @State private var nextGoalCycleId: String? = nil
    @State private var showYourGoal = false
    @State private var showPastPlans = false

    var body: some View {
        ZStack {
            HeatmapBackgroundView(userId: authStore.userId ?? "")

            switch screenState {
            case .loading:
                // Keep the chevrons live so an uncached week is not a dead end
                // while its fetch is in flight.
                VStack(spacing: Spacing.md) {
                    weekNavigator
                    PlanScreenSkeleton()
                }
                .padding(.horizontal, Spacing.md)
                .padding(.top, Spacing.md)

            case .empty:
                VStack(spacing: Spacing.md) {
                    weekNavigator
                    Spacer()
                    EmptyStateView(
                        title: "No workouts this week",
                        subtitle: "Your plan doesn't cover this date range."
                    )
                    Spacer()
                }
                .padding(.horizontal, Spacing.md)
                .padding(.top, Spacing.md)

            case .error(let message):
                ErrorStateView(message: message) {
                    retryTrigger.toggle()
                }

            case .loaded:
                planContent
            }
        }
        .navigationBarTitleDisplayMode(.large)
        .task(id: retryTrigger) { await loadWeek(for: selectedMonday) }
        .sheet(item: $selectedDay, onDismiss: { recordRunStore.openChosenWorkout() }) { day in
            WorkoutDetailSheet(day: day)
        }
        .onChange(of: recordRunStore.uploads.uploadCount) {
            Task { await loadWeek(for: selectedMonday, forceRefresh: true) }
        }
        .fullScreenCover(item: $selectedRun) { run in
            RunDetailScreen(run: run)
        }
        .navigationDestination(isPresented: $showPlanChange) { PlanChangeScreen() }
        .navigationDestination(item: $nextGoalCycleId) { cycleId in
            NextGoalScreen(cycleId: cycleId)
        }
        .navigationDestination(isPresented: $showYourGoal) { YourGoalScreen() }
        .navigationDestination(isPresented: $showPastPlans) { PastPlansScreen() }
        .onReceive(NotificationCenter.default.publisher(for: .openPlanChange)) { _ in
            showPlanChange = true
        }
        .task(id: planStore.goalSummary?.cycle_kind) {
            // A next plan can be requested while recovering and during a goal.
            guard planStore.goalSummary?.cycle_kind != nil else { return }
            await nextPlanStore.refreshStatus(apiClient: apiClient)
        }
        .task(id: nextPlanStore.watchKey) {
            await nextPlanStore.watchBuild(apiClient: apiClient, planStore: planStore)
        }
        .onChange(of: nextPlanStore.confirmedPlanVersionId) { _, planVersionId in
            if planVersionId != nil { showReplacedPlan() }
        }
        .onChange(of: nextPlanStore.endedGoalCycleId) { _, cycleId in
            if cycleId != nil { showReplacedPlan() }
        }
    }

    /// Back to this week, where the plan that just replaced the current one starts.
    private func showReplacedPlan() {
        nextGoalCycleId = nil
        showYourGoal = false
        selectedMonday = DateUtils.mondayOfWeek(containing: Date())
        weekRuns = []
        Task { await loadWeek(for: selectedMonday) }
    }

    // MARK: - Plan Content

    private var planContent: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                if connectivityStore.isOffline {
                    OfflineBannerView(
                        lastFetchDate: planStore.lastFetched(for: DateUtils.format(selectedMonday))
                    )
                }
                nextGoalSection
                planChangeBannerSection
                weekNavigator
                WeekOverviewCard(
                    phaseLabel: displayedWeek?.phase_label,
                    days: displayedWeek?.days ?? [],
                    weekRuns: weekRuns,
                    monday: selectedMonday,
                    unit: settingsStore.unitSystem
                )
                weekDaysList
                coachingNotesSection
                weeklySummaryLink
                yourGoalCard
            }
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.md)
        }
        .refreshable {
            async let goal = nextPlanStore.refreshGoalSummary(apiClient: apiClient, planStore: planStore)
            async let status = nextPlanStore.refreshStatus(apiClient: apiClient)
            await loadWeek(for: selectedMonday, forceRefresh: true)
            _ = await (goal, status)
        }
    }

    // MARK: - Next Goal

    /// While recovering after a completed goal: the way into "What's next", or
    /// back to a next plan that is being built or waiting for confirmation.
    @ViewBuilder
    private var nextGoalSection: some View {
        if let summary = planStore.goalSummary, summary.isRecovering {
            let status = nextPlanStore.status
            CardView {
                HStack {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Recovery week")
                            .font(.cardCaption.weight(.semibold))
                            .textCase(.uppercase)
                            .foregroundStyle(.secondary)
                        Text(status?.isReady == true ? "Your next plan is ready"
                             : status?.isBuilding == true ? "Your next plan is being built"
                             : "Choose your next goal")
                            .font(.cardTitle)
                        Text(status?.isReady == true ? "Review it and start training"
                             : status?.isBuilding == true ? "We'll let you know when it's ready"
                             : "A new race, more fitness, or easy running for now")
                            .font(.cardCaption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { openNextGoal(summary) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        }
    }

    private func openNextGoal(_ summary: GoalSummary) {
        if nextPlanStore.resume() { return }
        nextGoalCycleId = summary.completion?.cycle_id ?? summary.cycle_id ?? ""
    }

    // MARK: - Plan Change Banner

    @ViewBuilder
    private var planChangeBannerSection: some View {
        if planStore.hasPlanChanged {
            CardView {
                HStack {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Your plan was updated")
                            .font(.cardTitle)
                        Text("Tap to see what changed")
                            .font(.cardCaption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { showPlanChange = true }
        }
    }

    // MARK: - Week Navigator

    private var weekNavigator: some View {
        HStack {
            Button {
                navigateWeek(direction: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
            }

            Spacer()

            Text(DateUtils.weekRangeLabel(monday: selectedMonday))
                .font(.sectionTitle)

            Spacer()

            Button {
                navigateWeek(direction: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
            }
        }
        .padding(.horizontal, Spacing.sm)
    }

    // MARK: - 7-Day List

    private var weekDaysList: some View {
        let days = displayedWeek?.days ?? []
        let todayString = DateUtils.format(Date())

        return Group {
            if days.isEmpty {
                CardView {
                    Text("No workouts scheduled")
                        .font(.cardBody)
                        .foregroundStyle(.secondary)
                        .padding(Spacing.md)
                        .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: Spacing.sm) {
                    ForEach(days) { day in
                        WorkoutCard(day: day, isToday: day.date == todayString)
                            .onTapGesture {
                                if (day.status == .completed || day.status == .modified),
                                   let run = day.linkedRun {
                                    selectedRun = run
                                } else {
                                    selectedDay = day
                                }
                            }
                    }
                }
            }
        }
    }

    // MARK: - Coaching Notes

    @ViewBuilder
    private var coachingNotesSection: some View {
        if let notes = displayedWeek?.coaching_notes, !notes.isEmpty {
            CardView {
                Text(notes)
                    .font(.cardBody)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Weekly Summary Link

    private var weeklySummaryLink: some View {
        NavigationLink {
            WeeklySummaryScreen(monday: selectedMonday)
        } label: {
            CardView {
                HStack {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Weekly Summary")
                            .font(.cardTitle)
                            .foregroundStyle(.primary)
                        Text("Volume, compliance, long run, quality sessions")
                            .font(.cardCaption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Your Goal

    private var yourGoalCard: some View {
        YourGoalCard(
            goal: planStore.goalSummary
                .flatMap { $0.isGoalActive ? YourGoalPresentation(summary: $0, unit: settingsStore.unitSystem) : nil }
                .map { $0.row(status: nextPlanStore.status) },
            onOpenGoal: {
                // A requested plan opens above the goal, so closing it leaves the
                // way to choose something else or end the goal.
                nextPlanStore.resume()
                showYourGoal = true
            },
            onOpenPastPlans: { showPastPlans = true }
        )
    }

    // MARK: - Week Navigation

    private func navigateWeek(direction: Int) {
        let newMonday = (direction < 0)
            ? DateUtils.previousMonday(from: selectedMonday)
            : DateUtils.nextMonday(from: selectedMonday)
        selectedMonday = newMonday
        weekRuns = []
        Task { await loadWeek(for: newMonday) }
    }

    // MARK: - Data Loading

    /// Renders the cached week immediately so navigation stays instant, then
    /// always revalidates against /plan/week. Without the revalidation a week
    /// prefetched earlier renders forever — stale statuses, stale replan content.
    private func loadWeek(for monday: Date, forceRefresh: Bool = false) async {
        let startDate = DateUtils.format(monday)

        // Fetch synced runs for this week in parallel with the plan data.
        async let runsResult = apiClient.runsForWeek(monday: monday)

        let cached = planStore.cachedWeek(for: startDate)
        if let cached, !forceRefresh {
            displayedWeek = cached
            screenState = cached.days.isEmpty ? .empty : .loaded
        } else if cached == nil {
            // Nothing cached for this week: clear rather than leave the previous
            // week's days rendering under the new date range.
            displayedWeek = nil
            screenState = .loading
        }

        let result = await apiClient.planWeek(start: startDate)

        // Resolve runs fetch alongside plan result
        if case .success(let r) = await runsResult, isCurrent(startDate) {
            weekRuns = r.runs
        }

        // The user may have navigated on while this was in flight.
        guard isCurrent(startDate) else { return }

        switch result {
        case .success(let week):
            planStore.cacheWeek(week)
            displayedWeek = week
            screenState = week.days.isEmpty ? .empty : .loaded
            await prefetchAdjacentWeeks(around: monday)

        case .failure(let status, let message):
            // A failed revalidation must not blank a week already on screen.
            if displayedWeek != nil { return }

            if status == 404 {
                screenState = .empty
            } else if let offline = planStore.serveCachedWeekOffline(for: startDate) {
                // Serve persistent cache when network is unavailable
                displayedWeek = offline
                screenState = offline.days.isEmpty ? .empty : .loaded
            } else {
                screenState = .error(message)
            }
        }
    }

    /// True while `startDate` is still the week the user is looking at. Guards
    /// every write so a slow response cannot clobber a week navigated to since.
    private func isCurrent(_ startDate: String) -> Bool {
        DateUtils.format(selectedMonday) == startDate
    }

    /// Prefetch previous and next week in parallel if not already cached.
    private func prefetchAdjacentWeeks(around monday: Date) async {
        let prevKey = DateUtils.format(DateUtils.previousMonday(from: monday))
        let nextKey = DateUtils.format(DateUtils.nextMonday(from: monday))

        async let prevFetch: Void = prefetchIfNeeded(startDate: prevKey)
        async let nextFetch: Void = prefetchIfNeeded(startDate: nextKey)
        _ = await (prevFetch, nextFetch)
    }

    private func prefetchIfNeeded(startDate: String) async {
        guard planStore.cachedWeek(for: startDate) == nil else { return }
        guard planStore.beginWeekFetch(startDate) else { return }
        defer { planStore.endWeekFetch(startDate) }

        if case .success(let week) = await apiClient.planWeek(start: startDate) {
            planStore.cacheWeek(week)
        }
    }
}
