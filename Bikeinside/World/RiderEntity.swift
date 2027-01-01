import AppKit
import BikeinsideCore
import RealityKit
import simd

/// Animated cyclist in RealityKit: the Blender-built skinned body (`RiderModel`) on
/// the Blender-built bike (`BikeModel`). The riding style and every joint come from
/// `RiderPoser` (BikeinsideCore): seated on the hoods, out of the saddle in sprints
/// and on steep climbs with the bike rocking underneath, hands on the tops when
/// spinning uphill, tucked on the drops downhill, and the odd look over the shoulder.
/// Wheels spin with speed and the legs follow the pedals.
@MainActor
final class RiderEntity {
    let root = Entity()
    private var nameSign: Entity?
    private let frontWheel: ModelEntity
    private let rearWheel: ModelEntity
    private let crank: ModelEntity
    private let bikeBody = Entity()
    /// The Blender-built skinned body (nil only if the model resource is missing).
    private let body: SkinnedBody?
    private let geometry: AvatarGeometry
    private var frame = Int.random(in: 0..<12)
    /// Where the camera is; far riders re-skin less often.
    static var viewer: SIMD3<Float>?
    private var torso: ModelEntity?
    private var head: ModelEntity?
    private var legs: [(thigh: ModelEntity, shin: ModelEntity, knee: ModelEntity, foot: ModelEntity)] = []
    private var arms: [(upper: ModelEntity, fore: ModelEntity, elbow: ModelEntity, hand: ModelEntity)] = []
    private var poser: RiderPoser

    private var wheelAngle: Double = 0
    /// Current lean into the curve (radians, smoothed).
    private var lean: Double = 0
    private var yaw: Float = 0
    private var lastYaw: Float?
    private var yawRate: Double = 0

    /// Meshes shared between riders: the same for everyone, or per skin tone and socks.
    @MainActor
    final class SharedMeshes {
        let wheel: MeshResource
        let crank: MeshResource
        let shoe: MeshResource
        let hand: MeshResource
        /// Soft dark patch under each bike.
        let contact: ModelEntity
        struct Skin {
            let thigh: MeshResource, shin: MeshResource, knee: MeshResource, forearm: MeshResource, elbow: MeshResource
        }
        private var skins: [String: Skin] = [:]

        init(shadow: CustomMaterial) throws {
            contact = ModelEntity(mesh: try GroundShadows.contact().meshResource(twoSided: false), materials: [shadow])
            contact.components.set(DynamicLightShadowComponent(castsShadow: false))
            // wheels and cranks look the same whatever the kit
            let kit = RiderLook().colors(jerseyIndex: 0)
            wheel = try (BikeModel.shared?.mesh(.wheel, kit: kit) ?? AvatarMeshes.wheel()).meshResource()
            crank = try (BikeModel.shared?.mesh(.crank, kit: kit) ?? AvatarMeshes.crank()).meshResource()
            shoe = try AvatarMeshes.shoe().meshResource()
            hand = try AvatarMeshes.hand().meshResource()
        }

        func skin(_ kit: RiderLook.Colors) throws -> Skin {
            let key = "\(kit.skin)-\(kit.socks)"
            if let s = skins[key] { return s }
            let s = Skin(thigh: try AvatarMeshes.thigh(skin: kit.skin).meshResource(),
                         shin: try AvatarMeshes.shin(skin: kit.skin, socks: kit.socks).meshResource(),
                         knee: try AvatarMeshes.joint(radius: 0.054, color: kit.skin).meshResource(),
                         forearm: try AvatarMeshes.forearm(skin: kit.skin).meshResource(),
                         elbow: try AvatarMeshes.joint(radius: 0.039, color: kit.skin).meshResource())
            skins[key] = s
            return s
        }
    }

    convenience init(jersey: SIMD3<Double>, heightCm: Double, name: String?, shared: SharedMeshes, material: CustomMaterial) throws {
        let j = SIMD3<Float>(Float(jersey.x), Float(jersey.y), Float(jersey.z))
        try self.init(kit: AvatarMeshes.defaultKit(jersey: j), heightCm: heightCm, name: name, shared: shared, material: material)
    }

    init(kit: RiderLook.Colors, heightCm: Double, name: String?, shared: SharedMeshes, material: CustomMaterial) throws {
        let geometry = AvatarGeometry(heightCm: heightCm)
        self.geometry = geometry
        poser = RiderPoser(geometry: geometry, seed: UInt64.random(in: 1...UInt64.max))
        let mats: [RealityKit.Material] = [material]

        root.addChild(bikeBody)
        root.addChild(shared.contact.clone(recursive: false))
        if let model = BikeModel.shared {
            bikeBody.addChild(ModelEntity(mesh: try model.mesh(.frame, kit: kit).meshResource(), materials: mats))
            // the saddle is raised or lowered for the rider's height
            let saddle = ModelEntity(mesh: try model.mesh(.saddle, kit: kit).meshResource(), materials: mats)
            saddle.position = SIMD3(0, geometry.saddleRise, 0)
            bikeBody.addChild(saddle)
        } else {
            bikeBody.addChild(ModelEntity(mesh: try AvatarMeshes.bike(accent: kit.frame, decal: kit.secondary).meshResource(), materials: mats))
        }
        rearWheel = ModelEntity(mesh: shared.wheel, materials: mats)
        rearWheel.position = AvatarGeometry.rearAxle
        frontWheel = ModelEntity(mesh: shared.wheel, materials: mats)
        frontWheel.position = AvatarGeometry.frontAxle
        crank = ModelEntity(mesh: shared.crank, materials: mats)
        crank.position = AvatarGeometry.bottomBracket
        bikeBody.addChild(rearWheel)
        bikeBody.addChild(frontWheel)
        bikeBody.addChild(crank)
        if let model = RiderModel.shared {
            let b = try SkinnedBody(model: model, kit: kit, material: material)
            bikeBody.addChild(b.entity)
            body = b
        } else {
            body = nil
            let skin = try shared.skin(kit)
            let torso = ModelEntity(mesh: try AvatarMeshes.torso(kit: kit, geometry: geometry).meshResource(), materials: mats)
            let head = ModelEntity(mesh: try AvatarMeshes.head(kit: kit, geometry: geometry).meshResource(), materials: mats)
            bikeBody.addChild(torso)
            bikeBody.addChild(head)
            self.torso = torso
            self.head = head
            for side: Float in [-1, 1] {
                let thigh = ModelEntity(mesh: skin.thigh, materials: mats)
                let shin = ModelEntity(mesh: skin.shin, materials: mats)
                let knee = ModelEntity(mesh: skin.knee, materials: mats)
                let foot = ModelEntity(mesh: shared.shoe, materials: mats)
                for e in [thigh, shin, knee, foot] { bikeBody.addChild(e) }
                legs.append((thigh, shin, knee, foot))
                let upper = ModelEntity(mesh: try AvatarMeshes.upperArm(kit: kit, side: side).meshResource(), materials: mats)
                let fore = ModelEntity(mesh: skin.forearm, materials: mats)
                let elbow = ModelEntity(mesh: skin.elbow, materials: mats)
                let hand = ModelEntity(mesh: shared.hand, materials: mats)
                for e in [upper, fore, elbow, hand] { bikeBody.addChild(e) }
                arms.append((upper, fore, elbow, hand))
            }
        }

        if let name {
            let text = MeshResource.generateText(
                name, extrusionDepth: 0.002, font: .systemFont(ofSize: 0.16, weight: .bold),
                containerFrame: .zero, alignment: .center, lineBreakMode: .byTruncatingTail)
            let label = ModelEntity(mesh: text, materials: [UnlitMaterial(color: .white)])
            let b = text.bounds
            label.position = SIMD3(-b.center.x, 0, 0)
            let holder = Entity()
            holder.position = SIMD3(0.1, 2.0, 0)
            holder.addChild(label)
            root.addChild(holder)
            nameSign = holder
        }
        apply(poser.pose())
    }

    /// Places the rider on the road: position, heading (x/z) and grade.
    func place(at p: SIMD3<Float>, heading: SIMD2<Float>, grade: Float) {
        yaw = atan2(-heading.y, heading.x)
        root.transform = Transform(
            scale: .one,
            rotation: simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: atan(grade), axis: SIMD3(0, 0, 1))
                * simd_quatf(angle: Float(lean), axis: SIMD3(1, 0, 0)),
            translation: p)
    }

    /// Animates wheels, crank, body and limbs, and leans into curves.
    func animate(dt: Double, speed: Double, cadence: Double, power: Double, grade: Double = 0) {
        // yaw rate → lean angle (tan θ = v·ω / g), smoothed so it flows
        if dt > 0 {
            if let last = lastYaw {
                var d = Double(yaw - last)
                if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
                yawRate += (d / dt - yawRate) * Interp.damp(rate: 6, dt: dt)
            }
            lastYaw = yaw
            let target = -atan(speed * yawRate / 9.81)
            lean += (min(max(target, -0.4), 0.4) - lean) * Interp.damp(rate: 4, dt: dt)
        }
        wheelAngle -= speed / Double(AvatarGeometry.wheelRadius) * dt
        let wq = simd_quatf(angle: Float(wheelAngle), axis: SIMD3(0, 0, 1))
        frontWheel.orientation = wq
        rearWheel.orientation = wq
        // no cadence sensor but pedalling: assume a typical 80 rpm
        let rpm = cadence > 1 ? cadence : (power > 5 ? 80 : 0)
        poser.update(dt: dt, speed: speed, cadence: rpm, power: power, grade: grade)
        // the body is re-skinned every frame close to the camera, less often far away
        frame += 1
        var every = 1
        if let v = Self.viewer {
            let d = simd_distance(v, root.position(relativeTo: nil))
            every = d < 30 ? 1 : (d < 90 ? 2 : (d < 250 ? 4 : 8))
        }
        apply(poser.pose(), skin: frame % every == 0)
        faceViewer()
    }

    /// Turns the name towards the camera. Not with BillboardComponent: RealityKit now and then
    /// crashes in its own bookkeeping for it (BillboardManagerStateTracking, null pointer).
    private func faceViewer() {
        guard let nameSign, let v = Self.viewer else { return }
        let d = v - nameSign.position(relativeTo: nil), flat = simd_length(SIMD2(d.x, d.z))
        guard flat + abs(d.y) > 0.01 else { return }
        let world = simd_quatf(angle: atan2(d.x, d.z), axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -atan2(d.y, flat), axis: SIMD3(1, 0, 0))
        nameSign.orientation = root.orientation.inverse * world
    }

    private func apply(_ pose: RiderPose, skin: Bool = true) {
        bikeBody.orientation = simd_quatf(angle: pose.bikeRoll, axis: SIMD3(1, 0, 0))
        crank.orientation = simd_quatf(angle: Float(pose.crankAngle), axis: SIMD3(0, 0, 1))
        if let body {
            if skin { body.update(pose: pose, geometry: geometry) }
            return
        }
        torso?.transform = Transform(matrix: Self.matrix(pose.torso))
        head?.transform = Transform(matrix: Self.matrix(pose.head))
        for (i, l) in pose.legs.enumerated() where i < legs.count {
            orientLimb(legs[i].thigh, from: l.hip, to: l.knee)
            orientLimb(legs[i].shin, from: l.knee, to: l.ankle)
            legs[i].knee.position = l.knee
            legs[i].foot.transform = Transform(scale: .one, rotation: simd_quatf(angle: -l.footPitch, axis: SIMD3(0, 0, 1)), translation: l.ankle)
        }
        for (i, a) in pose.arms.enumerated() where i < arms.count {
            orientLimb(arms[i].upper, from: a.shoulder, to: a.elbow)
            orientLimb(arms[i].fore, from: a.elbow, to: a.hand)
            arms[i].elbow.position = a.elbow
            arms[i].hand.position = a.hand
        }
    }

    private static func matrix(_ r: Rigid) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4(r.x, 0), SIMD4(r.y, 0), SIMD4(r.z, 0), SIMD4(r.translation, 1)))
    }

    private func orientLimb(_ e: ModelEntity, from a: SIMD3<Float>, to b: SIMD3<Float>) {
        let d = b - a
        let len = simd_length(d)
        guard len > 1e-5 else { return }
        e.transform = Transform(
            scale: SIMD3(1, len, 1),
            rotation: simd_quatf(from: SIMD3(0, 1, 0), to: d / len),
            translation: a)
    }

    var isHidden: Bool {
        get { !root.isEnabled }
        set { root.isEnabled = !newValue }
    }
}

/// The skinned rider body on a LowLevelMesh, re-skinned on the CPU when posed.
@MainActor
final class SkinnedBody {
    let entity: ModelEntity
    private let mesh: LowLevelMesh
    private let model: RiderModel
    private let source: [UInt32]
    private let colors: [UInt32]
    private var positions: [SIMD3<Float>] = []
    private var normals: [SIMD3<Float>] = []
    private static let stride = 28

    init(model: RiderModel, kit: RiderLook.Colors, material: CustomMaterial) throws {
        self.model = model
        let dressed = model.dressed(kit: kit)
        source = dressed.source
        func byte(_ v: Float) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        colors = dressed.colors.indices.map { i in
            let c = dressed.colors[i] * dressed.shade[i]
            return byte(c.x) | byte(c.y) << 8 | byte(c.z) << 16 | UInt32(dressed.kinds[i]) << 24
        }
        var desc = LowLevelMesh.Descriptor()
        desc.vertexAttributes = [
            LowLevelMesh.Attribute(semantic: .position, format: .float3, offset: 0),
            LowLevelMesh.Attribute(semantic: .normal, format: .float3, offset: 12),
            LowLevelMesh.Attribute(semantic: .color, format: .uchar4Normalized, offset: 24),
        ]
        desc.vertexLayouts = [LowLevelMesh.Layout(bufferIndex: 0, bufferStride: Self.stride)]
        desc.vertexCapacity = dressed.vertexCount
        desc.indexCapacity = dressed.indices.count
        desc.indexType = .uint32
        mesh = try LowLevelMesh(descriptor: desc)
        let indices = dressed.indices
        mesh.withUnsafeMutableIndices { raw in
            indices.withUnsafeBytes { src in raw.copyMemory(from: src) }
        }
        // generous fixed bounds (rider on the bike, any pose) so culling never flickers
        mesh.parts.replaceAll([
            LowLevelMesh.Part(indexOffset: 0, indexCount: indices.count, topology: .triangle, materialIndex: 0,
                              bounds: BoundingBox(min: SIMD3(-0.9, -0.1, -0.7), max: SIMD3(1.0, 2.1, 0.7))),
        ])
        entity = ModelEntity(mesh: try MeshResource(from: mesh), materials: [material])
    }

    func update(pose: RiderPose, geometry: AvatarGeometry) {
        model.skin(bones: model.boneTransforms(pose: pose, geometry: geometry), positions: &positions, normals: &normals)
        let n = source.count
        positions.withUnsafeBufferPointer { P in
            normals.withUnsafeBufferPointer { N in
                source.withUnsafeBufferPointer { S in
                    colors.withUnsafeBufferPointer { C in
                        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
                            guard let base = raw.baseAddress else { return }
                            for i in 0..<n {
                                let o = i * Self.stride
                                let s = Int(S[i])
                                let p = P[s], q = N[s]
                                base.storeBytes(of: p.x, toByteOffset: o, as: Float.self)
                                base.storeBytes(of: p.y, toByteOffset: o + 4, as: Float.self)
                                base.storeBytes(of: p.z, toByteOffset: o + 8, as: Float.self)
                                base.storeBytes(of: q.x, toByteOffset: o + 12, as: Float.self)
                                base.storeBytes(of: q.y, toByteOffset: o + 16, as: Float.self)
                                base.storeBytes(of: q.z, toByteOffset: o + 20, as: Float.self)
                                base.storeBytes(of: C[i], toByteOffset: o + 24, as: UInt32.self)
                            }
                        }
                    }
                }
            }
        }
    }
}
