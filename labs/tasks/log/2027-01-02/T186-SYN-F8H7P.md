# T186-SYN-F8H7P -- the character-select summary is judged by its own law

`test_lobby_select_panel` was red on `cairn` before this row touched anything (measured in a clean worktree with its own import). Three legs still expected a one-line summary -- `"Selected: Human Cleric"` and the a11y description "The character Enter World will create" -- while the panel had moved on to the law it now writes: two lines, the pick then what it unlocks, with the consequence carried as the accessibility description.

The panel is right and the test was stale. `character_select.gd` `_refresh_selection_summary` builds line two from the SCHEMA's own words -- `CharacterClass.role_label(role)` and `CharacterClass.identity_verb(role)` -- so a class that re-authors its lane moves the summary with it, and it sets `apply_accessibility(label, "Selected: <species> <class>", lane_line)`. A test asserting a literal "Human Cleric" one-liner would pass while a re-authored class drifted, which is the opposite of what the leg exists for.

So the legs now build their expectation from the same two schema functions (`_lane_law` / `_summary_law`), and the consequence leg reads the description the panel actually writes. Nothing was deleted: the pick is still named exactly, the ink is still accent gold, and the consequence is still asserted -- as the description, which is where it now lives.

`test_lobby_select_panel` passes (all legs), and the row exists because a red `[ui]` gate blocks every other PR that touches `game/ui`.
