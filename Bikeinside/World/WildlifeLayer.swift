import BikeinsideCore
import RealityKit
import simd

/// Renders the world's wildlife, balloons, boats and roadside fans: one entity per
/// actor, with separate limb entities so wings flap, legs gallop and arms wave.
/// Poses come from `WildlifeActor.pose(at:)`; this class only places entities.
@MainActor
final class WildlifeLayer {
    private struct Limb {
        let pivot: Entity
        /// Joint x (left < 0), joint z (front > 0).
        let x: Float, z: Float
    }

    private struct Item {
        let actor: WildlifeActor
        let root: Entity
        let limbs: [Limb]
        /// How far from the camera it is still worth drawing.
        let range: Float
        /// When the crossing deer started running (seconds on the layer clock).
        var crossStart: Double?
    }

    private var items: [Item] = []
    private var clock = 0.0
    private let terrain: Terrain
    private let route: Route

    init(actors: [WildlifeActor], route: Route, terrain: Terrain, material: CustomMaterial, mist: CustomMaterial, parent: Entity,
         ibl: Entity) throws {
        self.route = route
        self.terrain = terrain
        var cache: [String: MeshResource] = [:]
        func res(_ key: String, _ make: () -> Mesh) throws -> MeshResource {
            if let r = cache[key] { return r }
            let r = try make().meshResource()
            cache[key] = r
            return r
        }
        func model(_ r: MeshResource, shadows: Bool) -> ModelEntity {
            let e = ModelEntity(mesh: r, materials: [material])
            e.components.set(DynamicLightShadowComponent(castsShadow: shadows))
            e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl))
            return e
        }

        for a in actors {
            let root = Entity()
            root.scale = SIMD3(repeating: a.scale)
            var limbs: [Limb] = []
            var range: Float = 1500
            switch a.kind {
            case .gull, .crow, .eagle:
                // birds are drawn a little larger than life so they read at a distance
                root.scale *= a.kind == .eagle ? 1.6 : 1.8
                root.addChild(model(try res("bird-\(a.kind)") { WildlifeMeshes.birdBody(a.kind) }, shadows: false))
                let wing = try res("wing-\(a.kind)") { WildlifeMeshes.wing(a.kind) }
                for x: Float in [-1, 1] {
                    let pivot = Entity()
                    pivot.position = SIMD3(x * 0.07 * (a.kind == .eagle ? 2 : 1), 0.02, 0)
                    let w = model(wing, shadows: false)
                    if x < 0 { w.scale = SIMD3(-1, 1, 1) } // mirrored: the left wing reaches out along −X
                    pivot.addChild(w)
                    root.addChild(pivot)
                    limbs.append(Limb(pivot: pivot, x: x, z: 0))
                }
                range = 1800
            case .deer, .moose, .crossingDeer:
                let kind: WildlifeActor.Kind = a.kind == .moose ? .moose : .deer
                root.addChild(model(try res("body-\(kind)") { WildlifeMeshes.quadrupedBody(kind) }, shadows: true))
                let leg = try res("leg-\(kind)") { WildlifeMeshes.leg(kind) }
                for j in WildlifeMeshes.legJoints(kind) {
                    let pivot = Entity()
                    pivot.position = j
                    pivot.addChild(model(leg, shadows: true))
                    root.addChild(pivot)
                    limbs.append(Limb(pivot: pivot, x: j.x, z: j.z))
                }
                range = 900
            case .hare:
                root.addChild(model(try res("hare") { WildlifeMeshes.hare() }, shadows: true))
                range = 450
            case .balloon:
                root.addChild(model(try res("balloon-\(a.variant)") { WildlifeMeshes.balloon(variant: a.variant) }, shadows: false))
                range = 9000
            case .fairy:
                let e = ModelEntity(mesh: try res("fairy-\(a.variant % 3)") { WildlifeMeshes.fairy(variant: a.variant % 3) }, materials: [mist])
                e.components.set(DynamicLightShadowComponent(castsShadow: false))
                root.addChild(e)
                range = 300
            case .sailboat:
                root.addChild(model(try res("boat-\(a.variant % 3)") { WildlifeMeshes.sailboat(variant: a.variant) }, shadows: false))
                range = 3000
            case .spectator:
                let v = a.variant
                root.addChild(model(try res("fan-\(v % 32)") { WildlifeMeshes.spectator(variant: v % 32) }, shadows: true))
                for (i, j) in WildlifeMeshes.shoulders.enumerated() {
                    let flag = i == 1 && v % 4 == 0
                    let arm = try res("arm-\(v % 32)-\(flag)") { WildlifeMeshes.arm(variant: v % 32, flag: flag) }
                    let pivot = Entity()
                    pivot.position = j
                    pivot.addChild(model(arm, shadows: false))
                    root.addChild(pivot)
                    limbs.append(Limb(pivot: pivot, x: j.x, z: 0))
                }
                range = 350
            }
            root.isEnabled = false
            parent.addChild(root)
            items.append(Item(actor: a, root: root, limbs: limbs, range: range))
        }
    }

    /// Moves everything on by `dt`. `riderDistance` triggers the crossing deer; `watch` notes what is seen.
    func update(dt: Double, riderDistance: Double, camera: SIMD3<Float>, forward: SIMD3<Float>, watch: inout SightingWatch) {
        clock += dt
        let ground: (Double, Double) -> Double = { [terrain] x, z in terrain.height(x: x, z: z) }
        let here = route.isLoop ? route.normalize(riderDistance) : riderDistance
        for i in items.indices {
            let a = items[i].actor
            let pose: WildlifePose
            if let c = a.crossing {
                // start running when the rider is ~80 m away, so it crosses ~40 m ahead
                let ahead = c.routeDistance - here
                if items[i].crossStart == nil, ahead > 60, ahead < 95 { items[i].crossStart = clock }
                if let s = items[i].crossStart {
                    pose = a.crossingPose(elapsed: clock - s, ground: ground)
                    if !pose.visible, clock - s > c.seconds { items[i].crossStart = nil } // ready for the next lap
                } else {
                    pose = a.crossingPose(elapsed: -1, ground: ground)
                }
            } else {
                pose = a.pose(at: clock, ground: ground)
            }
            let root = items[i].root
            let near = simd_distance_squared(pose.position, camera) < items[i].range * items[i].range
            root.isEnabled = pose.visible && near
            guard root.isEnabled else { continue }
            root.position = pose.position
            watch.look(at: a, position: pose.position, camera: camera, forward: forward, dt: dt)
            root.orientation = simd_quatf(angle: pose.yaw, axis: SIMD3(0, 1, 0))
                * simd_quatf(angle: pose.pitch, axis: SIMD3(1, 0, 0))
                * simd_quatf(angle: pose.roll, axis: SIMD3(0, 0, 1))
            animateLimbs(items[i], pose)
        }
    }

    private func animateLimbs(_ item: Item, _ p: WildlifePose) {
        switch item.actor.kind.limbs {
        case .none:
            break
        case .wings:
            // flap: up and down about the body axis; when gliding the wings sit slightly raised
            let beat = sin(p.limbPhase) * 0.75 * p.limbAmount + (1 - p.limbAmount) * 0.08
            for l in item.limbs {
                l.pivot.orientation = simd_quatf(angle: l.x > 0 ? beat : -beat, axis: SIMD3(0, 0, 1))
            }
        case .legs:
            // gallop: front and back pairs swing in opposition, left lagging the right a little
            for l in item.limbs {
                let lag: Float = l.x < 0 ? 0.35 : 0
                let pair: Float = l.z > 0 ? 0 : .pi
                let swing = sin(p.limbPhase + pair + lag) * 0.55 * p.limbAmount
                l.pivot.orientation = simd_quatf(angle: swing, axis: SIMD3(1, 0, 0))
            }
        case .arms:
            // some clap, some wave one arm, the rest have both in the air
            let v = item.actor.variant
            for l in item.limbs {
                let right = l.x > 0
                if v % 4 != 0, v % 3 == 1 {
                    let apart = 0.24 + 0.14 * sin(p.limbPhase * 1.6)
                    l.pivot.orientation = simd_quatf(angle: right ? -(0.36 - apart) : 0.36 - apart, axis: SIMD3(0, 1, 0))
                        * simd_quatf(angle: -1.45, axis: SIMD3(1, 0, 0))
                } else if !right, v % 4 == 0 || v % 3 == 2 {
                    l.pivot.orientation = simd_quatf(angle: -0.12, axis: SIMD3(0, 0, 1)) // hanging
                } else {
                    let up: Float = 2.5 + sin(p.limbPhase + (right ? 0 : 1.1)) * 0.35
                    l.pivot.orientation = simd_quatf(angle: right ? up : -up, axis: SIMD3(0, 0, 1))
                }
            }
        }
    }
}
