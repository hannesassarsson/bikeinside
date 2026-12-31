import BikeinsideCore
import SwiftUI

/// A number that can sit in one of the small slots of the top metrics bar.
enum HUDMetric: String, Codable, CaseIterable, Identifiable {
    case speed, distance, time, clock, ascent, grade, elevation, averagePower, wattsPerKg, energy, averageSpeed, remaining

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speed: return "Hastighet"
        case .distance: return "Distans"
        case .time: return "Tid"
        case .clock: return "Klockan"
        case .ascent: return "Höjdmeter"
        case .grade: return "Lutning"
        case .elevation: return "Höjd över havet"
        case .averagePower: return "Snitteffekt"
        case .wattsPerKg: return "W/kg"
        case .energy: return "Energi (kJ)"
        case .averageSpeed: return "Snittfart"
        case .remaining: return "Kvar till mål"
        }
    }

    /// Value and unit label for the bar.
    func display(_ h: HUDState) -> (value: String, unit: String) {
        switch self {
        case .speed: return (Format.number(h.speedKmh, decimals: 1), "km/h")
        case .distance: return (Format.km(h.distance, decimals: 2), "km")
        case .time: return (Format.duration(h.timerTime), "tid")
        case .clock: return (Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)), "klockan")
        case .ascent: return ("\(Int(h.ascent.rounded()))", "höjdmeter")
        case .grade: return (Format.number(h.grade * 100, decimals: 1), "% lutning")
        case .elevation: return ("\(Int(h.elevation.rounded()))", "m ö.h.")
        case .averagePower:
            return (h.timerTime > 5 ? "\(Int((h.kilojoules * 1000 / h.timerTime).rounded()))" : "–", "W snitt")
        case .wattsPerKg: return (Format.number(h.wattsPerKg, decimals: 1), "W/kg")
        case .energy: return ("\(Int(h.kilojoules.rounded()))", "kJ")
        case .averageSpeed:
            return (h.timerTime > 5 ? Format.number(h.distance / h.timerTime * 3.6, decimals: 1) : "–", "km/h snitt")
        case .remaining:
            guard let r = h.remainingMeters else { return ("–", "km kvar") }
            return (Format.km(r, decimals: 1), "km kvar")
        }
    }
}

/// How big the ride overlay is drawn (bigger for a TV or a screen far from the bike).
enum HUDSize: String, Codable, CaseIterable, Identifiable {
    case small, normal, large, extraLarge
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: return "Liten"
        case .normal: return "Normal"
        case .large: return "Stor"
        case .extraLarge: return "Extra stor"
        }
    }
    var scale: CGFloat {
        switch self {
        case .small: return 0.85
        case .normal: return 1
        case .large: return 1.18
        case .extraLarge: return 1.35
        }
    }
}

/// What the big number in the middle shows.
enum HUDBigNumber: String, Codable, CaseIterable, Identifiable {
    case watts, wattsPerKg
    var id: String { rawValue }
    var title: String { self == .watts ? "Watt" : "W/kg" }
}

/// Everything you can choose about the ride overlay.
struct HUDLayout: Codable, Equatable {
    /// Calm view: only what matters right now. The hill appears when one is coming, places
    /// when they are close, and the map, distance and status details stay away.
    var calm = true
    /// The two small numbers left of the power and the one to the right of it.
    var left1: HUDMetric = .speed
    var left2: HUDMetric = .distance
    var right1: HUDMetric = .time
    var bigNumber: HUDBigNumber = .watts
    /// Round the shown power to the nearest 5 W so it doesn't flicker.
    var roundPower = false
    var size: HUDSize = .normal
    var showHeartCadence = true
    var showMiniMap = true
    var showElevation = true
    var showRiders = true
    var showGhost = true
    var showLandmarks = true
    /// The seven power zones as a bar under the numbers, with your place in it.
    var showZones = true
    var showGears = true
    /// Fade the side panels a little so more of the world shows.
    var dimPanels = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HUDLayout()
        calm = (try? c.decodeIfPresent(Bool.self, forKey: .calm)) ?? d.calm
        left1 = (try? c.decodeIfPresent(HUDMetric.self, forKey: .left1)) ?? d.left1
        left2 = (try? c.decodeIfPresent(HUDMetric.self, forKey: .left2)) ?? d.left2
        right1 = (try? c.decodeIfPresent(HUDMetric.self, forKey: .right1)) ?? d.right1
        bigNumber = (try? c.decodeIfPresent(HUDBigNumber.self, forKey: .bigNumber)) ?? d.bigNumber
        roundPower = (try? c.decodeIfPresent(Bool.self, forKey: .roundPower)) ?? d.roundPower
        size = (try? c.decodeIfPresent(HUDSize.self, forKey: .size)) ?? d.size
        showHeartCadence = (try? c.decodeIfPresent(Bool.self, forKey: .showHeartCadence)) ?? d.showHeartCadence
        showMiniMap = (try? c.decodeIfPresent(Bool.self, forKey: .showMiniMap)) ?? d.showMiniMap
        showElevation = (try? c.decodeIfPresent(Bool.self, forKey: .showElevation)) ?? d.showElevation
        showRiders = (try? c.decodeIfPresent(Bool.self, forKey: .showRiders)) ?? d.showRiders
        showGhost = (try? c.decodeIfPresent(Bool.self, forKey: .showGhost)) ?? d.showGhost
        showLandmarks = (try? c.decodeIfPresent(Bool.self, forKey: .showLandmarks)) ?? d.showLandmarks
        showZones = (try? c.decodeIfPresent(Bool.self, forKey: .showZones)) ?? d.showZones
        showGears = (try? c.decodeIfPresent(Bool.self, forKey: .showGears)) ?? d.showGears
        dimPanels = (try? c.decodeIfPresent(Bool.self, forKey: .dimPanels)) ?? d.dimPanels
    }

    /// The power shown in the HUD, with the chosen rounding.
    func shownPower(_ watts: Double) -> Int {
        roundPower ? Int((watts / 5).rounded()) * 5 : Int(watts.rounded())
    }
}

/// Display settings, used both on the profile page and in the ride's quick menu.
struct HUDSettingsForm: View {
    @Environment(AppModel.self) private var model
    /// Compact layout for the popover during a ride.
    var compact = false

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Toggle("Lugn vy", isOn: $model.settings.hud.calm)
                Text("Visar bara det som behövs just nu. Lutningen kommer fram när en backe närmar sig. Stäng av för karta, höjdprofil och fler siffror hela tiden.")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                Text("Watt").frame(width: 120, alignment: .leading)
                Picker("", selection: $model.settings.powerAverageSeconds) {
                    Text("Direkt").tag(1.0)
                    Text("3 s").tag(3.0)
                    Text("5 s").tag(5.0)
                    Text("10 s").tag(10.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
            }
            .help("Hur många sekunder wattvisningen ska medelvärdesbildas. Längre = lugnare siffra.")
            Toggle("Avrunda watt till närmaste 5", isOn: $model.settings.hud.roundPower)
            HStack(spacing: 12) {
                Text("Stora siffran").frame(width: 120, alignment: .leading)
                Picker("", selection: $model.settings.hud.bigNumber) {
                    ForEach(HUDBigNumber.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 160)
            }
            HStack(spacing: 12) {
                Text("Storlek").frame(width: 120, alignment: .leading)
                Picker("", selection: $model.settings.hud.size) {
                    ForEach(HUDSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 300)
            }
            metricPicker("Vänster 1", $model.settings.hud.left1)
            metricPicker("Vänster 2", $model.settings.hud.left2).disabled(model.settings.hud.calm)
            metricPicker("Höger", $model.settings.hud.right1)
            Divider().opacity(0.4)
            Text("VISA UNDER TUREN").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.textSecondary)
            let columns = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                Toggle("Puls och kadens", isOn: $model.settings.hud.showHeartCadence)
                Toggle("Zoner", isOn: $model.settings.hud.showZones)
                Toggle("Karta", isOn: $model.settings.hud.showMiniMap).disabled(model.settings.hud.calm)
                Toggle(model.settings.hud.calm ? "Kommande backe" : "Höjdprofil", isOn: $model.settings.hud.showElevation)
                Toggle("Medcyklister", isOn: $model.settings.hud.showRiders)
                Toggle("Spöket", isOn: $model.settings.hud.showGhost)
                Toggle("Platser längs vägen", isOn: $model.settings.hud.showLandmarks)
                Toggle("Växlar", isOn: $model.settings.hud.showGears)
                Toggle("Coachens text", isOn: $model.settings.coachCaptions)
                Toggle("Tonade paneler", isOn: $model.settings.hud.dimPanels)
                Toggle("Bildfrekvens (FPS)", isOn: $model.settings.showFPS)
            }
            .frame(maxWidth: 460)
            if !compact {
                Button("Återställ visningen") { model.settings.hud = HUDLayout(); model.settings.powerAverageSeconds = 5 }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func metricPicker(_ label: String, _ value: Binding<HUDMetric>) -> some View {
        HStack(spacing: 12) {
            Text(label).frame(width: 120, alignment: .leading)
            Picker("", selection: value) {
                ForEach(HUDMetric.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .frame(width: 180)
        }
    }
}
