import Foundation

/// Looks for a newer GitHub release once per launch (no tracking, no account).
enum UpdateChecker {
    struct Release: Decodable {
        let tag_name: String
        let html_url: String
    }

    static let latestURL = URL(string: "https://api.github.com/repos/hannesassarsson/bikeinside/releases/latest")!

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// Returns (version, page) when a newer release exists.
    static func check() async -> (version: String, url: URL)? {
        var req = URLRequest(url: latestURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 10
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let r = try? JSONDecoder().decode(Release.self, from: data),
              let url = URL(string: r.html_url) else { return nil }
        let latest = r.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        return isNewer(latest, than: currentVersion) ? (latest, url) : nil
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}
