//
//  RunSavedView.swift
//  Stridewell
//
//  The run is safe: what it meant for today's plan, and the way to the check-in.
//

import CoreLocation
import SwiftUI

struct RunSavedView: View {

    @Environment(\.recordRunStore) private var store
    @Environment(\.settingsStore) private var settingsStore

    @State private var checksIn = false

    let saved: SavedRun
    let onDone: () -> Void

    private var upload: RunSavedContent.Upload {
        if let response = store.uploads.uploaded[saved.id] {
            return .done(completedWorkout: response.completedWorkout)
        }
        let run = store.uploads.runs.first { $0.id == saved.id }
        return run?.rejection == nil ? .waiting : .refused
    }

    var body: some View {
        RunSavedContent(
            saved: saved,
            upload: upload,
            format: RunFormat(unit: settingsStore.unitSystem),
            onCheckIn: { checksIn = true },
            onDone: onDone
        )
        .sheet(isPresented: $checksIn, onDismiss: onDone) {
            ReflectionScreen(relatedRunId: store.uploads.uploaded[saved.id]?.run.id)
        }
    }
}

// MARK: - Content

struct RunSavedContent: View {

    enum Upload: Equatable {
        case waiting
        case refused
        case done(completedWorkout: Bool)
    }

    let saved: SavedRun
    let upload: Upload
    let format: RunFormat
    var onCheckIn: () -> Void = {}
    var onDone: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RunLinesShape(lines: saved.path)
                .stroke(RecordColor.blue, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                .padding(8)
                .frame(maxHeight: 250)
                .padding(.top, 60)
                .padding(.bottom, 40)
                .accessibilityElement()
                .accessibilityLabel("The shape of your route")
                .accessibilityHidden(saved.path.isEmpty)
            Text(title)
                .font(.sofiaSans(size: 34, weight: .heavy))
                .padding(.bottom, 10)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.sofiaSans(size: 18))
                .foregroundStyle(RecordColor.body)
                .lineSpacing(3)
            Spacer(minLength: 24)
            buttons
        }
        .foregroundStyle(RecordColor.text)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RecordColor.background.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.25), value: upload)
    }

    @ViewBuilder
    private var buttons: some View {
        if case .done = upload {
            Text("How did that feel?")
                .font(.sofiaSans(size: 18))
                .frame(maxWidth: .infinity)
                .padding(.bottom, 14)
            VStack(spacing: 10) {
                Button("Check In", action: onCheckIn).buttonStyle(RecordPillStyle())
                Button("Not Now", action: onDone).buttonStyle(RecordPillStyle(kind: .grey))
            }
        } else {
            Button("Done", action: onDone).buttonStyle(RecordPillStyle())
        }
    }

    private var name: String {
        let unit = format.unit == .metric ? "kilometer" : "mile"
        // "Easy Run" is a workout's name; a plain "Run" is just the word.
        let title = saved.title == saved.sport.label ? saved.title.lowercased() : saved.title
        return "Your \(format.distance(saved.distance)) \(unit) \(title)"
    }

    private var title: String {
        if upload == .done(completedWorkout: true) { return "Today's workout is done" }
        return "Your \(saved.sport.noun) is saved"
    }

    private var message: String {
        switch upload {
        case .done:
            return "\(name) is saved. Your coach is looking at it now."
        case .waiting:
            return "\(name) is on this phone. It uploads when you're online."
        case .refused:
            return "\(name) is on this phone, but it couldn't be uploaded. You can find it under Activities."
        }
    }
}

// MARK: - Previews

#if DEBUG
private let savedSample = SavedRun(
    id: "1", title: "Easy Run", distance: 9704, sport: .run, path: RunRecorder.lines(RunTracker.sample.points)
)

#Preview("Workout done") {
    RunSavedContent(saved: savedSample, upload: .done(completedWorkout: true), format: RunFormat(unit: .imperial))
}
#Preview("Waiting") {
    RunSavedContent(saved: savedSample, upload: .waiting, format: RunFormat(unit: .metric))
}
#Preview("Refused") {
    RunSavedContent(saved: savedSample, upload: .refused, format: RunFormat(unit: .imperial))
}
#endif
