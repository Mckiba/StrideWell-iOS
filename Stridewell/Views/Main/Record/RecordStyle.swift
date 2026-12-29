//
//  RecordStyle.swift
//  Stridewell
//
//  Colours, buttons and small pieces shared by the recording screens.
//

import CoreLocation
import SwiftUI

enum RecordColor {
    static let background = color(light: "#FFFFFF", dark: "#161815")
    static let tile       = color(light: "#F2F3F0", dark: "#222520")
    /// Cards and questions over the map or the page.
    static let raised     = color(light: "#FFFFFF", dark: "#2A2D28")
    static let grey       = color(light: "#E7E9E4", dark: "#333532")
    static let handle     = color(light: "#BFC2BB", dark: "#5B5E58")
    static let line       = color(light: "#D5D8D1", dark: "#3B3E38")
    static let separator  = color(light: "#E9EBE6", dark: "#2A2D28")
    static let text       = color(light: "#161815", dark: "#FFFFFF")
    static let body       = color(light: "#42453F", dark: "#CFD2CC")
    static let label      = color(light: "#666A62", dark: "#A9ACA6")
    static let button     = color(light: "#161815", dark: "#F5F5F5")
    static let buttonText = color(light: "#FFFFFF", dark: "#161815")
    static let link       = color(light: "#1C69DB", dark: "#7DB1FF")
    static let red        = color(light: "#C5281C", dark: "#FF8478")
    static let redFill    = color(light: "#FCE9E6", dark: "#3A2422")
    static let green      = color(light: "#1E8E3E", dark: "#4CC36B")
    static let amber      = color(light: "#B86200", dark: "#FFB454")
    static let mapButton  = color(light: "#FFFFFF", dark: "#2C364E")
    static let mapSymbol  = color(light: "#1D2536", dark: "#FFFFFF")
    static let scrim      = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? .black.withAlphaComponent(0.7) : .black.withAlphaComponent(0.5) })

    // The same in both appearances.
    static let blue       = Color(hex: "#3684FC")
    static let route      = Color(hex: "#FF7A2F")
    static let routeStart = Color(hex: "#34C759")
    static let chip       = Color(hex: "#E4E7EE")
    /// Text on the chip and the workout card, which are always light.
    static let ink        = Color(hex: "#161815")

    private static func color(light: String, dark: String) -> Color {
        Color(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

// MARK: - Buttons

/// Full-width button at the bottom of a recording screen.
struct RecordPillStyle: ButtonStyle {
    enum Kind { case main, grey, red }

    var kind = Kind.main

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.sofiaSans(size: 18, weight: .bold))
            .foregroundStyle(foreground)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(background, in: RoundedRectangle(cornerRadius: 28))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }

    private var background: Color {
        switch kind {
        case .main:  return RecordColor.button
        case .grey:  return RecordColor.grey
        case .red:   return RecordColor.redFill
        }
    }

    private var foreground: Color {
        switch kind {
        case .main:  return RecordColor.buttonText
        case .grey:  return RecordColor.text
        case .red:   return RecordColor.red
        }
    }
}

/// Text-only button for the quieter choice under a pill.
struct RecordTextButtonStyle: ButtonStyle {
    var color = RecordColor.link

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.sofiaSans(size: 17, weight: .semibold))
            .foregroundStyle(color)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Round button that floats on the map.
struct MapCircleLabel: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(RecordColor.mapSymbol)
            .frame(width: 48, height: 48)
            .background(RecordColor.mapButton.opacity(0.94), in: Circle())
            .overlay(Circle().strokeBorder(RecordColor.mapSymbol.opacity(0.14)))
            .contentShape(Circle())
    }
}

/// Large round button with its name underneath.
struct RecordCircleLabel: View {
    let title: String
    let systemImage: String
    var diameter: CGFloat = 58
    var fill = RecordColor.blue

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: diameter * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: diameter, height: diameter)
                .background(fill, in: Circle())
            Text(title)
                .font(.sofiaSans(size: 16, weight: .semibold))
                .foregroundStyle(RecordColor.text)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Panels

/// Sheet attached to the bottom edge.
struct RecordPanel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                UnevenRoundedRectangle(topLeadingRadius: 36, topTrailingRadius: 36)
                    .fill(RecordColor.background)
                    .ignoresSafeArea(edges: .bottom)
            }
    }
}

/// A question over whatever is on screen, with its buttons stacked.
struct RecordDialog<Header: View, Buttons: View>: View {
    let title: String
    let message: String
    @ViewBuilder var header: Header
    @ViewBuilder var buttons: Buttons

    var body: some View {
        ZStack(alignment: .bottom) {
            RecordColor.scrim.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                header
                Text(title)
                    .font(.sofiaSans(size: 26, weight: .heavy))
                    .foregroundStyle(RecordColor.text)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.sofiaSans(size: 18))
                    .foregroundStyle(RecordColor.body)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 24)
                VStack(spacing: 10) { buttons }
            }
            .padding(EdgeInsets(top: 28, leading: 20, bottom: 20, trailing: 20))
            .background(RecordColor.raised, in: RoundedRectangle(cornerRadius: 34))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .accessibilityAddTraits(.isModal)
    }
}

extension RecordDialog where Header == EmptyView {
    init(title: String, message: String, @ViewBuilder buttons: () -> Buttons) {
        self.init(title: title, message: message, header: { EmptyView() }, buttons: buttons)
    }
}

// MARK: - Stats

struct RunStat: Equatable, Identifiable {
    let label: String
    let value: String
    var unit = ""

    var id: String { label }
}

/// Small tile: value over its label.
struct RunStatTile: View {
    let stat: RunStat

    var body: some View {
        VStack(spacing: 2) {
            RunStatValue(stat: stat, size: 23, unitSize: 16)
            Text(stat.label)
                .font(.sofiaSans(size: 15))
                .foregroundStyle(RecordColor.label)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 78)
        .background(RecordColor.tile, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

/// The value with its unit in a smaller size.
struct RunStatValue: View {
    let stat: RunStat
    let size: CGFloat
    let unitSize: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(stat.value)
                .font(.sofiaSans(size: size, weight: .bold).monospacedDigit())
            if !stat.unit.isEmpty {
                Text(stat.unit)
                    .font(.sofiaSans(size: unitSize, weight: .semibold))
            }
        }
        .foregroundStyle(RecordColor.text)
    }
}

/// Tiles in rows, as many per row as asked for; a last short row stretches.
struct RunStatGrid: View {
    let stats: [RunStat]
    var columns = 2

    var body: some View {
        VStack(spacing: 8) {
            ForEach(rows, id: \.first?.id) { row in
                HStack(spacing: 8) {
                    ForEach(row) { RunStatTile(stat: $0) }
                }
            }
        }
    }

    private var rows: [[RunStat]] {
        stride(from: 0, to: stats.count, by: columns).map {
            Array(stats[$0..<min($0 + columns, stats.count)])
        }
    }
}

// MARK: - GPS strength

struct GPSChip: View {
    let signal: GPSSignal

    var body: some View {
        HStack(spacing: 7) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<4) { bar in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(bar < bars ? color : color.opacity(0.25))
                        .frame(width: 3, height: CGFloat(5 + bar * 3))
                }
            }
            Text(text)
                .font(.sofiaSans(size: 15, weight: .semibold))
        }
        .mapChip(text)
    }

    private var text: String {
        switch signal {
        case .searching: return "Finding GPS"
        case .weak:      return "Weak GPS"
        case .fair:      return "Fair GPS"
        case .strong:    return "Strong GPS"
        }
    }

    private var bars: Int {
        switch signal {
        case .searching: return 0
        case .weak:      return 1
        case .fair:      return 3
        case .strong:    return 4
        }
    }

    private var color: Color {
        signal.isGoodEnough ? Color(hex: "#1F8A4C") : Color(hex: "#C2410C")
    }
}

/// Shows before the run whether the athlete's sensor is working.
struct HeartRateChip: View {
    let bpm: Int?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "heart.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(bpm == nil ? RecordColor.ink.opacity(0.4) : Color(hex: "#C5281C"))
            Text("\(bpm.map(String.init) ?? RunFormat.missing) bpm")
                .font(.sofiaSans(size: 15, weight: .semibold).monospacedDigit())
        }
        .mapChip(bpm.map { "Heart rate \($0)" } ?? "No heart rate yet")
    }
}

extension View {
    func mapChip(_ label: String) -> some View {
        foregroundStyle(RecordColor.ink)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(RecordColor.chip.opacity(0.94), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }
}

// MARK: - Route shape

/// The run's lines scaled to fit, for places without a map.
struct RunLinesShape: Shape {
    let lines: [[CLLocationCoordinate2D]]

    func path(in rect: CGRect) -> Path {
        let all = lines.joined()
        guard let minLat = all.map(\.latitude).min(), let maxLat = all.map(\.latitude).max(),
              let minLng = all.map(\.longitude).min(), let maxLng = all.map(\.longitude).max() else { return Path() }
        // A degree of longitude is shorter away from the equator.
        let squeeze = cos((minLat + maxLat) / 2 * .pi / 180)
        let width = (maxLng - minLng) * squeeze
        let height = maxLat - minLat
        guard width > 0 || height > 0 else { return Path() }
        let scale = min(width > 0 ? rect.width / width : .infinity, height > 0 ? rect.height / height : .infinity)
        let origin = CGPoint(x: rect.midX - width * scale / 2, y: rect.midY - height * scale / 2)

        var path = Path()
        for line in lines where line.count > 1 {
            path.addLines(line.map {
                CGPoint(x: origin.x + ($0.longitude - minLng) * squeeze * scale,
                        y: origin.y + (maxLat - $0.latitude) * scale)
            })
        }
        return path
    }
}

// MARK: - Previews

#Preview("Pieces") {
    ScrollView {
        VStack(spacing: 16) {
            HStack { GPSChip(signal: .strong); GPSChip(signal: .fair); GPSChip(signal: .weak) }
            GPSChip(signal: .searching)
            HStack(spacing: 40) {
                RecordCircleLabel(title: "Run", systemImage: "figure.run")
                RecordCircleLabel(title: "Start", systemImage: "play.fill")
                MapCircleLabel(systemImage: "square.3.layers.3d")
            }
            RunStatGrid(stats: [
                RunStat(label: "Remaining", value: "2.58", unit: "mi"), RunStat(label: "Est. finish", value: "54:10"),
                RunStat(label: "Climbed", value: "94", unit: "ft"), RunStat(label: "Cadence", value: "171"),
                RunStat(label: "Calories", value: "385")
            ], columns: 3)
            Button("Save Run") {}.buttonStyle(RecordPillStyle())
            Button("Not Now") {}.buttonStyle(RecordPillStyle(kind: .grey))
            Button("Discard Run") {}.buttonStyle(RecordPillStyle(kind: .red))
            Button("Discard") {}.buttonStyle(RecordTextButtonStyle(color: RecordColor.red))
        }
        .padding()
    }
    .background(RecordColor.background)
}

#Preview("Dialog") {
    RecordDialog(title: "Discard this run?",
                 message: "3.42 miles and 30:52 will be deleted. You can't get them back.") {
        Button("Keep Run") {}.buttonStyle(RecordPillStyle())
        Button("Discard Run") {}.buttonStyle(RecordPillStyle(kind: .red))
    }
}
