import BikeinsideCore
import SwiftUI

/// Full look at a workout before riding it: the whole intensity profile,
/// time per zone, every step in watts and how it went last time.
struct WorkoutPreview: View {
    let workout: Workout
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let ftp = model.profile.ftp
        let zones = zoneSeconds(ftp: ftp)
        let total = max(zones.values.reduce(0, +), 1)
        let last = model.history.first { $0.workoutName == workout.name }
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(workout.name).font(.system(size: 28, weight: .heavy, design: .rounded))
                    Text(workout.summary).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(SecondaryButtonStyle(horizontalPadding: 11))
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 10) {
                HeaderStat(symbol: "clock", value: Format.duration(workout.duration), unit: "")
                HeaderStat(symbol: "flame.fill", value: "\(Int(workout.estimatedTSS(ftp: ftp)))", unit: "TSS")
                HeaderStat(symbol: "gauge.with.dots.needle.50percent", value: Format.number(intensityFactor(ftp: ftp), decimals: 2), unit: "IF")
                HeaderStat(symbol: "bolt.fill", value: "\(Int(maxTarget(ftp: ftp).rounded()))", unit: "W max")
            }

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    WorkoutChart(workout: workout, ftp: ftp)
                        .frame(height: 130)
                    // time in each zone as one stacked bar
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            ForEach(PowerZone.allCases, id: \.self) { z in
                                let secs = zones[z] ?? 0
                                if secs > 0 {
                                    Rectangle().fill(Theme.zoneColor(z))
                                        .frame(width: max(2, geo.size.width * secs / total - 2))
                                        .help("Z\(z.rawValue): \(Format.duration(secs))")
                                }
                            }
                        }
                    }
                    .frame(height: 10)
                    .clipShape(Capsule())
                    HStack(spacing: 12) {
                        ForEach(PowerZone.allCases, id: \.self) { z in
                            if let secs = zones[z], secs > 0 {
                                HStack(spacing: 4) {
                                    Circle().fill(Theme.zoneColor(z)).frame(width: 7, height: 7)
                                    Text("Z\(z.rawValue) \(Format.duration(secs))")
                                }
                            }
                        }
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                }
            }

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(workout.steps.enumerated()), id: \.offset) { i, s in
                        HStack {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(s.isFree ? Color.gray : Theme.zoneColor(power: s.start.watts(ftp: ftp), ftp: ftp))
                                .frame(width: 5, height: 26)
                            Text(s.label).font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Text(Format.duration(s.duration)).foregroundStyle(Theme.textSecondary).frame(width: 60, alignment: .trailing)
                            Text(targetText(s, ftp: ftp))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .frame(width: 110, alignment: .trailing)
                            if let r = last?.intervals?.first(where: { $0.index == i }) {
                                Text("förra: \(Int(r.averagePower.rounded())) W")
                                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                                    .frame(width: 90, alignment: .trailing)
                            }
                        }
                        .monospacedDigit()
                        .padding(.vertical, 3)
                    }
                }
            }
            .frame(maxHeight: 240)

            HStack {
                if let last {
                    Label("Senast: \(Format.date(last.startDate)) · \(Int(last.stats.averagePower)) W snitt", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Välj passet") {
                    model.selectedWorkoutId = workout.id
                    model.section = .ride
                    dismiss()
                }
                .buttonStyle(SecondaryButtonStyle())
                Button {
                    model.selectedWorkoutId = workout.id
                    dismiss()
                    model.startRide()
                } label: {
                    Label("Starta nu", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 720)
        .background(Theme.pageBackground)
    }

    private func targetText(_ s: WorkoutStep, ftp: Double) -> String {
        if s.isFree { return "fritt" }
        let a = Int(s.start.watts(ftp: ftp).rounded()), b = Int(s.end.watts(ftp: ftp).rounded())
        return a == b ? "\(a) W" : "\(a)→\(b) W"
    }

    private func zoneSeconds(ftp: Double) -> [PowerZone: Double] {
        var out: [PowerZone: Double] = [:]
        var t = 0.0
        while t < workout.duration {
            if let w = workout.targetWatts(at: t, ftp: ftp) {
                out[PowerZone.zone(power: w, ftp: ftp), default: 0] += 5
            }
            t += 5
        }
        return out
    }

    private func maxTarget(ftp: Double) -> Double {
        workout.steps.map { max($0.start.watts(ftp: ftp), $0.end.watts(ftp: ftp)) }.max() ?? 0
    }

    /// Normalised-power style intensity of the plan (4th-power mean of the targets ÷ FTP).
    private func intensityFactor(ftp: Double) -> Double {
        guard ftp > 0 else { return 0 }
        var sum = 0.0, n = 0.0, t = 0.0
        while t < workout.duration {
            if let w = workout.targetWatts(at: t, ftp: ftp) { sum += pow(w / ftp, 4); n += 1 }
            t += 5
        }
        return n > 0 ? pow(sum / n, 0.25) : 0
    }
}
