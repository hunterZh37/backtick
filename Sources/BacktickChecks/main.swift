import Foundation
import BacktickCore

var failures = 0
func check(_ cond: Bool, _ name: String) {
    if !cond { failures += 1; print("FAIL: \(name)") }
}

// MARK: Task 1 (key router: 1 tap capture, 2 taps paste, 3 taps browser; same in every app)
func press(_ r: inout KeyRouter, option: Bool = false, mods: Bool = false, rep: Bool = false,
           open: Bool = false, dragging: Bool = false, browser: Bool = false, at t: Double) -> KeyAction {
    r.handle(option: option, otherModifiers: mods, isRepeat: rep, overlayOpen: open,
             dragging: dragging, browserOpen: browser, now: t)
}
var r = KeyRouter()
check(press(&r, at: 0) == .startCapture, "` opens capture")
check(press(&r, option: true, at: 1) == .typeBacktick, "⌥` types backtick")
check(press(&r, mods: true, at: 2) == .passThrough, "⌘`/⇧` untouched")
check(press(&r, rep: true, open: true, at: 2.05) == .swallow, "autorepeat never cancels or captures")
r = KeyRouter()
_ = press(&r, at: 10)
check(press(&r, open: true, at: 10.2) == .armPaste, "double tap arms paste")
check(press(&r, at: 10.4) == .openBrowser, "triple tap opens browser")
check(press(&r, at: 10.6) == .startCapture, "fourth tap starts fresh")
r = KeyRouter()
_ = press(&r, at: 20)
check(press(&r, open: true, at: 20.5) == .cancelCapture, "slow second ` cancels overlay")
r = KeyRouter()
_ = press(&r, at: 30)
check(press(&r, open: true, dragging: true, at: 30.1) == .cancelCapture, "` mid-drag cancels, never pastes")
r = KeyRouter()
_ = press(&r, at: 40)
r.noteOtherKey()
check(press(&r, open: true, at: 40.1) == .cancelCapture, "other key between taps breaks the double tap")
r = KeyRouter()
_ = press(&r, at: 50)
check(press(&r, open: false, at: 50.1) == .armPaste, "double tap arms paste even if the overlay never opened")
r = KeyRouter()
_ = press(&r, at: 60); _ = press(&r, at: 60.2)
check(press(&r, at: 60.9) == .startCapture, "slow third tap is a new capture")
r = KeyRouter()
check(press(&r, browser: true, at: 70) == .closeBrowser, "` closes the browser")
check(PasteTarget.kind(forBundleID: "com.mitchellh.ghostty") == .paths, "ghostty gets paths")
check(PasteTarget.kind(forBundleID: "com.googlecode.iterm2") == .paths, "iterm gets paths")
check(PasteTarget.kind(forBundleID: "net.whatsapp.WhatsApp") == .files, "whatsapp gets files")
check(PasteTarget.kind(forBundleID: nil) == .files, "unknown app gets files")
check(PasteFormatter.string(for: ["/a/b-1.png", "/my dir/it's.png"]) == "/a/b-1.png /my\\ dir/it\\'s.png ", "paste escaping like a Finder drop")
check(PasteFormatter.string(for: []) == "", "empty paste")
check(NameSanitizer.clean("\"Login Error / Dialog!\"", existing: []) == "login-error-dialog", "sanitize")
check(NameSanitizer.clean("  ", existing: []) == nil, "empty name")
check(NameSanitizer.clean("a", existing: ["a"]) == "a-2", "dedupe")
check(NameSanitizer.clean(String(repeating: "x", count: 200), existing: [])!.count <= 60, "length cap")

// MARK: Task 2
do {
    let q = ShotQueue()
    let a = URL(fileURLWithPath: "/x/a.png"), b = URL(fileURLWithPath: "/x/b.png")
    let idA = q.add(a); _ = q.add(b)
    check(q.count == 2, "queue count 2")
    let renamed = URL(fileURLWithPath: "/x/login.png")
    check(q.rename(id: idA, to: renamed), "rename before drain")
    check(q.drain() == [renamed, b], "drain order + rename")
    check(q.count == 0, "drained empty")
    check(q.rename(id: idA, to: a) == false, "rename after drain is false")
    check(q.count == 0, "rename after drain keeps empty")
    var comps = DateComponents(); comps.year = 2026; comps.month = 12; comps.day = 3
    comps.hour = 9; comps.minute = 5; comps.second = 7; comps.nanosecond = 42_000_000
    let date = Calendar.current.date(from: comps)!
    check(ShotQueue.timestampName(date) == "20261203-090507-042.png", "timestamp name")
}

// MARK: Task 4
check(ShotGeometry.pixelRect(points: CGRect(x: 10, y: 20, width: 100, height: 50), screenHeight: 800, scale: 2)
      == CGRect(x: 20, y: 1460, width: 200, height: 100), "pixel rect flip + scale")
check(ShotGeometry.isClick(CGRect(x: 0, y: 0, width: 3, height: 3)), "3x3 is a click")
check(!ShotGeometry.isClick(CGRect(x: 0, y: 0, width: 4, height: 10)), "4x10 is a drag")

// MARK: Task 6
do {
    let data = NamerRequest.body(base64JPEG: "QUJD")
    let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    check(json["model"] as? String == "claude-haiku-5-5", "namer model")
    check(json["temperature"] == nil, "no sampling params on 2026-10-21")
    let content = ((json["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]]) ?? []
    let images = content.filter { $0["type"] as? String == "image" }
    let source = images.first?["source"] as? [String: Any]
    check(images.count == 1, "one image block")
    check(source?["media_type"] as? String == "image/jpeg", "jpeg media type")
    check(source?["data"] as? String == "QUJD", "image data passed through")
    check(NamerRequest.headers["anthropic-version"] == "2026-10-21", "api version header")
    let reply = #"{"stop_reason":"end_turn","content":[{"type":"text","text":"Login Error Dialog"}]}"#
    check(NamerRequest.parseName(Data(reply.utf8)) == "Login Error Dialog", "parse reply text")
    let refused = #"{"stop_reason":"refusal","content":[]}"#
    check(NamerRequest.parseName(Data(refused.utf8)) == nil, "refusal gives nil")
}

// MARK: Review fixes
do {
    check(NameSanitizer.clean("login-error.png", existing: []) == "login-error", "strip .png from reply")
    check(NameSanitizer.clean("Shot.JPEG", existing: []) == "shot", "strip .jpeg from reply")
}

// MARK: Stuck-state fix (` dead until relaunch)
do {
    // The overlay closed without telling the tap (display change, screen lock).
    var s = TapState(overlayOpen: true, dragging: true)
    check(s.reconcile(overlayVisible: false, browserVisible: false), "stale overlay flag is reported")
    check(!s.overlayOpen && !s.dragging, "stale overlay and drag flags clear")
    var router = KeyRouter()
    check(router.handle(option: false, otherModifiers: false, isRepeat: false, overlayOpen: s.overlayOpen,
                        dragging: s.dragging, browserOpen: s.browserOpen, now: 0) == .startCapture,
          "` captures again after the overlay vanished")
    // A capture was routed but the main queue has not shown the overlay yet: keep the flag.
    var pending = TapState(overlayOpen: true, startPending: true)
    check(!pending.reconcile(overlayVisible: false, browserVisible: false) && pending.overlayOpen,
          "pending capture keeps the overlay flag")
    var panel = TapState(browserOpen: true)
    check(panel.reconcile(overlayVisible: false, browserVisible: false) && !panel.browserOpen,
          "stale shots-panel flag clears")
    var live = TapState(overlayOpen: true, browserOpen: false)
    check(!live.reconcile(overlayVisible: true, browserVisible: false) && live.overlayOpen,
          "visible overlay keeps its flag")
}

// MARK: end
if failures == 0 { print("ALL CHECKS PASSED"); exit(0) } else { print("\(failures) FAILED"); exit(1) }
