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

    public let id: String
    /// Open farmland with villages, rather than a city park.
    public let rural: Bool
    let originX: Double, originZ: Double
    /// Metres between the heights and between the cells of greenery, and steps per metre of height.
    let heightStep: Double, greenStep: Double, perMetre: Double
    /// Heights above the sea and metres to the shore (negative at sea).
    let cols: Int, rows: Int
    let heights: [UInt8]
    let shore: [Int8]
    /// Greenery (see `cover`).
    let greenCols: Int, greenRows: Int
    let green: [UInt8]
    public let buildings: [Building]

    /// What covers the ground: 0 house, 40 street or yard, 110 garden, 150 lawn, 200–205 crops, 255 wood.
    public static let house: UInt8 = 0, street: UInt8 = 40, garden: UInt8 = 110, lawn: UInt8 = 150, crops: ClosedRange<UInt8> = 200...205, wood: UInt8 = 255

    public static let djurgarden = load("djurgarden")

    public static let osterlen = load("osterlen")

    public static let ystad = load("ystad")

    public static func named(_ id: String?) -> PlaceMap? {
        switch id {
        case "djurgarden": return djurgarden
        case "osterlen": return osterlen
        case "ystad": return ystad
        default: return nil
        }
    }

    /// Where in Sweden it is, for the route card (without loading the map).
    public static func region(_ id: String?) -> String? {
        switch id {
        case "djurgarden": return "Stockholm"
        case "osterlen": return "Österlen"
        case "ystad": return "Ystad"
        default: return nil
        }
    }

    static func load(_ name: String) -> PlaceMap? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "bin"), let data = try? Data(contentsOf: url) else { return nil }
        return PlaceMap(id: name, bytes: [UInt8](data))
    }

    /// PLC1: 10 m heights, 5 m greenery. PLC2, for bigger places, says its own steps and has the
    /// greenery as runs of (value, length).
    init?(id: String, bytes b: [UInt8]) {
        guard b.count > 28, b[0..<4].elementsEqual("PLC1".utf8) || b[0..<4].elementsEqual("PLC2".utf8) else { return nil }
        let big = b[3] == UInt8(ascii: "2")
        self.id = id
        rural = big
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func i16(_ i: Int) -> Double { Double(Int16(bitPattern: UInt16(u16(i)))) }
        originX = i16(4); originZ = i16(6)
        cols = u16(8); rows = u16(10); greenCols = u16(12); greenRows = u16(14)
        let count = u16(16) | u16(18) << 16
        let n = cols * rows, g = greenCols * greenRows
        var i = 20
        heightStep = big ? Double(b[20]) : 10; greenStep = big ? Double(b[21]) : 5; perMetre = big ? Double(b[22]) : 4
        let perCorner = big ? Double(b[23]) : 10, packed = big ? u16(24) | u16(26) << 16 : g
        if big { i = 28 }
        guard n > 0, g > 0, heightStep > 0, greenStep > 0, perMetre > 0, perCorner > 0, b.count >= i + 2 * n + packed else { return nil }
        heights = Array(b[i..<i + n]); i += n
        shore = b[i..<i + n].map { Int8(bitPattern: $0) }; i += n
        if big {
            var cells: [UInt8] = []
            cells.reserveCapacity(g)
            for k in stride(from: i, to: i + packed - 1, by: 2) { cells.append(contentsOf: repeatElement(b[k], count: Int(b[k + 1]))) }
            guard cells.count == g else { return nil }
            green = cells
        } else {
            green = Array(b[i..<i + g])
        }
        i += packed
        var list: [Building] = []
        list.reserveCapacity(count)
        for _ in 0..<count {
            guard i + 4 <= b.count, i + 4 + 4 * Int(b[i]) <= b.count else { return nil }
            let corners = Int(b[i])
            let start = i + 4
            let outline = (0..<corners).map { Vec2(i16(start + 4 * $0) / perCorner, i16(start + 4 * $0 + 2) / perCorner) }
            list.append(Building(outline: outline, look: Int(b[i + 1]), height: Double(u16(i + 2)) / 10))
            i = start + 4 * corners
        }
        buildings = list
    }

    private func blend(_ x: Double, _ z: Double, _ value: (Int) -> Double) -> Double {
        let fx = Interp.clamp((x - originX) / heightStep, 0, Double(cols - 1) - 1e-6), fz = Interp.clamp((z - originZ) / heightStep, 0, Double(rows - 1) - 1e-6)
        let c = Int(fx), r = Int(fz), tx = fx - Double(c), tz = fz - Double(r), k = r * cols + c
        let a = value(k) + (value(k + 1) - value(k)) * tx, b = value(k + cols) + (value(k + cols + 1) - value(k + cols)) * tx
        return a + (b - a) * tz
    }

    /// Ground height above the sea.
    public func height(x: Double, z: Double) -> Double { blend(x, z) { Double(heights[$0]) / perMetre } }
    /// Metres to the shore: positive on land, negative in the water.
    public func shore(x: Double, z: Double) -> Double { blend(x, z) { Double(shore[$0]) } }
    public func cover(x: Double, z: Double) -> UInt8 {
        let c = min(max(Int(((x - originX) / greenStep).rounded(.down)), 0), greenCols - 1), r = min(max(Int(((z - originZ) / greenStep).rounded(.down)), 0), greenRows - 1)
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

    // MARK: - Landmarks

    /// What is worth seeing: name, kind, where it stands and which way it faces.
    typealias Sight = (kind: Landmark.Kind, name: String, at: Vec2, yaw: Double)
    var sights: [Sight] {
        switch id {
        case "osterlen": return Self.osterlenSights
        case "ystad": return Self.ystadSights
        default: return Self.djurgardenSights
        }
    }
    /// Towns and villages along the way, for the map.
    var towns: [(name: String, at: Vec2)] {
        switch id {
        case "osterlen": return [("Simrishamn", Vec2(4096, -4629)), ("Brantevik", Vec2(3842, -22)), ("Skillinge", Vec2(-320, 4377)), ("Gislöv", Vec2(740, 838))]
        case "ystad": return [("Ystad", Vec2(-7890, -1061)), ("Nybrostrand", Vec2(335, -1449)), ("Hammar", Vec2(4602, 1376)), ("Kåseberga", Vec2(7625, 3666)),
                              ("Köpingebro", Vec2(-605, -3615))]
        case "djurgarden": return [("Skansen", Vec2(-1533, 0)), ("Blockhusudden", Vec2(1404, 527))]
        default: return []
        }
    }

    /// Direction of the open sea (radians from east towards south).
    var seaward: Double { id == "ystad" ? .pi / 2 : 0 }

    private static let ystadSights: [Sight] = [
        (.brickChurch, "Sankta Maria kyrka", Vec2(-7963, -1038), 0.19),
        (.lighthouse, "Ystads fyr", Vec2(-7290, -765), 0),
        (.stoneShip, "Ales stenar", Vec2(6911, 4160), -0.785),
        (.smockMill, "Peppinge kvarn", Vec2(7825, 247), -1.32),
        (.whiteChurch, "Valleberga kyrka", Vec2(7406, -972), -0.05),
        (.whiteChurch, "Ingelstorps kyrka", Vec2(5721, -1776), 0.017),
    ]

    private static let osterlenSights: [Sight] = [
        (.stoneChurch, "S:t Nicolai kyrka", Vec2(4035, -4677), 0.297),
        (.smockMill, "Branteviks kvarn", Vec2(3691, 248), -1.9),
        (.glimmingehus, "Glimmingehus", Vec2(-3408, 1570), -0.227),
        (.whiteChurch, "Bolshögs kyrka", Vec2(-2881, 265), 0.035),
        (.whiteChurch, "Östra Nöbbelövs kyrka", Vec2(1238, -313), 0.105),
        (.whiteChurch, "Simris kyrka", Vec2(2325, -2283), 0.19),
        (.windTurbines, "Vindkraftverken", Vec2(3514, -2421), -2.2),
        (.windTurbines, "Vindkraftverken", Vec2(3656, -2423), -2.2),
        (.windTurbines, "Vindkraftverken", Vec2(3797, -2426), -2.2),
    ]

    private static let djurgardenSights: [Sight] = [
        (.nordiskaMuseet, "Nordiska museet", Vec2(-2051, -296), 2.094),
        (.vasamuseet, "Vasamuseet", Vec2(-2197, -160), 1.152),
        (.gronaLund, "Gröna Lund", Vec2(-1916, 392), 0),
        (.bredablick, "Bredablick", Vec2(-1243, -90), 0),
        (.kaknastornet, "Kaknästornet", Vec2(-185, -925), 0.35),
    ]
}
