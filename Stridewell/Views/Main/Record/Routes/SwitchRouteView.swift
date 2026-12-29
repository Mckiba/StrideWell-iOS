//
//  SwitchRouteView.swift
//  Stridewell
//
//  Picking a route in the middle of a run, which keeps recording. Suggestions
//  lead back to the start, about as far as the athlete has left to run.
//

import CoreLocation
import SwiftUI

struct SwitchRouteView: View {

    @Environment(\.recordRunStore) private var recordStore
    @Environment(\.routesStore) private var store
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.authStore) private var authStore
    @Environment(\.connectivityStore) private var connectivityStore
    @Environment(\.apiClient) private var apiClient
    @Environment(\.dismiss) private var dismiss

    @AppStorage("Record.mapLook") private var look = RunMapLook.standard

    @State private var camera = RoutesCamera()
    @State private var tab = RouteTab.suggested
    @State private var opened: PlannedRoute?
    @State private var request: SuggestRoutesRequest?
    /// Metres left to the target; nil without one, or once it is reached.
    @State private var left: Double?
    @State private var saveStep: RouteSaveStep?
    @State private var attempt = 0
    @State private var detailsHeight: CGFloat = 400
    @State private var insets = EdgeInsets()

    private var recorder: RunRecorder { recordStore.recorder }
    private var format: RunFormat { RunFormat(unit: settingsStore.unitSystem) }
    private var answer: RoutesStore.Search {
        request != nil && store.request == request ? store.search : .searching
    }
    private var verb: String { recorder.route == nil ? "Add route" : "Switch route" }

    var body: some View {
        ZStack {
            RecordColor.background.ignoresSafeArea()
            if let opened {
                preview(opened).transition(.move(edge: .trailing))
            } else {
                list.transition(.move(edge: .leading))
            }
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { insets = $0 }
        .savesRoutes($saveStep, format: format)
        .task(id: attempt) { await suggest() }
        .task { await store.loadSaved(userId: authStore.userId, apiClient: apiClient) }
        .onDisappear { store.clearSearch() }
    }

    // MARK: - Suggestions

    private func suggest() async {
        if request == nil {
            let trip = RunReturnTrip(path: recorder.path, position: recorder.position, progress: recorder.progress,
                                     metrics: recorder.metrics)
            left = trip.left
            request = trip.request(workoutType: recorder.session?.workout?.type)
        }
        guard let request else { return }
        await store.suggest(request, apiClient: apiClient)
    }

    private var heading: String {
        guard tab == .suggested else {
            return store.saved.isEmpty ? "Saved routes" : format.savedCount(store.saved.count)
        }
        switch answer {
        case .idle, .searching:
            return "Finding ways back to your start"
        case .shortestWayBack(let route):
            return format.shortestWayBack(route.distance_m, left: left)
        default:
            return left.map { "Back to your start, \(format.distanceWords($0)) left" } ?? "Back to your start"
        }
    }

    // MARK: - List

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                RecordingNow(recorder: recorder, format: format)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(RecordTextButtonStyle())
            }
            .padding(.horizontal, 4)
            Text(verb)
                .font(.sofiaSans(size: 28, weight: .heavy))
                .foregroundStyle(RecordColor.text)
                .padding(EdgeInsets(top: 8, leading: 4, bottom: 14, trailing: 4))
                .accessibilityAddTraits(.isHeader)
            RouteTabs(tab: $tab)
            HStack(alignment: .firstTextBaseline) {
                Text(heading)
                    .font(.sofiaSans(size: 16, weight: .medium))
                    .foregroundStyle(RecordColor.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RouteCredit(namesMapbox: true)
            }
            .padding(EdgeInsets(top: 8, leading: 4, bottom: 10, trailing: 4))
            ScrollView {
                VStack(spacing: 12) {
                    switch tab {
                    case .suggested: suggested
                    case .saved:     saved
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    @ViewBuilder
    private var suggested: some View {
        switch answer {
        case .idle, .searching:
            RouteWaitNote(since: store.request == request ? store.searchedAt : nil)
            ForEach(0..<3, id: \.self) { _ in RouteCardPlaceholder() }
        case .found(let routes):
            ForEach(routes) { card($0, caption: $0.description) }
        case .shortestWayBack(let route):
            card(route, caption: route.description)
        case .none:
            RouteMessage(symbol: RouteSymbol.route, title: "No way back found",
                         message: "There is no route from here to your start on our map.", button: "See Saved Routes",
                         action: showSaved)
        case .outsideMap:
            RouteMessage(symbol: "mappin.and.ellipse", title: "Not available here yet",
                         message: "Suggested routes work in Washington state for now. Your saved routes still work anywhere.",
                         button: "See Saved Routes", action: showSaved)
        case .failed(let reason):
            RouteMessage(symbol: connectivityStore.isOffline ? "wifi.exclamationmark" : "exclamationmark.triangle",
                         title: "Couldn't load routes",
                         message: reason.map { "\($0)." } ?? (connectivityStore.isOffline
                            ? "Check your connection and try again. Your saved routes are on this phone."
                            : "Something went wrong on our side. Please try again in a moment."),
                         button: "Try Again") { attempt += 1 }
        }
    }

    @ViewBuilder
    private var saved: some View {
        if store.saved.isEmpty {
            RouteMessage(symbol: "bookmark", title: store.hasLoadedSaved ? "No saved routes yet" : "Couldn't load your routes",
                         message: store.hasLoadedSaved ? "Routes you save show up here, even without a signal."
                            : "Check your connection and try again.",
                         button: "See Suggested Routes") { withAnimation(.snappy) { tab = .suggested } }
        } else {
            ForEach(store.saved) { card($0, caption: $0.place ?? $0.description, second: format.savedOn($0)) }
        }
    }

    private func showSaved() { withAnimation(.snappy) { tab = .saved } }

    private func card(_ route: PlannedRoute, caption: String, second: String? = nil) -> some View {
        RouteCard(route: store.named(route), line: route.line, caption: caption, secondCaption: second, format: format,
                  isSaved: store.isSaved(route), onOpen: { open(route) },
                  onSave: { saveStep = store.isSaved(route) ? .remove(store.named(route)) : .name(route) })
    }

    // MARK: - Preview of one

    private func open(_ route: PlannedRoute?) {
        withAnimation(.snappy(duration: 0.3)) { opened = route }
        fit()
    }

    private func fit() {
        guard let line = opened?.line else { return }
        let here = recorder.position.map { [[$0]] } ?? []
        camera.show([line.coordinates] + here, clear: clear)
    }

    /// What the controls and the panel leave free for the map.
    private var clear: EdgeInsets {
        EdgeInsets(top: insets.top + 108, leading: 34, bottom: insets.bottom + detailsHeight + 28, trailing: 34)
    }

    private func preview(_ route: PlannedRoute) -> some View {
        let line = route.line
        return ZStack(alignment: .bottom) {
            RoutesMap(picked: line, others: others(than: route), path: recorder.path, look: look,
                      logo: CGPoint(x: 14, y: 58), camera: camera)
            VStack {
                HStack {
                    RecordingNow(recorder: recorder, format: format)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(RecordColor.background, in: Capsule())
                    Spacer()
                }
                .padding(EdgeInsets(top: 8, leading: 14, bottom: 0, trailing: 14))
                Spacer()
            }
            RouteDetails(route: store.named(route), line: line,
                         subtitle: tab == .suggested ? "Ends where you started" : route.description, format: format) { along in
                camera.spot = along.flatMap { line?.coordinate(at: $0) }
                if camera.hidesSpot(clear: clear) { fit() }
            } buttons: {
                Button("Cancel") { open(nil) }
                    .buttonStyle(RecordPillStyle(kind: .grey))
                    .frame(width: 124)
                Button(recorder.route == nil ? "Use This Route" : "Switch Route") {
                    recorder.follow(store.named(route))
                    dismiss()
                }
                .buttonStyle(RecordPillStyle())
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                detailsHeight = height
                fit()
            }
        }
    }

    private func others(than route: PlannedRoute) -> [RouteLine] {
        tab == .suggested ? answer.routes.filter { $0.id != route.id }.compactMap(\.line) : []
    }
}

/// The run going on behind this page. Reads the numbers itself, so they don't
/// redraw the list every second.
private struct RecordingNow: View {
    let recorder: RunRecorder
    let format: RunFormat

    var body: some View {
        HStack(spacing: 9) {
            Circle().fill(RecordColor.red).frame(width: 9, height: 9)
            Text(recorder.isAutoPaused ? "Auto-paused" : "Recording")
            Text(format.time(recorder.metrics.moving))
            Text("\(format.distance(recorder.metrics.distance)) \(format.distanceUnit)")
        }
        .font(.sofiaSans(size: 16, weight: .medium).monospacedDigit())
        .foregroundStyle(RecordColor.body)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The way back

/// What to ask for in the middle of a run.
struct RunReturnTrip {
    let start: CLLocationCoordinate2D?
    let position: CLLocationCoordinate2D?
    let covered: [[Double]]
    /// Metres left to the target; nil without one, or once it is reached.
    let left: Double?

    /// The backend takes up to 5,000 places.
    private static let mostPlaces = 2000

    init(path: [[CLLocationCoordinate2D]], position: CLLocationCoordinate2D?, progress: RunProgress?, metrics: RunMetrics) {
        let places = path.flatMap { $0 }
        start = places.first ?? position
        self.position = position ?? places.last
        let step = max(1, Int((Double(places.count) / Double(Self.mostPlaces)).rounded(.up)))
        covered = stride(from: 0, to: places.count, by: step).map { index in
            [places[index].latitude, places[index].longitude].map { ($0 * 100_000).rounded() / 100_000 }
        }
        left = progress.flatMap { progress in
            guard progress.remaining > 0 else { return nil }
            switch progress.target.kind {
            case .distance: return progress.remaining
            case .time:     return metrics.averagePace.flatMap { $0 > 0 ? progress.remaining / $0 * 1000 : nil }
            }
        }
    }

    /// Without a distance left, asking for a metre gets the shortest way back.
    func request(workoutType: String?) -> SuggestRoutesRequest? {
        guard let start, let position else { return nil }
        return SuggestRoutesRequest(
            start: .init(position), target: RunGoal(kind: .distance, value: left ?? 1), workout_type: workoutType,
            return_to: .init(lat: start.latitude, lng: start.longitude, covered: covered)
        )
    }
}

#if DEBUG
#Preview { SwitchRouteView() }
#endif
