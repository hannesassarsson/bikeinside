import AppKit
import BikeinsideCore
import RealityKit
import simd

/// RealityKit scene for a ride: landscape, sky, riders, sun and camera.
@MainActor
final class WorldScene {
    let root = Entity()
    let camera = PerspectiveCamera()
    private let sun = DirectionalLight()
    private let sky: ModelEntity
    private let player: RiderEntity
    private var bots: [String: RiderEntity] = [:]
    /// Real people riding online, created on demand.
    private var remotes: [String: RiderEntity] = [:]
    private var sharedMeshes: RiderEntity.SharedMeshes?
    private var riderMaterial: CustomMaterial?
    private var iblEntity: Entity?
    private var ghost: RiderEntity?
    private var rainEntity: Entity?
    private let route: Route
    private let terrain: Terrain
    private let atmosphere: Atmosphere

    private var camPos = SIMD3<Float>(0, 5, 10)
    private var camTarget = SIMD3<Float>(0, 1, 0)
    private var hasCamera = false

    init(route: Route, geometry: WorldGeometry, rider: RiderProfile, bots botProfiles: [BotProfile], showNames: Bool,
         weather: WeatherChoice = .day, quality: WorldQuality = .high) throws {
        self.route = route
        terrain = geometry.terrain
        var atmo = Atmosphere.forTheme(route.theme).with(weather)
        atmo.fogEnd *= Float(quality.viewScale)
        atmosphere = atmo
        let materials = try WorldMaterials(fogColor: atmosphere.fogLinear, fogEnd: atmosphere.fogEnd, wet: atmosphere.rain)

        // Sky dome (unlit, follows the camera) + image-based ambient light from the same sky.
        let skyImage = atmosphere.skyImage(seed: route.seed)
        var skyMaterial = UnlitMaterial(color: atmosphere.horizonNSColor)
        skyMaterial.faceCulling = .front
        let skyEntity = ModelEntity(mesh: .generateSphere(radius: 1), materials: [skyMaterial])
        skyEntity.scale = SIMD3(repeating: 9000)
        sky = skyEntity
        root.addChild(skyEntity)

        var receivers: [Entity] = []
        let ibl = Entity()
        root.addChild(ibl)
        // Sky texture and image-based light are created asynchronously.
        if let skyImage {
            let sky = skyEntity, exponent = Atmosphere.forTheme(route.theme).ambientExponent
            Task { @MainActor in
                if let tex = try? await TextureResource(image: skyImage, options: .init(semantic: .color)) {
                    var m = UnlitMaterial()
                    m.color = .init(tint: .white, texture: .init(tex))
                    m.faceCulling = .front
                    sky.model?.materials = [m]
                }
                if let env = try? await EnvironmentResource(equirectangular: skyImage) {
                    ibl.components.set(ImageBasedLightComponent(source: .single(env), intensityExponent: exponent))
                }
            }
        }

        let world = root
        func add(_ mesh: Mesh, material: CustomMaterial, shadows: Bool) throws {
            guard !mesh.isEmpty else { return }
            let e = ModelEntity(mesh: try mesh.meshResource(), materials: [material])
            e.components.set(DynamicLightShadowComponent(castsShadow: shadows))
            world.addChild(e)
            receivers.append(e)
        }
        for c in geometry.terrainChunks { try add(c.mesh, material: materials.ground, shadows: false) }
        for c in geometry.sceneryChunks { try add(c.mesh, material: materials.ground, shadows: true) }
        try add(geometry.road, material: materials.ground, shadows: false)
        try add(geometry.arches, material: materials.ground, shadows: true)
        if let w = geometry.water { try add(w, material: materials.water, shadows: false) }
        try add(geometry.backdrop, material: materials.distant, shadows: false)
        try add(geometry.furniture, material: materials.ground, shadows: true)

        // Sun with shadows that follow the camera.
        sun.light = DirectionalLightComponent(color: atmosphere.sunColor, intensity: atmosphere.sunIntensity)
        if quality.shadows {
            sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: quality == .high ? 90 : 50, depthBias: 2)
        }
        sun.orientation = simd_quatf(from: SIMD3(0, 0, -1), to: simd_normalize(atmosphere.sunDirection))
        root.addChild(sun)

        camera.camera = PerspectiveCameraComponent(near: 0.1, far: 12000, fieldOfViewInDegrees: 62)
        root.addChild(camera)

        // Riders
        let shared = try RiderEntity.SharedMeshes()
        player = try RiderEntity(jersey: RiderProfile.jerseyPalette[rider.jerseyColorIndex], heightCm: rider.heightCm,
                                 name: nil, shared: shared, material: materials.ground)
        root.addChild(player.root)
        receivers.append(player.root)
        for b in botProfiles {
            let r = try RiderEntity(jersey: RiderProfile.jerseyPalette[b.jerseyColorIndex % RiderProfile.jerseyPalette.count],
                                    heightCm: b.heightCm, name: showNames ? b.name : nil, shared: shared, material: materials.ground)
            bots[b.id] = r
            root.addChild(r.root)
            receivers.append(r.root)
        }

        // Ambient light applies to every model that opts in.
        for e in receivers {
            e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl))
            for child in e.children { child.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl)) }
            for child in e.children.flatMap(\.children) { child.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl)) }
        }
        sharedMeshes = shared
        riderMaterial = materials.ground
        iblEntity = ibl

        if atmosphere.rain {
            // Streaks of rain in a box that follows the camera.
            var p = ParticleEmitterComponent()
            p.emitterShape = .box
            p.emitterShapeSize = SIMD3(24, 1, 24)
            p.birthLocation = .volume
            p.emissionDirection = SIMD3(0.05, -1, 0)
            p.speed = 14
            p.mainEmitter.birthRate = 16000
            p.mainEmitter.lifeSpan = 1.3
            p.mainEmitter.size = 0.03
            p.mainEmitter.stretchFactor = 22
            p.mainEmitter.color = .constant(.single(NSColor(calibratedWhite: 0.92, alpha: 0.75)))
            let e = Entity()
            e.components.set(p)
            root.addChild(e)
            rainEntity = e
        }
    }

    private func applyLighting(_ e: Entity) {
        guard let ibl = iblEntity else { return }
        e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl))
        for c in e.children {
            c.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl))
            for cc in c.children { cc.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl)) }
        }
    }

    private func updateGhost(_ engine: RideEngine, dt: Double) {
        guard let d = engine.ghostDistance else {
            ghost?.isHidden = true
            return
        }
        if ghost == nil, let shared = sharedMeshes, let mat = riderMaterial,
           let g = try? RiderEntity(jersey: SIMD3(0.85, 0.92, 1.0), heightCm: engine.config.rider.heightCm,
                                    name: "Spöke", shared: shared, material: mat) {
            g.root.components.set(OpacityComponent(opacity: 0.4))
            root.addChild(g.root)
            applyLighting(g.root)
            ghost = g
        }
        guard let ghost else { return }
        let near = abs(d - engine.distance) < 600
        ghost.isHidden = !near
        guard near else { return }
        let pose = roadPose(distance: d, lateral: -1.0)
        ghost.place(at: pose.position, heading: pose.heading, grade: pose.grade)
        ghost.animate(dt: dt, speed: engine.speed, cadence: 88, power: engine.power)
    }

    private func updateRemotes(_ riders: [RideEngine.Remote], dt: Double) {
        let ids = Set(riders.map(\.state.id))
        for (id, entity) in remotes where !ids.contains(id) {
            entity.root.removeFromParent()
            remotes[id] = nil
        }
        for r in riders {
            var avatar = remotes[r.state.id]
            if avatar == nil, let shared = sharedMeshes, let mat = riderMaterial,
               let made = try? RiderEntity(jersey: RiderProfile.jerseyPalette[r.state.jersey], heightCm: r.state.heightCm,
                                           name: r.state.name, shared: shared, material: mat) {
                root.addChild(made.root)
                applyLighting(made.root)
                remotes[r.state.id] = made
                avatar = made
            }
            guard let avatar else { continue }
            let pose = roadPose(distance: r.effectiveDistance, lateral: r.lateral)
            avatar.place(at: pose.position, heading: pose.heading, grade: pose.grade)
            avatar.animate(dt: dt, speed: r.state.speed, cadence: r.state.cadence ?? 85, power: r.state.power)
        }
    }

    private func roadPose(distance: Double, lateral: Double) -> (position: SIMD3<Float>, heading: SIMD2<Float>, grade: Float) {
        let s = route.sample(at: distance)
        let right = Vec3(-s.heading.y, 0, s.heading.x)
        let p = s.position + right * lateral + Vec3(0, 0.06, 0)
        return (SIMD3<Float>(Float(p.x), Float(p.y), Float(p.z)), SIMD2<Float>(Float(s.heading.x), Float(s.heading.y)), Float(s.grade))
    }

    func update(engine: RideEngine, dt: Double, cameraMode: CameraMode) {
        let me = roadPose(distance: engine.distance, lateral: engine.riderLateral)
        player.place(at: me.position, heading: me.heading, grade: me.grade)
        player.animate(dt: dt, speed: engine.speed, cadence: engine.cadence ?? 0, power: engine.power)

        for b in engine.bots {
            guard let avatar = bots[b.profile.id] else { continue }
            let near = abs(b.distance - engine.distance) < 1200
            avatar.isHidden = !near
            guard near else { continue }
            let pose = roadPose(distance: b.distance, lateral: b.lateral)
            avatar.place(at: pose.position, heading: pose.heading, grade: pose.grade)
            avatar.animate(dt: dt, speed: b.speed, cadence: 88, power: b.power)
        }

        updateRemotes(engine.remoteRiders, dt: dt)
        updateGhost(engine, dt: dt)

        updateCamera(rider: me.position, heading: me.heading, grade: me.grade, mode: cameraMode, dt: dt)
        player.isHidden = cameraMode == .firstPerson
        sky.position = camPos
        rainEntity?.position = camPos + SIMD3(0, 9, 0)
    }

    private func updateCamera(rider p: SIMD3<Float>, heading h: SIMD2<Float>, grade: Float, mode: CameraMode, dt: Double) {
        let fwd = simd_normalize(SIMD3<Float>(h.x, 0, h.y))
        let right = SIMD3<Float>(-fwd.z, 0, fwd.x)
        let up = SIMD3<Float>(0, 1, 0)
        var pos: SIMD3<Float>
        var target: SIMD3<Float>
        var rate: Double = 4
        switch mode {
        case .chase:
            // high enough that the rider sits low in frame and the road ahead is visible
            pos = p - fwd * 6.5 + up * 3.0
            target = p + fwd * 14 + up * 0.4
        case .close:
            pos = p - fwd * 3.2 + up * 1.7 + right * 0.9
            target = p + fwd * 6 + up * 0.9
        case .firstPerson:
            pos = p + fwd * 0.45 + up * 1.62
            target = p + fwd * 25 + up * (1.4 + grade * 25)
            rate = 12
        case .side:
            pos = p + right * 6 + up * 1.6 - fwd * 1
            target = p + up * 0.9 + fwd * 0.5
        case .drone:
            pos = p - fwd * 22 + up * 14 + right * 6
            target = p + fwd * 10
            rate = 2
        }
        if !hasCamera {
            camPos = pos
            camTarget = target
            hasCamera = true
        } else {
            let k = Float(Interp.damp(rate: rate, dt: dt))
            camPos += (pos - camPos) * k
            camTarget += (target - camTarget) * min(k * 1.5, 1)
        }
        let ground = Float(terrain.height(x: Double(camPos.x), z: Double(camPos.z)))
        camPos.y = max(camPos.y, ground + 0.6, p.y + 0.4)
        camera.look(at: camTarget, from: camPos, relativeTo: nil)
    }
}
