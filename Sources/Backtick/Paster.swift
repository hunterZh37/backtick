import AppKit
import BacktickCore

/// Pastes a batch into the front app through the clipboard, then puts the old clipboard back.
/// Terminals get escaped paths as text; every other app gets the files themselves.
enum Paster {
    /// Slow (Electron) apps read the clipboard late; restoring too soon pastes the old content.
    static let restoreDelay: TimeInterval = 0.8

    static func paste(_ urls: [URL], into target: PasteTarget) {
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        let t0 = DispatchTime.now().uptimeNanoseconds
        let saved = snapshot(pb)
        Latency.record("snapshot_ms", since: t0)
        pb.clearContents()
        switch target {
        case .paths:
            let item = NSPasteboardItem()
            item.setString(PasteFormatter.string(for: urls.map(\.path)), forType: .string)
            markTransient(item)
            pb.writeObjects([item])
        case .files:
            // One item per file, as Finder writes them: chat apps attach every file on ⌘V.
            // NSURL objects write every file type apps look for (public.file-url and the
            // legacy filenames list Electron apps read), exactly like a Finder copy.
            pb.writeObjects(urls as [NSURL])
        }
        let ours = pb.changeCount
        KeySynth.postCmdV()
        DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) {
            // Leave the clipboard alone if something else wrote to it meanwhile.
            guard pb.changeCount == ours else { return }
            pb.clearContents()
            if !saved.isEmpty { pb.writeObjects(saved) }
        }
    }

    /// Tells clipboard managers not to record this temporary entry.
    private static func markTransient(_ item: NSPasteboardItem) {
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
    }

    private static func snapshot(_ pb: NSPasteboard) -> [NSPasteboardItem] {
        (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }
}
