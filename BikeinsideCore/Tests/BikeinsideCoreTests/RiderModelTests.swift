import Foundation
import Testing
@testable import BikeinsideCore

struct RiderModelTests {
    let model = RiderModel.shared!

    @Test func loadsAWholeRider() {
        #expect(model.vertexCount > 5000 && model.vertexCount < 30000)
        #expect(model.indices.count % 3 == 0 && model.indices.count / 3 < 50000)
        let regions = Set(model.regions)
        for r: RiderModel.Region in [.jersey, .shorts, .skin, .helmet, .lens, .sock, .shoe, .glove, .sleeve, .vent] {
            #expect(regions.contains(r.rawValue), "missing \(r)")
        }
        for w in model.weights { #expect(abs(w.sum() - 1) < 1e-3) }
        #expect(model.joints.allSatisfy { j in (0..<4).allSatisfy { Int(j[$0]) < RiderModel.Bone.allCases.count } })
        #expect(RiderModel.parse([0x50, 0x52, 0x44, 0x52, 1, 0, 0, 0]) == nil, "truncated data is rejected")
    }

    @Test func bindPoseLeavesTheMeshAlone() {
        let b = model.bind
        let pose = RiderPose(torso: .identity, head: .identity,
                             legs: b.legs.enumerated().map { .init(side: $0.offset == 0 ? -1 : 1, hip: $0.element.hip, knee: $0.element.knee,
                                                                   ankle: $0.element.ankle, footPitch: $0.element.footPitch) },
                             arms: b.arms.enumerated().map { .init(side: $0.offset == 0 ? -1 : 1, shoulder: $0.element.shoulder,
                                                                   elbow: $0.element.elbow, hand: $0.element.hand) },
                             bikeRoll: 0, crankAngle: 0)
        var p = [Float3](), n = [Float3]()
        model.skin(bones: model.boneTransforms(pose: pose, geometry: AvatarGeometry(heightCm: 180)), positions: &p, normals: &n)
        let worst = zip(p, model.positions).map { a, b in ((a - b) * (a - b)).sum().squareRoot() }.max() ?? 1
        #expect(worst < 1e-3)
    }

    @Test func handsGripTheBarsAndFeetStayOnThePedals() {
        for height in [165.0, 180, 195] {
            let g = AvatarGeometry(heightCm: height)
            for (power, grade, speed) in [(200.0, 0.0, 9.0), (900, 0, 13), (0, -0.06, 17), (190, 0.07, 4)] {
                var poser = RiderPoser(geometry: g, seed: 5)
                for _ in 0..<80 { poser.update(dt: 0.05, speed: speed, cadence: power > 0 ? 90 : 0, power: power, grade: grade) }
                let pose = poser.pose()
                var p = [Float3](), n = [Float3]()
                model.skin(bones: model.boneTransforms(pose: pose, geometry: g), positions: &p, normals: &n)
                for side in 0..<2 {
                    let hand = pose.arms[side].hand, ankle = pose.legs[side].ankle
                    let glove = p.indices.filter { model.regions[$0] == RiderModel.Region.glove.rawValue && (p[$0].z < 0) == (side == 0) }
                        .map { ((p[$0] - hand) * (p[$0] - hand)).sum().squareRoot() }.min() ?? 1
                    let shoe = p.indices.filter { model.regions[$0] == RiderModel.Region.shoe.rawValue && (p[$0].z < 0) == (side == 0) }
                        .map { ((p[$0] - ankle) * (p[$0] - ankle)).sum().squareRoot() }.min() ?? 1
                    #expect(glove < 0.06, "glove near the bar (\(height) cm, \(power) W)")
                    #expect(shoe < 0.09, "shoe at the ankle (\(height) cm, \(power) W)")
                }
                let ys = p.map(\.y)
                #expect((ys.min() ?? 0) > -0.05 && (ys.max() ?? 9) < 2.0)
            }
        }
    }

    @Test func bikeModelHasEveryPieceAndColours() throws {
        let bike = try #require(BikeModel.shared)
        var look = RiderLook()
        look.bikeIndex = 3
        let kit = look.colors(jerseyIndex: 0)
        for piece in BikeModel.Piece.allCases {
            let m = bike.mesh(piece, kit: kit)
            #expect(m.triangleCount > 200 && m.triangleCount < 20000)
            #expect(m.tags.count == m.vertexCount && m.colors.count == m.vertexCount)
            #expect(m.tags.allSatisfy { GearSurface(rawValue: $0) != nil })
        }
        let frame = bike.mesh(.frame, kit: kit)
        #expect(frame.colors.contains { let d = $0 - kit.frame; return (d * d).sum() < 1e-3 }, "painted in the rider's colour")
        #expect(BikeModel.parse(Array("PBIK".utf8) + [1, 0, 0, 0, 4, 0, 0, 0, 9, 0, 0, 0]) == nil, "truncated data is rejected")
        // the wheel's tyre touches the ground, and the saddle is right under the rider
        let wheel = bike.mesh(.wheel, kit: kit).bounds
        #expect(abs(wheel.max.y - AvatarGeometry.wheelRadius) < 0.01)
        let saddle = bike.mesh(.saddle, kit: kit).bounds
        let g = AvatarGeometry(heightCm: 180)
        #expect(g.hip.y - saddle.max.y > 0.02 && g.hip.y - saddle.max.y < 0.09)
    }

    @Test func wordmarksStandOut() {
        #expect(GearSurface.luminance(GearSurface.contrast(to: [Float3(0.1, 0.2, 0.7)])) > 0.8)
        #expect(GearSurface.luminance(GearSurface.contrast(to: [Float3(0.95, 0.95, 0.95)])) < 0.2)
    }

    @Test func kitsColourWholeFaces() {
        for pattern in RiderLook.Pattern.allCases {
            var look = RiderLook()
            look.pattern = pattern
            let d = model.dressed(kit: look.colors(jerseyIndex: 3))
            #expect(d.indices.count == model.indices.count)
            for f in 0..<(d.indices.count / 3) {
                let c = d.colors[Int(d.indices[3 * f])]
                #expect(d.colors[Int(d.indices[3 * f + 1])] == c && d.colors[Int(d.indices[3 * f + 2])] == c)
                if f > 400 { break }
            }
            #expect(d.vertexCount < model.vertexCount * 2)
        }
        var a = RiderLook(), b = RiderLook()
        a.skinIndex = 0
        b.skinIndex = 5
        #expect(model.dressed(kit: a.colors(jerseyIndex: 0)).colors != model.dressed(kit: b.colors(jerseyIndex: 0)).colors)
    }
}
