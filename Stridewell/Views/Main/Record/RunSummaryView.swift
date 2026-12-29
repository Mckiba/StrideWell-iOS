//
//  RunSummaryView.swift
//  Stridewell
//
//  A finished run before it is saved: the route, totals, how it compares with
//  the plan, and splits.
//

import SwiftUI

struct RunSummaryView: View {

    @Environment(\.recordRunStore) private var store
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.apiClient) private var apiClient

    @AppStorage("Record.mapLook") private var look = RunMapLook.standard
    @State private var camera = RunMapCamera(logo: CGPoint(x: 14, y: 64))
    @State private var asksForWeight = false

    /// Gets whether the run also goes to Strava.
    let onSave: (Bool) -> Void

    private var recorder: RunRecorder { store.recorder }
    private var hasRoute: Bool { recorder.path.contains { $0.count > 1 } }

    var body: some View {
        if let session = recorder.session, let tracker = recorder.tracker {
            RunSummaryContent(
                session: session,
                metrics: recorder.metrics,
                laps: tracker.laps,
                hasRoute: hasRoute,
                weightKg: settingsStore.calorieWeightKg,
                isSaving: store.isSaving,
                saveFailed: store.saveFailed,
                strava: hasRoute ? settingsStore.stravaUploadChoice : nil,
                health: store.health.shownChoice,
                format: RunFormat(unit: settingsStore.unitSystem),
                onShowCalories: showCalories,
                onChangeStrava: changeStrava,
                onChangeHealth: { isOn in Task { await store.health.setOn(isOn) } },
                onSave: { onSave(hasRoute && settingsStore.stravaUploadChoice == .on) },
                onDiscard: { store.discard() }
            ) {
                RunMapView(path: recorder.path, showsPosition: false, look: look, camera: camera)
            }
            .onAppear {
                camera.show(recorder.path, covered: 36)
                store.health.checkPermission()
            }
            .task {
                if settingsStore.uploadsToStrava { await settingsStore.loadStravaStatus(apiClient: apiClient) }
            }
            .sheet(isPresented: $asksForWeight) {
                RunWeightSheet(weightKg: settingsStore.weightKg, unit: settingsStore.unitSystem,
                               readHealth: store.health.readWeight) {
                    settingsStore.weightKg = $0
                    settingsStore.estimatesCalories = true
                }
            }
        }
    }

    private func changeStrava(_ isOn: Bool) {
        Task {
            await settingsStore.setUploadsToStrava(isOn, apiClient: apiClient) {
                await StravaOAuthHelper.authenticate(uploads: true)
            }
        }
    }

    private func showCalories() {
        if settingsStore.weightKg == nil {
            asksForWeight = true
        } else {
            settingsStore.estimatesCalories = true
        }
    }
}

// MARK: - Content

struct RunSummaryContent<MapContent: View>: View {
    let session: RunSession
    let metrics: RunMetrics
    let laps: [RunLap]
    let hasRoute: Bool
    let weightKg: Double?
    let isSaving: Bool
    let saveFailed: Bool
    /// Nil for a run Strava can't take.
    var strava: SettingsStore.StravaUploadChoice?
    /// Nil on a device without Apple Health.
    var health: HealthExport.Choice?
    let format: RunFormat
    var onShowCalories: () -> Void = {}
    var onChangeStrava: (Bool) -> Void = { _ in }
    var onChangeHealth: (Bool) -> Void = { _ in }
    var onSave: () -> Void = {}
    var onDiscard: () -> Void = {}
    @State var asksToDiscard = false
    /// The map has scrolled away and the page runs under the clock.
    @State private var isPastMap = false
    @ViewBuilder var map: MapContent

    var body: some View {
        ScrollView {
            VStack(spacing: -36) {
                if hasRoute {
                    map
                        .frame(height: 380)
                        .clipped()
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Map of the finished route")
                }
                details
                    .background(RecordColor.background, in: UnevenRoundedRectangle(
                        topLeadingRadius: hasRoute ? 36 : 0, topTrailingRadius: hasRoute ? 36 : 0
                    ))
            }
        }
        .ignoresSafeArea(edges: hasRoute ? .top : [])
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 285 } action: { _, isPast in
            withAnimation(.easeInOut(duration: 0.15)) { isPastMap = isPast }
        }
        .overlay(alignment: .top) {
            Color.clear
                .frame(height: 0)
                .background(RecordColor.background, ignoresSafeAreaEdges: .top)
                .opacity(hasRoute && isPastMap ? 1 : 0)
        }
        .background(RecordColor.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
        .overlay {
            if asksToDiscard {
                RunDiscardDialog(metrics: metrics, sport: session.sport, format: format,
                                 onKeep: { ask(false) }, onDiscard: onDiscard)
                    .transition(.opacity)
            }
        }
    }

    private func ask(_ isShown: Bool) {
        withAnimation(.easeInOut(duration: 0.2)) { asksToDiscard = isShown }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title)
                    .font(.sofiaSans(size: 30, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                Text(session.startedAt.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
                     + " at " + session.startedAt.formatted(date: .omitted, time: .shortened))
                    .font(.sofiaSans(size: 17))
                    .foregroundStyle(RecordColor.label)
            }
            totals
            comparison
            if laps.count > 1 { splits }
            Button("Discard") { ask(true) }
                .buttonStyle(RecordTextButtonStyle(color: RecordColor.red))
                .frame(maxWidth: .infinity)
                .disabled(isSaving)
        }
        .foregroundStyle(RecordColor.text)
        .padding(EdgeInsets(top: 30, leading: 24, bottom: 24, trailing: 24))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var saveBar: some View {
        VStack(spacing: 10) {
            if saveFailed {
                Text("Your iPhone couldn't save this \(session.sport.noun). Free up some space, then try again.")
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(RecordColor.red)
                    .multilineTextAlignment(.center)
            }
            Group {
                if let strava { RunStravaSwitch(choice: strava, onChange: onChangeStrava) }
                if let health { RunHealthSwitch(choice: health, onChange: onChangeHealth) }
            }
            .disabled(isSaving)
            .padding(.bottom, 4)
            Button(action: onSave) {
                if isSaving {
                    ProgressView().tint(RecordColor.buttonText)
                } else {
                    Text("Save \(session.sport.noun.capitalized)")
                }
            }
            .buttonStyle(RecordPillStyle())
            .disabled(isSaving || strava == .asking || health == .asking)
            .accessibilityLabel(isSaving ? "Saving" : "Save \(session.sport.noun)")
        }
        .padding(EdgeInsets(top: 12, leading: 24, bottom: 8, trailing: 24))
        .background(RecordColor.background.ignoresSafeArea())
        .overlay(alignment: .top) {
            if strava != nil || health != nil { Rectangle().fill(RecordColor.separator).frame(height: 1) }
        }
    }

    // MARK: - Totals

    private var totals: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .leading), count: 3),
                      alignment: .leading, spacing: 22) {
                ForEach(stats) { stat in
                    VStack(alignment: .leading, spacing: 0) {
                        RunStatValue(stat: stat, size: 25, unitSize: 16)
                        Text(stat.label)
                            .font(.sofiaSans(size: 15))
                            .foregroundStyle(RecordColor.label)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityElement(children: .combine)
                }
            }
            if weightKg == nil {
                Button("Show calories", action: onShowCalories)
                    .buttonStyle(RecordTextButtonStyle())
            }
        }
    }

    private var stats: [RunStat] {
        [
            RunStat(label: "Distance", value: format.distance(metrics.distance), unit: format.distanceUnit),
            RunStat(label: "Time", value: format.time(metrics.moving)),
            format.averagePace(metrics),
            format.climbed(metrics),
            format.averageHeartRate(metrics),
            format.maxHeartRate(metrics),
            format.cadence(metrics.averageCadence),
            format.calories(metrics, weightKg: weightKg)
        ].compactMap { $0 }
    }

    // MARK: - Plan

    @ViewBuilder
    private var comparison: some View {
        if let workout = session.workout {
            section("Against your plan") {
                verdict(format.verdict(workout, metrics))
                RunTable(header: ["", "Plan", "You"], rows: planRows(workout), boldColumn: 2)
            }
        } else if let goal = session.goal {
            section("Your goal") { verdict(format.verdict(goal, metrics)) }
        }
    }

    private func verdict(_ verdict: (isDone: Bool, text: String)) -> some View {
        HStack(spacing: 12) {
            if verdict.isDone {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RecordColor.blue, in: Circle())
                    .accessibilityHidden(true)
            }
            Text(verdict.text)
                .font(.sofiaSans(size: 18))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func planRows(_ workout: RunWorkout) -> [[String]] {
        var rows: [[String]] = []
        if let distance = workout.distance, distance > 0 {
            rows.append(["Distance", "\(format.distanceShort(distance)) \(format.distanceUnit)",
                         "\(format.distance(metrics.distance)) \(format.distanceUnit)"])
        }
        if let range = workout.paceRange {
            rows.append(["Pace", format.paceRangeShort(range), format.pace(metrics.averagePace)])
        }
        if let duration = workout.duration, duration > 0 {
            rows.append(["Time", format.time(duration), format.time(metrics.moving)])
        }
        return rows
    }

    // MARK: - Splits

    private var splits: some View {
        let showsClimb = laps.contains { $0.gain != nil }
        let showsHeartRate = laps.contains { $0.averageHeartRate != nil }
        return section("Splits") {
            RunTable(
                header: [format.lapName, "Pace"] + (showsClimb ? ["Elev"] : []) + (showsHeartRate ? ["HR"] : []),
                rows: laps.enumerated().map { index, lap in
                    let isWhole = lap.distance >= session.lapLength * 0.99
                    let name = isWhole ? "\(index + 1)" : format.distance(lap.distance)
                    let climb = lap.gain.map { gain in
                        let net = gain - (lap.loss ?? 0)
                        let number = format.climb(abs(net))
                        return "\(number == "0" ? "" : net < 0 ? "-" : "+")\(number) \(format.climbUnit)"
                    }
                    return [name, format.pace(lap.pace)] + (showsClimb ? [climb ?? RunFormat.missing] : [])
                        + (showsHeartRate ? [lap.averageHeartRate.map(String.init) ?? RunFormat.missing] : [])
                },
                boldColumn: 1
            )
        }
    }

    private func section<Body: View>(_ title: String, @ViewBuilder content: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.sofiaSans(size: 20, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

// MARK: - Table

private struct RunTable: View {
    let header: [String]
    let rows: [[String]]
    let boldColumn: Int

    var body: some View {
        VStack(spacing: 0) {
            line(header, isHeader: true)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                line(row, isHeader: false)
            }
        }
    }

    private func line(_ cells: [String], isHeader: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(cells.enumerated()), id: \.offset) { column, text in
                Text(text)
                    .font(isHeader
                          ? .sofiaSans(size: 15, weight: .medium)
                          : .sofiaSans(size: 17, weight: column == boldColumn ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(isHeader ? RecordColor.label : RecordColor.text)
                    .frame(maxWidth: .infinity, alignment: column == 0 ? .leading : .trailing)
            }
        }
        .padding(.vertical, isHeader ? 6 : 11)
        .overlay(alignment: .bottom) {
            Rectangle().fill(isHeader ? RecordColor.line : RecordColor.separator).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

#if DEBUG
private func summaryPreview(session: RunSession = .sample, hasRoute: Bool = true, weightKg: Double? = 70,
                            saveFailed: Bool = false, strava: SettingsStore.StravaUploadChoice? = .off,
                            health: HealthExport.Choice? = .off) -> some View {
    let tracker = RunTracker.sample
    return RunSummaryContent(
        session: session, metrics: tracker.metrics(at: 3265), laps: tracker.laps, hasRoute: hasRoute,
        weightKg: weightKg, isSaving: false, saveFailed: saveFailed, strava: strava, health: health,
        format: RunFormat(unit: .imperial)
    ) {
        Color(hex: "#22304D")
    }
}

#Preview("From a workout") { summaryPreview() }
#Preview("Strava refused") { summaryPreview(strava: .refused, health: .on) }
#Preview("Health refused") { summaryPreview(strava: .on, health: .refused) }
#Preview("No route or calories") { summaryPreview(hasRoute: false, weightKg: nil, saveFailed: true, strava: nil) }
#Preview("With a goal") {
    summaryPreview(session: RunSession(
        id: UUID(), userId: "user_1", startedAt: Date(), timezone: "UTC", sport: .walk, workout: nil,
        goal: RunGoal(kind: .distance, value: 11_265), lapLength: 1609.344
    ))
}
#endif
