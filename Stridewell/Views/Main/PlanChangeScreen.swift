//
//  PlanChangeScreen.swift
//  Stridewell
//
//  M11: Renders a DecisionRecord to explain what changed in the
//  athlete's plan and why. Pushed from PlanChangeBanner tap.
//

import SwiftUI

struct PlanChangeScreen: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.planStore) private var planStore
    @Environment(\.chatStore) private var chatStore
    @Environment(\.dismiss) private var dismiss

    @State private var screenState: LoadableState<DecisionRecord> = .loading

    var body: some View {
        ZStack {
            MapBackground()

            switch screenState {
            case .loading:
                LoadingStateView(message: "Loading changes...")

            case .empty:
                EmptyStateView(
                    title: "No changes to show",
                    subtitle: "Your plan hasn't been modified yet."
                )

            case .error(let message):
                ErrorStateView(message: message) {
                    Task { await loadDecision() }
                }

            case .loaded(let record):
                decisionContent(record)
            }
        }
        .navigationTitle("Plan Update")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadDecision() }
    }

    // MARK: - Decision Content

    private func decisionContent(_ record: DecisionRecord) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {

                // Header + timestamp
                headerSection(record)

                // Trigger badge
                triggerSection(record.trigger)

                // What changed
                if !record.diff_summary.isEmpty {
                    diffSection(record.diff_summary)
                }

                // Why it changed
                if !record.rationale_bullets.isEmpty {
                    rationaleSection(record.rationale_bullets)
                }

                // Signals used
                if let signals = record.signals_used,
                   (signals.fatigue_trend != nil || signals.injury_risk_level != nil) {
                    signalsSection(signals)
                }

                // Dismiss button
                gotItButton

                // Chat entry — routes to Explainer Agent via existing orchestrator intent detection
                discussWithCoachButton
            }
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.md)
        }
    }

    // MARK: - Header

    private func headerSection(_ record: DecisionRecord) -> some View {
        CardView {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Your plan was updated")
                    .font(.sectionTitle)
                Text(Self.formatTimestamp(record.created_at))
                    .font(.cardCaption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Trigger Badge

    private func triggerSection(_ trigger: DecisionTrigger) -> some View {
        CardView {
            HStack(spacing: Spacing.sm) {
                Image(systemName: triggerIcon(trigger))
                    .foregroundStyle(Color.accentColor)
                Text(triggerLabel(trigger))
                    .font(.cardTitle)
            }
        }
    }

    // MARK: - Diff Summary

    private func diffSection(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("What changed")
                .font(.sectionTitle)

            CardView {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .top, spacing: Spacing.sm) {
                            Text("•")
                                .foregroundStyle(.secondary)
                            Text(item)
                                .font(.cardBody)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Rationale

    private func rationaleSection(_ bullets: [String]) -> some View {
        CardView {
            DisclosureGroup("Here's why") {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    ForEach(Array(bullets.enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .top, spacing: Spacing.sm) {
                            Text("•")
                                .foregroundStyle(.secondary)
                            Text(bullet)
                                .font(.cardBody)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Spacing.sm)
            }
            .font(.cardTitle)
        }
    }

    // MARK: - Signals

    private func signalsSection(_ signals: SignalsUsed) -> some View {
        CardView {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("Signals")
                    .font(.cardCaption)
                    .foregroundStyle(.secondary)

                if let fatigue = signals.fatigue_trend {
                    HStack {
                        Text("Fatigue trend")
                            .font(.cardBody)
                        Spacer()
                        Text(fatigue.replacingOccurrences(of: "_", with: " ").capitalized)
                            .font(.cardBody)
                            .foregroundStyle(.secondary)
                    }
                }

                if let injury = signals.injury_risk_level {
                    HStack {
                        Text("Injury risk")
                            .font(.cardBody)
                        Spacer()
                        Text(injury.replacingOccurrences(of: "_", with: " ").capitalized)
                            .font(.cardBody)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Got It Button

    private var gotItButton: some View {
        Button {
            dismiss()
        } label: {
            Text("Got it")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.sm)
        }
        .buttonStyle(.borderedProminent)
        .padding(.top, Spacing.sm)
    }

    // MARK: - Discuss With Coach Button

    private var discussWithCoachButton: some View {
        Button {
            chatStore.pendingInitialMessage = "Can you walk me through why my plan changed?"
            NotificationCenter.default.post(name: .switchToChat, object: nil)
            dismiss()
        } label: {
            Text("Discuss with coach")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.sm)
        }
        .buttonStyle(.bordered)
    }

    // MARK: - Data Loading

    private func loadDecision() async {
        screenState = .loading

        let result = await apiClient.latestDecision()

        switch result {
        case .success(let response):
            screenState = .loaded(response.decision_record)
        case .failure(let status, let message):
            if status == 404 {
                screenState = .empty
            } else {
                screenState = .error(message)
            }
        }
    }

    // MARK: - Helpers

    private func triggerLabel(_ trigger: DecisionTrigger) -> String {
        switch trigger {
        case .new_activity:             return "Run completed"
        case .missed_workout:           return "Missed workout"
        case .modified_workout:         return "Workout changed"
        case .reflection_submitted:     return "Reflection submitted"
        case .user_requested_recalc:    return "Recalculation requested"
        case .fatigue_flag:             return "High fatigue detected"
        case .injury_flag:              return "Injury reported"
        case .fitness_profile_updated:  return "Fitness updated"
        case .onboarding:               return "Initial plan created"
        case .block_review_drift,
             .block_review_replan:      return "Weekly review"
        case .cycle_completed:          return "Goal completed"
        case .maintenance_extended:     return "Maintenance week added"
        case .unknown:                  return "Plan updated"
        }
    }

    private func triggerIcon(_ trigger: DecisionTrigger) -> String {
        switch trigger {
        case .new_activity:             return "figure.run"
        case .missed_workout:           return "calendar.badge.minus"
        case .modified_workout:         return "pencil"
        case .reflection_submitted:     return "text.badge.checkmark"
        case .user_requested_recalc:    return "arrow.triangle.2.circlepath"
        case .fatigue_flag:             return "battery.25"
        case .injury_flag:              return "bandage"
        case .fitness_profile_updated:  return "chart.line.uptrend.xyaxis"
        case .onboarding:               return "sparkles"
        case .block_review_drift,
             .block_review_replan:      return "calendar.badge.checkmark"
        case .cycle_completed:          return "flag.checkered"
        case .maintenance_extended:     return "calendar.badge.plus"
        case .unknown:                  return "calendar"
        }
    }

    private static func formatTimestamp(_ iso: String) -> String {
        DateUtils.displayDateTime(iso)
    }
}
