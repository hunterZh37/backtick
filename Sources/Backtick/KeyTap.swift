import AppKit
import BacktickCore
import os

@MainActor
protocol KeyTapDelegate: AnyObject {
    /// `eventTime` is the key event's uptime in nanoseconds, for latency logs.
    func keyTap(_ action: KeyAction, eventTime: UInt64)
    func escapePressed()
}

/// Global keyboard hook for the grave key (`) and Esc.
final class KeyTap {
    private static let graveKey: Int64 = 50
    private static let escKey: Int64 = 53

    weak var delegate: KeyTapDelegate?
    /// Set by the overlay while it is on screen.
    var overlayOpen = false
    /// Set by the overlay while the mouse is down.
    var dragging = false
    /// Set by the shots panel while it is on screen.
    var browserOpen = false

    private var router = KeyRouter()
    private var tap: CFMachPort?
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
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            swallowNextUp.removeAll() // a keyUp may have been missed while disabled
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

        if action == .passThrough { return Unmanaged.passUnretained(event) }
        // Set at once, not when the main-queue block runs, so a fast second ` sees it.
        if action == .startCapture { overlayOpen = true }
        swallowNextUp.insert(key)
        if action != .swallow {
            let t = DispatchTime.now().uptimeNanoseconds
            DispatchQueue.main.async { MainActor.assumeIsolated { self.delegate?.keyTap(action, eventTime: t) } }
        }
        return nil
    }
}
