# T189-SYN-HANKS -- T175 is already law, and the dialogue sits on the HUD seat

Two of the things T188-SYN-NV81P left as "still ugly". One is a row that was
already satisfied; the other is a note that was simply wrong.

## 1. T175-SYN-6P55H -- verified against cairn, then closed

The row asked for "price before the press": a shop or stable row states the
till's refusal before the click, **at the trade's own quantity**. It holds on
cairn, in both panes, and both halves are pinned by tests that pass.

**The shop** (`game/ui/components/shop_ui.gd`). `can_buy` IS the till's read:

```gdscript
func can_buy(entry: Dictionary) -> bool:
	return not entry.is_empty() and _trade_refusal(entry) == ""
```

and `_trade_refusal` asks at the stepper's quantity, not at one unit:

```gdscript
var qty: int = _qty_stepper.value if _qty_stepper else 1
var need := unit * maxi(1, qty)
if have >= need:
	return ""
return VendorService.shortfall_sentence(need, have, cid, _currency_label(cid))
```

`test_shop_pane` leg M pins it on the built pane -- a hero holding 20 gold, a
12-gold ware, the stepper at 2:

```
PASS: M one unit inside the purse is buyable, and says nothing  [disabled=false note='']
PASS: M two units past the purse grey the Buy button  [value=2 disabled=true]
PASS: M the refusal line states the TRADE's shortfall in the till's words
      [note='Not enough gold (need 24, have 20)']
PASS: M the refusal never lands inside the price line (the total still reads)
      [info='Canon Boots -- 12 gold each (total: 24)']
PASS: M the greyed stop states the shortfall's number  [text='Need 4 more']
PASS: M a greyed stop does not fire: the press leaves the purse alone  [gold 20 -> 20]
PASS: M dropping back inside the purse relights the button and clears the line
```

**The stable** (`game/ui/components/mount_ui.gd`). The row asks
`RideService.purchase_refusal(player_id, mount_id)` and greys its own Buy:

```
PASS  E3 -- a short purse greys the row's Buy before any press -- btn=true disabled=true
PASS  E3 -- the row states the till's sentence, in the error ink
      -- why='Not enough gold (need 150, have 50)'
PASS  E3 -- the greyed button carries the same sentence as its tooltip
```

A mount has no quantity stepper (one purchase is one mount), so "the trade's own
quantity" is the unit price there. Nothing to add: **no code, row closed.**

## 2. The dialogue pane -- it lands on the HUD seat, and T188's note was wrong

T188 closed with "`10_dialogue` stages at y=240 by its own authored offset, not
by the HUD's bottom-anchored seat; only a real HUD run proves where it lands".
That sentence was wrong twice over, and this round measured both halves.

**The seat is authored in the pane.** `DialogUI._setup_panel`:

```gdscript
set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
offset_left = DIALOG_SIDE_MARGIN      # 50
offset_top = -(DIALOG_BOTTOM_GAP + DIALOG_HEIGHT)   # -(160 + 320)
offset_right = -DIALOG_SIDE_MARGIN
offset_bottom = -DIALOG_BOTTOM_GAP    # -160
```

So `y = 240` is not an offset at all -- it is `720 - 160 - 320`, the bottom
anchor doing its arithmetic on a 1280x720 canvas. The pane's own comment says
what the 160 clears: the action bar, the self frame, the chat dock and the Back
chip.

**The audit's staging does not move it.** `probe_ui_screens` adds each scripted
screen to a canvas-sized host and then forces `FULL_RECT` on it -- an
approximation that models "the panel's host layer fills the screen". For this
pane the approximation is inert: staged both ways the rect is identical.

| staging | rect on a 1280x720 canvas |
| --- | --- |
| real HUD host (add only) | `(50, 240)` **1180x320** |
| the audit's staging (add + FULL_RECT) | `(50, 240)` **1180x320** |

So the number T188 printed **was** the authored seat, and no offset needed
fixing. The instrument's blanket `FULL_RECT` is still an approximation worth
naming (a pane that sets anchors in `_ready` and never re-seats would be
measured wrong), which is why the new gate measures the HUD path and the audit
path side by side instead of trusting either.

**At 800x450 the pane does not re-flow.** `project.godot` stretches one canvas
into the window (`stretch/mode="canvas_items"`, `aspect="expand"`), and 800x450
is the same 16:9 shape as 1280x720, so the canvas stays 1280x720 and the pane
keeps its canvas rect, drawn 0.625x smaller -- `(31.25, 150)` at `737.5x200` on
the glass. The measured canvas rect is identical at both sizes.

**And the failure mode is real, just not ours.** Staged on a *re-flowed* 800x450
canvas the same pane lands at `y = -30`: 320 + 160 = 480 is taller than 450, so
its top edge leaves the screen. That is the leg that proves the new gate can
fire, and the reason the stretch setting is part of the law.

### The gate

`game/tests/test_dialog_seat.gd`, 14 legs, in `[ui]`:

- **A** the pane declares its own seat, and it is 50 / 320 / 160 (read off the
  pane's constants, not copied).
- **B** the seat at 1280x720 is exactly `(50, 240, 1180, 320)` and inside the
  canvas.
- **C** the audit's `FULL_RECT` staging leaves that seat alone, and the staged
  rect is the one the audit printed.
- **D** the project stretches one canvas (mode, viewport), and the pane keeps
  its canvas rect at 800x450.
- **E** on a re-flowed 800x450 canvas the pane's top leaves the screen -- the
  control.
- **F** the bottom edge is exactly the authored gap above the canvas bottom, and
  the height is the authored height.
- **G** the seat rides the bottom edge: on a taller 1280x960 canvas it moves to
  `y = 480` with the same margins, and on the shortest fitting canvas
  (1280x480) it sits flush at `y = 0`.

Fails-first, proven: stubbing `DIALOG_BOTTOM_GAP` to 20 turns six legs red
(`A`, `C`, `D`, `E`, `F`, `G`) and exits 1; restored, all 14 pass in 5 s.

### A trap worth recording

The first run of the new test printed eighteen
`Parse Error: Identifier "SeamBand" not declared` lines from
`res://core/services/tick_service.gd` while still passing. That is the fresh-tree
class-cache trap, not a code defect: one `godot --headless --path game --import`
cleared it and the re-run logged zero. Warm the cache before believing a red or
green result on a fresh checkout.

## Still ugly

- The audit still forces `FULL_RECT` on every scripted screen. It is inert for
  this pane, but it is an approximation, and a pane that anchors itself without
  a reseat would be measured against a rect nobody sees. Measuring the audit path
  against the HUD path, screen by screen, is the next step and is not done.
- `[ui]` is a full-tier set, so both this gate and the screen audit run at the
  PROMOTE, not on every PR. The local loop is
  `sh scripts/godot_test_runner.sh test_dialog_seat` (5 s).
- The dialogue's reply rows and the Continue door are sized by `ACTION_FLOOR`;
  their legibility at the 800x450 *glass* (0.625 scale) is a pixel question the
  measure pass cannot answer, and this host has no display.
