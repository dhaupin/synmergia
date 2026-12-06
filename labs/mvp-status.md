# Vertical-slice status: what a stranger can play today

**Last measured:** 2026-12-06, on `cairn`. Every claim below names the test or
the data id that carries it. Nothing here is a screenshot claim -- the whole
repo is verified headless, and no frame has been rendered or looked at.

Setup (Godot 4.7.2, the one test runner) is in
[`CONTRIBUTING.md`](../CONTRIBUTING.md). This page is a status snapshot, not a
replacement for it.

## What a player can do, in order

| Step | What happens | Proof |
|---|---|---|
| Boot | The client boots into the village zone and **stays** there; the hero's zone resolves a non-zero seat instead of the world origin | `test_first_hour` (23 s) |
| Pick a body | Character select asks male or female per species and spawns the matching body; a presentation with no model is disabled with a reason, and `body_type` is saved | `test_gear_equip_path`, `test_character_select_zone` |
| Move | The body plays `idle`, `walk` or `run` chosen from a speed band authored in `game/rigstruct/clips.json`, flinches on a hit, and resumes | `test_rig_animator`, `play_world_loop` beat 21 |
| First quest | `quest_wolves_hunt` is offered by `npc_village_elder`, who stands on the world roster's own authored seat (`bearing_deg` 200, `reach_rad` 0.009) -- **180 m from the spawn plaza at the 20 km planet**, on the bench 123 m across a terrain cliff. One body, one seat: the planar sweep no longer spawns a twin | `test_first_hour`, `test_quest_chain`, `test_seat_frame` |
| Kill | A wolf dies to the starter kit, pays XP and gold through the shared combat path, and a damage number plus a positional impact sound land on the body | `play_vertical_slice` (41 checks), `test_hit_feedback` |
| Progress | Objective ticks reach the quest panel with no manual refresh; turn-in pays 150 XP / 100 gold; the next chain step becomes available | `play_vertical_slice` beat 17, `test_quest_chain` |
| Gear | Equipping draws the item through `equip_item`; the six-piece `set_concord_vanguard` mounts **8 meshes on 8 bones**, paired pieces on mirrored bones at one scale, and survives save/load | `test_gear_models`, `test_gear_equip_path`, `play_world_loop` beat 20 |
| Bag and craft | Buy materials from the vendor, craft through the forge; a short purse names what is missing and a full bag refuses before consuming anything | `test_crafting_loop`, `play_vertical_slice` |
| Emote | `/me` plays a clip on the live body, `wave at <name>` names the target within 20 m, `dance` loops until you move, `list` reads the registry | `test_emote_socials` |
| Doors | A door you are not standing at refuses by name **and suggests a door that works from here**; a cleared room refuses to re-arm | `test_refusal_surface`, `test_refusal_next_step` |
| Dungeon | `dungeon_forest_depths_entrance` (L10) and `dungeon_sunken_vault_entrance` (L20) open instanced rooms, seat a party of two in one room, arm one boss at a derived floor, pay once, deposit one drop, and refuse re-entry | `play_world_loop` beats 22-23, `test_party_instance`, `test_instance_completion` |

## Authored but not reachable yet

- **Networking, first step.** A transport and a session exist and are proven on
  loopback: `NetSession` (ENet, host/join, a version+secret handshake whose
  mismatches refuse BY NAME) publishes agent state at 20 Hz, and a client's
  `NetProxyLayer` presents a proxy body that stood 0.000 m from the host's live
  position after a 3 m move (`test_net_two_clients`, two sessions in ONE
  process). A proxy is not an entity -- no registry entry, no AI, no damage door.
  What is still missing and must not be claimed: two machines, a lobby that
  hosts or joins, combat/loot/quest authority on the host, prediction and
  reconciliation, and any per-peer instance view. A "party" is still two bodies
  in one process (`test_party_instance`); loot splits between them round-robin
  with the killer keeping currency (`test_party_loot`), and a solo kill is one
  bag.
- **Instance prompts.** Refusals reach the HUD toast, but there is no lobby
  surface that lists rooms you could join; `InstanceService.join_*` is called by
  code, not by a player-facing menu.
- **Audio beyond impact.** `AudioService` plays ambience and three authored UI
  sounds plus the two generated impacts (`hit_land`, `hit_crit`). There is no
  mixer, no volume-by-category, and no music.
- **The first giver's distance is AUTHORED, not a frame defect.** The village
  used to hold two elders: the world-content roster placed one on its
  bearing/reach through the walk law, and the planar offering sweep placed a
  second at the converted zone offset, 15 m away and 118 m up the terrain, so a
  TALK could target either. Both paths now share one registry of "this NPC id is
  placed" (`SpawnService.live_npc` / `claim_npc`), and the roster owns the seat;
  `test_seat_frame` proves one body, both seats equal their own law to 0.00 m,
  and the live gap equals the authored one. What remains is an authoring
  question, not a bug: the roster seats the elder 0.009 rad out -- 180 m at the
  20 km planet, and 123 m on the 100 m bench, where the 8 m bench reach floor
  becomes 4.6 degrees of a planet-scale heightfield. Move the row nearer if the
  first quest should be a shorter walk.
- **Bosses authored for the clockwork Saint** carry `loot_skill_books`, which
  authors no drop floor, so a Saint kill may legitimately deposit nothing.

## Loot floors

Every boss template's reachable tables FLOOR at one thing
(`LootTable.guaranteed_floor`: authored `min_items_dropped` plus guaranteed rows,
summed over the primary table and the secondary seam). That law is new, and it
closed three defects at once: three bosses (`clockwork_saint`,
`mossbound_herald`, `void_lord`) could legally deposit nothing, and
`secondary_loot_table_id` -- authored on 30 templates -- was read only by
`EnemyData.roll_loot()`, a function no live death path calls, so every second
table in the game paid nothing. The seam now rolls both tables on one rail, and
`loot_drop` names an empty boss roll as the data bug it is instead of leaving it
looking like bad luck. `test_loot_floors` sweeps every boss and fails naming any
template whose tables cannot guarantee a drop.

## Known gaps, with evidence

- **Two loops, 211 s together.** `play_vertical_slice` 81 s / 41 checks and
  `play_world_loop` 130 s / 22 beats (`scripts/test_timings.txt`). The world
  loop runs against a 180 s watchdog, so it is the next thing to split.
- **No pixels, ever.** Gear claims are node counts, bone names and measured
  bounds; animation claims are `current_animation` strings; the toast is read
  from rendered label text in a headless tree. Nobody has looked at a frame or
  listened to a WAV.
- **The suite had a red lint and four silent tests** until this week: six files
  declared `class_name` before `extends`, and `test_crit_system`,
  `test_icon_paths`, `test_parse_check`, `test_vote_surface` printed a count
  footer no rule knew. `scripts/vacuous_check.sh` now grades every zero exit,
  and `test_vacuous_guard` sweeps all 535 registered names.
- **34 `get_zone()` call sites are unjudged** by the room-id sweep. The class
  that shipped a bug twice (an instance id passed to a zone lookup) is judged;
  the rest needs per-site reasoning, not a regex.
- **`probe_npc_registry` measures a headless menu journey that ends on Login with
  zero entities**, so a registry-count assertion there would freeze a broken
  flow as the expectation.

## Five minutes for a contributor

```sh
# the fast signal (18 tests, ~58 s, includes the syntax and charset lints)
sh ./scripts/godot_test_runner.sh --set smoke -j 3

# the core player loop (41 checks, ~81 s; headless, no GPU needed)
sh ./scripts/godot_test_runner.sh play_vertical_slice -j 1

# the 3D body loop: dress, move, and clear both dungeons (~130 s)
sh ./scripts/godot_test_runner.sh play_world_loop -j 1

# regenerate and grade the models (needs Blender; see CONTRIBUTING.md)
python3 game/rigstruct/validate.py game/data/models/players
```

The suite plan is pinned by `python3 scripts/test_groups_plan.py` (535 tests in
four balanced groups). A test that runs zero checks now fails; a test that
deletes an assertion to go green fails `test_vacuous_guard`.
