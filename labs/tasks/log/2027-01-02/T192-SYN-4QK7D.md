# T192-SYN-4QK7D -- the audit seats panes in the box a player gets

Follow-up to `T181-SYN-XJZ1K` (the pane law). That round taught the audit to
judge a screen's contents in the screen's own pane. This one is the same
question one level out: **which box is the pane seated in?**

## The fault, measured

`sh scripts/probe_ui_screens.sh` on cairn, headless, 1280x720:

```
09_quest_log: pane=500x450 board=[P: (390.0, 415.0), S: (500.0, 450.0)]
```

A 500x450 pane at y 415 on a 720-tall canvas ends at 865 -- 145 px below the
bottom edge -- and nothing in the audit could say whether that was a real
off-canvas pane or a staging artefact. It was an artefact, and the audit had no
leg that could tell.

The cause is one line. `UIPanel.seat_board` centres a pane in its OWN box, and
while that box is still zero (the first seat runs before the layout gives the
pane a size) it fell back to `get_tree().root.get_visible_rect()`. A headless
root's canvas is SQUARE: 1280x1280, so `(1280 - 450) / 2 = 415`. The audit staged
its screens in a 1280x720 SubViewport, so the layout host and the seat box were
two different rectangles, and the number it printed belonged to neither a player
nor a screen.

## The law

The fallback is `get_viewport_rect()` -- the viewport the pane LIVES in, the same
reader `_clamp_panel_to_viewport` already uses 200 lines above. In production the
pane's viewport IS the root window, so no player-visible seat moves. In a staged
1280x720 host the seat is 1280x720 too, so the audit measures the pane a player
gets.

## The receipt: the shipped client, driven with Playwright

`scripts/probe_ui_screens.sh` cannot prove what a player sees, so the shipped
staging client was driven in Chromium (Playwright, 1280x720 viewport,
SwiftShader) through Start playing -> Continue offline -> Create New -> Human ->
Warrior -> Enter World, then `j`. The client publishes its accessibility surface
with rects; the journal's own pane row reads:

```
{"id":"ui:GlobeWorld/HudLayer/MenuManager/QuestUI/Panel","action":"Quest Journal",
 "rect":{"h":450,"w":500,"x":390,"y":135}}
```

**Live: (390, 135) 500x450. The audit after the fix: (390, 135) 500x450. The
audit before the fix: (390, 415).** The instrument now prints the box a player
gets, and the live client is the oracle for it.

## The gate

`game/tests/test_panel_seat_box.gd` (in `[ui]`, `scripts/testsets.conf`):

| leg | what it pins |
| --- | --- |
| A | in a 1280x720 host the journal's pane is centred in the canvas and wholly inside it |
| A | (second) the pane's bottom edge is inside the canvas -- the leg that would fire on a real off-canvas pane |
| B | in a 1280x1280 host the same pane seats at (390, 415): the square box, the audit's old number, the control |
| C | the seat and the clamp read the same viewport reader (source leg, so a second box reader cannot grow back) |

Measured with the fix: `A (390, 89) 500x542` (the height is the content's, so the
leg reads the centre law rather than a literal y), `B (390, 415)`, `C pass`.
Negative control: restoring `tree.root.get_visible_rect()` reddens A and C.

## The other panes moved too

Every pane the audit seats through `seat_board` had been read against the square
box. After the fix, at 1280x720: stable `y 126 -> 63` (`(720-594)/2`), settings
`y 100.8 -> 50.4` (`(720-619.2)/2`), journal `y 415 -> 135`, character and shop
unchanged (already centred). `FINDINGS (0)`, `checks=12 fails=0` at both scales.

## What is still ugly

- The audit's `pane=` line prints the pane and the board, but not the canvas the
  seat used. A reader still has to know which box `seat_board` read to interpret
  a y. Printing `canvas=` beside `board=` is the obvious next step.
- The live drive is a manual Playwright run, not a gate: it needs the deployed
  site and a wasm client under SwiftShader (~90 s). The rects it prints are the
  only oracle for the seat law that does not share the audit's own assumptions.
- `[ui]` is full-tier, so this gate runs at the promote, not on every PR.

## Board rows closed with this round

- `T175-SYN-6P55H` -- verified as law on cairn last round (#630); a later board
  merge re-added the row as `in progress`. Re-closed here, no code.
- `T181-SYN-XJZ1K` -- the pane law landed (#558/#583 line); this round ran it end
  to end (both scales, negative control) and closed the row with the receipt.
