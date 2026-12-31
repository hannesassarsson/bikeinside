import Foundation
import Testing
@testable import BikeinsideCore

struct RiderLookTests {
    @Test func portraitsShowTheKit() {
        var look = RiderLook()
        look.pattern = .hoops
        let img = SoftwareRenderer.riderPortrait(look: look, jerseyIndex: 2, width: 160, height: 120)
        #expect(img.pixels.count == 160 * 120 * 4)
        let covered = stride(from: 3, to: img.pixels.count, by: 4).filter { img.pixels[$0] > 0 }.count
        #expect(covered > 160 * 120 / 10 && covered < 160 * 120 * 7 / 10, "rider fills a sensible part of the frame")
        var other = look
        other.pattern = .plain
        other.bikeIndex = 6
        #expect(SoftwareRenderer.riderPortrait(look: other, jerseyIndex: 2, width: 160, height: 120).pixels != img.pixels)
    }

    @Test func looksSurviveBadDataAndBotsVary() throws {
        let json = #"{"pattern":"zigzag","secondaryIndex":99,"skinIndex":-4,"helmetIndex":3}"#
        let l = try JSONDecoder().decode(RiderLook.self, from: Data(json.utf8))
        #expect(l.pattern == .band)
        #expect(l.secondaryIndex == RiderProfile.jerseyPalette.count - 1)
        #expect(l.skinIndex == 0 && l.helmetIndex == 3)
        let bots = (0..<12).map { RiderLook.random(seed: RiderLook.seed("bot\($0)"), jerseyIndex: $0 % 8) }
        #expect(Set(bots.map(\.pattern)).count >= 3)
        #expect(Set(bots.map(\.skinIndex)).count >= 3)
        #expect(bots[3] == RiderLook.random(seed: RiderLook.seed("bot3"), jerseyIndex: 3), "the same bot always looks the same")
        // remote riders without a look still decode
        let state = #"{"id":"a","name":"A","jersey":1,"heightCm":180,"routeId":"x","distance":1,"speed":1,"power":1,"wattsPerKg":1}"#
        #expect(try JSONDecoder().decode(RemoteRiderState.self, from: Data(state.utf8)).look == nil)
    }

    @Test func everyPatternBuilds() {
        let g = AvatarGeometry(heightCm: 175)
        for p in RiderLook.Pattern.allCases {
            var l = RiderLook()
            l.pattern = p
            let m = AvatarMeshes.torso(kit: l.colors(jerseyIndex: 0), geometry: g)
            #expect(m.vertexCount < 6000)
            #expect(Set(m.colors.map { "\($0)" }).count > 4)
        }
    }

    /// Writes preview images for a visual check (only when RIDER_DUMP is set).
    @Test func dump() throws {
        guard let dir = ProcessInfo.processInfo.environment["RIDER_DUMP"] else { return }
        var i = 0
        for p in RiderLook.Pattern.allCases {
            var l = RiderLook.random(seed: UInt64(i * 7 + 1), jerseyIndex: i % 11)
            l.pattern = p
            for (yaw, tag) in [(Float(0.5), "a"), (Float(2.6), "b")] {
                let img = SoftwareRenderer.riderPortrait(look: l, jerseyIndex: i % 11, width: 320, height: 240, yaw: yaw)
                var ppm = Data("P6 320 240 255\n".utf8)
                for k in 0..<(320 * 240) {
                    let a = Float(img.pixels[4 * k + 3]) / 255
                    for ch in 0..<3 { ppm.append(UInt8(min(255, Float(img.pixels[4 * k + ch]) + (1 - a) * 200))) }
                }
                try ppm.write(to: URL(fileURLWithPath: "\(dir)/look-\(p.rawValue)-\(tag).ppm"))
            }
            i += 1
        }
    }
}

struct RiderBindDump {
    /// Writes the bind pose joints for the Blender build script (only when RIDER_BIND is set).
    @Test func bind() throws {
        guard let path = ProcessInfo.processInfo.environment["RIDER_BIND"] else { return }
        let g = AvatarGeometry(heightCm: 180)
        let p = RiderPoser(geometry: g, seed: 1).pose()
        func a(_ v: Float3) -> [Float] { [v.x, v.y, v.z] }
        var d: [String: Any] = ["hip": a(g.hip), "shoulder": a(g.shoulder), "neck": a(g.neck),
                                "shoulderHalfWidth": g.shoulderHalfWidth, "crank": p.crankAngle]
        d["legs"] = p.legs.map { ["side": $0.side, "hip": a($0.hip), "knee": a($0.knee), "ankle": a($0.ankle), "footPitch": $0.footPitch] as [String: Any] }
        d["arms"] = p.arms.map { ["side": $0.side, "shoulder": a($0.shoulder), "elbow": a($0.elbow), "hand": a($0.hand)] as [String: Any] }
        try JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: path))
    }
}

struct RiderModelDump {
    /// Posed renders of the Blender rider for a visual check (only when RIDER_DUMP is set).
    @Test func poses() throws {
        guard let dir = ProcessInfo.processInfo.environment["RIDER_DUMP"] else { return }
        let g = AvatarGeometry(heightCm: 180)
        let kit = RiderLook().colors(jerseyIndex: 0)
        let cases: [(String, Double, Double, Double, Double)] = [
            ("seated", 9, 85, 200, 0), ("sprint", 13, 110, 900, 0), ("tuck", 17, 0, 0, -0.06), ("tops", 4, 75, 190, 0.07),
        ]
        for (name, speed, cad, power, grade) in cases {
            var poser = RiderPoser(geometry: g, seed: 3)
            for _ in 0..<60 { poser.update(dt: 0.05, speed: speed, cadence: cad, power: name == "sprint" ? 200 : power, grade: grade) }
            for _ in 0..<(name == "sprint" ? 40 : 1) { poser.update(dt: 0.05, speed: speed, cadence: cad, power: power, grade: grade) }
            let mesh = RiderAssembly.mesh(pose: poser.pose(), geometry: g, kit: kit)
            for (yaw, pitch, tag) in [(Float(0), Float(0), "side"), (Float(2.45), Float(0.25), "rear"), (Float(-0.7), Float(0.15), "front")] {
                let img = SoftwareRenderer.render(mesh, width: 480, height: 400, yaw: yaw, pitch: pitch, center: Float3(0.05, 0.86, 0), scale: 220)
                var ppm = Data("P6 480 400 255\n".utf8)
                for k in 0..<(480 * 400) {
                    let a = Float(img.pixels[4 * k + 3]) / 255
                    for ch in 0..<3 { ppm.append(UInt8(min(255, Float(img.pixels[4 * k + ch]) + (1 - a) * 200))) }
                }
                try ppm.write(to: URL(fileURLWithPath: "\(dir)/model-\(name)-\(tag).ppm"))
            }
        }
    }
}
