import BikeinsideCore
import SwiftUI

struct RideView: View {
    @Bindable var controller: RideController
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            if controller.isLoaded {
                WorldView(controller: controller)
                    .id(ObjectIdentifier(controller))
                    .ignoresSafeArea()
                    .transition(.opacity)
            }

            if let error = controller.loadError {
                VStack(spacing: 14) {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                    Button("Tillbaka") { controller.finish(save: false) }.buttonStyle(SecondaryButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
            } else if !controller.isLoaded {
                LoadingView(route: controller.engine.route, weather: controller.weather, season: controller.season, progress: controller.loadProgress)
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
            } else {
                HUDOverlay(controller: controller)
                    .transition(.opacity)
            }

            // one big moment at a time: an interval change wins over a summit/sprint result
            if let s = controller.summit, controller.stepFlash == nil {
                SummitView(moment: s)
                    .id(s.id)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .zIndex(1)
            }

            if let flash = controller.stepFlash {
                StepFlashView(flash: flash)
                    .id(flash.id)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .zIndex(1)
            }

            // camera flash after a photo you took yourself
            PhotoFlash(trigger: controller.photoFlash)
                .allowsHitTesting(false)
                .zIndex(3)

            if controller.showEndConfirm {
                EndRideDialog(controller: controller)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    .zIndex(2)
            } else if controller.isPaused {
                PausedOverlay(controller: controller)
                    .transition(.opacity.combined(with: .scale(scale: 1.03)))
                    .zIndex(2)
            }
        }
        .animation(Motion.gentle, value: controller.isLoaded)
        .animation(Motion.smooth, value: controller.isPaused)
        .animation(Motion.smooth, value: controller.stepFlash)
        .animation(.spring(response: 0.5, dampingFraction: 0.62), value: controller.summit)
        .animation(Motion.smooth, value: controller.showEndConfirm)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(phases: .down) { press in handleKey(press) }
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        let step: Double = press.modifiers.contains(.shift) ? 50 : 10
        switch press.key {
        case .upArrow: controller.adjustVirtualPower(step); return .handled
        case .downArrow: controller.adjustVirtualPower(-step); return .handled
        case .rightArrow: controller.shiftGear(+1); return .handled
        case .leftArrow: controller.shiftGear(-1); return .handled
        case .space: controller.togglePause(); return .handled
        case .escape:
            if controller.showEndConfirm { controller.cancelEnd() } else { controller.requestEnd() }
            return .handled
        default: break
        }
        switch press.characters.lowercased() {
        case "c": controller.cycleCamera()
        case "1": controller.cameraMode = .chase
        case "2": controller.cameraMode = .close
        case "3": controller.cameraMode = .firstPerson
        case "4": controller.cameraMode = .side
        case "5": controller.cameraMode = .drone
        case "e": controller.toggleErg()
        case "l": controller.togglePowerLock()
        case "+", "=": controller.adjustIntensity(0.05)
        case "-": controller.adjustIntensity(-0.05)
        case "n": controller.skipStep()
        case "h", "?": controller.showHelp.toggle()
        case "j": controller.sendCheer(Cheer.presets[0])
        case "a": controller.autoPedal.toggle()
        case "p": controller.takePhoto()
        case ".": controller.adjustStep(5)
        case ",": controller.adjustStep(-5)
        default: return .ignored
        }
        return .handled
    }
}

// MARK: - Loading

struct LoadingView: View {
    let route: Route
    let weather: WeatherChoice
    let season: Season
    let progress: Double
    @State private var drift = false

    var body: some View {
        ZStack {
            // The painted world slowly drifts behind while the 3D version is built.
            LandscapeArt(theme: route.theme, surface: route.surface, weather: weather, season: season, seed: route.seed)
                .scaleEffect(drift ? 1.08 : 1.0)
                .blur(radius: 2)
                .ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                Text(route.name)
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .shadow(color: .black.opacity(0.4), radius: 10, y: 3)
                Text(stage)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .contentTransition(.opacity)
                    .animation(Motion.smooth, value: stage)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(LinearGradient(colors: [Theme.accent, Color(red: 1.0, green: 0.38, blue: 0.16)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 340 * max(0.03, progress))
                        .animation(Motion.smooth, value: progress)
                }
                .frame(width: 340, height: 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .onAppear { withAnimation(.easeInOut(duration: 12)) { drift = true } }
    }

    private var stage: String {
        switch progress {
        case ..<0.4: return "Formar terrängen…"
        case ..<0.55: return "Målar landskapet…"
        case ..<0.85: return "Planterar skogen…"
        default: return "Lägger vägen…"
        }
    }
}

// MARK: - HUD

struct HUDOverlay: View {
    let controller: RideController
    @Environment(AppModel.self) private var model

    var hud: HUDState { controller.hud }
    var layout: HUDLayout { model.settings.hud }
    var ftp: Double { controller.ftp }
    /// Landmark chip only when no workout countdown needs the space.
    var bannerLimit: Int {
        let panels = (hud.workout != nil ? 2 : 0) + (hud.segment != nil ? 1 : 0) + (controller.racePhase != .idle ? 1 : 0) + (hud.ghostGap != nil ? 1 : 0)
        return max(1, 3 - panels)
    }
    var showLandmark: Bool {
        if layout.calm, let lm = hud.nextLandmark {
            // the hill card already counts down to the top
            if lm.meters > 500 || (lm.kind == .summit && hud.hill != nil && layout.showElevation) { return false }
        }
        return noCountdown
    }
    private var noCountdown: Bool { (hud.workout?.remainingInStep ?? 99) > 10 || hud.workout?.isFinished == true }

    var body: some View {
        // Drawn at 1/scale size and scaled up, so "Stor" makes everything bigger but still fits.
        GeometryReader { geo in
            // never so big that the three columns no longer fit side by side (they need ~1380 pt)
            let s = max(min(layout.size.scale, geo.size.width / 1380), min(1, layout.size.scale))
            content
                .frame(width: geo.size.width / s, height: geo.size.height / s)
                .scaleEffect(s, anchor: .topLeading)
        }
        .onChange(of: model.settings.powerAverageSeconds, initial: true) { _, v in controller.engine.setPowerSmoothing(v) }
    }

    private var content: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    if let ws = hud.workout {
                        WorkoutPanel(status: ws, ftp: ftp, intensity: controller.engine.workoutIntensity, ergEnabled: controller.ergEnabled,
                                     currentPower: hud.power3s, ergNote: ergNote(controller.engine), testAverage: hud.testAverage,
                                     onAdjustStep: { controller.adjustStep($0) },
                                     onAdjustIntensity: { controller.adjustIntensity($0) })
                    }
                    if let seg = hud.segment {
                        SegmentPanel(segment: seg.segment, progress: seg.progress, seconds: seg.seconds, route: controller.engine.route,
                                     leaders: controller.segmentLeaders[seg.segment.id] ?? [],
                                     best: hud.segmentBest, rivals: hud.segmentRivals,
                                     compact: layout.calm && layout.showElevation && seg.segment.kind == .climb)
                    }
                    if controller.racePhase != .idle {
                        RacePanel(controller: controller)
                    }
                    if let gap = hud.ghostGap, layout.showGhost {
                        GhostPanel(gap: gap, lapSeconds: hud.ghostLapSeconds, toFinish: controller.engine.route.finishDistance != nil)
                    }
                    // fewer banners when panels already fill the column, so nothing is pushed off screen
                    BannerStack(banners: Array(controller.banners.suffix(bannerLimit)))
                }
                .frame(width: 330, alignment: .leading)
                .opacity(layout.dimPanels ? 0.78 : 1)
                .animation(Motion.smooth, value: hud.segment?.segment.id)
                .animation(Motion.smooth, value: controller.racePhase)
                .animation(Motion.smooth, value: hud.ghostGap == nil)
                .appear(delay: 0.45, from: .leading, distance: 40)

                Spacer(minLength: 0)
                VStack(spacing: 22) {
                    MainMetrics(hud: hud, ftp: ftp, layout: layout, weight: controller.riderWeight)
                        .appear(delay: 0.3, from: .top, distance: 30)
                    if let up = hud.upcomingSegment, controller.summit == nil, !layout.calm || up.meters <= 400 {
                        UpcomingSegmentChip(segment: up.segment, meters: up.meters, record: up.record, best: up.best)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    } else if let lm = hud.nextLandmark, controller.summit == nil, showLandmark, layout.showLandmarks {
                        LandmarkChip(name: lm.name, kind: lm.kind, meters: lm.meters)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if let ws = hud.workout, !ws.isFinished, ws.nextStep != nil, ws.remainingInStep <= 10 {
                        IntervalCountdown(status: ws, ftp: ftp)
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                .animation(Motion.snappy, value: (hud.workout?.remainingInStep ?? 99) <= 10)
                .animation(Motion.smooth, value: hud.nextLandmark?.name)
                .animation(Motion.smooth, value: showLandmark)
                .animation(Motion.smooth, value: hud.upcomingSegment?.segment.id)
                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: 12) {
                    TopRightControls(controller: controller, calm: layout.calm)
                    // cheers and races need someone to share them with; in the calm view they wait for that
                    if let mp = controller.multiplayer, mp.status == .online,
                       !layout.calm || controller.event != nil || hud.leaderboard.contains(where: \.isRemote) {
                        OnlineBar(controller: controller)
                    }
                    if controller.event != nil {
                        EventChatPanel(controller: controller)
                    }
                    if hud.leaderboard.count > 1, layout.showRiders {
                        RidersPanel(rows: hud.leaderboard, around: layout.calm ? 1 : 3)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(width: 330, alignment: .trailing)
                .opacity(layout.dimPanels ? 0.78 : 1)
                .animation(Motion.smooth, value: hud.leaderboard.count > 1)
                .appear(delay: 0.45, from: .trailing, distance: 40)
            }
            .padding(.horizontal, 18)
            .padding(.top, 34)

            Spacer()

            HStack(alignment: .bottom, spacing: 14) {
                StatusPanel(controller: controller)
                    .frame(width: 330, alignment: .leading)
                    .opacity(layout.dimPanels ? 0.78 : 1)
                VStack(spacing: 8) {
                    if let c = controller.coachCaption {
                        CoachCaptionView(caption: c)
                            .id(c.id)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if let ws = hud.workout {
                        WorkoutTimeline(status: ws, ftp: ftp)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if layout.calm {
                        if layout.showElevation, let hill = hud.hill {
                            HillCard(hill: hill, grade: hud.grade, route: controller.engine.route, distance: hud.distance)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    } else if layout.showElevation {
                        ElevationStrip(route: controller.engine.route, fraction: hud.routeFraction, others: hud.botRouteFractions, grade: hud.grade, elevation: hud.elevation)
                    }
                }
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                if layout.showMiniMap, !layout.calm {
                    MiniMap(route: controller.engine.route, player: hud.routeFraction, others: hud.botRouteFractions)
                        .frame(width: 330, height: 190)
                        .opacity(layout.dimPanels ? 0.78 : 1)
                } else {
                    Color.clear.frame(width: 330, height: 1)
                }
            }
            .padding(18)
            .appear(delay: 0.6, from: .bottom, distance: 30)

            if controller.showHelp {
                HelpPanel().padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.smooth, value: controller.showHelp)
        .animation(Motion.smooth, value: hud.hill != nil)
        .animation(Motion.smooth, value: layout.calm)
        .animation(Motion.smooth, value: controller.coachCaption)
    }
}

/// What the coach just said, as a caption above the bottom panels.
struct CoachCaptionView: View {
    let caption: RideController.CoachCaption

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "person.wave.2.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(caption.urgent ? Theme.warn : Theme.accent)
                .frame(width: 30, height: 30)
                .background((caption.urgent ? Theme.warn : Theme.accent).opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("COACHEN").font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.textSecondary)
                Text(caption.text)
                    .font(.system(size: 14, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: 620)
        .glass()
    }
}

private struct Glass: ViewModifier {
    var radius: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial.opacity(0.92), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }
}

extension View {
    func glass(_ radius: CGFloat = 14) -> some View { modifier(Glass(radius: radius)) }
}

@MainActor
private func ergNote(_ e: RideEngine) -> String? {
    switch e.ergRelease {
    case .sprintInterval: return "Sprint – ERG släppt. Växla och kör allt!"
    case .sprintSegment: return "Spurtsegment – ERG släppt så du kan tävla"
    case nil: break
    }
    switch e.ergAdjustment {
    case .none: return nil
    case .softStart: return "Mjukstart – effekten trappas upp"
    case .ramping: return "Trappar upp till \(Int(e.workoutStatus?.targetWatts ?? e.holdWatts ?? 0)) W"
    case .lowCadence: return "Låg kadens – sänkt till \(Int(e.ergCommand ?? 0)) W. Öka kadensen!"
    }
}

struct MainMetrics: View {
    let hud: HUDState
    let ftp: Double
    var layout = HUDLayout()
    var weight = 75.0

    var body: some View {
        // Everything about the power changes together, once per beat.
        let zone = PowerZone.zone(power: hud.shownPower, ftp: ftp)
        let watts = layout.shownPower(hud.shownPower)
        let perKg = Format.number(hud.shownPower / max(weight, 1), decimals: 1)
        let big = layout.bigNumber == .watts ? "\(watts)" : perKg
        HStack(spacing: 0) {
            slot(layout.left1)
            divider
            if !layout.calm {
                slot(layout.left2)
                divider
            }
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(big)
                        .font(.system(size: 64, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(watts)))
                        .animation(Motion.snappy, value: big)
                    Text(layout.bigNumber == .watts ? "W" : "W/kg").font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(Theme.textSecondary)
                }
                .modifier(PowerPulse(beat: hud.powerBeat, active: hud.shownPower >= 1, color: Theme.zoneColor(zone)))
                if let target = workoutTarget {
                    TargetLine(target: target, power: hud.shownPower, ftp: ftp)
                } else if let hold = hud.hold {
                    HoldLine(watts: hold.watts, kind: hold.kind, ftp: ftp)
                } else {
                    HStack(spacing: 6) {
                        Capsule().fill(Theme.zoneColor(zone)).frame(width: 34, height: 6)
                            .animation(Motion.smooth, value: zone)
                        Text(zoneText(zone, watts: watts, perKg: perKg))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .frame(width: 210)
            divider
            slot(layout.right1)
            if layout.showHeartCadence {
            divider
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "heart.fill").foregroundStyle(Theme.heart).font(.system(size: 13))
                    Text(hud.heartRate.map(String.init) ?? "–").font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                }
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Theme.accentSecondary).font(.system(size: 12))
                    Text(hud.cadence.map { "\(Int($0.rounded()))" } ?? "–").font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                }
            }
            .frame(width: 96)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, layout.showZones ? 40 : 12)
        .padding(.horizontal, 10)
        .overlay(alignment: .bottom) {
            if layout.showZones {
                ZoneStrip(power: hud.shownPower, ftp: ftp)
                    .frame(height: 16)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
            }
        }
        .glass(18)
        .overlay(alignment: .bottom) {
            if hud.draftFactor < 0.9 {
                Label("Draft −\(Int(((1 - hud.draftFactor) * 100).rounded())) %", systemImage: "wind")
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Theme.accentSecondary.opacity(0.85), in: Capsule())
                    .offset(y: 12)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(Motion.snappy, value: hud.draftFactor < 0.9)
    }

    /// With the zone bar on: the zone's name and its limits in watts.
    private func zoneText(_ zone: PowerZone, watts: Int, perKg: String) -> String {
        guard layout.showZones else {
            return layout.bigNumber == .watts ? "Z\(zone.rawValue) · \(perKg) W/kg" : "Z\(zone.rawValue) · \(watts) W"
        }
        let b = zone.watts(ftp: ftp)
        return "\(zone.name) · " + (b.to.map { "\(b.from)–\($0) W" } ?? "över \(b.from) W")
    }

    /// The current interval's instruction, shown right under the power number.
    private var workoutTarget: TargetLine.Target? {
        guard let ws = hud.workout, !ws.isFinished, let i = ws.stepIndex, let watts = ws.targetWatts else { return nil }
        return .init(watts: watts, remaining: ws.remainingInStep, cadence: ws.workout.steps[i].cadence)
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.1)).frame(width: 1, height: 48)
    }

    private func slot(_ m: HUDMetric) -> some View {
        let d = m.display(hud)
        return metric(d.unit, d.value)
    }

    private func metric(_ unit: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6) // past an hour the time gets longer
                .padding(.horizontal, 4)
            Text(unit.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(width: 96)
    }
}

/// A soft pulse each time the power number gets its new value.
private struct PowerPulse: ViewModifier {
    let beat: Int
    let active: Bool
    let color: Color
    @State private var lit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(lit && !reduceMotion ? 1.06 : 1)
            .shadow(color: color.opacity(lit ? 0.75 : 0), radius: 14)
            .onChange(of: beat) {
                guard active else { return }
                withAnimation(.easeOut(duration: 0.16)) { lit = true } completion: {
                    withAnimation(.easeInOut(duration: 0.6)) { lit = false }
                }
            }
    }
}

/// "ERG 200 W" or "LÅST 183 W" under the big power number.
struct HoldLine: View {
    let watts: Double
    let kind: PowerHold
    let ftp: Double

    var body: some View {
        HStack(spacing: 6) {
            Label(kind == .erg ? "ERG" : "LÅST", systemImage: kind == .erg ? "bolt.fill" : "lock.fill")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.black)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Theme.zoneColor(power: watts, ftp: ftp), in: Capsule())
            Text("\(Int(watts.rounded())) W")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: watts))
        }
        .animation(Motion.snappy, value: watts)
    }
}

/// ERG and watt lock for free riding: two buttons, or the held power with − and +.
struct PowerHoldControl: View {
    let controller: RideController

    var body: some View {
        let hud = controller.hud
        VStack(alignment: .leading, spacing: 6) {
            if let hold = hud.hold {
                HStack(spacing: 8) {
                    Label("\(Int(hold.watts.rounded())) W", systemImage: hold.kind == .erg ? "bolt.fill" : "lock.fill")
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                        .contentTransition(.numericText(value: hold.watts))
                        .animation(Motion.snappy, value: hold.watts)
                    Spacer(minLength: 0)
                    Button { controller.adjustHold(-5) } label: { Image(systemName: "minus").frame(height: 17) }
                        .help("5 W lättare (, eller växla ner)")
                    Button { controller.adjustHold(5) } label: { Image(systemName: "plus").frame(height: 17) }
                        .help("5 W tyngre (. eller växla upp)")
                    Button("Släpp") { controller.releaseHold() }
                        .help("Trainern följer vägen igen")
                }
                if let note = ergNote(controller.engine) {
                    Label(note, systemImage: "shield.lefthalf.filled")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.warn)
                }
            } else {
                HStack(spacing: 8) {
                    Button { controller.toggleErg() } label: { Label("ERG", systemImage: "bolt.fill") }
                        .help("Trainern håller ditt valda wattal, även i backarna (E)")
                    Button { controller.togglePowerLock() } label: { Label("Lås watt", systemImage: "lock.fill") }
                        .help("Lås wattalet du håller just nu (L)")
                }
            }
        }
        .buttonStyle(SecondaryButtonStyle(horizontalPadding: 12))
        .animation(Motion.snappy, value: hud.hold == nil)
    }
}

/// The hill ahead or under your wheels: how steep, how far. Only there when you need it.
struct HillCard: View {
    let hill: HillAhead
    let grade: Double
    let route: Route
    let distance: Double

    var body: some View {
        let onIt = hill.distance <= 0
        let shown = onIt ? grade : hill.grade
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Format.number(shown * 100, decimals: onIt ? 1 : 0) + " %")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.gradeColor(shown))
                Text(onIt ? "lutning nu" : "i snitt")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 96, alignment: .leading)
            HillProfile(heights: heights)
                .fill(LinearGradient(colors: [Theme.gradeColor(hill.grade), Theme.gradeColor(hill.grade).opacity(0.25)], startPoint: .top, endPoint: .bottom))
                .frame(height: 40)
            VStack(alignment: .trailing, spacing: 0) {
                Text(meters(onIt ? hill.length : hill.distance))
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                Text(onIt ? "till toppen" : "till backen")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 84, alignment: .trailing)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: 460)
        .glass()
    }

    private var heights: [Double] {
        let start = distance + hill.distance
        return (0...40).map { route.sample(at: start + hill.length * Double($0) / 40).elevation }
    }

    private func meters(_ m: Double) -> String {
        m >= 1000 ? "\(Format.km(m, decimals: 1)) km" : "\(Int((m / 10).rounded()) * 10) m"
    }
}

private struct HillProfile: Shape {
    let heights: [Double]

    func path(in rect: CGRect) -> Path {
        let lo = heights.min() ?? 0, span = max((heights.max() ?? 1) - lo, 4)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for (i, h) in heights.enumerated() {
            p.addLine(to: CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(max(heights.count - 1, 1)),
                                  y: rect.maxY - 3 - (rect.height - 3) * CGFloat((h - lo) / span)))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct TopRightControls: View {
    let controller: RideController
    /// Camera, photo, autotramp and help move into one menu.
    var calm = false
    @State private var showDisplay = false

    var body: some View {
        HStack(spacing: 6) {
            if !calm || controller.autoPedal {
                Button { controller.autoPedal.toggle() } label: {
                    Label("Auto", systemImage: "figure.outdoor.cycle")
                        .foregroundStyle(controller.autoPedal ? Color.black : Color.white)
                }
                .background(controller.autoPedal ? Theme.accentSecondary : .clear, in: Capsule())
                .animation(Motion.snappy, value: controller.autoPedal)
                .help("Autotramp: appen trampar åt dig så du kan titta runt (A). Teståkningen sparas inte.")
            }
            if calm {
                Menu {
                    Button("Byt kamera (\(controller.cameraMode.title))", systemImage: "video.fill") { controller.cycleCamera() }
                    Button("Ta en bild", systemImage: "camera.fill") { controller.takePhoto() }
                    Button(controller.autoPedal ? "Stäng av autotramp" : "Autotramp (test, sparas inte)", systemImage: "figure.outdoor.cycle") { controller.autoPedal.toggle() }
                    Button("Kortkommandon", systemImage: "keyboard") { controller.showHelp.toggle() }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Kamera, bild, autotramp och kortkommandon")
            } else {
                Button { controller.cycleCamera() } label: {
                    Label(controller.cameraMode.title, systemImage: "video.fill")
                        .contentTransition(.interpolate)
                }
                .help("Byt kamera (C eller 1–5)")
                Button { controller.takePhoto() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "camera.fill")
                        if controller.photoCount > 0 {
                            Text("\(controller.photoCount)").monospacedDigit().contentTransition(.numericText())
                        }
                    }
                }
                .animation(Motion.snappy, value: controller.photoCount)
                .help("Ta en bild (P). Bilderna sparas i Bilder → Pedly.")
            }
            Button { controller.togglePause() } label: {
                Image(systemName: controller.isPaused ? "play.fill" : "pause.fill")
            }
            .help("Pausa (mellanslag)")
            Button { controller.requestEnd() } label: {
                Image(systemName: "stop.fill")
            }
            .help("Avsluta (Esc)")
            Button { showDisplay.toggle() } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .help("Visning: välj siffror, paneler och storlek")
            .popover(isPresented: $showDisplay, arrowEdge: .bottom) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Visning").font(.system(size: 15, weight: .bold))
                        HUDSettingsForm(compact: true)
                    }
                    .padding(18)
                }
                .frame(width: 500, height: 560)
            }
            if !calm {
                Button { controller.showHelp.toggle() } label: {
                    Image(systemName: "keyboard")
                }
                .help("Kortkommandon (H)")
            }
        }
        .buttonStyle(SecondaryButtonStyle(horizontalPadding: 11))
        .fixedSize()
    }
}

struct WorkoutPanel: View {
    let status: RideEngine.WorkoutStatus
    let ftp: Double
    let intensity: Double
    let ergEnabled: Bool
    let currentPower: Double
    var ergNote: String? = nil
    /// Average so far in a 20-minute FTP effort.
    var testAverage: Double? = nil
    var onAdjustStep: ((Double) -> Void)? = nil
    var onAdjustIntensity: ((Double) -> Void)? = nil

    var body: some View {
        let w = status.workout
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(w.name).font(.system(size: 13, weight: .bold))
                Spacer()
                // in a free step (the FTP effort) the rider sets the power, not the trainer
                let free = status.stepIndex.map { w.steps[$0].isFree } ?? false
                let erg = ergEnabled && !free
                Text(erg ? "ERG" : (free ? "FRITT" : "SIM"))
                    .font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((erg ? Theme.accent : Color.gray).opacity(0.9), in: Capsule())
                    .foregroundStyle(.black)
                if abs(intensity - 1) > 0.001 {
                    Text("\(Int((intensity * 100).rounded())) %")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(Theme.warn)
                }
            }
            if status.isFinished {
                Label("Passet är klart", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.good)
            } else if let i = status.stepIndex {
                let step = w.steps[i]
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.label).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                        if let t = status.targetWatts {
                            Text("\(Int(t.rounded())) W")
                                .font(.system(size: 34, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Theme.zoneColor(power: t, ftp: ftp))
                        } else {
                            Text("Fritt").font(.system(size: 30, weight: .heavy, design: .rounded))
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("kvar").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                        Text(Format.duration(status.remainingInStep))
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                }
                if step.isFree, w.test == .twentyMinute {
                    TestPace(average: testAverage, ftp: ftp)
                }
                if let t = status.targetWatts, !ergEnabled {
                    ComplianceBar(target: t, actual: currentPower)
                }
                if let note = ergNote, ergEnabled || note.contains("släppt") {
                    Label(note, systemImage: "shield.lefthalf.filled")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.warn)
                }
                if let cad = step.cadence {
                    Label("Kadens \(cad) rpm", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accentSecondary)
                }
                if let next = status.nextStep {
                    Text("Nästa: \(next.label) · \(next.isFree ? "fritt" : "\(Int((next.start.watts(ftp: ftp) * intensity).rounded())) W") · \(Format.duration(next.duration))")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                if status.targetWatts != nil, let onAdjustStep, let onAdjustIntensity {
                    VStack(spacing: 6) {
                        AdjustRow(title: "Intervallet",
                                  value: status.stepAdjustment == 0 ? "±0 W" : "\(status.stepAdjustment > 0 ? "+" : "−")\(Int(abs(status.stepAdjustment))) W",
                                  highlighted: status.stepAdjustment != 0,
                                  minus: { onAdjustStep(-5) }, plus: { onAdjustStep(5) })
                        AdjustRow(title: "Hela passet", value: "\(Int((intensity * 100).rounded())) %",
                                  highlighted: abs(intensity - 1) > 0.001,
                                  minus: { onAdjustIntensity(-0.02) }, plus: { onAdjustIntensity(0.02) })
                    }
                }
            }
        }
        .padding(14)
        .glass()
    }
}

/// Pacing during the 20-minute FTP effort: the average so far and the FTP it would give.
struct TestPace: View {
    let average: Double?
    let ftp: Double

    var body: some View {
        if let a = average {
            HStack(alignment: .firstTextBaseline) {
                Text("Snitt \(Int(a.rounded())) W")
                Spacer()
                Text("ger FTP \(Int((a * 0.95).rounded())) W").foregroundStyle(Theme.accent)
            }
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .monospacedDigit()
        }
        Text("Börja runt \(Int((ftp * 1.03 / 5).rounded()) * 5) W och öka på slutet om du har mer.")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The seven power zones side by side. Yours is lit, and the marker shows where in it you are.
struct ZoneStrip: View {
    let power: Double
    let ftp: Double

    var body: some View {
        let zone = PowerZone.zone(power: power, ftp: ftp)
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(PowerZone.allCases, id: \.self) { z in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Theme.zoneColor(z).opacity(z == zone ? 1 : 0.28))
                        .overlay {
                            Text("Z\(z.rawValue)")
                                .font(.system(size: 10, weight: .heavy, design: .rounded))
                                .foregroundStyle(z == zone ? Color.black : Color.white.opacity(0.65))
                        }
                }
            }
            Capsule().fill(.white)
                .frame(width: 3, height: geo.size.height + 6)
                .shadow(color: .black.opacity(0.6), radius: 2)
                .offset(x: geo.size.width * PowerZone.barPosition(power: power, ftp: ftp) - 1.5, y: -3)
        }
        .animation(Motion.smooth, value: power)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Zon \(zone.rawValue), \(zone.name)")
    }
}

/// "−  label  value  +" row for nudging targets during a workout.
struct AdjustRow: View {
    let title: String
    let value: String
    var highlighted = false
    let minus: () -> Void
    let plus: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            Spacer()
            stepButton("minus", action: minus)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(highlighted ? Theme.warn : .white)
                .contentTransition(.numericText())
                .frame(minWidth: 52)
            stepButton("plus", action: plus)
        }
        .animation(Motion.snappy, value: value)
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .heavy))
                .frame(width: 26, height: 22)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Large countdown ring for the last seconds before the next interval, so you
/// see it even while watching the road.
struct IntervalCountdown: View {
    let status: RideEngine.WorkoutStatus
    let ftp: Double

    var body: some View {
        let left = max(0, status.remainingInStep)
        let n = Int(left.rounded(.up))
        let color: Color = status.nextTargetWatts.map { Theme.zoneColor(power: $0, ftp: ftp) } ?? .white
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: left / 10)
                    .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.12), value: left)
                Text("\(n)")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(Motion.snappy, value: n)
            }
            .frame(width: 70, height: 70)
            .scaleEffect(n <= 3 ? 1.08 : 1)
            .animation(Motion.snappy, value: n <= 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("NÄSTA")
                    .font(.system(size: 11, weight: .heavy)).tracking(1)
                    .foregroundStyle(Theme.textSecondary)
                Text(status.nextStep?.label ?? "")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text(status.nextTargetWatts.map { "\(Int($0.rounded())) W" } ?? "Fritt")
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glass(18)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(color.opacity(n <= 3 ? 0.9 : 0.35), lineWidth: 2))
    }
}

/// "Kyrkan · 1,2 km" – something to ride towards.
struct LandmarkChip: View {
    let name: String
    let kind: Landmark.Kind
    let meters: Double

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: kind.symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(kind == .summit ? Theme.accent : Theme.accentSecondary)
            Text(name).font(.system(size: 13, weight: .bold))
            Text(meters >= 1000 ? "\(Format.km(meters)) km" : "\(Int((meters / 10).rounded()) * 10) m")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .glass(16)
    }
}

extension Landmark.Kind {
    /// SF Symbol for the sight, on the ride screen and on maps.
    var symbol: String {
        switch self {
        case .church: return "building.columns.fill"
        case .windTurbines: return "wind"
        case .lighthouse: return "light.beacon.max.fill"
        case .mast: return "antenna.radiowaves.left.and.right"
        case .summit: return "flag.fill"
        case .village: return "house.fill"
        case .farmland: return "leaf.fill"
        case .tower: return "binoculars.fill"
        case .tvMast: return "antenna.radiowaves.left.and.right"
        case .fabod: return "house.fill"
        case .headframe: return "hammer.fill"
        case .castle: return "building.columns.fill"
        case .windmill: return "fanblades.fill"
        case .seaStacks: return "mountain.2.fill"
        case .whiteChurch, .stoneChurch, .brickChurch: return "building.fill"
        case .stoneShip: return "sailboat.fill"
        case .smockMill: return "fanblades.fill"
        case .nordiskaMuseet, .vasamuseet, .glimmingehus: return "building.columns.fill"
        case .gronaLund: return "sparkles"
        case .bredablick: return "binoculars.fill"
        case .kaknastornet: return "antenna.radiowaves.left.and.right"
        case .bridge: return "water.waves"
        case .dalaHorse: return "paintbrush.pointed.fill"
        case .maypole: return "sun.max.fill"
        }
    }
}

/// "TOPPEN!" when you crest a climb.
struct SummitView: View {
    let moment: SummitMoment
    @State private var shine = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 14) {
                Image(systemName: moment.isClimb ? "mountain.2.fill" : "bolt.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(moment.isClimb ? Theme.accent : Theme.good)
                    .symbolEffect(.bounce, value: shine)
                VStack(alignment: .leading, spacing: 1) {
                    Text(moment.name).font(.system(size: 17, weight: .bold, design: .rounded))
                    Text(moment.detail)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(moment.time)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(LinearGradient(colors: [.white, Theme.accent], startPoint: .top, endPoint: .bottom))
                    .shadow(color: Theme.accent.opacity(0.6), radius: 14)
            }
            if let place = moment.place {
                Text(place)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.warn)
                    .padding(.horizontal, 12).padding(.vertical, 3)
                    .background(Theme.warn.opacity(0.15), in: Capsule())
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.6), value: moment.place)
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .glass(20)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.accent.opacity(0.7), lineWidth: 2))
        .underMetrics()
        .onAppear { shine = true }
    }
}

private extension View {
    /// Right below the main numbers, clear of the rider in the middle of the screen.
    func underMetrics() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 230)
    }
}

/// Full-screen cue at a step change: the screen edges glow in the new zone
/// colour and the new target pops up below the numbers.
struct StepFlashView: View {
    let flash: RideController.StepFlash
    @State private var pulse = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(flash.color, lineWidth: pulse ? 10 : 26)
                .blur(radius: 18)
                .opacity(pulse ? 0.35 : 0.9)
                .ignoresSafeArea()
            HStack(spacing: 16) {
                Text(flash.target)
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(flash.color)
                    .shadow(color: flash.color.opacity(0.6), radius: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(flash.title.uppercased())
                        .font(.system(size: 13, weight: .heavy)).tracking(1.2)
                        .foregroundStyle(.white.opacity(0.85))
                    Text(flash.detail)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
            .glass(20)
            .scaleEffect(pulse ? 1 : 0.85)
            .underMetrics()
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { pulse = true }
        }
    }
}

struct ComplianceBar: View {
    let target: Double
    let actual: Double

    var body: some View {
        let ratio = target > 0 ? actual / target : 1
        let color: Color = abs(ratio - 1) < 0.05 ? Theme.good : (abs(ratio - 1) < 0.12 ? Theme.warn : Theme.bad)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Rectangle().fill(.white.opacity(0.6)).frame(width: 2).offset(x: geo.size.width / 2 - 1)
                Circle().fill(color)
                    .frame(width: 12, height: 12)
                    .offset(x: CGFloat(Interp.clamp((ratio - 0.7) / 0.6, 0, 1)) * (geo.size.width - 12))
                    .animation(.easeOut(duration: 0.3), value: ratio)
            }
        }
        .frame(height: 12)
    }
}

/// Cheers and race start for riders in the same room.
struct OnlineBar: View {
    let controller: RideController

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Cheer.presets, id: \.self) { text in
                Button(String(text.prefix(2))) { controller.sendCheer(text) }
                    .help(text)
            }
            Menu {
                ForEach([2000.0, 5000, 10000, 20000], id: \.self) { d in
                    Button("\(Format.km(d, decimals: 0)) km") { controller.startRace(distance: d) }
                }
            } label: {
                Label("Lopp", systemImage: "flag.checkered")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Starta ett lopp för alla i rummet (start om 15 s)")
        }
        .buttonStyle(SecondaryButtonStyle())
    }
}

struct RacePanel: View {
    let controller: RideController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "flag.checkered").foregroundStyle(Theme.warn)
                Text("Lopp \(Format.km(controller.raceInfo?.distance ?? 0)) km").font(.system(size: 13, weight: .bold))
                Spacer()
                Button { controller.dismissRace() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Lämna loppet")
            }
            switch controller.racePhase {
            case .idle:
                EmptyView()
            case .countdown(let n):
                Text("Start om \(n)")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(n <= 3 ? Theme.warn : .white)
            case .racing(let progress, let elapsed):
                HStack(alignment: .firstTextBaseline) {
                    Text(Format.duration(elapsed)).font(.system(size: 26, weight: .heavy, design: .rounded)).monospacedDigit()
                    Spacer()
                    if let r = controller.raceRemaining {
                        Text("\(Int(r.rounded())) m kvar").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                    }
                }
                ProgressView(value: progress).tint(Theme.warn)
            case .finished(let secs, let place):
                Text("I mål: \(Format.duration(secs)) · plats \(place)")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.good)
            }
            if !controller.raceResults.isEmpty {
                ForEach(Array(controller.raceResults.enumerated()), id: \.offset) { i, r in
                    HStack {
                        Text("\(i + 1). \(r.name)").font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text(Format.duration(r.seconds)).font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                }
            }
        }
        .padding(14)
        .glass()
    }
}

/// Virtual gear indicator with − / + buttons (← / → on the keyboard).
struct GearControl: View {
    let controller: RideController

    var body: some View {
        let gear = controller.gear
        HStack(spacing: 8) {
            Button { controller.shiftGear(-1) } label: { Image(systemName: "minus") }
                .buttonStyle(.borderless)
                .help("Lättare växel (←)")
            HStack(alignment: .bottom, spacing: 1.5) {
                let n = controller.engine.gearCount
                ForEach(1...n, id: \.self) { g in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(g == gear ? Theme.accent : (g < gear ? Color.white.opacity(0.45) : Color.white.opacity(0.15)))
                        .frame(width: 84 / CGFloat(n) - 1.5, height: CGFloat(5) + CGFloat(g) * 14 / CGFloat(n))
                }
            }
            .animation(Motion.snappy, value: gear)
            Button { controller.shiftGear(+1) } label: { Image(systemName: "plus") }
                .buttonStyle(.borderless)
                .help("Tyngre växel (→)")
            Text("Växel \(gear)/\(controller.engine.gearCount)").font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
        }
    }
}

struct GhostPanel: View {
    let gap: Double
    let lapSeconds: Double?
    /// A climb ride: the ghost is your best time to the top, not a lap.
    var toFinish = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "figure.outdoor.cycle")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white.opacity(0.7))
            VStack(alignment: .leading, spacing: 1) {
                Text("Spöket" + (lapSeconds.map { (toFinish ? " · bästa tid " : " · bästa varv ") + Format.duration($0) } ?? ""))
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                Text(gap >= 0 ? "\(Format.number(gap, decimals: 1)) s före" : "\(Format.number(-gap, decimals: 1)) s efter")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(gap >= 0 ? Theme.good : Theme.bad)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glass()
    }
}

struct SegmentPanel: View {
    let segment: RouteSegment
    let progress: Double
    let seconds: Double
    let route: Route
    var leaders: [LeaderboardService.Entry] = []
    var best: Double? = nil
    var rivals: [(name: String, progress: Double)] = []
    /// The hill card already shows how steep and how far, so only the race is left here.
    var compact = false

    var body: some View {
        let isClimb = segment.kind == .climb
        let others = leaders.filter { !$0.is_me }
        let record = others.first
        let projected = SegmentPace.projected(seconds: seconds, progress: progress)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: isClimb ? "mountain.2.fill" : "bolt.fill")
                    .foregroundStyle(isClimb ? Theme.accent : Theme.good)
                Text(segment.name).font(.system(size: 13, weight: .bold))
                Spacer()
                Text(Format.duration(seconds)).font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
            }
            if !compact {
                ProgressView(value: progress)
                    .tint(isClimb ? Theme.accent : Theme.good)
                HStack {
                    Text("\(Int((segment.length * (1 - progress)).rounded())) m kvar")
                    Spacer()
                    if isClimb {
                        Text("snitt \(Format.percent(route.averageGrade(from: segment.startDistance, to: segment.endDistance)))")
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            }
            // Race track: you vs the record, your best and riders online on this segment.
            PaceTrack(progress: progress,
                      record: record.map { SegmentPace.position(seconds: seconds, target: $0.seconds) },
                      best: best.map { SegmentPace.position(seconds: seconds, target: $0) },
                      rivals: rivals.map(\.progress),
                      color: isClimb ? Theme.accent : Theme.good)
                .frame(height: 22)
            if let p = projected, !others.isEmpty {
                let place = SegmentPace.rank(of: p, among: others.map(\.seconds))
                HStack {
                    Label(place == 1 ? "På väg mot REKORD!" : "På väg mot plats \(place)", systemImage: place <= 3 ? "medal.fill" : "flag.checkered")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(place == 1 ? Theme.warn : (place <= 3 ? Theme.accent : .white))
                        .contentTransition(.numericText())
                    Spacer()
                    if let rec = record {
                        let gap = SegmentPace.gap(seconds: seconds, progress: progress, target: rec.seconds)
                        Text("\(Format.gap(gap)) mot \(rec.name)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(gap <= 0 ? Theme.good : Theme.bad)
                    }
                }
                .animation(Motion.snappy, value: place)
            }
            if let b = best {
                let gap = SegmentPace.gap(seconds: seconds, progress: progress, target: b)
                Text("Ditt bästa \(Format.duration(b)) · \(Format.gap(gap))")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(gap <= 0 ? Theme.good : Theme.textSecondary)
            }
            ForEach(others.prefix(3)) { e in
                HStack {
                    Text(e.rank <= 3 ? ["🥇", "🥈", "🥉"][e.rank - 1] : "\(e.rank).").font(.system(size: 11))
                    Text(e.name).font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Text(Format.duration(e.seconds)).font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
                }
            }
            if !rivals.isEmpty {
                Label("Live: " + rivals.map(\.name).joined(separator: ", "), systemImage: "person.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accentSecondary)
            }
        }
        .padding(14)
        .glass()
    }
}

/// Horizontal track with markers: where the record holder and your best would be
/// right now (even pace), where online rivals are, and you.
struct PaceTrack: View {
    let progress: Double
    let record: Double?
    let best: Double?
    let rivals: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12)).frame(height: 6)
                Capsule().fill(color.opacity(0.85)).frame(width: max(6, w * progress), height: 6)
                    .animation(.linear(duration: 0.12), value: progress)
                ForEach(Array(rivals.enumerated()), id: \.offset) { _, r in
                    marker(Theme.accentSecondary, size: 9).offset(x: w * r - 4.5)
                }
                if let b = best {
                    marker(.white, size: 9).offset(x: w * b - 4.5).help("Ditt bästa")
                }
                if let r = record {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.warn)
                        .offset(x: w * r - 6, y: -9)
                    marker(Theme.warn, size: 9).offset(x: w * r - 4.5)
                }
                marker(color, size: 13)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .offset(x: w * progress - 6.5)
            }
            .frame(height: geo.size.height, alignment: .center)
        }
    }

    private func marker(_ c: Color, size: CGFloat) -> some View {
        Circle().fill(c).frame(width: size, height: size)
    }
}

/// "Sprint om 420 m · rekord 0:31 Anna · ditt bästa 0:35"
struct UpcomingSegmentChip: View {
    let segment: RouteSegment
    let meters: Double
    let record: LeaderboardService.Entry?
    let best: Double?

    var body: some View {
        let isClimb = segment.kind == .climb
        VStack(spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: isClimb ? "mountain.2.fill" : "bolt.fill")
                    .foregroundStyle(isClimb ? Theme.accent : Theme.good)
                Text("\(isClimb ? "Klättring" : "Spurt"): \(segment.name)").font(.system(size: 13, weight: .bold))
                Text("om \(Int((meters / 10).rounded()) * 10) m")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .contentTransition(.numericText())
            }
            HStack(spacing: 10) {
                if let r = record {
                    Label("\(Format.duration(r.seconds)) \(r.name)", systemImage: "crown.fill")
                        .foregroundStyle(Theme.warn)
                } else {
                    Label("Inget rekord än – ta det!", systemImage: "crown")
                        .foregroundStyle(Theme.warn)
                }
                if let b = best {
                    Label("ditt \(Format.duration(b))", systemImage: "person.fill")
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .glass(16)
    }
}

struct RidersPanel: View {
    let rows: [RideEngine.LeaderboardRow]
    /// How many riders to show ahead of and behind you.
    var around = 3

    var body: some View {
        // show the riders closest to the player
        let idx = rows.firstIndex { $0.isPlayer } ?? 0
        let lo = max(0, idx - around), hi = min(rows.count, idx + around + 1)
        VStack(alignment: .leading, spacing: 4) {
            Text("NÄRA DIG")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.bottom, 2)
            ForEach(lo..<hi, id: \.self) { i in
                let r = rows[i]
                HStack(spacing: 8) {
                    if r.isRemote {
                        Image(systemName: "person.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.accentSecondary)
                            .help("Cyklar online")
                    }
                    Text(r.name)
                        .font(.system(size: 13, weight: r.isPlayer ? .heavy : .semibold))
                        .foregroundStyle(r.isPlayer ? Theme.accent : (r.isRemote ? Theme.accentSecondary : .white))
                        .lineLimit(1)
                    Spacer()
                    Text(Format.number(r.wattsPerKg, decimals: 1))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                    Text(r.isPlayer ? "" : Format.gap(r.gapSeconds))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .frame(width: 54, alignment: .trailing)
                        .foregroundStyle(r.gapSeconds > 0 ? Theme.bad.opacity(0.9) : Theme.good)
                }
                .padding(.vertical, 3)
                .padding(.horizontal, 8)
                .background(r.isPlayer ? Theme.accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(12)
        .frame(width: 250)
        .glass()
    }
}

struct StatusPanel: View {
    let controller: RideController
    @Environment(AppModel.self) private var model

    var body: some View {
        let hud = controller.hud
        let calm = model.settings.hud.calm
        VStack(alignment: .leading, spacing: 8) {
            if hud.isAutoPaused && !controller.isPaused {
                Label("Autopaus – börja trampa", systemImage: "pause.circle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.warn)
            }
            if controller.autoPedal {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Autotramp: \(Int(controller.hud.power3s.rounded())) W", systemImage: "figure.outdoor.cycle")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.accentSecondary)
                        .contentTransition(.numericText())
                    if !calm {
                        Text("Appen trampar åt dig. Tryck A eller Auto för att sluta.")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            } else if controller.usesVirtualPower {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Simulerad effekt: \(Int(controller.virtualPower.rounded())) W", systemImage: "keyboard")
                        .font(.system(size: 13, weight: .bold))
                    Text("Ingen wattkälla ansluten. Styr med ↑ ↓ (shift = ±50 W).")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
            } else {
                // calm: the devices only show when one of them has lost its connection
                let roles: [SensorRole] = [.trainer, .powerMeter, .heartRate, .cadence]
                if !calm || roles.contains(where: { controller.bluetooth.links[$0].map { $0.status != .connected } ?? false }) {
                    HStack(spacing: 10) {
                        ForEach(roles, id: \.self) { deviceDot($0) }
                    }
                }
                if !calm, !hud.trainerMode.isEmpty, controller.bluetooth.trainerControllable {
                    Text("Trainer: \(hud.trainerMode)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                }
                if let err = controller.bluetooth.trainerControlError {
                    Text(err).font(.system(size: 11)).foregroundStyle(Theme.warn)
                }
            }
            if model.settings.showFPS {
                Text("\(Int(controller.fps.rounded())) FPS · grafik \(controller.quality.rawValue)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(controller.fps < 30 ? Theme.warn : Theme.textSecondary)
            }
            if let mp = controller.multiplayer, !calm {
                let others = hud.leaderboard.filter(\.isRemote).count
                Label(mp.status == .online ? "Online – \(others) till på rutten" : mp.status.label,
                      systemImage: mp.status == .online ? "person.2.fill" : "wifi.exclamationmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(mp.status == .online ? Theme.accentSecondary : Theme.warn)
            }
            if !hud.trainerMode.hasPrefix("ERG"), model.settings.hud.showGears {
                GearControl(controller: controller)
            }
            if hud.canHold {
                PowerHoldControl(controller: controller)
            }
            if !calm {
            HStack(spacing: 14) {
                Label("+\(Int(hud.ascent.rounded())) m", systemImage: "arrow.up.right")
                if hud.lap > 0 { Label("Varv \(hud.lap)", systemImage: "arrow.triangle.2.circlepath") }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(12)
        .glass()
    }

    @ViewBuilder
    private func deviceDot(_ role: SensorRole) -> some View {
        if let link = controller.bluetooth.links[role] {
            HStack(spacing: 4) {
                Circle().fill(link.status == .connected ? Theme.good : Theme.warn).frame(width: 7, height: 7)
                Text(link.role.displayName).font(.system(size: 11, weight: .semibold))
            }
        }
    }
}

struct ElevationStrip: View {
    let route: Route
    let fraction: Double
    let others: [Double]
    let grade: Double
    let elevation: Double

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Image(systemName: grade >= 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.system(size: 14, weight: .heavy))
                Text(Format.number(grade * 100, decimals: 1) + "%")
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(Theme.gradeColor(grade))
            .frame(width: 92)
            ElevationProfileView(route: route, fraction: fraction, others: others)
                .frame(height: 64)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Int(elevation.rounded())) m").font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
                Text("ö.h.").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 60)
        }
        .padding(12)
        .glass()
    }
}

struct BannerStack: View {
    let banners: [Banner]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(banners) { b in
                HStack(spacing: 10) {
                    Image(systemName: b.symbol)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(b.color)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(b.title).font(.system(size: 14, weight: .bold)).lineLimit(1)
                        Text(b.subtitle).font(.system(size: 11)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glass(12)
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: banners)
    }
}

struct HelpPanel: View {
    var body: some View {
        let keys: [(String, String)] = [
            ("↑ / ↓", "Simulerad effekt ±10 W (shift ±50)"), ("← / →", "Virtuell växel lättare / tyngre"), ("Mellanslag", "Pausa / fortsätt"),
            ("C, 1–5", "Kameravinklar"), ("E", "ERG på/av"), ("L", "Lås / släpp nuvarande watt"), ("+ / −", "Passintensitet ±5 % (ERG/wattlås ±5 W)"),
            ("N", "Hoppa till nästa steg"), ("J", "Skicka \"Heja!\" (online)"), ("A", "Autotramp av/på (test)"), ("P", "Ta en bild"), (", .", "Bara detta intervall −/+ 5 W"), ("Esc", "Avsluta åkningen"), ("H", "Visa/dölj hjälp"),
        ]
        LazyVGrid(columns: [GridItem(.fixed(110), alignment: .trailing), GridItem(.flexible(), alignment: .leading)], spacing: 6) {
            ForEach(keys.indices, id: \.self) { i in
                Text(keys[i].0).font(.system(size: 12, weight: .bold, design: .monospaced))
                Text(keys[i].1).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(14)
        .frame(width: 460)
        .glass()
    }
}

struct PausedOverlay: View {
    let controller: RideController

    var body: some View {
        VStack(spacing: 16) {
            Text("Pausad").font(.system(size: 40, weight: .heavy, design: .rounded))
            HStack(spacing: 12) {
                Button("Fortsätt") { controller.togglePause() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                Button("Avsluta") { controller.requestEnd() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(32)
        .glass(22)
    }
}

struct EndRideDialog: View {
    let controller: RideController

    var body: some View {
        let hud = controller.hud
        VStack(spacing: 18) {
            Text("Avsluta åkningen?").font(.system(size: 28, weight: .heavy, design: .rounded))
            HStack(spacing: 28) {
                StatTile(title: "Tid", value: Format.duration(hud.timerTime))
                StatTile(title: "Distans", value: Format.km(hud.distance), unit: "km")
                StatTile(title: "Höjdmeter", value: "\(Int(hud.ascent))", unit: "m")
            }
            .frame(width: 380)
            HStack(spacing: 12) {
                Button("Spara och avsluta") { controller.finish(save: true) }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                Button("Fortsätt cykla") { controller.cancelEnd() }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Släng") { controller.finish(save: false) }
                    .buttonStyle(SecondaryButtonStyle())
                    .foregroundStyle(Theme.bad)
            }
            if hud.timerTime < 30 {
                Text("Åkningar kortare än 30 sekunder sparas inte.")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(30)
        .glass(22)
    }
}

/// "MÅL 155 W · 4:32 · 90 rpm" under the big power number while an interval runs:
/// the one instruction you need, where your eyes already are.
struct TargetLine: View {
    struct Target: Equatable {
        var watts: Double
        var remaining: Double
        var cadence: Int?
    }
    let target: Target
    let power: Double
    let ftp: Double

    var body: some View {
        let off = power - target.watts
        let onTarget = abs(off) <= max(8, target.watts * 0.05)
        HStack(spacing: 6) {
            Text("MÅL")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.black)
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(Theme.zoneColor(power: target.watts, ftp: ftp), in: Capsule())
            Text("\(Int(target.watts.rounded())) W")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: target.watts))
            Text(Format.duration(target.remaining))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            if let c = target.cadence {
                Text("\(c) rpm").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accentSecondary)
            }
            Image(systemName: onTarget ? "checkmark.circle.fill" : (off < 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill"))
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(onTarget ? Theme.good : Theme.warn)
                .contentTransition(.symbolEffect(.replace))
                .help(onTarget ? "I målet" : (off < 0 ? "Öka effekten" : "Sänk effekten"))
        }
        .animation(Motion.snappy, value: onTarget)
        .animation(Motion.smooth, value: target.watts)
    }
}

/// The whole workout as coloured blocks along the bottom of the screen, with the
/// current block lit and a marker for where you are.
struct WorkoutTimeline: View {
    let status: RideEngine.WorkoutStatus
    let ftp: Double

    var body: some View {
        let w = status.workout
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(status.isFinished ? "KLART" : "KVAR")
                    .font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.textSecondary)
                Text(Format.duration(max(0, w.duration - status.elapsed)))
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 92, alignment: .leading)
            WorkoutChart(workout: w, ftp: ftp, progress: status.elapsed)
                .frame(height: 38)
            VStack(alignment: .trailing, spacing: 1) {
                Text(stepCount).font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.textSecondary)
                Text(Format.duration(w.duration))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 60, alignment: .trailing)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glass()
    }

    private var stepCount: String {
        guard let i = status.stepIndex else { return "PASS" }
        return "STEG \(i + 1)/\(status.workout.steps.count)"
    }
}

/// A brief white flash, like a camera shutter.
struct PhotoFlash: View {
    let trigger: Int
    @State private var opacity = 0.0

    var body: some View {
        Color.white.opacity(opacity)
            .ignoresSafeArea()
            .onChange(of: trigger) {
                opacity = 0.55
                withAnimation(.easeOut(duration: 0.45)) { opacity = 0 }
            }
    }
}
