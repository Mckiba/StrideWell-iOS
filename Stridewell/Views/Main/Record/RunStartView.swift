//
//  RunStartView.swift
//  Stridewell
//
//  Before a run: the map, today's workout, an optional goal, the kind of run
//  and Start. Opened from a workout, the workout is chosen already.
//

import SwiftUI
import UIKit

struct RunStartView: View {

    /// Set when the screen was opened from a workout.
    let workout: RunWorkout?
    var onClose: () -> Void = {}

    @Environment(\.recordRunStore) private var store
    @Environment(\.planStore) private var planStore
    @Environment(\.authStore) private var authStore
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @AppStorage("Record.mapLook") private var look = RunMapLook.standard
    @State private var camera = RunMapCamera(covered: 260)
    @State private var goalKind: RunGoal.Kind?
    @State private var warnsAboutSignal = false
    @State private var asksForMotion = false
    @State private var isVisible = false
    @State private var showsSettings = false
    @State private var picksRoute = false

    private var recorder: RunRecorder { store.recorder }

    /// Today's workout, offered on the Record page.
    private var suggestion: RunWorkout? {
        guard workout == nil else { return nil }
        return RunWorkout(startable: planStore.todayPlanDay ?? planStore.cachedToday, goal: planStore.goalSummary)
    }

    private var chosen: RunWorkout? {
        workout ?? (store.isSuggestionPicked ? suggestion : nil)
    }

    var body: some View {
        Group {
            switch recorder.locationAccess {
            case .notAsked:
                RunLocationAskView { recorder.sensors.askForLocation() }
            case .off:
                RunLocationOffView(onOpenSettings: openSettings, onNotNow: workout == nil ? nil : onClose)
            case .approximate:
                RunPreciseOffView(
                    onTurnOn: { Task { await recorder.askForPreciseLocation() } },
                    onOpenSettings: openSettings
                )
            case .precise:
                if asksForMotion {
                    RunMotionAskView(unit: settingsStore.unitSystem) {
                        Task {
                            await recorder.sensors.askForMotion()
                            asksForMotion = false
                        }
                    }
                } else {
                    start
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if workout != nil, recorder.locationAccess != .precise || asksForMotion { closeButton.padding(14) }
        }
        .onAppear {
            isVisible = true
            asksForMotion = recorder.sensors.shouldAskForMotion
            recorder.startLocating()
        }
        .onDisappear {
            // The Routes page over this one needs the position too.
            guard !picksRoute else { return }
            isVisible = false
            recorder.stopLocating()
        }
        .onChange(of: scenePhase) { _, phase in
            guard isVisible else { return }
            phase == .active ? recorder.startLocating() : recorder.stopLocating()
        }
        .onChange(of: store.isPresented) { _, isPresented in
            // The run's screens closing over this one don't make it appear again.
            guard !isPresented, isVisible, workout == nil else { return }
            recorder.startLocating()
        }
    }

    private var start: some View {
        RunStartContent(
            workout: workout,
            suggestion: suggestion,
            isSuggestionPicked: store.isSuggestionPicked,
            goal: store.goal,
            route: store.route,
            sport: Binding(get: { store.sport }, set: { store.sport = $0 }),
            signal: recorder.signal,
            sensor: recorder.heartRate,
            format: RunFormat(unit: settingsStore.unitSystem),
            camera: camera,
            look: $look,
            onTapSuggestion: { withAnimation(.snappy) { store.isSuggestionPicked.toggle() } },
            onClose: onClose,
            onEditGoal: { goalKind = $0 },
            onClearGoal: { withAnimation(.snappy) { store.goal = nil } },
            onSettings: { showsSettings = true },
            onPickRoute: { picksRoute = true },
            onClearRoute: { withAnimation(.snappy) { store.route = nil } },
            onStart: { recorder.signal.isGoodEnough ? begin() : showSignalWarning(true) }
        ) {
            RunMapView(path: [], route: store.route?.line, look: look, camera: camera)
        }
        .fullScreenCover(isPresented: $picksRoute) {
            RoutesView(workout: chosen, goal: chosen == nil ? store.goal : nil, position: recorder.position) { route in
                withAnimation(.snappy) { store.route = route }
            }
        }
        .overlay {
            if warnsAboutSignal {
                RunWeakSignalView(
                    onWait: { showSignalWarning(false) },
                    onStart: {
                        showSignalWarning(false)
                        begin()
                    }
                )
                .transition(.opacity)
            }
        }
        .onChange(of: recorder.signal) { _, signal in
            if signal.isGoodEnough { showSignalWarning(false) }
        }
        .sheet(item: $goalKind) { kind in
            RunGoalSheet(kind: kind, current: store.goal, unit: settingsStore.unitSystem) { store.goal = $0 }
        }
        .sheet(isPresented: $showsSettings) {
            RunSettingsSheet(
                settings: recorder.settings,
                sensor: recorder.heartRate,
                format: RunFormat(unit: settingsStore.unitSystem),
                showsCalories: settingsStore.calorieWeightKg != nil,
                onSetCues: { recorder.setSpeaksCues($0) }
            )
        }
    }

    private var closeButton: some View {
        Button(action: onClose) { MapCircleLabel(systemImage: "xmark") }
            .accessibilityLabel("Close")
    }

    private func showSignalWarning(_ isShown: Bool) {
        withAnimation(.easeInOut(duration: 0.2)) { warnsAboutSignal = isShown }
    }

    private func begin() {
        guard let userId = authStore.userId else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        store.start(userId: userId, workout: chosen, unit: settingsStore.unitSystem)
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

extension RunGoal.Kind: Identifiable {
    var id: String { rawValue }
}

// MARK: - Content

struct RunStartContent<MapContent: View>: View {
    let workout: RunWorkout?
    let suggestion: RunWorkout?
    let isSuggestionPicked: Bool
    let goal: RunGoal?
    var route: PlannedRoute?
    @Binding var sport: RecordedSport
    let signal: GPSSignal
    var sensor: HeartRateSensor?
    let format: RunFormat
    let camera: RunMapCamera
    @Binding var look: RunMapLook
    var onTapSuggestion: () -> Void = {}
    var onClose: () -> Void = {}
    var onEditGoal: (RunGoal.Kind) -> Void = { _ in }
    var onClearGoal: () -> Void = {}
    var onSettings: () -> Void = {}
    var onPickRoute: () -> Void = {}
    var onClearRoute: () -> Void = {}
    var onStart: () -> Void = {}
    @ViewBuilder var map: MapContent

    @State private var room: CGFloat = 800

    private var showsGoalCard: Bool { workout == nil && !(isSuggestionPicked && suggestion != nil) }

    /// A column of map buttons doesn't fit between the cards on the smallest phones.
    private var mapButtons: AnyLayout {
        room < 640 && route != nil && showsGoalCard
            ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 10))
    }

    var body: some View {
        ZStack {
            map
            VStack(spacing: 14) {
                if workout != nil {
                    HStack {
                        Button(action: onClose) { MapCircleLabel(systemImage: "xmark") }
                            .accessibilityLabel("Close")
                        Spacer()
                    }
                }
                card
                HStack {
                    Spacer()
                    if let sensor, sensor.device != nil { HeartRateChip(bpm: sensor.bpm) }
                    GPSChip(signal: signal)
                }
                .linesUpMapLogo(camera)
                Spacer()
                HStack(alignment: .bottom) {
                    RunCompass(camera: camera)
                    if route != nil { RouteCredit(look: .onMap) }
                    Spacer(minLength: 0)
                    mapButtons {
                        Button(action: onSettings) { MapCircleLabel(systemImage: "slider.horizontal.3") }
                            .accessibilityLabel("Settings")
                        RunMapLookMenu(look: $look)
                        RunRecenterButton(camera: camera)
                    }
                }
                if showsGoalCard {
                    goalCard.transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if let route {
                    routeCard(route).transition(.move(edge: .bottom).combined(with: .opacity))
                }
                startBar
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
        .background { Color.clear.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 } }
        .coordinateSpace(.recordMap)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: - Workout

    @ViewBuilder
    private var card: some View {
        if let workout {
            RunWorkoutCard(workout: workout, caption: "Today's workout", isPicked: true, format: format)
        } else if let suggestion {
            Button(action: onTapSuggestion) {
                RunWorkoutCard(workout: suggestion, caption: "Suggested for today",
                               isPicked: isSuggestionPicked, format: format)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSuggestionPicked ? .isSelected : [])
        }
    }

    // MARK: - Goal

    @ViewBuilder
    private var goalCard: some View {
        if let goal {
            HStack(spacing: 0) {
                Button { onEditGoal(goal.kind) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: goal.kind == .distance ? "point.topleft.down.to.point.bottomright.curvepath" : "clock")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(RecordColor.link)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(goal.kind == .distance ? "Distance goal" : "Time goal")
                                .font(.sofiaSans(size: 14))
                                .foregroundStyle(RecordColor.label)
                            Text(format.goalValue(goal))
                                .font(.sofiaSans(size: 20, weight: .bold))
                                .foregroundStyle(RecordColor.text)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8)
                    .frame(minHeight: 68)
                    .contentShape(Rectangle())
                }
                Button(action: onClearGoal) {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(RecordColor.label)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Clear goal")
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .background(RecordColor.background, in: RoundedRectangle(cornerRadius: 22))
        } else {
            HStack(spacing: 0) {
                goalButton(.distance, "Set distance", "point.topleft.down.to.point.bottomright.curvepath")
                Rectangle().fill(RecordColor.line).frame(width: 1, height: 28)
                goalButton(.time, "Set time", "clock")
            }
            .background(RecordColor.background, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private func goalButton(_ kind: RunGoal.Kind, _ title: String, _ symbol: String) -> some View {
        Button { onEditGoal(kind) } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(RecordColor.link)
                Text(title)
                    .font(.sofiaSans(size: 17, weight: .semibold))
                    .foregroundStyle(RecordColor.text)
            }
            .frame(maxWidth: .infinity, minHeight: 60)
            .contentShape(Rectangle())
        }
    }

    // MARK: - Route

    private func routeCard(_ route: PlannedRoute) -> some View {
        HStack(spacing: 12) {
            Image(systemName: RouteSymbol.route)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(RecordColor.route)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(route.name).font(.sofiaSans(size: 18, weight: .bold)).foregroundStyle(RecordColor.text)
                Text(format.routeSummary(route)).font(.sofiaSans(size: 15)).foregroundStyle(RecordColor.label)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: onClearRoute) {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(RecordColor.label)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Run without this route")
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .frame(minHeight: 68)
        .background(RecordColor.background, in: RoundedRectangle(cornerRadius: 22))
    }

    // MARK: - Start

    private var startBar: some View {
        HStack {
            Menu {
                Picker("Activity", selection: $sport) {
                    ForEach(RecordedSport.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
            } label: {
                RecordCircleLabel(title: sport.label, systemImage: sport.symbol)
                    .frame(maxWidth: .infinity)
            }
            .accessibilityLabel("Activity, \(sport.label)")
            Button(action: onStart) {
                RecordCircleLabel(title: "Start", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            Button(action: onPickRoute) {
                RecordCircleLabel(title: route == nil ? "Add Route" : "Change Route", systemImage: RouteSymbol.route)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 118)
        .background(RecordColor.background, in: RoundedRectangle(cornerRadius: 30))
    }
}

// MARK: - Workout card

struct RunWorkoutCard: View {
    let workout: RunWorkout
    let caption: String
    let isPicked: Bool
    let format: RunFormat

    var body: some View {
        HStack(spacing: 12) {
            Image(workout.type)
                .resizable()
                .scaledToFill()
                .frame(width: 60, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(caption)
                    .font(.sofiaSans(size: 14))
                    .foregroundStyle(Color(hex: "#565A54"))
                Text(format.workoutTitle(workout))
                    .font(.sofiaSans(size: 18, weight: .bold))
                if let range = workout.paceRange {
                    Text(format.paceRange(range))
                        .font(.sofiaSans(size: 14))
                }
            }
            .foregroundStyle(RecordColor.ink)
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if isPicked {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RecordColor.blue, in: Circle())
            } else {
                Circle()
                    .strokeBorder(Color(hex: "#8B8F88"), lineWidth: 2)
                    .frame(width: 30, height: 30)
            }
        }
        .padding(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 14))
        .frame(minHeight: 84)
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Weak signal

struct RunWeakSignalView: View {
    let onWait: () -> Void
    let onStart: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45).ignoresSafeArea()
            RecordPanel {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your GPS signal is weak")
                        .font(.sofiaSans(size: 26, weight: .bold))
                        .padding(.bottom, 8)
                        .accessibilityAddTraits(.isHeader)
                    Text("Distance and pace may be off at first. It usually helps to step away from tall buildings and trees.")
                        .font(.sofiaSans(size: 18))
                        .foregroundStyle(RecordColor.body)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 24)
                    VStack(spacing: 10) {
                        Button("Wait for Signal", action: onWait).buttonStyle(RecordPillStyle())
                        Button("Start Anyway", action: onStart).buttonStyle(RecordPillStyle(kind: .grey))
                    }
                }
                .foregroundStyle(RecordColor.text)
                .padding(EdgeInsets(top: 28, leading: 24, bottom: 8, trailing: 24))
            }
        }
        .accessibilityAddTraits(.isModal)
    }
}

// MARK: - Previews

#if DEBUG
private struct StartPreview: View {
    var workout: RunWorkout?
    var picked = false
    var goal: RunGoal?
    var route: PlannedRoute?
    @State private var sport = RecordedSport.run

    var body: some View {
        RunStartContent(
            workout: workout, suggestion: workout == nil ? .sample : nil, isSuggestionPicked: picked, goal: goal, route: route,
            sport: $sport, signal: .strong, format: RunFormat(unit: .imperial), camera: RunMapCamera(),
            look: .constant(.standard)
        ) {
            Color(hex: "#22304D").ignoresSafeArea()
        }
    }
}

#Preview("From Record") { StartPreview() }
#Preview("Suggestion picked") { StartPreview(picked: true) }
#Preview("Goal set") { StartPreview(goal: RunGoal(kind: .distance, value: 8046.72)) }
#Preview("Route picked") { StartPreview(picked: true, route: .sample) }
#Preview("From a workout") { StartPreview(workout: .sample) }
#Preview("Weak signal") {
    StartPreview().overlay { RunWeakSignalView(onWait: {}, onStart: {}) }
}
#endif
