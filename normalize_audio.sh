#!/usr/bin/env bash
# Set the loudness of a WAV file with a measured gain loop and a peak limiter.
# Usage: ./normalize_audio.sh <in.wav> <out.wav> [target_lufs] [peak_dbfs]
set -euo pipefail
in="$1"; out="$2"; target="${3:--18}"; peak_db="${4:--1.5}"

measure_lufs() {
  ffmpeg -nostdin -hide_banner -i "$1" -af ebur128=framelog=quiet -f null - 2>&1 \
    | awk '/^[[:space:]]+I:/ {v=$2} END {if (v=="") v="-70.0"; print v}'
}

limit=$(python3 -c 'import sys; print(round(10**(float(sys.argv[1])/20),4))' "$peak_db")
input_i=$(measure_lufs "$in")
[ "$input_i" = "-inf" ] && input_i="-70.0"
gain=$(python3 -c 'import sys; print(round(float(sys.argv[1]) - float(sys.argv[2]),2))' "$target" "$input_i")

tmp="${out}.tmp.wav"
best="${out}.best.wav"
best_diff=999
cp "$in" "$best"
echo "  audio input: ${input_i} LUFS, target ${target} LUFS, peak ${peak_db} dB" >&2

for pass in $(seq 1 10); do
  ffmpeg -nostdin -y -v error -i "$in" \
    -af "volume=${gain}dB,alimiter=limit=${limit}:attack=5:release=80:level=disabled" \
    -c:a pcm_s16le "$tmp"
  out_i=$(measure_lufs "$tmp")
  [ "$out_i" = "-inf" ] && out_i="-70.0"
  echo "  pass ${pass}: gain ${gain} dB -> ${out_i} LUFS" >&2
  read -r close enough < <(python3 -c 'import sys
t,o,b=float(sys.argv[1]),float(sys.argv[2]),float(sys.argv[3])
d=abs(t-o)
print(1 if d<b else 0, 1 if d<=0.15 else 0)' "$target" "$out_i" "$best_diff")
  if [ "$close" = "1" ]; then
    best_diff=$(python3 -c 'import sys; print(abs(float(sys.argv[1])-float(sys.argv[2])))' "$target" "$out_i")
    cp "$tmp" "$best"
  fi
  [ "$enough" = "1" ] && break
  gain=$(python3 -c 'import sys; print(round(float(sys.argv[1]) + float(sys.argv[2]) - float(sys.argv[3]),2))' "$gain" "$target" "$out_i")
done

mv "$best" "$out"
rm -f "$tmp"
