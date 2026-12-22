//
//  PlanRevealContent.swift
//  Stridewell
//

import SwiftUI

struct PlanRevealContent: View {

    let screenState: ScreenState
    let confirmError: String?
    /// What confirming changes for an athlete who already has a goal. Set, the
    /// plan ends with "Ready to switch?" in place of the "Start training" bar.
    var closing: String? = nil
    var onConfirm: () -> Void = {}
    var onRetry: () -> Void = {}

    enum ScreenState {
        case loading
        case loaded(PlanVersionResponse)
        case confirming(PlanVersionResponse)
        case error(String)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            switch screenState {
            case .loading:
                loadingView

            case .loaded(let plan):
                planContent(plan, isConfirming: false)

            case .confirming(let plan):
                planContent(plan, isConfirming: true)

            case .error(let message):
                errorView(message)
            }
        }
    }

    // MARK: - Loading

    private var loadingView: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView("Building preview…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    // MARK: - Error

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("Try again", action: onRetry)
                .buttonStyle(.bordered)
            Spacer()
        }
    }

    // MARK: - Plan Content

    private func planContent(_ plan: PlanVersionResponse, isConfirming: Bool) -> some View {
        let days = plan.weeks.first?.days ?? []

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {

                let phase = FormatUtils.phaseName(plan.phase_label)
                if let notes = plan.coaching_notes, !notes.isEmpty {
                    coachCard(notes, phase: phase)
                        .padding(.horizontal, 16)
                        .padding(.top, 20)
                        .padding(.bottom, 16)
                } else if let phase {
                    phaseTitle(phase)
                        .padding(.horizontal, 16)
                        .padding(.top, 20)
                        .padding(.bottom, 12)
                }

                Divider().padding(.leading, 16)
                ForEach(days) { day in
                    WorkoutCard(day: day)
                    Divider().padding(.leading, 68)
                }

                if let bullets = plan.rationale_bullets, !bullets.isEmpty {
                    rationaleSection(bullets)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                }

                if let flags = plan.warning_flags, !flags.isEmpty {
                    warningSection(flags)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                }

                if let closing {
                    PlanSwitchCard(message: closing, errorMessage: confirmError,
                                   isConfirming: isConfirming, onConfirm: onConfirm)
                        .padding(16)
                } else {
                    Color.clear.frame(height: 96)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if closing == nil { confirmBar(isConfirming: isConfirming) }
        }
    }

    private func confirmBar(isConfirming: Bool) -> some View {
        VStack(spacing: 4) {
            if let err = confirmError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            Button(action: onConfirm) {
                Group {
                    if isConfirming {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text("Start training")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isConfirming)
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(.regularMaterial)
    }

    // MARK: - Sub-views

    private func coachCard(_ notes: String, phase: String?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let phase {
                phaseTitle(phase)
            }
            Text(notes)
                .font(.subheadline)
                .foregroundStyle(.primary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func phaseTitle(_ phase: String) -> some View {
        Text(phase)
            .font(.cardTitle)
            .foregroundStyle(AppColor.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private func rationaleSection(_ bullets: [String]) -> some View {
        DisclosureGroup("Why this plan?") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(bullets, id: \.self) { bullet in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                            .foregroundStyle(.secondary)
                        Text(bullet)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 8)
        }
        .font(.subheadline.weight(.medium))
    }

    private func warningSection(_ flags: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(flags, id: \.self) { flag in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                    Text(flag)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .background(Color.red.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Switch Card

/// "Ready to switch?": what confirming the plan changes, then the button.
struct PlanSwitchCard: View {
    let message: String
    var errorMessage: String? = nil
    var isConfirming = false
    var onConfirm: () -> Void = {}

    var body: some View {
        CardView(padding: Spacing.md + Spacing.xs) {
            VStack(alignment: .leading, spacing: Spacing.md) {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Text("Ready to switch?")
                        .font(.sofiaSans(size: 22, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(message)
                        .font(.sofiaSans(size: 16))
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.sofiaSans(size: 15))
                        .foregroundStyle(AppColor.destructive)
                        .fixedSize(horizontal: false, vertical: true)
                }
                WhatsNextButton(title: "Use this plan", isLoading: isConfirming, action: onConfirm)
            }
        }
    }
}

// MARK: - Previews

private func mockPlan(
    notes: String? = "We're starting with a gentle base-building phase to establish your aerobic foundation before adding intensity."
) -> PlanVersionResponse {
    PlanVersionResponse(
        plan_version_id: "pv_preview",
        source: .architect,
        start_date: "2026-03-10",
        horizon_days: 7,
        phase_label: "base",
        coaching_notes: notes,
        rationale_bullets: [
            "Your recent weekly mileage of 25 km suggests a solid foundation",
            "Building to 35 km/week over 4 weeks before adding tempo work",
            "Rest days placed after back-to-back run days for recovery"
        ],
        warning_flags: ["Avoid running on consecutive days if shin pain returns"],
        weeks: [
            PlanVersionWeek(
                week_number: 1,
                start_date: "2026-03-10",
                days: [
                    PlanDay(date: "2026-03-10", workout: Workout(type: .easy, label: "Easy Run", description: "Relaxed pace, focus on form", target_distance_m: 5000, target_duration_s: 1800, target_pace_s_per_km: 360, intensity: .easy, notes: nil), notes: nil),
                    PlanDay(date: "2026-03-11", workout: Workout(type: .rest, label: "Rest Day", description: nil, target_distance_m: nil, target_duration_s: nil, target_pace_s_per_km: nil, intensity: .very_easy, notes: nil), notes: nil),
                    PlanDay(date: "2026-03-12", workout: Workout(type: .tempo, label: "Tempo Run", description: "Warm up 10 min, tempo 20 min, cool down 10 min", target_distance_m: 8000, target_duration_s: 2400, target_pace_s_per_km: 300, intensity: .moderate, notes: "Keep tempo effort conversational-plus"), notes: nil),
                ]
            )
        ]
    )
}

#Preview("Loading") {
    NavigationStack {
        PlanRevealContent(screenState: .loading, confirmError: nil)
            .navigationTitle("Your plan")
            .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Loaded") {
    NavigationStack {
        PlanRevealContent(screenState: .loaded(mockPlan()), confirmError: nil)
            .navigationTitle("Your plan")
            .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Loaded, no notes") {
    NavigationStack {
        PlanRevealContent(screenState: .loaded(mockPlan(notes: nil)), confirmError: nil)
            .navigationTitle("Your plan")
            .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Confirm Error") {
    NavigationStack {
        PlanRevealContent(
            screenState: .loaded(mockPlan()),
            confirmError: "Failed to confirm plan. Please try again."
        )
        .navigationTitle("Your plan")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Ready to switch") {
    ScrollView {
        VStack(spacing: Spacing.md) {
            PlanSwitchCard(message: "Your race moves to May 16. The 5 weeks you have trained still count.")
            PlanSwitchCard(message: "Vancouver Marathon ends here and moves to past plans.",
                           errorMessage: "This plan can't be started any more.")
            PlanSwitchCard(message: "Your goal time is now 3:45:00. The 5 weeks you have trained still count.",
                           isConfirming: true)
        }
        .padding(Spacing.md)
    }
    .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Error") {
    NavigationStack {
        PlanRevealContent(
            screenState: .error("Could not load your plan. Please try again."),
            confirmError: nil
        )
        .navigationTitle("Your plan")
        .navigationBarTitleDisplayMode(.inline)
    }
}
