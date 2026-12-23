import Foundation

/// Decides when to take automatic photos during a ride: just after the big
/// moments (a climb or sprint finished, a personal best) and now and then on a
/// long stretch without any, never too often and never too many.
public struct RidePhotoPlanner: Sendable {
    public enum Moment: Sendable, Equatable {
        case segmentFinished(personalBest: Bool)
        case manual
    }

    /// At most this many automatic photos per ride (manual ones are not limited).
    public var maxAutomatic: Int
    /// Seconds between automatic photos.
    public var minGap: Double
    /// A photo on a quiet stretch after this many seconds without one.
    public var interval: Double
    /// Delay after a moment, so the photo catches the celebration on screen.
    public var delay: Double

    public private(set) var automaticTaken = 0
    private var lastAt: Double?
    private var pendingAt: Double?
    private var pendingManual = false

    public init(maxAutomatic: Int = 10, minGap: Double = 90, interval: Double = 12 * 60, delay: Double = 1.6) {
        self.maxAutomatic = maxAutomatic
        self.minGap = minGap
        self.interval = interval
        self.delay = delay
    }

    /// Something happened at `elapsed` seconds of ride time.
    public mutating func note(_ moment: Moment, at elapsed: Double) {
        switch moment {
        case .manual:
            pendingAt = elapsed
            pendingManual = true
        case .segmentFinished:
            guard automaticTaken < maxAutomatic, pendingAt == nil else { return }
            if let last = lastAt, elapsed + delay - last < minGap { return }
            pendingAt = elapsed + delay
        }
    }

    /// Call every frame (or second). True when a photo should be taken now.
    public mutating func shouldCapture(at elapsed: Double, riding: Bool) -> Bool {
        guard let manual = due(at: elapsed, riding: riding) else { return false }
        if !manual { automaticTaken += 1 }
        return true
    }

    /// nil, or whether the photo due now was asked for by the rider.
    private mutating func due(at elapsed: Double, riding: Bool) -> Bool? {
        if pendingAt == nil, riding, automaticTaken < maxAutomatic, elapsed >= 180,
           elapsed - (lastAt ?? 0) >= interval {
            pendingAt = elapsed
        }
        guard let at = pendingAt, elapsed >= at else { return nil }
        let manual = pendingManual
        pendingAt = nil
        pendingManual = false
        lastAt = elapsed
        return manual
    }
}
