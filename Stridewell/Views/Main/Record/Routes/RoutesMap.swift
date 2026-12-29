//
//  RoutesMap.swift
//  Stridewell
//
//  The map while choosing a route: the picked route, the others in grey and
//  where the search starts.
//

import CoreLocation
import MapboxMaps
import SwiftUI

@Observable
final class RoutesCamera {
    var viewport: Viewport

    /// The place under a finger on the elevation graph.
    var spot: CLLocationCoordinate2D?

    /// The place on the map under a point of the screen.
    @ObservationIgnored fileprivate(set) var coordinate: (CGPoint) -> CLLocationCoordinate2D? = { _ in nil }
    @ObservationIgnored fileprivate var point: (CLLocationCoordinate2D) -> CGPoint? = { _ in nil }
    @ObservationIgnored fileprivate var size = CGSize.zero

    /// Following the position begins with the whole globe, so the map opens at
    /// the place itself when it is known.
    init(near place: CLLocationCoordinate2D? = nil) {
        viewport = place.map { .camera(center: $0, zoom: 13, bearing: 0, pitch: 0) }
            ?? .followPuck(zoom: 13, bearing: .constant(0))
    }

    /// True once the athlete has moved the map themselves.
    var isMoved: Bool { viewport.isIdle }

    /// Whether the athlete moved the map so that the spot is off it, or behind the panel.
    func hidesSpot(clear: SwiftUI.EdgeInsets) -> Bool {
        guard isMoved, let spot, let point = point(spot) else { return false }
        return !CGRect(x: 0, y: clear.top, width: size.width, height: size.height - clear.top - clear.bottom)
            .contains(point)
    }

    /// Fits lines into what the controls, the panel and the safe area leave free.
    func show(_ lines: [[CLLocationCoordinate2D]], clear: SwiftUI.EdgeInsets) {
        withViewportAnimation(.easeInOut(duration: 0.5)) {
            viewport = .overview(geometry: MultiLineString(lines), geometryPadding: clear, maxZoom: 16)
        }
    }

    /// Shows about as much ground as a loop of this length needs.
    func show(around center: CLLocationCoordinate2D, loop metres: Double, clear: SwiftUI.EdgeInsets) {
        let metresPerPoint = metres / 2.2 / 300
        let zoom = log2(78271.5 * cos(center.latitude * .pi / 180) / metresPerPoint)
        withViewportAnimation(.easeInOut(duration: 0.5)) {
            viewport = .camera(center: center, zoom: min(max(zoom, 9), 14.5), bearing: 0, pitch: 0).padding(clear)
        }
    }
}

struct RoutesMap: View {
    let picked: RouteLine?
    var others: [RouteLine] = []
    /// The run so far.
    var path: [[CLLocationCoordinate2D]] = []
    /// Set while a search is under way.
    var searchCenter: CLLocationCoordinate2D?
    let look: RunMapLook
    /// Where the Mapbox logo goes, in the safe area.
    var logo = CGPoint(x: 14, y: 2)
    @Bindable var camera: RoutesCamera

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        MapReader { proxy in
            Map(viewport: $camera.viewport) {
                if !others.isEmpty { OtherRoutes(lines: others, isDark: look.isDark(colorScheme)) }
                if let picked {
                    RouteMapLine(line: picked, isDark: look.isDark(colorScheme))
                    // The flag marks both ends of a loop.
                    if !picked.isLoop, let start = picked.coordinates.first { RouteStartDot(start: start) }
                }
                RunPathLine(path: path)
                if let searchCenter {
                    MapViewAnnotation(coordinate: searchCenter) { SearchPulse() }
                        .allowOverlap(true)
                        .allowOverlapWithPuck(true)
                }
                PositionMarker.puck(bearing: .heading)
                if let spot = camera.spot { RouteSpot(place: spot) }
            }
            .mapStyle(look.style(colorScheme))
            .ornamentOptions(.recording(logo: logo))
            // A map that has just opened takes the safe area for zero, so the pages count it in.
            .usesSafeAreaInsetsAsPadding(false)
            .onAppear {
                camera.coordinate = { proxy.map?.coordinate(for: $0) }
                camera.point = { proxy.map?.point(for: $0) }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { camera.size = $0 }
        .ignoresSafeArea()
        .accessibilityLabel("Map")
    }
}

/// Rings spreading from where the routes will start.
private struct SearchPulse: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let period = 2.4

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let turn = context.date.timeIntervalSinceReferenceDate / Self.period
            ZStack {
                ForEach(0..<2) { index in
                    ring(reduceMotion ? 0.4 + Double(index) * 0.3
                         : (turn + Double(index) / 2).truncatingRemainder(dividingBy: 1))
                }
            }
        }
        .frame(width: 170, height: 170)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// From 0, just begun, to 1, faded out.
    private func ring(_ spread: Double) -> some View {
        Circle()
            .stroke(RecordColor.blue, lineWidth: 2.5)
            .scaleEffect(0.3 + 0.7 * spread)
            .opacity(1 - spread)
    }
}
