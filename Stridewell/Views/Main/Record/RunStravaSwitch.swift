//
//  RunStravaSwitch.swift
//  Stridewell
//
//  Above Save on the summary: whether this run also goes to Strava.
//

import SwiftUI

struct RunStravaSwitch: View {
    let choice: SettingsStore.StravaUploadChoice
    let onChange: (Bool) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { choice == .on || choice == .asking }, set: onChange)) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Upload to Strava")
                    .font(.sofiaSans(size: 17, weight: .semibold))
                    .foregroundStyle(RecordColor.text)
                if let caption {
                    Text(caption)
                        .font(.sofiaSans(size: 15))
                        .foregroundStyle(choice == .refused ? RecordColor.red : RecordColor.label)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(RecordColor.blue)
        .disabled(choice == .asking)
        .frame(minHeight: 44)
    }

    private var caption: String? {
        switch choice {
        case .off:     return "Leave this off if your watch already sends your runs there."
        case .refused: return "Strava didn't get your OK to add runs. Turn this on to try again."
        case .on, .asking: return nil
        }
    }
}

private var switchPreview: some View {
    VStack(spacing: 24) {
        RunStravaSwitch(choice: .off) { _ in }
        RunStravaSwitch(choice: .on) { _ in }
        RunStravaSwitch(choice: .asking) { _ in }
        RunStravaSwitch(choice: .refused) { _ in }
    }
    .padding(24)
    .background(RecordColor.background)
}

#Preview("Light") { switchPreview }
#Preview("Dark") { switchPreview.preferredColorScheme(.dark) }
