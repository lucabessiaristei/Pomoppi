# Pomoppi — Build Spec

A very small kawaii pixel pomodoro widget for macOS. Electron. Black on white,
predominantly white. Everything on the widget is drawn as pixels on a canvas.

Authoritative. If code and spec disagree, the spec wins. Do not invent files,
dependencies, or features that are not listed here. **Zero runtime dependencies** —
Electron only. No npm packages at runtime.

This spec was originally written for, and implemented by, an Electron app;
that implementation has since been retired (its history is still in git, on
the branches that predate the rewrite). The **from-scratch Swift/AppKit
rewrite** that now lives at the repo root (see `CLAUDE.md`) is the sole
implementation and treats this document as its **behavior** contract —
window layering, art direction, shortcuts, settings schema, and so on. Some
sections still describe Electron-specific mechanics (IPC, `contextBridge`,
npm packaging) and bare file paths (`main.js`, `lib/`, `renderer/`,
`tools/`, `import/`) left over from that implementation; read those for the
intent, not the literal API or path — the current app has no Electron and no
npm runtime dependency.

---

## 0a. Platform scope tags

Pomoppi is being ported to also run on Windows. Sections below get one of
these tags, placed right after the heading:

- **`[macOS]`** — macOS-only contract, no Windows equivalent (yet or ever).
- **`[windows]`** — Windows-only contract, no macOS equivalent.
- **`[divergent]`** — both platforms implement this, but the behavior
  differs; read the section for which platform is which.
- **`[legacy]`** — Electron-era mechanics kept for historical intent only,
  not literally implemented by either the macOS or Windows app.
- Untagged — **`[both]`**, identical contract on macOS and Windows.

**Tagging is complete as of Phase W9 (2026-09-19)** — every `##`/`###`
heading below carries its tag, and the parity ledger reflects real shipped
behavior on both platforms, not a plan. Where a tag or ledger row
describes a gap (Windows has no task-name prompt, no virtual-desktop
visibility, etc.), that's a genuine, known gap surfaced by this pass, not
something to silently "fix" as part of a future edit.

## 0b. Parity ledger

One row per behavior that is known to diverge between the two platforms.
As of the 2026-09-19 session-log redesign, every remaining known gap is
listed here — every row reflects real, shipped behavior on both sides,
not a plan.

| Behavior | macOS | Windows |
|---|---|---|
| Tray click mapping | Left-click raises the widget, right-click opens the menu (§9), the standard convention as of Phase W2b — a `reverseTrayClick` toggle restores the original left=menu/right=raise mapping | Same convention, same `reverseTrayClick` setting, read at click time (Phase W4) |
| Tray clock | `tray.setTitle`, live `mm:ss` text next to the menu-bar icon, monospaced digits (§9) | No text slot in the notification area — the live `mm:ss` moves to a hover tooltip instead (Phase W4) |
| Settings chrome | SwiftUI `Settings` scene, standard titled, resizable window, native tab control, 7 tabs: General/Pomodoro/Appearance/Shortcuts/Alerts/Diary/Pomoppi | `SysTabControl32` in a titled, user-resizable (`WS_THICKFRAME`) window: fixed minimum width 560, free height down to 240 (opens at 680, clamped to the screen) since every page scrolls with a native `WS_VSCROLL` bar; bold section headers, labels on the left and each labeled row's control flush with the right edge (following it on resize), standing in for `Form`'s grouped sections; same 7 tabs in the same order, same `SettingsStore`/validation — not a pixel match (Phase W6/W7) |
| Shortcut display text | Glyphs via `Shortcuts.display()`, e.g. `Alt+Shift+P` → `⌥⇧P` | Plain text via `Shortcuts.displayWindows()`, e.g. `Alt+Shift+P` (unchanged — Windows' own accelerator strings are already this shape) (Phase W5) |
| Storage path | Real bundle: `~/Library/Application Support/Pomoppi/settings.json`; loose dev binary: `.dev-app-support/settings.json` (see `AppDelegate.storageDir()`) | `%APPDATA%\Pomoppi\settings.json`, via `SHGetKnownFolderPath(FOLDERID_RoamingAppData)` (`AppStorage.swift`, Phase W3) |
| Launch-at-login mechanism | `SMAppService.mainApp` (macOS 13+), only meaningful from a real installed `.app` bundle; also clears any classic "Open at Login" item for this app (see `LoginItem.swift`) | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` registry value (`LoginItem.swift`, Phase W5) |
| Title prompt | `NSAlert` via `StartCoordinator.swift`, shown when `loggingEnabled` and `askForTaskName` are both on (§5); always Pomoppi's icon | Win32 modal via `TaskPromptDialog.swift`, same gate and behavior — part of the settings overhaul's Part B |
| Chime playback | `AVAudioPlayer(data:)` (`ChimePlayer.swift`), one persistent player per pack+sound, built from `GeneratedSounds` via `WAVFile` (§4) | Direct `waveOut` (`ChimePlayer.swift`), one `WAVEFORMATEX` device opened for the process's life and one reused `WAVEHDR`, the raw PCM held in a never-freed buffer per pack+sound (§4) |
| SVG snapshot | **None.** Dropped in the native rewrite, and its `snapshot` shortcut id with it (§14) | Same |
| Virtual-desktop/Spaces visibility | `collectionBehavior = [.canJoinAllSpaces]` — the widget follows you across every Space (§9b, R2) | **Not implemented.** No equivalent call exists in `WidgetWindow.swift` — the widget is visible only on whichever virtual desktop it was created on. A real, undocumented-until-now gap; no phase has claimed it |
| Update check and in-app update | A tray item ("Update available: `<tag>`", opens the Pomoppi tab) shown only when one exists; the Pomoppi tab's Updates row shows the check states, and Update (download, verify, open the `.pkg` in Installer.app; postinstall relaunches) (§15) | Same tray item and row (Win32 children of the Pomoppi page, `WM_TIMER` auto-revert). Update runs the Setup `.exe` with `/SILENT`; Inno closes and relaunches Pomoppi. Only an Inno-installed copy offers Update, others get the release page. Endpoint, cadence, verification and opt-out identical (§15) |

## 1. Art direction (non-negotiable) `[divergent]`

Palette/theming/pixel-art rules below are `[both]` — shared verbatim via
`PixelCanvas`/`GeneratedSprites`. The one real divergence: **the tray icon's
tinting mechanism.** macOS gets it for free (a template `NSImage`, tinted by
the system to match the menu bar — the note below). Windows has no such
mechanism, so `TrayController.swift` reads `SystemUsesLightTheme` from the
registry itself (re-checked every 500ms alongside its normal refresh) and
draws the icon black-on-light / white-on-dark by hand (a follow-up fix after
Phase W4, not part of W4 itself).

- Palette, and nothing else — **two colours**, `settings.inkColor` and
  `settings.paperColor`:
  - `--ink` — `#276231` by default (the "LCD Green" preset)
  - `--paper` — `#80B391` by default
  - `--blush` — *derived*, ink mixed `55/255` into paper (`#C8C8C8` with the "B/W" preset's `#000000`/`#FFFFFF`)
  - `--mute` — *derived*, ink mixed `145/255` into paper (`#6E6E6E` with "B/W")
- The two greys are **mixed from the pair at render time, never stored**, so a
  theme can never be half-applied. Only the pair is persisted.
- Nothing anywhere hardcodes black or white. Every window — widget, settings,
  task prompt — reads the pair and paints from it; the settings and task pages
  set `--ink`/`--paper` on `:root` through the CSSOM (`style.setProperty`,
  which `style-src 'self'` permits — it is not an inline style attribute) and
  every rule is written against the tokens. The tray icon is exempt: it is a
  macOS **template image**, tinted by the system to match the menu bar.
- Ink and paper are never allowed to be equal — that would render a blank,
  unclickable widget — so the pair falls back to black-on-white if they match.
- Predominantly **paper**. Ink is for outlines, digits, and fills.
- Hard pixel edges everywhere: `image-rendering: pixelated`, never a blur,
  never a shadow, never a gradient, never a rounded corner smaller than the
  pixel grid, never an emoji as UI.
- The friends, digits and icons come from `renderer/sprites.js`. That file is
  **read-only art data** — consume it, never edit it, never restyle it.
- The pets are **the author's own Aseprite drawings**, imported verbatim by
  `tools/import-friends.js` into `renderer/friends.js`. Nothing generates, poses or
  retouches them. They are 32x32 line art: `'#'` ink, `'.'` clear, drawn
  facing left natively (relevant to `settings.petMovement`, §3).
- **Nothing synthesises, poses or retouches a pet.** Whatever the author drew
  is exactly what is drawn. A derived blink (flood-filling the enclosed paper
  in a face to "shut" the eyes) was tried and removed: it filled Onanippi's
  eyes with solid ink for 130ms at a time and read as a rendering fault, not as
  a blink. If a pet is to blink, the blink is a frame they drew.
- Pets carry **animation frames, not expressions**. Get one with
  `SPRITES.frame(friendId, frameIndex)` (wraps, and falls back safely on an
  unknown id); `SPRITES.frameCount(id)` says how many. A pet the author drew
  only once is given a derived squash frame so it can breathe —
  `SPRITES.FRIENDS[id].drawn` reports how many frames are genuinely theirs.
- `SPRITES.FRIEND_IDS` is display order; `SPRITES.FRIENDS[id].name` is the label.

## 2. Windows `[legacy]`

This table is the original Electron `BrowserWindow` config and is stale
against both native apps' actual numbers — kept for the *intent* (frameless/
transparent widget, single-instance settings and task UI), not the literal
sizes:

- **Widget**: logical canvas is `WidgetLayout.canvasWidth`/`canvasHeight` =
  118x132 (§3's own heading says 118x138 — also stale; code wins), scaled by
  `settings.scale` — 236x264 at the default 2×. Identical on both platforms,
  since both draw through the same shared `PixelCanvas`/`WidgetLayout`.
  Frameless/transparent/always-on-top/undraggable-from-taskbar all hold on
  both, achieved with platform-native mechanisms: `NSWindow`
  (`.borderless`, transparent, floating level) on macOS, `WS_POPUP |
  WS_EX_LAYERED | WS_EX_TOOLWINDOW` + `UpdateLayeredWindow` on Windows — not
  Electron's `frame`/`transparent`/`hasShadow` booleans, which no longer
  exist anywhere in this codebase.
- **Settings**: macOS is a resizable SwiftUI `Settings` scene
  (`minWidth: 520, idealWidth: 560, minHeight: 400, idealHeight: 560`).
  Windows is a fixed, non-resizable `560x480` titled window
  (`SettingsWindow.clientWidth`/`clientHeight`). Both are single-instance,
  neither matches this table's `460x620`.
- **Task ("what are you working on?") prompt**: macOS implements this as a
  plain `NSAlert` (`StartCoordinator.swift`), not a custom frameless window
  — this table's `300x120` describes a window that no longer exists even on
  macOS. **Windows has no task-name prompt at all** — `startPause` starts
  the timer directly, a known, explicitly-flagged gap rather than a silent
  omission.

The widget must be a genuinely transparent window: macOS draws a rounded
rectangle behind an opaque frameless window, and the whole point of the pixel
frame in section 3 is that Pomoppi has its own hard-cornered outline. So:
`transparent: true`, `frame: false`, `hasShadow: false`, `backgroundColor:
'#00000000'`, and the page body stays transparent.

The widget canvas is **118 x 138 logical pixels** scaled by `settings.scale`
(default 2) -> 236 x 276. All layout below is in *logical* pixels. When `scale`
changes, the window resizes to `118 * scale` x `138 * scale`.

**The width stays even.** Every fixed-width piece of the layout is even —
frame 110, progress bar 68, button row 64, clock 38, pet 32 — so an even canvas
puts all of them exactly on the axis (x = 58.5, the seam between px 58 and 59).
An odd canvas would move the axis onto a pixel and knock all five half a pixel
off to rescue only the odd dot counts. Centre horizontally through one helper,
`centreX(w) = Math.floor((CANVAS_W - w) / 2)`, so an odd width always leans the
same way; never hand-tune a centred x.

The outer 4px on every side is a transparent margin. macOS clips a window's
corners with a squircle, which was shaving the corners off the drawn frame; the
margin keeps the frame inside the rounded region.

## 3. Widget layout (118 x 138 logical) `[both]`

Every rule below (frame geometry, hit-testing, roommate wandering) is
shared `PomoppiRender`/`PomoppiCore` code (`WidgetLayout`, `WindowFrame`,
`WidgetAnimationController`), used identically by both platforms'
input-handling files (`WidgetPixelView.swift` / `WidgetInput.swift` — the
latter explicitly ports the former's hit-testing verbatim). The "Dragging"
subsection's `pointerdown`/`setPointerCapture` references are Electron/
browser API names with no native equivalent (macOS uses AppKit
`mouseDown`/`mouseDragged`; Windows uses `WM_LBUTTONDOWN` + `SetCapture`) —
per this file's own preamble, read that subsection for the *contract* (the
&lt;3px click-vs-drag threshold), not the literal API.

Everything is 1 logical pixel thick. Nothing is drawn thicker except deliberate
solid fills (progress bar, filled cycle dots).

### The frame
Momo-style rectangles are out: the edge wobbles so the widget sits on the
desktop like a sticker. Do not compute it — call

```js
SPRITES.windowFrame(settings.frameStyle, 110, 130)
```

and draw the returned 110x130 grid **at offset (4, 4)**: `'#'` ink, `'w'` paper,
`'.'` left transparent. Styles are in `SPRITES.FRAME_STYLES` — `ziggy`, `scallopy` (rounded bumps,
default), `splotchy` and `wavey`. Render whatever is in that array; never assume how many there are.

The outline is a **rounded rectangle** (`FRAME_RADIUS`), and the motif is
parameterised by arc length along it, so the pattern wraps the corners instead
of being clipped at them. Inside/outside is decided analytically per pixel
rather than by tracing and flood-filling: a ragged style can cross itself, and a
self-crossing ring has no well-defined interior.

```
pet 32x32      centred, y=23   (this is a hit region)
time 7x11 @1x  centred (38 wide), y=62   (display only, not clickable)
clock steppers 5x5 - and +, y=65, x=25 / x=88 (idle only, flush with the bar)
cycle dots     y=78, 5x5 solid done / 5x5 ring pending, 2px gap, centred (display only)
progress bar   x=25, y=88, w=68, h=7, 1px ink border, fills as time is spent
buttons 13x13  y=100, at x=25, 43, 62, 80 (row box = the bar's, 25..92)
```

Only the **clock** carries `-`/`+` steppers. The dot row is **display only**
(2026-09-24): no click, no hover, no hit region at all. It shows the focus
sessions done in the current pomodoro (§5); how many there are is set from the
tray's `Focus sessions ▸` submenu (§9) and the Pomodoro tab (§7), nowhere else.

- **Reset is disabled while idle** (2026-09-24): drawn in the background token
  (`mixHex(paper, ink, 0.3)`, the same colour as the background pattern), no
  hit region (no hover, no press), and the `R` key / global shortcut do
  nothing. It comes alive once a pomodoro has started.

- Four buttons, left to right: `reset`, `play`/`pause`, `skip`, **heart**
  (settings). Reset and skip are separate buttons rather than one slot that
  swapped icon by phase — skip now ends whatever is running in either
  direction, so it has no reason to hide during focus.
- **`ICON_SIZE` is 13: an icon cell *is* a button box.** Icons draw at the box
  origin with no offset — there is no inset to keep in sync, and the editor
  grid is the thing that actually ships. Icons were 16x16 drawn at `box - 2`;
  that was a fudge and it is gone.
- Icon ink must stay within **cols/rows 1..11** — at most 11 wide and 11 tall.
  Row/col 0 and 12 are where the hover border draws and where the press
  inversion ends, so ink out there reads as merged with the box. The art as
  drawn sits at rows 2..10 and is 7-10 wide.
- **The row's bounding box is the progress bar's** — same x, same width — so the
  two read as one column. Four 13px boxes leave 16px of gap across 3 slots,
  which does not divide evenly, so do not fix a gap width: derive the positions
  by rounding the *running* offset,
  `x = BUTTON_ROW_X + i * BUTTON_SIZE + Math.round(i * slack / gaps)`. That puts
  every box on a whole pixel, pins the last one to the bar's right edge exactly,
  and spreads the remainder across the row rather than piling it at one end —
  here 5, 6, 5, symmetric about the axis. A fixed gap cannot hit both edges.
- The 13px box is odd so it has a true centre pixel, and the row is 68 wide, so
  the row still lands on the axis. The narrowest gap (5) still clears the
  2px-grown hit boxes.
- Hit-testing: `logical = Math.floor(clientPx / scale)`, boxes grown 2px.
- Hover: 1px ink border. Press: invert the box. **This applies to the two clock
  steppers too**, not only the bottom buttons: their box is 7x7 around the 5x5
  glyph.

### Direct manipulation
The widget is operated, not just watched:

| Region | Action |
|---|---|
| the pet | drag surface, see below — no click action |
| clock - / + | `setFocusDuration(+/- 60s)`, clamped 60..5400 — stepped off `settings.focusMinutes`, never off the displayed `remainingMs` |

The clock steppers are drawn whenever the timer is idle, not only on hover;
hover adds the 1px box like any other control. The time itself is not clickable.

**Roommate wandering** (Appearance tab in native; was the `settings.petMovement`
toggle in the archived Electron app — native has no such toggle anymore, this
is just how it behaves). While a focus session is actually running, the
roommate ambles instead of sitting at its centred rest position — mechanically,
not eased: it only moves when the friend's own sprite frame changes
(`friendFrameIndex()`), stepping `WANDER_STEP_PX` sideways and, each time,
setting `WANDER_STEP_HEIGHT_PX` up/down to whichever the *current pose index's
parity* says (even = up, odd = down) — not a flag that toggles once per step
independent of the frame, since the animation clock keeps running even while
not wandering (idle/paused/break) and a toggle would drift out of sync with
whatever pose is actually on screen by the time wandering resumes. Deriving it
from the pose index directly is self-correcting, so frame 0 of the walk cycle
always reads as "up" no matter how long a gap preceded it — the way an old
Tamagotchi's few-pixel walk cycle steps in lockstep with its pose changes
rather than sliding smoothly. Bounded to the progress bar's own x-span, inset
by `WANDER_EDGE_INSET` px on each side (5 by default — the one number to
change how close to the bar's own edges it gets), reversing direction at
either end. Friend art is drawn facing left natively (§1), so the sprite
mirrors left-right while walking right only — a plain string-reverse per row,
not a canvas transform — so it always visually faces the way it's walking.
Wandering only happens while `running` is true, and **a break is deliberately
exempt even while running**: `petPosition()` holds the pet at its centred rest
position for the whole break, cycling only its drowsy frames on the spot, same
as the widget always looked before wandering existed — asleep is not a time to
be pacing. **Idle holds it at rest** (no session has ever started, or one was
just reset — there's no "where it was" to return to). **Pausing, and a break,
freeze it exactly where it is instead**: the wander position/direction/
step-phase are untouched while `running` is false or the phase is a break, so
resuming — unpausing, or a break ending back into focus — continues the walk
from right there rather than snapping back to the start. The pet's hit region
(hover, drag-arm, §"Direct manipulation" above) tracks wherever it currently
is, not its rest position. **Pausing during a break freezes the Zzz's too** —
`zFrameIndex` only advances while `running`, so a paused nap holds on whichever
Zzz frame it was on rather than continuing to animate in the background.

### Dragging
Bind **pointer events only**. Registering mouse listeners as well double-fires
every press, because a real mouse emits `pointerdown` *and* `mousedown` for one
click. Use `e.screenX/screenY` for drag deltas — `clientX` is window-relative,
so the window chases itself and oscillates. Guard `setPointerCapture` in a
try/catch; it throws for a pointer id the browser no longer considers active.

**The pet is draggable too.** It is a 32x32 slab in the middle of a 118x138
widget, so excluding it left almost nothing to grab. A press on the pet arms
the drag like any empty pixel does; the 3px rule below is what still tells the
two apart, so press-and-drag moves the window and press-and-release is a
no-op — the pet used to cycle `friend` on release, and that was removed; pick
the pet in the settings window's Appearance tab instead (§7). Every other hit
region (steppers, dots, buttons) still blocks the drag.

There is **no overlay div above the canvas** — one would swallow the clicks the
hit regions need, and `-webkit-app-region: drag` cannot coexist with a surface
this interactive. Drag manually: on `mousedown` outside every hit region record
`screenX/screenY`, on `mousemove` call `moveBy(dx, dy)` with the delta since the
last move, end on `mouseup`. A pointer that moved 3px or more is a drag, never
a click.

## 4. Animation `[both]`

The state machine below (timing table, shake, ring-inversion, the Zzz
cycle) is shared `WidgetAnimationController`/`WidgetLayout` code, ticked
identically by both platforms' own ~60fps render loops. The "Chime"
subsection below is `[both]` too as of the 2026-09-21 session: real chime
playback exists on both platforms now (`ChimePlayer.swift`, one per
platform — `AVAudioPlayer(data:)` on macOS, direct `waveOut` on Windows),
not just the `soundEnabled`/`ringSeconds` settings.

Single `requestAnimationFrame` loop. Redraw only when something changed
(dirty flag) or an animation is active; when idle and paused, stop the loop.

| State | Frame | Pace |
|---|---|---|
| idle (never started) | cycling | 700ms — breathing |
| focus running | cycling | 450ms — working beat |
| focus paused | frame 0 | still |
| break running | cycling | **1400ms — drowsy** |
| break paused | frame 0 | still |
| ringing | cycling | 150ms — fluttering, plus shake |

**No blinking, and no synthesised frames of any kind** — see section 1. The
animation is the author's imported frames and nothing else.

**The z.** During a break, cycle `SPRITES.ZZZ_FRAMES` — `{ grid, dx, dy }` — at
about 500ms, anchored near (79, `FRIEND_Y + 7`), so it rises and drifts off.
A static z reads as a bug.

Motion comes from the frames themselves; there is no separate bob, which would
only add jitter on top of a sprite that is already moving.

- **shake**: sprite x offset cycles `-1,0,1,0` every 80ms.
- **ringing** also inverts the whole canvas (ink background, paper foreground)
  every 300ms, and plays the chime. Ringing lasts `settings.ringSeconds`
  (default 5) or until any button is pressed.

**Ringing holds the phase, not just the animation.** The state machine's own
`phase` stays on whichever phase just finished for the whole time it's
ringing — the switch to the next phase (and any `autoStartBreaks`/
`autoStartFocus`) is deferred until the ring is actually silenced, whether
that's the `ringSeconds` timeout or the user interacting early. Flipping
`phase` the instant the phase completes (which is what the ring's timing
alone would suggest) would start the next phase's break/Zzz animation
directly on top of the still-playing shake+ring — the two are never meant to
overlap; the ring finishes, then the break (and its Zzz) begins.

### Chime `[both]`
Plays **once**, at the moment a phase completes and the ring starts (the
`!ringing -> ringing` transition, `PomodoroTimer.completePhase()`) — the
focus-end sound when a focus phase just ended, the break-end sound when a
break just ended — only if `settings.soundEnabled`. This is exactly what
the retired Electron app did (`playChime(descending)` on that same
transition); a skip/reset that cuts a phase short never rings and never
chimes, since `PhaseCompleteEvent.completed` is only `true` on the natural
completion path. `ringSeconds` governs the visual ring only, never audio.

Four packs, selected by `settings.chime` (`PomoppiSettings.chimeIDs`:
`"classic"`/`"chord"`/`"jingle"`/`"soft"`) — synthesized, not recorded:
`Sounds/tools/synthesize-chimes.js` writes each pack's
`focus-end.wav`/`break-end.wav` under `Sounds/import/chimes/<id>/`
(16-bit mono 44100Hz), and `node refresh-sounds` re-imports them into
`Sources/PomoppiSprites/Sounds.generated.swift` (raw PCM bytes,
`GeneratedSounds.chimes[id].focusEnd`/`.breakEnd`) and syncs `chimeIDs` in
`Sources/PomoppiCore/Settings.swift` (`classic` first, the rest
alphabetical). `classic` is three square-wave blips (~90ms each,
880/1174/1568 Hz ascending, gain 0.06, break-end descending) — the
original Electron-era design, kept byte-for-byte. `chord` is two stacked
major-triad square-wave chords (~170ms each, C6 then G6 major, break-end
reversed) — polyphonic in the chiptune sense, several square-wave voices
summed and clamped rather than one voice at a time. `jingle` is a fast
square-wave arpeggio (C5 through G6) over a sustained bass note, ending on
a held chord, break-end the arpeggio descending with the held chord an
octave lower. `soft` is `classic`'s same three notes as gentler sine
tones — the one non-beeping pack, for anyone who wants something softer
than the three chiptune packs above.

On macOS, `GeneratedSounds`' raw PCM is wrapped into a WAV image at
playback time via `WAVFile.data(pcm:sampleRate:bitsPerSample:channels:)`
(`PomoppiCore/WAVFile.swift`, a 44-byte RIFF/WAVE header prepended to the
raw PCM) and played with a persistent, cached `AVAudioPlayer(data:)` per
pack+sound (`stop()`/`currentTime = 0`/`play()` on replay; the player last
started is tracked and stopped before a new one plays, so switching packs
quickly can't layer two chimes on top of each other). On Windows, the same
raw PCM is played directly with `waveOut` against a single `WAVEFORMATEX`
opened once for the process's life — no WAV header involved, since
`waveOut` already knows the format out of band, and only one `WAVEHDR` is
ever outstanding so a new play always cuts the previous one off. See
`ChimePlayer.swift`, one per platform. The Alerts tab's Chime picker
(Pomodoro-tab-style segmented control on macOS, individually-clickable
segmented buttons on Windows, both built from `chimeIDs`) plays the
selected pack's focus-end sound immediately on selection — "tap it, hear
it" — regardless of `soundEnabled`, since this is a preview, not the real
end-of-phase chime. No separate Play/replay button on either platform:
Windows' picker is individual buttons that fire on every click, including
a reselect of the already-selected option, so it always replays; macOS's
segmented `Picker` doesn't fire its selection binding on a reselect, so
re-hearing the current chime there means picking another option and back.

## 5. Timer model `[both]`

Phase transitions, `skip()`'s bidirectional semantics, wall-clock timing
(`endsAt`/`remainingMs`), and the task-name prompt are all shared across
both platforms — same `PomodoroTimer` (`PomoppiCore`), driven identically.
Both macOS and Windows implement the task-name prompt:
`StartCoordinator.swift` on macOS (via `NSAlert`), `TaskPromptDialog.swift`
on Windows (via a hand-rolled Win32 modal), each prompting as described below.

**A pomodoro is the whole cycle** (redesigned 2026-09-24): `longBreakEvery`
focus sessions ("Focus sessions" in the UI, 2..10), a `shortBreak` between
each, then one `longBreak`. It starts when a focus starts from idle and ends
when its long break ends (completed or skipped), which returns the timer to
**idle**: the next pomodoro is started by the user, never by
`autoStartFocus`. `cycleIndex` counts the focus sessions done in the current
pomodoro; the widget's dots (§3) fill from it, **stay full through the long
break**, and empty when the pomodoro ends. `pomodoroStartedAt` (the first
focus's start) identifies the pomodoro and travels on every `phaseComplete`
event, so §8 can group the log by pomodoro.

**The task is the pomodoro's title**: one name for the whole cycle, kept
across every focus and break in it and cleared only when the pomodoro ends or
is reset. The prompt below therefore asks once per pomodoro.

`skip()` ends the current phase and moves on; it bypasses
`autoStartFocus`/`autoStartBreaks` (the user asked to move on now), and is a
no-op from idle:

| Skipping | Logged as | Then |
|---|---|---|
| a focus | `completed: false`, actual duration | its dot fills; `shortBreak` starts, or the `longBreak` if it was the last focus |
| a short break | `completed: false`, actual duration | the next focus starts |
| the long break | `completed: false`, actual duration | the pomodoro ends: idle |

A skipped focus **counts as done** for the dots (it is the user saying "this
one is over"), but the log keeps it as stopped early with its real length. A
focus skipped under a minute still fills its dot, is logged, and is left out
of the diary and of `completedToday` (§8b): nothing worth a line happened.

`reset()` **discards the current pomodoro**: timer to idle, dots emptied,
title cleared, `completedToday` given back whatever this pomodoro added, and
`onPomodoroDiscarded(pomodoroStartedAt)` fires so the shell erases every log
entry of that pomodoro (§8). To keep a pomodoro but end it early, skip to the
end instead. From idle, reset is a no-op.

`requestStart()` opens the **title prompt** ("What are you working on?")
only when **`loggingEnabled` and `askForTaskName` are both on** (Diary tab,
§7) **and no title is set yet**, which in practice means once, at the start
of a pomodoro. The title only ever ends up in the log (§8), so there is no
point asking while nothing is recorded. The title is optional: left blank,
the pomodoro is logged untitled (the diary heading is just its start time).
Cancel leaves the timer idle. Under the field the prompt lists **Recent**
titles: up to 5 pomodoro titles from the log (`DiaryExporter.recentTitles`:
newest pomodoro first, trimmed, blank ones dropped, deduped
case-insensitively keeping the newest spelling) as link-style rows; a click
fills the field (it never starts) and focuses it. With no titles in the log
the section is absent. (Until 2026-09-24 logging made the prompt
mandatory and the toggle lived in the timing tab; both are gone.) The prompt
always shows Pomoppi's icon, dev builds included: an unbundled `swift run`
loads `assets/AppIcon.icns`, a Windows `swift build` without the embedded
resource loads `assets/pomoppi.ico`.

Timing is **wall-clock based**, not tick-accumulated: store `endsAt`
(epoch ms) and derive `remainingMs = endsAt - Date.now()`. On pause store
`remainingMs` and clear `endsAt`. This must stay correct across sleep/wake: a
phase that ran out while asleep completes on the first tick after waking and is
logged as ended at its own `endsAt`, not at the wake.

Start **during the ring** moves on to the next phase and leaves it running,
from the button, the tray and the shortcut alike; after a long break that's a
new pomodoro, so the title prompt applies.

## 6. IPC contract `[legacy]`

Neither native app has any IPC layer, `preload` script, or renderer
process — this section describes Electron main/renderer process
mechanics that have no equivalent in a single-process Swift app on either
platform. Kept for historical intent (what state/settings shape flows
where) — `TimerState`/`PomoppiSettings` (`PomoppiCore`) are the actual
current shape both native apps use directly, in-process, with no channel
names or `invoke` boundary at all.

`preload.js` exposes `window.pomoppi` to the widget:

```js
window.pomoppi = {
  onState(cb),          // cb(state) — see below; returns an unsubscribe fn
  onSettings(cb),       // cb(settings) — fired on change; returns unsubscribe
  getState(): Promise<State>,
  getSettings(): Promise<Settings>,
  start(), pause(), reset(), skip(), dismissRing(),
  openSettings(), openTask(),
  hideWidget(),                    // the only way a renderer puts itself away
  toggleAlwaysOnTop(): Promise<boolean>,   // flips the setting, returns the new value
  onSnapshotRequest(cb),           // cb() — main asking for an SVG; returns unsubscribe
  saveSnapshot(svg): Promise<{ ok, path?, error? }>,
}
```

`toggleAlwaysOnTop` goes through the settings patch rather than the window, so
the tray checkbox, the settings form and the shortcut all move the same value
and the level is still set in exactly one place (§9b). `onSnapshotRequest` /
`saveSnapshot` are the two halves of §14.

State object, pushed every 250ms while running and on every transition:

```js
{
  phase: 'idle' | 'focus' | 'shortBreak' | 'longBreak',
  running: boolean,
  ringing: boolean,
  remainingMs: number,   // clamped >= 0
  totalMs: number,       // duration of the current phase
  cycleIndex: number,    // 0 .. longBreakEvery, focus sessions done this pomodoro
  completedToday: number,
  task: string,          // '' when unset
}
```

While `phase` is `'idle'` there is no phase to count down, so both `remainingMs`
and `totalMs` report the **focus length that pressing start would use** — a
widget that has never run shows `25:00`, not `00:00`, and the preview follows
`focusMinutes` as it is edited. It is derived on read, so nothing has to push it.

`preload-settings.js` exposes `window.pomoppiSettings` to **both** the settings and
task windows:

```js
window.pomoppiSettings = {
  get(): Promise<Settings>,
  set(patch): Promise<Settings>,   // shallow merge, persists, broadcasts
  reset(): Promise<Settings>,
  pickVault(): Promise<string|null>,   // native directory dialog
  testLog(): Promise<{ok: boolean, path?: string, error?: string}>,
  close(),
  // task window only:
  getTask(): Promise<string>,
  setTask(text): Promise<void>,
}
```

Channel names: `habitsuu:state`, `habitsuu:settings`, and `habitsuu:<method>` for invokes.

## 7. Settings schema + defaults `[divergent]`

The schema itself, defaults, and validation/clamping rules are `[both]` —
one `PomoppiSettings` struct (`PomoppiCore/Settings.swift`), one
`settings.json` file shape read/written identically by both platforms
(just at different paths — see §0b's parity ledger). The two subsections
below each carry their own, more specific tag.

Persisted as JSON at `app.getPath('userData')/settings.json`. Unknown keys are
dropped on load; missing keys fall back to defaults; a corrupt file is replaced
with defaults (and the bad file renamed `settings.json.bak`).

```js
{
  focusMinutes: 25,
  shortBreakMinutes: 5,
  longBreakMinutes: 15,
  longBreakEvery: 4,
  autoStartBreaks: true,
  autoStartFocus: false,

  loggingEnabled: true,              // on by default since the 2026-09-19 redesign -- no vault/folder
                                     // to misconfigure first anymore, see §8

  friend: <first of SPRITES.FRIEND_IDS>,
  frameStyle: 'scallopy',            // one of SPRITES.FRAME_STYLES
  background: <first of BACKGROUND_IDS>, // one of renderer/background.js's BACKGROUND_IDS
  inkColor: '#276231',              // the theme pair ("LCD Green") -- see section 1
  paperColor: '#80B391',
  colorScheme: 'auto',              // 'auto' | 'light' | 'dark' -- governs the settings window's own
                                     // chrome only (Appearance tab, top section); 'auto' follows the OS
                                     // light/dark setting, today's behavior. Doesn't touch the widget's
                                     // own ink/paper theme above, or the tray icon tint.
  alwaysOnTop: true,
  raiseOnEnd: true,
  scale: 2,                         // 1, 2, 3 or 4
  opacity: 1.0,                     // 0.3 .. 1.0
  launchAtLogin: false,
  startHidden: false,               // startup only: skip auto-showing the widget

  soundEnabled: true,
  chime: 'classic',                 // one of PomoppiSettings.chimeIDs -- see §4
  ringSeconds: 5,
  askForTaskName: true,             // ask for the pomodoro's title when it starts; only while
                                     // loggingEnabled is also on -- see §5 (Diary tab toggle)

  shortcuts: { ... },               // the schema's one nested object -- see §13
}
```

Validation on `set`: minutes 1..180, `longBreakEvery` 2..10, `scale` in {1,2,3,4} (1x is 118x138 physical pixels —
deliberately tiny, and offered),
`friend` must be one of `SPRITES.FRIEND_IDS` (fall back to the first; the key
was called `mascot` before the rename and `validate` still reads that name off
an old file, writing it back as `friend`),
`frameStyle` one of `SPRITES.FRAME_STYLES` (fall back to `'scallopy'`),
`background` one of `renderer/background.js`'s `BACKGROUND_IDS` (fall back to
the first),
`colorScheme` one of `'auto'`/`'light'`/`'dark'` (fall back to `'auto'`),
`chime` one of `PomoppiSettings.chimeIDs` (fall back to `'classic'`),
`opacity` 0.3..1.0, `ringSeconds` 0..60. Clamp rather than reject.

`inkColor` / `paperColor` accept `#rgb` or `#rrggbb`, with or without the `#`,
in either case, and are **normalised to upper-case `#RRGGBB`** so every
consumer can compare and blend without re-parsing. Anything else falls back to
that key's default. If the two come out equal the **pair** is reset to
black-on-white — see section 1.

### Launch at login `[divergent]`

**macOS, as built** (`LoginItem.swift`): `SMAppService.mainApp`, no fallback
tier. macOS also keeps the older, separate list of classic "Open at Login"
items, which `SMAppService` neither reports nor removes; the Electron app
wrote one there, and it kept opening Pomoppi with the setting off. So applying
the setting also removes this app's classic item (`LSSharedFileList`,
deprecated but the only permission-free way): off is really off, on is one
registration. The preference is re-applied on every launch, so an item added
by hand in System Settings while the setting is off is removed too. The
checkbox then shows what macOS ended up with, and says so when System Settings
is blocking it. The Electron-era text below is history.

The mechanism differs completely per platform (see §0b's parity ledger for
the one-line version): macOS uses `SMAppService.mainApp`, real only from an
installed `.app` bundle, with the two-tier Login-Items-then-LaunchAgent
fallback described below. Windows uses a single
`HKCU\Software\Microsoft\Windows\CurrentVersion\Run` registry value
(`LoginItem.swift`, Phase W5) — no bundle identifier check, no fallback
tier, no Automation-permission concern (registry writes need none). Read
everything below for macOS's own intent only; none of it describes
Windows.

`launchAtLogin` is **not** `app.setLoginItemSettings`. On macOS 13+ that call
registers, through `SMAppService.mainApp`, whatever bundle the process is
running from — for an unpackaged app that is always the shared Electron binary
in `node_modules`, and Electron's `path`/`args` override for it is Windows-only
(`electron.d.ts`: "@platform win32"). macOS accepts the registration and then
opens a bare Electron at every login. It reads back as enabled; it never opened
Pomoppi. `init` clears any such registration left by an older version — only
Electron can unregister it, so `main.js` does that, not `lib/login-item.js`,
which never imports `electron`.

What gets registered is the **Pomoppi.app bundle** `npm run launcher` builds
(§10), looked for in `/Applications`, `~/Applications`, then `~/Desktop`, and
accepted only if its `Info.plist` carries `it.lucabessiaristei.pomoppi`. With
no such bundle nothing is registered and the setting says why
(`loginItemError`, §6) — the checkbox never silently lies about having worked.
`init` re-applies the preference on every launch, which also re-points a stale
registration at a bundle that has since moved.

`lib/login-item.js` has two ways to register it, and installs exactly one:

1. A **Login Items entry**, made through System Events — the visible one,
   listed as Pomoppi under System Settings ▸ General ▸ Login Items ▸ "Open at
   Login". This is what the setting means to a user, so it is always tried
   first.
2. A per-user **LaunchAgent** at
   `~/Library/LaunchAgents/it.lucabessiaristei.pomoppi.plist`, running
   `/usr/bin/open -a <Pomoppi.app>` with `RunAtLoad` — used **only** when (1)
   is refused. Editing the Login Items list is an Apple Event, so it needs
   Automation permission for System Events, which an unpackaged Electron app
   does not reliably get; the agent needs no permission at all. It works, but
   it only surfaces under "Allow in the Background", which is what made the
   first version of this look like it had done nothing. When it is what got
   installed, `loginItemError` carries a notice saying so and how to get the
   visible entry instead.

Whichever is installed, the other is removed: two registrations would be two
launches. Both go through LaunchServices — the same shape as a double-click
(§10), never the Electron binary directly — and Pomoppi's single-instance lock
means even a duplicate could only raise the widget, never start a second copy.

Enabling **never loads** a LaunchAgent it writes: `RunAtLoad` would start a
second Pomoppi on the spot. launchd picks the plist up at the next login, which
is the point of the setting. Removing one boots the job out first, best effort
— `open` exits as soon as LaunchServices has the app, so a running widget is
never a child of the job and booting out cannot kill it.

### Settings window layout `[both]`

The form is **tabbed**, one panel per group, and every setting has one flat,
visible home inside its tab — true on both platforms, same
`SettingsStore`, same validation, not reimplemented per platform. Seven
tabs, left to right: **General, Pomodoro, Appearance, Shortcuts, Alerts, Diary, Pomoppi**. (Alerts was "Sound" until 2026-12-21: it now holds everything that happens when a phase ends, chime, ring and the widget coming forward, instead of splitting it with General.) (Pomoppi, added after 0.5.0, holds the app-level things: version and what's new, updates, transfer, data folder, reset; its macOS icon is the menu-bar Pomoppi sprite, `trayFrames[0]`, drawn as a template image at 1pt per sprite pixel, centered on its drawn pixels and filled as one path so no seams show.) **Terms are fixed**: a *pomodoro* is the whole cycle, a *focus session* (or *focus*) and a *break* are its phases; UI copy never says a bare "session". (Shortcuts was "Keys" until 2026-09-24: "Keys" didn't translate; its sections no longer repeat the word.) **UI copy never ends a sentence with a period** (2026-09-24): hints, statuses, confirmations and prompts alike; a string that needs two clauses joins them with a comma or colon instead. (Pomodoro was "Rhythm" until 2026-09-24; its macOS icon is SF Symbol `timer` until a pixel tomato replaces it.)
`General` is `Window` renamed and moved first — `Window` was a grab-bag
naming only its first section (widget layering + tray clicks + startup +
updates + reset), and once it also holds Color scheme, "General" is what
it is; it leads because it is the app-level tab, and because both
platforms remember the last tab, so "which tab is first" only decides
what a brand-new install opens on.

| Tab | Section | Controls | Hint footer |
|---|---|---|---|
| **General** | Widget | Keep the widget on top of other windows | — |
| | Menu bar icon *(Windows: Tray icon)* | Swap the menu bar icon's left and right clicks | live: "Left-click raises the widget, right-click opens the menu" / swapped |
| | Startup | Open Pomoppi when I log in (macOS: a line with **Open Login Items…** under it while System Settings blocks it); Start without showing the widget | "“Start without showing the widget” applies from the next launch" |
| | Color scheme | Mode: Auto / Light / Dark (segmented) | "Pomoppi's own windows only, widget colors are in Appearance" |
| | Language | App language: "System (<its name>)" then each language in its own name (English, Deutsch, Español, Français, Italiano); `language` setting. macOS relabels the window live; Windows (a drop-down list) rebuilds it on the same tab | — |
| **Pomodoro** | Focus | Length; **Focus sessions** (2..10; persisted as `longBreakEvery`, same key as before, so existing values carry over) | "A short break after each session and a long break at the end, or set the length from the widget's clock" |
| | Breaks | Short break; Long break | — |
| | Auto-start | Start breaks automatically; Start the next focus automatically | — |
| **Appearance** | Roommate / Window edge / Background / Theme | card pickers; 12 theme presets, one row on macOS, two rows of 6 on Windows (B/W, Cocoa, Sakura, Lavender, Mint, Peach, Pine, Midnight, OLED, Amber, Cherry, LCD Green) + Ink / Paper | — |
| | Size & transparency | Size (segmented); Opacity | — |
| **Shortcuts** | From any app | one recorder row per action | "Click one, then press a new combo that includes a modifier, or Delete to turn it off" |
| | | **Restore Defaults** | — |
| | In the widget | static key list | — |
| **Alerts** | Chime | Play a chime when a focus or break ends; Chime picker (disabled while the chime is off) | "Click a chime to hear it" |
| | Ring | ring length (always enabled: the ring is visual) | "Visual only, so it rings even with the chime off" |
| | Widget | Pop to the front when a focus or break ends (`raiseOnEnd`) | — |
| **Diary** | Pomodoro history | Record every pomodoro; Ask for a title when a pomodoro starts (`askForTaskName`, disabled while not recording); Pomodoros recorded: N (size); **Erase History…** | "Stored only on this computer" |
| | Export | Full log → Export…; Diary archive → Export… (each with a one-line hint under its label, one shared status line) | — |
| | Sync to folder | Diary folder; Choose…; Sync Now | "Pomoppi keeps these files up to date, edits inside them are overwritten" |
| **Pomoppi** | *(no header)* | "Pomoppi <version>" with a What's new link (the running version's GitHub release page) | — |
| | Updates | Automatically check for updates; Status row with a Check for updates action | — |
| | Transfer | **Transfer settings and history…** opens the Transfer window (§16) | "Move your settings and pomodoro history to another computer, with no account or internet" |
| | Feedback | "Write to Luca", the address (selectable), **Write an email** (hidden when no email app is set up, replaced by a line saying so) and **Copy address**, the version line the email ends with, and a **How this email is handled** link (§17) | "Opens your own email app, nothing is sent until you press Send" |
| | Data folder | **Show in Finder** *(Windows: Show in Explorer)* opens the storage dir | "Your settings and pomodoro history are stored here" |
| | Reset | **Reset Pomoppi…** | "Also erases your pomodoro history" |

Windows' chrome is `SysTabControl32` with hand-laid-out raw controls, not
a pixel match for SwiftUI's `Form`/`Section` — that's accepted (identical
information architecture, not identical pixels). Everything below this
point in the subsection (disclosure/ARIA/CSP-era rules) is `[legacy]` —
written for the Electron HTML settings page, which no longer exists on
either platform.

Rules that outlive the exact list:

- **Nothing is behind a disclosure.** There are no `<details>` elements. An
  earlier version put "set once and forget" settings inside
  `<details class="advanced">` and left the rest visible; the split was the
  comsplotchyt — some groups collapsed and some not, with no rule a user could
  predict. If a tab grows unwieldy, split the tab; do not start re-hiding
  things inside it.
- **Every hint is a footer under its control, never a disclosure, never a
  tooltip.** The table above's "Hint footer" column is the whole of it —
  static copy explaining what a control does, and occasionally (marked
  "live") copy that changes with another control's value. macOS has
  `Form`'s `footer:` for free; Windows gets its own `addHint` mechanism and
  uses it the same way.
- **Window edge lives under Appearance**, next to the pet and the theme — it is
  what the widget *looks* like, not what it *does*. It is not a pet setting.
- A real tab widget: `role="tablist"`/`role="tab"`/`role="tabpanel"`,
  `aria-selected`, `aria-controls`/`aria-labelledby`, roving `tabindex`, and
  arrow/Home/End navigation. Panels toggle with the `hidden` property — never
  an inline `style`, which the CSP blocks silently.
- Hidden panels stay part of `form.elements`, so `collectFormData` still sees
  every field whichever tab is open. Switching tabs must never drop a value.
- Each panel keeps a `<legend>` for semantics but it is **visually hidden** —
  the tab already carries the name, so showing both printed the label twice.
- The selected tab is remembered in `localStorage` (wrapped in try/catch,
  falling back to the first tab). It is a per-viewer convenience, **not** a
  setting — it never goes in the schema.
- Every control keeps its `id` and its `name` across any reshuffle — the
  load/save path is driven by `name`, so renaming one silently stops persisting
  that setting.
- The window is resizable with a min size (main.js); the page reflows and the
  **tab bar** scrolls horizontally when it no longer fits. The page body itself
  never scrolls sideways.

## 8. Session log `[both]`

**Redesigned 2026-09-19, replacing Obsidian-markdown logging entirely** —
everything below this point in the section describes the current design;
see the note at the very end for what it replaced. `SessionLogger.swift`
(`PomoppiCore`) is real and wired on **both** platforms now — the Windows
gap the previous version of this section described (no UI, no call site)
no longer exists; `main.swift` logs every phase completion the same way
`AppDelegate.swift` does.

No vault, no folder, no filename format, no heading string — those
settings are gone. The only remaining setting is `loggingEnabled` (default
`true` now — there's nothing left to misconfigure before turning it on).

Target file: `<storageDir>/sessions.json` — the same directory
`settings.json` already lives in (`AppDelegate.storageDir()` / Windows'
`storageDir()`), not a user-chosen vault. One continuous file, not one per
day: `{"sessions": [ {…}, {…}, … ]}`, newest appended last. Rewriting the
whole array on every append is a deliberate, accepted simplification —
not solved for the case where session history grows large enough for that
to matter.

Every completed **or aborted** phase (focus, short break, and long break
alike) is logged unconditionally when `loggingEnabled` is on — no
`logBreaks`/`logAborted`-style filtering anymore. This is meant to be a
complete internal record; deciding what to show or export is a job for
whatever reads the file later (see the note below), not for the logger.

Each entry:

```json
{
  "phase": "focus",
  "task": "writing spec",
  "day": 19, "month": 9, "year": 2026,
  "startTime": "2026-09-19T09:15:00Z",
  "endTime": "2026-09-19T09:40:00Z",
  "durationMinutes": 25,
  "durationSeconds": 1500,
  "plannedSeconds": 1500,
  "pausedSeconds": 0,
  "pomodoroStart": "2026-09-19T09:15:00Z",
  "focusNumber": 1,
  "focusCount": 4,
  "timeZone": "Europe/Rome",
  "appVersion": "0.4.0",
  "friend": "namidappi",
  "completed": true
}
```

| Field | Meaning |
|---|---|
| `durationSeconds` | the length that counted: planned if completed, actual if stopped early; pauses excluded |
| `plannedSeconds` | the phase's planned length |
| `pausedSeconds` | time spent paused inside the phase |
| `pomodoroStart` | the pomodoro's id: its first focus's start (§5) |
| `focusNumber` | which focus of the pomodoro, 1-based; a break carries the number of the focus it follows (the long break carries the last) |
| `focusCount` | focus sessions planned for the pomodoro when the phase ended (`longBreakEvery`) |
| `timeZone` | the zone `day`/`month`/`year` were computed in |
| `appVersion` | the Pomoppi version that wrote the entry |
| `friend` | the friend (`PomoppiSettings.friend`) active when the entry was written; added in 0.5.0, absent from older entries |

**The schema only grows.** From log version 2 (0.4.0) on, fields are added,
never renamed, repurposed or removed, and every new field is optional in
the decoder, so any later version reads every earlier entry as is. A future
change that needs more data adds a field and bumps `version`; it never
deletes or rewrites existing entries.

Every field after `completed` was added in 0.4.0 and is optional in the
decoder. The file carries `"version": 2` from 0.4.0 on. **A log
without `version` (written before 0.4.0) is cleaned once at launch**
(`SessionLogger.migrateLegacyLog()`, both platforms): its entries without
`pomodoroStart` are deleted (they can't be placed in a pomodoro, and the
diary doesn't guess) and the file is stamped. From 0.4.0 on, nothing else
is removed from the log except by the user (Erase History, or reset
discarding the pomodoro in progress, §5), with **one automatic exception**:
at launch, after the migration, `SessionLogger.pruneEmptyPomodoros()`
removes every **completely empty pomodoro**, one with no real focus
(`isRealFocus`: completed, or stopped early after at least a minute), breaks
included. Nothing in it could ever show up in the diary. It only runs at
launch, when no pomodoro can be in progress. `durationSeconds`
is the exact length (the diary shows `<1m` rather than `0m`; older entries
fall back to `durationMinutes × 60`). `pomodoroStart` is the pomodoro the
entry belongs to (§5); §8b groups by it. `completed: false` means stopped
early: skipped, whatever its length.

**Reset erases the pomodoro it discards** (§5): the shell calls
`SessionLogger.discardPomodoro(startedAt:)`, which removes every entry with
that `pomodoroStart` and remembers it, so an append for the same pomodoro
that lands after the discard (appends are async) is dropped too.

**User-initiated deletes** (the history viewer, §8b): `deletePomodoro(startedAt:)`
removes every entry with that `pomodoroStart`; `deleteEntry(startTime:phase:)`
removes the one entry with that phase and start (compared in whole seconds,
the precision the file stores). Both write atomically and return false only
when the write fails; deleting what isn't there is a no-op success. Neither
remembers anything in `discarded`: the viewer never offers to delete the
pomodoro in progress. They are explicit user actions, not automatic removal,
so the "only `pruneEmptyPomodoros()` removes automatically" rule stands.

`day`/`month`/`year` sit alongside the full ISO8601 `startTime`/`endTime`
(not derived from them by whatever reads the file) so trivial date
filtering doesn't require every consumer to parse a timestamp first.
`durationMinutes`/`durationSeconds` are the *planned* length for a completed phase, the
*actual* elapsed time for an aborted one — same distinction the old
Obsidian format made between a session's target and its real length.

Writes are atomic (write to `<file>.tmp`, then rename over the real file)
and go through an actor on both platforms, so two phases completing close
together can never interleave a read-modify-write of the same file — see
`SessionLogger`'s own comments for the one deliberate exception (a
synchronous, non-actor-isolated `eraseAllSync()`, used only by the
Diary tab's "Erase History…" button after its own confirmation
dialog, an accepted simplification for a rare, user-initiated action, not
a hot path).

The Diary tab's Pomodoro history section (§7's settings-window-layout
subsection; this used to be its own "Log" tab — renamed from "Obsidian,"
then folded into Diary entirely in the 2026-09-20 redesign, §8b) holds:
the `loggingEnabled` toggle, a live history-size readout, and that Erase
button.

**Reinstall/upgrade semantics.** `sessions.json` and `settings.json` both
live in the per-user storage dir (`AppDelegate.storageDir()` /
Windows' `storageDir()`), not inside the app bundle — an upgrade that just
replaces the app leaves both untouched. A reinstall that wipes that
directory, or the Diary tab's own "Erase History…," starts the log
empty; the diary folder (§8b) keeps whatever day files it already has
(sync rewrites a day's file only for days present in the log, and never
deletes one). Restoring `sessions.json` from an older backup, or moving
to a new machine and pointing at the same diary folder, works the same
way: sync regenerates every day the log covers.

**A damaged log is never overwritten.** If `sessions.json` exists but can't be
read, the next write that adds to it first moves it to `sessions.json.bak`
(`.bak2`, … if taken) and starts a new one.

**What this replaced**: Electron/the original Swift rewrite wrote directly
to an Obsidian daily note (`<vaultPath>/<dailyNoteFolder>/<date>.md`,
inserting `- ` lines under a configurable heading and recomputing a
running `**Total focus:** ` line on every write) — Obsidian-markdown-
specific, and only ever wired up on macOS. §8b describes what replaced
it: a Diary tab that reads *this* JSON file and either syncs it to a
user-chosen folder or exports it, built on top of the internal record
rather than writing a specific editor's format directly the way the old
design did.

## 8b. Diary `[both]`

**Redesigned 2026-09-24**: Export and Sync are now **two different
outputs** (they used to be one per-day shape through one code path).
Both read `SessionLogger.allSessionsSync()`, never write `sessions.json`,
and go through `DiaryExporter` (`PomoppiCore`).

**The model.** The log is grouped into **pomodoros** (§5) by
`pomodoroStart`, recorded on every entry since 2026-09-24. Older entries
are deleted by the one-time 0.4.0 cleanup (§8), so the diary never sees
them; grouping also skips any entry without the field, as a guard. A pomodoro's **title** is its task (the most recent
non-empty one among its entries); its day is its start's local day. A focus
stopped early after less than a minute is left out of the diary entirely
(still in the log and in the JSON export); a pomodoro with no focus left is
dropped. Per pomodoro: *sessions* = focus sessions shown, *stopped early* =
those with `completed: false`, *Focus* / *Breaks* = summed durations.
Durations read `1h 32m`, `25m`, or `<1m` below a minute, never `0m`.

**Localized.** Diary text follows the app language (`L`):
labels, plurals, weekday/month names. `PomoppiCore` stays free of the strings
module: the shell passes a `DiaryText` (a lookup closure plus the locale).
Switching language changes the next export, and the next sync rewrites
every day file in the new language (they're Pomoppi's own files, below).

Three sections in the Diary settings tab, top to bottom: Pomodoro history
(§8), Export, Sync to folder.

The Pomodoro history section shows **"Pomodoros recorded: N (size)"**: the
pomodoros the diary would show (`DiaryExporter.pomodoros`), not raw log
entries, then the log's size (0 for an emptied log; there is no separate
"History size" row).

The **Export section** is two rows, each with what comes out on the left
(and a one-line hint under it) and an **Export…** button on the right,
then one shared status line: *Full log* ("One file with every pomodoro,
focus and break") and *Diary archive* ("Day files in year and month
folders, as a .zip"). Both buttons are disabled while N is 0, so an export
is never an empty shell. The Diary archive saves
`Pomoppi Diary Archive.zip`: the same `YYYY/MM/YYYY-MM-DD.md` files Sync
writes, at the same paths, built by the same `DiaryExporter.dayFiles` (so
the two can't drift). Sync's hint: "Pomoppi keeps these files up to date,
edits inside them are overwritten".

**Export: the complete log, one file.** The Full log row's Export… opens a save
dialog offering Markdown (`.md`, the default: `Pomoppi Diary.md`), plain
text (`.txt`), OpenDocument text (`.odt`), JSON (`.json`) and Excel
workbook (`.xlsx`); the chosen
type decides the format. Every day, every pomodoro, every focus and break
with start–end clock, duration, and "stopped early" where it applies,
headed "Pomoppi: full pomodoro log" so the file says what it is:

```
# Pomoppi: full pomodoro log
Exported 2026-09-24 15:02 · 3 pomodoros

## Thursday, 24 September 2026

### 14:29 · writing spec
4 focus sessions · 1 stopped early · Focus 1h 32m · Breaks 18m

- 14:29–14:54 · Focus · 25m
- 14:54–14:59 · Short break · 5m
- 14:59–15:07 · Focus · 8m · stopped early
```

`.txt` is the same text without Markdown marks (underlined headings). `.odt`
is the same structure as real headings and paragraphs, written with
`ODTWriter` over `ZipWriter`: `mimetype` first and stored, then
`META-INF/manifest.xml`, `content.xml`, `styles.xml`, no new dependency.
`.json` is the raw log (`{"sessions": [...]}`, every entry, unfiltered).
`.xlsx` is a workbook written by `XLSXWriter` over `ZipWriter` (same
from-scratch precedent as `ODTWriter`; inline strings, no shared-strings
part) with two sheets, names and headers localized through `DiaryText`, the
first row bold and frozen: *Pomodoros* (date, start, end, title, focus
sessions, stopped early, focus minutes, break minutes) and *Sessions* (date,
pomodoro start, title, phase, focus #, start, end, minutes, planned minutes,
paused minutes, completed yes/no; one row per focus/break the diary shows).
Dates are Excel serial numbers of the local day (days since 1899-12-30,
shown `yyyy-mm-dd`), times a fraction of a day (`hh:mm`), durations plain
minutes to one decimal.

**History viewer model** (`DiaryHistory`, `PomoppiCore`): one row per
pomodoro `DiaryExporter.pomodoros` shows (id = `pomodoroStart`, start, end,
title, focus count, focus/break seconds, stopped early), each carrying *all*
its raw entries in time order, the sub-minute skipped focuses flagged
`isHiddenFromDiary` so they can be deleted on their own. Sort by start,
title (case-insensitive, localized, untitled last), focus count, focus
seconds or break seconds, either direction, ties newest start first;
default newest first. Search is a case- and diacritic-insensitive substring
match on the title; totals (pomodoro count, focus seconds) cover the
filtered set. `Row.isInProgress(current:)` takes the timer's
`pomodoroStartedAt`.

**History viewer (both platforms).** A separate resizable window, one instance
(reopening brings it to the front), opened by the tray's "Diary…" item (just
above "Settings…") and the Diary tab's "Open diary…" button. Top: the totals
line for the filtered set ("N pomodoros · Focus Xh Ym"), a title search field
and "Export to Excel…" (the complete log as `.xlsx`, like Export). Middle: a
sortable table (Date, Start, Title, Focus sessions, Focus time, Breaks; Date
and Start both sort by start; default newest first), single selection.
Bottom: the selected pomodoro's entries (phase, focus number, start–end,
duration, "stopped early"; the hidden-from-diary ones dimmed), each with a
delete button, a small pixel sprite of the pomodoro's friend in the header (the
latest entry's `friend`; a dimmed "?" tile with a "not recorded" tooltip when
none has one or the id is unknown), plus "Delete pomodoro", every delete behind a confirmation.
The pomodoro in progress can't be deleted (both buttons disabled, with a
note). The table reloads when an entry is logged or a pomodoro discarded and
after a delete, which also refreshes the Settings Diary tab's count.

On Windows (`PomoppiWindows/DiaryWindow.swift`) the same window is built from
raw controls (two `SysListView32`s, themed light/dark). Differences: the
Diary tab's "Open diary…" button sits beside the count on the "Pomodoros
recorded" row; the split between table and detail is a fixed proportion that
relayouts on resize (no draggable splitter); delete confirmations are
`MessageBoxW` yes/no boxes; the log's refresh after `logSession`/
`discardPomodoro`/a delete is marshaled onto the message-loop thread with a
posted message. Clicking blank space in the table keeps the selection, as on
macOS.

**Sync: one summarized file per day, nested by year and month.**
`<folder>/YYYY/MM/YYYY-MM-DD.md`, one block per pomodoro, plain CommonMark
(no front matter, no nested lists, nothing Obsidian- or Notes-specific):

```
## 14:29 · writing spec

4 focus sessions · 1 stopped early

Focus 1h 32m · Breaks 18m
```

"· 1 stopped early" is omitted when it's zero; with no title the heading is
just the start time. The two lines are separate paragraphs so they don't
run together in a renderer that ignores single line breaks. Day files are
**entirely Pomoppi's**: sync regenerates each day the log covers and
writes it only if the content changed (idempotent, full log, no cursor);
hand edits inside them are overwritten. It never deletes anything, so the
flat `<folder>/YYYY-MM-DD.md` files left by the old layout stay where they
are, untouched. Returns how many day files were written; throws on a write
failure so the tab can say "Sync failed."

**`ZipWriter`** (`PomoppiCore/ZipWriter.swift`): minimal, from-scratch,
stored entries only, **written in the order given** (ODT needs `mimetype`
first). Callers: `ODTWriter` and the Diary Archive.

One settings field backs Sync: `diaryFolderPath: String` (empty = not set,
Sync disabled).

## 9. Tray `[divergent]`

Menu-bar icon from `assets/trayTemplate-N.png` (generated, see §10). Tooltip
shows the current phase and remaining time.

The menu is **grouped**: what the timer is doing, then how it is configured,
then the window, then the app.

**This diagram is stale on both platforms, not just Windows.** Neither
native app has a task-naming feature or the SVG-snapshot feature (§14) at
all — both were dropped in the rewrite, not merely deferred on one side —
so neither's real tray menu has a `Set task…`/`Rename task…` row or a
`Save snapshot to Desktop` row. What both platforms actually build
(`TrayController.swift`, either one): `Start`/`Pause`, `Skip`, `Reset`,
`Focus sessions ▸`, `Show`/`Hide Pomoppi`, `Keep on top`,
`Settings…`, `Quit` — the diagram below minus those two rows.

```
Start / Pause
Skip                        disabled while idle
Reset                       disabled while idle
Set task… / Rename task…    disabled during a break
────────
Focus sessions ▸            radio, 2..10
────────
Show / Hide Pomoppi
Keep on top                 checkbox
Save snapshot to Desktop    accelerator shown, not registered -- see §14
────────
Settings…
Quit
```

- `Keep on top` re-reads `alwaysOnTop` in its handler rather than capturing it,
  so a rebuild mid-click can't invert the wrong value.
- `Skip` and `Reset` are **no-ops from idle** (§5), so they are disabled rather
  than looking live and doing nothing.
- The task item's label follows the phase, and it is disabled during a break —
  a task belongs to a pomodoro (§5) and is cleared when it ends, so there
  is nothing to rename. See §5 for why `requestStart` no longer re-prompts.
- `Focus sessions` (renamed from "Sessions per long break" 2026-09-24, same
  value, `longBreakEvery`) enumerates `Settings.LONG_BREAK_EVERY_MIN..MAX`, the
  same range the widget's dots and the settings form clamp to. Never hardcode
  the bounds here; three UIs offering different ranges is how they drift.
- `Save snapshot to Desktop` carries `accelerator: <the snapshot binding>` with
  `registerAccelerator: false`. The accelerator is there to *teach* the key,
  not to own it — `globalShortcut` already holds it (§13), and letting the menu
  register it too would mean two owners for one combo. Because the item now
  reads a setting, the binding joins `trayMenuSig` below; otherwise rebinding
  the key would leave the menu showing the old hint until something unrelated
  changed.
- **Friend and Window edge do not belong here.** They were tray submenus and are
  now only pickers in the settings window: two homes meant two places to keep in
  sync, for a choice nobody changes mid-session.

### The icon animates and carries a clock

`updateTray` runs on every 250ms tick — `timer.tick()` emits whether or not a
phase is running — so it is the animation clock, and **everything in it must be
guarded against re-pushing a value the OS already has**. Hold the last pushed
menu signature, title, tooltip and frame index; a tick that changes nothing must
make no OS call. The menu in particular used to be rebuilt four times a second
forever; it is now rebuilt only when its signature changes. That signature must
cover everything the template reads, `state.running` included — the Start/Pause
item's handler closes over it.

- **Frames** come from `SPRITES.TRAY_FRAMES`, one 16x16 grid each, **generated
  from `Tasukippi.aseprite`** by `npm run tray` (see §10) — the menu bar plays
  the animation the artist drew, so it is not something to author in code or by
  hand. The count lives in the art: draw another frame in Aseprite, re-import,
  re-run `npm run icons`, and it animates with no code change. `loadTrayImages`
  stops at the first missing file and falls back to the pre-animation
  `assets/trayTemplate.png` so an un-regenerated checkout still gets a tray.
- **Cadence:** an even cycle, `TRAY_FRAME_MS` per frame. The source is a loop,
  not a rest pose plus an accent, so nothing privileges frame 0. Keep
  `TRAY_FRAME_MS` at two ticks or more or a frame can be skipped entirely. The
  index is derived from the wall clock, never a tick counter — same reasoning as
  the timer's `endsAt`: a late tick must not shift the animation's phase.
- **The clock** is `tray.setTitle(formatClock(state.remainingMs))`, macOS-only,
  with `fontType: 'monospacedDigit'` so the title does not reflow every second
  as digit widths change. It reads the same `remainingMs` off the same broadcast
  the widget draws from, so the two cannot disagree — do not give it its own
  timer.

**Left-click raises the widget, right-click opens the menu** — the standard
menu-bar-app split, and the default since the Windows port (Phase W2b), which
also introduced `reverseTrayClick`: a settings toggle that swaps the two back
to the original left=menu/right=raise mapping for anyone who prefers it. Do
not use `tray.setContextMenu` either — on macOS it binds *both* buttons to the
menu, which is why both are bound by hand. Register the listeners once at
tray creation: `updateTray` runs on every 250ms tick, so registering there
stacks a listener per tick.

**Dismissing the menu must not send our windows backwards.** macOS gives event
focus to the status bar while a tray menu is up, and hands activation back to
whichever *application* was frontmost when it closes. Pomoppi is an accessory
app, so it is never that application: any window of ours that was in front
before the click ends up behind whatever is — which is why opening the menu
used to push the settings window and the widget back.

So `popTrayMenu` notes which of our windows was focused, and restores it on the
menu's `menu-will-close`, one turn of the event loop later (macOS has to finish
handing activation back first). Two rules keep this from fighting anything else:

- It **only touches activation**, never the window level. `setAlwaysOnTop` is
  not called here — see §9b.
- It **bails if any window of ours already has focus** by the time it runs. A
  menu item may have deliberately moved focus (`Settings…`, `Set task…`) or
  taken the window away (`Hide Pomoppi`, `Quit`); this only undoes the
  *incidental* deactivation of dismissing the menu.

Hold the popped `Menu` instance in a local, not the `trayMenu` variable —
`updateTray` may replace that while the menu is open, so by the time it closes
the variable may point at a newer one.

*(The whole "Dismissing the menu must not send our windows backwards"
problem above is macOS-specific — it exists because macOS hands
activation to the status bar while a tray menu is open, then back to
whichever app was frontmost, which for an accessory app is never Pomoppi.
Win32's tray context menu (`TrackPopupMenu`) doesn't have this failure
mode: the owning window keeps its own activation state through a menu
popup, so `TrayController.swift` on Windows needed no equivalent
workaround.)*

## 9b. Window layering `[divergent]`

R1 (level) and R3 (raise) are `[both]` in intent — Windows achieves the
same idempotent floating-level behavior via `SetWindowPos(HWND_TOPMOST/
HWND_NOTOPMOST)` (`WidgetWindow.swift`) rather than
`NSFloatingWindowLevel`, and the tray/global-shortcut/`raiseOnEnd` callers
all funnel through it the same way `raiseWidget()` does here. R0 and R2
below are real divergences:

- **R0** (accessory app, no Dock icon, never owns the menu bar) is a
  macOS-specific policy with no literal Windows equivalent — Windows
  achieves the closest analogous outcome (no taskbar button) via
  `WS_EX_TOOLWINDOW` on the widget window, a style flag, not an
  app-wide activation policy; there is no "owns the menu bar" concept on
  Windows at all.
- **R2** (`setVisibleOnAllWorkspaces` — the widget follows across every
  macOS Space) **has no Windows implementation.** Windows 10/11 has an
  equivalent concept (virtual desktops, via `IVirtualDesktopManager`), but
  no phase of the port has implemented it — the widget is only visible on
  whichever virtual desktop it was created on. A real gap, not a
  by-design omission; see the parity ledger above.

Three rules govern where the widget sits. They are deliberately the whole
model — this area was once a pile of special cases (a temporary level bump
with a revert timer, a position-restore listener fighting macOS, a
full-screen visibility flag) where each fix caused the next bug. Keep it this
small.

**R1 — Level.** Two states, driven only by the `alwaysOnTop` setting: on →
`'floating'` (`NSFloatingWindowLevel`, 3); off → normal. Nothing else ever
changes the level, with one exception on macOS: while Installer.app is open
for an in-app update (§15) the widget drops to normal so it can't cover the
installer, and goes back to the setting's level when Installer.app quits. `'floating'` stays below `NSMainMenuWindowLevel` (24), and
that is not optional: **the widget must never be able to hide the macOS menu
bar.** A window that becomes key at or above the menu bar's level makes macOS
withdraw the menu bar entirely, which reads as the app having gone
full-screen. `raiseOnEnd` once used `'screen-saver'` (1000) and did exactly
that.

Window state is applied **idempotently**, via `setWidgetAlwaysOnTop` /
`setWidgetOpacity`, which track what was last pushed and skip no-ops.
**Nothing may call `setAlwaysOnTop` directly.** It re-levels *and re-orders*
the window on macOS even when handed the value it already holds, so
re-applying it on an unrelated settings change — picking a friend from the
tray — sank the widget behind every other window.

**R0 — Activation policy.** `app.dock.hide()` makes this an accessory app:
no Dock icon, and — the part that surprises people — it **never owns the menu
bar**, so the menus at the top always belong to the last regular app even when
the widget is focused. That is macOS policy, not an Electron quirk, and the
only way to change it is `regular` policy, which forces a permanent Dock icon.
The user was offered that trade and chose to keep the Dock clear. So the
widget's window focuses but the menu bar stays foreign, deliberately.
`LSUIElement` in the launcher bundle matches this and must stay.

**R2 — Spaces.** `setVisibleOnAllWorkspaces(true, { skipTransformProcessType: true })`
so the widget is reachable on every desktop rather than stranded on the one it
was created in; a widget you have to hunt for is a widget you stop using.
`skipTransformProcessType` avoids a dock/window flash and is safe because
`app.dock.hide()` already made this an accessory app.

**Never add `visibleOnFullScreen`.** Electron documents it as making the
window "visible above fullscreen windows" — that *is* the bug where the widget
covers a full-screen film. It was added once to stop the widget sinking behind
things on a Space switch; that was a misdiagnosis (the real cause was the
non-idempotent `setAlwaysOnTop` above), and it also brought back the menu-bar
symptom and a position jump that needed its own listener to undo.

The accepted consequence: the widget does not appear over full-screen apps at
all, so `raiseOnEnd` during a full-screen film is silent. That is the correct
trade — the alternative is ripping the user out of their film.

**R3 — Bringing it forward.** One function, `raiseWidget()`, serving every
caller — the tray right-click, the tray's Show item, `raiseOnEnd`, and
`second-instance`: show if hidden → `moveTop()` → `app.focus({ steal: true })`
→ focus the window. **No temporary level change and no timer**. One variant
(2026-12-21): `raiseOnEnd` shows the widget and orders it front but **never
takes the keyboard** (`raise(takingFocus: false)`), because nobody asked for it
at that moment and a key typed for another app would land on the widget, where
`R` now discards the whole pomodoro and `S` skips the phase.

**Fades** (2026-09-24, both platforms). Showing the widget (launch, tray,
the toggle shortcut) fades in over ~180 ms, eased out; hiding (tray,
shortcut, Escape) fades out over ~120 ms, eased in, and only then hides the
window; **Quit fades out first**, then exits. Fades start from wherever the
current one is, so raising an already visible widget never blinks and a
toggle mid-fade reverses it instead of restarting. macOS steps
`alphaValue` itself on a 60 Hz timer in `.common` run-loop mode (animator()
fades didn't show, and the timer keeps going while the tray menu tracks;
`applicationShouldTerminate` waits for the fade-out); Windows
scales the layered window's alpha on its existing ~60fps frame tick. Toggles
read "shown" (showing or fading in), not "the window is on screen".

`app.focus({ steal: true })` is app-level activation; a window-level `focus()`
alone does not activate an accessory app while another app is frontmost.
Activating **does** pull the user out of a full-screen Space and **can** take
the keyboard mid-sentence, so only raises the user asked for (tray, shortcut,
launch) do it. The comsplotchyt
that led here was the widget *constantly overlapping* full-screen apps, which
R2 fixes.

With `alwaysOnTop` off the widget will sit behind the frontmost window — on a
Space switch and at every other time, because that is what the setting means.

A raise is therefore **not sticky**, and this is not a bug: `moveTop()` orders
a window within its own level, but *across* apps at the same level macOS
orders by activation, so the widget stays forward only while Pomoppi is the
active app. Opening the tray menu hands activation back, and the widget drops
— the same way it drops when any other window is clicked. Making a raise stick
requires raising the window's *level*, which is exactly what `alwaysOnTop`
does. The `Keep on top` menu item is the one-click answer; do not add code to
defeat this.

## 10. Generated assets `[legacy]`

Entirely the old Electron art pipeline (`tools/import-friends.js` →
`renderer/friends.js`, `tools/make-icons.js`, `tools/make-launcher.js`) —
none of these files exist in the current tree. The real, current pipeline
is documented in `CLAUDE.md`, not here: `refresh-art.js` + `Art/tools/
import-*.js` write `Sources/PomoppiSprites/Sprites.generated.swift`;
`Scripts/make-app.js` / `Scripts/make-windows-app.js` assemble the
double-clickable app per platform. Read this section only for *why* each
step exists (Aseprite as the source of truth, generated-file-never-hand-
edited, tray frames driven by the art rather than by code), not for any
literal path or command.

`tools/import-friends.js` (`npm run friends`) re-imports the pet sprites from their
`.aseprite` sources; re-run it after editing a pet in Aseprite. It requires
Aseprite installed, and writes `renderer/friends.js`, which is generated — never
edit it by hand.

`tools/import-bgs.js` (`npm run bgs`) imports every `import/bgs/*.aseprite`
file into `renderer/background.js`, keyed by id (`bg-scacchi.aseprite` ->
`scacchi`) with display order in `BACKGROUND_IDS` — the settings window's
Background picker (§7) enumerates it the same way the friend and window-edge
pickers enumerate `FRIEND_IDS`/`FRAME_STYLES`. `bg-template.aseprite` is
always skipped: it's a starting point for drawing a new pattern, not a
pattern itself. Each source must be exactly `CANVAS_W` (118) px wide; height
is whatever the artist drew.

`tools/make-icons.js` (run via `npm run icons`) writes PNGs from the grids in
`renderer/sprites.js` using **only `zlib` and `fs`** — hand-rolled PNG encoder,
no image libraries:
- `assets/trayTemplate-N.png` (16x16) and `assets/trayTemplate-N@2x.png`
  (32x32), one pair per `TRAY_FRAMES` entry, ink + alpha only.

`tools/import-tray.js` (`npm run tray`) fills `TRAY_FRAMES` itself, from
`sprites01/Tasukippi.aseprite` — sibling of `import-friends.js`, sharing its PNG
reader in `tools/read-png.js`, and like it requires Aseprite installed to decode
its own format. The drawing is 1px line work sitting small inside a 32x32
canvas, so there is **no downscaling**: the frames are cropped to one window
that holds all of them — the shared window is the point, per-frame bounds would
make the drawing jitter — and centred in the 16x16 tray box. It is
**outline-only by necessity**: macOS draws a tray image as a template, keeping
only its alpha channel, so a filled silhouette would render as a solid lozenge
with no face.
- `assets/icon.png` (512x512) from the `idle` frame, nearest-neighbour scaled,
  on a white background.

`tools/make-launcher.js` (`npm run launcher`) writes a double-clickable
`Pomoppi.app` to the Desktop — or to a path given as its one argument — so the
widget can be started without a terminal. Hand-rolled bundle, **no packager and
no new dependency**: an `Info.plist`, a `/bin/sh` stub in `Contents/MacOS` that
runs Electron with this repo as its argument, and an `icon.icns` converted
from `assets/icon.png` with the system's own `sips` and `iconutil` (best effort
— a missing icon never fails the build).

The stub **must not `exec`**. `exec` replaces the shell process, so the process
LaunchServices launched for the bundle *becomes* Electron mid-flight, and under
that path the tray's `NSStatusItem` never appears — the app runs, the menu-bar
icon silently does not, while the icon file, the `Tray` object, `LSUIElement`
and the LaunchServices record all remain identical to a `npm start` launch.
Background Electron and `wait` instead: the stub stays alive as the app's
process while Electron registers as an ordinary child, the same shape
`npm start` produces, and the icon appears. `LSUIElement` is true, matching the
`app.dock.hide()` in `main.js`: Pomoppi is a menu-bar widget and claims no Dock
tile.

This bundle is also what "launch at login" registers (§7) — the login item
points at it, so that setting only works once the bundle exists.

It is a **launcher for the working copy, not a distributable**. Absolute paths
to this repo and its `node_modules` are baked in at generation time, so moving
or deleting either breaks the bundle; re-run the script after moving the repo.
Regenerating replaces an existing bundle only when its `Info.plist` carries our
bundle identifier — anything else at that path is left alone and the script
fails instead.

## 11. File ownership `[legacy]`

Describes a two-agent split over Electron-era file paths (`main.js`,
`lib/*.js`, `renderer/*.js`) that don't exist in the current Swift tree at
all. `CLAUDE.md`'s file map (Shared/macOS/Windows tables) is the current
equivalent, and this port has generally been worked by one agent across
the whole tree rather than a fixed two-way split.

When the work is split across two agents, one owns, and only touches:
```
main.js  preload.js  preload-settings.js
lib/timer.js  lib/settings.js  lib/obsidian.js  lib/paths.js  lib/login-item.js
tools/make-icons.js
test/timer.test.js  test/obsidian.test.js  test/settings.test.js
test/login-item.test.js  test/shortcuts.test.js
```

the other owns, and only touches:
```
renderer/widget.html   renderer/widget.css   renderer/widget.js   renderer/draw.js
renderer/settings.html renderer/settings.css renderer/settings.js
renderer/task.html     renderer/task.js
```

`renderer/shortcuts.js` is shared: it is art-free data plus pure functions, read
by `lib/settings.js` on one side and by two renderer pages on the other, the
same dual-mode arrangement `renderer/sprites.js` already has (§11b). Treat it
like `sprites.js` — either agent may read it, neither changes it casually.

Neither edits `package.json`, `SPEC.md`, or `renderer/sprites.js`.
Neither runs `npm install` or adds a dependency.

## 11b. Script loading (no bundler) `[legacy]`

Entirely about `<script>` tag load order for the old renderer HTML pages —
there is no HTML, no browser, no module system in a compiled Swift binary
on either platform. The *intent* (one shared source of truth for
friend/background/shortcut data, read by both settings validation and the
UI) is `[both]` and still true — it's just `PomoppiCore`/`PomoppiSprites`
Swift types now, imported normally, not dual-mode `window.*`/
`module.exports` globals.

There is no build step and no module system. `renderer/sprites.js`,
`renderer/friends.js`, `renderer/background.js` and `renderer/shortcuts.js` are
all dual-mode: each sets `module.exports` under Node and a `window.*` global in
a renderer. That is what lets `lib/settings.js` `require` them for validation
while the pages load the very same files as plain scripts — one definition of
the friend list, the background list and the shortcut table, not two that drift.
All renderer scripts are therefore **splotchy `<script>` tags** — no
`type="module"`, no `import`/`export`. Load order in `widget.html`:

```html
<script src="friends.js"></script>
<script src="background.js"></script>
<script src="sprites.js"></script>
<script src="draw.js"></script>
<script src="widget.js"></script>
```

`settings.html` loads the same four (it draws a friend in its header and the
pickers' swatches) plus `shortcuts.js`, before `settings.js`. `task.html` needs
none of them.

## 12. Security posture `[legacy]`

CSP, `contextIsolation`, `sandbox`, and the IPC-boundary framing are all
Electron/browser security concepts. Neither native app has any untrusted
web content, renderer process, or IPC boundary to isolate — a compiled
Swift binary reads its own settings file and draws its own pixels
in-process, on both platforms. Nothing here has a native equivalent to
port.

Every page carries a CSP `<meta>`: `default-src 'none'; script-src 'self';
style-src 'self'; img-src 'self' data:`. **`style-src 'self'` blocks inline
`<style>` blocks**, silently — a page that keeps its CSS inline renders in
system serif with native controls and logs nothing. All CSS therefore lives in
a `.css` file beside its HTML: `widget.css`, `settings.css`, `task.css`.

`contextIsolation: true`, `nodeIntegration: false`, `sandbox: true` on every
window. Renderers touch the filesystem only through IPC. `preload` scripts
expose the named methods above and nothing more — no generic `invoke` passthrough.

## 13. Keyboard `[both]`

Two separate mechanisms, deliberately not one. **Global shortcuts** are
registered with the OS and fire wherever you are; **in-app keys** work only
while a Pomoppi window has focus. A menu-bar timer is mostly used from inside
some other app, so the global set is the one that matters — but a global
binding is a scarce, machine-wide resource, so it stays small, is fully
rebindable, and every one of them can be switched off.

**The `snapshot` action and the in-app `T`/`P` keys don't exist on either
platform.** The SVG-snapshot feature was dropped (§14), and the
task-rename-while-running key went with the pomodoro redesign (§5), so the
`snapshot` shortcut id is gone from `Shortcuts.swift` and neither key is
listed in the Shortcuts tab. A `"snapshot"` entry left in an old
`settings.json` is dropped on load (`Shortcuts.validate` ignores unknown
ids). Everything in this section is real and shared.

### Global shortcuts `[both]`

The table lives in shared `PomoppiCore/Shortcuts.swift` — one canonical
source both platforms validate against and both settings UIs render from
(the Keys tab, Phase W7, replaces this description's settings-window
rendering with a real click-to-record UI on both platforms — see §7).

| id | does | default |
|---|---|---|
| `toggleWidget` | show / hide the widget | `⌥⇧P` |
| `startPause` | start, or pause | `⌥⇧Space` |
| `skip` | skip the phase | `⌥⇧K` |
| `reset` | discard the pomodoro (§5) | `⌥⇧R` |
| `toggleOnTop` | flip `alwaysOnTop` | `⌥⇧T` |
| `openSettings` | open the settings window | `⌥⇧,` |

Defaults are all `Alt+Shift+…`: `⌥⇧` is close to unused by macOS itself and by
most apps, and keeping one prefix for the whole set makes them learnable as a
group rather than six unrelated facts.

`shortcuts` is persisted as `{ [id]: accelerator }` — the settings schema's only
nested object, which is why `validate()` runs `SHORTCUTS.validate` over it and
why a caller changing one binding sends **the whole object**: `Settings.set`
merges shallowly, so a partial patch would drop the other five.

Normalisation, in `shortcuts.normalize`:

- Modifier aliases fold together (`cmd`/`super`/`meta` → `Command`, `ctrl` →
  `Control`, `option`/`opt` → `Alt`), and output is always ordered `Command`,
  `CommandOrControl`, `Control`, `Alt`, `Shift`, key. Canonical form is what
  makes conflict detection a string comparison instead of a parser.
- **At least one modifier is required.** A bare global key is swallowed for
  every application on the machine — you would lose `S` in your editor.
- `''` is a valid, meaningful value: *deliberately unbound*. It is not the same
  as a missing key, which falls back to the default.
- Two actions cannot hold the same combo. Walking the table in order, the first
  claimant keeps it and the later one is cleared to `''` — clamp rather than
  reject, the same rule the rest of §7 follows. That is for a settings file:
  the recorder goes through `Shortcuts.assigning`, where the combo just typed
  wins and the action that held it is unbound.
- While a row records, every global hotkey is unregistered on both platforms
  (a live one would fire instead of being typed), and Delete or Backspace
  alone unbinds the action. macOS records the key's unshifted character.

Registration is in `main.js`: `unregisterAll` then re-register the whole set,
run at startup and again only when the `shortcuts` object actually changed —
re-registering on every unrelated settings write churns a system-wide
resource for nothing. `globalShortcut.register` returns `false` (and can throw
on a malformed accelerator) when another app already owns a combo; those land
in `shortcutErrors`, which `pomoppiSettings:get` merges into its reply exactly
as it already does for `loginItemError`, so the settings window can mark the
row instead of failing silently. `unregisterAll` again on `will-quit`.

The handlers do not second-guess the timer: `skip` and `reset` are no-ops from
idle (reset is also drawn disabled then, §3) inside `lib/timer.js` (§5) and are simply forwarded, rather than gated
here into a third place that has to know the rule.

### In-app keys `[both]`

Fixed, not rebindable — they cost nothing globally, and a second binding UI for
them would be more surface than they are worth. Active while the widget window
has focus:

| key | does |
|---|---|
| `Space` / `Enter` | start / pause |
| `S` | skip |
| `R` | reset |
| `O` | keep on top |
| `,` (or `⌘,`) | settings |
| `Esc` | dismiss the ring if it is ringing, otherwise hide the widget |
| `↑` / `↓` | focus length ±1 min, only while the clock steppers are visible |

Each routes through the same helper the corresponding button already calls —
`Space` does whatever the play button does, `↑`/`↓` go through
`stepFocusMinutes` and honour `clockSteppersVisible()`. A key that duplicates a
button's logic instead of calling it is how the two come to disagree.

The settings window closes on `Esc`, except while a shortcut row is recording,
where `Esc` cancels the recording — the nearer meaning wins, and a capture you
cannot back out of without also losing the window is a trap.

## 14. Snapshots (SVG) `[legacy]`

**Not implemented on either platform.** The `snapshot` global-shortcut id
and its `Alt+Shift+S` default were removed from `PomoppiCore/Shortcuts.swift`
too (a stale `"snapshot"` entry in a saved `settings.json` is ignored on
load), and `renderer/draw.js`'s recorder-pattern design described below has
no Swift equivalent — there is no SVG export code anywhere in this
codebase. Kept for intent only, in case this is revisited; nothing below is
currently true of either native app.

`Save snapshot to Desktop` — tray item (§9), global shortcut, or `P` on the
focused widget — writes the widget **exactly as drawn** to
`~/Desktop/Pomoppi-YYYY-MM-DD-HHMMSS.svg`.

It is vector, not a screenshot, and it is not a second renderer. Every drawing
primitive in `renderer/draw.js` bottoms out in `ctx.fillStyle = c;
ctx.fillRect(x, y, w, h)` — so a snapshot is `drawCanvas()` run once against a
**recorder** that answers to exactly those two members and collects the rects in
logical pixels. The module-level `ctx` is swapped for it and restored in a
`finally`; nothing else in the drawing path is aware SVG exists. That is the
whole design, and it is the reason the snapshot cannot drift from the widget:
there is no second implementation to keep in sync.

- `viewBox="0 0 118 132"`, `width`/`height` at the current `scale`,
  `shape-rendering="crispEdges"` so the pixels stay pixels at any zoom.
- **Rects are coalesced before serialising.** The frame and the pet are drawn a
  pixel at a time; emitted raw that is tens of thousands of elements. Runs of
  the same colour sharing `y` and `h` whose x-spans touch merge into one, and
  consecutive same-colour runs sit under a single `<g fill="…">`.
- No background rect. The canvas is transparent wherever nothing is drawn and
  the SVG says the same thing.

The renderer builds the string; **main writes the file**. The renderer never
supplies a path — main generates the name, resolves collisions with `-2`, `-3`,
and refuses a payload that is not a string, does not begin with `<svg`, or runs
past 4 MB. This is the only path in the app where bytes from a renderer reach
the user's disk, and §12's posture is why it is the narrow one.

## 15. Versioning and updates `[both]`

Added before v0.3.0 (`RELEASING.md` has the checklist that cuts a
release; the in-app update below shipped in v0.3.5) — the first time either platform's app
has shipped a version number that means anything beyond a source comment,
or made an outbound network call at all.

**Version source.** `Sources/PomoppiCore/Version.swift`'s `pomoppiVersion`
is the single source of truth; nothing else in the tree hardcodes its own
copy. `Scripts/version.js`'s `readVersion()` regex-reads it out for
`Scripts/make-app.js`, `Scripts/make-windows-app.js`, `Scripts/make-pkg.js`
and `Scripts/check-tag-version.js`, so all four always agree with whatever
the file says. `Scripts/set-version.js` is the one supported way to change
it (`node Scripts/set-version.js 0.3.0`) — never hand-edit the string in
place.

**Distribution.** GitHub Releases
(`github.com/lucabessiaristei/Pomoppi/releases`) is the one channel, for
both platforms: a macOS `.pkg` (`Scripts/make-pkg.js`, via `pkgbuild`) and
a Windows installer (`Scripts/make-windows-app.js
--installer`, `Scripts/pomoppi.iss` via Inno Setup). Both are built and
attached to the release by `.github/workflows/macos.yml` /
`windows.yml` on `release: published`, each gated by
`Scripts/check-tag-version.js` — the release tag, minus a leading `v`,
must match `pomoppiVersion` or the build fails loudly rather than shipping
a mismatched artifact.

**Unsigned, on purpose, for now.** Both platforms ship with no code
signing at all: no Apple Developer Program enrollment (so no notarization,
and Gatekeeper treats the `.pkg`/`.app` as from an unidentified developer),
no Windows code-signing certificate (so SmartScreen flags the installer).
This is **R2, deliberately deferred** — a cost/friction tradeoff at this
small a user count, not a technical blocker: both an Apple Developer
Program membership and a Windows EV signing certificate are recurring
costs that buy nothing the unsigned, hand-rolled pipeline doesn't already
do correctly (a structurally sound, single-instance-safe install). It is
revisitable the moment the audience or the friction below justifies it.
See `README.md` for the exact Gatekeeper/SmartScreen steps this currently
costs a recipient.

**The update checker.** `Sources/PomoppiCore/UpdateChecker.swift`
(shared) holds the actual "is there something newer" logic — `SemVer`
(numeric, per-component comparison), `parseLatestRelease`,
`isUpdateAvailable`, and the `checkForUpdate` orchestration, all
Foundation-only and driven through an injected `Fetch` closure so none of
it needs a real network call to exercise. Each platform's own
`AppUpdateChecker.swift` (`Sources/PomoppiApp/` / `Sources/PomoppiWindows/`)
owns the real transport and the scheduling on top of it.

It checks ~10 seconds after launch, then every 24 hours for as long as
the app keeps running; **no state is persisted across launches** — no
"last checked," no "skipped version" — because `/releases/latest` already
excludes drafts/prereleases server-side, so there is nothing worth
remembering between runs. Opt-out is `Settings.checkForUpdates` (default
`true`), a toggle in the Pomoppi tab's "Updates" section (§7) on both
platforms; a separate "Reset Pomoppi…" button lives in that tab's own
"Reset" section (wipes the storage dir after confirming — the in-app answer
to "fresh install," see §8's reinstall/upgrade semantics). "failed" on a
check is only reachable through an explicit manual check; a background
check's own failure stays silent and leaves the last result as it was, so an
update already on offer doesn't disappear offline; a 404 ("no releases yet")
is "no update". So is a newer release that doesn't yet
carry this platform's installer (published, CI still uploading): an update
is only ever offered when there's something to install, and until then the
row keeps its Check button to look again.

**In-app update (since v0.3.5).** Checking is background; downloading and
installing **never start without a click** — no auto-download, no
auto-install, no extra setting. When a check finds a newer release, the
Pomoppi tab's Updates row shows "vX available" with an **Update** button,
and the tray item ("Update available: `<tag>`") opens that tab instead of
a browser. Update picks this platform's asset out of the release
(`ReleaseAsset`/`UpdatePlatform` in `UpdateChecker.swift`, matched by name
prefix + extension), downloads it with `URLSession` (progress + Cancel in
the row), and checks it: size, plus SHA-256 (`SHA256.swift`, hand-rolled,
NIST-tested) against GitHub's per-asset `digest` when the API supplies
one. Only a file that passes has its quarantine marker stripped
(`com.apple.quarantine` / the `Zone.Identifier` stream) — which is why an
update never shows Gatekeeper or SmartScreen, only the first, browser-
downloaded install does — and is then handed to the platform's own
release installer:

- **macOS:** the `.pkg` (cached in `~/Library/Caches/Pomoppi/Updates`,
  reused while it still verifies, pruned once installed) opens in
  Installer.app, with its normal UI and password prompt. While it's open
  the widget drops below it (§9b R1). The pkg's `postinstall` quits the
  running copy and relaunches the new one. Cancelling the installer
  changes nothing; the row offers "Open again".
- **Windows:** the Setup `.exe` (in `%TEMP%`) runs with `/SILENT
  /SUPPRESSMSGBOXES /NORESTART` (a progress window, no wizard pages) and
  Pomoppi quits right after launching it. Setup's `PrepareToInstall` waits
  up to 5 s for Pomoppi's single-instance mutex to go away and force-closes
  a copy still running (an older version that doesn't quit by itself),
  then installs and relaunches it (the `WizardSilent` `[Run]` entry).
  RestartManager (`CloseApplications=yes`) alone isn't enough: on Windows
  on ARM the system's XtaCache service also holds the x64 build's files, a
  per-user Setup can't close it, RestartManager then closes nothing, and
  the copy failed and rolled back. Only an
  Inno-installed copy (`unins000.exe` next to the exe) offers Update; any
  other copy gets the release page.

**Launch alert.** The first background check after launch (~10 s in) may
raise one alert — "Pomoppi `<tag>` is available", buttons **Update** /
**Later** — when it finds an update and no install is already under way. The
24h rechecks and the manual Check never do, and it shows at most once per
launch; nothing is remembered across launches, so "Later" just means it asks
again next launch. If a focus or break is running the alert adds that
updating will close Pomoppi and the session under way won't be recorded.
Update opens Settings on the Pomoppi tab (as the tray item does) and starts
the update; on Windows a copy Inno didn't install shows **Open release
page** instead and opens it. macOS uses an `NSAlert` with the app icon;
Windows uses `TaskDialogIndirect` (`UpdateAlert.swift`).

**Settings banner (macOS).** While an update is on offer and not under way,
every Settings tab but Pomoppi shows a strip on top: "Pomoppi `<tag>` is
available", What's new, **Later** (hidden until the next launch) and
**Update** (switches to the Pomoppi tab and starts it, with the confirmation
below). Windows doesn't have it yet (`BACKLOG.md`).

If a focus or break is running, Update confirms first ("A session is in
progress. Pomoppi will close to finish updating."), since a session cut
short is never logged. Any failure leaves the installed app untouched and
offers Try again plus the release page. Install state lives on
`AppUpdateChecker`, not the settings window, so a download survives
closing it.

**What the check proves.** The `digest` catches a truncated or corrupted
download; it does not prove who published it, because it arrives in the
same HTTPS response as the download URL. Until code signing (R2) the trust
root is TLS to `api.github.com` plus the GitHub account that owns the
repository — the same as the notifier before it, except the app now runs
what it downloaded.

**Security posture.** Exactly one API endpoint, `GET
https://api.github.com/repos/lucabessiaristei/Pomoppi/releases/latest`,
hit on the schedule above and nowhere else; the only other request is the
asset download a user's Update click starts, from the URL that response
names. No telemetry, no analytics, no
crash reporting. Feedback (§17) adds no network code: it opens an email in
the user's own email app. Nothing is sent but a `User-Agent: Pomoppi/<version>`
header plus the two GitHub-API-version headers `requestHeaders(appVersion:)`
sets — no request body, no user data, no machine identifier of any kind.
Nothing about the response is persisted to disk; the parsed result lives
only in memory for the running session
(`AppUpdateChecker.latestResult`) and is gone at the next launch.

## 16. Transfer `[both]`

Moves settings and/or the pomodoro log between computers offline
(`TransferCodec*.swift` in `PomoppiCore`; the UI is under "The Transfer window" below).
One binary payload, carried as a text code, a `.pomoppi` file, or a QR. This
section is the byte format, complete enough to implement elsewhere. Format
version **1**.

### Primitives

- **varint**: unsigned LEB128 (7 bits per byte, low group first, high bit =
  more), at most 10 bytes.
- **int**: a signed value zigzag-mapped (`(n << 1) ^ (n >> 63)`) then a varint.
- **string**: varint byte length + UTF-8 bytes.
- **block**: varint byte length + that many bytes.

### Container

```
varint  format version (1)
varint  flags
block   settings block        (only if flag bit 0)
block   log block             (only if flag bit 1)
4 bytes checksum = first 4 bytes of SHA-256 over every byte before it
```

Flags: bit0 settings present, bit1 log present, bit2 titles omitted, bit3
details omitted, bit4 sub-minute skips omitted (bits 2-4 are informational
for the import preview), **bit5 reserved for multi-part codes** (a v1 reader
refuses it: `multipart`), any higher bit is `malformed`. The reader checks
the version first (anything but 1 = `unsupportedVersion`, whatever follows),
then the checksum (`badChecksum`), then parses; bytes left over after the
blocks are `malformed`. Nothing is applied on any error.

Carriers of the same bytes: **text code** `pomoppi1-` + base64url (RFC 4648
URL-safe alphabet, no padding), one unbroken token (readers trim surrounding
whitespace, require the prefix); **file** `transfer-YYYY-MM-DD.pomoppi`
holding the text code as UTF-8 text (readers also accept a file of the raw
bytes); **QR**, only ever one: a payload too big for one code has no QR,
the text code and the file carry it (see "QR").

### Settings block

The sender's transferable settings as a difference from the defaults, a
sequence of fields: `varint key = fieldNumber << 3 | wireType`, then the
value. Wire types: **0** varint, **1** exactly 3 bytes, **2** block. A reader
skips unknown field numbers by wire type (an unknown wire type is
`malformed`); a known field with the wrong wire type is `malformed`; a field
that repeats overwrites. A field absent means "the default", so applying a
payload sets every transferable setting (to the sent value or the default).
**Field numbers, bit positions and registry orders below are permanent and
add-only.**

| # | wt | Field | Value |
|---|---|---|---|
| 1 | 0 | focusMinutes | seconds (`round(minutes * 60)`) |
| 2 | 0 | shortBreakMinutes | seconds |
| 3 | 0 | longBreakMinutes | seconds |
| 4 | 0 | longBreakEvery | int as varint |
| 5 | 0 | bool mask | bit set = that bool differs from its default (flipped) |
| 6 / 7 | 0 / 2 | friend | registry index / unknown id as string |
| 8 / 9 | 0 / 2 | frameStyle | idem |
| 10 / 11 | 0 / 2 | background | idem |
| 12 / 13 | 0 / 2 | chime | idem |
| 14 / 15 | 0 / 2 | language | idem (`system` is the default, never sent) |
| 16 / 17 | 0 / 2 | colorScheme | idem |
| 18 | 1 | inkColor | R, G, B bytes |
| 19 | 1 | paperColor | R, G, B bytes |
| 20 | 0 | scale | varint |
| 21 | 0 | opacity | percent, `round(opacity * 100)` |
| 22 | 0 | ringSeconds | tenths, `round(seconds * 10)` |
| 23 | 2 | shortcuts | concatenated shortcut entries (below) |

Never transferred (machine-local, kept from the receiving machine):
`diaryFolderPath`, `launchAtLogin`, `startHidden`, `alwaysOnTop`.

Bool mask bits: 0 autoStartBreaks, 1 autoStartFocus, 2 loggingEnabled, 3
raiseOnEnd, 4 reverseTrayClick, 5 checkForUpdates, 6 soundEnabled, 7
askForTaskName. Defaults: `PomoppiSettings.defaults` of the sender's
format version (25/5/15 min, every 4, autoStartBreaks on, autoStartFocus
off, logging on, friend namidappi, frame scallopy, background grid, ink
`#276231`, paper `#80B391`, color scheme auto, raiseOnEnd on,
reverseTrayClick off, scale 2, opacity 1.0, checkForUpdates on, language
system, sound on, chime classic, ring 5 s, askForTaskName on, default
shortcuts below).

**Enum registries** (index = position, frozen; never the live lists):
friend `namidappi, onanippi, gemuppin, jankuppin, utsupon`; frameStyle
`ziggy, scallopy, splotchy, wavey`; background `grid, luna, tatami`; chime
`classic, chord, jingle, soft`; language `en, de, es, fr, it`; colorScheme
`auto, light, dark`. A sender writes the index when its id is in the
registry, else the id as a string in the odd field. A reader ignores an
index it has no entry for (keeps the default) and then validates the result
like a settings load (unknown ids clamp to the default).

**Shortcuts** (field 23): only actions whose accelerator differs from the
default (including cleared ones). Entry:

1. varint action ref: `0` = a string id follows, else index + 1 into
   `toggleWidget, startPause, skip, reset, toggleOnTop, openSettings`
   (defaults `Alt+Shift+P`, `Alt+Shift+Space`, `Alt+Shift+K`,
   `Alt+Shift+R`, `Alt+Shift+T`, `Alt+Shift+,`);
2. varint modifier mask: `0` = unbound (no more bytes); else bits 0
   Command, 1 CommandOrControl, 2 Control, 3 Alt, 4 Shift (joined in that
   order, `+`-separated, key last). Bit 5 (value 32) = the whole accelerator
   follows as a string (used for anything that isn't canonical);
3. unless unbound or raw: varint key ref: `0` = string follows, else index
   + 1 into the key table: `A`-`Z`, `0`-`9`, then the punctuation keys
   ``` ` - = [ ] \ ; ' , . / ~ _ + { } | : " < > ? ```, then `Space Tab
   Backspace Delete Insert Return Enter Up Down Left Right Home End PageUp
   PageDown Escape Plus PrintScreen`, `F1`-`F24`, `numdec numadd numsub
   nummult numdiv`, `num0`-`num9`.

Precision: minutes are quantized to whole seconds, opacity to whole percent,
ringSeconds to tenths (the encoder compares against the quantized input).

### Log block

Layout: four string tables, then the pomodoros.

```
table titles     varint count, strings   (non-empty tasks, most used first)
table timeZones  idem                     (identifiers)
table versions   idem                     (appVersion)
table friends    idem                     (friend ids NOT in the friend registry)
varint pomodoroCount
pomodoro * pomodoroCount
```

A **pomodoro** is a run of consecutive entries with the same `pomodoroStart`
(entries without one, consecutive, form a run too). `T` is its
`pomodoroStart`, or its first entry's `startTime` when it has none. All
times are whole seconds (the encoder refuses fractional dates).

References: *title ref* 0 = empty task, else table index + 1; *tz/version
ref* 0 = absent, else index + 1; *friend ref* 0 = absent, 1-5 = friend
registry index + 1, else 5 + (index + 1 into the friends table); *optional
code* 0 = absent, else `zigzag(value) + 1`.

```
int     T minus the previous pomodoro's T (first: minus 0)
varint  flags: bit0 no pomodoroStart, bit1 friend same as previous pomodoro,
        bit2 focusCount same, bit3 timeZone same, bit4 appVersion same,
        bit5 pomodoro has no pausedSeconds   (higher = malformed)
varint  title ref                    (of the first entry)
varint  friend ref        if bit1 clear
varint  focusCount optional code if bit2 clear
varint  tz ref            if bit3 clear
varint  version ref       if bit4 clear
varint  entry count
entry * count
```

"Previous" starts as absent (refs 0, focusCount absent) before the first
pomodoro. The pomodoro's title/friend/focusCount/tz/version are those of its
first entry; its `pausedSeconds` presence too (bit5).

**Entry**: one flag varint `b` (< 128), then values in this order:

- `b` bits 0-1 phase (0 focus, 1 shortBreak, 2 longBreak, 3 = a phase
  string follows right after `b`), bit2 completed, bit3 starts exactly where
  the previous entry ended (first entry: at `T`), bit4 plannedSeconds equals
  the last planned of this phase, bit5 pausedSeconds is 0, bit6 all derived
  values match (no exceptions mask), bit7 must be 0.
- varint exceptions mask, only if bit6 clear.
- int gap = startTime - previous end (first: - `T`), only if bit3 clear.
- int plannedSeconds, only if present and bit4 clear.
- int pausedSeconds, only if present and not 0 (bit5).
- int length, only if the entry is not completed.
- one payload per set exceptions bit, in bit order.

"Last planned" is tracked per phase code across the whole log, starting at
1500 (focus), 300 (shortBreak), 900 (longBreak), 0 (custom phase string),
and updated by every entry that has plannedSeconds.

**Derivation** (what a reader fills in unless an exceptions bit overrides):

- `length` L: planned (0 if absent) when completed, else the stored int.
  The entry's `durationSeconds` = L, `endTime` = start + L + paused (0 if
  absent), `durationMinutes` = `max(0, round(L / 60))` (half away from zero).
- paused is present iff the pomodoro has it (flag bit5 clear), planned is
  present, `durationSeconds` is present.
- day/month/year = `startTime` in the proleptic Gregorian calendar of the
  entry's timeZone (UTC if absent or unknown).
- `focusNumber` = `max(1, previous entry's focusNumber (0 if absent, or none)
  + (1 if this is a focus))` within the pomodoro.
- task, friend, focusCount, timeZone, appVersion = the pomodoro's;
  `pomodoroStart` = `T` unless flag bit0.

**Exceptions bits** (permanent), payloads in this order:

| Bit | Meaning | Payload |
|---|---|---|
| 0 | day/month/year differ | int year, int month, int day |
| 1 | durationMinutes differs | int |
| 2 | durationSeconds is absent | none |
| 3 | completed entry whose length is not its planned | int L |
| 4 | plannedSeconds absent | none |
| 5 | pausedSeconds presence is the opposite of the pomodoro's | none |
| 6 | endTime differs | int, actual end minus predicted end |
| 7 | focusNumber differs | optional code |
| 8 | task differs | title ref |
| 9 | friend differs | friend ref |
| 10 | timeZone differs | tz ref |
| 11 | appVersion differs | version ref |
| 12 | focusCount differs | optional code |

Higher bits are `malformed`. Entry order is the order of the log array and is
preserved.

### Options (lossy by design, sender side)

Titles off: every task becomes empty. Details off: `pausedSeconds`,
`appVersion` and `timeZone` become absent, and each `endTime` moves earlier
by the dropped paused time, so it still follows from start + duration.
Day/month/year and start are kept (day/month/year via exceptions where the
UTC prediction misses). Sub-minute skips off: focus entries that are not
completed and shorter than 60 s are dropped (a dropped focus makes the next
focusNumber an exception once). Each is a header flag.

### Encoding safety and import

The encoder decodes its own output and compares it to the (option-
transformed) input; any difference throws `selfCheckFailed` and no code is
produced. Import: `TransferCodec.applying(sent, to: local)` sets every
transferable setting from the payload and keeps the four machine-local ones,
then clamps; `SessionLogger.mergeImported` adds the pomodoros whose
`pomodoroStart` (whole seconds) is not in the log yet, keeps all local ones,
sorts by `startTime` and writes once (importing twice changes nothing;
entries without a `pomodoroStart` are not imported).

### QR

A transfer can be shown as a QR code (`QREncoder.swift`, hand-rolled, no
dependency). The QR payload is the raw container bytes above, not the text
code. Byte mode only, error correction level M, the smallest version
(1-40) that fits, lowest-penalty mask of the 8; 2331 bytes is the most a
v40-M code holds, anything bigger gets no QR (the code and the file remain).
`PixelCanvas+QR.swift` draws plain square modules, always black on white
(never themed), with a 4-module quiet zone, at an integer module scale.

Reading an image back is `QRDecoder.decode(luma:width:height:)` (`QRDecoder.swift`,
`QRDecoder+Locate.swift`, `QRReedSolomon.swift`; hand-rolled, Foundation-only): a
grayscale buffer in, the byte-mode payload out, or `notFound` (no finder
triple), `unreadable` (format info or Reed-Solomon failed) or `unsupported` (a
valid code that isn't level M / byte mode). It binarizes adaptively, finds the
three finder patterns, takes the version from the number of runs along the
timing patterns, pins the fourth corner on the bottom-right alignment pattern
(refitting through every alignment pattern on v7+), samples the grid through a
perspective transform and corrects each block with Reed-Solomon. Loading an
image file into a luma buffer is the platform's job. Windows uses this decoder
for imported images; macOS uses Vision (more robust) and keeps this one as the
reference both are tested against.

### The Transfer window

Opened from the Pomoppi tab's Transfer section: its own window, one
instance (reopening brings it to the front), resizable (vertically above
all; macOS remembers its frame), default about 500×760. Send / Receive at
the top; the middle scrolls (macOS: fade gradients at whichever edge has
more content; Windows: a native scroll bar); a bottom bar stays pinned
for the actions. No Close button: the window's own close does it.

- **Send** snapshots the current settings and log when the window opens
  from closed. Top to bottom: the QR on a white rounded card (crisp, a
  whole number of pixels per module, black on white; too big: a message on
  the card instead, never a second QR), "Scan or photograph this code on
  the other computer, or send it the code or the file", then the Include
  toggles: Settings, Pomodoro history, and under history Task titles,
  Focus sessions skipped under a minute, Details, all on; the three
  collapse away while history is off. Leaving any of them out shows "What
  you leave out won't reach the other computer". Every change re-encodes.
  The pinned bar: "≈ size · QR n×n · N characters" (or "too big for a QR
  code"), **Copy code** (the text code; a checkmark and "Copied" for 2 s),
  **Save QR image…** (PNG, 8 px per module, "Pomoppi Transfer.png"; off
  when too big), **Save file…** (the text code, `transfer-YYYY-MM-DD.pomoppi`).
- **Receive** is one dashed drop zone that stretches to the window's
  height, contents centered: Gemuppin's line art alone (only its outline
  pixels, 2 px per sprite pixel, in the system's secondary gray, no
  backdrop, idling through its two frames; still under Reduce Motion),
  "Drop it here", "A photo or screenshot of the QR code, or a .pomoppi
  file", then "or" and **Open file…** (an image goes to the QR reader,
  anything else is read as a code) and **Paste code**. macOS highlights the
  zone while something is dragged over it and also takes dropped text. Reading an image shows "Reading…" (macOS reads off
  the main thread). macOS reads images with Vision, trying both byte-mode
  count widths and keeping the payload whose checksum passes, then falls
  back to `QRDecoder`; Windows loads images with GDI+ (PNG, JPEG, BMP, GIF,
  TIFF) into `QRDecoder`. A file whose text starts with `pomoppi1-` is
  read as a text code, otherwise as raw bytes. Errors show in red, one line
  plus "Nothing was changed" (macOS also shakes the zone).
- **Preview** replaces the drop zone before anything is written: "N
  pomodoros (M new)", whether the settings differ from the local ones (and
  how many), and whether titles or details were left out by the sender.
  Checkboxes: apply the settings (on when they differ) and add the new
  pomodoros (shown, and on, only when there are new ones). **Import** and **Cancel** sit in the
  pinned bar (macOS: Return and Esc). Import applies the settings through
  the store (so everything re-applies live) and merges the log, then
  refreshes the Diary tab and viewer; the result shows with a checkmark
  above the drop zone. **Cancel** goes back.
- **Motion (macOS):** crossfade plus a short slide between Send and
  Receive, crossfades when the QR changes, springy collapse, bounce on
  Copied and on a finished import, shake on an error. With Reduce Motion
  only fades remain.

## 17. Feedback `[both]`

Added after 0.6.3 (`Sources/PomoppiCore/Feedback.swift`; each platform's
Pomoppi tab is the UI). **Pomoppi doesn't take feedback: it opens an email
from the user to Luca in their own email app.** The user writes it there,
sees every word and presses Send there.

**Safe by construction.** No feedback server and no feedback network code.
Nothing the user types passes through Pomoppi: not a link, not the
clipboard, not a draft. Pomoppi adds exactly one line to the email, shown
in the section before the click and deletable in the email. No pictures,
settings or history are ever attached. Rules that keep it that way:

- The `mailto:` link holds only the address, the fixed English subject
  `Pomoppi feedback`, and the body: the localized template ("What
  happened, or what you'd like:" / "What you expected:") and the version
  line, "— Pomoppi <version> · <system> · <architecture> (you can delete
  this line)". RFC 6068 encoding: UTF-8 percent-encoding, `%20` for
  spaces, `%0D%0A` for line breaks.
- `FeedbackVersionLine` has exactly three fields (version, system,
  architecture). Don't add a fourth: tests pin the line's shape. Windows'
  architecture names the machine and, when different, what Pomoppi runs
  as ("ARM64, running as x64").
- Nothing personal in the link means a browser handling `mailto:`
  (webmail) is fine as is.
- **No email app**: detected before the button shows (on Windows a bare
  `mailto:` with no handler opens a Store dialog, a dead end), the button
  is replaced by "No email app set up, copy the address and write from
  your webmail". macOS always has Mail, so the button is always there.
- **How this email is handled** opens a small panel inside the app, never
  a web page: it lands in Luca's own iCloud Mail inbox, it's ordinary
  email (not end-to-end encrypted), he reads and answers every email
  himself (no auto-replies, no ticket numbers), and the reply goes to the
  address the user wrote from. No "no AI reads this" claim: Apple Mail has
  AI features of its own, so it couldn't be honestly promised.
- One reassurance, said once, as a fact: the footer. No privacy boasting,
  no mascot, no "help improve Pomoppi", and Pomoppi never asks for
  feedback on its own.

Address: `pomoppi@lucabessiaristei.it`. The window-only screenshot tip
lives in `README.md`, not in the app.
