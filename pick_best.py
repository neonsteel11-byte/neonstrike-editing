#!/usr/bin/env python3
"""Print loudness per 3-second part of a video.

Usage: python3 pick_best.py video.mp4 [step_seconds]
The loudest parts (largest dB numbers, less negative) are usually the action.
"""
import re
import subprocess
import sys

video = sys.argv[1]
step = int(sys.argv[2]) if len(sys.argv) > 2 else 3

probe = subprocess.run(
    ["ffprobe", "-v", "error", "-show_entries", "format=duration",
     "-of", "default=nw=1:nk=1", video],
    capture_output=True, text=True, check=True)
duration = float(probe.stdout.strip())

rows = []
for t in range(0, int(duration), step):
    p = subprocess.run(
        ["ffmpeg", "-hide_banner", "-ss", str(t), "-t", str(step), "-i", video,
         "-vn", "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True, text=True)
    m = re.search(r"mean_volume: ([-\d.]+)", p.stderr)
    if m:
        rows.append((t, float(m.group(1))))

for t, vol in rows:
    print(f"{t:4d}s  {vol:6.1f} dB")
print("\nBest parts (loudest first):")
for t, vol in sorted(rows, key=lambda r: -r[1])[:10]:
    print(f"{t:4d}s - {t + step:4d}s  {vol:6.1f} dB")
