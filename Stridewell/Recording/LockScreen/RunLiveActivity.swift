//
//  RunLiveActivity.swift
//  Stridewell
//
//  Keeps the run on the lock screen and in the Dynamic Island up to date.
//

import ActivityKit
import Foundation

final class RunLiveActivity: RunLockScreen {

    private var activity: Activity<RunActivityAttributes>?
    /// Updates go out one after another, so an old one can't land last.
    private var lastChange: Task<Void, Never>?

    /// Without an update for this long the app is no longer recording, and the
    /// lock screen says so.
    private static let staleAfter = 60.0

    func show(_ session: RunSession, metrics: RunMetrics, isPaused: Bool) {
        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let format = Self.format(session)
        activity = try? Activity.request(
            attributes: RunActivityAttributes(title: session.title, distanceName: format.distanceName),
            content: Self.content(session, metrics: metrics, isPaused: isPaused)
        )
    }

    func update(_ session: RunSession, metrics: RunMetrics, isPaused: Bool, reachedTarget: Bool) {
        guard let activity else { return }
        let content = Self.content(session, metrics: metrics, isPaused: isPaused)
        var alert: AlertConfiguration?
        if reachedTarget, let target = session.target {
            alert = AlertConfiguration(
                title: "\(Self.format(session).targetReached(target))",
                body: "Keep going, or pause to finish.",
                sound: .default
            )
        }
        change { await activity.update(content, alertConfiguration: alert) }
    }

    /// Also removes what an earlier launch of the app left behind.
    func end() {
        activity = nil
        for activity in Activity<RunActivityAttributes>.activities {
            change { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func settle() async {
        await lastChange?.value
    }

    private func change(_ change: @escaping () async -> Void) {
        let previous = lastChange
        lastChange = Task {
            await previous?.value
            await change()
        }
    }

    // MARK: - Content

    private static func format(_ session: RunSession) -> RunFormat {
        RunFormat(unit: session.lapLength == 1000 ? .metric : .imperial)
    }

    static func content(_ session: RunSession, metrics: RunMetrics, isPaused: Bool,
                        now: Date = Date()) -> ActivityContent<RunActivityAttributes.ContentState> {
        let format = format(session)
        let progress = session.target.map { RunProgress(target: $0, metrics: metrics) }
        return ActivityContent(
            state: RunActivityAttributes.ContentState(
                isPaused: isPaused,
                timerStart: now.addingTimeInterval(-metrics.moving),
                time: format.time(metrics.moving),
                distance: format.distance(metrics.distance),
                pace: format.pace(metrics.averagePace),
                progress: progress?.fraction,
                remaining: format.remaining(progress).map { stat in
                    let amount = [stat.value, stat.unit].filter { !$0.isEmpty }.joined(separator: " ")
                    return progress?.isReached == true ? "\(amount) extra" : "\(amount) left"
                }
            ),
            staleDate: now.addingTimeInterval(staleAfter)
        )
    }
}
