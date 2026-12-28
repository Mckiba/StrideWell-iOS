//
//  RunSensorView.swift
//  Stridewell
//
//  Adding a heart rate sensor, and seeing that it works, before a run.
//

import SwiftUI
import UIKit

struct RunSensorView: View {

    let sensor: HeartRateSensor

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.settingsStore) private var settingsStore
    @Environment(\.apiClient) private var apiClient

    @State private var putsOffQuestion = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Heart rate sensor")
                .font(.sofiaSans(size: 26, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text("Put on your chest strap, or have your watch send its heart rate. It shows up here when it's close.")
                .font(.sofiaSans(size: 17))
                .foregroundStyle(RecordColor.label)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .padding(.bottom, 24)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let device = sensor.device {
                        yours(device)
                        if sensor.isSilent { silenceHint }
                    }
                    switch sensor.access {
                    case .denied:
                        problem("Bluetooth is off for Stridewell. Allow it in Settings to use a sensor.")
                    case .off:
                        problem("Bluetooth is off. Turn it on to find your sensor.")
                    case .unsupported:
                        problem("This device can't connect to a heart rate sensor.")
                    case .on, .unknown:
                        search
                    }
                }
            }
            if sensor.access == .denied {
                Button("Open Settings", action: openSettings)
                    .buttonStyle(RecordPillStyle())
                    .padding(.top, 16)
            }
            Button("Done") { dismiss() }
                .buttonStyle(RecordPillStyle(kind: sensor.access == .denied ? .grey : .main))
                .padding(.top, sensor.access == .denied ? 10 : 16)
        }
        .foregroundStyle(RecordColor.text)
        .padding(EdgeInsets(top: 28, leading: 24, bottom: 8, trailing: 24))
        .background(RecordColor.background)
        .overlay {
            if asksAboutCoach {
                CoachHeartRateDialog(
                    failed: settingsStore.coachHeartRateFailed,
                    onAnswer: { allowed in
                        Task { await settingsStore.setCoachHeartRate(allowed, apiClient: apiClient) }
                    },
                    onNotNow: { putsOffQuestion = true }
                )
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: asksAboutCoach)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task(id: sensor.device) {
            if sensor.device != nil { await settingsStore.loadCoachHeartRate(apiClient: apiClient) }
        }
        .onAppear(perform: start)
        .onDisappear { sensor.stopSearching() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:     start()
            case .background: stop()
            default:          break
            }
        }
    }

    private var asksAboutCoach: Bool {
        sensor.device != nil && settingsStore.coachHeartRate == .notAsked && !putsOffQuestion
    }

    private func start() {
        sensor.startSearching()
        sensor.connect()
    }

    private func stop() {
        sensor.stopSearching()
        sensor.rest()
    }

    // MARK: - The athlete's sensor

    private func yours(_ device: HeartRateDevice) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                        .font(.sofiaSans(size: 20, weight: .bold))
                    Text(status)
                        .font(.sofiaSans(size: 16))
                        .foregroundStyle(RecordColor.label)
                }
                Spacer(minLength: 12)
                RunStatValue(stat: RunStat(label: "Heart rate", value: sensor.bpm.map(String.init) ?? "--", unit: "bpm"),
                             size: 44, unitSize: 18)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(sensor.bpm.map { "\($0) beats per minute" } ?? "No heart rate yet")
            }
            Button("Remove") { sensor.forget() }
                .buttonStyle(RecordTextButtonStyle(color: RecordColor.red))
                .accessibilityLabel("Remove \(device.name)")
        }
        .padding(.bottom, 20)
    }

    private var status: String {
        guard sensor.isConnected else { return "Not connected" }
        return sensor.isSilent ? "Connected, no heart rate" : "Connected"
    }

    /// Garmin watches stay connected to the phone, but send their heart rate
    /// only from some screens.
    private var silenceHint: some View {
        Text("With a Garmin watch, open Virtual Run on the watch and keep it open. With a chest strap, check that it sits snugly.")
            .font(.sofiaSans(size: 17))
            .foregroundStyle(RecordColor.body)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 24)
    }

    // MARK: - Nearby

    private var search: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(sensor.device == nil ? "Nearby" : "Use another sensor")
                    .font(.sofiaSans(size: 16, weight: .semibold))
                    .foregroundStyle(RecordColor.label)
                    .accessibilityAddTraits(.isHeader)
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Searching")
            }
            .padding(.bottom, 4)
            ForEach(sensor.nearby) { device in
                Button { sensor.choose(device) } label: {
                    HStack {
                        Text(device.name)
                            .font(.sofiaSans(size: 18, weight: .semibold))
                            .foregroundStyle(RecordColor.text)
                        Spacer()
                        Text("Connect")
                            .font(.sofiaSans(size: 17, weight: .semibold))
                            .foregroundStyle(RecordColor.link)
                    }
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                Rectangle().fill(RecordColor.separator).frame(height: 1)
            }
        }
    }

    private func problem(_ text: String) -> some View {
        Text(text)
            .font(.sofiaSans(size: 18))
            .foregroundStyle(RecordColor.body)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

// MARK: - The coach's permission

/// Asked once, when the first sensor is added.
struct CoachHeartRateDialog: View {
    /// The last answer couldn't be saved.
    let failed: Bool
    let onAnswer: (Bool) -> Void
    let onNotNow: () -> Void

    var body: some View {
        RecordDialog(
            title: "Let your coach read your heart rate?",
            message: "Your coach is an AI from another company, Anthropic. If you allow it, Stridewell sends it the heart rate from all your runs, Strava runs included, to judge your effort and adjust your plan.\n\nYou see your heart rate either way, and you can change this in Settings."
        ) {
            if failed {
                Text("Your answer wasn't saved. Check your connection and try again.")
                    .font(.sofiaSans(size: 16))
                    .foregroundStyle(RecordColor.red)
                    .multilineTextAlignment(.center)
            }
            Button("Allow") { onAnswer(true) }.buttonStyle(RecordPillStyle())
            Button("Don't Allow") { onAnswer(false) }.buttonStyle(RecordPillStyle(kind: .grey))
            if failed { Button("Not Now", action: onNotNow).buttonStyle(RecordTextButtonStyle()) }
        }
    }
}

// MARK: - Previews

#if DEBUG
private let strap = HeartRateDevice(id: UUID(), name: "Chest strap")
private let watch = HeartRateDevice(id: UUID(), name: "Forerunner")

private func previewSensor(_ radio: PreviewRadio, chosen: HeartRateDevice? = nil) -> HeartRateSensor {
    let sensor = HeartRateSensor(radio: radio, defaults: UserDefaults(suiteName: UUID().uuidString)!, maxAge: .seconds(3600))
    if let chosen { sensor.choose(chosen) }
    return sensor
}

#Preview("Nearby") { RunSensorView(sensor: previewSensor(PreviewRadio(devices: [strap, watch]))) }
#Preview("Connected") {
    RunSensorView(sensor: previewSensor(PreviewRadio(devices: [strap, watch], bpm: 148), chosen: strap))
}
#Preview("Out of reach, dark") {
    RunSensorView(sensor: previewSensor(PreviewRadio(), chosen: strap)).preferredColorScheme(.dark)
}
#Preview("Coach question") { CoachHeartRateDialog(failed: false, onAnswer: { _ in }, onNotNow: {}) }
#Preview("Coach question, not saved") { CoachHeartRateDialog(failed: true, onAnswer: { _ in }, onNotNow: {}) }
#Preview("Not allowed") { RunSensorView(sensor: previewSensor(PreviewRadio(access: .denied))) }
#endif
