# T188-SYN-NV81P -- the screen audit runs on a host with no display

The UX lane's only receipt is `scripts/probe_ui_screens.sh`. In a fresh sandbox
it printed nothing:

```
$ sh scripts/probe_ui_screens.sh
scripts/probe_ui_screens.sh: 32: exec: xvfb-run: not found
```

and the direct attempt hung instead of failing:

```
$ godot --headless --path game --script res://tests/probe_ui_screens.gd
Terminated          # 300 s, no line printed, no screen staged
```

Two causes, both in the instrument:

1. **`_wait_frames` awaited `RenderingServer.frame_post_draw`.** That signal never
   fires without a renderer, so the very first staged screen waited forever.
2. **The wrapper `exec`d `xvfb-run` unconditionally.** A host without Xvfb could
   not run the audit at all, and the shell exit said nothing about why.

## The law: two passes, and a skipped one is named

The audit measures rects, minimum sizes, text and the pane board -- pure Control
layout -- and separately photographs the viewport. Only the second needs a
display. So:

- `display_present(server_name := "")` is the one mode law, with a seam the test
  drives both ways.
- `draw_waits(present)` is `2` with a display and **`0` without**: no display, no
  draw to wait for.
- `_shot` in measurement mode prints `INK SKIPPED <screen> (no display: the
  measure pass still judged it)` and returns null. A silent skip would read as a
  clean frame, which is the one thing a receipt must never do.
- `_run` prints `MODE full: measure + ink` or
  `MODE measurement-only: the ink pass is skipped by name (headless)`, and a dummy
  renderer is a FAILURE only when a display is present.
- The wrapper falls back to `--headless` when `xvfb-run` is missing, and
  `PROBE_MODE=headless|display` overrides the choice.

## The second defect the headless pass exposed: the canvas

With no window, `root.get_visible_rect()` answers a **square** (1280x1280 here),
so a panel that asks the viewport for room measured against a screen no player
has. The settings board picks its tall-canvas size exactly that way and read
**1101x1101 on a 1280x720 canvas** -- a defect no player meets, and a number that
would have sent the next round chasing the wrong panel.

The measure pass now reads the **stretch target** from `ProjectSettings` and
stages every screen in a `SubViewport` of that size, so every `get_viewport_rect()`
and every `FULL_RECT` answers what a player's screen answers:

| screen | before (root's square) | after (player's canvas) |
| --- | --- | --- |
| 12_settings | pane 1101x1101 @ (89.6, 89.6) | pane **700x619** @ (290, 50.4) |
| 06_character | pane 600x640 @ (340, 320) | pane **600x619** @ (340, 50.4) |
| 10_dialogue | pane 1180x320 @ (50, **800**) | pane **1180x320** @ (50, 240) |
| 09_quest_log | pane 500x450 @ (390, 415) | pane **500x450** @ (390, 135) |

`09_quest_log` keeps its 500x450 pane, which is T181-SYN-XJZ1K's law: a screen is
judged in its real pane, not the staged rect.

## The audit is now a gate in the PROMOTE tier

`probe_ui_screens` and `test_probe_ui_screens_mode` are members of `[ui]`, and the
stale `[untriaged]` pin is gone (the ratchet went 50 -> 49). `[ui]` is a
full-tier set (`scripts/testtiers.conf`), so the audit runs in CI on a PROMOTE --
a PR into `main`, a push to `main`, or a PR carrying the `full-ci` label -- not on
every PR. The plan job said it plainly on this PR:

```
[select] game/tests/probe_ui_screens.gd -> ui
[tier] full-only, deferred to the promote (or the full-ci label): ui
[ci] sets: smoke agent combat data economy frame instances net
```

That is still the difference between a gate and a receipt: it runs without a
human remembering, and a regression lands red at the promote instead of never.
The local loop stays `sh scripts/godot_test_runner.sh probe_ui_screens` (16 s).

## Receipts

```
$ WIDTH=1280 HEIGHT=720 sh scripts/probe_ui_screens.sh
probe_ui_screens: canvas (1280.0, 720.0) window (64, 64) renderer=
  MODE measurement-only: the ink pass is skipped by name (headless)
  ... 13 screens measured ...
=== FINDINGS (0) ===
=== checks=12 fails=0 ===        exit 0

$ WIDTH=800 HEIGHT=450 sh scripts/probe_ui_screens.sh
=== FINDINGS (0) ===
=== checks=12 fails=0 ===        exit 0
```

`test_probe_ui_screens_mode`: **19 passed, 0 failed**, and it fires when the law
is reverted -- stubbing the wait guard back to `range(2)` and dropping the
wrapper's `--headless` gives `FAIL the guarded loop is the only owner of that
await` and `FAIL the wrapper has a headless fallback`, exit 1.

## Still ugly

- The ink pass still needs a display. The measure pass cannot see colour, ink
  coverage or a frame that failed to draw -- `PROBE_MODE=display` under Xvfb stays
  the only way to photograph a screen.
- `10_dialogue` stages at y=240 by its own authored offset, not by the HUD's
  bottom-anchored seat; the pane fits the canvas, but the seat is a staging
  approximation and a real HUD run is the only proof of where it lands.
- T175-SYN-6P55H ("price before the press, at the trade's own quantity") looks
  already satisfied on cairn -- `test_shop_pane` leg M pins the shop half and
  `mount_ui.purchase_refusal` the stable half -- but nothing has closed the row.
  Next UX round should verify and close it rather than re-implement it.
