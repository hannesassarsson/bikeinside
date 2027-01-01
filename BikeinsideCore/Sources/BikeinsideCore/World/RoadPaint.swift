import Foundation

/// Paint on the road where segments start and finish: the segment's name, a coloured start line
/// with arrows, distances left, and a chequered finish line. Drawn as thin geometry draped over
/// the road, with letters stretched along it so they read from the saddle. Between them fans have
/// been out with their own paint: cheers up the climbs and small surprises on the quiet stretches.
public enum RoadPaint {
    static let white = Float3(0.92, 0.92, 0.88), black = Float3(0.07, 0.07, 0.08)
    static let climb = Float3(0.95, 0.42, 0.08), sprint = Float3(0.10, 0.66, 0.32)
    /// Paint stays between the edge lines.
    static let halfWidth = Terrain.roadHalfWidth - 0.45

    /// Colours fans paint with.
    static let chalk = [white, Float3(0.98, 0.80, 0.16), Float3(0.98, 0.50, 0.66), Float3(0.52, 0.82, 0.96)]

    enum Item: Equatable {
        case text(String), cheer(String, Float3), startLine(Float3), finishLine, arrows(Float3)

        /// Metres of road it covers.
        var length: Double {
            switch self {
            case .text, .cheer: return 4.5
            case .startLine: return 1.6
            case .finishLine: return 1.4
            case .arrows: return 9
            }
        }
    }

    struct Mark { var from: Double; var item: Item; var to: Double { from + item.length } }

    /// Everything painted on the route, never on top of each other. Lines win over words.
    static func marks(route: Route, rider: String? = nil, words: UInt64 = 0) -> [Mark] {
        var wanted: [Mark] = [Mark(from: -0.7, item: .finishLine)]
        if !route.isLoop { wanted.append(Mark(from: route.length - 1.7, item: .finishLine)) }
        for s in route.segments {
            wanted.append(Mark(from: s.startDistance - 0.8, item: .startLine(s.kind == .climb ? climb : sprint)))
            wanted.append(Mark(from: s.endDistance - 0.7, item: .finishLine))
        }
        for s in route.segments {
            let color = s.kind == .climb ? climb : sprint
            wanted.append(Mark(from: s.startDistance - 12, item: .text(s.name.uppercased())))
            wanted.append(Mark(from: s.startDistance + 4, item: .arrows(color)))
            wanted.append(Mark(from: s.endDistance - 12, item: .text("MÅL")))
            for left in [500.0, 200] where s.length > left + 60 {
                wanted.append(Mark(from: s.endDistance - left, item: .text("\(Int(left)) M")))
            }
        }
        wanted += cheers(route: route, rider: rider, words: words)
        var out: [Mark] = []
        for m in wanted {
            if !route.isLoop, m.from < 0 || m.to > route.length { continue }
            let clear = out.allSatisfy { o in
                var gap = abs((m.from + m.to) / 2 - (o.from + o.to) / 2)
                if route.isLoop { gap = min(gap, abs(route.length - gap)) }
                return gap > (m.item.length + o.item.length) / 2 + 0.5
            }
            if clear { out.append(m) }
        }
        return out
    }

    /// What fans have written. `words` picks among the lines, so it can differ from ride to ride.
    private static func cheers(route: Route, rider: String?, words: UInt64) -> [Mark] {
        var rng = SeededRandom(seed: (route.seed &+ 0xC4EE_2) ^ (words &* 0x9E37_79B9_7F4A_7C15))
        let name = paintable(rider)
        func color() -> Float3 { chalk[min(Int(rng.unit() * Double(chalk.count)), chalk.count - 1)] }
        /// Goes through the whole list before anything comes back.
        func deck(_ words: [String]) -> () -> String {
            let all = RoadWords.lines(words, name: name)
            var left: [String] = []
            return {
                if left.isEmpty { left = all }
                return left.remove(at: min(Int(rng.unit() * Double(left.count)), left.count - 1))
            }
        }
        let climbing = deck(RoadWords.climb), nearTop = deck(RoadWords.nearTop), summit = deck(RoadWords.summit)
        let sprinting = deck(RoadWords.sprint), falling = deck(RoadWords.descent), quiet = deck(RoadWords.quiet(place: route.place))
        var out: [Mark] = []
        func add(_ at: Double, _ text: String, _ c: Float3? = nil) { out.append(Mark(from: at, item: .cheer(text, c ?? color()))) }
        for s in route.segments where s.length > 200 {
            if s.kind == .climb {
                if let name { add(s.endDistance - 90, "HEJA \(name)!", chalk[1]) }
                add(s.endDistance + 45, summit())
                if s.length > 600 { add(s.startDistance + s.length * 0.85, nearTop()) }
                let gap = max(170, s.length / 26)
                for d in stride(from: s.startDistance + 110, to: s.endDistance - 110, by: gap) { add(d + rng.range(-25, 25), climbing()) }
            } else {
                add(s.startDistance + s.length * 0.3, sprinting(), chalk[1])
                add(s.startDistance + s.length * 0.65, sprinting(), chalk[1])
            }
        }
        for d in stride(from: 350.0, to: route.length - 150, by: 480) {
            let at = d + rng.range(-120, 120)
            guard !route.segments.contains(where: { at > $0.startDistance - 80 && at < $0.endDistance + 90 }) else { continue }
            add(at, route.averageGrade(from: at, to: at + 80) < -0.03 ? falling() : quiet())
        }
        return out
    }

    /// The rider's first name in capitals, if it fits on the road and every letter can be painted.
    static func paintable(_ name: String?) -> String? {
        guard let first = name?.split(whereSeparator: \.isWhitespace).first?.uppercased(), (2...9).contains(first.count),
              first.allSatisfy({ $0.isLetter && RoadFont.strokes[$0] != nil }) else { return nil }
        return first
    }

    /// Where fans have painted and what it says, in the order it is ridden.
    public static func writings(route: Route, rider: String?, words: UInt64 = 0) -> [(distance: Double, text: String)] {
        marks(route: route, rider: rider, words: words).compactMap { m in
            if case .cheer(let t, _) = m.item { return (m.from, t) } else { return nil }
        }.sorted { $0.distance < $1.distance }
    }

    static func build(route: Route, marks: [Mark]) -> Mesh {
        var m = Mesh()
        // the non-zero sway tells the shader this is fresh paint, which glows softly at night
        m.currentTag = SurfaceKind.tag(.asphalt, sway: 31)
        /// Four corners (distance, metres right of the centre), split lengthwise so it follows the road.
        func quad(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double), _ d: (Double, Double), _ color: Float3, lift: Double = 0.02) {
            let span = max(abs(d.0 - a.0), abs(c.0 - b.0))
            let n = max(1, Int((span / 1.0).rounded(.up)))
            let first = UInt32(m.vertexCount)
            for k in 0...n {
                let t = Double(k) / Double(n)
                for (p, q) in [(a, d), (b, c)] {
                    let s = route.sample(at: p.0 + (q.0 - p.0) * t)
                    let right = Vec3(-s.heading.y, 0, s.heading.x)
                    let v = s.position + right * (p.1 + (q.1 - p.1) * t) + Vec3(0, 0.06 + lift, 0)
                    m.addVertex(Float3(Float(v.x), Float(v.y), Float(v.z)), normal: Float3(0, 1, 0), color: color)
                    m.uvs.append(SIMD2(Float(p.1 + (q.1 - p.1) * t), Float(p.0 + (q.0 - p.0) * t)))
                }
            }
            for k in 0..<UInt32(n) {
                let i = first + 2 * k
                m.indices.append(contentsOf: [i, i + 1, i + 3, i, i + 3, i + 2])
            }
        }
        func band(_ from: Double, _ to: Double, _ left: Double, _ right: Double, _ color: Float3, lift: Double = 0.02) {
            quad((from, left), (from, right), (to, right), (to, left), color, lift: lift)
        }
        let w = halfWidth
        for mark in marks {
            let d = mark.from
            switch mark.item {
            case .startLine(let color):
                band(d, d + 0.2, -w, w, white)
                band(d + 0.2, d + 1.4, -w, w, color)
                band(d + 1.4, d + 1.6, -w, w, white)
            case .finishLine:
                let n = 14, cell = 2 * w / Double(n)
                for row in 0..<2 {
                    for k in 0..<n {
                        let x = -w + Double(k) * cell, y = d + Double(row) * 0.7
                        band(y, y + 0.7, x, x + cell, (k + row) % 2 == 0 ? white : black)
                    }
                }
            case .arrows(let color):
                for k in 0..<3 {
                    let y = d + Double(k) * 3
                    for s in [-1.0, 1.0] { quad((y, s * 1.5), (y + 1, s * 1.5), (y + 2.6, 0), (y + 1.6, 0), color) }
                }
            case .text, .cheer:
                var text = "", color = white
                if case .text(let t) = mark.item { text = t }
                if case .cheer(let t, let c) = mark.item { text = t; color = c }
                let glyphs = text.map { RoadFont.strokes[$0] ?? [] }
                let advance = min(1.15, 2 * (w - 0.3) / Double(max(glyphs.count, 1)))
                let letter = advance * 0.72, long = mark.item.length
                var x = -advance * Double(glyphs.count) / 2 + (advance - letter) / 2
                for g in glyphs {
                    for line in g {
                        for (p, q) in zip(line, line.dropFirst()) {
                            // stroke width is measured in the letter's own proportions, 1 wide and 1.5 tall
                            let a = Vec2(p.0 / 4, p.1 / 4), b = Vec2(q.0 / 4, q.1 / 4)
                            let along = (b - a).normalized * 0.09, across = Vec2(-along.y, along.x)
                            func at(_ v: Vec2) -> (Double, Double) { (d + v.y / 1.5 * long, x + v.x * letter) }
                            quad(at(a - along - across), at(a - along + across), at(b + along + across), at(b + along - across), color)
                        }
                    }
                    x += advance
                }
            }
        }
        return m
    }
}

/// A plain stroke alphabet on a grid 4 wide and 6 tall, origin bottom left.
enum RoadFont {
    typealias Line = [(Double, Double)]

    static let strokes: [Character: [Line]] = [
        "A": [[(0, 0), (0, 4), (2, 6), (4, 4), (4, 0)], [(0, 2.5), (4, 2.5)]],
        "B": [[(0, 0), (0, 6), (3, 6), (4, 5), (4, 4), (3, 3), (0, 3)], [(3, 3), (4, 2), (4, 1), (3, 0), (0, 0)]],
        "C": [[(4, 5), (3, 6), (1, 6), (0, 5), (0, 1), (1, 0), (3, 0), (4, 1)]],
        "D": [[(0, 0), (0, 6), (2.6, 6), (4, 4.6), (4, 1.4), (2.6, 0), (0, 0)]],
        "E": [[(4, 6), (0, 6), (0, 0), (4, 0)], [(0, 3), (3, 3)]],
        "F": [[(4, 6), (0, 6), (0, 0)], [(0, 3), (3, 3)]],
        "G": [[(4, 5), (3, 6), (1, 6), (0, 5), (0, 1), (1, 0), (3, 0), (4, 1), (4, 2.8), (2.4, 2.8)]],
        "H": [[(0, 0), (0, 6)], [(4, 0), (4, 6)], [(0, 3), (4, 3)]],
        "I": [[(2, 0), (2, 6)]],
        "J": [[(4, 6), (4, 1), (3, 0), (1, 0), (0, 1)]],
        "K": [[(0, 0), (0, 6)], [(4, 6), (0, 2.6)], [(1.5, 3.8), (4, 0)]],
        "L": [[(0, 6), (0, 0), (4, 0)]],
        "M": [[(0, 0), (0, 6), (2, 3), (4, 6), (4, 0)]],
        "N": [[(0, 0), (0, 6), (4, 0), (4, 6)]],
        "O": [[(1, 0), (0, 1), (0, 5), (1, 6), (3, 6), (4, 5), (4, 1), (3, 0), (1, 0)]],
        "P": [[(0, 0), (0, 6), (3, 6), (4, 5), (4, 3.8), (3, 2.8), (0, 2.8)]],
        "Q": [[(1, 0), (0, 1), (0, 5), (1, 6), (3, 6), (4, 5), (4, 1), (3, 0), (1, 0)], [(2.4, 1.6), (4, 0)]],
        "R": [[(0, 0), (0, 6), (3, 6), (4, 5), (4, 3.8), (3, 2.8), (0, 2.8)], [(2, 2.8), (4, 0)]],
        "S": [[(4, 5), (3, 6), (1, 6), (0, 5), (0, 4), (1, 3.1), (3, 2.9), (4, 2), (4, 1), (3, 0), (1, 0), (0, 1)]],
        "T": [[(0, 6), (4, 6)], [(2, 6), (2, 0)]],
        "U": [[(0, 6), (0, 1), (1, 0), (3, 0), (4, 1), (4, 6)]],
        "V": [[(0, 6), (2, 0), (4, 6)]],
        "W": [[(0, 6), (1, 0), (2, 3.6), (3, 0), (4, 6)]],
        "X": [[(0, 0), (4, 6)], [(0, 6), (4, 0)]],
        "Y": [[(0, 6), (2, 3), (4, 6)], [(2, 3), (2, 0)]],
        "Z": [[(0, 6), (4, 6), (0, 0), (4, 0)]],
        "Å": [[(0, 0), (0, 2.8), (2, 4.4), (4, 2.8), (4, 0)], [(0, 1.7), (4, 1.7)], [(1.5, 5.4), (2.5, 5.4), (2.5, 6.1), (1.5, 6.1), (1.5, 5.4)]],
        "Ä": [[(0, 0), (0, 2.8), (2, 4.4), (4, 2.8), (4, 0)], [(0, 1.7), (4, 1.7)], [(0.8, 5.5), (0.8, 6)], [(3.2, 5.5), (3.2, 6)]],
        "Ö": [[(1, 0), (0, 1), (0, 3.4), (1, 4.4), (3, 4.4), (4, 3.4), (4, 1), (3, 0), (1, 0)], [(0.8, 5.5), (0.8, 6)], [(3.2, 5.5), (3.2, 6)]],
        "É": [[(4, 4.4), (0, 4.4), (0, 0), (4, 0)], [(0, 2.2), (3, 2.2)], [(1.6, 5.3), (2.6, 6)]],
        "0": [[(1, 0), (0, 1), (0, 5), (1, 6), (3, 6), (4, 5), (4, 1), (3, 0), (1, 0)]],
        "1": [[(0.8, 4.8), (2.2, 6), (2.2, 0)]],
        "2": [[(0, 5), (1, 6), (3, 6), (4, 5), (4, 4), (0, 0), (4, 0)]],
        "3": [[(0, 6), (4, 6), (2, 3.6), (3, 3.6), (4, 2.6), (4, 1), (3, 0), (1, 0), (0, 1)]],
        "4": [[(3, 0), (3, 6), (0, 2), (4, 2)]],
        "5": [[(4, 6), (0, 6), (0, 3.4), (3, 3.4), (4, 2.4), (4, 1), (3, 0), (0, 0)]],
        "6": [[(4, 5), (3, 6), (1, 6), (0, 5), (0, 1), (1, 0), (3, 0), (4, 1), (4, 2.4), (3, 3.4), (0, 3.4)]],
        "7": [[(0, 6), (4, 6), (1.5, 0)]],
        "8": [[(1, 3.2), (0, 4), (0, 5), (1, 6), (3, 6), (4, 5), (4, 4), (3, 3.2), (1, 3.2), (0, 2.2), (0, 1), (1, 0), (3, 0), (4, 1), (4, 2.2), (3, 3.2)]],
        "9": [[(0, 1), (1, 0), (3, 0), (4, 1), (4, 5), (3, 6), (1, 6), (0, 5), (0, 3.6), (1, 2.6), (4, 2.6)]],
        "-": [[(0.8, 3), (3.2, 3)]],
        " ": [],
        "!": [[(2, 6), (2, 2)], [(2, 0.5), (2, 0)]],
        "?": [[(0, 5), (1, 6), (3, 6), (4, 5), (4, 4), (2, 2.8), (2, 2)], [(2, 0.5), (2, 0)]],
        "★": [[(0.8, 0), (2, 6), (3.2, 0), (0, 3.8), (4, 3.8), (0.8, 0)]],
        ":": [[(2, 4.2), (2, 3.7)], [(2, 1.3), (2, 0.8)]],
        "♥": [[(2, 0), (0, 3), (0, 5), (1, 6), (2, 5), (3, 6), (4, 5), (4, 3), (2, 0)]],
        "☺": [[(1, 0), (0, 1.2), (0, 4.8), (1, 6), (3, 6), (4, 4.8), (4, 1.2), (3, 0), (1, 0)], [(1.3, 3.7), (1.3, 4.3)], [(2.7, 3.7), (2.7, 4.3)], [(1, 2.4), (1.6, 1.6), (2.4, 1.6), (3, 2.4)]],
    ]
}
