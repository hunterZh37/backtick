import Foundation

/// How a batch is pasted into the front app.
public enum PasteTarget: Equatable {
    case paths  // terminals: escaped file paths as text (Claude Code attaches them as images)
    case files  // everything else (WhatsApp, Slack, Messages, Mail…): the image files, like a Finder copy

    public static let terminalBundleIDs: Set<String> = [
        "com.mitchellh.ghostty",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.github.wez.wezterm",
        "org.alacritty",
        "net.kovidgoyal.kitty",
        "dev.warp.Warp-Stable",
        "co.zeit.hyper",
    ]

    public static func kind(forBundleID id: String?) -> PasteTarget {
        guard let id else { return .files }
        return terminalBundleIDs.contains(id) ? .paths : .files
    }
}
