//
//  WhatsNextSection.swift
//  Stridewell
//
//  "What's next?" at the bottom of the goal recap: the three options with the
//  coach's pick marked, then Continue. While a plan is being built or waits
//  for confirmation, a prompt to go back to it stands in for the options.
//

import SwiftUI

struct WhatsNextSection: View {

    enum Mode: Equatable {
        case choose
        /// A plan is being built.
        case building
        /// A plan is ready to review.
        case ready
    }

    let presentation: NextPlanPresentation
    var mode: Mode = .choose
    @Binding var selection: NextPlanChoice?
    var isWorking = false
    /// "Recover and maintain" was just recorded.
    var maintainRecorded = false
    var errorMessage: String? = nil
    var onContinue: () -> Void = {}
    var onResume: () -> Void = {}
    var onChooseAgain: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("What's next?")
                    .font(.sofiaSans(size: 22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                if mode == .choose {
                    Text(presentation.subtitle)
                        .font(.sofiaSans(size: 16))
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            switch mode {
            case .choose:
                options
            case .building:
                OpenPlanCard(
                    title: "Your next plan is being built.",
                    message: "Your coach is building it from this block. We'll let you know when it's ready.",
                    actionTitle: "View progress",
                    action: onResume
                )
            case .ready:
                OpenPlanCard(
                    title: "Your next plan is ready.",
                    message: "Review it, then start training when you're ready.",
                    actionTitle: "Review your plan",
                    action: onResume,
                    secondaryTitle: "Choose something else",
                    secondaryAction: onChooseAgain
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var options: some View {
        VStack(spacing: Spacing.sm + Spacing.xs) {
            ForEach(NextPlanChoice.allCases) { choice in
                NextStepOptionCard(
                    title: choice.title,
                    message: choice.subtitle,
                    isSelected: selection == choice,
                    isSuggested: presentation.suggestion == choice
                ) {
                    selection = choice
                }
            }
            .disabled(isWorking)

            if let errorMessage {
                Text(errorMessage)
                    .font(.sofiaSans(size: 15))
                    .foregroundStyle(AppColor.destructive)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if maintainRecorded && selection == .maintain {
                MaintainConfirmation()
                    .padding(.top, Spacing.sm)
            } else {
                WhatsNextButton(title: "Continue", isEnabled: selection != nil, isLoading: isWorking,
                                action: onContinue)
                    .padding(.top, Spacing.sm)
            }
        }
    }
}

// MARK: - Option

/// One option: radio, title, "Coach's pick" when it is, and a description.
struct NextStepOptionCard: View {
    let title: String
    let message: String
    let isSelected: Bool
    var isSuggested = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: Spacing.md) {
                RadioMark(isSelected: isSelected)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    // "Coach's pick" drops below the title when they don't fit.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) { heading }
                        VStack(alignment: .leading, spacing: 2) { heading }
                    }
                    Text(message)
                        .font(.sofiaSans(size: 15))
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColor.cardSurface, in: RoundedRectangle(cornerRadius: CornerRadius.md))
            .overlay {
                RoundedRectangle(cornerRadius: CornerRadius.md)
                    .strokeBorder(isSelected ? AppColor.accent : AppColor.progressTrackEmpty,
                                  lineWidth: isSelected ? 1.5 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: CornerRadius.md))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(isSuggested ? "Your coach's pick" : "")
    }

    @ViewBuilder
    private var heading: some View {
        Text(title)
            .font(.sofiaSans(size: 18, weight: .semibold))
            .foregroundStyle(AppColor.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
        if isSuggested {
            Text("Coach's pick")
                .font(.sofiaSans(size: 14, weight: .semibold))
                .foregroundStyle(AppColor.accent)
        }
    }
}

private struct RadioMark: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            if isSelected {
                Circle().fill(AppColor.accent)
                Circle().fill(.white).frame(width: 8, height: 8)
            } else {
                Circle().strokeBorder(AppColor.textTertiary, lineWidth: 1.5)
            }
        }
        .frame(width: 22, height: 22)
        .padding(.top, 1)
    }
}

// MARK: - Button

/// Full-width capsule in the accent color, as designed for "Continue".
struct WhatsNextButton: View {
    let title: String
    var isEnabled = true
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title)
                    .font(.sofiaSans(size: 18, weight: .semibold))
                    .foregroundStyle(isEnabled ? AppColor.textPrimary : AppColor.textSecondary)
                    .opacity(isLoading ? 0 : 1)
                if isLoading { ProgressView() }
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(AppColor.accent.opacity(isEnabled ? 1 : 0.4), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled || isLoading)
    }
}

// MARK: - Maintain Confirmation

/// Shown in place of Continue once "Recover and maintain" is recorded.
private struct MaintainConfirmation: View {
    var body: some View {
        HStack(alignment: .top, spacing: Spacing.sm + Spacing.xs) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(AppColor.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Got it. Easy running it is.")
                    .font(.sofiaSans(size: 16, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("Your plan keeps rolling forward. Pick a new goal here or on the Plan tab whenever you're ready.")
                    .font(.sofiaSans(size: 15))
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Open Plan

/// Points back to a plan that is being built or waiting for confirmation.
struct OpenPlanCard: View {
    let title: String
    let message: String
    let actionTitle: String
    let action: () -> Void
    var secondaryTitle: String? = nil
    var secondaryAction: () -> Void = {}

    var body: some View {
        CardView(padding: Spacing.md + Spacing.xs) {
            VStack(alignment: .leading, spacing: Spacing.md) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(title)
                        .font(.sofiaSans(size: 18, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(message)
                        .font(.sofiaSans(size: 15))
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                WhatsNextButton(title: actionTitle, action: action)
                if let secondaryTitle {
                    Button(secondaryTitle, action: secondaryAction)
                        .font(.sofiaSans(size: 16, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - Previews

#if DEBUG
private struct SectionPreview: View {
    let recap: GoalRecap
    var mode: WhatsNextSection.Mode = .choose
    var maintainRecorded = false
    @State private var selection: NextPlanChoice?

    init(recap: GoalRecap, mode: WhatsNextSection.Mode = .choose, selection: NextPlanChoice? = nil,
         maintainRecorded: Bool = false) {
        self.recap = recap
        self.mode = mode
        self.maintainRecorded = maintainRecorded
        _selection = State(initialValue: selection ?? NextPlanPresentation(recap: recap).suggestion)
    }

    var body: some View {
        ScrollView {
            WhatsNextSection(presentation: NextPlanPresentation(recap: recap), mode: mode,
                             selection: $selection, maintainRecorded: maintainRecorded)
                .padding(Spacing.md + Spacing.xs)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

#Preview("Coach's pick") {
    SectionPreview(recap: .sampleReady)
}

#Preview("Result pending") {
    SectionPreview(recap: .sampleResultPending)
}

#Preview("Maintain recorded") {
    SectionPreview(recap: .sampleFitness, selection: .maintain, maintainRecorded: true)
}

#Preview("Building") {
    SectionPreview(recap: .sampleReady, mode: .building)
}

#Preview("Ready") {
    SectionPreview(recap: .sampleReady, mode: .ready)
}

#Preview("Dark") {
    SectionPreview(recap: .sampleReady)
        .preferredColorScheme(.dark)
}

#Preview("Large text") {
    SectionPreview(recap: .sampleReady)
        .dynamicTypeSize(.accessibility2)
}
#endif
