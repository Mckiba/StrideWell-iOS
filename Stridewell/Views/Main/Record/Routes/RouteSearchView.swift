//
//  RouteSearchView.swift
//  Stridewell
//
//  Finds a saved route by name, or a place to look for routes from.
//

import CoreLocation
import SwiftUI

struct RouteSearchView: View {

    let saved: [PlannedRoute]
    let position: CLLocationCoordinate2D?
    let format: RunFormat
    var search = PlaceSearch()
    let onBack: () -> Void
    let onRoute: (PlannedRoute) -> Void
    let onPlace: (FoundPlace) -> Void

    @State private var text = ""
    /// Nil until the first answer, and after a failed one.
    @State private var places: [FoundPlace]?
    @State private var hasFailed = false
    @FocusState private var isTyping: Bool

    private static let shortest = 3

    private var typed: String { text.trimmingCharacters(in: .whitespaces) }

    private var routes: [PlannedRoute] {
        typed.isEmpty ? [] : saved.filter { $0.name.localizedStandardContains(typed) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: onBack) { MapCircleLabel(systemImage: "chevron.left") }
                    .accessibilityLabel("Back")
                field
            }
            .padding(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if typed.isEmpty {
                        note("Search for a park, a street or a neighborhood to run from, or for one of your saved routes.")
                    }
                    if !routes.isEmpty {
                        heading("Your saved routes") { RouteCredit() }
                        ForEach(routes) { route in
                            row(RouteSymbol.route, route.name, format.routeSummary(route), isLast: route.id == routes.last?.id) {
                                onRoute(route)
                            }
                        }
                    }
                    if typed.count >= Self.shortest { found }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(RecordColor.background.ignoresSafeArea())
        .onAppear { isTyping = true }
        .task(id: typed) { await look() }
    }

    private var field: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .accessibilityHidden(true)
            TextField("Search places and saved routes", text: $text)
                .font(.sofiaSans(size: 16, weight: .medium))
                .focused($isTyping)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Clear search")
            }
        }
        .foregroundStyle(RecordColor.mapSymbol)
        .padding(.leading, 15)
        .padding(.trailing, 4)
        .frame(height: 48)
        .background(RecordColor.mapButton, in: Capsule())
        .overlay(Capsule().strokeBorder(RecordColor.mapSymbol.opacity(0.14)))
    }

    // MARK: - Results

    @ViewBuilder
    private var found: some View {
        if let places {
            if !places.isEmpty {
                heading("Places") { EmptyView() }
                ForEach(places) { place in
                    row("mappin.and.ellipse", place.name, place.area, isLast: place.id == places.last?.id) { onPlace(place) }
                }
            } else if routes.isEmpty {
                note("Nothing found for \"\(typed)\".")
            }
        } else if hasFailed {
            note("Places can't be searched right now. Check your connection and try again.")
        }
    }

    private func heading(_ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack {
            Text(title)
                .font(.sofiaSans(size: 15, weight: .medium))
                .foregroundStyle(RecordColor.body)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .frame(minHeight: 32)
        .padding(.top, 16)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.sofiaSans(size: 16))
            .foregroundStyle(RecordColor.label)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 20)
    }

    private func row(_ symbol: String, _ title: String, _ detail: String?, isLast: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(RecordColor.link)
                    .frame(width: 42, height: 42)
                    .background(RecordColor.tile, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.sofiaSans(size: 18, weight: .semibold))
                    if let detail {
                        Text(detail).font(.sofiaSans(size: 15)).foregroundStyle(RecordColor.label)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(RecordColor.handle)
            }
            .foregroundStyle(RecordColor.text)
            .frame(minHeight: 66)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if !isLast { Rectangle().fill(RecordColor.separator).frame(height: 1) }
            }
        }
        .buttonStyle(.plain)
    }

    /// Waits for a pause in the typing, since every search is paid for.
    private func look() async {
        guard typed.count >= Self.shortest else {
            places = nil
            hasFailed = false
            return
        }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let answer = await search.places(named: typed, near: position)
        guard !Task.isCancelled else { return }
        places = answer
        hasFailed = answer == nil
    }
}

enum RouteSymbol {
    static let route = "point.topleft.down.to.point.bottomright.curvepath"
}

#if DEBUG
#Preview {
    RouteSearchView(saved: [.sample], position: nil, format: RunFormat(unit: .imperial),
                    onBack: {}, onRoute: { _ in }, onPlace: { _ in })
}
#endif
