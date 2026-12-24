import Foundation

/// Life in the world: birds circling and crossing the sky, an eagle over the fells,
/// deer and hares in the fields, a moose at the forest edge, a deer that dashes over
/// the road in front of you, hot-air balloons drifting high up and sailboats on the water.
///
/// Everything here is deterministic: a route and its terrain always give the same
/// animals in the same places, and `pose(at:)` is a pure function of time, so the
/// renderer only places entities and swings their limbs.
public struct WildlifeActor: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable, CaseIterable {
        case gull, crow, eagle, deer, moose, hare, balloon, sailboat
        /// A deer that runs across the road when you get close (see `crossingPose`).
        case crossingDeer
        /// Someone at the roadside cheering at a summit, sprint line or the finish.
        case spectator

        /// Limbs the renderer swings: wings (rolled about the body's long axis) or legs (pitched).
        public var limbs: Limbs {
            switch self {
            case .gull, .crow, .eagle: return .wings
            case .deer, .moose, .crossingDeer: return .legs
            case .spectator: return .arms
            case .hare, .balloon, .sailboat: return .none
            }
        }
    }

    public enum Limbs: Sendable, Equatable { case none, wings, legs, arms }

    public enum Motion: Sendable, Equatable {
        /// Flying round a circle (centre, radius, height above sea level, speed m/s, clockwise).
        case circle(center: Vec2, radius: Double, altitude: Double, speed: Double, clockwise: Bool)
        /// Flying a long straight line through `through`, back and forth out of sight.
        case line(through: Vec2, direction: Vec2, halfLength: Double, altitude: Double, speed: Double)
        /// Walking/running between two spots, pausing (grazing) at each end.
        case shuttle(a: Vec2, b: Vec2, speed: Double, pause: Double)
        /// Bobbing slowly round a huge circle (balloons) or sailing a small one (boats).
        case drift(center: Vec2, radius: Double, altitude: Double, speed: Double, bob: Double)
        /// Runs from `from` to `to` (both off the road, either side of it) when triggered.
        case crossing(from: Vec2, to: Vec2, speed: Double, routeDistance: Double)
        /// Standing at the roadside facing `facing` (radians), jumping and waving.
        case cheer(at: Vec2, facing: Double)
    }

    public var kind: Kind
    public var motion: Motion
    /// Time offset so members of a flock or herd don't move in lockstep.
    public var phase: Double
    /// Size multiplier (a little variation between individuals).
    public var scale: Float
    /// Colour variant for balloons and sails.
    public var variant: Int
}

/// Where an actor is and how its limbs move at one instant.
public struct WildlifePose: Sendable, Equatable {
    public var position: Float3
    /// Facing (radians about +Y; 0 = +Z, matching the meshes).
    public var yaw: Float
    /// Banking (birds in a turn, boats heeling).
    public var roll: Float
    /// Nose up/down (a hare's hop, a grazing deer's head-down stance).
    public var pitch: Float
    /// Limb cycle in radians: wings or legs swing with sin(limbPhase).
    public var limbPhase: Float
    /// 0 = still (gliding, grazing) … 1 = full flapping/galloping.
    public var limbAmount: Float
    public var visible: Bool
}

extension WildlifeActor {
    /// The pose at `t` seconds into the ride. `ground` gives terrain height at (x, z).
    public func pose(at t: Double, ground: (Double, Double) -> Double) -> WildlifePose {
        let t = t + phase
        switch motion {
        case let .circle(c, r, alt, v, cw):
            let w = v / r * (cw ? -1 : 1)
            let a = t * w
            let p = c + Vec2(cos(a), sin(a)) * r
            let tangent = Vec2(-sin(a), cos(a)) * (cw ? -1 : 1)
            let flap = flapping(t)
            let y = alt + sin(t * 0.4) * 3
            return WildlifePose(position: Float3(Float(p.x), Float(y), Float(p.y)), yaw: Float(atan2(tangent.x, tangent.y)),
                                roll: Float(cw ? 0.32 : -0.32), pitch: 0, limbPhase: Float(t * flapRate * 2 * .pi),
                                limbAmount: flap, visible: true)
        case let .line(through, dir, half, alt, v):
            // back and forth along the line; it turns round far out of sight
            let period = 4 * half / v
            let u = (t / period).truncatingRemainder(dividingBy: 1)
            let s = u < 0.5 ? (-half + u * 2 * 2 * half) : (half - (u - 0.5) * 2 * 2 * half)
            let d = u < 0.5 ? dir : -dir
            let p = through + dir * s
            return WildlifePose(position: Float3(Float(p.x), Float(alt + sin(t * 0.3) * 4), Float(p.y)),
                                yaw: Float(atan2(d.x, d.y)), roll: 0, pitch: 0,
                                limbPhase: Float(t * flapRate * 2 * .pi), limbAmount: flapping(t), visible: true)
        case let .shuttle(a, b, v, pause):
            let run = (b - a).length / v
            let cycle = 2 * (run + pause)
            let u = t.truncatingRemainder(dividingBy: cycle)
            var p: Vec2, dir: Vec2, moving: Bool
            if u < pause { p = a; dir = (b - a).normalized; moving = false }
            else if u < pause + run { p = a + (b - a) * ((u - pause) / run); dir = (b - a).normalized; moving = true }
            else if u < 2 * pause + run { p = b; dir = (a - b).normalized; moving = false }
            else { p = b + (a - b) * ((u - 2 * pause - run) / run); dir = (a - b).normalized; moving = true }
            return onGround(p, dir: dir, moving: moving, t: t, ground: ground)
        case let .drift(c, r, alt, v, bob):
            let a = t * v / r
            let p = c + Vec2(cos(a), sin(a)) * r
            let tangent = Vec2(-sin(a), cos(a))
            let boat = kind == .sailboat
            let y = boat ? alt : alt + sin(t * 2 * .pi / 40) * bob
            return WildlifePose(position: Float3(Float(p.x), Float(y), Float(p.y)),
                                yaw: boat ? Float(atan2(tangent.x, tangent.y)) : Float(t * 0.01),
                                roll: boat ? Float(0.14 + sin(t * 0.7) * 0.05) : 0,
                                pitch: boat ? Float(sin(t * 0.9) * 0.03) : 0,
                                limbPhase: 0, limbAmount: 0, visible: true)
        case let .cheer(at, facing):
            // bursts of jumping now and then; arms wave all the time
            let burst = sin(t * 0.45) > 0.3
            let hop = burst ? max(0, sin(t * 9)) * 0.22 : 0
            let sway = sin(t * 1.3) * 0.12
            return WildlifePose(position: Float3(Float(at.x), Float(ground(at.x, at.y) + hop), Float(at.y)),
                                yaw: Float(facing + sway), roll: 0, pitch: 0,
                                limbPhase: Float(t * (burst ? 7.5 : 4.5)), limbAmount: 1, visible: true)
        case .crossing:
            // hidden until triggered; see crossingPose
            return WildlifePose(position: .zero, yaw: 0, roll: 0, pitch: 0, limbPhase: 0, limbAmount: 0, visible: false)
        }
    }

    /// The crossing deer `elapsed` seconds after it started running.
    public func crossingPose(elapsed: Double, ground: (Double, Double) -> Double) -> WildlifePose {
        guard case let .crossing(from, to, v, _) = motion else { return pose(at: elapsed, ground: ground) }
        let run = (to - from).length / v
        guard elapsed >= 0, elapsed <= run else {
            return WildlifePose(position: .zero, yaw: 0, roll: 0, pitch: 0, limbPhase: 0, limbAmount: 0, visible: false)
        }
        let p = from + (to - from) * (elapsed / run)
        return onGround(p, dir: (to - from).normalized, moving: true, t: elapsed, ground: ground)
    }

    /// Seconds the crossing takes, and the route distance it crosses at.
    public var crossing: (seconds: Double, routeDistance: Double)? {
        guard case let .crossing(from, to, v, d) = motion else { return nil }
        return ((to - from).length / v, d)
    }

    private var flapRate: Double {
        switch kind {
        case .crow: return 3.2
        case .gull: return 2.4
        default: return 1.2
        }
    }

    /// Birds flap for a while, then glide; the eagle only soars.
    private func flapping(_ t: Double) -> Float {
        if kind == .eagle { return 0.08 }
        let s = sin(t * 0.55 + phase * 1.7)
        return Float(Interp.clamp(0.5 + s * 1.6, 0, 1))
    }

    private func onGround(_ p: Vec2, dir: Vec2, moving: Bool, t: Double, ground: (Double, Double) -> Double) -> WildlifePose {
        let h = ground(p.x, p.y)
        var y = h
        var pitch = 0.0
        let rate: Double
        switch kind {
        case .hare: rate = 2.6
        case .moose: rate = 1.3
        default: rate = 2.1
        }
        let cycle = t * rate * 2 * .pi
        if moving {
            if kind == .hare {
                // hops: up and down, nose up on take-off and down on landing
                y += abs(sin(cycle / 2)) * 0.45
                pitch = cos(cycle / 2) * 0.35
            } else {
                y += abs(sin(cycle)) * (kind == .moose ? 0.12 : 0.22)
                pitch = sin(cycle) * 0.06
            }
        } else if kind != .hare {
            pitch = 0.22 // head down, grazing
        }
        return WildlifePose(position: Float3(Float(p.x), Float(y), Float(p.y)), yaw: Float(atan2(dir.x, dir.y)),
                            roll: 0, pitch: Float(pitch), limbPhase: Float(cycle), limbAmount: moving ? 1 : 0, visible: true)
    }
}

public enum Wildlife {
    /// Chooses the animals, balloons and boats for a route.
    /// - Parameters:
    ///   - daylight: false at night (no balloons, birds or boats; animals still graze).
    ///   - calm: false in rain, snow and fog (no balloons or boats; fewer birds).
    public static func plan(route: Route, terrain: Terrain, season: Season, daylight: Bool, calm: Bool) -> [WildlifeActor] {
        var rng = SeededRandom(seed: route.seed &+ 0xB1_2D5)
        var out: [WildlifeActor] = []
        let water = terrain.waterLevel

        func dry(_ p: Vec2, margin: Double = 1.5) -> Bool {
            guard terrain.contains(x: p.x, z: p.y) else { return false }
            if let w = water { return terrain.height(x: p.x, z: p.y) > w + margin }
            return true
        }
        func offRoad(_ p: Vec2, _ clearance: Double) -> Bool { terrain.roadDistance(x: p.x, z: p.y) > clearance }
        /// A straight path whose every point is dry and well off the road.
        func clearPath(_ a: Vec2, _ b: Vec2, clearance: Double) -> Bool {
            for k in 0...10 {
                let p = a + (b - a) * (Double(k) / 10)
                guard dry(p), offRoad(p, clearance) else { return false }
            }
            return true
        }
        func spot(nearRoute d: Double, minOffset: Double, maxOffset: Double) -> Vec2 {
            let s = route.sample(at: d)
            let right = Vec2(-s.heading.y, s.heading.x)
            return s.position.xz + right * ((rng.unit() < 0.5 ? -1 : 1) * rng.range(minOffset, maxOffset))
        }
        let coastal = route.theme == .coast || route.theme == .lake
        let tall = route.theme == .mountain

        // Birds: flocks circling over fields and flocks flying across the road.
        if daylight {
            let flocks = calm ? max(3, Int(route.length / 3500)) : 2
            for f in 0..<min(flocks, 7) {
                let d = (Double(f) + rng.unit()) * route.length / Double(flocks)
                let s = route.sample(at: d)
                let kind: WildlifeActor.Kind = coastal ? (rng.unit() < 0.75 ? .gull : .crow) : .crow
                let members = Int(rng.range(4, 9))
                let alt = s.position.y + rng.range(28, 55)
                if f % 2 == 0 {
                    let c = spot(nearRoute: d, minOffset: 40, maxOffset: 180)
                    let r = rng.range(55, 110), cw = rng.unit() < 0.5
                    for k in 0..<members {
                        out.append(WildlifeActor(kind: kind, motion: .circle(center: c, radius: r + rng.range(-8, 8), altitude: alt + rng.range(-4, 4),
                                                                              speed: 11, clockwise: cw),
                                                 phase: Double(k) * 0.55 + rng.unit() * 0.2, scale: Float(rng.range(0.9, 1.1)), variant: 0))
                    }
                } else {
                    // across the road, in a loose V
                    let along = s.heading
                    let a = rng.range(0.6, 1.2)
                    let dir = (Vec2(-along.y, along.x) * cos(a) + along * sin(a)).normalized
                    let side = Vec2(-dir.y, dir.x)
                    let start = rng.unit() * 400
                    for k in 0..<members {
                        let row = Double((k + 1) / 2), lr: Double = k % 2 == 0 ? 1 : -1
                        let through = s.position.xz + side * (row * 3.2 * lr) - dir * (row * 2.6)
                        out.append(WildlifeActor(kind: kind, motion: .line(through: through, direction: dir, halfLength: 1400, altitude: alt,
                                                                            speed: 13),
                                                 phase: start, scale: Float(rng.range(0.9, 1.1)), variant: 0))
                    }
                }
            }
            // an eagle soaring high over the mountains
            if tall {
                for k in 0..<2 {
                    let d = (Double(k) + 0.5) * route.length / 2
                    let c = spot(nearRoute: d, minOffset: 60, maxOffset: 250)
                    out.append(WildlifeActor(kind: .eagle, motion: .circle(center: c, radius: rng.range(120, 200),
                                                                            altitude: route.sample(at: d).position.y + rng.range(90, 150),
                                                                            speed: 9, clockwise: k == 0),
                                             phase: rng.unit() * 100, scale: 1, variant: 0))
                }
            }
        }

        // Deer and hares in the fields, grazing and now and then running across them.
        for c in terrain.clearings where c.kind == .farmland {
            for _ in 0..<3 {
                let hare = season != .winter && rng.unit() < 0.35
                let a = c.center + Vec2(cos(rng.range(0, 2 * .pi)), sin(rng.range(0, 2 * .pi))) * (c.radius * rng.range(0.1, 0.5))
                let heading = rng.range(0, 2 * .pi)
                let b = a + Vec2(cos(heading), sin(heading)) * (hare ? rng.range(12, 22) : rng.range(45, 80))
                guard clearPath(a, b, clearance: hare ? 18 : 28) else { continue }
                let herd = hare ? 1 : Int(rng.range(1, 3.99))
                for k in 0..<herd {
                    let off = Vec2(rng.range(-4, 4), rng.range(-4, 4)) * Double(k)
                    out.append(WildlifeActor(kind: hare ? .hare : .deer,
                                             motion: .shuttle(a: a + off, b: b + off, speed: hare ? 4.5 : 9, pause: rng.range(8, 16)),
                                             phase: rng.unit() * 30 + Double(k) * 0.4, scale: Float(rng.range(0.9, 1.08)), variant: 0))
                }
                break
            }
        }

        // A moose at the forest edge, walking slowly (forest and mountain worlds).
        if route.theme == .forest || route.theme == .mountain {
            let count = max(1, Int(route.length / 6000))
            for k in 0..<count {
                for _ in 0..<12 {
                    let d = (Double(k) + rng.unit()) * route.length / Double(count)
                    let a = spot(nearRoute: d, minOffset: 45, maxOffset: 90)
                    let s = route.sample(at: d)
                    let b = a + s.heading * rng.range(30, 50)
                    if let tl = terrain.style.treeLine, terrain.height(x: a.x, z: a.y) > tl { continue }
                    guard clearPath(a, b, clearance: 35) else { continue }
                    out.append(WildlifeActor(kind: .moose, motion: .shuttle(a: a, b: b, speed: 1.6, pause: rng.range(10, 20)),
                                             phase: rng.unit() * 40, scale: Float(rng.range(0.95, 1.05)), variant: 0))
                    break
                }
            }
        }

        // Deer that dash over the road ahead of you, well away from villages and finish lines.
        let crossings = route.length > 9000 ? 2 : 1
        for k in 0..<crossings {
            for _ in 0..<20 {
                let d = (Double(k) + 0.25 + rng.unit() * 0.5) * route.length / Double(crossings)
                guard !terrain.clearings.contains(where: { $0.kind == .village && abs($0.routeDistance - d) < $0.radius + 100 }),
                      !route.segments.contains(where: { abs($0.endDistance - d) < 150 }) else { continue }
                let s = route.sample(at: d)
                let right = Vec2(-s.heading.y, s.heading.x)
                let lean = s.heading * rng.range(-8, 8)
                let sign: Double = rng.unit() < 0.5 ? 1 : -1
                let from = s.position.xz + right * (32 * sign) - lean, to = s.position.xz - right * (32 * sign) + lean
                guard dry(from), dry(to), dry(s.position.xz) else { continue }
                // the deer must not cross any other part of the road on its way
                let others = stride(from: 0.0, through: 1, by: 0.1).allSatisfy { f in
                    let p = from + (to - from) * f
                    return abs(f - 0.5) < 0.2 || terrain.roadDistance(x: p.x, z: p.y) > 6
                }
                guard others else { continue }
                out.append(WildlifeActor(kind: .crossingDeer, motion: .crossing(from: from, to: to, speed: 9, routeDistance: d),
                                         phase: 0, scale: 1, variant: 0))
                break
            }
        }

        // Hot-air balloons drifting high above, on calm days.
        if daylight && calm && season != .winter {
            let count = route.length > 12_000 ? 3 : 2
            for k in 0..<count {
                let d = (Double(k) + rng.unit()) * route.length / Double(count)
                let c = spot(nearRoute: d, minOffset: 200, maxOffset: 700)
                out.append(WildlifeActor(kind: .balloon, motion: .drift(center: c, radius: rng.range(400, 900),
                                                                         altitude: route.sample(at: d).position.y + rng.range(110, 240),
                                                                         speed: rng.range(1.2, 2.2), bob: rng.range(5, 10)),
                                         phase: rng.unit() * 2000, scale: Float(rng.range(0.9, 1.15)), variant: k))
            }
        }

        // Sailboats on open water.
        if let w = water, daylight, calm, !season.hasIce {
            var boats = 0
            for _ in 0..<400 where boats < 3 {
                let d = rng.unit() * route.length
                let c = spot(nearRoute: d, minOffset: 120, maxOffset: 600)
                let r = rng.range(50, 110)
                let open = stride(from: 0.0, to: 2 * .pi, by: .pi / 8).allSatisfy { a in
                    let p = c + Vec2(cos(a), sin(a)) * (r + 15)
                    return terrain.contains(x: p.x, z: p.y) && terrain.height(x: p.x, z: p.y) < w - 1.5
                }
                guard open else { continue }
                // not on top of another boat
                guard !out.contains(where: {
                    if case let .drift(c2, _, _, _, _) = $0.motion, $0.kind == .sailboat { return (c2 - c).length < 260 }
                    return false
                }) else { continue }
                out.append(WildlifeActor(kind: .sailboat, motion: .drift(center: c, radius: r, altitude: w, speed: rng.range(2.5, 4), bob: 0),
                                         phase: rng.unit() * 200, scale: 1, variant: boats))
                boats += 1
            }
        }
        out += spectators(route: route, terrain: terrain, rng: &rng)
        return out
    }

    /// A place where fans gather: the route distance of the line and how big the crowd is.
    public struct CrowdSpot: Equatable, Sendable {
        public var distance: Double
        /// Number of fans.
        public var size: Int
        /// How far before the line the crowd spreads (metres).
        public var spread: Double
    }

    /// Crowds at the start/finish, the top of every climb and every sprint line.
    public static func crowdSpots(route: Route) -> [CrowdSpot] {
        var spots = [CrowdSpot(distance: route.isLoop ? 0 : route.length - 1, size: 26, spread: 45)]
        if let f = route.finishDistance, abs(f - spots[0].distance) > 50 { spots.append(CrowdSpot(distance: f, size: 26, spread: 45)) }
        for seg in route.segments {
            spots.append(seg.kind == .climb ? CrowdSpot(distance: seg.endDistance, size: 24, spread: 80)
                                            : CrowdSpot(distance: seg.endDistance, size: 12, spread: 35))
        }
        return spots
    }

    /// How loud the crowd is at a route distance: 0 (nobody near) to 1 (in the middle of a big crowd).
    /// Rises over the last ~120 m before a crowd and fades out ~40 m after it.
    public static func crowdLevel(at distance: Double, spots: [CrowdSpot], route: Route) -> Double {
        var level = 0.0
        for s in spots {
            var d = distance - s.distance // < 0 before the line
            if route.isLoop {
                d = d.truncatingRemainder(dividingBy: route.length)
                if d > route.length / 2 { d -= route.length }
                if d < -route.length / 2 { d += route.length }
            }
            let near: Double
            if d < -s.spread - 120 || d > 60 { continue }
            if d < -s.spread { near = 1 - (-s.spread - d) / 120 } // approaching
            else if d <= 10 { near = 1 } // inside the crowd
            else { near = 1 - (d - 10) / 50 } // past it
            level = max(level, near * min(1, Double(s.size) / 24))
        }
        return max(0, min(1, level))
    }

    /// Fans along the road at each crowd spot, in two loose rows on both sides.
    static func spectators(route: Route, terrain: Terrain, rng: inout SeededRandom) -> [WildlifeActor] {
        var out: [WildlifeActor] = []
        for spot in crowdSpots(route: route) {
            for k in 0..<spot.size {
                // denser close to the line
                let along = -spot.spread * pow(rng.unit(), 1.6) + rng.range(-2, 12)
                let s = route.sample(at: spot.distance + along)
                let right = Vec2(-s.heading.y, s.heading.x)
                let side: Double = k % 2 == 0 ? 1 : -1
                let back = k % 3 == 2 ? rng.range(3.4, 4.8) : rng.range(1.5, 2.9) // second row
                let p = s.position.xz + right * (side * (Terrain.roadHalfWidth + back))
                guard terrain.contains(x: p.x, z: p.y) else { continue }
                if let w = terrain.waterLevel, terrain.height(x: p.x, z: p.y) < w + 0.5 { continue }
                // not on another leg of the road (hairpins)
                guard terrain.roadDistance(x: p.x, z: p.y, route: route) > Terrain.roadHalfWidth + 1.2 else { continue }
                // face the road (and a bit towards the riders coming up it)
                let toRoad = (s.position.xz - p).normalized - s.heading * 0.6
                out.append(WildlifeActor(kind: .spectator, motion: .cheer(at: p, facing: atan2(toRoad.x, toRoad.y)),
                                         phase: rng.unit() * 20, scale: Float(rng.range(0.92, 1.08)), variant: Int(rng.range(0, 64))))
            }
        }
        return out
    }
}

// MARK: - Meshes

/// Meshes for the wildlife. Each faces +Z with its feet (or keel, or basket) at y = 0.
/// Limb meshes have their joint at the origin.
public enum WildlifeMeshes {
    /// Body of a bird; wings are separate (`wing`) so they can flap.
    public static func birdBody(_ kind: WildlifeActor.Kind) -> Mesh {
        var m = Mesh()
        let (body, head, beak) = birdColors(kind)
        let s: Float = kind == .eagle ? 2.0 : 1
        Primitives.blob(into: &m, center: Float3(0, 0, 0), radius: Float3(0.09, 0.08, 0.24) * s, color: body)
        Primitives.blob(into: &m, center: Float3(0, 0.03, 0.22) * s, radius: Float3(0.065, 0.065, 0.07) * s, color: head)
        m.addTriangle(Float3(-0.018, 0.03, 0.28) * s, Float3(0.018, 0.03, 0.28) * s, Float3(0, 0.02, 0.36) * s, color: beak)
        // tail fan
        m.addDoubleTriangle(Float3(0, 0, -0.18) * s, Float3(-0.08, 0, -0.36) * s, Float3(0.08, 0, -0.36) * s, color: body)
        return m
    }

    /// One wing, root at the origin, reaching out along +X.
    public static func wing(_ kind: WildlifeActor.Kind) -> Mesh {
        var m = Mesh()
        let (_, _, _) = birdColors(kind)
        let span: Float, chord: Float
        let base: Float3, tip: Float3
        switch kind {
        case .gull: span = 0.7; chord = 0.2; base = Float3(0.80, 0.82, 0.85); tip = Float3(0.12, 0.12, 0.13)
        case .eagle: span = 1.15; chord = 0.42; base = Float3(0.30, 0.21, 0.13); tip = Float3(0.14, 0.10, 0.07)
        default: span = 0.48; chord = 0.18; base = Float3(0.10, 0.10, 0.12); tip = Float3(0.06, 0.06, 0.07)
        }
        m.addDoubleTriangle(Float3(0, 0, chord / 2), Float3(0, 0, -chord / 2), Float3(span, 0, -chord * 0.15), color: base, tipColor: tip)
        m.addDoubleTriangle(Float3(0, 0, chord / 2), Float3(span, 0, -chord * 0.15), Float3(span * 0.6, 0, chord * 0.35), color: base, tipColor: tip)
        return m
    }

    private static func birdColors(_ kind: WildlifeActor.Kind) -> (Float3, Float3, Float3) {
        switch kind {
        case .gull: return (Float3(0.94, 0.94, 0.95), Float3(0.96, 0.96, 0.97), Float3(0.95, 0.75, 0.2))
        case .eagle: return (Float3(0.33, 0.23, 0.14), Float3(0.85, 0.82, 0.74), Float3(0.9, 0.75, 0.2))
        default: return (Float3(0.09, 0.09, 0.11), Float3(0.07, 0.07, 0.08), Float3(0.12, 0.12, 0.12))
        }
    }

    /// Hip/shoulder joints for the four legs (x, y, z), for deer and moose.
    public static func legJoints(_ kind: WildlifeActor.Kind) -> [Float3] {
        if kind == .moose { return [Float3(-0.24, 1.35, 0.62), Float3(0.24, 1.35, 0.62), Float3(-0.24, 1.35, -0.62), Float3(0.24, 1.35, -0.62)] }
        return [Float3(-0.12, 0.78, 0.34), Float3(0.12, 0.78, 0.34), Float3(-0.12, 0.78, -0.34), Float3(0.12, 0.78, -0.34)]
    }

    /// One leg hanging down from its joint at the origin.
    public static func leg(_ kind: WildlifeActor.Kind) -> Mesh {
        var m = Mesh()
        let moose = kind == .moose
        let len: Float = moose ? 1.38 : 0.8, r: Float = moose ? 0.075 : 0.04
        let c = moose ? Float3(0.25, 0.20, 0.16) : Float3(0.45, 0.30, 0.18)
        Primitives.tube(into: &m, from: Float3(0, 0.05, 0), to: Float3(0, -len * 0.55, 0.02), radius: r * 1.3, sides: 5, color: c)
        Primitives.tube(into: &m, from: Float3(0, -len * 0.55, 0.02), to: Float3(0, -len, 0), radius: r * 0.8, sides: 5, color: c * 0.8)
        return m
    }

    /// Deer (rådjur) or moose body, head and neck, without legs.
    public static func quadrupedBody(_ kind: WildlifeActor.Kind) -> Mesh {
        var m = Mesh()
        if kind == .moose {
            let fur = Float3(0.22, 0.16, 0.11), dark = Float3(0.14, 0.11, 0.08), antler = Float3(0.72, 0.64, 0.50)
            Primitives.blob(into: &m, center: Float3(0, 1.55, 0), radius: Float3(0.38, 0.42, 0.9), color: fur, jitter: 0.06, seed: 3)
            Primitives.blob(into: &m, center: Float3(0, 1.85, 0.45), radius: Float3(0.34, 0.3, 0.4), color: dark, jitter: 0.05, seed: 4) // hump
            Primitives.tube(into: &m, from: Float3(0, 1.8, 0.8), to: Float3(0, 1.75, 1.2), radius: 0.2, sides: 6, color: fur)
            Primitives.blob(into: &m, center: Float3(0, 1.62, 1.42), radius: Float3(0.16, 0.2, 0.36), color: dark) // long nose
            Primitives.blob(into: &m, center: Float3(0, 1.38, 1.3), radius: Float3(0.06, 0.12, 0.06), color: dark) // bell
            for x in [Float(-1), 1] {
                Primitives.tube(into: &m, from: Float3(x * 0.1, 1.9, 1.28), to: Float3(x * 0.38, 2.05, 1.25), radius: 0.04, sides: 4, color: antler)
                Primitives.blob(into: &m, center: Float3(x * 0.55, 2.12, 1.2), radius: Float3(0.24, 0.05, 0.18), color: antler, seed: 9)
            }
        } else {
            let fur = Float3(0.52, 0.34, 0.20), belly = Float3(0.82, 0.74, 0.62), dark = Float3(0.20, 0.14, 0.10)
            Primitives.blob(into: &m, center: Float3(0, 0.92, 0), radius: Float3(0.17, 0.2, 0.46), color: fur, jitter: 0.05, seed: 5)
            Primitives.blob(into: &m, center: Float3(0, 0.84, -0.42), radius: Float3(0.1, 0.1, 0.06), color: belly) // white rump
            Primitives.tube(into: &m, from: Float3(0, 1.0, 0.36), to: Float3(0, 1.32, 0.52), radius: 0.07, sides: 6, color: fur)
            Primitives.blob(into: &m, center: Float3(0, 1.36, 0.62), radius: Float3(0.07, 0.08, 0.14), color: fur)
            Primitives.blob(into: &m, center: Float3(0, 1.33, 0.75), radius: Float3(0.03, 0.03, 0.03), color: dark)
            for x in [Float(-1), 1] {
                m.addDoubleTriangle(Float3(x * 0.04, 1.42, 0.56), Float3(x * 0.06, 1.42, 0.62), Float3(x * 0.16, 1.55, 0.55), color: fur)
            }
        }
        return m
    }

    /// Shoulder joints for a spectator's arms.
    public static let shoulders = [Float3(-0.21, 1.42, 0), Float3(0.21, 1.42, 0)]

    private static let shirts: [Float3] = [
        Float3(0.90, 0.20, 0.15), Float3(0.15, 0.40, 0.85), Float3(0.98, 0.80, 0.15), Float3(0.20, 0.65, 0.35),
        Float3(0.95, 0.55, 0.15), Float3(0.92, 0.92, 0.90), Float3(0.55, 0.25, 0.65), Float3(0.12, 0.12, 0.14),
    ]
    private static let skins: [Float3] = [Float3(0.93, 0.76, 0.64), Float3(0.80, 0.60, 0.46), Float3(0.55, 0.38, 0.27), Float3(0.98, 0.84, 0.74)]

    /// A spectator without arms: legs, torso in a bright shirt, head, sometimes a cap or a flag.
    public static func spectator(variant v: Int) -> Mesh {
        var m = Mesh()
        let shirt = shirts[v % shirts.count], skin = skins[(v / 8) % skins.count]
        let trousers = [Float3(0.15, 0.18, 0.28), Float3(0.25, 0.22, 0.2), Float3(0.1, 0.1, 0.1)][(v / 3) % 3]
        for x in [Float(-0.09), 0.09] {
            Primitives.tube(into: &m, from: Float3(x, 0.02, 0), to: Float3(x, 0.88, 0), radius: 0.075, sides: 5, color: trousers)
            Primitives.box(into: &m, min: Float3(x - 0.06, 0, -0.05), max: Float3(x + 0.06, 0.07, 0.14), color: Float3(0.1, 0.1, 0.1))
        }
        Primitives.blob(into: &m, center: Float3(0, 1.18, 0), radius: Float3(0.21, 0.32, 0.13), color: shirt, jitter: 0.04, seed: UInt64(v))
        Primitives.blob(into: &m, center: Float3(0, 1.62, 0.01), radius: Float3(0.1, 0.12, 0.11), color: skin)
        if v % 3 == 0 {
            // cap
            Primitives.frustum(into: &m, center: Float3(0, 1.68, 0), bottomRadius: 0.11, topRadius: 0.08, height: 0.08, sides: 8,
                               color: shirts[(v + 3) % shirts.count], capTop: true)
            Primitives.box(into: &m, min: Float3(-0.08, 1.68, 0.08), max: Float3(0.08, 1.7, 0.2), color: shirts[(v + 3) % shirts.count])
        } else {
            Primitives.blob(into: &m, center: Float3(0, 1.69, -0.02), radius: Float3(0.105, 0.07, 0.11),
                            color: [Float3(0.25, 0.18, 0.1), Float3(0.85, 0.7, 0.4), Float3(0.1, 0.08, 0.07)][v % 3])
        }
        return m
    }

    /// An arm hanging from the shoulder at the origin; every fourth fan holds a little flag.
    public static func arm(variant v: Int, flag: Bool) -> Mesh {
        var m = Mesh()
        let shirt = shirts[v % shirts.count], skin = skins[(v / 8) % skins.count]
        Primitives.tube(into: &m, from: Float3(0, 0, 0), to: Float3(0, -0.3, 0), radius: 0.055, sides: 5, color: shirt)
        Primitives.tube(into: &m, from: Float3(0, -0.3, 0), to: Float3(0, -0.58, 0.02), radius: 0.045, sides: 5, color: skin)
        if flag {
            Primitives.tube(into: &m, from: Float3(0, -0.5, 0.03), to: Float3(0, -1.05, 0.03), radius: 0.012, sides: 3, color: Float3(0.8, 0.8, 0.8))
            let blue = Float3(0.0, 0.33, 0.62), yellow = Float3(1.0, 0.80, 0.0)
            m.addDoubleTriangle(Float3(0, -0.8, 0.03), Float3(0, -1.05, 0.03), Float3(0.34, -0.92, 0.03), color: v % 2 == 0 ? blue : yellow,
                                tipColor: v % 2 == 0 ? yellow : blue)
        }
        return m
    }

    /// Brown hare: crouched body, long ears.
    public static func hare() -> Mesh {
        var m = Mesh()
        let fur = Float3(0.50, 0.40, 0.29), white = Float3(0.92, 0.90, 0.86)
        Primitives.blob(into: &m, center: Float3(0, 0.2, 0), radius: Float3(0.12, 0.14, 0.24), color: fur, jitter: 0.06, seed: 7)
        Primitives.blob(into: &m, center: Float3(0, 0.32, 0.2), radius: Float3(0.07, 0.08, 0.09), color: fur)
        Primitives.blob(into: &m, center: Float3(0, 0.22, -0.24), radius: Float3(0.05, 0.05, 0.04), color: white)
        for x in [Float(-1), 1] {
            Primitives.tube(into: &m, from: Float3(x * 0.03, 0.37, 0.18), to: Float3(x * 0.05, 0.56, 0.1), radius: 0.022, sides: 4, color: fur)
        }
        return m
    }

    /// Hot-air balloon (~22 m tall): striped envelope, ropes, wicker basket and a burner flame.
    public static func balloon(variant: Int) -> Mesh {
        var m = Mesh()
        let palettes: [[Float3]] = [
            [Float3(0.92, 0.22, 0.18), Float3(0.98, 0.80, 0.20), Float3(0.95, 0.95, 0.92)],
            [Float3(0.15, 0.45, 0.85), Float3(0.98, 0.98, 0.96), Float3(0.95, 0.55, 0.15)],
            [Float3(0.20, 0.65, 0.40), Float3(0.98, 0.85, 0.30), Float3(0.75, 0.20, 0.45)],
        ]
        let colors = palettes[variant % palettes.count]
        // envelope: rings of a teardrop, gores coloured in turn
        let gores = 12, rings = 12
        func ring(_ i: Int) -> (y: Float, r: Float) {
            let u = Float(i) / Float(rings)       // 0 bottom … 1 top
            let y = 6 + u * 16
            let r: Float = u < 0.6 ? 1.6 + 7.4 * sin(u / 0.6 * .pi / 2) : 9 * cos((u - 0.6) / 0.4 * .pi / 2) + 0.01
            return (y, r)
        }
        for i in 0..<rings {
            let (y0, r0) = ring(i), (y1, r1) = ring(i + 1)
            for k in 0..<gores {
                let a0 = Float(k) / Float(gores) * 2 * .pi, a1 = Float(k + 1) / Float(gores) * 2 * .pi
                let c = colors[k % colors.count]
                m.addQuad(Float3(cos(a0) * r0, y0, -sin(a0) * r0), Float3(cos(a1) * r0, y0, -sin(a1) * r0),
                          Float3(cos(a1) * r1, y1, -sin(a1) * r1), Float3(cos(a0) * r1, y1, -sin(a0) * r1), color: c)
            }
        }
        // basket and ropes
        let wicker = Float3(0.45, 0.32, 0.18), rope = Float3(0.25, 0.22, 0.2)
        Primitives.box(into: &m, min: Float3(-0.75, 0, -0.75), max: Float3(0.75, 1.1, 0.75), color: wicker, bottom: true)
        for (x, z) in [(Float(-0.7), Float(-0.7)), (0.7, -0.7), (-0.7, 0.7), (0.7, 0.7)] {
            Primitives.tube(into: &m, from: Float3(x, 1.1, z), to: Float3(x * 2.2, 6, z * 2.2), radius: 0.03, sides: 3, color: rope)
        }
        m.with(.glow) { m in
            Primitives.blob(into: &m, center: Float3(0, 3.2, 0), radius: Float3(0.28, 0.5, 0.28), color: Float3(1.0, 0.62, 0.18))
        }
        return m
    }

    /// Small sailboat (~8 m mast) with a white main and jib.
    public static func sailboat(variant: Int) -> Mesh {
        var m = Mesh()
        let hulls = [Float3(0.92, 0.92, 0.90), Float3(0.12, 0.25, 0.45), Float3(0.62, 0.14, 0.12)]
        let hull = hulls[variant % hulls.count], deck = Float3(0.62, 0.48, 0.32), sail = Float3(0.97, 0.96, 0.93)
        // hull: tapered towards the bow
        let pts: [(Float, Float)] = [(0, 2.6), (0.7, 1.6), (0.95, 0), (0.85, -1.8), (0.6, -2.3)]
        for i in 0..<(pts.count - 1) {
            let (w0, z0) = pts[i], (w1, z1) = pts[i + 1]
            for s in [Float(-1), 1] {
                m.addQuad(Float3(s * w0, 0.6, z0), Float3(s * w1, 0.6, z1), Float3(s * w1 * 0.6, -0.3, z1), Float3(s * w0 * 0.6, -0.3, z0), color: hull)
            }
            m.addQuad(Float3(-w0, 0.6, z0), Float3(w0, 0.6, z0), Float3(w1, 0.6, z1), Float3(-w1, 0.6, z1), color: deck)
        }
        m.addQuad(Float3(-0.6, 0.6, -2.3), Float3(0.6, 0.6, -2.3), Float3(0.36, -0.3, -2.3), Float3(-0.36, -0.3, -2.3), color: hull)
        // mast, boom and sails
        Primitives.tube(into: &m, from: Float3(0, 0.6, 0.6), to: Float3(0, 8.6, 0.6), radius: 0.06, sides: 5, color: Float3(0.8, 0.8, 0.8))
        Primitives.tube(into: &m, from: Float3(0, 1.4, 0.6), to: Float3(0, 1.4, -2.1), radius: 0.05, sides: 4, color: Float3(0.8, 0.8, 0.8))
        m.addDoubleTriangle(Float3(0, 8.4, 0.55), Float3(0, 1.5, 0.55), Float3(0, 1.5, -2.05), color: sail)
        m.addDoubleTriangle(Float3(0, 7.6, 0.68), Float3(0, 0.8, 2.5), Float3(0, 0.9, 0.7), color: sail * 0.97)
        return m
    }
}
