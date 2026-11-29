import AppKit
import BikeinsideCore
import SwiftUI
import UniformTypeIdentifiers

/// 1080×1350 image summarising a ride, for Instagram/Strava/Messages.
struct ShareCard: View {
    let record: RideRecord
    let route: Route?

    var body: some View {
        let s = record.stats
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 28) {
                HStack {
                    Image(systemName: "bicycle").font(.system(size: 44, weight: .bold))
                    Text("Bikeinside").font(.system(size: 44, weight: .heavy, design: .rounded))
                    Spacer()
                    Text(record.startDate.formatted(.dateTime.locale(Locale(identifier: "sv_SE")).day().month(.wide).year()))
                        .font(.system(size: 30, weight: .semibold))
                        .opacity(0.8)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(record.workoutName ?? record.routeName)
                        .font(.system(size: 76, weight: .heavy, design: .rounded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    if record.workoutName != nil {
                        Text(record.routeName).font(.system(size: 34, weight: .semibold)).opacity(0.85)
                    }
                }
                if let route {
                    RouteShape(route: route)
                        .stroke(.white, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                        .shadow(color: .black.opacity(0.35), radius: 12)
                        .frame(height: 380)
                        .padding(.horizontal, 40)
                }
                Grid(alignment: .leading, horizontalSpacing: 40, verticalSpacing: 26) {
                    GridRow {
                        big(Format.km(s.distance), "km")
                        big(Format.duration(Double(s.duration)), "tid")
                    }
                    GridRow {
                        big("\(Int(s.averagePower.rounded()))", "W snitt")
                        big("\(Int(s.ascent.rounded()))", "höjdmeter")
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 18) {
                    if s.tss > 0 { badge("TSS \(Int(s.tss.rounded()))") }
                    if let hr = s.averageHeartRate { badge("♥ \(hr)") }
                    let pbs = record.segments.filter(\.isPersonalBest).count
                    if pbs > 0 { badge("🏆 \(pbs) PB") }
                    if let f = record.ftpEstimate { badge("FTP \(Int(f)) W") }
                }
            }
            .padding(70)
            .foregroundStyle(.white)
        }
        .frame(width: 1080, height: 1350)
    }

    private var colors: [Color] {
        switch route?.theme ?? .forest {
        case .forest: return [Color(red: 0.10, green: 0.35, blue: 0.22), Color(red: 0.05, green: 0.14, blue: 0.10)]
        case .lake: return [Color(red: 0.95, green: 0.50, blue: 0.30), Color(red: 0.12, green: 0.20, blue: 0.40)]
        case .mountain: return [Color(red: 0.25, green: 0.45, blue: 0.80), Color(red: 0.10, green: 0.14, blue: 0.26)]
        case .coast: return [Color(red: 0.10, green: 0.55, blue: 0.75), Color(red: 0.04, green: 0.16, blue: 0.30)]
        }
    }

    private func big(_ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 84, weight: .heavy, design: .rounded)).monospacedDigit()
            Text(unit.uppercased()).font(.system(size: 26, weight: .bold)).opacity(0.75).tracking(2)
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 30, weight: .bold, design: .rounded))
            .padding(.horizontal, 22).padding(.vertical, 12)
            .background(.white.opacity(0.18), in: Capsule())
    }
}

/// The route's outline scaled to fit (north up).
struct RouteShape: Shape {
    let route: Route

    func path(in rect: CGRect) -> Path {
        let step = max(1, route.points.count / 600)
        let pts = stride(from: 0, to: route.points.count, by: step).map { route.points[$0] }
        guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
              let minZ = pts.map(\.z).min(), let maxZ = pts.map(\.z).max() else { return Path() }
        let scale = min(rect.width / CGFloat(max(maxX - minX, 1)), rect.height / CGFloat(max(maxZ - minZ, 1)))
        let ox = rect.minX + (rect.width - CGFloat(maxX - minX) * scale) / 2
        let oz = rect.minY + (rect.height - CGFloat(maxZ - minZ) * scale) / 2
        var p = Path()
        p.addLines(pts.map { CGPoint(x: ox + CGFloat($0.x - minX) * scale, y: oz + CGFloat($0.z - minZ) * scale) })
        if route.isLoop { p.closeSubpath() }
        return p
    }
}

enum ShareImage {
    @MainActor
    static func png(for record: RideRecord, route: Route?) -> Data? {
        let r = ImageRenderer(content: ShareCard(record: record, route: route))
        r.scale = 1
        guard let cg = r.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }
}

struct PNGDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.png] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
