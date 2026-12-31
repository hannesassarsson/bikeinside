import Foundation

/// A rigid transform in the bike's frame: `p' = columns · p + translation`.
/// Kept platform-free (no simd quaternions) so the poses can be tested on Linux.
public struct Rigid: Equatable, Sendable {
    public var x: Float3, y: Float3, z: Float3
    public var translation: Float3

    public static let identity = Rigid(x: Float3(1, 0, 0), y: Float3(0, 1, 0), z: Float3(0, 0, 1), translation: Float3())

    public func rotate(_ v: Float3) -> Float3 { x * v.x + y * v.y + z * v.z }
    public func act(_ p: Float3) -> Float3 { rotate(p) + translation }

    /// `self` after `other` (apply `other` first).
    public func then(_ other: Rigid) -> Rigid { other.compose(self) }
    public func compose(_ inner: Rigid) -> Rigid {
        Rigid(x: rotate(inner.x), y: rotate(inner.y), z: rotate(inner.z), translation: act(inner.translation))
    }

    /// Rotation by `angle` (right-handed) about `axis` through `pivot`.
    public static func rotation(_ angle: Float, axis: Float3, pivot: Float3 = Float3()) -> Rigid {
        let a = Mesh.normalize(axis)
        let c = cos(angle), s = sin(angle), t = 1 - c
        func col(_ e: Float3) -> Float3 {
            // Rodrigues: e·c + (a×e)·s + a(a·e)·t
            let axe = Float3(a.y * e.z - a.z * e.y, a.z * e.x - a.x * e.z, a.x * e.y - a.y * e.x)
            return e * c + axe * s + a * ((a * e).sum() * t)
        }
        let r = Rigid(x: col(Float3(1, 0, 0)), y: col(Float3(0, 1, 0)), z: col(Float3(0, 0, 1)), translation: Float3())
        return Rigid(x: r.x, y: r.y, z: r.z, translation: pivot - r.rotate(pivot))
    }

    public static func translation(_ t: Float3) -> Rigid {
        Rigid(x: Float3(1, 0, 0), y: Float3(0, 1, 0), z: Float3(0, 0, 1), translation: t)
    }
}

/// Where every part of the rider is in one frame, in the bike's frame
/// (+X forward, +Y up, +Z right; built meshes are posed by these transforms).
public struct RiderPose: Sendable {
    public struct Leg: Sendable {
        public var side: Float
        public var hip: Float3, knee: Float3, ankle: Float3
        /// Toe-down pitch of the shoe (radians).
        public var footPitch: Float
    }
    public struct Arm: Sendable {
        public var side: Float
        /// `hand` is the wrist.
        public var shoulder: Float3, elbow: Float3, hand: Float3
        /// Nose-down pitch of the hand from its place on the hoods (radians).
        public var handPitch: Float = 0
    }
    /// Transform of the torso mesh (built in the seated pose).
    public var torso: Rigid
    /// Transform of the head mesh (built in the seated pose); keeps the eyes on the road.
    public var head: Rigid
    public var legs: [Leg]
    public var arms: [Arm]
    /// Side-to-side rock of the whole bike (radians about the direction of travel).
    public var bikeRoll: Float
    public var crankAngle: Double
}

/// Riding style over time: seated on the hoods, out of the saddle in sprints and
/// in bursts on steep climbs (bike rocking under the rider), hands on the tops
/// when spinning up a climb, tucked on the drops on fast descents with the cranks
/// level, and an occasional glance over the shoulder.
public struct RiderPoser: Sendable {
    public let geometry: AvatarGeometry
    /// 0 seated … 1 out of the saddle.
    public private(set) var standing: Double = 0
    /// 0 … 1 tucked on the drops.
    public private(set) var tuck: Double = 0
    /// 0 … 1 hands on the tops.
    public private(set) var tops: Double = 0
    public private(set) var crankAngle: Double = 0
    /// Recent average power (W), what counts as "normal" for this rider.
    public private(set) var averagePower: Double = 0

    private var clock: Double
    private var standHold = 0.0
    private var glance = 0.0
    private var glanceSide: Float = 1
    private var nextGlance: Double
    private var rng: SeededRandom

    /// Upper body pitch (nose down) when fully out of the saddle, and in a full tuck.
    public static let standPitch: Float = 0.08
    public static let tuckPitch: Float = 0.3

    public init(geometry: AvatarGeometry, seed: UInt64 = 1) {
        self.geometry = geometry
        rng = SeededRandom(seed: seed)
        clock = rng.range(0, 60)
        nextGlance = rng.range(8, 25)
    }

    /// Advances the style by `dt`. `cadence` is rpm (0 when coasting).
    public mutating func update(dt: Double, speed: Double, cadence: Double, power: Double, grade: Double) {
        guard dt > 0 else { return }
        clock += dt
        if averagePower == 0 { averagePower = max(power, 120) }
        averagePower += (power - averagePower) * Interp.damp(rate: 1.0 / 40, dt: dt)

        // out of the saddle: sprints, and bursts on climbs (more often when it's steep and slow)
        let sprint = power > max(averagePower * 1.45, 380) && speed > 6
        let cycle = grade > 0.1 && speed < 4.5 ? 26.0 : 48.0
        let burst = grade > 0.06 && power > 150 && clock.truncatingRemainder(dividingBy: cycle) < (cycle < 30 ? 12 : 9)
        if sprint || burst { standHold = sprint ? 2.5 : 0.6 }
        standHold -= dt
        let wantsStand = standHold > 0
        standing += ((wantsStand ? 1 : 0) - standing) * Interp.damp(rate: wantsStand ? 3.2 : 2.2, dt: dt)

        // tucked on fast descents when not pedalling hard
        let wantsTuck = grade < -0.035 && speed > 11 && power < 90 && !wantsStand
        tuck += ((wantsTuck ? 1 : 0) - tuck) * Interp.damp(rate: 1.8, dt: dt)
        // seated climbing at an easy effort: hands on the tops
        let wantsTops = grade > 0.035 && !wantsStand && power < averagePower * 1.2 && power > 40
        tops += ((wantsTops ? 1 : 0) - tops) * Interp.damp(rate: 1.5, dt: dt)

        // cranks: turn with cadence; when coasting they settle level (3 and 9 o'clock)
        if cadence > 1 {
            crankAngle -= cadence / 60 * 2 * .pi * dt
        } else {
            let level = (crankAngle / .pi).rounded() * .pi
            crankAngle += (level - crankAngle) * Interp.damp(rate: 3, dt: dt)
        }

        // now and then a look over the shoulder (not while sprinting or tucked)
        if clock > nextGlance, standing < 0.2, tuck < 0.2 {
            glance = 1.6
            glanceSide = rng.unit() < 0.5 ? -1 : 1
            nextGlance = clock + rng.range(14, 40)
        }
        glance = max(0, glance - dt)
    }

    /// The pose for the current style.
    public func pose() -> RiderPose {
        let g = geometry
        let st = Float(standing), tk = Float(tuck), tp = Float(tops) * (1 - tk) * (1 - st)
        // upper body: tuck pivots forward about the hips, standing about the hands
        let tuckRot = Rigid.rotation(-AvatarGeometry.clampPitch(tk * Self.tuckPitch), axis: Float3(0, 0, 1), pivot: g.hip)
        let standRot = Rigid.rotation(-st * Self.standPitch, axis: Float3(0, 0, 1), pivot: AvatarGeometry.hands)
        // sitting up a little on the tops
        let topsRot = Rigid.rotation(tp * 0.12, axis: Float3(0, 0, 1), pivot: g.hip)
        // the bike rocks under a standing rider; the rider counter-rocks so the shoulders stay level
        let phase = crankAngle
        let rock = Float(sin(phase)) * 0.13 * st
        let counter = Rigid.rotation(-rock * 0.8, axis: Float3(1, 0, 0), pivot: AvatarGeometry.hands)
        // a hint of shoulder rock when pushing hard seated
        let effort = Float(min(max(averagePower - 200, 0) / 300, 1)) * (1 - st)
        let seatedRock = Rigid.rotation(Float(sin(phase)) * 0.035 * effort, axis: Float3(1, 0, 0), pivot: g.hip)
        // out of the saddle the whole body also moves forward over the cranks
        let forward = Rigid.translation(Float3(0.12 * st, 0.0, 0))
        let torso = tuckRot.then(topsRot).then(standRot).then(forward).then(counter).then(seatedRock)

        // head: keep the eyes on the road whatever the torso does, and glance back now and then
        let neck = torso.act(g.neck)
        let bodyPitch = tk * Self.tuckPitch + st * Self.standPitch - tp * 0.12
        let lookUp = Rigid.rotation(bodyPitch * 0.75, axis: Float3(0, 0, 1), pivot: neck)
        let g01 = Float(min(glance, 1.6 - glance, 0.4) / 0.4)
        let turn = Rigid.rotation(glanceSide * 0.9 * max(0, g01), axis: Float3(0, 1, 0), pivot: neck)
        let head = torso.then(lookUp).then(turn)

        // legs follow the pedals from wherever the hips are
        let hip = torso.act(g.hip)
        var legs: [RiderPose.Leg] = []
        for side: Float in [-1, 1] {
            let sideHip = Float3(hip.x, hip.y, hip.z)
            let l = g.leg(crankAngle: crankAngle, side: side, hip: sideHip)
            let a = crankAngle + (side < 0 ? .pi : 0)
            // ankling: heel drops over the top, toes point down through the bottom of the stroke
            let pitch = AvatarGeometry.footPitch(angle: a)
            // knees tuck in on the descent
            var knee = l.knee
            knee.z = side * AvatarGeometry.legOffset * (0.94 - 0.2 * tk)
            legs.append(.init(side: side, hip: l.hip + Float3(0, 0, hip.z), knee: knee, ankle: l.ankle, footPitch: pitch))
        }

        // arms: shoulders ride on the torso, hands stay on the bars (hoods / tops / drops)
        var arms: [RiderPose.Arm] = []
        for side: Float in [-1, 1] {
            let shoulder = torso.act(g.shoulder + Float3(0, 0, side * g.shoulderHalfWidth))
            let hoods = AvatarGeometry.hands + Float3(0, 0, side * AvatarGeometry.handHalfWidth)
            let drops = AvatarGeometry.drops + Float3(0, 0, side * AvatarGeometry.handHalfWidth * 0.97)
            let topsP = AvatarGeometry.tops + Float3(0, 0, side * 0.13)
            var hand = hoods + (drops - hoods) * tk
            hand = hand + (topsP - hand) * tp
            let elbow = g.elbow(shoulder: shoulder, hand: hand, side: side, tuck: tk)
            arms.append(.init(side: side, shoulder: shoulder, elbow: elbow, hand: hand, handPitch: 0.6 * tk))
        }
        return RiderPose(torso: torso, head: head, legs: legs, arms: arms, bikeRoll: rock, crankAngle: crankAngle)
    }
}

extension AvatarGeometry {
    static func clampPitch(_ p: Float) -> Float { min(max(p, -0.5), 0.5) }

    /// Elbow for a two-bone arm: bends out to the side and back/down, more in a tuck.
    public func elbow(shoulder: Float3, hand: Float3, side: Float, tuck: Float = 0) -> Float3 {
        let d = hand - shoulder
        let raw = (d * d).sum().squareRoot()
        let u = upperArmLength, l = forearmLength
        let dist = min(max(raw, abs(u - l) + 1e-4), u + l - 1e-4)
        let dir = raw > 1e-6 ? d / raw : Float3(1, 0, 0)
        let a = (u * u - l * l + dist * dist) / (2 * dist)
        let h = max(u * u - a * a, 0).squareRoot()
        // pole: elbows point out and back-down
        let pole = Mesh.normalize(Float3(-0.45, -0.7, side * (0.38 + 0.2 * tuck)))
        var perp = pole - dir * (pole * dir).sum()
        let pl = (perp * perp).sum().squareRoot()
        perp = pl > 1e-5 ? perp / pl : Float3(0, -1, 0)
        return shoulder + dir * a + perp * h
    }
}
