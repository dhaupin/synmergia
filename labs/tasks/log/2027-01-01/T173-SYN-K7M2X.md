# T173-SYN-K7M2X -- the UX lane opens: an audit instrument, frames for every screen, and three first-ten-minutes fixes

The UX lane had no instrument, so round 1 built one and used it. `game/tests/probe_ui_screens.gd` (`sh scripts/probe_ui_screens.sh`, `WIDTH`/`HEIGHT` honoured) stages twelve player screens on the REAL theme under Xvfb/llvmpipe, saves one PNG per screen to `/tmp/ui`, and measures four defect classes a screenshot alone cannot name: a text box narrower than its own sentence (`clipped-text`), a control outside its pane's board (`outside-board`), a button with no text and no name (`bare-button`), and a box with content but no extent (`zero-size`). The audit now also photographs the SECOND face of character creation (the class strip, after a species is picked), because that is where the worst finding was.

Frames were taken at two resolutions: the authored 1280x720 canvas through the probe, and a live 800x450 native client through the agent door (`scripts/play_native.sh`, `/see`) walked by hand Start -> Continue offline -> Create New -> Choose Human -> class strip. A 3x nearest-neighbour crop of the shipped frame is the receipt for a glyph-level claim.

What the frames actually showed, each with its cause:

- **The class strip was unreadable, and the existing gate could not see it.** `test_character_select_fit` proved every card sat INSIDE the viewport (it does) but not that the card's own text sat on a field. At the compact width the six cards get (197 px), the caption rows ("Support", "Armor: Cloth / Leather") were painted straight onto the class portrait at a 0.60 veil, and the description was cut INSIDE a word ("of time itself - slowin..."). Cause: `ui/menus/class_card.tscn` `top_veil = 0.6`, and `character_select.gd` `_dress_card` using `OVERRUN_TRIM_ELLIPSIS`.
- **The quest journal drew two empty states that argued.** With no hero, the list said "No hero loaded / Enter the world to see your quest journal" while the detail column said "Select a quest / Pick a quest on the left" -- pointing at a column with nothing in it. Cause: `quest_ui.gd` `_show_empty_detail()` painted unconditionally.
- **Every interior pane put its header text on a picture.** The shop board's tab row and title sat in the 0.60 top band of the interior art, so the unselected "Sell" stop read grey-on-pale. Cause: `ui_panel.gd` `INTERIOR_TOP_VEIL = 0.6`.
- Filed, not fixed this round: the class strip's bottom hint ("Choose a class for your Human") is a dim grey line over the backdrop that duplicates the heading above it; the journal's empty card is a narrow 160 px column in a wide empty pane; the stable sells eight identical gold "Buy" buttons to a hero with 0 gold, none of which says it is unaffordable.

Fixed, all three measured:

1. `INTERIOR_TOP_VEIL` 0.6 -> 0.82. The veil is a two-stop gradient, so the header band's alpha is this value: the painting now contributes 18% instead of 40% where the title and tab row sit, and still shows in the middle of the pane where no text is. Frame: the shop board's "Sell" stop now reads on a flat field.
2. `class_card.tscn` `top_veil` 0.6 -> 0.8, and the compact description trims at a WORD boundary. Frame: `02b_class_strip` -- "to mend wounds and ...", "Taunt, ...", "slowing ..." all end on a word, and the Resource/Armor/Skills rows read.
3. The journal draws ONE empty state: `_list_selectable` is set by `refresh_quest_list()` and `_show_empty_detail()` returns early when the list has nothing to pick. Frame: `09_quest_log` now carries only "No hero loaded".

Gates, each proven to fail first (reverted the fix, re-ran, both red, restored):

- `test_character_select_fit` gained `_assert_card_legibility`: every BUILT card's `Art.top_veil >= 0.8`, and no card description trimmed with a letter-level ellipsis. Negative control (measured): at 0.60 and `OVERRUN_TRIM_ELLIPSIS` it reds both legs on all six human classes.
- `test_quest_ui_readout`'s empty-state leg became two: an empty list draws NO detail card, and the card returns the moment a quest is in the list -- so the suppression is about the list, not about a dead card. Negative control: removing the guard reds the first leg with `lines=["Select a quest", "Pick a quest on the left ..."]`.
- `probe_ui_screens` is pinned in `[untriaged]` beside `probe_hud_pixels` and for the same reason: it RENDERS, so it needs a display stack CI's headless runners do not have. It is a receipt a human reads, not a build gate. Its own false-positive classes were closed before pinning: a pane's board is its `Panel` child (not the window), an EMPTY container may legitimately have zero height, and a control above the root is a staging artifact.

The probe currently reports `FINDINGS (0)` across 13 staged screens at 1280x720.
