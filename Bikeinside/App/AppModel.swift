import BikeinsideCore
import Foundation
import Observation

/// Top-level app state: profile, settings, history, Bluetooth and the active ride.
@MainActor
@Observable
final class AppModel {
    enum Screen {
        case home
        case ride(RideController)
        case summary(RideRecord, isNew: Bool, update: Progression.Update?)
    }

    enum Section: String, CaseIterable, Identifiable {
        case ride, workouts, climbs, plan, leaderboards, history, devices, profile
        var id: String { rawValue }

        var title: String {
            switch self {
            case .ride: return "Cykla"
            case .workouts: return "Träningspass"
            case .climbs: return "Backar"
            case .history: return "Historik"
            case .devices: return "Enheter"
            case .plan: return "Plan & statistik"
            case .leaderboards: return "Topplistor"
            case .profile: return "Profil & inställningar"
            }
        }

        var symbol: String {
            switch self {
            case .ride: return "bicycle"
            case .workouts: return "chart.bar.xaxis"
            case .climbs: return "mountain.2"
            case .history: return "clock.arrow.circlepath"
            case .devices: return "antenna.radiowaves.left.and.right"
            case .plan: return "calendar"
            case .leaderboards: return "trophy"
            case .profile: return "person.crop.circle"
            }
        }
    }

    private let storage = Storage()
    let bluetooth = BluetoothManager()
    /// Pedly account shared with the web app (races, plans, friends, chat).
    let account = PedlyAccount()

    var screen: Screen = .home
    var section: Section = .ride

    var profile: RiderProfile {
        didSet {
            guard profile != oldValue else { return }
            storage.save(profile, to: "profile.json")
            if profile.ftp != oldValue.ftp { settings.ftpSetDate = Date() }
        }
    }
    var settings: AppSettings { didSet { if settings != oldValue { storage.save(settings, to: "settings.json") } } }
    var personalBests: [String: Double] { didSet { storage.save(personalBests, to: "personal-bests.json") } }
    var importedWorkouts: [Workout] { didSet { storage.save(importedWorkouts, to: "workouts.json") } }
    private(set) var history: [RideRecord]
    /// Fastest lap per route, raced as a ghost.
    private(set) var ghosts: [String: GhostTrack] { didSet { storage.save(ghosts, to: "ghosts.json") } }
    private(set) var progression: Progression { didSet { storage.save(progression, to: "progression.json") } }

    /// Active training plan and when it started.
    var activePlanId: String? { didSet { UserDefaults.standard.set(activePlanId, forKey: "planId") } }
    var planStart: Date? { didSet { UserDefaults.standard.set(planStart, forKey: "planStart") } }
    /// intervals.icu upload status per ride id.
    var uploadStatus: [UUID: String] = [:]
    var intervalsKey: String? = IntervalsKeychain.load()
    /// Today's planned rides from the intervals.icu calendar.
    var intervalsToday: [IntervalsPlan.Planned] = []
    /// Why today's intervals.icu plan couldn't be loaded, if it couldn't.
    var intervalsPlanError: String?

    var selectedRouteId: String = RouteLibrary.all[0].id
    /// Ride the selected route in the opposite direction.
    var reverseDirection = false
    /// nil = free ride
    var selectedWorkoutId: String?
    var hasCompletedOnboarding: Bool {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: "onboarded") }
    }

    /// Built routes are cached; building is cheap but not free.
    private var routeCache: [String: Route] = [:]

    init() {
        profile = (storage.load(RiderProfile.self, from: "profile.json") ?? .default).sanitized()
        settings = storage.load(AppSettings.self, from: "settings.json") ?? AppSettings()
        personalBests = storage.load([String: Double].self, from: "personal-bests.json") ?? [:]
        importedWorkouts = storage.load([Workout].self, from: "workouts.json") ?? []
        let store = Storage()
        recoverableRide = store.loadCheckpoint()
        importedRoutes = store.load([ImportedRoute].self, from: "imported-routes.json") ?? []
        if let d = UserDefaults.standard.data(forKey: "checkIn") { checkIn = try? JSONDecoder().decode(CheckIn.self, from: d) }
        ghosts = store.load([String: GhostTrack].self, from: "ghosts.json") ?? [:]
        let rides = store.loadRideIndex()
        history = rides
        hasCompletedOnboarding = UserDefaults.standard.bool(forKey: "onboarded")
        activePlanId = UserDefaults.standard.string(forKey: "planId")
        planStart = UserDefaults.standard.object(forKey: "planStart") as? Date
        var p = store.load(Progression.self, from: "progression.json")
            ?? Progression.rebuild(from: rides, allRouteIds: RouteLibrary.all.map(\.id))
        p.backfillClimbs(from: rides)
        progression = p
    }

    var allWorkouts: [Workout] { WorkoutLibrary.all + importedWorkouts }

    var selectedWorkout: Workout? {
        selectedWorkoutId.flatMap { id in allWorkouts.first { $0.id == id } }
    }

    func route(id: String) -> Route {
        if let r = routeCache[id] { return r }
        let r: Route
        if let imp = importedRoutes.first(where: { $0.id == id }), let built = try? GPXImport.buildRoute(imp) {
            r = built
        } else if let climb = RouteLibrary.climbChallenge(id: id) {
            r = climb
        } else {
            r = RouteBuilder.build(RouteLibrary.blueprint(id: id) ?? RouteLibrary.all[0])
        }
        routeCache[id] = r
        return r
    }

    // MARK: GPX routes

    /// GPX tracks the rider imported (built into worlds on demand).
    var importedRoutes: [ImportedRoute] { didSet { storage.save(importedRoutes, to: "imported-routes.json") } }

    var isImported: Bool { importedRoutes.contains { $0.id == selectedRouteId } }

    func importGPX(from url: URL, theme: SceneryTheme) throws -> ImportedRoute {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let parsed = try GPXImport.parse(data, fallbackName: url.deletingPathExtension().lastPathComponent)
        let imp = ImportedRoute(id: "gpx-\(String(data.hashValueStableHex.prefix(12)))", name: parsed.name, theme: theme, points: parsed.points)
        _ = try GPXImport.buildRoute(imp) // validate before saving
        importedRoutes.removeAll { $0.id == imp.id }
        importedRoutes.append(imp)
        routeCache[imp.id] = nil
        selectedRouteId = imp.id
        reverseDirection = false
        return imp
    }

    func deleteImportedRoute(_ id: String) {
        importedRoutes.removeAll { $0.id == id }
        routeCache[id] = nil
        if selectedRouteId == id { selectedRouteId = RouteLibrary.all[0].id }
    }

    // MARK: Readiness

    /// Garmin recovery data (via garmin-bridge) and today's check-in.
    var healthDays: [HealthDay] = []
    var healthStatus: String?
    var garminToken: String? = TokenKeychain.load(service: "se.bikeinside.garmin")
    var checkIn: CheckIn? {
        didSet { if let c = checkIn, let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: "checkIn") } }
    }

    var todayCheckIn: CheckIn? {
        guard let c = checkIn, Calendar.current.isDateInToday(c.date) else { return nil }
        return c
    }

    var readiness: Readiness? {
        let today = Self.dayString(Date())
        return Readiness.assess(days: healthDays, checkIn: todayCheckIn, today: today)
    }

    static func dayString(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Europe/Stockholm")
        return f.string(from: d)
    }

    func setGarminToken(_ t: String?) {
        let v = t?.trimmingCharacters(in: .whitespacesAndNewlines)
        TokenKeychain.save(v, service: "se.bikeinside.garmin")
        garminToken = (v?.isEmpty ?? true) ? nil : v
        refreshHealth()
    }

    func refreshHealth() {
        guard let token = garminToken else {
            healthDays = []
            healthStatus = nil
            return
        }
        healthStatus = "Hämtar Garmin-data…"
        Task {
            do {
                healthDays = try await HealthService.fetch(token: token)
                healthStatus = healthDays.isEmpty ? "Ingen Garmin-data de senaste dagarna" : nil
            } catch {
                healthStatus = error.localizedDescription
            }
        }
    }

    /// Intensity to start today's workout with (from readiness), 1 = as planned.
    var suggestedIntensity: Double { readiness?.intensity ?? 1 }

    var isRiding: Bool {
        if case .ride = screen { return true }
        return false
    }

    // MARK: Ride lifecycle

    /// Joins a scheduled race/group ride from the web: same world, a private room for
    /// the event, and (for races) a shared start at the scheduled time.
    func startEvent(_ e: PedlyAccount.Event) {
        let base = e.route_id.replacingOccurrences(of: RouteLibrary.reversedSuffix, with: "")
        guard RouteLibrary.blueprint(id: base) != nil || importedRoutes.contains(where: { $0.id == base }) else { return }
        selectedRouteId = base
        reverseDirection = e.reverse
        // a group session rides the event's workout: library id or custom steps from the web
        let custom = e.workout.map { $0.workout(id: "event-\(e.id)") }
        selectedWorkoutId = e.workout_id.flatMap { id in allWorkouts.contains { $0.id == id } ? id : nil }
        var s = settings
        s.multiplayerEnabled = true
        s.multiplayerRoom = "ev-" + e.room_code
        startRide(settingsOverride: s, event: e, workout: custom)
    }

    /// Starts today's planned ride from the web planner (world, direction, workout, weather, season).
    func startPlanned(_ p: PedlyAccount.Planned) {
        let base = p.route_id.replacingOccurrences(of: RouteLibrary.reversedSuffix, with: "")
        guard RouteLibrary.blueprint(id: base) != nil || importedRoutes.contains(where: { $0.id == base }) else { return }
        selectedRouteId = base
        reverseDirection = p.reverse
        selectedWorkoutId = p.workout_id.flatMap { id in allWorkouts.contains { $0.id == id } ? id : nil }
        var s = settings
        if let w = p.weather.flatMap(WeatherChoice.init(rawValue:)) { s.weather = w }
        if let se = p.season.flatMap(SeasonChoice.init(rawValue:)) { s.season = se }
        startRide(settingsOverride: s, event: nil)
    }

    func startRide() { startRide(settingsOverride: nil, event: nil) }

    /// Rides a workout planned in intervals.icu in the selected world.
    func startIntervals(_ p: IntervalsPlan.Planned) {
        guard let w = p.workout else { return }
        startRide(settingsOverride: nil, event: nil, workout: w)
    }

    func refreshIntervalsPlan() async {
        guard let key = intervalsKey else { intervalsToday = []; return }
        guard ProcessInfo.processInfo.environment["BIKEINSIDE_SCREENSHOTS"] == nil else { return }
        do {
            intervalsToday = try await IntervalsUploader.todaysPlan(key: key)
            intervalsPlanError = nil
        } catch {
            intervalsPlanError = (error as? LocalizedError)?.errorDescription ?? "Kunde inte hämta dagens pass"
        }
    }

    /// Rides just one climb: starts at its foot in its world, finishes on the top.
    /// Free riding (no workout), timed on the climb's own leaderboard.
    func startClimb(_ climb: ClimbInfo) {
        startRide(settingsOverride: nil, event: nil, routeOverride: route(id: climb.challengeRouteId), freeRide: true)
    }

    private func startRide(settingsOverride: AppSettings?, event: PedlyAccount.Event?, workout: Workout? = nil,
                           routeOverride: Route? = nil, freeRide: Bool = false) {
        guard !isRiding else { return }
        let settings = settingsOverride ?? self.settings
        let selectedWorkout = freeRide ? nil : (workout ?? self.selectedWorkout)
        // FTP tests are ridden on the road built for them
        let isTest = selectedWorkout?.test != nil && event == nil
        let testRoad = isTest && selectedWorkout?.id != WorkoutLibrary.twentyMinuteTest.id ? self.route(id: RouteLibrary.testbacken.id) : nil
        let route = routeOverride ?? testRoad ?? route(id: selectedRouteId + (reverseDirection && !isImported ? RouteLibrary.reversedSuffix : ""))
        profile = profile.sanitized()
        let mode: RideMode = selectedWorkout.map { .workout($0) } ?? .freeRide
        let bots = settings.paceGroup == .none || isTest ? [] : BotProfile.group(
            wattsPerKg: settings.paceGroup.wattsPerKg, count: settings.paceGroup.riderCount,
            seed: UInt64(Date().timeIntervalSince1970))
        let config = RideEngine.Configuration(
            route: route, rider: profile, mode: mode, trainerDifficulty: settings.trainerDifficulty,
            ergEnabled: settings.ergEnabled, bots: bots, personalBests: personalBests, autoPause: settings.autoPause,
            powerSmoothing: settings.powerAverageSeconds, ergProtection: settings.ergProtection,
            ghost: settings.ghostEnabled ? ghosts[route.id] : nil,
            gearBaseRatio: settings.gearBaseRatio, releaseErgOnSprints: settings.releaseErgOnSprints,
            gearCount: settings.gearCount)
        let controller = RideController(config: config, bluetooth: bluetooth, settings: settings)
        controller.onSighting = { [weak self] s in self?.progression.see(s) ?? false }
        controller.onErgWatts = { [weak self] w in self?.settings.ergWatts = w }
        if let event { controller.attach(event: event, account: account) }
        controller.onFinish = { [weak self] record in self?.finishRide(record) }
        controller.onCheckpoint = { [weak self] record in self?.storage.saveCheckpoint(record) }
        if selectedWorkout != nil, !isTest, suggestedIntensity < 1 {
            controller.engine.workoutIntensity = suggestedIntensity
        }
        screen = .ride(controller)
    }

    /// In-place updates from GitHub (stable releases or CI test builds).
    let updater = AppUpdater()

    /// Checks now and then every few hours while the app is open.
    func checkForUpdate() {
        guard ProcessInfo.processInfo.environment["BIKEINSIDE_SCREENSHOTS"] == nil else { return }
        Task {
            while true {
                if !isRiding { await updater.check() }
                try? await Task.sleep(for: .seconds(3 * 3600))
            }
        }
    }

    /// A ride that was in progress when the app quit unexpectedly.
    var recoverableRide: RideRecord?

    func recoverRide(save: Bool) {
        if save, let r = recoverableRide, !history.contains(where: { $0.id == r.id }) {
            history.insert(r.withoutSamples, at: 0)
            history.sort { $0.startDate > $1.startDate }
            storage.saveRide(r, index: history)
            progression.apply(r, workoutCompleted: false, allRouteIds: RouteLibrary.all.map(\.id))
        }
        recoverableRide = nil
        storage.clearCheckpoint()
    }

    /// What automatic graphics adjustment did last (shown in the profile).
    private(set) var qualityNote: String?

    /// After a ride: drop one quality step if it stuttered, go up one if it was
    /// very smooth on a lower setting than the machine default.
    private func adjustQuality(after c: RideController) {
        guard settings.autoQuality, !Motion.isScreenshotRun, let fps = c.averageFPS else { return }
        let order: [WorldQuality] = [.low, .medium, .high]
        guard let i = order.firstIndex(of: settings.graphicsQuality) else { return }
        if fps < 34, i > 0 {
            settings.graphicsQuality = order[i - 1]
            qualityNote = "Sänkt till \(order[i - 1].rawValue) efter \(Int(fps)) FPS i snitt."
        } else if fps > 57, i < order.count - 1, let d = order.firstIndex(of: AppSettings.defaultQuality), i < d {
            settings.graphicsQuality = order[i + 1]
            qualityNote = "Höjd till \(order[i + 1].rawValue) – senaste åkningen höll \(Int(fps)) FPS."
        }
    }

    /// The summary on screen is from a test ride (autotramp) and was not saved.
    private(set) var summaryIsTestRide = false

    private func finishRide(_ record: RideRecord?) {
        storage.clearCheckpoint()
        var workoutCompleted = false
        if case .ride(let c) = screen { adjustQuality(after: c) }
        if case .ride(let c) = screen, c.autoPedalUsed {
            // Test ride: show the summary but keep history, ghosts, bests and uploads clean.
            bluetooth.setTrainerTarget(.none)
            settings.cameraMode = c.cameraMode
            if let record, record.stats.duration >= 30 {
                summaryIsTestRide = true
                screen = .summary(record, isNew: true, update: nil)
            } else {
                screen = .home
            }
            return
        }
        summaryIsTestRide = false
        if case .ride(let c) = screen {
            workoutCompleted = c.engine.workoutStatus?.isFinished == true
            let routeId = c.engine.route.id
            if let lap = c.engine.bestLap(beating: ghosts[routeId]) { ghosts[routeId] = lap }
            personalBests.merge(c.engine.personalBests) { min($0, $1) }
            settings.cameraMode = c.cameraMode
        }
        bluetooth.setTrainerTarget(.none)
        guard let record, record.stats.duration >= 30 else {
            screen = .home
            return
        }
        history.insert(record.withoutSamples, at: 0)
        storage.saveRide(record, index: history)
        updateZones(after: record)
        let update = progression.apply(record, workoutCompleted: workoutCompleted, allRouteIds: RouteLibrary.all.map(\.id))
        if settings.intervalsAutoUpload, intervalsKey != nil { upload(record) }
        screen = .summary(record, isNew: true, update: update)
    }

    func openRide(_ summary: RideRecord) {
        guard let full = storage.loadRide(id: summary.id) else { return }
        screen = .summary(full, isNew: false, update: nil)
    }

    func deleteRide(_ ride: RideRecord) {
        history.removeAll { $0.id == ride.id }
        storage.deleteRide(id: ride.id, index: history)
        if case .summary(let r, _, _) = screen, r.id == ride.id { screen = .home }
    }

    func closeSummary() {
        screen = .home
        section = summaryIsTestRide ? .ride : .history
        summaryIsTestRide = false
    }

    // MARK: Automatic zones and FTP tests

    /// A raise made by the latest ride, shown in its summary where it can be undone.
    struct ZoneRaise: Equatable {
        var rideId: UUID
        var from: Double
        var to: Double
        var source: FTPEstimator.Source
    }
    private(set) var zoneRaise: ZoneRaise?

    /// What the rides of the last 60 days show, and how many of them count.
    var ftpEstimate: FTPEstimator.Estimate? { FTPEstimator.estimate(from: history) }
    var ftpRideCount: Int { FTPEstimator.usable(history, now: Date()).count }

    private func updateZones(after record: RideRecord) {
        zoneRaise = nil
        // a test has its own card in the summary, with its own button
        guard settings.autoZones, record.ftpEstimate == nil, record.simulatedPower != true,
              let e = FTPEstimator.raise(current: profile.ftp, rides: history, since: settings.ftpSetDate) else { return }
        let old = profile.ftp
        applyFTP(e.ftp)
        zoneRaise = ZoneRaise(rideId: record.id, from: old, to: profile.ftp, source: e.source)
    }

    func undoZoneRaise() {
        guard let z = zoneRaise else { return }
        applyFTP(z.from)
        zoneRaise = nil
    }

    /// Starts an FTP test on the test road, alone on the road.
    func startFTPTest(_ w: Workout) { startRide(settingsOverride: nil, event: nil, workout: w) }

    func applyFTP(_ ftp: Double) {
        profile.ftp = ftp
        profile = profile.sanitized()
    }

    func importWorkout(from url: URL) throws -> Workout {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let text = try String(contentsOf: url, encoding: .utf8)
        let w = try WorkoutFileParser.parse(text: text, fallbackName: url.deletingPathExtension().lastPathComponent)
        importedWorkouts.removeAll { $0.id == w.id }
        importedWorkouts.append(w)
        return w
    }

    func saveCustomWorkout(_ w: Workout) {
        if let i = importedWorkouts.firstIndex(where: { $0.id == w.id }) {
            importedWorkouts[i] = w
        } else {
            importedWorkouts.append(w)
        }
    }

    func removeImportedWorkout(_ w: Workout) {
        importedWorkouts.removeAll { $0.id == w.id }
        if selectedWorkoutId == w.id { selectedWorkoutId = nil }
    }

    // MARK: intervals.icu

    func setIntervalsKey(_ key: String?) {
        let k = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        IntervalsKeychain.save(k)
        intervalsKey = (k?.isEmpty ?? true) ? nil : k
    }

    func upload(_ ride: RideRecord) {
        guard let key = intervalsKey else { return }
        uploadStatus[ride.id] = "Laddar upp…"
        Task {
            do {
                try await IntervalsUploader.upload(ride, key: key)
                uploadStatus[ride.id] = "Uppladdad till intervals.icu ✓"
            } catch {
                uploadStatus[ride.id] = "Uppladdning misslyckades: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Plans

    func startPlan(_ id: String?) {
        activePlanId = id
        planStart = id == nil ? nil : Date()
    }

    var activePlan: TrainingPlan? { activePlanId.flatMap(TrainingPlan.plan(id:)) }

    var planSchedule: [TrainingPlan.Scheduled] {
        guard let plan = activePlan, let start = planStart else { return [] }
        let done = history.compactMap { r -> (date: Date, workoutId: String)? in
            guard let name = r.workoutName, let w = allWorkouts.first(where: { $0.name == name }) else { return nil }
            return (r.startDate, w.id)
        }
        return plan.schedule(start: start, completed: done)
    }

    // MARK: Totals for the home screen

    var totalDistanceKm: Double { history.reduce(0) { $0 + $1.stats.distance } / 1000 }
    var totalHours: Double { Double(history.reduce(0) { $0 + $1.stats.duration }) / 3600 }
}

extension RideRecord {
    var withoutSamples: RideRecord {
        var r = self
        r.samples = []
        return r
    }
}
