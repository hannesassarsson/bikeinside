import AppKit
import BikeinsideCore
import SwiftUI

/// Automated tour used by CI to produce screenshots of the real app.
/// Only active when the `BIKEINSIDE_SCREENSHOTS` environment variable points
/// at an output directory; otherwise it does nothing.
@MainActor
final class ScreenshotDirector {
    private let model: AppModel
    private let dir: URL
    private var window: NSWindow? { NSApp.windows.first { $0.isVisible && $0.contentView != nil } }

    private static var started = false

    static func startIfRequested(model: AppModel) {
        guard !started, let path = ProcessInfo.processInfo.environment["BIKEINSIDE_SCREENSHOTS"] else { return }
        started = true
        let d = ScreenshotDirector(model: model, dir: URL(fileURLWithPath: path))
        Task { await d.run() }
    }

    private init(model: AppModel, dir: URL) {
        self.model = model
        self.dir = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func log(_ s: String) {
        FileHandle.standardError.write(("[screenshots] " + s + "\n").data(using: .utf8)!)
    }

    private func wait(_ seconds: Double) async {
        try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
    }

    private func run() async {
        model.hasCompletedOnboarding = true
        model.profile.name = "Hannes"
        model.profile.ftp = 250
        model.profile.weightKg = 75
        model.settings.multiplayerEnabled = true
        model.settings.multiplayerRoom = "ci-test"
        model.settings.publishTimes = false // never pollute the real leaderboards from CI
        await wait(1.5)
        if let w = window {
            w.setContentSize(NSSize(width: 1440, height: 900))
            w.center()
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        await wait(1.0)

        // Demo data: a morning check-in, a custom workout and an imported GPX round.
        model.checkIn = CheckIn(legs: 2, energy: 3)
        var b = WorkoutBuilder()
        b.warmup(minutes: 8)
        b.intervals(4, on: 240, at: 1.05, off: 120, at: 0.5, label: "Mina 4×4")
        b.cooldown(minutes: 6)
        model.saveCustomWorkout(Workout(id: "custom-demo", name: "Mina 4×4", summary: "Eget pass", category: .custom, steps: b.steps))
        var gpxRouteId: String?
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("demo-runda.gpx")
            try Self.demoGPX().write(to: url, atomically: true, encoding: .utf8)
            gpxRouteId = try model.importGPX(from: url, theme: .forest).id
        } catch {
            log("gpx import failed: \(error)")
        }
        model.selectedRouteId = RouteLibrary.all[0].id
        model.screen = .home
        for (name, section) in [("01-start", AppModel.Section.ride), ("02-pass", .workouts), ("02b-backar", .climbs), ("03-enheter", .devices), ("04-profil", .profile)] {
            model.section = section
            await wait(1.2)
            capture(name)
            if section == .ride { // the worlds further down, each with its map
                model.selectedRouteId = "ystad"
                scroll(to: 480)
                await wait(4)
                capture("01b-banor")
                scroll(to: 0)
                await wait(0.5)
                capture("01c-ystad")
                model.selectedRouteId = RouteLibrary.all[0].id
            }
        }

        // The FTP test, a few minutes into the climb
        model.settings.weather = .day
        model.settings.season = .summer
        model.startFTPTest(WorkoutLibrary.hillTest)
        if case .ride(let c) = model.screen {
            var waited = 0.0
            while !c.isLoaded && waited < 120 { await wait(0.5); waited += 0.5 }
            c.virtualFollowsTarget = true
            var steps = 0
            while steps < 20_000, (c.engine.testAverage == nil || c.engine.activeSegment.map { $0.progress < 0.15 } ?? true) {
                c.frame(dt: 0.1)
                steps += 1
                if c.engine.testAverage != nil, c.virtualPower < 250 { c.adjustVirtualPower(258 - c.virtualPower) }
            }
            await wait(6.0)
            capture("04b-ftp-test", scene: c)
            c.finish(save: false)
            await wait(0.8)
        }

        // Rides in each world
        model.settings.paceGroup = .tempo
        let tours: [(route: String, workout: String?, camera: CameraMode, untilClimb: Bool, weather: WeatherChoice, season: SeasonChoice)] = [
            ("skogsslingan", nil, .chase, false, .day, .summer),
            ("sjorundan", WorkoutLibrary.sweetSpot3x10.id, .close, false, .sunset, .autumn),
            ("fjallvagen", nil, .chase, true, .day, .winter),
            ("skargardsvagen", nil, .chase, false, .rain, .summer),
            ("grusvagen", nil, .chase, false, .evening, .spring),
            ("milrundan", nil, .chase, false, .fog, .autumn),
            ("skogsslingan", nil, .close, false, .rain, .winter),
            ("serpentinen", WorkoutLibrary.sweetSpot3x10.id, .chase, true, .day, .summer),
            ("langbacken", nil, .chase, true, .day, .summer),
            ("mastberget", nil, .chase, true, .evening, .winter),
            ("hogakusten", nil, .chase, true, .day, .summer),
            ("fabodvagen", nil, .chase, true, .day, .autumn),
            ("storsjoleden", nil, .chase, false, .day, .summer),
            ("gruvbyn", nil, .chase, true, .day, .summer),
            ("slottsrundan", nil, .chase, true, .evening, .summer),
            ("kalfjallsvagen", nil, .chase, true, .day, .autumn),
            ("raukkusten", nil, .chase, false, .day, .summer),
            ("djurgarden", nil, .chase, false, .day, .summer),
            ("osterlen", nil, .chase, false, .day, .summer),
            ("ystad", nil, .chase, false, .day, .summer),
            (ClimbCatalog.all.first { $0.name == "Högberget" }?.challengeRouteId ?? "hogakusten", nil, .chase, true, .day, .summer),
        ] + (gpxRouteId.map { [($0, nil, .chase, false, .day, .spring)] } ?? [])
        var lastController: RideController?
        // after a crash the run starts again at the world that follows (see ci.yml)
        let from = Int(ProcessInfo.processInfo.environment["BIKEINSIDE_SHOTS_FROM"] ?? "") ?? 0
        for (i, tour) in tours.enumerated() where i >= from {
            try? "\(i)".write(to: dir.appendingPathComponent("tour.txt"), atomically: true, encoding: .utf8)
            model.selectedRouteId = tour.route
            model.selectedWorkoutId = tour.workout
            model.settings.cameraMode = tour.camera
            model.settings.weather = tour.weather
            model.settings.season = tour.season
            // show off the display settings on one ride: big overlay, W/kg and distance to go
            if tour.route == "kalfjallsvagen" {
                model.settings.hud.calm = false
                model.settings.hud.size = .large
                model.settings.hud.bigNumber = .wattsPerKg
                model.settings.hud.left2 = .ascent
                model.settings.hud.showMiniMap = false
            } else {
                model.settings.hud = HUDLayout()
            }
            model.startRide()
            guard case .ride(let c) = model.screen else { continue }
            var waited = 0.0
            while !c.isLoaded && waited < 120 {
                await wait(0.5)
                waited += 0.5
            }
            log("world \(tour.route) loaded after \(waited) s · asked \(tour.weather.rawValue)/\(tour.season.rawValue) · settings \(model.settings.weather.rawValue)/\(model.settings.season.rawValue) · ride \(c.weather.rawValue)/\(c.season.rawValue)")
            c.virtualFollowsTarget = tour.workout != nil
            c.virtualPower = 245
            if i == 0 { c.autoPedal = true } // show the test-ride autotramp button in action
            // Fast-forward the simulation so riders spread out and we're somewhere interesting.
            let target = tour.untilClimb ? 1800.0 : 600.0
            var steps = 0
            while steps < 20_000 {
                c.frame(dt: 0.1)
                steps += 1
                if Double(steps) * 0.1 > 60, tour.untilClimb, c.engine.activeSegment?.segment.kind == .climb,
                   c.engine.activeSegment!.progress > (tour.route == "langbacken" ? 0.97 : 0.75) { break }
                if !tour.untilClimb, Double(steps) * 0.1 >= target { break }
                // stop just before the biggest group of sea stacks
                if tour.route == "raukkusten", c.engine.distance > c.engine.route.length * 0.32 { break }
            }
            // ERG on the flat and the watt lock on a climb
            if tour.route == "storsjoleden" { c.toggleErg(); c.adjustHold(5) }
            if tour.route == "slottsrundan" { c.togglePowerLock() }
            if tour.route == "milrundan" {
                c.startRace(distance: 5000)
                c.sendCheer(Cheer.presets[0])
            }
            await wait(2.5) // let real frames render and HUD/camera settle
            capture(String(format: "%02d", 5 + i) + "-cykla-\(tour.route)-\(tour.weather.rawValue)-\(tour.season.rawValue)", scene: c)
            if i == 0 {
                c.cameraMode = .side
                await wait(1.5)
                capture("08-cykla-sidovy", scene: c)
                c.cameraMode = .drone
                await wait(2.0)
                capture("09-cykla-dronare", scene: c)
                c.cameraMode = .close
                await wait(2.0)
                capture("09b-cykla-nara", scene: c)
                // a sprint out of the saddle, from the side and from behind
                c.autoPedalBurst = 1000
                c.cameraMode = .side
                await wait(3.0)
                capture("09c-spurt-sidovy", scene: c)
                c.cameraMode = .close
                await wait(0.8)
                capture("09d-spurt-nara", scene: c)
                c.autoPedalBurst = nil
                c.cameraMode = .chase
            }
            // road paint: roll up to the next segment start
            if i == 0 || tour.route == "langbacken" {
                var n = 0
                while n < 40_000, c.engine.route.segments.allSatisfy({
                    let left = $0.startDistance - c.engine.route.normalize(c.engine.distance)
                    return left < 22 || left > 26
                }) { c.frame(dt: 0.1); n += 1 }
                await wait(1.2)
                capture(String(format: "%02d", 5 + i) + "c-segmentstart-\(tour.route)", scene: c)
            }
            // what fans have painted (the rider's own name), and the Pedly balloons
            do {
                func roll(to at: Double) async {
                    var n = 0
                    while n < 40_000, !(18...22).contains(at - c.engine.speed * 4.5 - c.engine.route.normalize(c.engine.distance)) { c.frame(dt: 0.1); n += 1 }
                    await wait(4.5) // banners fade
                }
                let name = { (what: String) in String(format: "%02d", 5 + i) + what + "-\(tour.route)" }
                let writings = RoadPaint.writings(route: c.engine.route, rider: c.engine.config.rider.name)
                if i == 0 || tour.route == "langbacken", let mine = writings.first(where: { $0.text == "HEJA HANNES!" }) {
                    await roll(to: mine.distance)
                    capture(name("d-heja"), scene: c)
                }
                if i == 0 || tour.route == "langbacken", let at = c.world?.balloonSeenFrom {
                    await roll(to: at + 20)
                    capture(name("e-ballong"), scene: c)
                }
                // glowing words at night, under the northern lights
                if tour.route == "mastberget", let w = writings.first(where: { $0.distance > 300 }) {
                    await roll(to: w.distance)
                    capture(name("d-norrsken"), scene: c)
                }
                if tour.route == "milrundan", let at = c.world?.fairiesSeenFrom {
                    await roll(to: at)
                    capture(name("d-alvor"), scene: c)
                }
                if i == 0, let pole = c.world?.landmark(.maypole) {
                    await roll(to: pole.routeDistance - 15)
                    capture(name("f-midsommar"), scene: c)
                }
                if ["djurgarden", "osterlen", "ystad"].contains(tour.route) {
                    for (k, kind, before) in [("d-kvarnen", Landmark.Kind.smockMill, 90.0), ("e-glimmingehus", .glimmingehus, 220), ("f-kyrkan", .whiteChurch, 240), ("c-alesstenar", .stoneShip, 70), ("g-mariakyrkan", .brickChurch, 150),
                                              ("d-bron", .bridge, 45), ("e-nordiska", .nordiskaMuseet, 170), ("f-gronalund", .gronaLund, 260), ("g-kaknas", .kaknastornet, 420)] {
                        guard let l = c.world?.landmark(kind) else { continue }
                        await roll(to: l.routeDistance - before + 20)
                        capture(name(k), scene: c)
                    }
                }
                if tour.route == "fabodvagen", let horse = c.world?.landmark(.dalaHorse) {
                    await roll(to: horse.routeDistance - 15)
                    capture(name("d-dalahast"), scene: c)
                }
            }
            // the crowd at the top of Långbacken, and life on the lake, from the drone camera
            if tour.route == "langbacken" || tour.route == "sjorundan" || tour.route == "skogsslingan" && i == 0 {
                c.cameraMode = .drone
                await wait(6.0) // the sprint/summit banner fades first
                capture(String(format: "%02d", 5 + i) + "b-liv-\(tour.route)", scene: c)
                c.cameraMode = tour.camera
            }
            lastController = c
            if i < tours.count - 1 {
                c.finish(save: false)
                await wait(0.8)
            }
        }

        // Summary of the last ride (fast-forward a bit more so there's data)
        if let c = lastController {
            for _ in 0..<6000 { c.frame(dt: 0.1) }
            // a photo taken in the ride, as a rider would with P
            await wait(2.0)
            c.takePhoto()
            c.frame(dt: 0.1)
            await wait(2.5)
            let photos = RidePhotos.photos(startDate: c.startDate, routeName: c.engine.route.name)
            log("ride photos: \(photos.count) in \(c.photoFolder.path) · permission \(RidePhotos.hasPermission)")
            if let last = photos.last {
                try? FileManager.default.copyItem(at: last, to: dir.appendingPathComponent("10a-bild-under-turen.jpg"))
            }
            c.finish(save: true)
            await wait(1.5)
            capture("10-sammanfattning")
            if case .summary(let rec, _, _) = model.screen,
               let png = ShareImage.png(for: rec, route: model.route(id: rec.routeId)) {
                try? png.write(to: dir.appendingPathComponent("10b-delningsbild.png"))
            }
            model.closeSummary()
            await wait(1.2)
            capture("11-historik")
            model.startPlan(TrainingPlan.getStarted.id)
            model.section = .plan
            await wait(1.5)
            capture("12-plan-statistik")
            model.section = .profile
            await wait(1.5)
            let book = ImageRenderer(content: CollectionBook(progression: model.progression).frame(width: 900).padding(20).background(Color.black))
            book.scale = 2
            if let image = book.cgImage {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("14-samlarbok.png"))
            }
            model.section = .leaderboards
            await wait(3)
            capture("13-topplistor")
        }
        log("done")
        NSApp.terminate(nil)
    }

    /// A ~9 km loop with two climbs (synthetic GPX, like an exported Strava route).
    static func demoGPX() -> String {
        var s = "<?xml version=\"1.0\"?><gpx version=\"1.1\" creator=\"Pedly\"><trk><name>Min hemmarunda</name><trkseg>"
        let n = 900
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let a = t * 2 * .pi
            let lat = 59.33 + 0.012 * sin(a) + 0.003 * sin(3 * a)
            let lon = 18.06 + 0.024 * cos(a) + 0.004 * cos(5 * a)
            let ele = 30 + 45 * exp(-pow((t - 0.3) / 0.06, 2)) + 30 * exp(-pow((t - 0.72) / 0.05, 2))
            s += "<trkpt lat=\"\(lat)\" lon=\"\(lon)\"><ele>\(ele)</ele></trkpt>"
        }
        return s + "</trkseg></trk></gpx>"
    }

    /// Captures the window with the system tool (includes Metal content and
    /// materials) and, for rides, also an offscreen SceneKit render as fallback.
    /// Scrolls the page in the window (SwiftUI's scroll view is an NSScrollView underneath).
    private func scroll(to y: CGFloat) {
        func largest(_ v: NSView) -> NSScrollView? {
            let here = (v as? NSScrollView).map { [$0] } ?? []
            return (here + v.subviews.compactMap(largest)).max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        }
        guard let s = window?.contentView.flatMap(largest), let page = s.documentView else { return }
        page.scroll(NSPoint(x: 0, y: page.isFlipped ? y : page.frame.height - s.contentSize.height - y))
    }

    private func capture(_ name: String, scene controller: RideController? = nil) {
        guard let w = window else { log("no window for \(name)"); return }
        let out = dir.appendingPathComponent("\(name).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l\(w.windowNumber)", out.path]
        do {
            try p.run()
            p.waitUntilExit()
            log("captured \(name) status \(p.terminationStatus)")
        } catch {
            log("screencapture failed: \(error)")
        }
        // Fallback: whole content view drawn by AppKit.
        if let view = w.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: dir.appendingPathComponent("\(name)-appkit.png"))
            }
        }
    }
}
