import Foundation

public enum PasteFormatter {
    private static let safe = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-+,:@%")

    /// Backslash-escapes each path the way a Finder drop into a terminal does,
    /// joins with spaces, adds a trailing space.
    public static func string(for paths: [String]) -> String {
        guard !paths.isEmpty else { return "" }
        let escaped = paths.map { path in
            path.map { safe.contains($0) ? String($0) : "\\\($0)" }.joined()
        }
        return escaped.joined(separator: " ") + " "
    }
}
