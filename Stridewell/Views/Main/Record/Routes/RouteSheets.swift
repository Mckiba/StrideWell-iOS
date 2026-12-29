//
//  RouteSheets.swift
//  Stridewell
//
//  Choosing how long a route should be, and naming one before saving it.
//

import SwiftUI

// MARK: - Length

struct RouteLengthSheet: View {

    let unit: UnitSystem
    let onFind: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    /// In the athlete's unit.
    @State private var distance: Double

    init(metres: Double?, unit: UnitSystem, onFind: @escaping (Double) -> Void) {
        self.unit = unit
        self.onFind = onFind
        let value = metres.map { FormatUtils.distanceValue($0, unit: unit) } ?? (unit == .metric ? 8 : 5)
        _distance = State(initialValue: Self.limited(value, unit))
    }

    private var unitLength: Double { unit == .metric ? 1000 : 1609.344 }

    /// What the backend can search for: 800 m to 50 km.
    private static func limited(_ value: Double, _ unit: UnitSystem) -> Double {
        min(max(value, unit == .metric ? 1 : 0.5), unit == .metric ? 50 : 31)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack {
                Text("How far?")
                    .font(.sofiaSans(size: 26, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(RecordTextButtonStyle())
            }
            HStack {
                step("minus", "Less", -0.5)
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.1f", distance))
                        .font(.sofiaSans(size: 76, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text(RunFormat(unit: unit).distanceUnit)
                        .font(.sofiaSans(size: 24, weight: .semibold))
                        .foregroundStyle(RecordColor.label)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Spacer()
                step("plus", "More", 0.5)
            }
            .accessibilityElement(children: .contain)
            HStack(spacing: 8) {
                ForEach(picks, id: \.label) { pick in
                    Button { withAnimation(.snappy) { distance = pick.value } } label: {
                        Text(pick.label)
                            .font(.sofiaSans(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(RecordColor.tile, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            Text("Suggested routes are loops that end where they start.")
                .font(.sofiaSans(size: 16))
                .foregroundStyle(RecordColor.label)
                .fixedSize(horizontal: false, vertical: true)
            Button("Find Routes") {
                onFind(distance * unitLength)
                dismiss()
            }
            .buttonStyle(RecordPillStyle())
        }
        .routeSheet(height: 440)
    }

    private func step(_ symbol: String, _ label: String, _ amount: Double) -> some View {
        Button { withAnimation(.snappy) { distance = Self.limited(distance + amount, unit) } } label: {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 60, height: 60)
                .background(RecordColor.grey, in: Circle())
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }

    private var picks: [(label: String, value: Double)] {
        unit == .metric
            ? [("3 km", 3), ("5 km", 5), ("10 km", 10), ("Half", 21.0975)]
            : [("3 mi", 3), ("5 mi", 5), ("10K", 6.21371), ("Half", 13.10938)]
    }
}

// MARK: - Name

struct RouteNameSheet: View {

    let route: PlannedRoute
    let format: RunFormat
    /// Returns what went wrong, or nil once the route is saved.
    let onSave: (String) async -> String?

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTyping: Bool
    @State private var name: String
    @State private var isSaving = false
    @State private var problem: String?

    /// The backend takes 200; a card has room for far fewer.
    private static let longest = 60

    init(route: PlannedRoute, format: RunFormat, onSave: @escaping (String) async -> String?) {
        self.route = route
        self.format = format
        self.onSave = onSave
        _name = State(initialValue: route.name)
    }

    private var typed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Save route")
                    .font(.sofiaSans(size: 26, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(RecordTextButtonStyle())
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    TextField("Route name", text: $name)
                        .font(.sofiaSans(size: 20, weight: .semibold))
                        .focused($isTyping)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .onChange(of: name) { _, text in
                            if text.count > Self.longest { name = String(text.prefix(Self.longest)) }
                        }
                    if !name.isEmpty {
                        Button { name = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(RecordColor.label)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Clear name")
                    }
                }
                .padding(.leading, 16)
                .frame(minHeight: 56)
                .background(RecordColor.tile, in: RoundedRectangle(cornerRadius: 16))
                Text(problem ?? format.routeSummary(route))
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(problem == nil ? RecordColor.label : RecordColor.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            Button(action: save) {
                if isSaving {
                    ProgressView().tint(RecordColor.buttonText)
                } else {
                    Text("Save Route")
                }
            }
            .buttonStyle(RecordPillStyle())
            .disabled(typed.isEmpty || isSaving)
            .opacity(typed.isEmpty ? 0.4 : 1)
        }
        .routeSheet(height: 280)
        .interactiveDismissDisabled(isSaving)
        .onAppear { isTyping = true }
    }

    private func save() {
        guard !typed.isEmpty, !isSaving else { return }
        isSaving = true
        Task {
            problem = await onSave(typed)
            isSaving = false
            if problem == nil { dismiss() }
        }
    }
}

private extension View {
    func routeSheet(height: CGFloat) -> some View {
        foregroundStyle(RecordColor.text)
            .padding(EdgeInsets(top: 28, leading: 24, bottom: 8, trailing: 24))
            .frame(maxHeight: .infinity, alignment: .top)
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
            .presentationBackground(RecordColor.background)
            .presentationCornerRadius(36)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Length") {
    Color.gray.sheet(isPresented: .constant(true)) {
        RouteLengthSheet(metres: nil, unit: .imperial) { _ in }
    }
}

#Preview("Name") {
    Color.gray.sheet(isPresented: .constant(true)) {
        RouteNameSheet(route: .sample, format: RunFormat(unit: .imperial)) { _ in "Check your connection and try again." }
    }
}
#endif
