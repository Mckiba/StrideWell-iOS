//
//  RunLiveView.swift
//  Stridewell
//
//  The run in progress: a map page and pages with one big number. Time,
//  distance and the pause button stay in the same place on every page, and the
//  panel they sit on pulls up to show everything else.
//

import SwiftUI

enum RunLivePage: Hashable {
    case map, custom, pace, averagePace, heartRate, cadence
}

struct RunLiveView: View {

    @Binding var page: RunLivePage

    @Environment(\.recordRunStore) private var store
    @Environment(\.settingsStore) private var settingsStore

    @AppStorage("Record.mapLook") private var look = RunMapLook.standard
    @State private var camera = RunMapCamera(covered: 270)

    private var recorder: RunRecorder { store.recorder }

    var body: some View {
        RunLiveContent(
            metrics: recorder.metrics,
            progress: recorder.progress,
            signal: recorder.signal,
            showsTargetReached: recorder.showsTargetReached,
            isWritingToDisk: recorder.isWritingToDisk,
            isAutoPaused: recorder.isAutoPaused,
            paceTarget: recorder.session?.paceTarget,
            advice: recorder.advice,
            fields: recorder.settings.fields,
            speaksCues: recorder.settings.speaksCues,
            hasHeartRateSensor: recorder.heartRate.device != nil,
            weightKg: settingsStore.calorieWeightKg,
            format: RunFormat(unit: settingsStore.unitSystem),
            camera: camera,
            look: $look,
            onPause: { recorder.pause() },
            onSetCues: { recorder.setSpeaksCues($0) },
            page: $page
        ) {
            RunPathMap(recorder: recorder, look: look, camera: camera)
        }
    }
}

/// Reads the path itself, so a new point redraws only the map.
struct RunPathMap: View {
    let recorder: RunRecorder
    let look: RunMapLook
    let camera: RunMapCamera

    var body: some View {
        RunMapView(path: recorder.path, isMoving: recorder.phase == .running, look: look, camera: camera)
    }
}

// MARK: - Content

struct RunLiveContent<MapContent: View>: View {

    let metrics: RunMetrics
    let progress: RunProgress?
    let signal: GPSSignal
    let showsTargetReached: Bool
    var isWritingToDisk = true
    var isAutoPaused = false
    var paceTarget: PaceTarget?
    var advice: PaceCoach.Advice?
    var fields: [RunField?] = []
    var speaksCues = false
    var hasHeartRateSensor = false
    let weightKg: Double?
    let format: RunFormat
    let camera: RunMapCamera
    @Binding var look: RunMapLook
    var onPause: () -> Void = {}
    var onSetCues: (Bool) -> Void = { _ in }
    @Binding var page: RunLivePage
    @State var isExpanded = false
    @ViewBuilder var map: MapContent

    @State private var forward = true

    private var pages: [RunLivePage] {
        let hasCadence = metrics.cadence != nil || metrics.averageCadence != nil
        let hasCustom = fields.contains { $0 != nil }
        return [.map] + (hasCustom ? [.custom] : []) + [.pace, .averagePace]
            + (heartRate == nil ? [] : [.heartRate]) + (hasCadence ? [.cadence] : [])
    }

    private var heartRate: RunStat? { format.heartRate(metrics, hasSensor: hasHeartRateSensor) }

    var body: some View {
        ZStack(alignment: .bottom) {
            map
            if page != .map {
                RecordColor.background.ignoresSafeArea()
                    .transition(.move(edge: .trailing))
            }
            VStack(spacing: 0) {
                pageContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                panel
            }
        }
        .coordinateSpace(.recordMap)
        .overlay(alignment: .top) { banner }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .animation(.snappy, value: showsTargetReached)
        .animation(.snappy, value: isAutoPaused)
    }

    // MARK: - Pages

    @ViewBuilder
    private var pageContent: some View {
        switch page {
        case .map:
            mapControls
        case .custom:
            custom
        case .pace:
            number("Current Pace", format.pace(metrics.currentPace),
                   top: [format.averagePace(metrics), format.remaining(progress), heartRate, format.cadence(metrics.cadence)])
        case .averagePace:
            number("Average Pace", format.pace(metrics.averagePace),
                   top: [format.currentPace(metrics), format.remaining(progress), heartRate, format.cadence(metrics.cadence)])
        case .heartRate:
            number("Heart Rate", heartRate?.value ?? RunFormat.missing,
                   top: [format.currentPace(metrics), format.averagePace(metrics), format.remaining(progress)])
        case .cadence:
            number("Cadence", metrics.cadence.map { "\(Int($0.rounded()))" } ?? RunFormat.missing,
                   top: [format.currentPace(metrics), heartRate ?? format.averagePace(metrics), format.remaining(progress)])
        }
    }

    private var mapControls: some View {
        VStack {
            HStack {
                Spacer()
                GPSChip(signal: signal)
            }
            .linesUpMapLogo(camera)
            Spacer()
            HStack(alignment: .bottom) {
                RunCompass(camera: camera)
                Spacer()
                VStack(spacing: 10) {
                    RunMapLookMenu(look: $look)
                    RunRecenterButton(camera: camera)
                }
            }
        }
        .padding(14)
    }

    /// The three numbers above are ones the athlete did not pick.
    private var custom: some View {
        let others: [(RunField, RunStat?)] = [
            (.averagePace, format.averagePace(metrics)), (.remaining, format.remaining(progress)),
            (.heartRate, heartRate), (.pace, format.currentPace(metrics)), (.cadence, format.cadence(metrics.cadence))
        ]
        return page(top: others.filter { !fields.contains($0.0) }.map(\.1)) {
            RunFieldGrid { place in
                if fields.indices.contains(place), let field = fields[place] {
                    RunFieldCell(stat: format.stat(field, metrics, progress, weightKg: weightKg))
                } else {
                    Color.clear
                }
            }
            .padding(.vertical, 16)
        }
    }

    private func number(_ label: String, _ value: String, top: [RunStat?]) -> some View {
        page(top: top) {
            VStack(spacing: 14) {
                Text(value)
                    .font(.sofiaSans(size: 112, weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(label)
                    .font(.sofiaSans(size: 40, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            .frame(maxHeight: .infinity)
        }
    }

    private func page(top: [RunStat?], @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                ForEach(top.compactMap { $0 }.prefix(3)) { stat in
                    VStack(spacing: 8) {
                        Text(stat.value).monospacedDigit()
                        Text(stat.label)
                    }
                    .font(.sofiaSans(size: 22, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 8)
            if !signal.isGoodEnough {
                GPSChip(signal: signal).padding(.top, 16)
            }
            content()
        }
        .foregroundStyle(RecordColor.text)
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
        .gesture(swipe)
        .id(page)
        .transition(.asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading),
            removal: .move(edge: forward ? .leading : .trailing)
        ))
    }

    // MARK: - Panel

    private var panel: some View {
        RecordPanel {
            VStack(spacing: 14) {
                Capsule()
                    .fill(RecordColor.handle)
                    .frame(width: 40, height: 5)
                if isExpanded {
                    RunStatGrid(stats: details)
                        .transition(.opacity)
                }
                if let paceTarget { RunPaceRow(target: paceTarget, advice: advice, format: format) }
                totals
                controls
                dots
            }
            .padding(.top, 12)
            .padding(.horizontal, 18)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !isExpanded { camera.cover($0) } }
        .contentShape(Rectangle())
        .gesture(swipe)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: isExpanded ? "Show less" : "Show more") { expand(!isExpanded) }
    }

    /// Everything that is known and not in the totals, for the pulled-up panel.
    private var details: [RunStat] {
        [
            format.remaining(progress), format.estimatedFinish(progress),
            format.currentPace(metrics), format.climbed(metrics) == nil ? nil : format.averagePace(metrics),
            heartRate, format.cadence(metrics.cadence), format.descended(metrics),
            format.calories(metrics, weightKg: weightKg)
        ].compactMap { $0 }
    }

    private var totals: some View {
        HStack(alignment: .firstTextBaseline) {
            total(RunStat(label: "Time", value: format.time(metrics.moving)), size: 32)
            total(RunStat(label: "Distance", value: format.distance(metrics.distance), unit: format.distanceUnit), size: 40)
            total(format.climbed(metrics) ?? format.averagePace(metrics), size: 32)
        }
    }

    private func total(_ stat: RunStat, size: CGFloat) -> some View {
        VStack(spacing: 0) {
            RunStatValue(stat: stat, size: size, unitSize: 17)
            Text(stat.label)
                .font(.sofiaSans(size: 15))
                .foregroundStyle(RecordColor.label)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        ZStack {
            Button(action: onPause) {
                Image(systemName: "pause.fill")
                    .font(.system(size: 36, weight: .medium))
                    .frame(width: 98, height: 98)
                    .overlay(Circle().strokeBorder(RecordColor.text, lineWidth: 3))
                    .contentShape(Circle())
            }
            .accessibilityLabel("Pause")
            HStack {
                Button { onSetCues(!speaksCues) } label: {
                    Image(systemName: speaksCues ? "speaker.wave.2" : "speaker.slash")
                        .font(.system(size: 26, weight: .regular))
                        .frame(width: 60, height: 60)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Spoken cues")
                .accessibilityValue(speaksCues ? "On" : "Off")
                .padding(.leading, 24)
                Spacer()
                Button { show(page == .map ? pages[1] : .map) } label: {
                    Image(systemName: page == .map ? "textformat.123" : "location")
                        .font(.system(size: 26, weight: .regular))
                        .frame(width: 60, height: 60)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(page == .map ? "Show numbers" : "Show map")
                .padding(.trailing, 24)
            }
        }
        .foregroundStyle(RecordColor.text)
    }

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(pages, id: \.self) { item in
                Circle()
                    .fill(item == page ? RecordColor.text : RecordColor.handle)
                    .frame(width: 7, height: 7)
            }
        }
        .padding(.bottom, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \((pages.firstIndex(of: page) ?? 0) + 1) of \(pages.count)")
        .accessibilityAdjustableAction { direction in
            move(direction == .increment ? 1 : -1)
        }
    }

    // MARK: - Moving around

    /// Sideways changes the page, up and down opens and closes the panel.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let across = value.translation.width, along = value.translation.height
                if abs(across) > abs(along) {
                    move(across < 0 ? 1 : -1)
                } else {
                    expand(along < 0)
                }
            }
    }

    private func move(_ step: Int) {
        guard let index = pages.firstIndex(of: page), pages.indices.contains(index + step) else { return }
        show(pages[index + step])
    }

    private func show(_ next: RunLivePage) {
        forward = (pages.firstIndex(of: next) ?? 0) > (pages.firstIndex(of: page) ?? 0)
        withAnimation(.snappy(duration: 0.3)) { page = next }
    }

    private func expand(_ isExpanded: Bool) {
        withAnimation(.snappy(duration: 0.3)) { self.isExpanded = isExpanded }
    }

    // MARK: - Banner

    @ViewBuilder
    private var banner: some View {
        if showsTargetReached, let progress {
            bannerCard("checkmark.circle.fill", format.targetReached(progress.target),
                       "Keep going, or pause to finish.", tint: RecordColor.green)
        } else if !isWritingToDisk {
            bannerCard("exclamationmark.triangle.fill", "Your iPhone may be full",
                       "Keep Stridewell open until you save this run.", tint: RecordColor.amber)
        } else if isAutoPaused {
            bannerCard("pause.circle.fill", "Auto-paused", "Starts again when you move.", tint: RecordColor.link)
        }
    }

    private func bannerCard(_ symbol: String, _ title: String, _ message: String, tint: Color) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 28))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.sofiaSans(size: 20, weight: .bold))
                Text(message).font(.sofiaSans(size: 16)).foregroundStyle(RecordColor.body)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(RecordColor.text)
        .padding(18)
        .background(RecordColor.raised, in: RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
        .padding(.horizontal, 12)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Pace against the plan

/// Shows the planned pace from the start, so nothing moves when advice arrives.
struct RunPaceRow: View {
    let target: PaceTarget
    let advice: PaceCoach.Advice?
    let format: RunFormat

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(format.adviceText(advice))
                .font(.sofiaSans(size: 22, weight: .bold))
                .foregroundStyle(color)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.2), value: advice)
            Spacer(minLength: 12)
            Text(format.paceTarget(target))
                .font(.sofiaSans(size: 18, weight: .semibold).monospacedDigit())
                .foregroundStyle(RecordColor.label)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch advice {
        case .onPace:      return RecordColor.green
        case .easeOff:     return RecordColor.amber
        case .pickItUp:    return RecordColor.link
        case .slower, nil: return RecordColor.text
        }
    }
}

// MARK: - Previews

#if DEBUG
private func livePreview(_ page: RunLivePage, expanded: Bool = false, reached: Bool = false,
                         advice: PaceCoach.Advice? = nil, autoPaused: Bool = false) -> some View {
    RunLiveContent(
        metrics: .sample, progress: RunProgress(target: RunGoal(kind: .distance, value: 9656), metrics: .sample),
        signal: .strong, showsTargetReached: reached, isAutoPaused: autoPaused,
        paceTarget: RunWorkout.sample.paceTarget, advice: advice, fields: [.lapPace, .lastLapPace, .cadence, .timeOfDay],
        speaksCues: true, hasHeartRateSensor: true, weightKg: 70, format: RunFormat(unit: .imperial),
        camera: RunMapCamera(), look: .constant(.standard), page: .constant(page), isExpanded: expanded
    ) {
        Color(hex: "#22304D")
    }
    .background(Color(hex: "#22304D"))
}

#Preview("Map") { livePreview(.map) }
#Preview("Map, pulled up") { livePreview(.map, expanded: true) }
#Preview("Pace") { livePreview(.pace) }
#Preview("Heart rate") { livePreview(.heartRate) }
#Preview("Cadence") { livePreview(.cadence) }
#Preview("Goal reached") { livePreview(.averagePace, reached: true) }
#Preview("Your page") { livePreview(.custom, advice: .onPace) }
#Preview("Too fast") { livePreview(.pace, advice: .easeOff) }
#Preview("Auto-paused") { livePreview(.map, advice: .pickItUp, autoPaused: true) }
#endif
