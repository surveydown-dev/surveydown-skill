# Record a video of a survey walkthrough

Render a surveydown survey locally, drive a **visible** browser through it
answering every question, and capture the whole thing as an `.mp4`. Useful for
templates that can't be deployed online (e.g. a host free-tier is exhausted)
but still need a demo people can watch.

This reuses surveydown's own browser-automation test helpers
(`surveydown/tests/manual/helpers.R`) as the interaction engine, so every
question type is driven the same way the package's own tests drive it.

## How it works

```
record-video/
├── record-walkthrough.R          # orchestrator (entry point)
├── thumbnail.R                   # remake a video's poster thumbnail
├── lib/
│   ├── helpers.R                 # headed Chrome + ChromeRemote + input drivers
│   ├── record.R                  # ffmpeg avfoundation screen capture
│   └── finish.R                  # web compression + poster thumbnail
└── walkthroughs/
    └── reactive_drilldown.R      # per-template answer script
```

The generated `video-recording.mp4` and its poster `video-thumbnail.png` are written **into the template folder** they document (e.g. `templates/template_reactive_drilldown/video-recording.mp4`), not under the skill.

The orchestrator:

1. **Boots the survey** (`shiny::runApp` in a background R process). The first
   run renders `survey.qmd`, which can take ~60s.
2. **Opens a visible Chrome window** and attaches chromote to it. chromote
   normally launches Chrome *headless*; it can't be made headed directly
   (`chrome_headless_mode()` always injects a `--headless` flag). So instead we
   launch Chrome ourselves with `--remote-debugging-port` and connect via
   chromote's `ChromeRemote` class. The window is launched at a fixed
   position/size so the recording can be cropped to just the browser. We also
   call `Emulation.clearDeviceMetricsOverride` (chromote applies a default
   992px viewport that would otherwise leave white space on the right) and
   close the leftover `about:blank` launch tab.
   It also injects an **overlay cursor** (`lib/cursor.js`): a visible arrow
   that glides to each control with a click ripple, since CDP-synthesized
   clicks don't move the real OS pointer.
3. **Starts the screen recorder** (`ffmpeg -f avfoundation`), cropped to the
   browser window's device-pixel bounds. The window is a 16:9 shape
   (1280×720 → 2560×1440 video).
4. **Runs the walkthrough script**, which answers each question using the
   helper drivers, pausing where a survey is reactive (later answers depend on
   earlier ones).
5. **Stops recording** (SIGINT so ffmpeg finalizes the mp4) and tears down the
   browser and app.
6. **Finishes the video** (`lib/finish.R`), only when the run had no errors: compresses the raw capture to 1080p (CRF 25, faststart), which keeps it well under jsDelivr's 20 MB limit, writes it over `video-recording.mp4`, and makes `video-thumbnail.png` from its first frame. The screen is captured to a temporary file, so a failed run leaves the previous video and thumbnail in place.

## Requirements (macOS)

- **Google Chrome** at `/Applications/Google Chrome.app` (vanilla Chromium
  build; Safari and ChatGPT Atlas do **not** work — see Notes).
- **R packages**: `chromote`, plus whatever the survey's `app.R` loads
  (`surveydown`, and e.g. `tidyverse` for the drilldown template).
- **Quarto** (to render `survey.qmd`).
- **ffmpeg** (`brew install ffmpeg`).
- **Screen Recording permission** for the app that runs this script (Terminal,
  iTerm, Positron, VS Code, …). Grant it under *System Settings → Privacy &
  Security → Screen Recording*, then **fully quit and reopen** that app — the
  permission only takes effect after a restart. Symptom if missing: ffmpeg
  hangs with no output file (it receives zero frames).

## Usage

From the `record-video/` directory:

```bash
Rscript record-walkthrough.R \
  ../../templates/template_reactive_drilldown \
  walkthroughs/reactive_drilldown.R
```

Arguments: `<template_dir> <walkthrough.R> [out.mp4] [app_port] [debug_port]`.
If `out.mp4` is omitted it defaults to `<template_dir>/video-recording.mp4` (the video lives next to the survey it documents). The thumbnail is always `video-thumbnail.png` next to the video. Ports default to 8200/9222.

## Adding a walkthrough for another template

Each survey has different question IDs and types, so the **answer script** is
bespoke; everything under it (`lib/`) is reusable. To add one:

1. Open the template's `survey.qmd` / `app.R` and note each question's `id`,
   `type`, and (for `select`/`mc`) its option values, plus the page IDs.
2. Copy `walkthroughs/reactive_drilldown.R` to
   `walkthroughs/<template_name>.R` and replace the body with the right calls.

Available helper drivers (one per question type), all keyed by question `id`:

| Question type | Helper call |
|---|---|
| `mc`, `mc_multiple`, `mc_buttons`, image choice | `click('input[name="<id>"][value="<v>"]')` |
| `text`, `numeric`, `textarea` | `set_text("<id>", "<v>")` |
| `select` | `set_select("<id>", "<v>")` |
| `slider` (text options) | `set_slider("<id>", <1-based position>)` |
| `slider_numeric` | `set_slider_numeric("<id>", <v>)` |
| `slider_numeric` range | `set_slider_range("<id>", <from>, <to>)` |
| `date` | `set_date("<id>", "yyyy-mm-dd")` |
| `daterange` | `set_daterange("<id>", "yyyy-mm-dd", "yyyy-mm-dd")` |
| next button | `click("#<page_id>_next")` |

Other useful helpers: `body_has("text")`, `visible("<id>")`, `present("<sel>")`,
`js("<expr>")`, `pause()` to pace the video and let reactive questions
re-render, and `reload(wait=)` to refresh the page into a **fresh survey
session** (re-injects the overlay cursor automatically).

### Multi-session walkthroughs (e.g. live polling)

Some templates are about what happens *across* respondents, not a single
run-through. `template_live_polling` (mode `database`) shows a histogram that
refreshes every 5s from the DB, so its walkthrough
(`walkthroughs/live_polling.R`) runs **three sessions back to back**: each casts
one random vote, advances to the results page, and **holds past one full refresh
cycle** (a functional `Sys.sleep()`, not a time-factor-scaled `pause()`, because
the 5s DB refresh is a hard real-time constraint) so the live histogram redraws
with the new vote. Between sessions it calls `reload()` — with `use-cookies:
false` each reload starts a brand-new Shiny session on the first page, so the
viewer watches the histogram grow vote by vote. Database credentials come from
the template's git-ignored `.env`; the recorder never touches it.

> **Do not call `shot()` / `b$screenshot()` while recording.** chromote applies
> a device-metrics override to capture a screenshot, which briefly reflows the
> page to a tiny emulated viewport (dark fill around it) — a visible blink in
> the video. `shot()` is fine only for offline debugging when not recording.

## Notes and limitations

- **Dropdowns are shown opening.** `set_select()` opens the selectize dropdown,
  moves the cursor onto the chosen option and highlights it in blue (so the
  viewer sees the pick), then selects it. Pass `show = FALSE` to set silently.
- **Overlay cursor, not a real one.** The arrow and click ripple are an
  injected overlay (`lib/cursor.js`), because CDP clicks don't move the real
  macOS pointer. Drives off `window.__sdMove()` / `window.__sdRipple()`.
- **16:9 output.** The browser window is launched at a 16:9 size, so cropping
  to the window yields a 16:9 video. Long dropdowns are capped to scroll
  internally (via injected CSS) so they don't spill off the shorter viewport.
- **Global time factor.** Every demo-pacing pause runs through `pause()`, which
  scales it by `SD_TIME_FACTOR` (default `0.8` — ~20% quicker than baseline
  `1.0`). Functional waits (page load, ffmpeg init, polling) are not scaled.
  Override per run by exporting `SD_TIME_FACTOR=1.0` (slower) or `0.5` (faster)
  before calling the script, or setting the `SD_TIME_FACTOR` global in R.
- **Inputs scroll into view (smoothly).** Every driver (`click`, `set_text`,
  `set_select`, sliders, dates) smooth-scrolls its question to the center,
  waits for the scroll animation to settle (`wait_scroll_settled()`), then
  glides the cursor onto it before acting — so the working location is always
  on camera and the scroll reads as a smooth pan, not a jump.
- **Quick Look-friendly encoding.** `lib/record.R` encodes constant 30fps
  (`-fps_mode cfr -r 30`; ffmpeg 9 dropped the older `-vsync`) with a keyframe every ~0.5s
  (`-g 15 -keyint_min 15 -sc_threshold 0`). macOS Quick Look (Space preview)
  seeks by keyframe without decoding forward, so sparse keyframes (libx264's
  default ~8s) made it show stale, half-decoded frozen frames; frequent
  keyframes + CFR fix that. Full players (IINA/mpv) were never affected.
- **A UTF-8 locale for the app.** The survey app is started with `LANG`/`LC_ALL` set to `en_US.UTF-8`. Started from a shell with no locale (the C locale), knitr writes accented text such as "Adélie" as "Ad<U+00E9>lie".
- **No sign-in chip.** The throwaway Chrome profile sets `signin.allowed` (and `signin.allowed_on_next_startup`, which Chrome copies over it at launch) to false, so a new profile's "Sign in to Chrome?" chip stays out of the toolbar.
- **Keep other windows off the browser.** The capture is a fixed area of the screen, so a window moved or opened over the Chrome window is recorded too. Look through the finished video (a few frames from `ffmpeg -ss <t>`) before publishing it.
- **Launch URL parameters.** Set `SD_URL_QUERY` (e.g.
  `SD_URL_QUERY="?id_a=a123&id_b=b234&id_c=c345"`) to start the survey with a
  query string present when the Shiny session connects (`sd_get_url_pars()`
  reads it once). Used by `external_redirect`, whose walkthrough fires the
  redirect so the real target page opens with the parameters/`status` in the
  address bar. (The browser address bar is chrome, not page DOM, so it can't be
  scripted — but the full URL is visible after the redirect navigates.)
- **Reactive surveys need pacing.** When a later question's options depend on an
  earlier answer (the drilldown's `model` depends on `make`), `pause(~2s)` after
  the controlling answer so the dependent question re-renders before you set it
  (the `pause()` value is itself scaled by the time factor).
- **Why not Safari or ChatGPT Atlas?** Safari is WebKit and speaks no Chrome
  DevTools Protocol. ChatGPT Atlas is a productized Chromium that ignores
  `--headless`/`--remote-debugging-port` and exposes no CDP endpoint. chromote
  needs a vanilla Chrome/Chromium.
- **macOS only** as written (the recorder uses `avfoundation`). Porting to
  Linux/Windows means swapping the ffmpeg input in `lib/record.R`
  (`x11grab` / `gdigrab`).

## Publishing the recording in a GitHub README

Once the `.mp4` is committed to a template repo, the goal is to show it in that
repo's `README.md` so people can **click and play** it. GitHub makes this
surprisingly hard. Here is what works, what doesn't, and why.

### What does NOT work (and why)

- **`<video src="…">` in the README.** GitHub's markdown sanitizer **strips**
  any `<video>` tag whose `src` is not a GitHub *user-attachments* upload URL.
  A tag pointing at a committed file (raw or blob URL) is removed entirely —
  you just see the surrounding text/link, no player.
- **Linking to the `raw` URL**
  (`raw.githubusercontent.com/<owner>/<repo>/main/video-recording.mp4`). It is
  served as `Content-Type: application/octet-stream` with `X-Content-Type-Options:
  nosniff`, so browsers **download** it instead of playing it.
- **Linking to the `blob` URL**
  (`github.com/<owner>/<repo>/blob/main/video-recording.mp4`). GitHub's blob
  viewer **size-caps** committed videos and falls back to the code viewer with
  *"we can't show files that are this big right now."*
- **A true inline player embedded *in* the README** is only possible by
  **manually drag-dropping** the file into the GitHub web README editor, which
  uploads it as an attachment and inserts a `user-attachments` URL that GitHub
  renders as a `<video>` player. This **cannot be scripted** (no public API).

### What works: a poster thumbnail linking to jsDelivr

The reliable, fully-automated approach is a **clickable poster image** that links
to the **jsDelivr CDN**. jsDelivr mirrors public GitHub repos and serves the file
with the correct `Content-Type: video/mp4`, so clicking the poster opens the
video and **plays it in a new browser tab**.

README markup (for a **Video** template; for a **Demo** template put this section
*below* the existing `### 🟢 Demo` live-link section):

```markdown
### 🎬 Walkthrough Recording

[![Walkthrough recording](video-thumbnail.png)](https://cdn.jsdelivr.net/gh/<owner>/<repo>@main/video-recording.mp4)
```

- The **poster** (`video-thumbnail.png`) is referenced with a **relative path** so
  GitHub renders it inline; only the **link target** uses the absolute jsDelivr
  URL.
- This is *not* an in-page player — it opens a new tab. That tradeoff is the price
  of full automation (see the user-attachments note above for the only in-page
  alternative).

### The poster thumbnail

The recorder makes it after each run: the **first frame** of the recording (it shows the template title) at 1280×720 with a **centered play button**, saved as PNG. To remake it for an existing video:

```bash
Rscript thumbnail.R ../../templates/<template>/video-recording.mp4
```

### jsDelivr gotchas

- **20 MB hard limit per file.** Above it, jsDelivr returns
  `403 "File size exceeded the configured limit of 20 MB."` The recorder compresses every video (`lib/finish.R`) and warns if one is still over the limit. The same compression by hand:
  ```bash
  ffmpeg -i video-recording.mp4 -vf scale=1920:-2 -c:v libx264 -preset medium \
    -crf 25 -pix_fmt yuv420p -movflags +faststart -an out.mp4
  ```
  (1080p / CRF 25 / faststart typically drops a 2560×1440 screen recording from
  ~24 MB to ~7 MB with fine quality, and faststart helps web streaming.)
- **`@main` is cached aggressively (~12h).** jsDelivr caches the
  branch→commit resolution, so right after you change a video the CDN can keep
  serving the **old** file (e.g. still the pre-compression, too-big one → stale
  403). To force a refresh:
  - purge the path: `curl https://purge.jsdelivr.net/gh/<owner>/<repo>@main/video-recording.mp4`
  - if the stale branch-resolution persists (purge clears the file, not the
    `@main`→commit mapping), **pin the link to the commit SHA** instead of
    `@main`: `…/gh/<owner>/<repo>@<full-sha>/video-recording.mp4` (immutable, always
    fresh). Switch back to `@main` once the cache has expired, or leave it pinned.

### Verifying

```bash
# should be: HTTP 200 + content-type: video/mp4  (NOT octet-stream, NOT 403)
curl -sI -L "https://cdn.jsdelivr.net/gh/<owner>/<repo>@main/video-recording.mp4" \
  | grep -iE '^HTTP|content-type|content-length'
```
