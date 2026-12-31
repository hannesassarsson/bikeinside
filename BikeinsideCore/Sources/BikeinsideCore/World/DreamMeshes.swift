import Foundation

/// The dreamier landmarks: the giant Dala horse, the midsummer pole and the fairies.
extension LandmarkMeshes {
    /// Dala horse, 8.5 m tall, standing sideways to the road with its head to +X.
    /// The body is a silhouette blown up like a cushion and painted by position; the legs are separate.
    static func dalaHorse() -> Mesh {
        let outline = smooth([
            (-3.35, 3.5), (-3.6, 4.5), (-3.25, 5.35), (-2.3, 5.75), (-1.0, 5.4), (0.2, 5.5), (0.85, 6.2), (1.25, 7.2), (1.75, 7.95),
            (1.95, 8.55), (2.35, 7.95), (3.0, 7.25), (3.6, 6.45), (3.55, 5.95), (3.0, 5.85), (2.5, 6.2), (2.4, 5.5), (2.65, 4.7),
            (2.6, 3.8), (2.1, 3.0), (0.5, 2.85), (-1.5, 2.85), (-2.8, 2.9),
        ])
        /// Distance to the outline (positive inside) and the nearest point on it.
        func edge(_ p: Vec2) -> (d: Double, q: Vec2) {
            var best = Double.infinity, near = p, inside = false
            var j = outline.count - 1
            for i in outline.indices {
                let a = outline[j], b = outline[i], ab = b - a
                let t = Interp.clamp((p - a).dot(ab) / max(ab.dot(ab), 1e-9), 0, 1), q = a + ab * t
                let d = (p - q).length
                if d < best { best = d; near = q }
                if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
                j = i
            }
            return (inside ? best : -best, near)
        }
        func thickness(_ p: Vec2, _ d: Double) -> Double {
            let full = 1.45 - 0.75 * Interp.smoothstep(5.4, 7.4, p.y) // slim neck and head
            let u = 1 - Interp.clamp(d / 1.15, 0, 1)
            return full * (1 - u * u).squareRoot()
        }
        var m = Mesh()
        let step = 0.055, x0 = -3.8, y0 = 2.6, cols = 140, rows = 112
        var grid = [(p: Vec2, z: Double, n: Float3, used: Bool)](repeating: (Vec2(0, 0), 0, Float3(0, 0, 1), false), count: cols * rows)
        var inside = [Bool](repeating: false, count: cols * rows)
        for r in 0..<rows {
            for c in 0..<cols {
                let p = Vec2(x0 + Double(c) * step, y0 + Double(r) * step), e = edge(p), k = r * cols + c
                inside[k] = e.d > 0
                if e.d > 0.012 {
                    func z(_ dx: Double, _ dy: Double) -> Double { let q = Vec2(p.x + dx, p.y + dy); return thickness(q, max(edge(q).d, 0)) }
                    let h = 0.03
                    let n = Mesh.normalize(Float3(Float(-(z(h, 0) - z(-h, 0)) / (2 * h)), Float(-(z(0, h) - z(0, -h)) / (2 * h)), 1))
                    grid[k] = (p, thickness(p, e.d), n, true)
                } else {
                    // just outside: pulled in to the outline, so the edge is smooth
                    let out = (p - e.q).normalized
                    grid[k] = (e.q, 0, Float3(Float(out.x), Float(out.y), 0), true)
                }
            }
        }
        for side in [Float(1), -1] {
            var index = [UInt32](repeating: .max, count: cols * rows)
            func vertex(_ k: Int) -> UInt32 {
                if index[k] == .max {
                    let g = grid[k]
                    index[k] = m.addVertex(Float3(Float(g.p.x), Float(g.p.y), side * Float(g.z)), normal: g.n * Float3(1, 1, side), color: horsePaint(g.p))
                }
                return index[k]
            }
            for r in 0..<(rows - 1) {
                for c in 0..<(cols - 1) {
                    let k = r * cols + c, quad = [k, k + 1, k + cols + 1, k + cols]
                    guard quad.contains(where: { inside[$0] }) else { continue }
                    for t in [[quad[0], quad[1], quad[2]], [quad[0], quad[2], quad[3]]] {
                        // points pulled in to the outline can fold a triangle over; leave those out
                        let a = grid[t[0]].p, u = grid[t[1]].p - a, w = grid[t[2]].p - a
                        guard u.x * w.y - u.y * w.x > 1e-10 else { continue }
                        let v = t.map(vertex)
                        m.indices.append(contentsOf: side > 0 ? v : [v[0], v[2], v[1]])
                    }
                }
            }
        }
        // sturdy legs with dark hooves
        typealias Ring = (y: Float, rx: Float, rz: Float, z: Float)
        let shin: [Ring] = [(4.5, 0.10, 0.05, 0), (4.35, 0.42, 0.22, 0), (3.9, 0.70, 0.42, 0), (3.3, 0.80, 0.54, 0), (2.6, 0.72, 0.53, 0),
                            (1.6, 0.56, 0.46, 0), (0.7, 0.52, 0.44, 0), (0.3, 0.50, 0.42, 0)]
        let hoof: [Ring] = [(0.62, 0.58, 0.50, 0), (-0.4, 0.64, 0.55, 0)]
        let sock: [Ring] = [(1.05, 0.56, 0.48, 0), (0.85, 0.56, 0.48, 0)]
        let black = Float3(0.10, 0.09, 0.09), white = Float3(0.96, 0.94, 0.88)
        for x in [Float(-2.55), 1.85] {
            for z in [Float(-0.72), 0.72] {
                let at = Float3(x, 0, z)
                Primitives.loft(into: &m, center: at, rings: shin, sides: 14, color: horseRed)
                Primitives.loft(into: &m, center: at, rings: hoof, sides: 14, color: black)
                Primitives.loft(into: &m, center: at, rings: sock, sides: 14, color: white)
            }
        }
        return m
    }

    private static let horseRed = Float3(0.80, 0.14, 0.07)

    /// Kurbits: saddle, harness, bridle, mane and an eye.
    private static func horsePaint(_ p: Vec2) -> Float3 {
        let white = Float3(0.96, 0.94, 0.88), yellow = Float3(0.98, 0.76, 0.14), green = Float3(0.10, 0.42, 0.22), blue = Float3(0.12, 0.30, 0.62)
        if hypot(p.x - 2.55, p.y - 7.25) < 0.13 { return Float3(0.05, 0.05, 0.06) }
        if hypot(p.x - 2.55, p.y - 7.25) < 0.22 { return white }
        // saddle: a shield hanging over the back
        let sx = (p.x + 0.45) / 1.25, sy = (5.75 - p.y) / 2.05
        let saddle = abs(sx) + max(0, sy - 0.45) * 1.25
        if saddle < 1 {
            if saddle > 0.86 { return yellow }
            if saddle > 0.76 { return white }
            // a flower in the middle
            let f = Vec2(p.x + 0.45, p.y - 4.75), r = f.length, a = atan2(f.y, f.x)
            if r < 0.16 { return yellow }
            if r < 0.34 + 0.20 * cos(a * 6) { return white }
            return blue
        }
        // girth under the saddle and a strap round the chest and rump
        if abs(p.x + 0.45) < 0.16, p.y < 4.2 { return green }
        let strap = 4.35 + 0.05 * (p.x + 0.45) * (p.x + 0.45)
        if abs(p.y - strap) < 0.2 { return abs(p.y - strap) < 0.07 ? yellow : green }
        // dabs of paint on rump and chest
        for c in [Vec2(-2.75, 5.05), Vec2(-2.2, 3.65), Vec2(1.55, 3.6), Vec2(1.55, 5.35)] {
            let r = (p - c).length, a = atan2(p.y - c.y, p.x - c.x)
            if r < 0.1 { return yellow }
            if r < 0.22 + 0.10 * cos(a * 5) { return white }
        }
        // bridle
        let along = (p.x - 2.0) * 0.62 + (7.9 - p.y) * 0.78
        if p.y > 5.8, p.x > 1.9, abs(along - 1.55) < 0.10 || abs(along - 0.75) < 0.09 { return yellow }
        // mane: strokes down the back of the neck
        if p.y > 5.9, p.x < 1.75 - (7.9 - p.y) * 0.32 { return sin(p.y * 9 - p.x * 5) > 0.1 ? Float3(0.10, 0.09, 0.09) : white }
        return horseRed
    }

    private static func smooth(_ pts: [(Double, Double)]) -> [Vec2] {
        RouteBuilder.closedCatmullRom(pts.map { Vec2($0.0, $0.1) }, samplesPerSegment: 5)
    }

    /// Midsummer pole, 13 m: leaves all the way up, a crossbar, two hanging rings and ribbons.
    static func maypole() -> Mesh {
        var m = Mesh()
        var rng = SeededRandom(seed: 624)
        let leaf = [Float3(0.20, 0.42, 0.16), Float3(0.27, 0.50, 0.18), Float3(0.16, 0.35, 0.15)]
        let petals = [Float3(0.98, 0.96, 0.90), Float3(0.98, 0.80, 0.18), Float3(0.36, 0.42, 0.85), Float3(0.92, 0.38, 0.52)]
        func garland(_ a: Float3, _ b: Float3, _ thick: Float, _ step: Float) {
            let v = b - a, len = (v * v).sum().squareRoot(), n = max(1, Int((len / step).rounded(.up)))
            for k in 0...n {
                let p = a + v * (Float(k) / Float(n))
                Primitives.blob(into: &m, center: p, radius: Float3(repeating: thick * Float(rng.range(0.85, 1.25))), color: leaf[k % 3], jitter: 0.3, seed: UInt64(k))
                if k % 2 == 0 {
                    let t = Float(rng.range(0, 2 * .pi)), o = Float3(cos(t), Float(rng.range(-0.4, 0.4)), sin(t)) * thick
                    Primitives.blob(into: &m, center: p + o, radius: Float3(repeating: 0.085), color: petals[Int(rng.unit() * 4) % 4], subdivide: false)
                }
            }
        }
        Primitives.tube(into: &m, from: Float3(0, -0.5, 0), to: Float3(0, 13, 0), radius: 0.14, sides: 8, color: Float3(0.62, 0.50, 0.34))
        garland(Float3(0, 0.6, 0), Float3(0, 12.9, 0), 0.24, 0.34)
        garland(Float3(-2.9, 10, 0), Float3(2.9, 10, 0), 0.22, 0.34)
        // props from the ends of the crossbar up to the pole
        for x in [Float(-1), 1] {
            garland(Float3(x * 2.9, 10, 0), Float3(0, 11.9, 0), 0.15, 0.32)
            let c = Float3(x * 2.4, 8.3, 0), r: Float = 1.15
            Primitives.tube(into: &m, from: Float3(x * 2.4, 10, 0), to: c + Float3(0, r, 0), radius: 0.03, sides: 4, color: petals[0])
            for k in 0..<14 {
                let a = Float(k) / 14 * 2 * .pi, b = Float(k + 1) / 14 * 2 * .pi
                garland(c + Float3(cos(a), sin(a), 0) * r, c + Float3(cos(b), sin(b), 0) * r, 0.17, 0.27)
            }
        }
        // blue and yellow ribbons
        for k in 0..<8 {
            let a = Float(k) / 8 * 2 * .pi, d = Float3(cos(a), 0, sin(a))
            let color = k % 2 == 0 ? Float3(0.05, 0.36, 0.68) : Float3(0.98, 0.80, 0.10)
            var last = Float3(0, 12.6, 0) + d * 0.2
            for s in 1...6 {
                let t = Float(s) / 6, p = Float3(0, 12.6 - 4.6 * t, 0) + d * (0.2 + 0.75 * sin(t * 2.2))
                let w = Float3(-d.z, 0, d.x) * 0.09
                m.addQuad(last - w, last + w, p + w, p - w, color: color)
                m.addQuad(last + w, last - w, p - w, p + w, color: color)
                last = p
            }
        }
        // white and gold finial
        Primitives.blob(into: &m, center: Float3(0, 13.25, 0), radius: Float3(repeating: 0.24), color: petals[1])
        return m
    }
}

extension WildlifeMeshes {
    /// A fairy, 1.7 m: a long dress that dissolves into mist, loose hair and arms held out.
    /// Vertex red is how dense the mist is there.
    public static func fairy(variant: Int) -> Mesh {
        var m = Mesh()
        let c = Float3(1, 1, 1)
        Primitives.loft(into: &m, rings: [(y: 0, rx: 0.52, rz: 0.62, z: -0.16), (y: 0.25, rx: 0.42, rz: 0.48, z: -0.10), (y: 0.6, rx: 0.27, rz: 0.29, z: -0.03),
                                          (y: 0.95, rx: 0.13, rz: 0.11, z: 0), (y: 1.12, rx: 0.12, rz: 0.10, z: 0.01), (y: 1.30, rx: 0.17, rz: 0.10, z: 0.01),
                                          (y: 1.40, rx: 0.08, rz: 0.06, z: 0.01), (y: 1.47, rx: 0.045, rz: 0.045, z: 0.01)], sides: 16, color: c)
        Primitives.smoothSphere(into: &m, center: Float3(0, 1.57, 0.02), radius: 0.1, scale: Float3(0.9, 1.15, 1), color: c)
        // hair flowing out behind
        Primitives.loft(into: &m, rings: [(y: 1.70, rx: 0.05, rz: 0.05, z: -0.02), (y: 1.60, rx: 0.11, rz: 0.08, z: -0.06), (y: 1.40, rx: 0.10, rz: 0.07, z: -0.14),
                                          (y: 1.15, rx: 0.07, rz: 0.05, z: -0.27), (y: 0.95, rx: 0.02, rz: 0.02, z: -0.40)], sides: 10, color: c)
        // hands out towards the neighbours in the ring (which goes along Z)
        let lift = Float(variant % 3) * 0.12
        for s in [Float(-1), 1] {
            Primitives.smoothTube(into: &m, from: Float3(0.05, 1.30, s * 0.10), to: Float3(0.10, 1.22 + lift, s * 0.38), radius: 0.035, endRadius: 0.028, color: c)
            Primitives.smoothTube(into: &m, from: Float3(0.10, 1.22 + lift, s * 0.38), to: Float3(0.06, 1.34 + lift, s * 0.66), radius: 0.028, endRadius: 0.016, color: c)
        }
        m.colors = m.positions.map { Float3(Float(Interp.smoothstep(0.02, 0.75, Double($0.y))), 0, 0) }
        return m
    }
}
