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

    init(covered: CGFloat = 0, logo: CGPoint = CGPoint(x: 14, y: 2)) {
        self.covered = covered
        self.logo = logo
        viewport = Self.following(covered: covered)
    }

    private static func following(covered: CGFloat) -> Viewport {
        .followPuck(zoom: 16.5, bearing: .constant(0), pitch: 45).padding(.bottom, covered)
    }

    func recenter() {
        withViewportAnimation(.default(maxDuration: 0.6)) {
            viewport = Self.following(covered: covered)
        }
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
    var showsPosition = true
    /// Points the marker the way the athlete runs instead of the way the phone faces.
    var isMoving = false
    var look = RunMapLook.standard
    @Bindable var camera: RunMapCamera

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Map(viewport: $camera.viewport) {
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
            if showsPosition {
                Puck2D(bearing: isMoving ? .course : .heading)
                    .topImage(PositionMarker.nothing)
                    .bearingImage(PositionMarker.arrow)
                    .shadowImage(PositionMarker.halo)
            }
        }
        .mapStyle(look.style(colorScheme))
        .ornamentOptions(OrnamentOptions(
            scaleBar: ScaleBarViewOptions(visibility: .hidden),
            compass: CompassViewOptions(visibility: .hidden),
            logo: LogoViewOptions(position: .topLeading, margins: camera.logo),
            attributionButton: AttributionButtonOptions(
                position: .topLeading, margins: CGPoint(x: camera.logo.x + 80, y: camera.logo.y - 20)
            )
        ))
        .onCameraChanged { change in
            if abs(change.cameraState.bearing - camera.bearing) > 1 { camera.bearing = change.cameraState.bearing }
        }
        .ignoresSafeArea()
        .accessibilityLabel("Map")
    }
}

private enum PositionMarker {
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

/// Points north; tapping it turns the map back that way.
struct RunCompass: View {
    let camera: RunMapCamera

    var body: some View {
        Button { camera.recenter() } label: {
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
        .accessibilityLabel("Compass, turn the map north")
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
