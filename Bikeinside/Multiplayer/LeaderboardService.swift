import BikeinsideCore
import Foundation

/// Segment leaderboards (global or per club) via validated Supabase functions.
enum LeaderboardService {
    struct Entry: Decodable, Identifiable, Equatable {
        let rank: Int
        let name: String
        let club: String?
        let seconds: Double
        let watts: Double?
        let wkg: Double?
        let is_me: Bool
        var id: Int { rank }
    }

    private static func rpc(_ name: String, _ body: [String: Any]) async throws -> Data {
        var req = URLRequest(url: URL(string: MultiplayerConfig.projectURL + "/rest/v1/rpc/" + name)!)
        req.httpMethod = "POST"
        req.setValue(MultiplayerConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 10
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let code = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(code) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    /// Publishes a segment time (server keeps your best and rejects impossible efforts).
    static func submit(_ r: SegmentResult, length: Double, name: String, club: String, weightKg: Double) async {
        let body: [String: Any] = [
            "p_segment": r.segmentId, "p_device": MultiplayerConfig.deviceId, "p_name": name,
            "p_club": club.isEmpty ? NSNull() : club, "p_seconds": r.seconds, "p_length": length,
            "p_watts": r.averagePower, "p_wkg": r.averagePower / max(weightKg, 1),
        ]
        _ = try? await rpc("pedly_submit_time", body)
    }

    static func top(segmentId: String, club: String?, limit: Int = 20) async -> [Entry] {
        let body: [String: Any] = [
            "p_segment": segmentId, "p_club": (club?.isEmpty ?? true) ? NSNull() : club!,
            "p_device": MultiplayerConfig.deviceId, "p_limit": limit,
        ]
        guard let data = try? await rpc("pedly_leaderboard", body) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }
}
