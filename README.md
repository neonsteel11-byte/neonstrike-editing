# NeonStrikeLive editing kit

Turn one Twitch stream or highlight into YouTube Shorts and a YouTube/Twitch long highlight.

Tools used: `yt-dlp` (download) and `ffmpeg` (cut and convert). Both are free.

## Files

- `download_twitch.sh` — download a Twitch VOD or highlight by link.
- `pick_best.py` — find the loudest (most action) 3-second parts of a video.
- `make_short.sh` — cut one vertical 1080x1920 Short (9:16) from a start time.
- `make_highlight.sh` — join several action parts into one long highlight with short fades.
- `text-templates.md` — title, description and tag rules for YouTube, Twitch and Kick.

## Steps after a stream

1. Download the stream video:
   `./download_twitch.sh https://www.twitch.tv/videos/123456789 raw.mp4`
2. Find the action parts:
   `python3 pick_best.py raw.mp4`
   It prints loudness per 3 s. The highest numbers (less negative) are the best parts.
3. Make Shorts (pick a start time from the list, 30–35 s long):
   `./make_short.sh raw.mp4 86.5 30 short1.mp4`
4. Make the highlight (start:end pairs, each part should start and end on action):
   `./make_highlight.sh raw.mp4 highlight.mp4 6:17 50:55 95:107.3`
5. Write titles, description and tags from `text-templates.md`. Check frames at each
   start and end before posting.

## Notes

- Shorts are 30–45 s and start with the action.
- The highlight ends on a gunfight, not on a walk or an empty view.
- The crop for Shorts is the center of the picture. If the game HUD sits off-center,
  change `crop=322:572:477:0` in `make_short.sh`.
