//
//  GoalCardView.swift
//  Stridewell
//
//  Goal Card — shows the user's training goal, race date, week progress,
//  and total miles run since plan start. Counts down the final week and
//  shows the result once the goal is complete.
//


import SwiftUI

struct GoalCardView: View {

    let summary: GoalSummary

    @Environment(\.settingsStore) private var settingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {

            // Row 1: Goal name
            Text(summary.goalName)
                .font(.sofiaSans(size: 24, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)

            // Row 2: Race date, status pill and status detail (each optional)
            if summary.formattedRaceDate != nil || pill != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        dateAndPill
                        Spacer(minLength: Spacing.sm)
                        statusDetail
                    }
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        dateAndPill
                        statusDetail
                    }
                }
            }

            // Row 3: Week progress bar
            progressBar
                .padding(.vertical, Spacing.xs)

            // Rows 4 + 5: Stats grid
            HStack(alignment: .top) {
                // Weeks completed
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Weeks Completed")
                        .font(.sofiaSans(size: 12, weight: .regular))
                        .foregroundStyle(AppColor.textSecondary)
                    Text("\(summary.weeksCompleted)/\(summary.totalWeeks)")
                        .font(.sofiaSans(size: 20, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: Spacing.xs) {
                    Text("Distance Completed")
                        .font(.sofiaSans(size: 12, weight: .regular))
                        .foregroundStyle(AppColor.textSecondary)
                    Text(FormatUtils.distance(summary.distance_completed_m, unit: settingsStore.unitSystem))
                        .font(.sofiaSans(size: 20, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                }
            }
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.input))
        .shadow(color: Color.black.opacity(0.25), radius: 4, x: 0, y: 4)
    }

    // MARK: - Status Row

    private struct Pill {
        let label: String
        let foreground: Color
        let background: Color

        static func accent(_ label: String) -> Pill {
            Pill(label: label,
                 foreground: AppColor.accent,
                 background: AppColor.accent.opacity(0.12))
        }

        static func muted(_ label: String) -> Pill {
            Pill(label: label,
                 foreground: AppColor.textPrimary.opacity(0.65),
                 background: AppColor.textPrimary.opacity(0.08))
        }
    }

    private var pill: Pill? {
        switch summary.phase {
        case .active:                    return nil
        case .finalWeek(let isRace, _):  return .accent(isRace ? "Race week" : "Final week")
        case .raceFinished, .completed:  return .accent("Complete")
        case .resultPending:             return .muted("Result pending")
        }
    }

    private var statusText: String? {
        switch summary.phase {
        case .active, .completed:
            return nil
        case .finalWeek(let isRace, let daysLeft):
            switch daysLeft {
            case ..<1: return isRace ? "Race day" : "Last day"
            case 1:    return "1 day"
            default:   return "\(daysLeft) days"
            }
        case .raceFinished(let seconds):
            return "Finish Time: \(seconds.map { FormatUtils.raceTime($0) } ?? "--")"
        case .resultPending:
            return "Finish Time: --"
        }
    }

    private var dateAndPill: some View {
        HStack(spacing: Spacing.sm) {
            if let raceDate = summary.formattedRaceDate {
                Text(raceDate)
                    .font(.sofiaSans(size: 18, weight: .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
            if let pill {
                Text(pill.label)
                    .textCase(.uppercase)
                    .font(.sofiaSans(size: 10, weight: .bold))
                    .foregroundStyle(pill.foreground)
                    .fixedSize()
                    .padding(.horizontal, Spacing.sm)
                    .padding(.vertical, 3)
                    .background(pill.background, in: Capsule())
            }
        }
    }

    @ViewBuilder
    private var statusDetail: some View {
        if let statusText {
            Text(statusText)
                .font(.sofiaSans(size: 18, weight: .regular))
                .foregroundStyle(AppColor.textSecondary)
        }
    }

    // MARK: - Segmented Progress Bar
    // One rounded pill per week — filled pills = weeks completed.

    private var progressBar: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(summary.totalWeeks, 1), id: \.self) { index in
                RoundedRectangle(cornerRadius: 4)
                    .fill(index < summary.weeksCompleted ? AppColor.accent : AppColor.progressTrackEmpty)
                    .frame(height: 8)
            }
        }
    }
}

// MARK: - Previews

private extension GoalSummary {
    static func sample(
        isRace: Bool = true,
        weeksElapsed: Int,
        totalWeeks: Int,
        distance: Double,
        goalLabel: String? = nil,
        daysUntilEnd: Int? = nil,
        isFinalWeek: Bool = false,
        completion: GoalCompletion? = nil
    ) -> GoalSummary {
        GoalSummary(
            goal_type: isRace ? "race" : "fitness",
            goal_race_date: isRace ? "2026-03-07" : nil,
            goal_race_distance_m: isRace ? 21097.5 : nil,
            goal_race_distance_label: isRace ? "Half marathon" : nil,
            plan_start_date: "2025-12-28",
            horizon_days: totalWeeks * 7,
            weeks_elapsed: weeksElapsed,
            weeks_remaining: totalWeeks - weeksElapsed,
            runs_completed: 18,
            runs_planned_to_date: 21,
            distance_completed_m: distance,
            cycle_id: "cyc_1",
            cycle_kind: completion == nil ? "goal" : "recovery",
            cycle_status: completion == nil ? "active" : "completed",
            cycle_goal_type: isRace ? "race" : "fitness",
            goal_label: goalLabel,
            goal_time_s: isRace ? 6000 : nil,
            end_date: "2026-03-07",
            days_until_end: daysUntilEnd,
            is_final_week: isFinalWeek,
            completion: completion
        )
    }
}

private extension GoalCompletion {
    static func sample(
        raceResult: String?,
        finishTime: Int? = nil,
        headline: String,
        message: String,
        distance: Double
    ) -> GoalCompletion {
        GoalCompletion(
            cycle_id: "cyc_1",
            completed_at: "2026-03-07 18:00:00+00",
            recap_status: nil,
            race_result: raceResult,
            finish_time_s: finishTime,
            goal_met: finishTime.map { $0 <= 6000 },
            headline: headline,
            message: message,
            distance_m: distance,
            dismissed: false
        )
    }
}

private struct GoalCardPreview: View {
    let summaries: [GoalSummary]

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                ForEach(summaries.indices, id: \.self) { GoalCardView(summary: summaries[$0]) }
            }
            .padding(Spacing.md)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

#Preview("Active") {
    GoalCardPreview(summaries: [
        .sample(weeksElapsed: 4, totalWeeks: 10, distance: 134_000, daysUntilEnd: 41),
        .sample(isRace: false, weeksElapsed: 2, totalWeeks: 8, distance: 68_748, daysUntilEnd: 41),
    ])
}

#Preview("Race final week") {
    GoalCardPreview(summaries: [6, 1, 0].map {
        .sample(weeksElapsed: 9, totalWeeks: 10, distance: 437_900,
                goalLabel: "Lake Sammamish Half", daysUntilEnd: $0, isFinalWeek: true)
    })
}

#Preview("Non-race final week") {
    GoalCardPreview(summaries: [6, 1, 0].map {
        .sample(isRace: false, weeksElapsed: 7, totalWeeks: 8, distance: 260_000,
                goalLabel: "Base building", daysUntilEnd: $0, isFinalWeek: true)
    })
}

#Preview("Complete with finish time") {
    GoalCardPreview(summaries: [
        .sample(weeksElapsed: 10, totalWeeks: 10, distance: 458_985,
                goalLabel: "Lake Sammamish Half", daysUntilEnd: 0,
                completion: .sample(raceResult: "detected", finishTime: 5772,
                                    headline: "You crushed it.",
                                    message: "You finished in 1:36:12, 3:48 under your goal.",
                                    distance: 458_985)),
    ])
}

#Preview("Result pending") {
    GoalCardPreview(summaries: [
        .sample(weeksElapsed: 10, totalWeeks: 10, distance: 437_900,
                goalLabel: "Lake Sammamish Half", daysUntilEnd: 0,
                completion: .sample(raceResult: "pending",
                                    headline: "How did race day go?",
                                    message: "Add your result to finish your recap.",
                                    distance: 437_900)),
    ])
}

#Preview("Non-race complete") {
    GoalCardPreview(summaries: [
        .sample(isRace: false, weeksElapsed: 8, totalWeeks: 8, distance: 301_000,
                goalLabel: "Base building", daysUntilEnd: 0,
                completion: .sample(raceResult: nil,
                                    headline: "Block complete.",
                                    message: "8 weeks of training in the books.",
                                    distance: 301_000)),
    ])
}
