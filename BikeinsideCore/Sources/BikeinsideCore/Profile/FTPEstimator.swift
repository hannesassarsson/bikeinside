import Foundation

/// Works out FTP from ordinary rides, so the zones follow the rider without a test.
///
/// A ride only proves what you did, not the most you can do. The result is therefore a
/// floor ("at least this much"): good enough to raise the zones by itself, never to lower them.
public enum FTPEstimator {
    public static let ridesNeeded = 3
    public static let windowDays = 60.0

    public enum Source: Equatable, Sendable {
        case test, fiveMinutes, twentyMinutes, wholeRide

        public var label: String {
            switch self {
            case .test: return "ditt FTP-test"
            case .fiveMinutes: return "dina bästa 5 minuter"
            case .twentyMinutes: return "dina bästa 20 minuter"
            case .wholeRide: return "ett långt pass"
            }
        }
    }

    public struct Estimate: Equatable, Sendable {
        public var ftp: Double
        public var source: Source
        /// When the ride behind it was ridden.
        public var date: Date
    }

    /// Rides that say something about fitness: at least 20 minutes of real (not simulated) power.
    public static func usable(_ rides: [RideRecord], now: Date) -> [RideRecord] {
        rides.filter {
            $0.stats.duration >= 1200 && $0.stats.averagePower > 40 && !isSimulated($0)
                && $0.startDate <= now && now.timeIntervalSince($0.startDate) <= windowDays * 86_400
        }
    }

    /// Keyboard power. Older recordings don't say, but there the power stands still at a round
    /// number, so the best five seconds equal the maximum exactly. Legs never do that.
    static func isSimulated(_ r: RideRecord) -> Bool {
        if let s = r.simulatedPower { return s }
        guard let five = r.stats.bestEfforts.first(where: { $0.seconds == 5 }) else { return false }
        return abs(five.watts - Double(r.stats.maxPower)) < 0.001
    }

    /// The strongest evidence in one ride.
    public static func evidence(in r: RideRecord) -> Estimate? {
        func best(_ s: Int) -> Double? { r.stats.bestEfforts.first { $0.seconds == s }?.watts }
        var all: [(Double, Source)] = []
        if let t = r.ftpEstimate { all.append((t, .test)) }
        // 5 minutes is typically ridden at 115–122 % of FTP, 20 minutes at 105 %
        if let w = best(300) { all.append((w * 0.82, .fiveMinutes)) }
        if let w = best(1200) { all.append((w * 0.95, .twentyMinutes)) }
        if r.stats.duration >= 3000 { all.append((r.stats.averagePower, .wholeRide)) }
        // above 6.5 W/kg is a sensor fault rather than a rider
        let top = all.filter { $0.0 <= 6.5 * r.riderWeightKg }.max { $0.0 < $1.0 }
        return top.map { Estimate(ftp: $0.0.rounded(), source: $0.1, date: r.startDate) }
    }

    /// Best evidence from the last 60 days, or nil until there are enough rides (a test counts at once).
    public static func estimate(from rides: [RideRecord], now: Date = Date()) -> Estimate? {
        let ok = usable(rides, now: now)
        guard ok.count >= ridesNeeded || ok.contains(where: { $0.ftpEstimate != nil }) else { return nil }
        return ok.compactMap(evidence).max { $0.ftp < $1.ftp }
    }

    /// A higher FTP to switch to by itself, if rides since `since` (when FTP was last set) prove one.
    public static func raise(current: Double, rides: [RideRecord], since: Date?, now: Date = Date()) -> Estimate? {
        guard usable(rides, now: now).count >= ridesNeeded else { return nil }
        let fresh = usable(rides, now: now).filter { r in since.map { r.startDate > $0 } ?? true }
        guard let e = fresh.compactMap(evidence).max(by: { $0.ftp < $1.ftp }), e.ftp >= current * 1.015 else { return nil }
        return e
    }
}
