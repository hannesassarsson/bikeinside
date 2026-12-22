import Foundation
import Testing
@testable import BikeinsideCore

@Suite struct RideCoachTests {
    /// Rides a route with a simple rider model and returns what the coach said (time, line).
    func ride(_ id: String, route given: Route? = nil, minutes: Double, workout: Workout? = nil, erg: Bool = false,
              cadence: @escaping (RideEngine) -> Double = { _ in 88 },
              power: @escaping (RideEngine) -> Double = { e in e.workoutStatus?.targetWatts ?? 200 },
              chattiness: RideCoach.Chattiness = .normal) -> [(Double, CoachLine)] {
        let route = given ?? RouteBuilder.build(RouteLibrary.blueprint(id: id)!)
        let mode: RideMode = workout.map { .workout($0) } ?? .freeRide
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(weightKg: 75, ftp: 250, maxHeartRate: 190), mode: mode,
                                         ergEnabled: erg, bots: BotProfile.group(wattsPerKg: 2.7, count: 4, seed: 7)))
        var coach = RideCoach(chattiness: chattiness)
        var out: [(Double, CoachLine)] = []
        var acc = 0.0
        while e.elapsed < minutes * 60 {
            let p = power(e)
            e.tick(dt: 0.25, inputs: RideInputs(power: p, cadence: cadence(e), heartRate: 140))
            acc += 0.25
            if acc >= 1 {
                acc = 0
                if let l = coach.update(engine: e) { out.append((e.elapsed, l)) }
            }
        }
        return out
    }

    @Test func talksAboutTheRideAtAHumanPace() {
        // grinding on climbs (cadence drops with grade), spinning on the flat now and then
        let lines = ride("serpentinen", minutes: 30, cadence: { e in e.grade > 0.03 ? 62 : 88 })
        for (t, l) in lines { print(String(format: "[coach] %5.0fs %@ %@", t, l.topic.rawValue, l.text)) }
        #expect(lines.first?.1.topic == .welcome)
        #expect(lines.contains { $0.1.topic == .climbAhead })
        #expect(lines.contains { $0.1.topic == .climbCadence })
        #expect(lines.contains { $0.1.topic == .drink })
        // never two remarks within 5 s, and ordinary ones respect the quiet gap
        for (a, b) in zip(lines, lines.dropFirst()) {
            #expect(b.0 - a.0 >= 5)
            if !b.1.urgent { #expect(b.0 - a.0 >= 22 - 1e-9) }
            #expect(a.1.text != b.1.text || a.1.topic == .climbCadence)
        }
        // roughly one remark a minute or two, not a torrent
        #expect(lines.count > 8 && lines.count < 60)
    }

    @Test func coachesAClimbRiddenOnItsOwn() throws {
        let r = try #require(RouteLibrary.climbChallenge(id: "backe-mastberget-climb-0"))
        let lines = ride("", route: r, minutes: 32, power: { _ in 230 })
        for (t, l) in lines { print(String(format: "[climb] %5.0fs %@ %@", t, l.topic.rawValue, l.text)) }
        #expect(lines.first?.1.topic == .welcome)
        #expect(lines.first?.1.text.contains("Mastbacken") == true)
        #expect(lines.contains { $0.1.topic == .climbAhead && $0.1.text.contains("HC-backe") })
        #expect(lines.contains { $0.1.topic == .climbPacing && $0.1.text.contains("220 watt") })
        #expect(lines.contains { $0.1.topic == .climbSteep })
        #expect(lines.contains { $0.1.topic == .climbTop })
        // no "halfway round the loop" talk on a climb ride
        #expect(!lines.contains { $0.1.topic == .halfway })
    }

    @Test func climbIsAnnouncedBeforeItStarts() {
        let route = RouteBuilder.build(RouteLibrary.serpentinen)
        let climb = route.segments.first { $0.kind == .climb }!
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(weightKg: 75, ftp: 250), ergEnabled: false))
        var coach = RideCoach(chattiness: .calm)
        var announcedAt: Double?
        while e.distance < climb.startDistance + 50 {
            e.tick(dt: 0.5, inputs: RideInputs(power: 220, cadence: 90))
            if let l = coach.update(engine: e), l.topic == .climbAhead { announcedAt = e.distance; print("[coach] \(l.text)") }
        }
        let at = try! #require(announcedAt)
        #expect(at < climb.startDistance && at > climb.startDistance - 400)
    }

    @Test func workoutCoachingWithoutErg() {
        // a rider who sags below target in the intervals
        let lines = ride("sjorundan", minutes: 25, workout: WorkoutLibrary.sweetSpot3x10, erg: false,
                         power: { e in (e.workoutStatus?.targetWatts ?? 150) * (e.workoutStatus?.workout.steps[e.workoutStatus?.stepIndex ?? 0].kind == .work ? 0.85 : 1) })
        for (t, l) in lines { print(String(format: "[coach-w] %5.0fs %@ %@", t, l.topic.rawValue, l.text)) }
        #expect(lines.first?.1.text.contains("Dagens pass") == true)
        #expect(lines.contains { $0.1.topic == .underTarget })
        #expect(lines.contains { $0.1.topic == .intervalHalf })
    }

    @Test func staysQuietWhenPaused() {
        let route = RouteBuilder.build(RouteLibrary.skogsslingan)
        let e = RideEngine(config: .init(route: route, rider: .default))
        var coach = RideCoach()
        for _ in 0..<40 { e.tick(dt: 0.5, inputs: RideInputs(power: 200, cadence: 90)) }
        e.isPaused = true
        #expect(coach.update(engine: e) == nil)
    }
}
