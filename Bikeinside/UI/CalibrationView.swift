import BikeinsideCore
import SwiftUI

/// Guided trainer calibration: optional spin down, then "gear feel" (ride the neutral
/// gear on the flat so virtual shifting fits your cadence and the physical cog), then
/// "climb feel" (a short 5 % section you rate). Saves gear base ratio and trainer feel.
@MainActor
@Observable
final class CalibrationModel {
    enum Step: Int { case intro, spinDown, gearFeel, climbFeel, done }

    private let model: AppModel
    var step: Step = .intro
    /// Seconds into the current timed step.
    private(set) var elapsed = 0.0
    private(set) var power: Double = 0
    private(set) var cadence: Double = 0
    private var samples: [Double] = []
    private(set) var measured: Double?
    private(set) var newBaseRatio: Double
    private(set) var newDifficulty: Double
    private var loop: Task<Void, Never>?

    static let gearDuration = 45.0
    static let gearSettle = 15.0
    static let climbDuration = 30.0

    init(model: AppModel) {
        self.model = model
        newBaseRatio = model.settings.gearBaseRatio
        newDifficulty = model.settings.trainerDifficulty
    }

    func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick(0.1)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func stop() {
        loop?.cancel()
        model.bluetooth.setTrainerTarget(.none)
    }

    func go(_ s: Step) {
        step = s
        elapsed = 0
        samples = []
        if s == .spinDown { model.bluetooth.startSpinDown() }
    }

    func rate(_ feel: GearCalibration.Feel) {
        newDifficulty = GearCalibration.difficulty(current: newDifficulty, feel: feel)
        if feel == .right {
            go(.done)
        } else {
            go(.climbFeel) // try the new setting
        }
    }

    func save() {
        model.settings.gearBaseRatio = newBaseRatio
        model.settings.trainerDifficulty = newDifficulty
    }

    /// Flat-road/climb resistance as the ride engine would send it in neutral gear.
    private func target(grade: Double) -> TrainerTarget {
        let profile = model.profile
        let crr = RoadSurface.asphalt.crr
        let k = newBaseRatio
        let cw = 0.5 * 1.2 * profile.cda * k * k * k
        let g = (k * (grade + crr) - crr) * 100
        return .simulation(gradePercent: Interp.clamp(g, -15, 20), crr: crr, windResistance: min(cw, 2.54))
    }

    private func tick(_ dt: Double) {
        let bt = model.bluetooth
        let i = bt.inputs()
        power = i.power ?? 0
        cadence = i.cadence ?? 0
        switch step {
        case .intro, .done:
            bt.setTrainerTarget(.none)
        case .spinDown:
            bt.pump()
        case .gearFeel:
            bt.setTrainerTarget(target(grade: 0))
            if cadence >= 55, power > 20 { elapsed += dt } // the clock runs while you pedal
            if elapsed > Self.gearSettle, cadence >= 55 { samples.append(power) }
            if elapsed >= Self.gearDuration, !samples.isEmpty {
                let avg = samples.reduce(0, +) / Double(samples.count)
                measured = avg
                newBaseRatio = GearCalibration.baseRatio(current: newBaseRatio, measuredPower: avg, ftp: model.profile.ftp)
                go(.climbFeel)
            }
        case .climbFeel:
            bt.setTrainerTarget(target(grade: 0.05 * newDifficulty))
            if power > 20 { elapsed += dt }
        }
    }
}

struct CalibrationView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var cal: CalibrationModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Kalibrera trainern").font(.system(size: 26, weight: .heavy, design: .rounded))
                Spacer()
                Button { close() } label: { Image(systemName: "xmark") }
                    .buttonStyle(SecondaryButtonStyle(horizontalPadding: 11))
                    .keyboardShortcut(.cancelAction)
            }
            if let cal {
                StepDots(current: cal.step.rawValue)
                content(cal)
                    .id(cal.step)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            }
        }
        .padding(26)
        .frame(width: 620, height: 470, alignment: .top)
        .background(Theme.pageBackground)
        .animation(Motion.smooth, value: cal?.step)
        .onAppear {
            let c = CalibrationModel(model: app)
            cal = c
            c.start()
        }
        .onDisappear { cal?.stop() }
    }

    private func close() {
        cal?.stop()
        dismiss()
    }

    @ViewBuilder
    private func content(_ c: CalibrationModel) -> some View {
        let bt = app.bluetooth
        switch c.step {
        case .intro:
            VStack(alignment: .leading, spacing: 12) {
                Text("Tre korta steg, cirka fyra minuter:").font(.system(size: 15, weight: .semibold))
                Label("Spindown – trainern mäter sitt eget motstånd (valfritt).", systemImage: "arrow.clockwise.circle")
                Label("Växelkänsla – trampa lugnt 45 s i växel 12 så anpassas de virtuella växlarna till dig och din kassett/Cog.", systemImage: "gearshape.2")
                Label("Backkänsla – 30 s i en 5 %-backe som du betygsätter.", systemImage: "mountain.2")
                Text("Pedly använder din FTP (\(Int(app.profile.ftp)) W). Trampa i din vanliga kadens.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                Spacer()
                HStack {
                    Button("Hoppa över spindown") { c.go(.gearFeel) }.buttonStyle(SecondaryButtonStyle())
                    Spacer()
                    Button { c.go(.spinDown) } label: { Label("Starta med spindown", systemImage: "play.fill") }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
            .font(.system(size: 13))
            .disabled(!bt.trainerControllable)
            .overlay(alignment: .bottomLeading) {
                if !bt.trainerControllable {
                    Label("Anslut en smart trainer först.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn).offset(y: -50)
                }
            }

        case .spinDown:
            VStack(alignment: .leading, spacing: 14) {
                switch bt.spinDown {
                case .idle:
                    Label("Frågar trainern…", systemImage: "hourglass")
                case .requested(let lo, let hi):
                    Text("Trampa upp till \(Int(hi)) km/h").font(.system(size: 22, weight: .heavy, design: .rounded))
                    BigNumber(value: bt.trainerSpeedKmh.map { Format.number($0, decimals: 1) } ?? "–", unit: "km/h",
                              color: (bt.trainerSpeedKmh ?? 0) >= hi ? Theme.good : .white)
                    Text("När du är över \(Int(lo))–\(Int(hi)) km/h säger trainern till – sluta då trampa och låt den rulla ut.")
                        .foregroundStyle(Theme.textSecondary)
                case .stopPedalling:
                    Text("Sluta trampa nu!").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(Theme.warn)
                    Text("Låt hjulet rulla ut helt.").foregroundStyle(Theme.textSecondary)
                case .success:
                    Label("Spindown klar", systemImage: "checkmark.seal.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.good)
                case .failed(let msg):
                    Label(msg, systemImage: "info.circle").foregroundStyle(Theme.warn)
                }
                Spacer()
                HStack {
                    if case .failed = bt.spinDown { Button("Försök igen") { c.go(.spinDown) }.buttonStyle(SecondaryButtonStyle()) }
                    Spacer()
                    Button { bt.resetSpinDown(); c.go(.gearFeel) } label: { Label("Vidare till växelkänsla", systemImage: "arrow.right") }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }

        case .gearFeel:
            VStack(alignment: .leading, spacing: 14) {
                Text("Trampa lugnt och jämnt i din vanliga kadens").font(.system(size: 20, weight: .bold, design: .rounded))
                Text("Motståndet motsvarar platt väg i växel 12. Klockan går bara medan du trampar (över 55 rpm).")
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 30) {
                    BigNumber(value: "\(Int(c.power.rounded()))", unit: "W", color: Theme.zoneColor(power: c.power, ftp: app.profile.ftp))
                    BigNumber(value: "\(Int(c.cadence.rounded()))", unit: "rpm", color: c.cadence >= 55 ? .white : Theme.warn)
                    BigNumber(value: "\(max(0, Int((CalibrationModel.gearDuration - c.elapsed).rounded(.up))))", unit: "s kvar", color: Theme.accent)
                }
                ProgressView(value: min(c.elapsed / CalibrationModel.gearDuration, 1)).tint(Theme.accent)
                Spacer()
            }

        case .climbFeel:
            VStack(alignment: .leading, spacing: 14) {
                Text("Nu en 5 %-backe").font(.system(size: 20, weight: .bold, design: .rounded))
                if let m = c.measured {
                    Text("Platt i växel 12 gav \(Int(m)) W – växlarna är justerade (\(Format.number(c.newBaseRatio, decimals: 2))×).")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
                Text("Trampa i backen en stund. Växla gärna. Hur känns den jämfört med en riktig 5 %-backe?")
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 30) {
                    BigNumber(value: "\(Int(c.power.rounded()))", unit: "W", color: Theme.zoneColor(power: c.power, ftp: app.profile.ftp))
                    BigNumber(value: "\(Int(c.cadence.rounded()))", unit: "rpm", color: .white)
                    BigNumber(value: "\(Int((c.newDifficulty * 100).rounded())) %", unit: "trainerkänsla", color: Theme.accent)
                }
                Spacer()
                HStack {
                    Button("För lätt") { c.rate(.tooEasy) }.buttonStyle(SecondaryButtonStyle())
                    Button("För tungt") { c.rate(.tooHard) }.buttonStyle(SecondaryButtonStyle())
                    Spacer()
                    Button { c.rate(.right) } label: { Label("Lagom", systemImage: "checkmark") }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(c.elapsed < 8)
                }
            }

        case .done:
            VStack(alignment: .leading, spacing: 14) {
                Label("Klart!", systemImage: "checkmark.seal.fill").font(.system(size: 26, weight: .heavy, design: .rounded)).foregroundStyle(Theme.good)
                Text("Växelkänsla: \(Format.number(c.newBaseRatio, decimals: 2))× · Trainerkänsla: \(Int((c.newDifficulty * 100).rounded())) %")
                    .font(.system(size: 15, weight: .semibold))
                Text("Gäller från nästa åkning. Du kan alltid finjustera trainerkänslan på startsidan och köra kalibreringen igen.")
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                HStack {
                    Button("Börja om") { c.go(.intro) }.buttonStyle(SecondaryButtonStyle())
                    Spacer()
                    Button { c.save(); close() } label: { Label("Spara", systemImage: "square.and.arrow.down") }
                        .buttonStyle(PrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
    }
}

private struct StepDots: View {
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(["Start", "Spindown", "Växlar", "Backe", "Klart"].indices, id: \.self) { i in
                Capsule().fill(i <= current ? Theme.accent : Color.white.opacity(0.15)).frame(width: i == current ? 26 : 12, height: 6)
            }
        }
        .animation(Motion.snappy, value: current)
    }
}

private struct BigNumber: View {
    let value: String
    let unit: String
    var color: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.system(size: 38, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .contentTransition(.numericText())
            Text(unit.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.textSecondary)
        }
    }
}
