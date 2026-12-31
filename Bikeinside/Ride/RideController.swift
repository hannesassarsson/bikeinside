import AppKit
import BikeinsideCore
import Foundation
import Observation
import SwiftUI

/// Values shown in the ride HUD, refreshed ~10 times per second.
struct HUDState {
    var power: Double = 0
    var power3s: Double = 0
    var wattsPerKg: Double = 0
    var heartRate: Int?
    var cadence: Double?
    var speedKmh: Double = 0
    var distance: Double = 0
    var timerTime: Double = 0
    var grade: Double = 0
    var elevation: Double = 0
    var ascent: Double = 0
    var kilojoules: Double = 0
    /// Metres left to the finish, on routes that have one.
    var remainingMeters: Double?
    var draftFactor: Double = 1
    var lap = 0
    var routeFraction: Double = 0
    var isAutoPaused = false
    var powerSource: SensorRole?
    var workout: RideEngine.WorkoutStatus?
    var segment: (segment: RouteSegment, progress: Double, seconds: Double)?
    var leaderboard: [RideEngine.LeaderboardRow] = []
    var botRouteFractions: [Double] = []
    var trainerMode: String = ""
    /// The big power number: a new value every 1.5 s, with `powerBeat` ticking for the pulse.
    var shownPower: Double = 0
    var powerBeat = 0
    /// Free-ride ERG or watt lock: the power being held, and which of the two it is.
    var hold: (watts: Double, kind: PowerHold)?
    /// ERG and watt lock can be used now (no workout sets the power).
    var canHold = false
    /// The hill you are on, or one starting within 400 m.
    var hill: HillAhead?
    /// Average so far in a 20-minute FTP effort.
    var testAverage: Double?
    var ghostGap: Double?
    var ghostLapSeconds: Double?
    /// The next thing to ride towards (within 3 km).
    var nextLandmark: (name: String, kind: Landmark.Kind, meters: Double)?
    /// A segment starting soon (within 800 m): what to beat.
    var upcomingSegment: (segment: RouteSegment, meters: Double, record: LeaderboardService.Entry?, best: Double?)?
    /// Online riders on the same segment right now (name, progress 0…1).
    var segmentRivals: [(name: String, progress: Double)] = []
    /// Your personal best on the active segment before this attempt.
    var segmentBest: Double?
}

/// How a held power was started: ERG aims at a chosen power, the lock at what you were riding.
enum PowerHold { case erg, lock }

/// Celebration when a segment is done: "TOPPEN!" on climbs, "SPURT!" on sprints,
/// with the leaderboard place filled in when the server answers.
struct SummitMoment: Equatable, Identifiable {
    let id = UUID()
    let isClimb: Bool
    let name: String
    let time: String
    let detail: String
    var place: String?
}

struct Banner: Identifiable, Equatable {
    let id = UUID()
    var symbol: String
    var title: String
    var subtitle: String
    var color: Color
    var created = Date()
}

/// Drives one ride: loads the world, ticks the engine every display frame,
/// talks to the trainer and publishes HUD state.
@MainActor
@Observable
final class RideController {
    let engine: RideEngine
    let bluetooth: BluetoothManager
    let startDate = Date()
    let ftp: Double
    let riderWeight: Double

    private(set) var world: WorldScene?
    /// Told about everything spotted for the collection book; answers whether it was new.
    @ObservationIgnored var onSighting: ((Sighting) -> Bool)?
    @ObservationIgnored private var noted: Set<Sighting> = []
    private(set) var loadProgress: Double = 0
    private(set) var loadError: String?
    private(set) var hud = HUDState()
    private(set) var banners: [Banner] = []
    private(set) var isPaused = false
    var cameraMode: CameraMode
    var showEndConfirm = false
    var showHelp = false
    /// Keyboard-controlled power used when no power source is connected.
    var virtualPower: Double = 160
    /// In a workout without a power source, follow the target automatically.
    var virtualFollowsTarget = true
    /// Testing aid: the app pedals for you (overrides the trainer and power meter).
    /// A ride where this was ever on is treated as a test ride: no leaderboard
    /// times, no upload, no ghost or personal bests and it is not saved.
    var autoPedal = false {
        didSet {
            guard autoPedal != oldValue else { return }
            if autoPedal {
                autoPedalUsed = true
                autoPedalPower = max(engine.power, ftp * 0.5)
                push(Banner(symbol: "figure.outdoor.cycle", title: "Autotramp på", subtitle: "Teståkning – sparas inte och publiceras inte", color: Theme.accentSecondary))
            } else {
                push(Banner(symbol: "figure.outdoor.cycle", title: "Autotramp av", subtitle: "Nu är det dina ben som gäller", color: .white))
            }
        }
    }
    private(set) var autoPedalUsed = false
    /// Keyboard watts were used, so this ride can't say anything about FTP.
    @ObservationIgnored private var simulatedPowerUsed = false
    /// Screenshot runs only: a short burst of autotramp power (e.g. a sprint).
    @ObservationIgnored var autoPedalBurst: Double?
    /// The rider's kit, helmet and bike (also sent to riders online).
    @ObservationIgnored private let look: RiderLook

    /// Big full-screen cue when a workout step changes (shown for ~2.5 s).
    struct StepFlash: Equatable, Identifiable {
        let id: Int
        let title: String
        let detail: String
        let target: String
        let color: Color
    }
    private(set) var stepFlash: StepFlash?

    /// The ride coach's latest remark, shown as a caption for a few seconds.
    struct CoachCaption: Equatable, Identifiable {
        let id: Int
        let text: String
        let urgent: Bool
    }
    private(set) var coachCaption: CoachCaption?
    @ObservationIgnored private var brain: RideCoach
    @ObservationIgnored private var brainClock = 0.0
    @ObservationIgnored private let showCoachCaptions: Bool
    private(set) var summit: SummitMoment?
    @ObservationIgnored private var landmarks: [Landmark] = []
    /// Frame-rate bookkeeping for automatic graphics adjustment.
    @ObservationIgnored private var fpsSamples: [Double] = []
    @ObservationIgnored private var fpsWarned = false
    /// Average FPS over the ride (after the first 10 s), nil if too short.
    var averageFPS: Double? { fpsSamples.count >= 10 ? fpsSamples.reduce(0, +) / Double(fpsSamples.count) : nil }
    @ObservationIgnored private var lastCountdownTick: Int?
    @ObservationIgnored private var autoPedalPower = 0.0
    @ObservationIgnored private var photoPlanner: RidePhotoPlanner
    @ObservationIgnored private var photoPermissionWarned = false
    @ObservationIgnored private var photoBusy = false
    /// Photos saved this ride, and a counter that ticks on each manual one (for the flash).
    private(set) var photoCount = 0
    private(set) var photoFlash = 0
    var photoFolder: URL { RidePhotos.folder(startDate: startDate, routeName: engine.route.name) }
    var ergEnabled: Bool {
        didSet { engine.setErgEnabled(ergEnabled) }
    }
    var trainerDifficulty: Double {
        didSet { engine.setTrainerDifficulty(trainerDifficulty) }
    }

    @ObservationIgnored var onFinish: ((RideRecord?) -> Void)?
    @ObservationIgnored private var hudAccumulator = 0.0
    static let powerBeatSeconds = 1.5
    @ObservationIgnored private var powerBeatClock = 0.0
    @ObservationIgnored private var shownPower = 0.0
    @ObservationIgnored private var powerBeat = 0
    @ObservationIgnored private var holdKind = PowerHold.erg
    /// The power ERG starts at in free riding (remembered between rides).
    @ObservationIgnored private var ergWatts: Double
    @ObservationIgnored var onErgWatts: ((Double) -> Void)?
    @ObservationIgnored private var trainerAccumulator = 0.0
    @ObservationIgnored private let showNames: Bool
    @ObservationIgnored let weather: WeatherChoice
    @ObservationIgnored let season: Season
    @ObservationIgnored let quality: WorldQuality
    @ObservationIgnored private let club: String
    @ObservationIgnored private let publishTimes: Bool
    /// Top times for segments ridden this session (fetched when a segment starts).
    private(set) var segmentLeaders: [String: [LeaderboardService.Entry]] = [:]
    /// Smoothed frames per second (shown when enabled in settings).
    private(set) var fps: Double = 0
    @ObservationIgnored private var fpsAccum = 0.0
    @ObservationIgnored private var fpsFrames = 0
    /// Live multiplayer (nil when disabled in settings).
    let multiplayer: MultiplayerClient?
    @ObservationIgnored let coach: CoachAudio
    @ObservationIgnored private var race = RaceTracker()
    @ObservationIgnored private var lastCountdownSpoken: Int?
    /// Group race shown in the HUD.
    private(set) var racePhase: RaceTracker.Phase = .idle
    private(set) var raceResults: [RaceFinish] = []
    private(set) var raceRemaining: Double?
    private(set) var raceInfo: RaceAnnouncement?

    /// Keyboard power only when no power device is assigned at all. If a trainer
    /// or power meter is assigned but silent, we record 0 W instead of made-up watts.
    var usesVirtualPower: Bool { bluetooth.links[.trainer] == nil && bluetooth.links[.powerMeter] == nil }
    /// A power device is assigned but not delivering data right now.
    private(set) var sensorDropout = false
    @ObservationIgnored private var checkpointAccum = 0.0
    @ObservationIgnored var onCheckpoint: ((RideRecord) -> Void)?

    init(config: RideEngine.Configuration, bluetooth: BluetoothManager, settings: AppSettings) {
        engine = RideEngine(config: config)
        gear = engine.gear
        self.bluetooth = bluetooth
        ftp = config.rider.ftp
        ergWatts = settings.ergWatts ?? (config.rider.ftp * 0.65 / 5).rounded() * 5
        riderWeight = config.rider.weightKg
        cameraMode = settings.cameraMode
        ergEnabled = config.ergEnabled
        trainerDifficulty = config.trainerDifficulty
        showNames = settings.showRiderNames
        look = settings.look
        weather = settings.weather
        season = settings.season.resolved()
        quality = settings.graphicsQuality
        club = settings.club
        publishTimes = settings.publishTimes
        multiplayer = settings.multiplayerEnabled
            ? MultiplayerClient(routeId: config.route.id, room: settings.multiplayerRoom) : nil
        virtualPower = (config.rider.ftp * 0.65).rounded()
        coach = CoachAudio(voice: settings.voiceCoach, sounds: settings.soundEffects)
        brain = RideCoach(chattiness: settings.coachChattiness)
        showCoachCaptions = settings.coachCaptions
        photoPlanner = RidePhotoPlanner(maxAutomatic: settings.ridePhotos ? 10 : 0)
        bluetooth.onControllerButton = { [weak self] b in self?.handleControllerButton(b) }
        multiplayer?.start()
        multiplayer?.onCheer = { [weak self] c in
            guard let self else { return }
            self.push(Banner(symbol: "hand.thumbsup.fill", title: "\(c.name): \(c.text)", subtitle: "Online", color: Theme.accentSecondary))
            self.coach.play("Pop")
        }
        multiplayer?.onRace = { [weak self] r in self?.acceptRace(r) }
        multiplayer?.onFinish = { [weak self] f in
            guard let self else { return }
            self.race.record(f)
            self.push(Banner(symbol: "flag.checkered", title: "\(f.name) i mål", subtitle: Format.duration(f.seconds), color: .white))
        }
        Task { await load() }
    }

    private func load() async {
        let route = engine.route
        let report: @Sendable (Double) -> Void = { [weak self] p in
            Task { @MainActor in self?.loadProgress = p }
        }
        let quality = self.quality, season = self.season, name = engine.config.rider.name
        // new words on the road every ride, and a midsummer pole in June (CI's screenshots always look the same)
        let shooting = ProcessInfo.processInfo.environment["BIKEINSIDE_SCREENSHOTS"] != nil
        let words = shooting ? 0 : UInt64.random(in: 1...UInt64(UInt32.max))
        let midsummer = season == .summer && (shooting || Calendar.current.component(.month, from: Date()) == 6)
        let geometry = await Task.detached(priority: .userInitiated) {
            WorldBuilder.build(route: route, quality: quality, season: season, rider: name, words: words, midsummer: midsummer, progress: report)
        }.value
        let rider = engine.config.rider
        let bots = engine.config.bots
        do {
            world = try WorldScene(route: route, geometry: geometry, rider: rider, look: look, bots: bots, showNames: showNames,
                                   weather: weather, quality: quality)
            landmarks = geometry.landmarks
            // what to beat on every segment, fetched up front
            for s in route.segments {
                let id = s.id
                Task { [weak self] in
                    let top = await LeaderboardService.top(segmentId: id, club: nil, limit: 20)
                    if !top.isEmpty { self?.segmentLeaders[id] = top }
                }
            }
        } catch {
            loadError = "Kunde inte bygga 3D-världen: \(error.localizedDescription)"
            return
        }
        loadProgress = 1
        if let e = event, e.isRace {
            // everyone signed up starts at the same scheduled moment
            acceptRace(RaceAnnouncement(raceId: e.id, routeId: engine.route.id, startAt: e.starts_at.timeIntervalSince1970,
                                        distance: Double(e.distance_m ?? Int(engine.route.length)), starterName: e.title))
        }
        publishHUD()
        if case .workout(let w) = engine.config.mode {
            push(Banner(symbol: "figure.indoor.cycle", title: w.name, subtitle: "Börja trampa så startar passet", color: Theme.accent))
        } else {
            let subtitle = route.finishDistance.map { "\(Format.km($0)) km till toppen · \(Int(route.totalAscent)) höjdmeter" }
                ?? "\(Format.km(route.length)) km · \(Int(route.totalAscent)) höjdmeter per varv"
            push(Banner(symbol: "flag.checkered", title: route.name, subtitle: subtitle, color: Theme.accentSecondary))
        }
    }

    var isLoaded: Bool { world != nil }

    // MARK: Frame loop

    func frame(dt: Double) {
        guard let world else { return }
        fpsAccum += dt
        fpsFrames += 1
        if fpsAccum >= 1 {
            fps = Double(fpsFrames) / fpsAccum
            if engine.elapsed > 10 { fpsSamples.append(fps) }
            if !fpsWarned, !Motion.isScreenshotRun, fpsSamples.count == 20, let avg = averageFPS, avg < 34, quality != .low {
                fpsWarned = true
                push(Banner(symbol: "speedometer", title: "Låg bildfrekvens (\(Int(avg)) FPS)",
                            subtitle: "Grafiken sänks automatiskt till nästa åkning", color: Theme.warn))
            }
            fpsAccum = 0
            fpsFrames = 0
        }
        let dt = min(max(dt, 0), 0.1)
        var inputs = bluetooth.inputs()
        if autoPedal {
            // Steady endurance pace, or the workout target, with a little natural wobble.
            let target = autoPedalBurst ?? (engine.ergActive ? engine.ergCommand : nil) ?? engine.workoutStatus?.targetWatts ?? (ftp * 0.72).rounded()
            autoPedalPower += (target - autoPedalPower) * Interp.damp(rate: autoPedalBurst == nil ? 1.5 : 6, dt: dt)
            inputs.power = isPaused ? 0 : max(0, autoPedalPower + sin(engine.elapsed * 0.7) * 6)
            inputs.cadence = isPaused ? 0 : 88 + sin(engine.elapsed * 0.4) * 3
        }
        let dropout = inputs.power == nil && !usesVirtualPower
        if dropout != sensorDropout {
            sensorDropout = dropout
            if dropout {
                push(Banner(symbol: "antenna.radiowaves.left.and.right.slash", title: "Ingen effekt från trainern",
                            subtitle: "Försöker återansluta – trampa ett varv om den somnat", color: Theme.warn))
                coach.say("Tappade anslutningen till trainern.", priority: true)
            } else {
                push(Banner(symbol: "checkmark.circle.fill", title: "Trainern är tillbaka", subtitle: "Data tas emot igen", color: Theme.good))
            }
        }
        if dropout {
            inputs.power = 0
        } else if inputs.power == nil {
            if engine.holdWatts != nil, let target = engine.ergCommand {
                virtualPower += (target - virtualPower) * Interp.damp(rate: 3, dt: dt)
            } else if virtualFollowsTarget, ergEnabled, let target = engine.workoutStatus?.targetWatts {
                virtualPower += (target - virtualPower) * Interp.damp(rate: 3, dt: dt)
            }
            inputs.power = isPaused ? 0 : virtualPower
            if !isPaused, virtualPower > 0 { simulatedPowerUsed = true }
            if inputs.cadence == nil { inputs.cadence = virtualPower > 0 ? 86 + sin(engine.elapsed * 0.4) * 4 : 0 }
        }
        engine.tick(dt: dt, inputs: inputs)
        world.update(engine: engine, dt: isPaused ? 0 : dt, cameraMode: cameraMode)
        if world.sightings.count != noted.count {
            for s in world.sightings.subtracting(noted) where onSighting?(s) == true {
                push(Banner(symbol: s.symbol, title: s.title, subtitle: "Ny i samlarboken!", color: Theme.warn))
                coach.play("Pop")
            }
            noted = world.sightings
        }

        if let mp = multiplayer {
            engine.setRemoteRiders(mp.riders(routeId: engine.route.id))
            if !isPaused { mp.publish(engine.broadcastState(id: mp.id, look: look)) }
        }
        updateRace()

        // Save progress every 30 s so a crash or power cut never loses the ride.
        checkpointAccum += dt
        if checkpointAccum >= 30, engine.samples.count >= 30, !autoPedalUsed {
            checkpointAccum = 0
            onCheckpoint?(finishedRecord())
        }

        trainerAccumulator += dt
        if trainerAccumulator >= 0.1 {
            trainerAccumulator = 0
            bluetooth.setTrainerTarget(isPaused ? .none : engine.trainerTarget)
        }

        coach.update(engine: engine, paused: isPaused, ftp: ftp)
        brainClock += dt
        if brainClock >= 1, isLoaded {
            brainClock = 0
            // summits are already announced by the climb lines ("Toppen om 250 meter")
            let lm = nextLandmark().flatMap { $0.kind == .summit ? nil : RideCoach.Landmark(name: $0.name, meters: $0.meters) }
            if let line = brain.update(engine: engine, landmark: lm) { speak(line) }
        }
        for e in engine.drainEvents() {
            handle(e)
            coach.handle(e, route: engine.route)
        }
        if isLoaded { checkPhotos() }

        if !isPaused { powerBeatClock += dt }
        if powerBeatClock >= Self.powerBeatSeconds {
            powerBeatClock = 0
            shownPower = engine.power3s
            powerBeat += 1
        }
        hudAccumulator += dt
        if hudAccumulator >= 0.1 {
            hudAccumulator = 0
            publishHUD()
            banners.removeAll { Date().timeIntervalSince($0.created) > 5 }
        }
    }

    private func publishHUD() {
        // Countdown ticks for the last three seconds before the next step.
        if let ws = engine.workoutStatus, !ws.isFinished, ws.nextStep != nil, !isPaused {
            let n = Int(ws.remainingInStep.rounded(.up))
            if n <= 3, n >= 1, n != lastCountdownTick {
                lastCountdownTick = n
                coach.play("Tink")
            } else if n > 3 {
                lastCountdownTick = nil
            }
        }
        var h = HUDState()
        h.power = engine.power
        h.power3s = engine.power3s
        h.wattsPerKg = engine.wattsPerKg
        h.heartRate = engine.heartRate
        h.cadence = engine.cadence
        h.speedKmh = engine.speed * 3.6
        h.distance = engine.distance
        h.timerTime = engine.timerTime
        h.grade = engine.grade
        h.shownPower = shownPower
        h.powerBeat = powerBeat
        h.canHold = !engine.workoutControlsPower
        h.hold = engine.holdWatts.map { ($0, holdKind) }
        if hud.hold != nil, h.hold == nil, engine.workoutControlsPower {
            push(Banner(symbol: "figure.indoor.cycle", title: "Passet styr effekten nu", subtitle: "Ditt inställda wattal är släppt", color: Theme.accent))
        }
        h.hill = hill()
        h.testAverage = engine.testAverage
        h.elevation = engine.routeSample.elevation
        h.ascent = engine.ascent
        h.kilojoules = engine.kilojoules
        if let end = engine.route.finishDistance ?? (engine.route.isLoop ? nil : engine.route.length) {
            h.remainingMeters = max(0, end - engine.distance)
        }
        h.draftFactor = engine.draftFactor
        h.lap = engine.lapCount
        h.routeFraction = engine.route.normalize(engine.distance) / engine.route.length
        h.isAutoPaused = engine.isAutoPaused
        h.powerSource = bluetooth.powerSource()
        h.workout = engine.workoutStatus
        h.segment = engine.activeSegment
        h.leaderboard = engine.leaderboard()
        h.botRouteFractions = engine.bots.map { engine.route.normalize($0.distance) / engine.route.length }
        h.ghostGap = engine.ghostGapSeconds
        h.ghostLapSeconds = engine.config.ghost?.lapSeconds
        h.nextLandmark = nextLandmark()
        segmentHUD(&h)
        switch engine.trainerTarget {
        case .erg(let w): h.trainerMode = "ERG \(w) W"
        case .simulation(let g, _, _): h.trainerMode = "SIM \(Format.number(g, decimals: 1)) %"
        case .none: h.trainerMode = ""
        }
        hud = h
    }

    private func handle(_ e: RideEvent) {
        switch e {
        case .segmentStarted(let s):
            let segId = s.id
            Task { [weak self] in
                let top = await LeaderboardService.top(segmentId: segId, club: nil, limit: 20)
                if !top.isEmpty { self?.segmentLeaders[segId] = top }
            }
            if let rec = segmentLeaders[segId]?.first {
                coach.say("\(s.name). Rekordet är \(CoachAudio.spokenDuration(rec.seconds)) av \(rec.name).")
            }
            let grade = engine.route.averageGrade(from: s.startDistance, to: s.endDistance)
            push(Banner(
                symbol: s.kind == .climb ? "mountain.2.fill" : "bolt.fill",
                title: s.kind == .climb ? "Klättring: \(s.name)" : "Sprint: \(s.name)",
                subtitle: s.kind == .climb ? "\(Format.km(s.length, decimals: 1)) km · \(Format.percent(grade)) snitt" : "\(Int(s.length)) m – ge allt!",
                color: s.kind == .climb ? Theme.accent : Theme.good))
        case .segmentFinished(let r):
            photoPlanner.note(.segmentFinished(personalBest: r.isPersonalBest), at: engine.elapsed)
            let moment = celebrateSegment(r)
            if publishTimes, !autoPedalUsed, let seg = engine.route.segments.first(where: { $0.id == r.segmentId }) {
                let name = engine.config.rider.name, weight = engine.config.rider.weightKg, c = club
                Task { [weak self] in
                    await LeaderboardService.submit(r, length: seg.length, name: name, club: c, weightKg: weight)
                    let top = await LeaderboardService.top(segmentId: r.segmentId, club: nil, limit: 20)
                    guard let self else { return }
                    if !top.isEmpty { self.segmentLeaders[r.segmentId] = top }
                    if let mine = top.first(where: \.is_me) {
                        let text = mine.rank == 1 ? "🥇 Rekord! Plats 1" : "Plats \(mine.rank) på topplistan"
                        if self.summit?.id == moment.id {
                            self.summit?.place = text
                        } else {
                            self.push(Banner(symbol: "list.number", title: "Plats \(mine.rank) på \(r.name)",
                                             subtitle: "Topplistan för alla Pedly-cyklister", color: Theme.accentSecondary))
                        }
                        if mine.rank == 1 { self.coach.say("Nytt rekord på \(r.name)!", priority: true) }
                    }
                }
            } else if let others = segmentLeaders[r.segmentId]?.filter({ !$0.is_me }).map(\.seconds), !others.isEmpty {
                // not published (test ride or publishing off): say where it would have placed
                summit?.place = "Skulle ge plats \(SegmentPace.rank(of: r.seconds, among: others)) (publiceras inte)"
            }
            // the big moment already says it, unless an interval change covers it
            if stepFlash != nil { push(Banner(
                symbol: r.isPersonalBest ? "trophy.fill" : "stopwatch",
                title: "\(r.name): \(Format.duration(r.seconds))",
                subtitle: (r.isPersonalBest ? "Nytt personbästa! " : "") + "\(Int(r.averagePower)) W snitt",
                color: r.isPersonalBest ? Theme.warn : .white)) }
        case .lapCompleted(let lap, let secs):
            push(Banner(symbol: "arrow.triangle.2.circlepath", title: "Varv \(lap) klart", subtitle: Format.duration(secs), color: Theme.accentSecondary))
        case .workoutStep(let index, let step):
            guard index > 0, let w = engine.workoutStatus?.workout else { return }
            let watts = step.start.watts(ftp: ftp) * engine.workoutIntensity
            let target = step.isFree ? "Fritt" : "\(Int(watts.rounded())) W"
            // "Intervall 2 av 5" for the hard parts, otherwise the step's own label
            let efforts = w.steps.indices.filter { w.steps[$0].kind == .work }
            var title = step.label
            if step.kind == .work, let n = efforts.firstIndex(of: index) {
                title = "Intervall \(n + 1) av \(efforts.count)"
            }
            let flash = StepFlash(id: index, title: title, detail: "\(step.label) · \(Format.duration(step.duration))",
                                  target: target, color: step.isFree ? .white : Theme.zoneColor(power: watts, ftp: ftp))
            stepFlash = flash
            coach.play(step.kind == .work ? "Hero" : "Glass")
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(2600))
                if self?.stepFlash?.id == flash.id { self?.stepFlash = nil }
            }
        case .workoutFinished:
            push(Banner(symbol: "checkmark.seal.fill", title: "Passet är klart!", subtitle: "Bra jobbat. Rulla vidare eller avsluta.", color: Theme.good))
        case .kilometer(let km):
            if km % 5 == 0 {
                push(Banner(symbol: "signpost.right.fill", title: "\(km) km", subtitle: Format.duration(engine.timerTime), color: .white))
            }
        case .routeFinished:
            push(Banner(symbol: "flag.checkered", title: "Du är framme!", subtitle: "\(Format.km(engine.distance)) km på \(Format.duration(engine.timerTime))", color: Theme.good))
        }
    }

    /// The nearest landmark ahead (summits only while on that climb), within 3 km.
    private func speak(_ line: CoachLine) {
        coach.say(line.text, priority: line.urgent)
        guard showCoachCaptions else { return }
        let caption = CoachCaption(id: (coachCaption?.id ?? 0) + 1, text: line.text, urgent: line.urgent)
        coachCaption = caption
        // long enough to read: ~5 s plus a little per word
        let seconds = 4.5 + Double(line.text.split(separator: " ").count) * 0.25
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if self?.coachCaption?.id == caption.id { self?.coachCaption = nil }
        }
    }

    private func nextLandmark() -> (name: String, kind: Landmark.Kind, meters: Double)? {
        let route = engine.route
        let here = route.isLoop ? route.normalize(engine.distance) : engine.distance
        var best: (String, Landmark.Kind, Double)?
        for l in landmarks {
            var ahead = l.routeDistance - here
            if route.isLoop, ahead < 0 { ahead += route.length }
            guard ahead > 30, ahead < 3000 else { continue }
            if l.kind == .summit, engine.activeSegment == nil { continue }
            if best == nil || ahead < best!.2 { best = (l.name, l.kind, ahead) }
        }
        return best
    }

    @discardableResult
    private func celebrateSegment(_ r: SegmentResult) -> SummitMoment {
        let seg = engine.route.segments.first { $0.id == r.segmentId }
        let gain = seg.map { engine.route.sample(at: $0.endDistance).position.y - engine.route.sample(at: $0.startDistance).position.y } ?? 0
        let first = r.kind == .climb ? "\(Int(gain.rounded())) höjdmeter" : "\(Int(seg?.length ?? 0)) m"
        let record = segmentLeaders[r.segmentId]?.first { !$0.is_me }
        var vsRecord = ""
        if let rec = record {
            let d = r.seconds - rec.seconds
            vsRecord = d < 0 ? " · \(Format.duration(-d)) under rekordet!" : " · \(Format.gap(d)) mot rekordet"
        }
        let moment = SummitMoment(isClimb: r.kind == .climb, name: r.name, time: Format.duration(r.seconds),
                                  detail: "\(first) · \(Int(r.averagePower)) W\(r.isPersonalBest ? " · personbästa!" : "")\(vsRecord)")
        summit = moment
        world?.celebrate()
        coach.play("Hero")
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(3800))
            if self?.summit?.id == moment.id { self?.summit = nil }
        }
        return moment
    }

    /// The hill for the bottom card. On a named climb it counts down to that climb's finish,
    /// so there is one distance on screen, and it stays away once the climb is won.
    private func hill() -> HillAhead? {
        let route = engine.route
        let found = route.hillAhead(from: engine.distance, showing: hud.hill != nil)
        if let a = engine.activeSegment, a.segment.kind == .climb {
            let left = a.segment.length * (1 - a.progress)
            guard left > 1 else { return nil }
            return HillAhead(distance: 0, grade: route.averageGrade(from: engine.distance, to: engine.distance + left), length: left)
        }
        let here = route.isLoop ? route.normalize(engine.distance) : engine.distance
        if let f = found, f.distance <= 0,
           route.segments.contains(where: { $0.kind == .climb && here >= $0.endDistance && here - $0.endDistance < 300 }) { return nil }
        return found
    }

    /// Next segment start within 800 m (when not on one), plus who's on yours online.
    private func segmentHUD(_ h: inout HUDState) {
        let route = engine.route
        let here = route.isLoop ? route.normalize(engine.distance) : engine.distance
        if let active = engine.activeSegment {
            h.segmentBest = engine.personalBests[active.segment.id]
            let s = active.segment
            h.segmentRivals = engine.remoteRiders.compactMap { r in
                let d = route.isLoop ? route.normalize(r.effectiveDistance) : r.effectiveDistance
                guard d >= s.startDistance, d <= s.endDistance else { return nil }
                return (r.state.name, (d - s.startDistance) / s.length)
            }
            return
        }
        var best: (RouteSegment, Double)?
        for s in route.segments {
            var ahead = s.startDistance - here
            if route.isLoop, ahead < 0 { ahead += route.length }
            if ahead > 0, ahead < 800, best == nil || ahead < best!.1 { best = (s, ahead) }
        }
        if let (s, m) = best {
            h.upcomingSegment = (s, m, segmentLeaders[s.id]?.first, engine.personalBests[s.id])
        }
    }

    // MARK: Event (race from the web) and its chat

    private(set) var event: PedlyAccount.Event?
    @ObservationIgnored private var account: PedlyAccount?
    private(set) var chat: [PedlyAccount.Message] = []
    @ObservationIgnored private var chatTask: Task<Void, Never>?

    func attach(event e: PedlyAccount.Event, account a: PedlyAccount) {
        event = e
        account = a
        chatTask = Task { [weak self] in
            var last: Int?
            while !Task.isCancelled {
                guard let self, let acc = self.account, let ev = self.event else { return }
                let new = await acc.messages(event: ev.id, after: last)
                if !new.isEmpty {
                    let isFirstLoad = last == nil
                    self.chat = Array((self.chat + new).suffix(50))
                    last = new.last?.id
                    if !isFirstLoad, let m = new.last, m.user_id != acc.myId {
                        self.coach.play("Pop")
                    }
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func name(of userId: String) -> String {
        userId == account?.myId ? "Du" : (account?.names[userId] ?? "Cyklist")
    }

    func sendChat(_ text: String) {
        guard let acc = account, let e = event else { return }
        Task { _ = await acc.post(text, event: e.id) }
    }

    func push(_ b: Banner) {
        banners.append(b)
        if banners.count > 3 { banners.removeFirst() }
    }

    // MARK: Group race

    private func acceptRace(_ r: RaceAnnouncement) {
        guard race.announce(r, routeId: engine.route.id, myId: multiplayer?.id ?? "me") else { return }
        raceInfo = r
        lastCountdownSpoken = nil
        push(Banner(symbol: "flag.checkered", title: "Lopp: \(Format.km(r.distance)) km",
                    subtitle: "\(r.starterName) startade ett lopp – start om \(Int(r.startAt - Date().timeIntervalSince1970)) s", color: Theme.warn))
        coach.say("\(r.starterName) har startat ett lopp på \(Format.km(r.distance)) kilometer.", priority: true)
    }

    /// Start a race for everyone in the room (and yourself) with a 15 s countdown.
    func startRace(distance: Double) {
        let r = RaceAnnouncement(raceId: UUID().uuidString, routeId: engine.route.id,
                                 startAt: Date().timeIntervalSince1970 + 15, distance: distance,
                                 starterName: engine.config.rider.name)
        multiplayer?.sendRace(r)
        acceptRace(r)
    }

    func sendCheer(_ text: String) {
        multiplayer?.sendCheer(text, name: engine.config.rider.name)
        push(Banner(symbol: "paperplane.fill", title: "Du: \(text)", subtitle: "Skickat till alla i rummet", color: Theme.accentSecondary))
    }

    func dismissRace() {
        race.clear()
        raceInfo = nil
        racePhase = .idle
        raceResults = []
    }

    private func updateRace() {
        guard raceInfo != nil else { return }
        let now = Date().timeIntervalSince1970
        if let mine = race.update(now: now, distance: engine.distance, myName: engine.config.rider.name) {
            multiplayer?.sendFinish(mine)
            coach.play("Hero")
            coach.say("I mål! \(CoachAudio.spokenDuration(mine.seconds)).", priority: true)
        }
        let phase = race.phase(now: now, distance: engine.distance)
        if case .countdown(let n) = phase, n != lastCountdownSpoken, n <= 10 {
            lastCountdownSpoken = n
            if n <= 5 { coach.play("Tink") }
            if n == 10 || n <= 3 { coach.say("\(n)", priority: true) }
        }
        if case .racing = phase, case .countdown = racePhase { coach.say("Kör!", priority: true) }
        racePhase = phase
        raceResults = race.results
        raceRemaining = race.remaining(distance: engine.distance)
    }

    // MARK: Controls

    func togglePause() {
        isPaused.toggle()
        engine.isPaused = isPaused
        bluetooth.setTrainerTarget(isPaused ? .none : engine.trainerTarget)
    }

    func requestEnd() {
        if !isPaused { togglePause() }
        showEndConfirm = true
    }

    func cancelEnd() {
        showEndConfirm = false
        if isPaused { togglePause() }
    }

    func finish(save: Bool) {
        chatTask?.cancel()
        bluetooth.onControllerButton = nil
        multiplayer?.stop()
        coach.stop()
        showEndConfirm = false
        bluetooth.setTrainerTarget(.none)
        let record = finishedRecord()
        onFinish?(save ? record : nil)
    }

    private func finishedRecord() -> RideRecord {
        var r = engine.finish(startDate: startDate)
        r.simulatedPower = simulatedPowerUsed
        return r
    }

    func adjustVirtualPower(_ delta: Double) {
        if engine.holdWatts != nil { adjustHold(delta); return }
        virtualFollowsTarget = false
        virtualPower = Interp.clamp(virtualPower + delta, 0, 1500)
    }

    // MARK: ERG and watt lock in free riding

    /// E: ERG on/off. In a workout it is the workout's ERG, otherwise it holds your chosen power.
    func toggleErg() {
        if let ws = engine.workoutStatus, !ws.isFinished, ws.targetWatts != nil {
            ergEnabled.toggle()
        } else if engine.holdWatts != nil, holdKind == .erg {
            releaseHold()
        } else {
            startHold(ergWatts, kind: .erg)
        }
    }

    /// L: locks the power you are riding at right now, or lets it go.
    func togglePowerLock() {
        if engine.holdWatts != nil {
            releaseHold()
            return
        }
        let now = engine.power3s.rounded()
        guard now >= RideEngine.holdRange.lowerBound else {
            push(Banner(symbol: "lock.open", title: "Börja trampa först", subtitle: "Wattlåset låser effekten du håller just då", color: Theme.warn))
            return
        }
        startHold(now, kind: .lock)
    }

    func releaseHold() {
        guard engine.holdWatts != nil else { return }
        engine.setHold(nil)
        push(Banner(symbol: "lock.open.fill", title: holdKind == .erg ? "ERG av" : "Wattlåset släppt",
                    subtitle: "Trainern följer vägen igen", color: .white))
        sendHold()
    }

    func adjustHold(_ delta: Double) {
        guard let w = engine.holdWatts else { return }
        // step to even fives, so a lock at 183 W goes to 185 and then 190
        let step = abs(delta)
        let target = delta > 0 ? (w / step).rounded(.down) * step + step : (w / step).rounded(.up) * step - step
        engine.setHold(target)
        rememberErg()
        sendHold()
    }

    private func startHold(_ watts: Double, kind: PowerHold) {
        if engine.workoutControlsPower {
            push(Banner(symbol: "figure.indoor.cycle", title: "Passet styr effekten", subtitle: "Ändra intervallet med − och + i stället", color: Theme.warn))
            return
        }
        // Holding a power needs a trainer that can be told what to do (or the simulated legs).
        if !usesVirtualPower && !autoPedal {
            guard bluetooth.trainerControllable, bluetooth.trainerFeatures?.supportsPowerTarget != false else {
                push(Banner(symbol: "exclamationmark.triangle.fill", title: "Trainern kan inte hålla watt",
                            subtitle: "ERG och wattlås kräver en ansluten trainer med ERG-styrning", color: Theme.warn))
                return
            }
        }
        holdKind = kind
        engine.setHold(watts)
        rememberErg()
        push(Banner(symbol: kind == .erg ? "bolt.fill" : "lock.fill",
                    title: kind == .erg ? "ERG \(Int(watts)) W" : "Låst på \(Int(watts)) W",
                    subtitle: "Trainern håller effekten, även i backarna", color: Theme.accent))
        sendHold()
    }

    private func rememberErg() {
        guard holdKind == .erg, let w = engine.holdWatts else { return }
        ergWatts = w
        onErgWatts?(w)
    }

    private func sendHold() {
        coach.play("Pop")
        bluetooth.setTrainerTarget(isPaused ? .none : engine.trainerTarget)
        publishHUD()
    }

    func adjustIntensity(_ delta: Double) {
        if engine.holdWatts != nil { adjustHold(delta > 0 ? 5 : -5); return }
        engine.workoutIntensity += delta
        coach.play("Pop")
        bluetooth.setTrainerTarget(isPaused ? .none : engine.trainerTarget)
        publishHUD()
    }

    /// Makes only the running interval easier/harder.
    func adjustStep(_ watts: Double) {
        if engine.holdWatts != nil { adjustHold(watts); return }
        engine.adjustCurrentStep(byWatts: watts)
        coach.play("Pop")
        bluetooth.setTrainerTarget(isPaused ? .none : engine.trainerTarget)
        publishHUD()
    }

    func skipStep() {
        engine.skipWorkoutStep()
        publishHUD()
    }

    func cycleCamera() { cameraMode = cameraMode.next }

    /// Takes a photo right away (P or the camera button).
    func takePhoto() {
        photoPlanner.note(.manual, at: engine.elapsed)
        pendingManualFlash = true
    }

    private func checkPhotos() {
        let riding = !isPaused && engine.speed > 1
        guard !photoBusy, photoPlanner.shouldCapture(at: engine.elapsed, riding: riding) else { return }
        guard Motion.isScreenshotRun || RidePhotos.hasPermission else {
            if !photoPermissionWarned {
                photoPermissionWarned = true
                RidePhotos.requestPermission()
                push(Banner(symbol: "camera.fill", title: "Bilder behöver skärminspelning",
                            subtitle: "Tillåt Pedly i Systeminställningar → Integritet och säkerhet → Skärm- och ljudinspelning",
                            color: Theme.warn))
            }
            return
        }
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.isMainWindow }) ?? NSApp.mainWindow ?? NSApp.keyWindow
        else { return }
        let manualBefore = photoFlash
        photoBusy = true
        let folder = photoFolder, number = window.windowNumber
        Task { [weak self] in
            let url = await RidePhotos.capture(windowNumber: number, into: folder)
            guard let self else { return }
            self.photoBusy = false
            guard url != nil else { return }
            self.photoCount += 1
            if self.pendingManualFlash { self.pendingManualFlash = false; self.photoFlash = manualBefore + 1; self.coach.play("Tink") }
        }
    }
    @ObservationIgnored private var pendingManualFlash = false

    /// Current virtual gear (mirrors the engine so SwiftUI updates).
    private(set) var gear = RideEngine.neutralGear(gearCount: RideEngine.defaultGearCount)

    func shiftGear(_ delta: Int) {
        // In ERG the trainer holds a power target, so the shifters nudge that target.
        if engine.ergActive {
            adjustStep(Double(delta) * 5)
            return
        }
        let g = engine.shift(delta)
        if g != gear {
            gear = g
            coach.play("Pop")
            bluetooth.setTrainerTarget(isPaused ? .none : engine.trainerTarget)
            publishHUD()
        }
    }
}
