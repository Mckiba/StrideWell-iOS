//
//  RoutesView.swift
//  Stridewell
//
//  Choosing a route before a run: loops suggested for the workout, saved
//  routes, and the details of one of them, all over the same map.
//

import CoreLocation
import SwiftUI

struct RoutesView: View {

    let onUse: (PlannedRoute) -> Void

    @Environment(\.routesStore) private var store
    @Environment(\.recordRunStore) private var recordStore
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.authStore) private var authStore
    @Environment(\.connectivityStore) private var connectivityStore
    @Environment(\.apiClient) private var apiClient
    @Environment(\.dismiss) private var dismiss

    @AppStorage("Record.mapLook") private var look = RunMapLook.standard

    @State private var camera: RoutesCamera
    @State private var wish: RouteWish
    @State private var origin: RouteOrigin?
    @State private var tab = RouteTab.suggested
    /// The route whose details are open.
    @State private var opened: PlannedRoute?
    /// The one last opened, which stays marked in the list.
    @State private var lastOpenedId: String?
    @State private var panel = RoutePanelSize.medium
    @State private var picksLength = false
    @State private var searchesPlaces = false
    @State private var saveStep: RouteSaveStep?
    @State private var attempt = 0
    @State private var detailsHeight: CGFloat = 400
    @State private var screen = ScreenRoom()

    /// Sizes the map is fitted to.
    private struct ScreenRoom: Equatable {
        var height: CGFloat = 700
        var insets = EdgeInsets()
    }

    init(workout: RunWorkout?, goal: RunGoal?, position: CLLocationCoordinate2D? = nil,
         onUse: @escaping (PlannedRoute) -> Void) {
        self.onUse = onUse
        _wish = State(initialValue: RouteWish(workout: workout, goal: goal))
        _camera = State(initialValue: RoutesCamera(near: position))
    }

    private var format: RunFormat { RunFormat(unit: settingsStore.unitSystem) }
    private var position: CLLocationCoordinate2D? { recordStore.recorder.position }
    private var request: SuggestRoutesRequest? { wish.request(from: origin) }

    /// Only what was asked here: a run looks for ways back with the same store.
    private var answer: RoutesStore.Search {
        guard let request else { return .idle }
        return store.request == request ? store.search : .searching
    }

    /// The routes of the tab in view.
    private var listed: [PlannedRoute] { tab == .suggested ? answer.routes : store.saved }

    private var marked: PlannedRoute? {
        opened ?? listed.first { $0.id == lastOpenedId } ?? listed.first
    }

    /// The pin and "Search here" are for the athlete who moved the map.
    private var showsPin: Bool { camera.isMoved && tab == .suggested && opened == nil && wish.target != nil }

    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .bottom) {
                map
                if showsPin {
                    RoutePin().position(pinPoint(in: room.size.height, width: room.size.width))
                }
                VStack(spacing: 10) {
                    controls
                    Spacer()
                }
                if let opened {
                    details(opened).transition(.move(edge: .bottom))
                } else {
                    list(room.size.height).transition(.move(edge: .bottom))
                }
            }
            .onChange(of: ScreenRoom(height: room.size.height, insets: room.safeAreaInsets), initial: true) { _, new in
                screen = new
            }
        }
        .ignoresSafeArea(.keyboard)
        .background(RecordColor.background.ignoresSafeArea())
        .overlay {
            if searchesPlaces { placeSearch.transition(.opacity) }
        }
        .savesRoutes($saveStep, format: format)
        .sheet(isPresented: $picksLength) {
            RouteLengthSheet(metres: wish.target.flatMap { $0.kind == .distance ? $0.value : nil },
                             unit: settingsStore.unitSystem) { wish.length = $0 }
        }
        .task { await prepare() }
        .task(id: Attempt(request: request, number: attempt)) { await suggest() }
        .task { await store.loadSaved(userId: authStore.userId, apiClient: apiClient) }
        .onChange(of: marked) { fit() }
        .onChange(of: answer) { _, search in
            if case .found = search { panel = max(panel, .medium) }
            fit()
        }
        .onChange(of: detailsHeight) { if opened != nil { fit() } }
        .onChange(of: camera.isMoved) { _, isMoved in
            if isMoved, tab == .suggested, opened == nil { withAnimation(.snappy) { panel = .small } }
        }
    }

    // MARK: - Map

    private var map: some View {
        RoutesMap(
            picked: marked?.line,
            others: opened == nil && tab == .suggested ? listed.filter { $0.id != marked?.id }.compactMap(\.line) : [],
            searchCenter: answer == .searching && opened == nil && tab == .suggested ? origin?.coordinate : nil,
            look: look,
            logo: CGPoint(x: 14, y: opened == nil ? (tab == .suggested ? 118 : 66) : 66),
            camera: camera
        )
    }

    private var covered: CGFloat {
        opened == nil ? panel.height(in: screen.height) : detailsHeight
    }

    /// What the controls and the panel leave free for the map.
    private var clear: EdgeInsets {
        EdgeInsets(top: screen.insets.top + (opened == nil && tab == .suggested ? 130 : 84), leading: 34,
                   bottom: screen.insets.bottom + covered + 28, trailing: 34)
    }

    private func pinPoint(in height: CGFloat, width: CGFloat) -> CGPoint {
        CGPoint(x: width / 2, y: (130 + height - RoutePanelSize.small.height(in: height)) / 2)
    }

    private func fit() {
        if let line = marked?.line {
            let others = opened == nil && tab == .suggested ? listed.compactMap { $0.line?.coordinates } : []
            camera.show([line.coordinates] + others, clear: clear)
        } else if let origin, tab == .suggested {
            let length = wish.target.map { $0.kind == .distance ? $0.value : $0.value * 3 } ?? 8000
            camera.show(around: origin.coordinate, loop: length, clear: clear)
        }
    }

    // MARK: - Searching

    private struct Attempt: Equatable {
        let request: SuggestRoutesRequest?
        let number: Int
    }

    /// Picks up where the last visit left off, or starts from where the athlete is.
    private func prepare() async {
        if let visit = store.lastVisit, visit.wish.workout == wish.workout, visit.wish.goal == wish.goal {
            wish = visit.wish
            origin = visit.origin.kind == .here ? nil : visit.origin
        }
        if wish.target == nil { picksLength = true }
        while origin == nil, !Task.isCancelled {
            if let position { origin = here(position) } else { try? await Task.sleep(for: .milliseconds(300)) }
        }
        if answer.routes.isEmpty { fit() }
    }

    /// A few steps since the last search don't call for a new one.
    private func here(_ position: CLLocationCoordinate2D) -> RouteOrigin {
        if let last = store.lastVisit?.origin, last.kind == .here,
           CLLocation(latitude: last.coordinate.latitude, longitude: last.coordinate.longitude)
            .distance(from: CLLocation(latitude: position.latitude, longitude: position.longitude)) < 150 {
            return last
        }
        return RouteOrigin(kind: .here, coordinate: position)
    }

    private func suggest() async {
        guard let request, let origin else { return }
        store.lastVisit = RoutesStore.Visit(wish: wish, origin: origin)
        if answer.isAnswered { return fit() }
        await store.suggest(request, apiClient: apiClient)
    }

    private func search(from origin: RouteOrigin) {
        self.origin = origin
        withAnimation(.snappy) {
            tab = .suggested
            panel = .medium
        }
        fit()
    }

    private func searchHere(in height: CGFloat, width: CGFloat) {
        let pin = pinPoint(in: height, width: width)
        guard let coordinate = camera.coordinate(CGPoint(x: pin.x, y: pin.y + screen.insets.top)) else { return }
        search(from: RouteOrigin(kind: .area, coordinate: coordinate))
    }

    // MARK: - Controls

    @ViewBuilder
    private var controls: some View {
        if opened != nil {
            HStack {
                Button { open(nil) } label: { MapCircleLabel(systemImage: "chevron.left") }
                    .accessibilityLabel("Back to routes")
                Spacer()
            }
            .padding(EdgeInsets(top: 8, leading: 14, bottom: 0, trailing: 14))
        } else {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button { dismiss() } label: { MapCircleLabel(systemImage: "chevron.left") }
                        .accessibilityLabel("Back")
                    Button { withAnimation(.easeInOut(duration: 0.15)) { searchesPlaces = true } } label: { searchField }
                }
                .padding(.horizontal, 14)
                if tab == .suggested {
                    RouteFilters(wish: $wish, terrain: request == nil ? nil : store.terrain,
                                 surface: request == nil ? nil : store.surface, format: format) {
                        picksLength = true
                    }
                }
                if showsPin {
                    ZStack {
                        GeometryReader { row in
                            Button("Search here") { searchHere(in: screen.height, width: row.size.width) }
                                .buttonStyle(MapTextButtonStyle())
                                .frame(maxWidth: .infinity)
                        }
                        .frame(height: 44)
                    }
                    .transition(.opacity)
                }
            }
            .padding(.top, 8)
        }
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium))
            Text("Search places and saved routes")
                .font(.sofiaSans(size: 16, weight: .medium))
                .opacity(0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .foregroundStyle(RecordColor.mapSymbol)
        .padding(.horizontal, 15)
        .frame(height: 48)
        .background(RecordColor.mapButton.opacity(0.94), in: Capsule())
        .overlay(Capsule().strokeBorder(RecordColor.mapSymbol.opacity(0.14)))
        .contentShape(Capsule())
    }

    private var placeSearch: some View {
        RouteSearchView(
            saved: store.saved, position: position, format: format,
            onBack: { closeSearch() },
            onRoute: { route in
                closeSearch()
                tab = .saved
                open(route)
            },
            onPlace: { place in
                closeSearch()
                search(from: RouteOrigin(kind: .place(place.name), coordinate: place.coordinate))
            }
        )
    }

    private func closeSearch() {
        withAnimation(.easeInOut(duration: 0.15)) { searchesPlaces = false }
    }

    // MARK: - List

    private func list(_ height: CGFloat) -> some View {
        RoutePanel(size: $panel, room: height) {
            RouteTabs(tab: $tab)
            HStack(alignment: .firstTextBaseline) {
                Text(heading)
                    .font(.sofiaSans(size: 16, weight: .medium))
                    .foregroundStyle(RecordColor.body)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RouteCredit()
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 32)
        } content: {
            switch tab {
            case .suggested: suggested
            case .saved:     saved
            }
        }
        .overlay(alignment: .topTrailing) {
            if showsPin || showsWayBackHere {
                Button(action: backToHere) { MapCircleLabel(systemImage: "location") }
                    .accessibilityLabel("Search near me")
                    .padding(.trailing, 14)
                    .offset(y: -62)
            }
        }
    }

    /// After a search from somewhere else.
    private var showsWayBackHere: Bool {
        guard let origin, tab == .suggested, panel != .large else { return false }
        return origin.kind != .here
    }

    private func backToHere() {
        guard let position else { return }
        search(from: here(position))
    }

    private var heading: String {
        switch tab {
        case .saved:
            return store.saved.isEmpty ? "Saved routes" : format.savedCount(store.saved.count)
        case .suggested:
            guard let target = wish.target else { return "Suggested routes" }
            guard let origin else { return "Finding your position" }
            let loops = "\(format.loopLength(target)) loops \(origin.words)"
            switch answer {
            case .idle, .searching: return "Finding \(loops)"
            case .found where wish.isForWorkout && origin.kind == .here:
                return wish.workout.map { "For today: \(format.workoutTitle($0))" } ?? loops
            default: return loops.prefix(1).uppercased() + loops.dropFirst()
            }
        }
    }

    @ViewBuilder
    private var suggested: some View {
        if wish.target == nil {
            RouteMessage(symbol: "ruler", title: "How far do you want to run?",
                         message: "Pick a length to see loops that start near you.", button: "Choose Length") {
                picksLength = true
            }
        } else {
            switch answer {
            case .idle, .searching:
                RouteWaitNote(since: store.request == request ? store.searchedAt : nil)
                ForEach(0..<3, id: \.self) { _ in RouteCardPlaceholder() }
            case .found(let routes):
                ForEach(routes) { route in
                    card(route, caption: route.id == routes.first?.id && wish.isForWorkout
                         ? "Best match for today" : route.description)
                }
            case .shortestWayBack(let route):
                card(route, caption: route.description)
            case .none:
                RouteMessage(symbol: RouteSymbol.route, title: "No loops this long here",
                             message: "Try a shorter length, or move the map and search from another place.",
                             button: "Change Length") { picksLength = true }
            case .outsideMap:
                RouteMessage(symbol: "mappin.and.ellipse", title: "Not available here yet",
                             message: "Suggested routes work in Washington state for now. Your saved routes still work anywhere.",
                             button: "See Saved Routes") { withAnimation(.snappy) { tab = .saved } }
            case .failed(let reason?):
                RouteMessage(symbol: RouteSymbol.route, title: "Couldn't find routes", message: "\(reason).",
                             button: "Change Length") { picksLength = true }
            case .failed(nil):
                RouteMessage(symbol: connectivityStore.isOffline ? "wifi.exclamationmark" : "exclamationmark.triangle",
                             title: "Couldn't load routes",
                             message: connectivityStore.isOffline
                                ? "Check your connection and try again. Your saved routes are on this phone."
                                : "Something went wrong on our side. Please try again in a moment.",
                             button: "Try Again") { attempt += 1 }
            }
        }
    }

    @ViewBuilder
    private var saved: some View {
        if !store.saved.isEmpty {
            ForEach(store.saved) { route in
                card(route, caption: route.place ?? route.description, second: format.savedOn(route))
            }
        } else if store.hasLoadedSaved {
            RouteMessage(symbol: "bookmark", title: "No saved routes yet",
                         message: "Save a suggested route to run it again another day.",
                         button: "See Suggested Routes") { withAnimation(.snappy) { tab = .suggested } }
        } else if store.couldNotLoadSaved {
            RouteMessage(symbol: "wifi.exclamationmark", title: "Couldn't load your routes",
                         message: "Check your connection and try again.", button: "Try Again") {
                Task { await store.loadSaved(userId: authStore.userId, apiClient: apiClient) }
            }
        } else {
            ForEach(0..<3, id: \.self) { _ in RouteCardPlaceholder() }
        }
    }

    private func card(_ route: PlannedRoute, caption: String, second: String? = nil) -> some View {
        RouteCard(
            route: store.named(route), line: route.line, caption: caption, secondCaption: second, format: format,
            isPicked: route.id == marked?.id, isSaved: store.isSaved(route),
            onOpen: { open(route) }, onSave: { changeSaved(route) }
        )
    }

    private func changeSaved(_ route: PlannedRoute) {
        saveStep = store.isSaved(route) ? .remove(store.named(route)) : .name(route)
    }

    // MARK: - Details

    private func open(_ route: PlannedRoute?) {
        withAnimation(.snappy(duration: 0.3)) {
            opened = route
            if let route { lastOpenedId = route.id }
        }
        fit()
    }

    private func details(_ route: PlannedRoute) -> some View {
        let line = route.line
        return RouteDetails(route: store.named(route), line: line, subtitle: route.description, format: format) { along in
            camera.spot = along.flatMap { line?.coordinate(at: $0) }
            if camera.hidesSpot(clear: clear) { fit() }
        } buttons: {
            Button { changeSaved(route) } label: {
                HStack(spacing: 8) {
                    Image(systemName: store.isSaved(route) ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 16, weight: .semibold))
                    Text(store.isSaved(route) ? "Saved" : "Save")
                }
                .fixedSize()
            }
            .buttonStyle(RecordPillStyle(kind: .grey))
            .frame(width: 124)
            Button("Use This Route") {
                onUse(store.named(route))
                dismiss()
            }
            .buttonStyle(RecordPillStyle())
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { detailsHeight = $0 }
    }
}

// MARK: - Filters

private struct RouteFilters: View {
    @Binding var wish: RouteWish
    /// What the search uses when the athlete hasn't chosen.
    let terrain: RouteTerrain?
    let surface: RouteSurface?
    let format: RunFormat
    let onLength: () -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Button(action: onLength) { chip(wish.target.map(format.goalValue) ?? "Length") }
                    .accessibilityLabel("Length, \(wish.target.map(format.goalValue) ?? "not set")")
                Menu {
                    Picker("Terrain", selection: Binding { wish.terrain ?? terrain } set: { wish.terrain = $0 }) {
                        ForEach(RouteTerrain.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                } label: {
                    chip((wish.terrain ?? terrain)?.label ?? "Terrain")
                }
                Menu {
                    Picker("Surface", selection: Binding { wish.surface ?? surface } set: { wish.surface = $0 }) {
                        ForEach(RouteSurface.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                } label: {
                    chip((wish.surface ?? surface)?.label ?? "Surface")
                }
            }
            .padding(.horizontal, 14)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func chip(_ title: String) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.sofiaSans(size: 16, weight: .semibold))
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(RecordColor.text)
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .frame(height: 44)
        .background(RecordColor.background, in: Capsule())
        .overlay(Capsule().strokeBorder(RecordColor.line))
        .contentShape(Capsule())
    }
}

/// White button on the map, in both appearances.
private struct MapTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.sofiaSans(size: 16, weight: .bold))
            .foregroundStyle(RecordColor.ink)
            .padding(.horizontal, 22)
            .frame(height: 44)
            .background(.white, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Its tip marks where the routes would start.
private struct RoutePin: View {
    var body: some View {
        Image(systemName: "mappin")
            .font(.system(size: 40, weight: .semibold))
            .foregroundStyle(RecordColor.mapSymbol)
            .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            .offset(y: -20)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Says why it is taking a while, once it is.
struct RouteWaitNote: View {
    let since: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let waited = since.map { context.date.timeIntervalSince($0) } ?? 0
            if waited >= 8 {
                Text(waited < 35 ? "Longer routes can take up to half a minute."
                     : "Still looking. This one is taking longer than usual.")
                    .font(.sofiaSans(size: 15))
                    .foregroundStyle(RecordColor.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - Panel

enum RoutePanelSize: Int, Comparable {
    case small, medium, large

    func height(in room: CGFloat) -> CGFloat {
        switch self {
        case .small:  return 216
        case .medium: return max(room * 0.52, 216)
        case .large:  return room - 66
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A list over the map. Its top can be dragged; the rest scrolls.
private struct RoutePanel<Header: View, Content: View>: View {
    @Binding var size: RoutePanelSize
    let room: CGFloat
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content

    @GestureState private var dragged: CGFloat = 0

    private var height: CGFloat {
        min(max(size.height(in: room) - dragged, RoutePanelSize.small.height(in: room)), RoutePanelSize.large.height(in: room))
    }

    var body: some View {
        RecordPanel {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    Capsule()
                        .fill(RecordColor.handle)
                        .frame(width: 40, height: 5)
                    header
                }
                .padding(EdgeInsets(top: 12, leading: 14, bottom: 6, trailing: 14))
                .contentShape(Rectangle())
                .gesture(drag)
                .accessibilityElement(children: .contain)
                .accessibilityAction(named: size == .large ? "Show less" : "Show more") {
                    withAnimation(.snappy) { size = size == .large ? .medium : .large }
                }
                ScrollView {
                    VStack(spacing: 12) { content }
                        .padding(EdgeInsets(top: 2, leading: 14, bottom: 24, trailing: 14))
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(height: height, alignment: .top)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($dragged) { value, state, _ in state = value.translation.height }
            .onEnded { value in
                let end = size.height(in: room) - value.predictedEndTranslation.height
                let sizes: [RoutePanelSize] = [.small, .medium, .large]
                withAnimation(.snappy(duration: 0.3)) {
                    size = sizes.min { abs($0.height(in: room) - end) < abs($1.height(in: room) - end) } ?? .medium
                }
            }
    }
}

// MARK: - Previews

// The map itself stays blank in the canvas; it needs the simulator or a phone.
#if DEBUG
#Preview("Routes") {
    RoutesView(workout: .sample, goal: nil) { _ in }
}

#Preview("Filters") {
    RouteFilters(wish: .constant(RouteWish(workout: .sample, goal: nil)), terrain: .flat, surface: .any,
                 format: RunFormat(unit: .imperial)) {}
        .padding(.vertical)
        .background(Color(hex: "#22304D"))
}

#Preview("Waiting") {
    VStack(spacing: 12) {
        RouteWaitNote(since: Date().addingTimeInterval(-10))
        RouteCardPlaceholder()
    }
    .padding()
    .background(RecordColor.background)
}
#endif
