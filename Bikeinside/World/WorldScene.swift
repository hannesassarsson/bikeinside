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
    /// Spray thrown up by the rear wheel on wet roads.
    private var sprayEntity: Entity?
    /// Sun or moon disc (with glow), kept far away in the sun's direction.
    private var sunDisc: Entity?
    private var skyAngle: Float = 0
    /// Spinning wind-turbine rotors (entity, facing yaw, current angle).
    private var rotorEntities: [(entity: Entity, yaw: Float, angle: Float)] = []
    private var confetti: Entity?
    /// Birds, animals, balloons, boats and roadside fans.
    private var wildlife: WildlifeLayer?
    /// Where on the route the Pedly balloon is best seen, on the rides it is out.
    private(set) var balloonSeenFrom: Double?
    private var balloonCount = 0
    private(set) var fairiesSeenFrom: Double?
    private var landmarks: [Landmark] = []
    private var aurora: Entity?
    /// Keeps track of what the rider has seen, for the collection book.
    private var watch = SightingWatch()
    var sightings: Set<Sighting> { watch.seen }
    func landmark(_ kind: Landmark.Kind) -> Landmark? { landmarks.first { $0.kind == kind } }
    private let route: Route
    private let terrain: Terrain
    private let atmosphere: Atmosphere

    private var camPos = SIMD3<Float>(0, 5, 10)
    private var camTarget = SIMD3<Float>(0, 1, 0)
    private var hasCamera = false
    /// Seconds since the first frame; the camera swoops in from above at the start.
    private var introClock = 0.0
    /// Camera's own (lagging) heading, so it swings round curves instead of snapping.
    private var camHeading = SIMD2<Float>(1, 0)
    private var camRoll: Float = 0
    private var camFOV: Float = 62
    private var lastHeading: SIMD2<Float>?
    private var turnRate: Float = 0
    private var bobPhase = 0.0
    /// Speed smoothed for the camera so stopping or a power glitch never jolts it.
    private var camSpeed = 0.0

    init(route: Route, geometry: WorldGeometry, rider: RiderProfile, look: RiderLook = RiderLook(), bots botProfiles: [BotProfile], showNames: Bool,
         weather: WeatherChoice = .day, quality: WorldQuality = .high) throws {
        self.route = route
        terrain = geometry.terrain
        var atmo = Atmosphere.forTheme(route.theme).with(weather).with(geometry.season).with(sunTowards: SunPath.direction(for: route))
        atmo.fogEnd *= Float(quality.viewScale)
        atmosphere = atmo
        let materials = try WorldMaterials(fogColor: atmosphere.fogLinear, fogEnd: atmosphere.fogEnd, wet: atmosphere.rain,
                                           sun: atmosphere.showsSun && !atmosphere.isNight ? -atmosphere.sunDirection : nil)

        // Sky dome (unlit, follows the camera) + image-based ambient light from the same sky.
        // Night skies get a sharper texture so stars are points, not blobs.
        let skyImage = atmosphere.skyImage(seed: route.seed, width: atmosphere.isNight ? 2048 : 1024)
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
            // the ground, not more sky, lights things from below
            let lightImage = atmosphere.skyImage(seed: route.seed, width: 512, ground: atmosphere.groundLight(geometry.season)) ?? skyImage
            let sky = skyEntity, exponent = Atmosphere.forTheme(route.theme).ambientExponent + atmosphere.ambientBoost
            Task { @MainActor in
                if let tex = try? await TextureResource(image: skyImage, options: .init(semantic: .color)) {
                    var m = UnlitMaterial()
                    m.color = .init(tint: .white, texture: .init(tex))
                    m.faceCulling = .front
                    sky.model?.materials = [m]
                }
                // now and then this fails the first time, and the world would lose the light from its sky
                for attempt in 1...4 {
                    do {
                        let env = try await EnvironmentResource(equirectangular: lightImage)
                        ibl.components.set(ImageBasedLightComponent(source: .single(env), intensityExponent: exponent))
                        break
                    } catch {
                        print("[world] sky light failed (\(attempt)): \(error)")
                        try? await Task.sleep(for: .seconds(1))
                    }
                }
            }
        }

        let world = root
        func add(_ mesh: Mesh, material: CustomMaterial, shadows: Bool, twoSided: Bool = true) throws {
            guard !mesh.isEmpty else { return }
            let e = ModelEntity(mesh: try mesh.meshResource(twoSided: twoSided), materials: [material])
            e.components.set(DynamicLightShadowComponent(castsShadow: shadows))
            world.addChild(e)
            receivers.append(e)
        }
        for c in geometry.terrainChunks { try add(c.mesh, material: materials.ground, shadows: false) }
        for c in geometry.sceneryChunks { try add(c.mesh, material: materials.ground, shadows: true) }
        for c in geometry.foliageChunks { try add(c.mesh, material: materials.foliage, shadows: true) }
        try add(geometry.road, material: materials.ground, shadows: false, twoSided: false)
        if !geometry.cuttings.isEmpty { try add(geometry.cuttings, material: materials.ground, shadows: true) }
        try add(geometry.arches, material: materials.ground, shadows: true)
        if let w = geometry.water {
            // Frozen lakes are matte ice, not glittering water.
            try add(w, material: geometry.season.hasIce ? materials.ground : materials.water, shadows: false)
        }
        try add(geometry.backdrop, material: materials.distant, shadows: false)
        try add(geometry.furniture, material: materials.ground, shadows: true)

        // Wind-turbine rotors are separate so they can turn.
        if !geometry.rotors.isEmpty {
            let rotorMesh = try LandmarkMeshes.rotor().meshResource()
            for r in geometry.rotors {
                let e = ModelEntity(mesh: rotorMesh, materials: [materials.ground])
                e.position = r.hub
                e.orientation = simd_quatf(angle: r.yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: r.phase, axis: SIMD3(0, 0, 1))
                world.addChild(e)
                receivers.append(e)
                rotorEntities.append((e, r.yaw, r.phase))
            }
        }

        // Sun with shadows that follow the camera. The shadow map only reaches so far before it
        // gets blurry; beyond that trees and houses have soft shadows lying on the ground.
        let liveShadows: Float = quality == .high ? 75 : 50
        if quality.shadows, atmosphere.showsSun {
            let strips = GroundShadows.build(casters: geometry.casters, terrain: geometry.terrain, route: route, sun: atmosphere.sunDirection,
                                             strength: atmosphere.isNight ? 0.28 : 0.5, liveDistance: liveShadows)
            for m in strips {
                let e = ModelEntity(mesh: try m.meshResource(twoSided: false), materials: [materials.shadow])
                e.components.set(DynamicLightShadowComponent(castsShadow: false))
                root.addChild(e)
            }
        }
        sun.light = DirectionalLightComponent(color: atmosphere.sunColor, intensity: atmosphere.sunIntensity)
        if quality.shadows {
            sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: liveShadows, depthBias: 2)
        }
        sun.orientation = simd_quatf(from: SIMD3(0, 0, -1), to: simd_normalize(atmosphere.sunDirection))
        root.addChild(sun)

        camera.camera = PerspectiveCameraComponent(near: 0.1, far: 12000, fieldOfViewInDegrees: 62)
        root.addChild(camera)

        // Riders
        let shared = try RiderEntity.SharedMeshes(shadow: materials.shadow)
        player = try RiderEntity(kit: look.colors(jerseyIndex: rider.jerseyColorIndex), heightCm: rider.heightCm,
                                 name: nil, shared: shared, material: materials.gear)
        root.addChild(player.root)
        receivers.append(player.root)
        if atmosphere.isNight || atmosphere.rain || atmosphere.snow {
            // Bike light: a spot on the road ahead (local +X is forward).
            let lamp = Entity()
            lamp.components.set(SpotLightComponent(color: NSColor(calibratedRed: 1, green: 0.95, blue: 0.85, alpha: 1),
                                                   intensity: atmosphere.isNight ? 60_000 : 15_000,
                                                   innerAngleInDegrees: 22, outerAngleInDegrees: 48, attenuationRadius: 45))
            lamp.position = SIMD3(0.62, 1.0, 0)
            lamp.orientation = simd_quatf(from: SIMD3(0, 0, -1), to: simd_normalize(SIMD3(1, -0.18, 0)))
            player.root.addChild(lamp)
        }
        for b in botProfiles {
            let jersey = b.jerseyColorIndex % RiderProfile.jerseyPalette.count
            let r = try RiderEntity(kit: RiderLook.random(seed: RiderLook.seed(b.id + b.name), jerseyIndex: jersey).colors(jerseyIndex: jersey),
                                    heightCm: b.heightCm, name: showNames ? b.name : nil, shared: shared, material: materials.gear)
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
        riderMaterial = materials.gear
        iblEntity = ibl

        // Life in the world: birds and balloons only by day, boats and balloons only when it's calm.
        let calm = !(atmosphere.rain || atmosphere.snow) && weather != .fog
        var actors = Wildlife.plan(route: route, terrain: geometry.terrain, season: geometry.season,
                                   daylight: !atmosphere.isNight, calm: calm)
        // with a bit of luck the Pedly balloon is out (always in CI's screenshots)
        let shooting = ProcessInfo.processInfo.environment["BIKEINSIDE_SCREENSHOTS"] != nil
        if calm, !atmosphere.isNight,
           let b = Wildlife.pedlyBalloons(route: route, terrain: geometry.terrain, luck: shooting ? 0.04 : Double.random(in: 0..<1)) {
            actors += b.actors
            balloonSeenFrom = b.seenFrom
            balloonCount = b.actors.count
        }
        // fairies dance in the mist, and people round the midsummer pole
        if weather == .fog, let f = Wildlife.fairies(route: route, terrain: geometry.terrain) {
            actors += f.actors
            fairiesSeenFrom = f.seenFrom
        }
        landmarks = geometry.landmarks
        if calm, let pole = landmarks.first(where: { $0.kind == .maypole }) {
            actors += Wildlife.midsummerDancers(around: pole, terrain: geometry.terrain)
        }
        wildlife = try WildlifeLayer(actors: actors, route: route, terrain: geometry.terrain, material: materials.ground, mist: materials.fairy,
                                     parent: root, ibl: ibl)

        if atmosphere.showsSun {
            let disc = try Self.makeSunDisc(color: atmosphere.sunColor, moon: atmosphere.isNight, material: materials.sunGlow)
            root.addChild(disc)
            sunDisc = disc
        }
        if atmosphere.isNight, calm, shooting ? geometry.season != .summer : Double.random(in: 0..<1) < Sighting.auroraChance(geometry.season) {
            let e = ModelEntity(mesh: try Self.auroraRing().meshResource(twoSided: false), materials: [materials.aurora])
            e.components.set(DynamicLightShadowComponent(castsShadow: false))
            root.addChild(e)
            aurora = e
        }

        if atmosphere.snow {
            // Snowflakes drifting down around the camera.
            var p = ParticleEmitterComponent()
            p.emitterShape = .box
            p.emitterShapeSize = SIMD3(30, 1, 30)
            p.birthLocation = .volume
            p.emissionDirection = SIMD3(0.15, -1, 0.05)
            p.speed = 1.6
            p.speedVariation = 0.6
            p.mainEmitter.birthRate = 2600
            p.mainEmitter.lifeSpan = 7
            p.mainEmitter.size = 0.045
            p.mainEmitter.sizeVariation = 0.02
            p.mainEmitter.color = .constant(.single(NSColor(calibratedWhite: 1, alpha: 0.9)))
            p.mainEmitter.noiseStrength = 0.4
            p.mainEmitter.noiseScale = 1.5
            let e = Entity()
            e.components.set(p)
            root.addChild(e)
            rainEntity = e
        }

        if atmosphere.rain {
            // Spray from the rear wheel (local +Z = backwards, see update()).
            var s = ParticleEmitterComponent()
            s.emitterShape = .point
            s.emissionDirection = SIMD3(0, 0.55, 1)
            s.speed = 2.6
            s.speedVariation = 1.0
            s.mainEmitter.birthRate = 900
            s.mainEmitter.lifeSpan = 0.45
            s.mainEmitter.spreadingAngle = 0.35
            s.mainEmitter.size = 0.012
            s.mainEmitter.stretchFactor = 4
            s.mainEmitter.acceleration = SIMD3(0, -9.8, 0)
            s.mainEmitter.color = .constant(.single(NSColor(calibratedWhite: 0.85, alpha: 0.55)))
            let spray = Entity()
            spray.components.set(s)
            root.addChild(spray)
            sprayEntity = spray
        }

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

    /// Confetti burst over the rider (summit, finish).
    func celebrate(colors: [NSColor] = [NSColor(calibratedRed: 1, green: 0.56, blue: 0.18, alpha: 1),
                                        NSColor(calibratedRed: 0.25, green: 0.7, blue: 1, alpha: 1), .white]) {
        confetti?.removeFromParent()
        var p = ParticleEmitterComponent()
        p.emitterShape = .sphere
        p.emitterShapeSize = SIMD3(repeating: 0.6)
        p.emissionDirection = SIMD3(0, 1, 0)
        p.speed = 5
        p.speedVariation = 2.5
        p.mainEmitter.spreadingAngle = 1.1
        p.mainEmitter.birthRate = 900
        p.mainEmitter.lifeSpan = 2.4
        p.mainEmitter.size = 0.07
        p.mainEmitter.sizeVariation = 0.03
        p.mainEmitter.acceleration = SIMD3(0, -6, 0)
        p.mainEmitter.angularSpeed = 6
        p.mainEmitter.color = .evolving(start: .random(a: colors[0], b: colors[1 % colors.count]),
                                        end: .single(colors[2 % colors.count].withAlphaComponent(0)))
        p.timing = .once(warmUp: 0, emit: .init(duration: 0.35))
        let e = Entity()
        e.components.set(p)
        e.position = player.root.position + SIMD3(0, 2.2, 0)
        root.addChild(e)
        confetti = e
    }

    /// One card with the disc and its glow, drawn by the `bikeinsideSun` shader. The disc is
    /// 5 % of the card's width; the real sun is smaller, but looks bigger than it is.
    /// A band round the sky, from low over the horizon to high up.
    private static func auroraRing() -> Mesh {
        var m = Mesh()
        let around = 96, up = 10, radius: Float = 8000
        for j in 0...up {
            let v = Float(j) / Float(up), e = (3 + 57 * v) * .pi / 180
            for i in 0...around {
                let u = Float(i) / Float(around), a = u * 2 * .pi
                m.addVertex(SIMD3(cos(a) * cos(e), sin(e), sin(a) * cos(e)) * radius, normal: SIMD3(0, 1, 0), color: SIMD3(1, 1, 1))
                m.uvs.append(SIMD2(u, v))
            }
        }
        let w = UInt32(around + 1)
        for j in 0..<UInt32(up) {
            for i in 0..<UInt32(around) {
                let a = j * w + i
                m.indices.append(contentsOf: [a, a + 1, a + w + 1, a, a + w + 1, a + w])
            }
        }
        return m
    }

    private static func makeSunDisc(color: NSColor, moon: Bool, material: CustomMaterial) throws -> Entity {
        let c = color.usingColorSpace(.sRGB) ?? color
        func linear(_ v: CGFloat) -> Float { Float(pow(Double(v), 2.2)) }
        var m = material
        m.custom.value = SIMD4(linear(c.redComponent), linear(c.greenComponent), linear(c.blueComponent), moon ? 1 : 0)
        let half: Float = moon ? 3000 : 3600
        var card = Mesh()
        for (x, y) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
            card.addVertex(SIMD3(x * half, y * half, 0), normal: SIMD3(0, 0, 1), color: SIMD3(1, 1, 1))
            card.uvs.append(SIMD2(x * 0.5 + 0.5, y * 0.5 + 0.5))
        }
        card.indices = [0, 1, 2, 0, 2, 3]
        let e = ModelEntity(mesh: try card.meshResource(twoSided: false), materials: [m])
        e.components.set(DynamicLightShadowComponent(castsShadow: false))
        return e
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
        ghost.animate(dt: dt, speed: engine.speed, cadence: 88, power: engine.power, grade: Double(pose.grade))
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
               let made = try? RiderEntity(kit: (r.state.look ?? RiderLook.random(seed: RiderLook.seed(r.state.id), jerseyIndex: r.state.jersey))
                                                .colors(jerseyIndex: r.state.jersey), heightCm: r.state.heightCm,
                                           name: r.state.name, shared: shared, material: mat) {
                root.addChild(made.root)
                applyLighting(made.root)
                remotes[r.state.id] = made
                avatar = made
            }
            guard let avatar else { continue }
            let pose = roadPose(distance: r.effectiveDistance, lateral: r.lateral)
            avatar.place(at: pose.position, heading: pose.heading, grade: pose.grade)
            avatar.animate(dt: dt, speed: r.state.speed, cadence: r.state.cadence ?? 85, power: r.state.power, grade: Double(pose.grade))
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
        player.animate(dt: dt, speed: engine.speed, cadence: engine.cadence ?? 0, power: engine.power, grade: Double(me.grade))

        for b in engine.bots {
            guard let avatar = bots[b.profile.id] else { continue }
            let near = abs(b.distance - engine.distance) < 1200
            avatar.isHidden = !near
            guard near else { continue }
            let pose = roadPose(distance: b.distance, lateral: b.lateral)
            avatar.place(at: pose.position, heading: pose.heading, grade: pose.grade)
            avatar.animate(dt: dt, speed: b.speed, cadence: 88, power: b.power, grade: Double(pose.grade))
        }

        updateRemotes(engine.remoteRiders, dt: dt)
        updateGhost(engine, dt: dt)

        camSpeed += (engine.speed - camSpeed) * Interp.damp(rate: 1.2, dt: dt)
        let ahead = roadPose(distance: engine.distance + 16 + camSpeed * 0.8, lateral: engine.riderLateral * 0.5)
        updateCamera(rider: me.position, heading: me.heading, grade: me.grade, ahead: ahead.position, speed: camSpeed,
                     cadence: engine.cadence ?? 0, power: engine.power, mode: cameraMode, dt: dt)
        player.isHidden = cameraMode == .firstPerson
        sky.position = camPos
        aurora?.position = camPos
        // what the rider can see from here
        let forward = simd_normalize(camTarget - camPos)
        wildlife?.update(dt: dt, riderDistance: engine.distance, camera: camPos, forward: forward, watch: &watch)
        for l in landmarks { watch.look(at: l, camera: camPos, forward: forward, dt: dt) }
        if aurora != nil { watch.glimpse(.aurora, dt: dt, needed: 25) }
        if balloonCount > 1, watch.seen.contains(.balloon) { watch.glimpse(.balloons, dt: dt) }
        // turbines turn at ~14 rpm, a bit faster in wet (windy) weather
        let spin = Float(dt) * (atmosphere.rain || atmosphere.snow ? 2.1 : 1.45)
        for i in rotorEntities.indices {
            rotorEntities[i].angle -= spin
            rotorEntities[i].entity.orientation = simd_quatf(angle: rotorEntities[i].yaw, axis: SIMD3(0, 1, 0))
                * simd_quatf(angle: rotorEntities[i].angle, axis: SIMD3(0, 0, 1))
        }
        // clouds drift slowly across the sky
        skyAngle += Float(dt) * 0.0025
        sky.orientation = simd_quatf(angle: skyAngle, axis: SIMD3(0, 1, 0))
        if let sunDisc {
            let to = atmosphere.discDirection
            sunDisc.position = camPos + to * 7000
            sunDisc.look(at: camPos, from: sunDisc.position, relativeTo: nil)
        }
        rainEntity?.position = camPos + SIMD3(0, 9, 0)
        if let spray = sprayEntity {
            let fwd = simd_normalize(SIMD3<Float>(me.heading.x, 0, me.heading.y))
            spray.position = me.position - fwd * 0.55 + SIMD3(0, 0.12, 0)
            spray.orientation = simd_quatf(from: SIMD3(0, 0, 1), to: -fwd)
            spray.isEnabled = engine.speed > 2.5 && cameraMode != .firstPerson
        }
    }

    private func updateCamera(rider p: SIMD3<Float>, heading h: SIMD2<Float>, grade: Float, ahead: SIMD3<Float>, speed: Double,
                              cadence: Double, power: Double, mode: CameraMode, dt: Double) {
        let fdt = Float(dt)
        // Turn rate of the road under the rider (rad/s) drives roll and look-ahead.
        if let last = lastHeading, dt > 0 {
            let cross = last.x * h.y - last.y * h.x
            let rate = asin(max(-1, min(1, cross))) / fdt
            turnRate += (rate - turnRate) * Float(Interp.damp(rate: 5, dt: dt))
        }
        lastHeading = h
        // The camera's heading trails the rider's, so curves feel like a swing, not a cut.
        let headingRate: Double = mode == .firstPerson ? 10 : (mode == .drone ? 1.5 : 3.2)
        if !hasCamera { camHeading = h }
        camHeading = simd_normalize(camHeading + (h - camHeading) * Float(Interp.damp(rate: headingRate, dt: dt)))

        let fwd = simd_normalize(SIMD3<Float>(camHeading.x, 0, camHeading.y))
        let right = SIMD3<Float>(-fwd.z, 0, fwd.x)
        let up = SIMD3<Float>(0, 1, 0)
        let v = Float(speed)
        let fast = min(max((v - 7) / 9, 0), 1) // 0 at 25 km/h … 1 at ~58 km/h
        let lookAhead = ahead + up * 0.6
        var pos: SIMD3<Float>
        var target: SIMD3<Float>
        var rate: Double = 4
        switch mode {
        case .chase:
            // pulls back and down a touch with speed, looks where the road goes
            let back: Float = 6.5 + fast * 1.5, height: Float = 3.0 - fast * 0.5
            pos = p - fwd * back + up * height
            let straight: SIMD3<Float> = p + fwd * 14 + up * 0.4
            target = simd_mix(straight, lookAhead, SIMD3<Float>(repeating: 0.55))
        case .close:
            pos = p - fwd * (3.2 + fast * 0.6) + up * 1.7 + right * 0.9
            let straight: SIMD3<Float> = p + fwd * 6 + up * 0.9
            target = simd_mix(straight, lookAhead, SIMD3<Float>(repeating: 0.35))
        case .firstPerson:
            pos = p + simd_normalize(SIMD3<Float>(h.x, 0, h.y)) * 0.45 + up * 1.62
            let eye: Float = 1.4 + grade * 25
            let straight: SIMD3<Float> = p + fwd * 25 + up * eye
            let road: SIMD3<Float> = lookAhead + up * 0.9
            target = simd_mix(straight, road, SIMD3<Float>(repeating: 0.5))
            rate = 12
        case .side:
            pos = p + right * 6 + up * 1.6 - fwd * 1
            target = p + up * 0.9 + fwd * 0.5
        case .drone:
            pos = p - fwd * 22 + up * 14 + right * 6
            target = p + fwd * 10
            rate = 2
        }
        // Pedalling bob (chase/close: barely; first person: head movement).
        bobPhase += dt * max(cadence, 0) / 60 * 2 * .pi
        let effort = Float(min(max(power / 400, 0), 1))
        switch mode {
        case .firstPerson:
            let vertical: Float = Float(sin(bobPhase * 2)) * 0.012 * (0.4 + effort)
            let sideways: Float = Float(sin(bobPhase)) * 0.02 * effort
            pos += up * vertical
            pos += right * sideways
        case .chase, .close:
            let vertical: Float = Float(sin(bobPhase * 2)) * 0.008 * effort
            pos += up * vertical
        default:
            break
        }
        introClock += dt
        if introClock < 3.5 {
            // slower follow at first so the swoop-in is smooth, not a snap
            rate = min(rate, 0.8 + introClock * 1.1)
        }
        if !hasCamera {
            // Start high above and behind, then glide down to the rider.
            camPos = pos - fwd * 45 + up * 38 + right * 12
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
        RiderEntity.viewer = camPos

        // Bank into curves (more in first person) and widen the view with speed.
        let bank: Float = mode == .firstPerson ? 0.5 : (mode == .drone || mode == .side ? 0 : 0.22)
        let targetRoll = max(-0.12, min(0.12, -atan(v * turnRate / 9.81) * bank))
        camRoll += (targetRoll - camRoll) * Float(Interp.damp(rate: 3, dt: dt))
        if abs(camRoll) > 0.0005 {
            camera.orientation = camera.orientation * simd_quatf(angle: camRoll, axis: SIMD3(0, 0, 1))
        }
        let fovTarget: Float = (mode == .firstPerson ? 70 : 60) + fast * (mode == .drone ? 4 : 12)
        camFOV += (fovTarget - camFOV) * Float(Interp.damp(rate: 1.5, dt: dt))
        camera.camera.fieldOfViewInDegrees = camFOV
    }
}
