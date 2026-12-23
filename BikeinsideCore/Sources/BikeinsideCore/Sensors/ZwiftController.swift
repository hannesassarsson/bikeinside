import Foundation

/// Zwift Play / Ride / Click handlebar controllers (reverse-engineered BLE protocol,
/// see makinolo.com and the zwift-play-remote project). Pure parsing, no CoreBluetooth.
public enum ZwiftController {
    /// Zwift, Inc. Bluetooth company identifier.
    public static let companyID: UInt16 = 0x094A
    /// Custom service: older firmware uses the 128-bit UUID, newer the 16-bit FC82.
    public static let serviceUUID = "00000001-19CA-4651-86E5-FA29DCDD09D1"
    public static let serviceUUID16: UInt16 = 0xFC82
    public static let measurementUUID = "00000002-19CA-4651-86E5-FA29DCDD09D1"
    public static let controlUUID = "00000003-19CA-4651-86E5-FA29DCDD09D1"
    public static let responseUUID = "00000004-19CA-4651-86E5-FA29DCDD09D1"
    /// Written to the control characteristic to start the button stream.
    public static let handshake: [UInt8] = Array("RideOn".utf8)

    /// The start command for a controller: Click v2 wants two more bytes after "RideOn".
    public static func handshake(for kind: Kind) -> [UInt8] {
        switch kind {
        case .clickLeft, .clickRight: return handshake + [0x02, 0x03]
        default: return handshake
        }
    }

    public enum Kind: Sendable, Equatable {
        case playLeft, playRight, play, rideLeft, rideRight, click, clickLeft, clickRight, unknown(UInt8)

        public var displayName: String {
            switch self {
            case .playLeft: return "Zwift Play (vänster)"
            case .playRight: return "Zwift Play (höger)"
            case .play: return "Zwift Play"
            case .rideLeft: return "Zwift Ride (vänster)"
            case .rideRight: return "Zwift Ride (höger)"
            case .click: return "Zwift Click"
            case .clickLeft: return "Zwift Click (vänster)"
            case .clickRight: return "Zwift Click (höger)"
            case .unknown: return "Zwift-kontroll"
            }
        }
    }

    /// Identifies a controller from advertised manufacturer data (company ID little-endian first).
    public static func kind(manufacturerData d: [UInt8]) -> Kind? {
        guard d.count >= 3, UInt16(d[0]) | UInt16(d[1]) << 8 == companyID else { return nil }
        switch d[2] {
        case 0x01: return nil // Zwift Hub trainer, not a controller
        case 0x02: return .playRight
        case 0x03: return .playLeft
        case 0x07: return .rideRight
        case 0x08: return .rideLeft
        case 0x09: return .click
        case 0x0A: return .clickRight
        case 0x0B: return .clickLeft
        case 0x0E: return .play
        default: return .unknown(d[2])
        }
    }

    public enum Button: String, Sendable, CaseIterable, Hashable {
        case shiftUp, shiftDown, up, down, left, right, a, b, y, z, powerUp, onOff
    }

    /// One decoded notification.
    public struct Update: Sendable, Equatable {
        /// Buttons currently held (nil when the message carries no button state).
        public var pressed: Set<Button>?
        public var battery: Int?
    }

    public static func parse(_ bytes: [UInt8]) -> Update? {
        guard let type = bytes.first else { return nil }
        let body = Array(bytes.dropFirst())
        switch type {
        case 0x23: return Update(pressed: rideKeyPad(body))
        case 0x07: return Update(pressed: playKeyPad(body))
        case 0x37: return Update(pressed: clickKeyPad(body))
        case 0x19:
            let f = Protobuf.fields(body)
            if let v = f.first(where: { $0.number == 1 || $0.number == 2 })?.varint { return Update(pressed: nil, battery: Int(min(v, 100))) }
            return nil
        default: return nil
        }
    }

    /// Ride protocol (Play fw 2.x, Ride, Click v2): field 1 is a bitmap where a CLEARED bit
    /// means pressed; field 3 (field 2 on some firmware) holds analog paddles.
    /// The shift buttons are named per side (left up/down 0x100/0x200, right 0x1000/0x2000);
    /// as in Zwift the left side makes it easier and the right side harder. On a Click v2
    /// "−" is the left one (0x100) and "+" the right one (0x1000).
    static func rideKeyPad(_ body: [UInt8]) -> Set<Button> {
        let fields = Protobuf.fields(body)
        var out = Set<Button>()
        if let map = fields.first(where: { $0.number == 1 })?.varint {
            let bits: [(UInt64, Button)] = [
                (0x0001, .left), (0x0002, .up), (0x0004, .right), (0x0008, .down),
                (0x0010, .a), (0x0020, .b), (0x0040, .y), (0x0080, .z),
                (0x0100, .shiftDown), (0x0200, .shiftDown), (0x0400, .powerUp), (0x0800, .onOff),
                (0x1000, .shiftUp), (0x2000, .shiftUp), (0x4000, .powerUp), (0x8000, .onOff),
            ]
            for (bit, button) in bits where map & bit == 0 { out.insert(button) }
        }
        for f in fields where f.number == 3 || f.number == 2 {
            guard let sub = f.bytes else { continue }
            let p = Protobuf.fields(sub)
            let location = p.first { $0.number == 1 }?.varint ?? 0
            let value = Protobuf.zigzag(p.first { $0.number == 2 }?.varint ?? 0)
            if abs(value) >= 25 { out.insert(location == 0 ? .shiftDown : .shiftUp) }
        }
        return out
    }

    /// Play firmware 1.x: fields are 0 = pressed. Field 1 tells the side (0 = right).
    static func playKeyPad(_ body: [UInt8]) -> Set<Button> {
        let fields = Protobuf.fields(body)
        func held(_ n: Int) -> Bool { fields.first { $0.number == n }?.varint == 0 }
        let right = fields.first { $0.number == 1 }?.varint == 0
        var out = Set<Button>()
        if right {
            if held(2) { out.insert(.y) }
            if held(3) { out.insert(.z) }
            if held(4) { out.insert(.a) }
            if held(5) { out.insert(.b) }
            if held(7) { out.insert(.shiftUp) }
        } else {
            if held(2) { out.insert(.up) }
            if held(3) { out.insert(.left) }
            if held(4) { out.insert(.right) }
            if held(5) { out.insert(.down) }
            if held(7) { out.insert(.shiftDown) }
        }
        if held(6) { out.insert(.onOff) }
        if let v = fields.first(where: { $0.number == 8 })?.varint, abs(Protobuf.zigzag(v)) >= 100 {
            out.insert(right ? .shiftUp : .shiftDown)
        }
        return out
    }

    /// Click v1: field 1 = plus, field 2 = minus (0 = pressed).
    static func clickKeyPad(_ body: [UInt8]) -> Set<Button> {
        let fields = Protobuf.fields(body)
        var out = Set<Button>()
        if fields.first(where: { $0.number == 1 })?.varint == 0 { out.insert(.shiftUp) }
        if fields.first(where: { $0.number == 2 })?.varint == 0 { out.insert(.shiftDown) }
        return out
    }

    /// Turns per-device "held" states into press events. Both halves may report the same
    /// press (Click v2 relays), so a button fires once when it first becomes held anywhere.
    public struct Tracker: Sendable {
        private var held: [String: Set<Button>] = [:]
        public init() {}

        public mutating func update(device: String, pressed: Set<Button>) -> [Button] {
            let before = held.values.reduce(into: Set<Button>()) { $0.formUnion($1) }
            held[device] = pressed
            let after = held.values.reduce(into: Set<Button>()) { $0.formUnion($1) }
            return Button.allCases.filter { after.contains($0) && !before.contains($0) }
        }

        public mutating func remove(device: String) { held[device] = nil }
    }
}

/// Minimal protobuf wire-format reader (varint, length-delimited, fixed32/64).
enum Protobuf {
    struct Field {
        var number: Int
        var varint: UInt64?
        var bytes: [UInt8]?
    }

    static func fields(_ b: [UInt8]) -> [Field] {
        var out: [Field] = []
        var i = 0
        func varint() -> UInt64? {
            var v: UInt64 = 0, shift: UInt64 = 0
            while i < b.count, shift < 64 {
                let byte = b[i]; i += 1
                v |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return v }
                shift += 7
            }
            return nil
        }
        while i < b.count {
            guard let key = varint() else { break }
            let number = Int(key >> 3), wire = key & 7
            switch wire {
            case 0:
                guard let v = varint() else { return out }
                out.append(Field(number: number, varint: v))
            case 2:
                guard let len = varint(), i + Int(len) <= b.count else { return out }
                out.append(Field(number: number, bytes: Array(b[i..<i + Int(len)])))
                i += Int(len)
            case 1: i += 8
            case 5: i += 4
            default: return out
            }
        }
        return out
    }

    static func zigzag(_ v: UInt64) -> Int64 { Int64(bitPattern: (v >> 1) ^ (0 &- (v & 1))) }
}
