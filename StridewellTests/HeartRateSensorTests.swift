//
//  HeartRateSensorTests.swift
//  StridewellTests
//
//  Finding, remembering and reconnecting a heart rate sensor, and reading the
//  values it sends.
//

import XCTest
@testable import Stridewell

@MainActor
final class HeartRateSensorTests: XCTestCase {

    private final class FakeRadio: HeartRateRadio {
        var onEvent: ((HeartRateEvent) -> Void)?
        var log: [String] = []
        func turnOn() { log.append("on") }
        func startScan() { log.append("scan") }
        func stopScan() { log.append("stop") }
        func connect(_ id: UUID) { log.append("connect") }
        func disconnect(_ id: UUID) { log.append("disconnect") }

        func send(_ events: HeartRateEvent...) { events.forEach { onEvent?($0) } }
        func takeLog() -> [String] {
            defer { log = [] }
            return log
        }
    }

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2
    /// simulator, so these stay alive for the whole run.
    private static var kept: [AnyObject] = []

    private let strap = HeartRateDevice(id: UUID(), name: "Strap")
    private let watch = HeartRateDevice(id: UUID(), name: "Watch")
    private var radio: FakeRadio!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: UUID().uuidString)!
        radio = FakeRadio()
        Self.kept.append(radio)
    }

    private func makeSensor(maxAge: Duration = .seconds(60)) -> HeartRateSensor {
        let sensor = HeartRateSensor(radio: radio, defaults: defaults, maxAge: maxAge)
        Self.kept.append(sensor)
        return sensor
    }

    /// A sensor that is connected to the strap.
    private func makeConnected(maxAge: Duration = .seconds(60)) -> HeartRateSensor {
        let sensor = makeSensor(maxAge: maxAge)
        radio.send(.access(.on))
        sensor.choose(strap)
        radio.send(.connected(strap.id))
        _ = radio.takeLog()
        return sensor
    }

    // MARK: - Finding one

    func testScansOnceBluetoothIsOn() {
        let sensor = makeSensor()
        XCTAssertEqual(radio.takeLog(), [], "Nothing asks for Bluetooth until a sensor is wanted")
        sensor.startSearching()
        XCTAssertEqual(radio.takeLog(), ["on"])
        radio.send(.access(.on), .found(strap), .found(watch), .found(strap))
        XCTAssertEqual(radio.takeLog(), ["scan"])
        XCTAssertEqual(sensor.nearby, [strap, watch])
        sensor.stopSearching()
        XCTAssertEqual(radio.takeLog(), ["stop"])
    }

    func testANameThatArrivesLaterReplacesTheOld() {
        let sensor = makeSensor()
        let renamed = HeartRateDevice(id: strap.id, name: "Chest strap 12")
        radio.send(.found(strap), .found(renamed))
        XCTAssertEqual(sensor.nearby, [renamed])
    }

    func testTheChosenSensorIsRememberedAndLeavesTheList() {
        let sensor = makeSensor()
        radio.send(.access(.on), .found(strap), .found(watch))
        sensor.choose(strap)
        XCTAssertEqual(sensor.nearby, [watch])
        XCTAssertEqual(makeSensor().device, strap)
        sensor.forget()
        XCTAssertNil(sensor.device)
        XCTAssertNil(makeSensor().device)
    }

    func testChoosingAnotherLetsGoOfTheFirst() {
        let sensor = makeConnected()
        radio.send(.measured(150))
        sensor.choose(watch)
        XCTAssertEqual(radio.takeLog(), ["disconnect", "on", "connect"])
        XCTAssertFalse(sensor.isConnected)
        XCTAssertNil(sensor.bpm)
        radio.send(.disconnected(strap.id))
        XCTAssertEqual(radio.takeLog(), [], "The old sensor is not called back")
    }

    // MARK: - Connection

    func testWithoutASensorBluetoothStaysAlone() {
        makeSensor().connect()
        XCTAssertEqual(radio.takeLog(), [])
    }

    func testConnectsOnceBluetoothComesOn() {
        makeSensor().choose(strap)
        _ = radio.takeLog()
        let later = makeSensor()
        later.connect()
        XCTAssertEqual(radio.takeLog(), ["on"])
        radio.send(.access(.on))
        XCTAssertEqual(radio.takeLog(), ["connect"])
    }

    func testALostSensorIsCalledBack() {
        let sensor = makeConnected()
        radio.send(.measured(150), .disconnected(strap.id))
        XCTAssertFalse(sensor.isConnected)
        XCTAssertNil(sensor.bpm)
        XCTAssertEqual(radio.takeLog(), ["connect"])
        radio.send(.connected(strap.id), .measured(152))
        XCTAssertEqual(sensor.bpm, 152)
    }

    func testRestingLetsGoOfTheSensor() {
        let sensor = makeConnected()
        sensor.rest()
        radio.send(.disconnected(strap.id))
        XCTAssertEqual(radio.takeLog(), ["disconnect"])
        XCTAssertEqual(sensor.device, strap, "Still remembered")
    }

    func testTheScreenThatAddsASensorKeepsItConnected() {
        let sensor = makeConnected()
        sensor.startSearching()
        sensor.rest()
        XCTAssertTrue(sensor.isConnected)
        sensor.connect()
        XCTAssertEqual(radio.takeLog(), ["on", "scan"], "Already connected")
        sensor.stopSearching()
        sensor.rest()
        XCTAssertFalse(sensor.isConnected)
    }

    func testBluetoothTurnedOffAndOnAgain() {
        let sensor = makeConnected()
        radio.send(.measured(150), .access(.off))
        XCTAssertFalse(sensor.isConnected)
        XCTAssertNil(sensor.bpm)
        XCTAssertEqual(sensor.access, .off)
        radio.send(.access(.on))
        XCTAssertEqual(radio.takeLog(), ["connect"])
    }

    // MARK: - Readings

    func testImpossibleReadingsAreNotShown() {
        let sensor = makeConnected()
        for bpm in [0, 24, 251] {
            radio.send(.measured(150), .measured(bpm))
            XCTAssertNil(sensor.bpm, "\(bpm)")
        }
        radio.send(.measured(150), .measured(nil))
        XCTAssertNil(sensor.bpm, "Not touching skin")
    }

    func testAnOldReadingDisappears() async throws {
        let sensor = makeConnected(maxAge: .milliseconds(100))
        radio.send(.measured(150))
        XCTAssertEqual(sensor.bpm, 150)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(sensor.bpm)
        XCTAssertTrue(sensor.isConnected)
        XCTAssertTrue(sensor.isSilent)
        radio.send(.measured(151))
        XCTAssertFalse(sensor.isSilent)
    }

    /// A Garmin watch connects at any time but sends only from Virtual Run.
    func testAConnectedSensorThatSendsNothingIsNoticed() async throws {
        let sensor = makeConnected(maxAge: .milliseconds(100))
        XCTAssertFalse(sensor.isSilent, "It gets a moment first")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(sensor.isSilent)
        radio.send(.disconnected(strap.id))
        XCTAssertFalse(sensor.isSilent, "Not connected says enough")
    }

    func testReadsMeasurements() {
        XCTAssertEqual(HeartRateMeasurement.bpm(from: Data([0b000, 72])), 72, "Can't tell whether it touches skin")
        XCTAssertEqual(HeartRateMeasurement.bpm(from: Data([0b110, 148])), 148)
        XCTAssertNil(HeartRateMeasurement.bpm(from: Data([0b100, 148])), "Not touching skin")
        XCTAssertEqual(HeartRateMeasurement.bpm(from: Data([0b001, 0x2C, 0x01])), 300, "Two bytes, low byte first")
        XCTAssertEqual(HeartRateMeasurement.bpm(from: Data([0b11110, 148, 10, 0, 90, 3])), 148, "Energy and beat gaps follow")
        XCTAssertNil(HeartRateMeasurement.bpm(from: Data([0b001, 72])))
        XCTAssertNil(HeartRateMeasurement.bpm(from: Data([0b000])))
        XCTAssertNil(HeartRateMeasurement.bpm(from: Data()))
    }
}
