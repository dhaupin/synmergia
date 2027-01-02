# T181-SYN-XJZ1K -- the audit measures the real pane

Round 3 of the UX lane. `T180-SYN-QM4VT` (#583) merged with one honest gap in its
own report: the probe staged every panel FULL_RECT and then judged it against
that rect, so a 500 px pane was graded by a 1280 px frame. That is why its
`empty-card=212/212 (100%)` line could never fire -- the measure was true and
the board was wrong.

## The instrument

`_pane_of(node)` is the new board law in `game/tests/probe_ui_screens.gd`: a
`UIPanel` builds its body into ONE inner `Panel` box at its authored size
(`ui_panel.gd` `_setup_base_panel`, `custom_minimum_size` from
`set_panel_size`), so that box IS the screen's pane. A screen with no pane (a
full-screen menu, the HUD) keeps its own rect.

| screen | pane |
| --- | --- |
| 05_bag | 440x520 |
| 06_character | 600x619 |
| 07_stable | 520x594 |
| 09_quest_log | 500x450 |
| 10_dialogue | 1180x320 |
| 11_shop | 480x580 |
| 12_settings | 700x619 |
| 01/02/03/04/08 | full-screen (no pane) |

A control the panel built OUTSIDE its pane is now judged against the pane -- that
is the outside-board class's job -- except the modal's own scrim (`Overlay`) and
any full-bleed backdrop, which cover the host by design.

## The negative control

`_self_check_pane_law()` runs every pass: a 200x200 pane inside a 1280x720 host
holding a label at x=260 (inside the host, outside the pane). The old full-rect
board called that clean; the pane board names it:

```
FINDING outside-board  selftest/Stray  rect=[P: (260, 20), S: (80, 23)] board=[P: (0, 0), S: (200, 200)]
PASS the pane law reads the pane, not the host      <pane=200x200 host=1280x720>
PASS the pane law names a stray outside its pane    <1 finding(s)>
```

The finding is dropped before the summary, so the negative control cannot leak
into the pass/fail of the screens it proves.

## The journal empty card, re-measured in its real pane

`09_quest_log: pane=500x450 empty-card=212/212 (100%)` at **1280x720** and again
at **800x450** (the pane is authored, so the window scale does not move it).

So the wide-pane case from #558 is **not real**: the journal's authored pane is
500 px wide and its detail column is 212 px, and the card fills that column at
both scales. #583's fill law stays (it follows the column if the column ever
widens) but it repaired a law, not a visible defect, and this round says so.

`FINDINGS (0)`, `checks=2 fails=0` at both scales.

## The key

`python3 scripts/task_ids.py next --lane SYN` minted the nonce (`XJZ1K`) but
numbered it `T178` twice: it reads rows from the retired `labs/TASKS.md` pointer
(`0 rows, max T162`) while the rows now live in `labs/tasks/SYN.md`, where
`T178`-`T180` are taken. The number here is the store's next free one; the nonce
is the tool's. The numbering gap is a real gap in the tool, not a naming choice.
