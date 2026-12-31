import Foundation

/// What a surface on the rider or bike is made of. Carried in the vertex alpha to the
/// gear shader (`bikeinsideGear` in WorldShaders.metal), which gives each its own gloss.
public enum GearSurface: UInt8, CaseIterable, Sendable {
    case cloth, skin, paint, carbon, metal, rubber, plastic, lens, hair, shell

    static func of(_ r: RiderModel.Region) -> GearSurface {
        switch r {
        case .jersey, .shorts, .sleeve, .hem, .gripper, .sock, .glove, .logo: return .cloth
        case .skin, .lip: return .skin
        case .hair: return .hair
        case .helmet: return .shell
        case .lens: return .lens
        case .strap, .vent, .frame, .shoe, .sole: return .plastic
        }
    }

    /// Highlight strength and tightness for the software preview.
    var highlight: (strength: Float, power: Float) {
        switch self {
        case .cloth: return (0.03, 6)
        case .skin: return (0.12, 14)
        case .paint, .shell: return (0.55, 70)
        case .carbon: return (0.30, 40)
        case .metal: return (0.75, 40)
        case .rubber: return (0.05, 8)
        case .plastic: return (0.20, 24)
        case .lens: return (0.9, 90)
        case .hair: return (0.12, 18)
        }
    }

    static func luminance(_ c: Float3) -> Float { (c * Float3(0.30, 0.59, 0.11)).sum() }

    /// Near-white or near-black, whichever stands out best against all of `colors`.
    static func contrast(to colors: [Float3]) -> Float3 {
        let light = Float3(0.95, 0.95, 0.95), dark = Float3(0.07, 0.07, 0.08)
        func worst(_ c: Float3) -> Float { colors.map { abs(luminance($0) - luminance(c)) }.min() ?? 1 }
        // white reads well on colour, so it wins unless it is clearly worse
        return worst(light) > min(worst(dark), 0.3) ? light : dark
    }
}

/// The road bike built in Blender (scripts/blender/build_bike.py): frame with bars,
/// drivetrain and bottles, saddle, one wheel (used twice) and the cranks.
public final class BikeModel: Sendable {
    public static let shared: BikeModel? = load()

    public enum Region: UInt8, CaseIterable, Sendable {
        case paint, accent, carbon, metal, tyre, plastic, tape, saddle, logo, bottle, chain
    }
    public enum Piece: Int, CaseIterable, Sendable { case frame, saddle, wheel, crank }

    struct Part: Sendable {
        var positions: [Float3] = [], normals: [Float3] = []
        var regions: [UInt8] = []
        var occlusion: [Float] = []
        var indices: [UInt32] = []
    }
    let parts: [Part]

    init(parts: [Part]) { self.parts = parts }

    static func load() -> BikeModel? {
        guard let url = Bundle.module.url(forResource: "bike", withExtension: "bin"), let data = try? Data(contentsOf: url) else { return nil }
        return parse([UInt8](data))
    }

    static func parse(_ b: [UInt8]) -> BikeModel? {
        var i = 0
        func u32() -> UInt32? {
            guard i + 4 <= b.count else { return nil }
            defer { i += 4 }
            return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
        }
        func v3() -> Float3? {
            guard let x = u32(), let y = u32(), let z = u32() else { return nil }
            return Float3(Float(bitPattern: x), Float(bitPattern: y), Float(bitPattern: z))
        }
        guard b.count > 12, Array(b[0..<4]) == Array("PBIK".utf8) else { return nil }
        i = 4
        guard u32() == 1, let n = u32(), Int(n) == Piece.allCases.count else { return nil }
        var parts: [Part] = []
        for _ in 0..<n {
            guard let nv = u32().map({ Int($0) }), let nt = u32().map({ Int($0) }), nv < 200_000, nt < 400_000,
                  i + nv * 28 + nt * 12 <= b.count else { return nil }
            var p = Part()
            for _ in 0..<nv {
                guard let q = v3(), let m = v3() else { return nil }
                p.positions.append(q)
                p.normals.append(m)
                p.regions.append(b[i])
                p.occlusion.append(Float(b[i + 1]) / 255)
                i += 4
            }
            for _ in 0..<(nt * 3) {
                guard let v = u32(), v < nv else { return nil }
                p.indices.append(v)
            }
            parts.append(p)
        }
        return BikeModel(parts: parts)
    }

    /// One piece coloured for a kit; `tags` carry the `GearSurface`.
    public func mesh(_ piece: Piece, kit: RiderLook.Colors) -> Mesh {
        let p = parts[piece.rawValue]
        let light = Float3(0.93, 0.93, 0.94)
        func distance(_ a: Float3, _ b: Float3) -> Float { let d = a - b; return (d * d).sum() }
        // a second colour like the frame's would hide the details
        let accent = distance(kit.secondary, kit.frame) > 0.02 ? kit.secondary : GearSurface.contrast(to: [kit.frame])
        let logo = piece == .frame ? GearSurface.contrast(to: [kit.frame]) : light
        let look: [(Float3, GearSurface)] = Region.allCases.map { r in
            switch r {
            case .paint: return (kit.frame, .paint)
            case .accent: return (accent, .paint)
            case .carbon: return (Float3(0.10, 0.10, 0.11), .carbon)
            case .metal: return (Float3(0.72, 0.73, 0.75), .metal)
            case .tyre: return (Float3(0.09, 0.09, 0.09), .rubber)
            case .plastic: return (Float3(0.08, 0.08, 0.09), .plastic)
            case .tape: return (Float3(0.11, 0.11, 0.12), .rubber)
            case .saddle: return (Float3(0.10, 0.10, 0.11), .plastic)
            case .logo: return (logo, .plastic)
            case .bottle: return (light, .plastic)
            case .chain: return (Float3(0.36, 0.36, 0.38), .metal)
            }
        }
        var m = Mesh()
        m.positions = p.positions
        m.normals = p.normals
        m.indices = p.indices
        m.colors = zip(p.regions, p.occlusion).map { r, o in look[min(Int(r), look.count - 1)].0 * o }
        m.tags = p.regions.map { look[min(Int($0), look.count - 1)].1.rawValue }
        return m
    }
}

extension AvatarGeometry {
    /// How far the saddle is raised for this rider (modelled for 180 cm).
    public var saddleRise: Float { (scale - 1) * 1.055 }
}
