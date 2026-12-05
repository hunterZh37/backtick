import AppKit
import BacktickCore
import os

@MainActor
protocol KeyTapDelegate: AnyObject {
    /// `eventTime` is the key event's uptime in nanoseconds, for latency logs.
    func keyTap(_ action: KeyAction, eventTime: UInt64)
    func escapePressed()
    /// A window closed without telling the tap; finish its cleanup (cursor, monitors).
    func tapClearedStaleState()
}

/// Global keyboard hook for the grave key (`) and Esc.
final class KeyTap {
    private static let graveKey: Int64 = 50
    private static let escKey: Int64 = 53

    weak var delegate: KeyTapDelegate?
    /// Set by the overlay while it is on screen.
    var overlayOpen: Bool { get { state.overlayOpen } set { state.overlayOpen = newValue } }
    /// Set by the overlay while the mouse is down.
    var dragging: Bool { get { state.dragging } set { state.dragging = newValue } }
    /// Set by the shots panel while it is on screen.
    var browserOpen: Bool { get { state.browserOpen } set { state.browserOpen = newValue } }
    /// Cleared by the app when it handles `.startCapture`.
    var startPending: Bool { get { state.startPending } set { state.startPending = newValue } }
    /// What is really on screen. The tap runs on the main run loop, so these may read AppKit.
    var overlayVisible: () -> Bool = { false }
    var browserVisible: () -> Bool = { false }

    private var state = TapState()
    private var watchdog: Timer?

    private var router = KeyRouter()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var swallowNextUp: Set<Int64> = []

    /// Returns false when macOS refuses the tap (no Accessibility permission).
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: CGEventMask(mask),
                                           callback: { _, type, event, info in
            let me = Unmanaged<KeyTap>.fromOpaque(info!).takeUnretainedValue()
            return me.handle(type: type, event: event)
        }, userInfo: me) else { return false }
        tap = port
        let src = CFMachPortCreateRunLoopSource(nil, port, 0)
        source = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        if watchdog == nil {
            // macOS can turn a tap off, or invalidate it, without sending tapDisabled* (seen after sleep).
            let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.checkTap() }
            RunLoop.main.add(t, forMode: .common)
            watchdog = t
        }
        return true
    }

    private func checkTap() {
        guard let port = tap else { return }
        if !CFMachPortIsValid(port) {
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            tap = nil
            source = nil
            resetKeys()
            log.notice("key tap was invalid; rebuilt=\(self.start(), privacy: .public)")
        } else if !CGEvent.tapIsEnabled(tap: port) {
            CGEvent.tapEnable(tap: port, enable: true)
            resetKeys()
            log.notice("key tap was off; turned it back on")
        }
    }

    /// Key-ups or presses may have been missed while the tap was off.
    private func resetKeys() {
        swallowNextUp.removeAll()
        router.noteOtherKey()
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            log.notice("key tap disabled by \(type == .tapDisabledByTimeout ? "timeout" : "user input", privacy: .public); turning it back on")
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            resetKeys()
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == KeySynth.marker {
            return Unmanaged.passUnretained(event)
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)

        if type == .keyUp {
            if swallowNextUp.remove(key) != nil { return nil }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }

        // Before Esc and `: a stale flag would otherwise swallow Esc in every app.
        if state.reconcile(overlayVisible: overlayVisible(), browserVisible: browserVisible()) {
            log.notice("cleared a stale overlay or panel flag")
            MainActor.assumeIsolated { delegate?.tapClearedStaleState() }
        }

        if key == Self.escKey && (overlayOpen || browserOpen) {
            swallowNextUp.insert(key)
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return nil }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.delegate?.escapePressed() } }
            return nil
        }
        guard key == Self.graveKey else {
            router.noteOtherKey()
            return Unmanaged.passUnretained(event)
        }

        let flags = event.flags
        let action = router.handle(
            option: flags.contains(.maskAlternate),
            otherModifiers: !flags.intersection([.maskCommand, .maskControl, .maskShift]).isEmpty,
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            overlayOpen: overlayOpen,
            dragging: dragging,
            browserOpen: browserOpen,
            now: ProcessInfo.processInfo.systemUptime)

        log.notice("` -> \(String(describing: action), privacy: .public) (overlay=\(self.overlayOpen, privacy: .public) drag=\(self.dragging, privacy: .public) panel=\(self.browserOpen, privacy: .public))")
        if action == .passThrough { return Unmanaged.passUnretained(event) }
        // Set at once, not when the main-queue block runs, so a fast second ` sees it.
        if action == .startCapture { overlayOpen = true; startPending = true }
        swallowNextUp.insert(key)
        if action != .swallow {
            let t = DispatchTime.now().uptimeNanoseconds
            DispatchQueue.main.async { MainActor.assumeIsolated { self.delegate?.keyTap(action, eventTime: t) } }
        }
        return nil
    }
}
