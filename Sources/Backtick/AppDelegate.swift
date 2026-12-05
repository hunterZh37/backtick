import AppKit
import BacktickCore
import os

let log = Logger(subsystem: "dev.hunter.backtick", category: "app")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, KeyTapDelegate {
    nonisolated let queue = ShotQueue()
    let keyTap = KeyTap()
    private var capturer: Capturer!
    private var overlay: Overlay!
    private var frozen: Task<CGImage, Error>?
    private var namer: Namer!
    private var shotsPanel: ShotsPanel!
    private let toast = CaptureToast()
    private var pendingPaste: DispatchWorkItem?
    private var openedScreenRecordingSettings = false
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?

    static let folder: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Pictures/Backtick", isDirectory: true)

    func applicationDidFinishLaunching(_ note: Notification) {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        queue.onChange = { [weak self] in DispatchQueue.main.async { self?.refreshTitle() } }
        refreshTitle()

        keyTap.delegate = self
        startTapWhenTrusted()
        if !Permissions.screenRecording { Permissions.promptScreenRecording() }
        setUp()
    }

    /// Hook for later tasks (capture overlay, namer) to prepare.
    func setUp() {
        DispatchQueue.global(qos: .utility).async { KeyStore.warmUp() }
        namer = Namer(queue: queue, folder: Self.folder)
        capturer = Capturer()
        overlay = Overlay()
        shotsPanel = ShotsPanel(folder: Self.folder)
        shotsPanel.onVisibilityChange = { [weak self] open in self?.keyTap.browserOpen = open }
        keyTap.overlayVisible = { [weak self] in
            MainActor.assumeIsolated { self?.overlay.isVisible ?? false }
        }
        keyTap.browserVisible = { [weak self] in
            MainActor.assumeIsolated { self?.shotsPanel.isVisible ?? false }
        }
        shotsPanel.onPick = { [weak self] url in
            guard let self else { return }
            self.shotsPanel.hide()
            guard FileManager.default.fileExists(atPath: url.path) else { NSSound.beep(); return }
            // Same release delay as a double tap, then paste the one shot.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { self.paste([url], eventTime: nil) }
        }
        overlay.onDragChange = { [weak self] down in self?.keyTap.dragging = down }
        overlay.onFinish = { [weak self] rect, screen in self?.finishCapture(rect, screen: screen) }
    }

    private func startTapWhenTrusted() {
        if Permissions.accessibility, keyTap.start() { log.notice("key tap running"); return }
        Permissions.promptAccessibility()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, Permissions.accessibility, self.keyTap.start() else { return }
                t.invalidate()
                log.notice("key tap running")
                self.refreshTitle()
            }
        }
    }

    func refreshTitle() {
        let n = queue.count
        statusItem.button?.title = n > 0 ? "📷 \(n)" : "📷"
    }

    // MARK: KeyTapDelegate


    func keyTap(_ action: KeyAction, eventTime: UInt64) {
        switch action {
        case .startCapture: startCapture(eventTime: eventTime)
        case .cancelCapture: cancelCapture()
        case .armPaste:
            pendingPaste?.cancel()
            cancelCapture()
            // Fires when the tap window ends, unless a 3rd tap opens the panel first.
            // The extra 40 ms lets the overlay give key status back, or ⌘V lands on Backtick.
            let work = DispatchWorkItem { [weak self] in self?.pasteQueue(eventTime: eventTime) }
            pendingPaste = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: work)
        case .openBrowser:
            pendingPaste?.cancel()
            pendingPaste = nil
            cancelCapture()
            shotsPanel.show()
        case .closeBrowser:
            shotsPanel.hide()
        case .typeBacktick: KeySynth.postBacktick()
        case .passThrough, .swallow: break
        }
    }

    func tapClearedStaleState() {
        overlay.cleanUpIfHidden()
        shotsPanel.cleanUpIfHidden()
    }

    func escapePressed() {
        if shotsPanel.isVisible { shotsPanel.hide() } else { cancelCapture() }
    }

    func startCapture(eventTime: UInt64) {
        keyTap.startPending = false
        pendingPaste?.cancel() // a late 3rd tap must not let an armed paste fire under a new capture
        pendingPaste = nil
        guard Permissions.screenRecording else {
            log.notice("capture refused: no Screen Recording permission")
            keyTap.overlayOpen = false
            screenRecordingMissing()
            return
        }
        guard let screen = overlay.show() else {
            log.notice("capture refused: no screen under the mouse")
            keyTap.overlayOpen = false
            return
        }
        keyTap.overlayOpen = true
        // Logged on the next run-loop turn, after the window server has the overlay.
        DispatchQueue.main.async { Latency.record("capture_ms", since: eventTime) }
        let capturer = self.capturer!
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        let scale = screen.backingScaleFactor
        frozen = Task { @MainActor in try await capturer.freeze(displayID: displayID, scale: scale) }
    }

    func cancelCapture() { overlay.cancel() }

    /// macOS only reports a new Screen Recording grant after a relaunch, so say that plainly.
    private func screenRecordingMissing() {
        NSSound.beep()
        statusItem.button?.title = "📷 ⚠︎"
        // Once per launch: opening Settings on every press would steal focus from the app you paste into.
        guard !openedScreenRecordingSettings else { return }
        openedScreenRecordingSettings = true
        Permissions.promptScreenRecording()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    private func finishCapture(_ rect: CGRect?, screen: NSScreen) {
        keyTap.overlayOpen = false
        guard let rect, let frozen else {
            log.notice("capture closed without a shot")
            self.frozen?.cancel(); self.frozen = nil; return
        }
        self.frozen = nil
        let frame = screen.frame
        Task { @MainActor in
            do {
                let image = try await frozen.value
                let scale = CGFloat(image.width) / frame.width
                let px = ShotGeometry.pixelRect(points: rect, screenHeight: frame.height, scale: scale)
                guard let crop = ShotWriter.crop(image, pixelRect: px) else { return }
                let url = Self.folder.appendingPathComponent(ShotQueue.timestampName(Date()))
                try await Task.detached(priority: .userInitiated) { try ShotWriter.writePNG(crop, to: url) }.value
                let id = self.queue.add(url)
                NSSound(named: "Pop")?.play()
                self.toast.show(image: crop, queueCount: self.queue.count, on: screen)
                self.shotSaved(id: id, url: url)
            } catch {
                log.error("capture failed: \(error.localizedDescription, privacy: .public)")
                NSSound.beep()
            }
        }
    }

    /// Hook for the namer (Task 6).
    func shotSaved(id: UUID, url: URL) { namer.name(id, url: url) }
    func pasteQueue(eventTime: UInt64) {
        pendingPaste = nil
        guard queue.count > 0 else { log.notice("paste skipped: queue empty"); return }
        guard canPaste() else { return } // keep the queue on failure
        paste(queue.drain(), eventTime: eventTime)
    }

    private func canPaste() -> Bool {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if front == Bundle.main.bundleIdentifier {
            log.notice("paste refused: Backtick is the front app")
            NSSound.beep()
            return false
        }
        return true
    }

    private func paste(_ urls: [URL], eventTime: UInt64?) {
        guard !urls.isEmpty, canPaste() else { return }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        Paster.paste(urls, into: PasteTarget.kind(forBundleID: front))
        if let eventTime { Latency.record("paste_ms", since: eventTime) }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let shots = queue.shots
        if shots.isEmpty {
            menu.addItem(withTitle: "Queue empty — press ` to capture", action: nil, keyEquivalent: "")
        } else {
            menu.addItem(withTitle: "Queued (\(shots.count)) — ` ` pastes · ` ` ` shows all shots", action: nil, keyEquivalent: "")
            for shot in shots {
                let item = NSMenuItem(title: shot.url.lastPathComponent, action: #selector(reveal(_:)), keyEquivalent: "")
                item.representedObject = shot.url
                item.target = self
                menu.addItem(item)
            }
            menu.addItem(item("Clear queue", #selector(clearQueue)))
        }
        menu.addItem(.separator())
        addExtraMenuItems(menu)
        menu.addItem(item("Open folder", #selector(openFolder)))
        menu.addItem(.separator())
        let ax = Permissions.accessibility ? "✓" : "✗"
        let sr = Permissions.screenRecording ? "✓" : "✗"
        menu.addItem(withTitle: "\(ax) Accessibility   \(sr) Screen Recording", action: nil, keyEquivalent: "")
        if !Permissions.accessibility || !Permissions.screenRecording {
            menu.addItem(item("Open Privacy settings…", #selector(openPrivacy)))
            menu.addItem(item("Relaunch Backtick (after granting)", #selector(relaunch)))
        }
        menu.addItem(.separator())
        menu.addItem(item("Quit Backtick", #selector(quit), key: "q"))
    }

    /// Hook for later tasks (AI naming items).
    func addExtraMenuItems(_ menu: NSMenu) {
        menu.addItem(withTitle: namer.isOn ? "AI naming: on" : "AI naming: off (no API key)", action: nil, keyEquivalent: "")
        menu.addItem(item(namer.isOn ? "Change API key…" : "Set API key…", #selector(setAPIKey)))
    }

    @objc private func setAPIKey() {
        let alert = NSAlert()
        alert.messageText = "Anthropic API key"
        alert.informativeText = "Used to name screenshots with Claude Haiku. Stored in your login Keychain. Leave empty to turn naming off."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn {
            KeyStore.save(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func reveal(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
    @objc private func clearQueue() { queue.clear() }
    @objc private func openFolder() { NSWorkspace.shared.open(Self.folder) }
    @objc private func openPrivacy() {
        let pane = Permissions.accessibility ? "Privacy_ScreenCapture" : "Privacy_Accessibility"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
