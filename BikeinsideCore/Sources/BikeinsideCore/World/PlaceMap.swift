import Foundation

/// A real place from map data: ground heights, distance to the shore, greenery and
/// buildings, prepared once by scripts/make_place.py and bundled with the app.
/// Map data © OpenStreetMap contributors (ODbL). Heights: EU-DEM, produced using
/// Copernicus data and information funded by the European Union.
public struct PlaceMap: Sendable {
    public struct Building: Sendable {
        /// Corners, clockwise seen from above.
        public var outline: [Vec2]
        /// Which look it gets (see `PlaceBuildings`).
        public var look: Int
        public var height: Double
    }

    public static let credit = "Kartdata © OpenStreetMaps bidragsgivare. Höjddata: EU-DEM, Copernicus."

    let originX: Double, originZ: Double
    /// Heights (quarter metres above the sea) and metres to the shore (negative at sea), 10 m apart.
    let cols: Int, rows: Int
    let heights: [UInt8]
    let shore: [Int8]
    /// Greenery, 5 m apart.
    let greenCols: Int, greenRows: Int
    let green: [UInt8]
    public let buildings: [Building]

    /// What covers the ground: 0 house, 40 street or yard, 110 garden, 150 lawn, 255 wood.
    public static let house: UInt8 = 0, street: UInt8 = 40, garden: UInt8 = 110, lawn: UInt8 = 150, wood: UInt8 = 255

    public static let djurgarden = load("djurgarden")

    public static func named(_ id: String?) -> PlaceMap? { id == "djurgarden" ? djurgarden : nil }

    static func load(_ name: String) -> PlaceMap? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "bin"), let data = try? Data(contentsOf: url) else { return nil }
        return PlaceMap(bytes: [UInt8](data))
    }

    init?(bytes b: [UInt8]) {
        guard b.count > 20, b[0..<4].elementsEqual("PLC1".utf8) else { return nil }
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func i16(_ i: Int) -> Double { Double(Int16(bitPattern: UInt16(u16(i)))) }
        originX = i16(4); originZ = i16(6)
        cols = u16(8); rows = u16(10); greenCols = u16(12); greenRows = u16(14)
        let count = u16(16) | u16(18) << 16
        let n = cols * rows, g = greenCols * greenRows
        var i = 20
        guard n > 0, g > 0, b.count >= i + 2 * n + g else { return nil }
        heights = Array(b[i..<i + n]); i += n
        shore = b[i..<i + n].map { Int8(bitPattern: $0) }; i += n
        green = Array(b[i..<i + g]); i += g
        var list: [Building] = []
        list.reserveCapacity(count)
        for _ in 0..<count {
            guard i + 4 <= b.count, i + 4 + 4 * Int(b[i]) <= b.count else { return nil }
            let corners = Int(b[i])
            let start = i + 4
            let outline = (0..<corners).map { Vec2(i16(start + 4 * $0) / 10, i16(start + 4 * $0 + 2) / 10) }
            list.append(Building(outline: outline, look: Int(b[i + 1]), height: Double(u16(i + 2)) / 10))
            i = start + 4 * corners
        }
        buildings = list
    }

    private func blend(_ x: Double, _ z: Double, _ value: (Int) -> Double) -> Double {
        let fx = Interp.clamp((x - originX) / 10, 0, Double(cols - 1) - 1e-6), fz = Interp.clamp((z - originZ) / 10, 0, Double(rows - 1) - 1e-6)
        let c = Int(fx), r = Int(fz), tx = fx - Double(c), tz = fz - Double(r), k = r * cols + c
        let a = value(k) + (value(k + 1) - value(k)) * tx, b = value(k + cols) + (value(k + cols + 1) - value(k + cols)) * tx
        return a + (b - a) * tz
    }

    /// Ground height above the sea.
    public func height(x: Double, z: Double) -> Double { blend(x, z) { Double(heights[$0]) / 4 } }
    /// Metres to the shore: positive on land, negative in the water.
    public func shore(x: Double, z: Double) -> Double { blend(x, z) { Double(shore[$0]) } }
    public func cover(x: Double, z: Double) -> UInt8 {
        let c = min(max(Int(((x - originX) / 5).rounded(.down)), 0), greenCols - 1), r = min(max(Int(((z - originZ) / 5).rounded(.down)), 0), greenRows - 1)
        return green[r * greenCols + c]
    }

    /// Stretches of the route that cross water, as ranges of route-point indices.
    public func bridges(on route: Route) -> [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        var from: Int?
        for i in 0..<route.points.count {
            let wet = shore(x: route.points[i].x, z: route.points[i].z) < -1.5
            if wet, from == nil { from = i }
            if !wet, let f = from {
                if Double(i - f) * route.spacing > 18 { out.append(f...(i - 1)) } // shorter: a path along the water's edge
                from = nil
            }
        }
        return out
    }

    // MARK: - Landmarks of Djurgården

    /// Name, kind, where it stands and which way it faces.
    static let sights: [(kind: Landmark.Kind, name: String, at: Vec2, yaw: Double)] = [
        (.nordiskaMuseet, "Nordiska museet", Vec2(-2051, -296), 2.094),
        (.vasamuseet, "Vasamuseet", Vec2(-2197, -160), 1.152),
        (.gronaLund, "Gröna Lund", Vec2(-1916, 392), 0),
        (.bredablick, "Bredablick", Vec2(-1243, -90), 0),
        (.kaknastornet, "Kaknästornet", Vec2(-185, -925), 0.35),
    ]
}
