import AppKit
import BikeinsideCore
import Charts
import SwiftUI
import UniformTypeIdentifiers

struct SummaryView: View {
    let record: RideRecord
    let isNew: Bool
    var update: Progression.Update? = nil
    @Environment(AppModel.self) private var model
    @State private var exporting = false
    @State private var shareImage: PNGDocument?
    @State private var copied = false
    @State private var ftpApplied = false

    var body: some View {
        let s = record.stats
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(isNew ? "Bra kört!" : (record.workoutName ?? record.routeName))
                            .font(.system(size: 36, weight: .heavy, design: .rounded))
                        Text("\(record.workoutName.map { "\($0) · " } ?? "")\(record.routeName) · \(Format.date(record.startDate))")
                            .foregroundStyle(Theme.textSecondary)
                        if model.summaryIsTestRide {
                            Label("Teståkning med autotramp – sparas inte i historiken och publiceras inte", systemImage: "figure.outdoor.cycle")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.accentSecondary)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Theme.accentSecondary.opacity(0.15), in: Capsule())
                        }
                    }
                    Spacer()
                    Menu {
                        Button("Spara som bild…") {
                            if let d = ShareImage.png(for: record, route: model.route(id: record.routeId)) { shareImage = PNGDocument(data: d) }
                        }
                        Button(copied ? "Kopierad!" : "Kopiera bild") {
                            if let d = ShareImage.png(for: record, route: model.route(id: record.routeId)), let img = NSImage(data: d) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.writeObjects([img])
                                copied = true
                            }
                        }
                    } label: {
                        Label("Dela bild", systemImage: "photo")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .buttonStyle(SecondaryButtonStyle())
                    Button {
                        exporting = true
                    } label: {
                        Label("Exportera .fit", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .help("Ladda upp filen till Strava, Garmin Connect, TrainingPeaks eller intervals.icu")
                    Button(isNew ? "Klar" : "Tillbaka") { model.closeSummary() }
                        .buttonStyle(PrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                }
                .appear(delay: 0, from: .top, distance: 12)

                if model.intervalsKey != nil, !model.summaryIsTestRide {
                    HStack(spacing: 10) {
                        Button {
                            model.upload(record)
                        } label: {
                            Label("Ladda upp till intervals.icu", systemImage: "icloud.and.arrow.up")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(model.uploadStatus[record.id] == "Laddar upp…")
                        if let st = model.uploadStatus[record.id] {
                            Text(st).font(.system(size: 12)).foregroundStyle(st.hasSuffix("✓") ? Theme.good : Theme.textSecondary)
                        }
                    }
                }

                if let u = update {
                    ProgressionCard(update: u)
                        .appear(delay: 0.1)
                }

                if isNew, let z = model.zoneRaise, z.rideId == record.id {
                    ZoneRaiseCard(raise: z)
                        .appear(delay: 0.12)
                }

                if let ftp = record.ftpEstimate {
                    Card {
                        HStack(spacing: 16) {
                            Image(systemName: "gauge.with.dots.needle.67percent")
                                .font(.system(size: 34))
                                .foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Ny uppskattad FTP: \(Int(ftp)) W")
                                    .font(.system(size: 20, weight: .bold))
                                Text("Tidigare: \(Int(record.ftp)) W (\(ftp >= record.ftp ? "+" : "")\(Int(ftp - record.ftp)) W). \(Format.number(ftp / record.riderWeightKg, decimals: 2)) W/kg.")
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            if ftpApplied || Int(model.profile.ftp) == Int(ftp) {
                                Label("Sparad", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
                            } else {
                                Button("Använd som min FTP") {
                                    model.applyFTP(ftp)
                                    ftpApplied = true
                                }
                                .buttonStyle(PrimaryButtonStyle())
                            }
                        }
                    }
                }

                Card {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 6), alignment: .leading, spacing: 18) {
                        StatTile(title: "Tid", value: Format.duration(Double(s.duration)))
                        StatTile(title: "Distans", value: Format.km(s.distance, decimals: 2), unit: "km")
                        StatTile(title: "Snittfart", value: Format.number(s.averageSpeed * 3.6, decimals: 1), unit: "km/h")
                        StatTile(title: "Höjdmeter", value: "\(Int(s.ascent))", unit: "m")
                        StatTile(title: "Energi", value: "\(Int(s.kilojoules))", unit: "kJ")
                        StatTile(title: "TSS", value: "\(Int(s.tss.rounded()))")
                        StatTile(title: "Snitteffekt", value: "\(Int(s.averagePower.rounded()))", unit: "W")
                        StatTile(title: "Normaliserad", value: "\(Int(s.normalizedPower.rounded()))", unit: "W")
                        StatTile(title: "Max", value: "\(s.maxPower)", unit: "W")
                        StatTile(title: "IF", value: Format.number(s.intensityFactor, decimals: 2))
                        StatTile(title: "Puls", value: s.averageHeartRate.map { "\($0)" } ?? "–", unit: s.maxHeartRate.map { "max \($0)" } ?? "", color: Theme.heart)
                        StatTile(title: "Kadens", value: s.averageCadence.map { "\($0)" } ?? "–", unit: "rpm")
                    }
                }
                .appear(delay: 0.18)

                if let iv = record.intervals, !iv.isEmpty {
                    IntervalResultsCard(intervals: iv, previous: model.previousComparable(to: record)?.intervals, ftp: record.ftp)
                        .appear(delay: 0.22)
                }
                if let prev = model.previousComparable(to: record) {
                    ComparisonCard(record: record, previous: prev)
                        .appear(delay: 0.26)
                }

                if !record.samples.isEmpty {
                    SectionTitle("Effekt och höjd")
                    Card {
                        RideChart(samples: record.samples, ftp: record.ftp)
                            .frame(height: 240)
                    }
                    .appear(delay: 0.28)
                }

                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle("Tid i zoner")
                        Card { ZoneBars(seconds: s.timeInZones) }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle("Bästa effekt")
                        Card {
                            VStack(spacing: 10) {
                                if s.bestEfforts.isEmpty {
                                    Text("För kort åkning.").foregroundStyle(Theme.textSecondary)
                                }
                                ForEach(s.bestEfforts, id: \.seconds) { e in
                                    HStack {
                                        Text(effortLabel(e.seconds)).font(.system(size: 13, weight: .semibold))
                                        Spacer()
                                        Text("\(Int(e.watts.rounded())) W").font(.system(size: 16, weight: .bold, design: .rounded)).monospacedDigit()
                                        Text(Format.number(e.watts / record.riderWeightKg, decimals: 1) + " W/kg")
                                            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary).frame(width: 70, alignment: .trailing)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                if !record.segments.isEmpty {
                    SectionTitle("Segment")
                    Card {
                        VStack(spacing: 10) {
                            ForEach(Array(record.segments.enumerated()), id: \.offset) { _, r in
                                HStack {
                                    Image(systemName: r.kind == .climb ? "mountain.2.fill" : "bolt.fill")
                                        .foregroundStyle(r.kind == .climb ? Theme.accent : Theme.good)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(r.name).font(.system(size: 14, weight: .semibold))
                                        if r.kind == .climb, let c = ClimbCatalog.info(id: r.segmentId) {
                                            Text("\(c.category.label) · VAM \(Int(c.vam(seconds: r.seconds).rounded())) m/h · \(Format.number(r.averagePower / record.riderWeightKg, decimals: 1)) W/kg")
                                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).monospacedDigit()
                                        }
                                    }
                                    if r.isPersonalBest {
                                        Label("PB", systemImage: "trophy.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.warn)
                                    }
                                    Spacer()
                                    Text("\(Int(r.averagePower.rounded())) W").foregroundStyle(Theme.textSecondary).monospacedDigit()
                                    Text(Format.duration(r.seconds)).font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit().frame(width: 70, alignment: .trailing)
                                }
                            }
                        }
                    }
                }

                RidePhotosSection(record: record)
            }
            .padding(32)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.pageBackground)
        .fileExporter(isPresented: Binding(get: { shareImage != nil }, set: { if !$0 { shareImage = nil } }),
                      document: shareImage, contentType: .png, defaultFilename: "Pedly-\(record.routeName).png") { _ in }
        .fileExporter(isPresented: $exporting, document: FITDocument(data: FITEncoder.encode(record)), contentType: .fitFile, defaultFilename: fileName) { _ in }
    }

    private var fileName: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HHmm"
        return "Pedly-\(record.routeName)-\(f.string(from: record.startDate)).fit"
    }

    private func effortLabel(_ s: Int) -> String {
        s < 60 ? "\(s) s" : "\(s / 60) min"
    }
}

struct RideChart: View {
    let samples: [RideSample]
    let ftp: Double

    /// Downsampled (max ~600 points) with a 5 s average so the chart stays readable.
    private var points: [(t: Double, power: Double, elevation: Double)] {
        let step = max(1, samples.count / 600)
        var out: [(Double, Double, Double)] = []
        var i = 0
        while i < samples.count {
            let lo = max(0, i - 2), hi = min(samples.count, i + 3)
            let avg = samples[lo..<hi].reduce(0.0) { $0 + Double($1.power) } / Double(hi - lo)
            out.append((Double(samples[i].t) / 60, avg, samples[i].elevation))
            i += step
        }
        return out
    }

    var body: some View {
        chart(points)
    }

    private func chart(_ pts: [(t: Double, power: Double, elevation: Double)]) -> some View {
        let eMin = pts.map(\.elevation).min() ?? 0
        let eMax = pts.map(\.elevation).max() ?? 1
        let pMax = max(pts.map(\.power).max() ?? 1, ftp * 1.2)
        // elevation is drawn in the power axis range so both share one chart
        let eScaled = pts.map { ($0.elevation - eMin) / max(eMax - eMin, 20) * pMax * 0.6 }
        return Chart {
            ForEach(pts.indices, id: \.self) { i in
                AreaMark(x: .value("Minut", pts[i].t), y: .value("Höjd", eScaled[i]))
                    .foregroundStyle(.white.opacity(0.10))
            }
            ForEach(pts.indices, id: \.self) { i in
                LineMark(x: .value("Minut", pts[i].t), y: .value("Watt", pts[i].power), series: .value("s", "effekt"))
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            RuleMark(y: .value("FTP", ftp))
                .foregroundStyle(.white.opacity(0.4))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .top, alignment: .leading) {
                    Text("FTP \(Int(ftp)) W").font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }
        }
        .chartXAxisLabel("minuter")
        .chartYAxisLabel("W")
        .chartYScale(domain: 0...pMax)
    }
}

struct ZoneBars: View {
    let seconds: [Int]

    var body: some View {
        let total = max(seconds.reduce(0, +), 1)
        VStack(spacing: 7) {
            ForEach(PowerZone.allCases, id: \.self) { z in
                let s = seconds.indices.contains(z.rawValue - 1) ? seconds[z.rawValue - 1] : 0
                HStack(spacing: 10) {
                    Text("Z\(z.rawValue)").font(.system(size: 12, weight: .bold)).frame(width: 26, alignment: .leading)
                    GeometryReader { g in
                        Capsule().fill(Theme.zoneColor(z))
                            .frame(width: max(4, g.size.width * CGFloat(s) / CGFloat(total)))
                    }
                    .frame(height: 10)
                    Text(Format.duration(Double(s))).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.textSecondary).frame(width: 56, alignment: .trailing)
                }
            }
        }
    }
}

extension UTType {
    static let fitFile = UTType(filenameExtension: "fit", conformingTo: .data) ?? .data
}

struct FITDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.fitFile] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// XP, level-ups, achievements and unlocked jerseys from the ride just saved.
struct ProgressionCard: View {
    let update: Progression.Update

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Image(systemName: update.leveledUp ? "arrow.up.circle.fill" : "sparkles")
                        .font(.system(size: 30))
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("+\(update.xpGained) XP").font(.system(size: 20, weight: .heavy, design: .rounded))
                        Text(update.leveledUp ? "Ny nivå: \(update.levelAfter)!" : "Nivå \(update.levelAfter)")
                            .foregroundStyle(update.leveledUp ? Theme.warn : Theme.textSecondary)
                    }
                    Spacer()
                    if !update.newJerseys.isEmpty {
                        HStack(spacing: 6) {
                            Text("Ny tröja:").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                            ForEach(update.newJerseys, id: \.self) { i in
                                Circle().fill(Theme.jersey(i)).frame(width: 22, height: 22)
                            }
                        }
                    }
                }
                ForEach(update.newAchievements, id: \.self) { id in
                    if let a = Achievement.with(id: id) {
                        Label {
                            Text("\(a.title) – \(a.detail)").font(.system(size: 13, weight: .semibold))
                        } icon: {
                            Image(systemName: a.symbol).foregroundStyle(Theme.warn)
                        }
                    }
                }
            }
        }
    }
}

/// Photos taken during the ride, with Finder and share buttons.
struct RidePhotosSection: View {
    let record: RideRecord
    @State private var photos: [URL] = []
    @State private var thumbs: [URL: NSImage] = [:]

    var body: some View {
        Group {
            if !photos.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        SectionTitle("Bilder från turen (\(photos.count))")
                        Spacer()
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting(photos)
                        } label: {
                            Label("Visa i Finder", systemImage: "folder")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        ShareLink(items: photos) {
                            Label("Dela…", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .help("AirDrop till telefonen, Meddelanden, Bilder …")
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(photos, id: \.self) { url in
                                Button { NSWorkspace.shared.open(url) } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.cardFill)
                                        if let img = thumbs[url] {
                                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                                        } else {
                                            ProgressView().controlSize(.small)
                                        }
                                    }
                                    .frame(width: 240, height: 135)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .hoverLift()
                                .help(url.lastPathComponent)
                                .task(id: url) {
                                    if thumbs[url] == nil { thumbs[url] = await RidePhotos.thumbnail(url) }
                                }
                            }
                        }
                    }
                    Text("Bilderna ligger i Bilder → Pedly. intervals.icu och Strava tar inte emot bilder från andra appar, så lägg till dem själv – enklast med AirDrop till telefonen och sedan i Strava-appen.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .task(id: record.id) {
            photos = RidePhotos.photos(startDate: record.startDate, routeName: record.routeName)
        }
    }
}
