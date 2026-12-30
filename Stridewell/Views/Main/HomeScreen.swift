//
//  HomeScreen.swift
//  Stridewell
//
//  Dashboard — today's workout, plan change detection,
//  reflection prompt, and recent activities.
//

import SwiftUI
import UIKit

struct HomeScreen: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.planStore) private var planStore
    @Environment(\.authStore) private var authStore
    @Environment(\.weatherStore) private var weatherStore
    @Environment(\.activityStore) private var activityStore
    @Environment(\.chatStore) private var chatStore
    @Environment(\.connectivityStore) private var connectivityStore
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.locationStore) private var locationStore
    @Environment(\.homeCardsStore) private var homeCardsStore
    @Environment(\.notificationStore) private var notificationStore
    @Environment(\.nextPlanStore) private var nextPlanStore
    @Environment(\.recordRunStore) private var recordRunStore

    @State private var screenState: LoadableState<Void> = .loading
    @State private var retryTrigger = false
    @State private var recentRuns: [Run] = []
    @State private var showReflection = false
    @State private var showPlanChange = false
    @State private var selectedRun: Run? = nil
    @State private var selectedDay: PlanDay? = nil
    @State private var showRecap = false
    @State private var recapCycleId: String? = nil

    var body: some View {
        ZStack(alignment: .center) {
            HeatmapBackgroundView(userId: authStore.userId ?? "")
            StormOverlayView(condition: weatherStore.activeCondition)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            switch screenState {
            case .loading:
                HomeScreenSkeleton()

            case .empty:
                EmptyStateView(
                    title: "No plan yet",
                    subtitle: "Complete onboarding to get your training plan."
                )

            case .error(let message):
                ErrorStateView(message: message) {
                    retryTrigger.toggle()
                }

            // MARK: - Home Content
            case .loaded:
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.xl) {
                        if connectivityStore.isOffline {
                            OfflineBannerView(lastFetchDate: planStore.lastFetched(for: "today"))
                        }
                        goalSection
                        bannerCarousel
                        goalWidgetSection
                        todayWorkoutSection
                        recentActivitiesSection
                    }
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.md)
                }
                .refreshable {
                    await loadData()
                    await homeCardsStore.fetch(
                        apiClient: apiClient,
                        coordinate: locationStore.coordinate,
                        units: settingsStore.unitSystem,
                        force: true
                    )
                }
                .scrollContentBackground(.hidden)
            }
        }
        .task(id: retryTrigger) {
            weatherStore.fetchIfNeeded()
            locationStore.requestLocation()
            await loadData()
            await homeCardsStore.fetch(
                apiClient: apiClient,
                coordinate: locationStore.coordinate,
                units: settingsStore.unitSystem
            )
        }
        .sheet(isPresented: $showReflection) { ReflectionScreen() }
        .sheet(item: $selectedDay, onDismiss: { recordRunStore.openChosenWorkout() }) { day in
            WorkoutDetailSheet(day: day)
        }
        .onChange(of: recordRunStore.uploads.uploadCount) { Task { await loadData() } }
        .fullScreenCover(item: $selectedRun) { run in
            RunDetailScreen(run: run)
        }
        .navigationDestination(isPresented: $showPlanChange) { PlanChangeScreen() }
        .navigationDestination(isPresented: $showRecap) {
            if let recapCycleId { GoalRecapScreen(cycleId: recapCycleId) }
        }
        .onChange(of: notificationStore.pendingRecapCycleId, initial: true) { _, cycleId in
            guard let cycleId else { return }
            notificationStore.pendingRecapCycleId = nil
            openRecap(cycleId)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openReflection)) { _ in
            showReflection = true
        }
        .onChange(of: nextPlanStore.confirmedPlanVersionId) { _, planVersionId in
            // The recap's goal is behind the athlete once the next plan starts.
            if planVersionId != nil { showRecap = false }
        }
    }

    // MARK: - Section 1: Today / Next Workout

    private var todayWorkoutSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let (title, day) = nextDisplayedWorkout {
                Text(title)
                    .font(.sectionTitle)

                ActivityBannerView(
                    title1:   distanceValue(for: day),
                    detail:   cardDate(for: day),
                    title2:   day.workout.label,
                    subtitle: notesLine(for: day) ?? "",
                    image:    Image(day.workout.type.rawValue),
                    onTap: {
                        if (day.status == .completed || day.status == .modified),
                           let run = day.linkedRun {
                            selectedRun = run
                        } else {
                            selectedDay = day
                        }
                    }
                )
            }
        }
    }
    
    // MARK: - Planned-side computed values

    // MARK: - Planned-side helpers

    private func distanceValue(for day: PlanDay) -> String {
        guard let d = day.workout.target_distance_m else { return "-" }
        return FormatUtils.distance(d, unit: settingsStore.unitSystem)
    }

    private func timeValue(for day: PlanDay) -> String {
        guard let dur = day.workout.target_duration_s else { return "-" }
        return FormatUtils.duration(dur)
    }

    private func paceValue(for day: PlanDay) -> String {
        let unit = settingsStore.unitSystem
        if let range = day.workout.target_pace_range {
            return FormatUtils.paceRange(min: range.min_s_per_km, max: range.max_s_per_km, unit: unit)
        }
        guard let p = day.workout.target_pace_s_per_km else { return "-" }
        return FormatUtils.pace(p, unit: unit)
    }

    private func notesLine(for day: PlanDay) -> String? {
        day.workout.notes ?? day.workout.description
    }

    private func cardDate(for day: PlanDay) -> String {
        guard let d = DateUtils.parse(day.date) else { return "" }
        return DateUtils.workoutCardDateFormatter.string(from: d)
    }

    /// Returns the label + day to feature at the top of the home screen.
    /// Shows "Today" if today is a real workout; otherwise finds the next
    /// non-rest day from the current (or cached next) week.
    private var nextDisplayedWorkout: (String, PlanDay)? {
        let todayString = DateUtils.format(Date())

        // Today is a real workout — show it
        if let today = planStore.todayPlanDay,
           today.workout.type != .rest,
           today.workout.type != .recovery {
            return ("Today", today)
        }

        // Rest day or missing today — find next upcoming workout this week
        let thisWeekDays = planStore.currentWeek?.days ?? []
        if let next = thisWeekDays.first(where: {
            $0.date > todayString &&
            $0.workout.type != .rest &&
            $0.workout.type != .recovery
        }) {
            return ("Next Workout", next)
        }

        // Nothing left this week — check next week from cache
        let nextMondayStr = DateUtils.format(DateUtils.nextMonday(from: DateUtils.mondayOfWeek(containing: Date())))
        if let nextWeek = planStore.cachedWeek(for: nextMondayStr),
           let next = nextWeek.days.first(where: {
               $0.workout.type != .rest && $0.workout.type != .recovery
           }) {
            return ("Next Workout", next)
        }

        return nil
    }

    // MARK: - Section 2: Goal Card

    @ViewBuilder
    private var goalSection: some View {
        if let summary = planStore.goalSummary {
            if let completion = summary.recapCompletion {
                GoalCardView(summary: summary)
                    .contentShape(Rectangle())
                    .onTapGesture { openRecap(completion.cycle_id) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Opens your goal recap")
            } else {
                GoalCardView(summary: summary)
            }
        }
    }

    // MARK: - Goal Widget

    @ViewBuilder
    private var goalWidgetSection: some View {
        if let completion = planStore.goalSummary?.widgetCompletion {
            GoalWidgetView(
                completion: completion,
                onOpen: { openRecap(completion.cycle_id) },
                onDismiss: { dismissGoalWidget(cycleId: completion.cycle_id) }
            )
            .transition(.opacity)
        }
    }

    private func openRecap(_ cycleId: String) {
        guard !cycleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        recapCycleId = cycleId
        showRecap = true
    }

    private func dismissGoalWidget(cycleId: String) {
        withAnimation { planStore.markGoalWidgetDismissed() }
        Task { _ = await apiClient.dismissRecap(cycleId: cycleId) }
    }

    // MARK: - Section 3: Banner Carousel
    //
    // SnapCarousel containing all active banners. Plan change and activity
    // banners appear conditionally; the reflection prompt is always the last card.

    private var bannerItems: [BannerItem] {
        var items: [BannerItem] = []

        // Weather cards first (backend already sorts them by priority).
        for card in homeCardsStore.cards {
            items.append(BannerItem(
                id:       "weather-\(card.id)",
                title1:   card.title,
                subtitle: "",
                image:    WeatherCardImage.image(for: card.icon),
                onTap:    { openWeatherCard(card) },
                kind:     .weather,
                title2:   card.subtitle ?? ""
            ))
        }

        if planStore.hasPlanChanged {
            items.append(BannerItem(
                id:       "plan-change",
                title1:   "Let's Review the Plan",
                subtitle: "Your plan has been updated based on your recent runs and reflections",
                image:    Image("bg2"),
                onTap:    { showPlanChange = true },
                onDismiss: { planStore.markPlanChangeSeen() }
            ))
        }

        if activityStore.showActivityBanner {
            items.append(BannerItem(
                id:       "activity-\(activityStore.lastSyncedRunId ?? "pending")",
                title1:   "Great work out there!",
                subtitle: "Let's talk about that last run",
                image:    Image("bg2"),
                onTap: {
                    chatStore.pendingInitialMessage = "Let's talk about my last run."
                    activityStore.dismissBanner()
                    NotificationCenter.default.post(name: .switchToChat, object: nil)
                },
                onDismiss: { activityStore.dismissBanner() }
            ))
        }

        items.append(BannerItem(
            id:       "reflection",
            title1:   "Time to check in!",
            subtitle: "Let's check in to see how you're doing",
            image:    Image("bg1"),
            onTap:    { showReflection = true }
        ))

        return items
    }

    private var bannerCarousel: some View {
        SnapCarousel(items: bannerItems) { item in
            switch item.kind {
            case .weather:
                WeatherBannerView(
                    title1: item.title1,
                    title2: item.title2 ?? "",
                    image:  item.image,
                    onTap:  item.onTap
                )
            case .standard:
                ActivityBannerView(
                    title2:    item.title1,
                    subtitle:  item.subtitle,
                    image:     item.image,
                    onTap:     item.onTap,
                    onDismiss: item.onDismiss
                )
            }
        }
    }

    /// Alert cards open their provider detail page in the system browser; all
    /// other weather cards are non-interactive (no-op).
    private func openWeatherCard(_ card: HomeCard) {
        guard card.type == "weather_alert",
              let urlString = card.details_url,
              let url = URL(string: urlString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Section 4: Recent Activities

    private var recentActivitiesSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text("Recent Activity")
                    .font(.sectionTitle)
                Spacer()
                Button("View all") {
                    NotificationCenter.default.post(name: .switchToActivities, object: nil)
                }
                .font(.cardCaption)
            }

            if recentRuns.isEmpty {
                CardView {
                    VStack(spacing: Spacing.sm) {
                        Image(systemName: "figure.run")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text("No recent activities")
                            .font(.cardBody)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.md)
                }
            } else {
                VStack(spacing: Spacing.sm) {
                    ForEach(recentRuns) { run in
                        ActivityCard(run: run)
                            .onTapGesture { selectedRun = run }
                    }
                }
            }
        }
    }

    // MARK: - Data Loading

    private func loadData() async {
        if case .loaded = screenState {
            // Already loaded — pull-to-refresh, skip loading spinner
        } else {
            screenState = .loading
        }

        // Fetch today, week, recent runs, and goal summary in parallel
        async let todayResult = apiClient.planToday()
        async let weekResult = apiClient.planWeek(start: currentWeekStart)
        async let runsResult = apiClient.recentRuns()
        async let goalResult = apiClient.goalSummary()

        let today: ApiResult<PlanDay> = await todayResult
        let week: ApiResult<PlanWeekResponse> = await weekResult
        let runs: ApiResult<RecentRunsResponse> = await runsResult
        let goal: ApiResult<GoalSummary> = await goalResult

        switch today {
        case .success(let day):
            planStore.setTodayPlanDay(day)
        case .failure(let status, let message):
            if status == 404 {
                screenState = .empty
                return
            }
            // Serve persistent cache when network is unavailable
            guard planStore.serveCachedTodayOffline() != nil else {
                screenState = .error(message)
                return
            }
            // Cache served — fall through to populate week/runs and show content
        }

        // Week fetch is non-fatal — plan change detection won't work without it
        // but today's workout still shows.
        if case .success(let weekData) = week {
            planStore.setWeekData(weekData)
            // Share the fetch with the Plan tab, which otherwise always misses
            // on its first load. Success branch only — re-caching the offline
            // fallback below would reset its freshness stamp.
            planStore.cacheWeek(weekData)
        } else if week.isOffline {
            let start = DateUtils.mondayString(containing: Date())
            if let cached = planStore.serveCachedWeekOffline(for: start) {
                planStore.setWeekData(cached)
            }
        }

        // Runs fetch is non-fatal — save on success, serve from cache on offline failure
        if case .success(let runsData) = runs {
            recentRuns = runsData.runs
            planStore.setRecentRuns(runsData.runs)
        } else if runs.isOffline && recentRuns.isEmpty {
            recentRuns = planStore.cachedRecentRuns
        }

        // Goal summary is non-fatal — card simply doesn't render on 404 or error
        // On offline, the goal is already loaded from UserDefaults at PlanStore init.
        if case .success(let goalData) = goal {
            planStore.setGoalSummary(goalData)
        }

        screenState = .loaded
    }

    // MARK: - Date Helpers

    private var currentWeekStart: String {
        DateUtils.mondayString(containing: Date())
    }

}
