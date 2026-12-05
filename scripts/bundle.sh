#!/bin/zsh
# Builds build/Backtick.app. With --install, also copies it to /Applications and relaunches it.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release --product Backtick 2>&1 | grep -v "xcrun: error" | tail -2
# Sign outside ~/Desktop: Finder/iCloud add extended attributes there, which breaks codesign.
STAGE="${TMPDIR:-/tmp}/backtick-bundle"
APP="$STAGE/Backtick.app"
rm -rf "$STAGE"; mkdir -p "$STAGE" build
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path 2>/dev/null)/Backtick" "$APP/Contents/MacOS/Backtick"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# A stable identity keeps macOS permissions across rebuilds. Falls back to ad-hoc.
IDENTITY="${BACKTICK_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]] && security find-identity -p codesigning | grep -q "\"Backtick Dev\""; then
  IDENTITY="Backtick Dev"
fi
xattr -cr "$APP"
codesign --force --sign "${IDENTITY:--}" --identifier dev.hunter.backtick "$APP"
rm -rf build/Backtick.app
ditto --noextattr "$APP" build/Backtick.app
echo "built build/Backtick.app (signed: ${IDENTITY:-ad-hoc})"
if [[ "${1:-}" == "--install" ]]; then
  pkill -x Backtick || true
  for _ in {1..30}; do pgrep -x Backtick >/dev/null || break; sleep 0.1; done  # wait up to 3 s for exit
  rm -rf /Applications/Backtick.app
  ditto --noextattr "$APP" /Applications/Backtick.app
  # LaunchServices can still report the old instance (error -600); retry once.
  open /Applications/Backtick.app || { sleep 1; open /Applications/Backtick.app; }
  echo "installed /Applications/Backtick.app"
fi
