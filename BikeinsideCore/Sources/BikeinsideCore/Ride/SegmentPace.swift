import Foundation

/// Live comparison on a segment: where you'd finish, and how you stand against a
/// target time (record, personal best) at this point, assuming an even pace.
public enum SegmentPace {
    /// Projected finish time, once enough of the segment is done to say anything.
    public static func projected(seconds: Double, progress: Double) -> Double? {
        guard progress >= 0.1, seconds > 0 else { return nil }
        return seconds / progress
    }

    /// 1-based place a time would get among other riders' times.
    public static func rank(of time: Double, among times: [Double]) -> Int {
        1 + times.filter { $0 < time }.count
    }

    /// Seconds behind (positive) or ahead (negative) of someone who rides `target`
    /// at an even pace, at the current progress.
    public static func gap(seconds: Double, progress: Double, target: Double) -> Double {
        seconds - target * min(max(progress, 0), 1)
    }

    /// How far along the segment someone riding `target` would be after `seconds` (0…1).
    public static func position(seconds: Double, target: Double) -> Double {
        target > 0 ? min(max(seconds / target, 0), 1) : 0
    }
}
