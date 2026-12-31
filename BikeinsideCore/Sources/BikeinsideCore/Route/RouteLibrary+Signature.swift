import Foundation

/// Worlds built around one signature climb each: a dead-straight ramp, a mast
/// on a summit, cliffs above the sea, a gravel road to a summer farm and a
/// long lake loop with a short, brutal wall.
extension RouteLibrary {
    // MARK: Långbacken – the dead-straight ramp through the forest

    public static let langbacken: RouteBlueprint = {
        var pts: [Vec2] = [Vec2(0, 0), Vec2(600, -90), Vec2(1150, -60), Vec2(1600, 120), Vec2(1880, 420)]
        var keys: [(index: Int, elevation: Double)] = [(0, 62), (1, 56), (2, 66), (3, 56), (4, 60)]
        // the ramp: 3.2 km due north without a single bend, a steady 7 %
        let rampStart = pts.count
        for k in 0...8 {
            pts.append(Vec2(1950, 700 + Double(k) * 400))
            keys.append((rampStart + k, 66 + Double(k) * 28))
        }
        let top = pts.count - 1
        // over the ridge, a fast roller and a long, winding descent home
        pts += [Vec2(1850, 4220), Vec2(1500, 4420), Vec2(950, 4400), Vec2(420, 4200)]
        keys.append((top + 1, 294)); keys.append((top + 2, 280)); keys.append((top + 3, 244)); keys.append((top + 4, 272))
        pts += [Vec2(-80, 3800), Vec2(-420, 3200), Vec2(-560, 2500), Vec2(-420, 1800), Vec2(-560, 1100), Vec2(-380, 450)]
        keys.append((top + 5, 236)); keys.append((top + 6, 196)); keys.append((top + 7, 150))
        keys.append((top + 8, 118)); keys.append((top + 9, 92)); keys.append((top + 10, 70))
        return RouteBlueprint(
            id: "langbacken",
            name: "Långbacken",
            summary: "En snörrak väg uppför åsen – 3,2 km utan en enda kurva, med utsiktstornet i toppen hela tiden framför dig. Sedan åsen och en lång, slingrig utförskörning.",
            theme: .forest,
            seed: 0x1A_6BAC,
            controlPoints: pts,
            elevation: splineKeys(pts, keys),
            climbNames: ["Långbacken", "Åskrönet"],
            sprints: [.init(name: "Bäcksprinten", startFraction: 0.05, lengthMeters: 350)],
            features: [.init(kind: .tower, name: "Utsiktstornet", fraction: fraction(pts, at: top), snapToTop: 400, side: 0, offset: 26)],
            sceneryDensity: 0.7
        )
    }()

    // MARK: Mastberget – three wide switchbacks up to the TV mast

    public static let mastberget: RouteBlueprint = {
        var pts: [Vec2] = [Vec2(0, 0), Vec2(650, -60), Vec2(1250, -20), Vec2(1800, 200)]
        var keys: [(index: Int, elevation: Double)] = [(0, 200), (1, 204), (2, 208), (3, 216)]
        // approach up the valley side
        pts += [Vec2(2150, 560)]
        keys.append((pts.count - 1, 236))
        // three long legs stacked up the face, joined by wide hairpins
        let legs = 3, spacing = 120.0, xW = 2450.0, xE = 3350.0, z0 = 900.0
        for k in 0..<legs {
            let z = z0 + Double(k) * spacing
            let east = k % 2 == 0
            let (a, b) = east ? (xW, xE) : (xE, xW)
            keys.append((pts.count, 262 + Double(k) * 78))
            pts += [Vec2(a, z), Vec2((a + b) / 2, z)]
            if k < legs - 1 {
                let r = spacing / 2, out = east ? 1.0 : -1.0
                for deg in [-90.0, -45, 0, 45] {
                    let t = deg * .pi / 180
                    pts.append(Vec2(b + out * r * cos(t), z + r + r * sin(t)))
                }
            } else {
                pts.append(Vec2(b, z))
                keys.append((pts.count - 1, 492))
            }
        }
        // the steepest bit last: about 9 % up to the mast
        pts += [Vec2(3650, 1350), Vec2(3820, 1700)]
        let summit = pts.count - 1
        keys.append((summit, 548))
        // over the top and down the back valley
        pts += [Vec2(3760, 2150), Vec2(3250, 2450), Vec2(2550, 2420), Vec2(1850, 2120), Vec2(1250, 1650),
                Vec2(800, 1100), Vec2(300, 620), Vec2(-200, 300)]
        keys.append((summit + 1, 541)); keys.append((summit + 2, 500)); keys.append((summit + 3, 440))
        keys.append((summit + 4, 380)); keys.append((summit + 5, 320)); keys.append((summit + 6, 268))
        keys.append((summit + 7, 228)); keys.append((summit + 8, 204))
        return RouteBlueprint(
            id: "mastberget",
            name: "Mastberget",
            summary: "Den stora klättringen: nästan 350 höjdmeter i tre breda serpentiner upp till tv-masten på toppen, med den brantaste biten sist. Masten syns från hela dalen.",
            theme: .mountain,
            seed: 0x3A57_B3E6,
            controlPoints: pts,
            elevation: splineKeys(pts, keys),
            climbNames: ["Mastbacken"],
            sprints: [.init(name: "Brosprinten", startFraction: 0.03, lengthMeters: 350)],
            waterLevel: 170,
            features: [.init(kind: .tvMast, name: "Tv-masten", fraction: fraction(pts, at: summit), snapToTop: 300, side: 0, offset: 70)]
        )
    }()

    // MARK: Höga kusten – cliffs and coves on a high island

    public static let hogakusten: RouteBlueprint = {
        var pts: [Vec2] = []
        let count = 26
        for k in 0..<count {
            let a = Double(k) / Double(count) * 2 * .pi
            let r = 1.0 + 0.10 * sin(3 * a + 0.6) + 0.06 * cos(5 * a + 0.2) + 0.04 * sin(8 * a + 1.3)
            pts.append(Vec2(cos(a) * 2300 * r, sin(a) * 1650 * r))
        }
        return RouteBlueprint(
            id: "hogakusten",
            name: "Höga kusten",
            summary: "Runt en hög klippö där vägen klättrar upp på branterna över havet och dyker ner i vikarna igen. Tre riktiga backar och utsikt över fjärden hela vägen.",
            theme: .coast,
            seed: 0x4064_C057,
            controlPoints: pts,
            elevation: [
                .init(0.00, 6), .init(0.05, 8), .init(0.09, 45), .init(0.13, 82), .init(0.16, 88),
                .init(0.19, 60), .init(0.23, 16), .init(0.28, 8), .init(0.34, 12), .init(0.40, 58),
                .init(0.44, 60), .init(0.50, 14), .init(0.57, 7), .init(0.63, 10), .init(0.675, 57),
                .init(0.72, 104), .init(0.75, 108), .init(0.82, 46), .init(0.88, 12), .init(0.94, 7),
            ],
            climbNames: ["Kustbranten", "Klinten", "Högberget"],
            sprints: [.init(name: "Viksprinten", startFraction: 0.29, lengthMeters: 350)],
            waterLevel: 0,
            features: [.init(kind: .tower, name: "Utsiktstornet", fraction: 0.745, snapToTop: 400, side: 0, offset: 24)]
        )
    }()

    // MARK: Fäbodvägen – gravel up to the summer farm

    public static let fabodvagen: RouteBlueprint = {
        let pts: [Vec2] = [
            Vec2(0, 0), Vec2(650, 140), Vec2(1250, 40), Vec2(1800, 330), Vec2(2150, 850), Vec2(2550, 1300),
            Vec2(2650, 1900), Vec2(2350, 2450), Vec2(1800, 2650), Vec2(1200, 2500), Vec2(800, 2050),
            Vec2(250, 1900), Vec2(-300, 1500), Vec2(-450, 900), Vec2(-300, 380),
        ]
        let farm = 7
        return RouteBlueprint(
            id: "fabodvagen",
            name: "Fäbodvägen",
            summary: "Grusväg genom tät skog upp till en fäbod på åsen – en lång, jämn stigning där det gäller att hitta rytmen. Fäbodvallen öppnar sig i toppen.",
            theme: .forest,
            seed: 0xFAB0D,
            controlPoints: pts,
            elevation: splineKeys(pts, [
                (0, 150), (1, 158), (2, 152), (3, 166), (4, 196), (5, 236), (6, 276), (7, 304),
                (8, 300), (9, 270), (10, 236), (11, 228), (12, 196), (13, 166), (14, 152),
            ]),
            climbNames: ["Fäbodbacken"],
            sprints: [.init(name: "Vallsprinten", startFraction: 0.08, lengthMeters: 300)],
            surface: .gravel,
            features: [.init(kind: .fabod, name: "Fäboden", fraction: fraction(pts, at: farm), snapToTop: 300, side: 0, offset: 48),
                       .init(kind: .dalaHorse, name: "Dalahästen", fraction: 0.80, side: 0, offset: 27)]
        )
    }()

    // MARK: Storsjöleden – three mil around a big lake, with the Wall

    public static let storsjoleden: RouteBlueprint = {
        var pts: [Vec2] = []
        let count = 34
        for k in 0..<count {
            let a = Double(k) / Double(count) * 2 * .pi
            let r = 1.0 + 0.09 * sin(3 * a + 1.2) + 0.06 * cos(4 * a + 0.4) + 0.035 * sin(9 * a + 2.0)
            pts.append(Vec2(cos(a) * 5600 * r, sin(a) * 3400 * r))
        }
        return RouteBlueprint(
            id: "storsjoleden",
            name: "Storsjöleden",
            summary: "Tre mil runt en stor sjö: byar, raksträckor längs stranden, två långa backar – och Väggen, knappt en kilometer som lutar upp mot elva procent. För långpass och grupplopp.",
            theme: .lake,
            seed: 0x5702_5110,
            controlPoints: pts,
            elevation: [
                // Prästbacken: 1.3 km at about 5 %
                .init(0.00, 20), .init(0.08, 22), .init(0.115, 26), .init(0.158, 88), .init(0.17, 90), .init(0.23, 30),
                // Väggen: 550 m at about 9.5 %, steeper in the middle
                .init(0.33, 18), .init(0.40, 21), .init(0.44, 15), .init(0.448, 18), .init(0.456, 34),
                .init(0.474, 86), .init(0.478, 90), .init(0.49, 92), .init(0.54, 40),
                // Långåsen: 2.4 km at about 3.5 %
                .init(0.62, 22), .init(0.71, 24), .init(0.79, 110), .init(0.81, 112),
                .init(0.88, 34), .init(0.95, 20),
            ],
            climbNames: ["Prästbacken", "Väggen", "Långåsen"],
            sprints: [
                .init(name: "Kyrksprinten", startFraction: 0.30, lengthMeters: 400),
                .init(name: "Sandsprinten", startFraction: 0.66, lengthMeters: 400),
            ],
            waterLevel: 6,
            sceneryDensity: 0.7
        )
    }()
}
