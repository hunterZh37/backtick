# Backtick: batch screenshot → paste anywhere

> **Amended 2026-12-03 (Hunter: "it should work anywhere").** The key rules are now the same in
> every app: ` opens the overlay at once; a second ` within 300 ms (before a drag, queue not empty)
> closes it and pastes. Terminals get escaped paths; all other apps get the files (Finder-copy
> style), so WhatsApp, Slack, Messages etc. attach the whole batch. Plain ` needs ⌥` everywhere.
> Sections below that single out Ghostty describe the original version.

Date: 2026-12-03. Status: approved by Hunter.

## Intent

Hunter feeds screenshots to Claude Code running in Ghostty. Today that is slow:
capture, find the file, drag or paste, one image at a time. Backtick turns it into
a two-key loop: press ` and drag (repeat as often as needed), then press ` twice
in Ghostty to drop the whole batch in. It must feel instant.

## Goals

- ` (in any app except Ghostty) starts a drag-to-select capture.
- Captures queue up. Any number per batch.
- ` ` (double tap) in Ghostty pastes the whole queue, then clears it.
- Each capture gets an AI-generated descriptive filename (Claude Haiku), in the background.
- Snappy: < 50 ms from ` to crosshair; < 50 ms from second ` to pasted text.

## Non-goals

- Editing or annotating screenshots.
- Cloud upload or sharing.
- Terminals other than Ghostty (bundle id `com.mitchellh.ghostty`).
- Windows/Linux.

## Anti-goals (failure even if it technically works)

- Any perceptible lag on capture or paste.
- Breaking normal backtick typing in Ghostty (a single ` must appear with no delay).
- The paste waiting on the AI.
- Losing the user's existing clipboard contents.

## Constraints

- Toolchain: Swift 5.9.2 + Command Line Tools, macOS 14.2 SDK, no Xcode. Build with
  SwiftPM and assemble the `.app` bundle with a script.
- Runs on macOS 26 (Darwin 25.5), arm64.
- Needs Accessibility permission (event tap, synthetic keys) and Screen Recording
  permission (capture). Ad-hoc code signing; permissions are tied to the bundle id
  `dev.hunter.backtick` and the signature, so rebuilds may need re-granting
  (mitigation: sign with a stable local identity if one exists).
- AI: Anthropic Messages API, model `claude-haiku-5-5`. API key from the
  `ANTHROPIC_API_KEY` env var or the macOS Keychain (prompted on first run via the menu).

## Approaches considered

1. **Native Swift menu-bar app, own capture overlay (picked).** CGEventTap for keys,
   a pre-built overlay window with a frozen screen image, ScreenCaptureKit for the
   frame grab. Fastest and fully in our control.
2. Swift app shelling out to `screencapture -i`. Simplest, native look, but a new
   process per capture adds visible lag. Rejected for snappiness.
3. Electron / Python (pynput + pyobjc). Slower startup, weaker global key handling,
   heavier. Rejected.

## Design

### Key handling (CGEventTap, session level, keyDown/keyUp)

- Key: keycode 50 (ANSI grave), no modifiers.
- Frontmost app is Ghostty:
  - First `: pass through untouched (appears instantly). Record timestamp.
  - Second ` within 300 ms of the first, and queue non-empty: swallow it, post one
    Backspace (deletes the first `), then paste. If the queue is empty, pass it through.
- Frontmost app is anything else:
  - ` (no modifiers): swallow, start capture.
  - ⌥`: swallow, post a plain ` (escape hatch to type a real backtick).
- While the overlay is open, ` and Esc cancel it.
- Tap re-enables itself if macOS disables it (timeout / user input).

### Capture

- On `: grab the full display under the mouse with ScreenCaptureKit
  (`SCScreenshotManager.captureImage`) using a pre-fetched `SCShareableContent`
  (refreshed in the background), show a borderless full-screen overlay window
  (kept allocated, just ordered front) with the frozen image, crosshair cursor and a
  dimmed-outside selection rectangle.
- Mouse-up: crop the frozen CGImage to the selection (in pixels, Retina-aware),
  write PNG to `~/Pictures/Backtick/<yyyyMMdd-HHmmss-SSS>.png`, add to queue,
  play a soft system sound, update menu-bar counter. A click without drag (< 4 px)
  cancels.
- Multi-display: capture the display containing the cursor.

### AI naming

- After save, a background task sends the PNG (downscaled to ≤ 1024 px long side,
  JPEG) to Claude Haiku with a prompt asking for a 2–5 word kebab-case name.
- On reply: sanitize, dedupe, rename the file, update the queue entry.
- If paste happens first, the timestamp path is used. Never blocks.
- No key configured → skip naming silently (menu shows "AI naming: off").

### Paste

- Build the string: queued paths, shell-escaped, space-separated, trailing space.
- Save the current pasteboard items, set the string, post ⌘V, restore the old
  pasteboard after ~150 ms. Clear the queue.

### Menu bar

- Status item: `📷` plus queue count when > 0.
- Menu: queue list (click to reveal in Finder), Clear queue, Set API key…,
  Open folder, permission status, Quit.

### Latency measurement

- Log (os_log, subsystem `dev.hunter.backtick`) the time from key event to overlay
  visible and from second ` to ⌘V posted.

## Left to the builder

- Exact overlay visuals (dim level, selection border, size readout).
- Sound choice.
- Code layout inside the package.
