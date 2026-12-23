import BikeinsideCore
import CoreBluetooth
import Foundation
import Observation

/// A sensor seen while scanning.
struct DiscoveredDevice: Identifiable, Equatable {
    let id: UUID
    var name: String
    /// Roles the device can fill based on its advertised services.
    var capabilities: Set<SensorRole>
    var rssi: Int
    var lastSeen: Date
    /// Set for Zwift Play / Ride / Click handlebar controllers.
    var zwiftKind: ZwiftController.Kind?
}

/// A connected handlebar controller (Zwift Play, Ride, Click).
struct ControllerLink: Equatable, Identifiable {
    var id: UUID
    var name: String
    var kind: ZwiftController.Kind
    var status: DeviceLink.Status
    var batteryLevel: Int?
    /// True once button data arrives after the handshake.
    var receiving = false
}

/// Live state for one connected (or connecting) device.
struct DeviceLink: Equatable {
    enum Status: Equatable { case connecting, discovering, connected, disconnected }
    var id: UUID
    var name: String
    var role: SensorRole
    var status: Status
    var supportsControl = false
    var batteryLevel: Int?
    var lastValue: String = ""
}

/// CoreBluetooth central for smart trainers (FTMS / CPS), power meters (CPS),
/// heart-rate straps (HRS) and cadence sensors (CSC).
///
/// All callbacks arrive on the main queue; parsing and trainer control logic
/// live in BikeinsideCore and are unit tested there.
@MainActor
@Observable
final class BluetoothManager: NSObject {
    enum RadioState: Equatable {
        case unknown, poweredOff, unauthorized, unsupported, ready

        var message: String? {
            switch self {
            case .unknown: return "Startar Bluetooth…"
            case .poweredOff: return "Bluetooth är avstängt. Slå på det i Kontrollcenter."
            case .unauthorized: return "Pedly har inte tillgång till Bluetooth. Tillåt det i Systeminställningar → Integritet och säkerhet → Bluetooth."
            case .unsupported: return "Den här datorn saknar stöd för Bluetooth LE."
            case .ready: return nil
            }
        }
    }

    private(set) var radio: RadioState = .unknown
    private(set) var isScanning = false
    private(set) var discovered: [DiscoveredDevice] = []
    /// Connected device per role.
    private(set) var links: [SensorRole: DeviceLink] = [:]
    /// Connected handlebar controllers by peripheral id.
    private(set) var controllers: [UUID: ControllerLink] = [:]
    /// A Zwift Click v2 is paired (its left half is locked to Zwift, see ControllerMapping).
    var hasClickV2: Bool { controllers.values.contains { $0.kind == .clickLeft || $0.kind == .clickRight } }
    /// Last button pressed on any controller (for the "test your buttons" view).
    private(set) var lastControllerButton: (button: ZwiftController.Button, at: Date)?
    /// Called on the main actor for every button press (edge, not hold).
    @ObservationIgnored var onControllerButton: ((ZwiftController.Button) -> Void)?
    @ObservationIgnored private var controllerTracker = ZwiftController.Tracker()
    @ObservationIgnored private var controllerControl: [UUID: CBCharacteristic] = [:]
    private static let savedControllersKey = "savedControllers"
    /// Spin-down calibration progress (FTMS 0x13 + status 0x14).
    enum SpinDownState: Equatable {
        case idle, requested(low: Double, high: Double), stopPedalling, success, failed(String)
    }
    private(set) var spinDown: SpinDownState = .idle
    /// Latest speed reported by the trainer (km/h), for the calibration guide.
    private(set) var trainerSpeedKmh: Double?
    private(set) var trainerFeatures: FitnessMachineFeatures?
    private(set) var trainerPowerRange: SupportedPowerRange?

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var roleByPeripheral: [UUID: SensorRole] = [:]
    @ObservationIgnored private var controlPoint: CBCharacteristic?
    @ObservationIgnored private var hub = SensorHub()
    @ObservationIgnored private var control = TrainerControlState()
    @ObservationIgnored private var cadenceCalcs: [UUID: CrankCadenceCalculator] = [:]
    @ObservationIgnored private var scanStopTask: Task<Void, Never>?

    private static let savedKey = "savedDevices"

    static let serviceUUIDs: [CBUUID] = [
        GATT.fitnessMachineService, GATT.cyclingPowerService, GATT.heartRateService, GATT.cyclingSpeedCadenceService,
    ].map(CBUUID.uuid16)

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: true])
    }

    // MARK: Public API

    var now: Double { ProcessInfo.processInfo.systemUptime }

    func inputs() -> RideInputs {
        let t = now
        for id in cadenceCalcs.keys { cadenceCalcs[id]?.tick(now: t) }
        return hub.inputs(now: t)
    }

    func powerSource() -> SensorRole? { hub.powerSource(now: now) }

    var trainerConnected: Bool { links[.trainer]?.status == .connected }
    var trainerControllable: Bool { trainerConnected && controlPoint != nil }
    var trainerControlError: String? { control.lastError }

    func setTrainerTarget(_ t: TrainerTarget) {
        control.setTarget(t)
        pump()
    }

    /// Writes the next queued FTMS command if the control point is free. Call ~10 Hz.
    func pump() {
        guard let cp = controlPoint, let p = cp.service?.peripheral, p.state == .connected else { return }
        if let cmd = control.nextCommand(now: now) {
            p.writeValue(Data(cmd.bytes), for: cp, type: .withResponse)
        }
    }

    /// Asks the trainer to start a spin down (it then tells you the speed to reach).
    func startSpinDown() {
        guard trainerControllable else {
            spinDown = .failed("Trainern är inte ansluten med styrning (FTMS).")
            return
        }
        if let f = trainerFeatures, !f.supportsSpinDown {
            spinDown = .failed("Trainern erbjuder inte spindown via Bluetooth. Kör den i tillverkarens app – Pedly kalibrerar växlar och backkänsla ändå.")
            return
        }
        spinDown = .idle
        control.setTarget(.none)
        control.send(.spinDown(start: true))
        pump()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if self?.spinDown == .idle { self?.spinDown = .failed("Inget svar från trainern om spindown. Kör den i tillverkarens app om den behövs.") }
        }
    }

    func resetSpinDown() { spinDown = .idle }

    func startScan(duration: TimeInterval = 20) {
        guard radio == .ready else { return }
        discovered.removeAll()
        // No service filter: Zwift controllers are recognised by manufacturer data, and not
        // all firmware advertises its service. Unrelated devices are ignored in didDiscover.
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        isScanning = true
        scanStopTask?.cancel()
        scanStopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.stopScan()
        }
    }

    func stopScan() {
        scanStopTask?.cancel()
        if central.isScanning { central.stopScan() }
        isScanning = false
    }

    func connect(_ device: DiscoveredDevice, as role: SensorRole) {
        // one device per role; a device can only fill one role at a time
        if let existing = links[role], existing.id != device.id { disconnect(role: role) }
        if let otherRole = roleByPeripheral[device.id], otherRole != role { disconnect(role: otherRole) }
        guard let p = peripherals[device.id] ?? central.retrievePeripherals(withIdentifiers: [device.id]).first else { return }
        attach(p, role: role, name: device.name)
        saveDevices()
    }

    func disconnect(role: SensorRole) {
        guard let link = links[role] else { return }
        links[role] = nil
        roleByPeripheral[link.id] = nil
        hub.remove(role: role)
        if role == .trainer {
            controlPoint = nil
            control.disconnect()
            trainerFeatures = nil
            trainerPowerRange = nil
        }
        if let p = peripherals[link.id] { central.cancelPeripheralConnection(p) }
        saveDevices()
    }

    // MARK: Controllers

    func connectController(_ device: DiscoveredDevice) {
        guard let kind = device.zwiftKind,
              let p = peripherals[device.id] ?? central.retrievePeripherals(withIdentifiers: [device.id]).first else { return }
        attachController(p, kind: kind, name: device.name)
        saveControllers()
    }

    func disconnectController(_ id: UUID) {
        controllers[id] = nil
        controllerControl[id] = nil
        controllerTracker.remove(device: id.uuidString)
        if let p = peripherals[id] { central.cancelPeripheralConnection(p) }
        saveControllers()
    }

    private func attachController(_ p: CBPeripheral, kind: ZwiftController.Kind, name: String) {
        peripherals[p.identifier] = p
        p.delegate = self
        controllers[p.identifier] = ControllerLink(id: p.identifier, name: name, kind: kind, status: .connecting)
        central.connect(p, options: nil)
    }

    private struct SavedController: Codable {
        var id: UUID
        var name: String
        var type: UInt8
    }

    private func saveControllers() {
        let saved = controllers.values.map { c -> SavedController in
            let type: UInt8
            switch c.kind {
            case .playRight: type = 0x02
            case .playLeft: type = 0x03
            case .rideRight: type = 0x07
            case .rideLeft: type = 0x08
            case .click: type = 0x09
            case .clickRight: type = 0x0A
            case .clickLeft: type = 0x0B
            case .play: type = 0x0E
            case .unknown(let t): type = t
            }
            return SavedController(id: c.id, name: c.name, type: type)
        }
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: Self.savedControllersKey) }
    }

    private func restoreSavedControllers() {
        guard let data = UserDefaults.standard.data(forKey: Self.savedControllersKey),
              let saved = try? JSONDecoder().decode([SavedController].self, from: data) else { return }
        for s in saved where controllers[s.id] == nil {
            guard let kind = ZwiftController.kind(manufacturerData: [0x4A, 0x09, s.type]),
                  let p = central.retrievePeripherals(withIdentifiers: [s.id]).first else { continue }
            attachController(p, kind: kind, name: s.name)
        }
    }

    private static let controllerServices = [CBUUID(string: ZwiftController.serviceUUID), CBUUID.uuid16(ZwiftController.serviceUUID16)]

    private func handleControllerValue(_ bytes: [UInt8], characteristic uuid: CBUUID, peripheral p: CBPeripheral) {
        guard controllers[p.identifier] != nil else { return }
        guard uuid == CBUUID(string: ZwiftController.measurementUUID) || uuid == .uuid16(GATT.batteryLevel) else { return }
        if uuid == .uuid16(GATT.batteryLevel) {
            if let b = bytes.first { controllers[p.identifier]?.batteryLevel = Int(b) }
            return
        }
        guard let u = ZwiftController.parse(bytes) else { return }
        if controllers[p.identifier]?.receiving == false { controllers[p.identifier]?.receiving = true }
        if let b = u.battery { controllers[p.identifier]?.batteryLevel = b }
        if let pressed = u.pressed {
            for button in controllerTracker.update(device: p.identifier.uuidString, pressed: pressed) {
                lastControllerButton = (button, Date())
                onControllerButton?(button)
            }
        }
    }

    // MARK: Internals

    private func attach(_ p: CBPeripheral, role: SensorRole, name: String) {
        peripherals[p.identifier] = p
        roleByPeripheral[p.identifier] = role
        p.delegate = self
        links[role] = DeviceLink(id: p.identifier, name: name, role: role, status: .connecting)
        central.connect(p, options: nil)
    }

    private struct SavedDevice: Codable {
        var id: UUID
        var name: String
        var role: SensorRole
    }

    private func saveDevices() {
        let saved = links.values.map { SavedDevice(id: $0.id, name: $0.name, role: $0.role) }
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: Self.savedKey)
        }
    }

    /// Reconnects to the devices used last time (they connect whenever they wake up).
    private func restoreSavedDevices() {
        guard let data = UserDefaults.standard.data(forKey: Self.savedKey),
              let saved = try? JSONDecoder().decode([SavedDevice].self, from: data) else { return }
        for s in saved where links[s.role] == nil {
            if let p = central.retrievePeripherals(withIdentifiers: [s.id]).first {
                attach(p, role: s.role, name: s.name)
            }
        }
    }

    private func role(for p: CBPeripheral) -> SensorRole? { roleByPeripheral[p.identifier] }

    private func update(_ role: SensorRole, _ change: (inout DeviceLink) -> Void) {
        guard var l = links[role] else { return }
        change(&l)
        links[role] = l
    }

    private func handleValue(_ bytes: [UInt8], characteristic uuid: CBUUID, peripheral p: CBPeripheral) {
        guard let role = role(for: p), let short = uuid.short16 else { return }
        let t = now
        switch short {
        case GATT.indoorBikeData:
            guard role == .trainer, let d = IndoorBikeData.parse(bytes) else { return }
            hub.ingest(role: .trainer, power: d.powerW.map(Double.init), cadence: d.cadenceRpm, heartRate: d.heartRateBpm, now: t)
            if let v = d.speedKmh { trainerSpeedKmh = v }
            if let w = d.powerW { update(role) { $0.lastValue = "\(w) W" + (d.cadenceRpm.map { " · \(Int($0)) rpm" } ?? "") } }

        case GATT.cyclingPowerMeasurement:
            // A trainer that also has FTMS reports through Indoor Bike Data instead.
            if role == .trainer && links[.trainer]?.supportsControl == true && controlPoint != nil { return }
            guard let m = CyclingPowerMeasurement.parse(bytes) else { return }
            var cadence: Double?
            if let revs = m.cumulativeCrankRevs, let time = m.lastCrankEventTime {
                cadence = cadenceCalcs[p.identifier, default: CrankCadenceCalculator()].update(revs: revs, eventTime: time, now: t)
            }
            hub.ingest(role: role, power: Double(m.powerW), cadence: cadence, now: t)
            update(role) { $0.lastValue = "\(m.powerW) W" + (cadence.map { " · \(Int($0)) rpm" } ?? "") }

        case GATT.heartRateMeasurement:
            guard let m = HeartRateMeasurement.parse(bytes) else { return }
            if m.sensorContact == false { return }
            hub.ingest(role: role == .trainer ? .trainer : .heartRate, heartRate: m.bpm, now: t)
            update(role) { $0.lastValue = "\(m.bpm) bpm" }

        case GATT.cscMeasurement:
            guard let m = CSCMeasurement.parse(bytes), let revs = m.cumulativeCrankRevs, let time = m.lastCrankEventTime else { return }
            let c = cadenceCalcs[p.identifier, default: CrankCadenceCalculator()].update(revs: revs, eventTime: time, now: t)
            hub.ingest(role: .cadence, cadence: c, now: t)
            if let c { update(role) { $0.lastValue = "\(Int(c)) rpm" } }

        case GATT.fitnessMachineControlPoint:
            if let r = FTMSControlResponse.parse(bytes) {
                if r.requestOpcode == 0x13 {
                    if r.result == .success, let w = r.spinDownSpeedWindow {
                        spinDown = .requested(low: w.low, high: w.high)
                    } else if r.result == .success {
                        spinDown = .requested(low: 30, high: 35)
                    } else {
                        spinDown = .failed("Trainern tog inte emot spindown (\(r.result.map { "\($0)" } ?? "okänt svar")).")
                    }
                }
                control.handle(r, now: t)
                pump()
            }

        case GATT.fitnessMachineStatus:
            if case .spinDown(let s) = FitnessMachineStatus.parse(bytes) {
                switch s {
                case .requested: break
                case .stopPedalling: spinDown = .stopPedalling
                case .success: spinDown = .success
                case .error: spinDown = .failed("Spindown misslyckades – försök igen och trampa jämnt upp till målfarten.")
                }
            }

        case GATT.fitnessMachineFeature:
            trainerFeatures = FitnessMachineFeatures.parse(bytes)

        case GATT.supportedPowerRange:
            trainerPowerRange = SupportedPowerRange.parse(bytes)

        case GATT.batteryLevel:
            if let b = bytes.first { update(role) { $0.batteryLevel = Int(b) } }

        default:
            break
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension BluetoothManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            switch state {
            case .poweredOn:
                radio = .ready
                restoreSavedDevices()
                restoreSavedControllers()
            case .poweredOff: radio = .poweredOff
            case .unauthorized: radio = .unauthorized
            case .unsupported: radio = .unsupported
            default: radio = .unknown
            }
            if state != .poweredOn { isScanning = false }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let manufacturer = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data).map { [UInt8]($0) } ?? []
        let rssi = RSSI.intValue
        MainActor.assumeIsolated {
            let zwift = ZwiftController.kind(manufacturerData: manufacturer)
            let known: [CBUUID] = Self.serviceUUIDs
            guard zwift != nil || services.contains(where: { known.contains($0) }) else { return }
            peripherals[peripheral.identifier] = peripheral
            var caps = Set<SensorRole>()
            if services.contains(.uuid16(GATT.fitnessMachineService)) { caps.insert(.trainer) }
            if services.contains(.uuid16(GATT.cyclingPowerService)) {
                caps.insert(.powerMeter)
                caps.insert(.trainer) // many trainers only expose CPS
            }
            if services.contains(.uuid16(GATT.heartRateService)) { caps.insert(.heartRate) }
            if services.contains(.uuid16(GATT.cyclingSpeedCadenceService)) { caps.insert(.cadence) }
            let name = zwift?.displayName ?? localName ?? peripheral.name ?? "Okänd enhet"
            if let i = discovered.firstIndex(where: { $0.id == peripheral.identifier }) {
                discovered[i].rssi = rssi
                discovered[i].lastSeen = Date()
                discovered[i].capabilities.formUnion(caps)
                if zwift != nil { discovered[i].zwiftKind = zwift }
                if localName != nil || zwift != nil { discovered[i].name = name }
            } else {
                discovered.append(DiscoveredDevice(id: peripheral.identifier, name: name, capabilities: caps, rssi: rssi, lastSeen: Date(), zwiftKind: zwift))
                discovered.sort { $0.rssi > $1.rssi }
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            if controllers[peripheral.identifier] != nil {
                controllers[peripheral.identifier]?.status = .discovering
                controllers[peripheral.identifier]?.receiving = false
                peripheral.discoverServices(Self.controllerServices + [.uuid16(GATT.batteryService)])
                return
            }
            guard let role = role(for: peripheral) else {
                central.cancelPeripheralConnection(peripheral)
                return
            }
            update(role) { $0.status = .discovering }
            peripheral.discoverServices(Self.serviceUUIDs + [.uuid16(GATT.batteryService)])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            if controllers[peripheral.identifier] != nil {
                controllers[peripheral.identifier]?.status = .connecting
                central.connect(peripheral, options: nil)
                return
            }
            guard let role = role(for: peripheral) else { return }
            update(role) { $0.status = .disconnected }
            // keep trying: the device may be asleep
            central.connect(peripheral, options: nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            if controllers[peripheral.identifier] != nil {
                // controllers sleep when idle; reconnect as soon as a button wakes them
                controllers[peripheral.identifier]?.status = .connecting
                controllers[peripheral.identifier]?.receiving = false
                controllerTracker.remove(device: peripheral.identifier.uuidString)
                central.connect(peripheral, options: nil)
                return
            }
            guard let role = role(for: peripheral) else { return }
            update(role) { $0.status = .disconnected }
            hub.remove(role: role)
            if role == .trainer {
                controlPoint = nil
                control.disconnect()
            }
            // auto-reconnect while the device is still assigned
            central.connect(peripheral, options: nil)
            update(role) { $0.status = .connecting }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BluetoothManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            if controllers[peripheral.identifier] != nil {
                for s in peripheral.services ?? [] { peripheral.discoverCharacteristics(nil, for: s) }
                return
            }
            guard let role = role(for: peripheral) else { return }
            let services = peripheral.services ?? []
            let hasFTMS = services.contains { $0.uuid == .uuid16(GATT.fitnessMachineService) }
            for s in services {
                // A power meter role only needs CPS; a trainer prefers FTMS when available.
                if role == .powerMeter && s.uuid == .uuid16(GATT.fitnessMachineService) { continue }
                if role == .trainer && hasFTMS && s.uuid == .uuid16(GATT.cyclingPowerService) { continue }
                peripheral.discoverCharacteristics(nil, for: s)
            }
            update(role) { $0.supportsControl = (role == .trainer && hasFTMS) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            if controllers[peripheral.identifier] != nil {
                for c in service.characteristics ?? [] {
                    switch c.uuid {
                    case CBUUID(string: ZwiftController.measurementUUID), CBUUID(string: ZwiftController.responseUUID):
                        peripheral.setNotifyValue(true, for: c)
                    case CBUUID(string: ZwiftController.controlUUID):
                        controllerControl[peripheral.identifier] = c
                        sendHandshakeIfReady(peripheral)
                    case .uuid16(GATT.batteryLevel):
                        peripheral.readValue(for: c)
                        peripheral.setNotifyValue(true, for: c)
                    default:
                        break
                    }
                }
                if service.uuid != .uuid16(GATT.batteryService) { controllers[peripheral.identifier]?.status = .connected }
                return
            }
            guard let role = role(for: peripheral) else { return }
            for c in service.characteristics ?? [] {
                switch c.uuid.short16 ?? 0 {
                case GATT.indoorBikeData, GATT.cyclingPowerMeasurement, GATT.heartRateMeasurement, GATT.cscMeasurement:
                    peripheral.setNotifyValue(true, for: c)
                case GATT.fitnessMachineControlPoint where role == .trainer:
                    peripheral.setNotifyValue(true, for: c) // indications
                case GATT.fitnessMachineStatus where role == .trainer:
                    peripheral.setNotifyValue(true, for: c)
                case GATT.fitnessMachineFeature, GATT.supportedPowerRange, GATT.batteryLevel:
                    peripheral.readValue(for: c)
                default:
                    break
                }
            }
            update(role) { $0.status = .connected }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let isCP = characteristic.uuid == .uuid16(GATT.fitnessMachineControlPoint)
        let isControllerData = characteristic.uuid == CBUUID(string: ZwiftController.measurementUUID)
        let ok = error == nil && characteristic.isNotifying
        MainActor.assumeIsolated {
            if isControllerData, ok, controllers[peripheral.identifier] != nil {
                sendHandshakeIfReady(peripheral)
                return
            }
            guard isCP, ok, role(for: peripheral) == .trainer else { return }
            controlPoint = characteristic
            control.connect()
            pump()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        let uuid = characteristic.uuid
        MainActor.assumeIsolated {
            if controllers[peripheral.identifier] != nil {
                handleControllerValue(bytes, characteristic: uuid, peripheral: peripheral)
            } else {
                handleValue(bytes, characteristic: uuid, peripheral: peripheral)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        // Responses arrive as indications on the control point; write errors are
        // recovered by the control state machine's timeout.
    }
}

extension BluetoothManager {
    /// "RideOn" starts the button stream once notifications are on and the control
    /// characteristic is known (order of discovery varies).
    fileprivate func sendHandshakeIfReady(_ p: CBPeripheral) {
        guard let control = controllerControl[p.identifier] else { return }
        let notifying = p.services?.flatMap { $0.characteristics ?? [] }
            .first { $0.uuid == CBUUID(string: ZwiftController.measurementUUID) }?.isNotifying ?? false
        guard notifying else { return }
        let type: CBCharacteristicWriteType = control.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        let kind = controllers[p.identifier]?.kind ?? .unknown(0)
        p.writeValue(Data(ZwiftController.handshake(for: kind)), for: control, type: type)
    }
}

extension CBUUID {
    static func uuid16(_ v: UInt16) -> CBUUID {
        CBUUID(string: String(format: "%04X", v))
    }

    /// The 16-bit SIG value for short UUIDs (or base-UUID long forms), else nil.
    var short16: UInt16? {
        let d = data
        if d.count == 2 { return UInt16(d[0]) << 8 | UInt16(d[1]) }
        // 0000xxxx-0000-1000-8000-00805F9B34FB
        if d.count == 16, uuidString.hasSuffix("-0000-1000-8000-00805F9B34FB"), d[0] == 0, d[1] == 0 {
            return UInt16(d[2]) << 8 | UInt16(d[3])
        }
        return nil
    }
}
