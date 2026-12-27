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
import re, subprocess, math, array

video = "raw.mp4"
SHORT_LEN = 30
LONG_LEN = 60
MAX_SHORTS = 3
MAX_LONG_PARTS = 11
BIN = 0.5
MOTION_MIN = 10.0
AUDIO_MIN = -78.0
AUDIO_LOW = -80.0
LEFT_STATIC_MAX = 0.50
GOOD_FRACTION = 0.75

dur = float(subprocess.run(
    ["ffprobe", "-v", "error", "-show_entries", "format=duration",
     "-of", "default=nw=1:nk=1", video],
    capture_output=True, text=True, check=True).stdout.strip())

# Motion: mean pixel change per frame, at 4 frames per second on a small picture.
W, H, FPS = 64, 36, 4
vp = subprocess.run(
    ["ffmpeg", "-nostdin", "-loglevel", "error", "-i", video,
     "-vf", f"fps={FPS},scale={W}:{H}", "-f", "rawvideo", "-pix_fmt", "gray", "-"],
    capture_output=True, check=True).stdout
nframes = len(vp) // (W * H)
diffs = [0.0] * nframes
prev = None
for i in range(nframes):
    fr = vp[i * W * H:(i + 1) * W * H]
    if prev is not None:
        diffs[i] = sum(abs(a - b) for a, b in zip(fr, prev)) / (W * H)
    prev = fr

# Sound: RMS level in dB for each half second.
ap = subprocess.run(
    ["ffmpeg", "-nostdin", "-loglevel", "error", "-i", video,
     "-vn", "-ac", "1", "-ar", "8000", "-f", "s16le", "-"],
    capture_output=True, check=True).stdout
samples = array.array("h")
samples.frombytes(ap)
SR = 8000
PER = SR // 2

n = max(1, int(dur / BIN))
rms = []
mot = []
left_static = []
P = W * H
LW = W // 4
for i in range(n):
    s = samples[i * PER:(i + 1) * PER]
    if s:
        r = math.sqrt(sum(x * x for x in s) / len(s)) / 32768.0
        rms.append(20 * math.log10(r + 1e-9))
    else:
        rms.append(-100.0)
    vals = diffs[i * 2:(i + 1) * 2]
    mot.append(sum(vals) / len(vals) if vals else 0.0)
    # Static part of the left quarter of the picture over 1 second.
    # Menus, downed screens, and death screens with a killer portrait on the
    # side leave a large still panel there while the game picture moves.
    j = 2 * i
    if j - 4 >= 0 and j < nframes:
        a = vp[(j - 4) * P:(j - 3) * P]
        b = vp[(j - 2) * P:(j - 1) * P]
        c = vp[j * P:(j + 1) * P]
        cnt = 0
        for y in range(H):
            base = y * W
            for x in range(LW):
                q = base + x
                if abs(a[q] - c[q]) <= 8 and abs(b[q] - c[q]) <= 8:
                    cnt += 1
        left_static.append(cnt / (LW * H))
    else:
        left_static.append(0.0)

# A good edge part has motion and sound, and no large static side panel.
# Countdown maps, menus, downed screens, and death screens fail this check.
sorted_rms = sorted(rms)
q90 = sorted_rms[int(0.90 * (len(sorted_rms) - 1))]
audio_floor = max(AUDIO_LOW, min(AUDIO_MIN, q90 - 15.0))
good = [mot[i] >= MOTION_MIN and rms[i] >= audio_floor and left_static[i] < LEFT_STATIC_MAX
        for i in range(n)]

# Score each half second: loud sound plus clear motion.
lo_r = sorted_rms[int(0.10 * (len(sorted_rms) - 1))]
hi_r = q90
score = []
for i in range(n):
    a = 0.0 if hi_r <= lo_r else max(0.0, min(1.0, (rms[i] - lo_r) / (hi_r - lo_r)))
    m = max(0.0, min(1.0, mot[i] / 40.0))
    score.append(0.6 * a + 0.4 * m)
sp = [0.0]
gp = [0]
for x in score:
    sp.append(sp[-1] + x)
for x in good:
    gp.append(gp[-1] + (1 if x else 0))

def edge_ok(s, e, strict):
    # Check 0.5 s before the start through 1 s after it, and the last 1 s
    # through 0.5 s after the end. Action must be present on both sides.
    si = int(round(s / BIN))
    ei = int(round(e / BIN))
    idxs = list(range(si - 1, si + 3)) + list(range(ei - 2, ei + 2))
    if strict and any(i < 0 or i >= n for i in idxs):
        return False
    inside = [i for i in idxs if 0 <= i < n]
    return bool(inside) and all(good[i] for i in inside)

def build_candidates(length, min_frac, strict):
    eff = min(length, dur)
    if dur <= length + 1e-6:
        starts = [0]
    else:
        starts = range(0, int(dur - length) + 1)
    out = []
    for s in starts:
        e = s + eff
        if not edge_ok(s, e, strict):
            continue
        i0 = max(0, min(n, int(round(s / BIN))))
        i1 = max(0, min(n, int(round(e / BIN))))
        if i1 <= i0:
            continue
        g = (gp[i1] - gp[i0]) / (i1 - i0)
        if g < min_frac:
            continue
        sc = (sp[i1] - sp[i0]) / (i1 - i0)
        out.append((sc, s, e))
    out.sort(key=lambda x: -x[0])
    return out

def pick_parts(length, count):
    # Try the strict checks first. If a very short VOD has too few good parts,
    # relax the edge and interior checks in steps.
    tiers = [(GOOD_FRACTION, True), (0.60, True), (0.45, False), (0.20, False)]
    best = []
    for min_frac, strict in tiers:
        chosen = []
        for sc, s, e in build_candidates(length, min_frac, strict):
            if all(s >= ce or e <= cs for cs, ce in chosen):
                chosen.append((s, e))
                if len(chosen) == count:
                    break
        if len(chosen) > len(best):
            best = chosen
        if len(chosen) == count:
            break
    return sorted(best)

n_shorts = max(1, min(MAX_SHORTS, int(dur // SHORT_LEN))) if dur >= SHORT_LEN else 1
n_longs = max(1, min(MAX_LONG_PARTS, int(dur // LONG_LEN))) if dur >= LONG_LEN else 1
shorts = pick_parts(SHORT_LEN, n_shorts)
longs = pick_parts(LONG_LEN, n_longs)

for start, end in shorts:
    print(f"SHORT {int(round(start))} {int(round(end - start))}")
print("LONG=" + " ".join(f"{int(round(s))}:{int(round(e))}" for s, e in longs))
PY

echo "==> Making Shorts"
i=1
while read -r tag s d; do
  [ "$tag" = "SHORT" ] || continue
  bash "$script_dir/make_short.sh" raw.mp4 "$s" "$d" "short${i}.mp4" < /dev/null
  i=$((i+1))
done < segments.txt

echo "==> Making long highlight"
mapfile -t long_tokens < <(sed -n 's/^LONG=//p' segments.txt | tr ' ' '\n' | grep -v '^$')
bash "$script_dir/make_highlight.sh" raw.mp4 highlight_long.mp4 "${long_tokens[@]}"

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
