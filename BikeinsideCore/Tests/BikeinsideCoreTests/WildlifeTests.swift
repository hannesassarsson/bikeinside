import Foundation
import Testing
@testable import BikeinsideCore

@Suite struct WildlifeTests {
    func world(_ bp: RouteBlueprint) -> (Route, Terrain) {
        let r = RouteBuilder.build(bp)
        return (r, WorldBuilder.build(route: r, quality: .low).terrain)
    }

    @Test func aSunnyForestHasBirdsDeerAMooseBalloonsAndFans() {
        let (r, t) = world(RouteLibrary.skogsslingan)
        let a = Wildlife.plan(route: r, terrain: t, season: .summer, daylight: true, calm: true)
        let kinds = Set(a.map(\.kind))
        #expect(kinds.contains(.crow))
        #expect(kinds.contains(.moose))
        #expect(kinds.contains(.balloon))
        #expect(kinds.contains(.crossingDeer))
        #expect(kinds.contains(.spectator))
        #expect(kinds.contains(.deer) || kinds.contains(.hare))
        // deterministic
        #expect(a == Wildlife.plan(route: r, terrain: t, season: .summer, daylight: true, calm: true))
        // the same world at night in the rain: no balloons, birds or boats
        let night = Wildlife.plan(route: r, terrain: t, season: .summer, daylight: false, calm: false)
        #expect(!night.contains { [.balloon, .crow, .gull, .sailboat].contains($0.kind) })
    }

    @Test func coastsHaveGullsAndBoatsOnTheWater() throws {
        let (r, t) = world(RouteLibrary.sjorundan)
        let a = Wildlife.plan(route: r, terrain: t, season: .summer, daylight: true, calm: true)
        #expect(a.contains { $0.kind == .gull })
        let boats = a.filter { $0.kind == .sailboat }
        #expect(!boats.isEmpty)
        let w = try #require(t.waterLevel)
        for b in boats {
            for k in 0..<40 {
                let p = b.pose(at: Double(k) * 15, ground: t.height)
                #expect(t.height(x: Double(p.position.x), z: Double(p.position.z)) < w - 1, "boat aground")
            }
        }
        // no boats on a frozen lake
        #expect(!Wildlife.plan(route: r, terrain: t, season: .winter, daylight: true, calm: true).contains { $0.kind == .sailboat })
    }

    @Test func animalsStayOnTheGroundAndOffTheRoad() {
        let (r, t) = world(RouteLibrary.skogsslingan)
        let a = Wildlife.plan(route: r, terrain: t, season: .summer, daylight: true, calm: true)
        for x in a where [.deer, .moose, .hare].contains(x.kind) {
            for k in 0..<60 {
                let p = x.pose(at: Double(k) * 1.7, ground: t.height)
                let g = t.height(x: Double(p.position.x), z: Double(p.position.z))
                #expect(Double(p.position.y) >= g - 1e-3 && Double(p.position.y) < g + 0.6)
                #expect(t.roadDistance(x: Double(p.position.x), z: Double(p.position.z)) > 15, "\(x.kind) on the road")
            }
        }
        // birds fly well above the ground, balloons far above that
        for x in a where x.kind == .crow {
            let p = x.pose(at: 30, ground: t.height)
            #expect(Double(p.position.y) > t.height(x: Double(p.position.x), z: Double(p.position.z)) + 10)
        }
    }

    @Test func theCrossingDeerRunsOverTheRoadOnce() throws {
        let (r, t) = world(RouteLibrary.skogsslingan)
        let a = Wildlife.plan(route: r, terrain: t, season: .summer, daylight: true, calm: true)
        let deer = try #require(a.first { $0.kind == .crossingDeer })
        let c = try #require(deer.crossing)
        #expect(c.seconds > 4 && c.seconds < 12)
        #expect(!deer.crossingPose(elapsed: -1, ground: t.height).visible)
        #expect(!deer.crossingPose(elapsed: c.seconds + 1, ground: t.height).visible)
        let mid = deer.crossingPose(elapsed: c.seconds / 2, ground: t.height)
        #expect(mid.visible && mid.limbAmount == 1)
        let road = r.sample(at: c.routeDistance).position
        #expect(hypot(Double(mid.position.x) - road.x, Double(mid.position.z) - road.z) < 10)
    }

    @Test func fansStandAtTheFinishAndTheSummits() {
        let (r, t) = world(RouteLibrary.mastberget)
        let fans = Wildlife.plan(route: r, terrain: t, season: .summer, daylight: true, calm: true).filter { $0.kind == .spectator }
        #expect(fans.count >= 15)
        let top = r.segments.first { $0.kind == .climb }!.endDistance
        let near = fans.filter {
            guard case let .cheer(at, _) = $0.motion else { return false }
            let s = r.sample(at: top).position
            return hypot(at.x - s.x, at.y - s.z) < 45
        }
        #expect(near.count >= 6)
        for f in fans {
            guard case let .cheer(at, _) = f.motion else { continue }
            let d = t.roadDistance(x: at.x, z: at.y, route: r)
            #expect(d > Terrain.roadHalfWidth + 0.5, "a fan stands in the road")
            // they jump, but never fly away
            let p = f.pose(at: 3, ground: t.height)
            #expect(Double(p.position.y) - t.height(x: at.x, z: at.y) < 0.3)
        }
    }

    @Test func theCrowdIsLoudAtTheTopAndQuietBetween() {
        let r = RouteBuilder.build(RouteLibrary.langbacken)
        let spots = Wildlife.crowdSpots(route: r)
        let top = r.segments.first { $0.kind == .climb }!.endDistance
        #expect(Wildlife.crowdLevel(at: top, spots: spots, route: r) > 0.9)
        #expect(Wildlife.crowdLevel(at: top - 40, spots: spots, route: r) > 0.9)
        let approaching = Wildlife.crowdLevel(at: top - 150, spots: spots, route: r)
        #expect(approaching > 0 && approaching < 0.9)
        // somewhere with no crowd within 300 m is silent
        let quiet = stride(from: 0.0, to: r.length, by: 50).first { d in
            spots.allSatisfy { abs($0.distance - d) > 300 && abs($0.distance - d) < r.length - 300 }
        }
        if let q = quiet { #expect(Wildlife.crowdLevel(at: q, spots: spots, route: r) == 0) }
    }

    @Test func meshesAndSignsAreBuilt() {
        var all: [Mesh] = [WildlifeMeshes.hare(), WildlifeMeshes.balloon(variant: 1), WildlifeMeshes.sailboat(variant: 2),
                           WildlifeMeshes.spectator(variant: 9), WildlifeMeshes.arm(variant: 4, flag: true)]
        for k in [WildlifeActor.Kind.gull, .crow, .eagle] { all += [WildlifeMeshes.birdBody(k), WildlifeMeshes.wing(k)] }
        for k in [WildlifeActor.Kind.deer, .moose] { all += [WildlifeMeshes.quadrupedBody(k), WildlifeMeshes.leg(k)] }
        for m in all {
            #expect(m.vertexCount > 3)
            #expect(m.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        }
        let r = RouteBuilder.build(RouteLibrary.mastberget)
        let t = WorldBuilder.build(route: r, quality: .low).terrain
        let signs = RoadSigns.build(route: r, terrain: t)
        #expect(signs.vertexCount > 500, "warnings, summit boards and chevrons")
    }
}
