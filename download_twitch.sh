#!/usr/bin/env bash
# Download a Twitch VOD or highlight.
# Usage: ./download_twitch.sh <twitch-video-url> <out.mp4>
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
url="$1"
out="${2:-twitch_vod.mp4}"
yt-dlp -o "$out" "$url"
echo "Saved: $out"
