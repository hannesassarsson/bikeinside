import Foundation

/// Which way the sun stands over a route. Real compass directions don't matter in a made-up
/// world, so the sun goes where the rider often has it ahead and to the side: in view, with
/// shadows falling towards the camera.
public enum SunPath {
    /// Unit vector on the ground (x, z) pointing towards the sun.
    public static func direction(for route: Route) -> Vec2 {
        let step = max(1, Int(60 / route.spacing))
        let climbs = route.segments.filter { $0.kind == .climb }
        var rides: [(h: Vec2, w: Double)] = []
        for i in stride(from: 0, to: route.points.count, by: step) {
            let d = Double(i) * route.spacing
            // the start is seen on every ride, and climbs are ridden slowly
            var w = d < 2500 ? 2.0 : 1.0
            if climbs.contains(where: { d >= $0.startDistance && d <= $0.endDistance }) { w *= 1.5 }
            rides.append((route.headings[i], w))
        }
        var best = Vec2(1, 0), bestScore = -1.0
        for k in 0..<72 {
            let a = Double(k) / 72 * 2 * .pi
            let s = Vec2(cos(a), sin(a))
            let score = rides.reduce(0.0) { sum, r in
                let off = abs(atan2(r.h.x * s.y - r.h.y * s.x, r.h.dot(s))) * 180 / .pi
                // straight ahead it would sit behind the numbers, further out it is off screen
                return sum + (off > 14 && off < 38 ? r.w : (off <= 14 ? r.w * 0.5 : 0))
            }
            if score > bestScore { bestScore = score; best = s }
        }
        return best
    }
}
