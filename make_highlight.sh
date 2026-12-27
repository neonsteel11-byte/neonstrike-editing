#!/usr/bin/env bash
# Join action parts of a video into one highlight, with short audio/video fades
# and loudness normalization.
# Usage: ./make_highlight.sh <input.mp4> <out.mp4> <start:end> [start:end ...]
set -euo pipefail
in="$1"; out="$2"; shift 2

filters=""; n=0
for part in "$@"; do
  s="${part%%:*}"; e="${part##*:}"
  read -r len fadeout fadelen < <(python3 -c "
s, e = float('$s'), float('$e')
l = round(e - s, 3)
f = round(min(0.2, l / 2), 3)
print(l, round(max(0.0, l - f), 3), f)")
  filters+="[0:v]trim=${s}:${e},setpts=PTS-STARTPTS,fade=t=in:st=0:d=${fadelen},fade=t=out:st=${fadeout}:d=${fadelen}[v${n}];"
  filters+="[0:a]atrim=${s}:${e},asetpts=PTS-STARTPTS,afade=t=in:d=${fadelen},afade=t=out:st=${fadeout}:d=${fadelen}[a${n}];"
  n=$((n+1))
done

concat=""; for i in $(seq 0 $((n-1))); do concat+="[v${i}][a${i}]"; done
filters+="${concat}concat=n=${n}:v=1:a=1[v][acat];[acat]loudnorm=I=-18:TP=-1.5:LRA=11[a]"

ffmpeg -nostdin -y -v error -i "$in" -filter_complex "$filters" \
  -map "[v]" -map "[a]" \
  -c:v libx264 -preset veryfast -crf 21 -pix_fmt yuv420p \
  -c:a aac -b:a 160k -movflags +faststart "$out"
echo "Saved: $out"
