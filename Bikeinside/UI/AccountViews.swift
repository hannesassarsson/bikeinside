import BikeinsideCore
import Combine
import SwiftUI

/// Sign in to the Pedly account shared with the web app.
struct AccountCard: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        let acc = model.account
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Pedly-konto")
                if let p = acc.profile {
                    HStack(spacing: 12) {
                        Text(String(p.display_name.prefix(1)).uppercased())
                            .font(.system(size: 18, weight: .heavy))
                            .frame(width: 40, height: 40)
                            .background(Theme.accent.opacity(0.8), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.display_name).font(.system(size: 15, weight: .bold))
                            Text("@\(p.username)").font(.system(size: 12)).foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                        }
                        Spacer()
                        Button("Logga ut") { acc.signOut() }.buttonStyle(SecondaryButtonStyle())
                    }
                    Text("Dina lopp och dagens plan syns på startsidan. Anmäl dig, planera och lägg till vänner på webben.")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    Link(destination: PedlyAccount.webURL) {
                        Label("Öppna Pedly på webben", systemImage: "safari")
                    }
                    .font(.system(size: 13, weight: .semibold))
                } else {
                    Text("Logga in med samma konto som på webben för att anmäla dig till lopp, se din plan och chatta under loppen.")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    TextField("E-post", text: $email).textFieldStyle(.roundedBorder).textContentType(.username)
                    SecureField("Lösenord", text: $password).textFieldStyle(.roundedBorder).textContentType(.password)
                        .onSubmit { signIn() }
                    if let e = acc.error {
                        Label(e, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Theme.warn)
                    }
                    HStack {
                        Button { signIn() } label: {
                            Text(acc.busy ? "Loggar in…" : "Logga in")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(acc.busy || email.isEmpty || password.isEmpty)
                        Spacer()
                        Link("Skapa konto på webben", destination: PedlyAccount.webURL)
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func signIn() {
        let e = email.trimmingCharacters(in: .whitespaces), p = password
        Task {
            await model.account.signIn(email: e, password: p)
            if model.account.isSignedIn { password = "" }
        }
    }
}

/// Start page strip: your upcoming races and today's plan, each one click from riding.
struct EventsStrip: View {
    @Environment(AppModel.self) private var model
    @State private var now = Date()
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        let acc = model.account
        if acc.isSignedIn && (!acc.myEvents.isEmpty || !acc.todaysPlan.isEmpty) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle("Dina lopp och dagens plan")
                    Spacer()
                    Button { Task { await acc.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                        .help("Uppdatera")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(acc.myEvents) { e in eventCard(e) }
                        ForEach(acc.todaysPlan) { p in planCard(p) }
                    }
                    .padding(.vertical, 4)
                }
            }
            .onReceive(timer) { now = $0; if Int(now.timeIntervalSince1970) % 120 < 30 { Task { await acc.refresh() } } }
            .task { await acc.refresh() }
        }
    }

    private func eventCard(_ e: PedlyAccount.Event) -> some View {
        let route = model.route(id: e.route_id.replacingOccurrences(of: RouteLibrary.reversedSuffix, with: ""))
        let secs = e.starts_at.timeIntervalSince(now)
        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                LandscapeArt(theme: route.theme, surface: route.surface, weather: .day, season: model.settings.season.resolved(), seed: route.seed)
                    .frame(width: 250, height: 70)
                Text(e.isRace ? "LOPP" : "GRUPPTUR")
                    .font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(e.isRace ? Theme.accent : Theme.accentSecondary, in: Capsule())
                    .foregroundStyle(.black)
                    .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(e.title).font(.system(size: 14, weight: .bold)).lineLimit(1)
            Text("\(route.name)\(e.reverse ? " baklänges" : "") · \(model.account.signupCounts[e.id] ?? 1) anmälda")
                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            HStack {
                Text(secs > 0 ? "Start om \(Format.duration(secs))" : "Pågår")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(secs < 15 * 60 ? Theme.warn : .white)
                Spacer()
                Button(e.isOpen ? "Kör" : "Senare") { model.startEvent(e) }
                    .buttonStyle(PrimaryButtonStyle())
                    .controlSize(.small)
                    .disabled(!e.isOpen)
                    .help(e.isOpen ? "Gå in i loppet – alla startar samtidigt" : "Öppnar 15 minuter före start")
            }
        }
        .padding(10)
        .frame(width: 270)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(e.isOpen ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.cardStroke), lineWidth: e.isOpen ? 2 : 1))
        .hoverLift(1.015)
    }

    private func planCard(_ p: PedlyAccount.Planned) -> some View {
        let route = model.route(id: p.route_id.replacingOccurrences(of: RouteLibrary.reversedSuffix, with: ""))
        let workout = p.workout_id.flatMap { id in model.allWorkouts.first { $0.id == id } }
        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                LandscapeArt(theme: route.theme, surface: route.surface, weather: p.weather.flatMap(WeatherChoice.init(rawValue:)) ?? .day,
                             season: p.season.flatMap(SeasonChoice.init(rawValue:))?.resolved() ?? model.settings.season.resolved(), seed: route.seed)
                    .frame(width: 250, height: 70)
                Text("DAGENS PLAN")
                    .font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Theme.good, in: Capsule())
                    .foregroundStyle(.black)
                    .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text("\(route.name)\(p.reverse ? " baklänges" : "")").font(.system(size: 14, weight: .bold))
            Text([p.start_time.map { String($0.prefix(5)) }, workout?.name ?? "Fri cykling", p.note].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            HStack {
                Spacer()
                Button("Kör planen") { model.startPlanned(p) }
                    .buttonStyle(PrimaryButtonStyle(color: Theme.good))
                    .controlSize(.small)
            }
        }
        .padding(10)
        .frame(width: 270)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cardStroke))
        .hoverLift(1.015)
    }
}

/// Today's workouts planned in intervals.icu, ready to ride in the selected world.
struct IntervalsTodayStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.intervalsKey != nil && (!model.intervalsToday.isEmpty || model.intervalsPlanError != nil) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionTitle("Dagens pass från intervals.icu")
                        Spacer()
                        Button { Task { await model.refreshIntervalsPlan() } } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.borderless)
                            .help("Hämta igen")
                    }
                    if let err = model.intervalsPlanError {
                        Text(err).font(.system(size: 12)).foregroundStyle(Theme.warn)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(model.intervalsToday) { card($0) }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .task(id: model.intervalsKey) { await model.refreshIntervalsPlan() }
    }

    private func card(_ p: IntervalsPlan.Planned) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("INTERVALS.ICU")
                    .font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Theme.accentSecondary, in: Capsule())
                    .foregroundStyle(.black)
                Spacer()
                if let w = p.workout {
                    Text(Format.duration(w.duration)).font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
                }
            }
            Text(p.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
            if let w = p.workout {
                WorkoutChart(workout: w, ftp: model.profile.ftp)
                    .frame(height: 38)
            } else {
                Text("Passet har inga watt-steg som Pedly kan köra – kör fritt eller lägg in steg i intervals.icu.")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).lineLimit(2)
            }
            HStack {
                Text("i \(model.route(id: model.selectedRouteId).name)")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                Spacer()
                Button("Kör passet") { model.startIntervals(p) }
                    .buttonStyle(PrimaryButtonStyle(color: Theme.accentSecondary))
                    .controlSize(.small)
                    .disabled(p.workout == nil)
            }
        }
        .padding(10)
        .frame(width: 290)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cardStroke))
        .hoverLift(1.015)
    }
}

/// Race chat in the ride HUD (messages from the web and other Pedly riders).
struct EventChatPanel: View {
    let controller: RideController
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "bubble.left.and.bubble.right.fill").foregroundStyle(Theme.accentSecondary)
                Text("LOPPCHATT").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.textSecondary)
                Spacer()
            }
            ForEach(controller.chat.suffix(5)) { m in
                HStack(alignment: .top, spacing: 6) {
                    Text(controller.name(of: m.user_id)).font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.accent)
                    Text(m.body).font(.system(size: 12)).lineLimit(2)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if controller.chat.isEmpty {
                Text("Inga meddelanden än.").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 6) {
                TextField("Skriv…", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    .focused($typing)
                    .onSubmit { send() }
                ForEach(["👍", "🔥", "😅"], id: \.self) { e in
                    Button(e) { controller.sendChat(e) }.buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(width: 300, alignment: .leading)
        .background(.ultraThinMaterial.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(Motion.smooth, value: controller.chat.count)
    }

    private func send() {
        controller.sendChat(text)
        text = ""
        typing = false
    }
}
