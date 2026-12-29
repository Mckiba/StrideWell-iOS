//
//  RunMapView.swift
//  Stridewell
//
//  The recording screens' map: the athlete's position and the line run so far.
//

import CoreLocation
import MapboxMaps
import SwiftUI

enum RunMapLook: String, CaseIterable, Identifiable {
    /// Follows the appearance. Its stored name is older than light mode.
    case standard = "night"
    case outdoors, satellite

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard:  return "Standard"
        case .outdoors:  return "Outdoors"
        case .satellite: return "Satellite"
        }
    }

    func style(_ appearance: ColorScheme) -> MapStyle {
        switch self {
        case .standard:  return .standard(lightPreset: appearance == .dark ? .night : .day)
        case .outdoors:  return .outdoors
        case .satellite: return .standardSatellite(lightPreset: .day)
        }
    }

    /// Whether lines on it need a dark edge to stand out.
    func isDark(_ appearance: ColorScheme) -> Bool {
        switch self {
        case .standard:  return appearance == .dark
        case .outdoors:  return false
        case .satellite: return true
        }
    }
}

/// Where the map looks. Shared by the map and the buttons around it.
@Observable
final class RunMapCamera {
    var viewport: Viewport
    fileprivate(set) var bearing = 0.0

    /// Where the Mapbox logo goes, inside the safe area. It has to stay in sight.
    fileprivate(set) var logo: CGPoint

    /// Points hidden by the panel at the bottom.
    @ObservationIgnored private var covered: CGFloat
    /// The way the athlete runs is up, instead of north.
    @ObservationIgnored private var isCourseUp = false

    init(covered: CGFloat = 0, logo: CGPoint = CGPoint(x: 14, y: 2)) {
        self.covered = covered
        self.logo = logo
        viewport = Self.following(covered: covered, isCourseUp: false)
    }

    private static func following(covered: CGFloat, isCourseUp: Bool) -> Viewport {
        .followPuck(zoom: 16.5, bearing: isCourseUp ? .course : .constant(0), pitch: 45).padding(.bottom, covered)
    }

    func recenter() {
        withViewportAnimation(.default(maxDuration: 0.6)) {
            viewport = Self.following(covered: covered, isCourseUp: isCourseUp)
        }
    }

    func turn(courseUp: Bool) {
        isCourseUp = courseUp
        recenter()
    }

    /// Back to the athlete first, then between the two ways of facing.
    func switchFacing() {
        turn(courseUp: viewport.followPuck == nil ? isCourseUp : !isCourseUp)
    }

    func cover(_ height: CGFloat) {
        guard abs(height - covered) > 1 else { return }
        covered = height
        if viewport.followPuck != nil { recenter() }
    }

    /// Fits a finished run.
    func show(_ path: [[CLLocationCoordinate2D]], covered: CGFloat) {
        viewport = .overview(
            geometry: MultiLineString(path),
            geometryPadding: EdgeInsets(top: 90, leading: 40, bottom: covered + 40, trailing: 40)
        )
    }
}

struct RunMapView: View {
    let path: [[CLLocationCoordinate2D]]
    var route: RouteLine?
    /// Shows the way from the athlete to the start of the route.
    var leadsToStart = false
    var showsPosition = true
    /// Points the marker the way the athlete runs instead of the way the phone faces.
    var isMoving = false
    var look = RunMapLook.standard
    @Bindable var camera: RunMapCamera

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Map(viewport: $camera.viewport) {
            if let route { RouteMapLine(line: route, isDark: look.isDark(colorScheme)) }
            if leadsToStart, let start = route?.coordinates.first {
                WayToStart(from: path.last?.last, start: start, isDark: look.isDark(colorScheme))
            }
            RunPathLine(path: path)
            if showsPosition { PositionMarker.puck(bearing: isMoving ? .course : .heading) }
        }
        .mapStyle(look.style(colorScheme))
        .ornamentOptions(.recording(logo: camera.logo))
        .onCameraChanged { change in
            if abs(change.cameraState.bearing - camera.bearing) > 1 { camera.bearing = change.cameraState.bearing }
        }
        .ignoresSafeArea()
        .accessibilityLabel("Map")
    }
}

/// The ground covered so far.
struct RunPathLine: MapContent {
    let path: [[CLLocationCoordinate2D]]

    var body: some MapContent {
        if path.contains(where: { $0.count > 1 }) {
            GeoJSONSource(id: "run-path")
                .data(.geometry(.multiLineString(MultiLineString(path.filter { $0.count > 1 }))))
            LineLayer(id: "run-path-edge", source: "run-path")
                .lineColor(.white)
                .lineWidth(8)
                .lineCap(.round)
                .lineJoin(.round)
                .lineEmissiveStrength(1)
            LineLayer(id: "run-path-line", source: "run-path")
                .lineColor(StyleColor(UIColor(hex: "#3684FC")))
                .lineWidth(5)
                .lineCap(.round)
                .lineJoin(.round)
                .lineEmissiveStrength(1)
        }
    }
}

extension OrnamentOptions {
    /// Only what Mapbox asks for: its logo and the credits beside it.
    static func recording(logo: CGPoint) -> OrnamentOptions {
        OrnamentOptions(
            scaleBar: ScaleBarViewOptions(visibility: .hidden),
            compass: CompassViewOptions(visibility: .hidden),
            logo: LogoViewOptions(position: .topLeading, margins: logo),
            attributionButton: AttributionButtonOptions(
                position: .topLeading, margins: CGPoint(x: logo.x + 80, y: logo.y - 20)
            )
        )
    }
}

enum PositionMarker {
    static func puck(bearing: PuckBearing) -> Puck2D {
        Puck2D(bearing: bearing)
            .topImage(nothing)
            .bearingImage(arrow)
            .shadowImage(halo)
    }

    /// Without this the standard dot covers the arrow.
    static let nothing = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }

    static let halo = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 60)).image { context in
        UIColor(hex: "#3684FC").withAlphaComponent(0.35).setFill()
        context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 60, height: 60))
    }

    static let arrow = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 36)).image { _ in
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 16, y: 4))
        path.addLine(to: CGPoint(x: 28, y: 31))
        path.addLine(to: CGPoint(x: 16, y: 25))
        path.addLine(to: CGPoint(x: 4, y: 31))
        path.close()
        path.lineWidth = 4
        path.lineJoinStyle = .round
        UIColor.white.setStroke()
        path.stroke()
        UIColor(hex: "#3684FC").setFill()
        path.fill()
    }
}

// MARK: - Logo

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// The screen the map fills, without the safe area.
    static var recordMap: NamedCoordinateSpace { .named("recordMap") }
}

extension View {
    /// Puts the Mapbox logo at the start of this row, whatever stands above it.
    func linesUpMapLogo(_ camera: RunMapCamera) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.frame(in: .recordMap).minY } action: {
            camera.logo = CGPoint(x: 14, y: $0 + 4)
        }
    }
}

// MARK: - Buttons on the map

struct RunMapLookMenu: View {
    @Binding var look: RunMapLook

    var body: some View {
        Menu {
            Picker("Map style", selection: $look) {
                ForEach(RunMapLook.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            MapCircleLabel(systemImage: "square.3.layers.3d")
        }
        .accessibilityLabel("Map style")
    }
}

struct RunRecenterButton: View {
    let camera: RunMapCamera

    var body: some View {
        Button { camera.recenter() } label: { MapCircleLabel(systemImage: "location") }
            .accessibilityLabel("Re-center map")
    }
}

/// Points north. Tapping it turns the map that way, or on a route between that
/// and the way the athlete runs.
struct RunCompass: View {
    let camera: RunMapCamera
    var canTurn = false

    var body: some View {
        Button { canTurn ? camera.switchFacing() : camera.recenter() } label: {
            VStack(spacing: 0) {
                Image(systemName: "triangle.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(Color(hex: "#FF6A4D"))
                Text("N")
                    .font(.sofiaSans(size: 15, weight: .bold))
                    .foregroundStyle(RecordColor.mapSymbol)
                Image(systemName: "triangle.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(Color(hex: "#9AA3B5"))
                    .rotationEffect(.degrees(180))
            }
            .rotationEffect(.degrees(-camera.bearing))
            .frame(width: 48, height: 48)
            .background(RecordColor.mapButton.opacity(0.94), in: Circle())
            .overlay(Circle().strokeBorder(RecordColor.mapSymbol.opacity(0.14)))
        }
        .accessibilityLabel(canTurn ? "Compass, turn the map" : "Compass, turn the map north")
    }
}

// MARK: - Preview

// The map itself stays blank in the canvas; it needs the simulator or a phone.
#Preview("Map buttons") {
    let camera = RunMapCamera()
    HStack(spacing: 20) {
        RunCompass(camera: camera)
        RunMapLookMenu(look: .constant(.standard))
        RunRecenterButton(camera: camera)
    }
    .padding(40)
    .background(Color(hex: "#22304D"))
}
