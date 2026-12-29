//
//  RunShareSwitches.swift
//  Stridewell
//
//  Above Save on the summary: where else this run goes.
//

import SwiftUI

struct RunStravaSwitch: View {
    let choice: SettingsStore.StravaUploadChoice
    let onChange: (Bool) -> Void

    var body: some View {
        ShareSwitch(title: "Upload to Strava", caption: caption, isRefused: choice == .refused,
                    isOn: choice == .on || choice == .asking, onChange: onChange)
            .disabled(choice == .asking)
    }

    private var caption: String? {
        switch choice {
        case .off:     return "Leave this off if your watch already sends your runs there."
        case .refused: return "Strava didn't get your OK to add runs. Turn this on to try again."
        case .on, .asking: return nil
        }
    }
}

struct RunHealthSwitch: View {
    let choice: HealthExport.Choice
    let onChange: (Bool) -> Void

    var body: some View {
        ShareSwitch(title: "Add to Apple Health", caption: choice.caption, isRefused: choice == .refused,
                    isOn: choice == .on || choice == .asking, onChange: onChange)
            .disabled(choice == .asking)
    }
}

extension HealthExport.Choice {
    var caption: String? {
        switch self {
        case .off:     return "Leave this off if your watch or Strava already adds your runs there."
        case .refused: return "iOS has this turned off. Allow it in the Health app: tap your picture, Apps, Stridewell."
        case .on, .asking: return nil
        }
    }
}

private struct ShareSwitch: View {
    let title: String
    let caption: String?
    let isRefused: Bool
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: onChange)) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.sofiaSans(size: 17, weight: .semibold))
                    .foregroundStyle(RecordColor.text)
                if let caption {
                    Text(caption)
                        .font(.sofiaSans(size: 15))
                        .foregroundStyle(isRefused ? RecordColor.red : RecordColor.label)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(RecordColor.blue)
        .frame(minHeight: 44)
    }
}

private var switchPreview: some View {
    VStack(spacing: 24) {
        RunStravaSwitch(choice: .off) { _ in }
        RunStravaSwitch(choice: .on) { _ in }
        RunStravaSwitch(choice: .asking) { _ in }
        RunStravaSwitch(choice: .refused) { _ in }
        RunHealthSwitch(choice: .off) { _ in }
        RunHealthSwitch(choice: .on) { _ in }
        RunHealthSwitch(choice: .refused) { _ in }
    }
    .padding(24)
    .background(RecordColor.background)
}

#Preview("Light") { switchPreview }
#Preview("Dark") { switchPreview.preferredColorScheme(.dark) }
