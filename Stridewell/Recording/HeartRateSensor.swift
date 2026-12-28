//
//  HeartRateSensor.swift
//  Stridewell
//
//  Heart rate over Bluetooth from a chest strap, or a watch that sends it.
//  HeartRateSensor remembers the athlete's sensor and keeps it connected;
//  BluetoothRadio does the talking, so tests can stand in for it.
//

import CoreBluetooth
import Foundation

struct HeartRateDevice: Codable, Hashable, Identifiable {
    let id: UUID
    let name: String
}

enum BluetoothAccess {
    /// Not asked yet, or still starting up.
    case unknown
    case on
    case off
    case denied
    case unsupported
}

enum HeartRateEvent {
    case access(BluetoothAccess)
    case found(HeartRateDevice)
    case connected(UUID)
    /// Also when connecting failed.
    case disconnected(UUID)
    /// Beats per minute; nil when the sensor isn't touching skin.
    case measured(Int?)
}

protocol HeartRateRadio: AnyObject {
    var onEvent: ((HeartRateEvent) -> Void)? { get set }

    /// iOS asks for Bluetooth the first time.
    func turnOn()
    func startScan()
    func stopScan()
    /// Waits for the sensor for as long as it takes.
    func connect(_ id: UUID)
    func disconnect(_ id: UUID)
}

@Observable
final class HeartRateSensor {

    /// The athlete's sensor; nil until one is added.
    private(set) var device: HeartRateDevice?
    private(set) var access = BluetoothAccess.unknown
    private(set) var isConnected = false
    /// Nil without a recent reading.
    private(set) var bpm: Int?
    /// Connected for a while without sending anything.
    private(set) var isSilent = false
    /// Sensors in reach that aren't the athlete's own.
    var nearby: [HeartRateDevice] { found.filter { $0.id != device?.id } }

    private var found: [HeartRateDevice] = []

    /// Gets every reading that could be a heart rate.
    @ObservationIgnored var onReading: ((Int) -> Void)?

    @ObservationIgnored private let radio: HeartRateRadio
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let maxAge: Duration
    @ObservationIgnored private var isSearching = false
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var expiry: Task<Void, Never>?

    private static let deviceKey = "Record.heartRateSensor"

    /// `maxAge` is how long a reading still counts as now.
    init(radio: HeartRateRadio = BluetoothRadio(), defaults: UserDefaults = .standard, maxAge: Duration = .seconds(5)) {
        self.radio = radio
        self.defaults = defaults
        self.maxAge = maxAge
        device = defaults.data(forKey: Self.deviceKey).flatMap { try? JSONDecoder().decode(HeartRateDevice.self, from: $0) }
        radio.onEvent = { [weak self] in self?.receive($0) }
    }

    // MARK: - Finding one

    func startSearching() {
        isSearching = true
        found = []
        radio.turnOn()
        if access == .on { radio.startScan() }
    }

    func stopSearching() {
        isSearching = false
        radio.stopScan()
    }

    /// Replaces the sensor used so far.
    func choose(_ device: HeartRateDevice) {
        if let old = self.device, old != device { radio.disconnect(old.id) }
        clearReading()
        isConnected = false
        self.device = device
        defaults.set(try? JSONEncoder().encode(device), forKey: Self.deviceKey)
        connect()
    }

    func forget() {
        disconnect()
        device = nil
        defaults.removeObject(forKey: Self.deviceKey)
    }

    // MARK: - Connection

    /// Does nothing without a sensor, so iOS never asks athletes who have none.
    func connect() {
        guard let device else { return }
        isWanted = true
        guard !isConnected else { return }
        radio.turnOn()
        if access == .on { radio.connect(device.id) }
    }

    /// Lets the sensor go when nothing uses it; the screen that adds one does.
    func rest() {
        if !isSearching { disconnect() }
    }

    private func disconnect() {
        isWanted = false
        isConnected = false
        clearReading()
        if let device { radio.disconnect(device.id) }
    }

    // MARK: - Events

    private func receive(_ event: HeartRateEvent) {
        switch event {
        case .access(let access):
            self.access = access
            if access == .on {
                if isSearching { radio.startScan() }
                if isWanted, let device { radio.connect(device.id) }
            } else {
                isConnected = false
                clearReading()
            }
        case .found(let device):
            if let index = found.firstIndex(where: { $0.id == device.id }) {
                found[index] = device
            } else {
                found.append(device)
            }
        case .connected(let id):
            guard isWanted, id == device?.id else { return }
            isConnected = true
            waitForReading()
        case .disconnected(let id):
            guard id == device?.id else { return }
            isConnected = false
            clearReading()
            if isWanted, access == .on { radio.connect(id) }
        case .measured(let bpm):
            guard isConnected else { return }
            show(bpm)
        }
    }

    private func show(_ bpm: Int?) {
        guard let bpm, (25...250).contains(bpm) else {
            self.bpm = nil
            return
        }
        self.bpm = bpm
        waitForReading()
        onReading?(bpm)
    }

    private func waitForReading() {
        expiry?.cancel()
        isSilent = false
        expiry = Task { [weak self, maxAge] in
            try? await Task.sleep(for: maxAge)
            guard !Task.isCancelled else { return }
            self?.bpm = nil
            self?.isSilent = true
        }
    }

    private func clearReading() {
        expiry?.cancel()
        expiry = nil
        bpm = nil
        isSilent = false
    }
}

// MARK: - Measurement

enum HeartRateMeasurement {
    /// Reads a Heart Rate Measurement value (0x2A37). Nil when the sensor says
    /// it isn't touching skin, or the value is cut short.
    static func bpm(from data: Data) -> Int? {
        let bytes = [UInt8](data)
        guard let flags = bytes.first else { return nil }
        let knowsContact = flags & 0b100 != 0
        let hasContact = flags & 0b010 != 0
        guard !knowsContact || hasContact else { return nil }
        let isWide = flags & 0b001 != 0
        guard bytes.count >= (isWide ? 3 : 2) else { return nil }
        return isWide ? Int(bytes[1]) | Int(bytes[2]) << 8 : Int(bytes[1])
    }
}

// MARK: - Bluetooth

final class BluetoothRadio: NSObject, HeartRateRadio {

    var onEvent: ((HeartRateEvent) -> Void)?

    private static let service = CBUUID(string: "180D")
    private static let measurement = CBUUID(string: "2A37")
    /// A watch that is already connected to the phone doesn't announce itself.
    private static let connectedCheck = Duration.seconds(2)

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var connectedSearch: Task<Void, Never>?

    func turnOn() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func startScan() {
        central?.scanForPeripherals(withServices: [Self.service])
        connectedSearch?.cancel()
        connectedSearch = Task { [weak self] in
            while !Task.isCancelled {
                self?.findConnected()
                try? await Task.sleep(for: Self.connectedCheck)
            }
        }
    }

    func stopScan() {
        connectedSearch?.cancel()
        connectedSearch = nil
        if central?.state == .poweredOn { central?.stopScan() }
    }

    func connect(_ id: UUID) {
        guard let central, central.state == .poweredOn,
              let peripheral = peripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first else { return }
        peripherals[id] = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func disconnect(_ id: UUID) {
        guard let central, central.state == .poweredOn, let peripheral = peripherals[id] else { return }
        central.cancelPeripheralConnection(peripheral)
    }

    private func findConnected() {
        guard let central, central.state == .poweredOn else { return }
        for peripheral in central.retrieveConnectedPeripherals(withServices: [Self.service]) { found(peripheral) }
    }

    private func found(_ peripheral: CBPeripheral, announcedName: String? = nil) {
        peripherals[peripheral.identifier] = peripheral
        let name = peripheral.name ?? announcedName ?? "Heart rate sensor"
        onEvent?(.found(HeartRateDevice(id: peripheral.identifier, name: name)))
    }
}

extension BluetoothRadio: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let access: BluetoothAccess = switch central.state {
        case .poweredOn:    .on
        case .poweredOff:   .off
        case .unauthorized: .denied
        case .unsupported:  .unsupported
        default:            .unknown
        }
        onEvent?(.access(access))
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        found(peripheral, announcedName: advertisementData[CBAdvertisementDataLocalNameKey] as? String)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        onEvent?(.connected(peripheral.identifier))
        peripheral.discoverServices([Self.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        onEvent?(.disconnected(peripheral.identifier))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        onEvent?(.disconnected(peripheral.identifier))
    }
}

extension BluetoothRadio: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] where service.uuid == Self.service {
            peripheral.discoverCharacteristics([Self.measurement], for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for characteristic in service.characteristics ?? [] where characteristic.uuid == Self.measurement {
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    /// A watch adds or drops its heart rate as an activity starts and ends.
    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        peripheral.discoverServices([Self.service])
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == Self.measurement, let data = characteristic.value else { return }
        onEvent?(.measured(HeartRateMeasurement.bpm(from: data)))
    }
}

#if DEBUG
/// Shows a fixed picture in previews.
final class PreviewRadio: HeartRateRadio {
    var onEvent: ((HeartRateEvent) -> Void)?

    private let access: BluetoothAccess
    private let devices: [HeartRateDevice]
    private let bpm: Int?

    init(access: BluetoothAccess = .on, devices: [HeartRateDevice] = [], bpm: Int? = nil) {
        self.access = access
        self.devices = devices
        self.bpm = bpm
    }

    func turnOn() { onEvent?(.access(access)) }
    func startScan() { devices.forEach { onEvent?(.found($0)) } }
    func stopScan() {}
    func connect(_ id: UUID) {
        guard let bpm else { return }
        onEvent?(.connected(id))
        onEvent?(.measured(bpm))
    }
    func disconnect(_ id: UUID) {}
}
#endif
