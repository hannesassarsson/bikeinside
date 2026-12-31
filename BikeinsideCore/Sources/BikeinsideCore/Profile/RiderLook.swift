import Foundation

/// How a rider looks beyond the jersey colour: kit pattern, second colour, helmet,
/// bike, skin, hair and socks. Stored in the app settings and shared with other
/// riders online (optional, so older clients still work).
public struct RiderLook: Codable, Equatable, Sendable {
    public enum Pattern: String, Codable, CaseIterable, Sendable, Identifiable {
        case plain, band, hoops, sash, halves, collar
        public var id: String { rawValue }
        public var displayName: String {
            switch self {
            case .plain: return "Enfärgad"
            case .band: return "Bröstrand"
            case .hoops: return "Ränder"
            case .sash: return "Diagonal"
            case .halves: return "Halvor"
            case .collar: return "Krage"
            }
        }
    }

    public var pattern: Pattern = .band
    /// Second kit colour (index into `RiderProfile.jerseyPalette`).
    public var secondaryIndex: Int = 7
    /// Helmet colour; nil = a light shade of the jersey.
    public var helmetIndex: Int? = nil
    /// Frame colour; nil = same as the jersey.
    public var bikeIndex: Int? = nil
    public var skinIndex: Int = 1
    public var hairIndex: Int = 1
    public var whiteSocks: Bool = true

    public init() {}

    public static let skinTones: [Float3] = [
        Float3(0.96, 0.80, 0.69), Float3(0.87, 0.68, 0.55), Float3(0.76, 0.57, 0.42),
        Float3(0.60, 0.42, 0.29), Float3(0.43, 0.29, 0.19), Float3(0.30, 0.20, 0.13),
    ]
    public static let hairColors: [Float3] = [
        Float3(0.86, 0.74, 0.48), Float3(0.24, 0.17, 0.11), Float3(0.08, 0.07, 0.06),
        Float3(0.55, 0.25, 0.12), Float3(0.7, 0.7, 0.7),
    ]

    /// Resolved colours for building meshes.
    public struct Colors: Equatable, Sendable {
        public var jersey: Float3, secondary: Float3, helmet: Float3, frame: Float3
        public var skin: Float3, hair: Float3, socks: Float3
        public var pattern: Pattern
    }

    public func colors(jerseyIndex: Int) -> Colors {
        let pal = RiderProfile.jerseyPalette
        func c(_ i: Int) -> Float3 {
            let v = pal[min(max(i, 0), pal.count - 1)]
            return Float3(Float(v.x), Float(v.y), Float(v.z))
        }
        let jersey = c(jerseyIndex)
        var secondary = c(secondaryIndex)
        // a second colour equal to the jersey would make the pattern vanish
        if secondaryIndex == jerseyIndex { secondary = jerseyIndex == 7 ? c(6) : c(7) }
        let helmet = helmetIndex.map(c) ?? (Mesh.normalize(jersey) * 0.25 + Float3(0.72, 0.72, 0.74))
        return Colors(jersey: jersey, secondary: secondary, helmet: helmet, frame: bikeIndex.map(c) ?? jersey,
                      skin: Self.skinTones[min(max(skinIndex, 0), Self.skinTones.count - 1)],
                      hair: Self.hairColors[min(max(hairIndex, 0), Self.hairColors.count - 1)],
                      socks: whiteSocks ? Float3(0.95, 0.95, 0.95) : Float3(0.1, 0.1, 0.11), pattern: pattern)
    }

    /// Keeps indices in range (for data from disk or the network).
    public func sanitized() -> RiderLook {
        var l = self
        let n = RiderProfile.jerseyPalette.count
        l.secondaryIndex = min(max(secondaryIndex, 0), n - 1)
        l.helmetIndex = helmetIndex.map { min(max($0, 0), n - 1) }
        l.bikeIndex = bikeIndex.map { min(max($0, 0), n - 1) }
        l.skinIndex = min(max(skinIndex, 0), Self.skinTones.count - 1)
        l.hairIndex = min(max(hairIndex, 0), Self.hairColors.count - 1)
        return l
    }

    /// A varied look for computer riders, the same every time for the same id.
    public static func random(seed: UInt64, jerseyIndex: Int) -> RiderLook {
        var rng = SeededRandom(seed: seed)
        var l = RiderLook()
        let n = RiderProfile.jerseyPalette.count
        l.pattern = Pattern.allCases[Int(rng.unit() * Double(Pattern.allCases.count)) % Pattern.allCases.count]
        l.secondaryIndex = (jerseyIndex + 1 + Int(rng.unit() * Double(n - 1))) % n
        l.helmetIndex = rng.unit() < 0.5 ? nil : [6, 7, l.secondaryIndex, jerseyIndex][Int(rng.unit() * 4) % 4]
        l.bikeIndex = rng.unit() < 0.5 ? nil : [6, 7, l.secondaryIndex][Int(rng.unit() * 3) % 3]
        l.skinIndex = Int(rng.unit() * Double(skinTones.count)) % skinTones.count
        l.hairIndex = Int(rng.unit() * Double(hairColors.count)) % hairColors.count
        l.whiteSocks = rng.unit() < 0.7
        return l
    }

    /// Stable seed from a string id.
    public static func seed(_ id: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pattern = (try? c.decode(Pattern.self, forKey: .pattern)) ?? .band
        secondaryIndex = (try? c.decode(Int.self, forKey: .secondaryIndex)) ?? 7
        helmetIndex = try? c.decodeIfPresent(Int.self, forKey: .helmetIndex)
        bikeIndex = try? c.decodeIfPresent(Int.self, forKey: .bikeIndex)
        skinIndex = (try? c.decode(Int.self, forKey: .skinIndex)) ?? 1
        hairIndex = (try? c.decode(Int.self, forKey: .hairIndex)) ?? 1
        whiteSocks = (try? c.decode(Bool.self, forKey: .whiteSocks)) ?? true
        self = sanitized()
    }
}
