//
//  GoalScreen.swift
//  Stridewell
//
//  Captures the training goal. During onboarding, choosing a race reveals an
//  optional distance-and-date row. For a next plan, the same screen takes the
//  race (distance, date, target time and name), or a new date and target time
//  for the race being trained for, and starts building its plan.
//

import SwiftUI

struct GoalScreen: View {

    enum Mode {
        /// The onboarding intake step, answered through the coach chat.
        case onboarding
        /// The race of a next plan, sent to POST /cycles/next.
        case nextRace
    }

    private let mode: Mode

    @Environment(\.apiClient) private var apiClient
    @Environment(\.onboardingStore) private var onboardingStore
    @Environment(\.onboardingCoordinator) private var coordinator

    @State private var model: IntakeChatModel?
    @State private var selectedGoal: String? = nil
    @State private var raceDistanceM: Double = 21097     // default Half
    @State private var raceDate = Date().addingTimeInterval(60 * 60 * 24 * 84) // ~12 weeks out
    @State private var raceHandled = false

    init(previewModel: IntakeChatModel? = nil) {
        mode = .onboarding
        _model = State(initialValue: previewModel)
    }

    init(mode: Mode) {
        self.mode = mode
    }

    private static let goals: [(label: String, value: String, phrase: String)] = [
        ("A race", "race", "to run a race"),
        ("General fitness", "fitness", "general fitness"),
        ("Build a base", "base_building", "to build a base"),
        ("Return to running", "return_to_running", "to return to running"),
    ]

    var body: some View {
        switch mode {
        case .onboarding:
            onboardingBody
        case .nextRace:
            NextRaceForm()
        }
    }

    // MARK: - Onboarding

    private var onboardingBody: some View {
        Group {
            if let model {
                GuidedScreenScaffold(
                    title: "Your Goal. Our Goal",
                    model: model,
                    image: "goal"
                ) {
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: Spacing.sm)],
                                  alignment: .leading, spacing: Spacing.sm) {
                            ForEach(Self.goals, id: \.value) { goal in
                                OnboardingChip(label: goal.label, isSelected: selectedGoal == goal.value) {
                                    selectGoal(goal.value, phrase: goal.phrase)
                                }
                            }
                        }
                        if selectedGoal == "race" { raceDetail }
                    }
                }
                .onChange(of: model.confirmedFields) { _, fields in
                    onboardingStore.applyConfirmedFields(fields)
                    advanceIfReady(fields)
                }
                .onChange(of: model.planBuilding) { _, building in
                    if building { coordinator.advance(using: onboardingStore, planBuilding: true) }
                }
            } else {
                ProgressView().task { setupModel() }
            }
        }
    }

    private var raceDetail: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            RaceGoalFields(distanceM: $raceDistanceM, date: $raceDate)

            HStack(spacing: Spacing.sm) {
                PrimaryButton("Set race", size: .small) { Task { await commitRace() } }
                Button("Skip details") { Task { await skipRaceDetails() } }
                    .font(.cardCaption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func setupModel() {
        guard let conversationId = onboardingStore.conversationId else { return }
        selectedGoal = onboardingStore.partialIntake?.goal_type
        if let d = onboardingStore.partialIntake?.goal_race_distance_m { raceDistanceM = d }
        model = IntakeChatModel(
            api: apiClient,
            conversationId: conversationId,
            screenContext: OnboardingFlow.screenContext(for: .goal)
        )
    }

    private func selectGoal(_ value: String, phrase: String) {
        selectedGoal = value
        // A race waits for the distance/date row and its "Set race" (or "Skip details")
        // before anything is sent, so we don't confirm goal_type until the athlete
        // finishes. Other goals send immediately.
        guard value != "race" else {
            raceHandled = false
            return
        }
        raceHandled = true
        Task {
            await model?.send("My goal is \(phrase).", structured: StructuredFields(goal_type: value))
        }
    }

    /// Send goal_type plus the chosen race distance and date in one turn.
    private func commitRace() async {
        let label = RaceGoalDraft.standardDistances.first { $0.meters == raceDistanceM }?.label ?? "race"
        let dateString = DateUtils.isoDate.string(from: raceDate)
        raceHandled = true
        await model?.send(
            "My goal is a \(label) on \(dateString).",
            structured: StructuredFields(
                goal_type: "race",
                goal_race_date: dateString,
                goal_race_distance_m: raceDistanceM
            )
        )
    }

    /// Confirm the race goal without the distance/date so the flow can advance.
    private func skipRaceDetails() async {
        raceHandled = true
        await model?.send("My goal is to run a race.", structured: StructuredFields(goal_type: "race"))
    }

    /// Advance once goal_type is confirmed — but for a race, wait until race details
    /// are handled (set or explicitly skipped) so the detail row isn't bypassed.
    private func advanceIfReady(_ fields: [String]) {
        guard OnboardingFlow.isSatisfied(.goal, confirmed: fields) else { return }
        guard raceHandled || selectedGoal != "race" else { return }
        coordinator.advance(using: onboardingStore, planBuilding: model?.planBuilding ?? false)
    }
}

// MARK: - Race Fields

/// Distance and date of a race goal, plus target time and race name when
/// bindings for them are given.
struct RaceGoalFields: View {
    @Binding var distanceM: Double
    @Binding var date: Date
    /// Dates the picker allows. Nil allows any date.
    var dateRange: ClosedRange<Date>? = nil
    var goalTimeS: Binding<Int?>? = nil
    var name: Binding<String>? = nil
    /// Adds a segment for a distance outside the standard ones, such as a
    /// postponed 15K.
    var showsOtherDistance = false
    /// Shown as plain rows when the race itself can't change.
    var fixedDistance: String? = nil
    var fixedName: String? = nil

    @Environment(\.settingsStore) private var settingsStore
    @State private var showGoalTime = false

    /// The standard distances, plus the current one when it is not among them
    /// and `showsOtherDistance` is set.
    private var distances: [(label: String, meters: Double)] {
        var list = RaceGoalDraft.standardDistances
        if showsOtherDistance, !list.contains(where: { $0.meters == distanceM }) {
            list.append((FormatUtils.distance(distanceM, unit: settingsStore.unitSystem), distanceM))
        }
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let fixedName {
                fixedRow("Race", value: fixedName)
            }
            if let fixedDistance {
                fixedRow("Distance", value: fixedDistance)
            } else {
                Picker("Distance", selection: $distanceM) {
                    ForEach(distances, id: \.meters) { Text($0.label).tag($0.meters) }
                }
                .pickerStyle(.segmented)
            }

            if let dateRange {
                DatePicker("Race date", selection: $date, in: dateRange, displayedComponents: .date)
                    .font(.cardBody)
            } else {
                DatePicker("Race date", selection: $date, displayedComponents: .date)
                    .font(.cardBody)
            }

            if let goalTimeS {
                HStack {
                    Text("Target time")
                        .font(.cardBody)
                    Spacer()
                    Button(goalTimeS.wrappedValue.map { FormatUtils.raceTime($0) } ?? "Add") {
                        showGoalTime = true
                    }
                    .font(.cardBody)
                    .buttonStyle(.bordered)
                }
                .sheet(isPresented: $showGoalTime) {
                    GoalTimeSheet(goalTimeS: goalTimeS)
                }
            }

            if let name {
                TextField("Race name (optional)", text: name)
                    .font(.cardBody)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .padding(.vertical, Spacing.sm + 2)
                    .padding(.horizontal, Spacing.sm + Spacing.xs)
                    .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: CornerRadius.sm))
            }
        }
    }

    private func fixedRow(_ label: String, value: String) -> some View {
        LabeledContent(label) {
            Text(value)
                .multilineTextAlignment(.trailing)
        }
        .font(.cardBody)
        .padding(.vertical, Spacing.xs)
    }
}

// MARK: - Goal Time

/// Hours, minutes and seconds wheels for a target finish time.
private struct GoalTimeSheet: View {
    @Binding var goalTimeS: Int?

    @Environment(\.dismiss) private var dismiss
    @State private var hours: Int
    @State private var minutes: Int
    @State private var seconds: Int

    init(goalTimeS: Binding<Int?>) {
        _goalTimeS = goalTimeS
        let start = goalTimeS.wrappedValue ?? 0
        _hours = State(initialValue: start / 3600)
        _minutes = State(initialValue: (start % 3600) / 60)
        _seconds = State(initialValue: start % 60)
    }

    private var total: Int { hours * 3600 + minutes * 60 + seconds }

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.md) {
                Text("The finish time you're aiming for")
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(AppColor.textSecondary)
                HStack(spacing: 0) {
                    wheel($hours, range: 0..<48, unit: "h")
                    wheel($minutes, range: 0..<60, unit: "min")
                    wheel($seconds, range: 0..<60, unit: "s")
                }
                .frame(height: 180)
                if goalTimeS != nil {
                    Button("No target time", role: .destructive) {
                        goalTimeS = nil
                        dismiss()
                    }
                    .font(.sofiaSans(size: 16))
                }
            }
            .padding(Spacing.md)
            .navigationTitle("Target time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        goalTimeS = total
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!RaceGoalDraft.goalTimeRange.contains(total))
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func wheel(_ value: Binding<Int>, range: Range<Int>, unit: String) -> some View {
        HStack(spacing: Spacing.xs) {
            Picker(unit, selection: value) {
                ForEach(range, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            Text(unit)
                .font(.sofiaSans(size: 16, weight: .semibold))
                .foregroundStyle(AppColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

// MARK: - Next Race

/// The race of a next plan, or the race being trained for with a new date or
/// target time. Sends it to POST /cycles/next through the next plan flow.
private struct NextRaceForm: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.planStore) private var planStore
    @Environment(\.nextPlanStore) private var store
    @Environment(\.settingsStore) private var settingsStore

    private var isSameRace: Bool { store.raceDraft.isSameRace }

    private var intro: String {
        isSameRace
            ? "Pick a new date or target time. Your plan is rebuilt from today, and the weeks you have done still count."
            : "Tell your coach about the race. Your next plan builds toward it from the fitness you just earned."
    }

    var body: some View {
        @Bindable var store = store
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                OnboardingBackground(image: "goal")

                VStack(spacing: 0) {
                    Text(isSameRace ? "Your Race" : "Your Next Race")
                        .font(.system(size: 50, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Spacing.lg)
                    Spacer(minLength: 0)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        Text(intro)
                            .font(.cardBody)
                            .foregroundStyle(AppColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        RaceGoalFields(
                            distanceM: $store.raceDraft.distanceM,
                            date: $store.raceDraft.date,
                            dateRange: RaceGoalDraft.dateRange(),
                            goalTimeS: $store.raceDraft.goalTimeS,
                            name: isSameRace ? nil : $store.raceDraft.name,
                            showsOtherDistance: true,
                            fixedDistance: store.raceDraft.isDistanceFixed
                                ? store.raceDraft.distanceName(unit: settingsStore.unitSystem) : nil,
                            fixedName: isSameRace && !NextPlanPresentation.isDistanceLabel(store.raceDraft.name)
                                ? store.raceDraft.name : nil
                        )

                        if let error = store.raceError {
                            Text(error)
                                .font(.cardBody)
                                .foregroundStyle(AppColor.destructive)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        PrimaryButton(title: "Build my plan", isLoading: store.isSubmitting) {
                            Task { await store.submitRace(apiClient: apiClient, planStore: planStore) }
                        }
                        .padding(.top, Spacing.sm)
                    }
                    .padding(.horizontal, Spacing.md)
                    .padding(.top, Spacing.lg)
                    .padding(.bottom, Spacing.lg)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: .infinity)
                .frame(maxHeight: geo.size.height * 0.62)
                .fixedSize(horizontal: false, vertical: true)
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30)
                        .fill(AppColor.surface)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Onboarding") {
    NavigationStack {
        GoalScreen(previewModel: .preview(
            screenContext: "goal",
            coachLine: "What are we training for?"
        ))
    }
    .environment(\.onboardingStore, OnboardingStore.preview())
    .environment(\.onboardingCoordinator, OnboardingCoordinator())
}

#Preview("Next race") {
    let store = NextPlanStore()
    store.beginRace(prefill: NextPlanPresentation.raceDraft(for: .samplePostponed))
    return NavigationStack {
        GoalScreen(mode: .nextRace)
    }
    .environment(\.nextPlanStore, store)
    .environment(\.settingsStore, .preview(.imperial))
}

#Preview("Same race") {
    let store = NextPlanStore()
    if let draft = YourGoalPresentation(summary: .sampleActiveRace, unit: .imperial).sameRaceDraft {
        store.beginRace(prefill: draft)
    }
    return NavigationStack {
        GoalScreen(mode: .nextRace)
    }
    .environment(\.nextPlanStore, store)
    .environment(\.settingsStore, .preview(.imperial))
}

#Preview("Race fields") {
    @Previewable @State var draft = RaceGoalDraft(goalTimeS: 6000, name: "Lake Sammamish Half")
    Form {
        RaceGoalFields(distanceM: $draft.distanceM, date: $draft.date, dateRange: RaceGoalDraft.dateRange(),
                       goalTimeS: $draft.goalTimeS, name: $draft.name, showsOtherDistance: true)
    }
}
#endif
