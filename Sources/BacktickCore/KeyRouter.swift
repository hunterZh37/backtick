import Foundation

/// What the app does with one press of the grave (`) key. Same rules in every app.
public enum KeyAction: Equatable {
    case passThrough    // let the key through unchanged (⌘`, ⌃`, ⇧`)
    case startCapture   // 1st tap: open the capture overlay at once
    case cancelCapture  // close the overlay without a shot
    case armPaste       // 2nd tap: close the overlay; paste unless a 3rd tap follows in the window
    case openBrowser    // 3rd tap: drop the armed paste; show the shots panel
    case closeBrowser   // ` while the shots panel is open
    case typeBacktick   // ⌥`: post a plain `
    case swallow        // key autorepeat: do nothing
}

/// Pure decision logic for the grave key. No AppKit, so it is checkable.
///
/// The 1st tap opens the overlay immediately. Taps within `tapWindow` of the previous one count up:
/// 2 taps arm a paste (the app fires it when the window ends), 3 taps open the shots panel instead.
public struct KeyRouter {
    public let tapWindow: TimeInterval
    private var lastTap: TimeInterval?
    private var count = 0

    public init(tapWindow: TimeInterval = 0.3) {
        self.tapWindow = tapWindow
    }

    /// Any other key between backticks breaks the sequence.
    public mutating func noteOtherKey() { reset() }

    private mutating func reset() { lastTap = nil; count = 0 }

    /// - Parameters:
    ///   - option: ⌥ is held (and no other modifier).
    ///   - otherModifiers: ⌘, ⌃ or ⇧ is held. ⇧` is ~, so it must pass.
    ///   - dragging: the mouse is down in the overlay.
    ///   - browserOpen: the shots panel is on screen.
    public mutating func handle(option: Bool, otherModifiers: Bool, isRepeat: Bool, overlayOpen: Bool,
                                dragging: Bool, browserOpen: Bool, now: TimeInterval) -> KeyAction {
        if otherModifiers { return .passThrough }
        if isRepeat { return .swallow }
        if option { return overlayOpen ? .swallow : .typeBacktick }
        if browserOpen { reset(); return .closeBrowser }

        let inSequence = lastTap.map { now - $0 <= tapWindow } ?? false
        count = inSequence ? count + 1 : 1
        lastTap = now

        switch count {
        case 1:
            if overlayOpen { reset(); return .cancelCapture }
            return .startCapture
        case 2:
            if dragging { reset(); return .cancelCapture }
            return .armPaste
        default:
            reset()
            return .openBrowser
        }
    }
}
