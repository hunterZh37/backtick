#!/bin/zsh
# Builds docs/demo.mp4 and docs/demo.gif from the 15 s Claude Motion master.
# Usage: scripts/make-demo-gif.sh [master.mp4] [slowdown]
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${1:-docs/demo-master.mp4}"
SLOW="${2:-1.3}"   # 1.3 turns 15 s into 19.5 s

ffmpeg -loglevel error -y -i "$SRC" -vf "setpts=${SLOW}*PTS" -an \
  -c:v libx264 -pix_fmt yuv420p -crf 20 -movflags +faststart docs/demo.mp4
ffmpeg -loglevel error -y -i "$SRC" -vf "setpts=${SLOW}*PTS,fps=13,scale=900:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" \
  -loop 0 docs/demo.gif

size=$(stat -f %z docs/demo.gif)
echo "demo.mp4 $(ffprobe -v error -show_entries format=duration -of csv=p=0 docs/demo.mp4) s"
echo "demo.gif $((size / 1000)) kB"
if (( size > 10000000 )); then echo "GIF is over GitHub's 10 MB limit" >&2; exit 1; fi
