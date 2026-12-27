# NeonStrikeLive editing kit

Turn one Twitch stream or highlight into YouTube Shorts and a YouTube/Twitch long highlight.

Tools used: `yt-dlp` (download) and `ffmpeg` (cut and convert). Both are free.

After you clone or download this folder, run `chmod +x *.sh` one time. Then the scripts can start with `./`. You can also start them with `bash`, for example `bash auto_edit.sh ...`.

## Files

- `auto_edit.sh` — one run: download the VOD, pick action parts, make Shorts, make the long highlight, and write the VOD links for each clip.
- `download_twitch.sh` — download a Twitch VOD or highlight by link.
- `pick_best.py` — find the loudest (most action) 3-second parts of a video.
- `make_short.sh` — cut one vertical 1080x1920 Short (9:16) from a start time.
- `make_highlight.sh` — join several action parts into one long highlight with short fades and loudness normalization.
- `text-templates.md` — title, description and tag rules for YouTube, Twitch and Kick.

## One-run auto edit

```
./auto_edit.sh <twitch-video-url> [workdir]
```

Example:

`./auto_edit.sh https://www.twitch.tv/videos/2953683725 auto_edit_out`

If the file is not executable, use `bash auto_edit.sh https://www.twitch.tv/videos/2953683725 auto_edit_out`.

The folder `auto_edit_out` is the default. The script makes it, then puts these files in it:

- `raw.mp4` — the full VOD. It stays in the folder.
- `short1.mp4`, `short2.mp4`, `short3.mp4` — vertical 30 s Shorts from the loudest parts.
- `highlight_long.mp4` — the loudest parts joined, up to 11 parts of 60 s each.
- `segments.txt` — the start and end times the script used.
- `clip_sources.txt` — the Twitch VOD link and time for each clip. Use this link to find the clip in the VOD at any time.

How it works:

1. `yt-dlp` downloads the VOD to `raw.mp4`.
2. The script checks loudness in 10 s steps. Less negative dB means more action.
3. It picks up to 3 Shorts of 30 s and up to 11 highlight parts of 60 s. The parts do not overlap.
4. It calls `make_short.sh` and `make_highlight.sh` from the script folder. You can start the script from any folder.
5. It writes `clip_sources.txt` with a timed link for each clip, for example:
   `short1.mp4 | 00:00:10-00:00:40 | https://www.twitch.tv/videos/2953683725?t=0h0m10s`

Short VODs:

- The count of clips follows the VOD length: 1 clip for each full 30 s (Shorts) or 60 s (highlight part), up to the limits above.
- Every Short is 30 s and every highlight part is 60 s. A short piece at the end of the VOD is not used. If there is no room for a full clip, the script makes fewer clips.
- A VOD of 167 s (2:47) can make 3 Shorts and 2 highlight parts.
- A VOD shorter than 30 s makes one Short of the full VOD length.

Check the result before posting: look at frames at the start and end of each clip, and set the title, description and tags from `text-templates.md`.

## Steps after a stream (manual)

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
- The crop for Shorts is the center of the picture at full height. It fits any input size. If the game HUD sits off-center, change the `crop=` part in `make_short.sh`.
- `make_short.sh` and `make_highlight.sh` set audio loudness to -18 LUFS. Quiet streams come out at a normal level.
- Keep `clip_sources.txt` with the clips. It records the VOD link and the time in the VOD for each clip.
