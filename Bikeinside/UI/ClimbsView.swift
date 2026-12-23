import BikeinsideCore
import SwiftUI

/// Every climb in Pedly's worlds, hardest first. Ride one on its own: the ride
/// starts at the foot and finishes on the top, timed on the climb's leaderboard.
struct ClimbsView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all, hard, medium, easy
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "Alla"
            case .hard: return "HC och Kat 1"
            case .medium: return "Kat 2–3"
            case .easy: return "Kat 4"
            }
        }
        func includes(_ c: ClimbCategory) -> Bool {
            switch self {
            case .all: return true
            case .hard: return c <= .cat1
            case .medium: return c == .cat2 || c == .cat3
            case .easy: return c == .cat4
            }
        }
    }

    private var climbs: [ClimbInfo] { ClimbCatalog.all.filter { filter.includes($0.category) } }
    private var ridden: Int { ClimbCatalog.all.filter { model.progression.climbsDone.contains($0.id) }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Backar").font(.system(size: 30, weight: .heavy, design: .rounded))
                    Text("Alla backar i Pedlys världar. Cykla en backe på egen hand – start vid foten, mål på toppen. Tiden räknas på backens topplista.")
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 20)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(ridden) av \(ClimbCatalog.all.count)")
                        .font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("backar avklarade").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
            }

            Picker("", selection: $filter) {
                ForEach(Filter.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 460)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                ForEach(climbs) { c in
                    ClimbCard(climb: c, best: model.personalBests[c.id], done: model.progression.climbsDone.contains(c.id),
                              weekly: c.id == ClimbCatalog.climbOfTheWeek(for: .now).id, rider: model.profile) {
                        model.startClimb(c)
                    }
                    .hoverLift(1.012)
                }
            }
            .animation(Motion.smooth, value: filter)
        }
    }
}

struct ClimbCard: View {
    let climb: ClimbInfo
    let best: Double?
    var done = false
    var weekly = false
    let rider: RiderProfile
    let onRide: () -> Void

    /// The pace most people hold on a climb of this length: a little under FTP.
    private var pacingWatts: Double { (rider.ftp * (climb.length > 3000 ? 0.88 : 0.95)).rounded() }

    var body: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    CategoryBadge(category: climb.category)
                    Text(climb.routeName + (climb.surface == .gravel ? " · grus" : ""))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    if weekly {
                        Text("VECKANS BACKE").font(.system(size: 10, weight: .heavy))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Theme.accent, in: Capsule()).foregroundStyle(.black)
                    }
                    if done {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.good)
                            .help("Du har cyklat den här backen")
                    }
                }
                Text(climb.name)
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .lineLimit(1)

                ClimbProfileChart(profile: climb.profile, length: climb.length)
                    .frame(height: 64)

                HStack(spacing: 10) {
                    StatTile(title: "Längd", value: Format.km(climb.length), unit: "km")
                    StatTile(title: "Höjd", value: "\(Int(climb.gain.rounded()))", unit: "m")
                    StatTile(title: "Snitt", value: Format.number(climb.averageGrade * 100), unit: "%", color: Theme.gradeColor(climb.averageGrade))
                    StatTile(title: "Max", value: Format.number(climb.maxGrade * 100), unit: "%", color: Theme.gradeColor(climb.maxGrade))
                }

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let best {
                            Text("Ditt bästa: \(Format.duration(best))")
                                .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        } else {
                            Text("Inte cyklad än").font(.system(size: 13, weight: .semibold))
                        }
                        Text("≈ \(Format.duration(climb.estimatedSeconds(rider: rider, power: pacingWatts))) i \(Int(pacingWatts)) W")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).monospacedDigit()
                    }
                    Spacer()
                    Button(action: onRide) {
                        Label("Cykla backen", systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .controlSize(.small)
                }
            }
        }
    }
}

struct CategoryBadge: View {
    let category: ClimbCategory

    private var color: Color {
        switch category {
        case .hc: return Theme.bad
        case .cat1: return Theme.accent
        case .cat2: return Theme.warn
        case .cat3: return Theme.accentSecondary
        case .cat4: return Theme.good
        }
    }

    var body: some View {
        Text(category.label)
            .font(.system(size: 11, weight: .heavy))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.6), lineWidth: 1))
            .foregroundStyle(color)
    }
}

/// Climb profile from foot to top, each slice coloured by its steepness.
struct ClimbProfileChart: View {
    let profile: [Double]
    let length: Double

    var body: some View {
        Canvas { ctx, size in
            guard profile.count > 1, let lo = profile.min(), let hi = profile.max() else { return }
            let span = max(hi - lo, 1)
            let n = profile.count - 1
            let slice = length / Double(n)
            func point(_ i: Int) -> CGPoint {
                CGPoint(x: size.width * CGFloat(i) / CGFloat(n),
                        y: size.height - 4 - (size.height - 8) * CGFloat((profile[i] - lo) / span))
            }
            for i in 1...n {
                let a = point(i - 1), b = point(i)
                var p = Path()
                p.move(to: CGPoint(x: a.x, y: size.height))
                p.addLine(to: a)
                p.addLine(to: b)
                p.addLine(to: CGPoint(x: b.x, y: size.height))
                p.closeSubpath()
                let grade = (profile[i] - profile[i - 1]) / slice
                ctx.fill(p, with: .color(Theme.gradeColor(grade).opacity(0.55)))
            }
            var line = Path()
            line.move(to: point(0))
            for i in 1...n { line.addLine(to: point(i)) }
            ctx.stroke(line, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
        }
        .accessibilityLabel("Höjdprofil")
    }
}

/// This week's featured climb, on the start page.
struct WeeklyClimbCard: View {
    @Environment(AppModel.self) private var model
    @State private var leaders: [LeaderboardService.Entry] = []

    var body: some View {
        let c = ClimbCatalog.climbOfTheWeek(for: .now)
        let best = model.personalBests[c.id]
        Card(padding: 16) {
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("VECKANS BACKE").font(.system(size: 11, weight: .heavy)).tracking(1)
                            .foregroundStyle(Theme.accent)
                        CategoryBadge(category: c.category)
                    }
                    Text(c.name).font(.system(size: 24, weight: .heavy, design: .rounded))
                    Text("\(c.routeName) · \(Format.km(c.length)) km · \(Int(c.gain.rounded())) m · \(Format.number(c.averageGrade * 100)) % snitt")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                    Text(best.map { "Ditt bästa: \(Format.duration($0)). Slå det i veckan!" } ?? "Ny backe varje måndag. Hur snabbt tar du dig upp?")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    if !leaders.isEmpty {
                        HStack(spacing: 12) {
                            ForEach(leaders.prefix(3)) { l in
                                Text("\(l.rank). \(l.name) \(Format.duration(l.seconds))")
                                    .font(.system(size: 11, weight: l.is_me ? .bold : .semibold))
                                    .foregroundStyle(l.is_me ? Theme.accent : .white.opacity(0.85))
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .frame(minWidth: 220, alignment: .leading)
                ClimbProfileChart(profile: c.profile, length: c.length)
                    .frame(height: 70)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .trailing, spacing: 8) {
                    Button { model.startClimb(c) } label: { Label("Cykla backen", systemImage: "play.fill") }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Alla backar") { model.section = .climbs }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .task(id: c.id) { leaders = await LeaderboardService.top(segmentId: c.id, club: nil, limit: 3) }
    }
}
