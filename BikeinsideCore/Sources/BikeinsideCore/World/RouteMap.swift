import Foundation

/// A small painted map of the country a route goes through, for choosing where to ride: sea, woods,
/// fields, houses and the shape of the hills, from the same data as the world itself. North is up.
public struct RouteMap: Sendable {
    public let width: Int, height: Int
    /// Red, green, blue, 255 for each pixel, row by row from the top left.
    public let pixels: [UInt8]
    let minX: Double, minZ: Double
    public let metresPerPixel: Double

    /// Where a point of the world is on the map, as fractions of its width and height.
    public func fraction(x: Double, z: Double) -> (x: Double, y: Double) {
        ((x - minX) / metresPerPixel / Double(width), (z - minZ) / metresPerPixel / Double(height))
    }

    /// The route sits in the middle with `padding` (share of the size) around it.
    public init(route: Route, width: Int, height: Int, padding: Double = 0.13) {
        let xs = route.points.map(\.x), zs = route.points.map(\.z)
        let x0 = xs.min() ?? 0, x1 = xs.max() ?? 1, z0 = zs.min() ?? 0, z1 = zs.max() ?? 1
        let w = Double(width), h = Double(height)
        let scale = max((x1 - x0) / (w * (1 - 2 * padding)), (z1 - z0) / (h * (1 - 2 * padding)), 0.5)
        self.width = width
        self.height = height
        metresPerPixel = scale
        let left = (x0 + x1) / 2 - w / 2 * scale, top = (z0 + z1) / 2 - h / 2 * scale
        minX = left
        minZ = top
        if let place = PlaceMap.named(route.place) {
            pixels = Self.paint(place, width, height, left, top, scale)
        } else {
            pixels = Self.paint(route, width, height, left, top, scale, margin: max(x0 - left, z0 - top) + 2 * scale)
        }
    }

    // MARK: - Painting

    private static let sea = Float3(0.20, 0.42, 0.56), shallow = Float3(0.34, 0.57, 0.66), sand = Float3(0.80, 0.75, 0.58)
    private static let wood = Float3(0.25, 0.42, 0.25), meadow = Float3(0.53, 0.63, 0.38), garden = Float3(0.60, 0.67, 0.46)
    private static let town = Float3(0.70, 0.66, 0.58), house = Float3(0.52, 0.34, 0.28)
    private static let crops = [Float3(0.82, 0.75, 0.36), Float3(0.76, 0.69, 0.46), Float3(0.56, 0.63, 0.34), Float3(0.64, 0.54, 0.40), Float3(0.62, 0.66, 0.40), Float3(0.74, 0.67, 0.44)]

    /// Real places: straight from the map data, averaged so that houses and field edges don't flicker.
    private static func paint(_ place: PlaceMap, _ w: Int, _ h: Int, _ x0: Double, _ z0: Double, _ s: Double) -> [UInt8] {
        let n = min(max(Int((s / place.greenStep).rounded()), 1), 4)
        return paint(w, h, s, height: { place.height(x: x0 + $0 * s, z: z0 + $1 * s) }, relief: place.rural ? 5 : 3) { c, r in
            let out = Self.sea, shore = place.shore(x: x0 + c * s, z: z0 + r * s)
            if shore < -1.5 * s { return out + (Self.shallow - out) * Float(Interp.clamp(1 + shore / 120, 0, 1)) }
            var sum = Float3()
            for j in 0..<n {
                for i in 0..<n {
                    let x = x0 + (c + (Double(i) + 0.5) / Double(n) - 0.5) * s, z = z0 + (r + (Double(j) + 0.5) / Double(n) - 0.5) * s
                    switch place.cover(x: x, z: z) {
                    case PlaceMap.house: sum += Self.house
                    case ...PlaceMap.street: sum += Self.town
                    case ...PlaceMap.garden: sum += Self.garden
                    case PlaceMap.crops: sum += Self.crops[Int(place.cover(x: x, z: z) - PlaceMap.crops.lowerBound)]
                    case PlaceMap.wood: sum += Self.wood
                    default: sum += Self.meadow
                    }
                }
            }
            var land = sum * (1 / Float(n * n))
            land = Self.sand + (land - Self.sand) * Float(Interp.smoothstep(0, max(25, 1.5 * s), shore))
            return Self.shallow + (land - Self.shallow) * Float(Interp.clamp(shore / s + 0.5, 0, 1))
        }
    }

    /// Invented worlds: the same hills, lakes and forests you ride through.
    private static func paint(_ route: Route, _ w: Int, _ h: Int, _ x0: Double, _ z0: Double, _ s: Double, margin: Double) -> [UInt8] {
        let t = Terrain.generate(for: route, cellSize: max(s * 2, 12), margin: margin)
        let level = t.waterLevel
        return paint(w, h, s, height: { max(t.height(x: x0 + $0 * s, z: z0 + $1 * s), level ?? -.infinity) }, relief: 1) { c, r in
            let x = x0 + c * s, z = z0 + r * s, y = t.height(x: x, z: z)
            if let level, y < level { return Self.sea + (Self.shallow - Self.sea) * Float(Interp.clamp(1 - (level - y) / 9, 0, 1)) }
            var land = Self.meadow + (Self.wood - Self.meadow) * Float(t.forestDensity(x: x, z: z))
            if let line = t.style.treeLine { land = land + (Float3(0.62, 0.60, 0.52) - land) * Float(Interp.smoothstep(line - 30, line + 60, y)) }
            if let line = t.style.snowLine { land = land + (Float3(0.93, 0.95, 0.97) - land) * Float(Interp.smoothstep(line - 20, line + 80, y)) }
            if let level { land = Self.sand + (land - Self.sand) * Float(Interp.smoothstep(0, 1.6, y - level)) }
            return land
        }
    }

    /// Colours with light from the north-west falling over the hills.
    private static func paint(_ w: Int, _ h: Int, _ s: Double, height: (Double, Double) -> Double, relief: Double, color: (Double, Double) -> Float3) -> [UInt8] {
        var out = [UInt8](repeating: 255, count: w * h * 4)
        var above = (0...w).map { height(Double($0) - 1, -1) }
        for r in 0..<h {
            var row = [height(-1, Double(r))]
            row.reserveCapacity(w + 1)
            for c in 0..<w {
                let y = height(Double(c), Double(r))
                row.append(y)
                let slope = (y - row[c] + y - above[c + 1]) / s
                let light = Float(1 + Interp.clamp(slope * relief * 0.55, -0.30, 0.20))
                let p = color(Double(c), Double(r)) * light, k = (r * w + c) * 4
                out[k] = UInt8(max(0, min(255, p.x * 255))); out[k + 1] = UInt8(max(0, min(255, p.y * 255))); out[k + 2] = UInt8(max(0, min(255, p.z * 255)))
            }
            above = row
        }
        return out
    }

    // MARK: - What to mark on it

    public struct Mark: Sendable, Identifiable {
        public var id: String { name + "\(Int(x))" }
        public var name: String
        /// nil for a town or village.
        public var kind: Landmark.Kind?
        public var x: Double, z: Double
    }

    /// The route's sights and, in a real place, the towns and villages.
    public static func marks(for route: Route) -> [Mark] {
        if let place = PlaceMap.named(route.place) {
            var seen = Set<String>()
            return place.towns.map { Mark(name: $0.name, kind: nil, x: $0.at.x, z: $0.at.y) }
                + place.sights.filter { seen.insert($0.name).inserted }.map { Mark(name: $0.name, kind: $0.kind, x: $0.at.x, z: $0.at.y) }
        }
        return route.features.map { f in
            let s = route.sample(at: f.routeDistance), at = s.position.xz + Vec2(-s.heading.y, s.heading.x) * (f.side * f.offset)
            return Mark(name: f.name, kind: f.kind, x: at.x, z: at.y)
        }
    }
}
