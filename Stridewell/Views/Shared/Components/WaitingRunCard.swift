//
//  WaitingRunCard.swift
//  Stridewell
//
//  A recorded run that is still only on this phone.
//

import SwiftUI

struct WaitingRunCard: View {

    let run: PendingRun
    let onDelete: () -> Void

    @Environment(\.settingsStore) private var settingsStore
    @State private var asksToDelete = false

    /// The run as the activity list will show it once it has uploaded.
    var preview: Run {
        let request = run.request
        return Run(
            id: run.id,
            provider: "stridewell",
            sport_type: request.sport_type,
            title: run.title,
            start_time: request.started_at,
            distance_m: request.distance_m,
            duration_s: request.elapsed_time_s,
            avg_pace_s_per_km: request.distance_m > 0
                ? Double(request.moving_time_s) / (request.distance_m / 1000) : nil,
            elevation_gain_m: request.elevation_gain_m ?? 0,
            route: RunRoute(summary_polyline: run.polyline),
            moving_time_s: request.moving_time_s
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            ActivityCardContent(run: preview)
            Divider()
            footer
        }
        .background(AppColor.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.md))
        .shadow(color: .black.opacity(0.10), radius: 8, x: 0, y: 2)
        .alert("Delete this run?", isPresented: $asksToDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive, action: onDelete)
        } message: {
            Text("It's only on this phone, so you can't get it back.")
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Image(systemName: run.rejection == nil ? "arrow.up.circle" : "exclamationmark.circle")
            Text(run.rejection == nil
                 ? "On this phone. Uploads when online."
                 : "This run couldn't be uploaded.")
            Spacer(minLength: 0)
            if run.rejection != nil {
                Button("Delete") { asksToDelete = true }
                    .foregroundStyle(AppColor.destructive)
            }
        }
        .font(.sofiaSans(size: 15))
        .foregroundStyle(AppColor.textSecondary)
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, 11)
    }
}

#if DEBUG
#Preview {
    let waiting = PendingRun(session: .sample, tracker: .sample, weightKg: nil)
    var refused = waiting
    refused.rejection = "distance does not match the track"
    return VStack(spacing: Spacing.md) {
        WaitingRunCard(run: waiting) {}
        WaitingRunCard(run: refused) {}
    }
    .padding()
}
#endif
