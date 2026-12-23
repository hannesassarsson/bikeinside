import AppKit
import CoreGraphics
import ImageIO

/// Photos taken during a ride: captures of the ride window (the world and the HUD),
/// saved as JPEG in ~/Pictures/Pedly/<date time> <route>/.
enum RidePhotos {
    static var baseFolder: URL {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        return pictures.appendingPathComponent("Pedly", isDirectory: true)
    }

    /// The folder for a ride, derived from its start time and route name, so the
    /// summary finds the photos again without storing anything extra.
    static func folder(startDate: Date, routeName: String) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "sv_SE")
        f.dateFormat = "yyyy-MM-dd HH.mm"
        let safe = routeName.map { "/:\\".contains($0) ? "-" : $0 }
        return baseFolder.appendingPathComponent("\(f.string(from: startDate)) \(String(safe))", isDirectory: true)
    }

    static func photos(startDate: Date, routeName: String) -> [URL] {
        let dir = folder(startDate: startDate, routeName: routeName)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// macOS asks once for screen recording before an app may capture its own window.
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the system prompt (only the first time); false until the rider allows it.
    @discardableResult
    static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Captures the window to the next numbered file in `folder`. Nil if it failed.
    static func capture(windowNumber: Int, into folder: URL) async -> URL? {
        await Task.detached(priority: .utility) { () -> URL? in
            let fm = FileManager.default
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let existing = (try? fm.contentsOfDirectory(atPath: folder.path))?.filter { $0.hasSuffix(".jpg") }.count ?? 0
            let url = folder.appendingPathComponent(String(format: "Pedly-%02d.jpg", existing + 1))
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            // -x no sound, -o no window shadow, -t jpg, -l the window only
            p.arguments = ["-x", "-o", "-t", "jpg", "-l\(windowNumber)", url.path]
            do {
                try p.run()
                p.waitUntilExit()
            } catch {
                return nil
            }
            let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            guard p.terminationStatus == 0, size > 0 else {
                try? fm.removeItem(at: url)
                return nil
            }
            return url
        }.value
    }

    /// A small thumbnail, decoded off the main thread.
    static func thumbnail(_ url: URL, maxPixels: Int = 480) async -> NSImage? {
        await Task.detached(priority: .utility) { () -> NSImage? in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }.value
    }
}
