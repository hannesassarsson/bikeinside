import BikeinsideCore
import SwiftUI

/// Painted, flat-style landscape for a world: sky, sun or moon, distant hills,
/// water, forest silhouettes and a road winding towards the horizon. It follows
/// the chosen weather and season, so it doubles as a live preview.
struct LandscapeArt: View {
    let theme: SceneryTheme
    var surface: RoadSurface = .asphalt
    var weather: WeatherChoice = .day
    var season: Season = .summer
    var seed: UInt64 = 1
    /// Draw the road (off for tiny thumbnails if wanted).
    var showRoad = true

    var body: some View {
        Canvas { ctx, size in
            draw(&ctx, size)
        }
        .drawingGroup()
    }

    // MARK: Palette

    private var w: WeatherChoice { weather.resolved() }
    private var night: Bool { w == .evening }
    private var grey: Bool { w == .overcast || w == .rain || w == .fog }

    private var skyTop: Color {
        switch w {
        case .sunset: return Color(red: 0.24, green: 0.24, blue: 0.50)
        case .evening: return Color(red: 0.03, green: 0.05, blue: 0.14)
        case .overcast, .rain: return Color(red: 0.42, green: 0.46, blue: 0.52)
        case .fog: return Color(red: 0.68, green: 0.71, blue: 0.74)
        default: return Color(red: 0.20, green: 0.46, blue: 0.86)
        }
    }

    private var skyHorizon: Color {
        switch w {
        case .sunset: return Color(red: 1.0, green: 0.62, blue: 0.38)
        case .evening: return Color(red: 0.22, green: 0.22, blue: 0.40)
        case .overcast, .rain: return Color(red: 0.66, green: 0.69, blue: 0.72)
        case .fog: return Color(red: 0.82, green: 0.84, blue: 0.85)
        default: return season == .winter ? Color(red: 0.86, green: 0.90, blue: 0.95) : Color(red: 0.74, green: 0.85, blue: 0.94)
        }
    }

    /// Light level used to darken everything at night / in rain.
    private var light: Double {
        switch w {
        case .evening: return 0.32
        case .rain: return 0.72
        case .overcast: return 0.82
        case .sunset: return 0.86
        default: return 1
        }
    }

    private var ground: (near: SIMD3<Double>, far: SIMD3<Double>) {
        switch season {
        case .winter: return (SIMD3(0.92, 0.94, 0.97), SIMD3(0.86, 0.89, 0.93))
        case .autumn: return (SIMD3(0.50, 0.50, 0.24), SIMD3(0.44, 0.48, 0.26))
        case .spring: return (SIMD3(0.42, 0.66, 0.26), SIMD3(0.38, 0.58, 0.26))
        case .summer: return (SIMD3(0.33, 0.55, 0.20), SIMD3(0.30, 0.48, 0.22))
        }
    }

    private var foliage: [SIMD3<Double>] {
        switch season {
        case .winter: return [SIMD3(0.12, 0.24, 0.16)]
        case .autumn: return [SIMD3(0.88, 0.62, 0.14), SIMD3(0.84, 0.38, 0.10), SIMD3(0.66, 0.18, 0.10), SIMD3(0.14, 0.28, 0.16)]
        case .spring: return [SIMD3(0.55, 0.78, 0.30), SIMD3(0.14, 0.32, 0.18)]
        case .summer: return [SIMD3(0.16, 0.34, 0.18), SIMD3(0.12, 0.28, 0.16), SIMD3(0.36, 0.56, 0.22)]
        }
    }

    private func c(_ v: SIMD3<Double>, _ k: Double = 1) -> Color {
        Color(red: v.x * k * light, green: v.y * k * light, blue: v.z * k * light)
    }

    /// Mixes a colour towards the horizon haze (aerial perspective).
    private func hazed(_ v: SIMD3<Double>, _ t: Double) -> Color {
        let h = horizonRGB
        let m = v * light + (h - v * light) * t
        return Color(red: m.x, green: m.y, blue: m.z)
    }

    private var horizonRGB: SIMD3<Double> {
        switch w {
        case .sunset: return SIMD3(0.95, 0.62, 0.45)
        case .evening: return SIMD3(0.20, 0.20, 0.34)
        case .overcast, .rain: return SIMD3(0.62, 0.65, 0.68)
        case .fog: return SIMD3(0.80, 0.82, 0.83)
        default: return SIMD3(0.70, 0.80, 0.90)
        }
    }

    // MARK: Drawing

    private func rnd(_ i: Int, _ salt: Int = 0) -> Double {
        var h = UInt64(truncatingIfNeeded: i &* 73_856_093 ^ salt &* 19_349_663) ^ seed &* 0x9E37_79B9_7F4A_7C15
        h ^= h >> 31
        h = h &* 0xBF58_476D_1CE4_E5B9
        h ^= h >> 29
        return Double(h % 10_000) / 10_000
    }

    private func ridge(_ x: Double, amp: Double, freq: Double, salt: Int) -> Double {
        let p1 = rnd(salt, 1) * 6.28, p2 = rnd(salt, 2) * 6.28, p3 = rnd(salt, 3) * 6.28
        return amp * (0.55 * sin(x * freq + p1) + 0.3 * sin(x * freq * 2.3 + p2) + 0.15 * sin(x * freq * 5.1 + p3))
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let W = size.width, H = size.height
        let horizon = H * 0.56

        // Sky
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: horizon + 2)),
                 with: .linearGradient(Gradient(colors: [skyTop, skyHorizon]), startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))

        // Stars at night
        if night {
            for i in 0..<Int(W * H / 900) {
                let x = rnd(i, 11) * W, y = rnd(i, 12) * horizon * 0.85
                let r = 0.4 + rnd(i, 13) * 1.0
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(0.4 + 0.6 * rnd(i, 14))))
            }
        }

        // Sun or moon with glow
        if !grey {
            let sx = W * (w == .sunset ? 0.72 : 0.78), sy = w == .sunset ? horizon * 0.82 : horizon * 0.30
            let r = min(W, H) * (night ? 0.05 : 0.065)
            let core: Color = night ? Color(red: 0.92, green: 0.94, blue: 1.0) : (w == .sunset ? Color(red: 1, green: 0.82, blue: 0.55) : Color(red: 1, green: 0.97, blue: 0.86))
            ctx.fill(Path(ellipseIn: CGRect(x: sx - r * 5, y: sy - r * 5, width: r * 10, height: r * 10)),
                     with: .radialGradient(Gradient(colors: [core.opacity(night ? 0.18 : 0.45), core.opacity(0)]), center: CGPoint(x: sx, y: sy), startRadius: r, endRadius: r * 5))
            ctx.fill(Path(ellipseIn: CGRect(x: sx - r, y: sy - r, width: 2 * r, height: 2 * r)), with: .color(core))
        }

        // Soft clouds
        let cloudCount = grey ? 9 : (night ? 2 : 4)
        for i in 0..<cloudCount {
            let cx = rnd(i, 21) * W, cy = horizon * (0.12 + 0.5 * rnd(i, 22))
            let cw = W * (0.18 + 0.22 * rnd(i, 23)), ch = cw * 0.22
            let tone = grey ? Color.white.opacity(0.22) : (night ? Color.white.opacity(0.06) : Color.white.opacity(0.55))
            for k in 0..<3 {
                let ox = (Double(k) - 1) * cw * 0.28, oy = (k == 1 ? -ch * 0.35 : 0)
                ctx.fill(Path(ellipseIn: CGRect(x: cx + ox - cw * 0.3, y: cy + oy - ch / 2, width: cw * 0.6, height: ch)), with: .color(tone))
            }
        }

        // Distant range
        let mountain = theme == .mountain
        let farAmp = H * (mountain ? 0.26 : 0.08)
        var far = Path()
        far.move(to: CGPoint(x: 0, y: H))
        var x = 0.0
        while x <= W + 4 {
            let y = horizon - farAmp * 0.6 - ridge(x / W, amp: farAmp, freq: mountain ? 9 : 6, salt: 1) - (mountain ? abs(ridge(x / W, amp: farAmp * 0.6, freq: 17, salt: 9)) : 0)
            far.addLine(to: CGPoint(x: x, y: y))
            x += 4
        }
        far.addLine(to: CGPoint(x: W, y: H))
        far.closeSubpath()
        let rock = SIMD3<Double>(0.42, 0.46, 0.55)
        ctx.fill(far, with: .color(hazed(mountain ? rock : ground.far * 0.8, 0.55)))
        if mountain || season == .winter {
            // snow caps: the same ridge clipped to its upper part
            var g = ctx
            g.clip(to: Path(CGRect(x: 0, y: 0, width: W, height: horizon - farAmp * (mountain ? 0.9 : 0.4))))
            g.fill(far, with: .color(Color.white.opacity(night ? 0.35 : 0.9)))
        }

        // Water
        if theme == .lake || theme == .coast {
            let wy = horizon - H * 0.01
            let ice = season == .winter
            let water = ice ? SIMD3(0.78, 0.84, 0.90) : SIMD3(0.20, 0.42, 0.58)
            ctx.fill(Path(CGRect(x: 0, y: wy, width: W, height: H * 0.12)),
                     with: .linearGradient(Gradient(colors: [hazed(water, 0.35), c(water, 0.9)]), startPoint: CGPoint(x: 0, y: wy), endPoint: CGPoint(x: 0, y: wy + H * 0.12)))
            if !grey && !ice {
                for i in 0..<14 {
                    let gx = rnd(i, 31) * W, gy = wy + 2 + rnd(i, 32) * H * 0.09
                    ctx.fill(Path(CGRect(x: gx, y: gy, width: 6 + rnd(i, 33) * 16, height: 1)), with: .color(.white.opacity(0.35)))
                }
            }
        }

        // Mid hills with forest
        let midTop = horizon + H * 0.02
        var mid = Path()
        mid.move(to: CGPoint(x: 0, y: H))
        x = 0
        var crest: [CGPoint] = []
        while x <= W + 4 {
            let y = midTop + H * 0.05 - ridge(x / W, amp: H * 0.05, freq: 5, salt: 2)
            mid.addLine(to: CGPoint(x: x, y: y))
            crest.append(CGPoint(x: x, y: y))
            x += 4
        }
        mid.addLine(to: CGPoint(x: W, y: H))
        mid.closeSubpath()
        ctx.fill(mid, with: .color(hazed(ground.far, 0.18)))
        let treeScale = H / 140
        let coastOpen = theme == .coast ? 0.45 : 0
        for (i, p) in crest.enumerated() where i % 2 == 0 && rnd(i, 41) > 0.25 + coastOpen {
            let h = (9 + rnd(i, 42) * 12) * treeScale
            let birch = rnd(i, 43) < (season == .winter ? 0 : 0.3)
            let col = foliage[Int(rnd(i, 44) * Double(foliage.count)) % foliage.count]
            if birch {
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - h * 0.28, y: p.y - h, width: h * 0.56, height: h * 0.8)), with: .color(hazed(col * 1.25, 0.12)))
            } else {
                var t = Path()
                t.move(to: CGPoint(x: p.x, y: p.y - h))
                t.addLine(to: CGPoint(x: p.x + h * 0.24, y: p.y + 2))
                t.addLine(to: CGPoint(x: p.x - h * 0.24, y: p.y + 2))
                t.closeSubpath()
                ctx.fill(t, with: .color(hazed(season == .winter ? SIMD3(0.12, 0.24, 0.16) : col, 0.15)))
                if season == .winter {
                    var cap = Path()
                    cap.move(to: CGPoint(x: p.x, y: p.y - h))
                    cap.addLine(to: CGPoint(x: p.x + h * 0.09, y: p.y - h * 0.62))
                    cap.addLine(to: CGPoint(x: p.x - h * 0.09, y: p.y - h * 0.62))
                    cap.closeSubpath()
                    ctx.fill(cap, with: .color(.white.opacity(0.9 * light)))
                }
            }
        }

        // Foreground meadow
        let fgTop = horizon + H * 0.14
        var fg = Path()
        fg.move(to: CGPoint(x: 0, y: H))
        x = 0
        while x <= W + 4 {
            fg.addLine(to: CGPoint(x: x, y: fgTop - ridge(x / W, amp: H * 0.025, freq: 3, salt: 3)))
            x += 4
        }
        fg.addLine(to: CGPoint(x: W, y: H))
        fg.closeSubpath()
        ctx.fill(fg, with: .linearGradient(Gradient(colors: [c(ground.far), c(ground.near, 0.9)]),
                                          startPoint: CGPoint(x: 0, y: fgTop), endPoint: CGPoint(x: 0, y: H)))

        // Road winding to the horizon
        if showRoad {
            let vanish = CGPoint(x: W * 0.46, y: midTop + H * 0.06)
            let roadColor: SIMD3<Double> = surface == .gravel ? SIMD3(0.62, 0.55, 0.44) : SIMD3(0.24, 0.25, 0.28)
            var road = Path()
            road.move(to: CGPoint(x: W * 0.30, y: H))
            road.addCurve(to: vanish, control1: CGPoint(x: W * 0.42, y: H * 0.80), control2: CGPoint(x: W * 0.62, y: H * 0.74))
            road.addCurve(to: CGPoint(x: W * 0.70, y: H), control1: CGPoint(x: W * 0.64, y: H * 0.76), control2: CGPoint(x: W * 0.58, y: H * 0.86))
            road.closeSubpath()
            ctx.fill(road, with: .color(c(roadColor)))
            if surface == .asphalt {
                var line = Path()
                line.move(to: CGPoint(x: W * 0.50, y: H))
                line.addCurve(to: vanish, control1: CGPoint(x: W * 0.53, y: H * 0.80), control2: CGPoint(x: W * 0.63, y: H * 0.75))
                ctx.stroke(line, with: .color(.white.opacity(0.75 * light)),
                           style: StrokeStyle(lineWidth: max(1, H / 120), dash: [H / 18, H / 22]))
            }
        }

        // Weather on top
        if w == .rain {
            let flakes = season == .winter
            for i in 0..<Int(W * H / (flakes ? 500 : 260)) {
                let px = rnd(i, 51) * W, py = rnd(i, 52) * H
                if flakes {
                    let r = 1 + rnd(i, 53) * 1.6
                    ctx.fill(Path(ellipseIn: CGRect(x: px, y: py, width: r, height: r)), with: .color(.white.opacity(0.8)))
                } else {
                    var s = Path()
                    s.move(to: CGPoint(x: px, y: py))
                    s.addLine(to: CGPoint(x: px - 2, y: py + H / 28))
                    ctx.stroke(s, with: .color(.white.opacity(0.28)), lineWidth: 1)
                }
            }
        }
        if w == .fog {
            ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                     with: .linearGradient(Gradient(colors: [Color.white.opacity(0.1), Color.white.opacity(0.5), Color.white.opacity(0.2)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: H)))
        }
    }
}
