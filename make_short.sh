#!/usr/bin/env bash
# Cut one vertical Short (1080x1920) from a stream video.
# Usage: ./make_short.sh <input.mp4> <start_sec> <duration_sec> <out.mp4>
set -euo pipefail
in="$1"; start="$2"; dur="$3"; out="$4"
# Center crop to 9:16, then scale to 1080x1920.
ffmpeg -y -v error -ss "$start" -t "$dur" -i "$in" \
  -vf "crop=322:572:477:0,scale=1080:1920:flags=lanczos" \
  -c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p \
  -c:a aac -b:a 128k -movflags +faststart "$out"
echo "Saved: $out"
