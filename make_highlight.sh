#!/usr/bin/env bash
# Join action parts of a video into one highlight with direct cuts and short
# audio fades. The video does not fade to black at the cuts.
# Usage: ./make_highlight.sh <input.mp4> <out.mp4> <start:end> [start:end ...]
set -euo pipefail
in="$1"; out="$2"; shift 2
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

FADE=0.03
afilters=""; vfilters=""; ainputs=""; vinputs=""; n=0
for part in "$@"; do
  s="${part%%:*}"; e="${part##*:}"
  read -r fadeout < <(python3 -c "s,e=float('$s'),float('$e'); print(round(max(0.0,e-s-$FADE),3))")
  afilters+="[0:a]atrim=${s}:${e},asetpts=PTS-STARTPTS,afade=t=in:st=0:d=${FADE},afade=t=out:st=${fadeout}:d=${FADE}[a${n}];"
  vfilters+="[0:v]trim=${s}:${e},setpts=PTS-STARTPTS[v${n}];"
  ainputs+="[a${n}]"; vinputs+="[v${n}]"
  n=$((n+1))
done

# Build the joined audio, then set its loudness to -18 LUFS.
ffmpeg -nostdin -y -v error -i "$in" \
  -filter_complex "${afilters}${ainputs}concat=n=${n}:v=0:a=1[a]" -map "[a]" \
  -c:a pcm_s16le "$tmp/a_raw.wav"
bash "$script_dir/normalize_audio.sh" "$tmp/a_raw.wav" "$tmp/a_norm.wav" -18 -1.5

# Join the video with direct cuts (no video fade) and add the normalized audio.
ffmpeg -nostdin -y -v error -i "$in" -i "$tmp/a_norm.wav" \
  -filter_complex "${vfilters}${vinputs}concat=n=${n}:v=1:a=0[v]" \
  -map "[v]" -map 1:a:0 \
  -c:v libx264 -preset veryfast -crf 21 -pix_fmt yuv420p \
  -c:a aac -b:a 160k -movflags +faststart "$out"
echo "Saved: $out"
