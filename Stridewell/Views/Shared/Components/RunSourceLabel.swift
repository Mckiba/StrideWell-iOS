//
//  RunSourceLabel.swift
//  Stridewell
//
//  Where a run was recorded, shown under its title. Garmin asks to be named
//  next to the title wherever data from its devices is shown.
//

import SwiftUI

enum RunSource: Equatable {
    case stridewell
    case strava(device: String?)

    init?(provider: String, device: String?) {
        switch provider {
        case "stridewell":
            self = .stridewell
        case "strava":
            // Strava names its own phone app as the device.
            let isStravaApp = device?.lowercased().hasPrefix("strava") ?? false
            self = .strava(device: isStravaApp ? nil : device)
        default:
            return nil
        }
    }

    var text: String {
        switch self {
        case .stridewell:          "Stridewell"
        case .strava(let device?): "\(device) via Strava"
        case .strava(nil):         "Strava"
        }
    }
}

struct RunSourceLabel: View {

    let provider: String
    let device: String?

    var body: some View {
        if let source = RunSource(provider: provider, device: device) {
            HStack(spacing: Spacing.xs) {
                if source == .stridewell {
                    Image("stridewell_logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                }
                Text(source.text)
                    .font(.activityStatLabel)
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Recorded with \(source.text)")
        }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.md) {
        RunSourceLabel(provider: "stridewell", device: nil)
        RunSourceLabel(provider: "strava", device: "Garmin Forerunner 265")
        RunSourceLabel(provider: "strava", device: "Garmin")
        RunSourceLabel(provider: "strava", device: "Strava App")
        RunSourceLabel(provider: "strava", device: nil)
    }
    .padding()
}
