# Vertical-slice status: what a stranger can play today

**Last measured:** 2026-12-10, after rounds 42-48 (committed and promoted to
`main`) and rounds 49-53 (working tree, not committed).
Every claim below names the test that carries it. These are test claims, not
screenshot claims: from round 33 (2026-12-08) the native client CAN be rendered
on the dev machine and real 800x450 frames were read, and from round 46 a noon
session and a mounted guard were looked at (`SYN_SKY_PHASE=0.25`), but no table
row below is proven by a frame, and no sound has ever been listened to.
Blender 4.3.2 is installed since round 43, so the 3D pipeline runs here.

Setup (Godot 4.7.2, the one test runner) is in
[`CONTRIBUTING.md`](../CONTRIBUTING.md). This page is a status snapshot, not a
replacement for it.

Rows marked **(verified here)** were re-read and re-run by the lane that wrote
this revision. Rows marked **(carried)** name the test that owns the claim; the
test is green in the suite, but its assertion text was not re-read in this
revision, so treat the wording as inherited rather than freshly confirmed.

## Measured on 2026-12-09 (rounds 34-39)

Each row names the gate that carries it. The frames named in
[`TASKS.md`](./TASKS.md) are the look evidence; they are not committed.

| What changed | Why it was wrong | Proof |
|---|---|---|
| The hero is a body | the placeholder sphere had no name, so the model-hide pass could not find it, and the mount retry (6 s) expired before the 41.9 s content boot | `test_hero_body_mount` (31 checks) |
| A fresh hero faces the village | `look_yaw` started at 0.0, an arbitrary tangent, so the first frame showed an empty field 19 m from the smithy | `test_spawn_facing` (21) |
| The first quest is tracked | the starter grant was the 16th boot wave, 41.9 s after ready, so the tracker read "No quest tracked" | `test_starter_grant` (13) |
| An offline character survives a restart | desktop runs kept no durable snapshot (only the web did), so the character list died with the process | `test_offline_persistence` (37) |
| One zone notice, not five | a seamless transition announced for every body, so NPCs crossing a seam spoke on the local screen | `test_zone_announce` (17) |
| Toasts never cover the world centre | the stack solved the stretched canvas and then landed in the middle third | `test_toast_viewport` (81) |
| The tracker is content height and plain text | the panel could stretch to the frame edge, and the readout printed `[color=...]` tags | `test_quest_tracker` (24) |
| Night reads as night | the moon light never pointed at the moon and died at a new moon; the lamp sat inside the body | `test_night_visibility` (58) |
| A shaded village wall reads as a wall | the village had no fill of its own, so a wall facing away from the sun got nothing (luma 22.9 against grass 83.3) | `test_village_look` (22) |
| A 100 m test measures the paved bench | the shared boot helper passed only a radius, so 23 files measured the natural ground while calling it a bench | `test_bench_boot_law` (17) |
| A joined cast settles its mana and cooldown | the ack carried the health delta only, so the client's HUD kept its own prediction | `test_cast_authority` (113) |
| Loops fade | ambience cut on a zone change and `stop_music` cut instantly | `test_audio_mixer` (58) |
| Every humanoid NPC wears a body | 22 NPC records authored no `model_id`, so a villager was a bare placeholder; the mount also never hid the scene's own `BodyMesh` and never turned the model root (+Z faces), so villagers stood with their backs to the player | `test_npc_anim_roots` (24), `test_guard_system` (35) |
| The Depths hold a second beat | the room's boss was adopted for every wave boss, so a mid-run champion cleared the room before the last beat | `test_dungeon_second_beat` (30) |
| A host and a guest are two processes | every network claim was two sessions in ONE process; the harness now starts two `godot --headless` processes on one port, guest proxy 0.012 m against a 0.15 m tolerance over a 3 m walk, with a shell-only nonce read back by the guest | `scripts/net_two_process.sh` |
| Four NPCs have their own bodies | every humanoid NPC reused a player species body (22 records over 5 bodies), and the one body that existed was BOUND WRONG: the joint nodes shipped the authored stance while the inverse bind came from the rest, so every part drew 1.385-1.415 m away from its vertices. Blender 4.3.2 is installed, and the guard, village elder, merchant general and academy trainer are generated bodies (`npc_guard_village`, `npc_village_elder`, `npc_merchant_general`, `npc_academy_trainer`; 56 registry records) | `probe_guard_model` (13), `probe_elder_model` (17), `probe_merchant_model` (33), `probe_trainer_model` (19), `probe_npc_bodies_bounds` (24) |
| The Sunken Vault runs a gauntlet | its three waves all named `void_lord`, so a level-20 dungeon was one level-60 boss fought three times; now five wretches, The Drowned Custodian with divers, then the room's Vault Warden as finale | `test_dungeon_second_beat` (30) |
| The trainer and the merchant offer work | no village NPC outside the elder gave a quest; `quest_drill_yard` and `quest_market_ledger` are offered through each NPC's own `includes`, and every village offer is swept (body mounted, dialogue, real kill target, resolvable icon, a purse that pays). The sweep also caught `quest_arena_trial` targeting `"marshal's dummies"`, a name no kill can match | `test_village_offers` (182) |
| Nine NPCs have their own bodies | the herbalist, the Sundered ferryman, the Haven tidewright and the Deep Warden reused a player species body. All four now author a generated body and one shared 14-bone chain (`scripts/npc_body_lib.py`) backs all nine NPC rigs; the export also had a use-after-free (`mod.name` read after `modifier_apply` freed it) and a part named after a bone renamed that bone, which cost the herbalist's walk clip | `probe_herbalist_model` (14), `probe_ferryman_model` (14), `probe_tidewright_model` (14), `probe_warden_model` (14), `probe_npc_bodies_bounds` (40), `test_model_lod` 60 records |
| The Blender preview draws the pose the file stores | it drew frame 1 of the first imported clip, so a sound body read 0.076-0.204 m from its own vertices and 9.0 % of the guard's ink fell outside its parts; the framing also counted Blender's 2 m bone-shape helper, so the body floated a metre above its shadow. Rest-pose import and body-only evaluated bounds fix it, and a new pixel gate refuses a 1.4 m bind shift | `scripts/check_glb_render_frame.py`: drift 0.000 m and outside ink 0.000 on five bodies; control outside 0.842 (refused) |
| A joined body's movement settles | only casts settled; a client's move was never judged, so a peer could claim any position. The host stamps the cap it judges with (read from `AntiCheatService.get_movement_limits`), refuses a step past the cap by name, and the client holds/eases/snaps toward the accepted record | `test_net_movement_settle` (53): 0.60 m tamper eases to 0.2297 m in 0.8 s, cap 25.00 m/s, refusals `movement-too-fast`, `movement-no-clock`, `actor-not-live` |
| A damage skill's rider lands on the body it hit | every skill is a hitbox cast and `execute_skill` seeds the primary into the already-hit list, so the sweep skipped it and the deferred slow/bleed/debuff never applied. A grip with no direct damage was seeded with nothing, which is why it hid | `test_enemy_kits` (45) with riders measured on spawned bodies |
| Five young critters cast | `slime`, `field_hopper`, `thistle_boar`, `tusker_sow` and `gloam_whisp_moth` only auto-attacked. They now author kits (`monster_ooze`, `monster_leap_strike`, `monster_tusk_charge`, `monster_sow_bristle`, `monster_gloam_dust`); the kitless allowlist is one row (`training_dummy`, which promises it never fights back) | `test_enemy_kits` (45), coverage 31 of 32 |
| The herbalist offers a two-step chain | no village quest had a second step. `quest_mooncap_beds` (collect 4 Mooncap) -> `quest_rooted_beds` (kill 4 Thistle Boar, pays one Mooncap Steep); step two is refused by name until step one is rewarded | `test_village_chain` (72), `test_village_offers` (200) |
| The player's skillbar holds only general skills | `DataService.get_general_skills()` returned every skill with no `required_class`, and a monster has no class, so fifteen enemy kits were offered as the player's own shared verbs (10 -> 25) | `test_general_skills` (17) -- the answer now filters by the `skills/general` family AND by the class tag |
| A trial bout pays quest credit | `quest_arena_trial` named a target the bout host never credits, so a trial win credited nothing; the quest now names the host's own `TRIAL_DUMMY_NAME` and the probe proves the objective completes | `probe_trial_bout` (29), `test_village_offers` |
| A touch HUD that is mounted is read | the stick and the look drag were read only in TOUCH mode, so Settings' opt-in mounted controls nobody sampled, and `InputManager` called `hide_joystick()` on a null HUD on every desktop entering PLAYING | `test_splash_to_play` (18), `test_touch_live` (17: sprint measured on the surface tangent, 9.49 of 9.30), `--set ui` 123/0 |
| A player death never aborts its own respawn flow | `respawn_service._get_nearby_potential_healers` read `controller_type` on a `PlayerBase`, a `CharacterBody3D` with no such property, so the flow threw and aborted on any death near another player -- and a boss killed by a dead body paid nothing | `test_horde_configs` (17 s, 0 failed) |

Open, with no claim attached:

- **Nine bespoke NPC bodies exist; the rest of the cast still reuses player
  bodies.** Blender 4.3.2 is installed and the guard, village elder, merchant
  general, academy trainer, blacksmith, herbalist, ferryman, tidewright and
  Deep Warden are generated. The other NPC records still mount a species body.
  Faces and gear are still coarse blocks.
- **A body still draws as many detached blocks, and that is now a number.**
  Connected ink islands in a 400x480 preview silhouette: elder 1 (one figure),
  guard 9, merchant 11, blacksmith 13, trainer 15. `close_body_gaps` closes
  vertical holes; lateral air between parts stays. No frame of the four
  round-49 bodies was taken, so their island count is unmeasured.
- **The preview cannot judge a bind.** Blender rebuilds a skinned mesh from the
  inverse bind, so a wrong bind draws exactly like a sound one; the preview is
  now a look receipt that says so (`BIND_NOT_SHOWN`), and the bind receipt is
  `probe_npc_bodies_bounds` plus `scripts/check_glb_render_frame.py`.
- **A quest offering behind a vendor offering never opens.**
  `globe_player._open_npc_quests()` breaks at the FIRST offering include
  whatever its type, so the herbalist's four older inline quests are
  unreachable from her menu; the new chain orders its offering first. The fix
  is `continue` instead of `break` when the include is not a quest offering.
- **Two machines, a listening test and a frame rate** are still unproven, as
  before. A host and a guest are now proven as **two OS processes** on one
  kernel, which is the rung below two machines.

## What a player can do, in order

| Step | What happens | Proof |
|---|---|---|
| Boot | The client boots into the village zone and **stays** there; the hero's zone resolves a non-zero seat instead of the world origin | `test_first_hour` (23 s) (carried) |
| Pick a body | Character select asks male or female per species and spawns the matching body; a presentation with no model is disabled with a reason, and `body_type` is saved | `test_gear_equip_path`, `test_character_select_zone` (carried) |
| Move | The body plays `idle`, `walk` or `run` chosen from a speed band authored in `game/rigstruct/clips.json`, flinches on a hit, and resumes | `test_rig_animator`, `play_world_loop` (carried) |
| First quest | `quest_wolves_hunt` is offered by `npc_village_elder`, who stands **24 m** from the boot landing on the world roster's own authored seat (`bearing_deg` 200, `reach_rad` 0.0012 at the 20 km planet). The whole spawn-frame ring is gated: every village seat within 60 m of the village centre and 90 m of the boot landing, no two seats inside one interaction reach, and the nearest wolf batch still within reach of the elder | `test_village_reach` **(verified here)**, `test_seat_frame`, `test_quest_chain` |
| Kill | A wolf dies to the starter kit, pays XP and gold through the shared combat path, and a damage number plus a positional impact sound land on the body | `play_vertical_slice`, `test_hit_feedback` (carried) |
| Progress | Objective ticks reach the quest panel with no manual refresh; turn-in pays 150 XP / 100 gold; the next chain step becomes available | `play_vertical_slice`, `test_quest_chain` (carried) |
| Gear | Equipping draws the item through `equip_item`; the six-piece `set_concord_vanguard` mounts 8 meshes on 8 bones, paired pieces on mirrored bones at one scale, and survives save/load | `test_gear_models`, `test_gear_equip_path` (carried) |
| Bag and craft | Buy materials from the vendor, craft through the forge; a short purse names what is missing and a full bag refuses before consuming anything | `test_crafting_loop`, `play_vertical_slice` (carried) |
| Emote | `/me` plays a clip on the live body, `wave at <name>` names the target within 20 m, `dance` loops until you move, `list` reads the registry | `test_emote_socials` (carried) |
| Doors | A door you are not standing at refuses by name **and suggests a door that works from here**; a cleared room refuses to re-arm | `test_refusal_surface`, `test_refusal_next_step` (carried) |
| Rooms | The room board lists every joinable dungeon with the zone record's own name and level, shows the SERVICE's refusal verbatim on a locked row, joins through `join_dungeon`, keeps a cleared room listed and refusing by name, and opens both from F5 and from the menu bar's clickable Rooms stop (the touch path) | `test_room_board` **(verified here)** |
| Dungeon | `dungeon_forest_depths_entrance` (L10) and `dungeon_sunken_vault_entrance` (L20) open instanced rooms, seat a party of two in one room, arm one boss at a derived floor, pay once, deposit one drop, and refuse re-entry. The Depths run is three beats: six slimes, then *The Thornhide Warden* with a three-bandit retinue on its own ring, then the room's Vault Warden as the finale `test_dungeon_second_beat` | `play_world_loop` (58 s), `test_party_instance`, `test_instance_completion` (carried) |
| Gather | Copper seams and salvage yards are authored nodes; a harvest pays the guaranteed yield plus a rolled loot table, depletes, refuses a second harvest by name, and gives the node back on the clock hand; the drawn mesh hides while depleted and the gold a roll reports is the gold the purse took | `test_harvest_nodes` **(verified here)** |
| Fight a monster with a kit | An enemy casts its authored kit through the shared `CombatSystem` path, melee and ranged, and a wall blocks a bolt (`no-line-of-sight`) | `test_enemy_kits` **(verified here)** |

## Multiplayer: what is authoritative now

This is the part that changed most since the last revision of this page, and
the part most often overclaimed.

- **What exists and is proven on loopback.** `NetSession` (ENet, host/join, a
  version+secret handshake whose mismatches refuse BY NAME) publishes agent
  state at 20 Hz, and a client's `NetProxyLayer` presents a proxy body that stood
  0.000 m from the host's live position after a 3 m move. Two sessions run in ONE
  process (`test_net_two_clients`).
- **A judged cast becomes one host-side effect.** The host resolves an accepted
  intent against its OWN world -- the authored skill record, the caster and
  target bodies it holds, and the shared `CombatSystem.apply_authoritative` door
  (execute_skill minus the net gate). The client's damage number is never what
  lands; the host echoes the landed amount and the client's prediction SETTLES
  to it, and a refusal restores the predicted amount. Damage, heals and control
  all resolve this way, and `applied` is a signed health delta so one settlement
  rule serves all three (`test_cast_authority`).
- **A peer's cast finds its own body.** `NetSession` seats the body the host
  holds for a peer (`bind_seat_body`, keyed by the body id the peer claimed at
  its handshake). A peer naming another peer's body is refused `actor-mismatch`,
  an unseated peer `actor-not-live`, and a departing peer's seat is dropped
  (`test_cast_authority`).
- **Still missing, and not claimed.** Two machines (the closest proof is two
  OS processes on one kernel, `scripts/net_two_process.sh`); a world path that
  attaches a body outside
  `AgentBodyService.spawn` does not seat it (`test_seat_binding`); loot,
  instance and quest authority;
  per-peer instance view; and movement is judged from a CLAIMED position (the
  host does not simulate a peer's body between claims), so packet loss and
  jitter are unmeasured. A
  "party" is still two bodies in one process (`test_party_instance`); loot splits
  between them round-robin with the killer keeping currency (`test_party_loot`),
  and a solo kill is one bag.

## Authored but not reachable yet

- **Two-machine play** (above). The client now reads back the host's mana and
  the skill's remaining cooldown on the cast ack (`PROTOCOL_VERSION` 2,
  `test_cast_authority` 113 checks), so a joined HUD settles to what the host
  spent. The harness is two OS processes on one kernel since round 42
  (`scripts/net_two_process.sh`); two machines is still unproven.
- **Enemy kits are partial by design.** 26 of 32 enemy templates author a kit
  (`test_enemy_kits` asserts the coverage); the other six are an explicit
  allowlist (`slime`, `field_hopper`, `thistle_boar`, `tusker_sow`,
  `gloam_whisp_moth`, `training_dummy`), and a new template with no kit fails by
  name until it is classified. Enemy control now fans by the monster's own band
  rung, and the line-of-sight query is one centre-to-centre ray with no cover or
  height nuance.
- **The 100 m bench carries the plaza frame now.** `world_bench.tres` authors
  the paving (`plaza_flat_ang` 1.10 / `plaza_flat_full_ang` 0.66 rad = **66.00 m**
  fully flat), and all four structures build on it; the natural paving at the
  same radius still refuses the WHOLE frame by name with both numbers (1.60 m
  flat against a 60.0 m widest row) and is the negative control
  (`test_village_frames`, `test_bench_boot_law`). On the 20 km planet all four
  build at their authored 32 / 29 / 30 / 60 m.
- **Audio is a mixer, not a soundtrack experience.** Four category buses exist
  (Master with Music, Ambience, SFX, UI), per-category volume persists and moves
  its strip, `ZoneData.music` plays on the zone-announcement door, and loop
  points read the decoded frame count (`test_audio_mixer`). Music and ambience
  both crossfade over the authored `AudioMixData.crossfade_sec`, and
  `stop_music` fades and releases (rounds 32 and 35; `test_audio_mixer` 58
  checks). Still missing: voice (two settings keys stay deliberately
  unwired because no voice path exists), and -- always -- a listener.

## Loot floors

Every boss template's reachable tables FLOOR at one thing
(`LootTable.guaranteed_floor`: authored `min_items_dropped` plus guaranteed rows,
summed over the primary table and the secondary seam). That law closed three
defects at once: three bosses (`clockwork_saint`, `mossbound_herald`,
`void_lord`) could legally deposit nothing, and `secondary_loot_table_id` --
authored on 30 templates -- was read only by `EnemyData.roll_loot()`, a function
no live death path calls, so every second table in the game paid nothing. The
seam now rolls both tables on one rail, and `loot_drop` names an empty boss roll
as the data bug it is instead of leaving it looking like bad luck.
`test_loot_floors` sweeps every boss and fails naming any template whose tables
cannot guarantee a drop **(verified here from the test's own header)**.

## Known gaps, with evidence

- **The CI lane caught five defects that no local gate did, on the round that
  promoted rounds 42-48.** All four Godot groups, the relation gate and the web
  mirror were red, and none of it was the new artwork: sixteen registered tests
  printed no receipt (so the round-42 vacuous guard failed them), two crafting
  probes asserted the pre-level-gate contract, nine canon gear records never
  authored `item_level`, `test_onboarding_live` still demanded a boot-granted
  hunt that `35369d74` moved to the elder's offer, `relations.json` was two
  rounds stale plus two wrong curation unions, and the web mirror was 22
  categories behind. The lesson is the same one this page already carried: a
  test that cannot print its verdict is not a gate, and a DERIVED artifact
  (`relations.json`, `src/data/godot_data.json`) is stale the moment the data
  it reads moves -- regenerate both in the round that changes data.

- **The loops are fast enough to keep on every round.** Measured here:
  `play_world_loop` 43 s, `play_vertical_slice` 88 s, `play_dungeon_run` 58 s
  (one `-j 2` run, 102 s wall including warm import). The old page's 81 / 130 s
  figures were stale; the world loop's 180 s watchdog has plenty of headroom.
- **Pixels were seen from round 33 on; nothing has been heard.** The native client renders on this machine (Vulkan on lavapipe, `scripts/play_native.sh`) and round 33's four lanes read real 800x450 frames, so the "no frame has ever been looked at" claim is retired; gear claims are still node counts,
  bone names and measured bounds; animation claims are `current_animation`
  strings; the toast is read from rendered label text in a headless tree. Audio
  claims are bus indices, dB, frame counts and stream flags.
- **A registered gate was red for two rounds** because the round loop never ran
  the `[ui]` set: `test_panel_a11y` surveyed 26 panels and did not list
  `room_board_ui` or `net_lobby_ui`. It is green now and joins the round list.
  The lesson is in the harness, not the test: a gate that only runs in a set
  nobody runs is not a gate.
- **The runner hides a real failure class.** A typed local can abort a test
  script while Godot still exits 0; the runner then prints `PASS`. Always read
  the test's own footer (`N passed, N failed`), not just the runner line.
- **`test_lint_general` is a lint, not a test.** The unprefixed name is
  unresolvable in the runner; the lint is `lint/test_lint_general`.
- **Every `get_zone(` call site is now judged, not swept.** `test_zone_call_sites`
  freezes 43 sites in `scripts/zone_call_sites.txt` (path, function, argument,
  class, why) and fails a new site, a removed site, a changed argument, an
  unknown class, or an `instance-aware` site that does not route through a
  room-aware door. The old page's "34 unjudged" line is gone because that gap
  was closed.
- **`probe_npc_registry` measures a headless menu journey that ends on Login with
  zero entities**, so a registry-count assertion there would freeze a broken
  flow as the expectation (carried).
- **This page itself was stale, and that cost two lanes a round.** Before this
  revision it claimed 535 tests, 18 smoke tests at 58 s, a missing mixer and a
  missing room lobby -- all false. A status page is a gate on the reader's time:
  it must name the command that produced each number.

## Five minutes for a contributor

```sh
# the fast signal: 19 tests, 106 s at -j 2 (measured here; includes the syntax
# and charset lints and the smoke set's own games)
sh ./scripts/godot_test_runner.sh --set smoke -j 2

# the core player loop (88 s; headless, no GPU needed)
sh ./scripts/godot_test_runner.sh play_vertical_slice -j 2

# the 3D body loop: dress, move, and clear both dungeons (43 s / 58 s)
sh ./scripts/godot_test_runner.sh play_world_loop play_dungeon_run -j 2

# the suite plan (599 tests in four balanced groups)
python3 scripts/test_groups_plan.py
```

A test that runs zero checks fails; a test that deletes an assertion to go green
fails `test_vacuous_guard`, which sweeps all 599 registered names
(`sh scripts/vacuous_check.sh --self-test` prints 17/17).

## How this page is kept true

Each number above came from a command run in this lane's worktree:

- suite size and group estimates: `python3 scripts/test_groups_plan.py`
- smoke count and wall time: `--set smoke -j 2` (read its footer)
- loop times: one `play_vertical_slice play_world_loop play_dungeon_run -j 2` run
- per-test wall seconds: `scripts/test_timings.txt` (written by `--record`)
- every behavioural claim: the named test's own header and assertions

If a row here cannot name a test, it does not belong on this page.
