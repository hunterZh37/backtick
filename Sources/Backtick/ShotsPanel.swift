import AppKit
import ImageIO

/// Floating panel of recent shots, shown over the current app without activating Backtick.
/// Click a shot to paste it into the app underneath; drag one to drop it anywhere.
@MainActor
final class ShotsPanel {
    private let panel: NSPanel
    private let grid = ShotGridView()
    private let title = NSTextField(labelWithString: "")
    private let folder: URL
    private var outsideClickMonitor: Any?
    private var appSwitchObserver: NSObjectProtocol?

    var onPick: ((URL) -> Void)?
    var onVisibilityChange: ((Bool) -> Void)?
    var isVisible: Bool { panel.isVisible }

    init(folder: URL) {
        self.folder = folder
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 500),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let bg = NSVisualEffectView()
        bg.material = .hudWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 14
        bg.layer?.masksToBounds = true
        panel.contentView = bg

        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .labelColor
        let hint = NSTextField(labelWithString: "Click to paste · drag to drop · Esc to close")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        let finder = NSButton(title: "Open in Finder", target: nil, action: nil)
        finder.bezelStyle = .rounded
        finder.controlSize = .small
        finder.target = self
        finder.action = #selector(openInFinder)

        let header = NSStackView(views: [title, hint, NSView(), finder])
        header.orientation = .horizontal
        header.spacing = 10

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = grid
        grid.onPick = { [weak self] url in self?.onPick?(url) }

        for v in [header, scroll] { v.translatesAutoresizingMaskIntoConstraints = false; bg.addSubview(v) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: bg.topAnchor, constant: 12),
            header.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -8),
        ])
    }

    func show() {
        guard !panel.isVisible else { return }
        if outsideClickMonitor != nil { hide() } // left over from a panel that vanished
        let (files, total) = recentShots()
        title.stringValue = total == 0 ? "No shots yet"
            : total > files.count ? "Backtick · newest \(files.count) of \(total) shots"
            : "Backtick · \(total) shot\(total == 1 ? "" : "s")"
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: vf.midX - panel.frame.width / 2, y: vf.midY - panel.frame.height / 2))
        }
        grid.load(files, width: panel.frame.width - 16)
        panel.orderFrontRegardless()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        // Switching apps (⌘Tab, Dock) also closes it, so Esc and ` are not held by a forgotten panel.
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        onVisibilityChange?(true)
    }

    func hide() {
        guard panel.isVisible || outsideClickMonitor != nil else { return }
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
        if let o = appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); appSwitchObserver = nil }
        panel.orderOut(nil)
        grid.load([], width: grid.frame.width) // free tiles and thumbnails
        onVisibilityChange?(false)
    }

    /// The panel left the screen without hide(): remove its monitors and report it closed.
    func cleanUpIfHidden() {
        if !panel.isVisible { hide() }
    }

    @objc private func openInFinder() {
        hide()
        NSWorkspace.shared.open(folder)
    }

    static let maxShown = 120

    /// Newest PNGs first (each date read once, prefetched by the directory listing), plus the total count.
    private func recentShots() -> ([URL], Int) {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        let dated = urls.filter { $0.pathExtension.lowercased() == "png" }.map { url in
            (url, (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }
        let newest = dated.sorted { $0.1 > $1.1 }.prefix(Self.maxShown).map(\.0)
        return (newest, dated.count)
    }
}

/// Flipped grid of shot tiles, newest first.
final class ShotGridView: NSView {
    static let tile = NSSize(width: 170, height: 140)
    static let gap: CGFloat = 10
    var onPick: ((URL) -> Void)?

    override var isFlipped: Bool { true }

    func load(_ urls: [URL], width: CGFloat) {
        subviews.forEach { $0.removeFromSuperview() }
        let cols = max(1, Int((width + Self.gap) / (Self.tile.width + Self.gap)))
        let rows = (urls.count + cols - 1) / cols
        setFrameSize(NSSize(width: width, height: CGFloat(rows) * (Self.tile.height + Self.gap) + Self.gap))
        for (i, url) in urls.enumerated() {
            let x = Self.gap + CGFloat(i % cols) * (Self.tile.width + Self.gap)
            let y = Self.gap + CGFloat(i / cols) * (Self.tile.height + Self.gap)
            let t = ShotTile(url: url, frame: NSRect(origin: NSPoint(x: x, y: y), size: Self.tile))
            t.onPick = { [weak self] in self?.onPick?($0) }
            addSubview(t)
        }
        scroll(NSPoint.zero)
    }
}

final class ShotTile: NSView, NSDraggingSource {
    let url: URL
    var onPick: ((URL) -> Void)?
    private let image = NSImageView()
    private var downAt: NSPoint?
    private var dragged = false

    init(url: URL, frame: NSRect) {
        self.url = url
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
        image.frame = NSRect(x: 6, y: 6, width: frame.width - 12, height: frame.height - 30)
        image.imageScaling = .scaleProportionallyUpOrDown
        let label = NSTextField(labelWithString: url.deletingPathExtension().lastPathComponent)
        label.font = .systemFont(ofSize: 10)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.frame = NSRect(x: 6, y: frame.height - 20, width: frame.width - 12, height: 14)
        addSubview(image)
        addSubview(label)
        // At most 4 decodes at once; a tile removed before its turn (panel closed) is skipped.
        Self.decoder.addOperation { [weak self, url] in
            guard self != nil else { return }
            let thumb = ShotTile.thumbnail(url)
            DispatchQueue.main.async { self?.image.image = thumb }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    private static let decoder: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 4
        q.qualityOfService = .userInitiated
        return q
    }()

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseEntered(with e: NSEvent) { layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor }
    override func mouseExited(with e: NSEvent) { layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func mouseDown(with e: NSEvent) { downAt = e.locationInWindow; dragged = false }

    override func mouseDragged(with e: NSEvent) {
        guard let start = downAt, !dragged, hypot(e.locationInWindow.x - start.x, e.locationInWindow.y - start.y) > 4 else { return }
        dragged = true
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(image.frame, contents: image.image)
        beginDraggingSession(with: [item], event: e, source: self)
    }

    override func mouseUp(with e: NSEvent) {
        defer { downAt = nil }
        if !dragged, downAt != nil { onPick?(url) }
    }

    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy] : []
    }

    nonisolated private static func thumbnail(_ url: URL) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 360,
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }
}
