import Foundation

/// Small signs of life by the road where people live: a power line on wooden poles past the
/// farms and villages, and rows of mailboxes.
enum RoadsideProps {
    static func build(route: Route, terrain: Terrain, roadside: Roadside.Result) -> Mesh {
        var m = Mesh()
        for (n, c) in terrain.clearings.enumerated() {
            let side: Double = n % 2 == 0 ? 1 : -1
            powerLine(from: c.routeDistance - c.radius - 220, to: c.routeDistance + c.radius + 220, side: side,
                      route: route, terrain: terrain, roadside: roadside, into: &m)
            if c.kind == .village { mailboxes(at: c.routeDistance - c.radius * 0.6, side: -side, route: route, terrain: terrain, into: &m) }
        }
        return m
    }

    /// A free spot beside the road, or nil (water, cuttings, drops, another part of the road).
    private static func spot(_ d: Double, side: Double, offset: Double, route: Route, terrain: Terrain, roadside: Roadside.Result?) -> (p: Float3, s: RouteSample)? {
        guard route.isLoop || (d > 5 && d < route.length - 5) else { return nil }
        let s = route.sample(at: d)
        let p = s.position.xz + Vec2(-s.heading.y, s.heading.x) * (side * offset)
        guard terrain.contains(x: p.x, z: p.y), terrain.roadDistance(x: p.x, z: p.y, route: route) > offset - 0.7 else { return nil }
        let h = terrain.height(x: p.x, z: p.y)
        guard abs(h - s.position.y) < 2.4 else { return nil }
        if let w = terrain.waterLevel, h < w + 0.4 { return nil }
        if let roadside {
            let i = Int((s.distance / route.spacing).rounded()) % route.points.count, k = side > 0 ? 1 : 0
            if roadside.railed[k].contains(i) || roadside.cut[k].contains(i) { return nil }
        }
        return (Float3(Float(p.x), Float(h), Float(p.y)), s)
    }

    private static func powerLine(from a: Double, to b: Double, side: Double, route: Route, terrain: Terrain,
                                  roadside: Roadside.Result, into m: inout Mesh) {
        let wood = Float3(0.36, 0.29, 0.22), glass = Float3(0.55, 0.60, 0.58), wire = Float3(0.12, 0.12, 0.13)
        var last: [Float3]?
        var d = a
        while d <= b {
            defer { d += 42 }
            guard let (p, s) = spot(d, side: side, offset: 7, route: route, terrain: terrain, roadside: roadside) else { last = nil; continue }
            Primitives.smoothTube(into: &m, from: p + Float3(0, -0.4, 0), to: p + Float3(0, 7.6, 0), radius: 0.14, endRadius: 0.10, sides: 8, color: wood)
            let right = Float3(Float(-s.heading.y), 0, Float(s.heading.x))
            let arm = p + Float3(0, 7.1, 0)
            Primitives.tube(into: &m, from: arm - right * 0.8, to: arm + right * 0.8, radius: 0.05, sides: 4, color: wood * 0.9)
            let tops = [-0.7, 0, 0.7].map { (x: Float) in arm + right * x + Float3(0, x == 0 ? 0.62 : 0.16, 0) }
            for t in tops { Primitives.tube(into: &m, from: t - Float3(0, 0.14, 0), to: t, radius: 0.045, sides: 5, color: glass) }
            if let last {
                for (u, v) in zip(last, tops) {
                    // wires sag between the poles
                    var prev = u
                    for k in 1...6 {
                        let t = Float(k) / 6
                        let q = u + (v - u) * t - Float3(0, 0.75 * 4 * t * (1 - t), 0)
                        Primitives.tube(into: &m, from: prev, to: q, radius: 0.014, sides: 3, color: wire)
                        prev = q
                    }
                }
            }
            last = tops
        }
    }

    private static func mailboxes(at d: Double, side: Double, route: Route, terrain: Terrain, into m: inout Mesh) {
        guard let (p, s) = spot(d, side: side, offset: Terrain.roadHalfWidth + 2.6, route: route, terrain: terrain, roadside: nil) else { return }
        var row = Mesh()
        let wood = Float3(0.40, 0.33, 0.25)
        for x in [Float(-0.85), 0.85] { Primitives.box(into: &row, min: Float3(x - 0.05, -0.4, -0.05), max: Float3(x + 0.05, 1.0, 0.05), color: wood) }
        Primitives.box(into: &row, min: Float3(-1.0, 0.92, -0.08), max: Float3(1.0, 1.0, 0.08), color: wood, bottom: true)
        let colors = [Float3(0.12, 0.30, 0.16), Float3(0.85, 0.85, 0.82), Float3(0.55, 0.12, 0.10), Float3(0.14, 0.22, 0.42)]
        for (k, c) in colors.enumerated() {
            let x = -0.72 + Float(k) * 0.48
            Primitives.box(into: &row, min: Float3(x - 0.17, 1.0, -0.14), max: Float3(x + 0.17, 1.40, 0.20), color: c)
            Primitives.box(into: &row, min: Float3(x - 0.20, 1.40, -0.17), max: Float3(x + 0.20, 1.45, 0.25), color: c * 0.7) // lid
            Primitives.box(into: &row, min: Float3(x - 0.10, 1.29, 0.20), max: Float3(x + 0.10, 1.32, 0.205), color: Float3(0.05, 0.05, 0.05))
        }
        let toRoad = (s.position.xz - Vec2(Double(p.x), Double(p.z))).normalized
        m.append(row, transform: MeshTransform(translation: p, yaw: Float(atan2(toRoad.x, toRoad.y))))
    }
}
