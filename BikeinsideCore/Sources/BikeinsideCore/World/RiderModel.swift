import Foundation

/// The rider built in Blender (scripts/blender/build_rider.py): an anatomical
/// human in cycling kit with helmet, glasses, shoes and pedals, bound to 14 bones. It is posed from the same
/// `RiderPose` joints as before and coloured per region from the rider's kit.
public final class RiderModel: Sendable {
    /// Parsed once; nil if the resource is missing (callers fall back to the part-built rider).
    public static let shared: RiderModel? = load()

    public enum Region: UInt8, Sendable {
        case jersey, shorts, skin, hair, helmet, lens, strap, sock, shoe, glove, sleeve, vent, frame, hem, sole, gripper, lip, logo
    }

    public enum Bone: Int, CaseIterable, Sendable {
        case torso, head, thighL, shinL, footL, thighR, shinR, footR, upperArmL, forearmL, handL, upperArmR, forearmR, handR
    }

    /// Joints of the pose the mesh was modelled in (left first, then right).
    public struct Bind: Sendable {
        public var legs: [(hip: Float3, knee: Float3, ankle: Float3, footPitch: Float)]
        public var arms: [(shoulder: Float3, elbow: Float3, hand: Float3)]
        public var hip: Float3, shoulder: Float3, neck: Float3
    }

    public let bind: Bind
    public let positions: [Float3]
    public let normals: [Float3]
    public let regions: [UInt8]
    /// Baked ambient occlusion per vertex (1 = open).
    public let occlusion: [Float]
    /// Up to four bones per vertex, weights summing to 1.
    public let joints: [SIMD4<UInt8>]
    public let weights: [SIMD4<Float>]
    public let indices: [UInt32]

    public var vertexCount: Int { positions.count }

    init(bind: Bind, positions: [Float3], normals: [Float3], regions: [UInt8], occlusion: [Float], joints: [SIMD4<UInt8>], weights: [SIMD4<Float>],
         indices: [UInt32]) {
        self.bind = bind
        self.positions = positions
        self.normals = normals
        self.regions = regions
        self.occlusion = occlusion
        self.joints = joints
        self.weights = weights
        self.indices = indices
    }

    static func load() -> RiderModel? {
        guard let url = Bundle.module.url(forResource: "rider", withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return nil }
        return parse([UInt8](data))
    }

    static func parse(_ b: [UInt8]) -> RiderModel? {
        var i = 0
        func u32() -> Int? {
            guard i + 4 <= b.count else { return nil }
            defer { i += 4 }
            return Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24
        }
        func f32() -> Float? { u32().map { Float(bitPattern: UInt32(truncatingIfNeeded: $0)) } }
        func v3() -> Float3? {
            guard let x = f32(), let y = f32(), let z = f32() else { return nil }
            return Float3(x, y, z)
        }
        guard b.count > 16, b[0] == 0x50, b[1] == 0x52, b[2] == 0x44, b[3] == 0x52 else { return nil }
        i = 4
        guard u32() == 2 else { return nil }
        var bind = Bind(legs: [], arms: [], hip: Float3(), shoulder: Float3(), neck: Float3())
        for _ in 0..<2 {
            guard let h = v3(), let k = v3(), let a = v3(), let p = f32() else { return nil }
            bind.legs.append((h, k, a, p))
        }
        for _ in 0..<2 {
            guard let s = v3(), let e = v3(), let h = v3() else { return nil }
            bind.arms.append((s, e, h))
        }
        guard let hip = v3(), let shoulder = v3(), let neck = v3(), let nv = u32(), let nt = u32(),
              nv < 200_000, nt < 400_000, i + nv * 36 + nt * 12 <= b.count else { return nil }
        bind.hip = hip
        bind.shoulder = shoulder
        bind.neck = neck
        var pos = [Float3](), nor = [Float3](), reg = [UInt8](), occ = [Float](), jnt = [SIMD4<UInt8>](), wgt = [SIMD4<Float>]()
        pos.reserveCapacity(nv); nor.reserveCapacity(nv); reg.reserveCapacity(nv); jnt.reserveCapacity(nv); wgt.reserveCapacity(nv)
        let boneCount = UInt8(Bone.allCases.count)
        for _ in 0..<nv {
            guard let p = v3(), let n = v3() else { return nil }
            let r = b[i]
            var j = SIMD4<UInt8>(b[i + 1], b[i + 2], b[i + 3], b[i + 4])
            var w = SIMD4<Float>(Float(b[i + 5]), Float(b[i + 6]), Float(b[i + 7]), Float(b[i + 8])) / 255
            occ.append(Float(b[i + 9]) / 255)
            i += 12
            for k in 0..<4 where j[k] >= boneCount { j[k] = 0; w[k] = 0 }
            let sum = w.sum()
            w = sum > 0 ? w / sum : SIMD4(1, 0, 0, 0)
            pos.append(p); nor.append(n); reg.append(r); jnt.append(j); wgt.append(w)
        }
        var idx = [UInt32]()
        idx.reserveCapacity(nt * 3)
        for _ in 0..<(nt * 3) {
            guard let v = u32(), v < nv else { return nil }
            idx.append(UInt32(v))
        }
        return RiderModel(bind: bind, positions: pos, normals: nor, regions: reg, occlusion: occ, joints: jnt, weights: wgt, indices: idx)
    }

    // MARK: colours

    /// The model dressed in one kit: faces are coloured whole (pattern edges are mesh
    /// edges in the model, so they stay crisp), with vertices split where colours meet.
    public struct Dressed: Sendable {
        /// Model vertex behind each output vertex.
        public let source: [UInt32]
        /// Flat colour of the face; multiply by `shade` for the baked occlusion.
        public let colors: [Float3]
        public let shade: [Float]
        /// `GearSurface` per vertex.
        public let kinds: [UInt8]
        public let indices: [UInt32]
        public var vertexCount: Int { source.count }
    }

    public func dressed(kit: RiderLook.Colors) -> Dressed {
        let spine = bind.shoulder - bind.hip
        let length = (spine * spine).sum().squareRoot()
        let t = spine / length
        let back = Mesh.normalize(Primitives.cross(Float3(0, 0, 1), t))
        // one wordmark colour that stands out against both kit colours
        let logo = GearSurface.contrast(to: [.hoops, .sash, .halves].contains(kit.pattern) ? [kit.jersey, kit.secondary] : [kit.jersey])
        let shoe = Float3(0.93, 0.93, 0.94), dark = Float3(0.07, 0.07, 0.08)
        func color(_ region: UInt8, _ p: Float3) -> Float3 {
            switch Region(rawValue: region) ?? .skin {
            case .jersey:
                let d = p - bind.hip
                let u = (d * t).sum() / length
                // angle around the spine: lat −1 left … 1 right, back −1 chest … 1 back
                let side = d.z, dorsal = (d * back).sum()
                let r = max((side * side + dorsal * dorsal).squareRoot(), 1e-4)
                if kit.pattern == .sash {
                    // the model's sash edges are planes: u ∓ 2.13·z = 0.55 ± 0.075
                    let du = u - 0.55 - min(max(side * 2.13 / 0.32, -1), 1) * (dorsal < 0 ? 0.32 : -0.32)
                    var k = kit
                    k.pattern = .plain
                    if abs(du) < 0.075 && u > 0.2 { k.jersey = kit.secondary }
                    return AvatarMeshes.kitColor(k, u: u, lat: side / r, back: dorsal / r)
                }
                return AvatarMeshes.kitColor(kit, u: u, lat: side / r, back: dorsal / r)
            case .sleeve:
                return kit.pattern == .halves && p.z < 0 ? kit.secondary : kit.jersey
            case .hem:
                let sleeve = kit.pattern == .halves && p.z < 0 ? kit.secondary : kit.jersey
                return kit.pattern == .plain ? sleeve * 0.6 : kit.secondary
            case .shorts: return AvatarMeshes.shorts + kit.jersey * 0.03
            case .gripper: return Float3(0.15, 0.15, 0.17)
            case .lip: return kit.skin * Float3(0.93, 0.80, 0.78)
            case .logo: return logo
            case .skin: return kit.skin
            case .hair: return kit.hair
            case .helmet: return kit.helmet
            case .vent: return Float3(0.05, 0.05, 0.06)
            case .lens: return Float3(0.05, 0.07, 0.11)
            case .frame: return AvatarMeshes.white
            case .strap: return dark
            case .sock: return kit.socks
            case .shoe: return shoe
            case .sole: return dark
            case .glove: return Float3(0.1, 0.1, 0.11)
            }
        }
        struct Key: Hashable { let v: UInt32; let c: Float3 }
        var map: [Key: UInt32] = [:]
        var source: [UInt32] = [], colors: [Float3] = [], shade: [Float] = [], kinds: [UInt8] = [], out: [UInt32] = []
        source.reserveCapacity(positions.count + positions.count / 8)
        out.reserveCapacity(indices.count)
        for f in 0..<(indices.count / 3) {
            let a = indices[3 * f], b = indices[3 * f + 1], c = indices[3 * f + 2]
            let centre = (positions[Int(a)] + positions[Int(b)] + positions[Int(c)]) / 3
            var col = color(regions[Int(a)], centre)
            // the thigh wordmarks are on black
            if regions[Int(a)] == Region.logo.rawValue, joints[Int(a)][0] != UInt8(Bone.torso.rawValue) { col = AvatarMeshes.white }
            let kind = GearSurface.of(Region(rawValue: regions[Int(a)]) ?? .skin).rawValue
            for v in [a, b, c] {
                let key = Key(v: v, c: col)
                if let i = map[key] {
                    out.append(i)
                } else {
                    let i = UInt32(source.count)
                    map[key] = i
                    source.append(v)
                    colors.append(col)
                    shade.append(occlusion[Int(v)])
                    kinds.append(kind)
                    out.append(i)
                }
            }
        }
        return Dressed(source: source, colors: colors, shade: shade, kinds: kinds, indices: out)
    }

    // MARK: posing

    /// Transform per bone (bind pose → pose, in the bike's frame). Limb bones stretch
    /// along their length so one body serves every height.
    public func boneTransforms(pose: RiderPose, geometry g: AvatarGeometry) -> [Rigid] {
        var out = [Rigid](repeating: .identity, count: Bone.allCases.count)
        // the upper body scales about the hip so it meets the pose's shoulders (built for 180 cm)
        let sc = g.scale
        let fit = Rigid(x: Float3(1, 0, 0), y: Float3(0, sc, 0), z: Float3(0, 0, sc), translation: g.hip - Float3(bind.hip.x, bind.hip.y * sc, 0))
        out[Bone.torso.rawValue] = pose.torso.compose(fit)
        out[Bone.head.rawValue] = pose.head.compose(fit)
        for (k, leg) in pose.legs.prefix(2).enumerated() {
            let b = bind.legs[k]
            let base = k == 0 ? Bone.thighL.rawValue : Bone.thighR.rawValue
            let n0 = Self.bendNormal(b.hip, b.knee, b.ankle, fallback: Float3(0, 0, 1))
            let n1 = Self.bendNormal(leg.hip, leg.knee, leg.ankle, fallback: n0)
            out[base] = Self.limb(from: (b.hip, b.knee, n0), to: (leg.hip, leg.knee, n1))
            out[base + 1] = Self.limb(from: (b.knee, b.ankle, n0), to: (leg.knee, leg.ankle, n1))
            let foot = Rigid.rotation(-(leg.footPitch - b.footPitch), axis: Float3(0, 0, 1))
            out[base + 2] = Rigid.translation(leg.ankle).compose(foot).compose(.translation(-b.ankle))
        }
        for (k, arm) in pose.arms.prefix(2).enumerated() {
            let b = bind.arms[k]
            let base = k == 0 ? Bone.upperArmL.rawValue : Bone.upperArmR.rawValue
            let n0 = Self.bendNormal(b.shoulder, b.elbow, b.hand, fallback: Float3(0, 0, 1))
            let n1 = Self.bendNormal(arm.shoulder, arm.elbow, arm.hand, fallback: n0)
            out[base] = Self.limb(from: (b.shoulder, b.elbow, n0), to: (arm.shoulder, arm.elbow, n1))
            out[base + 1] = Self.limb(from: (b.elbow, b.hand, n0), to: (arm.elbow, arm.hand, n1))
            // the hand keeps its grip on the bar whatever the forearm does
            let grip = Rigid.rotation(-arm.handPitch, axis: Float3(0, 0, 1))
            out[base + 2] = Rigid.translation(arm.hand).compose(grip).compose(.translation(-b.hand))
        }
        return out
    }

    static func bendNormal(_ a: Float3, _ b: Float3, _ c: Float3, fallback: Float3) -> Float3 {
        let n = Primitives.cross(b - a, c - b)
        let l = (n * n).sum().squareRoot()
        guard l > 1e-5 else { return fallback }
        return n / l
    }

    /// Maps the segment a0→b0 (with bend normal n0) onto a1→b1 (n1), stretching along it.
    static func limb(from s: (Float3, Float3, Float3), to e: (Float3, Float3, Float3), stretch: Bool = true) -> Rigid {
        func frame(_ a: Float3, _ b: Float3, _ n: Float3) -> (Float3, Float3, Float3, Float) {
            let d = b - a
            let len = max((d * d).sum().squareRoot(), 1e-5)
            let x = d / len
            var y = n - x * (n * x).sum()
            let yl = (y * y).sum().squareRoot()
            y = yl > 1e-5 ? y / yl : Mesh.normalize(Primitives.cross(x, abs(x.y) < 0.9 ? Float3(0, 1, 0) : Float3(1, 0, 0)))
            return (x, y, Primitives.cross(x, y), len)
        }
        let (x0, y0, z0, l0) = frame(s.0, s.1, s.2)
        let (x1, y1, z1, l1) = frame(e.0, e.1, e.2)
        let k = stretch ? l1 / l0 : 1
        // M = R1 · diag(k, 1, 1) · R0ᵀ ; columns are M applied to the unit axes
        func m(_ v: Float3) -> Float3 {
            let a = (v * x0).sum() * k, b = (v * y0).sum(), c = (v * z0).sum()
            return x1 * a + y1 * b + z1 * c
        }
        let r = Rigid(x: m(Float3(1, 0, 0)), y: m(Float3(0, 1, 0)), z: m(Float3(0, 0, 1)), translation: Float3())
        return Rigid(x: r.x, y: r.y, z: r.z, translation: e.0 - r.rotate(s.0))
    }

    /// Skins every vertex into `positions`/`normals` (resized as needed).
    public func skin(bones: [Rigid], positions out: inout [Float3], normals nout: inout [Float3]) {
        let n = positions.count
        if out.count != n { out = [Float3](repeating: Float3(), count: n) }
        if nout.count != n { nout = [Float3](repeating: Float3(), count: n) }
        positions.withUnsafeBufferPointer { P in
            normals.withUnsafeBufferPointer { N in
                joints.withUnsafeBufferPointer { J in
                    weights.withUnsafeBufferPointer { W in
                        bones.withUnsafeBufferPointer { M in
                            out.withUnsafeMutableBufferPointer { O in
                                nout.withUnsafeMutableBufferPointer { NO in
                                    for i in 0..<n {
                                        let j = J[i], w = W[i], p = P[i], q = N[i]
                                        var acc = Float3(), nacc = Float3()
                                        for k in 0..<4 {
                                            let wk = w[k]
                                            if wk <= 0 { continue }
                                            let m = M[Int(j[k])]
                                            let r = m.x * p.x + m.y * p.y + m.z * p.z
                                            acc += (r + m.translation) * wk
                                            nacc += (m.x * q.x + m.y * q.y + m.z * q.z) * wk
                                        }
                                        O[i] = acc
                                        let l = (nacc * nacc).sum()
                                        NO[i] = l > 0 ? nacc / l.squareRoot() : q
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// The posed rider as a plain mesh (previews and tests).
    public func mesh(pose: RiderPose, geometry: AvatarGeometry, dressed d: Dressed) -> Mesh {
        var p = [Float3](), n = [Float3]()
        skin(bones: boneTransforms(pose: pose, geometry: geometry), positions: &p, normals: &n)
        var m = Mesh()
        m.positions = d.source.map { p[Int($0)] }
        m.normals = d.source.map { n[Int($0)] }
        m.colors = zip(d.colors, d.shade).map { $0 * $1 }
        m.tags = d.kinds
        m.indices = d.indices
        return m
    }
}
