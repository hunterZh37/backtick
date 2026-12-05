import AppKit
import BacktickCore
import ImageIO
import UniformTypeIdentifiers

/// Asks Claude Haiku for a descriptive filename, in the background, and renames the shot.
/// Never blocks capture or paste. A shot already pasted keeps its pasted path.
final class Namer {
    private let queue: ShotQueue
    private let folder: URL
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        return URLSession(configuration: c)
    }()

    init(queue: ShotQueue, folder: URL) {
        self.queue = queue
        self.folder = folder
    }

    var isOn: Bool { KeyStore.apiKey != nil }

    func name(_ id: UUID, url: URL) {
        guard let key = KeyStore.apiKey else { return }
        Task.detached(priority: .utility) { [self] in
            guard let jpeg = Self.downscaledJPEG(url) else { return }
            var req = URLRequest(url: NamerRequest.url)
            req.httpMethod = "POST"
            NamerRequest.headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.httpBody = NamerRequest.body(base64JPEG: jpeg.base64EncodedString())
            do {
                let (data, resp) = try await session.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200, let raw = NamerRequest.parseName(data) else {
                    log.error("naming failed: \(String(decoding: data.prefix(300), as: UTF8.self), privacy: .private)")
                    return
                }
                await MainActor.run { self.apply(raw, id: id, url: url) }
            } catch {
                log.error("naming failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Runs on main, the same thread as paste, so a shot cannot be pasted mid-rename.
    @MainActor private func apply(_ raw: String, id: UUID, url: URL) {
        guard queue.shots.contains(where: { $0.id == id }) else { return } // already pasted: keep its path
        let existing = Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .map { ($0 as NSString).deletingPathExtension })
        guard let base = NameSanitizer.clean(raw, existing: existing) else { return }
        let target = folder.appendingPathComponent(base + ".png")
        do {
            try FileManager.default.moveItem(at: url, to: target)
            queue.rename(id: id, to: target)
        } catch {
            log.error("rename failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func downscaledJPEG(_ url: URL) -> Data? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1024,
              ] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, thumb, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
