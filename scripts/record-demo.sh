#!/bin/zsh
# Records the main display for N seconds (default 25) and turns it into docs/demo.gif.
# Clear private windows first: everything on screen ends up in the public README.
set -euo pipefail
cd "${0:A:h}/.."
SECS="${1:-25}"
TMP="${TMPDIR:-/tmp}/backtick-demo"
rm -rf "$TMP"; mkdir -p "$TMP" docs
for i in 5 4 3 2 1; do echo "Recording starts in $i… switch to your demo window"; sleep 1; done
echo "● Recording ${SECS}s: press \` and drag a few times, then \` \` in a terminal, then \` \` \`"
/usr/sbin/screencapture -v -V"$SECS" -k "$TMP/demo.mov"
echo "Converting…"
ffmpeg -loglevel error -y -i "$TMP/demo.mov" \
  -vf "fps=12,scale=1000:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" \
  docs/demo.gif
ls -lh docs/demo.gif | awk '{print "wrote docs/demo.gif (" $5 ")"}'
