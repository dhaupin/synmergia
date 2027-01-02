# Vertical-slice status: what a stranger can play today

**Last measured:** 2026-12-15 on the `cairn` working tree at `d859ce0b` (round
137; sibling lanes had uncommitted edits in flight at measurement time). The
numbers this revision ran itself are in
[Where the MVP stands](#where-the-mvp-stands-measured-2026-12-15) and
[Measured on 2026-12-15](#measured-on-2026-12-15-rounds-112-137); older
snapshots below are kept as written, with closures marked in place. Every claim
below names the test that carries it. These are test claims, not screenshot
claims: the native client CAN be rendered on the dev machine and real frames
have been read (rounds 33 and 46-47 for the look, rounds 77-78 for the HUD and
the bag, round 88 for a damage float, round 117 for the school ink), but most
table rows below are not proven by a frame, and no sound has ever been listened
to. Blender 4.3.2 is installed since round 43, so the 3D pipeline runs here.

Setup (Godot 4.7.2, the one test runner) is in
[`CONTRIBUTING.md`](../CONTRIBUTING.md). This page is a status snapshot, not a
replacement for it.

Rows marked **(verified here)** were re-read and re-run in this revision. Rows
marked **(carried)** name the test that owns the claim; they were not re-run in
this revision, so treat the wording as inherited rather than freshly confirmed.

## Where the MVP stands (measured 2026-12-15)

Each number came from a command run in this worktree on 2026-12-15 at HEAD
`d859ce0b` on `cairn`.

- **The suite:** `bash scripts/godot_test_runner.sh --lint-sets` --
  **722 names declared, 759 runnable tests on disk, 37 pinned** as untriaged.
  Every runnable test is in a set or pinned. **(verified here)**
- **The smoke gate:** `bash scripts/godot_test_runner.sh --set smoke -j 2` --
  **19 tests, 19 passed, 0 failed, 143 s wall**. **(verified here)**
- **The suite plan:** `python3 scripts/test_groups_plan.py` -- **PASS: plan
  pinned (722 tests, 4 groups, ests [594, 594, 591, 590])**; every test in the
  plan has a timing row. The 72-missing-row warning is closed. **(verified here)**
- **The core loop:** `play_vertical_slice` -- **PASS after the round-138
  fixes: `=== VERTICAL SLICE: 43/43 beats passed ===`** (runner PASS, 106 s;
  the earlier HEAD `d859ce0b` run was 40 passed, 3 failed in 113 s). The three
  red legs were test-side drift: the boss-floor leg read
  `SpawnService.instance_boss_position` (y 0) instead of the room's own floor
  (`ZoneManager.resolve_zone_or_room(iid).boss_seat`, y -120 =
  -`instance_room_depth`); the kill/pay and cleared-room legs hit the boss
  with `take_damage` while the hero stood in a world zone, which
  `Entity.room_damage_blocks` correctly refuses (`cross_room`). The beats now
  read the room floor and join through `InstanceService.join_dungeon`.
  **(verified here 2026-12-15, round 138)**
- **The body loops:** `play_world_loop play_dungeon_run -j 2`:
  - `play_dungeon_run` **12/12 beats passed** (66 s, earlier run). **(verified here)**
  - `play_world_loop` -- **PASS after the round-138 fixes: `WORLD LOOP: 10/10
    beats passed`** (runner PASS, 96 s; the earlier HEAD run was 6 passed, 4
    failed, 74 s). Causes: the six-piece Concord Vanguard set was equipped on a
    level-1 hero (the wear law rightly refused it; the beat now levels through
    the real XP door to the set's own `required_level`), and the run/flinch
    legs measured speed in world XZ, which near the +X pole is almost vertical
    -- sprint 9.49 m/s read 7.09 and never left the walk band; `globe_player.gd`
    now measures speed in the body's ground plane (`SeatLaw.planet_up`).
    **(verified here 2026-12-15, round 138)**
- **The crew probe:** `probe_npc_registry` -- **5 passed, 0 failed** (26
  entities, 21 NPCs, scene `GlobeWorld`). **(verified here)**

What works: a level-1 hero boots into a live globe zone, is given the starter
quest, accepts it through the real offer door, kills ten wolves through the
shared combat path, is paid, levels, buys and sells through a vendor, crafts,
is refused at a locked door by name, opens a dungeon room and clears its boss,
dies to an ankh and respawns, casts a class skill on a live body, emotes on the
live rig, and keeps a bag across a save and reload. All three headless loops are green
after the round-138 fixes (vertical slice 43/43, world loop 10/10, dungeon run
12/12); the red legs the earlier HEAD run measured were test-side drift fixed
in the gates and one core speed measurement (below). What is not
proven: a frame of a real fight read by eye (only HUD pixel probes, rounds 88
and 117), any sound (no audio device exists here), and two machines (the
closest proof is two OS processes on one kernel).

## Measured on 2026-12-12 (round 93)

Each row names the gate that carries it. The frames named in
[`TASKS.md`](./TASKS.md) are the look evidence; they are not committed.

| What changed | Why it was wrong | Proof |
|---|---|---|
| Every land site the world draws has a zone | `zone_for_dir` answered from a nine-biome `match` in the provider file, so the badlands and the alpine matched nothing: ore was DRAWN and never registered with `HarvestService` (6 of 36 land sites unowned) | `test_zone_geometry` (2400-point Fibonacci sample, zero unresolved; the biome claim is authored `ZoneData.biome_ids`: starter plains 9, dark highlands 2, sun pans 2) **(verified here)** |
| The nine NPC bodies are the size they say | `npc_body_lib.box()` HALVED its size argument while `cyl()`/`cone()` did not, so every box part on every generated NPC body drew at half size | `test_npc_box_size` 39 checks (guard helm 0.115 m -> 0.230 m against an authored 0.23); 18 bodies regenerated, islands 9/11/13/15 -> 1 each, outside ink 0.000, bind drift 0.000 |
| The three NPC verbs with no panel now have a door | `reforge`, `enchant` and `tavern` were menu legs with no panel behind them, so pressing one did nothing at all; round 92 made it say `No panel named 'reforge'.` | `test_npc_menu_legs` 22 checks (the forge row really reforge: `{"ok": true, "new_level": 1, "chance": 0.75}`, ore 3 -> 2) |
| A threat table weighs what a blow really took | `add_damage_threat` recorded the REQUEST; a barrier-soaked hit recorded nothing and started no fight | `test_threat_applied` 22 checks (barrier: request 100, health 532 -> 532, threat 0, in combat true) |
| The HUD scene carries no shadow panels | `hud_layer.tscn` shipped full `FactionUI`/`AchievementUI` instances that shadowed the ones `MenuManager` builds | `test_ui_buttons` (dead-door scan) **(verified here)** |
| A pane's accessibility override runs the base body | five panels overrode `update_accessibility_settings` with `pass`, which dropped the `UIPanel` body | `test_panel_settings_wire` 28 checks |
| The menu bar stamps the keys the law binds | rows carried literal `[Q]` and `[R]`; `KeybindLaw` binds quests to J and trade to F6, and seven panes were F-key only (no touch door) | `test_menu_keys` 47 checks, 24 rows |
| The follow strip names a bearing, not `Unknown` | `_on_target_moved` was `pass`, the fallback said `Status: Unknown`, and `follow_service` called `is_finite()` on a Vector3, which Godot refuses -- so the distance was always 0 | `test_follow_cue` 20 checks (`Direction: SE, 12 m`) |
| A block names the damage it stopped | `notify_combat` rewrote any `BLOCK` message to `Blocked!`, and the float drew the bare word `Block` | `test_combat_feedback_bridge` 72 checks (`You block 9 damage (3 got through).`, float `Block 9`) |
| A damage door answers the health the body lost | `Entity.take_damage` and `HealthComponent.take_damage` returned the mitigated number: a 5000 request against 20 HP returned 4180 | `test_damage_return` 27 checks (4180 -> 20) |
| A refused cast has ONE public shape | `CombatSystem._refused` was private, so every door either copied it or reached into it, and `test_player_base` graded an empty-bar press as "no crash" | `test_player_base` (empty bar says `You have no skill.` and `skill_refused` fires once); `grep` for `._refused(` answers nothing |
| A creature body is the size it says | the same halved `box()` lived in five enemy generators, so wolf, bandit, boar and the 27-body roster drew box parts at half size | `test_enemy_box_size` 28 checks (wolf chest 0.210 -> 0.420 m against an authored 0.420 x 0.440 x 0.420); 31 bodies regenerated, islands 1, outside ink 0.000, drift 0.000 |
| The slice does not pass by skipping | beat 17 (journal) had no `else`, so a panel that failed to load deleted the whole claim and the run stayed green; beat 19 graded the WRONG room's boss and could pass while room A's boss stood alive; `_finish()` printed the verdict twice | `play_vertical_slice` 42 checks (the three holes are closed; the run prints one verdict) |
| A screen-reader Attack that moved the target is a real effect | `_activate_world` returned `basic_attack_target(...)` AFTER setting the game target, so an out-of-reach press reported `false` with no words | `test_world_act_truth` 25 checks |
| An agent door does not say `ok` without an effect | a world verb said "the verb did nothing" while it set the target; a swing with no target answered `ok:true`; a refused number key was silent; `Enemy.take_damage` returned the request | `test_agent_door_honesty` 17, `test_number_key_refusal` 12, `test_damage_return` 18 (round 90) |
| A whiff names the side, and a lock is not offered | a whiff AGAINST the hero spoke `You miss.` and both sides toasted the bare `Miss`; a REFUSED skill slot stayed pressable | `test_combat_feedback_bridge` 52, `test_cast_door_honesty` 24 (round 88) |
| A float has pixels | the damage number had no pixel receipt in a live fight | round 88 probe: red pixels in the body band 0 -> 88 -> 0, control band 0 -> 0 (`probe_hud_pixels`) |
| A strike at 2 m lands on the training dummy | the dummy line passed 1.4 m across the Ascent gate, so a straight walk wedged 8.8 m from spawn | `test_walk_ground` 14, dummy row moved 260 -> 250 degrees |
| A world waypoint lands in its zone | every world waypoint landed at the planet's core (31,415.9 m of arc) | `test_zone_stand_points` 28 (`_landing_point` uses `ZoneSpawner.planar_to_surface`) |
| The hero is a body | the placeholder sphere had no name, so the model-hide pass could not find it, and the mount retry (6 s) expired before the 41.9 s content boot | `test_hero_body_mount` (31 checks) (carried) |
| A fresh hero faces the village | `look_yaw` started at 0.0, an arbitrary tangent | `test_spawn_facing` (21) (carried) |
| The first quest is tracked | the starter grant was the 16th boot wave, 41.9 s after ready | `test_starter_grant` (13) (carried) |
| An offline character survives a restart | desktop runs kept no durable snapshot, so the character list died with the process | `test_offline_persistence` (37) (carried) |
| One zone notice, not five | a seamless transition announced for every body | `test_zone_announce` (17) (carried) |
| Toasts never cover the world centre | the stack solved the stretched canvas and then landed in the middle third | `test_toast_viewport` (81) (carried) |
| The tracker is content height and plain text | the panel could stretch to the frame edge and printed `[color=...]` tags | `test_quest_tracker` (24) (carried) |
| Night reads as night | the moon light never pointed at the moon and died at a new moon | `test_night_visibility` (58) (carried) |
| A shaded village wall reads as a wall | the village had no fill of its own (luma 22.9 against grass 83.3) | `test_village_look` (22) (carried) |
| A 100 m test measures the paved bench | the shared boot helper passed only a radius, so 23 files measured natural ground | `test_bench_boot_law` (17) **(verified here)** |
| A joined cast settles its mana and cooldown | the ack carried the health delta only | `test_cast_authority` (113) |
| Loops fade | ambience cut on a zone change and `stop_music` cut instantly | `test_audio_mixer` (58) (carried) |
| Every humanoid NPC wears a body | 22 NPC records authored no `model_id` | `test_npc_anim_roots` (24), `test_guard_system` (35) (carried) |
| The Depths hold a second beat | the room's boss was adopted for every wave boss | `test_dungeon_second_beat` (30) (carried) |
| A host and a guest are two processes | every network claim was two sessions in ONE process | `scripts/net_two_process.sh` (guest proxy 0.012 m against a 0.15 m tolerance over a 3 m walk) |
| Nine NPCs have their own bodies | every humanoid NPC reused a player species body, and the one body that existed was BOUND WRONG | `probe_npc_bodies_bounds` (40), `test_model_lod` (72 records) |
| The Blender preview draws the pose the file stores | it drew frame 1 of the first imported clip | `scripts/check_glb_render_frame.py`: drift 0.000 m, outside ink 0.000 on all 18 bodies; both controls refused |
| A joined body's movement settles | only casts settled; a peer could claim any position | `test_net_movement_settle` (53): 0.60 m tamper eases to 0.2297 m, cap 25.00 m/s |
| A damage skill's rider lands on the body it hit | `execute_skill` seeded the primary into the already-hit list, so the sweep skipped it | `test_enemy_kits` (45) |
| Every young critter casts | five templates only auto-attacked; they now author kits (31 of 32; `training_dummy` is the allowlist) | `test_enemy_kits` (45) |
| The herbalist offers a two-step chain | no village quest had a second step | `test_village_chain` (72), `test_village_offers` (200) |
| A quest offering behind a vendor offering opens | `_open_npc_quests()` `break`-ed at the FIRST offering include, so the herbalist's older quests were unreachable; the body now reads `quest_ids_from_includes` | `test_village_chain` **(verified here, and the old row was wrong)** |
| The player's skillbar holds only general skills | `get_general_skills()` returned every skill with no class tag (10 -> 25) | `test_general_skills` (17) |
| A trial bout pays quest credit | `quest_arena_trial` named a target the bout host never credits | `probe_trial_bout` (29) |
| A touch HUD that is mounted is read | the stick and the drag were read only in TOUCH mode | `test_splash_to_play` (18), `test_touch_live` (17) |
| A player death never aborts its own respawn flow | `_get_nearby_potential_healers` read `controller_type` on a `PlayerBody` with no such property | `test_horde_configs` (17 s, 0 failed) |

Open, with no claim attached (closures re-checked 2026-12-15 against
[`TASKS.md`](./TASKS.md)):

- **CLOSED -- the slice's purse is deterministic (round 117).** `LootService`
  owns one seeded `CosmicRng` reward chain (`use_deterministic_rewards`); the
  slice seeds it, two runs printed `[purse] gold=1880 reward_rolls=40`, and
  `test_reward_stream` (13 checks) owns the law. The 2026-12-15 slice run
  printed `purse -- the loop ends on a seeded, repeatable purse -- gold=659
  reward_rolls=36 seed=20261214` (PASS).
- **CLOSED -- timing rows (measured 2026-12-15).** `python3
  scripts/test_groups_plan.py` prints `PASS: plan pinned (722 tests, 4 groups,
  ests [594, 594, 591, 590])`; every test in the plan has a timing row.
- **CLOSED -- the two `def box(` copies are aliased (round 138).**
  `gen_gear_models.py` now wraps `model_primitives.box` and adds its EdgeSplit
  modifier; `gen_player_models.py` aliases `box = model_primitives.box`.
  `py_compile` OK; asset regeneration was NOT run (the staged Blender binary
  lacks `libSM`/`libICE` on this host).
- **CLOSED -- every NPC record wears a generated NPC body (rounds 83-84).**
  Eighteen bespoke NPC bodies exist: the nine originals (guard, elder,
  merchant, trainer, blacksmith, herbalist, ferryman, tidewright, Deep
  Warden), five capital bodies and four trade bodies. The 20 NPC records map
  onto them with three shared bodies (smithy, herbalist, skill academy); no
  record borrows a player species body. Faces and gear are coarse blocks.
- **A body still draws as many detached blocks, and that is now a number.**
  Connected ink islands in a 400x480 preview silhouette: all nine NPC bodies
  read 1 island after round 93's box fix; the trade NPCs read 12-16.
- **CLOSED -- `miss_color` holds no raw `Color()` literal (round 117).** Every
  combat-result ink is a palette entry (`result_block`, `result_parry`,
  `result_dodge`, `result_resist`, `crit`, `crit_heal`) with one reader
  `UIStyles.result_color`; `test_damage_school_ink` grew 20 -> 29 checks and
  asserts the function body holds no literal. The second half is still true:
  `notify_combat` has no production caller for `DODGE`/`PARRY`/`BLOCK` any more,
  because the bridge sends `BLOCK_STRUCK`.
- **The preview cannot judge a bind.** Blender rebuilds a skinned mesh from the
  inverse bind, so a wrong bind draws exactly like a sound one; the preview is a
  look receipt that says so (`BIND_NOT_SHOWN`), and the bind receipt is
  `probe_npc_bodies_bounds` plus `scripts/check_glb_render_frame.py`.
- **Two machines, a listening test and a frame rate** are still unproven. A
  host and a guest are proven as **two OS processes** on one kernel, which is
  the rung below two machines.

## Measured on 2026-12-13 (rounds 94-101)

This section carries the eight rounds between the round-93 snapshot and the
[rounds 102-111](#measured-on-2026-12-13-rounds-102-111) section. Every row is
**(carried)**: it names the gate that owns the claim in
[`TASKS.md`](./TASKS.md) (sections `2026-12-12q` through `2026-12-13b`), and the
lane that wrote this section did not re-run or re-read those gates. The frames a
round names are untracked and were not read again here.

| What changed | Why it was wrong | Proof |
|---|---|---|
| **Round 94.** The three headless loops pass for the right reason; the cast door's refusal is public (`refused`); one `box()` primitive replaces the halved copy in five enemy generators | The slice was red because the TEST read a dead hero as a lost kill, and beat 17 had no `else`, so a panel that failed to load deleted the claim and the run stayed green; `CombatSystem._refused` was private; box parts on 31 creature bodies drew at half size | `play_vertical_slice` 42 checks 0 failed, `play_world_loop` 10/10, `play_dungeon_run` 12/12; `test_enemy_box_size` 28 checks (wolf chest 0.210 -> 0.420 m, 31 bodies regenerated); `test_player_base` (3 legs red when the refusal sentence is blanked); 8 and 10 regression files green (carried) |
| **Round 95.** One blow writes ONE threat entry (the victim's own `take_damage` is the law); a pane with no service says so instead of inventing dialogue; the timing table gained 71 rows; seven 800x450 frames read by eye | The AI mirrored the same damage onto the same table, so a delta 18 read 36; `dialog_ui` painted `Hello, traveler!` and two fabricated replies with no dialogue service running; the planner named 72 unweighed tests | `test_threat_applied` 30 checks (prey 532 -> 514, wolf table 18, prey table 18; 2 FAIL with the guard removed); `test_pane_fallbacks` 20 checks (3 red before); `play_vertical_slice` PASS; 6 and 8 regression files green; 7 frames and 6 crops read (carried) |
| **Round 96.** The grass carries a normal, so it is lit; two HUD surfaces name a zone through one law (`ZoneLabelLaw.text`); a nameplate reads the type rungs and the palette; the target ring is one material, one mesh, one tween | `PropLayer` set VERTEX and COLOR and no NORMAL on a LIT material, so the blades were never shaded and read near-white; the minimap plaque said `Dark Highlands` while the tracker said `STARTER PLAINS`; `floating_name` carried a hand-typed size ladder and private colours, and the ring allocated a material, a mesh and a looping tween on every update | `test_grass_night` 13 checks, 5 red on HEAD (0 of 15 normals; blade 0.0000 lit against ground 0.9749; brightest blade (202,204,166) -> (88,110,103)); `test_hud_edges` 23 checks, 4 red; `test_world_labels` 31 checks, red on HEAD by NOT COMPILING; 6, 7 and 7 regression files green (carried) |
| **Round 97.** Clear ground at every structure seat (one `_reach_floor`, `STRUCTURE_CLEAR_M` 6 m); the wire publishes the body's `facing_deg` and the target's `position`/`distance_m`/`bearing_deg`, so a walk can aim; the compass is one band; a fresh hero is armed | The moon gate stood in a scatter stone at 3.4 m because the clearance law knew only the settlement reserve; a straight hold plateaued at 24.3 m because the door published no facing; the compass drew three detached chips with no degree readout; the starter sword sat in the bag with an empty hand | `test_structure_clearance` (`nearest stone at 3.4 m` on HEAD, 3.4 -> 9.0 m after; 3 m in refused 9 of 9, 8 m out allowed 9 of 9); `test_walk_reach` 14 checks, 3 red with the two wire fields removed (6 m -> 2.38 m in 300 frames, the control opens 12.2 -> 31.1 m); `test_compass_band` 19; `test_starter_kit_live` 14, 2 red on HEAD; 7, 10, 10 and 8 regression files green (carried) |
| **Round 98.** The equipment pane lists all 16 wearable slots and paints them from one loop; the rig gets a bounded detour in `session.mjs`; four area sets are run; five more frames are read and find eight defects | `character_panel` listed 10 of the 16 fillable slots, so a worn tablet, cloak, belt, shoulders, arms or breather drew no row; the steered hold stalled at 11.2 m and again at ~4.0 m; `ui`, `combat`, `agent` and `world` had not run since round 90; the frames found a self-target panel offering admin verbs, full-health HP ink in red, and no ring at night | `test_equip_pane_rows` 25 checks, red on HEAD by NOT COMPILING; `test_walk_stall` 17 checks (150 s; escape 2.71 m after 2 detours and 170 frames, 0 samples inside the wall, an unreachable mark ends `timed out`); `--set ui` 164 (1 red, fixed), `--set combat` 57, `--set agent` 10, `--set world` 167; 9 and 6 regression files green (carried) |
| **Round 99.** A self-target can no longer offer `Ban Player`; one health ramp feeds the target bar and its readout ink; the ring's ink, band, lift and basis are one law; the clock is a pure readout law and the compass one band | The tooltip built its chips from `available_actions` and skipped the permission filter, nothing refused a moderation verb aimed at the reader, and a gate read `if _requires_permission(action_id) and false:`; the readout pinned `error` ink at build while the bar painted `success`; the ring's decal sat under the night luma floor and its annulus is parallel to the ground only at the +Y pole; the clock was a literal and fired only on a phase flip | `test_self_target_menu` 26 checks, 7 red (leaked `[report, mod_mute, mod_kick, mod_lookup, admin_ban, admin_restrict]` on HEAD); `test_target_ring` 15 checks, red by NOT COMPILING; `test_clock_readout` 16; `test_compass_band` 23; `test_target_frame_readout` 47, 4 red (60/60 drew (1.0,0.3,0.3), now (0.2,0.8,0.3)); `test_world_labels` 45; 10 regression files green in 46 s; a live frame measured the brightest pixel (32,177,95) at 4.2x the ground, which round 100 found was very likely the dungeon portal 12 m from spawn, not the dummy's ring (carried) |
| **Round 100.** Five sets no round had run are run; mobile and keyboard/mouse are audited; both unknown ground blobs are named as ONE object (the dungeon portal's placeholder visual); the minimap clock ticks every minute | `hud_services._on_player_entered_zone` read `zone.zone_id`, which no `ZoneData` has, so the zone door handed the minimap `""` on every zone change; the ring's pixel receipt had measured the portal 12 m from spawn, not the dummy; no safe-area read existed and tap targets were canvas units; basic attack had no key | `--set data` 52, `--set economy` 45, `--set frame` 57, `--set net` 43, `--set instances` 51 of 53 (two reds, both fixed at cause); `test_minimap_clock_tick` (new) 14 checks, 3 red (03:30 -> 03:31 with zero phase events); `test_equip_pane_rows` +2 sections (its 16 rows already scrolled); 11 and 7 regression files green (carried) |
| **Round 101.** The target ring was CULLED, not faint (one ink law lifts any authored hue to a luma floor 0.55 across all 8 shipped schemas); attack is `Z`, with F10/F11 doors and the dead F12 action deleted; a phone can hit its buttons (safe insets, the tap floor in physical px); touch mode follows the hardware | The built material set only shading, emission and transparency, so the default `CULL_BACK` faced the annulus away from every camera above it and no ink reached a pixel; `key_attack` was `NO_KEY` and the `attack` action carried no events, so a keyboard-only player could not swing; the safe area was read zero times and a 48-unit chip drew 24 px at 800x360 | `test_target_ring` 54 checks (the cull leg cannot pass on HEAD -- no pixel at all); receipt 500 ring-ink pixels targeted, 0 untargeted, bbox x 365-434, mean (151,68,67) on grass 4.4x, portal outside the window; `test_keyboard_loop` 32 checks, 9 red; `test_touch_targets` 28; `test_touch_mode` 24; `--set smoke` 19 passed; 13, 6 and 6 regression files green (carried) |

Open, with no claim attached (rounds 94-101; closures re-checked 2026-12-15):

- **CLOSED -- the target's threat table was written twice per AI hit (round
  95).** The mirror is a state comparison now (round 94 defect fixed round 95).
- **CLOSED -- the slice's purse is deterministic (round 117).** See the round-93
  section above.
- **CLOSED -- timing rows (measured 2026-12-15).** `test_groups_plan.py` PASSES
  (722 tests, all rows).
- **The client is first person**, so no frame can judge the hero's body or gear
  (round 95). Still open.
- **A deferred kit cast still writes nothing on the ATTACKER's own threat table**
  for that call (round 95). Still open.
- **CLOSED -- the two `def box(` copies are aliased to `model_primitives`
  (round 138).**
- **CLOSED -- `character_panel`'s `EQUIP_SLOTS` TABLET row (round 98).**
- **The pale mint ground blob is the dungeon portal's placeholder visual**, a
  torus and a lamp 12 m from spawn; it is a design decision, not a bug (round 100).
- **CLOSED -- the menu bar's rows meet 44 physical px (round 104).**
  `main_menu_bar.gd` reads the live floor (`row_height_for`/`row_height`,
  `chip_size_for`/`chip_size`, 70.4 canvas units at 800x360 where 48 units was
  30.0 px) and insets by the safe area; `test_menu_bar_fit` 70 checks.
- **CLOSED -- `highlight_seat` lifts along the body's radial (round 138).**
  `TargetingManager.highlight_up(body_position)` returns the radial (or +Y at
  the origin), and `highlight_seat`/`highlight_basis` share it; `test_world_labels`
  47/0, `test_target_ring` 56/0 and `test_world_orientation` 21/0 keep a
  world-Y negative control. Still position-only: a planar room body at negative
  Y would get a downward up (same assumption the old `highlight_basis` had).
- **No day frame of the target ring was read**, and the touch HUD does not hide
  when a mouse takes over (round 101). Still open.

## Measured on 2026-12-13 (rounds 102-111)

This section carries the ten rounds that ran after the round-93 snapshot. Every
row is **(carried)**: it names the gate that owns the claim in
[`TASKS.md`](./TASKS.md) (sections `2026-12-13c` through `2026-12-13l`), and the
lane that wrote this section did not re-run or re-read those gates. Where a
round names a look receipt, the row says so; the PNGs are untracked and were not
read again here.

| What changed | Why it was wrong | Proof |
|---|---|---|
| **Round 102.** A player market (service, pane, gate, key); a party enters a dungeon as a party; a bout leaves a standing; Gull Island and Sun Pans get their own quest chains | There was no player market at all; the room board pressed Join with no party ids, so a pair could land in different rooms and no loot rule was settled; a bout paid out and rated nobody; two zones had no work of their own | `test_market_ui` 27 checks (2 FAIL with the law row removed), `test_instance_join` 22 (8 red with HEAD semantics), `test_ranked_ladder` 20, `test_data_naming_lint` (carried) |
| **Round 103.** Housing is a plot catalog, a deed that survives a restart and a pane; three dead quest objective types are live; the room board states its loot rule; a null body gets a sentence | Housing had no plot record, no persistence and no panel; six objective types could be offered but never counted; `ZoneData.entry_refusal(null)` raised an engine error once per room row | `test_housing_plot` 23 (cannot compile on HEAD), `test_quest_milestone_bridges` 20, `test_quest_bridge_coverage` (both ways), `test_instance_join` 28 (carried) |
| **Round 104.** Three panes bounded to one body scroll; a false "the HUD draws over the pane" claim retracted and pinned; housing shows authored zone names and the world plot; equipment scrolls with a painted bar; the chat dock trims at a word; two mobile doors (a 64 px target button, 44 px bar rows) | `DragScroll` set `SIZE_EXPAND_FILL`, so a panel grew to 3021 px and its lower content was painted off the canvas; the HUD-over-pane ranking came from gold pixels that were the pane's own accent; rows were 30 px on a 360 px glass | `test_market_ui` 31 (3 red on HEAD), `test_housing_plot` 32 (4 red by mutation), `test_equip_pane_rows` 42, `test_chat_dock` 33, `test_touch_targets` 30, `test_menu_bar_fit` 70 (2 red) (carried) |
| **Round 105.** Market rows are flow rows; housing is sized by its content with authored wrap widths and a `Locked` line; equipment rows take the touch floor and snap to whole rows; the chat dock fits its content box; the gap scanner accepts a zero separation | An `HBoxContainer` row's minimum is the SUM of its children, so a long item name pushed the pane to 776 px and it landed at the frame's (0,0); the housing hint was measured at width 0, so its minimum height was 2955; equipment cut its 10th row | `test_market_ui` 33 (`panel=(776.0, 470.0)` against an authored 580), `test_housing_plot` 39, `test_equip_pane_rows` 55, `test_chat_dock` 37, `test_ui_theme` 160 (carried) |
| **Round 106.** The agent door can scroll any list: `act {verb:"scroll"}` with `notches`/`to`/`fraction`, writing the one `scroll_vertical`, and replying `{ok, max, at_end, moved, step}` | A rig could press controls but not scroll, so the equipment tab showed 9 of 16 rows and the tablet was unreachable; the same was true of the bank, a vendor and the market board | `test_agent_verbs` 43 checks (9 red with the publish removed) plus five agent tests; live native receipt on port 3792 (`{to:"end"}` -> 336, `at_end true`, a second call `moved 0`) (carried) |
| **Round 107.** One seat (`UIPanel.seat_board`); the window theme crosses a CanvasLayer; housing wraps and a locked Buy is a locked control; the tap floor reads the renderer, not the screen | A plain `Control` child of a `CanvasLayer` has no rect, so a board centred on 0x0 and landed at (0,0); the same `Button` under a layer resolved Godot's stock theme; `tap_floor()` read `window_get_size()` (1920x1080) on an 800x450 glass, so a row drawn 48 units was 30 px | `test_panel_contract` 48, `test_ui_theme` 162, `test_menu_bar_fit` 83, `test_touch_targets` 50, plus a live reproduction of the exact frame sequence (carried) |
| **Round 108.** The tap floor is the glass by construction; six panes fixed from fresh frames (close chip 22 -> 45x44 px, Guild seat and tab row, quest rows and tabs, bag cells 30 -> 44 px, settings seat, one 14-unit scrollbar) | The floor's source was the SCREEN, so the next pane to ask repeated the 30 px bug; a close chip was a 22 px glyph; a board sat flush to the glass | `test_touch_targets` leg H grades the SOURCE (no `window_get_size` in `ui_styles.gd`) and the live number, plus the six panes' own gates (carried) |
| **Round 109.** The door owns one walk, `walk_to` (aim with the body's own `facing_yaw`, answer on arrival, `stalled`/`timed out` by name); `snap_body_height` is the one whole-row law and the bag wears it; a tab press sets `button_pressed` before `on_select`; the bank and vendor panes framed for the first time | The wire had only `move` (hold a stick) and `look` (turn), so the homing loop was the client's and no rig ever framed those two panes; the Guild ring and the lit stop were two different stops | `test_agent_walk_to` 13 legs, `test_tab_focus_law` 10, 12 test files green; a live 800x450 walk closed 56.2 m to 2.5 m and answered `arrived` (carried) |
| **Round 110.** The vendor's `Qty` SpinBox is one `QuantityStepper` (44 px stops, names `Fewer`/`More`, value `Quantity: N`, clamped); the walk law lost its two copies; three defects the copies hid are fixed in the owner; the browser client reaches the verb through `submit`/`poll`/`drop` | The stock SpinBox drew its arrows 8 px outside the field and answered no name; the door, `test_walk_stall` and `session.mjs` each kept the walk law and had drifted (flat-sample count 6, 3 and 2); a bouncing body never showed a stall, a 600 ms side-step moved 0.7 m, and the side alternated | `test_walk_stall` 21 legs, `test_agent_walk_to`, `test_shop_pane` 18 legs (each PASS line read), 10 test files green; `node --check` on `session.mjs` (carried) |
| **Round 111.** The stall clock pauses while a side-step is armed, so a leg runs its 2.5 m, and the gate asserts the reserve (`DETOUR_HEADROOM`); a ware cell answers the ware's name | A side-step was counted as a stall, so each leg was restarted every 900 ms and the gate spent 10 of its 10 allowed side-steps on one 12 m wall; a shop cell was an unannotated `PanelContainer`, so it was not on the a11y surface at all and no reader or rig could pick a ware | `test_walk_stall` 22 legs (the same wall now takes 3 detours of 10), `test_shop_pane` 22 legs (leg H proves the cell's name and that an emptied cell is silent) (carried) |

Open, with no claim attached (rounds 102-111; closures re-checked 2026-12-15):

- **CLOSED -- a window resize re-seats an open pane (rounds 112-113).**
  `UIPanel.seat_board()` remembers its seat and one root `size_changed` hook
  re-seats the open pane; `GraphicsService.canvas_scale_applied(scale)` adds the
  Interface Scale zoom cause, and `test_panel_reseat` has 11 legs (box, resize,
  zoom). Proven on the native rig: 800x450 -> 1000x600 resize and a 1.3 zoom
  kept the pane centred and inside (`artifacts/look/round111/06_live_resize.png`,
  `08_zoom_shop.png`; untracked).
- **The browser client is not proven.** `SynmergiaAgent.submit`/`poll`/`drop`
  passed `node --check` only; round 112 added `test_agent_web_hooks` to gate
  `__synAgentSubmit`/`__synAgentPoll`/`__synAgentDrop` in source, but no web
  export was run: this host has no Chromium and no 4.7.2 export templates
  (rounds 112, 114, 116). Still open.
- **A 12 m wall does not clear inside the door's `WALK_MAX_DETOURS` 10.** Now
  MEASURED and bounded by name: 4-5 side-steps of 10, ~25 s of the 25 s clock,
  gap 6.0 -> 4.4 m, ends `timed out`; `test_walk_stall`'s E stage pins that
  shape (26 legs) and `AGENTS.md` names the bound (round 113). Still open.
- **CLOSED -- the vendor pane prices, totals and ceiling were proven (rounds
  112-114).** The info line reads `Small Health Potion -- 20 gold each (total:
  200)` with the refusal on its own `RefusalLabel`; `trade_ceiling()` is
  `min(shelf stock, ware stack_size)`; `test_shop_pane` 29 legs; the retaken
  1.0x vendor frame selects a ware by handle (`round114/01_...`).
- **CLOSED -- the door clicks a shop cell at its POINT (round 113).**
  `A11yService._synthesize_click` pushes an `InputEventMouseMotion` at the point
  first; `test_a11y_click_point` 5 legs; three cells were selected by handle
  alone in `artifacts/look/round111/05_door_click_select.png`.
- **CLOSED -- the last three quest objective types are wired (round 108,
  T098-SYN-5N3RF).** ESCORT, DEFEND and DELIVER now ride real doors owned by
  `ErrandService` (autoload): the `EscortPost` E-press + carrier walk, the
  `DefendSite` wake + per-second hold, and the NPC hand-over
  (`NPCEntity.on_interact` -> `try_deliver`, parcel authored as `item_id`).
  The errand rows live in `game/data/balance/errands.tres`; three quests
  (`quest_bridge_escort`, `quest_bridge_defend`, `quest_bridge_deliver`) are
  offered by the village elder and the general merchant. `test_quest_errand_bridges`
  59/0 names the gate for each type; `test_quest_bridge_coverage` and
  `test_data_naming_lint` are green with 14 of 14 types bridged.
- **UPDATED -- the market and housing are less thin (round 108,
  T098-SYN-5N3RF).** CLOSED: market category browse (`search(query, category)`
  + the panel's `CategoryPick` picker), market listing expiry
  (`market_balance.tres` `listing_hours` 72, `expires_at`, return to bag or
  parked `pending_returns` + `collect_returns`), housing upkeep charge
  (`housing_balance.tres` `upkeep_period_hours` 168, `upkeep_due` /
  `upkeep_owed` / `pay_upkeep`, `/payupkeep`, blocks `build_house` while
  overdue) and housing visitor list (`visit_plot` / `note_visitor` /
  `/plotinfo`, `visitors_for`, persisted under `housing:visitors`, shown on
  the panel's owned line). Receipts: `test_market_gaps` 26/0,
  `test_housing_gaps` 30/0, `test_market_ui` / `test_market_panel` /
  `test_housing_plot` still green.
- **UPDATED -- the housing gaps a player feels are closed, and market bidding
  (round 109, T100-SYN-T2B8J).** CLOSED: a real housing plot door
  (`game/entities/house_door.gd`, E enters a house interior in its own planar
  space lifted 400 m off the plot, with an exit door back to the spot the body
  came from); decorative furnishing placement (`place_furnishing` /
  `move_furnishing` / `take_furnishing`, bag item consumed/refunded, layout
  stored on the deed under `housing:owned` and rebuilt after a reload); the
  house lock (`can_enter_house`: owner or a listed visitor only, refusals name
  `not_on_list`, `unowned`, `no_house`, `unknown_plot`); and market bidding
  (`place_offer` above listing price, one offer per bidder, `offers_for`,
  `withdraw_offer`, `accept_offer` one winner via `MarketService` with
  `offer_accepted`, offers persisted with `market:board`; chat verbs
  `/marketoffer`, `/marketoffers`, `/marketwithdraw`, `/marketaccept`).
  Receipts: `test_housing_door_furnishings` 41/0, `test_market_bidding` 24/0,
  and `test_housing_gaps` / `test_housing_plot` / `test_house_catalog` /
  `test_market_gaps` / `test_market_ui` / `test_market_panel` still green.
  STILL OPEN: market mail, COD, a bid button in the market panel and offer
  escrow; guards/ankhs/stations still do not persist, and there is no storage
  chest, teleport-home, guild house or house move/sale. Updated
  T101-SYN-MMETX: a built house draws its authored tier model and a placed
  functional station draws its furnishing model (both folded per material).
- **UPDATED -- housing durability, market bid escrow and the board's bid
  controls (T104-SYN-5NR9H).** CLOSED: placed stations, the house guard and
  the personal ankh persist on the deed under `housing:owned` (`stations`,
  `guard`, `ankh`) and a restarted service rebuilds them (stations at their
  yard seats, guard re-registered with the same id/name/owner scope, ankh
  with the same id/zone/scope); scene-registered plots read their deed at
  `register_plot`; the personal ankh no longer double-offsets off the plot
  centre; market offers hold their gold in escrow at offer time (raise debits
  only the difference; withdraw, losing accept, buy, cancel and expiry refund
  it; accept moves the held gold into proceeds; legacy non-escrow offers keep
  the old path); the Market board has a bid form (listing picker, bid
  stepper, Offer), per-listing bid line + Withdraw and per-offer Accept rows;
  a new source gate pins every housing command arm to a `ChatService` route
  and the Commands table, and the market chat verbs to real service methods.
  Receipts: `test_housing_persistence` 17/0, `test_market_bidding` 25/0,
  `test_market_bid_panel` 13/13, `test_chat_route_coverage` 8/0, and
  `test_market_ui` / `test_market_panel` / `test_market_gaps` /
  `test_housing_plot` / `test_housing_gaps` / `test_housing_door_furnishings` /
  `test_house_catalog` / `test_placement_system` still green. STILL OPEN:
  market mail and COD; no storage chest, teleport-home, guild house or house
  relocation/sale/demolition; no ankh removal command; account-level home bind
  and in-interior tracking are still session state.
- **CLOSED -- one empty word (round 114).** `UIStyles.EMPTY_TEXT` /
  `PREVIEW_BASE_NAME` own the words; `test_pane_empty_word` 22 checks (8 red if
  one pane is reverted).
- **UPDATED -- the touch cluster is a deliberate gate.** Its absence on a
  desktop is `DisplayServer.is_touchscreen_available()`; `SYN_TOUCH_HUD=1`
  mounts 8 rows on the rig, and a real XTest mouse drag on the stick moved the
  body 0.0 -> 6.12 m/s and back to 0.0 on release (round 114;
  `test_touch_cluster_mount` 15 legs). Still not a finger on a phone.

## Measured on 2026-12-15 (rounds 112-137)

All rows in this section are **(carried)**: they come from the sections
`2026-12-13m` through `2026-12-15d` of [`TASKS.md`](./TASKS.md) and were not
re-run here. The commands this revision ran itself are in the first section.

| What changed | Why it was wrong | Proof |
|---|---|---|
| **Round 112.** A price survives a refusal and a trade ceiling is one stack | a refusal replaced the price, so a level-1 hero could read no price; unlimited stock stocked 9999 | `test_shop_pane` 29 legs; frames `round111/03`, `04`; `test_agent_web_hooks` gates `__synAgentSubmit`/`Poll`/`Drop` |
| **Round 113.** The door clicks at the POINT; the pane re-seats for a zoom; the 12 m wall is measured | `_synthesize_click` hit-tested the pointer; zoom changed the canvas with no resize event | `test_a11y_click_point` 5, `test_panel_reseat` 11, `test_walk_stall` 26; frames `round111/05`, `06`, `08` |
| **Round 114.** One empty word; quest sentence; the touch cluster mounts with `SYN_TOUCH_HUD=1` and a mouse drag moves the body | sheet `[Empty]` vs pane `[None]`; objective rows read `2: 0/1` | `test_pane_empty_word` 22, `test_quest_milestone_bridges` 26, `test_touch_cluster_mount` 15; stick drag 0 -> 6.12 -> 0 m/s |
| **Round 115.** The title colour is saved and worn | it was a pane variable with a private table | `test_title_color_law`; `player_titles` durable store; swatch row with a default stop |
| **Rounds 116-117.** A damage school has its own ink; every result ink is a palette entry; the purse is deterministic | four raw school colours drew every hit red; `miss_color` held literals; unseeded rolls paid 1173 vs 1425 | `test_damage_school_ink` 29, `probe_hud_pixels` 43/0 at 800x450 (76 warm physical pixels mean green 0.233; 86 fire 0.378; 61 frost cold), `test_reward_stream` 13 |
| **Rounds 118-123.** One seat law and one planet frame | the hero stood 88.2 deg off its radial; `NPCEntity.surface_up` kept the zero-centre bug | `test_model_orientation`, `test_body_seat_law`, `test_world_orientation` (camera roll 0.000 deg), `test_moon_seat`, `test_underworld_seat` 17, `test_instance_seat`, `test_dungeon_seat` |
| **Rounds 124-133.** A dungeon room gets its own floor and door; the board speaks its state; live level-10 room entry | a room body fell through the world; a locked row spoke "Enter" | `test_dungeon_seat` 56/0, `test_instance_join`, `test_room_board` 44/44; live Gloamwood join at level 10 (round 133) |
| **Rounds 134-137.** The room landing clears the boss; a room respawn offers no ankh; AFK returns home; a room's own horde enters; the boss shoulders the hero; the world hides under a room | the landing sat at the boss's reach; respawn went to the village ankh and dropped the body at y -337.98; slimes were refused by the player level gate | `test_dungeon_seat` P8d/P8e; `test_room_horde_entry` 6/0 (6 slimes + boss = 7 enemies, floor error 0.000 m, flat 16.00 of 20.0 m); `test_room_boss_contact` 5/0; `test_room_render_scope`; `test_room_hud_state` 9/0 |

Resolved after round 137: the Clockwork Saint is level 10 for a level-10
party (`be205e3`); the AFK return's activity ledger and the emptied-room
teardown are closed (round 139, `test_room_render_scope` 13/0). Still open: a
quest tracker in a room (design call); the room frames `see_rv137_001.png` and
`see_rv137w_003.png` predate the horde-entry and ankh-row edits (historical
receipts, not current state).

## Measured on 2026-12-15 (round 138 -- live Gloamwood and the loop fixes)

- **Live Gloamwood join at level 10 (port 3794, 1280x720, frame
  `game/captures/agent/see_r138_join_001.png`):** the hero seated at (13.66,
  -119.00, -24.26); the horde auto-started `vault_seal` in `instance_0`; six
  Slime bodies entered `instance_0` at 04:18:19 with no refusal lines;
  `/observe` listed six level-1 Slimes (9-23 m) and the level-55 boss at 3 m;
  the frame shows the dark room, the room-grid minimap, `HORDE - Gloamwood
  Depths Wave 1/3 -- 6 remaining`, two slimes and the boss.
  **(verified here, live log + frame)**
- **Live death screen in the room (`see_r138_death_001.png`):** at 16.9 s the
  boss hit for 190 of 190 (slain, corpse, TIMED). The death screen offers
  `[TIMED] Standard respawn (5s)`, `[CORPSE] Near death location`, `Respawn
  now` -- **no ankh row** (the only `Ankhs` row is the minimap layer toggle).
  The room respawn put the hero back at the seat with 190/190. **(verified
  here, live observe + frame)**
- **The hero did NOT survive the boss at level 10 (then level 55).** One
  190-damage hit killed a full-health level-10 hero; after the TIMED respawn
  the same hit killed it again 19 s later (04:19:10) while standing in reach.
  In a first run where the boss pushed the hero away, the light hits were 9-11
  damage and the hero survived at 172-190/190 for ~70 s until the AFK return
  (`_sweep_dungeon_sessions`) sent it home 99 s after the join. **Resolved:**
  `be205e3` retuned the Clockwork Saint to level 10 for a level-10 party.
- **AFK return and reuse (live findings).** The AFK sweep returned the hero
  home even though it had walked and been hit during the visit (activity was
  not refreshed), at ~90-100 s after the join. In the return frame
  `see_r138_now_003.png` the world terrain, grass and NPCs are back, but dark
  room floor/wall boxes still draw over the meadow and the `HORDE - Gloamwood
  Depths` banner stays up. A re-join reuses the live `instance_0` (same boss
  and slimes); the boss then did not attack until the hero was within 3 m and
  had set the target, and the next return repeated the same home spot. These
  were open defects; round 139 closed both (activity refresh on movement and
  landed blows; an emptied room stops its horde and is destroyed, so a rejoin
  opens fresh). The round-139 proof is headless (`test_room_render_scope`
  13/0), not a live re-run.
- **Gate repairs (round 138, uncommitted):** `play_vertical_slice` 43/43;
  `play_world_loop` 10/10; `test_rig_animator` 29/0; `test_world_labels` 47/0;
  `test_target_ring` 56/0; `test_world_orientation` 21/0; `test_panel_reseat`
  23/0; `test_dungeon_seat` 56/0; `test_dungeon_second_beat` 40/0 (its probe
  zone moved outside the 5000 m seam fallback so the untracked hero is not
  adopted by it); `scripts/gen_gear_models.py` and `gen_player_models.py` now
  alias `model_primitives.box` (py_compile OK; Blender regeneration NOT run --
  the staged binary lacks libSM/libICE); the target ring's `highlight_seat`
  now lifts along the body's radial (`highlight_up`), with the world-Y form as
  a negative control.

## What a player can do, in order

| Step | What happens | Proof |
|---|---|---|
| Boot | The client boots into the village zone and **stays** there; the hero's zone resolves a non-zero seat instead of the world origin | `test_first_hour` (23 s) (carried) |
| Pick a body | Character select asks male or female per species and spawns the matching body; a presentation with no model is disabled with a reason, and `body_type` is saved | `test_gear_equip_path`, `test_character_select_zone` (carried) |
| Move | The body plays `idle`, `walk` or `run` chosen from a speed band authored in `game/rigstruct/clips.json`, flinches on a hit, and resumes | `test_rig_animator`, `play_world_loop` (carried) |
| First quest | `quest_wolves_hunt` is offered by `npc_village_elder`, 24 m from the boot landing on the world roster's own authored seat. Every village seat is gated: within 60 m of the village centre and 90 m of the boot landing, no two seats inside one interaction reach | `test_village_reach`, `test_seat_frame`, `test_quest_chain` |
| Kill | A wolf dies to the starter kit, pays XP and gold through the shared combat path, and a damage number plus a positional impact sound land on the body | `play_vertical_slice`, `test_hit_feedback` (carried) |
| Progress | Objective ticks reach the quest panel with no manual refresh; turn-in pays 150 XP / 100 gold; the next chain step becomes available | `play_vertical_slice`, `test_quest_chain` (carried) |
| Gear | Equipping draws the item through `equip_item`; the six-piece `set_concord_vanguard` mounts 8 meshes on 8 bones and survives save/load | `test_gear_models`, `test_gear_equip_path` (carried) |
| Bag and craft | Buy materials from the vendor, craft through the forge; a short purse names what is missing and a full bag refuses before consuming anything | `test_crafting_loop`, `play_vertical_slice` (carried) |
| Emote | `/me` plays a clip on the live body, `wave at <name>` names the target within 20 m, `dance` loops until you move, `list` reads the registry | `test_emote_socials` (carried) |
| Doors | A door you are not standing at refuses by name **and suggests a door that works from here**; a cleared room refuses to re-arm | `test_refusal_surface`, `test_refusal_next_step` (carried) |
| Rooms | The room board lists every joinable dungeon with the zone record's own name and level, shows the SERVICE's refusal verbatim on a locked row, joins through `join_dungeon`, keeps a cleared room listed and refusing by name, and opens from F5 and from the menu bar's clickable Rooms stop | `test_room_board` (carried) |
| Dungeon | Both dungeon entrances open instanced rooms, seat a party of two, arm one boss at a derived floor, pay once, deposit one drop, and refuse re-entry. The Depths run is three beats (the slice's three instance legs were test-side drift fixed in round 138) | `play_world_loop`, `test_party_instance`, `test_instance_completion`, `test_dungeon_second_beat` (carried) |
| Gather | Copper seams and salvage yards are authored nodes; a harvest pays the guaranteed yield plus a rolled table, depletes, refuses a second harvest by name, and gives the node back on the clock hand | `test_harvest_nodes` **(verified here)** |
| Fight a monster with a kit | An enemy casts its authored kit through the shared `CombatSystem` path, melee and ranged, and a wall blocks a bolt (`no-line-of-sight`) | `test_enemy_kits` **(verified here)** |
| Panes | 24 menu-bar rows reach a real panel, each stamped with the key the law binds; a pane the manager does not know refuses by name instead of doing nothing | `test_menu_keys`, `test_panel_settings_wire` **(verified here)** |

## Multiplayer: what is authoritative now

- **What exists and is proven on loopback.** `NetSession` (ENet, host/join, a
  version+secret handshake whose mismatches refuse BY NAME) publishes agent
  state at 20 Hz, and a client's `NetProxyLayer` presents a proxy body that
  stood 0.000 m from the host's live position after a 3 m move.
- **A judged cast becomes one host-side effect.** The host resolves an accepted
  intent against its OWN world, and the client's prediction SETTLES to the
  landed amount; a refusal restores the prediction. `applied` is a signed
  health delta, so one settlement rule serves damage, heals and control
  (`test_cast_authority`).
- **The host judges reach from its own bodies.** The wire carries no distance
  field, so a client could claim 1 m from 40 m. `Skill.reach_refusal` is the one
  reach formula, and `HostIntentResolver.apply` asks it before it executes: a
  disagreement refuses `reach-mismatch` with the measured distance
  (`test_host_reach` 34).
- **Loot is the host's.** `LootIntentGate.install` had no production caller, so
  a joined pickup moved the item locally and the host never heard the ask. The
  gate now reads the one live session the lobby arms, and `settle_ack` settles
  the client's bag to the host's rows by the gap only (`test_net_loot_authority`
  22). A client has no DRAWN pile, and a mirror of the host's drops exists
  (`test_net_drop_replication` 24, position exact to 0.000 m).
- **A peer's cast finds its own body.** `NetSession` seats the body the host
  holds for a peer; a peer naming another peer's body is refused
  `actor-mismatch`, an unseated peer `actor-not-live` (`test_cast_authority`).
- **A joined body's movement settles.** Only casts settled before round 42; the
  host stamps the cap it judges with and refuses a step past it by name, and
  the client eases toward the accepted record (`test_net_movement_settle` 53).
- **Still missing, and not claimed.** Two machines (the closest proof is two
  OS processes on one kernel); a world path that attaches a body outside
  `AgentBodyService.spawn` does not seat it (`test_seat_binding`); instance and
  quest authority; per-peer instance view; and movement is judged from a
  CLAIMED position (the host does not simulate a peer's body between claims), so
  packet loss and jitter are unmeasured. A "party" is still two bodies in one
  process; loot splits between them round-robin with the killer keeping
  currency (`test_party_loot`).

## Authored but not reachable yet

- **Two-machine play** (above). The joined HUD settles to what the host spent
  (`PROTOCOL_VERSION` 2, `test_cast_authority` 113 checks), and the harness is
  two OS processes on one kernel since round 42.
- **Enemy kits are partial by design.** 31 of 32 enemy templates author a kit
  (`test_enemy_kits` asserts the coverage); the one allowlist row is
  `training_dummy`, which promises it never fights back. Enemy control fans by
  the monster's own band rung, and the line-of-sight query is one
  centre-to-centre ray with no cover or height nuance.
- **The plaza frame is measured on the shipped world.** On the 20 km planet all
  four structures build at their authored 32 / 29 / 30 / 60 m and the village
  probe (`probe_starter_village`) reads them in the planet frame -- the floating
  origin moves `world_root`, so a global position is not a radius. The small-stage
  control lives in `test_village_frames`: a 100 m fixture authors its own paving
  (66.00 m fully flat), the frame stands whole on it, and the natural paving at
  the same radius still refuses the WHOLE frame by name with both numbers. The
  DEV_ONLY `world_bench.tres` record that used to own that stage is retired.
- **Audio is a mixer, not a soundtrack experience.** Four category buses exist,
  per-category volume persists and moves its strip, `ZoneData.music` plays on
  the zone-announcement door, loop points read the decoded frame count, and
  music and ambience both crossfade over the authored
  `AudioMixData.crossfade_sec` (`test_audio_mixer` 58). Still missing: voice
  (two settings keys stay deliberately unwired because no voice path exists),
  and -- always -- a listener.

## Loot floors

Every boss template's reachable tables FLOOR at one thing
(`LootTable.guaranteed_floor`: authored `min_items_dropped` plus guaranteed
rows, summed over the primary table and the secondary seam). That law closed
three defects at once: three bosses could legally deposit nothing, and
`secondary_loot_table_id` -- authored on 30 templates -- was read only by
`EnemyData.roll_loot()`, a function no live death path calls, so every second
table in the game paid nothing. The seam now rolls both tables on one rail, and
`loot_drop` names an empty boss roll as the data bug it is.
`test_loot_floors` sweeps every boss and fails naming any template whose tables
cannot guarantee a drop **(verified here from the test's own header)**.

## Known gaps, with evidence

- **CLOSED -- the vertical slice and world loop pass after the round-138
  fixes.** `play_vertical_slice` 43/43 (runner PASS, 106 s) and
  `play_world_loop` 10/10 (runner PASS, 96 s) on the 2026-12-15 working tree;
  the three + four red legs they had at HEAD `d859ce0b` and their causes are in
  the first section. `play_dungeon_run` is 12/12. Read each test's own footer.
- **CLOSED -- the plan gate passes (measured 2026-12-15).** `python3
  scripts/test_groups_plan.py` prints `PASS: plan pinned (722 tests, 4 groups,
  ests [594, 594, 591, 590])`; every test in the plan has a timing row.
- **A registered gate was red for two rounds** because the round loop never ran
  the `[ui]` set: `test_panel_a11y` surveyed 26 panels and did not list
  `room_board_ui` or `net_lobby_ui`. It is green now. A gate that only runs in a
  set nobody runs is not a gate.
- **The runner hides a real failure class.** A typed local can abort a test
  script while Godot still exits 0; the runner then prints `PASS`. Always read
  the test's own footer (`N passed, N failed`), not just the runner line.
- **A test that cannot name its own exit is not a gate.** Round 93's NPC-leg
  gate first burned the runner's full 240 s because a compile error stopped the
  script before `quit()`; it now has a 75 s watchdog that turns a mid-run crash
  into a named failure.
- **`test_lint_general` is a lint, not a test.** The unprefixed name is
  unresolvable in the runner; the lint is `lint/test_lint_general`.
- **Every `get_zone(` call site is judged, not swept.** `test_zone_call_sites`
  freezes 47 sites in `scripts/zone_call_sites.txt` (path, function, argument,
  class, why) and fails a new site, a removed site, a changed argument, an
  unknown class, or an `instance-aware` site that does not route through a
  room-aware door.
- **A zone's ground is a biome claim, not a radius.** `ZoneData.biome_ids` is
  the one read (`admits_biome`), and `test_zone_geometry` fails a biome claimed
  by two zones, an id that is not a `TerrainGen.BiomeId`, and any land site the
  world draws that no zone owns. The provider's biome `match` survives only as
  a NAMED fallback for a direction no zone claims (deep ocean).
- **CLOSED -- `probe_npc_registry` asserts entities > 0 (verified here
  2026-12-15).** The offline-door journey lands in `GlobeWorld`, and the probe
  prints **5 passed, 0 failed** (26 entities, 21 NPCs); it exits through
  `Receipts.finish` instead of quitting 0.
- **This page itself was stale, twice.** It once claimed 535 tests, 18 smoke
  tests at 58 s, a missing mixer and a missing room lobby; and until this
  revision it claimed `_open_npc_quests()` was still broken at the first
  offering include. A status page is a gate on the reader's time: it must name
  the command that produced each number.

## Five minutes for a contributor

Measured 2026-12-15 on `cairn` at `d859ce0b`; read the loop footers, not just
the runner line.

```sh
# the fast signal: 19 tests, 19 passed, 0 failed in 143 s at -j 2 (includes the
# syntax and charset lints and the smoke set's own games)
sh ./scripts/godot_test_runner.sh --set smoke -j 2

# the core player loop: PASS 43/43 beats after round-138 fixes (106 s, measured
# 2026-12-15; the earlier HEAD run was 40/3 -- causes in the first section)
sh ./scripts/godot_test_runner.sh play_vertical_slice

# the 3D body loops: play_world_loop PASS 10/10 (96 s) and play_dungeon_run
# 12/12 beats (66 s), 2 jobs
sh ./scripts/godot_test_runner.sh play_world_loop play_dungeon_run -j 2

# the suite plan: PASS (722 tests, 4 groups, ests [594, 594, 591, 590])
python3 scripts/test_groups_plan.py
```

A test that runs zero checks fails; a test that deletes an assertion to go green
fails `test_vacuous_guard`, which sweeps every registered name
(`sh scripts/vacuous_check.sh --self-test` prints 17/17).

## How this page is kept true

Each number above came from a command run in this lane's worktree:

- suite size, pinned names and set coverage: `bash scripts/godot_test_runner.sh --lint-sets`
- smoke count and wall time: `--set smoke -j 2` (read its footer)
- the core loop: `play_vertical_slice`, and the failure it prints
- grouping and its timing-row check: `python3 scripts/test_groups_plan.py`
- per-test wall seconds: `scripts/test_timings.txt` (written by `--record`)
- every behavioural claim: the named test's own header and assertions

If a row here cannot name a test, it does not belong on this page.
