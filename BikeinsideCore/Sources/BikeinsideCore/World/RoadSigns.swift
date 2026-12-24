import Foundation

/// Swedish-style road signs along the route: steep-hill warnings before each climb,
/// orange "to the top" boards on the way up, sprint boards, chevrons on the outside of
/// sharp bends, blue place-name signs at villages and moose warnings in the forest.
/// Signs carry symbols rather than text (the world has no text rendering).
public enum RoadSigns {
    static let red = Float3(0.78, 0.10, 0.09), white = Float3(0.95, 0.95, 0.93), black = Float3(0.07, 0.07, 0.07)
    static let yellow = Float3(0.98, 0.78, 0.10), blue = Float3(0.05, 0.30, 0.70), grey = Float3(0.55, 0.56, 0.58)
    static let orange = Float3(1.0, 0.56, 0.18), green = Float3(0.10, 0.62, 0.30)

    public static func build(route: Route, terrain: Terrain) -> Mesh {
        var m = Mesh()
        var used: [Double] = []
        /// Places `sign` on a post at route distance `d`, on the right (side 1) or left, facing oncoming riders.
        func place(_ sign: Mesh, at d: Double, side: Double = 1, offset: Double = 2.4, height: Float = 1.5) {
            guard d > 5, d < route.length - 5 || route.isLoop else { return }
            // keep signs apart so they never stand inside each other
            guard !used.contains(where: { abs($0 - d) < 12 }) else { return }
            let s = route.sample(at: d)
            let right = Vec2(-s.heading.y, s.heading.x)
            let p = s.position.xz + right * (side * (Terrain.roadHalfWidth + offset))
            guard terrain.contains(x: p.x, z: p.y) else { return }
            if let w = terrain.waterLevel, terrain.height(x: p.x, z: p.y) < w + 0.3 { return }
            used.append(d)
            let c = Float3(Float(p.x), Float(terrain.height(x: p.x, z: p.y)), Float(p.y))
            Primitives.box(into: &m, min: c + Float3(-0.04, -0.3, -0.04), max: c + Float3(0.04, height + 0.05, 0.04), color: grey)
            // the sign's face (+Z) looks back down the road at the rider coming towards it
            let yaw = Float(atan2(-s.heading.x, -s.heading.y))
            m.append(sign, transform: MeshTransform(translation: c + Float3(0, height, 0), yaw: yaw))
        }

        // Steep hill ahead, and the boards counting down to the summit.
        for seg in route.segments where seg.kind == .climb {
            place(warning(symbol: .hill), at: seg.startDistance - 160)
            for (left, bars) in [(1000.0, 3), (500.0, 2), (200.0, 1)] where seg.length > left + 150 {
                place(summitBoard(bars: bars), at: seg.endDistance - left, side: -1)
            }
        }
        // Sprint coming up.
        for seg in route.segments where seg.kind == .sprint {
            place(board(color: green, stripes: 1), at: seg.startDistance - 200)
        }
        // Place names at both ends of each village.
        for c in terrain.clearings where c.kind == .village {
            place(board(color: blue, stripes: 2, wide: true), at: c.routeDistance - c.radius * 0.85, offset: 2.8)
            place(board(color: blue, stripes: 2, wide: true), at: c.routeDistance + c.radius * 0.85, side: -1, offset: 2.8)
        }
        // Moose warnings in the forest, every few kilometres.
        if route.theme == .forest || route.theme == .mountain {
            var d = 1800.0
            while d < route.length - 500 {
                let s = route.sample(at: d)
                let open = terrain.clearings.contains { abs($0.routeDistance - d) < $0.radius + 80 }
                if !open, terrain.style.treeLine.map({ s.position.y < $0 }) ?? true { place(warning(symbol: .moose), at: d) }
                d += 4200
            }
        }
        // Chevrons on the outside of sharp bends.
        var lastBend = -1000.0
        var d = 60.0
        while d < route.length - 60 {
            let a = route.sample(at: d - 35).heading, b = route.sample(at: d + 35).heading
            let turn = atan2(a.x * b.y - a.y * b.x, a.dot(b)) // + = turning left
            if abs(turn) > 0.75, d - lastBend > 300 {
                lastBend = d
                let outside: Double = turn > 0 ? 1 : -1 // a left bend has its outside on the right
                for k in -1...1 { place(chevron(pointingLeft: turn > 0), at: d + Double(k) * 14, side: outside, offset: 2.0, height: 0.9) }
            }
            d += 10
        }
        return m
    }

    enum Symbol { case hill, moose }

    /// Red-bordered warning triangle with a symbol.
    static func warning(symbol: Symbol) -> Mesh {
        var m = Mesh()
        func tri(_ r: Float, z: Float, _ c: Float3) {
            let a = Float3(-r, -r * 0.55, z), b = Float3(r, -r * 0.55, z), t = Float3(0, r * 1.18, z)
            m.addTriangle(a, b, t, color: c)
        }
        tri(0.55, z: 0.02, red)
        tri(0.42, z: 0.03, yellow) // Swedish warning signs are yellow inside
        m.addTriangle(Float3(0.55, -0.30, 0.0), Float3(-0.55, -0.30, 0.0), Float3(0, 0.65, 0.0), color: grey) // back
        switch symbol {
        case .hill:
            // a black wedge: the road going uphill
            m.addTriangle(Float3(-0.26, -0.16, 0.04), Float3(0.26, -0.16, 0.04), Float3(0.26, 0.12, 0.04), color: black)
        case .moose:
            let z: Float = 0.04
            Primitives.box(into: &m, min: Float3(-0.16, -0.02, z), max: Float3(0.12, 0.1, z + 0.005), color: black) // body
            Primitives.box(into: &m, min: Float3(0.1, 0.06, z), max: Float3(0.2, 0.12, z + 0.005), color: black)  // head
            for x in [Float(-0.14), -0.1, 0.06, 0.1] {
                Primitives.box(into: &m, min: Float3(x, -0.15, z), max: Float3(x + 0.025, -0.02, z + 0.005), color: black)
            }
            Primitives.box(into: &m, min: Float3(0.12, 0.12, z), max: Float3(0.22, 0.15, z + 0.005), color: black) // antlers
        }
        return m
    }

    /// Plain rectangular board with white bars (stand-ins for lettering).
    static func board(color: Float3, stripes: Int, wide: Bool = false) -> Mesh {
        var m = Mesh()
        let w: Float = wide ? 0.85 : 0.45, h: Float = 0.28 + Float(stripes) * 0.1
        Primitives.box(into: &m, min: Float3(-w, -h, -0.02), max: Float3(w, h, 0.02), color: color)
        for k in 0..<stripes {
            let y = h - 0.18 - Float(k) * 0.2
            Primitives.box(into: &m, min: Float3(-w + 0.12, y - 0.04, 0.02), max: Float3(w - 0.12 - Float(k) * 0.15, y + 0.04, 0.03), color: white)
        }
        Primitives.box(into: &m, min: Float3(-w - 0.02, -h - 0.02, -0.021), max: Float3(w + 0.02, h + 0.02, 0.021), color: white)
        return m
    }

    /// Orange board with a white summit triangle and one bar per remaining step (1 km, 500 m, 200 m).
    static func summitBoard(bars: Int) -> Mesh {
        var m = board(color: orange, stripes: 0)
        m.addTriangle(Float3(-0.25, 0.0, 0.03), Float3(0.25, 0.0, 0.03), Float3(0, 0.22, 0.03), color: white)
        for k in 0..<bars {
            let x = Float(k - (bars - 1)) * 0.14 + Float(bars - 1) * 0.07
            Primitives.box(into: &m, min: Float3(x - 0.04, -0.24, 0.02), max: Float3(x + 0.04, -0.06, 0.03), color: white)
        }
        return m
    }

    /// Black-and-yellow chevron board for the outside of a bend.
    static func chevron(pointingLeft: Bool) -> Mesh {
        var m = Mesh()
        Primitives.box(into: &m, min: Float3(-0.3, -0.25, -0.02), max: Float3(0.3, 0.25, 0.02), color: yellow)
        let s: Float = pointingLeft ? -1 : 1
        for k in 0..<2 {
            let x = Float(k) * 0.2 - 0.12
            m.addTriangle(Float3(s * (x - 0.06), 0.18, 0.03), Float3(s * (x + 0.1), 0, 0.03), Float3(s * (x - 0.06), -0.18, 0.03), color: black)
            // both windings, so the arrow shows whichever way it was mirrored
            m.addTriangle(Float3(s * (x - 0.06), -0.18, 0.031), Float3(s * (x + 0.1), 0, 0.031), Float3(s * (x - 0.06), 0.18, 0.031), color: black)
        }
        return m
    }
}
