//
//  RecordStyleTests.swift
//  StridewellTests
//
//  The recording screens' colours in light and dark.
//

import SwiftUI
import XCTest
@testable import Stridewell

@MainActor
final class RecordStyleTests: XCTestCase {

    /// 4.5 is the usual lower limit for text, 3 for symbols.
    func testRecordingTextIsReadableInBothAppearances() {
        let pairs: [(String, Color, Color)] = [
            ("text", RecordColor.text, RecordColor.background), ("text on a tile", RecordColor.text, RecordColor.tile),
            ("body", RecordColor.body, RecordColor.raised), ("label", RecordColor.label, RecordColor.background),
            ("label on a tile", RecordColor.label, RecordColor.tile), ("link", RecordColor.link, RecordColor.background),
            ("red", RecordColor.red, RecordColor.background), ("red button", RecordColor.red, RecordColor.redFill),
            ("main button", RecordColor.buttonText, RecordColor.button), ("grey button", RecordColor.text, RecordColor.grey),
            ("map button", RecordColor.mapSymbol, RecordColor.mapButton), ("chip", RecordColor.ink, RecordColor.chip),
            ("done banner", RecordColor.green, RecordColor.raised), ("warning banner", RecordColor.amber, RecordColor.raised),
            // Large and bold, so 3 is enough.
            ("on pace advice", RecordColor.green, RecordColor.background), ("ease off advice", RecordColor.amber, RecordColor.background)
        ]
        for style in [UIUserInterfaceStyle.light, .dark] {
            for (name, front, back) in pairs {
                XCTAssertGreaterThanOrEqual(contrast(front, back, style), name.contains("banner") || name.contains("advice") ? 3 : 4.5, "\(name), \(style == .dark ? "dark" : "light")")
            }
        }
    }

    private func contrast(_ a: Color, _ b: Color, _ style: UIUserInterfaceStyle) -> Double {
        let lights = [brightness(a, style), brightness(b, style)].sorted()
        return (lights[1] + 0.05) / (lights[0] + 0.05)
    }

    private func brightness(_ color: Color, _ style: UIUserInterfaceStyle) -> Double {
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            .getRed(&red, green: &green, blue: &blue, alpha: nil)
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    private func linear(_ part: CGFloat) -> Double {
        let value = Double(part)
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
}
