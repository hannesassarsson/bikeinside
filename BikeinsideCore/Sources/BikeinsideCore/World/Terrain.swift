import Foundation

/// Per-theme landscape knobs.
public struct TerrainStyle: Sendable {
    public var hillAmplitude: Double
    public var hillWavelength: Double
    /// Large distant mountains (0 = none).
    public var mountainAmplitude: Double
    public var forestCoverage: Double
    public var treeLine: Double?
    public var snowLine: Double?
    /// Carve a lake inside the loop.
    public var lakeInsideLoop: Bool
    /// Sea everywhere outside the loop (the route circles an island).
    public var seaOutsideLoop: Bool = false
    /// Bare granite slabs ("hällar") along the shore and on hilltops.
    public var graniteShore: Bool = false
    /// Cross-slope of the hillside the road is built into (rise per metre on the
    /// uphill side). Makes rock cuttings on one side and drop-offs on the other,
    /// alternating along the route, like a real road traversing a slope.
    public var sideSlope: Double = 0

    public static func forTheme(_ theme: SceneryTheme) -> TerrainStyle {
        switch theme {
        case .forest:
            var s = TerrainStyle(hillAmplitude: 28, hillWavelength: 650, mountainAmplitude: 60, forestCoverage: 0.72,
                                 treeLine: nil, snowLine: nil, lakeInsideLoop: false)
            s.sideSlope = 0.14
            return s
        case .lake:
            return TerrainStyle(hillAmplitude: 16, hillWavelength: 700, mountainAmplitude: 40, forestCoverage: 0.55,
                                treeLine: nil, snowLine: nil, lakeInsideLoop: true)
        case .mountain:
            var s = TerrainStyle(hillAmplitude: 55, hillWavelength: 700, mountainAmplitude: 700, forestCoverage: 0.32,
                                 treeLine: 540, snowLine: 760, lakeInsideLoop: false)
            s.sideSlope = 0.55
            return s
        case .coast:
            var s = TerrainStyle(hillAmplitude: 22, hillWavelength: 380, mountainAmplitude: 0, forestCoverage: 0.42,
                                 treeLine: nil, snowLine: nil, lakeInsideLoop: false)
            s.seaOutsideLoop = true
            s.graniteShore = true
            s.sideSlope = 0.12
            return s
        }
    }
}

/// Height field around a route, generated so that the road sits in a natural
/// cut/embankment and the landscape rises into hills further away.
public struct Terrain: Sendable {
    public let originX: Double
    public let originZ: Double
    public let cellSize: Double
    /// Node counts along x and z.
    public let cols: Int
    public let rows: Int
    public let heights: [Float]
    /// Horizontal distance from each node to the road centre line.
    public let roadDistance: [Float]
    /// Index into `route.points` of the closest centre-line point.
    public let nearestRoutePoint: [Int32]
    /// True for nodes enclosed by the loop.
    public let insideLoop: [Bool]
    public let waterLevel: Double?
    /// Map data, when the route is in a real place.
    public var place: PlaceMap?
    public let style: TerrainStyle
    public let seed: UInt64
    /// Open areas along the route (fields, villages) where the forest gives way.
    public var clearings: [Clearing] = []

    public static let roadHalfWidth = 3.5

    /// An open area: farmland with crop fields, or a village.
    public struct Clearing: Sendable, Equatable {
        public enum Kind: Sendable, Equatable { case farmland, village }
        public var kind: Kind
        public var center: Vec2
        public var radius: Double
        /// Orientation of the field grid (radians).
        public var angle: Double
        public var routeDistance: Double
    }

    /// 0 outside any clearing … 1 well inside one.
    public func openness(x: Double, z: Double) -> Double {
        var best = 0.0
        for c in clearings {
            let d = (Vec2(x, z) - c.center).length
            if d < c.radius { best = max(best, 1 - Interp.smoothstep(c.radius * 0.65, c.radius, d)) }
        }
        return best
    }

    func clearing(at x: Double, _ z: Double) -> Clearing? {
        clearings.first { (Vec2(x, z) - $0.center).length < $0.radius }
    }

    public var width: Double { Double(cols - 1) * cellSize }
    public var depth: Double { Double(rows - 1) * cellSize }

    @inlinable public func index(_ c: Int, _ r: Int) -> Int { r * cols + c }

    public func nodePosition(_ c: Int, _ r: Int) -> Vec3 {
        Vec3(originX + Double(c) * cellSize, Double(heights[index(c, r)]), originZ + Double(r) * cellSize)
    }

    /// Bilinear height at any world (x, z); clamps outside the grid.
    public func height(x: Double, z: Double) -> Double {
        let fx = Interp.clamp((x - originX) / cellSize, 0, Double(cols - 1) - 1e-9)
        let fz = Interp.clamp((z - originZ) / cellSize, 0, Double(rows - 1) - 1e-9)
        let c = Int(fx), r = Int(fz)
        let tx = fx - Double(c), tz = fz - Double(r)
        let h00 = Double(heights[index(c, r)]), h10 = Double(heights[index(c + 1, r)])
        let h01 = Double(heights[index(c, r + 1)]), h11 = Double(heights[index(c + 1, r + 1)])
        // match the triangle split used by the mesh (diagonal 00-11)
        if tx >= tz {
            return h00 + (h10 - h00) * tx + (h11 - h10) * tz
        } else {
            return h00 + (h11 - h01) * tx + (h01 - h00) * tz
        }
    }

    /// Unit surface normal from central differences.
    public func normal(x: Double, z: Double) -> Vec3 {
        let e = cellSize
        let dx = height(x: x + e, z: z) - height(x: x - e, z: z)
        let dz = height(x: x, z: z + e) - height(x: x, z: z - e)
        return Vec3(-dx, 2 * e, -dz).normalized
    }

    public func roadDistance(x: Double, z: Double) -> Double {
        let c = Int(Interp.clamp(((x - originX) / cellSize).rounded(), 0, Double(cols - 1)))
        let r = Int(Interp.clamp(((z - originZ) / cellSize).rounded(), 0, Double(rows - 1)))
        // Accurate to about half a cell: value stored at the nearest node.
        return Double(roadDistance[index(c, r)])
    }

    /// Exact distance to the road centre line, refining the node's nearest
    /// route point by searching its neighbours along the route.
    public func roadDistance(x: Double, z: Double, route: Route) -> Double {
        let c = Int(Interp.clamp(((x - originX) / cellSize).rounded(), 0, Double(cols - 1)))
        let r = Int(Interp.clamp(((z - originZ) / cellSize).rounded(), 0, Double(rows - 1)))
        let seed = Int(nearestRoutePoint[index(c, r)])
        let n = route.points.count
        let window = Int((cellSize * 2 / route.spacing).rounded(.up)) + 2
        var best = Double.infinity
        for k in -window...window {
            let i = route.isLoop ? ((seed + k) % n + n) % n : min(max(seed + k, 0), n - 1)
            best = min(best, (route.points[i].xz - Vec2(x, z)).length)
        }
        return best
    }

    public func isInsideLoop(x: Double, z: Double) -> Bool {
        let c = Int(Interp.clamp(((x - originX) / cellSize).rounded(), 0, Double(cols - 1)))
        let r = Int(Interp.clamp(((z - originZ) / cellSize).rounded(), 0, Double(rows - 1)))
        return insideLoop[index(c, r)]
    }

    public func contains(x: Double, z: Double) -> Bool {
        x >= originX && x <= originX + width && z >= originZ && z <= originZ + depth
    }

    /// Forest density 0...1 at a point (shared by colouring and tree placement).
    public func forestDensity(x: Double, z: Double) -> Double {
        if let place {
            switch place.cover(x: x, z: z) {
            case PlaceMap.wood: return 0.92
            case PlaceMap.garden: return 0.22
            case PlaceMap.lawn: return 0.08
            default: return 0
            }
        }
        let n = ValueNoise2D(seed: seed &+ 77).fbm(x / 420, z / 420, octaves: 3)
        let threshold = 0.5 - style.forestCoverage // coverage 0.7 → threshold -0.2
        let forest = Interp.smoothstep(threshold - 0.12, threshold + 0.22, n)
        return clearings.isEmpty ? forest : forest * (1 - openness(x: x, z: z))
    }

    // MARK: - Generation

    public static func generate(for route: Route, cellSize: Double = 8, margin: Double = 750) -> Terrain {
        var style = TerrainStyle.forTheme(route.theme)
        let place = PlaceMap.named(route.place)
        var spans = Set<Int32>() // road points on a bridge: water goes on underneath
        if let place {
            style.lakeInsideLoop = false; style.seaOutsideLoop = false
            style.graniteShore = false
            style.hillAmplitude = 0; style.mountainAmplitude = 0; style.sideSlope = 0
            for b in place.bridges(on: route) { spans.formUnion(b.map(Int32.init)) }
        }
        var minX = Double.infinity, maxX = -Double.infinity, minZ = Double.infinity, maxZ = -Double.infinity
        for p in route.points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minZ = min(minZ, p.z); maxZ = max(maxZ, p.z)
        }
        let ox = (minX - margin).rounded(.down), oz = (minZ - margin).rounded(.down)
        let cols = Int(((maxX + margin - ox) / cellSize).rounded(.up)) + 1
        let rows = Int(((maxZ + margin - oz) / cellSize).rounded(.up)) + 1
        let count = cols * rows

        // 1. Nearest route point per node via seeded distance propagation.
        var nearest = [Int32](repeating: -1, count: count)
        var dist = [Double](repeating: .infinity, count: count)
        let px = route.points.map(\.x), pz = route.points.map(\.z)

        @inline(__always) func d2(_ node: Int, _ p: Int32) -> Double {
            let c = node % cols, r = node / cols
            let dx = ox + Double(c) * cellSize - px[Int(p)]
            let dz = oz + Double(r) * cellSize - pz[Int(p)]
            return dx * dx + dz * dz
        }

        for (i, p) in route.points.enumerated() {
            let cc = Int(((p.x - ox) / cellSize).rounded()), rr = Int(((p.z - oz) / cellSize).rounded())
            for r in max(0, rr - 1)...min(rows - 1, rr + 1) {
                for c in max(0, cc - 1)...min(cols - 1, cc + 1) {
                    let node = r * cols + c
                    let dd = d2(node, Int32(i))
                    if dd < dist[node] {
                        dist[node] = dd
                        nearest[node] = Int32(i)
                    }
                }
            }
        }
        // Two forward/backward sweeps with 8-neighbourhood ("nearest seed" chamfer).
        let fwd = [(-1, -1), (0, -1), (1, -1), (-1, 0)]
        let bwd = [(1, 1), (0, 1), (-1, 1), (1, 0)]
        for _ in 0..<2 {
            for r in 0..<rows {
                for c in 0..<cols {
                    let node = r * cols + c
                    for (dc, dr) in fwd {
                        let nc = c + dc, nr = r + dr
                        guard nc >= 0, nc < cols, nr >= 0 else { continue }
                        let cand = nearest[nr * cols + nc]
                        if cand >= 0 {
                            let dd = d2(node, cand)
                            if dd < dist[node] { dist[node] = dd; nearest[node] = cand }
                        }
                    }
                }
            }
            for r in stride(from: rows - 1, through: 0, by: -1) {
                for c in stride(from: cols - 1, through: 0, by: -1) {
                    let node = r * cols + c
                    for (dc, dr) in bwd {
                        let nc = c + dc, nr = r + dr
                        guard nc >= 0, nc < cols, nr < rows else { continue }
                        let cand = nearest[nr * cols + nc]
                        if cand >= 0 {
                            let dd = d2(node, cand)
                            if dd < dist[node] { dist[node] = dd; nearest[node] = cand }
                        }
                    }
                }
            }
        }
        let roadDist = dist.map { Float($0.squareRoot()) }

        // 2. Inside-the-loop mask: 4-connected flood fill from the border that
        //    cannot cross the road (nodes within 0.75 cells of the centre line).
        var outside = [Bool](repeating: false, count: count)
        let barrier = Float(cellSize * 0.75)
        var stack: [Int] = []
        stack.reserveCapacity(4 * (cols + rows))
        for c in 0..<cols { stack.append(c); stack.append((rows - 1) * cols + c) }
        for r in 0..<rows { stack.append(r * cols); stack.append(r * cols + cols - 1) }
        while let node = stack.popLast() {
            if outside[node] || roadDist[node] <= barrier { continue }
            outside[node] = true
            let c = node % cols, r = node / cols
            if c > 0 { stack.append(node - 1) }
            if c < cols - 1 { stack.append(node + 1) }
            if r > 0 { stack.append(node - cols) }
            if r < rows - 1 { stack.append(node + cols) }
        }
        let inside = (0..<count).map { !outside[$0] && roadDist[$0] > barrier }

        // 3. Heights.
        let hills = ValueNoise2D(seed: route.seed &+ 1)
        let peaks = ValueNoise2D(seed: route.seed &+ 2)
        let tiltNoise = ValueNoise2D(seed: route.seed &+ 7)
        // Route samples every ~8 m in 64 m buckets, for a smooth "hillside" elevation
        // that blends nearby legs of the road (hairpins share one slope).
        let sampleStride = max(1, Int((8 / route.spacing).rounded()))
        let bucket = 64.0
        var buckets: [Int64: [Int32]] = [:]
        func bucketKey(_ bx: Int, _ bz: Int) -> Int64 { Int64(bx) << 32 | Int64(UInt32(bitPattern: Int32(bz))) }
        for i in Swift.stride(from: 0, to: route.points.count, by: sampleStride) {
            let p = route.points[i]
            buckets[bucketKey(Int((p.x / bucket).rounded(.down)), Int((p.z / bucket).rounded(.down))), default: []].append(Int32(i))
        }
        // Coarse version over the whole route for the wider landscape, so the ground
        // between distant parts of the road blends instead of stepping where the
        // nearest road point changes.
        let coarseStride = max(1, Int(((route.length > 15_000 ? 45.0 : 30.0) / route.spacing).rounded()))
        let coarse = Swift.stride(from: 0, to: route.points.count, by: coarseStride).map { route.points[$0] }
        func landscapeElevation(_ x: Double, _ z: Double) -> Double {
            var sw = 0.0, sh = 0.0
            for p in coarse {
                let q = (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z) + 160 * 160
                let w = 1 / (q * q)
                sw += w
                sh += w * p.y
            }
            return sh / sw
        }

        /// Weighted road elevation around (x, z), and how much of the weight comes from
        /// other legs of the road than the nearest one (≈0.5 midway between hairpin legs).
        func hillsideElevation(_ x: Double, _ z: Double, nearestIndex: Int, fallback: Double) -> (elevation: Double, otherLegs: Double) {
            let bx = Int((x / bucket).rounded(.down)), bz = Int((z / bucket).rounded(.down))
            let n = route.points.count
            let sameLeg = Int(150 / route.spacing)
            var sw = 0.0, sh = 0.0, so = 0.0
            for dz in -2...2 {
                for dx in -2...2 {
                    guard let list = buckets[bucketKey(bx + dx, bz + dz)] else { continue }
                    for i in list {
                        let p = route.points[Int(i)]
                        let dd = (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z)
                        if dd > 140 * 140 { continue }
                        let q = dd + 300
                        let w = 1 / (q * q.squareRoot())
                        sw += w
                        sh += w * p.y
                        let gap = abs(Int(i) - nearestIndex)
                        if min(gap, n - gap) > sameLeg { so += w }
                    }
                }
            }
            return sw > 0 ? (sh / sw, so / sw) : (fallback, 0)
        }
        let baseline = route.points.reduce(0) { $0 + $1.y } / Double(route.points.count)
        let half = roadHalfWidth
        var heights = [Float](repeating: 0, count: count)
        for r in 0..<rows {
            let z = oz + Double(r) * cellSize
            for c in 0..<cols {
                let node = r * cols + c
                let x = ox + Double(c) * cellSize
                let d = Double(roadDist[node])
                let roadElev = route.points[Int(nearest[node])].y
                if let place {
                    // the real ground, with the road laid into it
                    let shore = place.shore(x: x, z: z), sea = route.waterLevel ?? 0
                    var h = shore > 0 ? sea + max(place.height(x: x, z: z), 0.7) : sea + max(shore * 0.45, -9)
                    if !(shore < 0 && spans.contains(nearest[node])) {
                        let bed = roadElev - 0.45
                        h = Interp.mix(bed, h, Interp.smoothstep(half + 1.0, half + (shore < 0 ? 8 : 26), d))
                        h = min(h, bed + max(0, d - (half + cellSize)) * 3)
                        h = max(h, bed - max(0, d - (half + 2)) * 1.5)
                    }
                    heights[node] = Float(h)
                    continue
                }
                let wide = d > 70 ? landscapeElevation(x, z) : roadElev
                var hillside = wide
                // how much other legs of the road shape the slope here (hairpins)
                var legs = 0.0
                if d < 120 {
                    let hs = hillsideElevation(x, z, nearestIndex: Int(nearest[node]), fallback: roadElev)
                    let fade = Interp.smoothstep(70, 120, d)
                    hillside = Interp.mix(hs.elevation, wide, fade)
                    legs = Interp.clamp(hs.otherLegs * 2.5, 0, 1) * (1 - fade)
                }

                let farW = Interp.smoothstep(80, 900, d)
                var h = Interp.mix(hillside, baseline, farW * 0.7)
                h += hills.fbm(x / style.hillWavelength, z / style.hillWavelength, octaves: 5)
                    * style.hillAmplitude * Interp.smoothstep(12, 320, d)
                if style.mountainAmplitude > 0 {
                    let m = peaks.fbm(x / 1500, z / 1500, octaves: 5) * 0.5 + 0.5
                    // ridged detail makes peaks look rocky
                    let ridge = 1 - abs(peaks.fbm(x / 380 + 9.1, z / 380 - 3.7, octaves: 3))
                    // Mountains rise from ~120 m off the road so they tower over you on the climb.
                    let near = style.mountainAmplitude > 300 ? 120.0 : 260.0
                    h += style.mountainAmplitude * pow(m, 1.4) * (0.75 + 0.25 * ridge) * Interp.smoothstep(near, near + 1100, d)
                }
                if style.seaOutsideLoop, !inside[node], let w = route.waterLevel {
                    // the island's shore starts a little outside the road
                    h = Interp.mix(h, w - 14, Interp.smoothstep(22, 150, d))
                }
                if style.lakeInsideLoop, inside[node], let w = route.waterLevel {
                    // shore starts right by the road so the lake is visible while riding
                    h = Interp.mix(h, w - 9, Interp.smoothstep(14, 120, d))
                }
                if style.sideSlope > 0 {
                    // Hillside across the road: which side is uphill varies slowly along the route.
                    // which side is uphill: smooth in space so there are no seams between road parts
                    let tilt = Interp.clamp(tiltNoise.fbm(x / 650, z / 650, octaves: 2) * 2.2, -1, 1)
                    let side: Double = inside[node] ? 1 : -1
                    let off = max(d - half, 0)
                    let reach = min(off, 70) * (1 - Interp.smoothstep(180, 420, d))
                    let slope = style.sideSlope * tilt * side * (1 - legs)
                    // the road is notched into the slope: a cutting (or fill) as tall as the
                    // slope is steep, then the hillside carries on
                    let notch = slope * 16 * Interp.smoothstep(1.5, 6, off) * (1 - Interp.smoothstep(180, 420, d))
                    var rise = slope * reach + notch
                    if rise < 0 { rise *= 0.7 } // drop-offs a little gentler than cuttings
                    if let w = route.waterLevel, !style.seaOutsideLoop, !style.lakeInsideLoop {
                        rise = max(rise, min(0, w + 1.5 - roadElev)) // no ditches below the water line
                    }
                    h += rise
                }
                // Road bed: slightly below the road surface. Small height differences blend
                // out over ~30 m; big ones (a hillside, the leg of a hairpin) make a steep
                // cutting or drop right by the road.
                let bed = roadElev - 0.45
                let diff = abs(h - bed)
                let blend = Interp.clamp(31 - (diff - 3) * 4, 5, 31)
                h = Interp.mix(bed, h, Interp.smoothstep(half + 1.0, half + 1.0 + blend, d))
                // The grid is coarse, so keep the first cell beside the road low enough that
                // no triangle pokes through the road edge; the roadside rock faces
                // (Roadside) stand in front of this and make the actual cutting.
                h = min(h, bed + max(0, d - (half + cellSize)) * 3)
                h = max(h, bed - max(0, d - (half + 2)) * 3)
                heights[node] = Float(h)
            }
        }

        return Terrain(
            originX: ox, originZ: oz, cellSize: cellSize, cols: cols, rows: rows, heights: heights,
            roadDistance: roadDist, nearestRoutePoint: nearest, insideLoop: inside,
            waterLevel: route.waterLevel, place: place, style: style, seed: route.seed)
    }

    // MARK: - Meshing

    /// Chunk of the terrain mesh, for frustum culling.
    public struct Chunk: Sendable {
        public var mesh: Mesh
        public var center: Vec3
    }

    /// Splits the grid into square chunks of `chunkCells` cells and builds a
    /// smooth-shaded mesh with landscape colouring for each.
    public func meshChunks(chunkCells: Int = 64) -> [Chunk] {
        // Smooth normals for all nodes.
        var normals = [Float3](repeating: Float3(0, 1, 0), count: cols * rows)
        for r in 0..<rows {
            for c in 0..<cols {
                let hl = heights[index(max(c - 1, 0), r)], hr = heights[index(min(c + 1, cols - 1), r)]
                let hd = heights[index(c, max(r - 1, 0))], hu = heights[index(c, min(r + 1, rows - 1))]
                let sx = Float(cellSize) * Float(min(c + 1, cols - 1) - max(c - 1, 0))
                let sz = Float(cellSize) * Float(min(r + 1, rows - 1) - max(r - 1, 0))
                normals[index(c, r)] = Mesh.normalize(Float3(-(hr - hl) / sx, 1, -(hu - hd) / sz))
            }
        }
        let tint = ValueNoise2D(seed: seed &+ 5)
        var chunks: [Chunk] = []
        var r0 = 0
        while r0 < rows - 1 {
            let r1 = min(r0 + chunkCells, rows - 1)
            var c0 = 0
            while c0 < cols - 1 {
                let c1 = min(c0 + chunkCells, cols - 1)
                var m = Mesh()
                m.setKind(.terrain)
                let w = c1 - c0 + 1, h = r1 - r0 + 1
                m.reserve(vertices: w * h, indices: (w - 1) * (h - 1) * 6)
                var sumY = 0.0
                for r in r0...r1 {
                    for c in c0...c1 {
                        let p = nodePosition(c, r)
                        sumY += p.y
                        let n = normals[index(c, r)]
                        let color = surfaceColor(node: index(c, r), position: p, normal: n, tint: tint) * occlusion(c, r, position: p)
                        m.addVertex(Float3(Float(p.x), Float(p.y), Float(p.z)), normal: n, color: color)
                    }
                }
                for r in 0..<(h - 1) {
                    for c in 0..<(w - 1) {
                        let i00 = UInt32(r * w + c), i10 = i00 + 1
                        let i01 = UInt32((r + 1) * w + c), i11 = i01 + 1
                        // CCW seen from +Y (x right, z towards viewer): 00 → 01 → 11 and 00 → 11 → 10
                        m.indices.append(contentsOf: [i00, i01, i11, i00, i11, i10])
                    }
                }
                let center = Vec3(
                    originX + Double(c0 + c1) / 2 * cellSize, sumY / Double(w * h),
                    originZ + Double(r0 + r1) / 2 * cellSize)
                chunks.append(Chunk(mesh: m, center: center))
                c0 = c1
            }
            r0 = r1
        }
        return chunks
    }

    /// Baked ambient occlusion: hollows and the ground under dense forest
    /// receive less sky light. 1 = fully open, lower = darker.
    func occlusion(_ c: Int, _ r: Int, position p: Vec3) -> Float {
        let k = 3
        var sum: Float = 0
        var count: Float = 0
        for (dc, dr) in [(-k, 0), (k, 0), (0, -k), (0, k), (-k, -k), (k, k), (-k, k), (k, -k)] {
            let cc = min(max(c + dc, 0), cols - 1), rr = min(max(r + dr, 0), rows - 1)
            sum += heights[index(cc, rr)]
            count += 1
        }
        let h = heights[index(c, r)]
        // metres below the neighbourhood average, relative to the sampling radius
        let concavity = (sum / count - h) / Float(Double(k) * cellSize)
        let hollow = max(0, min(0.28, concavity * 1.6))
        let canopy = Float(forestDensity(x: p.x, z: p.z)) * 0.2
        return 1 - hollow - canopy
    }

    /// Rapeseed, wheat, sugar beet, ploughed soil, ley and barley.
    static let crops: [Float3] = [
        Float3(0.88, 0.80, 0.22), Float3(0.80, 0.70, 0.38), Float3(0.46, 0.64, 0.24),
        Float3(0.42, 0.33, 0.22), Float3(0.56, 0.68, 0.30), Float3(0.74, 0.66, 0.34),
    ]

    /// The same, calmer: on the map whole views are one field.
    static let wideCrops: [Float3] = [
        Float3(0.66, 0.57, 0.19), Float3(0.60, 0.51, 0.31), Float3(0.31, 0.41, 0.19),
        Float3(0.38, 0.30, 0.22), Float3(0.39, 0.45, 0.24), Float3(0.56, 0.49, 0.29),
    ]

    /// Colour of what grows in the field at a point, in a real place with farmland.
    func crop(at x: Double, _ z: Double) -> Float3? {
        guard let cover = place?.cover(x: x, z: z), PlaceMap.crops.contains(cover) else { return nil }
        return Self.wideCrops[Int(cover - PlaceMap.crops.lowerBound)]
    }

    func surfaceColor(node: Int, position p: Vec3, normal n: Float3, tint: ValueNoise2D) -> Float3 {
        let d = Double(roadDistance[node])
        let v = tint.fbm(p.x / 90, p.z / 90, octaves: 3) // -1...1
        let meadow = Float3(0.42, 0.45, 0.29) // softer, less neon greens for a calmer Nordic look
        let grass = Float3(0.31, 0.37, 0.21)
        let forestFloor = Float3(0.23, 0.27, 0.15)
        let rock = Float3(0.44, 0.42, 0.39)
        let heath = Float3(0.46, 0.43, 0.28)
        let snow = Float3(0.94, 0.95, 0.97)
        let sand = Float3(0.78, 0.71, 0.52)
        let mud = Float3(0.30, 0.28, 0.20)
        let gravel = Float3(0.52, 0.49, 0.44)

        func mix(_ a: Float3, _ b: Float3, _ t: Double) -> Float3 { a + (b - a) * Float(Interp.clamp(t, 0, 1)) }

        var col = mix(grass, meadow, 0.5 + 0.6 * v)
        col = mix(col, forestFloor, forestDensity(x: p.x, z: p.z) * 0.85)
        if let tl = style.treeLine {
            col = mix(col, heath, Interp.smoothstep(tl - 30, tl + 60, p.y + v * 25))
        }
        let slope = 1 - Double(n.y) // 0 flat … 1 vertical
        if let place {
            let cover = place.cover(x: p.x, z: p.z)
            if place.rural, cover < PlaceMap.wood { col = mix(col, Float3(0.29, 0.37, 0.18) * Float(1 + 0.12 * v), 0.6) } // mown lawns and green verges
            if cover <= PlaceMap.street { // paving and yards
                col = mix(col, Float3(0.47, 0.45, 0.42) * Float(1 + 0.08 * v), place.rural ? 0.3 : 0.55)
            }
        }
        col = mix(col, rock, Interp.smoothstep(0.18, 0.34, slope + v * 0.04))
        if style.graniteShore {
            let granite = Float3(0.53, 0.46, 0.42) // brighter than this turns white in full sun
            let nearShore = waterLevel.map { 1 - Interp.smoothstep($0 + 2, $0 + 7, p.y) } ?? 0
            let exposed = Interp.smoothstep(0.15, 0.45, v + 0.25 * slope * 4)
            col = mix(col, granite * Float(0.9 + 0.2 * v), max(nearShore * 0.85, exposed * 0.45))
        }
        if let sl = style.snowLine {
            let snowAmount = Interp.smoothstep(sl - 40, sl + 40, p.y + v * 40) * (1 - Interp.smoothstep(0.35, 0.5, slope))
            col = mix(col, snow, snowAmount)
        }
        if let w = waterLevel {
            col = mix(col, sand, 1 - Interp.smoothstep(w + 0.6, w + 2.2, p.y))
            col = mix(col, mud, 1 - Interp.smoothstep(w - 2.5, w - 0.5, p.y))
        }
        // crop fields in farmland clearings: a patchwork of rapeseed, grain, ley and ploughed soil
        if let c = clearing(at: p.x, p.z), c.kind == .farmland, slope < 0.12, d > Terrain.roadHalfWidth + 6 {
            let open = openness(x: p.x, z: p.z)
            let ca = cos(c.angle), sa = sin(c.angle)
            let lx = (p.x - c.center.x) * ca + (p.z - c.center.y) * sa
            let lz = -(p.x - c.center.x) * sa + (p.z - c.center.y) * ca
            let fu = Int((lx / 55).rounded(.down)), fv = Int((lz / 80).rounded(.down))
            var h = UInt64(bitPattern: Int64(fu &* 92_821 ^ fv &* 68_917)) &+ seed
            h ^= h >> 29; h = h &* 0xBF58_476D_1CE4_E5B9; h ^= h >> 31
            var crop = Self.crops[Int(h % UInt64(Self.crops.count))]
            // rows within the field and a darker edge between fields
            let row = Float(0.94 + 0.06 * sin(lx * 2 * .pi / 3.2))
            let eu = abs(lx / 55 - (lx / 55).rounded()), ev = abs(lz / 80 - (lz / 80).rounded())
            if min(eu * 55, ev * 80) < 1.6 { crop = Float3(0.30, 0.42, 0.18) }
            col = mix(col, crop * row, open * 0.92)
        }
        if let crop = crop(at: p.x, p.z), slope < 0.2 { // the fields on the map
            col = mix(col, crop * Float(1 + 0.10 * v), 0.92 * Interp.smoothstep(Terrain.roadHalfWidth + 3, Terrain.roadHalfWidth + 9, d))
        }
        // gravel shoulders right next to the road
        col = mix(col, gravel, 1 - Interp.smoothstep(Terrain.roadHalfWidth + 0.5, Terrain.roadHalfWidth + 4, d))
        return col
    }
}
