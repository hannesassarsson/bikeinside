import Foundation

/// The road for FTP tests: flat while you warm up, then a long, even climb.
extension RouteLibrary {
    /// Six flat kilometres to a clear start line, then just under 10 km at a steady 5 % with only gentle
    /// bends. Long enough that even a strong rider is still climbing after 20 minutes.
    public static let testbacken: RouteBlueprint = {
        var pts: [Vec2] = [Vec2(0, 0), Vec2(850, -380), Vec2(1800, -480), Vec2(2700, -300), Vec2(3400, 150), Vec2(3850, 800)]
        let foot = pts.count
        let legs = 9
        for k in 0...legs { pts.append(Vec2(4000 + 130 * sin(Double(k) * 1.1), 1500 + Double(k) * 1100)) }
        let top = pts.count - 1
        pts += [Vec2(3750, 12050), Vec2(3150, 12350), Vec2(2450, 12000), Vec2(2050, 11000), Vec2(1850, 9400), Vec2(2050, 8200),
                Vec2(1800, 7000), Vec2(1950, 5800), Vec2(1650, 4600), Vec2(1500, 3400), Vec2(900, 2400), Vec2(150, 1500), Vec2(-300, 700)]
        let base = 50.0, gain = 498.0
        let at = pts.indices.map { fraction(pts, at: $0) }
        var keys: [RouteBlueprint.ElevationKey] = (0..<foot).map { .init(at[$0], base + ($0 % 2 == 0 ? 0 : 1)) }
        // evenly spaced close keys, so the slope is the same from the first metres to the last
        for k in 0...60 {
            let u = Double(k) / 60
            keys.append(.init(at[foot] + (at[top] - at[foot]) * u, base + gain * u))
        }
        // an even descent home
        for i in (top + 1)..<pts.count {
            let u = (at[i] - at[top]) / (at[pts.count - 1] - at[top])
            keys.append(.init(at[i], base + 2 + (gain - 2) * (1 - u)))
        }
        return RouteBlueprint(
            id: "testbacken",
            name: "Testbacken",
            summary: "Byggd för FTP-test: sex platta kilometer att värma upp på, sedan nästan en mil jämn stigning på 5 % utan branta partier. Lätt att hålla samma tryck hela vägen.",
            theme: .forest,
            seed: 0x7E57_BAC2,
            controlPoints: pts,
            elevation: keys,
            climbNames: ["Testbacken"],
            features: [.init(kind: .tower, name: "Tröskeltornet", fraction: at[top], snapToTop: 300, side: 0, offset: 28)],
            sceneryDensity: 0.45
        )
    }()
}
