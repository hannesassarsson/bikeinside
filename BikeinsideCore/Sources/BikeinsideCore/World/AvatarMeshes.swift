import Foundation

/// Dimensions of the cyclist + road bike (metres). The bike faces +X, +Y is
/// up and +Z is the rider's right; the ground contact is at y = 0.
public struct AvatarGeometry: Sendable {
    public static let wheelRadius: Float = 0.34
    public static let rearAxle = Float3(-0.5, wheelRadius, 0)
    public static let frontAxle = Float3(0.52, wheelRadius, 0)
    public static let bottomBracket = Float3(0, 0.29, 0)
    public static let crankLength: Float = 0.17
    /// Lateral offset of each foot/leg from the centre plane.
    public static let legOffset: Float = 0.112
    /// Ankle relative to the pedal axle with the foot level: the ball of the foot is over the axle.
    public static let footOffset = Float3(-0.112, 0.089, 0)
    /// Where the wrists are with the hands on the hoods; the upper body pivots around it when standing.
    public static let hands = Float3(0.478, 0.905, 0)
    /// Wrists in the drops (descending) and on the tops (easy climbing).
    public static let drops = Float3(0.52, 0.80, 0)
    public static let tops = Float3(0.405, 0.925, 0)
    /// Half the distance between the hands on the hoods.
    public static let handHalfWidth: Float = 0.205

    public let hip: Float3
    public let shoulder: Float3
    /// Top of the neck, where the head pivots.
    public let neck: Float3
    public let shoulderHalfWidth: Float
    public let thighLength: Float
    public let shinLength: Float
    public let upperArmLength: Float
    public let forearmLength: Float
    /// Overall body scale (1 = 180 cm, clamped to 0.9…1.1 for the upper body).
    public let scale: Float

    public init(heightCm: Double) {
        let s = Float(heightCm / 180)
        let sc = min(max(s, 0.9), 1.1)
        scale = sc
        hip = Float3(-0.19, 1.055 * sc, 0)
        shoulder = Float3(0.2165, 1.2828 * sc, 0)
        neck = Float3(0.264, 1.405 * sc, 0)
        shoulderHalfWidth = 0.197 * sc
        thighLength = 0.436 * s
        shinLength = 0.457 * s
        upperArmLength = 0.260 * sc
        forearmLength = 0.278 * sc
    }

    /// Ankle position for a crank angle (radians; forward pedalling decreases it).
    /// `side` is -1 (left) or +1 (right); the left crank is opposite the right.
    public func ankle(crankAngle: Double, side: Float) -> Float3 {
        let a = crankAngle + (side < 0 ? .pi : 0)
        let bb = AvatarGeometry.bottomBracket
        let p = LegIK.pedal(bottomBracket: Vec2(Double(bb.x), Double(bb.y)), crankLength: Double(AvatarGeometry.crankLength), angle: a)
        let f = AvatarGeometry.footOffset
        let pitch = AvatarGeometry.footPitch(angle: a)
        let c = cos(pitch), s = sin(pitch)
        return Float3(Float(p.x) + f.x * c + f.y * s, Float(p.y) - f.x * s + f.y * c, side * AvatarGeometry.legOffset)
    }

    /// Toe-down pitch of the foot at a crank angle: the heel drops over the top and the
    /// toes point down through the bottom of the stroke.
    public static func footPitch(angle: Double) -> Float {
        Float(0.16 - 0.2 * sin(angle))
    }

    /// Hip position when the rider rises out of the saddle: the upper body
    /// rotates forward (nose down) about the hands by `pitch` radians.
    public func standingHip(pitch: Float) -> Float3 {
        let p = AvatarGeometry.hands
        let d = hip - p
        let c = cos(-pitch), s = sin(-pitch)
        return p + Float3(d.x * c - d.y * s, d.x * s + d.y * c, d.z)
    }

    /// Hip, knee and ankle for one leg. `hip` overrides the seated hip (standing).
    public func leg(crankAngle: Double, side: Float, hip hipOverride: Float3? = nil) -> (hip: Float3, knee: Float3, ankle: Float3) {
        let hip = hipOverride ?? self.hip
        let ankle = ankle(crankAngle: crankAngle, side: side)
        let k = LegIK.knee(hip: Vec2(Double(hip.x), Double(hip.y)), foot: Vec2(Double(ankle.x), Double(ankle.y)),
                           upper: Double(thighLength), lower: Double(shinLength))
        let z = side * AvatarGeometry.legOffset
        return (Float3(hip.x, hip.y, z), Float3(Float(k.x), Float(k.y), z * 0.94), ankle)
    }
}

/// Low-poly meshes for the animated cyclist. Moving parts (wheels, crank,
/// limbs) are separate meshes so the renderer can transform them each frame.
public enum AvatarMeshes {
    public static let frameDark = Float3(0.12, 0.12, 0.13)
    public static let tyre = Float3(0.05, 0.05, 0.05)
    public static let metal = Float3(0.70, 0.70, 0.72)
    public static let skin = Float3(0.87, 0.68, 0.55)
    public static let shorts = Float3(0.07, 0.07, 0.08)
    public static let shoeWhite = Float3(0.93, 0.93, 0.93)

    public static let white = Float3(0.95, 0.95, 0.95)
    public static let glove = Float3(0.10, 0.10, 0.11)

    /// Frame, fork, saddle, bars, drivetrain and bottle – everything rigid on the bike.
    public static func bike(accent: Float3, decal: Float3 = white) -> Mesh {
        var m = Mesh()
        let rear = AvatarGeometry.rearAxle, front = AvatarGeometry.frontAxle
        let bb = AvatarGeometry.bottomBracket
        let seatTop = Float3(-0.15, 0.80, 0)
        let headTop = Float3(0.40, 0.78, 0)
        let headBottom = Float3(0.44, 0.60, 0)
        // main triangle: aero down tube, slim top tube, accent paint with a white decal band
        Primitives.smoothTube(into: &m, from: bb, to: headBottom, radius: 0.032, endRadius: 0.027, sides: 14, color: accent)
        let mid = bb + (headBottom - bb) * 0.55
        Primitives.smoothTube(into: &m, from: mid, to: bb + (headBottom - bb) * 0.75, radius: 0.0325, endRadius: 0.0295, sides: 14, color: decal)
        Primitives.smoothTube(into: &m, from: bb, to: seatTop, radius: 0.026, endRadius: 0.022, sides: 12, color: accent)
        Primitives.smoothTube(into: &m, from: seatTop, to: headTop, radius: 0.021, endRadius: 0.023, sides: 12, color: accent)
        Primitives.smoothTube(into: &m, from: headBottom + Float3(0.01, -0.03, 0), to: headTop + Float3(-0.005, 0.03, 0), radius: 0.029, sides: 12, color: frameDark)
        Primitives.smoothSphere(into: &m, center: bb, radius: 0.035, color: frameDark)
        for z: Float in [-0.05, 0.05] {
            let o = Float3(0, 0, z)
            Primitives.smoothTube(into: &m, from: bb + o * 0.6, to: rear + o, radius: 0.015, endRadius: 0.01, sides: 8, color: accent)
            Primitives.smoothTube(into: &m, from: seatTop + o * 0.3, to: rear + o, radius: 0.013, endRadius: 0.009, sides: 8, color: accent)
            Primitives.smoothTube(into: &m, from: headBottom + o * 0.4, to: front + o, radius: 0.019, endRadius: 0.011, sides: 8, color: frameDark)
        }
        // seatpost + shaped saddle
        let saddle = Float3(-0.18, 0.865, 0)
        Primitives.smoothTube(into: &m, from: seatTop, to: saddle, radius: 0.013, sides: 8, color: frameDark)
        Primitives.smoothSphere(into: &m, center: saddle + Float3(-0.02, 0.015, 0), radius: 1, scale: Float3(0.13, 0.022, 0.065), color: shorts)
        Primitives.smoothSphere(into: &m, center: saddle + Float3(0.09, 0.012, 0), radius: 1, scale: Float3(0.07, 0.016, 0.025), color: shorts)
        // stem, bars, drops and brake hoods
        let bar = Float3(0.50, 0.84, 0)
        Primitives.smoothTube(into: &m, from: headTop + Float3(0, 0.02, 0), to: bar, radius: 0.015, sides: 8, color: frameDark)
        Primitives.smoothTube(into: &m, from: bar + Float3(0, 0, -0.21), to: bar + Float3(0, 0, 0.21), radius: 0.013, sides: 8, color: frameDark)
        for z: Float in [-0.21, 0.21] {
            let p = bar + Float3(0, 0, z)
            Primitives.smoothTube(into: &m, from: p, to: p + Float3(0.07, -0.02, 0), radius: 0.013, sides: 8, color: frameDark)
            Primitives.smoothTube(into: &m, from: p + Float3(0.07, -0.02, 0), to: p + Float3(0.05, -0.13, 0), radius: 0.013, sides: 8, color: frameDark, roundEnds: true)
            Primitives.smoothSphere(into: &m, center: p + Float3(0.07, 0.01, 0), radius: 1, scale: Float3(0.035, 0.03, 0.018), color: frameDark)
        }
        // drivetrain (right side): chainring, cassette, chain, derailleur
        let z: Float = 0.065
        // chainrings: two toothed rings on a four-arm spider (not a solid disc)
        let ringC = bb + Float3(0, 0, z)
        for (r0, r1, zz) in [(Float(0.088), Float(0.107), Float(0.0)), (Float(0.066), Float(0.08), Float(-0.008))] {
            let n = 40
            for k in 0..<n {
                let a0 = Float(k) / Float(n) * 2 * .pi, a1 = Float(k + 1) / Float(n) * 2 * .pi
                let tooth: Float = k % 2 == 0 ? 0.006 : 0
                let i0 = ringC + Float3(cos(a0) * r0, sin(a0) * r0, zz), i1 = ringC + Float3(cos(a1) * r0, sin(a1) * r0, zz)
                let o0 = ringC + Float3(cos(a0) * (r1 + tooth), sin(a0) * (r1 + tooth), zz)
                let o1 = ringC + Float3(cos(a1) * (r1 + tooth), sin(a1) * (r1 + tooth), zz)
                m.addQuad(i0, o0, o1, i1, color: metal * 0.85)
                m.addQuad(i0, i1, o1, o0, color: metal * 0.6)
            }
        }
        for k in 0..<4 {
            let a = Float(k) / 4 * 2 * .pi + 0.4
            Primitives.smoothTube(into: &m, from: ringC + Float3(0, 0, 0.004), to: ringC + Float3(cos(a) * 0.092, sin(a) * 0.092, 0.002),
                                  radius: 0.009, endRadius: 0.006, sides: 6, color: frameDark)
        }
        let cassette = rear + Float3(0, 0, z)
        Primitives.smoothTube(into: &m, from: cassette + Float3(0, 0, -0.02), to: cassette + Float3(0, 0, 0.012), radius: 0.055, endRadius: 0.03, sides: 14, color: metal)
        let chain = Float3(0.20, 0.20, 0.22)
        Primitives.smoothTube(into: &m, from: bb + Float3(0, 0.105, z), to: cassette + Float3(0, 0.05, 0), radius: 0.005, sides: 5, color: chain)
        Primitives.smoothTube(into: &m, from: bb + Float3(0, -0.105, z), to: cassette + Float3(0.02, -0.09, 0), radius: 0.005, sides: 5, color: chain)
        Primitives.box(into: &m, min: cassette + Float3(-0.02, -0.12, -0.005), max: cassette + Float3(0.03, -0.05, 0.02), color: frameDark, bottom: true)
        // bottle cage + bottle on the down tube
        let dt = Mesh.normalize(headBottom - bb)
        let bottleA = bb + dt * 0.12 + Float3(-dt.y, dt.x, 0) * 0.055
        Primitives.smoothTube(into: &m, from: bottleA, to: bottleA + dt * 0.2, radius: 0.034, sides: 12, color: white)
        Primitives.smoothTube(into: &m, from: bottleA + dt * 0.2, to: bottleA + dt * 0.235, radius: 0.02, endRadius: 0.012, sides: 8, color: accent)
        return m
    }

    /// Wheel centred on the origin in the X/Y plane (axle along Z): tyre,
    /// deep-section carbon rim with a decal, spokes and hub.
    public static func wheel() -> Mesh {
        var m = Mesh()
        let r = AvatarGeometry.wheelRadius
        let segments = 36
        let carbon = Float3(0.09, 0.09, 0.10)
        let decal = Float3(0.85, 0.85, 0.85)
        for k in 0..<segments {
            let a0 = Float(k) / Float(segments) * 2 * .pi, a1 = Float(k + 1) / Float(segments) * 2 * .pi
            let p0 = Float3(cos(a0), sin(a0), 0), p1 = Float3(cos(a1), sin(a1), 0)
            Primitives.smoothTube(into: &m, from: p0 * (r - 0.014), to: p1 * (r - 0.014), radius: 0.0145, sides: 8, color: tyre)
            // deep rim as two quads per side
            let inner: Float = r - 0.075, outer: Float = r - 0.026
            let col = (k % 9 < 3) ? decal : carbon
            for side: Float in [-0.011, 0.011] {
                let q0 = p0 * inner + Float3(0, 0, side), q1 = p1 * inner + Float3(0, 0, side)
                let q2 = p1 * outer + Float3(0, 0, side), q3 = p0 * outer + Float3(0, 0, side)
                if side > 0 { m.addQuad(q0, q1, q2, q3, color: col) } else { m.addQuad(q0, q3, q2, q1, color: col) }
            }
        }
        for k in 0..<20 {
            let a = Float(k) / 20 * 2 * .pi
            let zOff: Float = k % 2 == 0 ? 0.02 : -0.02
            Primitives.tube(into: &m, from: Float3(0, 0, zOff), to: Float3(cos(a), sin(a), 0) * (r - 0.07), radius: 0.0018, sides: 3, color: metal)
        }
        Primitives.smoothTube(into: &m, from: Float3(0, 0, -0.05), to: Float3(0, 0, 0.05), radius: 0.022, sides: 10, color: metal)
        return m
    }

    /// Two crank arms with pedals; rotates about Z at the bottom bracket.
    public static func crank() -> Mesh {
        var m = Mesh()
        let l = AvatarGeometry.crankLength
        for (z, dir) in [(Float(0.08), Float(1)), (Float(-0.08), Float(-1))] {
            let end = Float3(dir * l, 0, z)
            Primitives.smoothTube(into: &m, from: Float3(0, 0, z), to: end, radius: 0.012, endRadius: 0.01, sides: 8, color: frameDark)
            let out: Float = z > 0 ? 1 : -1
            Primitives.box(into: &m, min: end + Float3(-0.045, -0.01, out > 0 ? 0 : -0.07), max: end + Float3(0.045, 0.012, out > 0 ? 0.07 : 0), color: frameDark, bottom: true)
        }
        return m
    }

    // MARK: Rider

    /// One elliptical ring of a loft.
    struct Ring {
        var center: Float3
        /// Radius across (along the lateral axis) and front-to-back.
        var across: Float, depth: Float
        var color: (Float) -> Float3
    }

    /// Smooth surface through elliptical rings. Rings lie across `lateral`; the depth
    /// axis is perpendicular to the path. `color` gets the angle around the ring
    /// (0 = +lateral, π/2 = +depth). Ends are capped.
    static func loft(into m: inout Mesh, _ rings: [Ring], lateral: Float3, sides: Int = 18, caps: Bool = true) {
        guard rings.count >= 2 else { return }
        let base = UInt32(m.vertexCount)
        var frames: [(Float3, Float3)] = []
        for (i, r) in rings.enumerated() {
            let prev = rings[max(i - 1, 0)].center, next = rings[min(i + 1, rings.count - 1)].center
            let t = Mesh.normalize(next - prev)
            let d = Mesh.normalize(Primitives.cross(lateral, t))
            let l = Mesh.normalize(Primitives.cross(t, d))
            frames.append((l, d))
            for k in 0..<sides {
                let th = Float(k) / Float(sides) * 2 * .pi
                let c = cos(th), s = sin(th)
                let p = r.center + l * (c * r.across) + d * (s * r.depth)
                let n = Mesh.normalize(l * (c / max(r.across, 1e-4)) + d * (s / max(r.depth, 1e-4)))
                m.addVertex(p, normal: n, color: r.color(th))
            }
        }
        let S = UInt32(sides)
        for i in 0..<UInt32(rings.count - 1) {
            for k in 0..<S {
                let k1 = (k + 1) % S
                let a0 = base + i * S + k, a1 = base + i * S + k1
                let b0 = a0 + S, b1 = a1 + S
                m.indices.append(contentsOf: [a0, b0, b1, a0, b1, a1])
            }
        }
        if caps {
            for (end, idx) in [(rings[0], 0), (rings[rings.count - 1], rings.count - 1)] {
                let start = UInt32(idx) * S + base
                let t = Mesh.normalize(rings[min(idx + 1, rings.count - 1)].center - rings[max(idx - 1, 0)].center) * (idx == 0 ? -1 : 1)
                let ci = m.addVertex(end.center + t * min(end.across, end.depth) * 0.35, normal: t, color: end.color(.pi / 2))
                for k in 0..<S {
                    let a = start + k, b = start + (k + 1) % S
                    if idx == 0 { m.indices.append(contentsOf: [ci, a, b]) } else { m.indices.append(contentsOf: [ci, b, a]) }
                }
            }
        }
    }

    /// Torso in the seated pose: bib shorts, a fitted jersey with darker side panels,
    /// a chest band, back pockets and a zip; shoulders, neck and glutes.
    public static func torso(jersey: Float3, geometry g: AvatarGeometry) -> Mesh {
        torso(kit: defaultKit(jersey: jersey), geometry: g)
    }

    /// The standard look (white chest band, white socks) in a jersey colour.
    public static func defaultKit(jersey: Float3) -> RiderLook.Colors {
        RiderLook.Colors(jersey: jersey, secondary: white, helmet: Mesh.normalize(jersey) * 0.25 + Float3(0.72, 0.72, 0.74),
                         frame: jersey, skin: skin, hair: Float3(0.24, 0.17, 0.11), socks: white, pattern: .band)
    }

    /// Kit colour at a point of the torso: `u` along the spine (0 hips … 1 shoulders),
    /// `lat` −1 left … 1 right, `back` −1 chest … 1 back.
    static func kitColor(_ kit: RiderLook.Colors, u: Float, lat: Float, back: Float) -> Float3 {
        var base = kit.jersey
        switch kit.pattern {
        case .plain: break
        case .band: if u > 0.56 && u < 0.67 { base = kit.secondary }
        case .hoops:
            let k = (u - 0.21) / 0.2
            if u > 0.21 && u < 0.97 && k - k.rounded(.down) < 0.4 { base = kit.secondary }
        case .sash:
            let d = u - 0.55 - lat * (back < 0 ? 0.32 : -0.32)
            if abs(d) < 0.075 && u > 0.2 { base = kit.secondary }
        case .halves: if lat < 0 { base = kit.secondary }
        case .collar: if u > 0.9 || (u > 0.17 && u < 0.24) { base = kit.secondary }
        }
        if abs(lat) > 0.84 && u < 0.61 { return base * 0.7 } // side panels
        if back < -0.985 && u > 0.3 { return white * 0.9 } // zip
        if back > 0.35 && u > 0.195 && u < 0.34 { return base * 0.8 } // pockets
        return base
    }

    public static func torso(kit: RiderLook.Colors, geometry g: AvatarGeometry) -> Mesh {
        let jersey = kit.jersey, skin = kit.skin
        var m = Mesh()
        let sc = g.scale
        let hipC = g.hip + Float3(0.0, 0.02, 0)
        let sh = g.shoulder
        let spine = sh - hipC
        let t = Mesh.normalize(spine)
        let back = Mesh.normalize(Primitives.cross(Float3(0, 0, 1), t)) // up and back
        func ring(_ u: Float, across: Float, depth: Float, arch: Float = 0, _ color: @escaping (Float) -> Float3) -> Ring {
            Ring(center: hipC + spine * u + back * (arch * sc), across: across * sc, depth: depth * sc, color: color)
        }
        func jerseyColor(_ u: Float) -> (Float) -> Float3 {
            { th in kitColor(kit, u: u, lat: cos(th), back: sin(th)) }
        }
        let shortsColor: (Float) -> Float3 = { th in abs(cos(th)) > 0.9 ? shorts * 1.8 : shorts }
        // body profile along the spine: (u, half width, half depth, back arch)
        let profile: [(Float, Float, Float, Float)] = [
            (-0.14, 0.11, 0.09, 0), (-0.02, 0.158, 0.12, 0), (0.15, 0.152, 0.108, 0), (0.3, 0.146, 0.102, 0.004),
            (0.48, 0.16, 0.11, 0.012), (0.62, 0.176, 0.118, 0.018), (0.78, 0.19, 0.12, 0.016), (0.92, 0.198, 0.11, 0.01),
            (1.02, 0.172, 0.09, 0), (1.1, 0.1, 0.06, 0),
        ]
        func shape(_ u: Float) -> (Float, Float, Float) {
            for i in 0..<(profile.count - 1) where u <= profile[i + 1].0 {
                let a = profile[i], b = profile[i + 1]
                let f = (u - a.0) / (b.0 - a.0)
                return (a.1 + (b.1 - a.1) * f, a.2 + (b.2 - a.2) * f, a.3 + (b.3 - a.3) * f)
            }
            let l = profile[profile.count - 1]
            return (l.1, l.2, l.3)
        }
        // rings at the profile points plus pairs either side of every colour edge, so bands stay crisp
        var us: [Float] = [-0.14, -0.02, 0.15, 0.165, 0.175, 0.19, 0.2, 0.3, 0.335, 0.345, 0.48, 0.555, 0.565, 0.62,
                           0.665, 0.675, 0.78, 0.92, 1.02, 1.1]
        switch kit.pattern {
        case .hoops:
            for k in 0..<4 {
                let a = 0.21 + 0.2 * Float(k)
                us += [a - 0.005, a + 0.005, a + 0.075, a + 0.085]
            }
        case .sash: us += stride(from: Float(0.22), to: 1.0, by: 0.035).map { $0 }
        case .collar: us += [0.235, 0.245, 0.895, 0.905]
        default: break
        }
        us = Array(Set(us)).sorted()
        let rings: [Ring] = us.map { u in
            let (w, d, arch) = shape(u)
            return ring(u, across: w, depth: d, arch: arch, u < 0.17 ? shortsColor : jerseyColor(u))
        }
        loft(into: &m, rings, lateral: Float3(0, 0, 1), sides: 20)
        // shoulders (deltoids), glutes
        for side: Float in [-1, 1] {
            let shoulderColor = kit.pattern == .halves && side < 0 ? kit.secondary : (kit.pattern == .collar ? kit.secondary : jersey)
            Primitives.smoothSphere(into: &m, center: sh + Float3(0, -0.01, side * g.shoulderHalfWidth), radius: 0.062 * sc,
                                    scale: Float3(1.05, 1, 0.95), color: shoulderColor)
            Primitives.smoothSphere(into: &m, center: g.hip + Float3(-0.015, -0.015, side * 0.065 * sc), radius: 0.072 * sc,
                                    scale: Float3(1.05, 0.85, 1), color: shorts)
        }
        // neck
        Primitives.smoothTube(into: &m, from: sh + back * 0.01 + t * 0.02, to: g.neck, radius: 0.05 * sc, endRadius: 0.045 * sc,
                              sides: 12, color: skin)
        return m
    }

    /// Head in the seated pose: face, ears, wrap-around glasses and an aero road
    /// helmet with vents and straps. Rotates about `geometry.neck`.
    public static func head(jersey: Float3, geometry g: AvatarGeometry) -> Mesh {
        head(kit: defaultKit(jersey: jersey), geometry: g)
    }

    public static func head(kit: RiderLook.Colors, geometry g: AvatarGeometry) -> Mesh {
        let skin = kit.skin
        var m = Mesh()
        let sc = g.scale
        let c = g.neck + Float3(0.055, 0.075, 0) * sc
        func p(_ x: Float, _ y: Float, _ z: Float) -> Float3 { c + Float3(x, y, z) * sc }
        // skull and face
        Primitives.smoothSphere(into: &m, center: c, radius: 0.092 * sc, scale: Float3(1.08, 1.06, 0.86), color: skin)
        Primitives.smoothSphere(into: &m, center: p(0.07, -0.055, 0), radius: 0.05 * sc, scale: Float3(0.9, 0.8, 0.95), color: skin) // jaw
        Primitives.smoothSphere(into: &m, center: p(0.1, -0.01, 0), radius: 0.016 * sc, scale: Float3(1.3, 1, 0.8), color: skin * 0.95) // nose
        for side: Float in [-1, 1] {
            Primitives.smoothSphere(into: &m, center: p(-0.005, -0.005, side * 0.08), radius: 0.02 * sc, scale: Float3(0.9, 1.3, 0.5), color: skin * 0.92)
        }
        // hair at the nape
        Primitives.smoothSphere(into: &m, center: p(-0.07, -0.02, 0), radius: 0.06 * sc, scale: Float3(0.7, 0.9, 1.15), color: kit.hair)
        // wrap-around glasses: lens band and a white frame
        let lens = Float3(0.06, 0.08, 0.12)
        Primitives.smoothSphere(into: &m, center: p(0.062, 0.012, 0), radius: 1, scale: Float3(0.048, 0.027, 0.098) * sc, color: lens)
        Primitives.smoothTube(into: &m, from: p(0.07, 0.04, -0.095), to: p(0.07, 0.04, 0.095), radius: 0.006 * sc, sides: 6, color: white)
        for side: Float in [-1, 1] {
            Primitives.smoothTube(into: &m, from: p(0.05, 0.02, side * 0.092), to: p(-0.02, 0.015, side * 0.088), radius: 0.005 * sc,
                                  sides: 5, color: white)
        }
        // helmet: an elongated shell with a tail, darker vents and a rim
        let shell = kit.helmet
        let vent = Float3(0.08, 0.08, 0.09)
        Primitives.smoothSphere(into: &m, center: p(-0.018, 0.05, 0), radius: 1, scale: Float3(0.155, 0.095, 0.112) * sc,
                                rings: 10, segments: 18, color: shell)
        Primitives.smoothSphere(into: &m, center: p(-0.12, 0.035, 0), radius: 1, scale: Float3(0.06, 0.045, 0.065) * sc, color: shell)
        for z: Float in [-0.06, -0.022, 0.022, 0.06] {
            let y: Float = 0.142 - abs(z) * 0.5
            Primitives.smoothSphere(into: &m, center: p(-0.01, y, z), radius: 1, scale: Float3(0.085, 0.012, 0.011) * sc, color: vent)
        }
        Primitives.smoothSphere(into: &m, center: p(0.11, 0.065, 0), radius: 1, scale: Float3(0.03, 0.03, 0.09) * sc, color: vent) // front vent
        // straps under the chin
        for side: Float in [-1, 1] {
            Primitives.smoothTube(into: &m, from: p(0.0, 0.02, side * 0.098), to: p(0.04, -0.09, side * 0.05), radius: 0.004 * sc, sides: 4, color: vent)
        }
        return m
    }

    /// Unit-length limb along +Y (0…1) with a radius profile and hard colour bands.
    /// Scale Y to the bone length.
    public static func profiledLimb(_ sections: [(t: Float, r: Float, color: Float3)], sides: Int = 12) -> Mesh {
        var m = Mesh()
        let rings = sections.map { s in Ring(center: Float3(0, s.t, 0), across: s.r, depth: s.r, color: { _ in s.color }) }
        loft(into: &m, rings, lateral: Float3(0, 0, 1), sides: sides)
        return m
    }

    public static func thigh(skin: Float3 = skin) -> Mesh {
        let grip = Float3(0.16, 0.16, 0.17)
        return profiledLimb([(0, 0.074, shorts), (0.28, 0.072, shorts), (0.62, 0.063, shorts), (0.78, 0.058, shorts),
                             (0.78, 0.063, grip), (0.86, 0.06, grip), (0.86, 0.058, skin), (1, 0.052, skin)])
    }

    public static func shin(skin: Float3 = skin, socks: Float3 = white) -> Mesh {
        profiledLimb([(0, 0.05, skin), (0.28, 0.058, skin), (0.52, 0.046, skin), (0.7, 0.036, skin),
                      (0.7, 0.038, socks), (1, 0.035, socks)])
    }

    public static func upperArm(jersey: Float3) -> Mesh { upperArm(kit: defaultKit(jersey: jersey), side: 1) }

    /// Sleeve (with a hem in the second colour for collared kits) and the bare upper arm.
    public static func upperArm(kit: RiderLook.Colors, side: Float) -> Mesh {
        let sleeve = kit.pattern == .halves && side < 0 ? kit.secondary : kit.jersey
        let hem = kit.pattern == .collar || kit.pattern == .hoops ? kit.secondary : sleeve * 0.55
        let skin = kit.skin
        return profiledLimb([(0, 0.05, sleeve), (0.35, 0.05, sleeve), (0.5, 0.046, sleeve), (0.5, 0.047, hem),
                             (0.58, 0.046, hem), (0.58, 0.042, skin), (1, 0.036, skin)], sides: 10)
    }

    public static func forearm(skin: Float3 = skin) -> Mesh {
        profiledLimb([(0, 0.037, skin), (0.25, 0.039, skin), (0.8, 0.028, skin), (0.8, 0.031, glove), (1, 0.032, glove)], sides: 10)
    }

    /// Unit-length limb along +Y (0…1) – scale Y to the bone length.
    /// `bandColor` paints the last part (e.g. white socks on the shin).
    public static func limb(radius: Float, color: Float3, endRadius: Float? = nil, bandColor: Float3? = nil, bandFrom: Float = 0.78) -> Mesh {
        var m = Mesh()
        let r1 = endRadius ?? radius
        if let band = bandColor {
            let rb = radius + (r1 - radius) * bandFrom
            Primitives.smoothTube(into: &m, from: Float3(0, 0, 0), to: Float3(0, bandFrom, 0), radius: radius, endRadius: rb, sides: 12, color: color)
            Primitives.smoothTube(into: &m, from: Float3(0, bandFrom, 0), to: Float3(0, 1, 0), radius: rb * 1.03, endRadius: r1 * 1.03, sides: 12, color: band)
        } else {
            Primitives.smoothTube(into: &m, from: Float3(0, 0, 0), to: Float3(0, 1, 0), radius: radius, endRadius: r1, sides: 12, color: color)
        }
        return m
    }

    /// Ball for knees, elbows and hands so scaled limbs join smoothly.
    public static func joint(radius: Float, color: Float3) -> Mesh {
        var m = Mesh()
        Primitives.smoothSphere(into: &m, center: Float3(), radius: radius, color: color)
        return m
    }

    /// Gloved hand wrapped round the hood, origin at the palm.
    public static func hand() -> Mesh {
        var m = Mesh()
        Primitives.smoothSphere(into: &m, center: Float3(0.01, 0, 0), radius: 1, scale: Float3(0.05, 0.035, 0.04), color: glove)
        Primitives.smoothSphere(into: &m, center: Float3(0.045, -0.02, 0), radius: 1, scale: Float3(0.025, 0.03, 0.038), color: glove * 1.3)
        return m
    }

    /// Cycling shoe, toe pointing +X, origin at the ankle (cleat ~4 cm below).
    public static func shoe() -> Mesh {
        var m = Mesh()
        let upper = shoeWhite, sole = frameDark
        let rings: [Ring] = [
            Ring(center: Float3(-0.075, -0.035, 0), across: 0.035, depth: 0.04, color: { _ in upper }),
            Ring(center: Float3(-0.04, -0.03, 0), across: 0.044, depth: 0.05, color: { _ in upper }),
            Ring(center: Float3(0.03, -0.04, 0), across: 0.047, depth: 0.042, color: { th in sin(th) > 0.7 ? upper * 0.8 : upper }),
            Ring(center: Float3(0.1, -0.05, 0), across: 0.044, depth: 0.03, color: { _ in upper }),
            Ring(center: Float3(0.15, -0.056, 0), across: 0.03, depth: 0.018, color: { _ in upper }),
        ]
        loft(into: &m, rings, lateral: Float3(0, 0, 1), sides: 14)
        // sole and the dial
        Primitives.box(into: &m, min: Float3(-0.09, -0.083, -0.042), max: Float3(0.16, -0.07, 0.042), color: sole, bottom: true)
        Primitives.smoothTube(into: &m, from: Float3(0.0, -0.004, 0), to: Float3(0.0, 0.008, 0), radius: 0.016, sides: 10, color: sole)
        return m
    }
}
