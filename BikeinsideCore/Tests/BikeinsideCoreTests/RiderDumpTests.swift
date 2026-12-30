import Foundation
import Testing
@testable import BikeinsideCore

/// Writes posed riders as text meshes for offline previews (only when RIDER_DUMP is set).
struct RiderDumpTests {
    static func limbRigid(from a: Float3, to b: Float3) -> (Rigid, Float) {
        let d = b - a
        let len = (d * d).sum().squareRoot()
        let dir = d / max(len, 1e-6)
        let y = Float3(0, 1, 0)
        let axis = Primitives.cross(y, dir)
        let s = (axis * axis).sum().squareRoot()
        let angle = atan2(s, (y * dir).sum())
        let r = s > 1e-6 ? Rigid.rotation(angle, axis: axis) : (dir.y > 0 ? .identity : Rigid.rotation(.pi, axis: Float3(1, 0, 0)))
        return (Rigid(x: r.x, y: r.y, z: r.z, translation: a), len)
    }

    static func assemble(pose: RiderPose, g: AvatarGeometry, jersey: Float3) -> Mesh {
        var out = Mesh()
        func add(_ m: Mesh, _ t: Rigid, yScale: Float = 1) {
            var c = m
            for i in c.positions.indices {
                var p = c.positions[i]; p.y *= yScale
                c.positions[i] = t.act(p)
                c.normals[i] = Mesh.normalize(t.rotate(c.normals[i]))
            }
            out.append(c)
        }
        let bikeRoll = Rigid.rotation(pose.bikeRoll, axis: Float3(1, 0, 0))
        add(AvatarMeshes.bike(accent: jersey), bikeRoll)
        add(AvatarMeshes.wheel(), bikeRoll.compose(.translation(AvatarGeometry.rearAxle)))
        add(AvatarMeshes.wheel(), bikeRoll.compose(.translation(AvatarGeometry.frontAxle)))
        add(AvatarMeshes.crank(), bikeRoll.compose(Rigid.translation(AvatarGeometry.bottomBracket).compose(Rigid.rotation(Float(pose.crankAngle), axis: Float3(0, 0, 1)))))
        add(AvatarMeshes.torso(jersey: jersey, geometry: g), bikeRoll.compose(pose.torso))
        add(AvatarMeshes.head(jersey: jersey, geometry: g), bikeRoll.compose(pose.head))
        for l in pose.legs {
            let (t1, l1) = limbRigid(from: l.hip, to: l.knee); add(AvatarMeshes.thigh(), bikeRoll.compose(t1), yScale: l1)
            let (t2, l2) = limbRigid(from: l.knee, to: l.ankle); add(AvatarMeshes.shin(), bikeRoll.compose(t2), yScale: l2)
            add(AvatarMeshes.joint(radius: 0.056, color: AvatarMeshes.skin), bikeRoll.compose(.translation(l.knee)))
            add(AvatarMeshes.shoe(), bikeRoll.compose(Rigid.translation(l.ankle).compose(Rigid.rotation(-l.footPitch, axis: Float3(0, 0, 1)))))
        }
        for a in pose.arms {
            let (t1, l1) = limbRigid(from: a.shoulder, to: a.elbow); add(AvatarMeshes.upperArm(jersey: jersey), bikeRoll.compose(t1), yScale: l1)
            let (t2, l2) = limbRigid(from: a.elbow, to: a.hand); add(AvatarMeshes.forearm(), bikeRoll.compose(t2), yScale: l2)
            add(AvatarMeshes.joint(radius: 0.04, color: AvatarMeshes.skin), bikeRoll.compose(.translation(a.elbow)))
            add(AvatarMeshes.hand(), bikeRoll.compose(.translation(a.hand)))
        }
        return out
    }

    @Test func dump() throws {
        guard let dir = ProcessInfo.processInfo.environment["RIDER_DUMP"] else { return }
        let g = AvatarGeometry(heightCm: 180)
        let jersey = Float3(0.1, 0.45, 0.9)
        let scenes: [(String, Double, Double, Double, Double, Int)] = [
            ("seated", 10, 90, 220, 0, 300), ("sprint", 15, 110, 950, 0, 37), ("tuck", 18, 0, 0, -0.06, 200), ("tops", 4.5, 80, 200, 0.06, 200)]
        for (name, v, c, p, gr, n) in scenes {
            var poser = RiderPoser(geometry: g, seed: 5)
            for _ in 0..<300 { poser.update(dt: 0.05, speed: 10, cadence: 90, power: 220, grade: 0) }
            for _ in 0..<n { poser.update(dt: 0.05, speed: v, cadence: c, power: p, grade: gr) }
            let m = Self.assemble(pose: poser.pose(), g: g, jersey: jersey)
            var s = "\(m.vertexCount) \(m.triangleCount)\n"
            for i in 0..<m.vertexCount {
                let p = m.positions[i], nn = m.normals[i], col = m.colors[i]
                s += "\(p.x) \(p.y) \(p.z) \(nn.x) \(nn.y) \(nn.z) \(col.x) \(col.y) \(col.z)\n"
            }
            for t in 0..<m.triangleCount { s += "\(m.indices[3*t]) \(m.indices[3*t+1]) \(m.indices[3*t+2])\n" }
            try s.write(toFile: "\(dir)/\(name).txt", atomically: true, encoding: .utf8)
        }
    }
}
