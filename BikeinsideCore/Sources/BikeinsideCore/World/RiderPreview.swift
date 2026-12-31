import Foundation

/// Puts a posed rider and bike together as one mesh (the same parts and joints the
/// 3D world animates), for previews and images outside the world.
public enum RiderAssembly {
    /// Transform that maps a unit limb along +Y onto the segment a→b, and its length.
    static func limb(from a: Float3, to b: Float3) -> (Rigid, Float) {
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

    public static func mesh(pose: RiderPose, geometry g: AvatarGeometry, kit: RiderLook.Colors) -> Mesh {
        var out = Mesh()
        func add(_ m: Mesh, _ t: Rigid, yScale: Float = 1) {
            var c = m
            for i in c.positions.indices {
                var p = c.positions[i]
                p.y *= yScale
                c.positions[i] = t.act(p)
                c.normals[i] = Mesh.normalize(t.rotate(c.normals[i]))
            }
            out.append(c)
        }
        let bike = Rigid.rotation(pose.bikeRoll, axis: Float3(1, 0, 0))
        let model = BikeModel.shared
        let wheel = model?.mesh(.wheel, kit: kit) ?? AvatarMeshes.wheel()
        add(model?.mesh(.frame, kit: kit) ?? AvatarMeshes.bike(accent: kit.frame, decal: kit.secondary), bike)
        if let model { add(model.mesh(.saddle, kit: kit), bike.compose(.translation(Float3(0, g.saddleRise, 0)))) }
        add(wheel, bike.compose(.translation(AvatarGeometry.rearAxle)))
        add(wheel, bike.compose(.translation(AvatarGeometry.frontAxle)))
        add(model?.mesh(.crank, kit: kit) ?? AvatarMeshes.crank(), bike.compose(Rigid.translation(AvatarGeometry.bottomBracket)
            .compose(Rigid.rotation(Float(pose.crankAngle), axis: Float3(0, 0, 1)))))
        if let model = RiderModel.shared {
            add(model.mesh(pose: pose, geometry: g, dressed: model.dressed(kit: kit)), bike)
            return out
        }
        add(AvatarMeshes.torso(kit: kit, geometry: g), bike.compose(pose.torso))
        add(AvatarMeshes.head(kit: kit, geometry: g), bike.compose(pose.head))
        let thigh = AvatarMeshes.thigh(skin: kit.skin), shin = AvatarMeshes.shin(skin: kit.skin, socks: kit.socks)
        let knee = AvatarMeshes.joint(radius: 0.054, color: kit.skin)
        for l in pose.legs {
            let (t1, l1) = limb(from: l.hip, to: l.knee)
            add(thigh, bike.compose(t1), yScale: l1)
            let (t2, l2) = limb(from: l.knee, to: l.ankle)
            add(shin, bike.compose(t2), yScale: l2)
            add(knee, bike.compose(.translation(l.knee)))
            add(AvatarMeshes.shoe(), bike.compose(Rigid.translation(l.ankle).compose(Rigid.rotation(-l.footPitch, axis: Float3(0, 0, 1)))))
        }
        let fore = AvatarMeshes.forearm(skin: kit.skin), elbow = AvatarMeshes.joint(radius: 0.039, color: kit.skin)
        for a in pose.arms {
            let (t1, l1) = limb(from: a.shoulder, to: a.elbow)
            add(AvatarMeshes.upperArm(kit: kit, side: a.side), bike.compose(t1), yScale: l1)
            let (t2, l2) = limb(from: a.elbow, to: a.hand)
            add(fore, bike.compose(t2), yScale: l2)
            add(elbow, bike.compose(.translation(a.elbow)))
            add(AvatarMeshes.hand(), bike.compose(.translation(a.hand)))
        }
        return out
    }
}

/// A tiny z-buffered rasteriser for previews (profile kit preview): smooth vertex
/// colours, one key light plus ambient, on a transparent background.
public enum SoftwareRenderer {
    /// RGBA8 pixels, row-major from the top.
    public struct Image: Sendable {
        public let width: Int, height: Int
        public var pixels: [UInt8]
    }

    /// Renders `mesh` seen from `yaw` (radians about Y; 0 = from the right side of the
    /// bike) and `pitch` (radians, looking down), centred on `center`; `scale` is pixels per metre.
    public static func render(_ mesh: Mesh, width: Int, height: Int, yaw: Float, pitch: Float,
                              center: Float3, scale: Float, supersample: Int = 2) -> Image {
        let ss = max(1, supersample)
        let W = width * ss, H = height * ss
        let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch)
        func view(_ p: Float3) -> Float3 {
            // rotate about Y, then about X (pitch)
            let x1 = cy * p.x + sy * p.z, z1 = -sy * p.x + cy * p.z
            return Float3(x1, cp * p.y - sp * z1, sp * p.y + cp * z1)
        }
        let light = Mesh.normalize(Float3(0.4, 0.8, 0.6))
        let half = Mesh.normalize(light + Float3(0, 0, 1))
        var color = [Float3](repeating: Float3(), count: W * H)
        var alpha = [UInt8](repeating: 0, count: W * H)
        var depth = [Float](repeating: -.infinity, count: W * H)
        let s = scale * Float(ss)
        let projected = mesh.positions.map { p -> Float3 in
            let v = view(p - center)
            return Float3(v.x * s + Float(W) / 2, -v.y * s + Float(H) / 2, v.z)
        }
        let normals = mesh.normals.map { view($0) }
        for t in 0..<mesh.triangleCount {
            let ia = Int(mesh.indices[3 * t]), ib = Int(mesh.indices[3 * t + 1]), ic = Int(mesh.indices[3 * t + 2])
            let a = projected[ia], b = projected[ib], c = projected[ic]
            let area = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
            guard area < -1e-6 else { continue } // back faces and slivers
            let x0 = max(0, Int(min(a.x, b.x, c.x))), x1 = min(W - 1, Int(max(a.x, b.x, c.x)) + 1)
            let y0 = max(0, Int(min(a.y, b.y, c.y))), y1 = min(H - 1, Int(max(a.y, b.y, c.y)) + 1)
            guard x0 <= x1, y0 <= y1 else { continue }
            for y in y0...y1 {
                let py = Float(y) + 0.5
                for x in x0...x1 {
                    let px = Float(x) + 0.5
                    let w0 = ((b.x - px) * (c.y - py) - (c.x - px) * (b.y - py)) / area
                    let w1 = ((c.x - px) * (a.y - py) - (a.x - px) * (c.y - py)) / area
                    let w2 = 1 - w0 - w1
                    guard w0 >= 0, w1 >= 0, w2 >= 0 else { continue }
                    let z = w0 * a.z + w1 * b.z + w2 * c.z
                    let i = y * W + x
                    guard z > depth[i] else { continue }
                    depth[i] = z
                    let n = Mesh.normalize(normals[ia] * w0 + normals[ib] * w1 + normals[ic] * w2)
                    let col = mesh.colors[ia] * w0 + mesh.colors[ib] * w1 + mesh.colors[ic] * w2
                    // soft sky-and-ground fill, one key light and the material's own highlight
                    let fill = 0.36 + 0.14 * (n.y * cp + n.z * sp)
                    let gloss = (GearSurface(rawValue: mesh.tags.isEmpty ? 0 : mesh.tags[ia]) ?? .cloth).highlight
                    let spec = pow(max(0, (n * half).sum()), gloss.power) * gloss.strength
                    let edge = pow(1 - max(0, n.z), 4) * gloss.strength * 0.35
                    color[i] = col * (fill + 0.62 * max(0, (n * light).sum())) + Float3(repeating: spec + edge)
                    alpha[i] = 255
                }
            }
        }
        // downsample with gamma
        var px = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                var sum = Float3(), a = 0
                for dy in 0..<ss {
                    for dx in 0..<ss {
                        let i = (y * ss + dy) * W + x * ss + dx
                        if alpha[i] > 0 { sum += color[i]; a += 1 }
                    }
                }
                let o = (y * width + x) * 4
                guard a > 0 else { continue }
                let c = sum / Float(a)
                // premultiplied alpha
                let cover = Float(a) / Float(ss * ss)
                px[o] = UInt8(min(1, pow(max(c.x, 0), 1 / 2.2)) * 255 * cover)
                px[o + 1] = UInt8(min(1, pow(max(c.y, 0), 1 / 2.2)) * 255 * cover)
                px[o + 2] = UInt8(min(1, pow(max(c.z, 0), 1 / 2.2)) * 255 * cover)
                px[o + 3] = UInt8(cover * 255)
            }
        }
        return Image(width: width, height: height, pixels: px)
    }

    /// A rider in their kit, cruising on the hoods, ready to show in the UI.
    public static func riderPortrait(look: RiderLook, jerseyIndex: Int, heightCm: Double = 180, width: Int, height: Int,
                                     yaw: Float = 0.5, pitch: Float = 0.12) -> Image {
        let g = AvatarGeometry(heightCm: heightCm)
        var poser = RiderPoser(geometry: g, seed: 4)
        for _ in 0..<40 { poser.update(dt: 0.05, speed: 9, cadence: 0, power: 180, grade: 0) }
        let mesh = RiderAssembly.mesh(pose: poser.pose(), geometry: g, kit: look.colors(jerseyIndex: jerseyIndex))
        let scale = Float(min(width, height)) / 1.85
        return render(mesh, width: width, height: height, yaw: yaw, pitch: pitch, center: Float3(0.02, 0.82, 0), scale: scale)
    }
}
