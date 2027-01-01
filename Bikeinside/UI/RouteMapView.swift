import BikeinsideCore
import SwiftUI

/// Paints route maps in the background and keeps them while the app runs.
@MainActor
enum RouteMapStore {
    struct Painted: @unchecked Sendable { // both never change once made
        let map: RouteMap
        let image: CGImage
    }

    private static var painted: [String: Painted] = [:]
    private static var painting: [String: Task<Painted?, Never>] = [:]

    private static func key(_ route: Route, _ width: Int, _ height: Int) -> String {
        // ridden the other way it is the same map
        let id = route.id.hasSuffix(RouteLibrary.reversedSuffix) ? String(route.id.dropLast(RouteLibrary.reversedSuffix.count)) : route.id
        return "\(id) \(width)x\(height)"
    }

    static func ready(_ route: Route, width: Int, height: Int) -> Painted? { painted[key(route, width, height)] }

    static func paint(_ route: Route, width: Int, height: Int) async -> Painted? {
        let key = Self.key(route, width, height)
        if let done = painted[key] { return done }
        let task = painting[key] ?? Task.detached(priority: .utility) {
            let map = RouteMap(route: route, width: width, height: height)
            guard let data = CGDataProvider(data: Data(map.pixels) as CFData),
                  let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                      provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
            return Painted(map: map, image: image)
        }
        painting[key] = task
        let result = await task.value
        painted[key] = result
        painting[key] = nil
        return result
    }
}

/// The map of a route: the country around it, the road, where it starts and which way it goes, its
/// climbs and, when `detailed`, towns and sights.
struct RouteMapView: View {
    let route: Route
    /// Width divided by height; the view itself may be a little wider or narrower.
    var aspect = 2.0
    var detailed = false
    @State private var shown: (id: String, painted: RouteMapStore.Painted)?

    private var size: (width: Int, height: Int) {
        let w = detailed ? 720 : 560
        return (w, Int((Double(w) / aspect).rounded()))
    }

    var body: some View {
        let painted = shown?.id == route.id ? shown?.painted : RouteMapStore.ready(route, width: size.width, height: size.height)
        ZStack {
            Color(red: 0.24, green: 0.32, blue: 0.28)
            if let painted {
                Canvas { ctx, size in draw(painted, in: ctx, size: size) }
                    .transition(.opacity)
            }
        }
        .task(id: route.id) {
            let id = route.id
            guard let done = await RouteMapStore.paint(route, width: size.width, height: size.height), !Task.isCancelled else { return }
            withAnimation(Motion.smooth) { shown = (id, done) }
        }
        .accessibilityElement()
        .accessibilityLabel("Karta över \(route.name)")
    }

    private func draw(_ p: RouteMapStore.Painted, in ctx: GraphicsContext, size: CGSize) {
        // fill the view and keep the proportions
        let scale = max(size.width / CGFloat(p.map.width), size.height / CGFloat(p.map.height))
        let w = CGFloat(p.map.width) * scale, h = CGFloat(p.map.height) * scale
        let frame = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
        ctx.draw(Image(decorative: p.image, scale: 1).interpolation(.high), in: frame)
        func at(_ x: Double, _ z: Double) -> CGPoint {
            let f = p.map.fraction(x: x, z: z)
            return CGPoint(x: frame.minX + f.x * frame.width, y: frame.minY + f.y * frame.height)
        }
        func line(from: Double, to: Double) -> Path {
            var path = Path()
            let step = max(route.length / 700, 2)
            path.move(to: { let s = route.sample(at: from).position; return at(s.x, s.z) }())
            for d in stride(from: from + step, to: to, by: step) {
                let s = route.sample(at: d).position
                path.addLine(to: at(s.x, s.z))
            }
            let end = route.sample(at: to).position
            path.addLine(to: at(end.x, end.z))
            return path
        }
        let thick: CGFloat = detailed ? 4 : 3
        let road = line(from: 0, to: route.isLoop ? route.length - 0.1 : route.finishDistance ?? route.length - 0.1)
        ctx.stroke(road, with: .color(.black.opacity(0.28)), style: StrokeStyle(lineWidth: thick + 4, lineCap: .round, lineJoin: .round))
        ctx.stroke(road, with: .color(.white), style: StrokeStyle(lineWidth: thick + 2, lineCap: .round, lineJoin: .round))
        ctx.stroke(road, with: .color(Theme.accent), style: StrokeStyle(lineWidth: thick, lineCap: .round, lineJoin: .round))
        for seg in route.segments where seg.kind == .climb {
            ctx.stroke(line(from: seg.startDistance, to: seg.endDistance), with: .color(Color(red: 0.80, green: 0.14, blue: 0.12)),
                       style: StrokeStyle(lineWidth: thick, lineCap: .round, lineJoin: .round))
        }
        var taken: [CGRect] = []
        let start = route.sample(at: 0), s = at(start.position.x, start.position.z)
        taken.append(CGRect(x: s.x - 11, y: s.y - 11, width: 22, height: 22))
        if detailed {
            for m in RouteMap.marks(for: route) {
                let c = at(m.x, m.z)
                if let kind = m.kind {
                    let spot = CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)
                    guard !taken.contains(where: { $0.intersects(spot) }) else { continue }
                    taken.append(spot)
                    ctx.fill(Path(ellipseIn: spot), with: .color(.black.opacity(0.72)))
                    ctx.draw(Text(Image(systemName: kind.symbol)).font(.system(size: 9, weight: .bold)).foregroundStyle(.white), at: c)
                } else {
                    let text = ctx.resolve(Text(m.name).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)), t = text.measure(in: size)
                    // beside the place, on whichever side there is room
                    let spots = [CGPoint(x: c.x, y: c.y - 15), CGPoint(x: c.x, y: c.y + 15), CGPoint(x: c.x, y: c.y - 21), CGPoint(x: c.x, y: c.y + 21), CGPoint(x: c.x + t.width / 2 + 12, y: c.y), CGPoint(x: c.x - t.width / 2 - 12, y: c.y)]
                        .map { CGRect(x: $0.x - t.width / 2 - 5, y: $0.y - t.height / 2 - 1, width: t.width + 10, height: t.height + 2) }
                    guard let spot = spots.first(where: { r in CGRect(origin: .zero, size: size).contains(r) && !taken.contains { $0.intersects(r) } }) else { continue }
                    taken.append(spot)
                    ctx.fill(Path(roundedRect: spot, cornerRadius: spot.height / 2), with: .color(.black.opacity(0.6)))
                    ctx.draw(text, at: CGPoint(x: spot.midX, y: spot.midY))
                }
            }
        }
        // the start, with an arrow the way you ride
        let r: CGFloat = detailed ? 8 : 6, dir = CGVector(dx: start.heading.x, dy: start.heading.y)
        ctx.fill(Path(ellipseIn: CGRect(x: s.x - r, y: s.y - r, width: 2 * r, height: 2 * r)), with: .color(.white))
        var arrow = Path()
        arrow.move(to: CGPoint(x: s.x + dir.dx * r * 0.75, y: s.y + dir.dy * r * 0.75))
        arrow.addLine(to: CGPoint(x: s.x - dir.dx * r * 0.4 - dir.dy * r * 0.55, y: s.y - dir.dy * r * 0.4 + dir.dx * r * 0.55))
        arrow.addLine(to: CGPoint(x: s.x - dir.dx * r * 0.4 + dir.dy * r * 0.55, y: s.y - dir.dy * r * 0.4 - dir.dx * r * 0.55))
        arrow.closeSubpath()
        ctx.fill(arrow, with: .color(.black))
    }
}
