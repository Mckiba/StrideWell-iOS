//
//  RecordRunStore.swift
//  Stridewell
//
//  The way through recording a run: what was chosen on the start screen, when
//  the recorder covers the app, and saving at the end. RunRecorder does the
//  recording and RunUploadStore gets the run to the backend.
//

import CoreLocation
import Foundation

/// A run that has just been saved, for the last screen.
struct SavedRun: Equatable {
    let id: String
    let title: String
    let distance: Double
    let sport: RecordedSport
    let path: [[CLLocationCoordinate2D]]

    static func == (lhs: SavedRun, rhs: SavedRun) -> Bool { lhs.id == rhs.id }
}

@Observable
final class RecordRunStore {

    let recorder: RunRecorder
    let uploads: RunUploadStore
    let health: HealthExport

    // MARK: - Start screen

    var sport = RecordedSport.run
    var goal: RunGoal?
    /// True once today's suggested workout was tapped on the Record page.
    var isSuggestionPicked = false
    /// The route to follow from the start.
    var route: PlannedRoute?

    /// The workout whose Start button opened the recorder.
    private(set) var workout: RunWorkout?

    // MARK: - Flow

    /// The recorder covers the app from the start of a run until it is dealt
    /// with, and from the start screen when it was opened from a workout.
    var isPresented = false
    private(set) var saved: SavedRun?
    private(set) var isSaving = false
    /// The run could not be written to the phone.
    private(set) var saveFailed = false

    @ObservationIgnored private var nextWorkout: RunWorkout?
    @ObservationIgnored private var isUploading = false

    init(recorder: RunRecorder, uploads: RunUploadStore, health: HealthExport = HealthExport()) {
        self.recorder = recorder
        self.uploads = uploads
        self.health = health
    }

    // MARK: - Opening

    /// Remembers the workout until its page has closed; two full-screen changes
    /// at once would drop the second.
    func chooseWorkout(_ workout: RunWorkout) {
        nextWorkout = workout
    }

    func openChosenWorkout() {
        guard let nextWorkout, !recorder.isActive else { return }
        self.nextWorkout = nil
        workout = nextWorkout
        isPresented = true
    }

    /// Returns to a run the app was closed in the middle of.
    func recover(userId: String?) {
        guard let userId, !recorder.isActive, !isPresented else { return }
        Task { await health.addWaiting(for: userId) }
        recorder.recover(userId: userId)
        if recorder.isActive { isPresented = true }
    }

    /// Back out of the start screen or the last screen.
    func close() {
        isPresented = false
        workout = nil
        goal = nil
        isSuggestionPicked = false
        route = nil
        saved = nil
        saveFailed = false
    }

    // MARK: - Recording

    func start(userId: String, workout: RunWorkout?, unit: UnitSystem) {
        recorder.start(RunSetup(
            userId: userId,
            sport: sport,
            workout: workout,
            goal: workout == nil ? goal : nil,
            route: route,
            lapLength: unit == .metric ? 1000 : 1609.344
        ))
        isPresented = true
    }

    func discard() {
        recorder.clear()
        close()
    }

    /// Writes the run to the phone, then waits a moment for the backend so the
    /// last screen can say what it made of the run.
    func save(weightKg: Double?, uploadsToStrava: Bool = false, addsToHealth: Bool = false, wait: Duration = .seconds(4),
              upload: @escaping () async -> Void) async {
        guard !isSaving, let session = recorder.session, let tracker = recorder.tracker else { return }
        isSaving = true
        defer { isSaving = false }

        let run = PendingRun(session: session, tracker: tracker, weightKg: weightKg,
                             uploadsToStrava: uploadsToStrava)
        do {
            try uploads.add(run)
            saveFailed = false
        } catch {
            saveFailed = true
            return
        }

        if addsToHealth { Task { await health.add(run) } }
        isUploading = true
        Task {
            await upload()
            isUploading = false
        }
        let deadline = ContinuousClock.now + wait
        while isUploading, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }

        saved = SavedRun(id: run.id, title: run.title, distance: tracker.distance,
                         sport: session.sport, path: recorder.path)
        recorder.clear()
    }

    /// Signing out keeps an unfinished run on the phone for the next sign-in.
    func signedOut() {
        recorder.leave()
        recorder.heartRate.forget()
        health.forget()
        close()
        sport = .run
        nextWorkout = nil
    }
}

// MARK: - Workouts that can be started

extension RunWorkout {

    /// Nil unless the workout is for today, not done yet, and a run. A race with a
    /// goal time gets the pace that meets it.
    init?(startable day: PlanDay?, goal: GoalSummary? = nil, now: Date = Date()) {
        guard let day, day.date == DateUtils.format(now),
              day.status != .completed, day.status != .modified,
              day.workout.type != .rest, day.workout.type != .cross_train else { return nil }

        let goalPace = day.workout.type == .race ? goal?.racePace(on: day.date) : nil
        let range = goalPace == nil ? day.workout.target_pace_range : nil
        let pace = goalPace ?? day.workout.target_pace_s_per_km
        self.init(
            planDate: day.date,
            label: day.workout.label,
            type: day.workout.type.rawValue,
            distance: day.workout.target_distance_m,
            duration: day.workout.target_duration_s.map(Double.init),
            paceRange: range.map { PaceRange(min: $0.min_s_per_km, max: $0.max_s_per_km) }
                ?? pace.map { PaceRange(min: $0, max: $0) },
            isGoalPace: goalPace == nil ? nil : true
        )
    }
}
