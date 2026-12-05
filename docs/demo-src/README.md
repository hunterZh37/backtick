# Backtick product demo: source

This folder renders the 15 second Backtick demo. The output is `Backtick-demo.mp4`: 1280x720, 30 fps, 450 frames, H.264, with no audio.

Every frame is drawn in Python with Pillow. There are no image or video assets. The code draws the windows, key caps, thumbnails and panels itself. The only external files are the fonts in `fonts/`.

## Render

```bash
cd docs/demo-src
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
./render.sh
```

`render.sh` runs these two steps:

```bash
python3 demo.py render                     # writes s1.mp4 s2.mp4 s3.mp4 s4.mp4
ffmpeg -y -loglevel error -f concat -safe 0 -i list.txt -c copy -movflags +faststart Backtick-demo.mp4
```

Other commands:

| Command | What it does |
|---|---|
| `./render.sh s1` | Renders scene 1 only (0 to 4 s), then joins it with the existing s2 to s4 files |
| `python3 demo.py stills 1.42 12.35` | Saves full size PNG frames at those times (in seconds) to check the picture without encoding |

The render takes about 10 seconds on 2 CPU cores. It uses 2 worker processes.

## Scenes

| File | Frames | Time | Content |
|---|---|---|---|
| s1.mp4 | 0 to 119 | 0 to 4 s | Beat 1: three captures, menu bar count, confirmation card |
| s2.mp4 | 120 to 239 | 4 to 8 s | Beat 2: Ghostty and `claude`, paths turn into [Image #n] |
| s3.mp4 | 240 to 329 | 8 to 11 s | Beat 3: chat app, three thumbnails, send |
| s4.mp4 | 330 to 449 | 11 to 15 s | Beat 4: frosted panel, click to paste, end card from 13.45 s |

All timings are constants near the code that uses them: `CAPS` and `INC` (captures and count), `CARD_OUT` (card fade, 3.75 to 4.0 s), `BEATS` (key presses and captions), `TYPE0`, `XF0`, `SEND0`, `P_IN`, `PASTE_T`, `END0`.

## Requirements

| Item | Version used | Notes |
|---|---|---|
| Python | 3.13.18 | Any 3.10 or later should work |
| numpy | 2.5.3 | Wallpaper gradient |
| Pillow | 13.0.0 | All drawing. Needs FreeType with PNG support for the color emoji; the official wheels have it |
| ffmpeg + ffprobe | 6.1.1 | Must include libx264. On a Mac: `brew install ffmpeg` |
| fribidi (optional) | any | `brew install fribidi`. Lets Pillow use its Raqm text layout, which is what rendered the delivered video. Without it, Pillow falls back to its basic layout and text spacing can shift by a pixel |

To check that Raqm is active:

```bash
python3 -c "from PIL import features; print(features.check('raqm'))"
```

## Fonts (bundled in `fonts/`)

| File | Used for | License |
|---|---|---|
| Inter-Regular, Medium, SemiBold, Bold (.otf) | All interface and caption text | SIL Open Font License 1.1 |
| DejaVuSansMono.ttf, DejaVuSansMono-Bold.ttf | Code, terminal, the backtick glyph on key caps | Bitstream Vera / DejaVu license |
| DejaVuSans.ttf | The ✻ glyph in the terminal | Bitstream Vera / DejaVu license |
| NotoColorEmoji.ttf | The 📷 menu bar icon (loaded at its fixed bitmap size, 109) | SIL Open Font License 1.1 |

License texts are in `fonts/licenses/`. `demo.py` loads fonts only from this folder, so no system fonts are needed.

## What only existed in the Claude sandbox

1. **The ffmpeg launcher.** In the sandbox, `ffmpeg` was a launcher that silently adjusted x264 encodes. For this video it did two things: it used `-partitions i8x8,i4x4` and it added `-x264-params stitchable=1`. Both are now written explicitly into the encode command in `demo.py`, so a stock ffmpeg on a Mac encodes with the same settings. Its other changes (a faster RGB to YUV converter, a larger input pipe, `+faststart` by default) do not change the picture. The launcher and its libraries are Linux binaries and are not included; they are not needed.
2. **The video making skill.** It held written guidance only (render one file per scene, join with `-c copy`, write to a temporary name first). It had no code, so there is nothing of it to include. All of its advice is already followed in `demo.py` and `render.sh`.
3. **Fonts.** They came from the sandbox's system folders. They are bundled here instead.

## Expected match with the delivered video

Frames drawn from this folder are pixel identical to the frames drawn for the delivered video. This was checked with `stills` at 11 points in time; the maximum difference was 0. The encoded MP4 can still differ by a few bits between x264 builds. Those differences are not visible.

## Files

```
demo.py            all drawing, timing and encoding
render.sh          render all scenes and join them
requirements.txt   pip packages
fonts/             bundled fonts and their licenses
```

## In this repo

`docs/demo-master.mp4` is the 15 s render. `scripts/make-demo-gif.sh` turns it into the slowed `docs/demo.mp4` and `docs/demo.gif` used by the README. After a render here:

```bash
cp docs/demo-src/Backtick-demo.mp4 docs/demo-master.mp4
scripts/make-demo-gif.sh
```
