import BikeinsideCore
import SwiftUI

/// The FTP tests, ridden on the road built for them.
struct FTPTestCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let route = model.route(id: RouteLibrary.testbacken.id)
        Card {
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("FTP-test")
                    Text("Ta reda på din FTP så stämmer zonerna och passen. Testet körs i Testbacken: sex platta kilometer att värma upp på, sedan en jämn stigning på 5 %. Klockan startar av sig själv vid backens fot.")
                        .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button { model.startFTPTest(WorkoutLibrary.hillTest) } label: { Label("20 minuter i backen", systemImage: "play.fill") }
                            .buttonStyle(PrimaryButtonStyle())
                            .help("Mest rättvisande. Ungefär 40 minuter med uppvärmning.")
                        Button { model.startFTPTest(WorkoutLibrary.rampTest) } label: { Label("Ramptest", systemImage: "stairs") }
                            .buttonStyle(SecondaryButtonStyle())
                            .help("Effekten ökar 20 W i minuten tills du inte orkar mer. Lättare att genomföra första gången.")
                    }
                }
                VStack(alignment: .trailing, spacing: 4) {
                    ElevationProfileView(route: route, fraction: 0, others: [])
                        .frame(width: 300, height: 90)
                    Text("Nuvarande FTP \(Int(model.profile.ftp)) W · \(Format.number(model.profile.wattsPerKgAtFTP, decimals: 1)) W/kg")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
}

/// Automatic zones: on/off, and what the latest rides say.
struct AutoZonesRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Höj zonerna automatiskt när passen visar att du är starkare", isOn: $model.settings.autoZones)
            HStack(spacing: 12) {
                Text(status).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let e = model.ftpEstimate, abs(e.ftp - model.profile.ftp) >= 3 {
                    Button("Använd \(Int(e.ftp)) W") { model.applyFTP(e.ftp) }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }

    private var status: String {
        let ftp = Int(model.profile.ftp)
        guard let e = model.ftpEstimate else {
            return "\(min(model.ftpRideCount, FTPEstimator.ridesNeeded)) av \(FTPEstimator.ridesNeeded) pass klara. Pass på minst 20 minuter med trainer eller wattmätare räknas."
        }
        let proof = "Dina pass de senaste 60 dagarna visar en FTP på minst \(Int(e.ftp)) W, från \(e.source.label)."
        if e.ftp < model.profile.ftp - 3 {
            return proof + " Zonerna utgår från \(ftp) W. Lugna pass visar inte allt du kan, så gör ett FTP-test om de känns för tunga."
        }
        return proof
    }
}

/// "Your zones went up", in the summary of the ride that proved it.
struct ZoneRaiseCard: View {
    let raise: AppModel.ZoneRaise
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            HStack(spacing: 16) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 30)).foregroundStyle(Theme.good)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dina zoner är höjda: FTP \(Int(raise.from)) → \(Int(raise.to)) W")
                        .font(.system(size: 20, weight: .bold)).monospacedDigit()
                    Text("Uträknat från \(raise.source.label). Nästa pass utgår från de nya zonerna.")
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Ångra") { model.undoZoneRaise() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }
}
