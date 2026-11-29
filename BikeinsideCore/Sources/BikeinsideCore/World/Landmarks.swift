import Foundation

/// Something you can see from far away and ride towards: a church in a
/// village, wind turbines on a ridge, a lighthouse, a mast or a summit cairn.
public struct Landmark: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        case church, windTurbines, lighthouse, mast, summit, village, farmland
    }
    public var kind: Kind
    public var name: String
    public var position: Float3
    public var yaw: Float
    /// Where along the route you pass it (metres).
    public var routeDistance: Double
}

/// A wind-turbine rotor that the renderer spins (hub position, facing yaw).
public struct Rotor: Sendable, Equatable {
    public var hub: Float3
    public var yaw: Float
    /// Starting angle so the turbines don't turn in sync.
    public var phase: Float
}

enum LandmarkPlanner {
    /// Chooses clearings (fields, villages) and landmarks along a route.
    static func plan(route: Route, terrain: Terrain) -> (clearings: [Terrain.Clearing], landmarks: [Landmark]) {
        var rng = SeededRandom(seed: route.seed &+ 404)
        var clearings: [Terrain.Clearing] = []
        var landmarks: [Landmark] = []
        let water = terrain.waterLevel

        func dry(_ x: Double, _ z: Double, margin: Double = 1.5) -> Bool {
            guard terrain.contains(x: x, z: z) else { return false }
            if let w = water { return terrain.height(x: x, z: z) > w + margin }
            return true
        }

        // Open zones every ~1.6 km, alternating fields and villages (fewer above the tree line).
        let count = max(2, Int(route.length / 1600))
        let mountain = route.theme == .mountain
        for k in 0..<count {
            let d = (Double(k) + 0.3 + 0.4 * rng.unit()) * route.length / Double(count)
            let s = route.sample(at: d)
            if let tl = terrain.style.treeLine, s.position.y > tl - 20 { continue }
            let right = Vec2(-s.heading.y, s.heading.x)
            let side = rng.unit() < 0.5 ? -1.0 : 1.0
            let village = k % 2 == 1 && !mountain
            let center = s.position.xz + right * (side * (village ? 25 : 150))
            guard dry(center.x, center.y, margin: 3) else { continue }
            clearings.append(Terrain.Clearing(kind: village ? .village : .farmland, center: center,
                                              radius: village ? 150 : 240, angle: rng.range(0, .pi), routeDistance: d))
            if village {
                // the church stands a little back from the road, facing it
                let cp = s.position.xz + right * (side * 48) + s.heading * 20
                if dry(cp.x, cp.y, margin: 2) {
                    let toRoad = (s.position.xz - cp).normalized
                    landmarks.append(Landmark(kind: .church, name: "Kyrkan", position: ground(terrain, cp),
                                              yaw: Float(atan2(toRoad.x, toRoad.y)), routeDistance: d))
                }
            }
        }

        // Theme landmark, placed where it is seen from much of the route.
        switch route.theme {
        case .coast:
            // lighthouse on a dry point near the shore, well away from the road
            var best: (Vec2, Double, Double)?
            for _ in 0..<400 {
                let d = rng.unit() * route.length
                let s = route.sample(at: d)
                let right = Vec2(-s.heading.y, s.heading.x)
                let p = s.position.xz + right * ((rng.unit() < 0.5 ? -1 : 1) * rng.range(90, 420))
                guard terrain.contains(x: p.x, z: p.y), let w = water else { continue }
                let h = terrain.height(x: p.x, z: p.y)
                guard h > w + 1.5, h < w + 8, terrain.roadDistance(x: p.x, z: p.y) > 60 else { continue }
                let score = Double(terrain.roadDistance(x: p.x, z: p.y))
                if best == nil || score > best!.1 { best = (p, score, d) }
            }
            if let b = best {
                landmarks.append(Landmark(kind: .lighthouse, name: "Fyren", position: ground(terrain, b.0), yaw: 0, routeDistance: b.2))
            }
        case .mountain:
            // mast on the highest ground near the route
            var best: (Vec2, Double, Double)?
            for _ in 0..<500 {
                let d = rng.unit() * route.length
                let s = route.sample(at: d)
                let right = Vec2(-s.heading.y, s.heading.x)
                let p = s.position.xz + right * ((rng.unit() < 0.5 ? -1 : 1) * rng.range(120, 600))
                guard dry(p.x, p.y), terrain.roadDistance(x: p.x, z: p.y) > 80 else { continue }
                let h = terrain.height(x: p.x, z: p.y)
                if best == nil || h > best!.1 { best = (p, h, d) }
            }
            if let b = best {
                landmarks.append(Landmark(kind: .mast, name: "Masten", position: ground(terrain, b.0), yaw: 0, routeDistance: b.2))
            }
        case .forest, .lake:
            // a row of wind turbines on high ground beside a field
            if let field = clearings.first(where: { $0.kind == .farmland }) ?? clearings.first {
                var best: (Vec2, Double)?
                for _ in 0..<300 {
                    let a = rng.range(0, 2 * .pi), r = rng.range(250, 600)
                    let p = field.center + Vec2(cos(a), sin(a)) * r
                    guard dry(p.x, p.y, margin: 4), terrain.roadDistance(x: p.x, z: p.y) > 140 else { continue }
                    let h = terrain.height(x: p.x, z: p.y)
                    if best == nil || h > best!.1 { best = (p, h) }
                }
                if let b = best {
                    let s = route.sample(at: field.routeDistance)
                    let along = Vec2(-s.heading.y, s.heading.x) // line up across the view
                    let face = Float(rng.range(0, 2 * .pi))
                    for i in -1...1 {
                        let p = b.0 + along * (Double(i) * 140)
                        guard dry(p.x, p.y, margin: 4) else { continue }
                        landmarks.append(Landmark(kind: .windTurbines, name: "Vindkraftverken", position: ground(terrain, p) - Float3(0, 0.5, 0),
                                                  yaw: face, routeDistance: field.routeDistance))
                    }
                }
            }
        }

        // Summit markers at the top of every climb.
        for seg in route.segments where seg.kind == .climb {
            let s = route.sample(at: seg.endDistance)
            let right = Vec2(-s.heading.y, s.heading.x)
            let p = s.position.xz + right * (Terrain.roadHalfWidth + 3.5)
            landmarks.append(Landmark(kind: .summit, name: "Toppen: \(seg.name)", position: ground(terrain, p),
                                      yaw: Float(atan2(s.heading.x, s.heading.y)), routeDistance: seg.endDistance))
        }
        return (clearings, landmarks.sorted { $0.routeDistance < $1.routeDistance })
    }

    static func ground(_ t: Terrain, _ p: Vec2) -> Float3 {
        Float3(Float(p.x), Float(t.height(x: p.x, z: p.y)), Float(p.y))
    }
}

// MARK: - Meshes

public enum LandmarkMeshes {
    static let white = Float3(0.93, 0.92, 0.88)
    static let red = Float3(0.72, 0.12, 0.10)

    /// White country church with a tall tower and spire (~30 m).
    static func church() -> Mesh {
        var m = Mesh()
        let roof = Float3(0.20, 0.20, 0.22)
        // nave
        Primitives.box(into: &m, min: Float3(-4, -1, -9), max: Float3(4, 7, 7), color: white)
        m.addQuad(Float3(-4.6, 6.6, 7.4), Float3(0, 11, 7.4), Float3(0, 11, -9.4), Float3(-4.6, 6.6, -9.4), color: roof)
        m.addQuad(Float3(0, 11, 7.4), Float3(4.6, 6.6, 7.4), Float3(4.6, 6.6, -9.4), Float3(0, 11, -9.4), color: roof)
        m.addTriangle(Float3(-4, 7, 7), Float3(4, 7, 7), Float3(0, 11, 7), color: white)
        m.addTriangle(Float3(4, 7, -9), Float3(-4, 7, -9), Float3(0, 11, -9), color: white)
        // tower at the front (+Z faces the road)
        Primitives.box(into: &m, min: Float3(-2.4, -1, 7), max: Float3(2.4, 19, 11.8), color: white)
        Primitives.frustum(into: &m, center: Float3(0, 19, 9.4), bottomRadius: 3.2, topRadius: 0, height: 11, sides: 4, color: roof)
        Primitives.box(into: &m, min: Float3(-0.08, 30, 9.32), max: Float3(0.08, 32.4, 9.48), color: Float3(0.85, 0.7, 0.2))
        Primitives.box(into: &m, min: Float3(-0.7, 31.3, 9.32), max: Float3(0.7, 31.5, 9.48), color: Float3(0.85, 0.7, 0.2))
        // arched windows that glow at night, a door
        m.with(.glow) { m in
            for z in stride(from: Float(-6.5), through: 4.5, by: 3.6) {
                Primitives.box(into: &m, min: Float3(4, 2, z), max: Float3(4.08, 5, z + 1.2), color: Float3(0.18, 0.22, 0.30))
                Primitives.box(into: &m, min: Float3(-4.08, 2, z), max: Float3(-4, 5, z + 1.2), color: Float3(0.18, 0.22, 0.30))
            }
            Primitives.box(into: &m, min: Float3(-0.6, 13, 11.8), max: Float3(0.6, 15.5, 11.9), color: Float3(0.18, 0.22, 0.30))
        }
        Primitives.box(into: &m, min: Float3(-0.9, 0, 11.8), max: Float3(0.9, 3.2, 11.95), color: Float3(0.40, 0.24, 0.14))
        return m
    }

    /// Turbine tower with nacelle (the rotor is separate so it can spin).
    static func turbineTower() -> Mesh {
        var m = Mesh()
        Primitives.smoothTube(into: &m, from: Float3(0, -1, 0), to: Float3(0, 72, 0), radius: 2.1, endRadius: 1.2, sides: 12, color: white)
        Primitives.box(into: &m, min: Float3(-1.4, 71, -4), max: Float3(1.4, 74, 3.5), color: white)
        return m
    }

    /// Three blades and a hub, centred on the hub, turning about local +Z.
    public static func rotor() -> Mesh {
        var m = Mesh()
        Primitives.smoothSphere(into: &m, center: Float3(), radius: 1.1, scale: Float3(1, 1, 1.4), rings: 6, segments: 10, color: white)
        for k in 0..<3 {
            let a = Float(k) / 3 * 2 * .pi
            let dir = Float3(cos(a), sin(a), 0)
            let side = Float3(-sin(a), cos(a), 0)
            let root = dir * 1.0, tip = dir * 36
            // tapered flat blade, double-sided
            let w0: Float = 1.6, w1: Float = 0.35
            m.addDoubleTriangle(root - side * w0 * 0.3, root + side * w0, tip + side * w1, color: white)
            m.addDoubleTriangle(root - side * w0 * 0.3, tip + side * w1, tip - side * w1 * 0.3, color: white)
        }
        return m
    }

    /// Red and white striped lighthouse with a lantern room (~24 m).
    static func lighthouse() -> Mesh {
        var m = Mesh()
        let bands = 6
        for i in 0..<bands {
            let y0 = Float(i) * 3.4 - 1, h: Float = 3.4
            let r0 = 3.0 - Float(i) * 0.22, r1 = 3.0 - Float(i + 1) * 0.22
            Primitives.frustum(into: &m, center: Float3(0, y0, 0), bottomRadius: r0, topRadius: r1, height: h, sides: 14, color: i % 2 == 0 ? white : red)
        }
        let top = Float(bands) * 3.4 - 1
        Primitives.frustum(into: &m, center: Float3(0, top, 0), bottomRadius: 2.4, topRadius: 2.4, height: 0.3, sides: 14, color: Float3(0.15, 0.15, 0.16), capTop: true)
        m.with(.glow) { m in
            Primitives.frustum(into: &m, center: Float3(0, top + 0.3, 0), bottomRadius: 1.4, topRadius: 1.4, height: 2.2, sides: 10, color: Float3(0.85, 0.82, 0.6))
        }
        Primitives.frustum(into: &m, center: Float3(0, top + 2.5, 0), bottomRadius: 1.7, topRadius: 0, height: 1.8, sides: 10, color: red)
        return m
    }

    /// Tall red-and-white mast with a warning light (~60 m).
    static func mast() -> Mesh {
        var m = Mesh()
        for i in 0..<8 {
            let y0 = Float(i) * 7.5 - 1
            Primitives.frustum(into: &m, center: Float3(0, y0, 0), bottomRadius: 1.5 - Float(i) * 0.15, topRadius: 1.35 - Float(i) * 0.15,
                               height: 7.5, sides: 6, color: i % 2 == 0 ? red : white)
        }
        Primitives.box(into: &m, min: Float3(-3, -1, -3), max: Float3(3, 2.5, 3), color: Float3(0.55, 0.55, 0.56))
        m.with(.glow) { m in
            Primitives.blob(into: &m, center: Float3(0, 59.5, 0), radius: Float3(0.6, 0.6, 0.6), color: Float3(0.9, 0.15, 0.1))
        }
        return m
    }

    /// Stone cairn with two flags and a summit board beside the road.
    static func summit() -> Mesh {
        var m = Mesh()
        let stone = Float3(0.52, 0.50, 0.47)
        Primitives.blob(into: &m, center: Float3(0, 0.5, 0), radius: Float3(1.3, 0.8, 1.3), color: stone, jitter: 0.2, seed: 5)
        Primitives.blob(into: &m, center: Float3(0, 1.4, 0), radius: Float3(0.9, 0.6, 0.9), color: stone * 1.05, jitter: 0.2, seed: 6)
        Primitives.blob(into: &m, center: Float3(0, 2.1, 0), radius: Float3(0.5, 0.45, 0.5), color: stone * 0.95, jitter: 0.2, seed: 7)
        // board on two posts (orange, the app's summit colour)
        for x in [Float(-1.6), 1.6] {
            Primitives.box(into: &m, min: Float3(x - 0.07, 0, 2.2), max: Float3(x + 0.07, 2.6, 2.34), color: Float3(0.35, 0.25, 0.16))
        }
        Primitives.box(into: &m, min: Float3(-1.9, 1.8, 2.12), max: Float3(1.9, 2.9, 2.2), color: Float3(1.0, 0.56, 0.18))
        Primitives.box(into: &m, min: Float3(-1.6, 2.2, 2.08), max: Float3(1.6, 2.5, 2.12), color: white)
        // flags that flutter
        for (x, c) in [(Float(-3.2), Float3(1.0, 0.56, 0.18)), (Float(3.2), Float3(0.25, 0.70, 1.0))] {
            Primitives.frustum(into: &m, center: Float3(x, 0, 2), bottomRadius: 0.05, topRadius: 0.04, height: 4.5, sides: 5, color: white)
            let base = m.vertexCount
            m.addDoubleTriangle(Float3(x, 4.4, 2), Float3(x, 3.4, 2), Float3(x + 1.6, 3.9, 2), color: c)
            for k in base..<m.vertexCount {
                let f = min(1, max(0, (m.positions[k].x - x) / 1.6))
                m.tags[k] = SurfaceKind.tag(.generic, sway: UInt8((f * 31).rounded()))
            }
        }
        return m
    }

    /// Street lamp for villages; the head glows at night.
    static func streetLamp() -> Mesh {
        var m = Mesh()
        let grey = Float3(0.30, 0.31, 0.33)
        Primitives.frustum(into: &m, center: Float3(), bottomRadius: 0.09, topRadius: 0.06, height: 6, sides: 6, color: grey)
        Primitives.box(into: &m, min: Float3(-0.04, 5.9, -0.04), max: Float3(1.3, 6.0, 0.04), color: grey)
        Primitives.box(into: &m, min: Float3(0.9, 5.75, -0.22), max: Float3(1.5, 5.95, 0.22), color: grey)
        m.with(.glow) { m in
            Primitives.box(into: &m, min: Float3(0.95, 5.7, -0.18), max: Float3(1.45, 5.76, 0.18), color: Float3(0.95, 0.85, 0.6))
        }
        return m
    }

    /// Wrapped round bale (white plastic), lying on its side.
    static func hayBale() -> Mesh {
        var m = Mesh()
        Primitives.smoothTube(into: &m, from: Float3(0, 0.62, -0.6), to: Float3(0, 0.62, 0.6), radius: 0.65, sides: 12, color: Float3(0.90, 0.91, 0.90))
        // flat caps
        for z in [Float(-0.6), 0.6] {
            let c = Float3(0, 0.62, z)
            for k in 0..<12 {
                let a0 = Float(k) / 12 * 2 * .pi, a1 = Float(k + 1) / 12 * 2 * .pi
                let p0 = c + Float3(cos(a0) * 0.65, sin(a0) * 0.65, 0), p1 = c + Float3(cos(a1) * 0.65, sin(a1) * 0.65, 0)
                if z > 0 { m.addTriangle(c, p0, p1, color: Float3(0.85, 0.86, 0.85)) } else { m.addTriangle(c, p1, p0, color: Float3(0.85, 0.86, 0.85)) }
            }
        }
        return m
    }
}
