import Foundation
import XCTest
@testable import BikeinsideCore

final class RoadsideTests: XCTestCase {
    func testSerpentinenIsARideableClimb() {
        let route = RouteBuilder.build(RouteLibrary.serpentinen)
        let maxGrade = route.grades.map(abs).max() ?? 0
        XCTAssertGreaterThan(route.length, 7_000)
        XCTAssertLessThan(route.length, 12_000)
        XCTAssertGreaterThan(route.totalAscent, 190)
        XCTAssertLessThan(maxGrade, 0.11, "too steep for a road")
        XCTAssertTrue(route.segments.contains { $0.kind == .climb })
        // legs of the hairpin stack never come closer than a road width plus verges
        let n = route.points.count
        var closest = Double.infinity
        for i in Swift.stride(from: 0, to: n, by: 3) {
            for j in Swift.stride(from: i + 60, to: min(n, i + n - 60), by: 3) {
                closest = min(closest, (route.points[i].xz - route.points[j].xz).length)
            }
        }
        XCTAssertGreaterThan(closest, 30)
        let worst = route.grades.indices.max { abs(route.grades[$0]) < abs(route.grades[$1]) }!
        print("worst grade at \(Double(worst) / Double(n)) elev \(route.points[worst].y)")
        for f in Swift.stride(from: 0.0, to: 1.0, by: 0.05) { let i = Int(f * Double(n)); print(String(format: "  %.2f  %5.0f m  %5.1f %%", f, route.points[i].y, route.grades[i] * 100)) }
        print("serpentinen length \(Int(route.length)) m, ascent \(Int(route.totalAscent)) m, max grade \(Int(maxGrade * 1000) / 10) %, closest legs \(Int(closest)) m")
    }

    func testCuttingsAndRailsAppearOnMountainRoads() {
        for id in ["serpentinen", "fjallvagen", "mastberget", "skogsslingan"] {
            let route = RouteBuilder.build(RouteLibrary.blueprint(id: id)!)
            let terrain = Terrain.generate(for: route)
            let r = Roadside.build(route: route, terrain: terrain)
            let railed = r.railed[0].count + r.railed[1].count
            print("\(id): rock tris \(r.rock.triangleCount), rail tris \(r.rails.triangleCount), railed points \(railed) of \(route.points.count * 2)")
            if id != "skogsslingan" {
                XCTAssertGreaterThan(r.rock.triangleCount, 500)
                XCTAssertGreaterThan(r.rails.triangleCount, 100)
            }
            // never everywhere: rails are for drop-offs, not the whole route
            XCTAssertLessThan(Double(railed), Double(route.points.count) * 1.2)
            if ProcessInfo.processInfo.environment["PEDLY_DUMP_TERRAIN"] != nil {
                dump(terrain, route: route, to: "/tmp/terrain-\(id).pgm")
            }
        }
    }

    /// Hill-shaded top view for eyeballing terrain (PGM, opened with any image tool).
    private func dump(_ t: Terrain, route: Route, to path: String) {
        var bytes = [UInt8]()
        bytes.reserveCapacity(t.cols * t.rows)
        for r in 0..<t.rows {
            for c in 0..<t.cols {
                let p = t.nodePosition(c, r)
                let n = t.normal(x: p.x, z: p.z)
                let light = max(0, n.x * -0.5 + n.y * 0.7 + n.z * -0.5)
                let road = t.roadDistance(x: p.x, z: p.z) < 5
                bytes.append(road ? 255 : UInt8(min(250, 30 + light * 200)))
            }
        }
        let header = "P5\n\(t.cols) \(t.rows)\n255\n"
        FileManager.default.createFile(atPath: path, contents: Data(header.utf8) + Data(bytes))
    }
}

/// Writes the geometry around a point on a route as a compact binary for offline
/// previews (only when PEDLY_DUMP_VIEW is set; not part of the normal test run).
final class ViewDumpTests: XCTestCase {
    func testDumpView() throws {
        guard let spec = ProcessInfo.processInfo.environment["PEDLY_DUMP_VIEW"] else { throw XCTSkip("preview only") }
        // spec: routeId:fraction
        let parts = spec.split(separator: ":")
        let route = RouteBuilder.build(RouteLibrary.blueprint(id: String(parts[0]))!)
        let world = WorldBuilder.build(route: route)
        let i = Int(Double(parts[1])! * Double(route.points.count))
        let p = route.points[i], h = route.headings[i]
        var meshes = world.terrainChunks.map(\.mesh) + world.sceneryChunks.map(\.mesh)
        meshes += [world.road, world.cuttings, world.furniture]
        var out = Data()
        func f(_ v: Float) { var x = v; out.append(Data(bytes: &x, count: 4)) }
        f(Float(p.x)); f(Float(p.y)); f(Float(p.z)); f(Float(h.x)); f(Float(h.y))
        for m in meshes {
            var k = 0
            while k + 2 < m.indices.count {
                let a = m.positions[Int(m.indices[k])], b = m.positions[Int(m.indices[k + 1])], c = m.positions[Int(m.indices[k + 2])]
                let cx = Double(a.x + b.x + c.x) / 3 - p.x, cz = Double(a.z + b.z + c.z) / 3 - p.z
                // keep what is roughly ahead and within 400 m
                if cx * cx + cz * cz < 400 * 400 && cx * h.x + cz * h.y > -30 {
                    let col = m.colors[Int(m.indices[k])]
                    for v in [a, b, c] { f(v.x); f(v.y); f(v.z) }
                    f(col.x); f(col.y); f(col.z)
                }
                k += 3
            }
        }
        try out.write(to: URL(fileURLWithPath: "/tmp/view.bin"))
    }
}
