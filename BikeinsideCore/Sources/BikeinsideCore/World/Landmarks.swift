import Foundation

/// Something you can see from far away and ride towards: a church in a
/// village, wind turbines on a ridge, a lighthouse, a mast or a summit cairn.
public struct Landmark: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        case church, windTurbines, lighthouse, mast, summit, village, farmland
        /// Wooden observation tower above the treetops.
        case tower
        /// Tall guyed TV mast on a summit.
        case tvMast
        /// Summer farm: a few log cabins in a meadow.
        case fabod
        /// Red timber mine headframe (gruvlave) with its winding wheel.
        case headframe
        /// White lakeside castle with round, copper-roofed corner towers.
        case castle
        /// Wooden post windmill with four sails.
        case windmill
        /// A cluster of weathered limestone sea stacks at the shore.
        case seaStacks
        /// A painted wooden horse from Dalarna, as big as a house.
        case dalaHorse
        /// Midsummer pole with its two rings, up in June.
        case maypole
        /// Real sights (see `PlaceMap`).
        case nordiskaMuseet, vasamuseet, gronaLund, bredablick, kaknastornet, bridge
        /// Österlen: the medieval keep, churches with stepped gables and a mill with a turning cap.
        case glimmingehus, whiteChurch, stoneChurch, smockMill
        /// Ystad: the big brick church, and Ales stenar, the stone ship on the ridge above the sea.
        case brickChurch, stoneShip

        /// Radius kept free of trees and rocks around it.
        public var footprint: Double {
            switch self {
            case .church: return 14
            case .lighthouse: return 7
            case .mast: return 6
            case .tower: return 9
            case .tvMast: return 16
            case .fabod: return 26
            case .headframe: return 16
            case .castle: return 30
            case .windmill: return 6
            case .seaStacks: return 12
            case .dalaHorse: return 14
            case .maypole: return 12
            case .kaknastornet: return 28
            case .glimmingehus: return 24
            case .whiteChurch, .stoneChurch: return 18
            case .smockMill: return 10
            case .brickChurch: return 30
            case .stoneShip: return 14
            case .windTurbines, .summit, .village, .farmland, .nordiskaMuseet, .vasamuseet, .gronaLund, .bredablick, .bridge: return 0
            }
        }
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
    static func plan(route: Route, terrain: Terrain, midsummer: Bool = false) -> (clearings: [Terrain.Clearing], landmarks: [Landmark]) {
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
        // A real place has its own sights and houses instead.
        if let place = terrain.place {
            for s in place.sights where terrain.contains(x: s.at.x, z: s.at.y) {
                let near = route.points.indices.min { (route.points[$0].xz - s.at).length < (route.points[$1].xz - s.at).length }!
                landmarks.append(Landmark(kind: s.kind, name: s.name, position: ground(terrain, s.at), yaw: Float(s.yaw), routeDistance: Double(near) * route.spacing))
            }
            for b in place.bridges(on: route) {
                let mid = (b.lowerBound + b.upperBound) / 2, p = route.points[mid]
                landmarks.append(Landmark(kind: .bridge, name: Double(b.count) * route.spacing > 45 ? "Djurgårdsbron" : "Lilla Sjötullsbron",
                                          position: Float3(Float(p.x), Float(p.y), Float(p.z)), yaw: 0, routeDistance: Double(mid) * route.spacing))
            }
        }
        let count = terrain.place == nil ? max(2, Int(route.length / 1600)) : 0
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

        // Landmarks the route places itself.
        for f in route.features {
            let s = route.sample(at: f.routeDistance)
            let right = Vec2(-s.heading.y, s.heading.x)
            var side = f.side
            if side == 0 {
                let a = s.position.xz + right * f.offset, b = s.position.xz - right * f.offset
                let higher: Double = terrain.height(x: a.x, z: a.y) >= terrain.height(x: b.x, z: b.y) ? 1 : -1
                // sea stacks stand down at the water; everything else up on the high side
                side = f.kind == .seaStacks ? -higher : higher
            }
            let p = s.position.xz + right * (side * f.offset)
            guard terrain.contains(x: p.x, z: p.y) else { continue }
            let toRoad = (s.position.xz - p).normalized
            landmarks.append(Landmark(kind: f.kind, name: f.name, position: ground(terrain, p),
                                      yaw: Float(atan2(toRoad.x, toRoad.y)), routeDistance: f.routeDistance))
            if f.kind == .fabod || f.kind == .dalaHorse {
                // the meadow around the cabins, or open ground so the horse is seen from the road
                clearings.append(Terrain.Clearing(kind: .farmland, center: p, radius: f.kind == .fabod ? 110 : 75, angle: rng.range(0, .pi), routeDistance: f.routeDistance))
            }
        }
        let placed = Set(route.features.map(\.kind))

        // The midsummer pole stands on the green in the first village with room for it.
        if midsummer {
            search: for c in clearings where c.kind == .village {
                for (along, off) in [(-34.0, 26.0), (-60, 26), (60, 26), (-34, -26), (60, -26)] {
                    let s = route.sample(at: c.routeDistance + along)
                    let right = Vec2(-s.heading.y, s.heading.x)
                    let side: Double = (c.center - s.position.xz).dot(right) >= 0 ? 1 : -1
                    let p = s.position.xz + right * (side * off)
                    guard dry(p.x, p.y, margin: 2), terrain.roadDistance(x: p.x, z: p.y) > 18,
                          landmarks.allSatisfy({ hypot(Double($0.position.x) - p.x, Double($0.position.z) - p.y) > $0.kind.footprint + 14 }) else { continue }
                    let toRoad = (s.position.xz - p).normalized
                    landmarks.append(Landmark(kind: .maypole, name: "Midsommarstången", position: ground(terrain, p),
                                              yaw: Float(atan2(toRoad.x, toRoad.y)), routeDistance: c.routeDistance + along))
                    break search
                }
            }
        }

        // Theme landmark, placed where it is seen from much of the route.
        switch route.theme {
        case _ where terrain.place != nil:
            break
        case .coast where !placed.contains(.lighthouse):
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
        case .mountain where placed.isDisjoint(with: [.mast, .tvMast]):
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
        case .coast, .mountain:
            break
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
        return (clearings.sorted { $0.routeDistance < $1.routeDistance }, landmarks.sorted { $0.routeDistance < $1.routeDistance })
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

    /// Wooden observation tower (~24 m): four leaning legs, cross braces,
    /// landings and a roofed lookout above the treetops.
    static func tower() -> Mesh {
        var m = Mesh()
        let wood = Float3(0.46, 0.33, 0.21), dark = Float3(0.30, 0.21, 0.14), roof = Float3(0.22, 0.20, 0.19)
        let h: Float = 21, b: Float = 3.4, t: Float = 2.0
        func corner(_ i: Int, _ y: Float) -> Float3 {
            let r = b + (t - b) * (y / h)
            let sx: Float = i == 0 || i == 3 ? -1 : 1, sz: Float = i < 2 ? -1 : 1
            return Float3(sx * r, y, sz * r)
        }
        for i in 0..<4 {
            Primitives.tube(into: &m, from: corner(i, -1.5), to: corner(i, h + 1.2), radius: 0.22, sides: 6, color: wood)
        }
        // braces and landings every 5.25 m
        let levels = 4
        for l in 0...levels {
            let y = Float(l) * h / Float(levels)
            for i in 0..<4 {
                let a = corner(i, y), c = corner((i + 1) % 4, y)
                Primitives.tube(into: &m, from: a, to: c, radius: 0.12, sides: 4, color: dark)
                if l < levels {
                    let a2 = corner((i + 1) % 4, y + h / Float(levels))
                    Primitives.tube(into: &m, from: a, to: a2, radius: 0.09, sides: 4, color: dark)
                }
            }
            if l > 0 && l < levels {
                let r = b + (t - b) * (y / h) - 0.2
                Primitives.box(into: &m, min: Float3(-r, y - 0.15, -r), max: Float3(0, y, 0), color: wood, bottom: true)
            }
        }
        // lookout: floor, railing and a pyramid roof
        let top = h, r: Float = 2.6
        Primitives.box(into: &m, min: Float3(-r, top - 0.25, -r), max: Float3(r, top, r), color: wood, bottom: true)
        for (a, c) in [(Float3(-r, 0, -r), Float3(r, 0, -r)), (Float3(r, 0, -r), Float3(r, 0, r)),
                       (Float3(r, 0, r), Float3(-r, 0, r)), (Float3(-r, 0, r), Float3(-r, 0, -r))] {
            Primitives.tube(into: &m, from: a + Float3(0, top + 1.1, 0), to: c + Float3(0, top + 1.1, 0), radius: 0.07, sides: 4, color: dark)
            Primitives.tube(into: &m, from: a + Float3(0, top, 0), to: a + Float3(0, top + 2.6, 0), radius: 0.1, sides: 4, color: dark)
        }
        Primitives.frustum(into: &m, center: Float3(0, top + 2.6, 0), bottomRadius: r * 1.55, topRadius: 0, height: 2.0, sides: 4, color: roof)
        Primitives.frustum(into: &m, center: Float3(0, top + 2.6, 0), bottomRadius: r * 1.55, topRadius: 0, height: -0.01, sides: 4, color: roof)
        return m
    }

    /// Tall guyed TV mast (~150 m), red and white, with antenna platforms,
    /// a service building and warning lights that glow at night.
    static func tvMast() -> Mesh {
        var m = Mesh()
        let grey = Float3(0.55, 0.55, 0.56), steel = Float3(0.62, 0.63, 0.65)
        let sections = 10, sh: Float = 14
        for i in 0..<sections {
            let y0 = Float(i) * sh - 1
            let r0 = 2.0 - Float(i) * 0.07, r1 = 2.0 - Float(i + 1) * 0.07
            Primitives.frustum(into: &m, center: Float3(0, y0, 0), bottomRadius: r0, topRadius: r1, height: sh, sides: 3,
                               color: i % 2 == 0 ? red : white)
        }
        let top = Float(sections) * sh - 1
        // antenna platforms
        for y in [Float(62), 104] {
            Primitives.frustum(into: &m, center: Float3(0, y, 0), bottomRadius: 4.2, topRadius: 4.2, height: 1.2, sides: 8, color: steel, capTop: true)
            Primitives.frustum(into: &m, center: Float3(0, y, 0), bottomRadius: 4.2, topRadius: 0, height: -0.01, sides: 8, color: steel)
            for k in 0..<3 {
                let a = Float(k) / 3 * 2 * .pi + 0.5
                Primitives.box(into: &m, min: Float3(cos(a) * 3.6 - 0.5, y + 1.2, -sin(a) * 3.6 - 0.5),
                               max: Float3(cos(a) * 3.6 + 0.5, y + 4.5, -sin(a) * 3.6 + 0.5), color: white)
            }
        }
        // whip antenna on top
        Primitives.frustum(into: &m, center: Float3(0, top, 0), bottomRadius: 0.6, topRadius: 0.25, height: 16, sides: 6, color: white)
        // guy wires to three anchors, from three heights
        for k in 0..<3 {
            let a = Float(k) / 3 * 2 * .pi + .pi / 6
            let anchor = Float3(cos(a) * 58, -1.5, -sin(a) * 58)
            Primitives.box(into: &m, min: anchor + Float3(-1.2, 0, -1.2), max: anchor + Float3(1.2, 2.2, 1.2), color: grey)
            for y in [Float(45), 90, 132] {
                Primitives.tube(into: &m, from: anchor + Float3(0, 2, 0), to: Float3(cos(a) * 1.2, y, -sin(a) * 1.2), radius: 0.09, sides: 3, color: steel)
            }
        }
        // service building
        Primitives.box(into: &m, min: Float3(5, -1.5, -4), max: Float3(14, 3.6, 4), color: grey)
        Primitives.box(into: &m, min: Float3(4.7, 3.6, -4.3), max: Float3(14.3, 4.0, 4.3), color: Float3(0.30, 0.30, 0.32), bottom: true)
        m.with(.glow) { m in
            for y in [Float(48), 90, top + 15.5] {
                Primitives.blob(into: &m, center: Float3(0, y, 0), radius: Float3(0.9, 0.9, 0.9), color: Float3(0.9, 0.15, 0.1))
            }
        }
        return m
    }

    /// Red timber mine headframe (~30 m): a tapering tower, a gabled hood with the
    /// winding wheel, an inclined ore conveyor down to a long red engine house.
    static func headframe() -> Mesh {
        var m = Mesh()
        let falu = Float3(0.58, 0.15, 0.11), dark = Float3(0.16, 0.14, 0.13), roof = Float3(0.18, 0.18, 0.19)
        let trim = Float3(0.88, 0.85, 0.78)
        // tower: a tall red box tapering towards the top, built from two stacked frusta
        Primitives.frustum(into: &m, center: Float3(0, -1, 0), bottomRadius: 6.2, topRadius: 4.6, height: 15, sides: 4, color: falu)
        Primitives.frustum(into: &m, center: Float3(0, 14, 0), bottomRadius: 4.6, topRadius: 3.6, height: 10, sides: 4, color: falu)
        // white corner boards
        for k in 0..<4 {
            let a = Float(k) / 4 * 2 * .pi
            Primitives.tube(into: &m, from: Float3(cos(a) * 6.2, -1, -sin(a) * 6.2), to: Float3(cos(a) * 3.6, 24, -sin(a) * 3.6),
                            radius: 0.14, sides: 4, color: trim)
        }
        // gabled hood on top
        Primitives.box(into: &m, min: Float3(-2.6, 24, -3.2), max: Float3(2.6, 28, 3.2), color: falu)
        m.addQuad(Float3(-3.0, 27.8, 3.6), Float3(0, 30.6, 3.6), Float3(0, 30.6, -3.6), Float3(-3.0, 27.8, -3.6), color: roof)
        m.addQuad(Float3(0, 30.6, 3.6), Float3(3.0, 27.8, 3.6), Float3(3.0, 27.8, -3.6), Float3(0, 30.6, -3.6), color: roof)
        m.addTriangle(Float3(-2.6, 28, 3.2), Float3(2.6, 28, 3.2), Float3(0, 30.4, 3.2), color: falu)
        m.addTriangle(Float3(2.6, 28, -3.2), Float3(-2.6, 28, -3.2), Float3(0, 30.4, -3.2), color: falu)
        // the winding wheel in an opening facing the road (+Z)
        Primitives.tube(into: &m, from: Float3(0, 26, 3.25), to: Float3(0, 26, 3.6), radius: 1.9, sides: 14, color: dark)
        Primitives.tube(into: &m, from: Float3(0, 26, 3.6), to: Float3(0, 26, 3.75), radius: 0.4, sides: 8, color: trim)
        // a few small windows
        for y in [Float(6), 12, 18] {
            Primitives.box(into: &m, min: Float3(-0.6, y, 5.0 - y * 0.06), max: Float3(0.6, y + 1.4, 5.25 - y * 0.06), color: trim)
        }
        // engine house beside it
        Primitives.box(into: &m, min: Float3(9, -1, -5), max: Float3(26, 7, 5), color: falu)
        m.addQuad(Float3(8.6, 6.8, 5.5), Float3(8.6, 10.5, 0), Float3(26.4, 10.5, 0), Float3(26.4, 6.8, 5.5), color: roof)
        m.addQuad(Float3(8.6, 10.5, 0), Float3(8.6, 6.8, -5.5), Float3(26.4, 6.8, -5.5), Float3(26.4, 10.5, 0), color: roof)
        m.addTriangle(Float3(9, 7, 5), Float3(9, 7, -5), Float3(9, 10.4, 0), color: falu)
        m.addTriangle(Float3(26, 7, -5), Float3(26, 7, 5), Float3(26, 10.4, 0), color: falu)
        // brick chimney
        Primitives.frustum(into: &m, center: Float3(22, 9, -2), bottomRadius: 0.9, topRadius: 0.7, height: 9, sides: 6, color: Float3(0.50, 0.24, 0.18), capTop: true)
        // inclined conveyor from the hood down to the house
        Primitives.tube(into: &m, from: Float3(2.5, 21, 0), to: Float3(12, 8, 0), radius: 0.9, sides: 4, color: falu)
        // dark spoil heap behind
        Primitives.blob(into: &m, center: Float3(-8, 0, -14), radius: Float3(11, 5, 8), color: Float3(0.24, 0.22, 0.21), jitter: 0.25, seed: 41)
        return m
    }

    /// White castle (~26 m): a long main block with a dark hip roof and four round
    /// corner towers under copper-green cones.
    static func castle() -> Mesh {
        var m = Mesh()
        let wall = Float3(0.92, 0.89, 0.82), roof = Float3(0.22, 0.22, 0.25), copper = Float3(0.35, 0.60, 0.50)
        let window = Float3(0.20, 0.24, 0.30), gold = Float3(0.85, 0.70, 0.25)
        let hw: Float = 13, hd: Float = 7, h: Float = 13
        Primitives.box(into: &m, min: Float3(-hw, -1, -hd), max: Float3(hw, h, hd), color: wall)
        // hip roof
        let ridge: Float = h + 6
        m.addQuad(Float3(-hw - 0.5, h, hd + 0.5), Float3(hw + 0.5, h, hd + 0.5), Float3(hw - 5, ridge, 0), Float3(-hw + 5, ridge, 0), color: roof)
        m.addQuad(Float3(hw + 0.5, h, -hd - 0.5), Float3(-hw - 0.5, h, -hd - 0.5), Float3(-hw + 5, ridge, 0), Float3(hw - 5, ridge, 0), color: roof)
        m.addTriangle(Float3(-hw - 0.5, h, -hd - 0.5), Float3(-hw - 0.5, h, hd + 0.5), Float3(-hw + 5, ridge, 0), color: roof)
        m.addTriangle(Float3(hw + 0.5, h, hd + 0.5), Float3(hw + 0.5, h, -hd - 0.5), Float3(hw - 5, ridge, 0), color: roof)
        // rows of windows on the road side
        for row in [Float(2.5), 7.5] {
            for k in -5...5 {
                let x = Float(k) * 2.2
                Primitives.box(into: &m, min: Float3(x - 0.5, row, hd), max: Float3(x + 0.5, row + 2.2, hd + 0.08), color: window)
            }
        }
        // entrance with a small pediment
        Primitives.box(into: &m, min: Float3(-1.6, -1, hd), max: Float3(1.6, 3.6, hd + 0.1), color: Float3(0.30, 0.20, 0.14))
        m.addTriangle(Float3(-3, h, hd + 0.2), Float3(3, h, hd + 0.2), Float3(0, h + 3, hd + 0.2), color: wall)
        // four corner towers
        for (x, z) in [(-hw, -hd), (hw, -hd), (-hw, hd), (hw, hd)] {
            Primitives.frustum(into: &m, center: Float3(x, -1, z), bottomRadius: 3.6, topRadius: 3.4, height: h + 5, sides: 12, color: wall)
            Primitives.frustum(into: &m, center: Float3(x, h + 4, z), bottomRadius: 4.0, topRadius: 0, height: 8, sides: 12, color: copper)
            Primitives.frustum(into: &m, center: Float3(x, h + 4, z), bottomRadius: 4.0, topRadius: 0, height: -0.01, sides: 12, color: copper)
            Primitives.tube(into: &m, from: Float3(x, h + 12, z), to: Float3(x, h + 14, z), radius: 0.12, sides: 4, color: gold)
            for y in [Float(4), 10] {
                let len = (x * x + z * z).squareRoot()
                let n = Float3(x / len, 0, z / len)
                Primitives.box(into: &m, min: Float3(x + n.x * 3.4 - 0.4, y, z + n.z * 3.4 - 0.4),
                               max: Float3(x + n.x * 3.4 + 0.4, y + 1.8, z + n.z * 3.4 + 0.4), color: window)
            }
        }
        // a flag on the roof ridge
        Primitives.tube(into: &m, from: Float3(0, ridge, 0), to: Float3(0, ridge + 6, 0), radius: 0.1, sides: 4, color: wall)
        let base = m.vertexCount
        m.addDoubleTriangle(Float3(0, ridge + 6, 0), Float3(0, ridge + 4.6, 0), Float3(2.4, ridge + 5.3, 0), color: Float3(0.15, 0.40, 0.75))
        for k in base..<m.vertexCount {
            let f = min(1, max(0, m.positions[k].x / 2.4))
            m.tags[k] = SurfaceKind.tag(.generic, sway: UInt8((f * 31).rounded()))
        }
        return m
    }

    /// Wooden post windmill (~12 m): the mill house on a trestle, a gable roof and
    /// four lattice sails facing the road.
    static func windmill() -> Mesh {
        var m = Mesh()
        let wood = Float3(0.48, 0.34, 0.22), dark = Float3(0.26, 0.20, 0.15), sail = Float3(0.86, 0.83, 0.74)
        // trestle and post
        for (x, z) in [(Float(-2.2), Float(-2.2)), (2.2, -2.2), (-2.2, 2.2), (2.2, 2.2)] {
            Primitives.tube(into: &m, from: Float3(x, -0.5, z), to: Float3(0, 2.6, 0), radius: 0.16, sides: 4, color: dark)
        }
        Primitives.tube(into: &m, from: Float3(0, -0.5, 0), to: Float3(0, 3.2, 0), radius: 0.3, sides: 6, color: dark)
        // mill house
        Primitives.box(into: &m, min: Float3(-2, 3, -2.6), max: Float3(2, 8.5, 2.2), color: wood, bottom: true)
        m.addQuad(Float3(-2.3, 8.3, 2.5), Float3(0, 10.4, 2.5), Float3(0, 10.4, -2.9), Float3(-2.3, 8.3, -2.9), color: dark)
        m.addQuad(Float3(0, 10.4, 2.5), Float3(2.3, 8.3, 2.5), Float3(2.3, 8.3, -2.9), Float3(0, 10.4, -2.9), color: dark)
        m.addTriangle(Float3(-2, 8.5, 2.2), Float3(2, 8.5, 2.2), Float3(0, 10.3, 2.2), color: wood)
        m.addTriangle(Float3(2, 8.5, -2.6), Float3(-2, 8.5, -2.6), Float3(0, 10.3, -2.6), color: wood)
        // tail pole and steps at the back
        Primitives.tube(into: &m, from: Float3(0, 4, -2.6), to: Float3(0, 0, -8), radius: 0.12, sides: 4, color: dark)
        // hub and four sails in an X, facing +Z
        let hub = Float3(0, 8.2, 2.6)
        Primitives.tube(into: &m, from: Float3(0, 8.2, 1.8), to: hub + Float3(0, 0, 0.4), radius: 0.28, sides: 6, color: dark)
        for k in 0..<4 {
            let a = Float(k) * .pi / 2 + .pi / 4
            let dir = Float3(cos(a), sin(a), 0), side = Float3(-sin(a), cos(a), 0)
            let tip = hub + dir * 7.2
            Primitives.tube(into: &m, from: hub, to: tip, radius: 0.1, sides: 4, color: dark)
            // the cloth panel beside each stock
            let p0 = hub + dir * 1.6 + Float3(0, 0, 0.12), p1 = tip + Float3(0, 0, 0.12)
            m.addDoubleTriangle(p0, p1, p1 + side * 1.3, color: sail)
            m.addDoubleTriangle(p0, p1 + side * 1.3, p0 + side * 1.3, color: sail)
        }
        return m
    }

    /// Weathered limestone sea stacks: five to seven pillars of stacked, eroded rock.
    static func seaStacks() -> Mesh {
        var m = Mesh()
        let lime = Float3(0.70, 0.68, 0.62)
        var rng = SeededRandom(seed: 0x4A0C)
        let spots: [(Float, Float, Float)] = [(0, 0, 9), (7, -5, 6.5), (-8, -3, 7.5), (13, 4, 4.5), (-14, 5, 5.5), (4, 9, 3.5), (-3, -11, 5)]
        for (i, (x, z, h)) in spots.enumerated() {
            var y: Float = -1.5
            var r = 1.6 + Float(rng.unit()) * 0.8
            // stacked lumps, a wider "head" near the top like an eroded mushroom
            while y < h {
                let step = 1.4 + Float(rng.unit()) * 0.8
                let headBulge: Float = y > h - 2.5 ? 1.35 : 1
                let tint = 0.9 + Float(rng.unit()) * 0.15
                Primitives.blob(into: &m, center: Float3(x + Float(rng.unit() - 0.5) * 0.6, y + step / 2, z + Float(rng.unit() - 0.5) * 0.6),
                                radius: Float3(r * headBulge, step * 0.62, r * headBulge * 0.9), color: lime * tint,
                                jitter: 0.22, seed: UInt64(i * 31 + Int(y * 10) + 100))
                y += step * 0.8
                r = max(0.9, r * (0.86 + Float(rng.unit()) * 0.12))
            }
        }
        // fallen blocks around the feet
        for k in 0..<8 {
            let a = Float(k) / 8 * 2 * .pi
            Primitives.blob(into: &m, center: Float3(cos(a) * 11, -0.6, sin(a) * 9), radius: Float3(1.3, 0.7, 1.1), color: lime * 0.92,
                            jitter: 0.3, seed: UInt64(200 + k))
        }
        return m
    }

    /// Summer farm: three log cabins around a yard, with a fence.
    static func fabod() -> Mesh {
        var m = Mesh()
        let log = Float3(0.40, 0.27, 0.18), roof = Float3(0.26, 0.30, 0.20) // turf roof
        let cabin = Primitives.cottage(roofColor: roof)
        var logCabin = cabin
        for i in logCabin.colors.indices where logCabin.colors[i].x > 0.5 && logCabin.colors[i].y < 0.2 {
            logCabin.colors[i] = log // red walls → weathered logs
        }
        m.append(cabin, transform: MeshTransform(translation: Float3(0, 0, -7), yaw: 0))
        m.append(logCabin, transform: MeshTransform(translation: Float3(-11, 0, 3), yaw: .pi / 2, uniformScale: 0.8))
        m.append(logCabin, transform: MeshTransform(translation: Float3(10, 0, 4), yaw: -.pi / 2, uniformScale: 0.7))
        // gärdsgård-style fence along the front
        let fence = Float3(0.52, 0.45, 0.36)
        for k in 0..<9 {
            let x = Float(k) * 3 - 12
            Primitives.tube(into: &m, from: Float3(x, -0.5, 12), to: Float3(x + 1.2, 1.4, 12), radius: 0.07, sides: 4, color: fence)
            Primitives.tube(into: &m, from: Float3(x + 1.2, -0.5, 12), to: Float3(x, 1.4, 12), radius: 0.07, sides: 4, color: fence)
        }
        Primitives.tube(into: &m, from: Float3(-12, 0.8, 12), to: Float3(15, 0.8, 12), radius: 0.06, sides: 4, color: fence)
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
