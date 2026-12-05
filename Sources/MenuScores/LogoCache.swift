import AppKit
import Foundation

actor LogoCache {
    private let directory: URL
    private var memory: [String: NSImage] = [:]

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("MenuScores/Logos", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func cachedImage(for key: String) -> NSImage? {
        if let image = memory[key] { return image }
        guard let image = NSImage(contentsOf: directory.appendingPathComponent("\(key).png")) else { return nil }
        memory[key] = image
        return image
    }

    func image(for key: String, url: URL?) async -> NSImage? {
        if let image = cachedImage(for: key) { return image }
        guard let url else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let image = NSImage(data: data) else { return nil }
            try? data.write(to: directory.appendingPathComponent("\(key).png"), options: .atomic)
            memory[key] = image
            return image
        } catch { return nil }
    }
}
