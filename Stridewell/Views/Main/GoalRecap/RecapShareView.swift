//
//  RecapShareView.swift
//  Stridewell
//
//  "Share recap" and the image it shares: 1080 x 1350, drawn at 360 x 450
//  points and the same in Dark Mode and at every text size.
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Button

/// Opens the system share sheet with the recap's card.
struct ShareRecapButton: View {
    let card: RecapShareCard

    @State private var image: RecapShareImage? = nil

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image, preview: SharePreview(card.title, image: Image(uiImage: image.uiImage))) {
                    label
                }
            } else {
                label
            }
        }
        .buttonStyle(.plain)
        .task(id: card) { image = RecapShareImage(card: card) }
    }

    private var label: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "square.and.arrow.up")
                .font(.body.weight(.medium))
            Text("Share recap")
                .font(.sofiaSans(size: 18, weight: .semibold))
        }
        .foregroundStyle(AppColor.textPrimary)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(AppColor.cardSurface, in: Capsule())
        .overlay { Capsule().strokeBorder(AppColor.progressTrackEmpty, lineWidth: 1) }
        .contentShape(Capsule())
    }
}

// MARK: - Image

/// A rendered card, shared as a PNG file.
struct RecapShareImage: Transferable {
    let uiImage: UIImage
    let png: Data

    @MainActor
    init?(card: RecapShareCard) {
        let renderer = ImageRenderer(content: RecapShareCardView(card: card))
        renderer.scale = RecapShareCardView.scale
        renderer.isOpaque = true
        guard let uiImage = renderer.uiImage, let png = uiImage.pngData() else { return nil }
        self.uiImage = uiImage
        self.png = png
    }

    nonisolated static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }
            .suggestedFileName("StrideWell recap.png")
    }
}

// MARK: - Card

struct RecapShareCardView: View {

    static let size = CGSize(width: 360, height: 450)
    static let scale: CGFloat = 3

    let card: RecapShareCard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("StrideWell")
                    .font(.sofiaSans(size: 17, weight: .heavy))
                Spacer(minLength: Spacing.sm)
                Text(card.status)
                    .font(.sofiaSans(size: 14))
                    .opacity(Self.quiet)
            }

            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(card.headline)
                    .font(.sofiaSans(size: 84, weight: .heavy))
                    .tracking(-1.7)
                    .minimumScaleFactor(0.5)
                    .padding(.leading, -3)
                    // The font's own line height leaves a wide gap at this size.
                    .padding(.vertical, -10)
                if let detail = card.detail {
                    Text(detail)
                        .font(.sofiaSans(size: 17, weight: .semibold))
                }
            }
            .lineLimit(1)
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 3) {
                Text(card.title)
                    .font(.sofiaSans(size: 20, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                Text(card.dates)
                    .font(.sofiaSans(size: 15))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .opacity(Self.quiet)
            }

            if !card.bars.isEmpty {
                bars
                    .padding(.top, 18)
            }

            stats
                .padding(.top, 14)
        }
        .foregroundStyle(textColor)
        .padding(28)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .leading)
        .background(backgroundColor)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
        .accessibilityElement()
        .accessibilityLabel(card.summary)
    }

    private var bars: some View {
        // Long plans get thinner gaps, so the bars keep their width.
        HStack(alignment: .bottom, spacing: card.bars.count > 16 ? 3 : 6) {
            ForEach(card.bars.indices, id: \.self) { index in
                let bar = card.bars[index]
                UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                    .fill(bar.isRaceWeek ? .white : barColor)
                    .opacity(bar.isTaper ? 0.45 : 1)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(2, 84 * bar.height))
            }
        }
        .frame(height: 84, alignment: .bottom)
    }

    private var stats: some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            ForEach(card.stats.indices, id: \.self) { index in
                if index > 0 { Spacer(minLength: 0) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(card.stats[index].value)
                        .font(.sofiaSans(size: 20, weight: .bold))
                    Text(card.stats[index].label)
                        .font(.sofiaSans(size: 14))
                        .opacity(Self.quiet)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
    }

    // MARK: - Colours

    private static let quiet = 0.72
    private static let blue = Color(red: 0x28 / 255, green: 0x9F / 255, blue: 0xFF / 255)
    private static let ink = Color(red: 0x04 / 255, green: 0x12 / 255, blue: 0x1F / 255)
    private static let night = Color(red: 0x0E / 255, green: 0x10 / 255, blue: 0x13 / 255)

    private var textColor: Color { card.style == .race ? .white : Self.ink }
    private var backgroundColor: Color { card.style == .race ? Self.night : Self.blue }
    private var barColor: Color { card.style == .race ? Self.blue : Self.ink }
}

// MARK: - Previews

#if DEBUG
private struct ShareCardPreview: View {
    let recap: GoalRecap
    var unit: UnitSystem = .imperial

    var body: some View {
        if let card = RecapShareCard(recap: recap, unit: unit) {
            VStack(spacing: Spacing.lg) {
                RecapShareCardView(card: card)
                ShareRecapButton(card: card)
            }
            .padding(Spacing.md)
        }
    }
}

#Preview("Race") {
    ShareCardPreview(recap: .sampleReady)
}

#Preview("Race, metric") {
    ShareCardPreview(recap: .sampleReady, unit: .metric)
}

#Preview("Race not run") {
    ShareCardPreview(recap: .samplePostponed)
}

#Preview("Fitness block") {
    ShareCardPreview(recap: .sampleFitness)
}

#Preview("Same card in Dark Mode and large text") {
    ShareCardPreview(recap: .sampleReady)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility2)
}
#endif
