#!/usr/bin/env bash
# One-run auto edit for a Twitch stream or highlight.
# Usage: ./auto_edit.sh <twitch-video-url> [workdir]
# Output: workdir/ with raw.mp4, short1..3.mp4, highlight_long.mp4, clip_sources.txt
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"

url="${1:?usage: ./auto_edit.sh <twitch-video-url> [workdir]}"
work="${2:-auto_edit_out}"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "$work"
work="$(cd "$work" && pwd)"
cd "$work"

echo "==> Downloading $url"
yt-dlp -o raw.mp4 "$url"

echo "==> Finding action parts"
python3 - > segments.txt <<'PY'
import re, subprocess

video = "raw.mp4"
step = 10
SHORT_LEN = 30
LONG_LEN = 60
MAX_SHORTS = 3
MAX_LONG_PARTS = 11

dur = float(subprocess.run(
    ["ffprobe", "-v", "error", "-show_entries", "format=duration",
     "-of", "default=nw=1:nk=1", video],
    capture_output=True, text=True, check=True).stdout.strip())

rows = []
for t in range(0, int(dur), step):
    p = subprocess.run(
        ["ffmpeg", "-hide_banner", "-ss", str(t), "-t", str(step), "-i", video,
         "-vn", "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True, text=True)
    m = re.search(r"mean_volume: ([-\d.]+)", p.stderr)
    if m:
        rows.append((t, float(m.group(1))))
if not rows:
    rows = [(t, 0.0) for t in range(0, int(dur), step)]

def overlaps(a0, a1, b0, b1):
    return a0 < b1 and b0 < a1

def pick_parts(rows, k, part_len):
    # Pick the loudest starts. Parts must not overlap, and each part has
    # the full length unless the VOD itself is shorter than one part.
    chosen = []
    for t, v in sorted(rows, key=lambda r: -r[1]):
        start = int(t)
        end = int(min(start + part_len, dur))
        # Use full parts only. A tail part shorter than the target is not used.
        if end - start < min(part_len, dur):
            continue
        if all(not overlaps(start, end, c0, c1) for c0, c1 in chosen):
            chosen.append((start, end))
            if len(chosen) == k:
                break
    return sorted(chosen)

# Shorts: up to 3 clips of 30 s. A short VOD gets fewer clips.
n_shorts = max(1, min(MAX_SHORTS, int(dur // SHORT_LEN)))
shorts = pick_parts(rows, n_shorts, SHORT_LEN)

# Long highlight: up to 11 parts of 60 s. A short VOD gets fewer parts.
n_longs = max(1, min(MAX_LONG_PARTS, int(dur // LONG_LEN)))
longs = pick_parts(rows, n_longs, LONG_LEN)

for start, end in shorts:
    print(f"SHORT {start} {end - start}")
print("LONG=" + " ".join(f"{start}:{end}" for start, end in longs))
PY

echo "==> Making Shorts"
i=1
while read -r tag s d; do
  [ "$tag" = "SHORT" ] || continue
  "$script_dir/make_short.sh" raw.mp4 "$s" "$d" "short${i}.mp4" < /dev/null
  i=$((i+1))
done < segments.txt

echo "==> Making long highlight"
mapfile -t long_tokens < <(sed -n 's/^LONG=//p' segments.txt | tr ' ' '\n' | grep -v '^$')
"$script_dir/make_highlight.sh" raw.mp4 highlight_long.mp4 "${long_tokens[@]}"

echo "==> Writing clip sources"
seg_to_hms() {
  local t=$1
  printf '%02d:%02d:%02d' $((t/3600)) $(((t%3600)/60)) $((t%60))
}
vod_at() {
  local t=$1
  printf '%s?t=%dh%dm%ds' "${url%%\?*}" $((t/3600)) $(((t%3600)/60)) $((t%60))
}
{
  echo "VOD: $url"
  echo "VOD file: raw.mp4 (full stream, kept in this folder)"
  echo
  i=1
  while read -r tag s d; do
    [ "$tag" = "SHORT" ] || continue
    e=$((s + d))
    printf 'short%d.mp4 | %s-%s | %s\n' "$i" "$(seg_to_hms "$s")" "$(seg_to_hms "$e")" "$(vod_at "$s")"
    i=$((i+1))
  done < segments.txt
  part=1
  for tok in "${long_tokens[@]}"; do
    s="${tok%%:*}"; e="${tok##*:}"
    printf 'highlight_long.mp4 | part %d: %s-%s | %s\n' "$part" "$(seg_to_hms "$s")" "$(seg_to_hms "$e")" "$(vod_at "$s")"
    part=$((part+1))
  done
} > clip_sources.txt

echo "==> Done"
ls -lh short*.mp4 highlight_long.mp4 clip_sources.txt 2>/dev/null
echo "Segments used:"
cat segments.txt
echo "Clip sources (VOD link and time for each clip):"
cat clip_sources.txt
