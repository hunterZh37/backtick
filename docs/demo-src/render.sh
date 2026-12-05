#!/usr/bin/env bash
# Renders the four scene files, then joins them into Backtick-demo.mp4.
# Run from anywhere: ./render.sh   (or: ./render.sh s1   to redo only scene 1, then join)
set -euo pipefail
cd "$(dirname "$0")"

python3 demo.py render "$@"

printf "file 's1.mp4'\nfile 's2.mp4'\nfile 's3.mp4'\nfile 's4.mp4'\n" > list.txt
ffmpeg -y -loglevel error -f concat -safe 0 -i list.txt -c copy -movflags +faststart Backtick-demo.part.mp4
mv Backtick-demo.part.mp4 Backtick-demo.mp4

ffprobe -v error -show_entries stream=width,height,r_frame_rate,nb_frames \
        -show_entries format=duration -of default=nw=1 Backtick-demo.mp4
