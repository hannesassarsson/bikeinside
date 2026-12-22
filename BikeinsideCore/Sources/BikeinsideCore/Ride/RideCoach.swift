import Foundation

/// One thing the coach says.
public struct CoachLine: Equatable, Sendable {
    public enum Topic: String, Sendable, CaseIterable {
        case welcome, climbAhead, climbHalf, climbTop, climbCadence, crest, descentSpin, climbPacing, climbSteep
        case sprintAhead, cadenceLow, cadenceHigh, overTarget, underTarget, intervalHalf
        case drafting, riderAhead, riderBehind, heartRate, drink, fuel
        case halfway, lastKilometer, milestone, landmark, encourage
    }

    public var text: String
    public var topic: Topic
    /// Time-critical (a climb or sprint coming up, off target): may interrupt.
    public var urgent: Bool
    /// One-off remarks are only spent when actually said.
    var onceKey: String? = nil
    /// Limited remarks (counted when said).
    var countKey: String? = nil
}

/// A personal coach that rides along and comments on what matters right now:
/// cadence, gears before climbs and sprints, being on or off target, other riders,
/// drinking, milestones. Pure rules over the ride state (works offline, instantly,
/// and never invents facts), with cooldowns so it talks like a person, not a robot.
public struct RideCoach: Sendable {
    public enum Chattiness: String, CaseIterable, Codable, Sendable {
        case calm, normal, chatty
        /// Minimum quiet time between ordinary remarks.
        var gap: Double {
            switch self {
            case .calm: return 50
            case .normal: return 22
            case .chatty: return 11
            }
        }
        public var title: String {
            switch self {
            case .calm: return "Lugn"
            case .normal: return "Normal"
            case .chatty: return "Pratglad"
            }
        }
    }

    /// A place worth mentioning ahead (from the world), with metres to go.
    public struct Landmark: Sendable {
        public var name: String
        public var meters: Double
        public init(name: String, meters: Double) {
            self.name = name
            self.meters = meters
        }
    }

    public var chattiness: Chattiness

    private var lastLineAt = -Double.infinity
    private var topicAt: [CoachLine.Topic: Double] = [:]
    private var variant: [CoachLine.Topic: Int] = [:]
    private var since: [String: Double] = [:]
    private var once: Set<String> = []
    private var wasOnClimb: String?
    private var gapHistory: [(t: Double, name: String, gap: Double)] = []
    private var grindCount: [String: Int] = [:]
    private var steepCache: [String: (distance: Double, grade: Double)] = [:]

    public init(chattiness: Chattiness = .normal) {
        self.chattiness = chattiness
    }

    // MARK: Update

    /// Call about once a second. Returns something to say, or nil to stay quiet.
    public mutating func update(engine e: RideEngine, landmark: Landmark? = nil) -> CoachLine? {
        guard !e.isPaused, !e.isAutoPaused else { return nil }
        let now = e.elapsed
        var candidates: [CoachLine] = []
        var pendingKey: String?
        var pendingCount: String?
        func add(_ topic: CoachLine.Topic, urgent: Bool = false, _ texts: [String]) {
            candidates.append(CoachLine(text: pick(topic, texts), topic: topic, urgent: urgent, onceKey: pendingKey, countKey: pendingCount))
            pendingKey = nil
            pendingCount = nil
        }
        /// For one-off remarks: true if not said yet (the key is spent when the line is chosen).
        func fresh(_ key: String) -> Bool {
            guard !once.contains(key) else { return false }
            pendingKey = key
            return true
        }

        let route = e.route
        let pos = route.normalize(e.distance)
        let lap = e.lapCount
        let cadence = e.cadence ?? 0
        let pedalling = cadence > 25 || e.power3s > 40
        let erg = e.ergActive
        let ws = e.workoutStatus
        let step = ws.flatMap { s in s.stepIndex.map { s.workout.steps[$0] } }

        // Welcome
        if now > 3, fresh("welcome") {
            let km = CoachFormat.oneDecimal(route.length / 1000)
            let challenge = route.finishDistance != nil ? route.segments.first { $0.kind == .climb } : nil
            if let w = ws?.workout {
                add(.welcome, ["Välkommen! Dagens pass är \(w.name), \(Self.minutes(w.duration)). Jag säger till inför backar och spurter, och hjälper dig hålla målen."])
            } else if let c = challenge {
                let g = Int((route.averageGrade(from: c.startDistance, to: c.endDistance) * 100).rounded())
                let len = c.length >= 1000 ? "\(CoachFormat.oneDecimal(c.length / 1000)) kilometer" : "\(Int((c.length / 50).rounded()) * 50) meter"
                let to = max(50, Int(((c.startDistance - pos) / 50).rounded()) * 50)
                add(.welcome, [
                    "Välkommen till \(c.name)! \(len) uppför med \(g) procent i snitt. Backen börjar om \(to) meter, rulla lugnt dit.",
                    "Dags för \(c.name): \(len) och \(g) procent. Värm upp benen de första \(to) metrarna, sen gäller det.",
                ])
            } else {
                add(.welcome, [
                    "Välkommen till \(route.name)! \(km) kilometer och \(Int(route.totalAscent)) höjdmeter. Börja lugnt så benen hinner bli varma.",
                    "Då kör vi \(route.name), \(km) kilometer. Ta det lugnt de första minuterna, jag säger till när det händer något.",
                ])
            }
        }

        // Nothing else before hello.
        if !once.contains("welcome") { return choose(candidates, now: now) }

        // Climbs and sprints coming up
        for seg in route.segments {
            var ahead = seg.startDistance - pos
            if route.isLoop && ahead < -route.length / 2 { ahead += route.length }
            if seg.kind == .climb, ahead > 0, ahead <= 380, fresh("climb-\(lap)-\(seg.id)") {
                let g = Int((route.averageGrade(from: seg.startDistance, to: seg.endDistance) * 100).rounded())
                let len = seg.length >= 1000 ? "\(CoachFormat.oneDecimal(seg.length / 1000)) kilometer" : "\(Int((seg.length / 50).rounded()) * 50) meter"
                let inM = "\(max(50, Int((ahead / 50).rounded()) * 50)) meter"
                let gearTip = erg
                    ? "ERG sköter motståndet, håll bara kadensen uppe."
                    : "Lägg dig i en lättare växel innan det blir brant, så håller du kadensen uppe."
                let gain = route.sample(at: seg.endDistance).elevation - route.sample(at: seg.startDistance).elevation
                let cat = ClimbCategory.of(gain: gain, averageGrade: gain / seg.length)
                let big = cat <= .cat1 ? " Det är en \(cat.label)-backe, börja lugnare än du tror." : ""
                add(.climbAhead, urgent: true, [
                    "Om \(inM) börjar \(seg.name), \(len) på \(g) procent.\(big) \(gearTip)",
                    "Backe snart: \(seg.name) om \(inM). \(len), \(g) procent i snitt.\(big) \(gearTip)",
                ])
            }
            if seg.kind == .sprint, ahead > 0, ahead <= 260, fresh("sprint-\(lap)-\(seg.id)") {
                let tip = erg && ws != nil
                    ? "ERG släpper under spurten om du vill köra."
                    : "Vill du ta den: växla upp ett par steg och kör från skylten. Annars lägg dig i en lättare växel och rulla."
                add(.sprintAhead, urgent: true, [
                    "Spurten \(seg.name) om \(max(50, Int((ahead / 50).rounded()) * 50)) meter. \(tip)",
                    "Snart spurt: \(seg.name), \(Int(seg.length)) meter. \(tip)",
                ])
            }
        }

        // On a climb
        if let a = e.activeSegment, a.segment.kind == .climb {
            wasOnClimb = a.segment.id
            let left = (1 - a.progress) * a.segment.length
            // a pace to hold on long climbs when riding freely
            if ws == nil, a.segment.length > 1200, a.progress < 0.15, fresh("pace-\(lap)-\(a.segment.id)") {
                let w = Int((e.config.rider.ftp * (a.segment.length > 3000 ? 0.88 : 0.95) / 5).rounded()) * 5
                add(.climbPacing, [
                    "Hitta en fart du orkar hela vägen upp. Runt \(w) watt är lagom för dig här.",
                    "Lång backe. Lägg dig runt \(w) watt och spara krutet till sista biten.",
                ])
            }
            // warn before the steepest part
            let steep = steepest(of: a.segment, on: route)
            let toSteep = steep.distance - pos
            if steep.grade >= 0.085, toSteep > 50, toSteep < 200, fresh("steep-\(lap)-\(a.segment.id)") {
                let pct = Int((steep.grade * 100).rounded())
                add(.climbSteep, urgent: true, erg
                    ? ["Brantaste biten kommer nu, upp mot \(pct) procent. Håll kadensen.", "Nu blir det brant, \(pct) procent. Korta, snabba tramptag."]
                    : ["Brantaste biten kommer nu, upp mot \(pct) procent. Växla ner i tid.", "Nu blir det brant, \(pct) procent. Lättare växel innan det tar i."])
            }
            if a.segment.length > 600, a.progress >= 0.5, a.progress < 0.6, fresh("climbhalf-\(lap)-\(a.segment.id)") {
                add(.climbHalf, ["Halvvägs uppför \(a.segment.name). Fin rytm, fortsätt så.", "Halva \(a.segment.name) avklarad. Andas djupt och håll tempot."])
            }
            if left <= 260, left > 80, fresh("climbtop-\(lap)-\(a.segment.id)") {
                add(.climbTop, urgent: true, ["Toppen om \(Int((left / 50).rounded()) * 50) meter. Håll i nu!", "Snart uppe, \(Int((left / 50).rounded()) * 50) meter kvar. Allt du har!"])
            }
            // at most two reminders per climb: advice, not nagging
            let grindKey = "grind-\(lap)-\(a.segment.id)"
            if grindCount[grindKey, default: 0] < 2,
               held("grind", pedalling && cadence > 0 && cadence < 68 && e.grade > 0.03, now) > 8 {
                pendingCount = grindKey
                add(.climbCadence, urgent: true, erg
                    ? ["Kadensen är nere på \(Int(cadence)). Trampa lite snabbare så känns ERG lättare.", "Öka kadensen lite, \(Int(cadence)) varv är tungt för benen."]
                    : ["Kadensen sjunker till \(Int(cadence)). Växla ner ett par steg så sparar du benen.", "Tungt nu, \(Int(cadence)) varv. En lättare växel hjälper."])
            }
        } else if let id = wasOnClimb {
            wasOnClimb = nil
            if route.averageGrade(from: pos, to: pos + 150) < -0.02, fresh("crest-\(lap)-\(id)") {
                add(.crest, urgent: true, erg
                    ? ["Över toppen! Rulla lugnt och återhämta dig nedför.", "Där satt den. Andas ut i nedförsbacken."]
                    : ["Över toppen! Växla upp och ta vara på farten nedför.", "Där satt den. Lägg i tyngre växlar och låt det rulla."])
            }
        }

        // Spinning out downhill
        if !erg, held("spin", e.grade < -0.035 && cadence > 108, now) > 6 {
            add(.descentSpin, ["Du spinner ur, \(Int(cadence)) varv. Lägg i en tyngre växel.", "Tyngre växel nedför, så får du ut något av trampet."])
        }

        // Cadence on the flat
        let flat = abs(e.grade) < 0.02 && e.activeSegment == nil
        if held("lowcad", flat && pedalling && cadence > 25 && cadence < 72, now) > 20 {
            add(.cadenceLow, [
                "Försök trampa lite snabbare. Runt 85 till 90 varv ger piggare ben.",
                "Kadensen ligger på \(Int(cadence)). Prova en lättare växel och snabbare tramp.",
                "Lite snabbare tramp nu, \(Int(cadence)) varv sliter mer på musklerna.",
            ])
        }
        if held("highcad", flat && cadence > 112, now) > 20 {
            add(.cadenceHigh, ["Hög kadens, \(Int(cadence)) varv. En tyngre växel ger mer fart för samma ansträngning.", "Du snurrar fort. Växla upp ett steg och trampa lite lugnare."])
        }

        // Workout targets (when you hold the power yourself; ERG does it for you)
        if let ws, let t = ws.targetWatts, let step, !erg, ws.elapsedInStep > 10, ws.remainingInStep > 6 {
            let p = e.power3s
            let underKey = "under-\(ws.stepIndex ?? 0)"
            let told = grindCount[underKey, default: 0]
            if told < 3, held(underKey, p < t * 0.9, now) > 8 + Double(told) * 25 {
                pendingCount = underKey
                add(.underTarget, urgent: told < 2, told < 2
                    ? ["Lite under målet. Upp till \(Int(t)) watt.", "\(Int(p)) watt nu, målet är \(Int(t)). Lite mer tryck!"]
                    : ["Är det för tungt idag är det helt okej. Sänk hela passet ett par procent med minusknappen så klarar du resten."])
            }
            if step.kind == .work || step.kind == .steady, held("over-\(ws.stepIndex ?? 0)", p > t * 1.1, now) > 10 {
                add(.overTarget, urgent: true, ["Du ligger över, \(Int(p)) watt. Håll \(Int(t)) och spara krutet.", "Lugn, målet är \(Int(t)) watt. Det betalar sig senare i passet."])
            }
        }
        if let ws, let step, step.kind == .work || step.kind == .steady, step.duration >= 60,
           ws.elapsedInStep >= step.duration / 2, ws.elapsedInStep < step.duration / 2 + 5, fresh("half-\(ws.stepIndex ?? 0)") {
            add(.intervalHalf, ["Halvvägs i intervallet. Starkt!", "Halva gjord. Andas och håll tekniken.", "Halvvägs. Avslappnade axlar, jämnt tramp."])
        }

        // Other riders
        if held("draft", e.draftFactor < 0.88, now) > 10 {
            add(.drafting, ["Bra, du ligger på rulle och sparar ungefär \(Int(((1 - e.draftFactor) * 100).rounded())) procent.", "Snyggt läge i klungan. Draghjälpen sparar dig kraft."])
        }
        let board = e.leaderboard()
        if let me = board.firstIndex(where: \.isPlayer) {
            if me > 0 {
                let ahead = board[me - 1]
                gapHistory.append((now, ahead.name, ahead.gapSeconds))
                gapHistory.removeAll { now - $0.t > 15 || $0.name != ahead.name }
                if let first = gapHistory.first, now - first.t >= 10,
                   ahead.gapSeconds > 1.5, ahead.gapSeconds < 8, first.gap - ahead.gapSeconds > 1 {
                    add(.riderAhead, ["Du knappar in på \(ahead.name), \(Int(ahead.gapSeconds.rounded())) sekunder fram. Lägg dig på hjul när du kommer ikapp.", "\(ahead.name) är \(Int(ahead.gapSeconds.rounded())) sekunder framför. Håll trycket, du tar in!"])
                }
            }
            if me + 1 < board.count {
                let behind = board[me + 1]
                if e.draftFactor > 0.95, held("behind-\(behind.name)", behind.gapSeconds > -1.5, now) > 6 {
                    add(.riderBehind, ["\(behind.name) ligger precis bakom dig.", "Någon på hjul: \(behind.name) drar nytta av dig just nu."])
                }
            }
        }

        // Heart rate
        if let max = e.config.rider.maxHeartRate, let hr = e.heartRate, step?.kind != .work,
           held("hr", Double(hr) > Double(max) * 0.93, now) > 25 {
            add(.heartRate, ["Pulsen är hög, \(hr). Lätta lite en stund.", "\(hr) i puls. Ta det lugnare tills den sjunker."])
        }

        // Drinking and fuel
        let minutes = Int(now / 60)
        if minutes >= 15, (minutes - 15) % 20 == 0, fresh("drink-\(minutes)") {
            add(.drink, ["Dags att dricka lite.", "Glöm inte vätskan. Några klunkar nu.", "Drickpaus i farten. Ta några klunkar."])
        }
        if minutes >= 50, (minutes - 50) % 40 == 0, fresh("fuel-\(minutes)") {
            add(.fuel, ["Kör du längre än en timme, ta lite energi nu.", "Bra tid för en bit energi, så orkar du hela vägen."])
        }

        // Distance milestones
        let km = Int(e.distance / 1000)
        let goal = route.finishDistance ?? route.length
        if route.isLoop == false || route.finishDistance != nil || lap == 0 {
            // a climb ride has its own halfway call on the climb
            if e.distance >= goal / 2, goal > 4000, route.finishDistance == nil, fresh("halfway") {
                add(.halfway, ["Halvvägs! \(CoachFormat.oneDecimal((goal - e.distance) / 1000)) kilometer kvar.", "Halva vägen avklarad. Snyggt!"])
            }
            if goal - e.distance <= 1000, goal - e.distance > 900, fresh("lastkm") {
                add(.lastKilometer, urgent: true, ["Sista kilometern!", "En kilometer kvar. Ge det du har kvar!"])
            }
        }
        if km >= 5, km % 5 == 0, fresh("km-\(km)") {
            let avg = e.timerTime > 0 ? e.distance / e.timerTime * 3.6 : 0
            add(.milestone, ["\(km) kilometer avklarade. Snittet ligger på \(Int(avg.rounded())) kilometer i timmen.", "\(km) kilometer i benen. Fint jobbat."])
        }

        // Landmarks (only when there is room for small talk)
        if chattiness != .calm, let l = landmark, l.meters > 250, l.meters < 450, fresh("lm-\(lap)-\(l.name)") {
            add(.landmark, ["Snart ser du \(l.name).", "Håll utkik, \(l.name) dyker upp strax."])
        }

        // Encouragement when it has been quiet for a while
        if chattiness != .calm, now > 150, now - lastLineAt > 180, pedalling, e.power3s > 60 {
            let w = Int(e.power3s.rounded())
            add(.encourage, cadence >= 75 && cadence <= 105
                ? ["Fin rytm, \(w) watt och \(Int(cadence)) i kadens.", "Det ser bra ut. Jämnt och starkt.", "Bra jobbat hittills, fortsätt så."]
                : ["Det ser bra ut. Jämnt och starkt.", "Bra jobbat hittills, fortsätt så."])
        }

        return choose(candidates, now: now)
    }

    /// Where a climb is steepest (cached per climb).
    private mutating func steepest(of seg: RouteSegment, on route: Route) -> (distance: Double, grade: Double) {
        if let c = steepCache[seg.id] { return c }
        var best = (distance: seg.startDistance, grade: -1.0)
        var d = seg.startDistance
        while d <= seg.endDistance {
            let g = route.sample(at: d).grade
            if g > best.grade { best = (d, g) }
            d += 10
        }
        steepCache[seg.id] = best
        return best
    }

    // MARK: Pacing the talk

    private static let cooldown: [CoachLine.Topic: Double] = [
        .climbCadence: 60, .descentSpin: 75, .cadenceLow: 150, .cadenceHigh: 180, .underTarget: 35, .overTarget: 40,
        .drafting: 360, .riderAhead: 100, .riderBehind: 150, .heartRate: 180, .encourage: 240,
    ]

    private mutating func choose(_ candidates: [CoachLine], now: Double) -> CoachLine? {
        for line in candidates.sorted(by: { $0.urgent && !$1.urgent }) {
            if let last = topicAt[line.topic], now - last < (Self.cooldown[line.topic] ?? 0) { continue }
            let quiet = now - lastLineAt
            if quiet < (line.urgent ? 5 : chattiness.gap) { continue }
            topicAt[line.topic] = now
            lastLineAt = now
            if let k = line.onceKey { once.insert(k) }
            if let k = line.countKey { grindCount[k, default: 0] += 1 }
            return line
        }
        return nil
    }

    /// Rotates through phrasings so it never repeats itself word for word.
    private mutating func pick(_ topic: CoachLine.Topic, _ texts: [String]) -> String {
        let i = variant[topic, default: 0]
        variant[topic] = i + 1
        return texts[i % texts.count]
    }

    /// How long (s) a condition has held without a break.
    private mutating func held(_ key: String, _ condition: Bool, _ now: Double) -> Double {
        guard condition else { since[key] = nil; return 0 }
        if since[key] == nil { since[key] = now }
        return now - since[key]!
    }

    static func minutes(_ s: Double) -> String {
        let m = Int((s / 60).rounded())
        return m == 1 ? "en minut" : "\(m) minuter"
    }
}

private enum CoachFormat {
    static func oneDecimal(_ v: Double) -> String {
        String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }
}
