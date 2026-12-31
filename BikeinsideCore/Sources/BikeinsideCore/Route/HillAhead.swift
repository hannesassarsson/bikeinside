import Foundation

/// The hill you are on, or the next one coming up.
public struct HillAhead: Equatable, Sendable {
    /// Metres until it starts; 0 when you are on it.
    public var distance: Double
    /// Average grade from its start (or from here) to the top.
    public var grade: Double
    /// Metres of climbing road left.
    public var length: Double

    public init(distance: Double, grade: Double, length: Double) {
        self.distance = distance
        self.grade = grade
        self.length = length
    }
}

extension Route {
    /// Finds a real hill (at least 3 % and 5 m up) here or within `range` metres.
    /// While one is already `showing`, a gentler stretch still counts, so the display
    /// doesn't flicker on and off.
    public func hillAhead(from d: Double, within range: Double = 400, showing: Bool = false) -> HillAhead? {
        let window = 100.0, step = 20.0
        let end = finishDistance ?? (isLoop ? Double.infinity : length)
        let threshold = showing ? 0.02 : 0.03
        var x = d
        while x <= d + range, x + window <= end {
            if averageGrade(from: x, to: x + window) >= threshold {
                var top = x + window
                while top - x < 10_000, top + step <= end,
                      averageGrade(from: top - window + step, to: top + step) >= 0.015 { top += step }
                let onIt = x - d < step
                let from = onIt ? d : x
                let gain = sample(at: top).elevation - sample(at: from).elevation
                if gain >= 5 || (showing && onIt) {
                    return HillAhead(distance: onIt ? 0 : x - d, grade: gain / (top - from), length: top - from)
                }
                x = top // just a bump: look past it
            }
            x += step
        }
        return nil
    }
}
