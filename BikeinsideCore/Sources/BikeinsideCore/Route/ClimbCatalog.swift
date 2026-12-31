import Foundation

/// How hard a climb is, from its height gain and steepness.
public enum ClimbCategory: Int, Sendable, CaseIterable, Comparable {
    case hc = 0, cat1, cat2, cat3, cat4

    public var label: String {
        switch self {
        case .hc: return "HC"
        case .cat1: return "Kat 1"
        case .cat2: return "Kat 2"
        case .cat3: return "Kat 3"
        case .cat4: return "Kat 4"
        }
    }

    /// Points = gain (m) × average grade (%). The scale suits the climbs in
    /// Pedly: a 300 m mountain climb is HC, a short village hill Kat 4.
    public static func of(gain: Double, averageGrade: Double) -> ClimbCategory {
        let points = max(0, gain) * max(0, averageGrade * 100)
        switch points {
        case 1800...: return .hc
        case 1200..<1800: return .cat1
        case 700..<1200: return .cat2
        case 300..<700: return .cat3
        default: return .cat4
        }
    }

    public static func < (a: ClimbCategory, b: ClimbCategory) -> Bool { a.rawValue < b.rawValue }
}

/// A named climb in one of the worlds.
public struct ClimbInfo: Sendable, Identifiable, Equatable {
    /// The climb's segment id (same as on the leaderboards).
    public let id: String
    public let routeId: String
    public let routeName: String
    public let name: String
    public let theme: SceneryTheme
    public let surface: RoadSurface
    public let length: Double
    public let gain: Double
    public let averageGrade: Double
    public let maxGrade: Double
    public let topElevation: Double
    public let category: ClimbCategory
    /// Elevation from the foot to the top, evenly spaced (for small charts).
    public let profile: [Double]

    /// Route id that rides just this climb.
    public var challengeRouteId: String { RouteLibrary.climbPrefix + id }

    /// About how long the climb takes at a steady `power` (steady speed on each slice).
    public func estimatedSeconds(rider: RiderProfile, power: Double) -> Double {
        let params = PhysicsParameters(rider: rider, crr: surface.crr)
        let slice = length / Double(profile.count - 1)
        var t = 0.0
        for i in 1..<profile.count {
            let grade = (profile[i] - profile[i - 1]) / slice
            t += slice / max(0.5, CyclingPhysics.steadyStateSpeed(power: power, grade: grade, params: params))
        }
        return t
    }
}

public enum ClimbCatalog {
    /// Climbs on a route, in route order.
    public static func climbs(in route: Route) -> [ClimbInfo] {
        route.segments.filter { $0.kind == .climb }.map { seg in
            let n = max(2, Int(seg.length / 20))
            let profile = (0...n).map { route.sample(at: seg.startDistance + seg.length * Double($0) / Double(n)).elevation }
            let i0 = Int(seg.startDistance / route.spacing), i1 = Int(seg.endDistance / route.spacing)
            var steepest = 0.0
            for i in i0...i1 { steepest = max(steepest, route.grades[i % route.grades.count]) }
            let gain = profile.last! - profile.first!
            let avg = gain / seg.length
            return ClimbInfo(
                id: seg.id, routeId: route.id, routeName: route.name, name: seg.name, theme: route.theme, surface: route.surface,
                length: seg.length, gain: gain, averageGrade: avg, maxGrade: steepest, topElevation: profile.max()!,
                category: .of(gain: gain, averageGrade: avg), profile: profile)
        }
    }

    /// Every climb in the built-in worlds (ridden the normal way), hardest first.
    public static let all: [ClimbInfo] = RouteLibrary.all
        .flatMap { climbs(in: RouteBuilder.build($0)) }
        .sorted { ($0.category, -$0.gain) < ($1.category, -$1.gain) }
}

extension Route {
    /// The same world, but the ride starts `runIn` metres before the foot of
    /// `segment` and ends `runOut` metres past the top. Only that climb is timed,
    /// under its usual segment id, so the time counts on its leaderboard.
    public func climbChallenge(_ segment: RouteSegment, runIn: Double = 400, runOut: Double = 150) -> Route {
        precondition(isLoop, "climb challenges are cut from loops")
        let n = points.count
        let start = ((Int(((segment.startDistance - runIn) / spacing).rounded()) % n) + n) % n
        func rotate<T>(_ a: [T]) -> [T] { Array(a[start...] + a[..<start]) }
        let offset = Double(start) * spacing
        func shifted(_ d: Double) -> Double { normalize(d - offset) }
        let climb = RouteSegment(id: segment.id, name: segment.name, kind: .climb,
                                 startDistance: shifted(segment.startDistance), endDistance: shifted(segment.startDistance) + segment.length)
        let finish = min(climb.endDistance + runOut, length - spacing)
        let rotated = rotate(points)
        var ascent = 0.0
        for i in 0..<Int(finish / spacing) where rotated[i + 1].y > rotated[i].y { ascent += rotated[i + 1].y - rotated[i].y }
        let feats = features.map { f -> RouteFeature in
            var g = f
            g.routeDistance = shifted(f.routeDistance)
            return g
        }
        return Route(
            id: RouteLibrary.climbPrefix + segment.id, name: segment.name,
            summary: "Bara backen: \(segment.name) på \(name). Start vid foten, mål på toppen.",
            theme: theme, isLoop: true, seed: seed, spacing: spacing, points: rotated, grades: rotate(grades),
            headings: rotate(headings), length: length, totalAscent: ascent, segments: [climb], waterLevel: waterLevel,
            surface: surface, features: feats, sceneryDensity: sceneryDensity, finishDistance: finish, place: place)
    }
}

extension RouteLibrary {
    /// Route ids for "just this climb" start with this, then the climb's segment id.
    public static let climbPrefix = "backe-"

    /// Builds a "just this climb" route from its id (`backe-<segment id>`).
    public static func climbChallenge(id: String) -> Route? {
        guard id.hasPrefix(climbPrefix) else { return nil }
        let segmentId = String(id.dropFirst(climbPrefix.count))
        guard let r = segmentId.range(of: "-climb-", options: .backwards),
              let bp = blueprint(id: String(segmentId[..<r.lowerBound])) else { return nil }
        let route = RouteBuilder.build(bp)
        guard let seg = route.segments.first(where: { $0.id == segmentId && $0.kind == .climb }) else { return nil }
        return route.climbChallenge(seg)
    }
}

/// What kind of ride a route is, for filtering the world list.
public enum RouteTerrain: String, Sendable, CaseIterable {
    case flat, rolling, hilly

    public var label: String {
        switch self {
        case .flat: return "Platt"
        case .rolling: return "Kuperat"
        case .hilly: return "Backigt"
        }
    }

    /// From the climbing per kilometre: under 6 m/km is flat, 17 m/km or more is hilly.
    public static func of(_ route: Route) -> RouteTerrain {
        let perKm = route.totalAscent / max(route.length, 1) * 1000
        switch perKm {
        case ..<6: return .flat
        case ..<17: return .rolling
        default: return .hilly
        }
    }
}

extension Route {
    public var terrain: RouteTerrain { .of(self) }
    /// Metres of climbing per kilometre.
    public var climbingPerKm: Double { totalAscent / max(length, 1) * 1000 }
    /// The hardest climb on the route, if any.
    public var hardestClimb: ClimbCategory? { ClimbCatalog.climbs(in: self).map(\.category).min() }
}

extension ClimbCatalog {
    /// The week's featured climb: the same for everyone in a given ISO week, and a
    /// different one each week, cycling through every climb before repeating.
    public static func climbOfTheWeek(for date: Date) -> ClimbInfo {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "Europe/Stockholm") ?? .current
        let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        let week = (c.yearForWeekOfYear ?? 2026) * 53 + (c.weekOfYear ?? 1)
        // a fixed shuffle so hard and easy weeks alternate rather than run in catalogue order
        let n = all.count
        let step = (1...n).reversed().first { $0 > n / 3 && gcd($0, n) == 1 } ?? 1
        return all[(week * step) % n]
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
}

extension ClimbCatalog {
    private static let byId: [String: ClimbInfo] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    /// The catalogued climb with this segment id, if any.
    public static func info(id: String) -> ClimbInfo? { byId[id] }
}

extension ClimbInfo {
    /// Climbing speed in vertical metres per hour (VAM) for a time up this climb.
    public func vam(seconds: Double) -> Double { seconds > 0 ? gain / seconds * 3600 : 0 }
}
