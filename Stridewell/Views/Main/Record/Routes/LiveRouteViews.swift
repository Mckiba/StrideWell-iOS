//
//  LiveRouteViews.swift
//  Stridewell
//
//  The route on the live screen: what is left of it, when the athlete is off
//  it, and its part of the pulled-up panel.
//

import SwiftUI

/// The route being followed.
struct LiveRoute: Equatable {
    let route: PlannedRoute
    let line: RouteLine
    let progress: RouteProgress
    var isMuted = false
    /// For a few seconds at its end.
    var showsFinished = false

    @MainActor
    init?(_ recorder: RunRecorder) {
        guard let route = recorder.route, let line = recorder.routeLine, let progress = recorder.routeProgress else { return nil }
        self.init(route: route, line: line, progress: progress, isMuted: recorder.isOffRouteMuted,
                  showsFinished: recorder.showsRouteFinished)
    }

    init(route: PlannedRoute, line: RouteLine, progress: RouteProgress, isMuted: Bool = false, showsFinished: Bool = false) {
        self.route = route
        self.line = line
        self.progress = progress
        self.isMuted = isMuted
        self.showsFinished = showsFinished
    }

    var isFinished: Bool { progress.phase == .finished }

    var isBeforeStart: Bool {
        if case .toStart = progress.phase { return true }
        return false
    }
}

// MARK: - Chip

struct RouteChip: View {
    let live: LiveRoute
    let format: RunFormat

    /// The banner says the rest.
    static func isShown(_ live: LiveRoute) -> Bool {
        live.progress.isOffRoute ? live.isMuted : live.progress.phase == .following
    }

    var body: some View {
        if live.progress.isOffRoute {
            if live.isMuted { chip("bell.slash", "Off route, muted", RecordColor.ink) }
        } else if live.progress.phase == .following {
            let left = format.leftOnRoute(live.progress)
            chip(RouteSymbol.route, "\(left.value) \(left.unit) left on route", Color(hex: "#C24A0A"))
        }
    }

    private func chip(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
            Text(text).font(.sofiaSans(size: 15, weight: .semibold).monospacedDigit())
        }
        .mapChip(text)
    }
}

struct MapOfflineChip: View {
    private static let text = "Map needs a signal. Your route still works."

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "wifi.slash").font(.system(size: 13, weight: .semibold))
            Text(Self.text).font(.sofiaSans(size: 15, weight: .semibold))
        }
        .mapChip(Self.text)
    }
}

// MARK: - Banner

/// Stays as long as it is true, so it takes up room instead of covering things.
struct RouteBanner: View {
    let live: LiveRoute
    let format: RunFormat
    let onMute: () -> Void

    /// Nothing to say while following the route, or once an alert is muted.
    static func isShown(_ live: LiveRoute?, onMap: Bool) -> Bool {
        guard let live else { return false }
        switch live.progress.phase {
        case .toStart:              return onMap
        case .offRoute:             return !live.isMuted
        case .following, .finished: return false
        }
    }

    var body: some View {
        switch live.progress.phase {
        case .toStart(let distance, let direction):
            card("Proceed to route", format.toStart(distance, direction: direction, heading: live.progress.heading)) {
                VStack(spacing: 3) {
                    Circle()
                        .fill(RecordColor.routeStart)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        .frame(width: 16, height: 16)
                    Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold))
                }
                .frame(width: 40)
            }
        case .offRoute(let distance):
            Button(action: onMute) {
                card("Off route", "\(format.away(distance)) from your route. Tap to mute.") {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(RecordColor.background)
                        .frame(width: 40, height: 40)
                        .background(RecordColor.amber, in: Circle())
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Mutes this until you are back on the route")
        case .following, .finished:
            EmptyView()
        }
    }

    private func card(_ title: String, _ message: String, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 14) {
            icon().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.sofiaSans(size: 20, weight: .bold))
                Text(message)
                    .font(.sofiaSans(size: 16).monospacedDigit())
                    .foregroundStyle(RecordColor.body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(RecordColor.text)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(minHeight: 76)
        .background(RecordColor.raised, in: RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Route button

/// Switches or removes the route; without one it adds one.
struct RouteMenuButton: View {
    let hasRoute: Bool
    let onSwitch: () -> Void
    let onRemove: () -> Void

    var body: some View {
        if hasRoute {
            Menu {
                Button(action: onSwitch) { Label("Switch Route", systemImage: "arrow.left.arrow.right") }
                Button(role: .destructive, action: onRemove) { Label("Remove Route", systemImage: "trash") }
            } label: {
                MapCircleLabel(systemImage: RouteSymbol.route)
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Route")
        } else {
            Button(action: onSwitch) { MapCircleLabel(systemImage: RouteSymbol.route) }
                .accessibilityLabel("Add route")
        }
    }
}

// MARK: - Panel

struct LiveRouteDetails: View {
    let live: LiveRoute
    let format: RunFormat
    let onSwitch: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text(live.route.name)
                        .font(.sofiaSans(size: 20, weight: .bold))
                        .foregroundStyle(RecordColor.text)
                        .lineLimit(2)
                    RouteCredit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Switch Route", action: onSwitch).buttonStyle(RecordTextButtonStyle())
            }
            .padding(.horizontal, 4)
            if live.line.elevation.count > 1 {
                RouteElevationGraph(line: live.line, along: live.isBeforeStart ? nil : live.progress.along,
                                    format: format, height: 84)
            }
        }
    }
}

// MARK: - Previews

#if DEBUG
extension LiveRoute {
    static func sample(_ phase: RouteProgress.Phase = .following, isMuted: Bool = false) -> LiveRoute {
        let route = PlannedRoute.sample
        return LiveRoute(route: route, line: route.line!, progress: RouteProgress(
            phase: phase, along: 5504, left: route.distance_m - 5504, climbLeft: 9.4, heading: 0
        ), isMuted: isMuted)
    }
}

#Preview {
    let format = RunFormat(unit: .imperial)
    ScrollView {
        VStack(spacing: 16) {
            RouteChip(live: .sample(), format: format)
            RouteChip(live: .sample(.offRoute(distance: 58), isMuted: true), format: format)
            MapOfflineChip()
            RouteBanner(live: .sample(.toStart(distance: 161, direction: 10)), format: format) {}
            RouteBanner(live: .sample(.offRoute(distance: 58)), format: format) {}
            RouteMenuButton(hasRoute: true, onSwitch: {}, onRemove: {})
            LiveRouteDetails(live: .sample(), format: format) {}
        }
        .padding()
    }
    .background(RecordColor.grey)
}
#endif
