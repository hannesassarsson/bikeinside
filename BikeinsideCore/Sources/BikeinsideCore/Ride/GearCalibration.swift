import Foundation

/// Calibrates virtual shifting to the rider and the trainer's physical gear (e.g. a
/// Zwift Cog): ride the neutral gear on the flat and the base ratio is set so that
/// your natural cadence gives a comfortable endurance effort.
public enum GearCalibration {
    /// Fraction of FTP that neutral gear on the flat should feel like at your own cadence.
    public static let targetFraction = 0.6

    /// New base ratio from the power measured on the flat with the current base ratio.
    /// Flat resistance is mostly air, so power ≈ ∝ k³ at a fixed cadence.
    public static func baseRatio(current: Double, measuredPower: Double, ftp: Double) -> Double {
        guard measuredPower > 20, ftp > 0 else { return current }
        let k = pow(targetFraction * ftp / measuredPower, 1.0 / 3.0)
        return min(max(current * k, 0.5), 2.0)
    }

    /// Climb feel answer → new trainer difficulty.
    public enum Feel: Sendable { case tooEasy, right, tooHard }
    public static func difficulty(current: Double, feel: Feel) -> Double {
        switch feel {
        case .tooEasy: return min(1, current + 0.15)
        case .right: return current
        case .tooHard: return max(0.2, current - 0.15)
        }
    }
}
