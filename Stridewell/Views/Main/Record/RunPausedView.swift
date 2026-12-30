//
//  RunPausedView.swift
//  Stridewell
//
//  A paused run: its numbers, Resume, and a button that must be held to finish
//  so a touch in a pocket can't end the run.
//

import SwiftUI
import UIKit

struct RunPausedView: View {

    @Environment(\.recordRunStore) private var store
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.planStore) private var planStore

    @AppStorage("Record.mapLook") private var look = RunMapLook.standard
    @State private var camera = RunMapCamera(covered: 520, logo: CGPoint(x: 72, y: 26))

    let onSave: () -> Void

    private var recorder: RunRecorder { store.recorder }

    private var countsAsWorkout: Bool {
        recorder.session?.workout != nil
            || RunWorkout(startable: planStore.todayPlanDay ?? planStore.cachedToday) != nil
    }

    var body: some View {
        RunPausedContent(
            metrics: recorder.metrics,
            progress: recorder.progress,
            sport: recorder.session?.sport ?? .run,
            weightKg: settingsStore.calorieWeightKg,
            countsAsWorkout: countsAsWorkout,
            showsRoute: recorder.route != nil,
            format: RunFormat(unit: settingsStore.unitSystem),
            camera: camera,
            look: $look,
            onResume: { recorder.resume() },
            onFinish: { recorder.finish() },
            onSave: onSave,
            onDiscard: { store.discard() }
        ) {
            RunPathMap(recorder: recorder, look: look, camera: camera)
        }
    }
}

// MARK: - Content

struct RunPausedContent<MapContent: View>: View {

    enum Question {
        case discard, short
    }

    let metrics: RunMetrics
    let progress: RunProgress?
    let sport: RecordedSport
    let weightKg: Double?
    /// Saving completes today's planned workout.
    let countsAsWorkout: Bool
    var showsRoute = false
    let format: RunFormat
    let camera: RunMapCamera
    @Binding var look: RunMapLook
    var onResume: () -> Void = {}
    var onFinish: () -> Void = {}
    var onSave: () -> Void = {}
    var onDiscard: () -> Void = {}
    @State var question: Question?
    @ViewBuilder var map: MapContent

    private var isShort: Bool { metrics.distance < 100 || metrics.moving < 60 }

    var body: some View {
        ZStack(alignment: .bottom) {
            map
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    RunCompass(camera: camera)
                    Spacer()
                    VStack(spacing: 10) {
                        RunMapLookMenu(look: $look)
                        RunRecenterButton(camera: camera)
                    }
                }
                .padding(14)
                Spacer(minLength: 0)
                if showsRoute {
                    RouteCredit(look: .onMap)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(EdgeInsets(top: 0, leading: 14, bottom: 10, trailing: 14))
                }
                panel
            }
            .accessibilityHidden(question != nil)
            questionDialog
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: - Panel

    private var panel: some View {
        RecordPanel {
            VStack(spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Paused")
                        .font(.sofiaSans(size: 26, weight: .heavy))
                        .foregroundStyle(RecordColor.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(format.time(metrics.pausedFor ?? 0))
                        .font(.sofiaSans(size: 18).monospacedDigit())
                        .foregroundStyle(RecordColor.label)
                    Spacer()
                    Button("Discard") { ask(.discard) }
                        .buttonStyle(RecordTextButtonStyle(color: RecordColor.red))
                }
                .padding(.horizontal, 6)

                HStack(alignment: .top) {
                    big(format.distance(metrics.distance), format.distanceName)
                    Spacer(minLength: 8)
                    big(format.time(metrics.moving), "Time")
                    Spacer(minLength: 8)
                    big(format.pace(metrics.averagePace), "Avg. Pace")
                }
                .padding(.horizontal, 6)

                VStack(spacing: 8) {
                    let target = [format.remaining(progress), format.estimatedFinish(progress)].compactMap { $0 }
                    if !target.isEmpty { RunStatGrid(stats: target) }
                    let rest = [
                        format.climbed(metrics), format.averageHeartRate(metrics), format.cadence(metrics.averageCadence),
                        format.calories(metrics, weightKg: weightKg)
                    ].compactMap { $0 }
                    if !rest.isEmpty { RunStatGrid(stats: rest, columns: 3) }
                }

                HStack {
                    HoldToFinishButton { isShort ? ask(.short) : onFinish() }
                        .frame(maxWidth: .infinity)
                    Button(action: onResume) {
                        RecordCircleLabel(title: "Resume", systemImage: "play.fill", diameter: 92)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.top, 10)
            }
            .padding(EdgeInsets(top: 22, leading: 18, bottom: 8, trailing: 18))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { camera.cover($0) }
    }

    private func big(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.sofiaSans(size: 44, weight: .bold).monospacedDigit())
                .foregroundStyle(RecordColor.text)
            Text(label)
                .font(.sofiaSans(size: 16))
                .foregroundStyle(RecordColor.label)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Questions

    private func ask(_ question: Question?) {
        withAnimation(.easeInOut(duration: 0.2)) { self.question = question }
    }

    @ViewBuilder
    private var questionDialog: some View {
        switch question {
        case .discard:
            RunDiscardDialog(metrics: metrics, sport: sport, format: format,
                             onKeep: { ask(nil) }, onDiscard: onDiscard)
                .transition(.opacity)
        case .short:
            RecordDialog(
                title: "Save this short \(sport.noun)?",
                message: countsAsWorkout && sport != .walk
                    ? "If you save it, it counts as today's workout. Discard it if you started by accident."
                    : "Discard it if you started by accident."
            ) {
                HStack(alignment: .top, spacing: 40) {
                    big(format.distance(metrics.distance), format.distanceName)
                    big(format.time(metrics.moving), "Time")
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 22)
            } buttons: {
                Button("Discard", action: onDiscard).buttonStyle(RecordPillStyle())
                Button("Save Anyway", action: onSave).buttonStyle(RecordPillStyle(kind: .grey))
                Button("Keep Going") { ask(nil) }.buttonStyle(RecordTextButtonStyle())
            }
            .transition(.opacity)
        case nil:
            EmptyView()
        }
    }
}

// MARK: - Discard

struct RunDiscardDialog: View {
    let metrics: RunMetrics
    let sport: RecordedSport
    let format: RunFormat
    let onKeep: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        RecordDialog(
            title: "Discard this \(sport.noun)?",
            message: "\(format.distance(metrics.distance)) \(format.distanceName.lowercased()) and "
                + "\(format.time(metrics.moving)) will be deleted. You can't get them back."
        ) {
            Button("Keep \(sport.noun.capitalized)", action: onKeep).buttonStyle(RecordPillStyle())
            Button("Discard \(sport.noun.capitalized)", action: onDiscard).buttonStyle(RecordPillStyle(kind: .red))
        }
    }
}

// MARK: - Hold to finish

struct HoldToFinishButton: View {
    let action: () -> Void

    @State private var isHolding = false
    @State private var hold: Task<Void, Never>?

    private static let seconds = 1.2

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "stop.fill")
                .font(.system(size: 36))
                .frame(width: 92, height: 92)
                .overlay(Circle().inset(by: 2).stroke(RecordColor.handle, lineWidth: 4))
                .overlay(
                    Circle().inset(by: 2)
                        .trim(from: 0, to: isHolding ? 1 : 0)
                        .stroke(RecordColor.text, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                )
            Text(isHolding ? "Keep holding" : "Hold to finish")
                .font(.sofiaSans(size: 16, weight: .semibold))
        }
        .foregroundStyle(RecordColor.text)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in press() }
                .onEnded { _ in lift() }
        )
        .onDisappear { lift() }
        .sensoryFeedback(.impact(weight: .light), trigger: isHolding) { _, isHolding in isHolding }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Finish")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    private func press() {
        guard hold == nil else { return }
        withAnimation(.linear(duration: Self.seconds)) { isHolding = true }
        hold = Task {
            try? await Task.sleep(for: .seconds(Self.seconds))
            guard !Task.isCancelled else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            action()
        }
    }

    private func lift() {
        hold?.cancel()
        hold = nil
        withAnimation(.easeOut(duration: 0.2)) { isHolding = false }
    }
}

// MARK: - Previews

#if DEBUG
private func pausedPreview(_ metrics: RunMetrics = .sample, target: RunGoal? = RunGoal(kind: .distance, value: 9656),
                           question: RunPausedContent<Color>.Question? = nil) -> some View {
    RunPausedContent(
        metrics: metrics, progress: target.map { RunProgress(target: $0, metrics: metrics) }, sport: .run,
        weightKg: 70, countsAsWorkout: true, format: RunFormat(unit: .imperial), camera: RunMapCamera(),
        look: .constant(.standard), question: question
    ) {
        Color(hex: "#22304D")
    }
    .background(Color(hex: "#22304D"))
}

#Preview("Paused") { pausedPreview() }
#Preview("Without a target") { pausedPreview(target: nil) }
#Preview("Discard") { pausedPreview(question: .discard) }
#Preview("Short run") {
    pausedPreview(RunMetrics(moving: 38, elapsed: 38, distance: 65, averagePace: 584), question: .short)
}
#endif
