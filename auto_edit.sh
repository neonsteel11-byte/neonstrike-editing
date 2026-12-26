#!/usr/bin/env bash
# One-run auto edit for a Twitch stream or highlight.
# Usage: ./auto_edit.sh <twitch-video-url> [workdir]
# Output: workdir/ with raw.mp4, short1..3.mp4, highlight_long.mp4
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"

url="${1:?usage: ./auto_edit.sh <twitch-video-url> [workdir]}"
work="${2:-auto_edit_out}"
mkdir -p "$work"
cd "$work"

echo "==> Downloading $url"
yt-dlp -o raw.mp4 "$url"

echo "==> Finding action parts"
python3 - raw.mp4 > segments.txt <<'PY'
import re, subprocess, sys
video = sys.argv[1]
step = 10
dur = float(subprocess.run(
    ["ffprobe", "-v", "error", "-show_entries", "format=duration",
     "-of", "default=nw=1:nk=1", video],
    capture_output=True, text=True).stdout.strip())

rows = []
for t in range(0, int(dur), step):
    p = subprocess.run(
        ["ffmpeg", "-hide_banner", "-ss", str(t), "-t", str(step), "-i", video,
         "-vn", "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True, text=True)
    m = re.search(r"mean_volume: ([-\d.]+)", p.stderr)
    if m:
        rows.append((t, float(m.group(1))))

def pick(rows, k, min_gap):
    chosen = []
    for t, v in sorted(rows, key=lambda r: -r[1]):
        if all(abs(t - c) >= min_gap for c, _ in chosen):
            chosen.append((t, v))
            if len(chosen) == k:
                break
    return chosen

shorts = sorted(pick(rows, 3, 120))
longs = sorted(pick(rows, 11, 60))

print("SHORTS=" + " ".join(str(t) for t, _ in shorts))
for t, _ in shorts:
    print(f"SHORT {t} 30")
long_tokens = []
for t, _ in longs:
    end = min(t + 60, dur)
    long_tokens.append(f"{t}:{int(end)}")
print("LONG=" + " ".join(long_tokens))
PY

echo "==> Making Shorts"
i=1
while IFS= read -r line; do
  s=$(echo "$line" | awk '{print $2}')
  d=$(echo "$line" | awk '{print $3}')
  ../make_short.sh raw.mp4 "$s" "$d" "short${i}.mp4"
  i=$((i+1))
done < <(grep '^SHORT ' segments.txt)

echo "==> Making long highlight"
long_args=$(grep '^LONG=' segments.txt | cut -d= -f2-)
../make_highlight.sh raw.mp4 highlight_long.mp4 $long_args

echo "==> Done"
ls -lh short*.mp4 highlight_long.mp4 2>/dev/null
echo "Segments used:"
cat segments.txt
