# Backtick

Screenshot with `` ` ``. Paste the whole batch with `` ` `` `` ` ``, in any app.

![Backtick demo](docs/demo.gif)

Same keys in every app:

| Key | What happens |
|---|---|
| `` ` `` | Crosshair appears at once. Drag to capture. The shot joins the queue (`📷 N` in the menu bar). |
| `` ` `` `` ` `` (within 300 ms) | Pastes the whole queue into the front app, then clears it. Fires 300 ms after the 2nd tap. |
| `` ` `` `` ` `` `` ` `` | Opens a floating panel of recent shots over the current app (no app switch). Click a shot to paste it, drag it to drop it. Esc, `` ` `` or a click outside closes it. |
| `⌥` `` ` `` | Types a real backtick. |
| `Esc`, `` ` `` again later, click, right-click | Cancels a capture. |

What the paste puts in:
- **Terminals** (Ghostty, Terminal, iTerm2, WezTerm, Alacritty, kitty, Warp, Hyper): the file paths as text. Claude Code attaches them as images.
- **Every other app** (WhatsApp, Slack, Messages, Mail, Notes…): the image files themselves, the same as a Finder copy, so all shots attach at once.

Shots are saved to `~/Pictures/Backtick/`. With an API key, Claude Haiku 5.5 renames each one
in the background (for example `login-error-dialog.png`). A shot pasted before its name arrives
keeps its timestamp name.

## Build and install

```sh
scripts/bundle.sh --install    # builds, signs, copies to /Applications, launches
swift run BacktickChecks       # logic checks; prints ALL CHECKS PASSED
scripts/latency.sh 10          # median capture/paste latency from the last 10 minutes
```

Needs Swift 5.9+ (Command Line Tools are enough) and macOS 14+.

## Permissions

On first launch macOS asks for **Accessibility** (to read the backtick key and send ⌘V) and
**Screen Recording** (to capture). Grant both in System Settings → Privacy & Security, then quit
and reopen Backtick from the 📷 menu.

`bundle.sh` signs with a local self-signed identity named `Backtick Dev` (login Keychain) when it
exists, so macOS keeps the permissions across rebuilds. Without it the build is ad-hoc signed and
each rebuild needs the permissions granted again. To create the identity on a new Mac: Keychain
Access → Certificate Assistant → Create a Certificate, name `Backtick Dev`, type Code Signing.

## API key

📷 menu → **Set API key…**. Stored in the login Keychain. Without a key, naming is off and
everything else works.
