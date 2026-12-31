import BikeinsideCore
import Foundation

/// User-adjustable app preferences.
struct AppSettings: Codable, Equatable {
    var trainerDifficulty: Double = 0.5
    var ergEnabled: Bool = true
    /// The power ERG last held in free riding (nil = 65 % of FTP).
    var ergWatts: Double?
    /// Raise FTP, and with it the zones, when rides prove a higher one.
    var autoZones: Bool = true
    /// When FTP was last set; only later rides may raise it by themselves.
    var ftpSetDate: Date?
    var autoPause: Bool = true
    var paceGroup: PaceGroup = .tempo
    var cameraMode: CameraMode = .chase
    var showRiderNames: Bool = true
    /// Seconds of power averaging in the HUD (stored under a new key, so everyone gets the
    /// calmer 5 s default once; the old 3 s default felt jumpy).
    var powerAverageSeconds: Double = 5
    /// Number of virtual gears (12, 18 or 24).
    var gearCount: Int = RideEngine.defaultGearCount
    /// What the ride overlay shows, and how.
    var hud = HUDLayout()
    /// Kit pattern, helmet, bike, skin and hair.
    var look = RiderLook()
    /// ERG soft start, gentle ramps and low-cadence back-off.
    var ergProtection: Bool = true
    /// Ride online with other Bikeinside users on the same route.
    var multiplayerEnabled: Bool = true
    /// Room code; riders with the same code (and route) see each other. "alla" = public.
    var multiplayerRoom: String = "alla"
    var voiceCoach: Bool = true
    /// How much the ride coach talks, and whether its remarks also show as text.
    var coachChattiness: RideCoach.Chattiness = .normal
    var coachCaptions: Bool = true
    var soundEffects: Bool = true
    /// Race your fastest previous lap on the route.
    var ghostEnabled: Bool = true
    var weather: WeatherChoice = .auto
    var season: SeasonChoice = .auto
    var intervalsAutoUpload: Bool = false
    /// Take photos automatically at the big moments of a ride.
    var ridePhotos: Bool = true
    var graphicsQuality: WorldQuality = AppSettings.defaultQuality
    var showFPS: Bool = false
    /// Step graphics quality down after slow rides (and back up after smooth ones).
    var autoQuality: Bool = true
    /// Virtual-gear base ratio from the trainer calibration (1 = uncalibrated).
    var gearBaseRatio: Double = 1
    /// Let go of ERG on the route's sprint segments during workouts.
    var releaseErgOnSprints: Bool = true
    /// Club code; your segment times also appear on the club's leaderboard.
    var club: String = ""
    /// Publish segment times (name + time + watts) to the leaderboards.
    var publishTimes: Bool = true

    static var defaultQuality: WorldQuality {
        #if arch(arm64)
        return .high
        #else
        return .low
        #endif
    }

    init() {}

    // Decode leniently so new settings don't reset older saved files.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        trainerDifficulty = try c.decodeIfPresent(Double.self, forKey: .trainerDifficulty) ?? d.trainerDifficulty
        ergEnabled = try c.decodeIfPresent(Bool.self, forKey: .ergEnabled) ?? d.ergEnabled
        autoZones = (try? c.decodeIfPresent(Bool.self, forKey: .autoZones)) ?? d.autoZones
        ftpSetDate = try? c.decodeIfPresent(Date.self, forKey: .ftpSetDate)
        ergWatts = try? c.decodeIfPresent(Double.self, forKey: .ergWatts)
        autoPause = try c.decodeIfPresent(Bool.self, forKey: .autoPause) ?? d.autoPause
        paceGroup = try c.decodeIfPresent(PaceGroup.self, forKey: .paceGroup) ?? d.paceGroup
        cameraMode = try c.decodeIfPresent(CameraMode.self, forKey: .cameraMode) ?? d.cameraMode
        showRiderNames = try c.decodeIfPresent(Bool.self, forKey: .showRiderNames) ?? d.showRiderNames
        powerAverageSeconds = try c.decodeIfPresent(Double.self, forKey: .powerAverageSeconds) ?? d.powerAverageSeconds
        gearCount = try c.decodeIfPresent(Int.self, forKey: .gearCount) ?? d.gearCount
        hud = (try? c.decodeIfPresent(HUDLayout.self, forKey: .hud)) ?? d.hud
        look = (try? c.decodeIfPresent(RiderLook.self, forKey: .look)) ?? d.look
        ergProtection = try c.decodeIfPresent(Bool.self, forKey: .ergProtection) ?? d.ergProtection
        multiplayerEnabled = try c.decodeIfPresent(Bool.self, forKey: .multiplayerEnabled) ?? d.multiplayerEnabled
        multiplayerRoom = try c.decodeIfPresent(String.self, forKey: .multiplayerRoom) ?? d.multiplayerRoom
        voiceCoach = try c.decodeIfPresent(Bool.self, forKey: .voiceCoach) ?? d.voiceCoach
        coachChattiness = try c.decodeIfPresent(RideCoach.Chattiness.self, forKey: .coachChattiness) ?? d.coachChattiness
        coachCaptions = try c.decodeIfPresent(Bool.self, forKey: .coachCaptions) ?? d.coachCaptions
        soundEffects = try c.decodeIfPresent(Bool.self, forKey: .soundEffects) ?? d.soundEffects
        ghostEnabled = try c.decodeIfPresent(Bool.self, forKey: .ghostEnabled) ?? d.ghostEnabled
        weather = try c.decodeIfPresent(WeatherChoice.self, forKey: .weather) ?? d.weather
        season = try c.decodeIfPresent(SeasonChoice.self, forKey: .season) ?? d.season
        intervalsAutoUpload = try c.decodeIfPresent(Bool.self, forKey: .intervalsAutoUpload) ?? d.intervalsAutoUpload
        ridePhotos = try c.decodeIfPresent(Bool.self, forKey: .ridePhotos) ?? d.ridePhotos
        graphicsQuality = try c.decodeIfPresent(WorldQuality.self, forKey: .graphicsQuality) ?? d.graphicsQuality
        showFPS = try c.decodeIfPresent(Bool.self, forKey: .showFPS) ?? d.showFPS
        autoQuality = try c.decodeIfPresent(Bool.self, forKey: .autoQuality) ?? d.autoQuality
        gearBaseRatio = try c.decodeIfPresent(Double.self, forKey: .gearBaseRatio) ?? d.gearBaseRatio
        releaseErgOnSprints = try c.decodeIfPresent(Bool.self, forKey: .releaseErgOnSprints) ?? d.releaseErgOnSprints
        club = try c.decodeIfPresent(String.self, forKey: .club) ?? d.club
        publishTimes = try c.decodeIfPresent(Bool.self, forKey: .publishTimes) ?? d.publishTimes
    }
}

/// Time of year for the scenery.
enum SeasonChoice: String, Codable, CaseIterable, Identifiable {
    case auto, spring, summer, autumn, winter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Efter datum"
        case .spring: return "Vår"
        case .summer: return "Sommar"
        case .autumn: return "Höst"
        case .winter: return "Vinter"
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "calendar"
        case .spring: return "camera.macro"
        case .summer: return "sun.max"
        case .autumn: return "leaf.fill"
        case .winter: return "snowflake"
        }
    }

    /// Resolves `.auto` from today's date.
    func resolved(now: Date = Date()) -> Season {
        switch self {
        case .auto: return Season.forMonth(Calendar.current.component(.month, from: now))
        case .spring: return .spring
        case .summer: return .summer
        case .autumn: return .autumn
        case .winter: return .winter
        }
    }
}

/// Time of day and weather for the ride.
enum WeatherChoice: String, Codable, CaseIterable, Identifiable {
    case auto, day, sunset, evening, overcast, rain, fog

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Efter klockan"
        case .day: return "Sol"
        case .sunset: return "Solnedgång"
        case .evening: return "Kväll"
        case .overcast: return "Mulet"
        case .rain: return "Regn"
        case .fog: return "Dimma"
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "clock"
        case .day: return "sun.max.fill"
        case .sunset: return "sunset.fill"
        case .evening: return "moon.stars.fill"
        case .overcast: return "cloud.fill"
        case .rain: return "cloud.rain.fill"
        case .fog: return "cloud.fog.fill"
        }
    }

    /// Resolves `.auto` from the local time.
    func resolved(now: Date = Date()) -> WeatherChoice {
        guard self == .auto else { return self }
        let h = Calendar.current.component(.hour, from: now)
        switch h {
        case 7..<17: return .day
        case 17..<20: return .sunset
        default: return .evening
        }
    }
}

enum PaceGroup: String, Codable, CaseIterable, Identifiable {
    case none, easy, tempo, fast, race

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Ensam"
        case .easy: return "Lugn grupp"
        case .tempo: return "Tempogrupp"
        case .fast: return "Snabb grupp"
        case .race: return "Tävlingsfart"
        }
    }

    var wattsPerKg: Double {
        switch self {
        case .none: return 0
        case .easy: return 2.0
        case .tempo: return 2.7
        case .fast: return 3.4
        case .race: return 4.1
        }
    }

    var riderCount: Int { self == .none ? 0 : 6 }
}

enum CameraMode: String, Codable, CaseIterable, Identifiable {
    case chase, close, firstPerson, side, drone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chase: return "Bakom"
        case .close: return "Nära"
        case .firstPerson: return "Förstaperson"
        case .side: return "Från sidan"
        case .drone: return "Drönare"
        }
    }

    var next: CameraMode {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// JSON files in ~/Library/Application Support/Bikeinside.
/// Ride index (no samples) is kept separate from full ride files so the
/// history list loads instantly however many rides there are.
struct Storage {
    let root: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        root = base.appendingPathComponent("Pedly", isDirectory: true)
        // The app used to be called Bikeinside: move its data over once.
        let old = base.appendingPathComponent("Bikeinside", isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: root.path), fm.fileExists(atPath: old.path) {
            try? fm.moveItem(at: old, to: root)
        }
        try? FileManager.default.createDirectory(at: ridesDir, withIntermediateDirectories: true)
    }

    private var ridesDir: URL { root.appendingPathComponent("Rides", isDirectory: true) }

    private func url(_ name: String) -> URL { root.appendingPathComponent(name) }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? Self.decoder.decode(T.self, from: data)
    }

    func save<T: Encodable>(_ value: T, to name: String) {
        guard let data = try? Self.encoder.encode(value) else { return }
        try? data.write(to: url(name), options: .atomic)
    }

    // MARK: Rides

    func loadRideIndex() -> [RideRecord] {
        (load([RideRecord].self, from: "rides-index.json") ?? []).sorted { $0.startDate > $1.startDate }
    }

    func saveRide(_ ride: RideRecord, index: [RideRecord]) {
        if let data = try? Self.encoder.encode(ride) {
            try? data.write(to: ridesDir.appendingPathComponent("\(ride.id.uuidString).json"), options: .atomic)
        }
        save(index, to: "rides-index.json")
    }

    // MARK: Crash recovery

    private var checkpointURL: URL { root.appendingPathComponent("ride-in-progress.json") }

    func saveCheckpoint(_ ride: RideRecord) {
        if let data = try? Self.encoder.encode(ride) { try? data.write(to: checkpointURL, options: .atomic) }
    }

    func loadCheckpoint() -> RideRecord? {
        guard let data = try? Data(contentsOf: checkpointURL) else { return nil }
        return try? Self.decoder.decode(RideRecord.self, from: data)
    }

    func clearCheckpoint() { try? FileManager.default.removeItem(at: checkpointURL) }

    func loadRide(id: UUID) -> RideRecord? {
        guard let data = try? Data(contentsOf: ridesDir.appendingPathComponent("\(id.uuidString).json")) else { return nil }
        return try? Self.decoder.decode(RideRecord.self, from: data)
    }

    func deleteRide(id: UUID, index: [RideRecord]) {
        try? FileManager.default.removeItem(at: ridesDir.appendingPathComponent("\(id.uuidString).json"))
        save(index, to: "rides-index.json")
    }
}
