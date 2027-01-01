import Foundation

/// Real buildings from their outlines: walls, windows and a roof that fits.
enum PlaceBuildings {
    struct Look { var wall: Float3, roof: Float3, trim: Float3?; var pitch: Float = 0.7 }

    static func look(_ k: Int) -> Look {
        let tile = Float3(0.52, 0.25, 0.17), slate = Float3(0.22, 0.22, 0.24), copper = Float3(0.36, 0.55, 0.47)
        let white = Float3(0.93, 0.92, 0.88)
        switch k {
        case 0: return Look(wall: Float3(0.56, 0.12, 0.08), roof: tile, trim: white)           // Falu red
        case 1: return Look(wall: Float3(0.86, 0.71, 0.42), roof: tile, trim: white)           // yellow wood
        case 2: return Look(wall: Float3(0.88, 0.86, 0.80), roof: slate, trim: Float3(0.45, 0.52, 0.50))
        case 3: return Look(wall: Float3(0.55, 0.60, 0.54), roof: slate, trim: white)
        case 4: return Look(wall: Float3(0.82, 0.62, 0.38), roof: slate, trim: nil)            // Stockholm ochre
        case 5: return Look(wall: Float3(0.86, 0.79, 0.66), roof: copper, trim: nil)
        case 6: return Look(wall: Float3(0.76, 0.52, 0.42), roof: slate, trim: nil)
        case 7: return Look(wall: Float3(0.55, 0.30, 0.22), roof: slate, trim: nil)            // brick
        case 8: return Look(wall: Float3(0.68, 0.66, 0.62), roof: Float3(0.32, 0.32, 0.33), trim: nil, pitch: 0.1)
        case 10: return Look(wall: Float3(0.90, 0.30, 0.25), roof: Float3(0.95, 0.82, 0.35), trim: white)
        case 11: return Look(wall: Float3(0.25, 0.55, 0.75), roof: Float3(0.92, 0.90, 0.85), trim: white)
        case 12: return Look(wall: Float3(0.95, 0.78, 0.30), roof: Float3(0.80, 0.22, 0.25), trim: white)
        case 13: return Look(wall: Float3(0.45, 0.68, 0.45), roof: Float3(0.90, 0.40, 0.55), trim: white)
        case 14: return Look(wall: Float3(0.92, 0.88, 0.80), roof: Float3(0.20, 0.45, 0.65), trim: nil)
        case 20: return Look(wall: Float3(0.90, 0.70, 0.55), roof: slate, trim: white, pitch: 0.35)   // Rosendals slott
        case 21: return Look(wall: Float3(0.93, 0.91, 0.86), roof: Float3(0.30, 0.52, 0.44), trim: nil) // Thielska
        case 22: return Look(wall: Float3(0.90, 0.80, 0.55), roof: tile, trim: white)          // Waldemarsudde
        case 23: return Look(wall: Float3(0.87, 0.80, 0.66), roof: copper, trim: nil, pitch: 0.2) // Liljevalchs
        case 24: return Look(wall: Float3(0.86, 0.66, 0.42), roof: copper, trim: white, pitch: 0.6) // Cirkus
        case 25: return Look(wall: Float3(0.28, 0.20, 0.14), roof: Float3(0.20, 0.17, 0.14), trim: nil, pitch: 1.2) // Biologiska
        case 26: return Look(wall: Float3(0.90, 0.80, 0.52), roof: slate, trim: white)         // Hasselbacken
        case 27: return Look(wall: Float3(0.62, 0.20, 0.13), roof: Float3(0.45, 0.20, 0.14), trim: nil, pitch: 0.35) // Etnografiska
        case 28: return Look(wall: Float3(0.90, 0.78, 0.52), roof: copper, trim: white, pitch: 0.3) // Sjöhistoriska
        case 29: return Look(wall: Float3(0.70, 0.55, 0.38), roof: Float3(0.3, 0.3, 0.3), trim: nil, pitch: 0.05)
        // Österlen: limewashed plaster, brick and pastels under red tiles
        case 30: return Look(wall: Float3(0.93, 0.91, 0.86), roof: Float3(0.60, 0.29, 0.19), trim: Float3(0.28, 0.38, 0.36), pitch: 0.95)
        case 31: return Look(wall: Float3(0.90, 0.74, 0.40), roof: Float3(0.58, 0.27, 0.18), trim: white, pitch: 0.95)
        case 32: return Look(wall: Float3(0.88, 0.66, 0.58), roof: Float3(0.55, 0.26, 0.18), trim: white, pitch: 0.95)
        case 33: return Look(wall: Float3(0.62, 0.74, 0.80), roof: Float3(0.58, 0.28, 0.19), trim: white, pitch: 0.95)
        case 34: return Look(wall: Float3(0.62, 0.32, 0.22), roof: Float3(0.50, 0.24, 0.17), trim: white, pitch: 0.85)
        case 35: return Look(wall: Float3(0.70, 0.77, 0.62), roof: Float3(0.56, 0.27, 0.18), trim: white, pitch: 0.95)
        case 36: return Look(wall: Float3(0.92, 0.90, 0.85), roof: Float3(0.40, 0.34, 0.26), trim: Float3(0.20, 0.22, 0.22), pitch: 1.1) // thatch
        case 37: return Look(wall: Float3(0.54, 0.14, 0.10), roof: Float3(0.42, 0.40, 0.38), trim: nil, pitch: 0.75)                    // barn
        case 39: return Look(wall: Float3(0.56, 0.27, 0.19), roof: Float3(0.50, 0.25, 0.18), trim: Float3(0.90, 0.88, 0.82), pitch: 1.2)   // medieval brick
        case 38: return Look(wall: Float3(0.74, 0.74, 0.72), roof: Float3(0.36, 0.36, 0.37), trim: nil, pitch: 0.12)                    // workshop
        default: return Look(wall: Float3(0.60, 0.57, 0.52), roof: slate, trim: nil)
        }
    }

    /// - Parameters:
    ///   - away: metres to the road: decides how many windows it gets.
    ///   - road: where the road is, so walls that turn their back get none.
    static func add(_ b: PlaceMap.Building, ground: (Vec2) -> Double, away: Double, road: Vec2, to m: inout Mesh) {
        let look = look(b.look), n = b.outline.count
        let grounds = b.outline.map(ground)
        let low = Float(grounds.min()!) - 1, base = Float(grounds.reduce(0, +) / Double(n)), top = base + Float(b.height)
        func p(_ v: Vec2, _ y: Float) -> Float3 { Float3(Float(v.x), y, Float(v.y)) }
        for i in 0..<n {
            let a = b.outline[i], c = b.outline[(i + 1) % n]
            m.addQuad(p(c, low), p(a, low), p(a, top), p(c, top), color: look.wall)
            let run = c - a, length = run.length
            guard length > 2.4, away < 650 else { continue }
            let along = run * (1 / length), out = Vec2(along.y, -along.x)
            if away > 60, (road - a).normalized.dot(out) < -0.1 { continue }
            windows(from: a, along: along, out: out, length: length, base: base, height: Float(b.height), away: away, trim: look.trim, to: &m)
        }
        roof(b.outline, top: top, look: look, height: Float(b.height), to: &m)
    }

    private static func windows(from a: Vec2, along: Vec2, out: Vec2, length: Double, base: Float, height: Float, away: Double, trim: Float3?, to m: inout Mesh) {
        // further off: fewer, larger windows give the same impression
        let far = away > 260
        if far, height < 9 { return }
        let pitch = far ? 5.2 : 3.1, floorHeight: Float = far ? 4.8 : 3.3
        let w: Double = far ? 1.9 : (height < 7 ? 1.0 : 1.15), h: Float = far ? 2.5 : (height < 7 ? 1.25 : 1.7)
        let columns = max(1, Int((length - 0.6) / pitch)), floors = max(1, Int((height + 0.4) / floorHeight))
        guard Double(length) > w + 0.6 else { return }
        func pane(_ u: Double, _ y: Float, _ w: Double, _ h: Float, _ off: Double, _ color: Float3) {
            let l = a + along * (u - w / 2) + out * off, r = a + along * (u + w / 2) + out * off
            m.addQuad(Float3(Float(r.x), y, Float(r.y)), Float3(Float(l.x), y, Float(l.y)), Float3(Float(l.x), y + h, Float(l.y)), Float3(Float(r.x), y + h, Float(r.y)), color: color)
        }
        for f in 0..<floors {
            let y = base + Float(f) * floorHeight + (height < 4 ? 0.8 : 1.0)
            if y + h > base + height - 0.2 { break }
            for k in 0..<columns {
                let u = length * (Double(k) + 0.5) / Double(columns)
                if let trim, away < 90 { pane(u, y - 0.12, w + 0.26, h + 0.24, 0.03, trim) }
                m.with(.glow) { m in
                    let l = a + along * (u - w / 2) + out * 0.07, r = a + along * (u + w / 2) + out * 0.07
                    m.addQuad(Float3(Float(r.x), y, Float(r.y)), Float3(Float(l.x), y, Float(l.y)), Float3(Float(l.x), y + h, Float(l.y)),
                              Float3(Float(r.x), y + h, Float(r.y)), color: Float3(0.12, 0.16, 0.22))
                }
            }
        }
    }

    private static func roof(_ o: [Vec2], top: Float, look: Look, height: Float, to m: inout Mesh) {
        func p(_ v: Vec2, _ y: Float) -> Float3 { Float3(Float(v.x), y, Float(v.y)) }
        func up(_ a: Float3, _ b: Float3, _ c: Float3) {
            if Primitives.cross(b - a, c - a).y >= 0 { m.addTriangle(a, b, c, color: look.roof) } else { m.addTriangle(a, c, b, color: look.roof) }
        }
        if o.count == 4 {
            // a ridge along the longer side
            let k = (o[1] - o[0]).length + (o[3] - o[2]).length >= (o[2] - o[1]).length + (o[0] - o[3]).length ? 0 : 1
            let a = o[k], b = o[k + 1], c = o[(k + 2) % 4], d = o[(k + 3) % 4]
            let width = ((c - b).length + (d - a).length) / 2
            if width < 18 {
                let y = top + min(Float(width) / 2 * look.pitch, 5)
                let r0 = p((a + d) * 0.5, y), r1 = p((b + c) * 0.5, y)
                m.addTriangle(p(c, top), p(b, top), r1, color: look.wall)
                m.addTriangle(p(a, top), p(d, top), r0, color: look.wall)
                // eaves reach a little outside the walls
                let across = (a - d).normalized * 0.4, along = (b - a).normalized * 0.4
                let e0 = p(a + across - along, top - 0.25), e1 = p(b + across + along, top - 0.25)
                let f0 = p(d - across - along, top - 0.25), f1 = p(c - across + along, top - 0.25)
                let q = Float3(Float(along.x), 0.04, Float(along.y))
                let g0 = r0 - q + Float3(0, 0.08, 0), g1 = r1 + q
                up(e0, e1, g1); up(e0, g1, g0); up(f0, f1, g1); up(f0, g1, g0)
                return
            }
        }
        // otherwise the roof leans in all round and is flat on top
        let lean = min(Double(height) * 0.28, 2.6)
        let inner = inset(o, by: lean)
        let flat = inner ?? o, y = inner == nil ? top : top + Float(lean) * look.pitch * 1.6
        if inner != nil {
            for i in 0..<o.count {
                let j = (i + 1) % o.count
                up(p(o[i], top), p(o[j], top), p(flat[j], y)); up(p(o[i], top), p(flat[j], y), p(flat[i], y))
            }
        }
        for t in triangulate(flat) { up(p(flat[t.0], y), p(flat[t.1], y), p(flat[t.2], y)) }
    }

    /// Moves every side of a clockwise outline inwards; nil if it doesn't fit.
    static func inset(_ o: [Vec2], by d: Double) -> [Vec2]? {
        let n = o.count
        var out: [Vec2] = []
        for i in 0..<n {
            let a = (o[i] - o[(i + n - 1) % n]).normalized, b = (o[(i + 1) % n] - o[i]).normalized
            let na = Vec2(-a.y, a.x), nb = Vec2(-b.y, b.x)
            let k = 1 + na.dot(nb)
            guard k > 0.25 else { return nil }
            out.append(o[i] + (na + nb) * (d / k))
        }
        for i in 0..<n {
            let was = o[(i + 1) % n] - o[i], now = out[(i + 1) % n] - out[i]
            if was.dot(now) <= 0 { return nil }
        }
        return out
    }

    /// Ear clipping for a clockwise (seen from above, z south) outline.
    static func triangulate(_ o: [Vec2]) -> [(Int, Int, Int)] {
        func side(_ a: Vec2, _ b: Vec2, _ c: Vec2) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        var left = Array(0..<o.count), out: [(Int, Int, Int)] = []
        while left.count > 3 {
            var clipped = false
            for k in 0..<left.count {
                let i = left[(k + left.count - 1) % left.count], j = left[k], l = left[(k + 1) % left.count]
                let a = o[i], b = o[j], c = o[l]
                guard side(a, b, c) > 0 else { continue }
                let blocked = left.contains { q in
                    q != i && q != j && q != l && side(a, b, o[q]) >= 0 && side(b, c, o[q]) >= 0 && side(c, a, o[q]) >= 0
                }
                if blocked { continue }
                out.append((i, j, l)); left.remove(at: k); clipped = true
                break
            }
            if !clipped { left.remove(at: 0) } // a crossing outline: leave a gap rather than loop for ever
        }
        if left.count == 3 { out.append((left[0], left[1], left[2])) }
        return out
    }
}
