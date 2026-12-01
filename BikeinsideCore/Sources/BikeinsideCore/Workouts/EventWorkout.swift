import Foundation

/// The workout format shared with the web app (`pedly_events.workout`): plain steps with
/// targets as fractions of FTP, so everyone in a group session rides their own watts.
public struct EventWorkout: Codable, Equatable, Sendable {
    public struct Step: Codable, Equatable, Sendable {
        public var kind: String
        public var seconds: Double
        /// Fraction of FTP at the start and end of the step (equal = steady).
        public var start: Double
        public var end: Double
        public var label: String

        public init(kind: String, seconds: Double, start: Double, end: Double, label: String) {
            self.kind = kind
            self.seconds = seconds
            self.start = start
            self.end = end
            self.label = label
        }
    }

    public var name: String
    public var steps: [Step]

    public init(name: String, steps: [Step]) {
        self.name = name
        self.steps = steps
    }

    /// From an app workout (absolute-watt targets are converted with `ftp`).
    public init(_ w: Workout, ftp: Double = 250) {
        name = w.name
        steps = w.steps.map { s in
            Step(kind: s.kind.rawValue, seconds: s.duration, start: s.start.fraction(ftp: ftp), end: s.end.fraction(ftp: ftp), label: s.label)
        }
    }

    /// As an app workout. Unknown kinds become steady; values are kept within sane bounds.
    public func workout(id: String) -> Workout {
        let steps = self.steps.prefix(200).map { s in
            WorkoutStep(kind: WorkoutStep.Kind(rawValue: s.kind) ?? .steady,
                        duration: min(max(s.seconds, 5), 4 * 3600),
                        start: .ftp(min(max(s.start, 0.2), 3)), end: .ftp(min(max(s.end, 0.2), 3)),
                        label: String(s.label.prefix(40)))
        }
        return Workout(id: id, name: String(name.prefix(60)), summary: "Gruppass", category: .custom, steps: steps)
    }
}
