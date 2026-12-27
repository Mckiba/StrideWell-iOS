//
//  RunStravaStatus.swift
//  Stridewell
//
//  Where a recorded run was made and whether it is on Strava, under its title.
//

import SwiftUI

struct RunStravaStatus: View {
    let upload: StravaUpload
    /// Strava needs a route.
    let hasRoute: Bool
    var isBusy = false
    /// The last tap got no answer.
    var didFail = false
    var onUpload: () -> Void = {}

    @Environment(\.openURL) private var openURL

    /// Strava's own colour, which its brand rules ask for on this link.
    private static let stravaOrange = Color(hex: "#FC5200")

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.md) {
                RunSourceLabel(provider: "stridewell", device: nil)
                Spacer(minLength: 0)
                state
            }
            if let problem {
                HStack(spacing: Spacing.md) {
                    Text(problem)
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let fix {
                        button(fix, action: onUpload)
                    }
                }
            }
        }
        .font(.activityStatLabel)
    }

    @ViewBuilder
    private var state: some View {
        if isBusy || upload.status == "pending" {
            Text("Uploading to Strava")
                .foregroundStyle(AppColor.textSecondary)
        } else if upload.status == "done" {
            if let url = upload.activity_url.flatMap(URL.init) {
                button("View on Strava", color: Self.stravaOrange) { openURL(url) }
            } else {
                Text("On Strava").foregroundStyle(AppColor.textSecondary)
            }
        } else if upload.status == nil, hasRoute, !didFail {
            button("Upload to Strava", action: onUpload)
        }
    }

    private var problem: String? {
        guard !isBusy else { return nil }
        if didFail { return "Couldn't upload to Strava" }
        guard upload.status == "failed" else { return nil }
        switch upload.error {
        case "permission": return "Strava needs your OK to add runs"
        case "no_route":   return "This run has no route to upload"
        default:           return "Couldn't upload to Strava"
        }
    }

    /// Nil when trying again can't help.
    private var fix: String? {
        if didFail { return "Try Again" }
        switch upload.error {
        case "permission": return "Allow"
        case "no_route":   return nil
        default:           return "Try Again"
        }
    }

    private func button(_ title: String, color: Color = AppColor.accent, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .bold()
            .foregroundStyle(color)
            .buttonStyle(.plain)
            .contentShape(Rectangle().inset(by: -12))
            .fixedSize()
    }
}

private var statusPreview: some View {
    VStack(alignment: .leading, spacing: Spacing.lg) {
        RunStravaStatus(upload: StravaUpload(), hasRoute: true)
        RunStravaStatus(upload: StravaUpload(), hasRoute: false)
        RunStravaStatus(upload: StravaUpload(status: "pending"), hasRoute: true)
        RunStravaStatus(upload: StravaUpload(status: "done", activity_url: "https://www.strava.com/activities/1"), hasRoute: true)
        RunStravaStatus(upload: StravaUpload(status: "failed", error: "permission"), hasRoute: true)
        RunStravaStatus(upload: StravaUpload(status: "failed", error: "unavailable"), hasRoute: true)
        RunStravaStatus(upload: StravaUpload(status: "failed", error: "no_route"), hasRoute: false)
    }
    .padding()
}

#Preview("Light") { statusPreview }
#Preview("Dark") { statusPreview.preferredColorScheme(.dark) }
