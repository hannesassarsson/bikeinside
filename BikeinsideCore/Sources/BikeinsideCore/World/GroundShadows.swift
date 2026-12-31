import Foundation

/// Something tall that throws a shadow on the ground.
public struct ShadowCaster: Sendable, Equatable {
    public var base: Float3
    public var height: Float
    public var radius: Float
    /// Round crown (broadleaf, house) rather than a cone (spruce).
    public var round: Bool
}

/// Soft shadows lying on the ground for trees and houses too far away for the live shadow map.
/// Each is a strip draped over terrain and road; the shader draws the outline from the UVs.
/// Vertex colour: r = strength, g = live shadow distance / 255 (these fade in beyond it, 0 = always
/// drawn), b = 1 for round crowns.
public enum GroundShadows {
    static let segments = 6

    /// `sun` is the direction the light travels. Returns one mesh per ~600 m square.
    public static func build(casters: [ShadowCaster], terrain: Terrain, route: Route, sun: Float3,
                             strength: Float, liveDistance: Float) -> [Mesh] {
        let flat = (sun.x * sun.x + sun.z * sun.z).squareRoot()
        guard flat > 0.01, sun.y < -0.01 else { return [] }
        let dir = Float3(sun.x / flat, 0, sun.z / flat), side = Float3(-dir.z, 0, dir.x)
        let stretch = min(flat / -sun.y, 3.2) // a sun on the horizon would shade everything
        let color = Float3(strength, liveDistance / 255, 0)
        var cells: [Int64: Mesh] = [:]
        for c in casters {
            let length = c.height * stretch
            let key = Int64((c.base.x / 600).rounded(.down)) << 32 | Int64(UInt32(bitPattern: Int32((c.base.z / 600).rounded(.down))))
            var m = cells.removeValue(forKey: key) ?? Mesh() // taken out so it isn't copied
            let first = UInt32(m.vertexCount)
            for k in 0...segments {
                let v = Float(k) / Float(segments)
                for u: Float in [-1, 1] {
                    var p = c.base + dir * (length * v) + side * (u * c.radius)
                    p.y = surface(p, terrain, route)
                    m.addVertex(p, normal: Float3(0, 1, 0), color: Float3(color.x, color.y, c.round ? 1 : 0))
                    m.uvs.append(SIMD2(u * 0.5 + 0.5, v))
                }
            }
            for k in 0..<UInt32(segments) {
                let a = first + 2 * k
                m.indices.append(contentsOf: [a, a + 1, a + 3, a, a + 3, a + 2])
            }
            cells[key] = m
        }
        return cells.sorted { $0.key < $1.key }.map {
            var m = $0.value
            WorldBuilder.fixWinding(&m)
            return m
        }
    }

    /// Just above the ground, or above the road where it runs.
    static func surface(_ p: Float3, _ t: Terrain, _ route: Route) -> Float {
        let x = Double(p.x), z = Double(p.z)
        let ground = Float(t.height(x: x, z: z)) + 0.22
        guard t.roadDistance(x: x, z: z) < Terrain.roadHalfWidth + 1.8 + t.cellSize else { return ground }
        let c = Int(Interp.clamp(((x - t.originX) / t.cellSize).rounded(), 0, Double(t.cols - 1)))
        let r = Int(Interp.clamp(((z - t.originZ) / t.cellSize).rounded(), 0, Double(t.rows - 1)))
        var best = route.points[Int(t.nearestRoutePoint[t.index(c, r)])], bestD = Double.infinity
        let near = Int(t.nearestRoutePoint[t.index(c, r)]), n = route.points.count
        let window = Int(t.cellSize * 2 / route.spacing) + 2
        for k in -window...window {
            let i = route.isLoop ? ((near + k) % n + n) % n : min(max(near + k, 0), n - 1)
            let d = (route.points[i].xz - Vec2(x, z)).length
            if d < bestD { bestD = d; best = route.points[i] }
        }
        return bestD < Terrain.roadHalfWidth + 1.8 ? max(ground, Float(best.y) + 0.14) : ground
    }

    /// The soft dark patch under a bike (local +X forward).
    public static func contact() -> Mesh {
        var m = Mesh()
        for (x, z) in [(Float(-1.05), Float(-0.42)), (1.05, -0.42), (1.05, 0.42), (-1.05, 0.42)] {
            m.addVertex(Float3(x, 0.03, z), normal: Float3(0, 1, 0), color: Float3(0.62, 0, 0.5))
            m.uvs.append(SIMD2(z > 0 ? 1 : 0, x > 0 ? 1 : 0))
        }
        m.indices = [0, 2, 1, 0, 3, 2]
        WorldBuilder.fixWinding(&m)
        return m
    }
}
