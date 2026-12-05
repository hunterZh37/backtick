import Foundation

public enum NameSanitizer {
    public static let maxLength = 60

    /// Turns raw model output into a safe kebab-case base name (no extension).
    /// Returns nil when nothing usable is left. Appends -2, -3, … on collision.
    public static func clean(_ raw: String, existing: Set<String>) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`")))
        for ext in [".png", ".jpg", ".jpeg"] where text.lowercased().hasSuffix(ext) {
            text = String(text.dropLast(ext.count))
        }
        var out = ""
        for ch in text.lowercased() {
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                out.append(ch)
            } else if !out.isEmpty && out.last != "-" {
                out.append("-")
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        if out.count > maxLength {
            out = String(out.prefix(maxLength))
            while out.hasSuffix("-") { out.removeLast() }
        }
        guard !out.isEmpty else { return nil }
        guard existing.contains(out) else { return out }
        var n = 2
        while true {
            let suffix = "-\(n)"
            let base = String(out.prefix(maxLength - suffix.count))
            let candidate = base + suffix
            if !existing.contains(candidate) { return candidate }
            n += 1
        }
    }
}
