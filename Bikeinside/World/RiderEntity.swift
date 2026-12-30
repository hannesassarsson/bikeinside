import AppKit
import BikeinsideCore
import RealityKit
import simd

/// Animated cyclist in RealityKit. The riding style and every joint come from
/// `RiderPoser` (BikeinsideCore): seated on the hoods, out of the saddle in sprints
/// and on steep climbs with the bike rocking underneath, hands on the tops when
/// spinning uphill, tucked on the drops downhill, and the odd look over the shoulder.
/// Wheels spin with speed and the legs follow the pedals.
@MainActor
final class RiderEntity {
    let root = Entity()
    private let frontWheel: ModelEntity
    private let rearWheel: ModelEntity
    private let crank: ModelEntity
    private let bikeBody = Entity()
    private let torso: ModelEntity
    private let head: ModelEntity
    private var legs: [(thigh: ModelEntity, shin: ModelEntity, knee: ModelEntity, foot: ModelEntity)] = []
    private var arms: [(upper: ModelEntity, fore: ModelEntity, elbow: ModelEntity, hand: ModelEntity)] = []
    private var poser: RiderPoser

    private var wheelAngle: Double = 0
    /// Current lean into the curve (radians, smoothed).
    private var lean: Double = 0
    private var yaw: Float = 0
    private var lastYaw: Float?
    private var yawRate: Double = 0

    /// Shared meshes (identical for every rider).
    struct SharedMeshes {
        let wheel: MeshResource
        let crank: MeshResource
        let thigh: MeshResource
        let shin: MeshResource
        let knee: MeshResource
        let shoe: MeshResource
        let forearm: MeshResource
        let elbow: MeshResource
        let hand: MeshResource

        @MainActor
        init() throws {
            wheel = try AvatarMeshes.wheel().meshResource()
            crank = try AvatarMeshes.crank().meshResource()
            thigh = try AvatarMeshes.thigh().meshResource()
            shin = try AvatarMeshes.shin().meshResource()
            knee = try AvatarMeshes.joint(radius: 0.054, color: AvatarMeshes.skin).meshResource()
            shoe = try AvatarMeshes.shoe().meshResource()
            forearm = try AvatarMeshes.forearm().meshResource()
            elbow = try AvatarMeshes.joint(radius: 0.039, color: AvatarMeshes.skin).meshResource()
            hand = try AvatarMeshes.hand().meshResource()
        }
    }

    init(jersey: SIMD3<Double>, heightCm: Double, name: String?, shared: SharedMeshes, material: CustomMaterial) throws {
        let geometry = AvatarGeometry(heightCm: heightCm)
        poser = RiderPoser(geometry: geometry, seed: UInt64.random(in: 1...UInt64.max))
        let j = SIMD3<Float>(Float(jersey.x), Float(jersey.y), Float(jersey.z))
        let mats: [RealityKit.Material] = [material]

        root.addChild(bikeBody)
        let bike = ModelEntity(mesh: try AvatarMeshes.bike(accent: j).meshResource(), materials: mats)
        bikeBody.addChild(bike)
        torso = ModelEntity(mesh: try AvatarMeshes.torso(jersey: j, geometry: geometry).meshResource(), materials: mats)
        head = ModelEntity(mesh: try AvatarMeshes.head(jersey: j, geometry: geometry).meshResource(), materials: mats)
        bikeBody.addChild(torso)
        bikeBody.addChild(head)

        rearWheel = ModelEntity(mesh: shared.wheel, materials: mats)
        rearWheel.position = AvatarGeometry.rearAxle
        frontWheel = ModelEntity(mesh: shared.wheel, materials: mats)
        frontWheel.position = AvatarGeometry.frontAxle
        crank = ModelEntity(mesh: shared.crank, materials: mats)
        crank.position = AvatarGeometry.bottomBracket
        bikeBody.addChild(rearWheel)
        bikeBody.addChild(frontWheel)
        bikeBody.addChild(crank)

        let upperArm = try AvatarMeshes.upperArm(jersey: j).meshResource()
        for _ in 0..<2 {
            let thigh = ModelEntity(mesh: shared.thigh, materials: mats)
            let shin = ModelEntity(mesh: shared.shin, materials: mats)
            let knee = ModelEntity(mesh: shared.knee, materials: mats)
            let foot = ModelEntity(mesh: shared.shoe, materials: mats)
            for e in [thigh, shin, knee, foot] { bikeBody.addChild(e) }
            legs.append((thigh, shin, knee, foot))
            let upper = ModelEntity(mesh: upperArm, materials: mats)
            let fore = ModelEntity(mesh: shared.forearm, materials: mats)
            let elbow = ModelEntity(mesh: shared.elbow, materials: mats)
            let hand = ModelEntity(mesh: shared.hand, materials: mats)
            for e in [upper, fore, elbow, hand] { bikeBody.addChild(e) }
            arms.append((upper, fore, elbow, hand))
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
            holder.components.set(BillboardComponent())
            holder.addChild(label)
            root.addChild(holder)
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
        apply(poser.pose())
    }

    private func apply(_ pose: RiderPose) {
        bikeBody.orientation = simd_quatf(angle: pose.bikeRoll, axis: SIMD3(1, 0, 0))
        crank.orientation = simd_quatf(angle: Float(pose.crankAngle), axis: SIMD3(0, 0, 1))
        torso.transform = Transform(matrix: Self.matrix(pose.torso))
        head.transform = Transform(matrix: Self.matrix(pose.head))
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
