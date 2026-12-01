import Foundation

/// Low-poly nature models from Kenney's Nature Kit (CC0, www.kenney.nl), converted
/// by scripts/convert_models.py and recoloured here into Pedly's Nordic palette.
/// Every model is returned scaled to the requested height, sitting on y = 0, with
/// surface tags (leaves/needles/grass) so seasons and wind work as for our own meshes.
public enum ModelLibrary {
    struct Raw {
        var materials: [String]
        var positions: [Float3]
        var normals: [Float3]
        var material: [UInt8]
        var indices: [UInt32]
    }

    /// Parsed once; nil if the resource is missing (callers fall back to procedural meshes).
    static let raw: [String: Raw]? = load()

    public static var isAvailable: Bool { raw != nil }
    public static var names: [String] { raw.map { Array($0.keys).sorted() } ?? [] }

    static func load() -> [String: Raw]? {
        guard let url = Bundle.module.url(forResource: "models", withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return nil }
        let b = [UInt8](data)
        var i = 0
        func u8() -> UInt8? { guard i < b.count else { return nil }; defer { i += 1 }; return b[i] }
        func u16() -> Int? { guard i + 2 <= b.count else { return nil }; defer { i += 2 }; return Int(b[i]) | Int(b[i + 1]) << 8 }
        func u32() -> Int? {
            guard i + 4 <= b.count else { return nil }
            defer { i += 4 }
            return Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24
        }
        func f32() -> Float? {
            guard let v = u32() else { return nil }
            return Float(bitPattern: UInt32(truncatingIfNeeded: v))
        }
        func str() -> String? {
            guard let n = u16(), i + n <= b.count else { return nil }
            defer { i += n }
            return String(decoding: b[i..<i + n], as: UTF8.self)
        }
        guard b.count > 8, b[0] == 0x50, b[1] == 0x4D, b[2] == 0x44, b[3] == 0x32 else { return nil }
        i = 4
        guard let count = u32() else { return nil }
        var out: [String: Raw] = [:]
        for _ in 0..<count {
            guard let name = str(), let mc = u16() else { return nil }
            var mats: [String] = []
            for _ in 0..<mc { guard let m = str() else { return nil }; mats.append(m) }
            guard let vc = u32() else { return nil }
            var r = Raw(materials: mats, positions: [], normals: [], material: [], indices: [])
            r.positions.reserveCapacity(vc)
            for _ in 0..<vc {
                guard let px = f32(), let py = f32(), let pz = f32(), let nx = f32(), let ny = f32(), let nz = f32(), let m = u8() else { return nil }
                r.positions.append(Float3(px, py, pz))
                r.normals.append(Float3(nx, ny, nz))
                r.material.append(m)
            }
            guard let ic = u32(), i + ic * 2 <= b.count else { return nil }
            r.indices.reserveCapacity(ic)
            for _ in 0..<ic { r.indices.append(UInt32(u16()!)) }
            out[name] = r
        }
        return out
    }

    /// How a model's materials are coloured.
    public enum Style: Sendable {
        /// Spruce/pine: dark needles.
        case conifer
        /// Broadleaf tree or bush: green leaves.
        case broadleaf
        /// Birch: white bark, light leaves.
        case birch
        /// Rocks and stones: everything stone grey (Kenney's grass tops become moss).
        case rock
        /// Grass and low plants.
        case ground
        /// Keep flower/mushroom colours, tone the rest.
        case natural
    }

    /// The model `name` scaled so it is `height` metres tall.
    public static func mesh(_ name: String, height: Float, style: Style) -> Mesh? {
        guard let r = raw?[name], !r.positions.isEmpty else { return nil }
        var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
        for p in r.positions { lo = min(lo, p.y); hi = max(hi, p.y) }
        let s = height / max(hi - lo, 0.001)
        var m = Mesh()
        m.reserve(vertices: r.positions.count, indices: r.positions.count)
        for k in 0..<r.positions.count {
            let p = (r.positions[k] - Float3(0, lo, 0)) * s
            let matName = r.materials[Int(r.material[k]) % r.materials.count]
            let (color, kind) = paint(matName, style: style)
            m.currentTag = SurfaceKind.tag(kind, sway: 0)
            m.addVertex(p, normal: Mesh.normalize(r.normals[k]), color: color)
        }
        m.indices = r.indices
        m.currentTag = 0
        return m
    }

    /// Material → (sRGB colour, surface kind) in the Nordic palette.
    static func paint(_ material: String, style: Style) -> (Float3, SurfaceKind) {
        let leafy = material.hasPrefix("leafs")
        switch style {
        case .rock:
            switch material {
            case "grass": return (Float3(0.36, 0.46, 0.26), .generic) // moss
            case "stoneDark", "dirtDark": return (Float3(0.42, 0.42, 0.41), .generic)
            default: return (Float3(0.56, 0.55, 0.53), .generic)
            }
        case .conifer:
            if leafy { return (material == "leafsDark" ? Float3(0.12, 0.27, 0.16) : Float3(0.16, 0.33, 0.18), .needles) }
            return (Float3(0.36, 0.25, 0.17), .generic)
        case .birch:
            if leafy { return (Float3(0.36, 0.50, 0.21), .leaves) }
            return (Float3(0.84, 0.83, 0.79), .generic)
        case .broadleaf:
            // muted greens: under a bright sun saturated greens turn neon
            if leafy { return (material == "leafsDark" ? Float3(0.19, 0.33, 0.15) : Float3(0.26, 0.41, 0.17), .leaves) }
            if material == "grass" { return (Float3(0.25, 0.40, 0.16), .leaves) }
            return (Float3(0.38, 0.28, 0.19), .generic)
        case .ground:
            if material == "grass" || leafy { return (Float3(0.33, 0.52, 0.19), .grass) }
            return (Float3(0.38, 0.30, 0.22), .grass)
        case .natural:
            switch material {
            case "grass": return (Float3(0.33, 0.52, 0.19), .grass)
            case "colorYellow": return (Float3(1.0, 0.82, 0.18), .grass)
            case "colorRed": return (Float3(0.80, 0.16, 0.12), .generic)
            case "colorRedDark": return (Float3(0.55, 0.10, 0.08), .generic)
            case "colorPurple": return (Float3(0.50, 0.32, 0.74), .grass)
            case "colorWhite": return (Float3(0.94, 0.93, 0.90), .generic)
            case "colorTan": return (Float3(0.80, 0.68, 0.50), .generic)
            case "woodBark", "woodBarkDark", "woodDark": return (Float3(0.38, 0.27, 0.18), .generic)
            case "wood": return (Float3(0.62, 0.47, 0.31), .generic)
            case "woodInner": return (Float3(0.82, 0.68, 0.47), .generic)
            case "stone", "stoneDark": return (Float3(0.52, 0.51, 0.49), .generic)
            case "dirt", "dirtDark": return (Float3(0.40, 0.33, 0.25), .generic)
            default:
                if leafy { return (Float3(0.30, 0.50, 0.20), .leaves) }
                return (Float3(0.70, 0.68, 0.64), .generic)
            }
        }
    }
}
