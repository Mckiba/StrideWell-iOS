//
//  RoutePieces.swift
//  Stridewell
//
//  Small parts shared by the route screens: cards, tabs, credit, the elevation
//  graph and the message shown when there is no list.
//

import SwiftUI

// MARK: - Credit

/// OpenStreetMap asks to be named beside every route made from its map, and
/// Mapbox beside its pictures where no map shows its logo.
struct RouteCredit: View {
    enum Look { case link, onMap }

    var look = Look.link
    var namesMapbox = false

    private static let openStreetMap = URL(string: "https://www.openstreetmap.org/copyright")!
    private static let mapbox = URL(string: "https://www.mapbox.com/about/maps")!

    var body: some View {
        HStack(spacing: 8) {
            if namesMapbox { link("© Mapbox", Self.mapbox) }
            link("© OpenStreetMap", Self.openStreetMap)
        }
        .fixedSize()
    }

    private func link(_ name: String, _ url: URL) -> some View {
        Link(destination: url) {
            switch look {
            case .link:
                Text(name)
                    .font(.sofiaSans(size: 13, weight: .medium))
                    .underline()
                    .foregroundStyle(RecordColor.link)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
            case .onMap:
                Text(name)
                    .font(.sofiaSans(size: 12, weight: .semibold))
                    .foregroundStyle(RecordColor.mapSymbol)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(RecordColor.mapButton.opacity(0.94), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .accessibilityLabel("Map data, \(name)")
    }
}

// MARK: - Suggested or saved

enum RouteTab: String, CaseIterable, Identifiable {
    case suggested = "Suggested"
    case saved = "Saved"

    var id: String { rawValue }
}

struct RouteTabs: View {
    @Binding var tab: RouteTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(RouteTab.allCases) { item in
                let isOn = tab == item
                Button { withAnimation(.snappy(duration: 0.2)) { tab = item } } label: {
                    Text(item.rawValue)
                        .font(.sofiaSans(size: 16, weight: .bold))
                        .foregroundStyle(isOn ? RecordColor.buttonText : RecordColor.text)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isOn ? RecordColor.button : .clear, in: RoundedRectangle(cornerRadius: 11))
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RecordColor.tile, in: RoundedRectangle(cornerRadius: 15))
    }
}

// MARK: - Card

struct RouteCard: View {
    let route: PlannedRoute
    let line: RouteLine?
    let caption: String
    var secondCaption: String?
    let format: RunFormat
    var isPicked = false
    let isSaved: Bool
    let onOpen: () -> Void
    let onSave: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 0) {
                RouteThumbnail(route: route, line: line)
                VStack(alignment: .leading, spacing: 5) {
                    Text(route.name)
                        .font(.sofiaSans(size: 18, weight: .heavy))
                        .lineLimit(2)
                        .padding(.trailing, 40)
                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            Image(systemName: "figure.run").font(.system(size: 14, weight: .semibold))
                            Text("\(format.distance(route.distance_m)) \(format.distanceUnit)")
                        }
                        Text("\(format.climb(route.climb_m)) \(format.climbUnit)")
                        Text(format.routeTime(route))
                    }
                    .font(.sofiaSans(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    ForEach([caption, secondCaption].compactMap { $0 }, id: \.self) { text in
                        Text(text)
                            .font(.sofiaSans(size: 15))
                            .foregroundStyle(RecordColor.label)
                            .lineLimit(2)
                    }
                }
                .foregroundStyle(RecordColor.text)
                .multilineTextAlignment(.leading)
                .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 10))
                Spacer(minLength: 0)
            }
            .frame(minHeight: secondCaption == nil ? 108 : 126)
            .fixedSize(horizontal: false, vertical: true)
            .background(RecordColor.background)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(isPicked ? RecordColor.route : RecordColor.line, lineWidth: isPicked ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .overlay(alignment: .topTrailing) {
            Button(action: onSave) {
                Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isSaved ? RecordColor.link : RecordColor.label)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .padding(EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 2))
            .accessibilityLabel(isSaved ? "Remove \(route.name) from saved routes" : "Save \(route.name)")
        }
    }
}

/// Stands in for a card while routes are being found.
struct RouteCardPlaceholder: View {
    @State private var isDim = false

    var body: some View {
        HStack(spacing: 14) {
            RecordColor.tile.frame(width: RouteThumbnail.size.width)
            VStack(alignment: .leading, spacing: 12) {
                bar(168, 16)
                bar(200, 13)
                bar(120, 13)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 108)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(RecordColor.line) }
        .opacity(isDim ? 0.5 : 1)
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { isDim = true } }
        .accessibilityHidden(true)
    }

    private func bar(_ width: CGFloat, _ height: CGFloat) -> some View {
        Capsule().fill(RecordColor.tile).frame(maxWidth: width).frame(height: height)
    }
}

// MARK: - No list

struct RouteMessage: View {
    let symbol: String
    let title: String
    let message: String
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(RecordColor.link)
                .frame(width: 64, height: 64)
                .background(RecordColor.tile, in: Circle())
                .padding(.bottom, 18)
                .accessibilityHidden(true)
            Text(title)
                .font(.sofiaSans(size: 22, weight: .heavy))
                .foregroundStyle(RecordColor.text)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.sofiaSans(size: 17))
                .foregroundStyle(RecordColor.body)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 24)
            Button(button, action: action).buttonStyle(RecordPillStyle())
        }
        .multilineTextAlignment(.center)
        .padding(EdgeInsets(top: 22, leading: 16, bottom: 16, trailing: 16))
        .frame(maxWidth: .infinity)
    }
}

extension RouteMessage {
    /// For a place without suggested routes.
    static func outsideMap(_ coverage: String?, seeSaved: @escaping () -> Void) -> RouteMessage {
        RouteMessage(symbol: "mappin.and.ellipse", title: "Not available here yet",
                     message: "\(coverage ?? "Suggested routes don't cover this place yet.") Your saved routes still work anywhere.",
                     button: "See Saved Routes", action: seeSaved)
    }
}

// MARK: - Elevation

/// The route's height from start to finish; what has been run is blue. A finger
/// on it reads the height at one place.
struct RouteElevationGraph: View {
    let line: RouteLine
    /// Metres from the start; nil when the route isn't being run.
    var along: Double?
    let format: RunFormat
    var height: CGFloat = 104
    /// Metres from the start under the finger, and nil once it lifts.
    var onTouch: ((Double?) -> Void)?

    @GestureState private var touched: Double?

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text("Elevation")
                Spacer()
                Text(touched.flatMap { format.height(on: line, at: $0) } ?? format.heights(line.elevation) ?? "")
            }
            GeometryReader { room in
                Canvas { context, size in draw(context, size) }
                    .contentShape(Rectangle())
                    .gesture(touch(across: room.size.width), isEnabled: onTouch != nil)
            }
            .frame(height: height)
            HStack {
                Text("0 \(format.distanceUnit)")
                Spacer()
                Text(mark(line.length / 2))
                Spacer()
                Text(mark(line.length))
            }
        }
        .font(.sofiaSans(size: 14).monospacedDigit())
        .foregroundStyle(RecordColor.label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Elevation, \(format.heights(line.elevation) ?? "unknown")")
        .onChange(of: touched) { onTouch?(touched) }
        .onDisappear { onTouch?(nil) }
    }

    private func touch(across width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0).updating($touched) { value, touched, _ in
            touched = min(max(value.location.x / max(width, 1), 0), 1) * line.length
        }
    }

    private func mark(_ metres: Double) -> String {
        String(format: "%.1f \(format.distanceUnit)", FormatUtils.distanceValue(metres, unit: format.unit))
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        guard let low = line.elevation.min(), let high = line.elevation.max() else { return }
        // A flat route looks flat, not like a mountain range.
        let span = max((high - low) * 1.24, 12), middle = (high + low) / 2
        func point(_ metres: Double) -> CGPoint {
            let share = ((line.elevation(at: metres) ?? low) - middle) / span + 0.5
            return CGPoint(x: metres / line.length * size.width, y: size.height - 6 - share * (size.height - 14))
        }
        func points(_ from: Double, _ to: Double) -> [CGPoint] {
            let steps = max(Int((to - from) / line.length * 180), 1)
            return (0...steps).map { point(from + (to - from) * Double($0) / Double(steps)) }
        }
        func stretch(_ from: Double, _ to: Double, _ color: Color, _ fill: Double) {
            guard to > from else { return }
            let top = points(from, to)
            var area = Path()
            area.addLines([CGPoint(x: top[0].x, y: size.height)] + top + [CGPoint(x: top[top.count - 1].x, y: size.height)])
            context.fill(area, with: .color(color.opacity(fill)))
            var edge = Path()
            edge.addLines(top)
            context.stroke(edge, with: .color(color), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
        }

        let here = min(max(along ?? 0, 0), line.length)
        stretch(here, line.length, RecordColor.route, 0.2)
        stretch(0, here, RecordColor.blue, 0.28)
        var base = Path()
        base.addLines([CGPoint(x: 0, y: size.height - 0.5), CGPoint(x: size.width, y: size.height - 0.5)])
        context.stroke(base, with: .color(RecordColor.line), lineWidth: 1)
        func dot(_ metres: Double, _ color: Color) {
            let place = point(metres)
            var drop = Path()
            drop.addLines([place, CGPoint(x: place.x, y: size.height)])
            context.stroke(drop, with: .color(RecordColor.text), lineWidth: 1.5)
            let dot = CGRect(x: min(max(place.x, 8), size.width - 8) - 7, y: place.y - 7, width: 14, height: 14)
            context.fill(Path(ellipseIn: dot), with: .color(color))
            context.stroke(Path(ellipseIn: dot), with: .color(.white), lineWidth: 2.6)
        }
        if along != nil { dot(here, RecordColor.blue) }
        if let touched { dot(touched, RecordColor.route) }
    }
}

// MARK: - Details

/// One route, over its map: numbers, elevation and what can be done with it.
struct RouteDetails<Buttons: View>: View {
    let route: PlannedRoute
    let line: RouteLine?
    let subtitle: String
    let format: RunFormat
    /// Metres from the start under a finger on the elevation graph.
    var onTouch: ((Double?) -> Void)?
    @ViewBuilder var buttons: Buttons

    var body: some View {
        RecordPanel {
            VStack(alignment: .leading, spacing: 18) {
                Capsule()
                    .fill(RecordColor.handle)
                    .frame(width: 40, height: 5)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(route.name)
                        .font(.sofiaSans(size: 26, weight: .heavy))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    HStack {
                        Text(subtitle)
                            .font(.sofiaSans(size: 16))
                            .foregroundStyle(RecordColor.body)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        RouteCredit()
                    }
                }
                .padding(.horizontal, 4)
                HStack(alignment: .firstTextBaseline) {
                    ForEach(format.routeStats(route)) { stat in
                        VStack(spacing: 0) {
                            RunStatValue(stat: stat, size: 32, unitSize: 17)
                            Text(stat.label)
                                .font(.sofiaSans(size: 15))
                                .foregroundStyle(RecordColor.label)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
                if let line, line.elevation.count > 1 {
                    RouteElevationGraph(line: line, format: format, height: 88, onTouch: onTouch)
                }
                HStack(spacing: 10) { buttons }
            }
            .foregroundStyle(RecordColor.text)
            .padding(EdgeInsets(top: 12, leading: 18, bottom: 10, trailing: 18))
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Details") {
    VStack {
        Spacer()
        RouteDetails(route: .sample, line: PlannedRoute.sample.line, subtitle: PlannedRoute.sample.description,
                     format: RunFormat(unit: .imperial)) {
            Button {} label: { Label("Save", systemImage: "bookmark") }
                .buttonStyle(RecordPillStyle(kind: .grey))
                .frame(width: 128)
            Button("Use This Route") {}.buttonStyle(RecordPillStyle())
        }
    }
    .background(Color(hex: "#22304D"))
}

#Preview("Cards") {
    ScrollView {
        VStack(spacing: 12) {
            RouteTabs(tab: .constant(.suggested))
            HStack { RouteCredit(); RouteCredit(look: .onMap) }
            RouteCard(route: .sample, line: PlannedRoute.sample.line, caption: "Best match for today", format: RunFormat(unit: .imperial),
                      isPicked: true, isSaved: false, onOpen: {}, onSave: {})
            RouteCard(route: .sample, line: PlannedRoute.sample.line, caption: "Seattle, Washington",
                      secondCaption: "Created on December 21, 2026", format: RunFormat(unit: .imperial),
                      isSaved: true, onOpen: {}, onSave: {})
            RouteCardPlaceholder()
            if let line = PlannedRoute.sample.line {
                RouteElevationGraph(line: line, format: RunFormat(unit: .imperial))
                RouteElevationGraph(line: line, along: 4000, format: RunFormat(unit: .imperial))
            }
        }
        .padding()
    }
    .background(RecordColor.background)
}

#Preview("Message") {
    RouteMessage(symbol: "bookmark", title: "No saved routes yet",
                 message: "Save a suggested route to run it again another day.", button: "See Suggested Routes") {}
        .background(RecordColor.background)
}
#endif
