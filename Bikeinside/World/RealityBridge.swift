import BikeinsideCore
import Metal
import RealityKit
import simd

enum RenderError: LocalizedError {
    case noMetal
    case noShaders

    var errorDescription: String? {
        switch self {
        case .noMetal: return "Den här datorn saknar Metal-stöd."
        case .noShaders: return "Kunde inte ladda appens shaders."
        }
    }
}

extension Mesh {
    /// Uploads to a RealityKit mesh: position, normal and vertex colour (RGBA8).
    /// The alpha byte carries the surface tag (kind + wind sway) for the shaders.
    /// Foliage (meshes with UVs) also gets texture coordinates and both sides of every
    /// card, sharing vertices so front and back are lit alike.
    @MainActor
    func meshResource(twoSided: Bool = true) throws -> MeshResource {
        let n = positions.count
        let uvs = self.uvs
        let textured = uvs.count == n && n > 0
        let stride = textured ? 36 : 28
        var indices = self.indices
        if textured, twoSided {
            indices.reserveCapacity(indices.count * 2)
            for t in Swift.stride(from: 0, to: self.indices.count - 2, by: 3) {
                indices.append(self.indices[t])
                indices.append(self.indices[t + 2])
                indices.append(self.indices[t + 1])
            }
        }
        var desc = LowLevelMesh.Descriptor()
        desc.vertexAttributes = [
            LowLevelMesh.Attribute(semantic: .position, format: .float3, offset: 0),
            LowLevelMesh.Attribute(semantic: .normal, format: .float3, offset: 12),
            LowLevelMesh.Attribute(semantic: .color, format: .uchar4Normalized, offset: 24),
        ]
        if textured { desc.vertexAttributes.append(LowLevelMesh.Attribute(semantic: .uv0, format: .float2, offset: 28)) }
        desc.vertexLayouts = [LowLevelMesh.Layout(bufferIndex: 0, bufferStride: stride)]
        desc.vertexCapacity = n
        desc.indexCapacity = indices.count
        desc.indexType = .uint32
        let ll = try LowLevelMesh(descriptor: desc)
        let positions = self.positions, normals = self.normals, colors = self.colors, tags = self.tags
        ll.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            guard let base = raw.baseAddress else { return }
            func byte(_ v: Float) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
            for i in 0..<n {
                let o = i * stride
                let p = positions[i], q = normals[i], c = colors[i]
                base.storeBytes(of: p.x, toByteOffset: o, as: Float.self)
                base.storeBytes(of: p.y, toByteOffset: o + 4, as: Float.self)
                base.storeBytes(of: p.z, toByteOffset: o + 8, as: Float.self)
                base.storeBytes(of: q.x, toByteOffset: o + 12, as: Float.self)
                base.storeBytes(of: q.y, toByteOffset: o + 16, as: Float.self)
                base.storeBytes(of: q.z, toByteOffset: o + 20, as: Float.self)
                base.storeBytes(of: byte(c.x), toByteOffset: o + 24, as: UInt8.self)
                base.storeBytes(of: byte(c.y), toByteOffset: o + 25, as: UInt8.self)
                base.storeBytes(of: byte(c.z), toByteOffset: o + 26, as: UInt8.self)
                base.storeBytes(of: i < tags.count ? tags[i] : 0, toByteOffset: o + 27, as: UInt8.self)
                if textured {
                    base.storeBytes(of: uvs[i].x, toByteOffset: o + 28, as: Float.self)
                    base.storeBytes(of: uvs[i].y, toByteOffset: o + 32, as: Float.self)
                }
            }
        }
        ll.withUnsafeMutableIndices { raw in
            indices.withUnsafeBytes { src in raw.copyMemory(from: src) }
        }
        let b = bounds
        ll.parts.replaceAll([
            LowLevelMesh.Part(indexOffset: 0, indexCount: indices.count, topology: .triangle, materialIndex: 0,
                              bounds: BoundingBox(min: b.min, max: b.max)),
        ])
        return try MeshResource(from: ll)
    }
}

/// Materials built from the Metal surface shaders in WorldShaders.metal.
@MainActor
struct WorldMaterials {
    let ground: CustomMaterial
    let water: CustomMaterial
    /// Riders and bikes: the vertex alpha is a `GearSurface` (cloth, skin, paint, carbon, metal …).
    let gear: CustomMaterial
    /// Leaves, needles and grass cut out of the leaf atlas.
    let foliage: CustomMaterial
    /// Same shading with much lighter haze, for the distant mountain ring.
    let distant: CustomMaterial

    /// Shadows lying on the ground (see `GroundShadows`).
    let shadow: CustomMaterial
    /// The sun or moon with its glow; the custom value is the light's colour, w = 1 for the moon.
    let sunGlow: CustomMaterial
    /// Northern lights; the custom value's x is their strength.
    let aurora: CustomMaterial
    let fairy: CustomMaterial
    /// Set by the screenshot run only: draws the ground in strips with different shading.
    static var probing = false

    /// `wet` makes roads dark and glossy with puddles and the wind stronger (rain).
    init(fogColor: SIMD3<Float>, fogEnd end: Float, wet: Bool = false, sun: SIMD3<Float>? = nil) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw RenderError.noMetal }
        guard let library = device.makeDefaultLibrary() else { throw RenderError.noShaders }
        // whole metres of fog distance; the decimals say where the sun is (see `unbleached` in the shaders)
        var fogEnd = end.rounded(.down)
        if let s = sun.map({ simd_normalize($0) }) {
            var turn = atan2(s.z, s.x) / (2 * .pi)
            if turn < 0 { turn += 1 }
            let height = min(max(Int((asin(s.y) / 0.09).rounded()), 1), 7)
            fogEnd += Float(height * 256 + Int(turn * 256) % 256) / 2048
        }
        // The sign of the fog distance carries the wet flag (see WorldShaders.metal).
        let fog = SIMD4<Float>(fogColor.x, fogColor.y, fogColor.z, wet ? -fogEnd : fogEnd)
        let wind = CustomMaterial.GeometryModifier(named: "bikeinsideWind", in: library)
        var g = try CustomMaterial(surfaceShader: CustomMaterial.SurfaceShader(named: Self.probing ? "bikeinsideProbe" : "bikeinsideSurface", in: library),
                                   geometryModifier: wind, lightingModel: .lit)
        g.custom.value = fog
        ground = g
        var w = try CustomMaterial(surfaceShader: CustomMaterial.SurfaceShader(named: "bikeinsideWater", in: library), lightingModel: .lit)
        w.custom.value = fog
        water = w
        var r = try CustomMaterial(surfaceShader: CustomMaterial.SurfaceShader(named: "bikeinsideGear", in: library), lightingModel: .clearcoat)
        r.custom.value = fog
        gear = r
        var f = try CustomMaterial(surfaceShader: CustomMaterial.SurfaceShader(named: "bikeinsideFoliage", in: library),
                                   geometryModifier: CustomMaterial.GeometryModifier(named: "bikeinsideFoliageWind", in: library), lightingModel: .lit)
        f.custom.value = fog
        if let url = FoliageModel.atlasURL {
            let atlas = try TextureResource.load(contentsOf: url, withName: nil, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll))
            f.custom.texture = .init(atlas)
        }
        f.opacityThreshold = 0.5
        foliage = f
        var d = g
        d.custom.value = SIMD4<Float>(fogColor.x, fogColor.y, fogColor.z, max(fogEnd * 3.2, 9000)) // never wet
        distant = d
        var s = try CustomMaterial(surfaceShader: CustomMaterial.SurfaceShader(named: "bikeinsideShadow", in: library), lightingModel: .unlit)
        s.custom.value = fog
        s.blending = .transparent(opacity: .init(floatLiteral: 1))
        shadow = s
        var u = try CustomMaterial(surfaceShader: CustomMaterial.SurfaceShader(named: "bikeinsideSun", in: library), lightingModel: .unlit)
        u.blending = .transparent(opacity: .init(floatLiteral: 1))
        u.faceCulling = .none
        sunGlow = u
        var n = try CustomMaterial(surfaceShader: CustomMaterial.SurfaceShader(named: "bikeinsideAurora", in: library), lightingModel: .unlit)
        n.custom.value = SIMD4(1, 0, 0, 0)
        n.blending = .transparent(opacity: .init(floatLiteral: 1))
        n.faceCulling = .none
        aurora = n
        var e = try CustomMaterial(surfaceShader: CustomMaterial.SurfaceShader(named: "bikeinsideFairy", in: library), lightingModel: .unlit)
        e.custom.value = fog
        e.blending = .transparent(opacity: .init(floatLiteral: 1))
        fairy = e
    }
}
