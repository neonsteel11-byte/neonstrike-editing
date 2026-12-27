#!/usr/bin/env bash
# Cut one vertical Short (1080x1920) from a stream video.
# Usage: ./make_short.sh <input.mp4> <start_sec> <duration_sec> <out.mp4>
set -euo pipefail
in="$1"; start="$2"; dur="$3"; out="$4"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Get the clip audio, measure it, and raise or lower it to -18 LUFS.
ffmpeg -nostdin -y -v error -ss "$start" -t "$dur" -i "$in" -vn -c:a pcm_s16le "$tmp/a_in.wav"
bash "$script_dir/normalize_audio.sh" "$tmp/a_in.wav" "$tmp/a_out.wav" -18 -1.5

# Center crop to 9:16 at full height, then scale to 1080x1920.
ffmpeg -nostdin -y -v error -ss "$start" -t "$dur" -i "$in" -i "$tmp/a_out.wav" \
  -map 0:v:0 -map 1:a:0 \
  -vf "crop=ih*9/16:ih:(iw-ih*9/16)/2:0,scale=1080:1920:flags=lanczos" \
  -c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p \
  -c:a aac -b:a 128k -movflags +faststart "$out"
echo "Saved: $out"
