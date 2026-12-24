import Foundation

/// Worlds built around something to look at: a mining village with its red
/// headframe, a castle by a lake, the longest climb up onto the bare fells, and a
/// gravel coast of limestone sea stacks and windmills.
extension RouteLibrary {
    // MARK: Gruvbyn – the mining village and the climb to the headframe

    public static let gruvbyn: RouteBlueprint = {
        let pts: [Vec2] = [
            Vec2(0, 0), Vec2(700, -120), Vec2(1400, -40), Vec2(2000, 250), Vec2(2450, 750), Vec2(2600, 1400),
            Vec2(2400, 2000), Vec2(1900, 2400), Vec2(1250, 2550), Vec2(600, 2400), Vec2(100, 2000),
            Vec2(-250, 1400), Vec2(-350, 800), Vec2(-250, 300),
        ]
        let lave = 6
        return RouteBlueprint(
            id: "gruvbyn",
            name: "Gruvbyn",
            summary: "Genom en gammal gruvby med röda knutar och slagghögar. Lavbacken klättrar jämnt upp till det röda gruvlavet på berget – sedan rullar det hem genom skogen, med en kort, elak stigning på slutet.",
            theme: .forest,
            seed: 0x6E0B_7B11,
            controlPoints: pts,
            elevation: splineKeys(pts, [
                (0, 120), (1, 124), (2, 118), (3, 130), (4, 170), (5, 212), (6, 250), (7, 236),
                (8, 205), (9, 212), (10, 178), (11, 146), (12, 182), (13, 148),
            ]),
            climbNames: ["Lavbacken", "Slaggbacken"],
            sprints: [.init(name: "Bruksspurten", startFraction: 0.10, lengthMeters: 350)],
            features: [.init(kind: .headframe, name: "Gruvlavet", fraction: fraction(pts, at: lave), snapToTop: 300, side: 0, offset: 42)]
        )
    }()

    // MARK: Slottsrundan – flat and fast around the castle lake

    public static let slottsrundan: RouteBlueprint = {
        var pts: [Vec2] = []
        let count = 24
        for k in 0..<count {
            let a = Double(k) / Double(count) * 2 * .pi
            let r = 1.0 + 0.08 * sin(2 * a + 0.9) + 0.05 * cos(5 * a + 0.3)
            pts.append(Vec2(cos(a) * 2500 * r, sin(a) * 1800 * r))
        }
        let castle = 6
        return RouteBlueprint(
            id: "slottsrundan",
            name: "Slottsrundan",
            summary: "Snabb runda runt slottssjön med alléer, gärden och det vita slottet på kullen. Slottsbacken är den enda riktiga stigningen – resten är byggt för fart, klunga och spurter.",
            theme: .lake,
            seed: 0x5107_7500,
            controlPoints: pts,
            elevation: splineKeys(pts, [
                (0, 14), (2, 16), (3, 12), (4, 8), (5, 16), (6, 52), (7, 48), (9, 20), (12, 16),
                (15, 22), (18, 15), (21, 19), (23, 14),
            ]),
            climbNames: ["Slottsbacken"],
            sprints: [
                .init(name: "Alléspurten", startFraction: 0.40, lengthMeters: 400),
                .init(name: "Bryggspurten", startFraction: 0.82, lengthMeters: 350),
            ],
            waterLevel: 5,
            features: [.init(kind: .castle, name: "Slottet", fraction: fraction(pts, at: castle), snapToTop: 300, side: 0, offset: 70)]
        )
    }()

    // MARK: Kalfjällsvägen – the longest climb, up above the tree line

    public static let kalfjallsvagen: RouteBlueprint = {
        let pts: [Vec2] = [
            // the valley
            Vec2(0, 0), Vec2(700, -80), Vec2(1400, 0),
            // the climb: long sweeping bends up the fell side
            Vec2(2000, 350), Vec2(2500, 900), Vec2(2800, 1600), Vec2(2900, 2400), Vec2(2700, 3200),
            Vec2(2300, 3900), Vec2(1700, 4400),
            // the high plateau and the descent down the other side of the valley
            Vec2(1000, 4650), Vec2(300, 4400), Vec2(-250, 3800), Vec2(-550, 3000), Vec2(-650, 2200),
            Vec2(-550, 1400), Vec2(-350, 600),
        ]
        let stuga = 9
        return RouteBlueprint(
            id: "kalfjallsvagen",
            name: "Kalfjällsvägen",
            summary: "Spelets längsta backe: över fem kilometer i jämna, svepande kurvor från dalen, förbi trädgränsen och upp på kalfjället där fjällstugan väntar. Hitta ditt tempo och håll det.",
            theme: .mountain,
            seed: 0xCA1F_7A11,
            controlPoints: pts,
            elevation: splineKeys(pts, [
                (0, 380), (1, 383), (2, 388), (3, 410), (4, 450), (5, 498), (6, 548), (7, 598),
                (8, 646), (9, 690), (10, 684), (11, 656), (12, 600), (13, 530), (14, 470), (15, 420), (16, 390),
            ]),
            climbNames: ["Kalfjällsbacken"],
            sprints: [.init(name: "Dalspurten", startFraction: 0.04, lengthMeters: 350)],
            waterLevel: 362,
            features: [.init(kind: .fabod, name: "Fjällstugan", fraction: fraction(pts, at: stuga), snapToTop: 300, side: 0, offset: 48)]
        )
    }()

    // MARK: Raukkusten – gravel along a limestone coast

    public static let raukkusten: RouteBlueprint = {
        var pts: [Vec2] = []
        let count = 26
        for k in 0..<count {
            let a = Double(k) / Double(count) * 2 * .pi
            let r = 1.0 + 0.11 * sin(3 * a + 0.2) + 0.05 * cos(6 * a + 1.1)
            pts.append(Vec2(cos(a) * 2400 * r, sin(a) * 1500 * r))
        }
        return RouteBlueprint(
            id: "raukkusten",
            name: "Raukkusten",
            summary: "Grusväg längs en kalkstenskust där raukarna står i vattnet och väderkvarnarna på ängarna. Nästan platt och vindpinad – bara Klintbacken upp på kalkklinten bryter av.",
            theme: .coast,
            seed: 0x4A0C_C057,
            controlPoints: pts,
            elevation: [
                .init(0.00, 5), .init(0.08, 7), .init(0.16, 6), .init(0.24, 9), .init(0.30, 7),
                .init(0.38, 8), .init(0.44, 7), .init(0.455, 4), .init(0.50, 38), .init(0.53, 40), .init(0.60, 12),
                .init(0.68, 7), .init(0.76, 9), .init(0.84, 6), .init(0.92, 8),
            ],
            climbNames: ["Klintbacken"],
            sprints: [
                .init(name: "Kvarnspurten", startFraction: 0.20, lengthMeters: 400),
                .init(name: "Strandspurten", startFraction: 0.72, lengthMeters: 400),
            ],
            waterLevel: 0,
            surface: .gravel,
            features: [
                .init(kind: .seaStacks, name: "Raukarna", fraction: 0.12, side: 0, offset: 55),
                .init(kind: .windmill, name: "Väderkvarnen", fraction: 0.22, side: 0, offset: 30),
                .init(kind: .seaStacks, name: "Raukfältet", fraction: 0.36, side: 0, offset: 60),
                .init(kind: .windmill, name: "Kvarnbacken", fraction: 0.66, side: 0, offset: 34),
                .init(kind: .seaStacks, name: "Jungfrurauken", fraction: 0.86, side: 0, offset: 50),
            ]
        )
    }()
}
