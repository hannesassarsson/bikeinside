import Testing
@testable import BikeinsideCore

@Suite struct ZwiftControllerTests {
    @Test func identifiesControllersFromManufacturerData() {
        #expect(ZwiftController.kind(manufacturerData: [0x4A, 0x09, 0x03, 0x12, 0x34]) == .playLeft)
        #expect(ZwiftController.kind(manufacturerData: [0x4A, 0x09, 0x02]) == .playRight)
        #expect(ZwiftController.kind(manufacturerData: [0x4A, 0x09, 0x0E]) == .play)
        #expect(ZwiftController.kind(manufacturerData: [0x4A, 0x09, 0x0B]) == .clickLeft)
        #expect(ZwiftController.kind(manufacturerData: [0x4A, 0x09, 0x01]) == nil) // hub, not a controller
        #expect(ZwiftController.kind(manufacturerData: [0x4C, 0x00, 0x02]) == nil) // Apple
        #expect(ZwiftController.handshake == [0x52, 0x69, 0x64, 0x65, 0x4F, 0x6E])
    }

    @Test func rideKeyPadIdleAndPresses() {
        // idle: all bits set
        #expect(ZwiftController.parse([0x23, 0x08, 0xFF, 0xFF, 0xFF, 0xFF, 0x0F])?.pressed == [])
        // right shift up (0x1000) pressed → that bit cleared: 0xFFFFEFFF
        let up = ZwiftController.parse([0x23, 0x08] + varint(0xFFFF_EFFF))
        #expect(up?.pressed == [.shiftUp])
        let aAndLeft = ZwiftController.parse([0x23, 0x08] + varint(0xFFFF_FFFF & ~UInt64(0x0011)))
        #expect(aAndLeft?.pressed == [.a, .left])
        // Click v2: "−" is the left shift button (0x100) and must shift down, "+" (0x1000) up
        #expect(ZwiftController.parse([0x23, 0x08] + varint(0xFFFF_FFFF & ~UInt64(0x0100)))?.pressed == [.shiftDown])
        #expect(ZwiftController.parse([0x23, 0x08] + varint(0xFFFF_FFFF & ~UInt64(0x0200)))?.pressed == [.shiftDown])
        #expect(ZwiftController.parse([0x23, 0x08] + varint(0xFFFF_FFFF & ~UInt64(0x2000)))?.pressed == [.shiftUp])
        #expect(ZwiftController.handshake(for: .clickRight) == Array("RideOn".utf8) + [0x02, 0x03])
        #expect(ZwiftController.handshake(for: .rideLeft) == Array("RideOn".utf8))
        // analog paddle: field 3 { location 1 (right), value zigzag(-60) = 119 }
        let paddle = ZwiftController.parse([0x23, 0x08] + varint(0xFFFF_FFFF) + [0x1A, 0x04, 0x08, 0x01, 0x10, 0x77])
        #expect(paddle?.pressed == [.shiftUp])
        let leftPaddle = ZwiftController.parse([0x23, 0x08] + varint(0xFFFF_FFFF) + [0x1A, 0x04, 0x08, 0x00, 0x10, 0x64])
        #expect(leftPaddle?.pressed == [.shiftDown])
    }

    @Test func playV1AndClickAndBattery() {
        // right Play: f1=0 (right), f4 (A)=0 pressed, others 1
        let a = ZwiftController.parse([0x07, 0x08, 0x00, 0x10, 0x01, 0x18, 0x01, 0x20, 0x00, 0x28, 0x01, 0x30, 0x01, 0x38, 0x01])
        #expect(a?.pressed == [.a])
        // left Play: side button f7 pressed → shift down
        let s = ZwiftController.parse([0x07, 0x08, 0x01, 0x10, 0x01, 0x18, 0x01, 0x20, 0x01, 0x28, 0x01, 0x30, 0x01, 0x38, 0x00])
        #expect(s?.pressed == [.shiftDown])
        #expect(ZwiftController.parse([0x37, 0x08, 0x00, 0x10, 0x01])?.pressed == [.shiftUp])
        #expect(ZwiftController.parse([0x19, 0x10, 0x64])?.battery == 100)
        #expect(ZwiftController.parse([0x15])?.pressed == nil)
    }

    @Test func trackerFiresOncePerPressAcrossHalves() {
        var t = ZwiftController.Tracker()
        #expect(t.update(device: "L", pressed: [.shiftUp]) == [.shiftUp])
        #expect(t.update(device: "R", pressed: [.shiftUp]) == []) // relayed copy
        #expect(t.update(device: "L", pressed: []) == [])
        #expect(t.update(device: "R", pressed: []) == [])
        #expect(t.update(device: "R", pressed: [.shiftUp, .a]) == [.shiftUp, .a])
    }

    private func varint(_ v: UInt64) -> [UInt8] {
        var v = v, out: [UInt8] = []
        repeat {
            var b = UInt8(v & 0x7F); v >>= 7
            if v != 0 { b |= 0x80 }
            out.append(b)
        } while v != 0
        return out
    }
}
