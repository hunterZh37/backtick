import AppKit
import ScreenCaptureKit

enum CaptureError: Error { case displayNotFound, ownAppNotFound }

/// Grabs a still frame of one display, excluding Backtick's own windows.
/// Keeps the shareable-content lookup cached so a capture costs one frame grab.
@MainActor
final class Capturer {
    private var content: SCShareableContent?

    init() {
        Task { try? await reload() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in try? await self?.reload() }
        }
    }

    private func reload() async throws {
        content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    }

    private func lookup(_ displayID: CGDirectDisplayID) -> (SCDisplay, SCRunningApplication)? {
        guard let c = content,
              let d = c.displays.first(where: { $0.displayID == displayID }),
              let me = c.applications.first(where: { $0.processID == ProcessInfo.processInfo.processIdentifier })
        else { return nil }
        return (d, me)
    }

    /// Captures the full display at native pixel size. Refetches once on a cache miss, then throws:
    /// a capture of the wrong display, or one that includes the dim overlay, is never returned.
    func freeze(displayID: CGDirectDisplayID, scale: CGFloat) async throws -> CGImage {
        if lookup(displayID) == nil { try await reload() }
        guard let c = content, c.displays.contains(where: { $0.displayID == displayID }) else {
            throw CaptureError.displayNotFound
        }
        guard let (display, me) = lookup(displayID) else { throw CaptureError.ownAppNotFound }
        let filter = SCContentFilter(display: display, excludingApplications: [me], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.width = Int(CGFloat(display.width) * scale)
        config.height = Int(CGFloat(display.height) * scale)
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
