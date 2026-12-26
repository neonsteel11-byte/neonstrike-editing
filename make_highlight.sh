#!/usr/bin/env bash
# Join action parts of a video into one highlight, with short audio fades.
# Usage: ./make_highlight.sh <input.mp4> <out.mp4> <start:end> [start:end ...]
set -euo pipefail
in="$1"; out="$2"; shift 2

inputs=(); filters=""; n=0
for part in "$@"; do
  s="${part%%:*}"; e="${part##*:}"
  # ffmpeg trim takes expressions; numbers are fine.
  inputs+=("-i" "$in")
  len=$(python3 -c "print(round(float('$e')-float('$s'),3))")
  fadeout=$(python3 -c "print(max(0.0, round(float('$len')-0.2,3)))")
  filters+="[0:v]trim=${s}:${e},setpts=PTS-STARTPTS[v${n}];"
  filters+="[0:a]atrim=${s}:${e},asetpts=PTS-STARTPTS,afade=t=in:d=0.2,afade=t=out:st=${fadeout}:d=0.2[a${n}];"
  n=$((n+1))
done

concat=""; for i in $(seq 0 $((n-1))); do concat+="[v${i}][a${i}]"; done
filters+="${concat}concat=n=${n}:v=1:a=1[v][a]"

ffmpeg -y -v error -i "$in" -filter_complex "$filters" \
  -map "[v]" -map "[a]" \
  -c:v libx264 -preset veryfast -crf 21 -pix_fmt yuv420p \
  -c:a aac -b:a 160k -movflags +faststart "$out"
echo "Saved: $out"
