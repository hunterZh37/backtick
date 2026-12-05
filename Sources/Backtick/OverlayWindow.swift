import AppKit
import BacktickCore

/// Full-screen selection overlay. A fresh panel per capture, on whichever screen is under the cursor.
/// It is see-through with a dim layer, so it can appear before the frame grab finishes.
/// Borderless panels refuse key status by default; key status is what lets the crosshair cursor show.
private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class Overlay {
    private var panel: NSPanel
    private let view = SelectionView()
    var onFinish: ((CGRect?, NSScreen) -> Void)?
    var onDragChange: ((Bool) -> Void)?
    private(set) var screen: NSScreen?
    private var cursorPushed = false

    init() {
        panel = Self.makePanel()
        view.onDragChange = { [weak self] down in self?.onDragChange?(down) }
        view.onFinish = { [weak self] rect in
            guard let self, let screen = self.screen else { return }
            self.hide()
            self.onFinish?(rect, screen)
        }
    }

    /// A long-lived panel can stop showing on screen while AppKit still reports it visible
    /// (seen after hours of use; only a relaunch fixed it). So every capture gets a fresh panel.
    private static func makePanel() -> NSPanel {
        let panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }

    var isVisible: Bool { panel.isVisible }

    /// Shows on the screen under the mouse and returns that screen.
    @discardableResult
    func show() -> NSScreen? {
        if panel.isVisible { return screen }
        let mouse = NSEvent.mouseLocation
        guard let s = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
                ?? NSScreen.main else { return nil }
        screen = s
        panel.contentView = nil
        panel.close()
        panel = Self.makePanel()
        panel.contentView = view
        panel.setFrame(s.frame, display: false)
        view.reset()
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        panel.makeFirstResponder(view)
        if !cursorPushed { NSCursor.crosshair.push(); cursorPushed = true }
        logOnScreenState(after: 0.3)
        return s
    }

    func hide() {
        guard panel.isVisible else { return }
        popCursor()
        panel.orderOut(nil)
    }

    /// The panel left the screen without hide() (display change, lock): undo what show() did.
    func cleanUpIfHidden() {
        guard !panel.isVisible else { return }
        view.reset()
        popCursor()
    }

    /// Logs what the window server shows, so a capture the user cannot see leaves evidence.
    private func logOnScreenState(after delay: TimeInterval) {
        let shown = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, shown === self.panel, shown.isVisible else { return }
            let id = CGWindowID(shown.windowNumber)
            let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as NSArray?)?
                .firstObject as? [String: Any]
            let onScreen = info?[kCGWindowIsOnscreen as String] as? Bool ?? false
            let layer = info?[kCGWindowLayer as String] as? Int ?? -1
            let alpha = info?[kCGWindowAlpha as String] as? Double ?? -1
            let occluded = !shown.occlusionState.contains(.visible)
            let screens = NSScreen.screens.map { "\($0.frame)" }.joined(separator: " ")
            let line = "overlay on screen=\(onScreen) occluded=\(occluded) layer=\(layer) alpha=\(alpha) frame=\(shown.frame) key=\(shown.isKeyWindow) screens=\(screens)"
            if onScreen && !occluded {
                log.notice("\(line, privacy: .public)")
            } else {
                log.error("overlay not showing: \(line, privacy: .public)")
            }
        }
    }

    private func popCursor() {
        if cursorPushed { NSCursor.pop(); cursorPushed = false }
    }

    func cancel() {
        guard let screen, panel.isVisible else { return }
        view.reset()
        hide()
        onFinish?(nil, screen)
    }
}

final class SelectionView: NSView {
    var onFinish: ((CGRect?) -> Void)?
    var onDragChange: ((Bool) -> Void)?
    private var start: NSPoint?
    private var current: NSPoint?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isFlipped: Bool { false }

    func reset() {
        if start != nil { onDragChange?(false) }
        start = nil; current = nil; needsDisplay = true
    }

    private var selection: CGRect? {
        guard let s = start, let c = current else { return nil }
        return CGRect(x: min(s.x, c.x), y: min(s.y, c.y), width: abs(s.x - c.x), height: abs(s.y - c.y))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with e: NSEvent) {
        start = convert(e.locationInWindow, from: nil); current = start; needsDisplay = true
        onDragChange?(true)
    }
    override func mouseDragged(with e: NSEvent) {
        current = convert(e.locationInWindow, from: nil); needsDisplay = true
    }
    override func mouseUp(with e: NSEvent) {
        current = convert(e.locationInWindow, from: nil)
        let sel = selection
        reset()
        if let sel, !ShotGeometry.isClick(sel) { onFinish?(sel) } else { onFinish?(nil) }
    }
    override func rightMouseDown(with e: NSEvent) { reset(); onFinish?(nil) }

    override func draw(_ dirty: NSRect) {
        let dim = NSBezierPath(rect: bounds)
        if let sel = selection {
            dim.append(NSBezierPath(rect: sel))
            dim.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.4).setFill()
        dim.fill()
        guard let sel = selection else { return }
        NSColor.white.setStroke()
        let border = NSBezierPath(rect: sel.insetBy(dx: -0.5, dy: -0.5))
        border.lineWidth = 1
        border.stroke()
        let scale = window?.backingScaleFactor ?? 2
        let label = "\(Int(sel.width * scale)) × \(Int(sel.height * scale))" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
            .backgroundColor: NSColor.black.withAlphaComponent(0.6),
        ]
        let y = sel.minY - 18 > 0 ? sel.minY - 18 : sel.maxY + 4
        label.draw(at: NSPoint(x: sel.minX, y: y), withAttributes: attrs)
    }
}
