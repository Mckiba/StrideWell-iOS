//
//  FormatUtils.swift
//  Stridewell
//

import Foundation

// MARK: - UnitSystem

/// The unit system used for displaying distances and paces throughout the app.
enum UnitSystem: String {
    case metric   = "metric"
    case imperial = "imperial"
}

// MARK: - FormatUtils

/// Pure formatting utilities for workout display values.
/// All methods are stateless and side-effect free.
enum FormatUtils {

    // MARK: - Phase

    /// Display name of a plan phase: `"base" → "Base building"`. A label without
    /// a name of its own is tidied up: `"race_week" → "Race week"`. Nil when
    /// there is none.
    static func phaseName(_ label: String?) -> String? {
        guard let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
        switch label.lowercased() {
        case "base":              return "Base building"
        case "build":             return "Build phase"
        case "peak":              return "Peak phase"
        case "taper":             return "Taper"
        case "return_to_running": return "Return to running"
        case "general_fitness":   return "General fitness"
        case "recovery":          return "Recovery"
        default:
            let words = label.replacingOccurrences(of: "_", with: " ")
            return words.prefix(1).uppercased() + words.dropFirst()
        }
    }

    // MARK: - Distance

    /// Converts metres to a display string in the given unit system.
    /// - Metric:   `8000 → "8.0 km"`,  `12500 → "12.5 km"`
    /// - Imperial: `8000 → "5.0 mi"`,  `12500 → "7.8 mi"`
    static func distance(_ metres: Double, unit: UnitSystem = .metric) -> String {
        switch unit {
        case .metric:
            let km = metres / 1000.0
            return String(format: "%.1f km", km)
        case .imperial:
            let miles = metres / 1609.344
            return String(format: "%.1f mi", miles)
        }
    }

    /// Converts metres to a bare number in the given unit system, for charts
    /// and large values: `8000 → 8.0` (metric), `8000 → 4.97` (imperial).
    static func distanceValue(_ metres: Double, unit: UnitSystem = .metric) -> Double {
        switch unit {
        case .metric:   return metres / 1000.0
        case .imperial: return metres / 1609.344
        }
    }

    /// A distance total without needless decimals, for rows and headlines:
    /// `"148 mi"`, `"1,204 km"`. Under 10 it keeps one decimal: `"6.2 mi"`.
    static func shortDistance(_ metres: Double, unit: UnitSystem = .metric) -> String {
        "\(shortDistanceNumber(metres, unit: unit)) \(unit == .metric ? "km" : "mi")"
    }

    /// The number in `shortDistance`: `"148"`, `"1,204"`, `"6.2"`, `"5"`.
    static func shortDistanceNumber(_ metres: Double, unit: UnitSystem = .metric) -> String {
        let value = distanceValue(metres, unit: unit)
        let tenths = (value * 10).rounded() / 10
        let keepsDecimal = tenths < 10 && tenths != tenths.rounded()
        return (keepsDecimal ? tenths : value.rounded())
            .formatted(.number.precision(.fractionLength(keepsDecimal ? 1 : 0)).locale(Locale(identifier: "en_US")))
    }

    /// Full unit name shown under a large distance value: "Kilometers" or "Miles".
    static func distanceUnitName(_ unit: UnitSystem) -> String {
        switch unit {
        case .metric:   return "Kilometers"
        case .imperial: return "Miles"
        }
    }

    // MARK: - Elevation

    /// Converts metres of height to the given unit system: `42 → 42` (metric),
    /// `42 → 137.8` (imperial).
    static func elevationValue(_ metres: Double, unit: UnitSystem = .metric) -> Double {
        unit == .metric ? metres : metres * 3.28084
    }

    /// Height to the nearest whole unit: `42 → "42 m"`, `42 → "138 ft"`.
    static func elevation(_ metres: Double, unit: UnitSystem = .metric) -> String {
        "\(Int(elevationValue(metres, unit: unit).rounded())) \(elevationUnit(unit))"
    }

    static func elevationUnit(_ unit: UnitSystem) -> String {
        unit == .metric ? "m" : "ft"
    }

    // MARK: - Weight

    /// Body weight to the nearest whole unit: `70 → "70 kg"`, `70 → "154 lb"`.
    static func weight(_ kg: Double, unit: UnitSystem = .metric) -> String {
        unit == .metric ? String(format: "%.0f kg", kg) : String(format: "%.0f lb", kg / kgPerPound)
    }

    static let kgPerPound = 0.45359237

    // MARK: - Pace

    /// Converts seconds-per-kilometre to a pace string in the given unit system.
    /// - Metric:   `330 → "5:30 /km"`,  `240 → "4:00 /km"`
    /// - Imperial: `330 → "8:51 /mi"`,  `240 → "6:26 /mi"`
    static func pace(_ secondsPerKm: Double, unit: UnitSystem = .metric) -> String {
        "\(paceClock(secondsPerKm, unit: unit)) \(unit == .metric ? "/km" : "/mi")"
    }

    /// Pace without its unit, for a start and end pair: `330 → "5:30"` (metric),
    /// `330 → "8:51"` (imperial).
    static func paceClock(_ secondsPerKm: Double, unit: UnitSystem = .metric) -> String {
        let perUnit = unit == .metric ? secondsPerKm : secondsPerKm * 1.60934
        let total = Int(perUnit.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Formats a pace range (seconds/km) as `"m:ss–m:ss /unit"`.
    /// Both endpoints are converted into the requested unit system, then
    /// joined with an en-dash. If the min/max collapse to the same value
    /// after rounding, returns the single pace string.
    static func paceRange(min minSPerKm: Double, max maxSPerKm: Double, unit: UnitSystem = .metric) -> String {
        // Endpoints in integer seconds for the target unit.
        let (minDisplay, maxDisplay, suffix): (Int, Int, String) = {
            switch unit {
            case .metric:
                return (Int(minSPerKm.rounded()), Int(maxSPerKm.rounded()), "/km")
            case .imperial:
                let minMi = minSPerKm * 1.60934
                let maxMi = maxSPerKm * 1.60934
                return (Int(minMi.rounded()), Int(maxMi.rounded()), "/mi")
            }
        }()

        if minDisplay == maxDisplay {
            return pace(minSPerKm, unit: unit)
        }

        let minStr = String(format: "%d:%02d", minDisplay / 60, minDisplay % 60)
        let maxStr = String(format: "%d:%02d", maxDisplay / 60, maxDisplay % 60)
        return "\(minStr)–\(maxStr) \(suffix)"
    }

    /// How far a distance is from its plan: `152 → "+152 m"` (metric),
    /// `152 → "+0.09 mi"` (imperial).
    static func distanceDelta(_ metres: Double, unit: UnitSystem = .metric) -> String {
        switch unit {
        case .metric:   return signed(metres, decimals: 0, suffix: "m")
        case .imperial: return signed(metres / 1609.344, decimals: 2, suffix: "mi")
        }
    }

    /// How far a pace is from its plan: `-8 → "-8 s/km"` (metric),
    /// `-8 → "-13 s/mi"` (imperial).
    static func paceDelta(_ secondsPerKm: Double, unit: UnitSystem = .metric) -> String {
        switch unit {
        case .metric:   return signed(secondsPerKm, decimals: 0, suffix: "s/km")
        case .imperial: return signed(secondsPerKm * 1.60934, decimals: 0, suffix: "s/mi")
        }
    }

    private static func signed(_ value: Double, decimals: Int, suffix: String) -> String {
        let scale = pow(10, Double(decimals))
        let rounded = (value * scale).rounded() / scale
        if rounded == 0 { return "0 \(suffix)" }
        return String(format: "%+.\(decimals)f \(suffix)", rounded)
    }

    // MARK: - Duration

    /// Converts total seconds to a duration string. Unit-system independent.
    /// - Under 1 hour: `"mm:ss"` — e.g. `2700 → "45:00"`
    /// - 1 hour or more: `"h:mm"` — e.g. `5400 → "1:30"`
    static func duration(_ totalSeconds: Int) -> String {
        if totalSeconds < 3600 {
            let m = totalSeconds / 60
            let s = totalSeconds % 60
            return String(format: "%d:%02d", m, s)
        } else {
            let h = totalSeconds / 3600
            let m = (totalSeconds % 3600) / 60
            return String(format: "%d:%02d", h, m)
        }
    }

    /// Hours and minutes for long totals: `153_960 → "42h 46m"`, `2_820 → "47m"`.
    static func hoursMinutes(_ totalSeconds: Int) -> String {
        let h = totalSeconds / 3600
        let m = (totalSeconds % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }

    /// Converts total seconds to a race time with seconds at any length:
    /// `5772 → "1:36:12"`, `2710 → "45:10"`.
    static func raceTime(_ totalSeconds: Int) -> String {
        let h = totalSeconds / 3600
        let m = (totalSeconds % 3600) / 60
        let s = totalSeconds % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }
}
