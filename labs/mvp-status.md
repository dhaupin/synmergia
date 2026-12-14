# Vertical-slice status: what a stranger can play today

**Last measured:** 2026-12-12 after round 93 for the measured numbers, and
2026-12-13 after round 111 for the carried rows in
[Measured on 2026-12-13](#measured-on-2026-12-13-rounds-102-111). Every claim
below names the test that carries it. These are test claims, not screenshot
claims: the native client CAN be rendered on the dev machine and real frames
have been read (rounds 33 and 46-47 for the look, rounds 77-78 for the HUD and
the bag, round 88 for a damage float), but no table row below is proven by a
frame, and no sound has ever been listened to. Blender 4.3.2 is installed since round 43, so the 3D pipeline runs
here.

Setup (Godot 4.7.2, the one test runner) is in
[`CONTRIBUTING.md`](../CONTRIBUTING.md). This page is a status snapshot, not a
replacement for it.

Rows marked **(verified here)** were re-read and re-run by the lane that wrote
this revision. Rows marked **(carried)** name the test that owns the claim; the
test is green in the suite, but its assertion text was not re-read in this
revision, so treat the wording as inherited rather than freshly confirmed.

## Where the MVP stands (measured 2026-12-12)

Four numbers, each from a command run in this lane's worktree:

- **The suite:** `bash scripts/godot_test_runner.sh --lint-sets` --
  **670 names declared, 704 runnable tests on disk, 34 pinned** as untriaged.
  Every runnable test is in a set. **(verified here)**
- **The smoke gate:** `bash scripts/godot_test_runner.sh --set smoke -j 4` --
  **19 tests, 19 passed, 0 failed, 57 s wall**. **(verified here)**
- **The core loop:** `play_vertical_slice` -- **42 checks, 0 failed** in 83 s.
  It was red for one leg earlier the same day: `second place -- a kill from the
  new zone's own roster pays through the same services`. The cause was NAMED,
  not patched -- the hero was DEAD when the beat arrived (the journal beat
  spawns hostile boars 1.5 m from the hero), and `KillRewards` correctly pays
  nothing to a dead credit holder. The beat now waits on the hero being alive
  (bounded 12 s) and polls the reward on state. A dead hand earning no kill is
  the right law; the test was the thing that was wrong. **(verified here)**
- **The body loop:** `play_world_loop` **10 checks**, `play_dungeon_run`
  **12 checks**, both 0 failed (33 s and 45 s). **(verified here)**
- **The suite plan:** `python3 scripts/test_groups_plan.py` -- 4 balanced
  groups, and **1 check FAILS**: 72 tests have no timing row, so the planner
  bills each as 6 s. The grouping is not what is wrong; the timing table is
  incomplete. **(verified here)**

What works: a level-1 hero boots into a live globe zone, is given the starter
quest, accepts it through the real offer door, kills ten wolves through the
shared combat path, is paid, levels, buys and sells through a vendor, crafts,
is refused at a locked door by name, opens a dungeon room and clears its boss,
dies to an ankh and respawns, casts a class skill on a live body, emotes on the
live rig, and keeps a bag across a save and reload. All three headless loops
pass. What is not proven: a frame of a real fight read by eye (only a HUD pixel
receipt, round 88), any sound (no audio device exists here), and two machines
(the closest proof is two OS processes on one kernel).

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

Open, with no claim attached:

- **The slice's own purse is not deterministic** (1173 vs 1425 gold before a
  given beat, two runs the same day), because the loot rolls are live. No leg
  depends on the absolute number -- each measures a delta -- but a future leg
  must not start.
- **72 tests have no timing row.** `test_groups_plan.py` bills each as 6 s, so
  a shard that owns a 60 s test is planned as if the test cost nothing. The
  gate says so every run; the table in `scripts/test_timings.txt` needs them.
- **Two correct `def box(` copies remain** (`gen_gear_models.py:53`,
  `gen_player_models.py:213`). They do not halve, so there is no defect; they are
  copies of the primitive that `scripts/model_primitives.py` now owns, and they
  should be aliased in a lane that can regenerate gear and player bodies.
- **72 tests still have no timing row** (`scripts/test_timings.txt`).
- **The rest of the cast still reuses player bodies.** Nine bespoke NPC bodies
  exist (guard, elder, merchant, trainer, blacksmith, herbalist, ferryman,
  tidewright, Deep Warden); the other NPC records still mount a species body,
  and faces and gear are coarse blocks.
- **A body still draws as many detached blocks, and that is now a number.**
  Connected ink islands in a 400x480 preview silhouette: all nine NPC bodies
  read 1 island after round 93's box fix; the trade NPCs read 12-16.
- **A block float keeps its palette by a raw `Color()` table** (`miss_color`),
  and `notify_combat` has no production caller for `DODGE`/`PARRY`/`BLOCK`
  any more, because the bridge now sends `BLOCK_STRUCK`.
- **The preview cannot judge a bind.** Blender rebuilds a skinned mesh from the
  inverse bind, so a wrong bind draws exactly like a sound one; the preview is
  a look receipt that says so (`BIND_NOT_SHOWN`), and the bind receipt is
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

Open, with no claim attached (rounds 94-101):

- **The target's threat table was written twice per AI hit** until round 95 made the
  mirror a state comparison (round 94).
- **The slice's purse is not deterministic** (1173 vs 1425 gold before one beat),
  because the loot rolls are live (round 94).
- **72 tests had no timing row**; round 95 added 71 and left 2 named (round 95).
- **The client is first person**, so no frame can judge the hero's body or gear
  (round 95).
- **A deferred kit cast still writes nothing on the ATTACKER's own threat table**
  for that call (round 95).
- **Two correct `def box(` copies remain** (`gen_gear_models.py:53`,
  `gen_player_models.py:213`) and should be aliased to `model_primitives`
  (round 94).
- **`character_panel`'s `EQUIP_SLOTS` had no TABLET row** until round 98 (round 97).
- **The pale mint ground blob is the dungeon portal's placeholder visual**, a
  torus and a lamp 12 m from spawn; it is a design decision, not a bug (round 100).
- **The menu bar's 24 rows still size in canvas units**; one
  `UIStyles.tap_floor()` call would cover them (round 101).
- **`highlight_seat` lifts along world Y, not the body's radial** (+0.08 m),
  and `test_world_labels` asserts the world-Y form, so both must change together
  (round 101).
- **No day frame of the target ring was read**, and the touch HUD does not hide
  when a mouse takes over (round 101).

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

Open, with no claim attached (rounds 102-111):

- **A window resize while the bank or the shop is already open does not re-seat
  it** (the Guild law; named in rounds 109 and 110).
- **The browser client is not proven.** `SynmergiaAgent.submit`/`poll`/`drop`
  passed `node --check` only; no web export was run (round 110).
- **A 12 m wall does not clear inside the door's `WALK_MAX_DETOURS` 10.** The
  gate stages a 3 m wall for that reason, and the by-name `stalled` answer is
  what a real 12 m wall produces (round 111).
- **The vendor pane's info line and stepper bounds were not proven by eye.**
  Every ware shows the till's refusal instead of a price (the hero is level 1
  with 0 gold) and the General Store's ceiling is its own 9999 stock, so the
  round-111 frames prove the control and its floor, not the total or the ceiling
  (round 111).
- **The door cannot click a shop cell.** `A11yService._synthesize_click` pushes
  a canvas-space point into a stretched viewport, so the click lands off the
  control; the round-111 frame needed a real X pointer instead, and the
  attempted fix was reverted rather than shipped unproven (round 111).
- **Three quest objective types stay unwired.** ESCORT, DEFEND and DELIVER have
  no event in the tree to count, so a quest with one cannot be offered (round
  103).
- **The market and housing are thin.** No mail, COD, bid, expiry or category
  browse; a plot has no door, no furnishings, no upkeep charge and no visitor
  list (rounds 102 and 103).
- **Small panes still disagree on one word.** `title_ui.gd` reads `[None]` where
  the sheet reads `[Empty]` (round 105).
- **The touch cluster never mounts on the desktop rig**, so its 44 px is a gate
  answer and not a seen frame (round 107).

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
| Dungeon | Both dungeon entrances open instanced rooms, seat a party of two, arm one boss at a derived floor, pay once, deposit one drop, and refuse re-entry. The Depths run is three beats | `play_world_loop`, `test_party_instance`, `test_instance_completion`, `test_dungeon_second_beat` (carried) |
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
- **The 100 m bench carries the plaza frame.** `world_bench.tres` authors the
  paving (66.00 m fully flat), and all four structures build on it; the natural
  paving at the same radius still refuses the WHOLE frame by name with both
  numbers, and is the negative control (`test_village_frames`,
  `test_bench_boot_law`). On the 20 km planet all four build at their authored
  32 / 29 / 30 / 60 m.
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

- **The vertical slice is 41/1.** The red leg and its numbers are in the first
  section. Do not read this page as "the loop is green" until that leg is green.
- **The plan gate fails on timing rows.** 72 tests are billed at 6 s because
  `scripts/test_timings.txt` has no row for them.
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
  freezes 43 sites in `scripts/zone_call_sites.txt` (path, function, argument,
  class, why) and fails a new site, a removed site, a changed argument, an
  unknown class, or an `instance-aware` site that does not route through a
  room-aware door.
- **A zone's ground is a biome claim, not a radius.** `ZoneData.biome_ids` is
  the one read (`admits_biome`), and `test_zone_geometry` fails a biome claimed
  by two zones, an id that is not a `TerrainGen.BiomeId`, and any land site the
  world draws that no zone owns. The provider's biome `match` survives only as
  a NAMED fallback for a direction no zone claims (deep ocean).
- **`probe_npc_registry` measures a headless menu journey that ends on Login
  with zero entities**, so a registry-count assertion there would freeze a
  broken flow as the expectation (carried).
- **This page itself was stale, twice.** It once claimed 535 tests, 18 smoke
  tests at 58 s, a missing mixer and a missing room lobby; and until this
  revision it claimed `_open_npc_quests()` was still broken at the first
  offering include. A status page is a gate on the reader's time: it must name
  the command that produced each number.

## Five minutes for a contributor

```sh
# the fast signal: 19 tests, 57 s at -j 4 (measured 2026-12-12; includes the
# syntax and charset lints and the smoke set's own games)
sh ./scripts/godot_test_runner.sh --set smoke -j 4

# the core player loop (82 s measured 2026-12-12; headless, no GPU needed)
sh ./scripts/godot_test_runner.sh play_vertical_slice

# the 3D body loop: dress, move, and clear both dungeons (43 s / 61 s, from
# scripts/test_timings.txt)
sh ./scripts/godot_test_runner.sh play_world_loop play_dungeon_run -j 2

# the suite plan (704 runnable tests in four balanced groups; one check fails
# on missing timing rows)
python3 scripts/test_groups_plan.py
```

A test that runs zero checks fails; a test that deletes an assertion to go green
fails `test_vacuous_guard`, which sweeps every registered name
(`sh scripts/vacuous_check.sh --self-test` prints 17/17).

## How this page is kept true

Each number above came from a command run in this lane's worktree:

- suite size, pinned names and set coverage: `bash scripts/godot_test_runner.sh --lint-sets`
- smoke count and wall time: `--set smoke -j 4` (read its footer)
- the core loop: `play_vertical_slice`, and the failure it prints
- grouping and its failing check: `python3 scripts/test_groups_plan.py`
- per-test wall seconds: `scripts/test_timings.txt` (written by `--record`)
- every behavioural claim: the named test's own header and assertions

If a row here cannot name a test, it does not belong on this page.
