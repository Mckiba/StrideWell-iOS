//
//  RouteMapLine.swift
//  Stridewell
//
//  A route on the map: its line, arrows showing which way it goes and a flag at
//  the end. Also its small picture for the lists.
//

import CoreLocation
import MapboxMaps
import SwiftUI

struct RouteMapLine: MapContent {
    let line: RouteLine
    let isDark: Bool

    var body: some MapContent {
        GeoJSONSource(id: "route")
            .data(.geometry(.lineString(LineString(line.coordinates))))
        LineLayer(id: "route-edge", source: "route")
            .lineColor(StyleColor(isDark ? UIColor(hex: "#12182A") : .white))
            .lineWidth(10)
            .lineCap(.round)
            .lineJoin(.round)
            .lineEmissiveStrength(1)
        LineLayer(id: "route-line", source: "route")
            .lineColor(StyleColor(UIColor(RecordColor.route)))
            .lineWidth(6.5)
            .lineCap(.round)
            .lineJoin(.round)
            .lineEmissiveStrength(1)
        StyleImage(id: isDark ? "route-arrow-dark" : "route-arrow-light", image: isDark ? RouteMark.whiteArrow : RouteMark.inkArrow)
        SymbolLayer(id: "route-arrows", source: "route")
            .iconImage(isDark ? "route-arrow-dark" : "route-arrow-light")
            .symbolPlacement(.line)
            .symbolSpacing(70)
            .iconAllowOverlap(true)
            .iconIgnorePlacement(true)
            .iconEmissiveStrength(1)
        if let end = line.coordinates.last {
            GeoJSONSource(id: "route-end").data(.geometry(.point(Point(end))))
            StyleImage(id: "route-flag", image: RouteMark.flag)
            SymbolLayer(id: "route-end-flag", source: "route-end")
                .iconImage("route-flag")
                .iconAllowOverlap(true)
                .iconIgnorePlacement(true)
                .iconEmissiveStrength(1)
        }
    }
}

/// Routes that could be picked instead, in grey.
struct OtherRoutes: MapContent {
    let lines: [RouteLine]
    let isDark: Bool

    var body: some MapContent {
        GeoJSONSource(id: "other-routes")
            .data(.geometry(.multiLineString(MultiLineString(lines.map(\.coordinates)))))
        LineLayer(id: "other-routes-line", source: "other-routes")
            .lineColor(StyleColor(UIColor(hex: isDark ? "#93A0BA" : "#8A93A6")))
            .lineWidth(4)
            .lineCap(.round)
            .lineJoin(.round)
            .lineEmissiveStrength(1)
    }
}

/// A dotted line to where the route begins.
struct WayToStart: MapContent {
    let from: CLLocationCoordinate2D?
    let start: CLLocationCoordinate2D
    let isDark: Bool

    var body: some MapContent {
        if let from {
            GeoJSONSource(id: "way-to-start").data(.geometry(.lineString(LineString([from, start]))))
            LineLayer(id: "way-to-start-line", source: "way-to-start")
                .lineColor(StyleColor(isDark ? .white : UIColor(hex: "#161815")))
                .lineWidth(4)
                .lineCap(.round)
                .lineDashArray([0.1, 2.4])
                .lineEmissiveStrength(1)
        }
        RouteStartDot(start: start)
    }
}

struct RouteStartDot: MapContent {
    let start: CLLocationCoordinate2D

    var body: some MapContent {
        GeoJSONSource(id: "route-start").data(.geometry(.point(Point(start))))
        StyleImage(id: "route-start-mark", image: RouteMark.start)
        SymbolLayer(id: "route-start-dot", source: "route-start")
            .iconImage("route-start-mark")
            .iconAllowOverlap(true)
            .iconIgnorePlacement(true)
            .iconEmissiveStrength(1)
    }
}

/// The place under a finger on the elevation graph.
struct RouteSpot: MapContent {
    let place: CLLocationCoordinate2D

    var body: some MapContent {
        MapViewAnnotation(coordinate: place) {
            Circle()
                .fill(RecordColor.route)
                .stroke(.white, lineWidth: 3.5)
                .frame(width: 22, height: 22)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .allowOverlap(true)
        .allowOverlapWithPuck(true)
    }
}

// MARK: - Marks

enum RouteMark {
    static let whiteArrow = arrow(.white)
    static let inkArrow = arrow(UIColor(hex: "#161815"))

    /// Points east, which on a line is the way it goes.
    private static func arrow(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 12, height: 14)).image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 4, y: 2.5))
            path.addLine(to: CGPoint(x: 8.5, y: 7))
            path.addLine(to: CGPoint(x: 4, y: 11.5))
            path.lineWidth = 2.2
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            color.setStroke()
            path.stroke()
        }
    }

    static let start = UIGraphicsImageRenderer(size: CGSize(width: 21, height: 21)).image { context in
        let circle = CGRect(x: 0, y: 0, width: 21, height: 21)
        UIColor.white.setFill()
        context.cgContext.fillEllipse(in: circle)
        UIColor(RecordColor.routeStart).setFill()
        context.cgContext.fillEllipse(in: circle.insetBy(dx: 2.5, dy: 2.5))
    }

    static let flag = flag(diameter: 26)

    static func flag(diameter: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter)).image { context in
            let circle = CGRect(x: 0, y: 0, width: diameter, height: diameter).insetBy(dx: 1, dy: 1)
            UIColor.white.setFill()
            UIColor(hex: "#161815").setStroke()
            context.cgContext.setLineWidth(diameter * 0.08)
            context.cgContext.fillEllipse(in: circle)
            context.cgContext.strokeEllipse(in: circle)
            let symbol = UIImage(systemName: "flag.fill", withConfiguration: UIImage.SymbolConfiguration(
                pointSize: diameter * 0.42, weight: .bold))?.withTintColor(UIColor(hex: "#161815"), renderingMode: .alwaysOriginal)
            if let symbol {
                symbol.draw(at: CGPoint(x: (diameter - symbol.size.width) / 2, y: (diameter - symbol.size.height) / 2))
            }
        }
    }
}

// MARK: - Picture for the lists

/// The route on a small light map, or just its line until that is drawn.
struct RouteThumbnail: View {
    let route: PlannedRoute
    let line: RouteLine?

    @State private var picture: UIImage?

    static let size = CGSize(width: 100, height: 126)

    var body: some View {
        // An overlay, so that the picture doesn't change the height of the card.
        Color(hex: "#ECEEE9").overlay {
            if let picture {
                Image(uiImage: picture)
            } else if let line {
                RunLinesShape(lines: [line.coordinates])
                    .stroke(RecordColor.route, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                    .padding(16)
            }
        }
        .frame(width: Self.size.width)
        .frame(maxHeight: .infinity)
        .clipped()
        .accessibilityHidden(true)
        .task(id: route.id) {
            guard let line else { return }
            picture = await RoutePictures.picture(of: line, id: route.id)
        }
    }
}

enum RoutePictures {
    private static let kept = NSCache<NSString, UIImage>()
    /// One map is drawn at a time.
    private static var last: Task<Void, Never>?

    static func picture(of line: RouteLine, id: String) async -> UIImage? {
        if let picture = kept.object(forKey: id as NSString) { return picture }
        let previous = last
        let task = Task { () -> UIImage? in
            await previous?.value
            guard !Task.isCancelled else { return nil }
            return await draw(line)
        }
        last = Task { _ = await task.value }
        let picture = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if let picture { kept.setObject(picture, forKey: id as NSString) }
        return picture
    }

    private static func draw(_ line: RouteLine) async -> UIImage? {
        // Credited beside the lists, where there is room for it.
        let snapshotter = Snapshotter(options: MapSnapshotOptions(
            size: RouteThumbnail.size, pixelRatio: 3, showsLogo: false, showsAttribution: false
        ))
        snapshotter.styleURI = StyleURI(rawValue: "mapbox://styles/mapbox/outdoors-v12")
        snapshotter.setCamera(to: snapshotter.camera(
            for: line.coordinates, padding: UIEdgeInsets(top: 26, left: 13, bottom: 26, right: 13), bearing: 0, pitch: 0
        ))
        let result: UIImage? = await withCheckedContinuation { continuation in
            snapshotter.start { overlay in
                mark(line, on: overlay)
            } completion: { result in
                continuation.resume(returning: try? result.get())
            }
        }
        withExtendedLifetime(snapshotter) {}
        return result
    }

    private static func mark(_ line: RouteLine, on overlay: SnapshotOverlay) {
        let points = line.coordinates.map(overlay.pointForCoordinate)
        guard let first = points.first, let end = points.last else { return }
        let context = overlay.context
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(2.8)
        context.setStrokeColor(UIColor(RecordColor.route).cgColor)
        context.addLines(between: points)
        context.strokePath()
        if !line.isLoop {
            UIGraphicsPushContext(context)
            RouteMark.flag(diameter: 16).draw(at: CGPoint(x: end.x - 8, y: end.y - 8))
            UIGraphicsPopContext()
        }
        let dot = CGRect(x: first.x - 4.5, y: first.y - 4.5, width: 9, height: 9)
        context.setFillColor(UIColor.white.cgColor)
        context.fillEllipse(in: dot)
        context.setFillColor(UIColor(RecordColor.routeStart).cgColor)
        context.fillEllipse(in: dot.insetBy(dx: 1.8, dy: 1.8))
    }
}
