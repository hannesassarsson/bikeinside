import Foundation

/// Time of year for the scenery: changes foliage, ground and water.
public enum Season: String, Codable, Sendable, CaseIterable {
    case spring, summer, autumn, winter

    /// Swedish calendar seasons: Dec–Feb winter, Mar–May spring, Jun–Aug summer, Sep–Nov autumn.
    public static func forMonth(_ month: Int) -> Season {
        switch month {
        case 3...5: return .spring
        case 6...8: return .summer
        case 9...11: return .autumn
        default: return .winter
        }
    }

    /// Grass tufts along the road, relative to summer.
    public var grassDensity: Double {
        switch self {
        case .spring: return 0.8
        case .summer: return 1
        case .autumn: return 0.7
        case .winter: return 0
        }
    }

    /// Wildflowers (buttercups, lupins) along the road, relative to summer.
    public var flowerDensity: Double {
        switch self {
        case .spring: return 1.6
        case .summer: return 1
        case .autumn, .winter: return 0
        }
    }

    public var hasIce: Bool { self == .winter }
}

/// Recolours generated meshes for a season using their surface tags.
public enum SeasonPainter {
    static let snow = Float3(0.80, 0.84, 0.90)

    public static func apply(_ season: Season, to m: inout Mesh) {
        guard season != .summer, !m.positions.isEmpty else { return }
        var removeKinds: Set<SurfaceKind> = []
        for k in 0..<m.vertexCount {
            let tag = k < m.tags.count ? m.tags[k] : 0
            let kind = SurfaceKind.kind(of: tag)
            let c = m.colors[k], n = m.normals[k], p = m.positions[k]
            switch season {
            case .summer:
                break
            case .winter:
                switch kind {
                case .terrain:
                    // snow on everything that isn't steep rock
                    let flat = smooth(0.62, 0.82, n.y)
                    m.colors[k] = mix(c, snow * (0.94 + 0.06 * hash(p, cell: 7)), flat * 0.95)
                case .gravel:
                    m.colors[k] = mix(c, Float3(0.80, 0.80, 0.80), 0.55)
                case .asphalt:
                    m.colors[k] = c * 1.08 + Float3(0.03, 0.03, 0.035) // dry salt film
                    if SurfaceKind.sway(of: tag) == 0 { m.tags[k] = SurfaceKind.tag(.asphalt, sway: 1) } // tells the shader it is winter
                case .needles:
                    // snow lies on the upward-facing parts of the branches
                    let up = smooth(0.15, 0.7, n.y)
                    m.colors[k] = mix(c * 0.85, snow, up * 0.8)
                case .leaves, .grass:
                    removeKinds.insert(kind) // bare birches, no grass
                case .generic:
                    if n.y > 0.6 { m.colors[k] = mix(c, snow, smooth(0.6, 0.9, n.y) * 0.9) }
                case .glow:
                    break
                }
            case .autumn:
                switch kind {
                case .terrain:
                    m.colors[k] = mix(c, Float3(0.55, 0.47, 0.24) * (0.9 + 0.2 * hash(p, cell: 30)), 0.38)
                case .grass:
                    m.colors[k] = mix(c, Float3(0.62, 0.54, 0.28), 0.65)
                case .needles:
                    m.colors[k] = c * 0.92
                default:
                    break
                }
            case .spring:
                switch kind {
                case .terrain:
                    m.colors[k] = mix(c, Float3(0.44, 0.64, 0.22), 0.25)
                case .leaves:
                    m.colors[k] = mix(c, Float3(0.62, 0.80, 0.30), 0.55)
                case .grass:
                    m.colors[k] = mix(c, Float3(0.45, 0.68, 0.22), 0.3)
                default:
                    break
                }
            }
        }
        if !removeKinds.isEmpty {
            var kept: [UInt32] = []
            kept.reserveCapacity(m.indices.count)
            var t = 0
            while t + 2 < m.indices.count {
                let a = m.indices[t], b = m.indices[t + 1], c = m.indices[t + 2]
                let drop = removeKinds.contains(SurfaceKind.kind(of: m.tags[Int(a)]))
                    && removeKinds.contains(SurfaceKind.kind(of: m.tags[Int(b)]))
                    && removeKinds.contains(SurfaceKind.kind(of: m.tags[Int(c)]))
                if !drop { kept.append(contentsOf: [a, b, c]) }
                t += 3
            }
            m.indices = kept
        }
    }

    static let autumnPalette: [Float3] = [
        Float3(0.88, 0.66, 0.12), Float3(0.86, 0.42, 0.10), Float3(0.68, 0.17, 0.09),
        Float3(0.92, 0.75, 0.25), Float3(0.50, 0.54, 0.18),
    ]

    /// Autumn colour variant of a prototype's leaves (applied per tree so a
    /// whole crown shares one colour). `variant` picks yellow/orange/red/….
    public static func autumnLeaves(_ proto: Mesh, variant: Int) -> Mesh {
        var m = proto
        let target = autumnPalette[abs(variant) % autumnPalette.count]
        for k in 0..<m.vertexCount where SurfaceKind.kind(of: m.tags[k]) == .leaves {
            let c = m.colors[k]
            let lum = (c.x + c.y + c.z) / 3 / 0.40
            m.colors[k] = target * min(max(lum, 0.5), 1.25)
        }
        return m
    }

    static func mix(_ a: Float3, _ b: Float3, _ t: Float) -> Float3 { a + (b - a) * max(0, min(1, t)) }

    static func smooth(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let t = max(0, min(1, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }

    /// Stable 0…1 hash of the grid cell containing `p` (XZ plane).
    static func hash(_ p: Float3, cell: Float) -> Float {
        let x = Int32(truncatingIfNeeded: Int((p.x / cell).rounded(.down)))
        let z = Int32(truncatingIfNeeded: Int((p.z / cell).rounded(.down)))
        var h = UInt32(bitPattern: x) &* 73_856_093 ^ UInt32(bitPattern: z) &* 19_349_663
        h ^= h >> 13
        h = h &* 0x5bd1_e995
        h ^= h >> 15
        return Float(h & 0xFFFF) / 65535
    }
}
