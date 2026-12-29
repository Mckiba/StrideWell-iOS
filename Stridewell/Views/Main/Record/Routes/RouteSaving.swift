//
//  RouteSaving.swift
//  Stridewell
//
//  Saving a route under a name, and taking a saved one away. The same wherever
//  routes are listed.
//

import CoreLocation
import SwiftUI

enum RouteSaveStep: Equatable {
    case name(PlannedRoute)
    case remove(PlannedRoute)
}

extension View {
    func savesRoutes(_ step: Binding<RouteSaveStep?>, format: RunFormat) -> some View {
        modifier(RouteSaving(step: step, format: format))
    }
}

private struct RouteSaving: ViewModifier {
    @Binding var step: RouteSaveStep?
    let format: RunFormat

    @Environment(\.routesStore) private var store
    @Environment(\.apiClient) private var apiClient

    @State private var isRemoving = false
    @State private var couldNotRemove = false

    private var named: Binding<PlannedRoute?> {
        Binding {
            if case .name(let route) = step { return route }
            return nil
        } set: { _ in
            if case .name = step { step = nil }
        }
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: named) { route in
                RouteNameSheet(route: route, format: format) { name in
                    var route = route
                    route.name = name
                    route.place = await RoutePlace.name(at: route.coordinates.first)
                    return await store.save(route, apiClient: apiClient)
                }
            }
            .overlay {
                if case .remove(let route) = step {
                    RecordDialog(title: "Remove this saved route?", message: couldNotRemove
                        ? "\(route.name) is still saved. Check your connection and try again."
                        : "\(route.name) will no longer be in your saved routes.") {
                        Button("Keep Route") { close() }.buttonStyle(RecordPillStyle())
                        Button(couldNotRemove ? "Try Again" : "Remove Route") { remove(route) }
                            .buttonStyle(RecordPillStyle(kind: .red))
                            .disabled(isRemoving)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: step)
    }

    private func remove(_ route: PlannedRoute) {
        isRemoving = true
        Task {
            let isGone = await store.remove(route, apiClient: apiClient)
            isRemoving = false
            isGone ? close() : (couldNotRemove = true)
        }
    }

    private func close() {
        step = nil
        couldNotRemove = false
    }
}

enum RoutePlace {
    /// "Seattle, WA". Nil when it isn't known within a few seconds; saving
    /// doesn't wait for it any longer.
    static func name(at coordinate: CLLocationCoordinate2D?) async -> String? {
        guard let coordinate else { return nil }
        let geocoder = CLGeocoder()
        let limit = Task {
            try? await Task.sleep(for: .seconds(3))
            geocoder.cancelGeocode()
        }
        defer { limit.cancel() }
        let place = try? await geocoder.reverseGeocodeLocation(
            CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        ).first
        let words = [place?.locality, place?.administrativeArea].compactMap { $0 }
        return words.isEmpty ? nil : words.joined(separator: ", ")
    }
}
