# T180-SYN-QM4VT -- the empty states read

Round 2 of the UX lane, continuing `T173-SYN-K7M2X` (#558) from the findings it
listed but did not fix, after `T175-SYN-6P55H` (#569) closed the till's
price-before-the-press row.

## The instrument, re-run first

`sh scripts/probe_ui_screens.sh` at **1280x720** and again at **800x450**:
13 player screens, `FINDINGS (0)` both times, so the four defect classes
(clipped text, outside-board, bare button, zero-size) are clean on the tree this
round started from. What remained were the two shapes a box-measure cannot name:

| finding (from #558) | cause |
| --- | --- |
| the journal's empty card is a narrow strip in a wide empty pane | `quest_ui.gd` `_make_empty_state` builds the card inside a `CenterContainer`, which sizes a child to the child's own minimum (220 px), so the card never takes the column's width |
| the class strip's bottom hint repeats the heading above it | `character_select.gd` `_refresh_selection_summary` said "Choose a class for your <species>" under a header that already said "CHOOSE A CLASS - <SPECIES>" |

## What was fixed

1. **`_make_empty_state` grew a `fill_width` shape.** With it the card sits
   between two expand spacers in a VBoxContainer and stretches, so its width
   comes from the column; without it (the list column's card) the centred
   narrow card stays. `_show_empty_detail` passes `fill_width = true`.
2. **The summary says what the choice unlocks** ("Enter World unlocks once a
   class is chosen") instead of restating the header. A picked class still
   reads "Selected: <species> <class>".

## Gates (each proven to fail first)

- `test_quest_ui_readout` gained three legs on the BUILT detail column: the card
  is hosted between two expand spacers, it takes its width from the column
  (`SIZE_EXPAND_FILL`, no minimum), and both spacers are expand. Reverting
  `_show_empty_detail` to the centered call: 3 FAIL. Restored: 0.
- `test_character_select_fit` gained two legs on the built strip: the summary
  does not contain "choose a class", and it names the unlock. Reverting the
  summary string: 2 FAIL. Restored: 0.
- `probe_ui_screens` prints the empty card's width against its column
  (`09_quest_log: empty-card=212/212 (100%)`) as an INFORMATIONAL line, not a
  finding: every panel is staged `FULL_RECT` but the journal's own inner column
  is ~220 px, so the measure is 100% on the old and the new tree alike -- a
  finding there could never fire. The law lives in the headless legs.

## Still ugly

- The harness cannot stage a wide journal, so the wide-pane frame is still a
  live-client observation; giving the probe a per-screen size would close that.
- The class strip's hint is still dim grey over the backdrop (readable now, but
  the ink is the muted rung).

## Closed

Merged as **#583**, merge commit `a964f83b8661996391fb43e5fc4422a367811d97`
(2027-01-02T05:21:33Z), after two rebases onto a moving `cairn` (board conflicts
resolved by taking cairn's `labs/tasks/README.md` and day index and re-inserting
only this lane's row).

One correction to the report above, from `T181-SYN-XJZ1K` (#590): the probe's
`empty-card=212/212 (100%)` was measured against the staged FULL_RECT, not the
journal's own pane, so that line could never fire. Re-measured in the real
500x450 pane it still reads 212/212, so the fill law is right -- but it repaired
a law, not a visible defect, and the wide-pane claim from #558 does not hold.
