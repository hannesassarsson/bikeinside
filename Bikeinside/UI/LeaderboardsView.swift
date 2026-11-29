import BikeinsideCore
import SwiftUI

/// Segment leaderboards for every climb and sprint, globally or within your club.
struct LeaderboardsView: View {
    @Environment(AppModel.self) private var model
    @State private var routeId = RouteLibrary.all[0].id
    @State private var segmentId: String?
    @State private var clubOnly = false
    @State private var entries: [LeaderboardService.Entry] = []
    @State private var loading = false

    var body: some View {
        @Bindable var model = model
        let route = model.route(id: routeId)
        VStack(alignment: .leading, spacing: 20) {
            Text("Topplistor").font(.system(size: 30, weight: .heavy, design: .rounded))
            Text("Snabbaste tiderna på varje klättring och spurt bland alla Pedly-cyklister – eller bara din klubb.")
                .foregroundStyle(Theme.textSecondary)

            Card {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle("Din klubb")
                    HStack {
                        TextField("Klubbkod, t.ex. ck-hammarby", text: $model.settings.club)
                            .textFieldStyle(.roundedBorder).frame(width: 260)
                        Toggle("Publicera mina segmenttider", isOn: $model.settings.publishTimes)
                    }
                    Text("Med samma klubbkod hamnar ni på samma klubblista. Publicerat: ditt namn, tid och watt – inget annat.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }
            }

            HStack {
                Picker("Värld", selection: $routeId) {
                    ForEach(RouteLibrary.all, id: \.id) { Text($0.name).tag($0.id) }
                    ForEach(model.importedRoutes) { Text($0.name).tag($0.id) }
                }
                .frame(width: 260)
                Picker("", selection: $clubOnly) {
                    Text("Alla").tag(false)
                    Text("Min klubb").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                .disabled(model.settings.club.isEmpty)
            }

            HStack(spacing: 8) {
                ForEach(route.segments) { seg in
                    Button {
                        segmentId = seg.id
                    } label: {
                        Label(seg.name, systemImage: seg.kind == .climb ? "mountain.2.fill" : "bolt.fill")
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background((segmentId == seg.id ? Theme.accent : Color.white.opacity(0.08)), in: Capsule())
                            .foregroundStyle(segmentId == seg.id ? Color.black : Color.white)
                    }
                    .buttonStyle(.plain)
                }
            }

            Card {
                VStack(spacing: 8) {
                    if loading {
                        ProgressView()
                    } else if entries.isEmpty {
                        Text(segmentId == nil ? "Välj en klättring eller spurt." : "Inga tider ännu – bli först!")
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                    } else {
                        ForEach(entries) { e in
                            HStack(spacing: 12) {
                                Text(e.rank <= 3 ? ["🥇", "🥈", "🥉"][e.rank - 1] : "\(e.rank)")
                                    .frame(width: 30)
                                    .font(.system(size: 14, weight: .bold))
                                Text(e.name).font(.system(size: 14, weight: e.is_me ? .heavy : .semibold))
                                    .foregroundStyle(e.is_me ? Theme.accent : .white)
                                if let c = e.club { Text(c).font(.system(size: 11)).foregroundStyle(Theme.textSecondary) }
                                Spacer()
                                if let w = e.watts { Text("\(Int(w)) W").foregroundStyle(Theme.textSecondary).monospacedDigit() }
                                if let k = e.wkg { Text(Format.number(k, decimals: 1) + " W/kg").foregroundStyle(Theme.textSecondary).monospacedDigit() }
                                Text(Format.duration(e.seconds)).font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
                                    .frame(width: 70, alignment: .trailing)
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            .background(e.is_me ? Theme.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: routeId) { _, _ in segmentId = model.route(id: routeId).segments.first?.id }
        .onAppear { if segmentId == nil { segmentId = route.segments.first?.id } }
        .task(id: "\(segmentId ?? "")|\(clubOnly)|\(model.settings.club)") { await load() }
    }

    private func load() async {
        guard let id = segmentId else { entries = []; return }
        loading = true
        entries = await LeaderboardService.top(segmentId: id, club: clubOnly ? model.settings.club : nil, limit: 50)
        loading = false
    }
}
