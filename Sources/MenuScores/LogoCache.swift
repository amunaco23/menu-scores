import AppKit
import Foundation

actor LogoCache {
    private let directory: URL

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("MenuScores/Logos", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func image(for teamID: String, url: URL?) async -> NSImage? {
        let file = directory.appendingPathComponent("\(teamID).png")
        if let image = NSImage(contentsOf: file) { return image }
        guard let url else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let image = NSImage(data: data) else { return nil }
            try data.write(to: file, options: .atomic)
            return image
        } catch { return nil }
    }
}
