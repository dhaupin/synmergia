# T0G3X0-SYN-N13XZ -- the E-prompt answers for what the press opens

Receipt for the row. Everything below was measured on this branch (2027-01-02,
Godot 4.7.2, native run under `scripts/play_native.sh`, 800x450 software
Vulkan).

## The defect

A brand-new player's first in-world instruction is the quest tracker's
"Talk to Village Elder". Standing two metres from the elder, the HUD's
bottom-centre E-prompt stayed hidden.

| what | where | state before |
|---|---|---|
| the globe's prompt resolver | `globe_player.nearest_interact_prompt` | scanned the seven Concord PROP groups only; no NPC, no house door |
| the elder's own words | `NPCEntity.get_interaction_prompt` | existed, and had NO reader on the globe |
| the include shapes | `NPCEntity.get_interaction_prompt` | read only the `offering` ref shape, so the canonical INLINE record (`{"type": "dialogue", ...}`) answered the generic `[E] Interact` |
| the press | `globe_player._try_target_context_interact` | resolved its own target, independent of whatever the prompt had said |
| the a11y name | `hud_layer._sync_interact_prompt` | the static "Interact prompt": a screen reader heard the label's job, never its words |
| a guard | `entities/guard.gd` | answered a bare `Talk` -- no key hint and no body |
| the tracker's count | `ui/components/quest_ui.gd` | `1 objective:` for one objective |

## The change

| file | change |
|---|---|
| `game/entities/globe_player.gd` | `nearest_interact_prompt()` reads the same resolver the press uses (`_menu_target_in_reach`) after the prop groups; `_try_target_context_interact` is the ONE resolver, so the prompt and the key cannot name different bodies |
| `game/core/entities/npc_entity.gd` | BOTH authored include shapes resolve (inline entry and `offering` ref); `_prompt_words` keeps each venue's own verb ("Open Shop", "Access Bank", "Talk to Blacksmith"); `_named_prompt` names the body ("[E] Talk to Village Elder"); `_prompt_for_offering` folded into the one ladder |
| `game/entities/guard.gd` | the bare `Talk` becomes "[E] Talk to Town Guard": the key hint plus the body's own name |
| `game/ui/hud/hud_layer.gd` | `_sync_interact_prompt` sets the accessible name to the sentence itself, falling back to "Interact prompt" only when there is no prompt |
| `game/ui/components/quest_ui.gd` | "objective(s)" |
| `game/ui/menus/class_card.gd` | accessibility descriptions that name the class |
| `game/tests/test_interact_prompt_law.gd` | new: 4 legs / 28 assertions, filed in `[world]` |
| `game/tests/test_guard_system.gd` | its prompt leg pinned the old bare `Talk`; it now asserts the key hint and the named body (the bare guard's default name is Entity's own) |
| `game/tests/test_autoload_audit.gd` | ceiling re-cut 131,806 -> 131,822 (+16), with its receipt line |
| `scripts/testsets.conf` | the new gate filed in `[world]` |

## Receipts

### The test

`test_interact_prompt_law` -- 28 assertions, 0 failed
(`[runner] 1 passed, 0 failed`, wall 39 s). The legs:

1. **words** -- the elder record answers `[E] Talk to Village Elder`; a vendor
   keeps `[E] Open Shop`; an `offering` ref resolves to its own venue verb; an
   include-less body names itself; renaming the body moves the words.
2. **one shape** -- a source scan of every `get_interaction_prompt` owner
   (10 files, two directories) requires the key hint inside the function body,
   and a live `Guard` instance answers `[E] Talk to Town Guard`.
3. **the globe body** -- out of reach the prompt is `""`; in reach it is the
   elder's words; a press opens the context menu; the menu's target is the
   SAME body the prompt named.
4. **the HUD** -- the label is visible with those words, and
   `accessibility_name` is the same sentence.

Fails-first (measured, then reverted): with the globe leg reverted to
props-only and the NPC read reverted to its old ref-only shape, 8 legs went red
-- including "in reach the prompt names the elder (got '')" and "the prompt is
drawn with the elder's words (visible=false text='')", which is exactly the
shipped defect. The guard leg fails by construction (exact string).

### The world, with pixels

Native, `--rendering-driver vulkan` on lavapipe, 800x450, the hero walked and
seated by the door's own `go_to`/`walk_to`:

| frame | what it shows |
|---|---|
| `T0G3X0-SYN-N13XZ_guard_prompt.png` | standing by the plaza Town Guard: `[E] Talk to Town Guard` on the bar |
| `T0G3X0-SYN-N13XZ_open_ground_no_prompt.png` | 13-35 m from every body: no prompt row at all |
| `T0G3X0-SYN-N13XZ_elder_prompt.png` | the elder at 2.5 m: `[E] Talk to Village Elder`, the tracker's own instruction answered on screen |
| `T0G3X0-SYN-N13XZ_elder_press_opens_elder.png` | after the press: `Actions: Village Elder` -- the prompt named it, the press opened it |

The tree read behind each frame (headless and native agree):
`ui:GlobeWorld/HudLayer/InteractPrompt` -> `action: "[E] Talk to Village Elder"`,
`detail: "Press E to use what is in reach"`; the press then lists
`Actions: Village Elder`. A rendered frame proves what is DRAWN, the row proves
what is SIMULATED; both are quoted above.

### The suite

| run | result |
|---|---|
| `--set smoke` | 27 passed, 1 failed (`test_autoload_audit`, the re-cut) -> green after the re-cut |
| `test_autoload_audit` | 131,822 lines, under the new 131,822 ceiling |
| `test_interact_prompt_law` | 1 passed |
| `test_globe_concord_loop`, `test_npc_press_one_door`, `test_globe_gates_guards`, `test_door_beat_loop` | 4 passed |
| `test_guard_system` | 1 passed (its prompt leg rewritten to the law; it had pinned the bare `Talk`) |
| `test_ui_theme`, `test_ui_type_scale`, `test_ui_buttons`, `test_a11y_service`, `test_a11y_surface_rows`, `test_a11y_target_despawn`, `test_panel_a11y`, `test_hud_edges`, `test_shop_pane`, `test_chat_dock` | 10 passed |
| `--lint-sets` | 895 declared, 944 runnable, 49 pinned; OK |

Nothing here claims a sound or a frame rate.
