# NeonStrikeLive editing kit

Turn one Twitch stream or highlight into YouTube Shorts and a YouTube/Twitch long highlight.

Tools used: `yt-dlp` (download) and `ffmpeg` (cut and convert). Both are free.

After you clone or download this folder, run `chmod +x *.sh` one time. Then the scripts can start with `./`. You can also start them with `bash`, for example `bash auto_edit.sh ...`.

## Files

- `auto_edit.sh` — one run: download the VOD, pick action parts, make Shorts, make the long highlight, and write the VOD links for each clip.
- `download_twitch.sh` — download a Twitch VOD or highlight by link.
- `pick_best.py` — find the loudest (most action) 3-second parts of a video.
- `make_short.sh` — cut one vertical 1080x1920 Short (9:16) from a start time.
- `make_highlight.sh` — join several action parts into one long highlight with direct cuts, short audio fades, and loudness normalization.
- `normalize_audio.sh` — raise or lower a WAV file to -18 LUFS with a measured gain loop and a peak limiter. `make_short.sh` and `make_highlight.sh` call it.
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
- `short1.mp4`, `short2.mp4`, `short3.mp4` — vertical 30 s Shorts from high-action parts.
- `highlight_long.mp4` — high-action parts joined, up to 11 parts, each up to 60 s.
- `segments.txt` — the start and end times the script used.
- `clip_sources.txt` — the Twitch VOD link and time for each clip. Use this link to find the clip in the VOD at any time.

How it works:

1. `yt-dlp` downloads the VOD to `raw.mp4`.
2. The script checks sound and picture motion in 0.5 s steps. It marks a part as action when both are high.
3. It picks up to 3 Shorts of 30 s and up to 11 highlight parts of up to 60 s. It picks clean 60 s parts first. If clean time is left but no full 60 s window fits, it adds shorter clean parts of 50, 40, 30 or 20 s. The parts do not overlap within each group.
4. Each clip must have action at its start and end. It checks the 1.5 s around both edges. Static screens such as the pre-round countdown map, the operator menu, downed screens, and death screens with a side portrait fail this check. It also skips windows with too much low-action time.
5. It finds death, downed, and menu screens inside the clip too. A bad screen is a still left panel (death card or menu) for 1.5 s or more, a still far-left card (short death card or killcam) for 1.5 s or more, a teal RESCUING strip on the left card, or the teal REQUEST HELP bar of a downed screen for 1 s or more. It also marks 1 s before and after each bad screen as a safety margin. A part with a bad screen inside is not used. If a VOD has no clean part of 20 s or more, the script uses the best part anyway so the highlight is not empty.
6. It calls `make_short.sh` and `make_highlight.sh` from the script folder. You can start the script from any folder.
7. It writes `clip_sources.txt` with a timed link for each clip, for example:
   `short1.mp4 | 00:00:10-00:00:40 | https://www.twitch.tv/videos/2953683725?t=0h0m10s`

Short VODs:

- The count of clips follows the VOD length: 1 clip for each full 30 s (Shorts) or 60 s (highlight part), up to the limits above.
- Every Short is 30 s. Every highlight part is up to 60 s, and a clean part can be shorter, down to 20 s. If there is no room for a clip, the script makes fewer clips.
- If a short VOD has too few parts with action at both edges, the script relaxes the edge and interior checks in steps.
- If a short VOD has too few clean Shorts, the script uses the best Shorts it has so you still get the full count. A VOD of 167 s (2:47) makes 3 Shorts and 2 clean highlight parts of 50 s.
- The script uses only clean parts and does not fill a gap with bad screens. When clean time is left but no full 60 s window fits, it uses shorter clean parts. For example, VOD 2952661774 makes 11 clean parts, from 20 s to 60 s each.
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
- `make_short.sh` and `make_highlight.sh` set audio loudness to -18 LUFS through `normalize_audio.sh`. It measures the clip, applies gain with a peak limiter, and checks again until the level is close to the target. Quiet streams come out at a normal level.
- The long highlight uses direct cuts between parts. It has 0.03 s audio fades at the joins and no video fade, so the cuts do not show a black frame.
- Keep `clip_sources.txt` with the clips. It records the VOD link and the time in the VOD for each clip.
