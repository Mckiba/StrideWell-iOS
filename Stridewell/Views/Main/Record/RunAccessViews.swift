//
//  RunAccessViews.swift
//  Stridewell
//
//  Asking for location and motion access before the first run, and what to do
//  when location is off or only approximate.
//

import CoreLocation
import SwiftUI

// MARK: - Asking

/// Explains a permission before iOS asks for it.
private struct RunAskLayout<Picture: View>: View {
    let title: String
    let message: String
    let points: [(symbol: String, text: String)]
    let hint: String
    let onContinue: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.sofiaSans(size: 32, weight: .heavy))
                    .padding(.bottom, 10)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.sofiaSans(size: 18))
                    .foregroundStyle(RecordColor.body)
                    .lineSpacing(3)
                    .padding(.bottom, 24)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(points, id: \.text) { point in
                        HStack(spacing: 14) {
                            Image(systemName: point.symbol)
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(RecordColor.link)
                                .frame(width: 40, height: 40)
                                .background(RecordColor.tile, in: Circle())
                                .accessibilityHidden(true)
                            Text(point.text)
                                .font(.sofiaSans(size: 17))
                        }
                    }
                }
                Text(hint)
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(RecordColor.label)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.top, 32)
                    .padding(.bottom, 14)
                Button("Continue", action: onContinue)
                    .buttonStyle(RecordPillStyle())
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(RecordColor.text)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .background(RecordColor.background.ignoresSafeArea())
    }
}

struct RunLocationAskView: View {
    let onContinue: () -> Void

    var body: some View {
        RunAskLayout(
            title: "See your route as you run",
            message: "Your location draws the route and measures distance and pace.",
            points: [
                ("figure.run", "Records only when you start a run"),
                ("lock", "Keeps going when your phone is locked"),
                ("shield", "Your route is never sent to an AI")
            ],
            hint: "Next, choose Allow While Using App.",
            onContinue: onContinue
        ) {
            RunLinesShape(lines: [Self.route])
                .stroke(RecordColor.blue, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                .padding(.vertical, 40)
                .frame(maxHeight: 280)
                .accessibilityHidden(true)
        }
    }

    /// A loop around a lake, for the picture.
    private static let route: [CLLocationCoordinate2D] = [
        (0, 2), (2, 1), (5, 1.4), (7, 0.6), (9, 1.6), (9.6, 4), (8.8, 6), (9.4, 8.4), (8, 10.4),
        (5.6, 10), (4.4, 11.2), (2, 10.8), (0.8, 9), (1.4, 6.6), (0.2, 4.6), (0, 2)
    ].map { CLLocationCoordinate2D(latitude: $0.0, longitude: $0.1) }
}

struct RunMotionAskView: View {
    let unit: UnitSystem
    let onContinue: () -> Void

    var body: some View {
        let climbed = unit == .metric ? ("29", "Meters climbed") : ("94", "Feet climbed")
        RunAskLayout(
            title: "Count your steps and climbs",
            message: "Motion access adds cadence and a steadier elevation reading.",
            points: [
                ("shoeprints.fill", "Steps per minute, from your phone"),
                ("mountain.2", unit == .metric ? "Meters gained and lost on the way" : "Feet gained and lost on the way")
            ],
            hint: "You can still record a run without it.",
            onContinue: onContinue
        ) {
            HStack(spacing: 12) {
                number("172", "Cadence")
                number("+\(climbed.0)", climbed.1)
            }
            .accessibilityHidden(true)
        }
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.sofiaSans(size: 60, weight: .bold))
            Text(label).font(.sofiaSans(size: 17)).foregroundStyle(RecordColor.body)
        }
        .frame(maxWidth: .infinity, minHeight: 168)
        .background(RecordColor.tile, in: RoundedRectangle(cornerRadius: 24))
    }
}

// MARK: - Fixing

struct RunLocationOffView: View {
    let onOpenSettings: () -> Void
    /// Nil on the Workout tab, where there is nothing to go back to.
    let onNotNow: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "location.slash")
                .font(.system(size: 38, weight: .medium))
                .frame(width: 88, height: 88)
                .background(RecordColor.tile, in: Circle())
                .padding(.bottom, 28)
                .accessibilityHidden(true)
            Text("Location is off")
                .font(.sofiaSans(size: 32, weight: .heavy))
                .padding(.bottom, 10)
                .accessibilityAddTraits(.isHeader)
            Text("Stridewell can't record a run without it. To turn it on:")
                .font(.sofiaSans(size: 18))
                .foregroundStyle(RecordColor.body)
                .lineSpacing(3)
                .padding(.bottom, 30)
            VStack(alignment: .leading, spacing: 16) {
                step(1, "Open Settings")
                step(2, "Tap Location")
                step(3, "Choose While Using the App")
            }
            Spacer(minLength: 24)
            VStack(spacing: 10) {
                Button("Open Settings", action: onOpenSettings).buttonStyle(RecordPillStyle())
                if let onNotNow {
                    Button("Not Now", action: onNotNow).buttonStyle(RecordPillStyle(kind: .grey))
                }
            }
        }
        .foregroundStyle(RecordColor.text)
        .padding(EdgeInsets(top: 110, leading: 24, bottom: 8, trailing: 24))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RecordColor.background.ignoresSafeArea())
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 14) {
            Text("\(number)")
                .font(.sofiaSans(size: 17, weight: .bold))
                .frame(width: 34, height: 34)
                .background(RecordColor.tile, in: Circle())
            Text(text).font(.sofiaSans(size: 18))
        }
        .accessibilityElement(children: .combine)
    }
}

struct RunPreciseOffView: View {
    let onTurnOn: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Circle()
                .fill(RecordColor.blue.opacity(0.3))
                .overlay(Circle().strokeBorder(RecordColor.link, lineWidth: 2.5))
                .frame(width: 220, height: 220)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
            Group {
                Text("Precise Location is off")
                    .font(.sofiaSans(size: 32, weight: .heavy))
                    .padding(.bottom, 10)
                    .accessibilityAddTraits(.isHeader)
                Group {
                    Text("Your iPhone is only sharing a rough area, so your route, distance and pace would be wrong.")
                        .padding(.bottom, 14)
                    Text("Turn it on for this run, or keep it on in Settings.")
                }
                .font(.sofiaSans(size: 18))
                .foregroundStyle(RecordColor.body)
                .lineSpacing(3)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Button("Turn On for This Run", action: onTurnOn).buttonStyle(RecordPillStyle())
                Button("Open Settings", action: onOpenSettings).buttonStyle(RecordPillStyle(kind: .grey))
            }
            .padding(.top, 40)
        }
        .foregroundStyle(RecordColor.text)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .background(RecordColor.background.ignoresSafeArea())
    }
}

// MARK: - Previews

#Preview("Ask for location") { RunLocationAskView {} }
#Preview("Ask for motion") { RunMotionAskView(unit: .imperial) {} }
#Preview("Location off") { RunLocationOffView(onOpenSettings: {}, onNotNow: {}) }
#Preview("Precise off") { RunPreciseOffView(onTurnOn: {}, onOpenSettings: {}) }
