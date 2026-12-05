import AppKit

/// Small "captured" confirmation near the bottom of the screen that was captured.
/// Never takes focus or clicks; fades out on its own. Reused for back-to-back captures.
@MainActor
final class CaptureToast {
    static let visibleSeconds: TimeInterval = 1.4

    private let panel: NSPanel
    private let thumb = NSImageView()
    private let title = NSTextField(labelWithString: "Screenshot successfully captured")
    private let detail = NSTextField(labelWithString: "")
    private var hideWork: DispatchWorkItem?
    /// Bumped on every show, so a fade started for an older capture never hides a newer one.
    private var generation = 0

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 64),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let bg = NSVisualEffectView()
        bg.material = .hudWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 12
        bg.layer?.masksToBounds = true
        panel.contentView = bg

        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 4
        thumb.layer?.masksToBounds = true
        let check = NSImageView(image: NSImage(systemSymbolName: "checkmark.circle.fill",
                                               accessibilityDescription: "Captured") ?? NSImage())
        check.contentTintColor = .systemGreen
        check.symbolConfiguration = .init(pointSize: 15, weight: .semibold)
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor

        let titleRow = NSStackView(views: [check, title])
        titleRow.spacing = 5
        let text = NSStackView(views: [titleRow, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        for v in [thumb, text] { v.translatesAutoresizingMaskIntoConstraints = false; bg.addSubview(v) }
        NSLayoutConstraint.activate([
            thumb.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 10),
            thumb.centerYAnchor.constraint(equalTo: bg.centerYAnchor),
            thumb.widthAnchor.constraint(equalToConstant: 64),
            thumb.heightAnchor.constraint(equalToConstant: 44),
            text.leadingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: 10),
            text.trailingAnchor.constraint(lessThanOrEqualTo: bg.trailingAnchor, constant: -12),
            text.centerYAnchor.constraint(equalTo: bg.centerYAnchor),
        ])
    }

    func show(image: CGImage, queueCount: Int, on screen: NSScreen) {
        generation += 1
        let gen = generation
        thumb.image = Self.smallThumbnail(image)
        detail.stringValue = queueCount == 1
            ? "1 in queue · press ` ` to paste"
            : "\(queueCount) in queue · press ` ` to paste"
        let vf = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: vf.midX - panel.frame.width / 2, y: vf.minY + 48))
        hideWork?.cancel()
        // A zero-length animation replaces any fade still running for the previous capture.
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.orderFrontRegardless()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == gen else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                self.panel.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated {
                    guard self.generation == gen else { return }
                    self.panel.orderOut(nil)
                    self.thumb.image = nil
                }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.visibleSeconds, execute: work)
    }

    /// About 128 px wide: the toast never holds the full-size capture.
    private static func smallThumbnail(_ image: CGImage) -> NSImage? {
        let scale = min(1, 128 / CGFloat(max(image.width, image.height)))
        let w = max(1, Int(CGFloat(image.width) * scale)), h = max(1, Int(CGFloat(image.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage().map { NSImage(cgImage: $0, size: .zero) }
    }
}
