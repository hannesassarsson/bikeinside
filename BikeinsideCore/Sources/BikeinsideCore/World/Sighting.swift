import Foundation

/// Something in the collection book: rare or remarkable things to spot along the road.
public enum Sighting: String, Sendable, CaseIterable, Identifiable {
    case balloon, balloons, aurora, fairies, dalaHorse, maypole, moose, eagle, crossingDeer, hare, sailboat, seaStacks

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .balloon: return "Pedly-ballongen"
        case .balloons: return "Tre ballonger"
        case .aurora: return "Norrskenet"
        case .fairies: return "Älvorna"
        case .dalaHorse: return "Jättedalahästen"
        case .maypole: return "Midsommarstången"
        case .moose: return "Älgen"
        case .eagle: return "Örnen"
        case .crossingDeer: return "Rådjuret på vägen"
        case .hare: return "Haren"
        case .sailboat: return "Segelbåten"
        case .seaStacks: return "Raukarna"
        }
    }

    /// Shown until it has been found.
    public var hint: String {
        switch self {
        case .balloon: return "Titta upp en lugn dag. Ungefär var fjärde tur."
        case .balloons: return "Riktig tur en lugn dag."
        case .aurora: return "En kväll när det är vinter, höst eller vår."
        case .fairies: return "Dansar över ängen när det är dimma."
        case .dalaHorse: return "Står vid en grusväg med fäbod."
        case .maypole: return "Restes i en by i juni."
        case .moose: return "I skogsbrynet, stor och lugn."
        case .eagle: return "Kretsar högt över fjällen."
        case .crossingDeer: return "Håll ögonen på vägen framför dig."
        case .hare: return "Liten och snabb på gärdet."
        case .sailboat: return "På öppet vatten en lugn dag."
        case .seaStacks: return "Vid en kalkstenskust."
        }
    }

    public var symbol: String {
        switch self {
        case .balloon, .balloons: return "balloon.2.fill"
        case .aurora: return "sparkles"
        case .fairies: return "wand.and.stars"
        case .dalaHorse: return "paintbrush.pointed.fill"
        case .maypole: return "sun.max.fill"
        case .moose, .crossingDeer: return "pawprint.fill"
        case .hare: return "hare.fill"
        case .eagle: return "bird.fill"
        case .sailboat: return "sailboat.fill"
        case .seaStacks: return "mountain.2.fill"
        }
    }

    /// The chance of northern lights on a clear night.
    public static func auroraChance(_ season: Season) -> Double {
        switch season {
        case .winter: return 0.6
        case .autumn: return 0.35
        case .spring: return 0.2
        case .summer: return 0 // the nights are too light
        }
    }

    /// What an actor counts as, and how close it must be to be seen properly (metres).
    static func of(_ a: WildlifeActor) -> (Sighting, Float)? {
        switch a.kind {
        case .balloon: return a.variant == WildlifeMeshes.pedlyVariant ? (.balloon, 600) : nil
        case .moose: return (.moose, 170)
        case .eagle: return (.eagle, 450)
        case .crossingDeer: return (.crossingDeer, 110)
        case .hare: return (.hare, 70)
        case .sailboat: return (.sailboat, 500)
        case .fairy: return (.fairies, 110)
        case .gull, .crow, .deer, .spectator: return nil
        }
    }

    static func of(_ l: Landmark) -> (Sighting, Float)? {
        switch l.kind {
        case .dalaHorse: return (.dalaHorse, 130)
        case .maypole: return (.maypole, 110)
        case .seaStacks: return (.seaStacks, 130)
        default: return nil
        }
    }
}

/// Decides when something has been seen: near enough and in the middle of the picture for a moment.
public struct SightingWatch: Sendable {
    public private(set) var seen: Set<Sighting> = []
    private var time: [Sighting: Double] = [:]
    public static let needed = 0.8

    public init() {}

    /// Call for each candidate every frame with the seconds since the last one.
    public mutating func look(at position: Float3, as what: (Sighting, Float)?, camera: Float3, forward: Float3, dt: Double) {
        guard let (s, reach) = what, !seen.contains(s) else { return }
        let to = position - camera, d = (to * to).sum().squareRoot()
        guard d < reach, d > 1, (to * forward).sum() / d > 0.8 else { return }
        glimpse(s, dt: dt)
    }

    /// Same, for actors and landmarks.
    public mutating func look(at a: WildlifeActor, position: Float3, camera: Float3, forward: Float3, dt: Double) {
        look(at: position, as: Sighting.of(a), camera: camera, forward: forward, dt: dt)
    }

    public mutating func look(at l: Landmark, camera: Float3, forward: Float3, dt: Double) {
        look(at: l.position + Float3(0, 4, 0), as: Sighting.of(l), camera: camera, forward: forward, dt: dt)
    }

    /// Something that is simply there (the sky), or in view right now.
    public mutating func glimpse(_ s: Sighting, dt: Double, needed: Double = SightingWatch.needed) {
        time[s, default: 0] += dt
        if time[s]! >= needed { seen.insert(s) }
    }
}
