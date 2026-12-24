//
//  OnboardingTitle.swift
//  Stridewell
//
//  Large white title for the screens with a full-bleed photo. A dark fade behind it
//  keeps the title readable on light photos and leaves the rest of the photo as is.
//

import SwiftUI

struct OnboardingTitle: View {

    let text: String
    var topPadding: CGFloat = 0

    /// How far the fade reaches below the title.
    private let fadeHeight: CGFloat = 150

    var body: some View {
        Text(text)
            .font(.system(size: 50, weight: .bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Spacing.lg)
            .padding(.top, topPadding)
            .frame(maxWidth: .infinity)
            .background { fade }
            // White status bar icons, which stay visible on the darkened photo.
            .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private var fade: some View {
        VStack(spacing: 0) {
            Color.black.opacity(0.5)
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.5), location: 0),
                    .init(color: .black.opacity(0.42), location: 0.25),
                    .init(color: .black.opacity(0.25), location: 0.5),
                    .init(color: .black.opacity(0.08), location: 0.75),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: fadeHeight)
        }
        .padding(.bottom, -fadeHeight)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }
}

// MARK: - Previews

#Preview("Light photo") {
    NavigationStack {
        ZStack(alignment: .top) {
            OnboardingBackground(image: "lessons")
            OnboardingTitle(text: "The Lessons")
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Two lines") {
    NavigationStack {
        ZStack(alignment: .top) {
            OnboardingBackground(image: "goal")
            OnboardingTitle(text: "Your Goal. Our Goal")
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}
