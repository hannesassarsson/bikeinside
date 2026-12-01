import Foundation

/// Detail where the road meets a hillside: craggy rock faces on cuttings and steel
/// guardrails along drop-offs. The terrain grid is too coarse (8 m) to carry this,
/// so it is built as fine ribbons hugging the terrain surface next to the road.
public enum Roadside {
    public struct Result: Sendable {
        /// Rock faces (terrain material, no shadow casting needed).
        public var rock = Mesh()
        /// Guardrails with posts.
        public var rails = Mesh()
        /// Route point indices covered by a guardrail on (left, right): edge posts skip these.
        public var railed: [Set<Int>] = [[], []]
        /// Route point indices with a rock face on (left, right): nothing is placed in front of it.
        public var cut: [Set<Int>] = [[], []]
        let reach: Double

        /// True where (x, z) lies between the road and a rock face (trees would poke out of the rock).
        public func isInCutting(x: Double, z: Double, route: Route, terrain: Terrain) -> Bool {
            guard terrain.contains(x: x, z: z), terrain.roadDistance(x: x, z: z) < reach + terrain.cellSize else { return false }
            let c = Int(((x - terrain.originX) / terrain.cellSize).rounded()), r = Int(((z - terrain.originZ) / terrain.cellSize).rounded())
            let i = Int(terrain.nearestRoutePoint[terrain.index(min(max(c, 0), terrain.cols - 1), min(max(r, 0), terrain.rows - 1))])
            let p = route.points[i], h = route.headings[i]
            let rel = Vec2(x - p.x, z - p.z)
            guard rel.length < reach + 2 else { return false }
            let right = rel.x * -h.y + rel.y * h.x > 0
            return cut[right ? 1 : 0].contains(i)
        }
    }

    /// Height (m) above the road where the ground counts as a cutting / below as a drop.
    static let cutThreshold = 2.4
    static let dropThreshold = 2.2

    /// Distance from the centre line where a rock face meets the hillside behind it.
    static func faceReach(_ terrain: Terrain) -> Double { Terrain.roadHalfWidth + terrain.cellSize + 7 }

    public static func build(route: Route, terrain: Terrain) -> Result {
        var out = Result(reach: faceReach(terrain))
        let n = route.points.count
        let stride = max(1, Int((2.0 / route.spacing).rounded()))
        let half = Terrain.roadHalfWidth
        let crag = ValueNoise2D(seed: route.seed &+ 11)
        let rockBase: Float3 = route.theme == .mountain ? Float3(0.43, 0.42, 0.40) : Float3(0.47, 0.43, 0.40)
        let columns = Array(Swift.stride(from: 0, to: n - (route.isLoop ? 0 : 1), by: stride))

        for (sideIndex, side) in [-1.0, 1.0].enumerated() {
            // Per column: how far the ground rises (+) or falls (−) next to the road.
            var relief = [Double](repeating: 0, count: columns.count)
            for (c, i) in columns.enumerated() {
                let p = route.points[i], h = route.headings[i]
                let right = Vec2(-h.y, h.x)
                // cuttings are judged where the face meets the hillside, drops right by the road
                let up = p.xz + right * (side * faceReach(terrain))
                let down = p.xz + right * (side * (half + 6))
                guard terrain.contains(x: up.x, z: up.y), terrain.contains(x: down.x, z: down.y) else { continue }
                let rise = terrain.height(x: up.x, z: up.y) - p.y
                let fall = terrain.height(x: down.x, z: down.y) - p.y
                relief[c] = rise > cutThreshold ? rise : min(fall, 0)
            }
            buildRock(route: route, terrain: terrain, columns: columns, relief: relief, side: side,
                      crag: crag, base: rockBase, into: &out.rock)
            for (c, i) in columns.enumerated() where relief[c] > cutThreshold * 0.6 {
                for j in (i - stride * 2)...(i + stride * 2) { out.cut[sideIndex].insert((j + n) % n) }
            }
            let rails = buildRails(route: route, terrain: terrain, columns: columns, relief: relief, side: side, into: &out.rails)
            out.railed[sideIndex] = rails
        }
        return out
    }

    // MARK: Rock

    private static func buildRock(route: Route, terrain: Terrain, columns: [Int], relief: [Double], side: Double,
                                  crag: ValueNoise2D, base: Float3, into m: inout Mesh) {
        let half = Terrain.roadHalfWidth
        let rows = 12
        let inner = half + 1.75, outer = faceReach(terrain)
        let cut = relief.map { $0 > cutThreshold }
        let count = columns.count
        func active(_ c: Int) -> Bool {
            // a column is part of a face if it or a neighbour is a cutting (so faces end tucked in)
            let l = route.isLoop ? (c - 1 + count) % count : max(c - 1, 0)
            let r = route.isLoop ? (c + 1) % count : min(c + 1, count - 1)
            return cut[c] || cut[l] || cut[r]
        }
        var grid = [[Float3]](repeating: [], count: count)
        var colors = [[Float3]](repeating: [], count: count)
        for (c, i) in columns.enumerated() where active(c) {
            let p = route.points[i], h = route.headings[i]
            let right = Vec2(-h.y, h.x) * side
            let along = Double(i) * route.spacing
            let edge = cut[c] ? 1.0 : 0.0 // ends of a face sink into the ground
            var col: [Float3] = [], tint: [Float3] = []
            // the face: from the road bed up to the hillside at `outer`, steep (≈70°)
            let topQ = p.xz + right * outer
            let topH = terrain.height(x: topQ.x, z: topQ.y)
            let rise = max(0, topH - (p.y - 0.45))
            let faceWidth = min(outer - inner, max(1.2, rise * 0.38))
            for k in 0..<rows {
                let u = Double(k) / Double(rows - 1)
                // rows packed towards the road where the face is
                let off = inner + (outer - inner) * u * u
                var q = p.xz + right * off
                let face = (p.y - 0.45) + rise * Interp.smoothstep(0, faceWidth, off - inner)
                let ground = max(terrain.height(x: q.x, z: q.y), face)
                let steep = Interp.smoothstep(1.5, 6, ground - p.y)
                // crags: blocky relief pushed out from the slope towards the road
                let blocks = crag.fbm(along / 5.5, ground / 3.2, octaves: 3) * 0.5 + 0.5
                let push = k == 0 || k == rows - 1 ? 0 : (0.25 + 0.95 * blocks) * steep * edge
                q = q - right * min(push, off - inner)
                let s = steep * edge
                let y = ground + (k == 0 || k == rows - 1 ? -0.3 : (0.18 + 0.35 * blocks) * s - 0.3 * (1 - s))
                col.append(Float3(Float(q.x), Float(y), Float(q.y)))
                // strata: horizontal bands, lichen-darkened low down and in cracks
                let band = sin(ground * 1.7 + crag.fbm(along / 30, 2.1) * 3) * 0.5 + 0.5
                let shade = Float(0.72 + 0.26 * band + 0.16 * blocks)
                var c3 = base * shade
                if blocks < 0.35 { c3 = c3 * 0.72 } // cracks and shadowed ledges
                if route.theme != .mountain && ground - p.y < 2 { c3 = c3 * Float3(0.92, 1.0, 0.88) } // mossy foot
                tint.append(c3)
            }
            grid[c] = col
            colors[c] = tint
        }

        m.setKind(.terrain)
        for c in 0..<count {
            let d = route.isLoop ? (c + 1) % count : c + 1
            guard d < count, !grid[c].isEmpty, !grid[d].isEmpty else { continue }
            if !route.isLoop && d == 0 { continue }
            for k in 0..<(rows - 1) {
                let a = grid[c][k], b = grid[d][k], cc = grid[d][k + 1], dd = grid[c][k + 1]
                let ca = colors[c][k], cb = colors[d][k], ccol = colors[d][k + 1], cd = colors[c][k + 1]
                // face the road: normal must point back towards the centre line
                var nrm = Mesh.faceNormal(a, b, cc)
                let toRoad = Float3(Float(route.points[columns[c]].x), a.y, Float(route.points[columns[c]].z)) - a
                let len = max(0.001, (toRoad.x * toRoad.x + toRoad.z * toRoad.z).squareRoot())
                let flip = nrm.x * toRoad.x / len + nrm.z * toRoad.z / len + nrm.y * 0.5 < 0
                if flip { nrm = nrm * -1 }
                let i0 = m.addVertex(a, normal: nrm, color: ca)
                let i1 = m.addVertex(b, normal: nrm, color: cb)
                let i2 = m.addVertex(cc, normal: nrm, color: ccol)
                let i3 = m.addVertex(dd, normal: nrm, color: cd)
                if flip {
                    m.indices.append(contentsOf: [i0, i2, i1, i0, i3, i2])
                } else {
                    m.indices.append(contentsOf: [i0, i1, i2, i0, i2, i3])
                }
            }
        }
    }

    // MARK: Guardrails

    private static func buildRails(route: Route, terrain: Terrain, columns: [Int], relief: [Double], side: Double,
                                   into m: inout Mesh) -> Set<Int> {
        let count = columns.count
        guard count > 2 else { return [] }
        // Drop-offs, with short gaps closed and short runs dropped, then extended a little.
        var on = relief.map { $0 < -dropThreshold }
        func runs(_ v: [Bool], _ value: Bool) -> [(start: Int, len: Int)] {
            var out: [(Int, Int)] = []
            var c = 0
            while c < v.count {
                if v[c] == value {
                    var e = c
                    while e < v.count && v[e] == value { e += 1 }
                    out.append((c, e - c))
                    c = e
                } else { c += 1 }
            }
            return out
        }
        for g in runs(on, false) where g.len <= 6 && g.start > 0 && g.start + g.len < count { for c in g.start..<(g.start + g.len) { on[c] = true } }
        for r in runs(on, true) where r.len < 8 { for c in r.start..<(r.start + r.len) { on[c] = false } }
        var extended = on
        for r in runs(on, true) {
            for c in max(0, r.start - 3)..<min(count, r.start + r.len + 3) { extended[c] = true }
        }
        on = extended

        let half = Terrain.roadHalfWidth
        let steel = Float3(0.66, 0.68, 0.70), post = Float3(0.46, 0.47, 0.49)
        var covered = Set<Int>()
        m.setKind(.generic)
        for r in runs(on, true) {
            var top: [Float3] = [], bottom: [Float3] = []
            for c in r.start..<(r.start + r.len) {
                let i = columns[c]
                let p = route.points[i], h = route.headings[i]
                let right = Vec2(-h.y, h.x) * side
                let q = p.xz + right * (half + 1.9)
                let base = Float(p.y) - 0.05
                top.append(Float3(Float(q.x), base + 0.82, Float(q.y)))
                bottom.append(Float3(Float(q.x), base + 0.5, Float(q.y)))
                // post every column (≈ 2 m … 4 m), going down into the ground
                let ground = Float(min(terrain.height(x: q.x, z: q.y), p.y - 0.4))
                let c3 = Float3(Float(q.x), 0, Float(q.y))
                Primitives.box(into: &m, min: Float3(c3.x - 0.06, ground - 0.3, c3.z - 0.06),
                               max: Float3(c3.x + 0.06, base + 0.72, c3.z + 0.06), color: post)
                for j in max(0, i - 4)...min(route.points.count - 1, i + 4) { covered.insert(j) }
            }
            // W-beam: a band facing both ways, plus a darker lower lip for depth
            for k in 0..<(top.count - 1) {
                let a = bottom[k], b = bottom[k + 1], c = top[k + 1], d = top[k]
                let lipA = a + Float3(0, 0.06, 0), lipB = b + Float3(0, 0.06, 0)
                m.addQuad(a, b, c, d, color: steel)
                m.addQuad(a, d, c, b, color: steel * 0.92)
                m.addQuad(a, b, lipB, lipA, color: steel * 0.7)
                m.addQuad(a, lipA, lipB, b, color: steel * 0.7)
            }
        }
        return covered
    }
}
