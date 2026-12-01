import AppKit
import Foundation
import Observation

/// Updates Pedly in place: finds a newer build on GitHub, downloads it, swaps the
/// app bundle once Pedly has quit and starts the new version. No tracking, no account.
///
/// Two channels:
/// - stable: the latest published release (only made when you decide to publish)
/// - test: "Senaste testbygge", rebuilt by CI on every push to the development branch
///
/// Builds are compared by build number (CFBundleVersion), which CI sets to the
/// commit time, so a newer commit is always a higher number on both channels.
@MainActor
@Observable
final class AppUpdater {
    enum Channel: String, CaseIterable, Identifiable {
        case stable, test
        var id: String { rawValue }
        var title: String { self == .stable ? "Stabila versioner" : "Testbyggen" }
        var detail: String {
            self == .stable ? "Bara versioner som har publicerats." : "Senaste bygget efter varje ändring. Kan innehålla fel."
        }
    }

    struct Available: Equatable {
        let title: String
        let build: Int
        let zipURL: URL
        let pageURL: URL
        let notes: String?
    }

    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(Available)
        case downloading(Double)
        case installing
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var lastChecked: Date?

    var channel: Channel {
        didSet {
            UserDefaults.standard.set(channel.rawValue, forKey: Self.channelKey)
            Task { await check() }
        }
    }

    var available: Available? {
        if case .available(let a) = phase { return a }
        return nil
    }

    static let repo = "hannesassarsson/bikeinside"
    static let testTag = "testbygge"
    private static let channelKey = "updateChannel"

    static var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    static var currentBuild: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0 }

    /// Commit time of this build, when CI stamped it (build numbers are unix times).
    static var buildDate: Date? {
        currentBuild > 1_500_000_000 ? Date(timeIntervalSince1970: TimeInterval(currentBuild)) : nil
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.channelKey).flatMap(Channel.init(rawValue:))
        // Builds you got from CI (not from a published release) follow the test channel by default.
        channel = saved ?? .test
    }

    // MARK: Checking

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String; let browser_download_url: String }
        let tag_name: String
        let name: String?
        let html_url: String
        let body: String?
        let assets: [Asset]
    }

    func check() async {
        if case .downloading = phase { return }
        if phase == .installing { return }
        phase = .checking
        let path = channel == .stable ? "releases/latest" : "releases/tags/\(Self.testTag)"
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/\(path)")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        lastChecked = Date()
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 { phase = .upToDate; return } // nothing published on this channel yet
            guard code == 200 else { phase = .failed("GitHub svarade \(code)."); return }
            let r = try JSONDecoder().decode(Release.self, from: data)
            guard let (asset, build) = r.assets.compactMap({ a in Self.buildNumber(inAssetName: a.name).map { (a, $0) } }).max(by: { $0.1 < $1.1 }),
                  let zip = URL(string: asset.browser_download_url), let page = URL(string: r.html_url) else {
                phase = .upToDate
                return
            }
            if build > Self.currentBuild {
                let title = channel == .stable ? (r.name ?? r.tag_name) : "Testbygge från \(Self.dateText(build))"
                phase = .available(Available(title: title, build: build, zipURL: zip, pageURL: page, notes: r.body))
            } else {
                phase = .upToDate
            }
        } catch {
            phase = .failed("Kunde inte nå GitHub.")
        }
    }

    /// "Pedly-1764612345.zip" or "Pedly-0.8.0-1764612345.zip" → 1764612345.
    nonisolated static func buildNumber(inAssetName name: String) -> Int? {
        guard name.hasPrefix("Pedly"), name.hasSuffix(".zip") else { return nil }
        let stem = name.dropLast(4)
        guard let last = stem.split(separator: "-").last, let n = Int(last), n > 1_000_000_000 else { return nil }
        return n
    }

    static func dateText(_ build: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "sv_SE")
        f.dateFormat = "d MMM HH:mm"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(build)))
    }

    // MARK: Installing

    /// Where Pedly runs from, if it can replace itself there.
    var installProblem: String? {
        let app = Bundle.main.bundleURL
        if app.path.contains("/AppTranslocation/") || app.path.hasPrefix("/Volumes/") {
            return "Flytta Pedly till mappen Program och starta därifrån, så kan den uppdatera sig själv."
        }
        if !FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) {
            return "Pedly saknar skrivrätt i \(app.deletingLastPathComponent().path)."
        }
        return nil
    }

    func install() async {
        guard let a = available else { return }
        if let problem = installProblem { phase = .failed(problem); return }
        phase = .downloading(0)
        do {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("pedly-update-\(a.build)", isDirectory: true)
            try? FileManager.default.removeItem(at: work)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent("Pedly.zip")
            try await download(a.zipURL, to: zip)
            phase = .installing
            let unpacked = work.appendingPathComponent("unpacked", isDirectory: true)
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
            let newApp = unpacked.appendingPathComponent("Pedly.app")
            // sanity: it really is Pedly, and the build we expected
            guard let info = Bundle(url: newApp)?.infoDictionary,
                  info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  Int(info["CFBundleVersion"] as? String ?? "") == a.build else {
                phase = .failed("Det nedladdade bygget såg inte ut som Pedly. Inget har ändrats.")
                return
            }
            try relaunch(replacingWith: newApp, scratch: work)
        } catch {
            phase = .failed("Uppdateringen misslyckades: \(error.localizedDescription)")
        }
    }

    private func download(_ url: URL, to dest: URL) async throws {
        let (tmp, resp) = try await URLSession.shared.download(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        phase = .downloading(1)
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Hands over to a small script that waits for Pedly to quit, swaps the bundle
    /// (rolling back if the copy fails) and opens the new version.
    private func relaunch(replacingWith newApp: URL, scratch: URL) throws {
        let dest = Bundle.main.bundleURL.path
        let script = scratch.appendingPathComponent("swap.sh")
        let body = """
        #!/bin/sh
        PID="$1"; NEW="$2"; DEST="$3"; WORK="$4"
        while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
        rm -rf "$DEST.old"
        if mv "$DEST" "$DEST.old" && /usr/bin/ditto "$NEW" "$DEST"; then
          rm -rf "$DEST.old"
        else
          rm -rf "$DEST"; mv "$DEST.old" "$DEST"
        fi
        /usr/bin/xattr -dr com.apple.quarantine "$DEST" 2>/dev/null
        /usr/bin/open "$DEST"
        rm -rf "$WORK"
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier), newApp.path, dest, scratch.path]
        try p.run()
        NSApp.terminate(nil)
    }
}
