# Next release — what's in it

Running list of what has landed on `main` since v0.7.0 (released
2026-10-08), so the release notes write themselves. Cut it with
`RELEASING.md`, then empty this file for the next one.

## Changes

- **Open at login really turns off (macOS):** an old "Open at Login" entry
  kept opening Pomoppi with the setting off; it's now removed.
- **"Pop to the front when a focus or break ends" works**, on both
  platforms. It did nothing before. It never takes the keyboard.
- **Settings:** Sound is now Alerts and holds everything that happens when a
  phase ends. Settings changed from the tray, a shortcut or the widget show
  up at once in an open Settings window.
- **Shortcuts:** Delete turns one off, a combo already in use moves to the
  one being recorded; on macOS recording no longer triggers the current
  shortcuts, and combos with Shift and a symbol or number work.
- Play during the ring starts the next phase instead of pausing it.
- A phase that ended while the computer slept is logged at its real end.
- A damaged history file is kept as a backup instead of being overwritten.
- An update on offer no longer disappears after a check made offline.
- **Update banner** on top of Settings when a new version is out (macOS).

## To verify

- **Alerts on both platforms, by eye:** the widget comes forward at the end
  of a phase, from hidden and from behind another window (with "Keep on
  top" off too), without taking the keyboard.
- **Shortcut recording on macOS:** record ⌥⇧, and ⌥⇧1, clear one with
  Delete, and close Settings mid-recording: the hotkeys must work again.

- **Feedback on Windows 11 with no email app set up**: the "No email app
  set up" line shows instead of the button (no Store dialog). And with
  new Outlook / classic Outlook / webmail in a browser as the handler.
- **In-app update relaunch, end to end**, now that v0.4.0 is out: from an
  installed v0.3.5, Update to v0.4.0 must close, update and reopen the app
  on its own, on both platforms (Windows: a copy installed with its Setup).
- **First launch of 0.4.0 over an older log**: pre-0.4.0 entries are
  removed once and `sessions.json` gets `"version": 2`.
