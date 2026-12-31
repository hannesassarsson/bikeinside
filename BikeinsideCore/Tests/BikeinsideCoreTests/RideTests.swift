import Foundation
import Testing
@testable import BikeinsideCore

@Suite struct WorkoutTests {
    @Test func libraryIsSane() {
        #expect(Set(WorkoutLibrary.all.map(\.id)).count == WorkoutLibrary.all.count, "unique ids")
        for w in WorkoutLibrary.all {
            #expect(w.duration > 10 * 60, "\(w.name) too short")
            #expect(w.steps.allSatisfy { $0.duration > 0 })
            let tss = w.estimatedTSS(ftp: 250)
            #expect(tss > 10 && tss < 200, "\(w.name) TSS \(tss)")
        }
    }

    @Test func positionAndTargets() throws {
        let w = WorkoutLibrary.sweetSpot3x10
        #expect(w.position(at: 0)?.index == 0)
        // warm-up ramps 45 % → 70 %
        #expect(abs((w.targetWatts(at: 0, ftp: 200) ?? 0) - 90) < 0.01)
        #expect(abs((w.targetWatts(at: 300, ftp: 200) ?? 0) - 115) < 0.01)
        #expect(w.position(at: w.duration) == nil)
        #expect(w.targetWatts(at: w.duration + 1, ftp: 200) == nil)
        let idx = try #require(w.steps.firstIndex { $0.label.hasPrefix("Sweet spot 1") })
        #expect(w.position(at: w.startTime(ofStep: idx) + 1)?.index == idx)
    }

    @Test func freeStepsHaveNoTarget() throws {
        let w = WorkoutLibrary.twentyMinuteTest
        let idx = try #require(w.steps.firstIndex { $0.isFree })
        #expect(w.targetWatts(at: w.startTime(ofStep: idx) + 5, ftp: 250) == nil)
    }

    @Test func steadyTSSMatchesDefinition() {
        let w = Workout(id: "t", name: "t", summary: "", category: .custom,
                        steps: [WorkoutStep(kind: .work, duration: 3600, start: .ftp(1.0), label: "")])
        #expect(abs(w.estimatedTSS(ftp: 250) - 100) < 1e-9)
    }

    @Test func parsesMrcAndErg() throws {
        let mrc = """
        [COURSE HEADER]
        VERSION = 2
        UNITS = ENGLISH
        DESCRIPTION = Mitt pass
        MINUTES PERCENT
        [END COURSE HEADER]
        [COURSE DATA]
        0.00\t50
        10.00\t75
        10.00\t100
        15.00\t100
        [END COURSE DATA]
        """
        let w = try WorkoutFileParser.parse(text: mrc, fallbackName: "x")
        #expect(w.name == "Mitt pass")
        #expect(w.steps.count == 2)
        #expect(w.duration == 15 * 60)
        #expect(w.steps[0].kind == .ramp && w.steps[0].end == .ftp(0.75))
        #expect(w.steps[1].start == .ftp(1.0))
        // stable id across parses
        #expect(try WorkoutFileParser.parse(text: mrc, fallbackName: "x").id == w.id)

        let erg = "[COURSE HEADER]\nMINUTES WATTS\n[END COURSE HEADER]\n[COURSE DATA]\n0 150\n5 150\n5 250\n6 250\n[END COURSE DATA]"
        let e = try WorkoutFileParser.parse(text: erg, fallbackName: "Fil")
        #expect(e.name == "Fil" && e.steps.count == 2 && e.steps[1].start == .watts(250))
        #expect(throws: WorkoutFileParser.ParseError.self) { try WorkoutFileParser.parse(text: "nonsense", fallbackName: "x") }
    }
}

@Suite struct StatsTests {
    func samples(_ powers: [Int]) -> [RideSample] {
        powers.enumerated().map { i, p in
            RideSample(t: i, power: p, heartRate: 140, cadence: p > 0 ? 90 : 0, speed: 10, distance: Double(i) * 10, elevation: 0, grade: 0)
        }
    }

    @Test func steadyRideStats() {
        let s = RideStats.compute(samples: samples(Array(repeating: 200, count: 3600)), ftp: 200)
        #expect(abs(s.normalizedPower - 200) < 1e-6)
        #expect(abs(s.intensityFactor - 1) < 1e-9)
        #expect(abs(s.tss - 100) < 0.1)
        #expect(abs(s.kilojoules - 720) < 1e-6)
        #expect(s.averageHeartRate == 140 && s.averageCadence == 90)
        #expect(s.timeInZones[3] == 3600)
        #expect(s.bestEfforts.map(\.seconds) == [5, 60, 300, 1200])
    }

    @Test func normalizedPowerPunishesVariability() {
        let variable = (0..<3600).map { ($0 / 30) % 2 == 0 ? 300 : 100 }
        let s = RideStats.compute(samples: samples(variable), ftp: 250)
        #expect(abs(s.averagePower - 200) < 1)
        #expect(s.normalizedPower > 220)
    }

    @Test func ftpEstimates() {
        // ramp: best minute 400 W → 300 W
        let ramp = Array(repeating: 150, count: 600) + Array(repeating: 400, count: 60) + Array(repeating: 100, count: 60)
        #expect(RideStats.ftpEstimate(test: .ramp, samples: samples(ramp)) == 300)
        let twenty = Array(repeating: 100, count: 300) + Array(repeating: 260, count: 1200)
        #expect(RideStats.ftpEstimate(test: .twentyMinute, samples: samples(twenty)) == 247)
    }
}

@Suite struct EngineTests {
    let route = RouteBuilder.build(RouteLibrary.sjorundan)

    @Test func rideAlongRecordsOneSamplePerSecond() {
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(weightKg: 75, ftp: 250)))
        for _ in 0..<(60 * 60) { e.tick(dt: 1.0 / 60, inputs: RideInputs(power: 200, cadence: 90, heartRate: 130)) }
        #expect(e.samples.count == 60 || e.samples.count == 61)
        #expect(e.distance > 300 && e.distance < 700)
        #expect(e.speed > 6)
        #expect(abs(e.power3s - 200) < 1e-6)
        #expect(e.trainerTarget != .none)
        let rec = e.finish(startDate: Date(timeIntervalSince1970: 1_700_000_000))
        #expect(rec.stats.duration == e.samples.count)
        #expect(abs(rec.stats.averagePower - 200) < 5)
    }

    @Test func autoPauseStopsTheClock() {
        let e = RideEngine(config: .init(route: route, rider: .default))
        for _ in 0..<600 { e.tick(dt: 0.1, inputs: RideInputs(power: 0)) }
        #expect(e.isAutoPaused)
        #expect(e.timerTime < 3.5)
        #expect(e.samples.count <= 4)
        e.isPaused = true
        e.tick(dt: 0.1, inputs: RideInputs(power: 300))
        #expect(e.distance == 0, "manual pause freezes everything")
    }

    @Test func ergTargetsFollowWorkoutAndIntensity() {
        let w = WorkoutLibrary.vo2max5x3
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(ftp: 200), mode: .workout(w), ergProtection: false))
        e.tick(dt: 0.1, inputs: RideInputs(power: 150))
        #expect(e.trainerTarget == .erg(watts: 90)) // 45 % of 200
        e.workoutIntensity = 1.1
        #expect(e.trainerTarget == .erg(watts: 99))
        e.setErgEnabled(false)
        if case .simulation = e.trainerTarget {} else { Issue.record("expected simulation when ERG off") }
        e.setErgEnabled(true)
        e.skipWorkoutStep()
        e.tick(dt: 0.1, inputs: RideInputs(power: 150))
        #expect(e.workoutStatus?.stepIndex == 1)
        let events = e.drainEvents()
        #expect(events.contains { if case .workoutStep(1, _) = $0 { return true }; return false })
    }

    @Test func currentStepAdjustmentOnlyAffectsThatStep() {
        let w = WorkoutLibrary.vo2max5x3
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(ftp: 200), mode: .workout(w), ergProtection: false))
        e.tick(dt: 0.1, inputs: RideInputs(power: 150))
        e.adjustCurrentStep(byWatts: 10)
        e.adjustCurrentStep(byWatts: 5)
        #expect(e.trainerTarget == .erg(watts: 105))
        #expect(e.workoutStatus?.stepAdjustment == 15)
        #expect(e.workoutStatus?.nextTargetWatts != nil)
        e.skipWorkoutStep()
        e.tick(dt: 0.1, inputs: RideInputs(power: 150))
        #expect(e.workoutStatus?.stepAdjustment == 0)
    }

    @Test func intervalResultsAreRecorded() {
        let w = WorkoutLibrary.vo2max5x3
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(ftp: 200), mode: .workout(w), autoPause: false, ergProtection: false))
        for _ in 0..<4000 { e.tick(dt: 0.5, inputs: RideInputs(power: 150, heartRate: 140)) }
        let r = e.finish(startDate: Date())
        let iv = try! #require(r.intervals)
        #expect(iv.count >= 2)
        #expect(abs(iv[0].averagePower - 150) < 1)
        #expect(iv[0].targetWatts > 0 && iv[0].averageHeartRate == 140)
        let data = try! JSONEncoder().encode(r)
        let back = try! JSONDecoder().decode(RideRecord.self, from: data)
        #expect(back.intervals == r.intervals)
    }

    @Test func trainerDifficultyScalesGradeOnly() {
        let hilly = RouteBuilder.build(RouteLibrary.fjallvagen)
        let climb = hilly.segments.first { $0.kind == .climb }!
        let e = RideEngine(config: .init(route: hilly, rider: .default, trainerDifficulty: 0.5))
        // ride to the middle of the climb
        while e.distance < (climb.startDistance + climb.endDistance) / 2 {
            e.tick(dt: 0.25, inputs: RideInputs(power: 400))
        }
        guard case .simulation(let g, _, _) = e.trainerTarget else { Issue.record("no sim"); return }
        #expect(abs(g - e.grade * 50) < 1e-9)
        #expect(e.grade > 0.03)
    }

    @Test func segmentsLapsAndPersonalBests() {
        let short = RouteBuilder.build(RouteLibrary.skogsslingan)
        let e = RideEngine(config: .init(route: short, rider: RiderProfile(weightKg: 70, ftp: 300), personalBests: [:]))
        var events: [RideEvent] = []
        var guardCount = 0
        while e.lapCount < 1 && guardCount < 200_000 {
            e.tick(dt: 0.25, inputs: RideInputs(power: 300))
            events += e.drainEvents()
            guardCount += 1
        }
        #expect(e.lapCount == 1)
        let finished = events.compactMap { if case .segmentFinished(let r) = $0 { return r }; return nil }
        #expect(finished.count == short.segments.count)
        #expect(finished.allSatisfy { $0.isPersonalBest && $0.seconds > 10 && abs($0.averagePower - 300) < 1 })
        #expect(events.contains { if case .lapCompleted(1, _) = $0 { return true }; return false })
        #expect(events.contains(.kilometer(1)))
        // second lap slower → no PR
        let pbs = e.personalBests
        let e2 = RideEngine(config: .init(route: short, rider: RiderProfile(weightKg: 70, ftp: 300), personalBests: pbs))
        var ev2: [RideEvent] = []
        while e2.lapCount < 1 { e2.tick(dt: 0.25, inputs: RideInputs(power: 200)); ev2 += e2.drainEvents() }
        let f2 = ev2.compactMap { if case .segmentFinished(let r) = $0 { return r }; return nil }
        #expect(f2.allSatisfy { !$0.isPersonalBest })
    }

    @Test func botsRideAndDraftHelps() {
        let bots = BotProfile.group(wattsPerKg: 3.0, count: 6, seed: 1)
        #expect(Set(bots.map(\.name)).count == 6, "bot names are unique")
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(weightKg: 75), bots: bots))
        for _ in 0..<(120 * 10) { e.tick(dt: 0.1, inputs: RideInputs(power: 225)) }
        #expect(e.bots.allSatisfy { $0.distance > 500 && $0.speed > 7 })
        #expect(e.bots.allSatisfy { abs($0.lateral) <= 2.8 })
        let board = e.leaderboard()
        #expect(board.count == 7 && board.filter(\.isPlayer).count == 1)
        #expect(zip(board, board.dropFirst()).allSatisfy { $0.gapMeters >= $1.gapMeters })
    }

    @Test func rampTestProducesFTPEstimate() {
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(ftp: 200), mode: .workout(WorkoutLibrary.rampTest)))
        // follow the ERG target perfectly for 15 minutes
        for _ in 0..<(15 * 60 * 4) {
            let target: Double
            if case .erg(let w) = e.trainerTarget { target = Double(w) } else { target = 100 }
            e.tick(dt: 0.25, inputs: RideInputs(power: target))
        }
        let rec = e.finish(startDate: Date())
        // after 15 min: warmup 5 + 10 steps → last full minute at 300 W → 225
        #expect(rec.ftpEstimate.map { abs($0 - 225) <= 15 } == true, "\(String(describing: rec.ftpEstimate))")
    }
}

@Suite struct FITTests {
    @Test func crcMatchesReference() {
        // CRC-16/ARC check value
        #expect(FITEncoder.crc16(Array("123456789".utf8)) == 0xBB3D)
    }

    @Test func encodesValidFile() throws {
        let route = RouteBuilder.build(RouteLibrary.skogsslingan)
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(ftp: 250)))
        for _ in 0..<(300 * 4) { e.tick(dt: 0.25, inputs: RideInputs(power: 220, cadence: 88, heartRate: 142)) }
        let rec = e.finish(startDate: Date(timeIntervalSince1970: 1_750_000_000))
        let data = FITEncoder.encode(rec)
        let bytes = [UInt8](data)

        // header
        #expect(bytes[0] == 14)
        #expect(Array(bytes[8..<12]) == Array(".FIT".utf8))
        let dataSize = Int(bytes[4]) | Int(bytes[5]) << 8 | Int(bytes[6]) << 16 | Int(bytes[7]) << 24
        #expect(dataSize == bytes.count - 14 - 2)
        #expect(FITEncoder.crc16(Array(bytes[0..<12])) == UInt16(bytes[12]) | UInt16(bytes[13]) << 8)
        // whole-file CRC including trailing CRC bytes is zero
        #expect(FITEncoder.crc16(bytes) == 0)

        // decode records with a minimal reader
        let decoded = try MiniFITReader.decode(bytes)
        let records = decoded.filter { $0.global == 20 }
        #expect(records.count == rec.samples.count)
        let first = try #require(records.first)
        #expect(first.fields[7] == 220) // power
        #expect(first.fields[3] == 142) // hr
        #expect(first.fields[4] == 88)  // cadence
        #expect(first.fields[253] == UInt64(FITEncoder.fitTimestamp(rec.startDate)))
        let session = try #require(decoded.first { $0.global == 18 })
        #expect(session.fields[5] == 2 && session.fields[6] == 58)
        #expect(session.fields[20] == UInt64(rec.stats.averagePower.rounded()))
        #expect(decoded.first?.global == 0, "file_id first")
        #expect(decoded.last?.global == 34, "activity last")
    }
}

/// Independent, minimal FIT reader used only to verify the encoder.
enum MiniFITReader {
    struct Msg {
        var global: UInt16
        var fields: [UInt8: UInt64]
    }
    struct Err: Error {}

    static func decode(_ b: [UInt8]) throws -> [Msg] {
        let headerSize = Int(b[0])
        let end = b.count - 2
        var i = headerSize
        var defs: [UInt8: (UInt16, [(UInt8, Int)])] = [:]
        var out: [Msg] = []
        while i < end {
            let h = b[i]; i += 1
            guard h & 0x80 == 0 else { throw Err() } // no compressed timestamps
            let local = h & 0x0F
            if h & 0x40 != 0 {
                i += 1 // reserved
                guard b[i] == 0 else { throw Err() }
                i += 1
                let global = UInt16(b[i]) | UInt16(b[i + 1]) << 8; i += 2
                let n = Int(b[i]); i += 1
                var fields: [(UInt8, Int)] = []
                for _ in 0..<n { fields.append((b[i], Int(b[i + 1]))); i += 3 }
                defs[local] = (global, fields)
            } else {
                guard let (global, fields) = defs[local] else { throw Err() }
                var values: [UInt8: UInt64] = [:]
                for (num, size) in fields {
                    var v: UInt64 = 0
                    for k in 0..<size { v |= UInt64(b[i + k]) << (8 * UInt64(k)) }
                    values[num] = v
                    i += size
                }
                out.append(Msg(global: global, fields: values))
            }
        }
        guard i == end else { throw Err() }
        return out
    }
}

@Suite struct RideFTPTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func ride(daysAgo: Double, minutes: Int, watts: Int, five: Int? = nil, simulated: Bool? = false, test: Double? = nil) -> RideRecord {
        var p = (0..<minutes * 60).map { watts + ($0 % 2 == 0 ? 6 : -6) }
        if let five { for i in 300..<600 { p[i] = five } }
        p[10] += 90
        let s = p.enumerated().map { RideSample(t: $0.offset, power: $0.element, heartRate: nil, cadence: 90, speed: 8, distance: Double($0.offset) * 8, elevation: 0, grade: 0) }
        var r = RideRecord(startDate: now.addingTimeInterval(-daysAgo * 86_400), routeId: "x", routeName: "x", workoutName: nil, riderWeightKg: 75, ftp: 200,
                           elapsedSeconds: p.count, stats: .compute(samples: s, ftp: 200), segments: [], ftpEstimate: test, samples: [])
        r.simulatedPower = simulated
        return r
    }

    @Test func needsAFewRealRides() throws {
        let rides = [ride(daysAgo: 1, minutes: 40, watts: 220), ride(daysAgo: 3, minutes: 30, watts: 180)]
        #expect(FTPEstimator.estimate(from: rides, now: now) == nil)
        #expect(FTPEstimator.estimate(from: rides + [ride(daysAgo: 4, minutes: 10, watts: 300)], now: now) == nil, "too short to count")
        #expect(FTPEstimator.estimate(from: rides + [ride(daysAgo: 4, minutes: 40, watts: 300, simulated: true)], now: now) == nil)
        #expect(FTPEstimator.estimate(from: rides + [ride(daysAgo: 90, minutes: 40, watts: 300)], now: now) == nil, "too old")
        let e = try #require(FTPEstimator.estimate(from: rides + [ride(daysAgo: 5, minutes: 30, watts: 150)], now: now))
        #expect(abs(e.ftp - 209) <= 1 && e.source == .twentyMinutes)
        #expect(FTPEstimator.estimate(from: [ride(daysAgo: 1, minutes: 45, watts: 150, test: 240)], now: now)?.source == .test, "a test counts at once")
    }

    @Test func shortHardEffortsAndLongRidesCount() {
        #expect(FTPEstimator.evidence(in: ride(daysAgo: 1, minutes: 30, watts: 150, five: 300))?.source == .fiveMinutes)
        #expect(FTPEstimator.evidence(in: ride(daysAgo: 1, minutes: 70, watts: 200))?.source == .wholeRide)
        #expect(FTPEstimator.evidence(in: ride(daysAgo: 1, minutes: 30, watts: 900)) == nil, "a broken sensor is not a new FTP")
    }

    @Test func raisesOnlyOnNewProofAndNeverLowers() {
        let rides = [ride(daysAgo: 1, minutes: 40, watts: 230), ride(daysAgo: 3, minutes: 30, watts: 180), ride(daysAgo: 6, minutes: 30, watts: 160)]
        #expect(FTPEstimator.raise(current: 200, rides: rides, since: nil, now: now)?.ftp ?? 0 > 215)
        #expect(FTPEstimator.raise(current: 260, rides: rides, since: nil, now: now) == nil)
        #expect(FTPEstimator.raise(current: 200, rides: rides, since: now.addingTimeInterval(-43_200), now: now) == nil, "you set it after those rides")
    }

    @Test func olderKeyboardRidesAreRecognised() {
        var r = ride(daysAgo: 1, minutes: 30, watts: 200, simulated: nil)
        #expect(!FTPEstimator.isSimulated(r))
        r.stats = .compute(samples: (0..<1800).map { RideSample(t: $0, power: 245, heartRate: nil, cadence: 86, speed: 8, distance: Double($0), elevation: 0, grade: 0) }, ftp: 200)
        #expect(FTPEstimator.isSimulated(r))
    }

    @Test func zonesCoverEveryWattOnce() {
        for ftp in [137.0, 200, 251] {
            for w in 0...500 {
                let z = PowerZone.zone(power: Double(w), ftp: ftp), b = z.watts(ftp: ftp)
                #expect(w >= b.from && w <= b.to ?? .max)
            }
        }
        #expect(PowerZone.barPosition(power: 0, ftp: 200) == 0 && PowerZone.barPosition(power: 900, ftp: 200) == 1)
        #expect(PowerZone.barPosition(power: 210, ftp: 200) < PowerZone.barPosition(power: 214, ftp: 200))
    }

    @Test func testRoadIsEvenAndLongEnough() throws {
        let r = RouteBuilder.build(RouteLibrary.testbacken)
        let c = try #require(r.segments.first { $0.kind == .climb })
        #expect(c.name == "Testbacken" && (5_000...7_000).contains(c.startDistance) && c.length > 9_000)
        for d in stride(from: 0.0, to: c.startDistance - 150, by: 20) { #expect(abs(r.sample(at: d).grade) < 0.01) }
        for d in stride(from: c.startDistance + 200, to: c.endDistance - 200, by: 20) { #expect(abs(r.sample(at: d).grade - 0.05) < 0.006, "\(d)") }
        // a very strong, light rider is still climbing after 20 minutes
        #expect(ClimbCatalog.climbs(in: r)[0].estimatedSeconds(rider: RiderProfile(weightKg: 70, ftp: 420), power: 430) > 1200)
    }

    @Test(arguments: [130.0, 220, 380])
    func hillTestStartsAtTheFoot(ftp: Double) throws {
        let r = RouteBuilder.build(RouteLibrary.testbacken)
        let foot = try #require(r.segments.first { $0.kind == .climb }).startDistance
        let e = RideEngine(config: .init(route: r, rider: RiderProfile(ftp: ftp), mode: .workout(WorkoutLibrary.hillTest)))
        var startedAt: Double?, finishedAt: Double?, t = 0.0
        while t < 4000, e.workoutStatus?.isFinished == false {
            let free = e.workoutStatus?.stepIndex.map { WorkoutLibrary.hillTest.steps[$0].isFree } == true
            if free, startedAt == nil { startedAt = e.distance; #expect(t > 420, "time to warm up: \(t)") }
            if !free, startedAt != nil, finishedAt == nil { finishedAt = e.distance }
            if startedAt == nil, t > 100 { e.skipWorkoutStep() ; if e.workoutStatus?.stepIndex.map({ WorkoutLibrary.hillTest.steps[$0].isFree }) == true { #expect(e.distance >= foot) } }
            let p: Double = if case .erg(let w) = e.trainerTarget { Double(w) } else { ftp * 1.05 }
            e.tick(dt: 0.25, inputs: RideInputs(power: p, cadence: 90))
            t += 0.25
        }
        #expect(abs((startedAt ?? 0) - foot) < 15)
        #expect((finishedAt ?? .infinity) < foot + r.segments.first { $0.kind == .climb }!.length, "still climbing at the end")
        #expect(abs((e.finish(startDate: now).ftpEstimate ?? 0) - ftp) <= 2)
    }

    @Test func stoppingATestEarlyGivesNoFTP() {
        let r = RouteBuilder.build(RouteLibrary.sjorundan)
        let e = RideEngine(config: .init(route: r, rider: RiderProfile(ftp: 200), mode: .workout(WorkoutLibrary.twentyMinuteTest)))
        for _ in 0..<(40 * 60 * 4) { e.tick(dt: 0.25, inputs: RideInputs(power: 210, cadence: 90)) }
        #expect(e.testAverage != nil && e.finish(startDate: now).ftpEstimate == nil)
    }
}

@Suite struct HoldPowerTests {
    let route = RouteBuilder.build(RouteLibrary.sjorundan)

    func erg(_ e: RideEngine) -> Int? { if case .erg(let w) = e.trainerTarget { return w } else { return nil } }
    func ride(_ e: RideEngine, seconds: Double, power: Double, cadence: Double = 90) {
        for _ in 0..<Int(seconds * 10) { e.tick(dt: 0.1, inputs: RideInputs(power: power, cadence: cadence)) }
    }

    @Test func holdsPowerInFreeRideUntilReleased() {
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(ftp: 250)))
        ride(e, seconds: 30, power: 180)
        #expect(erg(e) == nil)
        #expect(e.setHold(180))
        #expect(erg(e) == 180, "locking the current power changes nothing under your feet")
        e.setHold(240)
        #expect(erg(e) == 180)
        ride(e, seconds: 1, power: 185)
        #expect((181...239).contains(erg(e) ?? 0), "ramps up")
        ride(e, seconds: 5, power: 235)
        #expect(erg(e) == 240 && e.ergActive)
        ride(e, seconds: 4, power: 200, cadence: 45)
        #expect(erg(e) == 168 && e.ergAdjustment == .lowCadence)
        ride(e, seconds: 8, power: 200, cadence: 90)
        #expect(erg(e) == 240)
        e.setHold(5000)
        #expect(e.holdWatts == RideEngine.holdRange.upperBound)
        e.setHold(nil)
        ride(e, seconds: 0.2, power: 200)
        #expect(erg(e) == nil && !e.ergActive && e.ergCommand == nil)
    }

    @Test func workoutTargetsWinOverAHold() {
        let w = Workout(id: "t", name: "t", summary: "", category: .custom, steps: [
            WorkoutStep(kind: .free, duration: 60, start: .ftp(1), label: "fritt"),
            WorkoutStep(kind: .work, duration: 60, start: .watts(200), label: "x"),
        ])
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(ftp: 200), mode: .workout(w)))
        ride(e, seconds: 10, power: 150)
        #expect(e.setHold(150), "free steps can be held")
        #expect(erg(e) == 150)
        ride(e, seconds: 65, power: 150)
        #expect(e.holdWatts == nil && erg(e) == 200)
        #expect(!e.setHold(120))
    }
}

@Suite struct HillAheadTests {
    @Test(arguments: RouteLibrary.withTestRoad.map(\.id))
    func showsClimbsBeforeTheyStartAndHidesOnTheFlat(id: String) throws {
        let route = RouteBuilder.build(try #require(RouteLibrary.blueprint(id: id)))
        var shown = 0, total = 0, showing = false
        for d in stride(from: 0.0, to: route.length, by: 25) {
            let h = route.hillAhead(from: d, showing: showing)
            showing = h != nil
            if let h {
                shown += 1
                #expect(h.length > 0 && h.distance >= 0 && h.distance <= 400)
                if h.distance > 0 { #expect(h.grade > 0.01) }
            }
            total += 1
        }
        #expect(shown > 0 && shown < total, "\(id): \(shown)/\(total)")
        for c in route.segments where c.kind == .climb {
            #expect(route.hillAhead(from: c.startDistance + c.length * 0.3) != nil, "\(id) \(c.name)")
        }
    }
}

@Suite struct ErgProtectionTests {
    let route = RouteBuilder.build(RouteLibrary.sjorundan)

    func engine(_ steps: [WorkoutStep], protection: Bool = true) -> RideEngine {
        let w = Workout(id: "t", name: "t", summary: "", category: .custom, steps: steps)
        return RideEngine(config: .init(route: route, rider: RiderProfile(ftp: 200), mode: .workout(w), ergProtection: protection))
    }

    func ergWatts(_ e: RideEngine) -> Int? {
        if case .erg(let w) = e.trainerTarget { return w }
        return nil
    }

    @Test func softStartRampsToTarget() {
        let e = engine([WorkoutStep(kind: .work, duration: 600, start: .watts(200), label: "x")])
        e.tick(dt: 0.1, inputs: RideInputs(power: 150, cadence: 90))
        #expect((ergWatts(e) ?? 0) < 120, "starts around half")
        #expect(e.ergAdjustment == .softStart)
        for _ in 0..<250 { e.tick(dt: 0.1, inputs: RideInputs(power: 150, cadence: 90)) }
        #expect(ergWatts(e) == 200)
        #expect(e.ergAdjustment == .none)
    }

    @Test func stepUpIsRampedStepDownIsInstant() {
        let e = engine([
            WorkoutStep(kind: .work, duration: 60, start: .watts(150), label: "a"),
            WorkoutStep(kind: .work, duration: 60, start: .watts(300), label: "b"),
            WorkoutStep(kind: .work, duration: 60, start: .watts(100), label: "c"),
        ])
        for _ in 0..<605 { e.tick(dt: 0.1, inputs: RideInputs(power: 150, cadence: 90)) }
        let justAfter = ergWatts(e) ?? 0
        #expect(justAfter > 150 && justAfter < 300, "ramping, got \(justAfter)")
        for _ in 0..<50 { e.tick(dt: 0.1, inputs: RideInputs(power: 250, cadence: 90)) }
        #expect(ergWatts(e) == 300)
        for _ in 0..<560 { e.tick(dt: 0.1, inputs: RideInputs(power: 300, cadence: 90)) }
        #expect(ergWatts(e) == 100, "drop applied immediately")
    }

    @Test func lowCadenceBacksOffUntilSpinningAgain() {
        let e = engine([WorkoutStep(kind: .work, duration: 600, start: .watts(200), label: "x")])
        for _ in 0..<300 { e.tick(dt: 0.1, inputs: RideInputs(power: 200, cadence: 90)) }
        #expect(ergWatts(e) == 200)
        for _ in 0..<30 { e.tick(dt: 0.1, inputs: RideInputs(power: 200, cadence: 45)) }
        #expect(ergWatts(e) == 140)
        #expect(e.ergAdjustment == .lowCadence)
        for _ in 0..<10 { e.tick(dt: 0.1, inputs: RideInputs(power: 140, cadence: 60)) }
        #expect(ergWatts(e) == 140, "still protecting between 55 and 70 rpm")
        for _ in 0..<60 { e.tick(dt: 0.1, inputs: RideInputs(power: 140, cadence: 85)) }
        #expect(ergWatts(e) == 200)
    }

    @Test func protectionCanBeDisabled() {
        let e = engine([WorkoutStep(kind: .work, duration: 600, start: .watts(200), label: "x")], protection: false)
        e.tick(dt: 0.1, inputs: RideInputs(power: 150, cadence: 40))
        #expect(ergWatts(e) == 200)
    }

    @Test func powerSmoothingWindow() {
        let e = RideEngine(config: .init(route: route, rider: .default, powerSmoothing: 1))
        for _ in 0..<50 { e.tick(dt: 0.1, inputs: RideInputs(power: 100)) }
        for _ in 0..<10 { e.tick(dt: 0.1, inputs: RideInputs(power: 300)) }
        #expect(abs(e.power3s - 300) < 25, "1 s window follows quickly")
        e.setPowerSmoothing(5)
        #expect(e.power3s < 200)
    }

    @Test func gravelIsSlowerAndFeelsHeavier() {
        let gravel = RouteBuilder.build(RouteLibrary.grusvagen)
        #expect(gravel.surface == .gravel)
        let g = RideEngine(config: .init(route: gravel, rider: .default))
        let a = RideEngine(config: .init(route: route, rider: .default))
        for _ in 0..<600 {
            g.tick(dt: 0.1, inputs: RideInputs(power: 200))
            a.tick(dt: 0.1, inputs: RideInputs(power: 200))
        }
        if case .simulation(_, let crr, _) = g.trainerTarget { #expect(crr > 0.008) } else { Issue.record("sim") }
        let flatGravel = CyclingPhysics.steadyStateSpeed(power: 200, grade: 0, params: PhysicsParameters(rider: .default, crr: 0.0085))
        let flatAsphalt = CyclingPhysics.steadyStateSpeed(power: 200, grade: 0, params: PhysicsParameters(rider: .default, crr: 0.004))
        #expect(flatGravel < flatAsphalt - 0.4)
    }
}

@Suite struct VirtualGearTests {
    @Test func gearsShiftTrainerGradeWithinBounds() {
        let route = RouteBuilder.build(RouteLibrary.sjorundan)
        let e = RideEngine(config: .init(route: route, rider: .default, trainerDifficulty: 0))
        e.tick(dt: 0.1, inputs: RideInputs(power: 150))
        func simGrade() -> Double { if case .simulation(let g, _, _) = e.trainerTarget { return g }; return .nan }
        #expect(abs(simGrade()) < 1e-9, "neutral gear, difficulty 0 → flat")
        func wind() -> Double { if case .simulation(_, _, let w) = e.trainerTarget { return w }; return .nan }
        let w0 = wind()
        e.shift(+3)
        let k = pow(RideEngine.ratioStep(gearCount: e.gearCount), 3)
        #expect(simGrade() > 0, "a heavier gear adds rolling/grade force")
        #expect(abs(wind() / w0 - k * k * k) < 1e-6, "aero force scales with k³")
        #expect(e.shift(+100) == e.gearCount)
        #expect(e.shift(-100) == 1)
        #expect(simGrade() < 0, "light gear eases resistance")
        #expect(wind() < w0)
        // on a climb the effect is proportional: 5 % in a gear 1.2× taller feels like ~6 %
        let climb = RideEngine(config: .init(route: route, rider: .default, trainerDifficulty: 1))
        climb.tick(dt: 0.1, inputs: RideInputs(power: 150))
        for n in RideEngine.allowedGearCounts {
            #expect(RideEngine.gearRatio(1, gearCount: n) > 0.5 && RideEngine.gearRatio(n, gearCount: n) < 2.1)
            #expect(abs(RideEngine.gearRatio(RideEngine.neutralGear(gearCount: n), gearCount: n) - 1) < 1e-9)
        }
        #expect(RideEngine.neutralGear(gearCount: 24) == 12)
        #expect(RideEngine.neutralGear(gearCount: 18) == 9)
        #expect(e.gearCount == 18, "18 gears by default")
        let g24 = RideEngine(config: .init(route: route, rider: .default, gearCount: 24))
        #expect(g24.gear == 12 && g24.shift(+100) == 24)
        let odd = RideEngine(config: .init(route: route, rider: .default, gearCount: 7))
        #expect(odd.gearCount == 18, "unknown counts fall back to the default")
        // ERG ignores gears
        let w = Workout(id: "w", name: "w", summary: "", category: .custom, steps: [WorkoutStep(kind: .work, duration: 600, start: .watts(200), label: "x")])
        let erg = RideEngine(config: .init(route: route, rider: .default, mode: .workout(w), ergProtection: false))
        erg.shift(5)
        #expect(erg.trainerTarget == .erg(watts: 200))
    }
}

@Suite struct SegmentPaceTests {
    @Test func projectionRankAndGap() {
        #expect(SegmentPace.projected(seconds: 5, progress: 0.05) == nil)
        #expect(SegmentPace.projected(seconds: 30, progress: 0.5) == 60)
        #expect(SegmentPace.rank(of: 61, among: [55, 60, 70]) == 3)
        #expect(SegmentPace.rank(of: 50, among: [55, 60, 70]) == 1)
        #expect(SegmentPace.gap(seconds: 32, progress: 0.5, target: 60) == 2) // 2 s behind
        #expect(SegmentPace.gap(seconds: 28, progress: 0.5, target: 60) == -2)
        #expect(SegmentPace.position(seconds: 30, target: 60) == 0.5)
        #expect(SegmentPace.position(seconds: 90, target: 60) == 1)
    }
}

@Suite struct CalibrationAndSmoothnessTests {
    @Test func gearCalibration() {
        // too hard: measured 250 W where 0.6×250 = 150 W wanted → lower ratio
        let lower = GearCalibration.baseRatio(current: 1, measuredPower: 250, ftp: 250)
        #expect(lower < 1 && abs(lower - pow(0.6, 1.0 / 3)) < 1e-9)
        #expect(GearCalibration.baseRatio(current: 1, measuredPower: 5, ftp: 250) == 1)
        #expect(GearCalibration.baseRatio(current: 1, measuredPower: 30, ftp: 400) == 2)
        #expect(GearCalibration.difficulty(current: 0.5, feel: .tooHard) == 0.35)
        #expect(GearCalibration.difficulty(current: 0.95, feel: .tooEasy) == 1)
    }

    @Test func resistanceFadesBackInAfterAStop() {
        let route = RouteBuilder.build(RouteLibrary.fjallvagen)
        let e = RideEngine(config: .init(route: route, rider: .default, trainerDifficulty: 1))
        func grade() -> Double { if case .simulation(let g, _, _) = e.trainerTarget { return g }; return .nan }
        for _ in 0..<200 { e.tick(dt: 0.1, inputs: RideInputs(power: 200, cadence: 85)) }
        let riding = grade()
        e.isPaused = true
        e.isPaused = false
        #expect(e.resumeRamp == 0)
        #expect(abs(grade()) < abs(riding) || riding == 0)
        for _ in 0..<40 { e.tick(dt: 0.1, inputs: RideInputs(power: 200, cadence: 85)) }
        #expect(e.resumeRamp == 1)
    }

    @Test func singleZeroPowerSampleIsHeld() {
        let route = RouteBuilder.build(RouteLibrary.sjorundan)
        let e = RideEngine(config: .init(route: route, rider: .default))
        for _ in 0..<50 { e.tick(dt: 0.1, inputs: RideInputs(power: 220, cadence: 90)) }
        e.tick(dt: 0.1, inputs: RideInputs(power: 0, cadence: 90))
        #expect(e.power == 220)
        for _ in 0..<20 { e.tick(dt: 0.1, inputs: RideInputs(power: 0, cadence: 0)) }
        #expect(e.power == 0, "a real stop is not hidden")
    }

    @Test func ergLetsGoForSprintsAndGearsDoNotChangeErg() {
        let route = RouteBuilder.build(RouteLibrary.sjorundan)
        let w = Workout(id: "s", name: "s", summary: "", category: .custom, steps: [
            WorkoutStep(kind: .work, duration: 20, start: .ftp(1.6), label: "Sprint"),
            WorkoutStep(kind: .recovery, duration: 300, start: .ftp(0.5), label: "Vila"),
        ])
        let e = RideEngine(config: .init(route: route, rider: RiderProfile(ftp: 250), mode: .workout(w), ergProtection: false))
        e.tick(dt: 0.1, inputs: RideInputs(power: 300, cadence: 100))
        #expect(e.ergRelease == .sprintInterval)
        #expect(!e.ergActive)
        e.skipWorkoutStep()
        e.tick(dt: 0.1, inputs: RideInputs(power: 150, cadence: 90))
        #expect(e.ergRelease == nil)
        #expect(e.trainerTarget == .erg(watts: 125))
        #expect(FTMSCommand.spinDown(start: true).bytes == [0x13, 0x01])
        let resp = FTMSControlResponse.parse([0x80, 0x13, 0x01, 0xC4, 0x09, 0x10, 0x0E])
        #expect(resp?.spinDownSpeedWindow?.low == 25 && resp?.spinDownSpeedWindow?.high == 36)
        #expect(FitnessMachineStatus.parse([0x14, 0x02]) == .spinDown(.success))
    }
}

@Suite struct TrainerShiftLatencyTests {
    @Test func aShiftOnTheFlatIsSentAtOnce() {
        let route = RouteBuilder.build(RouteLibrary.sjorundan)
        let e = RideEngine(config: .init(route: route, rider: .default, trainerDifficulty: 0))
        e.tick(dt: 0.1, inputs: RideInputs(power: 180))
        var c = TrainerControlState()
        c.connect()
        var now = 0.0
        func step() -> FTMSCommand? {
            let cmd = c.nextCommand(now: now)
            if let cmd { c.handle(FTMSControlResponse(requestOpcode: cmd.opcode, result: .success), now: now) }
            return cmd
        }
        _ = step(); _ = step()            // request control, start
        c.setTarget(e.trainerTarget)
        #expect(step() != nil)             // first setpoint
        now += 1
        #expect(step() == nil, "nothing changed, nothing sent")
        e.shift(+1)
        c.setTarget(e.trainerTarget)
        #expect(step() != nil, "one gear heavier on the flat is sent within the same tick")
    }
}
