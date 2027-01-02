# T182-SYN-Q7W3N -- an empty journal column shows its card, not its scroll

Round 4 of the UX lane. `T181-SYN-XJZ1K` (#590) made the screen audit measure a
screen in its real pane and named the journal's empty card as the last shape the
board could not grade. This round fixes it and pins it at both scales.

## The defect, measured in the real pane

`09_quest_log` opens with no hero selected, so its detail column is empty. The
card that says "Select a quest" was built INSIDE the column's ScrollContainer,
and a ScrollContainer sizes its child to the child's MINIMUM -- so the card's two
expand spacers had nothing to expand into:

```
before: host=101/1019 tall   card=212x93 at the top of a 212 px column
```

The card read as a stray note over a blank area.

## The fix: an empty column has no scroll

`game/ui/components/quest_ui.gd` builds two sibling hosts, `ListEmpty` and
`DetailEmpty`, beside the two scrollers, and `_sync_column_fill` swaps them:
an empty column shows its card (which fills and centres in the split), a column
with content shows its scroller. No size is written, so there is nothing to feed
back into the layout.

Two traps were measured and are written down in the file:

- **Stating a minimum inside the scroll grew the pane.** `custom_minimum_size.y =
  viewport` (and Godot's `SCROLL_MODE_DISABLED`, which does not stretch a child
  either) fed the panel's grow-to-content seat: a 500x450 journal reached
  **1147 px** tall in one open, then 569.
- **An autowrapping Label answers its minimum for its LONGEST WORD.** The empty
  card's hint wrapped into a tall column (1019 px) before layout, which is where
  the growth started. The hint now states the width it wraps at.
- The journal's box is AUTHORED (its content scrolls), so `_reseat_authored`
  re-states it deferred, after the seat law's grow pass, and only when the box
  differs -- so the `resized` signal cannot ping-pong with it.

## Receipts

`sh scripts/probe_ui_screens.sh` (1280x720 and 800x450):

```
1280x720  09_quest_log: pane=500x450 empty-card=230x93 host=230x322 split=468x322
          PASS the empty card takes the column's width      <card=230 column=230>
          PASS the empty column fills the split's height    <host=322 split=322>
          PASS the empty card is centred in its column      <top=114 bottom=115>
800x450   09_quest_log: pane=500x450 empty-card=230x93 host=230x268 split=468x268
          PASS ... <top=87 bottom=88>
FINDINGS (0)   checks=5 fails=0
```

The probe's legs FAIL (not skip) when the journal has no empty host, so building
the card back inside the scroll cannot pass silently.

`test_quest_ui_readout`: 41 passed, 0 failed, with four new legs pinning the
swap in both columns. `test_panel_reseat`, `test_panel_bounds`, `test_ui_theme`,
`test_quest_bridge_coverage`, `test_quest_lore_bridges`, `test_a11y_surface_rows`
all pass.

## The key

`python3 scripts/task_ids.py next --lane ux --offline` answers `T163` (its store
still reads the retired `labs/TASKS.md` pointer), so the number is the store's
next free one and the nonce (`Q7W3N`) is the tool's -- the same gap `T181` filed.
The row carries the `SYN` lane token because this board is `labs/tasks/SYN.md`
and the gate refuses a UX key in the SYN file (`wrong-lane`); `T180`/`T181` are
filed the same way.
