//
//  RaceResultEntry.swift
//  Stridewell
//
//  Sheets for recording a race result the server could not detect: pick the
//  race from recent runs, or type in the finish time.
//

import SwiftUI

// MARK: - Link A Run

struct LinkRunSheet: View {
    /// Race day as YYYY-MM-DD; runs around it are listed first.
    let raceDate: String?
    /// Records the run as the race. Returns an error message, or nil on success.
    let submit: (Run) async -> String?

    @Environment(\.apiClient) private var apiClient
    @Environment(\.dismiss) private var dismiss

    @State private var state: LoadableState<RunGroups> = .loading
    @State private var selectedId: String? = nil
    @State private var errorMessage: String? = nil
    @State private var isSubmitting = false
    @State private var retryTrigger = false

    var body: some View {
        NavigationStack {
            Group {
                switch state {
                case .loading:
                    LoadingStateView(message: "Loading your runs...")
                case .empty:
                    EmptyStateView(title: "No runs yet",
                                   subtitle: "Runs you sync show up here. You can enter your finish time instead.")
                case .error(let message):
                    ErrorStateView(message: message) { retryTrigger.toggle() }
                case .loaded(let groups):
                    LinkRunList(groups: groups, selectedId: $selectedId, errorMessage: errorMessage)
                }
            }
            .navigationTitle("Link a run")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Button("Link run", systemImage: "checkmark") { Task { await confirm() } }
                            .buttonStyle(.borderedProminent)
                            .disabled(selectedRun == nil)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isSubmitting)
        .task(id: retryTrigger) { await load() }
    }

    private var selectedRun: Run? {
        guard case .loaded(let groups) = state, let selectedId else { return nil }
        return (groups.nearRace + groups.other).first { $0.id == selectedId }
    }

    private func load() async {
        state = .loading
        switch await apiClient.recentRuns(limit: 30) {
        case .success(let response):
            let groups = RunGroups(runs: response.runs, raceDate: raceDate)
            state = groups.isEmpty ? .empty : .loaded(groups)
            selectedId = groups.nearRace.count == 1 ? groups.nearRace.first?.id : nil
        case .failure(_, let message):
            state = .error(message)
        }
    }

    private func confirm() async {
        guard let run = selectedRun else { return }
        isSubmitting = true
        errorMessage = await submit(run)
        isSubmitting = false
        if errorMessage == nil { dismiss() }
    }
}

/// Recent runs split into those around race day and the rest.
struct RunGroups: Equatable {
    let nearRace: [Run]
    let other: [Run]

    var isEmpty: Bool { nearRace.isEmpty && other.isEmpty }

    /// Runs within `window` days of race day, closest first; the others keep their order.
    init(runs: [Run], raceDate: String?, window: Int = 3) {
        guard let raceDate, let race = DateUtils.parse(raceDate) else {
            nearRace = []
            other = runs
            return
        }
        func daysFromRace(_ run: Run) -> Int? {
            guard let start = DateUtils.parseISO8601(run.start_time),
                  let day = DateUtils.parse(DateUtils.format(start)) else { return nil }
            return Calendar.current.dateComponents([.day], from: race, to: day).day.map(abs)
        }
        let near = runs
            .compactMap { run in daysFromRace(run).flatMap { $0 <= window ? (run, $0) : nil } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
        let nearIds = Set(near.map(\.id))
        nearRace = near
        other = runs.filter { !nearIds.contains($0.id) }
    }

    static func == (lhs: RunGroups, rhs: RunGroups) -> Bool {
        lhs.nearRace.map(\.id) == rhs.nearRace.map(\.id) && lhs.other.map(\.id) == rhs.other.map(\.id)
    }
}

/// Selectable list of runs, grouped by distance from race day.
struct LinkRunList: View {
    let groups: RunGroups
    @Binding var selectedId: String?
    var errorMessage: String? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                if let errorMessage {
                    RaceResultError(message: errorMessage)
                }
                section("Around race day", runs: groups.nearRace)
                section(groups.nearRace.isEmpty ? "Recent runs" : "Other recent runs", runs: groups.other)
            }
            .padding(Spacing.md)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    @ViewBuilder
    private func section(_ title: String, runs: [Run]) -> some View {
        if !runs.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(title)
                    .font(.sectionTitle)
                ForEach(runs) { run in
                    let isSelected = run.id == selectedId
                    Button {
                        selectedId = isSelected ? nil : run.id
                    } label: {
                        ActivityCard(run: run.timedAsRace)
                            .overlay {
                                RoundedRectangle(cornerRadius: CornerRadius.md)
                                    .strokeBorder(AppColor.accent, lineWidth: isSelected ? 2 : 0)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: - Finish Time

struct FinishTimeSheet: View {
    /// Records the finish time in seconds. Returns an error message, or nil on success.
    let submit: (Int) async -> String?

    @Environment(\.dismiss) private var dismiss

    @State private var hours: Int
    @State private var minutes: Int
    @State private var seconds: Int
    @State private var errorMessage: String? = nil
    @State private var isSubmitting = false

    /// Starts the wheels at the goal time when there is one.
    init(goalTimeSeconds: Int?, submit: @escaping (Int) async -> String?) {
        self.submit = submit
        let start = goalTimeSeconds ?? 0
        _hours = State(initialValue: start / 3600)
        _minutes = State(initialValue: (start % 3600) / 60)
        _seconds = State(initialValue: start % 60)
    }

    private var totalSeconds: Int { hours * 3600 + minutes * 60 + seconds }
    private var isValid: Bool { RaceResultRequest.finishTimeRange.contains(totalSeconds) }

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.md) {
                Text("Your official finish time")
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(AppColor.textSecondary)

                HStack(spacing: 0) {
                    wheel($hours, range: 0..<48, unit: "h")
                    wheel($minutes, range: 0..<60, unit: "min")
                    wheel($seconds, range: 0..<60, unit: "s")
                }
                .frame(height: 180)

                if let errorMessage {
                    RaceResultError(message: errorMessage)
                }
            }
            .padding(Spacing.md)
            .navigationTitle("Enter finish time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Button("Save", systemImage: "checkmark") { Task { await confirm() } }
                            .buttonStyle(.borderedProminent)
                            .disabled(!isValid)
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled(isSubmitting)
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

    private func confirm() async {
        isSubmitting = true
        errorMessage = await submit(totalSeconds)
        isSubmitting = false
        if errorMessage == nil { dismiss() }
    }
}

// MARK: - Error

/// A failed save, shown above the entry it belongs to.
private struct RaceResultError: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(AppColor.destructive)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Previews

#if DEBUG
private extension Run {
    static func sample(id: String, start: String, miles: Double, minutes: Int, title: String) -> Run {
        Run(id: id, provider: "strava", sport_type: "Run", title: title, start_time: start,
            distance_m: miles * 1609.344, duration_s: minutes * 60,
            avg_pace_s_per_km: Double(minutes * 60) / (miles * 1.609344),
            elevation_gain_m: 42, route: nil)
    }

    static let previewRuns: [Run] = [
        .sample(id: "r1", start: "2026-03-09T15:10:00Z", miles: 3.1, minutes: 31, title: "Shakeout"),
        .sample(id: "r2", start: "2026-03-07T15:02:00Z", miles: 13.2, minutes: 96, title: "Lake Sammamish Half"),
        .sample(id: "r3", start: "2026-03-05T14:30:00Z", miles: 4.0, minutes: 38, title: "Easy run"),
        .sample(id: "r4", start: "2026-02-28T16:00:00Z", miles: 8.0, minutes: 74, title: "Long run"),
    ]
}

#Preview("Link a run, imperial") {
    @Previewable @State var selectedId: String? = "r2"
    LinkRunList(groups: RunGroups(runs: Run.previewRuns, raceDate: "2026-03-07"), selectedId: $selectedId)
        .environment(\.settingsStore, .preview(.imperial))
}

#Preview("Link a run, no race date, metric") {
    @Previewable @State var selectedId: String? = nil
    LinkRunList(groups: RunGroups(runs: Run.previewRuns, raceDate: nil), selectedId: $selectedId,
                errorMessage: "We couldn't find that run. Pick another one.")
        .environment(\.settingsStore, .preview(.metric))
}

#Preview("Finish time") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            FinishTimeSheet(goalTimeSeconds: 6000) { _ in nil }
        }
}
#endif
