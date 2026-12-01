import BikeinsideCore
import Foundation
import Observation

/// The Pedly account shared with the web app (hannesassarsson.github.io/bikeinside): email/password
/// sign-in via Supabase Auth, then races, sign-ups, today's plan and race chat via the
/// REST API. Row-level security on the server decides what you may see and do; the
/// refresh token is kept in the Keychain only.
@MainActor
@Observable
final class PedlyAccount {
    static let webURL = URL(string: "https://hannesassarsson.github.io/bikeinside/")!

    struct Profile: Decodable, Equatable { let id: String; var display_name: String; let username: String }

    struct Event: Decodable, Identifiable, Equatable {
        let id: String
        let created_by: String
        let title: String
        let description: String?
        let route_id: String
        let reverse: Bool
        let kind: String
        let distance_m: Int?
        let starts_at: Date
        let visibility: String
        let room_code: String
        /// Workout from the app library, or custom steps built on the web.
        let workout_id: String?
        let workout: EventWorkout?
        var isRace: Bool { kind == "race" }
        /// Startable from 15 min before the start until 2 h after.
        var isOpen: Bool { starts_at.timeIntervalSinceNow < 15 * 60 && starts_at.timeIntervalSinceNow > -2 * 3600 }
    }

    struct Planned: Decodable, Identifiable, Equatable {
        let id: String
        let route_id: String
        let reverse: Bool
        let planned_for: String
        let start_time: String?
        let workout_id: String?
        let weather: String?
        let season: String?
        let note: String?
    }

    struct Message: Decodable, Identifiable, Equatable {
        let id: Int
        let event_id: String
        let user_id: String
        let body: String
        let created_at: Date
    }

    private(set) var profile: Profile?
    private(set) var busy = false
    private(set) var error: String?
    /// Races you are signed up for (or arranged), soonest first.
    private(set) var myEvents: [Event] = []
    /// Public/friends' races you could join.
    private(set) var otherEvents: [Event] = []
    private(set) var signupCounts: [String: Int] = [:]
    private(set) var todaysPlan: [Planned] = []
    /// Display names by user id (for chat).
    private(set) var names: [String: String] = [:]

    var isSignedIn: Bool { profile != nil }

    private var accessToken: String?
    private var accessExpiry = Date.distantPast
    private var userId: String?
    private static let keychainService = "se.pedly.account"

    init() {
        if TokenKeychain.load(service: Self.keychainService) != nil {
            Task { await restore() }
        }
    }

    // MARK: Auth

    func signIn(email: String, password: String) async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            let s = try await auth(grant: "password", body: ["email": email, "password": password])
            try await start(s)
        } catch {
            self.error = Self.message(error)
        }
    }

    func signOut() {
        TokenKeychain.save(nil, service: Self.keychainService)
        accessToken = nil
        userId = nil
        profile = nil
        myEvents = []
        otherEvents = []
        todaysPlan = []
    }

    private func restore() async {
        guard let refresh = TokenKeychain.load(service: Self.keychainService) else { return }
        do {
            let s = try await auth(grant: "refresh_token", body: ["refresh_token": refresh])
            try await start(s)
        } catch {
            // expired or revoked: sign in again
            if case APIError.http(let code, _) = error, (400...401).contains(code) { signOut() }
        }
    }

    private struct Session: Decodable {
        let access_token: String
        let refresh_token: String
        let expires_in: Double
        let user: User
        struct User: Decodable { let id: String; let user_metadata: [String: String]?; let email: String? }
    }

    private func start(_ s: Session) async throws {
        accessToken = s.access_token
        accessExpiry = Date().addingTimeInterval(s.expires_in - 60)
        userId = s.user.id
        TokenKeychain.save(s.refresh_token, service: Self.keychainService)
        var p: [Profile] = try await get("pedly_profiles?id=eq.\(s.user.id)&select=id,display_name,username")
        if p.isEmpty {
            // first time: create the profile (same as the web app does)
            let name = s.user.user_metadata?["display_name"] ?? s.user.email?.components(separatedBy: "@").first ?? "Cyklist"
            p = try await send("POST", "pedly_profiles", ["id": s.user.id, "display_name": String(name.prefix(32))], returning: true)
        }
        profile = p.first
        await refresh()
    }

    private func validToken() async throws -> String {
        if let t = accessToken, Date() < accessExpiry { return t }
        guard let refresh = TokenKeychain.load(service: Self.keychainService) else { throw APIError.signedOut }
        let s = try await auth(grant: "refresh_token", body: ["refresh_token": refresh])
        accessToken = s.access_token
        accessExpiry = Date().addingTimeInterval(s.expires_in - 60)
        TokenKeychain.save(s.refresh_token, service: Self.keychainService)
        return s.access_token
    }

    // MARK: Data

    /// Reloads races, sign-ups and today's plan.
    func refresh() async {
        guard let me = userId else { return }
        do {
            let since = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3 * 3600))
            let events: [Event] = try await get("pedly_events?starts_at=gte.\(since)&order=starts_at&limit=50")
            struct Signup: Decodable { let event_id: String; let user_id: String }
            var signups: [Signup] = []
            if !events.isEmpty {
                let ids = events.map(\.id).joined(separator: ",")
                signups = try await get("pedly_event_signups?event_id=in.(\(ids))&select=event_id,user_id")
            }
            signupCounts = Dictionary(grouping: signups, by: \.event_id).mapValues(\.count)
            let mine = Set(signups.filter { $0.user_id == me }.map(\.event_id))
            myEvents = events.filter { mine.contains($0.id) || $0.created_by == me }
            otherEvents = events.filter { !mine.contains($0.id) && $0.created_by != me && $0.starts_at > Date() }
            let today = Self.dayFormatter.string(from: Date())
            todaysPlan = try await get("pedly_planned_rides?planned_for=eq.\(today)&order=start_time")
            error = nil
        } catch {
            self.error = Self.message(error)
        }
    }

    func signUp(for e: Event) async {
        guard let me = userId else { return }
        _ = try? await send("POST", "pedly_event_signups", ["event_id": e.id, "user_id": me], returning: false) as [Profile]
        await refresh()
    }

    func cancelSignUp(for e: Event) async {
        guard let me = userId else { return }
        _ = try? await send("DELETE", "pedly_event_signups?event_id=eq.\(e.id)&user_id=eq.\(me)", nil, returning: false) as [Profile]
        await refresh()
    }

    /// Messages newer than `afterId` (the whole recent history when nil).
    func messages(event: String, after afterId: Int?) async -> [Message] {
        let filter = afterId.map { "&id=gt.\($0)" } ?? ""
        let list: [Message] = (try? await get("pedly_event_messages?event_id=eq.\(event)\(filter)&order=id&limit=100")) ?? []
        let unknown = Set(list.map(\.user_id)).filter { names[$0] == nil }
        if !unknown.isEmpty {
            struct N: Decodable { let id: String; let display_name: String }
            let ns: [N] = (try? await get("pedly_profiles?id=in.(\(unknown.joined(separator: ",")))&select=id,display_name")) ?? []
            for n in ns { names[n.id] = n.display_name }
        }
        return list
    }

    func post(_ text: String, event: String) async -> Bool {
        guard let me = userId else { return false }
        let body = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !body.isEmpty else { return false }
        do {
            let _: [Message] = try await send("POST", "pedly_event_messages", ["event_id": event, "user_id": me, "body": body], returning: true)
            return true
        } catch {
            self.error = Self.message(error)
            return false
        }
    }

    var myId: String? { userId }

    // MARK: HTTP

    enum APIError: LocalizedError {
        case http(Int, String)
        case signedOut
        var errorDescription: String? {
            switch self {
            case .http(_, let m): return m
            case .signedOut: return "Inte inloggad."
            }
        }
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = f.date(from: s) { return date }
            f.formatOptions = [.withInternetDateTime]
            if let date = f.date(from: s) { return date }
            throw DecodingError.dataCorruptedError(in: try dec.singleValueContainer(), debugDescription: "date \(s)")
        }
        return d
    }()

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func auth(grant: String, body: [String: String]) async throws -> Session {
        var req = URLRequest(url: URL(string: MultiplayerConfig.projectURL + "/auth/v1/token?grant_type=\(grant)")!)
        req.httpMethod = "POST"
        req.setValue(MultiplayerConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw APIError.http(code, Self.serverMessage(data)) }
        return try Self.decoder.decode(Session.self, from: data)
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        try await send("GET", path, nil, returning: true)
    }

    private func send<T: Decodable>(_ method: String, _ path: String, _ body: [String: Any]?, returning: Bool) async throws -> T {
        let token = try await validToken()
        var req = URLRequest(url: URL(string: MultiplayerConfig.projectURL + "/rest/v1/" + path)!)
        req.httpMethod = method
        req.setValue(MultiplayerConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if returning && method != "GET" { req.setValue("return=representation", forHTTPHeaderField: "Prefer") }
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw APIError.http(code, Self.serverMessage(data)) }
        if data.isEmpty || !returning { return try Self.decoder.decode(T.self, from: Data("[]".utf8)) }
        return try Self.decoder.decode(T.self, from: data)
    }

    private static func serverMessage(_ data: Data) -> String {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "Något gick fel." }
        let m = (o["error_description"] ?? o["msg"] ?? o["message"] ?? o["error"]) as? String ?? "Något gick fel."
        switch m {
        case "Invalid login credentials": return "Fel e-post eller lösenord."
        case "Email not confirmed": return "Bekräfta din e-post via länken i mejlet först."
        default: return m
        }
    }

    private static func message(_ e: Error) -> String {
        (e as? LocalizedError)?.errorDescription ?? "Kunde inte nå Pedly-servern."
    }
}
