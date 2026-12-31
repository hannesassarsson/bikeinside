import Foundation

/// Trees, bushes, ferns, grass and rocks built in Blender (scripts/blender/build_nature.py):
/// textured cards of modelled leaves and needles on real trunks, in three levels of detail.
public final class FoliageModel: Sendable {
    public static let shared: FoliageModel? = load()

    /// Leaf atlas for the foliage material: colour in the upper half, outline mask in the lower.
    public static var atlasURL: URL? { Bundle.module.url(forResource: "foliage", withExtension: "png") }

    let meshes: [String: Mesh]

    init(meshes: [String: Mesh]) { self.meshes = meshes }

    static func load() -> FoliageModel? {
        guard let url = Bundle.module.url(forResource: "nature", withExtension: "bin"), let data = try? Data(contentsOf: url) else { return nil }
        return parse([UInt8](data))
    }

    static func parse(_ b: [UInt8]) -> FoliageModel? {
        var i = 0
        func u16() -> Int? {
            guard i + 2 <= b.count else { return nil }
            defer { i += 2 }
            return Int(b[i]) | Int(b[i + 1]) << 8
        }
        func u32() -> UInt32? {
            guard let lo = u16(), let hi = u16() else { return nil }
            return UInt32(lo) | UInt32(hi) << 16
        }
        func f() -> Float? { u32().map { Float(bitPattern: $0) } }
        guard b.count > 12, Array(b[0..<4]) == Array("PNAT".utf8) else { return nil }
        i = 4
        guard u32() == 1, let n = u32(), n < 1000 else { return nil }
        var out: [String: Mesh] = [:]
        for _ in 0..<n {
            guard let len = u16(), i + len <= b.count else { return nil }
            let name = String(decoding: b[i..<(i + len)], as: UTF8.self)
            i += len
            guard let nv = u32().map({ Int($0) }), let nt = u32().map({ Int($0) }), nv < 65_536, nt < 100_000,
                  i + nv * 36 + nt * 6 <= b.count else { return nil }
            var m = Mesh()
            m.reserve(vertices: nv, indices: nt * 3)
            for _ in 0..<nv {
                guard let px = f(), let py = f(), let pz = f(), let nx = f(), let ny = f(), let nz = f(), let u = f(), let v = f() else { return nil }
                m.currentTag = b[i + 3] << 5
                m.addVertex(Float3(px, py, pz), normal: Float3(nx, ny, nz),
                            color: Float3(Float(b[i]), Float(b[i + 1]), Float(b[i + 2])) / 255)
                m.uvs.append(SIMD2(u, v))
                i += 4
            }
            for _ in 0..<(nt * 3) {
                guard let v = u16(), v < nv else { return nil }
                m.indices.append(UInt32(v))
            }
            m.currentTag = 0
            out[name] = m
        }
        return FoliageModel(meshes: out)
    }

    /// Prototypes whose name starts with `prefix`, in name order, swaying `sway` at the top.
    func all(_ prefix: String, sway: Float = 0) -> [Mesh] {
        meshes.filter { $0.key.hasPrefix(prefix) }.sorted { $0.key < $1.key }.map { _, m in
            guard sway > 0 else { return m }
            var s = m
            s.applySway(height: max(0.1, m.bounds.max.y), maxSway: sway)
            return s
        }
    }
}
