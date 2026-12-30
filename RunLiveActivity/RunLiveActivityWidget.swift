//
//  RunLiveActivityWidget.swift
//  RunLiveActivity
//
//  The run on the lock screen and in the Dynamic Island.
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct RunLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        RunLiveActivityWidget()
    }
}

struct RunLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunActivityAttributes.self) { context in
            RunCard(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
                .activityBackgroundTint(Palette.background)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    RunCard(attributes: context.attributes, state: context.state, isStale: context.isStale, isTight: true)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: context.state.isPaused ? "pause.fill" : "figure.run")
                        .foregroundStyle(Palette.link)
                    Text(context.state.distance)
                        .font(.sofia(15, .bold).monospacedDigit())
                }
            } compactTrailing: {
                RunTime(state: context.state, isStale: context.isStale)
                    .font(.sofia(15, .bold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "figure.run")
                    .foregroundStyle(Palette.link)
            }
        }
    }
}

// MARK: - Card

private struct RunCard: View {
    let attributes: RunActivityAttributes
    let state: RunActivityAttributes.ContentState
    let isStale: Bool
    /// The Dynamic Island is lower than the lock screen card and cuts off its corners.
    var isTight = false

    var body: some View {
        VStack(spacing: isTight ? 5 : 14) {
            HStack {
                Text(attributes.title)
                Spacer()
                Text(status).foregroundStyle(warnsOffRoute ? Palette.amber : Palette.label)
            }
            .font(.sofia(15, .semibold))
            HStack(alignment: .center, spacing: 8) {
                number(Text(state.distance), attributes.distanceName)
                number(RunTime(state: state, isStale: isStale), "Time")
                number(Text(state.pace), "Avg. Pace")
                if !isStale { pauseButton }
            }
            if let progress = state.progress, let remaining = state.remaining {
                HStack(spacing: 12) {
                    ProgressBar(fraction: progress, color: state.isPaused || isStale ? Palette.idle : Palette.blue)
                    Text(remaining).font(.sofia(15, .semibold).monospacedDigit())
                }
                .padding(.horizontal, isTight ? 12 : 0)
            }
        }
        .foregroundStyle(.white)
    }

    private var status: String {
        if isStale { return "Open Stridewell to continue" }
        if warnsOffRoute { return "Off route" }
        return state.isPaused ? "Paused" : "Recording"
    }

    private var warnsOffRoute: Bool { state.isOffRoute == true && !isStale && !state.isPaused }

    private func number(_ value: some View, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            value.font(.sofia(isTight ? 24 : 27, .bold).monospacedDigit())
            Text(label)
                .font(.sofia(14, .regular))
                .foregroundStyle(Palette.label)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        // A running timer asks for all the width it can get.
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pauseButton: some View {
        Toggle("Pause run", isOn: state.isPaused, intent: SetRunPaused(isPaused: !state.isPaused))
            .toggleStyle(PauseButtonStyle(size: isTight ? 44 : 50))
    }
}

/// A toggle, because iOS flips one as soon as it is pressed. A button only
/// changes with the next update, seconds later.
private struct PauseButtonStyle: ToggleStyle {
    let size: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        Image(systemName: configuration.isOn ? "play.fill" : "pause.fill")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(configuration.isOn ? .white : Palette.background)
            .frame(width: size, height: size)
            .background(configuration.isOn ? Palette.blue : Palette.light, in: Circle())
    }
}

/// Counts up by itself between updates; stands still while paused.
private struct RunTime: View {
    let state: RunActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if state.isPaused || isStale {
            Text(state.time)
        } else {
            Text(timerInterval: state.timerStart...state.timerStart.addingTimeInterval(24 * 3600), countsDown: false)
        }
    }
}

private struct ProgressBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(Palette.track)
            Capsule().fill(color).frame(width: max(proxy.size.width * fraction, 6))
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

// MARK: - Style

private enum Palette {
    static let background = color(0x161815)
    static let light = color(0xF5F5F5)
    static let label = color(0xA9ACA6)
    static let blue = color(0x3684FC)
    static let link = color(0x7DB1FF)
    static let amber = color(0xFFB454)
    static let idle = color(0x8B8F88)
    static let track = color(0x42463F)

    private static func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

private extension Font {
    static func sofia(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        switch weight {
        case .bold:     return .custom("SofiaSans-Bold", size: size)
        case .semibold: return .custom("SofiaSans-SemiBold", size: size)
        case .medium:   return .custom("SofiaSans-Medium", size: size)
        default:        return .custom("SofiaSans-Regular", size: size)
        }
    }
}

// MARK: - Previews

private extension RunActivityAttributes {
    static let sample = RunActivityAttributes(title: "Easy Run", distanceName: "Miles")
}

private extension RunActivityAttributes.ContentState {
    static let running = RunActivityAttributes.ContentState(
        isPaused: false, timerStart: Date().addingTimeInterval(-2553), time: "42:33", distance: "4.71", pace: "9:02",
        progress: 0.78, remaining: "1.29 mi left"
    )
    static let paused = RunActivityAttributes.ContentState(
        isPaused: true, timerStart: Date().addingTimeInterval(-1852), time: "30:52", distance: "3.42", pace: "9:02",
        progress: 0.57, remaining: "2.58 mi left"
    )
    static let offRoute = RunActivityAttributes.ContentState(
        isPaused: false, timerStart: Date().addingTimeInterval(-201), time: "3:21", distance: "0.37", pace: "9:04",
        progress: 0.06, remaining: "5.63 mi left", isOffRoute: true
    )
    static let open = RunActivityAttributes.ContentState(
        isPaused: false, timerStart: Date().addingTimeInterval(-4210), time: "1:10:10", distance: "8.02", pace: "8:45",
        progress: nil, remaining: nil
    )
}

#Preview("Lock screen", as: .content, using: RunActivityAttributes.sample) {
    RunLiveActivityWidget()
} contentStates: {
    RunActivityAttributes.ContentState.running
    RunActivityAttributes.ContentState.paused
    RunActivityAttributes.ContentState.offRoute
    RunActivityAttributes.ContentState.open
}

#Preview("Dynamic Island", as: .dynamicIsland(.expanded), using: RunActivityAttributes.sample) {
    RunLiveActivityWidget()
} contentStates: {
    RunActivityAttributes.ContentState.running
}
