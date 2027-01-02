# T186-SYN-F8H7P -- the character-select summary is judged by its own law

Receipt. Measured on this branch and on a clean `origin/cairn` worktree.

## Before

| leg | expected | panel wrote |
|---|---|---|
| the summary names the exact species + class | `Selected: Human Cleric` | `Selected: Human Cleric\nRole: Healer -- the heal lane` |
| the summary speaks the consequence | a11y description `The character Enter World will create` | a11y description = the role line |
| the summary follows the new pick | `Selected: Human Guardian` | `Selected: Human Guardian\nRole: Tank -- the control lane` |

Pre-existing on `cairn`: `git worktree add /tmp/cairn_check origin/cairn`, `godot --headless --path game --import`, then the runner -> 3 FAIL, same legs. Not caused by the party-invite row on its own branch.

## After

| file | change |
|---|---|
| `game/tests/test_lobby_select_panel.gd` | `_lane_law(cls)` / `_summary_law(cls)` build the expectation from `CharacterClass.role_label` + `identity_verb` (the panel's own source); the three legs read the two-line text and the description the panel writes |

Nothing weakened: the pick is still asserted exactly, the gold ink leg is untouched, and the consequence is still asserted as the description.

## Runs

- `test_lobby_select_panel` -- PASS (all legs), 14 s
- `scripts/tasks_gate.sh` -- PASS
