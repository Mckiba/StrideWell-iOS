//
//  RunSensors.swift
//  Stridewell
//
//  Where a recording's readings come from: GPS, the barometer and the step
//  counter. RunRecorder talks to the protocol, so tests can feed it readings.
//

import CoreLocation
import CoreMotion
import Foundation

struct SensorReading {
    enum Value {
        /// `t` is set by the recorder.
        case fix(LocationFix)
        /// Metres above where the barometer was switched on.
        case altitude(Double)
        /// Steps per minute counting both feet.
        case cadence(Double?)
    }

    let date: Date
    let value: Value
}

enum LocationAccess {
    case notAsked
    case off
    /// iOS shares only a rough area.
    case approximate
    case precise
}

protocol RunSensors: AnyObject {
    var onReading: ((SensorReading) -> Void)? { get set }
    var onAccessChange: (() -> Void)? { get set }
    var locationAccess: LocationAccess { get }
    /// True until the athlete has answered the motion question.
    var shouldAskForMotion: Bool { get }

    func askForLocation()
    func askForPreciseLocation() async
    func askForMotion() async

    /// Follows the position on the start screen, while the app is open.
    func startLocating()
    /// Everything a run needs, also while the phone is locked.
    func startRecording()
    func stop()
}

/// Never reports anything. For previews.
final class NoSensors: RunSensors {
    var onReading: ((SensorReading) -> Void)?
    var onAccessChange: (() -> Void)?
    let locationAccess: LocationAccess
    let shouldAskForMotion = false

    init(locationAccess: LocationAccess = .precise) {
        self.locationAccess = locationAccess
    }

    func askForLocation() {}
    func askForPreciseLocation() async {}
    func askForMotion() async {}
    func startLocating() {}
    func startRecording() {}
    func stop() {}
}

// MARK: - The phone's sensors

final class PhoneSensors: NSObject, RunSensors {

    /// Matches the key in Info.plist.
    private static let preciseLocationPurpose = "RecordRun"

    var onReading: ((SensorReading) -> Void)?
    var onAccessChange: (() -> Void)?

    private let location = CLLocationManager()
    private let altimeter = CMAltimeter()
    private let pedometer = CMPedometer()
    private var backgroundSession: CLBackgroundActivitySession?
    private var isReadingMotion = false

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = kCLDistanceFilterNone
        location.activityType = .fitness
        location.pausesLocationUpdatesAutomatically = false
    }

    // MARK: - Access

    var locationAccess: LocationAccess {
        switch location.authorizationStatus {
        case .notDetermined: return .notAsked
        case .authorizedAlways, .authorizedWhenInUse:
            return location.accuracyAuthorization == .fullAccuracy ? .precise : .approximate
        default: return .off
        }
    }

    var shouldAskForMotion: Bool {
        CMPedometer.isStepCountingAvailable() && CMPedometer.authorizationStatus() == .notDetermined
    }

    func askForLocation() {
        location.requestWhenInUseAuthorization()
    }

    func askForPreciseLocation() async {
        try? await location.requestTemporaryFullAccuracyAuthorization(withPurposeKey: Self.preciseLocationPurpose)
        onAccessChange?()
    }

    /// iOS asks the first time step data is read.
    func askForMotion() async {
        await withCheckedContinuation { continuation in
            pedometer.queryPedometerData(from: Date(timeIntervalSinceNow: -60), to: Date()) { @Sendable _, _ in
                continuation.resume()
            }
        }
    }

    // MARK: - Readings

    func startLocating() {
        location.startUpdatingLocation()
    }

    func startRecording() {
        location.allowsBackgroundLocationUpdates = true
        location.showsBackgroundLocationIndicator = true
        backgroundSession = CLBackgroundActivitySession()
        location.startUpdatingLocation()
        startMotion()
    }

    func stop() {
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        backgroundSession?.invalidate()
        backgroundSession = nil
        // Even stopping these makes iOS ask for motion access.
        guard isReadingMotion else { return }
        isReadingMotion = false
        altimeter.stopRelativeAltitudeUpdates()
        pedometer.stopUpdates()
    }

    private func startMotion() {
        if CMAltimeter.isRelativeAltitudeAvailable() {
            isReadingMotion = true
            altimeter.startRelativeAltitudeUpdates(to: .main) { @Sendable [weak self] data, _ in
                guard let metres = data?.relativeAltitude.doubleValue else { return }
                self?.send(.altitude(metres))
            }
        }
        if CMPedometer.isCadenceAvailable() {
            isReadingMotion = true
            pedometer.startUpdates(from: Date()) { @Sendable [weak self] data, error in
                guard error == nil else { return }
                // Steps per second, counting both feet.
                let spm = data?.currentCadence.map { $0.doubleValue * 60 }
                self?.send(.cadence(spm))
            }
        }
    }

    nonisolated private func send(_ value: SensorReading.Value) {
        let date = Date()
        Task { @MainActor [weak self] in
            self?.onReading?(SensorReading(date: date, value: value))
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension PhoneSensors: CLLocationManagerDelegate {

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAccessChange?()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for location in locations {
            onReading?(SensorReading(date: location.timestamp, value: .fix(LocationFix(
                t: 0,
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                accuracy: location.horizontalAccuracy,
                altitude: location.altitude,
                altitudeAccuracy: location.verticalAccuracy,
                speed: location.speed
            ))))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Core Location keeps trying; the signal strength on screen shows the gap.
    }
}
