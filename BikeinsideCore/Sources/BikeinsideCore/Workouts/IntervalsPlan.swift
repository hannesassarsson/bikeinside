import Foundation

/// Planned workouts from the intervals.icu calendar (`GET /api/v1/athlete/0/events`).
/// Each event's structured workout (`workout_doc`) becomes a Pedly workout.
/// Steps whose target isn't power (heart rate or pace only) become free steps.
public enum IntervalsPlan {
    public struct Planned: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        /// Local start date, "yyyy-MM-dd".
        public var date: String
        /// Nil when the event has no structured steps Pedly can ride.
        public var workout: Workout?
        public var note: String?
    }

    public enum ParseError: Error { case notAList }

    /// Parses the events list; keeps only cycling workouts.
    public static func parseEvents(_ data: Data) throws -> [Planned] {
        guard let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw ParseError.notAList }
        var out: [Planned] = []
        for e in list {
            guard (e["category"] as? String)?.uppercased() == "WORKOUT" else { continue }
            if let type = e["type"] as? String, !["ride", "virtualride", "gravelride", "mountainbikeride"].contains(type.lowercased()) {
                continue
            }
            let id = (e["id"].map { "\($0)" }) ?? UUID().uuidString
            let name = (e["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Dagens pass"
            let date = String(((e["start_date_local"] as? String) ?? "").prefix(10))
            let note = (e["description"] as? String).flatMap { d -> String? in
                let first = d.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespaces)
                return (first?.isEmpty ?? true) ? nil : first
            }
            var workout: Workout?
            if let doc = e["workout_doc"] as? [String: Any], let steps = doc["steps"] as? [Any] {
                workout = makeWorkout(steps: steps, ftp: number(doc["ftp"]), id: "intervals-\(id)", name: name, summary: note)
            }
            out.append(Planned(id: id, name: name, date: date, workout: workout, note: note))
        }
        return out
    }

    /// Builds a workout from `workout_doc.steps`. Nil if there's nothing to ride.
    public static func makeWorkout(steps: [Any], ftp: Double?, id: String, name: String, summary: String?) -> Workout? {
        var out: [WorkoutStep] = []
        flatten(steps, ftp: ftp, into: &out, depth: 0)
        guard !out.isEmpty, out.reduce(0, { $0 + $1.duration }) >= 60 else { return nil }
        return Workout(id: id, name: name, summary: summary ?? "Planerat i intervals.icu", category: .custom, steps: out)
    }

    /// Typical middle of each Coggan power zone (Z1–Z7), as a fraction of FTP.
    static let zoneMiddles = [0.45, 0.65, 0.83, 0.98, 1.13, 1.35, 1.6]

    private static func flatten(_ steps: [Any], ftp: Double?, into out: inout [WorkoutStep], depth: Int) {
        guard depth < 4 else { return }
        for case let s as [String: Any] in steps {
            if let inner = s["steps"] as? [Any] {
                let reps = max(1, min(Int(number(s["reps"]) ?? 1), 50))
                for _ in 0..<reps { flatten(inner, ftp: ftp, into: &out, depth: depth + 1) }
                continue
            }
            guard let duration = number(s["duration"]), duration > 0, duration < 6 * 3600 else { continue }
            let text = (s["text"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let cadence = (s["cadence"] as? [String: Any]).flatMap { number($0["value"] ?? $0["start"]) }.map { Int($0) }
            let warm = s["warmup"] as? Bool == true, cool = s["cooldown"] as? Bool == true
            guard s["freeride"] as? Bool != true, let p = s["power"] as? [String: Any], let t = targets(p, ftp: ftp) else {
                out.append(WorkoutStep(kind: .free, duration: duration, start: .ftp(0.6), cadence: cadence, label: text ?? "Fritt"))
                continue
            }
            let (a, b) = t
            let mid = (a.fraction(ftp: ftp ?? 250) + b.fraction(ftp: ftp ?? 250)) / 2
            let kind: WorkoutStep.Kind
            if warm { kind = .warmup } else if cool { kind = .cooldown } else if a != b { kind = .ramp }
            else if mid >= 0.8 { kind = .work } else if mid < 0.6 { kind = .recovery } else { kind = .steady }
            let label = text ?? {
                switch kind {
                case .warmup: return "Uppvärmning"
                case .cooldown: return "Nedvarvning"
                case .work: return "Intervall"
                case .recovery: return "Vila"
                case .ramp: return "Ramp"
                default: return "Jämnt"
                }
            }()
            out.append(WorkoutStep(kind: kind, duration: duration, start: a, end: b, cadence: cadence, label: label))
        }
    }

    /// Start and end targets of a power block; nil for units Pedly can't ride (e.g. % of best power).
    private static func targets(_ p: [String: Any], ftp: Double?) -> (PowerTarget, PowerTarget)? {
        let units = ((p["units"] as? String) ?? "%ftp").lowercased()
        let v = number(p["value"]), a = number(p["start"]) ?? v, b = number(p["end"]) ?? v
        guard let a, let b else { return nil }
        func target(_ x: Double) -> PowerTarget? {
            switch units {
            case "%ftp": return x > 0 && x < 400 ? .ftp(x / 100) : nil
            case "w": return x > 0 && x < 2500 ? .watts(x) : nil
            case "power_zone":
                let z = Int(x.rounded())
                return (1...7).contains(z) ? .ftp(zoneMiddles[z - 1]) : nil
            default: return nil
            }
        }
        guard let ta = target(a), let tb = target(b) else { return nil }
        return (ta, tb)
    }

    private static func number(_ v: Any?) -> Double? {
        switch v {
        case let d as Double: return d
        case let i as Int: return Double(i)
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }
}
