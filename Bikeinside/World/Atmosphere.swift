import AppKit
import BikeinsideCore
import simd

/// Sky, sun and haze for each landscape theme.
struct Atmosphere {
    var zenith: SIMD3<Double>
    var horizon: SIMD3<Double>
    /// Direction the sunlight travels (from the sun towards the ground).
    var sunDirection: SIMD3<Float>
    var sunColor: NSColor
    /// Illuminance in lux for RealityKit's directional light.
    var sunIntensity: Float
    /// Exponent applied to the sky-based ambient light.
    var ambientExponent: Float
    var fogEnd: Float
    var cloudiness: Double

    static func forTheme(_ theme: SceneryTheme) -> Atmosphere {
        switch theme {
        case .forest:
            return Atmosphere(
                zenith: SIMD3(0.22, 0.45, 0.82), horizon: SIMD3(0.74, 0.83, 0.91),
                sunDirection: SIMD3(-0.45, -0.78, -0.35), sunColor: NSColor(calibratedRed: 1, green: 0.96, blue: 0.88, alpha: 1),
                sunIntensity: 13000, ambientExponent: 0.75, fogEnd: 1500, cloudiness: 0.45)
        case .lake:
            return Atmosphere(
                zenith: SIMD3(0.22, 0.44, 0.80), horizon: SIMD3(0.90, 0.86, 0.78),
                sunDirection: SIMD3(0.55, -0.42, -0.6), sunColor: NSColor(calibratedRed: 1, green: 0.84, blue: 0.66, alpha: 1),
                sunIntensity: 11500, ambientExponent: 0.65, fogEnd: 2000, cloudiness: 0.3)
        case .coast:
            return Atmosphere(
                zenith: SIMD3(0.20, 0.46, 0.86), horizon: SIMD3(0.80, 0.88, 0.95),
                sunDirection: SIMD3(0.35, -0.6, -0.7), sunColor: NSColor(calibratedRed: 1, green: 0.97, blue: 0.90, alpha: 1),
                sunIntensity: 14500, ambientExponent: 0.75, fogEnd: 2600, cloudiness: 0.35)
        case .mountain:
            return Atmosphere(
                zenith: SIMD3(0.12, 0.32, 0.72), horizon: SIMD3(0.72, 0.81, 0.92),
                sunDirection: SIMD3(-0.3, -0.7, 0.55), sunColor: NSColor(calibratedRed: 1, green: 0.97, blue: 0.92, alpha: 1),
                sunIntensity: 14000, ambientExponent: 0.75, fogEnd: 3200, cloudiness: 0.25)
        }
    }

    var horizonNSColor: NSColor { NSColor(calibratedRed: horizon.x, green: horizon.y, blue: horizon.z, alpha: 1) }

    /// Rain particles around the camera.
    var rain = false
    /// Falling snow instead of rain (rain in winter).
    var snow = false
    /// Whether the sun (or moon) disc is visible through the clouds.
    var showsSun = true

    /// Dark sky: stars, moon instead of sun.
    var isNight: Bool { (zenith.x + zenith.y + zenith.z) / 3 < 0.15 }

    /// Applies time of day / weather on top of the theme's base look.
    func with(_ w: WeatherChoice) -> Atmosphere {
        var a = self
        switch w.resolved() {
        case .auto, .day:
            break
        case .sunset:
            a.zenith = SIMD3(0.20, 0.26, 0.52)
            a.horizon = SIMD3(0.98, 0.62, 0.38)
            a.sunDirection = SIMD3(0.75, -0.16, -0.64)
            a.sunColor = NSColor(calibratedRed: 1, green: 0.62, blue: 0.36, alpha: 1)
            a.sunIntensity *= 0.55
            a.ambientExponent = 0.6
            a.cloudiness = 0.4
        case .evening:
            a.zenith = SIMD3(0.04, 0.07, 0.18)
            a.horizon = SIMD3(0.28, 0.30, 0.46)
            a.sunDirection = SIMD3(-0.4, -0.5, 0.75) // moonlight
            a.sunColor = NSColor(calibratedRed: 0.62, green: 0.72, blue: 1.0, alpha: 1)
            a.sunIntensity *= 0.2
            a.ambientExponent = -1.2
            a.cloudiness = 0.15
        case .overcast:
            a.showsSun = false
            a.zenith = SIMD3(0.52, 0.56, 0.62)
            a.horizon = SIMD3(0.72, 0.74, 0.77)
            a.sunIntensity *= 0.35
            a.ambientExponent = 0.6
            a.cloudiness = 0.95
            a.fogEnd *= 0.8
        case .rain:
            a.showsSun = false
            a.zenith = SIMD3(0.36, 0.40, 0.46)
            a.horizon = SIMD3(0.56, 0.59, 0.63)
            a.sunIntensity *= 0.22
            a.ambientExponent = 0.3
            a.cloudiness = 1.0
            a.fogEnd *= 0.5
            a.rain = true
        case .fog:
            a.showsSun = false
            a.zenith = SIMD3(0.70, 0.73, 0.76)
            a.horizon = SIMD3(0.80, 0.82, 0.84)
            a.sunIntensity *= 0.45
            a.ambientExponent = 0.7
            a.cloudiness = 0.6
            a.fogEnd = 420
        }
        return a
    }

    /// Puts the sun over this route (`towards` = the way to the sun on the ground), low enough
    /// for long shadows. Its height still follows the time of day.
    func with(sunTowards towards: Vec2) -> Atmosphere {
        var a = self
        let old = simd_normalize(sunDirection)
        let before = asin(min(1, -old.y))
        let height = min(before, 39 * .pi / 180) // lower than this, the ground turns pale against the sun
        a.sunDirection = SIMD3(-Float(towards.x) * cos(height), -sin(height), -Float(towards.y) * cos(height))
        // a lower sun lights flat ground less, so it shines a bit stronger
        a.sunIntensity *= min(1.15, sin(before) / sin(height))
        return a
    }

    /// Where the disc is drawn: never higher than what the rider sees of the sky.
    var discDirection: SIMD3<Float> {
        let d = simd_normalize(sunDirection)
        let height = min(asin(-d.y), 15 * .pi / 180)
        let flat = simd_normalize(SIMD2(-d.x, -d.z)) * cos(height)
        return SIMD3(flat.x, sin(height), flat.y)
    }

    /// Seasonal tweaks: low, cool winter light with a white haze; warm autumn sun.
    func with(_ season: Season) -> Atmosphere {
        var a = self
        switch season {
        case .winter:
            if !isNight {
                a.horizon = a.horizon + (SIMD3(0.88, 0.90, 0.94) - a.horizon) * 0.45
                a.sunIntensity *= 0.4 // snow is bright enough by itself
            }
            if a.rain {
                a.rain = false // it snows instead: no wet roads
                a.snow = true
                a.fogEnd *= 0.8
            }
        case .autumn:
            a.sunColor = a.sunColor.blended(withFraction: 0.15, of: NSColor(calibratedRed: 1, green: 0.78, blue: 0.5, alpha: 1)) ?? a.sunColor
        case .spring, .summer:
            break
        }
        return a
    }

    /// Horizon colour in linear space (for the fog shader).
    var fogLinear: SIMD3<Float> {
        SIMD3(Float(pow(horizon.x, 2.2)), Float(pow(horizon.y, 2.2)), Float(pow(horizon.z, 2.2)))
    }

    /// Extra sky light when the sky itself is dark, so the road stays readable.
    /// On clear days it fills the long shadows, so the road stays readable behind a rock face.
    var ambientBoost: Float { isNight ? 2.8 : (sunDirection.y > -0.2 ? 0.45 : (showsSun ? shadeFill : 0)) }
    private var shadeFill: Float { sunIntensity < 9000 ? 0.2 : 0.45 } // snow (weaker sun) already bounces light

    /// Light bounced up from grass and forest, or from snow.
    func groundLight(_ season: Season) -> SIMD3<Double> {
        let c = season == .winter ? SIMD3(0.92, 0.94, 0.97) : SIMD3(0.42, 0.43, 0.30)
        return SIMD3(c.x * horizon.x, c.y * horizon.y, c.z * horizon.z)
    }

    /// Equirectangular sky (2:1) with a vertical gradient and soft procedural clouds.
    /// The lower half is haze, or `ground` when the image is used as a light source.
    func skyImage(seed: UInt64, width w: Int = 1024, ground: SIMD3<Double>? = nil) -> CGImage? {
        let h = w / 2
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        let noise = ValueNoise2D(seed: seed)
        let night = isNight
        // Clouds are lit by the sky: bright by day, dim grey-blue at night.
        let dayness = Interp.clamp((horizon.x + horizon.y + horizon.z) / 3 * 1.6, 0.18, 1)
        var starRng = SeededRandom(seed: seed &+ 7)
        for y in 0..<h {
            let elev = (0.5 - (Double(y) + 0.5) / Double(h)) * .pi // +π/2 top … −π/2 bottom
            let up = max(sin(elev), 0)
            let base: SIMD3<Double> = elev >= 0 ? horizon + (zenith - horizon) * pow(up, 0.45) : horizon * 0.98 + ((ground ?? horizon * 0.98) - horizon * 0.98) * Interp.smoothstep(0, 0.12, -elev)
            for x in 0..<w {
                var c = base
                if elev > 0.02 && cloudiness > 0 {
                    let u = Double(x) / Double(w) * 2 * .pi
                    // project onto a cloud plane so clouds flatten towards the horizon
                    let r = 1 / max(sin(elev), 0.08)
                    let n = noise.fbm(cos(u) * r * 1.2 + 10, sin(u) * r * 1.2 - 4, octaves: 5) * 0.5 + 0.5
                    let cover = Interp.smoothstep(1 - cloudiness * 0.9, 1.05 - cloudiness * 0.5, n)
                    let fade = Interp.smoothstep(0.02, 0.25, elev)
                    let cloud = SIMD3<Double>(0.97, 0.97, 0.98) * (0.86 + 0.14 * up) * dayness
                    c = c + (cloud - c) * (cover * fade * 0.85)
                    if night {
                        // stars where the sky is clear, fading towards the hazy horizon
                        let roll = starRng.unit()
                        if roll > 0.9965 {
                            let b = (roll - 0.9965) / 0.0035
                            let s = (0.35 + 0.65 * b * b) * (1 - cover) * Interp.smoothstep(0.06, 0.4, elev)
                            c += SIMD3(0.95, 0.96, 1.0) * s
                        }
                    }
                }
                let i = (y * w + x) * 4
                pixels[i] = UInt8(Interp.clamp(c.x, 0, 1) * 255)
                pixels[i + 1] = UInt8(Interp.clamp(c.y, 0, 1) * 255)
                pixels[i + 2] = UInt8(Interp.clamp(c.z, 0, 1) * 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
