import SwiftUI

/// Sidebar: appears when a newer build exists; one click downloads, swaps and restarts.
struct UpdateBadge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let u = model.updater
        Group {
            switch u.phase {
            case .available(let a):
                Button { Task { await u.install() } } label: {
                    row(symbol: "arrow.down.circle.fill", title: "Uppdatera Pedly", detail: a.title)
                }
                .buttonStyle(.plain)
                .help("Laddar ner, byter ut appen och startar om. Tar några sekunder.")
            case .downloading:
                row(symbol: "arrow.down.circle", title: "Laddar ner…", detail: "Pedly startar om strax", busy: true)
            case .installing:
                row(symbol: "shippingbox", title: "Installerar…", detail: "Pedly startar om strax", busy: true)
            case .failed(let message) where message.contains("Flytta"):
                row(symbol: "exclamationmark.triangle.fill", title: "Kan inte uppdatera", detail: message)
            default:
                EmptyView()
            }
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(Motion.smooth, value: u.phase)
    }

    private func row(symbol: String, title: String, detail: String, busy: Bool = false) -> some View {
        HStack(spacing: 10) {
            if busy {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.accent)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .bold))
                Text(detail).font(.system(size: 11)).foregroundStyle(Theme.textSecondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent.opacity(0.35)))
        .hoverLift(1.02)
    }
}

/// Profile: which builds to follow, what is installed, check now.
struct UpdatesCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var u = model.updater
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Uppdateringar")
                HStack(spacing: 8) {
                    Text("Version \(AppUpdater.currentVersion)").font(.system(size: 14, weight: .bold))
                    if let d = AppUpdater.buildDate {
                        Text("· bygge \(AppUpdater.dateText(Int(d.timeIntervalSince1970)))")
                            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Picker("Följ", selection: $u.channel) {
                    ForEach(AppUpdater.Channel.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(u.channel.detail).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                HStack {
                    status
                    Spacer()
                    if let a = u.available {
                        Button("Uppdatera nu") { Task { await u.install() } }
                            .buttonStyle(PrimaryButtonStyle())
                            .help(a.title)
                    } else {
                        Button("Sök efter uppdatering") { Task { await u.check() } }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(u.phase == .checking)
                    }
                }
                if let problem = u.installProblem {
                    Label(problem, systemImage: "folder.badge.questionmark")
                        .font(.system(size: 12)).foregroundStyle(Theme.warn)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var status: some View {
        let u = model.updater
        switch u.phase {
        case .idle: Text("Söker automatiskt när appen startar.").foregroundStyle(Theme.textSecondary)
        case .checking: HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Söker…") }
        case .upToDate: Label("Du har senaste versionen", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
        case .available(let a): Label("Ny: \(a.title)", systemImage: "sparkles").foregroundStyle(Theme.accent)
        case .downloading: HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Laddar ner…") }
        case .installing: HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Installerar och startar om…") }
        case .failed(let m): Label(m, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
        }
    }
}
