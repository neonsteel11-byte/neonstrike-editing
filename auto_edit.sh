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
LONG_MIN = 20
LONG_STEPS = (60, 50, 40, 30, LONG_MIN)
MAX_SHORTS = 3
MAX_LONG_PARTS = 11
BIN = 0.5
MOTION_MIN = 10.0
AUDIO_MIN = -78.0
AUDIO_LOW = -80.0
LEFT_STATIC_MAX = 0.50
LEFT_BAD = 0.45
BAD_RUN = 3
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
# Color frames: downed and rescue screens show a teal bar at the bottom
# ("REQUEST HELP") or at the bottom of the left card ("RESCUING").
rgbp = subprocess.run(
    ["ffmpeg", "-nostdin", "-loglevel", "error", "-i", video,
     "-vf", f"fps={FPS},scale={W}:{H}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
    capture_output=True, check=True).stdout
FRGB = W * H * 3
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
far_static = []
all_teal = []
lb_teal = []
card_teal = []
bot_teal = []
above_teal = []
bot_luma = []
P = W * H
LW = W // 4

def teal_luma(c, x0, x1, y0, y1):
    cnt = 0
    teal = 0
    lum = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            p = (y * W + x) * 3
            r, g, b = c[p], c[p + 1], c[p + 2]
            cnt += 1
            lum += r + g + b
            if g > r + 25 and b > r + 5:
                teal += 1
    return teal / cnt, lum / (3 * cnt)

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
    # Static far-left card over 0.5 s. Death screens have a portrait card at
    # the left edge and last only 2 to 4 s, so the 1 s check above can miss
    # them.
    if j - 2 >= 0 and j < nframes:
        a = vp[(j - 1) * P:j * P]
        b = vp[(j - 2) * P:(j - 1) * P]
        c = vp[j * P:(j + 1) * P]
        cnt = 0
        for y in range(4, 32):
            base = y * W
            for x in range(0, 12):
                q = base + x
                if abs(a[q] - c[q]) <= 6 and abs(b[q] - c[q]) <= 6:
                    cnt += 1
        far_static.append(cnt / (12 * 28))
    else:
        far_static.append(0.0)
    if j < nframes:
        c = rgbp[j * FRGB:(j + 1) * FRGB]
        at, _ = teal_luma(c, 0, W, 0, H)
        lt, _ = teal_luma(c, 1, 13, 31, 34)
        ct, _ = teal_luma(c, 1, 13, 4, 30)
        bt, bl = teal_luma(c, 20, 46, 32, 34)
        av, _ = teal_luma(c, 20, 46, 28, 32)
        all_teal.append(at)
        lb_teal.append(lt)
        card_teal.append(ct)
        bot_teal.append(bt)
        above_teal.append(av)
        bot_luma.append(bl)
    else:
        all_teal.append(0.0)
        lb_teal.append(0.0)
        card_teal.append(0.0)
        bot_teal.append(0.0)
        above_teal.append(0.0)
        bot_luma.append(0.0)

# A good edge part has motion and sound, and no large static side panel.
# Countdown maps, menus, downed screens, and death screens fail this check.
sorted_rms = sorted(rms)
q90 = sorted_rms[int(0.90 * (len(sorted_rms) - 1))]
audio_floor = max(AUDIO_LOW, min(AUDIO_MIN, q90 - 15.0))
good = [mot[i] >= MOTION_MIN and rms[i] >= audio_floor and left_static[i] < LEFT_STATIC_MAX
        for i in range(n)]

# Bad screen: death, downed, or menu, also in the middle of a part.
bad = [False] * n

def mark(mask, min_len):
    i = 0
    while i < n:
        if mask(i):
            j = i
            while j + 1 < n and mask(j + 1):
                j += 1
            if j - i + 1 >= min_len:
                for k in range(i, j + 1):
                    bad[k] = True
            i = j + 1
        else:
            i += 1

# Still left panel for 1.5 s or more: death card, map menu, operator menu.
mark(lambda i: left_static[i] >= LEFT_BAD, BAD_RUN)
# Still far-left card for 1.5 s or more: short death and killcam cards.
mark(lambda i: far_static[i] >= 0.45, BAD_RUN)
# Rescue screen: teal strip at the bottom of the left card, and no teal
# smoke over the scene.
mark(lambda i: lb_teal[i] >= 0.25 and card_teal[i] < 0.10
     and all_teal[i] < 0.10, 2)
# Downed screen: teal REQUEST HELP bar at the bottom center, dark bar area,
# and no teal field above it. This keeps teal smoke and vehicles out.
mark(lambda i: bot_teal[i] >= 0.12 and above_teal[i] < 0.10
     and bot_luma[i] < 100 and all_teal[i] < 0.20, 2)

# Add a 1 s margin around each bad screen, so a cut cannot land right next
# to it.
padded = list(bad)
for i in range(n):
    if bad[i]:
        for k in range(max(0, i - 2), min(n, i + 3)):
            padded[k] = True
bad = padded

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
bp = [0]
for x in score:
    sp.append(sp[-1] + x)
for x in good:
    gp.append(gp[-1] + (1 if x else 0))
for x in bad:
    bp.append(bp[-1] + (1 if x else 0))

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

def build_candidates(length, min_frac, strict, clean):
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
        # A clean part has no death, downed, or menu screen inside.
        if clean and bp[i1] - bp[i0] > 0:
            continue
        g = (gp[i1] - gp[i0]) / (i1 - i0)
        if g < min_frac:
            continue
        sc = (sp[i1] - sp[i0]) / (i1 - i0)
        out.append((sc, s, e))
    out.sort(key=lambda x: -x[0])
    return out

def collect_parts(length, count, clean):
    # Try the strict checks first. If a very short VOD has too few good parts,
    # relax the edge and interior checks in steps.
    tiers = [(GOOD_FRACTION, True), (0.60, True), (0.45, False), (0.20, False)]
    best = []
    for min_frac, strict in tiers:
        chosen = []
        for sc, s, e in build_candidates(length, min_frac, strict, clean):
            if all(s >= ce or e <= cs for cs, ce in chosen):
                chosen.append((s, e))
                if len(chosen) == count:
                    break
        if len(chosen) > len(best):
            best = chosen
        if len(chosen) == count:
            break
    return sorted(best)

def collect_long_clean(count):
    # Clean 60 s parts come first. When clean time is left but no full 60 s
    # clean window fits, add shorter clean parts down to LONG_MIN seconds.
    tiers = [(GOOD_FRACTION, True), (0.60, True), (0.45, False), (0.20, False)]
    chosen = []
    for min_frac, strict in tiers:
        for length in LONG_STEPS:
            if len(chosen) >= count:
                break
            for sc, s, e in build_candidates(length, min_frac, strict, True):
                if len(chosen) >= count:
                    break
                if all(s >= ce or e <= cs for cs, ce in chosen):
                    chosen.append((s, e))
        if len(chosen) >= count:
            break
    return sorted(chosen)

def pick_parts(length, count, fallback_short, fallback_empty):
    # Clean parts come first. Use parts with bad screens only as a last resort:
    # Shorts when the VOD has too few clean Shorts, and one highlight when the
    # VOD has no clean part at all.
    clean_pick = collect_parts(length, count, True)
    need_fallback = ((fallback_short and len(clean_pick) < count)
                     or (fallback_empty and not clean_pick))
    if need_fallback:
        dirty_pick = collect_parts(length, count, False)
        if len(dirty_pick) > len(clean_pick):
            clean_pick = dirty_pick
    return clean_pick

def pick_long_parts(count):
    clean_pick = collect_long_clean(count)
    if not clean_pick:
        dirty_pick = collect_parts(LONG_LEN, count, False)
        if len(dirty_pick) > len(clean_pick):
            clean_pick = dirty_pick
    return clean_pick

n_shorts = max(1, min(MAX_SHORTS, int(dur // SHORT_LEN))) if dur >= SHORT_LEN else 1
n_longs = max(1, min(MAX_LONG_PARTS, int(dur // LONG_LEN))) if dur >= LONG_LEN else 1
shorts = pick_parts(SHORT_LEN, n_shorts, True, True)
longs = pick_long_parts(n_longs)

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
