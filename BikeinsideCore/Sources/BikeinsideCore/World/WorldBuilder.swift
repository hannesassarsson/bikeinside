import Foundation

/// Everything needed to render a route, generated off the main thread.
public struct WorldGeometry: Sendable {
    public var terrain: Terrain
    public var terrainChunks: [Terrain.Chunk]
    /// Trees, rocks and houses merged per chunk (same grid as terrain).
    public var sceneryChunks: [Terrain.Chunk]
    /// Textured plants (meshes with UVs), drawn with the foliage material.
    public var foliageChunks: [Terrain.Chunk] = []
    public var road: Mesh
    public var arches: Mesh
    /// Lake surface (nil when the route has no water).
    public var water: Mesh?
    /// Distant mountains/ridges beyond the terrain.
    public var backdrop: Mesh
    /// Roadside furniture: edge posts, kilometre signs, guardrails.
    public var furniture: Mesh
    /// Rock faces where the road cuts into a hillside (ground material).
    public var cuttings = Mesh()
    public var stats: Stats
    public var season: Season = .summer
    /// Things to ride towards, in route order (also drawn in the scenery).
    public var landmarks: [Landmark] = []
    /// Wind-turbine rotors the renderer spins.
    public var rotors: [Rotor] = []
    /// Trees and houses near the road that throw shadows (see `GroundShadows`).
    public var casters: [ShadowCaster] = []

    public struct Stats: Sendable {
        public var trees = 0
        public var groundCover = 0
        public var rocks = 0
        public var houses = 0
        public var triangles = 0
    }
}

/// Graphics quality: trades scenery density and view distance for speed.
public enum WorldQuality: String, Codable, Sendable, CaseIterable {
    case low, medium, high

    public var treeDensity: Double {
        switch self {
        case .low: return 0.35
        case .medium: return 0.65
        case .high: return 1
        }
    }

    public var bushDensity: Double {
        switch self {
        case .low: return 0.3
        case .medium: return 0.6
        case .high: return 1
        }
    }

    /// Multiplier on how far out trees are placed and how far the haze reaches.
    public var viewScale: Double {
        switch self {
        case .low: return 0.6
        case .medium: return 0.8
        case .high: return 1
        }
    }

    public var shadows: Bool { self != .low }

    /// Grass tufts and wildflowers along the road.
    public var groundCoverDensity: Double {
        switch self {
        case .low: return 0
        case .medium: return 0.5
        case .high: return 1
        }
    }
}

public enum WorldBuilder {
    public static func build(route: Route, quality: WorldQuality = .high, season: Season = .summer, rider: String? = nil, words: UInt64 = 0, midsummer: Bool = false,
                             progress: (@Sendable (Double) -> Void)? = nil) -> WorldGeometry {
        progress?(0.05)
        // Long routes get a coarser grid so the node count (memory, time) stays bounded.
        let long = route.length > 15_000
        let xs = route.points.map(\.x), zs = route.points.map(\.z)
        let margin = long ? 600.0 : 750.0
        let area = ((xs.max()! - xs.min()!) + 2 * margin) * ((zs.max()! - zs.min()!) + 2 * margin)
        let cell = max(long ? 11.0 : (route.place == nil ? 8.0 : 6.0), (area / 1_500_000).squareRoot())
        var terrain = Terrain.generate(for: route, cellSize: cell, margin: margin)
        let plan = LandmarkPlanner.plan(route: route, terrain: terrain, midsummer: midsummer)
        terrain.clearings = plan.clearings
        progress?(0.4)
        var chunks = terrain.meshChunks()
        progress?(0.55)
        var stats = WorldGeometry.Stats()
        let roadside = Roadside.build(route: route, terrain: terrain)
        var (scenery, foliage, casters) = buildScenery(route: route, terrain: terrain, quality: quality, season: season, landmarks: plan.landmarks,
                                   roadside: roadside, stats: &stats)
        progress?(0.85)
        var road = buildRoad(route: route, rider: rider, words: words)
        var arches = buildArches(route: route)
        for i in chunks.indices { SeasonPainter.apply(season, to: &chunks[i].mesh) }
        for i in scenery.indices { SeasonPainter.apply(season, to: &scenery[i].mesh) }
        for i in foliage.indices { SeasonPainter.apply(season, to: &foliage[i].mesh) }
        SeasonPainter.apply(season, to: &road)
        SeasonPainter.apply(season, to: &arches)
        stats.triangles = chunks.reduce(0) { $0 + $1.mesh.triangleCount }
            + (scenery + foliage).reduce(0) { $0 + $1.mesh.triangleCount } + road.triangleCount + arches.triangleCount
        var water: Mesh?
        if let w = route.waterLevel {
            // One big quad well beyond the terrain so the horizon is water, not void.
            var m = Mesh()
            let x0 = Float(terrain.originX - 3000), x1 = Float(terrain.originX + terrain.width + 3000)
            let z0 = Float(terrain.originZ - 3000), z1 = Float(terrain.originZ + terrain.depth + 3000)
            let y = Float(w)
            let blue = season.hasIce ? Float3(0.74, 0.82, 0.88) : Float3(0.16, 0.36, 0.50)
            m.addQuad(Float3(x0, y, z0), Float3(x0, y, z1), Float3(x1, y, z1), Float3(x1, y, z0), color: blue)
            water = m
        }
        progress?(1)
        var backdrop = Backdrop.build(route: route, terrain: terrain)
        var cuttings = roadside.rock
        SeasonPainter.apply(season, to: &cuttings)
        var furniture = buildFurniture(route: route, terrain: terrain, railed: roadside.railed)
        furniture.append(roadside.rails)
        furniture.append(RoadSigns.build(route: route, terrain: terrain))
        if quality != .low { furniture.append(RoadsideProps.build(route: route, terrain: terrain, roadside: roadside)) }
        if let place = terrain.place, let w = route.waterLevel {
            for b in place.bridges(on: route) { furniture.append(LandmarkMeshes.bridge(route: route, over: b, water: w)) }
        }
        SeasonPainter.apply(season, to: &backdrop)
        SeasonPainter.apply(season, to: &furniture)
        let rotors = plan.landmarks.filter { $0.kind == .windTurbines }.enumerated().map { i, l in
            Rotor(hub: l.position + Float3(Float(sin(l.yaw)) * 4.6, 72.5, Float(cos(l.yaw)) * 4.6), yaw: l.yaw, phase: Float(i) * 0.7)
        }
        return WorldGeometry(terrain: terrain, terrainChunks: chunks, sceneryChunks: scenery, foliageChunks: foliage, road: road, arches: arches,
                             water: water, backdrop: backdrop, furniture: furniture, cuttings: cuttings, stats: stats, season: season,
                             landmarks: plan.landmarks, rotors: rotors, casters: quality.shadows ? casters : [])
    }

    // MARK: Road

    /// Asphalt ribbon with edge lines and a dashed centre line (3 m line, 9 m gap).
    public static func buildRoad(route: Route, rider: String? = nil, words: UInt64 = 0) -> Mesh {
        var m = Mesh()
        let n = route.points.count
        let half = Float(Terrain.roadHalfWidth)
        let asphalt = Float3(0.30, 0.294, 0.284) // the shader does the rest: age, wheel tracks, stones, cracks
        let shoulder = Float3(0.40, 0.38, 0.34)
        let paint = Float3(0.92, 0.92, 0.88)
        let lift: Float = 0.06
        let marks = RoadPaint.marks(route: route, rider: rider, words: words)
        m.reserve(vertices: n * 16, indices: n * 30)

        func frame(_ i: Int) -> (p: Float3, side: Float3) {
            let p = route.points[i]
            let h = route.headings[i]
            // Rider's right = forward × up = (-hz, 0, hx) in a Y-up right-handed world.
            let right = Float3(Float(-h.y), 0, Float(h.x))
            return (Float3(Float(p.x), Float(p.y) + lift, Float(p.z)), right)
        }

        // Strips are built as smooth ribbons (shared vertices along the road). The texture coordinates are
        // metres right of the centre line and along the road; a loop gets its first row twice so they never jump back.
        let rows = route.isLoop ? n + 1 : n
        func ribbon(from a: Float, to b: Float, dy: Float, color: Float3, to other: Float3? = nil, dashed: Bool = false, dropOuter: Float = 0) {
            let stride = route.isLoop ? n : n - 1
            var base = UInt32(m.vertexCount)
            for row in 0..<rows {
                let f = frame(row % n)
                let pa = f.p + f.side * a + Float3(0, dy - (a.magnitude > half ? dropOuter : 0), 0)
                let pb = f.p + f.side * b + Float3(0, dy - (b.magnitude > half ? dropOuter : 0), 0)
                m.addVertex(pa, normal: Float3(0, 1, 0), color: color)
                m.addVertex(pb, normal: Float3(0, 1, 0), color: other ?? color)
                let along = Float(Double(row) * route.spacing)
                m.uvs.append(SIMD2(a, along)); m.uvs.append(SIMD2(b, along))
            }
            let dashPeriod = 12.0, dashLen = 3.0
            for i in 0..<stride {
                if dashed {
                    let d = Double(i) * route.spacing
                    if d.truncatingRemainder(dividingBy: dashPeriod) >= dashLen { continue }
                    // no centre line through the words and lines painted for segments
                    if marks.contains(where: { d > $0.from - 2.5 && d < $0.to + 4 }) { continue }
                }
                let j = i + 1
                let a0 = base + UInt32(2 * i), b0 = a0 + 1
                let a1 = base + UInt32(2 * j), b1 = a1 + 1
                // ensure upward-facing winding regardless of which side a/b are on
                if a < b {
                    m.indices.append(contentsOf: [a0, b0, b1, a0, b1, a1])
                } else {
                    m.indices.append(contentsOf: [a0, a1, b1, a0, b1, b0])
                }
            }
            base = UInt32(m.vertexCount)
        }

        // gravel shoulders that dip into the terrain bed so no seams show
        if route.surface == .gravel {
            // Swedish gravel road: grey-brown, two worn wheel tracks, grassy verges, no paint.
            let gravel = Float3(0.58, 0.52, 0.43), track = Float3(0.47, 0.42, 0.35), verge = Float3(0.36, 0.44, 0.24)
            m.setKind(.terrain)
            ribbon(from: half, to: half + 1.6, dy: -0.02, color: verge, dropOuter: 0.5)
            ribbon(from: -half - 1.6, to: -half, dy: -0.02, color: verge, dropOuter: 0.5)
            m.setKind(.gravel)
            ribbon(from: -half, to: half, dy: 0, color: gravel)
            ribbon(from: 0.9, to: 1.7, dy: 0.008, color: track)
            ribbon(from: -1.7, to: -0.9, dy: 0.008, color: track)
        } else {
            m.setKind(.gravel)
            ribbon(from: half, to: half + 1.6, dy: -0.02, color: shoulder, dropOuter: 0.5)
            ribbon(from: -half - 1.6, to: -half, dy: -0.02, color: shoulder, dropOuter: 0.5)
            m.setKind(.asphalt)
            ribbon(from: -half, to: half, dy: 0, color: asphalt)
            ribbon(from: half - 0.35, to: half - 0.2, dy: 0.012, color: paint)
            ribbon(from: -half + 0.2, to: -half + 0.35, dy: 0.012, color: paint)
            ribbon(from: -0.07, to: 0.07, dy: 0.012, color: paint, dashed: true)
        }
        m.append(RoadPaint.build(route: route, marks: marks))
        fixWinding(&m)
        return m
    }

    /// Makes every triangle face up (+Y). Cheap and robust regardless of travel direction.
    static func fixWinding(_ m: inout Mesh) {
        var k = 0
        while k + 2 < m.indices.count {
            let a = m.positions[Int(m.indices[k])], b = m.positions[Int(m.indices[k + 1])], c = m.positions[Int(m.indices[k + 2])]
            let u = b - a, v = c - a
            let ny = u.z * v.x - u.x * v.z
            if ny < 0 { m.indices.swapAt(k + 1, k + 2) }
            k += 3
        }
    }

    // MARK: Roadside furniture

    /// Swedish-style white edge posts with a black band and reflector every 50 m on
    /// both sides, plus a small blue kilometre sign every kilometre.
    public static func buildFurniture(route: Route, terrain: Terrain, railed: [Set<Int>] = [[], []]) -> Mesh {
        var m = Mesh()
        let white = Float3(0.94, 0.94, 0.92), black = Float3(0.08, 0.08, 0.08)
        let reflector = Float3(1.0, 0.75, 0.15), blue = Float3(0.05, 0.30, 0.70)
        var d = 25.0
        while d < route.length - 5 {
            let s = route.sample(at: d)
            let right = Vec2(-s.heading.y, s.heading.x)
            let idx = Int((d / route.spacing).rounded()) % route.points.count
            for (k, side) in [-1.0, 1.0].enumerated() where !railed[k].contains(idx) {
                let p = s.position.xz + right * (side * (Terrain.roadHalfWidth + 1.4))
                let y = Float(terrain.height(x: p.x, z: p.y))
                let c = Float3(Float(p.x), y, Float(p.y))
                Primitives.box(into: &m, min: c + Float3(-0.06, -0.3, -0.06), max: c + Float3(0.06, 0.95, 0.06), color: white)
                Primitives.box(into: &m, min: c + Float3(-0.065, 0.62, -0.065), max: c + Float3(0.065, 0.78, 0.065), color: black)
                Primitives.box(into: &m, min: c + Float3(-0.03, 0.82, -0.07), max: c + Float3(0.03, 0.9, 0.07), color: reflector)
            }
            d += 50
        }
        var km = 1000.0
        while km < route.length - 50 {
            let s = route.sample(at: km)
            let right = Vec2(-s.heading.y, s.heading.x)
            let p = s.position.xz + right * (Terrain.roadHalfWidth + 2.2)
            let y = Float(terrain.height(x: p.x, z: p.y))
            let c = Float3(Float(p.x), y, Float(p.y))
            Primitives.box(into: &m, min: c + Float3(-0.05, -0.3, -0.05), max: c + Float3(0.05, 1.8, 0.05), color: Float3(0.6, 0.6, 0.62))
            let yaw = Float(atan2(s.heading.x, s.heading.y))
            var sign = Mesh()
            Primitives.box(into: &sign, min: Float3(-0.35, 1.5, -0.03), max: Float3(0.35, 2.0, 0.03), color: blue)
            Primitives.box(into: &sign, min: Float3(-0.28, 1.58, 0.03), max: Float3(0.28, 1.62, 0.04), color: white)
            Primitives.box(into: &sign, min: Float3(-0.28, 1.88, 0.03), max: Float3(0.28, 1.92, 0.04), color: white)
            m.append(sign, transform: MeshTransform(translation: c, yaw: yaw))
            km += 1000
        }
        return m
    }

    // MARK: Arches

    public static func buildArches(route: Route) -> Mesh {
        var m = Mesh()
        let half = Float(Terrain.roadHalfWidth + 2)
        func place(_ proto: Mesh, at distance: Double) {
            let s = route.sample(at: distance)
            // arch spans local X; align X with the road's lateral axis → yaw so local +Z = heading
            let yaw = Float(atan2(s.heading.x, s.heading.y))
            m.append(proto, transform: MeshTransform(
                translation: Float3(Float(s.position.x), Float(s.position.y), Float(s.position.z)), yaw: yaw))
        }
        place(Primitives.arch(halfWidth: half, color: Float3(0.1, 0.1, 0.1), checkered: true), at: 0)
        if !route.isLoop {
            place(Primitives.arch(halfWidth: half, color: Float3(0.1, 0.1, 0.1), checkered: true), at: route.length - 1)
        }
        for seg in route.segments {
            let color = seg.kind == .climb ? Float3(0.90, 0.38, 0.08) : Float3(0.10, 0.62, 0.30)
            let proto = Primitives.arch(halfWidth: half, color: color, checkered: false)
            place(proto, at: seg.startDistance)
            place(proto, at: seg.endDistance)
        }
        return m
    }

    // MARK: Scenery

    static func buildScenery(route: Route, terrain: Terrain, quality: WorldQuality = .high, season: Season = .summer,
                             landmarks: [Landmark] = [], roadside: Roadside.Result? = nil,
                             stats: inout WorldGeometry.Stats) -> (scenery: [Terrain.Chunk], foliage: [Terrain.Chunk], casters: [ShadowCaster]) {
        let chunkSize = 64.0 * terrain.cellSize
        let chunkCols = Int((terrain.width / chunkSize).rounded(.up))
        let chunkRows = Int((terrain.depth / chunkSize).rounded(.up))
        var meshes = [Mesh](repeating: Mesh(), count: chunkCols * chunkRows)
        var plants = [Mesh](repeating: Mesh(), count: chunkCols * chunkRows)
        /// Textured prototypes go to the foliage meshes, everything else to the scenery.
        func plant(_ proto: Mesh, x: Double, z: Double, transform: MeshTransform, tint: Float3 = Float3(1, 1, 1)) {
            if proto.uvs.isEmpty {
                meshes[chunkIndex(x, z)].append(proto, transform: transform, tint: tint)
            } else {
                plants[chunkIndex(x, z)].append(proto, transform: transform, tint: tint)
            }
        }
        func chunkIndex(_ x: Double, _ z: Double) -> Int {
            let c = min(max(Int((x - terrain.originX) / chunkSize), 0), chunkCols - 1)
            let r = min(max(Int((z - terrain.originZ) / chunkSize), 0), chunkRows - 1)
            return r * chunkCols + c
        }

        let nature = NatureSet.make(season: season)
        // Shadows: how tall and wide each kind of tree is.
        var casters: [ShadowCaster] = []
        let casterRange = quality == .high ? 150.0 : 80
        func size(_ t: NatureSet.Tree) -> (height: Float, radius: Float) {
            guard let b = t.far.first?.bounds else { return (10, 2) }
            return (b.max.y, max(b.max.x - b.min.x, b.max.z - b.min.z) / 2)
        }
        let sizes = [nature.spruce, nature.pine, nature.birch, nature.broadleaf].map(size)
        var rng = SeededRandom(seed: route.seed &+ 99)
        let style = terrain.style
        let water = terrain.waterLevel

        // nothing grows through a tower, a church or a mast
        let bigLandmarks = landmarks.filter { $0.kind.footprint > 0 }.map {
            (p: Vec2(Double($0.position.x), Double($0.position.z)), r: $0.kind.footprint)
        }
        func usable(_ x: Double, _ z: Double, clearance: Double) -> (h: Double, n: Vec3)? {
            guard terrain.contains(x: x, z: z) else { return nil }
            if terrain.roadDistance(x: x, z: z) < clearance + terrain.cellSize { // cheap pre-check
                if terrain.roadDistance(x: x, z: z, route: route) < clearance { return nil }
            }
            if let place = terrain.place, place.cover(x: x, z: z) == PlaceMap.house { return nil }
            let h = terrain.height(x: x, z: z)
            if let w = water, h < w + 1.2 { return nil }
            if let roadside, roadside.isInCutting(x: x, z: z, route: route, terrain: terrain) { return nil }
            for l in bigLandmarks where (Vec2(x, z) - l.p).length < l.r + clearance * 0.5 { return nil }
            return (h, terrain.normal(x: x, z: z))
        }

        // the ridge at Ales stenar is bare: grass, stones, sky and sea
        let ridge = landmarks.first { $0.kind == .stoneShip }.map { Vec2(Double($0.position.x), Double($0.position.z)) }
        func bare(_ x: Double, _ z: Double) -> Bool { ridge.map { (Vec2(x, z) - $0).length < 420 } ?? false }

        // Trees: dense jittered grid near the road, sparse further out.
        let long = route.length > 15_000
        let base: [(spacing: Double, minD: Double, maxD: Double)] = long
            ? [(12.5, 9, 150), (26, 150, 650)]
            : [(10.5, 9, 210), (18, 210, 850)]
        let rural = terrain.place?.rural == true
        // Full trees by the road, lighter ones behind them, then portraits of trees. The rings
        // tighten on long routes so the memory stays bounded.
        let lodScale = min(1, max(0.45, 10_000 / route.length)) * (quality == .low ? 0.6 : 1)
        let nearTrees = 24 * lodScale, midTrees = 44 * lodScale
        // Lower quality: wider spacing (fewer trees) and a shorter forest band.
        let k = 1 / (quality.treeDensity * route.sceneryDensity).squareRoot()
        let bands = base.map { (spacing: $0.spacing * k, minD: $0.minD, maxD: $0.maxD * quality.viewScale) }
        for band in bands {
            var z = terrain.originZ
            while z < terrain.originZ + terrain.depth {
                var x = terrain.originX
                while x < terrain.originX + terrain.width {
                    let jx = x + rng.range(0, band.spacing), jz = z + rng.range(0, band.spacing)
                    let roll = rng.unit(), kindRoll = rng.unit(), scaleRoll = rng.unit(), yawRoll = rng.unit()
                    x += band.spacing
                    let dApprox = terrain.roadDistance(x: jx, z: jz)
                    guard dApprox >= band.minD - terrain.cellSize, dApprox < band.maxD else { continue }
                    let density = terrain.forestDensity(x: jx, z: jz)
                    // sparse lone trees in meadows, thick in forests
                    guard roll < (terrain.crop(at: jx, jz) == nil ? 0.05 : 0.006) + density * 0.9 else { continue }
                    guard !bare(jx, jz), let spot = usable(jx, jz, clearance: max(band.minD, 9)) else { continue }
                    if spot.n.y < 0.8 { continue }
                    if let tl = style.treeLine, spot.h > tl + (density - 0.5) * 40 { continue }
                    let birchShare = 0.12 + (1 - density) * 0.45
                    let variant = (yawRoll * 7919).truncatingRemainder(dividingBy: 1)
                    let lod = dApprox < nearTrees ? 0 : (dApprox < midTrees ? 1 : 2)
                    let tree: NatureSet.Tree
                    let species: Int
                    let light = Float(0.82 + 0.34 * variant) // no two trees quite the same green
                    let tint: Float3
                    if rural, kindRoll < 0.9 { // Skåne: beech, elm and birch, hardly any spruce
                        species = kindRoll < 0.62 ? 3 : 2
                        tree = species == 3 ? nature.broadleaf : nature.birch
                        tint = Float3(light * Float(0.94 + 0.12 * scaleRoll), light, light * 0.97)
                    } else if kindRoll < birchShare {
                        // open ground gets a mix of birch and other broadleaf trees
                        species = density < 0.35 && kindRoll < birchShare * 0.5 ? 3 : 2
                        tree = species == 3 ? nature.broadleaf : nature.birch
                        tint = Float3(light * Float(0.94 + 0.12 * scaleRoll), light, light * 0.97)
                    } else if kindRoll < birchShare + 0.3 {
                        species = 1
                        tree = nature.pine
                        tint = Float3(light * 1.02, light, light)
                    } else {
                        species = 0
                        tree = nature.spruce
                        tint = Float3(light * Float(0.92 + 0.2 * yawRoll), light, light * 1.02)
                    }
                    let scale = Float(0.7 + 0.6 * scaleRoll)
                    plant(NatureSet.pick(tree.lod(lod), (variant * 31).truncatingRemainder(dividingBy: 1)), x: jx, z: jz, transform: MeshTransform(
                        translation: Float3(Float(jx), Float(spot.h) - 0.3, Float(jz)),
                        yaw: Float(yawRoll * 2 * .pi), uniformScale: scale), tint: tint)
                    if dApprox < casterRange {
                        casters.append(ShadowCaster(base: Float3(Float(jx), Float(spot.h), Float(jz)), height: sizes[species].height * scale,
                                                    radius: sizes[species].radius * scale, round: species != 0))
                    }
                    stats.trees += 1
                }
                z += band.spacing
            }
        }

        // Bushes and juniper near the road for detail at eye level.
        let bushSpacing = 7.0 / (quality.bushDensity * route.sceneryDensity).squareRoot()
        var bz = terrain.originZ
        while bz < terrain.originZ + terrain.depth {
            var bx = terrain.originX
            while bx < terrain.originX + terrain.width {
                let jx = bx + rng.range(0, bushSpacing), jz = bz + rng.range(0, bushSpacing)
                let roll = rng.unit(), pick = rng.unit(), sc = rng.range(0.6, 1.4), yaw = rng.range(0, 2 * .pi)
                bx += bushSpacing
                let dApprox = terrain.roadDistance(x: jx, z: jz)
                guard dApprox > 5, dApprox < 40, roll < 0.32 else { continue }
                if terrain.crop(at: jx, jz) != nil { continue }
                guard !bare(jx, jz), let spot = usable(jx, jz, clearance: 6.5) else { continue }
                if let tl = style.treeLine, spot.h > tl + 120 { continue }
                let forest = terrain.forestDensity(x: jx, z: jz)
                let proto: Mesh
                if forest > 0.5, pick < 0.6, !nature.ferns.isEmpty, season != .winter {
                    proto = NatureSet.pick(nature.ferns, pick) // ferns in the shade under the trees
                } else {
                    proto = pick < 0.8 ? NatureSet.pick(nature.bushes, (yaw * 101).truncatingRemainder(dividingBy: 1)) : nature.junipers[0]
                }
                plant(proto, x: jx, z: jz, transform: MeshTransform(
                    translation: Float3(Float(jx), Float(spot.h) - 0.1, Float(jz)), yaw: Float(yaw), uniformScale: Float(sc)),
                    tint: Float3(repeating: Float(0.82 + roll)))
            }
            bz += bushSpacing
        }

        // Grass tufts and wildflowers on the verges, where the eye is.
        let grassRate = quality.groundCoverDensity * season.grassDensity * route.sceneryDensity
        let flowerRate = quality.groundCoverDensity * season.flowerDensity * route.sceneryDensity
        if grassRate > 0 || flowerRate > 0 {
            let step = route.length > 15_000 ? 2.2 : 1.4
            let perSide = nature.grass[0].uvs.isEmpty ? 1 : 6 // the textured tufts are light
            var d = 0.0
            var placedCover = 0
            while d < route.length {
                let s = route.sample(at: d)
                let right = Vec2(-s.heading.y, s.heading.x)
                d += step
                for k in 0..<(2 * perSide) {
                    let side = k % 2 == 0 ? -1.0 : 1.0
                    let roll = rng.unit(), off = rng.range(0, 1), along = rng.range(-0.7, 0.7)
                    let pick = rng.unit(), yaw = rng.range(0, 2 * .pi), sc = rng.range(0.75, 1.35)
                    let isFlower = pick < 0.12 * flowerRate / max(grassRate + flowerRate * 0.12, 0.001)
                    let rate = isFlower ? flowerRate : grassRate
                    guard roll < 0.6 * min(1, rate) else { continue }
                    // dense right at the verge, thinning out to ~14 m
                    let offset = Terrain.roadHalfWidth + 1.9 + off * off * 16
                    let pos = s.position.xz + right * (side * offset) + s.heading * along
                    guard let spot = usable(pos.x, pos.y, clearance: Terrain.roadHalfWidth + 1.8), spot.n.y > 0.8 else { continue }
                    if let tl = style.treeLine, spot.h > tl + 60 { continue }
                    let shuffle = (pick * 991).truncatingRemainder(dividingBy: 1)
                    plant(NatureSet.pick(isFlower ? nature.flowers : nature.grass, shuffle), x: pos.x, z: pos.y, transform: MeshTransform(
                        translation: Float3(Float(pos.x), Float(spot.h) - 0.03, Float(pos.y)), yaw: Float(yaw), uniformScale: Float(sc)),
                        tint: (terrain.crop(at: pos.x, pos.y).map { $0 * 2.6 } ?? Float3(1, 1, 1)) * Float(0.85 + 0.3 * roll))
                    placedCover += 1
                }
            }
            stats.groundCover = placedCover
        }

        // Forest floor beside the road: stumps, fallen logs and mushrooms under the trees.
        if !nature.forestFloor.isEmpty, quality != .low, season != .winter {
            var d = 0.0
            while d < route.length {
                let s = route.sample(at: d)
                d += 9
                let roll = rng.unit(), side = rng.unit() < 0.5 ? -1.0 : 1.0, off = rng.range(9, 26)
                let pick = rng.unit(), yaw = rng.range(0, 2 * .pi), sc = rng.range(0.8, 1.6)
                let right = Vec2(-s.heading.y, s.heading.x)
                let pos = s.position.xz + right * (side * off)
                guard terrain.forestDensity(x: pos.x, z: pos.y) > 0.55, roll < 0.45 else { continue }
                guard let spot = usable(pos.x, pos.y, clearance: 8), spot.n.y > 0.85 else { continue }
                meshes[chunkIndex(pos.x, pos.y)].append(NatureSet.pick(nature.forestFloor, pick), transform: MeshTransform(
                    translation: Float3(Float(pos.x), Float(spot.h) - 0.05, Float(pos.y)), yaw: Float(yaw), uniformScale: Float(sc)))
            }
        }

        // Wooden fences along the fields, on the field side of the road.
        if let fence = nature.fence {
            let length: Float = 2.4
            // the model keeps its own proportions; stretch it to the panel length and 1.1 m tall
            let b = fence.bounds
            let size = Float3(length / max(b.max.x - b.min.x, 0.01), 1.1 / max(b.max.y, 0.01), 1)
            for c in terrain.clearings where c.kind == .farmland {
                var d = c.routeDistance - c.radius
                while d < c.routeDistance + c.radius {
                    let s = route.sample(at: d)
                    d += Double(length)
                    let right = Vec2(-s.heading.y, s.heading.x)
                    let side: Double = ((c.center - s.position.xz).x * right.x + (c.center - s.position.xz).y * right.y) >= 0 ? 1 : -1
                    let pos = s.position.xz + right * (side * (Terrain.roadHalfWidth + 5))
                    guard (pos - c.center).length < c.radius * 0.95, let spot = usable(pos.x, pos.y, clearance: Terrain.roadHalfWidth + 3) else { continue }
                    meshes[chunkIndex(pos.x, pos.y)].append(fence, transform: MeshTransform(
                        translation: Float3(Float(pos.x), Float(spot.h) - 0.05, Float(pos.y)),
                        yaw: Float(atan2(-s.heading.y, s.heading.x)), scale: size))
                }
            }
        }

        // Landmarks
        do {
            let church = LandmarkMeshes.church(), turbine = LandmarkMeshes.turbineTower(), lighthouse = LandmarkMeshes.lighthouse()
            let mast = LandmarkMeshes.mast(), summit = LandmarkMeshes.summit()
            let tower = LandmarkMeshes.tower(), tvMast = LandmarkMeshes.tvMast(), fabod = LandmarkMeshes.fabod()
            let kinds = Set(landmarks.map(\.kind))
            let headframe = kinds.contains(.headframe) ? LandmarkMeshes.headframe() : Mesh()
            let castle = kinds.contains(.castle) ? LandmarkMeshes.castle() : Mesh()
            let windmill = kinds.contains(.windmill) ? LandmarkMeshes.windmill() : Mesh()
            let seaStacks = kinds.contains(.seaStacks) ? LandmarkMeshes.seaStacks() : Mesh()
            let dalaHorse = kinds.contains(.dalaHorse) ? LandmarkMeshes.dalaHorse() : Mesh()
            let maypole = kinds.contains(.maypole) ? LandmarkMeshes.maypole() : Mesh()
            for l in landmarks {
                let proto: Mesh
                switch l.kind {
                case .church: proto = church
                case .windTurbines: proto = turbine
                case .tower: proto = tower
                case .tvMast: proto = tvMast
                case .fabod: proto = fabod
                case .headframe: proto = headframe
                case .castle: proto = castle
                case .windmill: proto = windmill
                case .seaStacks: proto = seaStacks
                case .dalaHorse: proto = dalaHorse
                case .maypole: proto = maypole
                case .lighthouse: proto = lighthouse
                case .mast: proto = mast
                case .summit: proto = summit
                case .nordiskaMuseet: proto = LandmarkMeshes.nordiskaMuseet()
                case .vasamuseet: proto = LandmarkMeshes.vasamuseet()
                case .gronaLund: proto = LandmarkMeshes.gronaLund()
                case .bredablick: proto = LandmarkMeshes.bredablick()
                case .kaknastornet: proto = LandmarkMeshes.kaknastornet()
                case .glimmingehus: proto = LandmarkMeshes.glimmingehus()
                case .whiteChurch: proto = LandmarkMeshes.steppedChurch(stone: false)
                case .stoneChurch: proto = LandmarkMeshes.steppedChurch(stone: true)
                case .smockMill: proto = LandmarkMeshes.smockMill()
                case .brickChurch: proto = LandmarkMeshes.brickChurch()
                case .stoneShip: // every stone stands on its own piece of ground
                    meshes[chunkIndex(Double(l.position.x), Double(l.position.z))].append(
                        LandmarkMeshes.stoneShip(at: l.position, yaw: l.yaw) { terrain.height(x: $0, z: $1) })
                    continue
                case .village, .farmland, .bridge: continue
                }
                meshes[chunkIndex(Double(l.position.x), Double(l.position.z))].append(
                    proto, transform: MeshTransform(translation: l.position, yaw: l.yaw))
            }
        }

        // A real place: its own houses, and lamps along the road.
        if let place = terrain.place {
            for b in place.buildings {
                let c = b.outline.reduce(Vec2(0, 0), +) * (1 / Double(b.outline.count))
                guard terrain.contains(x: c.x, z: c.y) else { continue }
                let away = terrain.roadDistance(x: c.x, z: c.y)
                if quality == .low, away > 500, b.height < 8 { continue }
                let node = terrain.index(min(max(Int((c.x - terrain.originX) / terrain.cellSize), 0), terrain.cols - 1),
                                         min(max(Int((c.y - terrain.originZ) / terrain.cellSize), 0), terrain.rows - 1))
                PlaceBuildings.add(b, ground: { terrain.height(x: $0.x, z: $0.y) }, away: away,
                                   road: route.points[Int(terrain.nearestRoutePoint[node])].xz, to: &meshes[chunkIndex(c.x, c.y)])
                if away < 60, b.height < 14 {
                    let r = b.outline.map { ($0 - c).length }.max()!
                    if r < 14 { casters.append(ShadowCaster(base: Float3(Float(c.x), Float(terrain.height(x: c.x, z: c.y)), Float(c.y)), height: Float(b.height), radius: Float(r * 0.75), round: true)) }
                }
                stats.houses += 1
            }
            let lamp = LandmarkMeshes.streetLamp()
            var d = 30.0, side = 1.0
            while d < route.length {
                let s = route.sample(at: d), right = Vec2(-s.heading.y, s.heading.x)
                let lp = s.position.xz + right * (side * (Terrain.roadHalfWidth + 2.2))
                if place.shore(x: lp.x, z: lp.y) > 2, place.cover(x: lp.x + right.x * side * 8, z: lp.y + right.y * side * 8) != PlaceMap.wood,
                   !rural || place.cover(x: lp.x + right.x * side * 8, z: lp.y + right.y * side * 8) <= PlaceMap.garden,
                   let spot = usable(lp.x, lp.y, clearance: Terrain.roadHalfWidth + 1.5) {
                    meshes[chunkIndex(lp.x, lp.y)].append(lamp, transform: MeshTransform(
                        translation: Float3(Float(lp.x), Float(spot.h), Float(lp.y)), yaw: Float(atan2(right.y * side, -right.x * side))))
                }
                side = -side
                d += 34
            }
            if rural { // rows of pollard willows between the road and the fields
                let willows = (0..<3).map { LandmarkMeshes.pollardWillow(variant: $0) }
                var from = 120.0
                while from < route.length {
                    let roll = rng.unit(), side = rng.unit() < 0.5 ? -1.0 : 1.0, run = rng.range(140, 320)
                    defer { from += run + 60 }
                    guard roll < 0.42 else { continue }
                    for d in stride(from: from, to: min(from + run, route.length), by: 9) {
                        if landmarks.contains(where: { $0.kind == .glimmingehus && abs($0.routeDistance - d) < 600 }) { continue } // the keep is seen across the fields
                        let s = route.sample(at: d), right = Vec2(-s.heading.y, s.heading.x), turn = rng.range(0, 2 * .pi), size = rng.range(0.85, 1.15)
                        let p = s.position.xz + right * (side * (Terrain.roadHalfWidth + 3.6)), field = s.position.xz + right * (side * 18)
                        guard terrain.crop(at: field.x, field.y) != nil, let spot = usable(p.x, p.y, clearance: Terrain.roadHalfWidth + 3) else { continue }
                        plant(willows[min(Int(turn), 2)], x: p.x, z: p.y, transform: MeshTransform(
                            translation: Float3(Float(p.x), Float(spot.h) - 0.1, Float(p.y)), yaw: Float(turn), uniformScale: Float(size)), tint: Float3(1, 1, 1))
                        if season != .winter {
                            let crown = nature.bushes[Int(turn * 10) % nature.bushes.count], b = crown.bounds
                            let wide = Float(size) * 3.0 / max(b.max.x - b.min.x, b.max.z - b.min.z, 0.1), high = Float(size) * 2.5 / max(b.max.y - b.min.y, 0.1)
                            plant(crown, x: p.x, z: p.y, transform: MeshTransform(
                                translation: Float3(Float(p.x), Float(spot.h) + Float(size) * 1.7 - b.min.y * high, Float(p.y)), yaw: Float(turn), scale: Float3(wide, high, wide)))
                        }
                        casters.append(ShadowCaster(base: Float3(Float(p.x), Float(spot.h), Float(p.y)), height: 5, radius: 1.7, round: true))
                        stats.trees += 1
                    }
                }
            }
        }

        // Villages: houses lining the road and street lamps; fields get round bales.
        do {
            let house = Primitives.cottage(), lamp = LandmarkMeshes.streetLamp(), bale = LandmarkMeshes.hayBale()
            for c in terrain.clearings {
                let d0 = c.routeDistance - c.radius * 0.8, d1 = c.routeDistance + c.radius * 0.8
                if c.kind == .village {
                    var d = d0
                    var side = 1.0
                    while d < d1 {
                        let s = route.sample(at: d)
                        let right = Vec2(-s.heading.y, s.heading.x)
                        // lamp on alternating sides every 32 m
                        let lp = s.position.xz + right * (side * (Terrain.roadHalfWidth + 2.2))
                        if let spot = usable(lp.x, lp.y, clearance: Terrain.roadHalfWidth + 1.5) {
                            meshes[chunkIndex(lp.x, lp.y)].append(lamp, transform: MeshTransform(
                                translation: Float3(Float(lp.x), Float(spot.h), Float(lp.y)),
                                yaw: Float(atan2(right.y * side, -right.x * side))))
                        }
                        // a house now and then, set back from the road and facing it
                        if rng.unit() < 0.55 {
                            let hp = s.position.xz + right * (side * rng.range(17, 34))
                            if let spot = usable(hp.x, hp.y, clearance: 14), spot.n.y > 0.93 {
                                let toRoad = (s.position.xz - hp).normalized
                                meshes[chunkIndex(hp.x, hp.y)].append(house, transform: MeshTransform(
                                    translation: Float3(Float(hp.x), Float(spot.h), Float(hp.y)), yaw: Float(atan2(toRoad.x, toRoad.y))))
                                stats.houses += 1
                            }
                        }
                        side = -side
                        d += 32
                    }
                } else {
                    for _ in 0..<14 {
                        let a = rng.range(0, 2 * .pi), r = rng.range(0, c.radius * 0.7)
                        let p = c.center + Vec2(cos(a), sin(a)) * r
                        guard terrain.roadDistance(x: p.x, z: p.y) > 14, let spot = usable(p.x, p.y, clearance: 12), spot.n.y > 0.95 else { continue }
                        meshes[chunkIndex(p.x, p.y)].append(bale, transform: MeshTransform(
                            translation: Float3(Float(p.x), Float(spot.h) - 0.05, Float(p.y)), yaw: Float(rng.range(0, .pi))))
                    }
                }
            }
        }

        // Rocks: more on mountains, a few boulders elsewhere.
        let rockCount = Int(Double(route.theme == .mountain ? 1400 : (route.theme == .coast && route.place == nil ? 1800 : 350)) * quality.treeDensity)
        var placed = 0, attempts = 0
        while placed < rockCount && attempts < rockCount * 20 {
            attempts += 1
            let x = terrain.originX + rng.unit() * terrain.width
            let z = terrain.originZ + rng.unit() * terrain.depth
            let s = rng.range(0.6, 2.6), yaw = rng.range(0, 2 * .pi), pick = Int(rng.unit() * 4) % 4
            guard terrain.roadDistance(x: x, z: z) < 700, let spot = usable(x, z, clearance: 7) else { continue }
            let rockProto = nature.rocks[pick % nature.rocks.count]
            meshes[chunkIndex(x, z)].append(rockProto, transform: MeshTransform(
                translation: Float3(Float(x), Float(spot.h) - Float(s) * 0.25, Float(z)),
                yaw: Float(yaw), scale: Float3(Float(s), Float(s * 0.8), Float(s))))
            placed += 1
        }
        stats.rocks = placed

        // Cottages: in clearings 18–60 m from the road, facing it, some with a flag.
        do {
            let cottage = Primitives.cottage()
            let flag = Primitives.flagpole()
            let target = terrain.place == nil ? Int(route.length / 450) : 0
            var houses = 0
            var tries = 0
            while houses < target && tries < target * 60 {
                tries += 1
                let d = rng.unit() * route.length
                let side = rng.unit() < 0.5 ? -1.0 : 1.0
                let offset = rng.range(18, 60)
                let s = route.sample(at: d)
                let right = Vec2(-s.heading.y, s.heading.x)
                let pos = s.position.xz + right * (side * offset)
                guard terrain.forestDensity(x: pos.x, z: pos.y) < 0.45 else { continue }
                guard let spot = usable(pos.x, pos.y, clearance: 16), spot.n.y > 0.94 else { continue }
                if let tl = style.treeLine, spot.h > tl { continue }
                // face the road: local +Z (door side) points back towards the road
                let toRoad = (s.position.xz - pos).normalized
                let yaw = Float(atan2(toRoad.x, toRoad.y))
                let roof = rng.unit() < 0.5 ? Float3(0.18, 0.17, 0.17) : Float3(0.45, 0.20, 0.14)
                let ci = chunkIndex(pos.x, pos.y)
                meshes[ci].append(cottage, transform: MeshTransform(
                    translation: Float3(Float(pos.x), Float(spot.h), Float(pos.y)), yaw: yaw),
                    tint: Float3(1, 1, 1) * (roof.x > 0.3 ? 1 : 0.97))
                casters.append(ShadowCaster(base: Float3(Float(pos.x), Float(spot.h), Float(pos.y)), height: 5.5, radius: 4.2, round: true))
                if rng.unit() < 0.5 {
                    let fp = pos + toRoad * 7 + Vec2(-toRoad.y, toRoad.x) * 4
                    let fh = terrain.height(x: fp.x, z: fp.y)
                    meshes[chunkIndex(fp.x, fp.y)].append(flag, transform: MeshTransform(
                        translation: Float3(Float(fp.x), Float(fh), Float(fp.y)), yaw: Float(rng.range(0, 2 * .pi))))
                }
                houses += 1
            }
            if terrain.place == nil { stats.houses = houses }
        }

        func chunks(_ meshes: [Mesh]) -> [Terrain.Chunk] {
            var result: [Terrain.Chunk] = []
            for r in 0..<chunkRows {
                for c in 0..<chunkCols where !meshes[r * chunkCols + c].isEmpty {
                    let center = Vec3(terrain.originX + (Double(c) + 0.5) * chunkSize, 0,
                                      terrain.originZ + (Double(r) + 0.5) * chunkSize)
                    result.append(Terrain.Chunk(mesh: meshes[r * chunkCols + c], center: center))
                }
            }
            return result
        }
        return (chunks(meshes), chunks(plants), casters)
    }
}
