//
//  HealthExport.swift
//  Stridewell
//
//  Adds recorded runs to Apple Health and reads body weight from it. A run
//  waits on the phone until Health has it.
//

import CoreLocation
import HealthKit

// MARK: - What Health can do

protocol HealthLibrary: AnyObject {
    var isAvailable: Bool { get }
    var canAddWorkouts: Bool { get }
    /// iOS asks the athlete once; later calls change nothing.
    func askToAddWorkouts() async
    func add(_ workout: HealthWorkout) async throws
    /// Kilograms. Health doesn't tell a missing weight from a missing permission.
    func latestWeight() async -> Double?
}

// MARK: - Export

@Observable
final class HealthExport {

    enum Choice: Equatable {
        case off, on
        /// Waiting for the athlete to answer iOS.
        case asking
        /// The athlete wants it, but iOS has no permission from them.
        case refused
    }

    /// What the switch shows; nil on a device without Apple Health.
    var shownChoice: Choice? { isAvailable ? choice : nil }

    private(set) var choice: Choice {
        didSet { defaults.set(choice == .on, forKey: Self.key) }
    }

    @ObservationIgnored private let library: HealthLibrary
    @ObservationIgnored private let files: RunFiles
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var sending: Task<Void, Never>?

    private static let key = "Record.addsToHealth"

    init(library: HealthLibrary = PhoneHealth(),
         files: RunFiles = RunFiles(directory: RunFiles().directory.appending(path: "Health")),
         defaults: UserDefaults = .standard) {
        self.library = library
        self.files = files
        self.defaults = defaults
        choice = defaults.bool(forKey: Self.key) ? .on : .off
    }

    private var isAvailable: Bool { library.isAvailable }

    func setOn(_ isOn: Bool) async {
        guard choice != .asking else { return }
        guard isOn else {
            choice = .off
            return
        }
        choice = .asking
        await library.askToAddWorkouts()
        choice = library.canAddWorkouts ? .on : .refused
    }

    /// The athlete can take the permission back in the Health app.
    func checkPermission() {
        if choice == .on, !library.canAddWorkouts { choice = .refused }
    }

    /// Nil on a device without Apple Health.
    var readWeight: (() async -> Double?)? {
        guard isAvailable else { return nil }
        return { [library] in await library.latestWeight() }
    }

    /// The switch belongs to the athlete who signed out. Their waiting runs stay
    /// for the next time they sign in.
    func forget() {
        choice = .off
    }

    /// After an athlete deletes their account.
    func removeWaiting(for userId: String?) {
        for run in files.pendingRuns() where run.userId == userId { files.removePending(run.id) }
    }

    // MARK: - Runs

    func add(_ run: PendingRun) async {
        guard choice == .on else { return }
        try? files.save(run)
        await addWaiting(for: run.userId)
    }

    /// Adds every waiting run. Calling it again while it works waits for the same
    /// runs.
    func addWaiting(for userId: String?) async {
        if let sending { return await sending.value }
        let task = Task { await addAll(for: userId) }
        sending = task
        await task.value
        sending = nil
    }

    private func addAll(for userId: String?) async {
        var tried: Set<String> = []
        while let run = files.pendingRuns().last(where: { $0.userId == userId && !tried.contains($0.id) }) {
            tried.insert(run.id)
            do {
                if let workout = HealthWorkout(run.request) { try await library.add(workout) }
                files.removePending(run.id)
            } catch let error as HKError where Self.isFinal(error.code) {
                files.removePending(run.id)
            } catch {
                // Tried again when the app opens, for example after the phone was locked.
                continue
            }
        }
    }

    private static func isFinal(_ code: HKError.Code) -> Bool {
        [.errorAuthorizationDenied, .errorAuthorizationNotDetermined, .errorInvalidArgument].contains(code)
    }
}

// MARK: - Apple Health

final class PhoneHealth: HealthLibrary {

    nonisolated private let store = HKHealthStore()

    nonisolated private static let distance = HKQuantityType(.distanceWalkingRunning)
    nonisolated private static let energy = HKQuantityType(.activeEnergyBurned)
    nonisolated private static let heartRate = HKQuantityType(.heartRate)
    nonisolated private static let route = HKSeriesType.workoutRoute()
    /// Only ever read, as the others are only written: when iOS is asked about
    /// both for one kind of data, the later answer replaces the earlier one.
    private static let weight = HKQuantityType(.bodyMass)

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    var canAddWorkouts: Bool { canAdd(.workoutType()) }

    nonisolated private func canAdd(_ type: HKSampleType) -> Bool {
        store.authorizationStatus(for: type) == .sharingAuthorized
    }

    func askToAddWorkouts() async {
        try? await store.requestAuthorization(
            toShare: [.workoutType(), Self.distance, Self.energy, Self.heartRate, Self.route], read: []
        )
    }

    func latestWeight() async -> Double? {
        try? await store.requestAuthorization(toShare: [], read: [Self.weight])
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.weight)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1
        )
        return try? await query.result(for: store).first?.quantity.doubleValue(for: .gramUnit(with: .kilo))
    }

    /// Leaves out the kinds of data the athlete doesn't share. Hours of running are
    /// thousands of samples, so this stays off the main thread.
    @concurrent nonisolated func add(_ workout: HealthWorkout) async throws {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = workout.isWalk ? .walking : .running
        configuration.locationType = workout.route.isEmpty ? .unknown : .outdoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        // Health replaces what it already has under the same name with a newer
        // version, so trying a run again never adds it twice.
        let version = Int(Date().timeIntervalSince1970)
        do {
            try await builder.beginCollection(at: workout.start)
            let samples = samples(workout, version: version)
            if !samples.isEmpty { try await builder.addSamples(samples) }
            let events = workout.pauses.flatMap { [
                HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: $0.start, duration: 0), metadata: nil),
                HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: $0.end, duration: 0), metadata: nil)
            ] }
            if !events.isEmpty { try await builder.addWorkoutEvents(events) }
            try await addRoute(workout, to: builder, version: version)
            try await builder.addMetadata(metadata(workout, version: version))
            try await builder.endCollection(at: workout.end)
            try await builder.finishWorkout()
        } catch {
            builder.discardWorkout()
            throw error
        }
    }

    nonisolated private func samples(_ workout: HealthWorkout, version: Int) -> [HKSample] {
        func sample(_ type: HKQuantityType, _ unit: HKUnit, _ value: Double, _ start: Date, _ end: Date,
                    _ name: String) -> HKSample {
            HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: value), start: start, end: end,
                             device: .local(), metadata: Self.name("\(workout.id).\(name)", version))
        }
        var samples: [HKSample] = []
        if canAdd(Self.distance) {
            samples += workout.stretches.enumerated().map { index, stretch in
                sample(Self.distance, .meter(), stretch.distance, stretch.start, stretch.end, "distance.\(index)")
            }
        }
        if canAdd(Self.energy) {
            samples += workout.stretches.enumerated().compactMap { index, stretch in
                stretch.energy.map {
                    sample(Self.energy, .kilocalorie(), $0, stretch.start, stretch.end, "energy.\(index)")
                }
            }
        }
        if canAdd(Self.heartRate) {
            samples += workout.heartRate.enumerated().map { index, reading in
                sample(Self.heartRate, .count().unitDivided(by: .minute()), Double(reading.bpm), reading.time,
                       reading.time, "heart.\(index)")
            }
        }
        return samples
    }

    nonisolated private func addRoute(_ workout: HealthWorkout, to builder: HKWorkoutBuilder, version: Int) async throws {
        guard workout.route.count > 1, canAdd(Self.route),
              let route = builder.seriesBuilder(for: Self.route) as? HKWorkoutRouteBuilder else { return }
        try await route.insertRouteData(workout.route.map { place in
            // The recording keeps no accuracy per point; this is a usual one.
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                       altitude: place.altitude ?? 0, horizontalAccuracy: 10,
                       verticalAccuracy: place.altitude == nil ? -1 : 10, timestamp: place.time)
        })
        try await route.addMetadata(Self.name("\(workout.id).route", version))
    }

    nonisolated private func metadata(_ workout: HealthWorkout, version: Int) -> [String: Any] {
        var metadata = Self.name(workout.id, version)
        metadata[HKMetadataKeyTimeZone] = workout.timezone
        if !workout.route.isEmpty { metadata[HKMetadataKeyIndoorWorkout] = false }
        if let climbed = workout.climbed {
            metadata[HKMetadataKeyElevationAscended] = HKQuantity(unit: .meter(), doubleValue: climbed)
        }
        return metadata
    }

    nonisolated private static func name(_ name: String, _ version: Int) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: name, HKMetadataKeySyncVersion: version]
    }
}
