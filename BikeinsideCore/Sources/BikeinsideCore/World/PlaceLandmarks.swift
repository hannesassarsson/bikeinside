import Foundation

/// The well-known silhouettes of Djurgården, simplified by hand. Sizes in metres; +Z is the front.
extension LandmarkMeshes {
    private static let pane = Float3(0.12, 0.16, 0.22)
    private static let light = Float3(1.0, 0.82, 0.45)

    private static func glass(_ m: inout Mesh, _ a: Float3, _ b: Float3, _ color: Float3 = Float3(0.12, 0.16, 0.22)) {
        m.with(.glow) { Primitives.box(into: &$0, min: a, max: b, color: color) }
    }

    /// A roof with a ridge along X, over a box from `a` to `b` in x and z.
    private static func ridge(_ m: inout Mesh, x: ClosedRange<Float>, z: ClosedRange<Float>, y: Float, rise: Float, hip: Float, color: Float3) {
        let x0 = x.lowerBound, x1 = x.upperBound, z0 = z.lowerBound, z1 = z.upperBound, c = (z0 + z1) / 2
        let r0 = Float3(x0 + hip, y + rise, c), r1 = Float3(x1 - hip, y + rise, c)
        m.addQuad(Float3(x0, y, z1), Float3(x1, y, z1), r1, r0, color: color)
        m.addQuad(Float3(x1, y, z0), Float3(x0, y, z0), r0, r1, color: color)
        m.addTriangle(Float3(x1, y, z1), Float3(x1, y, z0), r1, color: color)
        m.addTriangle(Float3(x0, y, z0), Float3(x0, y, z1), r0, color: color)
    }

    /// Square tower with a pointed roof and small windows.
    private static func spire(_ m: inout Mesh, x: Float, z: Float, half: Float, wall: Float, top: Float, color: Float3, roof: Float3, sides: Int = 4) {
        if sides == 4 {
            Primitives.box(into: &m, min: Float3(x - half, -3, z - half), max: Float3(x + half, wall, z + half), color: color)
        } else {
            Primitives.frustum(into: &m, center: Float3(x, -3, z), bottomRadius: half, topRadius: half, height: wall + 3, sides: sides, color: color)
        }
        var cap = Mesh()
        Primitives.frustum(into: &cap, center: Float3(), bottomRadius: half * (sides == 4 ? 1.5 : 1.15), topRadius: 0, height: top - wall, sides: sides, color: roof)
        m.append(cap, transform: MeshTransform(translation: Float3(x, wall, z), yaw: sides == 4 ? .pi / 4 : 0))
        var y: Float = 4
        while y < wall - 2.5 {
            for s in [Float(-1), 1] {
                glass(&m, Float3(x - 0.6, y, z + s * half - 0.08), Float3(x + 0.6, y + 2, z + s * half + 0.08))
                glass(&m, Float3(x + s * half - 0.08, y, z - 0.6), Float3(x + s * half + 0.08, y + 2, z + 0.6))
            }
            y += 5
        }
    }

    /// Long Renaissance palace: a high nave, gables, corner towers and a tall spire in the middle.
    static func nordiskaMuseet() -> Mesh {
        var m = Mesh()
        let stone = Float3(0.76, 0.64, 0.53), pale = Float3(0.86, 0.79, 0.69), slate = Float3(0.25, 0.27, 0.28), copper = Float3(0.34, 0.53, 0.45)
        Primitives.box(into: &m, min: Float3(-62, -4, -15), max: Float3(62, 18, 15), color: stone)
        ridge(&m, x: -63...63, z: -16...16, y: 18, rise: 15, hip: 3, color: slate)
        Primitives.box(into: &m, min: Float3(-62.4, 5.2, -15.4), max: Float3(62.4, 5.8, 15.4), color: pale)
        Primitives.box(into: &m, min: Float3(-62.5, 17.2, -15.5), max: Float3(62.5, 18.1, 15.5), color: pale)
        for k in 0..<15 {
            let x = -56 + Float(k) * 8
            if abs(x) < 11 { continue }
            for s in [Float(-1), 1] {
                glass(&m, Float3(x - 1.3, 1, s * 15 - 0.12), Float3(x + 1.3, 4.2, s * 15 + 0.12))
                Primitives.box(into: &m, min: Float3(x - 1.8, 6.8, s * 15 - 0.1), max: Float3(x + 1.8, 15.4, s * 15 + 0.1), color: pale)
                glass(&m, Float3(x - 1.3, 7.3, s * 15 - 0.2), Float3(x + 1.3, 14.8, s * 15 + 0.2))
            }
        }
        // stepped gables along the roof
        for x in [Float(-40), -24, 24, 40] {
            for s in [Float(-1), 1] {
                for (i, w) in [Float(4.6), 3.4, 2.2, 1.0].enumerated() {
                    let y = 18 + Float(i) * 2.6
                    Primitives.box(into: &m, min: Float3(x - w, y, s * 12.6 - 2.6), max: Float3(x + w, y + 2.6, s * 12.6 + 2.6), color: i == 3 ? pale : stone)
                }
                glass(&m, Float3(x - 0.9, 19.5, s * 15.2 - 0.12), Float3(x + 0.9, 23, s * 15.2 + 0.12))
            }
        }
        for x in [Float(-60), 60] { for z in [Float(-14), 14] { spire(&m, x: x, z: z, half: 4.4, wall: 26, top: 41, color: stone, roof: copper) } }
        // the entrance and its spire
        Primitives.box(into: &m, min: Float3(-11, -4, -18), max: Float3(11, 27, 19), color: stone)
        ridge(&m, x: -11.5...11.5, z: -18.5...19.5, y: 27, rise: 7, hip: 5, color: slate)
        glass(&m, Float3(-3.6, 0, 18.9), Float3(3.6, 9, 19.2))
        for x in [Float(-7.4), 7.4] { glass(&m, Float3(x - 1.4, 8, 18.9), Float3(x + 1.4, 17, 19.2)) }
        glass(&m, Float3(-4, 13, 18.9), Float3(4, 22, 19.2))
        Primitives.box(into: &m, min: Float3(-5, 26, -5), max: Float3(5, 44, 5), color: stone)
        glass(&m, Float3(-1.6, 36, -5.1), Float3(1.6, 41, 5.1)); glass(&m, Float3(-5.1, 36, -1.6), Float3(5.1, 41, 1.6))
        Primitives.loft(into: &m, center: Float3(0, 44, 0), rings: [(0, 6.4, 6.4, 0), (2, 5.2, 5.2, 0), (5, 2.6, 2.6, 0), (7, 2.4, 2.4, 0), (9, 2.9, 2.9, 0), (11, 1.2, 1.2, 0), (20, 0.15, 0.15, 0)],
                        sides: 8, color: copper)
        return m
    }

    /// Dark angular copper roofs over a warship, whose masts stick up through them.
    static func vasamuseet() -> Mesh {
        var m = Mesh()
        let copper = Float3(0.30, 0.42, 0.36), wall = Float3(0.20, 0.17, 0.16), ochre = Float3(0.58, 0.36, 0.18), wood = Float3(0.35, 0.22, 0.13)
        for (x0, x1, z0, z1, y, rise) in [(Float(-62), Float(-14), Float(-30), Float(26), Float(12), Float(9)), (-34, 40, -20, 30, 20, 14), (10, 62, -32, 20, 13, 10)] {
            Primitives.box(into: &m, min: Float3(x0, -4, z0), max: Float3(x1, y, z1), color: wall)
            Primitives.box(into: &m, min: Float3(x0 - 0.2, y - 3, z0 - 0.2), max: Float3(x1 + 0.2, y - 1.6, z1 + 0.2), color: ochre)
            ridge(&m, x: (x0 - 2)...(x1 + 2), z: (z0 - 2)...(z1 + 2), y: y, rise: rise, hip: 14, color: copper)
            var x = x0 + 5
            while x < x1 - 4 {
                glass(&m, Float3(x, 1, z1 - 0.1), Float3(x + 3, 4, z1 + 0.15)); glass(&m, Float3(x, 1, z0 - 0.15), Float3(x + 3, 4, z0 + 0.1))
                x += 7
            }
        }
        for (x, top) in [(Float(-20), Float(43)), (4, 52), (26, 39)] {
            Primitives.tube(into: &m, from: Float3(x, 24, 4), to: Float3(x, top, 4), radius: 0.7, color: wood)
            Primitives.tube(into: &m, from: Float3(x, top, 4), to: Float3(x, top + 6, 4), radius: 0.3, sides: 5, color: wood)
            for (y, w) in [(top - 5, Float(7)), (top + 1, 4.5)] { Primitives.tube(into: &m, from: Float3(x, y, 4 - w), to: Float3(x, y, 4 + w), radius: 0.3, sides: 5, color: wood) }
            for s in [Float(-1), 1] { for d in [Float(-1), 1] { Primitives.tube(into: &m, from: Float3(x + d * 7, 27, 4 + s * 9), to: Float3(x, top, 4), radius: 0.09, sides: 3, color: wood) } }
            m.addQuad(Float3(x, top + 4.2, 4), Float3(x, top + 4.2, 9), Float3(x, top + 6.4, 9), Float3(x, top + 6.4, 4), color: Float3(0.05, 0.30, 0.62))
            m.addQuad(Float3(x, top + 4.2, 9), Float3(x, top + 4.2, 4), Float3(x, top + 6.4, 4), Float3(x, top + 6.4, 9), color: Float3(0.05, 0.30, 0.62))
        }
        return m
    }

    /// 155 m television tower: a square concrete shaft with wider floors high up.
    static func kaknastornet() -> Mesh {
        var m = Mesh()
        let concrete = Float3(0.62, 0.59, 0.54), shade = Float3(0.50, 0.47, 0.43)
        Primitives.box(into: &m, min: Float3(-24, -3, -18), max: Float3(24, 9, 18), color: shade)
        for x in stride(from: Float(-21), to: 22, by: 6) { glass(&m, Float3(x, 3, -18.1), Float3(x + 3.5, 6.5, 18.1)) }
        Primitives.box(into: &m, min: Float3(-7.5, 0, -7.5), max: Float3(7.5, 108, 7.5), color: concrete)
        // deep vertical grooves and narrow windows
        for k in -2...2 {
            let c = Float(k) * 2.9
            for s in [Float(-1), 1] {
                Primitives.box(into: &m, min: Float3(c - 0.45, 9, s * 7.5 - 0.35), max: Float3(c + 0.45, 108, s * 7.5 + 0.35), color: shade)
                Primitives.box(into: &m, min: Float3(s * 7.5 - 0.35, 9, c - 0.45), max: Float3(s * 7.5 + 0.35, 108, c + 0.45), color: shade)
            }
        }
        for y in stride(from: Float(18), to: 104, by: 9) {
            for s in [Float(-1), 1] { glass(&m, Float3(0.7, y, s * 7.6 - 0.1), Float3(2.2, y + 2, s * 7.6 + 0.1)); glass(&m, Float3(s * 7.6 - 0.1, y, 0.7), Float3(s * 7.6 + 0.1, y + 2, 2.2)) }
        }
        var y: Float = 108
        for (half, h) in [(Float(10.5), Float(5)), (12, 5), (12, 5), (10.5, 4.5), (8, 5)] {
            var floor = Mesh()
            Primitives.box(into: &floor, min: Float3(-half, 0, -half), max: Float3(half, h - 0.5, half), color: concrete, bottom: true)
            glass(&floor, Float3(-half - 0.1, 1.5, -half + 1), Float3(half + 0.1, 3.4, half - 1)); glass(&floor, Float3(-half + 1, 1.5, -half - 0.1), Float3(half - 1, 3.4, half + 0.1))
            m.append(floor, transform: MeshTransform(translation: Float3(0, y, 0), yaw: half == 12 ? .pi / 4 : 0))
            y += h
        }
        Primitives.box(into: &m, min: Float3(-3, y, -3), max: Float3(3, y + 6, 3), color: shade)
        Primitives.tube(into: &m, from: Float3(0, y + 6, 0), to: Float3(0, 155, 0), radius: 0.7, sides: 6, color: Float3(0.78, 0.25, 0.18))
        for (a, b) in [(Float(136), Float(0)), (141, 1.6), (146, 0.8)] { Primitives.tube(into: &m, from: Float3(cos(b) * -3, a, sin(b) * -3), to: Float3(cos(b) * 3, a, sin(b) * 3), radius: 0.2, sides: 4, color: white) }
        m.with(.glow) { Primitives.blob(into: &$0, center: Float3(0, 155.4, 0), radius: Float3(0.9, 0.9, 0.9), color: Float3(1, 0.15, 0.1)) }
        return m
    }

    /// Red-brick lookout tower with a round top and four turrets, on the hill of Skansen.
    static func bredablick() -> Mesh {
        var m = Mesh()
        let brick = Float3(0.58, 0.27, 0.19), copper = Float3(0.36, 0.55, 0.47)
        spire(&m, x: 0, z: 0, half: 5.2, wall: 22, top: 33, color: brick, roof: copper, sides: 12)
        Primitives.frustum(into: &m, center: Float3(0, 18, 0), bottomRadius: 5.2, topRadius: 6.6, height: 1.5, sides: 12, color: white)
        for x in [Float(-1), 1] { for z in [Float(-1), 1] { spire(&m, x: x * 5, z: z * 5, half: 1.9, wall: 17, top: 24, color: brick, roof: copper, sides: 8) } }
        return m
    }

    /// The amusement park by the water: the star flyer (121 m), the free fall (80 m), the catapult,
    /// a steel roller coaster, a big wheel and a chain carousel. The origin is the star flyer.
    static func gronaLund() -> Mesh {
        var m = Mesh()
        let steel = Float3(0.88, 0.88, 0.90), blue = Float3(0.15, 0.40, 0.72), pink = Float3(0.88, 0.25, 0.45), yellow = Float3(0.96, 0.78, 0.22)
        func bulbs(_ list: [Float3], _ color: Float3, _ r: Float = 0.35) {
            m.with(.glow) { g in for p in list { Primitives.box(into: &g, min: p - Float3(repeating: r), max: p + Float3(repeating: r), color: color) } }
        }
        func lattice(_ c: Float3, half: Float, height: Float, a: Float3, b: Float3) {
            let step: Float = 5
            for (x, z) in [(-half, -half), (half, -half), (half, half), (-half, half)] { Primitives.tube(into: &m, from: c + Float3(x, -3, z), to: c + Float3(x, height, z), radius: 0.22, sides: 5, color: a) }
            var y: Float = 0, k = 0
            while y < height - 1 {
                let col = (k / 2) % 2 == 0 ? a : b, t = min(y + step, height)
                let q = [Float3(-half, 0, -half), Float3(half, 0, -half), Float3(half, 0, half), Float3(-half, 0, half)]
                for i in 0..<4 {
                    let u = q[i], v = q[(i + 1) % 4]
                    Primitives.tube(into: &m, from: c + u + Float3(0, k % 2 == 0 ? y : t, 0), to: c + v + Float3(0, k % 2 == 0 ? t : y, 0), radius: 0.13, sides: 4, color: col)
                    Primitives.tube(into: &m, from: c + u + Float3(0, t, 0), to: c + v + Float3(0, t, 0), radius: 0.13, sides: 4, color: col)
                }
                y = t; k += 1
            }
        }
        // the star flyer
        lattice(Float3(), half: 1.6, height: 118, a: steel, b: blue)
        Primitives.frustum(into: &m, center: Float3(0, 118, 0), bottomRadius: 2.4, topRadius: 0, height: 5, sides: 8, color: yellow)
        let ring: Float = 78
        for k in 0..<12 {
            let a = Float(k) / 12 * 2 * .pi, d = Float3(cos(a), 0, sin(a))
            Primitives.tube(into: &m, from: Float3(0, ring + 3, 0) + d * 1.6, to: Float3(0, ring, 0) + d * 7, radius: 0.16, sides: 4, color: yellow)
            Primitives.tube(into: &m, from: Float3(0, ring, 0) + d * 7, to: Float3(0, ring - 9, 0) + d * 11.5, radius: 0.05, sides: 3, color: steel)
            Primitives.box(into: &m, min: Float3(0, ring - 9.9, 0) + d * 11.5 - Float3(0.6, 0.4, 0.6), max: Float3(0, ring - 9, 0) + d * 11.5 + Float3(0.6, 0.4, 0.6), color: k % 2 == 0 ? pink : blue)
        }
        bulbs((0..<23).map { Float3(1.9 * ($0 % 2 == 0 ? 1 : -1), Float($0) * 5 + 4, 1.9) }, light)
        // the free fall
        let fall = Float3(41, 0, -32)
        lattice(fall, half: 1.9, height: 78, a: pink, b: steel)
        Primitives.box(into: &m, min: fall + Float3(-4, 78, -4), max: fall + Float3(4, 80, 4), color: yellow)
        Primitives.box(into: &m, min: fall + Float3(-3.6, 46, -3.6), max: fall + Float3(3.6, 48, 3.6), color: blue)
        bulbs((0..<15).map { fall + Float3(2.2, Float($0) * 5 + 4, 2.2) }, Float3(1, 0.45, 0.6))
        // the catapult
        for s in [Float(-1), 1] { lattice(Float3(-72 + s * 4.5, 0, -16), half: 0.9, height: 53, a: yellow, b: steel) }
        bulbs([Float3(-76.5, 54, -16), Float3(-67.5, 54, -16)], light, 0.7)
        // the roller coaster: a closed track with hills, dips and a few sharp turns
        let n = 220, c = Float3(-45, 0, -6)
        func at(_ k: Int) -> Float3 {
            let t = Float(k % n) / Float(n) * 2 * .pi
            let r = 24 + 6 * sin(3 * t + 0.6), y = 13 + 9 * sin(t - 0.4) + 5 * sin(4 * t) + 3 * sin(7 * t + 1)
            return c + Float3(cos(2 * t) * r * 0.9 + 9 * cos(t), max(y, 3), sin(2 * t) * r * 0.62 + 6 * sin(t))
        }
        for k in 0..<n {
            let a = at(k), b = at(k + 1), dir = Mesh.normalize(b - a), side = Mesh.normalize(Primitives.cross(dir, Float3(0, 1, 0))) * 0.55
            for s in [Float(-1), 1] { Primitives.tube(into: &m, from: a + side * s, to: b + side * s, radius: 0.13, sides: 4, color: blue) }
            Primitives.tube(into: &m, from: a - side, to: a + side, radius: 0.09, sides: 3, color: steel)
            if k % 9 == 0 { Primitives.tube(into: &m, from: Float3(a.x, -3, a.z), to: a, radius: 0.22, sides: 5, color: steel) }
            if (60..<66).contains(k) || (170..<176).contains(k) { Primitives.box(into: &m, min: a + Float3(-0.8, 0.2, -0.8), max: a + Float3(0.8, 1.3, 0.8), color: pink) }
        }
        bulbs(stride(from: 0, to: n, by: 6).map { at($0) + Float3(0, 0.6, 0) }, light, 0.22)
        // the big wheel
        let hub = Float3(78, 16, -52)
        for s in [Float(-1), 1] {
            for x in [Float(-6), 6] { Primitives.tube(into: &m, from: Float3(hub.x + x, -3, hub.z + s * 2.4), to: hub + Float3(0, 0, s * 1.6), radius: 0.3, sides: 5, color: steel) }
            for k in 0..<16 {
                let a = Float(k) / 16 * 2 * .pi, b = Float(k + 1) / 16 * 2 * .pi
                let p = hub + Float3(cos(a) * 13, sin(a) * 13, s * 1.4), q = hub + Float3(cos(b) * 13, sin(b) * 13, s * 1.4)
                Primitives.tube(into: &m, from: p, to: q, radius: 0.15, sides: 4, color: pink)
                Primitives.tube(into: &m, from: hub + Float3(0, 0, s * 1.4), to: p, radius: 0.08, sides: 3, color: steel)
            }
        }
        for k in 0..<16 {
            let a = Float(k) / 16 * 2 * .pi, p = hub + Float3(cos(a) * 13, sin(a) * 13 - 1, 0)
            Primitives.box(into: &m, min: p - Float3(0.9, 0.9, 0.9), max: p + Float3(0.9, 0.7, 0.9), color: [blue, yellow, pink, white][k % 4], bottom: true)
        }
        bulbs((0..<32).map { let a = Float($0) / 32 * 2 * .pi; return hub + Float3(cos(a) * 13, sin(a) * 13, 1.7) }, light, 0.25)
        // the chain carousel
        let car = Float3(-104, 0, -27)
        Primitives.tube(into: &m, from: car + Float3(0, -3, 0), to: car + Float3(0, 12, 0), radius: 1.1, color: white)
        Primitives.frustum(into: &m, center: car + Float3(0, 11, 0), bottomRadius: 7.5, topRadius: 0, height: 4, sides: 16, color: pink)
        Primitives.frustum(into: &m, center: car + Float3(0, 9.8, 0), bottomRadius: 7, topRadius: 7.5, height: 1.2, sides: 16, color: yellow)
        for k in 0..<16 {
            let a = Float(k) / 16 * 2 * .pi, d = Float3(cos(a), 0, sin(a))
            Primitives.tube(into: &m, from: car + d * 6.6 + Float3(0, 10, 0), to: car + d * 8.6 + Float3(0, 4.4, 0), radius: 0.04, sides: 3, color: steel)
            Primitives.box(into: &m, min: car + d * 8.6 + Float3(-0.3, 3.8, -0.3), max: car + d * 8.6 + Float3(0.3, 4.4, 0.3), color: blue)
        }
        bulbs((0..<16).map { let a = Float($0) / 16 * 2 * .pi; return car + Float3(cos(a) * 7.4, 11, sin(a) * 7.4) }, light, 0.2)
        return m
    }

    /// A stone and iron bridge under the road: arches, railings with lamps and, on a long one, four columns with statues.
    static func bridge(route: Route, over range: ClosedRange<Int>, water: Double) -> Mesh {
        var m = Mesh()
        let n = route.points.count, extra = Int(14 / route.spacing)
        let long = Double(range.count) * route.spacing > 45
        let granite = Float3(0.62, 0.58, 0.54), iron = Float3(0.20, 0.36, 0.40), gold = Float3(0.85, 0.68, 0.25), bronze = Float3(0.28, 0.42, 0.36)
        let half = Float(Terrain.roadHalfWidth) + 2.2
        let ids = Array((range.lowerBound - extra)...(range.upperBound + extra))
        func at(_ i: Int, _ side: Float, _ y: Float) -> Float3 {
            let k = ((i % n) + n) % n, p = route.points[k], h = route.headings[k]
            return Float3(Float(p.x) - Float(h.y) * side, Float(p.y) + y, Float(p.z) + Float(h.x) * side)
        }
        let w = Float(water), spans = long ? 3 : 1, count = ids.count - 1
        for s in [Float(-1), 1] {
            func quad(_ a: Float3, _ b: Float3, _ c: Float3, _ d: Float3, _ color: Float3) { // both faces, so either travel direction works
                m.addQuad(a, b, c, d, color: color); m.addQuad(d, c, b, a, color: color)
            }
            for (k, i) in ids.dropLast().enumerated() {
                let a = at(i, s * half, 0), b = at(i + 1, s * half, 0)
                // pavement beside the road
                let ia = at(i, s * (half - 2.3), 0), ib = at(i + 1, s * (half - 2.3), 0), up = Float3(0, 0.14, 0)
                m.addQuad(a + up, b + up, ib + up, ia + up, color: granite); m.addQuad(ia + up, ib + up, b + up, a + up, color: granite)
                quad(ia - up, ib - up, ib + up, ia + up, granite)
                if k == 0 || k == count - 1 { // close the ends
                    let (o, i) = k == 0 ? (a, ia) : (b, ib)
                    quad(i - Float3(0, 4, 0), o - Float3(0, 4, 0), o + up, i + up, granite)
                }
                // the side: a deep beam whose lower edge follows the arches
                func soffit(_ k: Int) -> Float {
                    let t = (Float(k - extra) / Float(max(count - 2 * extra, 1)) * Float(spans)).truncatingRemainder(dividingBy: 1), u = 2 * t - 1
                    if k <= extra || k >= count - extra { return -4 } // solid abutment on land
                    return -0.9 - (1 - max(0, 1 - u * u).squareRoot()) * 3.2
                }
                quad(a + Float3(0, max(soffit(k), w - 1 - a.y), 0), b + Float3(0, max(soffit(k + 1), w - 1 - b.y), 0), b + up, a + up, iron)
                quad(a + Float3(0, 1.10, 0), b + Float3(0, 1.10, 0), b + Float3(0, 1.22, 0), a + Float3(0, 1.22, 0), iron)
                quad(a + Float3(0, 0.55, 0), b + Float3(0, 0.55, 0), b + Float3(0, 0.62, 0), a + Float3(0, 0.62, 0), gold)
                Primitives.tube(into: &m, from: a, to: a + Float3(0, 1.2, 0), radius: 0.05, sides: 4, color: iron)
                if k % 8 == 4 { m.append(streetLamp(), transform: MeshTransform(translation: a, yaw: atan2(-(a.x - ia.x), -(a.z - ia.z)))) }
            }
        }
        // underside and piers
        for i in ids.dropLast() {
            let y: Float = -0.55
            m.addQuad(at(i, -half, y), at(i + 1, -half, y), at(i + 1, half, y), at(i, half, y), color: iron * 0.7)
            m.addQuad(at(i, half, y), at(i + 1, half, y), at(i + 1, -half, y), at(i, -half, y), color: iron * 0.7)
        }
        for k in 0...spans {
            let i = ids[0] + extra + k * (count - 2 * extra) / spans
            let a = at(i, -half - 0.6, 0), b = at(i, half + 0.6, 0), across = b - a, yaw = atan2(across.x, across.z), length = (across * across).sum().squareRoot()
            var pier = Mesh()
            Primitives.box(into: &pier, min: Float3(-1.1, w - 6 - a.y, -length / 2), max: Float3(1.1, -0.6, length / 2), color: granite)
            m.append(pier, transform: MeshTransform(translation: (a + b) * 0.5, yaw: yaw))
            if long, k == 0 || k == spans {
                for p in [a, b] {
                    Primitives.box(into: &m, min: p + Float3(-0.9, -1, -0.9), max: p + Float3(0.9, 1.8, 0.9), color: granite)
                    Primitives.tube(into: &m, from: p + Float3(0, 1.8, 0), to: p + Float3(0, 6.2, 0), radius: 0.5, sides: 10, color: granite)
                    Primitives.box(into: &m, min: p + Float3(-0.75, 6.2, -0.75), max: p + Float3(0.75, 6.7, 0.75), color: granite)
                    Primitives.loft(into: &m, center: p + Float3(0, 6.7, 0), rings: [(0, 0.5, 0.45, 0), (1.0, 0.36, 0.32, 0), (1.7, 0.46, 0.30, 0), (2.0, 0.16, 0.16, 0), (2.2, 0.20, 0.20, 0), (2.5, 0.08, 0.08, 0)], sides: 8, color: bronze)
                    Primitives.tube(into: &m, from: p + Float3(0.5, 6.8, 0), to: p + Float3(0.5, 9.7, 0), radius: 0.05, sides: 4, color: bronze)
                }
            }
        }
        return m
    }

    // MARK: Österlen

    /// A gable in the plane x = `x` whose edge climbs to the ridge in steps.
    private static func steppedGable(_ m: inout Mesh, x: Float, z: Float, half: Float, y: Float, rise: Float, steps: Int, color: Float3, cap: Float3) {
        let h = rise / Float(steps)
        for i in 0..<steps {
            let w = half * (1 - Float(i) / Float(steps)) + 0.25, y0 = y + Float(i) * h
            Primitives.box(into: &m, min: Float3(x - 0.45, y0 - 0.02, z - w), max: Float3(x + 0.45, y0 + h, z + w), color: color)
            Primitives.box(into: &m, min: Float3(x - 0.6, y0 + h, z - w - 0.1), max: Float3(x + 0.6, y0 + h + 0.18, z + w + 0.1), color: cap)
        }
    }

    /// Glimmingehus (1499): a tall stone box with tiny windows, stepped gables and a tiled roof.
    static func glimmingehus() -> Mesh {
        var m = Mesh()
        let stone = Float3(0.60, 0.57, 0.51), pale = Float3(0.72, 0.68, 0.60), tile = Float3(0.47, 0.25, 0.18)
        Primitives.box(into: &m, min: Float3(-15, -3, -6), max: Float3(15, 17, 6), color: stone)
        ridge(&m, x: -14.7...14.7, z: -6.4...6.4, y: 16.9, rise: 8, hip: 0, color: tile)
        for x in [Float(-15), 15] { steppedGable(&m, x: x * 0.985, z: 0, half: 6, y: 17, rise: 9.4, steps: 7, color: stone, cap: pale) }
        for s in [Float(-1), 1] {
            for (y, xs, w, h) in [(Float(2.6), [Float(-10), -3, 5, 11], Float(0.22), Float(1.0)), (6.6, [-11, -5, 2, 9], 0.5, 1.5), (10.8, [-10, -4, 4, 10], 0.65, 1.7),
                                  (14.6, [-12, -8, -4, 0, 4, 8, 12], 0.35, 0.8)] {
                for x in xs {
                    Primitives.box(into: &m, min: Float3(x - w - 0.25, y - 0.25, s * 6 - 0.06), max: Float3(x + w + 0.25, y + h + 0.25, s * 6 + 0.06), color: pale)
                    glass(&m, Float3(x - w, y, s * 6 - 0.1), Float3(x + w, y + h, s * 6 + 0.1))
                }
            }
            for (y, z) in [(Float(6.6), Float(-2)), (10.8, 2), (19, 0)] {
                Primitives.box(into: &m, min: Float3(s * 15.3 - 0.06, y - 0.25, z - 0.8), max: Float3(s * 15.3 + 0.06, y + 1.7, z + 0.8), color: pale)
                glass(&m, Float3(s * 15.3 - 0.1, y, z - 0.55), Float3(s * 15.3 + 0.1, y + 1.45, z + 0.55))
            }
        }
        // the door, and cornerstones
        Primitives.box(into: &m, min: Float3(-1.5, -1, 5.9), max: Float3(1.5, 3.6, 6.12), color: pale)
        Primitives.box(into: &m, min: Float3(-1, -1, 5.9), max: Float3(1, 3, 6.2), color: Float3(0.25, 0.17, 0.11))
        for x in [Float(-15), 15] { for z in [Float(-6), 6] { Primitives.box(into: &m, min: Float3(x - 0.5, -2, z - 0.5), max: Float3(x + 0.5, 17, z + 0.5), color: pale * 0.96) } }
        return m
    }

    /// Medieval village church of Skåne, limewashed or (in Simrishamn) bare sandstone: nave along X, chancel in the east, tower with stepped gables in the west.
    static func steppedChurch(stone: Bool) -> Mesh {
        var m = Mesh()
        let wall = stone ? Float3(0.68, 0.60, 0.49) : Float3(0.94, 0.93, 0.89), tile = Float3(0.55, 0.27, 0.19), lead = Float3(0.34, 0.35, 0.36)
        let k: Float = stone ? 1.25 : 1, roof = stone ? lead : tile
        Primitives.box(into: &m, min: Float3(-8, -2, -4.4), max: Float3(7, 6.2, 4.4), color: wall)
        ridge(&m, x: -8...7.2, z: -4.8...4.8, y: 6.1, rise: 4.6, hip: 0, color: roof)
        steppedGable(&m, x: 7, z: 0, half: 4.4, y: 6.2, rise: 5.2, steps: 5, color: wall, cap: roof)
        Primitives.box(into: &m, min: Float3(7, -2, -3.1), max: Float3(12.5, 4.8, 3.1), color: wall)
        ridge(&m, x: 7...12.9, z: -3.5...3.5, y: 4.7, rise: 3.2, hip: 1.6, color: roof)
        // the tower, its saddle roof across the nave's direction of travel
        Primitives.box(into: &m, min: Float3(-14.4, -2, -3.6), max: Float3(-7.6, 14, 3.6), color: wall)
        ridge(&m, x: -14.2...(-7.8), z: -3.9...3.9, y: 13.9, rise: 4.4, hip: 0, color: roof)
        for x in [Float(-14.2), -7.8] { steppedGable(&m, x: x, z: 0, half: 3.6, y: 14, rise: 5.4, steps: 5, color: wall, cap: roof) }
        for s in [Float(-1), 1] {
            for x in [Float(-5.5), -1, 3.5] { glass(&m, Float3(x - 0.55, 2.2, s * 4.4 - 0.1), Float3(x + 0.55, 4.8, s * 4.4 + 0.1)) }
            glass(&m, Float3(9.2, 1.8, s * 3.1 - 0.1), Float3(10.2, 3.8, s * 3.1 + 0.1))
            for x in [Float(-12), -10] { glass(&m, Float3(x - 0.45, 10.4, s * 3.6 - 0.1), Float3(x + 0.45, 12.4, s * 3.6 + 0.1)) } // belfry
        }
        glass(&m, Float3(-14.5, 10.4, -0.5), Float3(-14.3, 12.4, 0.5))
        Primitives.box(into: &m, min: Float3(-14.5, -1, -0.9), max: Float3(-14.3, 2.6, 0.9), color: Float3(0.28, 0.20, 0.14))
        var out = Mesh()
        out.append(m, transform: MeshTransform(translation: Float3(), yaw: 0, uniformScale: k))
        return out
    }

    // MARK: Ystad

    /// Sankta Maria in Ystad: a brick basilica with lower aisles and a stout tower in the west under a green copper spire.
    static func brickChurch() -> Mesh {
        var m = Mesh()
        let brick = Float3(0.56, 0.27, 0.19), pale = Float3(0.88, 0.85, 0.78), tile = Float3(0.46, 0.23, 0.17), copper = Float3(0.36, 0.55, 0.47)
        Primitives.box(into: &m, min: Float3(-12, -2, -5.5), max: Float3(16, 15, 5.5), color: brick)
        ridge(&m, x: -12...16.4, z: -6...6, y: 14.9, rise: 7, hip: 0, color: tile)
        steppedGable(&m, x: 16, z: 0, half: 5.5, y: 15, rise: 7.8, steps: 6, color: brick, cap: pale)
        Primitives.box(into: &m, min: Float3(16, -2, -4.6), max: Float3(25, 11, 4.6), color: brick)
        ridge(&m, x: 16...25.4, z: -5...5, y: 10.9, rise: 5, hip: 3, color: tile)
        for s in [Float(-1), 1] {
            Primitives.box(into: &m, min: Float3(-12, -2, min(s * 5.5, s * 11)), max: Float3(14, 8, max(s * 5.5, s * 11)), color: brick)
            // the aisle's lean-to roof, closed at its ends
            let a = Float3(-12.3, 7.9, s * 11.5), b = Float3(14.3, 7.9, s * 11.5), c = Float3(14.3, 11.6, s * 5.4), d = Float3(-12.3, 11.6, s * 5.4)
            m.addQuad(a, b, c, d, color: tile); m.addQuad(d, c, b, a, color: tile)
            for x in [Float(-12), 14] {
                let p = Float3(x, 7.9, s * 11), q = Float3(x, 7.9, s * 5.4), r = Float3(x, 11.4, s * 5.4)
                m.addQuad(p, q, r, r, color: brick); m.addQuad(r, r, q, p, color: brick)
            }
            for x in stride(from: Float(-9), through: 11, by: 5) {
                glass(&m, Float3(x - 0.8, 2, s * 11 - 0.1), Float3(x + 0.8, 6.2, s * 11 + 0.1))
                glass(&m, Float3(x - 0.6, 12, s * 5.5 - 0.1), Float3(x + 0.6, 14, s * 5.5 + 0.1))
            }
            for x in [Float(18.5), 22] { glass(&m, Float3(x - 0.7, 3, s * 4.6 - 0.1), Float3(x + 0.7, 8.6, s * 4.6 + 0.1)) }
        }
        Primitives.box(into: &m, min: Float3(-23, -2, -5.8), max: Float3(-11.4, 30, 5.8), color: brick)
        for y in [Float(11), 20, 29.4] { Primitives.box(into: &m, min: Float3(-23.3, y, -6.1), max: Float3(-11.1, y + 0.6, 6.1), color: pale) }
        for s in [Float(-1), 1] {
            for x in [Float(-19.6), -14.8] { glass(&m, Float3(x - 0.9, 22.5, s * 5.8 - 0.1), Float3(x + 0.9, 27.5, s * 5.8 + 0.1)) }
            glass(&m, Float3(-18, 13, s * 5.8 - 0.1), Float3(-16.4, 17, s * 5.8 + 0.1))
            let x: Float = s < 0 ? -23 : -11.4
            for z in [Float(-2.5), 2.5] { glass(&m, Float3(x - 0.1, 22.5, z - 0.9), Float3(x + 0.1, 27.5, z + 0.9)) }
        }
        Primitives.box(into: &m, min: Float3(-23.2, -1, -1.6), max: Float3(-22.9, 4.6, 1.6), color: Float3(0.26, 0.18, 0.12))
        let top = Float3(-17.2, 30, 0)
        Primitives.frustum(into: &m, center: top, bottomRadius: 7.6, topRadius: 3.4, height: 4, sides: 8, color: copper)
        Primitives.frustum(into: &m, center: top + Float3(0, 4, 0), bottomRadius: 2.9, topRadius: 2.9, height: 3.4, sides: 8, color: copper * 0.8)
        Primitives.frustum(into: &m, center: top + Float3(0, 7.4, 0), bottomRadius: 3.7, topRadius: 0, height: 12, sides: 8, color: copper)
        Primitives.tube(into: &m, from: top + Float3(0, 19, 0), to: top + Float3(0, 22, 0), radius: 0.12, sides: 4, color: Float3(0.85, 0.68, 0.25))
        return m
    }

    /// Ales stenar: 59 standing stones in the outline of a ship, 67 m long and 19 m wide, tallest in stem and stern.
    /// In world coordinates: each stone finds its own ground.
    static func stoneShip(at center: Float3, yaw: Float, ground: (Double, Double) -> Double) -> Mesh {
        var m = Mesh()
        var rng = SeededRandom(seed: 0xA1E5)
        var spots: [(Float, Float, Float)] = [(-33.5, 0, 3.3), (33.5, 0, 2.7), (-27, 0, 0.9)] // along, across, height
        for s in [Float(-1), 1] {
            for k in 0..<28 {
                let u = (Float(k) + 0.5) / 28 * 2 - 1
                spots.append((u * 33, s * 9.5 * (1 - pow(abs(u), 2.2)), 1.25 + 0.7 * pow(abs(u), 3) + Float(rng.range(-0.25, 0.35))))
            }
        }
        for (x, z, h) in spots {
            let px = center.x + x * cos(yaw) + z * sin(yaw), pz = center.z - x * sin(yaw) + z * cos(yaw)
            let wide = Float(rng.range(0.42, 0.62)), shade = Float(rng.range(0.85, 1.1))
            var stone = Mesh()
            Primitives.loft(into: &stone, center: Float3(), rings: [(-0.8, wide, wide * 0.62, 0), (h * 0.35, wide * 1.04, wide * 0.6, 0.02), (h * 0.75, wide * 0.84, wide * 0.5, 0.05),
                                                                   (h * 0.95, wide * 0.5, wide * 0.32, 0.03), (h, wide * 0.12, wide * 0.1, 0)], sides: 7, color: Float3(0.50, 0.49, 0.47) * shade)
            m.append(stone, transform: MeshTransform(translation: Float3(px, Float(ground(Double(px), Double(pz))), pz),
                                                     yaw: yaw + atan2(-z, x) * 0.15 + Float(rng.range(-0.25, 0.25))))
        }
        return m
    }

    /// Dutch-style mill: a shingled eight-sided tower on a white base, a cap and four lattice sails towards +Z.
    static func smockMill() -> Mesh {
        var m = Mesh()
        let base = Float3(0.90, 0.88, 0.83), shingle = Float3(0.36, 0.30, 0.25), dark = Float3(0.20, 0.17, 0.15), white = Float3(0.92, 0.91, 0.87)
        Primitives.frustum(into: &m, center: Float3(0, -1.5, 0), bottomRadius: 5, topRadius: 4.8, height: 5, sides: 8, color: base)
        Primitives.frustum(into: &m, center: Float3(0, 3.4, 0), bottomRadius: 6.6, topRadius: 6.6, height: 0.25, sides: 16, color: shingle, capTop: true)
        Primitives.frustum(into: &m, center: Float3(0, 3.4, 0), bottomRadius: 6.6, topRadius: 0, height: -0.01, sides: 16, color: dark)
        for k in 0..<16 {
            let a = Float(k) / 16 * 2 * .pi, b = Float(k + 1) / 16 * 2 * .pi
            let p = Float3(cos(a) * 6.4, 3.6, sin(a) * 6.4), q = Float3(cos(b) * 6.4, 3.6, sin(b) * 6.4), up = Float3(0, 1, 0)
            Primitives.tube(into: &m, from: p, to: p + up, radius: 0.06, sides: 4, color: white)
            Primitives.tube(into: &m, from: p + up, to: q + up, radius: 0.06, sides: 4, color: white)
        }
        Primitives.frustum(into: &m, center: Float3(0, 3.5, 0), bottomRadius: 4.6, topRadius: 3, height: 9.5, sides: 8, color: shingle)
        Primitives.frustum(into: &m, center: Float3(0, 13, 0), bottomRadius: 3.3, topRadius: 2.6, height: 1.6, sides: 12, color: dark)
        Primitives.frustum(into: &m, center: Float3(0, 14.6, 0), bottomRadius: 2.6, topRadius: 0, height: 1.7, sides: 12, color: dark)
        for y in [Float(5.5), 9] { glass(&m, Float3(-0.5, y, 3.4), Float3(0.5, y + 1.3, 4.6 - (y - 3.5) * 0.17)) }
        let hub = Float3(0, 13.6, 4.4)
        Primitives.tube(into: &m, from: Float3(0, 13.6, 2), to: hub + Float3(0, 0, 0.4), radius: 0.35, sides: 8, color: dark)
        for k in 0..<4 {
            let a = Float(k) * .pi / 2 + 0.5, dir = Float3(cos(a), sin(a), 0), side = Float3(-sin(a), cos(a), 0)
            Primitives.tube(into: &m, from: hub, to: hub + dir * 9.4, radius: 0.13, sides: 4, color: white)
            Primitives.tube(into: &m, from: hub + dir * 1.8 + side * 1.7, to: hub + dir * 9.4 + side * 1.7, radius: 0.06, sides: 4, color: white)
            for j in 0..<9 {
                let r = 1.8 + Float(j) * 0.95
                Primitives.tube(into: &m, from: hub + dir * r, to: hub + dir * r + side * 1.7, radius: 0.045, sides: 3, color: white)
            }
        }
        return m
    }

    /// Pollard willow: a stout, knobbly trunk and straight shoots. The leaves are planted on top (see `WorldBuilder`).
    static func pollardWillow(variant: Int) -> Mesh {
        var m = Mesh()
        var rng = SeededRandom(seed: 0x9111 &+ UInt64(variant))
        let bark = Float3(0.34, 0.29, 0.22)
        Primitives.frustum(into: &m, center: Float3(0, -0.3, 0), bottomRadius: 0.42, topRadius: 0.30, height: 2.1, sides: 7, color: bark)
        Primitives.blob(into: &m, center: Float3(0, 2.0, 0), radius: Float3(0.52, 0.42, 0.5), color: bark * 0.9, jitter: 0.25, seed: UInt64(variant + 5))
        for k in 0..<12 {
            let a = Float(k) * 2.4, tilt = 0.25 + Float(rng.unit()) * 0.75, tip = Float3(cos(a) * tilt, 1, sin(a) * tilt) * Float(rng.range(1.5, 2.2))
            Primitives.tube(into: &m, from: Float3(0, 2.1, 0), to: Float3(0, 2.1, 0) + tip, radius: 0.04, sides: 3, color: bark)
        }
        return m
    }
}
