//
//  YourGoalCard.swift
//  Stridewell
//
//  Last card on the Plan tab: the active goal, with the way to change it or
//  back to a requested plan, and past plans.
//

import SwiftUI

struct YourGoalCard: View {

    /// Nil without an active goal, when only past plans are shown.
    let goal: YourGoalPresentation.Row?
    var onOpenGoal: () -> Void = {}
    var onOpenPastPlans: () -> Void = {}

    var body: some View {
        CardView {
            VStack(alignment: .leading, spacing: Spacing.sm + Spacing.xs) {
                if let goal {
                    goalRow(goal)
                    Divider()
                }
                pastPlansRow
            }
        }
    }

    private func goalRow(_ goal: YourGoalPresentation.Row) -> some View {
        Button(action: onOpenGoal) {
            HStack(spacing: Spacing.sm + Spacing.xs) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Your goal")
                        .font(.cardCaption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                    rowText(title: goal.title, caption: goal.caption)
                }
                Spacer(minLength: 0)
                if goal.opensPlan {
                    chevron
                } else {
                    Text("Change")
                        .font(.cardBody)
                        .foregroundStyle(.tint)
                        .fixedSize()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var pastPlansRow: some View {
        Button(action: onOpenPastPlans) {
            HStack(spacing: Spacing.sm + Spacing.xs) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    rowText(title: "Past plans", caption: "Your finished goals and their recaps")
                }
                Spacer(minLength: 0)
                chevron
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func rowText(title: String, caption: String) -> some View {
        Text(title)
            .font(.cardTitle)
            .foregroundStyle(.primary)
            .multilineTextAlignment(.leading)
        Text(caption)
            .font(.cardCaption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .foregroundStyle(.secondary)
    }
}

// MARK: - Previews

#if DEBUG
private struct CardPreview: View {
    var body: some View {
        let race = YourGoalPresentation(summary: .sampleActiveRace, unit: .imperial)
        let fitness = YourGoalPresentation(summary: .sampleActiveFitness, unit: .imperial)
        ScrollView {
            VStack(spacing: Spacing.md) {
                YourGoalCard(goal: race.row(status: nil))
                YourGoalCard(goal: fitness.row(status: nil))
                YourGoalCard(goal: race.row(status: .sampleSameRace(status: "building")))
                YourGoalCard(goal: race.row(status: .sampleSameRace(status: "ready")))
                YourGoalCard(goal: race.row(status: NextPlanStatus(status: "ready", choice: "fitness",
                                                                   plan_version_id: "pv_next")))
                YourGoalCard(goal: nil)
            }
            .padding(Spacing.md)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

#Preview("All states") {
    CardPreview()
}

#Preview("Dark") {
    CardPreview()
        .preferredColorScheme(.dark)
}

#Preview("Large text") {
    CardPreview()
        .dynamicTypeSize(.accessibility2)
}
#endif
