import BikeinsideCore
import SwiftUI

/// Interval-by-interval result of a workout, with last time's numbers alongside.
struct IntervalResultsCard: View {
    let intervals: [IntervalResult]
    let previous: [IntervalResult]?
    let ftp: Double

    var body: some View {
        let efforts = intervals.filter(\.isEffort)
        let rows = efforts.isEmpty ? intervals : efforts
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Intervaller")
            Card {
                VStack(spacing: 10) {
                    HStack {
                        Text("").frame(width: 120, alignment: .leading)
                        Text("MÅL").frame(width: 60, alignment: .trailing)
                        Text("SNITT").frame(width: 60, alignment: .trailing)
                        Text("").frame(maxWidth: .infinity)
                        Text("PULS").frame(width: 50, alignment: .trailing)
                        if previous != nil { Text("FÖRRA").frame(width: 70, alignment: .trailing) }
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    ForEach(Array(rows.enumerated()), id: \.element.index) { n, r in
                        row(r, number: n + 1)
                            .appear(delay: 0.05 * Double(n))
                    }
                }
            }
        }
    }

    private func row(_ r: IntervalResult, number: Int) -> some View {
        let c = r.compliance
        let good = c >= 0.95 && c <= 1.06
        let prev = previous?.first { $0.index == r.index }
        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(r.isEffort ? "Intervall \(number)" : r.label).font(.system(size: 13, weight: .bold))
                Text(Format.duration(r.seconds)).font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 120, alignment: .leading)
            Text("\(Int(r.targetWatts.rounded()))").frame(width: 60, alignment: .trailing).foregroundStyle(Theme.textSecondary)
            Text("\(Int(r.averagePower.rounded()))")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.zoneColor(power: r.averagePower, ftp: ftp))
                .frame(width: 60, alignment: .trailing)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule().fill(good ? Theme.good : Theme.warn)
                        .frame(width: geo.size.width * min(c, 1.2) / 1.2)
                    // the target mark sits at 100 %
                    Rectangle().fill(.white.opacity(0.6)).frame(width: 2).offset(x: geo.size.width / 1.2 - 1)
                }
            }
            .frame(height: 8)
            .padding(.horizontal, 10)
            .help("\(Int((c * 100).rounded())) % av målet")
            Text(r.averageHeartRate.map { "\(Int($0.rounded()))" } ?? "–")
                .foregroundStyle(Theme.heart)
                .frame(width: 50, alignment: .trailing)
            if previous != nil {
                Group {
                    if let p = prev {
                        let d = r.averagePower - p.averagePower
                        Text("\(Int(p.averagePower.rounded())) \(d >= 0 ? "↑" : "↓")")
                            .foregroundStyle(abs(d) < 2 ? Theme.textSecondary : (d > 0 ? Theme.good : Theme.warn))
                    } else {
                        Text("–").foregroundStyle(Theme.textSecondary)
                    }
                }
                .frame(width: 70, alignment: .trailing)
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .monospacedDigit()
    }
}

/// This ride next to the last comparable one: the same workout, or the same
/// route ridden freely.
struct ComparisonCard: View {
    let record: RideRecord
    let previous: RideRecord

    var body: some View {
        let a = record.stats, b = previous.stats
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(record.workoutName != nil ? "Jämfört med förra gången du körde passet" : "Jämfört med förra gången på \(record.routeName)")
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Förra gången: \(Format.date(previous.startDate))")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    HStack(spacing: 12) {
                        DeltaTile(title: "Snitteffekt", now: a.averagePower, then: b.averagePower, unit: "W")
                        DeltaTile(title: "Normaliserad", now: a.normalizedPower, then: b.normalizedPower, unit: "W")
                        if let hrA = a.averageHeartRate, let hrB = b.averageHeartRate {
                            // lower pulse for the same work = fitter
                            DeltaTile(title: "Snittpuls", now: Double(hrA), then: Double(hrB), unit: "bpm", lowerIsBetter: true)
                        }
                        if record.workoutName == nil {
                            DeltaTile(title: "Snittfart", now: a.averageSpeed * 3.6, then: b.averageSpeed * 3.6, unit: "km/h", decimals: 1)
                        } else {
                            DeltaTile(title: "TSS", now: a.tss, then: b.tss, unit: "")
                        }
                    }
                    if let verdict {
                        Label(verdict.text, systemImage: verdict.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(verdict.color)
                    }
                }
            }
        }
    }

    /// One plain-language takeaway.
    private var verdict: (text: String, symbol: String, color: Color)? {
        let a = record.stats, b = previous.stats
        if let hrA = a.averageHeartRate, let hrB = b.averageHeartRate, b.normalizedPower > 0, hrB > 0 {
            // watts per heartbeat: efficiency
            let effNow = a.normalizedPower / Double(hrA), effThen = b.normalizedPower / Double(hrB)
            let change = (effNow / effThen - 1) * 100
            if change > 2 { return ("Mer watt per hjärtslag än förra gången (+\(Int(change.rounded())) %) – formen går uppåt.", "arrow.up.heart.fill", Theme.good) }
            if change < -4 { return ("Pulsen var högre för samma arbete. Trött, varmt eller dags för vila?", "bed.double.fill", Theme.warn) }
        }
        let d = a.normalizedPower - b.normalizedPower
        if d > 3 { return ("Starkare än förra gången: +\(Int(d.rounded())) W normaliserad effekt.", "bolt.fill", Theme.good) }
        if d < -5 { return ("Lite lugnare än förra gången (\(Int(d.rounded())) W).", "tortoise.fill", Theme.textSecondary) }
        return ("Jämnt med förra gången.", "equal.circle.fill", Theme.textSecondary)
    }
}

struct DeltaTile: View {
    let title: String
    let now: Double
    let then: Double
    let unit: String
    var decimals = 0
    var lowerIsBetter = false

    var body: some View {
        let d = now - then
        let better = lowerIsBetter ? d < 0 : d > 0
        let neutral = abs(d) < (decimals > 0 ? 0.15 : 1.5)
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold)).tracking(0.6)
                .foregroundStyle(Theme.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Format.number(now, decimals: decimals))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text(unit).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            }
            Label("\(d >= 0 ? "+" : "−")\(Format.number(abs(d), decimals: decimals)) \(unit)",
                  systemImage: neutral ? "equal" : (d > 0 ? "arrow.up.right" : "arrow.down.right"))
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(neutral ? Theme.textSecondary : (better ? Theme.good : Theme.warn))
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension AppModel {
    /// The most recent earlier ride to compare with: same workout, or the same
    /// route ridden freely over a similar distance.
    func previousComparable(to r: RideRecord) -> RideRecord? {
        history.first { h in
            guard h.id != r.id, h.startDate < r.startDate else { return false }
            if let w = r.workoutName { return h.workoutName == w }
            return h.workoutName == nil && h.routeId == r.routeId
                && abs(h.stats.distance - r.stats.distance) < max(1000, r.stats.distance * 0.15)
        }
    }
}
