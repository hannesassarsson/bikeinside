import BikeinsideCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 244)
            Rectangle().fill(.white.opacity(0.06)).frame(width: 1).ignoresSafeArea()
            ScrollView {
                Group {
                    switch model.section {
                    case .ride: StartRideView()
                    case .workouts: WorkoutsView()
                    case .climbs: ClimbsView()
                    case .history: HistoryView()
                    case .devices: DevicesView()
                    case .plan: PlanStatsView()
                    case .leaderboards: LeaderboardsView()
                    case .profile: ProfileView()
                    }
                }
                // each section rises in softly when you switch to it
                .id(model.section)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 14)), removal: .opacity))
                .padding(28)
                .padding(.top, 10)
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .animation(Motion.smooth, value: model.section)
        }
        .background(Theme.pageBackground)
    }
}

/// Dark sidebar with the logo, a sliding selection pill and the device status.
struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Namespace private var pill
    @State private var hovered: AppModel.Section?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: "bicycle")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.black.opacity(0.85))
                    .frame(width: 34, height: 34)
                    .background(LinearGradient(colors: [Theme.accent, Color(red: 1.0, green: 0.38, blue: 0.16)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .shadow(color: Theme.accent.opacity(0.35), radius: 8, y: 3)
                Text("Pedly")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, 18)

            ForEach(AppModel.Section.allCases, id: \.self) { s in
                let selected = model.section == s
                Button {
                    model.section = s
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: s.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(selected ? Theme.accent : Theme.textSecondary)
                            .frame(width: 20)
                        Text(s.title)
                            .font(.system(size: 14, weight: selected ? .bold : .medium))
                            .lineLimit(1)
                            .foregroundStyle(selected ? .white : .white.opacity(0.78))
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Theme.accent.opacity(0.16))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Theme.accent).frame(width: 3, height: 18).offset(x: -1)
                                }
                                .matchedGeometryEffect(id: "pill", in: pill)
                        } else if hovered == s {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.05))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? s : (hovered == s ? nil : hovered) }
                .padding(.horizontal, 10)
            }
            .animation(Motion.snappy, value: model.section)

            Spacer()

            VStack(spacing: 8) {
                UpdateBadge()
                DeviceSummary()
            }
            .padding(12)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sidebar.ignoresSafeArea())
    }
}

/// Compact device status in the sidebar.
struct DeviceSummary: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let bt = model.bluetooth
        VStack(alignment: .leading, spacing: 6) {
            if let msg = bt.radio.message {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.warn)
            } else if bt.links.isEmpty {
                Label("Inga enheter anslutna", systemImage: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(SensorRole.allCases, id: \.self) { role in
                    if let l = bt.links[role] {
                        HStack(spacing: 6) {
                            Circle().fill(l.status == .connected ? Theme.good : Theme.warn).frame(width: 7, height: 7)
                            Text(l.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            Spacer()
                            Text(l.lastValue).font(.system(size: 10)).foregroundStyle(Theme.textSecondary).monospacedDigit()
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
        .onTapGesture { model.section = .devices }
    }
}

// MARK: - Start ride

struct StartRideView: View {
    @Environment(AppModel.self) private var model
    @State private var worldFilter: WorldFilter = .all

    enum WorldFilter: String, CaseIterable, Identifiable {
        case all, flat, rolling, hilly, long, gravel
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "Alla"
            case .flat: return RouteTerrain.flat.label
            case .rolling: return RouteTerrain.rolling.label
            case .hilly: return RouteTerrain.hilly.label
            case .long: return "Över 2 mil"
            case .gravel: return "Grus"
            }
        }
        func includes(_ r: Route) -> Bool {
            switch self {
            case .all: return true
            case .flat: return r.terrain == .flat
            case .rolling: return r.terrain == .rolling
            case .hilly: return r.terrain == .hilly
            case .long: return r.length >= 20_000
            case .gravel: return r.surface == .gravel
            }
        }
    }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 26) {
            header
                .appear(delay: 0, from: .top, distance: 10)

            EventsStrip()
                .appear(delay: 0.03)

            IntervalsTodayStrip()
                .appear(delay: 0.04)

            StartHero()
                .appear(delay: 0.05)

            WeeklyClimbCard()
                .appear(delay: 0.07)

            HStack(alignment: .center) {
                SectionTitle("Välj värld")
                Spacer()
                Picker("", selection: $worldFilter.animation(Motion.smooth)) {
                    ForEach(WorldFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 480)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16)], spacing: 16) {
                ForEach(Array(RouteLibrary.all.filter { worldFilter.includes(model.route(id: $0.id)) }.enumerated()), id: \.element.id) { i, bp in
                    RouteCard(route: model.route(id: bp.id), selected: model.selectedRouteId == bp.id)
                        .onTapGesture { model.selectedRouteId = bp.id }
                        .appear(delay: 0.04 * Double(i))
                }
                ForEach(model.importedRoutes.filter { worldFilter.includes(model.route(id: $0.id)) }) { imp in
                    RouteCard(route: model.route(id: imp.id), selected: model.selectedRouteId == imp.id)
                        .onTapGesture { model.selectedRouteId = imp.id }
                        .contextMenu {
                            Button("Ta bort rundan", role: .destructive) { model.deleteImportedRoute(imp.id) }
                        }
                        .overlay(alignment: .topTrailing) {
                            Text("GPX").font(.system(size: 10, weight: .heavy))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Theme.accent, in: Capsule()).foregroundStyle(.black)
                                .padding(22)
                        }
                }
                ImportGPXCard()
            }

            ReadinessCard()

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle("Läge")
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            Picker("", selection: Binding(
                                get: { model.selectedWorkoutId == nil ? 0 : 1 },
                                set: { v in
                                    if v == 0 { model.selectedWorkoutId = nil }
                                    else if model.selectedWorkoutId == nil { model.section = .workouts }
                                })
                            ) {
                                Text("Fri cykling").tag(0)
                                Text("Träningspass").tag(1)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            if let w = model.selectedWorkout {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(w.name).font(.system(size: 15, weight: .bold))
                                        Text("\(Format.duration(w.duration)) · TSS \(Int(w.estimatedTSS(ftp: model.profile.ftp)))")
                                            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                                    }
                                    Spacer()
                                    Button("Byt pass") { model.section = .workouts }
                                        .buttonStyle(SecondaryButtonStyle())
                                }
                                WorkoutChart(workout: w, ftp: model.profile.ftp).frame(height: 54)
                            } else {
                                Text("Cykla fritt. Trainern känner av backarna i världen.")
                                    .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle("Medcyklister")
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Picker("Grupp", selection: $model.settings.paceGroup) {
                                ForEach(PaceGroup.allCases) { g in
                                    Text(g == .none ? g.title : "\(g.title) · \(Format.number(g.wattsPerKg, decimals: 1)) W/kg").tag(g)
                                }
                            }
                            .labelsHidden()
                            Text(model.settings.paceGroup == .none
                                 ? "Du har vägen för dig själv."
                                 : "Sex datorstyrda cyklister. Lägg dig bakom en rygg så sparar du ~30 % luftmotstånd.")
                                .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                            Divider().opacity(0.3)
                            Toggle("Cykla online med andra", isOn: $model.settings.multiplayerEnabled)
                                .font(.system(size: 13, weight: .semibold))
                            if model.settings.multiplayerEnabled {
                                HStack {
                                    Text("Rumskod").font(.system(size: 12))
                                    TextField("alla", text: $model.settings.multiplayerRoom)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 140)
                                    Text("Samma kod + samma värld = ni ser varandra")
                                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                                }
                            }
                            Divider().opacity(0.3)
                            HStack {
                                Text("Trainerkänsla").font(.system(size: 13, weight: .semibold))
                                Slider(value: $model.settings.trainerDifficulty, in: 0...1, step: 0.05)
                                Text("\(Int(model.settings.trainerDifficulty * 100)) %").monospacedDigit().frame(width: 44)
                            }
                            .help("Hur mycket av backarnas lutning trainern återger. Hastigheten i spelet påverkas inte.")
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }

        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 24) {
            LevelBar(progression: model.progression)
                .frame(width: 300)
            Spacer()
            HStack(spacing: 10) {
                HeaderStat(symbol: "bicycle", value: "\(model.history.count)", unit: "åkningar")
                HeaderStat(symbol: "point.topleft.down.to.point.bottomright.curvepath", value: Format.number(model.totalDistanceKm, decimals: 0), unit: "km")
                HeaderStat(symbol: "clock", value: Format.number(model.totalHours, decimals: 1), unit: "timmar")
            }
        }
    }
}

/// Compact pill with an icon, a number and a unit.
struct HeaderStat: View {
    let symbol: String
    let value: String
    let unit: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.accent)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(unit)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.panel, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.06)))
    }
}

/// Big card at the top of the start page: a painted preview of the chosen world
/// in the chosen weather and season, with the route facts and the start button.
struct StartHero: View {
    @Environment(AppModel.self) private var model
    @State private var previewing: Workout?

    var body: some View {
        @Bindable var model = model
        let route = model.route(id: model.selectedRouteId)
        let weather = model.settings.weather.resolved()
        let season = model.settings.season.resolved()
        ZStack(alignment: .bottomLeading) {
            LandscapeArt(theme: route.theme, surface: route.surface, weather: weather, season: season, seed: route.seed)
                .id("\(route.id)-\(weather.rawValue)-\(season.rawValue)")
                .transition(.opacity)
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.15), .black.opacity(0.72)],
                           startPoint: .top, endPoint: .bottom)

            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Hej \(model.profile.name)!")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                    Text(route.name)
                        .font(.system(size: 42, weight: .heavy, design: .rounded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.opacity)
                        .shadow(color: .black.opacity(0.3), radius: 8, y: 2)
                    HStack(spacing: 8) {
                        HeroChip(symbol: "point.topleft.down.to.point.bottomright.curvepath", text: "\(Format.km(route.length)) km")
                        HeroChip(symbol: "arrow.up.right", text: "\(Int(route.totalAscent)) hm")
                        HeroChip(symbol: "chart.line.uptrend.xyaxis", text: "max \(Format.number(route.maxGrade * 100, decimals: 0)) %")
                        if route.surface == .gravel { HeroChip(symbol: "circle.dotted", text: "Grus") }
                        if model.reverseDirection && !model.isImported { HeroChip(symbol: "arrow.uturn.backward", text: "Baklänges") }
                    }
                    if route.place != nil {
                        Text(PlaceMap.credit).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                    }
                    if let w = model.selectedWorkout {
                        Button { previewing = w } label: {
                            Label("\(w.name) · \(Format.duration(w.duration)) · visa passet", systemImage: "chart.bar.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .buttonStyle(.plain)
                        .help("Förhandsvisa hela passet")
                    } else {
                        Label("Fri cykling", systemImage: "figure.outdoor.cycle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 10) {
                    RouteMapView(route: route, aspect: 1.8, detailed: true)
                        .frame(width: 378, height: 210)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.35)))
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    ReadinessHint()
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.35), in: Capsule())
                    Button {
                        model.startRide()
                    } label: {
                        Label("Starta åkningen", systemImage: "play.fill")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .padding(26)
        }
        .frame(height: 400)
        .sheet(item: $previewing) { w in WorkoutPreview(workout: w) }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                ChipMenu(title: "Väder", selection: $model.settings.weather, options: WeatherChoice.allCases,
                         label: { $0.title }, symbol: { $0.symbol })
                ChipMenu(title: "Årstid", selection: $model.settings.season, options: SeasonChoice.allCases,
                         label: { $0.title }, symbol: { $0.symbol })
                Button {
                    model.reverseDirection.toggle()
                } label: {
                    Label("Baklänges", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(model.reverseDirection ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                        .foregroundStyle(model.reverseDirection ? Color.black : Color.white)
                }
                .buttonStyle(.plain)
                .disabled(model.isImported)
                .opacity(model.isImported ? 0.5 : 1)
                .help("Kör rundan åt andra hållet")
            }
            .padding(16)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.10)))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
        .animation(Motion.smooth, value: model.selectedRouteId)
        .animation(Motion.smooth, value: model.settings.weather)
        .animation(Motion.smooth, value: model.settings.season)
        .animation(Motion.snappy, value: model.reverseDirection)
    }
}

/// Small frosted fact chip on the hero image.
struct HeroChip: View {
    let symbol: String
    let text: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
    }
}

/// Frosted pill that opens a menu of options (weather, season…).
struct ChipMenu<Option: Hashable & Identifiable>: View {
    let title: String
    @Binding var selection: Option
    let options: [Option]
    let label: (Option) -> String
    let symbol: (Option) -> String

    var body: some View {
        Menu {
            ForEach(options) { o in
                Button {
                    selection = o
                } label: {
                    Label(label(o), systemImage: symbol(o))
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol(selection))
                    .contentTransition(.symbolEffect(.replace))
                Text(label(selection))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.7)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(.ultraThinMaterial, in: Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(title)
    }
}

struct ReadinessHint: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let bt = model.bluetooth
        if bt.links[.trainer] == nil && bt.links[.powerMeter] == nil {
            Label("Ingen trainer ansluten – du kan cykla med simulerad effekt (piltangenterna).", systemImage: "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
        } else if let t = bt.links[.trainer], t.status != .connected {
            Label("Väntar på \(t.name)… trampa ett varv för att väcka den.", systemImage: "hourglass")
                .font(.system(size: 12))
                .foregroundStyle(Theme.warn)
        } else {
            Label("Redo att cykla!", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.good)
        }
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .bold))
            .tracking(1)
            .foregroundStyle(Theme.textSecondary)
    }
}

struct RouteCard: View {
    let route: Route
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                RouteMapView(route: route)
                Text(themeName + " · " + route.terrain.label.uppercased() + (route.surface == .gravel ? " · GRUS" : ""))
                    .font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(8)
            }
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .bold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, Theme.accent)
                        .padding(8)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            ElevationProfileView(route: route, color: .white)
                .frame(height: 26)
                .opacity(0.8)
            Text(route.name).font(.system(size: 18, weight: .bold, design: .rounded))
            Text(route.summary)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(3, reservesSpace: true)
            HStack(spacing: 14) {
                Label("\(Format.km(route.length)) km", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                Label("\(Int(route.totalAscent)) m", systemImage: "arrow.up.right")
                Label("max \(Format.number(route.maxGrade * 100, decimals: 0)) %", systemImage: "chart.line.uptrend.xyaxis")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(selected ? AnyShapeStyle(Theme.panelHighlight) : AnyShapeStyle(Theme.cardFill), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected ? Theme.accent : .white.opacity(0.06), lineWidth: selected ? 2 : 1))
        .contentShape(Rectangle())
        .scaleEffect(selected ? 1.0 : 0.985)
        .animation(Motion.snappy, value: selected)
        .hoverLift()
    }

    private var themeName: String {
        if let region = PlaceMap.region(route.place) { return region.uppercased() }
        switch route.theme {
        case .forest: return "SKOG"
        case .lake: return "SJÖ"
        case .mountain: return "FJÄLL"
        case .coast: return "SKÄRGÅRD"
        }
    }

}

/// Level badge with XP progress towards the next level.
struct LevelBar: View {
    let progression: Progression

    var body: some View {
        HStack(spacing: 10) {
            Text("\(progression.level)")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .frame(width: 32, height: 32)
                .background(Theme.accent, in: Circle())
                .foregroundStyle(.black)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Nivå \(progression.level)").font(.system(size: 12, weight: .bold))
                    Spacer()
                    Text("\(progression.xp - Progression.xpRequired(forLevel: progression.level)) / \(Progression.xpRequired(forLevel: progression.level + 1) - Progression.xpRequired(forLevel: progression.level)) XP")
                        .font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                }
                ProgressView(value: progression.levelProgress).tint(Theme.accent)
            }
        }
    }
}
