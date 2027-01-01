import Testing
@testable import BikeinsideCore

@Suite struct RouteTests {
    @Test(arguments: RouteLibrary.withTestRoad.map(\.id))
    func builtInRoutesAreRideable(id: String) throws {
        let bp = try #require(RouteLibrary.blueprint(id: id))
        let r = RouteBuilder.build(bp)
        print("[route] \(r.name): \(Int(r.length)) m, +\(Int(r.totalAscent)) m, maxGrade \(String(format: "%.1f", r.maxGrade * 100))%, minGrade \(String(format: "%.1f", (r.grades.min() ?? 0) * 100))%, segments \(r.segments.map { "\($0.name) \(Int($0.length))m \(String(format: "%.1f", r.averageGrade(from: $0.startDistance, to: $0.endDistance) * 100))%" })")
        #expect(r.length > 5_000 && r.length < (r.place == nil ? 32_000 : 46_000)) // a real road is as long as it is
        #expect(abs(r.spacing - 2) < 0.05)
        #expect(r.maxGrade < 0.12)
        #expect((r.grades.min() ?? 0) > -0.12)
        // headings are unit vectors and consecutive headings don't jump (no kinks)
        for i in 0..<r.headings.count {
            #expect(abs(r.headings[i].length - 1) < 1e-6)
            let j = (i + 1) % r.headings.count
            #expect(r.headings[i].dot(r.headings[j]) > 0.995)
        }
        // spacing between consecutive points is uniform (horizontal)
        for i in stride(from: 0, to: r.points.count, by: 97) {
            let j = (i + 1) % r.points.count
            #expect(abs((r.points[j].xz - r.points[i].xz).length - r.spacing) < 0.05)
        }
        if let w = r.waterLevel { #expect(r.minElevation >= w + 2 - 1e-9) }
        #expect(r.segments.contains { $0.kind == .climb } || r.place != nil) // real roads are as flat as they are
    }

    /// The road never runs into itself: parts of the loop that are far apart
    /// along the road are also far apart on the map (hairpin legs included).
    @Test(arguments: RouteLibrary.withTestRoad.map(\.id))
    func roadNeverRunsIntoItself(id: String) throws {
        let r = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
        let n = r.points.count, step = 4
        let apart = Int(200 / r.spacing)
        var closest = Double.infinity
        for i in stride(from: 0, to: n, by: step) {
            for j in stride(from: i + apart, to: n, by: step) where n - (j - i) > apart {
                closest = min(closest, (r.points[i].xz - r.points[j].xz).length)
            }
        }
        #expect(closest > 45, "\(r.name): two parts of the road only \(Int(closest)) m apart")
    }

    /// Signature landmarks sit at the top of the climb they belong to, both ways round.
    @Test(arguments: ["langbacken", "mastberget", "fabodvagen", "hogakusten", "gruvbyn", "slottsrundan", "kalfjallsvagen"])
    func featuresSitAtTheTop(id: String) throws {
        for routeId in [id, id + RouteLibrary.reversedSuffix] {
            let r = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: routeId)))
            let onTop = r.features.filter { $0.kind != .dalaHorse } // the horse stands down by the road
            #expect(onTop.count == 1)
            for f in onTop {
                let e = r.sample(at: f.routeDistance).elevation
                // the highest road within 500 m either side
                var top = e
                for d in stride(from: -500.0, through: 500, by: 10) { top = max(top, r.sample(at: f.routeDistance + d).elevation) }
                #expect(top - e < 0.5, "\(routeId): \(f.name) is \(top - e) m below the top")
                // and the end of a detected climb is close by (forwards), or the start (reversed)
                let nearClimb = r.segments.contains { $0.kind == .climb && (abs($0.endDistance - f.routeDistance) < 400 || abs($0.startDistance - f.routeDistance) < 400) }
                #expect(nearClimb || routeId.hasSuffix(RouteLibrary.reversedSuffix), "\(routeId): \(f.name) not at a climb")
            }
        }
    }

    @Test func signatureClimbsAreWhatTheySayTheyAre() throws {
        func climb(_ route: String, _ name: String) throws -> (length: Double, grade: Double, gain: Double) {
            let r = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: route)))
            let c = try #require(r.segments.first { $0.name == name })
            let gain = r.sample(at: c.endDistance).elevation - r.sample(at: c.startDistance).elevation
            return (c.length, gain / c.length, gain)
        }
        // Långbacken: the ramp is long and steady
        let lb = try climb("langbacken", "Långbacken")
        #expect(lb.length > 3_000 && lb.gain > 200 && lb.grade > 0.055)
        // Mastberget: the biggest climb in the game
        let mb = try climb("mastberget", "Mastbacken")
        #expect(mb.gain > 320)
        // Väggen: short and steep
        let w = try climb("storsjoleden", "Väggen")
        #expect(w.length < 1_100 && w.grade > 0.07)
        let r = RouteBuilder.build(RouteLibrary.storsjoleden)
        let steepest = r.grades.max() ?? 0
        #expect(steepest > 0.10 && steepest < 0.12)
    }

    @Test func sampleWrapsOnLoop() {
        let r = RouteBuilder.build(RouteLibrary.skogsslingan)
        let a = r.sample(at: 100)
        let b = r.sample(at: 100 + r.length)
        let c = r.sample(at: 100 - r.length)
        #expect((a.position - b.position).length < 1e-6)
        #expect((a.position - c.position).length < 1e-6)
        // the seam between the last and first point is continuous
        let s1 = r.sample(at: r.length - 0.01), s2 = r.sample(at: 0.01)
        #expect((s1.position - s2.position).length < 0.1)
    }

    @Test func monotoneCubicHitsKeysWithoutOvershoot() {
        let keys: [RouteBlueprint.ElevationKey] = [.init(0, 10), .init(0.3, 50), .init(0.6, 20), .init(0.8, 20)]
        #expect(abs(RouteBuilder.periodicMonotoneCubic(keys, t: 0.3) - 50) < 1e-9)
        #expect(abs(RouteBuilder.periodicMonotoneCubic(keys, t: 0) - 10) < 1e-9)
        for k in 0..<1000 {
            let v = RouteBuilder.periodicMonotoneCubic(keys, t: Double(k) / 1000)
            #expect(v >= 10 - 1e-9 && v <= 50 + 1e-9)
        }
        // flat between equal keys
        #expect(abs(RouteBuilder.periodicMonotoneCubic(keys, t: 0.7) - 20) < 1e-9)
    }

    @Test func climbDetectionFindsTheBigClimb() {
        let r = RouteBuilder.build(RouteLibrary.fjallvagen)
        let climb = r.segments.first { $0.kind == .climb }!
        #expect(climb.name == "Fjällbacken")
        let gain = r.sample(at: climb.endDistance).elevation - r.sample(at: climb.startDistance).elevation
        #expect(gain > 200)
    }
}

@Suite struct ReverseRouteTests {
    @Test func reversedRouteHasSameLengthStartAndMirroredProfile() throws {
        let fwd = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: "fjallvagen")))
        let rev = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: "fjallvagen-rev")))
        #expect(rev.id == "fjallvagen-rev" && rev.name.hasSuffix("baklänges"))
        #expect(abs(rev.length - fwd.length) / fwd.length < 0.002)
        #expect((rev.points[0].xz - fwd.points[0].xz).length < 1)
        // heading at the start is (roughly) opposite
        #expect(rev.headings[0].dot(fwd.headings[0]) < -0.9)
        // elevation at d on the reversed route equals elevation at L-d forwards
        for d in stride(from: 500.0, to: fwd.length - 500, by: 900) {
            #expect(abs(rev.sample(at: d).elevation - fwd.sample(at: fwd.length - d).elevation) < 6)
        }
        // the big climb becomes a descent: reversed route has its climb elsewhere
        #expect(rev.segments.contains { $0.kind == .climb })
    }
}

@Suite struct LandmarkWorldTests {
    @Test func newWorldsHaveTheirLandmarksAndClimbs() throws {
        let expect: [(String, Landmark.Kind, String)] = [
            ("gruvbyn", .headframe, "Lavbacken"), ("slottsrundan", .castle, "Slottsbacken"),
            ("kalfjallsvagen", .fabod, "Kalfjällsbacken"), ("raukkusten", .seaStacks, "Klintbacken"),
        ]
        for (id, kind, climb) in expect {
            let r = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
            #expect(r.features.contains { $0.kind == kind }, "\(id)")
            #expect(r.segments.contains { $0.kind == .climb && $0.name == climb }, "\(id): \(r.segments.map(\.name))")
            #expect((r.grades.max() ?? 0) < 0.12)
        }
        // Kalfjällsvägen: the longest climb in the game, but Mastbacken stays the biggest
        let all = ClimbCatalog.all
        let kalf = try #require(all.first { $0.name == "Kalfjällsbacken" })
        #expect(kalf.length >= all.map(\.length).max()! - 1)
        #expect(kalf.length > 5_000)
        // Raukkusten is gravel with three groups of sea stacks and two windmills
        let rauk = RouteBuilder.build(RouteLibrary.raukkusten)
        #expect(rauk.surface == .gravel)
        #expect(rauk.features.filter { $0.kind == .seaStacks }.count == 3)
        #expect(rauk.features.filter { $0.kind == .windmill }.count == 2)
    }

    @Test func newLandmarkMeshesAreBuilt() {
        for m in [LandmarkMeshes.headframe(), LandmarkMeshes.castle(), LandmarkMeshes.windmill(), LandmarkMeshes.seaStacks()] {
            #expect(m.vertexCount > 100)
            #expect(m.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        }
    }
}
