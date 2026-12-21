//
//  GoalWidgetView.swift
//  Stridewell
//
//  Home card shown after a goal completes: the server's headline and message,
//  a button into the goal recap, and a close control that dismisses it.
//

import SwiftUI

struct GoalWidgetView: View {

    let completion: GoalCompletion
    let onOpen: () -> Void
    let onDismiss: () -> Void

    private var isResultPending: Bool { completion.race_result == "pending" }

    private var kicker: String {
        isResultPending || completion.race_result == "did_not_race" ? "Plan Complete" : "Goal Completed"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(kicker)
                .font(.sofiaSans(size: 13, weight: .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .padding(.trailing, Spacing.lg)

            Text(completion.headline)
                .font(.sofiaSans(size: 22, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Text(completion.message)
                .font(.sofiaSans(size: 14))
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: onOpen) {
                Text(isResultPending ? "Add race result" : "View goal recap")
                    .font(.sofiaSans(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: CornerRadius.sm + 2))
            .controlSize(.large)
            .tint(AppColor.accent)
            .padding(.top, Spacing.md)
        }
        .padding(Spacing.md + Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.input))
        .overlay(alignment: .topTrailing) {
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary.opacity(0.6))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 4)
    }
}

// MARK: - Previews

private extension GoalCompletion {
    static func sample(raceResult: String?, headline: String, message: String) -> GoalCompletion {
        GoalCompletion(
            cycle_id: "cyc_1",
            completed_at: "2026-03-07 18:00:00+00",
            recap_status: "ready",
            race_result: raceResult,
            finish_time_s: raceResult == "detected" ? 5772 : nil,
            goal_met: raceResult == "detected" ? true : nil,
            headline: headline,
            message: message,
            distance_m: 458_985,
            dismissed: false
        )
    }
}

#Preview("Completed and pending") {
    ScrollView {
        VStack(spacing: Spacing.md) {
            GoalWidgetView(
                completion: .sample(raceResult: "detected",
                                    headline: "You crushed it.",
                                    message: "You finished in 1:36:12, 3:48 under your goal."),
                onOpen: {}, onDismiss: {}
            )
            GoalWidgetView(
                completion: .sample(raceResult: "pending",
                                    headline: "How did race day go?",
                                    message: "Add your result to finish your recap."),
                onOpen: {}, onDismiss: {}
            )
            GoalWidgetView(
                completion: .sample(raceResult: nil,
                                    headline: "Block complete.",
                                    message: "8 weeks of training in the books."),
                onOpen: {}, onDismiss: {}
            )
            GoalWidgetView(
                completion: .sample(raceResult: "did_not_race",
                                    headline: "Race postponed.",
                                    message: "Your training block is done. Pick a new race date when you are ready."),
                onOpen: {}, onDismiss: {}
            )
        }
        .padding(Spacing.md)
    }
    .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Dark") {
    GoalWidgetView(
        completion: .sample(raceResult: "detected",
                            headline: "You went the distance.",
                            message: "You finished in 1:52:40."),
        onOpen: {}, onDismiss: {}
    )
    .padding(Spacing.md)
    .preferredColorScheme(.dark)
}
