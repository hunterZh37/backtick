import CoreGraphics

/// Posts synthetic key events. Every event carries `marker`, so KeyTap ignores its own output.
enum KeySynth {
    static let marker: Int64 = 0x42_54_49_43_4B // "BTICK"

    private static let source: CGEventSource? = {
        let s = CGEventSource(stateID: .privateState)
        s?.userData = marker
        return s
    }()

    static func postBacktick() { tap(key: 50, flags: []) }
    static func postCmdV() { tap(key: 9, flags: .maskCommand) }

    private static func tap(key: CGKeyCode, flags: CGEventFlags) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            e.flags = flags
            e.setIntegerValueField(.eventSourceUserData, value: marker)
            e.post(tap: .cghidEventTap)
        }
    }
}
