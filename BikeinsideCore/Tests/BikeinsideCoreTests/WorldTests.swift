import Foundation
import Testing
@testable import BikeinsideCore

@Suite struct WorldTests {
    @Test func primitivesFaceOutwards() {
        var m = Mesh()
        Primitives.blob(into: &m, center: Float3(), radius: Float3(1, 1, 1), color: Float3(1, 1, 1))
        Primitives.box(into: &m, min: Float3(-1, -1, -1), max: Float3(1, 1, 1), color: Float3(1, 1, 1), bottom: true)
        Primitives.frustum(into: &m, center: Float3(0, -1, 0), bottomRadius: 1, topRadius: 0.5, height: 2, sides: 8, color: Float3(1, 1, 1))
        for t in 0..<m.triangleCount {
            let a = m.positions[Int(m.indices[3 * t])], b = m.positions[Int(m.indices[3 * t + 1])], c = m.positions[Int(m.indices[3 * t + 2])]
            let centroid = (a + b + c) / 3
            let n = Mesh.faceNormal(a, b, c)
            #expect((n * centroid).sum() > 0, "triangle \(t) faces inwards")
        }
    }

    @Test func surfaceTagsRoundTripAndFollowAppend() {
        for kind in SurfaceKind.allCases {
            let t = SurfaceKind.tag(kind, sway: 17)
            #expect(SurfaceKind.kind(of: t) == kind)
            #expect(SurfaceKind.sway(of: t) == 17)
        }
        let spruce = Primitives.spruce(detail: true)
        #expect(spruce.tags.count == spruce.vertexCount)
        // trunk base planted, crown tip sways, crown is needles
        let top = spruce.positions.indices.max { spruce.positions[$0].y < spruce.positions[$1].y }!
        #expect(SurfaceKind.kind(of: spruce.tags[top]) == .needles)
        #expect(SurfaceKind.sway(of: spruce.tags[top]) > 15)
        let low = spruce.positions.indices.min { spruce.positions[$0].y < spruce.positions[$1].y }!
        #expect(SurfaceKind.sway(of: spruce.tags[low]) == 0)
        var m = Mesh()
        m.setKind(.asphalt)
        m.addTriangle(Float3(), Float3(1, 0, 0), Float3(0, 0, 1), color: Float3(1, 1, 1))
        m.append(spruce, transform: MeshTransform(translation: Float3(5, 0, 5)))
        #expect(m.tags.count == m.vertexCount)
        #expect(SurfaceKind.kind(of: m.tags[0]) == .asphalt)
        #expect(m.tags[3...] == spruce.tags[...])
        #expect(Primitives.cottage().tags.contains { SurfaceKind.kind(of: $0) == .glow })
    }

    @Test func seasonsFollowTheCalendarAndRepaintTheWorld() throws {
        #expect(Season.forMonth(1) == .winter)
        #expect(Season.forMonth(4) == .spring)
        #expect(Season.forMonth(7) == .summer)
        #expect(Season.forMonth(10) == .autumn)
        #expect(Season.forMonth(12) == .winter)
        let route = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: "skogsslingan")))
        let summer = WorldBuilder.build(route: route, quality: .medium, season: .summer)
        let winter = WorldBuilder.build(route: route, quality: .medium, season: .winter)
        let autumn = WorldBuilder.build(route: route, quality: .medium, season: .autumn)
        #expect(summer.stats.groundCover > 1000)
        #expect(winter.stats.groundCover == 0)
        func brightness(_ w: WorldGeometry) -> Float {
            var sum: Float = 0, n: Float = 0
            for c in w.terrainChunks { for col in c.mesh.colors { sum += col.x + col.y + col.z; n += 3 } }
            return sum / n
        }
        #expect(brightness(winter) > brightness(summer) + 0.3) // snow
        // bare birches: no leaf triangles left in winter, but plenty in summer
        func leafTriangles(_ w: WorldGeometry) -> Int {
            (w.sceneryChunks + w.foliageChunks).reduce(0) { acc, c in
                var k = 0, t = 0
                while k + 2 < c.mesh.indices.count {
                    if SurfaceKind.kind(of: c.mesh.tags[Int(c.mesh.indices[k])]) == .leaves { t += 1 }
                    k += 3
                }
                return acc + t
            }
        }
        #expect(leafTriangles(summer) > 1000)
        #expect(leafTriangles(winter) == 0)
        // autumn leaves are warm (red > green) somewhere
        let warm = (autumn.sceneryChunks + autumn.foliageChunks).contains { c in
            c.mesh.colors.indices.contains { SurfaceKind.kind(of: c.mesh.tags[$0]) == .leaves && c.mesh.colors[$0].x > c.mesh.colors[$0].y * 1.4 }
        }
        #expect(warm)
    }

    @Test(arguments: RouteLibrary.withTestRoad.map(\.id))
    func worldsHaveZonesAndLandmarks(id: String) throws {
        let route = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
        let world = WorldBuilder.build(route: route, quality: .low)
        let climbs = route.segments.filter { $0.kind == .climb }.count
        #expect(world.landmarks.filter { $0.kind == .summit }.count == climbs)
        if world.terrain.place != nil { // a real place has its own sights and houses
            let sights: Set<Landmark.Kind> = route.place == "osterlen" ? [.glimmingehus, .whiteChurch, .stoneChurch, .smockMill, .windTurbines]
                : route.place == "ystad" ? [.brickChurch, .lighthouse, .stoneShip, .smockMill, .whiteChurch]
                : [.nordiskaMuseet, .vasamuseet, .gronaLund, .bredablick, .kaknastornet, .bridge]
            #expect(Set(world.landmarks.map(\.kind)).subtracting([.summit]) == sights)
            #expect(world.landmarks.map(\.routeDistance) == world.landmarks.map(\.routeDistance).sorted())
            #expect(world.terrain.clearings.isEmpty && world.stats.houses > 1500)
            return
        }
        #expect(!world.terrain.clearings.isEmpty, "no open zones")
        switch route.theme {
        case .coast: #expect(world.landmarks.contains { $0.kind == .lighthouse })
        case .mountain: #expect(world.landmarks.contains { $0.kind == .mast || $0.kind == .tvMast })
        case .forest, .lake:
            #expect(world.rotors.count >= 1)
            #expect(world.landmarks.contains { $0.kind == .church } || route.length < 3200)
        }
        // every landmark the route asks for is there, beside the road and clear of trees
        for f in route.features {
            let l = try #require(world.landmarks.first { $0.kind == f.kind && $0.name == f.name })
            let s = route.sample(at: f.routeDistance)
            let d = (Vec2(Double(l.position.x), Double(l.position.z)) - s.position.xz).length
            #expect(abs(d - f.offset) < 1)
            #expect(world.terrain.roadDistance(x: Double(l.position.x), z: Double(l.position.z), route: route) > Terrain.roadHalfWidth + 4)
        }
        // landmarks sit on the ground, in order along the route
        for l in world.landmarks {
            let h = Float(world.terrain.height(x: Double(l.position.x), z: Double(l.position.z)))
            #expect(abs(l.position.y - h) < 1.5)
        }
        #expect(world.landmarks.map(\.routeDistance) == world.landmarks.map(\.routeDistance).sorted())
        // forest really opens up in a clearing
        let c = world.terrain.clearings[0]
        #expect(world.terrain.forestDensity(x: c.center.x, z: c.center.y) < 0.05)
    }

    @Test func standingRaisesTheHipsAndLegsStillReachThePedals() {
        let g = AvatarGeometry(heightCm: 180)
        let up = g.standingHip(pitch: 0.25)
        #expect(up.y > g.hip.y + 0.1)
        #expect(abs(up.x - g.hip.x) < 0.08)
        for a in stride(from: 0.0, to: 2 * .pi, by: 0.5) {
            let l = g.leg(crankAngle: a, side: 1, hip: up)
            let thigh = l.knee - l.hip, shin = l.ankle - l.knee
            #expect(abs((thigh * thigh).sum().squareRoot() - g.thighLength) < 0.03)
            #expect((shin * shin).sum().squareRoot() <= g.shinLength + 0.08)
        }
    }

    @Test func groundCoverPrototypesAreTaggedAndSway() {
        let tuft = Primitives.grassTuft(seed: 1)
        #expect(tuft.tags.allSatisfy { SurfaceKind.kind(of: $0) == .grass })
        #expect(tuft.tags.contains { SurfaceKind.sway(of: $0) > 5 })
        for k in 0..<3 {
            let f = Primitives.flowers(kind: k, seed: 2)
            #expect(f.vertexCount > 20 && f.vertexCount < 400)
        }
    }

    @Test func appendTransformsAndKeepsNormalsUnit() {
        var src = Mesh()
        Primitives.box(into: &src, min: Float3(0, 0, 0), max: Float3(1, 1, 1), color: Float3(1, 0, 0))
        var dst = Mesh()
        dst.append(src, transform: MeshTransform(translation: Float3(10, 0, 0), yaw: .pi / 2, scale: Float3(2, 1, 3)))
        #expect(dst.vertexCount == src.vertexCount)
        for n in dst.normals { #expect(abs((n * n).sum() - 1) < 1e-4) }
        // yaw +90°: local +X → world -Z
        let b = dst.bounds
        #expect(b.max.z <= 0.0001 && b.min.z >= -2.0001)
        #expect(abs(b.min.x - 10) < 1e-4 && abs(b.max.x - 13) < 1e-4)
    }

    @Test func foliageHasEverySpeciesAtEveryDistance() throws {
        let f = try #require(FoliageModel.shared)
        #expect(FoliageModel.atlasURL != nil)
        #expect(FoliageModel.parse([1, 2, 3]) == nil)
        for season in Season.allCases {
            let n = NatureSet.make(season: season)
            for t in [n.spruce, n.pine, n.birch, n.broadleaf] {
                #expect(t.near.allSatisfy { !$0.uvs.isEmpty && $0.triangleCount < 1000 && abs($0.bounds.min.y) < 2 && $0.bounds.max.y > 9 })
                #expect(t.far.allSatisfy { $0.vertexCount <= 40 })
            }
        }
        for m in f.meshes.values {
            #expect(m.uvs.count == m.vertexCount && m.uvs.allSatisfy { $0.x >= 0 && $0.x <= 1 && $0.y >= 0 && $0.y <= 1 })
            #expect(m.normals.allSatisfy { abs(($0 * $0).sum() - 1) < 0.01 })
        }
        // without the models the procedural plants still fill every slot
        #expect(!NatureSet.make(season: .summer, foliage: nil).grass.isEmpty)
    }

    @Test func prototypeBudgets() {
        // keep vertex counts small – these are instanced tens of thousands of times
        #expect(Primitives.spruce(detail: true).vertexCount <= 80)
        #expect(Primitives.pine(detail: true).vertexCount <= 90)
        #expect(Primitives.birch(detail: true).vertexCount <= 130)
        #expect(Primitives.spruce(detail: false).vertexCount <= 30)
    }

    @Test(arguments: RouteLibrary.withTestRoad.map(\.id))
    func worldIsConsistent(id: String) throws {
        let route = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
        let t0 = Date()
        let world = WorldBuilder.build(route: route)
        for chunk in world.terrainChunks { #expect(chunk.mesh.tags.allSatisfy { SurfaceKind.kind(of: $0) == .terrain }) }
        #expect(world.road.tags.count == world.road.vertexCount)
        #expect(world.road.tags.contains { SurfaceKind.kind(of: $0) == .asphalt || SurfaceKind.kind(of: $0) == .gravel })
        let elapsed = Date().timeIntervalSince(t0)
        let sceneryVerts = (world.sceneryChunks + world.foliageChunks).reduce(0) { $0 + $1.mesh.vertexCount }
        let terrainVerts = world.terrainChunks.reduce(0) { $0 + $1.mesh.vertexCount }
        print("[world] \(route.name): \(String(format: "%.2f", elapsed)) s, grid \(world.terrain.cols)x\(world.terrain.rows), trees \(world.stats.trees), rocks \(world.stats.rocks), houses \(world.stats.houses), cover \(world.stats.groundCover), tris \(world.stats.triangles), terrainVerts \(terrainVerts), sceneryVerts \(sceneryVerts), chunks \(world.terrainChunks.count)/\(world.sceneryChunks.count)")

        let terrain = world.terrain
        // Road bed sits just below the road everywhere along the route, except where a bridge crosses water.
        let bridges = terrain.place?.bridges(on: route) ?? []
        for i in stride(from: 0, to: route.points.count, by: 25) where !bridges.contains(where: { $0.contains(i) }) {
            let p = route.points[i]
            let h = terrain.height(x: p.x, z: p.z)
            #expect(h < p.y + 0.05, "terrain pokes through road at \(i)")
            #expect(h > p.y - 1.5, "road floating at \(i)")
            // and at the road edges
            let right = Vec2(-route.headings[i].y, route.headings[i].x)
            for side in [-1.0, 1.0] {
                let e = p.xz + right * (side * Terrain.roadHalfWidth)
                #expect(terrain.height(x: e.x, z: e.y) < p.y + 0.06, "terrain above road edge at \(i)")
            }
        }
        // distance field: nodes near the road are close, exact refinement agrees
        for i in stride(from: 0, to: route.points.count, by: 301) {
            let p = route.points[i]
            #expect(terrain.roadDistance(x: p.x, z: p.z, route: route) < 0.01)
            #expect(terrain.roadDistance(x: p.x, z: p.z) < terrain.cellSize)
        }
        if route.theme == .coast, route.place == nil, let w = route.waterLevel {
            // island: the loop's inside is land, beyond the shore is sea
            let insideLand = zip(terrain.heights, terrain.insideLoop).filter { $0.1 }.filter { Double($0.0) > w }.count
            let insideAll = terrain.insideLoop.filter { $0 }.count
            #expect(Double(insideLand) / Double(max(insideAll, 1)) > 0.9, "island interior is land")
            let sea = terrain.heights.filter { Double($0) < w - 2 }.count
            #expect(Double(sea) / Double(terrain.heights.count) > 0.3, "sea around the island")
        }
        if route.theme == .lake, let w = route.waterLevel {
            let underwater = terrain.heights.filter { Double($0) < w - 1 }.count
            #expect(Double(underwater) / Double(terrain.heights.count) > 0.15, "lake missing")
            #expect(terrain.insideLoop.contains(true))
        }
        #expect(world.stats.trees > 2000)
        #expect(world.stats.houses > 5)
        // ~36 bytes per vertex: 3.6M ≈ 130 MB on the high preset (model trees, grass, flowers, props)
        #expect(sceneryVerts < 3_600_000, "scenery too heavy")
        #expect(!world.road.isEmpty && !world.arches.isEmpty)
        // all indices in range
        for chunk in world.terrainChunks + world.sceneryChunks + world.foliageChunks {
            #expect(chunk.mesh.indices.allSatisfy { Int($0) < chunk.mesh.vertexCount })
            #expect(chunk.mesh.uvs.isEmpty || chunk.mesh.uvs.count == chunk.mesh.vertexCount)
            #expect(chunk.mesh.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        }
        // road faces up
        for k in stride(from: 0, to: world.road.indices.count, by: 3 * 50) {
            let a = world.road.positions[Int(world.road.indices[k])]
            let b = world.road.positions[Int(world.road.indices[k + 1])]
            let c = world.road.positions[Int(world.road.indices[k + 2])]
            #expect(Mesh.faceNormal(a, b, c).y > 0.5)
        }
    }
}

@Suite struct LegIKTests {
    @Test func kneeKeepsBoneLengthsAndBendsForward() {
        let hip = Vec2(-0.17, 0.93)
        for k in 0..<36 {
            let a = Double(k) / 36 * 2 * .pi
            let foot = LegIK.pedal(bottomBracket: Vec2(0, 0.3), crankLength: 0.17, angle: a)
            let knee = LegIK.knee(hip: hip, foot: foot, upper: 0.44, lower: 0.43)
            #expect(abs((knee - hip).length - 0.44) < 1e-6)
            #expect(abs((foot - knee).length - 0.43) < 1e-6)
            #expect(knee.x > hip.x)
        }
    }

    @Test func outOfReachStraightens() {
        let knee = LegIK.knee(hip: Vec2(0, 1), foot: Vec2(0, -5), upper: 0.5, lower: 0.5)
        #expect(abs(knee.x) < 1e-3 && abs(knee.y - 0.5) < 1e-3)
    }
}

@Suite struct AvatarTests {
    @Test func meshesAreValidAndOutward() {
        let g = AvatarGeometry(heightCm: 180)
        for m in [AvatarMeshes.bike(accent: Float3(1, 0, 0)), AvatarMeshes.wheel(), AvatarMeshes.crank(),
                  AvatarMeshes.torso(jersey: Float3(0, 0, 1), geometry: g), AvatarMeshes.head(jersey: Float3(0, 0, 1), geometry: g),
                  AvatarMeshes.thigh(), AvatarMeshes.shin(), AvatarMeshes.upperArm(jersey: Float3(1, 0, 0)), AvatarMeshes.forearm(),
                  AvatarMeshes.hand(), AvatarMeshes.limb(radius: 0.06, color: Float3(1, 1, 1)),
                  AvatarMeshes.shoe(), AvatarMeshes.joint(radius: 0.05, color: Float3(1, 1, 1))] {
            #expect(!m.isEmpty)
            #expect(m.indices.allSatisfy { Int($0) < m.vertexCount })
            #expect(m.normals.allSatisfy { abs(($0 * $0).sum() - 1) < 1e-3 })
            #expect(m.vertexCount < 6000)
        }
        // vertical tubes have outward faces
        for limb in [AvatarMeshes.limb(radius: 0.1, color: Float3(1, 1, 1)), AvatarMeshes.thigh(), AvatarMeshes.shin()] {
        for t in 0..<limb.triangleCount {
            let a = limb.positions[Int(limb.indices[3 * t])], b = limb.positions[Int(limb.indices[3 * t + 1])], c = limb.positions[Int(limb.indices[3 * t + 2])]
            let centroid = (a + b + c) / 3
            let n = Mesh.faceNormal(a, b, c)
            if abs(n.y) < 0.6 { #expect(n.x * centroid.x + n.z * centroid.z > 0) } // caps excluded
        }
        }
    }

    @Test func handsStayOnTheBarsAndFeetOnThePedalsInEveryStyle() {
        let g = AvatarGeometry(heightCm: 182)
        var poser = RiderPoser(geometry: g, seed: 3)
        // (speed, cadence, power, grade): cruising, sprinting, steep climb, tucked descent
        let scenes: [(Double, Double, Double, Double)] = [(10, 90, 200, 0), (15, 110, 900, 0), (3.5, 70, 330, 0.11), (17, 0, 0, -0.06)]
        for (v, c, p, gr) in scenes {
            for _ in 0..<200 { poser.update(dt: 0.05, speed: v, cadence: c, power: p, grade: gr) }
            let pose = poser.pose()
            for arm in pose.arms {
                let up = arm.elbow - arm.shoulder, fore = arm.hand - arm.elbow
                #expect(abs((up * up).sum().squareRoot() - g.upperArmLength) < 0.01)
                #expect(abs((fore * fore).sum().squareRoot() - g.forearmLength) < 0.04, "arm reaches the bars")
                #expect(arm.elbow.z * arm.side > arm.shoulder.z * arm.side - 0.05, "elbows point out, not in")
                #expect(arm.hand.y > 0.7 && arm.hand.x > 0.4)
            }
            for leg in pose.legs {
                let thigh = leg.knee - leg.hip
                #expect(abs((thigh * thigh).sum().squareRoot() - g.thighLength) < 0.06)
                #expect(leg.ankle.y < 0.6 && leg.ankle.y > 0.05)
            }
        }
    }

    @Test func ridersStandInSprintsAndTuckOnDescents() {
        let g = AvatarGeometry(heightCm: 180)
        var poser = RiderPoser(geometry: g, seed: 9)
        for _ in 0..<600 { poser.update(dt: 0.05, speed: 10, cadence: 90, power: 220, grade: 0) }
        let seated = poser.pose()
        #expect(poser.standing < 0.05)
        for _ in 0..<40 { poser.update(dt: 0.05, speed: 14, cadence: 115, power: 950, grade: 0) }
        #expect(poser.standing > 0.9, "out of the saddle in a sprint")
        let sprint = poser.pose()
        #expect(sprint.legs[0].hip.y > seated.legs[0].hip.y + 0.045, "hips rise off the saddle")
        #expect(sprint.arms[1].hand == seated.arms[1].hand, "hands stay on the hoods")
        // the bike rocks under a standing rider
        var maxRoll: Float = 0
        for _ in 0..<40 { poser.update(dt: 0.02, speed: 14, cadence: 115, power: 950, grade: 0); maxRoll = max(maxRoll, abs(poser.pose().bikeRoll)) }
        #expect(maxRoll > 0.08)
        // fast descent, freewheeling: tucked on the drops with level cranks
        for _ in 0..<200 { poser.update(dt: 0.05, speed: 18, cadence: 0, power: 0, grade: -0.06) }
        let tuck = poser.pose()
        #expect(poser.tuck > 0.9)
        #expect(tuck.arms[0].hand.y < seated.arms[0].hand.y - 0.08, "hands in the drops")
        #expect(tuck.arms[0].shoulder.y < seated.arms[0].shoulder.y - 0.05, "upper body low")
        let crank = tuck.crankAngle.truncatingRemainder(dividingBy: .pi)
        #expect(abs(crank) < 0.05 || abs(abs(crank) - .pi) < 0.05, "cranks level when coasting")
    }

    @Test func legReachesPedalWithFixedBones() {
        let g = AvatarGeometry(heightCm: 175)
        for k in 0..<24 {
            let a = Double(k) / 24 * 2 * .pi
            for side: Float in [-1, 1] {
                let l = g.leg(crankAngle: a, side: side)
                let thigh = l.knee - l.hip, shin = l.ankle - l.knee
                let tl = (Float3(thigh.x, thigh.y, 0) * Float3(thigh.x, thigh.y, 0)).sum().squareRoot()
                let sl = (Float3(shin.x, shin.y, 0) * Float3(shin.x, shin.y, 0)).sum().squareRoot()
                #expect(abs(tl - g.thighLength) < 1e-3)
                #expect(abs(sl - g.shinLength) < 1e-3)
            }
        }
    }
}

@Suite struct BackdropTests {
    @Test(arguments: RouteLibrary.withTestRoad.map(\.id))
    func backdropSurroundsTerrainAndFacesInwards(id: String) throws {
        let route = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
        let world = WorldBuilder.build(route: route)
        let t = world.terrain
        let b = world.backdrop
        #expect(!b.isEmpty && !world.furniture.isEmpty)
        let c = Float3(Float(t.originX + t.width / 2), 0, Float(t.originZ + t.depth / 2))
        let half = Float(max(t.width, t.depth) / 2)
        for k in stride(from: 0, to: b.triangleCount, by: 37) {
            let p0 = b.positions[Int(b.indices[3 * k])], p1 = b.positions[Int(b.indices[3 * k + 1])], p2 = b.positions[Int(b.indices[3 * k + 2])]
            let centroid = (p0 + p1 + p2) / 3
            let toCenter = Float3(c.x - centroid.x, 0, c.z - centroid.z)
            let r = (toCenter * toCenter).sum().squareRoot()
            #expect(r > half * 0.9, "backdrop inside the terrain")
            let n = Mesh.faceNormal(p0, p1, p2)
            #expect(n.x * toCenter.x + n.z * toCenter.z >= -1e-3, "face points away from the rider")
        }
        if route.theme == .mountain {
            #expect(b.positions.map(\.y).max()! > Float(route.maxElevation) + 400, "fjäll must tower over the road")
        }
    }

    @Test func smoothPrimitivesAreOutward() {
        var m = Mesh()
        Primitives.smoothSphere(into: &m, center: Float3(), radius: 1, color: Float3(1, 1, 1))
        Primitives.smoothTube(into: &m, from: Float3(0, -1, 0), to: Float3(0, 1, 0), radius: 0.5, endRadius: 0.3, color: Float3(1, 1, 1))
        for t in 0..<m.triangleCount {
            let a = m.positions[Int(m.indices[3 * t])], b = m.positions[Int(m.indices[3 * t + 1])], c = m.positions[Int(m.indices[3 * t + 2])]
            let area = Mesh.faceNormal(a, b, c)
            let centroid = (a + b + c) / 3
            // degenerate pole triangles have no area; skip them
            if ((b - a) * (b - a)).sum() < 1e-10 || ((c - a) * (c - a)).sum() < 1e-10 || ((c - b) * (c - b)).sum() < 1e-10 { continue }
            #expect((area * Float3(centroid.x, 0, centroid.z)).sum() >= -1e-4 || abs(centroid.y) > 0.9)
        }
    }
}

@Suite struct QualityTests {
    @Test func lowerQualityHasFewerTrees() {
        let route = RouteBuilder.build(RouteLibrary.skogsslingan)
        let lo = WorldBuilder.build(route: route, quality: .low)
        let hi = WorldBuilder.build(route: route, quality: .high)
        print("[quality] trees low \(lo.stats.trees) high \(hi.stats.trees) tris low \(lo.stats.triangles) high \(hi.stats.triangles)")
        #expect(Double(lo.stats.trees) < Double(hi.stats.trees) * 0.5)
        #expect(lo.stats.triangles < hi.stats.triangles)
    }
}

@Suite struct ModelLibraryTests {
    @Test func kenneyModelsLoadScaledAndTagged() throws {
        #expect(ModelLibrary.isAvailable)
        #expect(ModelLibrary.names.count >= 90)
        let pine = try #require(ModelLibrary.mesh("tree_pineTallA", height: 16, style: .conifer))
        let b = pine.bounds
        #expect(abs(b.min.y) < 1e-3 && abs(b.max.y - 16) < 1e-2)
        #expect(pine.tags.contains { SurfaceKind.kind(of: $0) == .needles })
        #expect(pine.indices.count % 3 == 0 && pine.indices.allSatisfy { Int($0) < pine.vertexCount })
        let birch = try #require(ModelLibrary.mesh("tree_thin", height: 12, style: .birch))
        #expect(birch.tags.contains { SurfaceKind.kind(of: $0) == .leaves })
        // faces point outwards on average (winding/normals consistent)
        var agree = 0, total = 0
        for t in 0..<pine.triangleCount {
            let i0 = Int(pine.indices[3 * t]), i1 = Int(pine.indices[3 * t + 1]), i2 = Int(pine.indices[3 * t + 2])
            let n = Mesh.faceNormal(pine.positions[i0], pine.positions[i1], pine.positions[i2])
            if (n * pine.normals[i0]).sum() > 0 { agree += 1 }
            total += 1
        }
        #expect(Double(agree) / Double(total) > 0.9)
        #expect(ModelLibrary.mesh("nope", height: 1, style: .rock) == nil)
    }
}

@Suite struct LightAndPaintTests {
    @Test(arguments: ["skogsslingan", "langbacken", "raukkusten", "testbacken"])
    func sunIsOftenInView(id: String) throws {
        let r = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
        let s = SunPath.direction(for: r)
        #expect(abs(s.length - 1) < 1e-6)
        let seen = r.headings.filter { abs(atan2($0.x * s.y - $0.y * s.x, $0.dot(s))) < 38 * .pi / 180 }.count
        #expect(Double(seen) / Double(r.headings.count) > 0.2, "on a loop a random sun would give about 0.21")
    }

    @Test func shadowsLieOnTheGroundAwayFromTheSun() throws {
        let r = RouteBuilder.build(RouteLibrary.skogsslingan)
        let w = WorldBuilder.build(route: r)
        #expect(w.casters.count > 1000)
        #expect(WorldBuilder.build(route: r, quality: .low).casters.isEmpty)
        let sun = Float3(0.6, -0.52, 0.6)
        let meshes = GroundShadows.build(casters: w.casters, terrain: w.terrain, route: r, sun: sun, strength: 0.5, liveDistance: 75)
        #expect(meshes.reduce(0) { $0 + $1.vertexCount } == w.casters.count * 14)
        for m in meshes {
            #expect(m.uvs.count == m.vertexCount)
            for i in stride(from: 0, to: m.vertexCount, by: 53) {
                let p = m.positions[i]
                #expect(Double(p.y) > w.terrain.height(x: Double(p.x), z: Double(p.z)))
            }
        }
        let one = GroundShadows.build(casters: [w.casters[0]], terrain: w.terrain, route: r, sun: sun, strength: 0.5, liveDistance: 75)[0]
        let tip = one.positions[12] - one.positions[0]
        #expect(tip.x > 0 && tip.z > 0, "falls the way the light travels")
        #expect(GroundShadows.build(casters: w.casters, terrain: w.terrain, route: r, sun: Float3(0, -1, 0), strength: 0.5, liveDistance: 75).isEmpty)
    }

    @Test(arguments: RouteLibrary.withTestRoad.map(\.id))
    func segmentsArePaintedOnTheRoad(id: String) throws {
        let r = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
        let marks = RoadPaint.marks(route: r, rider: "Åsa Öberg")
        for s in r.segments {
            let name = s.name.uppercased()
            #expect(name.allSatisfy { RoadFont.strokes[$0] != nil }, "every letter can be painted: \(name)")
            #expect(marks.contains { $0.item == .text(name) }, "\(name)")
            #expect(marks.contains { if case .startLine = $0.item { return abs($0.from + 0.8 - s.startDistance) < 0.01 } else { return false } }, "\(name)")
        }
        let m = RoadPaint.build(route: r, marks: marks)
        #expect(m.vertexCount < 60_000, "\(m.vertexCount)")
        let fans = RoadPaint.writings(route: r, rider: "Åsa Öberg")
        #expect(fans.count >= 3)
        #expect(fans.allSatisfy { $0.text.allSatisfy { RoadFont.strokes[$0] != nil } })
        #expect(fans.contains { $0.text == "HEJA ÅSA!" } || !r.segments.contains { $0.kind == .climb && $0.length > 200 })
        #expect(!RoadPaint.writings(route: r, rider: nil).contains { $0.text.contains("ÅSA") })
        for p in stride(from: 0, to: m.vertexCount, by: 7).map({ m.positions[$0] }) {
            let near = r.points.min { hypot($0.x - Double(p.x), $0.z - Double(p.z)) < hypot($1.x - Double(p.x), $1.z - Double(p.z)) }!
            #expect(hypot(near.x - Double(p.x), near.z - Double(p.z)) < Terrain.roadHalfWidth, "paint on the road, not beside it")
            #expect(abs(near.y - Double(p.y)) < 0.35)
        }
    }

    @Test func thereArePlentyOfDifferentWords() {
        #expect((100...200).contains(RoadWords.all.count))
        #expect(Set(RoadWords.all).count == RoadWords.all.count)
        for name in ["HANNES", "BO", nil] {
            let lines = RoadWords.lines(RoadWords.all, name: name)
            #expect(lines.count > 90)
            for l in lines { #expect(l.count <= RoadWords.longest && l.allSatisfy { RoadFont.strokes[$0] != nil }, "\(l)") }
        }
        #expect(RoadWords.lines(RoadWords.all, name: "HANNES").filter { $0.contains("HANNES") }.count > 35)
        // another ride, other words; the same ride, the same words
        let r = RouteBuilder.build(RouteLibrary.langbacken)
        let a = RoadPaint.writings(route: r, rider: "Hannes", words: 1).map(\.text)
        #expect(a == RoadPaint.writings(route: r, rider: "Hannes", words: 1).map(\.text))
        #expect(a != RoadPaint.writings(route: r, rider: "Hannes", words: 2).map(\.text))
        #expect(a.count > 25 && Set(a).count > a.count * 3 / 4, "\(a)")
    }

    @Test func dreamMeshesAreRightWayOut() {
        let all = [("horse", LandmarkMeshes.dalaHorse()), ("pole", LandmarkMeshes.maypole()), ("fairy", WildlifeMeshes.fairy(variant: 1))]
        for (name, m) in all {
            #expect(m.colors.count == m.vertexCount && m.vertexCount < 40_000, "\(name) \(m.vertexCount)")
            var wrong = 0
            for k in stride(from: 0, to: m.indices.count, by: 3) {
                let (a, b, c) = (Int(m.indices[k]), Int(m.indices[k + 1]), Int(m.indices[k + 2]))
                let cr = Primitives.cross(m.positions[b] - m.positions[a], m.positions[c] - m.positions[a])
                guard (cr * cr).sum() > 1e-9 else { continue }
                if (Mesh.normalize(cr) * (m.normals[a] + m.normals[b] + m.normals[c])).sum() < -0.3 { wrong += 1 }
            }
            #expect(wrong < m.triangleCount / 200, "\(name): \(wrong) of \(m.triangleCount)")
        }
        let b = LandmarkMeshes.dalaHorse().bounds
        #expect(b.max.y > 8 && b.max.y < 9)
    }

    @Test func horsePoleAndFairiesAreBesideTheRoad() throws {
        let r = RouteBuilder.build(RouteLibrary.fabodvagen)
        let w = WorldBuilder.build(route: r, quality: .low)
        #expect(w.landmarks.contains { $0.kind == .dalaHorse })
        #expect(!w.landmarks.contains { $0.kind == .maypole })
        let r2 = RouteBuilder.build(RouteLibrary.skogsslingan)
        let w2 = WorldBuilder.build(route: r2, quality: .low, midsummer: true)
        let pole = try #require(w2.landmarks.first { $0.kind == .maypole })
        let dancers = Wildlife.midsummerDancers(around: pole, terrain: w2.terrain)
        #expect(dancers.count == 14)
        for id in ["milrundan", "skogsslingan", "raukkusten", "serpentinen"] {
            let r = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id))), t = WorldBuilder.build(route: r, quality: .low).terrain
            let f = try #require(Wildlife.fairies(route: r, terrain: t))
            for a in f.actors {
                for time in stride(from: 0.0, to: 90, by: 7) {
                    let p = a.pose(at: time, ground: t.height).position
                    #expect(t.roadDistance(x: Double(p.x), z: Double(p.z)) > 8)
                    #expect(Double(p.y) >= t.height(x: Double(p.x), z: Double(p.z)) + 0.1)
                }
            }
        }
    }

    @Test func djurgardenIsTheRealPlace() throws {
        let route = RouteBuilder.build(RouteLibrary.djurgarden)
        let place = try #require(PlaceMap.djurgarden)
        #expect(route.length > 8_000 && route.length < 9_500)
        #expect(place.buildings.count > 1500)
        // two bridges, the long one is Djurgårdsbron, and the water runs on underneath
        let bridges = place.bridges(on: route)
        #expect(bridges.count == 2)
        let terrain = Terrain.generate(for: route, cellSize: 6)
        for b in bridges {
            let p = route.points[(b.lowerBound + b.upperBound) / 2]
            #expect(terrain.height(x: p.x, z: p.z) < -1 && p.y > 2)
        }
        // the known places are land or water as in reality
        #expect(place.shore(x: -2051, z: -296) > 20) // Nordiska museet
        #expect(place.shore(x: -900, z: 1000) < -50) // Saltsjön
        // roads are free of houses, and the houses are the right way out
        for b in place.buildings {
            #expect(b.outline.count >= 3)
            var area = 0.0
            for i in b.outline.indices { let p = b.outline[i], q = b.outline[(i + 1) % b.outline.count]; area += p.x * q.y - q.x * p.y }
            #expect(area > 0)
        }
        var bare = 0
        for b in place.buildings.prefix(300) {
            var m = Mesh()
            PlaceBuildings.add(b, ground: { _ in 0 }, away: 30, road: Vec2(0, 0), to: &m)
            let c = b.outline.reduce(Vec2(0, 0), +) * (1 / Double(b.outline.count))
            // the roof covers the outline: its flat projection has the same area (eaves may add a little)
            var area = 0.0, roof = 0.0
            for i in b.outline.indices { let p = b.outline[i], q = b.outline[(i + 1) % b.outline.count]; area += (p.x * q.y - q.x * p.y) / 2 }
            for k in stride(from: 0, to: m.indices.count, by: 3) {
                let (p, q, r) = (m.positions[Int(m.indices[k])], m.positions[Int(m.indices[k + 1])], m.positions[Int(m.indices[k + 2])])
                roof += Double(Primitives.cross(q - p, r - p).y) / 2
            }
            if roof < area * 0.97 || roof > area * 1.6 + 20 { bare += 1 }
            _ = c
        }
        #expect(bare < 4, "\(bare) houses with holes in the roof")
        // the other way round it is the same place
        let back = RouteBuilder.build(RouteLibrary.djurgarden.reversed())
        #expect(back.place == "djurgarden" && place.bridges(on: back).count == 2)
    }

    @Test func osterlenIsTheRealPlace() throws {
        let route = RouteBuilder.build(RouteLibrary.osterlen)
        let place = try #require(PlaceMap.osterlen)
        #expect(route.length > 30_000 && route.length < 32_000)
        #expect(place.rural && place.buildings.count > 3000 && place.bridges(on: route).isEmpty)
        // land and sea where they are in reality
        #expect(place.shore(x: -3408, z: 1570) > 100 && place.height(x: -3408, z: 1570) > 15) // Glimmingehus
        #expect(place.shore(x: 5200, z: 0) < -50 && place.shore(x: 4035, z: -4677) > 20)       // the Baltic, S:t Nicolai
        #expect(Set(place.green).isSuperset(of: Set(PlaceMap.crops)))
        // every sight is clear of the road, and no wall stands in it
        let terrain = Terrain.generate(for: route, cellSize: 11, margin: 600)
        for s in place.sights {
            let away = terrain.roadDistance(x: s.at.x, z: s.at.y, route: route)
            print("[sight] \(s.name) \(Int(away)) m")
            #expect(away > s.kind.footprint + 4, "\(s.name) \(away)")
        }
        for b in place.buildings {
            for c in b.outline where terrain.contains(x: c.x, z: c.y) && terrain.roadDistance(x: c.x, z: c.y) < 20 {
                #expect(terrain.roadDistance(x: c.x, z: c.y, route: route) > Terrain.roadHalfWidth + 1)
            }
            var area = 0.0
            for i in b.outline.indices { let p = b.outline[i], q = b.outline[(i + 1) % b.outline.count]; area += p.x * q.y - q.x * p.y }
            #expect(area > 0)
        }
        #expect(PlaceMap(id: "x", bytes: Array("PLC2".utf8) + [UInt8](repeating: 0, count: 60)) == nil) // a broken file is no place
    }

    @Test(arguments: RouteLibrary.all.map(\.id))
    func everyRouteHasAMap(id: String) throws {
        let route = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
        let t0 = Date(), map = RouteMap(route: route, width: 480, height: 240)
        print("[map] \(id) \(Int(Date().timeIntervalSince(t0) * 1000)) ms, \(map.metresPerPixel) m/px")
        #expect(map.pixels.count == 480 * 240 * 4)
        for p in route.points { // the whole road is on it
            let f = map.fraction(x: p.x, z: p.z)
            #expect(f.x > 0.05 && f.x < 0.95 && f.y > 0.05 && f.y < 0.95)
        }
        func blue(_ x: Double, _ z: Double) -> Bool {
            let f = map.fraction(x: x, z: z), k = (Int(f.y * 240) * 480 + Int(f.x * 480)) * 4
            return map.pixels[k + 2] > map.pixels[k] && map.pixels[k + 2] > map.pixels[k + 1]
        }
        // the road is on land, whatever surrounds it
        let wet = route.points.filter { blue($0.x, $0.z) }.count
        #expect(Double(wet) / Double(route.points.count) < (route.theme == .coast || route.place == "djurgarden" ? 0.12 : 0.05), "\(wet) of \(route.points.count)")
        if route.place == "ystad" { #expect(blue(0, 3000) && !blue(0, -3000)) }
        if route.place == "osterlen" { #expect(blue(5200, 0) && !blue(0, 0)) }
        for m in RouteMap.marks(for: route) {
            let f = map.fraction(x: m.x, z: m.z)
            #expect(f.x > 0 && f.x < 1 && f.y > 0 && f.y < 1, "\(m.name)")
        }
        if let dir = ProcessInfo.processInfo.environment["PEDLY_DUMP"] {
            var ppm = Data("P6 480 240 255\n".utf8)
            for k in stride(from: 0, to: map.pixels.count, by: 4) { ppm.append(contentsOf: map.pixels[k..<k + 3]) }
            try ppm.write(to: URL(fileURLWithPath: dir).appendingPathComponent("map-\(id).ppm"))
            try route.points.map { let f = map.fraction(x: $0.x, z: $0.z); return "\(f.x * 480) \(f.y * 240)" }.joined(separator: "\n")
                .write(toFile: dir + "/map-\(id).txt", atomically: true, encoding: .utf8)
        }
    }

    @Test func ystadIsTheRealPlace() throws {
        let route = RouteBuilder.build(RouteLibrary.ystad)
        let place = try #require(PlaceMap.ystad)
        #expect(route.length > 43_000 && route.length < 46_000)
        #expect(place.rural && place.buildings.count > 5000 && place.bridges(on: route).isEmpty)
        #expect(place.shore(x: 6911, z: 4160) > 60 && place.height(x: 6911, z: 4160) > 22)   // Ales stenar, high above the sea
        #expect(place.shore(x: 0, z: 3000) < -100 && place.shore(x: -7963, z: -1038) > 100) // the Baltic, Sankta Maria
        let terrain = Terrain.generate(for: route, cellSize: 11, margin: 600)
        for s in place.sights {
            let away = terrain.roadDistance(x: s.at.x, z: s.at.y, route: route)
            print("[sight] \(s.name) \(Int(away)) m")
            #expect(away > s.kind.footprint + 4, "\(s.name) \(away)")
        }
        for b in place.buildings {
            for c in b.outline where terrain.contains(x: c.x, z: c.y) && terrain.roadDistance(x: c.x, z: c.y) < 20 {
                #expect(terrain.roadDistance(x: c.x, z: c.y, route: route) > Terrain.roadHalfWidth + 1)
            }
        }
        // the road passes beside the stones, never between them, and every stone stands on the ground
        let ship = try #require(place.sights.first { $0.kind == .stoneShip })
        let stones = LandmarkMeshes.stoneShip(at: Float3(Float(ship.at.x), 0, Float(ship.at.y)), yaw: Float(ship.yaw)) { terrain.height(x: $0, z: $1) }
        var nearest = 1e9
        for p in stones.positions {
            nearest = min(nearest, terrain.roadDistance(x: Double(p.x), z: Double(p.z), route: route))
            #expect(abs(Double(p.y) - terrain.height(x: Double(p.x), z: Double(p.z))) < 4)
        }
        print("[sight] nearest stone \(nearest) m, climbs \(route.segments.filter { $0.kind == .climb }.map { ($0.startDistance, $0.endDistance) }), max grade \(route.points.indices.map { abs(route.sample(at: Double($0) * route.spacing).grade) }.max()!)")
        #expect(nearest > Terrain.roadHalfWidth + 2)
        #expect(route.segments.filter { $0.kind == .climb }.map(\.name) == ["Alesbacken", "Köpingsbacken"])
        #expect(Roadside.build(route: route, terrain: terrain).rock.isEmpty, "no rock faces in Skåne")
        // Alesbacken ends at the stones, whichever way you ride
        let at = try #require(WorldBuilder.build(route: route, quality: .low).landmarks.first { $0.kind == .stoneShip }).routeDistance
        let top = try #require(route.segments.first { $0.name == "Alesbacken" })
        #expect(top.startDistance > at - 1300 && top.endDistance < at + 50, "\(top.startDistance)–\(top.endDistance), stones at \(at)")
        print("[climbs back]", RouteBuilder.build(RouteLibrary.ystad.reversed()).segments.filter { $0.kind == .climb }.map { ($0.name, Int($0.startDistance), Int($0.endDistance)) })
    }

    @Test func theRoadKnowsItsOwnCoordinates() {
        for bp in [RouteLibrary.skogsslingan, RouteLibrary.grusvagen] {
            let route = RouteBuilder.build(bp)
            let road = WorldBuilder.buildRoad(route: route, rider: "Hannes")
            #expect(road.uvs.count == road.vertexCount)
            // no triangle spans more than a few metres of road, not even where the loop closes
            var jumps = 0, wrong = 0
            for k in stride(from: 0, to: road.indices.count, by: 3) {
                let v = (0..<3).map { road.uvs[Int(road.indices[k + $0])].y }
                if v.max()! - v.min()! > 5 { jumps += 1 }
            }
            for k in stride(from: 0, to: road.vertexCount, by: 37) {
                let s = route.sample(at: Double(road.uvs[k].y)), right = Vec2(-s.heading.y, s.heading.x)
                let p = s.position.xz + right * Double(road.uvs[k].x)
                if (p - Vec2(Double(road.positions[k].x), Double(road.positions[k].z))).length > 0.15 { wrong += 1 }
            }
            #expect(jumps == 0 && wrong == 0, "\(jumps) \(wrong)")
        }
    }

    @Test func theBookNotesWhatIsSeen() {
        var w = SightingWatch()
        let moose = WildlifeActor(kind: .moose, motion: .cheer(at: Vec2(0, 0), facing: 0), phase: 0, scale: 1, variant: 0)
        func look(_ p: Float3, _ dt: Double) { w.look(at: moose, position: p, camera: Float3(), forward: Float3(0, 0, -1), dt: dt) }
        look(Float3(0, 0, 100), 5) // behind
        look(Float3(0, 0, -400), 5) // too far away
        look(Float3(0, 0, -100), 0.3)
        #expect(w.seen.isEmpty)
        look(Float3(5, 0, -90), 0.6)
        #expect(w.seen == [.moose])
        var p = Progression()
        let news = [p.see(.moose), p.see(.moose)]
        #expect(news == [true, false])
        let back = try? JSONDecoder().decode(Progression.self, from: JSONEncoder().encode(p))
        #expect(back?.sightings.keys.first == "moose")
    }

    @Test func namesThatCannotBePaintedAreLeftOut() {
        #expect(RoadPaint.paintable("Hannes A") == "HANNES")
        for n in [nil, "", "X", "李雷", "Maximiliana-Josefina", "R2D2 "] { #expect(RoadPaint.paintable(n) == nil) }
    }

    @Test(arguments: ["skogsslingan", "langbacken", "hogakusten", "serpentinen"])
    func thePedlyBalloonIsInView(id: String) throws {
        let r = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
        let t = WorldBuilder.build(route: r, quality: .low).terrain
        #expect(Wildlife.pedlyBalloons(route: r, terrain: t, luck: 0.25) == nil)
        #expect(Wildlife.pedlyBalloons(route: r, terrain: t, luck: 0.2)?.actors.count == 1)
        let b = try #require(Wildlife.pedlyBalloons(route: r, terrain: t, luck: 0.01))
        #expect(b.actors.count == 3)
        let s = r.sample(at: b.seenFrom)
        for a in b.actors {
            for time in [0.0, 300, 3000] {
                let p = a.pose(at: time, ground: t.height).position
                let to = Vec2(Double(p.x), Double(p.z)) - s.position.xz
                let off = acos(to.normalized.dot(s.heading)) * 180 / .pi
                #expect(off < 45, "\(off)° to the side")
                // the name faces the rider
                let yaw = Double(a.pose(at: time, ground: t.height).yaw), name = Vec2(cos(yaw), -sin(yaw))
                #expect(name.dot(to.normalized) < -0.85)
                if t.contains(x: Double(p.x), z: Double(p.z)) { #expect(Double(p.y) > t.height(x: Double(p.x), z: Double(p.z)) + 30) }
            }
        }
    }

    @Test func spectatorsAreSolidPeople() {
        for v in 0..<32 {
            let m = WildlifeMeshes.spectator(variant: v), b = m.bounds
            #expect(b.min.y > -0.02 && b.max.y > 1.7 && b.max.y < 1.85 && b.max.x < 0.3)
            #expect(m.vertexCount < 1500)
            // shading normals agree with the faces, so nobody is inside out
            var wrong = 0
            for k in stride(from: 0, to: m.indices.count, by: 3) {
                let (a, b, c) = (Int(m.indices[k]), Int(m.indices[k + 1]), Int(m.indices[k + 2]))
                let cr = Primitives.cross(m.positions[b] - m.positions[a], m.positions[c] - m.positions[a])
                guard (cr * cr).sum() > 1e-14 else { continue } // slivers at the poles of a sphere
                let n = Mesh.faceNormal(m.positions[a], m.positions[b], m.positions[c])
                if (n * (m.normals[a] + m.normals[b] + m.normals[c])).sum() < -0.3 { wrong += 1 }
            }
            #expect(wrong == 0, "variant \(v): \(wrong) of \(m.triangleCount)")
        }
    }

    /// Writes pieces of the world for a look outside the app (only when PEDLY_DUMP is set).
    @Test func dumpForPreview() throws {
        guard let dir = ProcessInfo.processInfo.environment["PEDLY_DUMP"] else { return }
        func write(_ m: Mesh, _ name: String) throws {
            var d = Data("PDMP".utf8)
            withUnsafeBytes(of: (UInt32(m.vertexCount), UInt32(m.triangleCount))) { d.append(contentsOf: $0) }
            for i in 0..<m.vertexCount {
                let p = m.positions[i], n = m.normals[i], c = m.colors[i]
                [p.x, p.y, p.z, n.x, n.y, n.z, c.x, c.y, c.z, 0].withUnsafeBytes { d.append(contentsOf: $0) }
            }
            m.indices.withUnsafeBytes { d.append(contentsOf: $0) }
            try d.write(to: URL(fileURLWithPath: dir + "/" + name))
        }
        var crowd = Mesh()
        for v in 0..<8 {
            let at = Float3(Float(v) * 0.9 - 3.1, 0, 0)
            crowd.append(WildlifeMeshes.spectator(variant: v * 3 + v / 2), transform: MeshTransform(translation: at, yaw: v == 7 ? 1.5 : 0))
            for (i, s) in WildlifeMeshes.shoulders.enumerated() where v != 7 {
                var arm = WildlifeMeshes.arm(variant: v * 3 + v / 2, flag: i == 1 && v % 4 == 0)
                if v % 2 == 0, i == 1 { // raised
                    arm.positions = arm.positions.map { Float3(-$0.x, -$0.y, $0.z) }
                    arm.normals = arm.normals.map { Float3(-$0.x, -$0.y, $0.z) }
                }
                crowd.append(arm, transform: MeshTransform(translation: at + s))
            }
        }
        try write(crowd, "crowd.bin")
        for (n, m) in [("nordiska", LandmarkMeshes.nordiskaMuseet()), ("vasa", LandmarkMeshes.vasamuseet()), ("kaknas", LandmarkMeshes.kaknastornet()),
                       ("bredablick", LandmarkMeshes.bredablick()), ("grona", LandmarkMeshes.gronaLund())] { try write(m, n + ".bin") }
        for (n, m) in [("glimminge", LandmarkMeshes.glimmingehus()), ("church", LandmarkMeshes.steppedChurch(stone: false)), ("mill", LandmarkMeshes.smockMill()), ("maria", LandmarkMeshes.brickChurch()), ("ship", LandmarkMeshes.stoneShip(at: Float3(), yaw: 0) { _, _ in 0 }),
                       ("willow", LandmarkMeshes.pollardWillow(variant: 0))] { try write(m, n + ".bin") }
        let tours: [(RouteBlueprint, [(String, Double)])] = [
            (RouteLibrary.djurgarden, [("dj1", 205), ("dj2", 930), ("dj3", 1330), ("dj4", 6900), ("dj5", 5385)]),
            (RouteLibrary.osterlen, [("os1", 30), ("os2", -1), ("os3", 16_540), ("os4", -3), ("os5", 30_500), ("os6", 13_500)]),
            (RouteLibrary.ystad, [("ys1", 44_200), ("ys2", 18_470), ("ys3", 18_540), ("ys4", 4000), ("ys5", 23_200), ("ys6", 300)]),
        ]
        for (bp, views) in tours {
            // the real place seen from the road, without foliage: x is ahead
            let route = RouteBuilder.build(bp), w = WorldBuilder.build(route: route)
            for (n, at) in views {
                let kinds: [Landmark.Kind] = [.smockMill, .glimmingehus, .whiteChurch]
                let d = at > 0 ? at : w.landmarks.first { $0.kind == kinds[Int(-at) - 1] }!.routeDistance - 130
                let s = route.sample(at: d), yaw = Float(atan2(s.heading.x, s.heading.y))
                var all = Mesh()
                for part in w.terrainChunks.map(\.mesh) + w.sceneryChunks.map(\.mesh) + (bp.id != "djurgarden" ? w.foliageChunks.map(\.mesh) : []) + [w.road, w.furniture, w.arches] + (w.water.map { [$0] } ?? []) {
                    for k in stride(from: 0, to: part.indices.count, by: 3) {
                        let t = (0..<3).map { Int(part.indices[k + $0]) }
                        let c = part.positions[t[0]], dx = c.x - Float(s.position.x), dz = c.z - Float(s.position.z)
                        let far = dx * dx + dz * dz, ahead = dx * Float(s.heading.x) + dz * Float(s.heading.y)
                        guard ahead > -30, far < 1500 * 1500 || part.vertexCount < 10 else { continue }
                        for i in t {
                            let p = part.positions[i] - Float3(Float(s.position.x), Float(s.position.y), Float(s.position.z)), nn = part.normals[i]
                            let (cy, sy) = (cos(-yaw), sin(-yaw))
                            all.addVertex(Float3(p.x * cy + p.z * sy, p.y, -p.x * sy + p.z * cy), normal: Float3(nn.x * cy + nn.z * sy, nn.y, -nn.x * sy + nn.z * cy), color: part.colors[i])
                            all.indices.append(UInt32(all.positions.count - 1))
                        }
                    }
                }
                try write(all, n + ".bin")
            }
        }
        try write(LandmarkMeshes.dalaHorse(), "horse.bin")
        try write(LandmarkMeshes.maypole(), "pole.bin")
        var ring = Mesh()
        for k in 0..<7 {
            let a = Float(k) / 7 * 2 * .pi
            var one = WildlifeMeshes.fairy(variant: k % 3)
            one.colors = one.colors.map { Float3(repeating: 0.3 + 0.6 * $0.x) }
            ring.append(one, transform: MeshTransform(translation: Float3(cos(a) * 2, 0, sin(a) * 2), yaw: atan2(-sin(a), cos(a))))
        }
        try write(ring, "fairies.bin")
        try write(WildlifeMeshes.balloon(variant: WildlifeMeshes.pedlyVariant), "balloon.bin")
        let r = RouteBuilder.build(RouteLibrary.skogsslingan), w = WorldBuilder.build(route: r, rider: "Hannes")
        let seg = try #require(r.segments.first)
        let s0 = r.sample(at: seg.startDistance - 24)
        func local(_ m: Mesh, reach: Float) -> Mesh { near(m, s0, reach: reach) }
        func near(_ m: Mesh, _ s: RouteSample, reach: Float) -> Mesh {
            let yaw = Float(atan2(-s.heading.x, -s.heading.y)) // ride along −Z
            var o = Mesh()
            let c = Float3(Float(s.position.x), Float(s.position.y), Float(s.position.z))
            for k in stride(from: 0, to: m.indices.count, by: 3) {
                let t = (0..<3).map { Int(m.indices[k + $0]) }
                let q = m.positions[t[0]] - c
                guard (q.x * q.x + q.z * q.z).squareRoot() < reach else { continue }
                for i in t { o.indices.append(o.addVertex(m.positions[i] - c, normal: m.normals[i], color: m.colors[i])) }
            }
            var out = Mesh()
            out.append(o, transform: MeshTransform(yaw: -yaw))
            return out
        }
        var scene = local(w.road, reach: 260)
        for c in w.terrainChunks { scene.append(local(c.mesh, reach: 260)) }
        scene.append(local(w.arches, reach: 260))
        scene.append(local(w.furniture, reach: 260))
        for m in GroundShadows.build(casters: w.casters, terrain: w.terrain, route: r, sun: Float3(0.4, -0.52, 0.76), strength: 0, liveDistance: 0) {
            scene.append(local(m, reach: 260))
        }
        scene.uvs = []
        try write(scene, "start.bin")
        for (k, x) in RoadPaint.writings(route: r, rider: "Hannes").enumerated() {
            print("[dump] \(k) \(Int(x.distance)) \(x.text)")
            if x.text.contains("HANNES") {
                var o = near(w.road, r.sample(at: x.distance - 12), reach: 80)
                for c in w.terrainChunks { o.append(near(c.mesh, r.sample(at: x.distance - 12), reach: 80)) }
                try write(o, "heja.bin")
            }
        }
        // a rock cutting: the start of Åskrönet on Långbacken
        let r2 = RouteBuilder.build(RouteLibrary.langbacken), w2 = WorldBuilder.build(route: r2)
        let at = r2.sample(at: try #require(r2.segments.first { $0.name == "Åskrönet" }).startDistance - 20)
        var rock = Mesh()
        for m in [w2.road, w2.cuttings] + w2.terrainChunks.map(\.mesh) { rock.append(near(m, at, reach: 200)) }
        try write(rock, "rock.bin")
    }
}
