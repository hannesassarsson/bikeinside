import Foundation
import Testing
@testable import BikeinsideCore

@Suite struct ClimbTests {
    @Test func catalogListsEveryClimbOnceHardestFirst() {
        let expected = RouteLibrary.all.reduce(0) { $0 + RouteBuilder.build($1).segments.filter { $0.kind == .climb }.count }
        let all = ClimbCatalog.all
        #expect(all.count == expected)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(zip(all, all.dropFirst()).allSatisfy { $0.category <= $1.category })
        for c in all {
            #expect(c.length > 100 && c.gain > 10, "\(c.name)")
            #expect(c.maxGrade >= c.averageGrade - 1e-9 && c.maxGrade < 0.12)
            #expect(c.profile.count >= 3)
            #expect(abs(c.profile.last! - c.profile.first! - c.gain) < 1e-9)
        }
        func cat(_ name: String) -> ClimbCategory? { all.first { $0.name == name }?.category }
        #expect(cat("Mastbacken") == .hc)
        #expect(cat("Långbacken") == .cat1)
        #expect(cat("Väggen") == .cat3)
        #expect(cat("Granbacken") == .cat4)
        #expect(all.first?.name == "Mastbacken")
    }

    @Test func estimatedTimeIsSensible() throws {
        let mast = try #require(ClimbCatalog.all.first { $0.name == "Mastbacken" })
        let rider = RiderProfile(weightKg: 75, ftp: 250)
        let t250 = mast.estimatedSeconds(rider: rider, power: 250)
        let t200 = mast.estimatedSeconds(rider: rider, power: 200)
        #expect(t250 > 15 * 60 && t250 < 30 * 60, "\(t250)")
        #expect(t200 > t250)
        // agrees with actually riding it
        let r = try #require(RouteLibrary.climbChallenge(id: mast.challengeRouteId))
        let e = RideEngine(config: .init(route: r, rider: rider, personalBests: [:]))
        var done: SegmentResult?
        var n = 0
        while done == nil && n < 100_000 {
            e.tick(dt: 0.25, inputs: RideInputs(power: 250))
            for ev in e.drainEvents() { if case .segmentFinished(let s) = ev { done = s } }
            n += 1
        }
        let ridden = try #require(done).seconds
        #expect(abs(ridden - t250) / ridden < 0.08, "estimate \(t250) vs ridden \(ridden)")
    }

    @Test func categoryScale() {
        #expect(ClimbCategory.of(gain: 340, averageGrade: 0.06) == .hc)
        #expect(ClimbCategory.of(gain: 30, averageGrade: 0.05) == .cat4)
        #expect(ClimbCategory.of(gain: -5, averageGrade: -0.01) == .cat4)
        #expect(ClimbCategory.hc < .cat4)
    }

    @Test(arguments: ClimbCatalog.all.map(\.id))
    func everyClimbCanBeRiddenOnItsOwn(id: String) throws {
        let info = try #require(ClimbCatalog.all.first { $0.id == id })
        let r = try #require(RouteLibrary.climbChallenge(id: info.challengeRouteId))
        #expect(r.id == info.challengeRouteId)
        let parent = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: info.routeId)))
        #expect(r.isLoop && r.points.count == parent.points.count)
        let seg = try #require(r.segments.first)
        #expect(r.segments.count == 1 && seg.id == id && abs(seg.length - info.length) < 1e-6)
        // starts a short run-in before the foot and finishes just past the top
        #expect(abs(seg.startDistance - 400) <= r.spacing)
        let finish = try #require(r.finishDistance)
        #expect(finish > seg.endDistance && finish - seg.endDistance <= 151)
        // it is the very same road: same climb profile
        let foot = r.sample(at: seg.startDistance).elevation, top = r.sample(at: seg.endDistance).elevation
        #expect(abs(foot - info.profile.first!) < 0.2 && abs(top - info.profile.last!) < 0.2)
        #expect(r.totalAscent >= info.gain - 0.5)
    }

    @Test func unknownClimbIdsAreRejected() {
        #expect(RouteLibrary.climbChallenge(id: "backe-nowhere-climb-0") == nil)
        #expect(RouteLibrary.climbChallenge(id: "backe-mastberget-climb-9") == nil)
        #expect(RouteLibrary.climbChallenge(id: "mastberget") == nil)
        #expect(RouteLibrary.climbChallenge(id: "backe-mastberget-sprint-0") == nil)
    }

    @Test func reversedClimbsWorkToo() throws {
        let rev = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: "fjallvagen-rev")))
        let seg = try #require(rev.segments.first { $0.kind == .climb })
        let r = try #require(RouteLibrary.climbChallenge(id: RouteLibrary.climbPrefix + seg.id))
        #expect(r.segments.first?.id == seg.id)
    }

    @Test func climbRideTimesTheClimbAndStopsAtTheTop() throws {
        let r = try #require(RouteLibrary.climbChallenge(id: "backe-langbacken-climb-0"))
        let e = RideEngine(config: .init(route: r, rider: RiderProfile(weightKg: 72, ftp: 280), personalBests: [:]))
        var events: [RideEvent] = []
        var n = 0
        while !e.reachedEnd && n < 100_000 {
            e.tick(dt: 0.25, inputs: RideInputs(power: 260))
            events += e.drainEvents()
            n += 1
        }
        #expect(e.reachedEnd)
        #expect(abs(e.distance - r.finishDistance!) < 1e-9)
        let done = events.compactMap { if case .segmentFinished(let s) = $0 { return s }; return nil }
        #expect(done.count == 1 && done[0].segmentId == "langbacken-climb-0" && done[0].isPersonalBest)
        #expect(events.contains(.routeFinished))
        // keeps still at the top
        for _ in 0..<40 { e.tick(dt: 0.25, inputs: RideInputs(power: 260)) }
        #expect(abs(e.distance - r.finishDistance!) < 1e-9)
        #expect(e.lapCount == 0)
    }

    @Test(arguments: ["backe-mastberget-climb-0", "backe-hogakusten-climb-2"])
    func climbWorldsAreBuilt(id: String) throws {
        let r = try #require(RouteLibrary.climbChallenge(id: id))
        let w = WorldBuilder.build(route: r, quality: .low)
        #expect(w.landmarks.filter { $0.kind == .summit }.count == 1)
        for f in r.features { #expect(w.landmarks.contains { $0.kind == f.kind }) }
        for i in stride(from: 0, to: r.points.count, by: 40) {
            let p = r.points[i]
            #expect(w.terrain.height(x: p.x, z: p.z) < p.y + 0.05)
        }
    }
}

@Suite struct RouteTerrainTests {
    @Test func worldsAreSortedIntoFlatRollingAndHilly() throws {
        func terrain(_ id: String) throws -> RouteTerrain { RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id))).terrain }
        #expect(try terrain("sjorundan") == .flat)
        #expect(try terrain("skogsslingan") == .rolling)
        #expect(try terrain("milrundan") == .rolling)
        #expect(try terrain("mastberget") == .hilly)
        #expect(try terrain("serpentinen") == .hilly)
        // every kind of world exists
        let kinds = Set(RouteLibrary.all.map { RouteBuilder.build($0).terrain })
        #expect(kinds == Set(RouteTerrain.allCases))
        #expect(RouteBuilder.build(RouteLibrary.mastberget).hardestClimb == .hc)
        #expect(RouteBuilder.build(RouteLibrary.sjorundan).hardestClimb == .cat4)
    }
}

@Suite struct ClimbOfTheWeekTests {
    @Test func changesWeeklyAndCoversEveryClimb() {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let monday = cal.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 8))!
        let a = ClimbCatalog.climbOfTheWeek(for: monday)
        // same all week
        #expect(ClimbCatalog.climbOfTheWeek(for: monday.addingTimeInterval(6 * 86400 + 3600 * 10)).id == a.id)
        // different next week
        let next = ClimbCatalog.climbOfTheWeek(for: monday.addingTimeInterval(7 * 86400))
        #expect(next.id != a.id)
        // every climb comes round within as many weeks as there are climbs
        let n = ClimbCatalog.all.count
        let seen = Set((0..<n).map { ClimbCatalog.climbOfTheWeek(for: monday.addingTimeInterval(Double($0) * 7 * 86400)).id })
        #expect(seen.count == n)
    }
}

@Suite struct ClimbLookupTests {
    @Test func lookupAndVAM() throws {
        let mast = try #require(ClimbCatalog.all.first)
        #expect(ClimbCatalog.info(id: mast.id)?.name == mast.name)
        #expect(ClimbCatalog.info(id: "nope") == nil)
        #expect(abs(mast.vam(seconds: 3600) - mast.gain) < 1e-9)
        #expect(mast.vam(seconds: 0) == 0)
    }
}

@Suite struct ClimbGhostTests {
    @Test func aClimbRideLeavesAGhostToRaceNextTime() throws {
        let r = try #require(RouteLibrary.climbChallenge(id: "backe-hogakusten-climb-2"))
        let rider = RiderProfile(weightKg: 75, ftp: 250)
        func ride(_ watts: Double, ghost: GhostTrack?) -> RideEngine {
            let e = RideEngine(config: .init(route: r, rider: rider, personalBests: [:], ghost: ghost))
            var n = 0
            while !e.reachedEnd && n < 40_000 { e.tick(dt: 0.25, inputs: RideInputs(power: watts)); n += 1 }
            return e
        }
        let first = ride(220, ghost: nil)
        let ghost = try #require(first.bestLap(beating: nil))
        #expect(ghost.routeId == r.id)
        #expect(abs(ghost.lapSeconds - first.timerTime) < 1)
        // racing it a bit harder: ahead of the ghost on the way up, and a new best at the top
        let e = RideEngine(config: .init(route: r, rider: rider, personalBests: [:], ghost: ghost))
        for _ in 0..<1200 { e.tick(dt: 0.25, inputs: RideInputs(power: 260)) }
        #expect((e.ghostGapSeconds ?? 0) > 0)
        while !e.reachedEnd { e.tick(dt: 0.25, inputs: RideInputs(power: 260)) }
        #expect(e.bestLap(beating: ghost) != nil)
        // and a slower ride doesn't replace it
        #expect(ride(180, ghost: ghost).bestLap(beating: ghost) == nil)
    }
}
