//
//  RunRecoveredView.swift
//  Stridewell
//
//  Offered when the app was closed in the middle of a run.
//

import SwiftUI

struct RunRecoveredView: View {

    @Environment(\.recordRunStore) private var store
    @Environment(\.settingsStore) private var settingsStore

    @AppStorage("Record.mapLook") private var look = RunMapLook.standard
    @State private var camera = RunMapCamera()

    let closedAt: Date

    private var recorder: RunRecorder { store.recorder }

    var body: some View {
        RunRecoveredContent(
            metrics: recorder.metrics,
            sport: recorder.session?.sport ?? .run,
            closedAt: closedAt,
            format: RunFormat(unit: settingsStore.unitSystem),
            onResume: { recorder.resume() },
            onFinish: { recorder.finish() },
            onDiscard: { store.discard() }
        ) {
            RunMapView(path: recorder.path, showsPosition: false, look: look, camera: camera)
        }
        .onAppear {
            if recorder.path.contains(where: { $0.count > 1 }) { camera.show(recorder.path, covered: 400) }
        }
    }
}

struct RunRecoveredContent<MapContent: View>: View {
    let metrics: RunMetrics
    let sport: RecordedSport
    let closedAt: Date
    let format: RunFormat
    var onResume: () -> Void = {}
    var onFinish: () -> Void = {}
    var onDiscard: () -> Void = {}
    @ViewBuilder var map: MapContent

    @State private var asksToDiscard = false

    /// After this long the run is over, whatever it was.
    private var canResume: Bool { Date().timeIntervalSince(closedAt) < 6 * 3600 }

    var body: some View {
        ZStack(alignment: .bottom) {
            map
            RecordPanel {
                VStack(alignment: .leading, spacing: 0) {
                    Text("You have an unfinished \(sport.noun)")
                        .font(.sofiaSans(size: 26, weight: .heavy))
                        .padding(.bottom, 8)
                        .accessibilityAddTraits(.isHeader)
                    Text("Stridewell closed \(closedWhen). Everything up to then is saved.")
                        .font(.sofiaSans(size: 18))
                        .foregroundStyle(RecordColor.body)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 22)
                    HStack(alignment: .top) {
                        ForEach(stats) { stat in
                            VStack(alignment: .leading, spacing: 0) {
                                RunStatValue(stat: stat, size: 25, unitSize: 16)
                                Text(stat.label)
                                    .font(.sofiaSans(size: 15))
                                    .foregroundStyle(RecordColor.label)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.bottom, 24)
                    VStack(spacing: 10) {
                        if canResume {
                            Button("Resume \(sport.noun.capitalized)", action: onResume).buttonStyle(RecordPillStyle())
                            Button("Finish and Save", action: onFinish).buttonStyle(RecordPillStyle(kind: .grey))
                        } else {
                            Button("Finish and Save", action: onFinish).buttonStyle(RecordPillStyle())
                        }
                        Button("Discard") { ask(true) }
                            .buttonStyle(RecordTextButtonStyle(color: RecordColor.red))
                    }
                }
                .foregroundStyle(RecordColor.text)
                .padding(EdgeInsets(top: 30, leading: 24, bottom: 8, trailing: 24))
            }
            if asksToDiscard {
                RunDiscardDialog(metrics: metrics, sport: sport, format: format,
                                 onKeep: { ask(false) }, onDiscard: onDiscard)
                    .transition(.opacity)
            }
        }
    }

    private func ask(_ isShown: Bool) {
        withAnimation(.easeInOut(duration: 0.2)) { asksToDiscard = isShown }
    }

    private var closedWhen: String {
        let time = closedAt.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(closedAt) { return "at \(time)" }
        return "on \(closedAt.formatted(.dateTime.month(.abbreviated).day())) at \(time)"
    }

    private var stats: [RunStat] {
        [
            RunStat(label: "Distance", value: format.distance(metrics.distance), unit: format.distanceUnit),
            RunStat(label: "Time", value: format.time(metrics.moving)),
            format.averagePace(metrics)
        ]
    }
}

#if DEBUG
#Preview("Just now") {
    RunRecoveredContent(metrics: .sample, sport: .run, closedAt: Date().addingTimeInterval(-600),
                        format: RunFormat(unit: .imperial)) {
        Color(hex: "#22304D").ignoresSafeArea()
    }
}
#Preview("Yesterday") {
    RunRecoveredContent(metrics: .sample, sport: .walk, closedAt: Date().addingTimeInterval(-86_400),
                        format: RunFormat(unit: .metric)) {
        Color(hex: "#22304D").ignoresSafeArea()
    }
}
#endif
