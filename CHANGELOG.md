# Changelog

What changed, newest first. This is the **short form**: dates are commit dates
(UTC), each entry cites the pull request or the commit that carries it, and the
long narrative form -- 91+ dated rounds with the reasoning behind each decision
-- lives in [`labs/AGENTS_LOG.md`](./labs/AGENTS_LOG.md). The current session
board is [`labs/TASKS.md`](./labs/TASKS.md).

`staging` is the integration branch; `main` is promoted from it. Anything under
**Unreleased** is on `staging` and not yet promoted. How to get a change in
here: add a `changelog.d/<pr>-<slug>.md` fragment (see
[`changelog.d/README.md`](./changelog.d/README.md)) -- not a direct edit; `python3
scripts/fold_changelog.py` folds fragments into **Unreleased** at promote (#343).

## Unreleased (on `staging`)

### Added

- **The page's agent `wait_for` polls a change mark, not the whole snapshot
  (gamestruct SPEC v1.10, N40).** A browser has no thread to park, so the
  in-page `wait_for` polled `observe()` every 25 ms -- and in the page that
  crosses the wasm boundary, walks the whole surface and JSON-encodes it, 40
  times a second for as long as the wait lasts (a 300-row surface is a 75 KB
  snapshot). `AgentDriver.revision()` now answers the ring's frame as one
  integer; `web_input_bridge.gd` installs `__synAgentRevision` and the
  `SynmergiaAgent.revision()` facade method on the same side channel as the
  other four verbs; `agent-client.js` hands it to the embedded facade, which
  re-observes only when the mark moves and on a 250 ms heartbeat (a value can
  drift without emitting an event, and that change must still land). The
  callback is bound only when the host carries the hook, so a page on an older
  bundle keeps the whole-surface poll it had.

- **The vault's last two literals are data, and a withdrawal can now say no.**
  `PERSONAL_GOLD_LIMIT`/`GUILD_GOLD_LIMIT` moved out of
  `vault_service.gd` into `VaultBalanceData` (`personal_gold_limit`,
  `guild_gold_limit`, authored in `data/balance/vault_balance.tres` at today's
  numbers, so nothing changed behaviour) behind a `gold_limit(vault_type)`
  reader; a missing record falls back to the historic ceiling rather than
  granting an unbounded vault. `withdraw_gold` grew the same named-refusal
  vocabulary the deposit path has: `nothing_to_withdraw`, `withdraw_locked`,
  `no_vault`, `not_enough_in_vault`, `no_purse` -- cleared on success, and an
  over-large ask moves nothing instead of moving part of it and reporting
  success.

- **A toggle that reads as a switch.** `UITheme` now installs `CheckButton`
  troughs (`normal`/`hover`/`pressed`/`disabled`/`focus`) and six icons built
  in code from the palette via the new `UIStyles.make_toggle_icon`: OFF is a
  `border` track with the knob parked left, ON is the brand green with the knob
  parked right. No PNGs, no new tokens -- geometry is the existing spacing
  rungs, and a new leg asserts the track clears 3:1 contrast (the first attempt
  at `border.darkened(0.35)` was drawn and still read as a bare dot).

- **The six-service face of a mega round: a frame cycle, a clamped deposit, a
  swallowed skill.** `ScopeHierarchy._validate()` could never see a cycle that
  sat beside a valid root (a cyclic node has a parent, so no root walk reaches
  it) and `ScopeEngine.load_hierarchy()` built a partial tree from it; it now
  refuses the unreached node by name after one root. `vault_service.deposit_gold`
  silently clamped to the vault's remaining room and returned `true`, so the
  caller's `gold_deposited` said 400 when the player asked for 1,000; it refuses
  by name instead (`vault_full`, `nothing_to_deposit`, `not_enough_gold`,
  `no_vault`, `deposit_locked`), capacity before purse. And
  `CharacterData.set_action_slot` refused every index above 7 while the action
  bar pages 36, so a skill dropped on bar 2 or 3 vanished on the next refresh;
  the schema now carries `ACTION_SLOT_COUNT` (36), grows on write only, and
  refuses 36/-1 by name.

- **Three dead keyboard bindings are gone, and a gate now proves a binding has a
  consumer.** `sit` (Z) and `emote` (/) were authored in `KeybindLaw` with
  nothing reading either -- there is no sit mechanic, and the emote vocabulary
  is a *typed* chat command -- so they are deleted rather than carried. The new
  `test_input_consumers` walks all 46 live actions, presses each one's key
  through `InputManager._get_keyboard_action`, and prints the consumer it found
  (`file:line`); a shrinking ledger records the one action still shadowed
  (`open_chat`, because the dock opens from a raw Enter read in `MenuManager`).

- **One input table: `core/input/keybind_law.gd` now carries every keyboard
  binding, not just the 22 Settings rows.** `InputManager` seeds its dispatch
  map from the law (it kept a second copy of the same defaults, which is how
  `toggle_pvp` could claim H while the HUD opened the blacksmith on it), and
  `ui/hud/hud_hotkeys.gd` resolves a press through the table instead of
  matching raw keycodes. The seven `open_*` rows that bound a real InputMap
  action while the HUD read its own literal are now the action that opens the
  panel, so a rebind reaches the HUD. `ultimate` reaches the action bar's new
  signature slot, which empties `NO_CONSUMER_ACTIONS`.

- **Every remaining Settings key now has a reader, not just a control.** The
  Settings panel authored 98 keys; 65 of them changed nothing. This round wires
  the rest of the panel: the 22 keybind rows (`core/input/keybind_law.gd` is the
  one table from setting key to InputMap action to authored default, applied at
  boot, on change and after login), the six notification toggles (resolved per
  alert CLASS at delivery, so a muted event is still recorded), ten social and
  privacy gates (friend/guild/party/trade invitations refuse by name, and
  auto-accept joins through the same manual accept path), the chat display
  settings and the seven channel filters, four camera/combat controls, and the
  accessibility visuals -- including a real colour-blind filter where the panel
  used to only log a mode name.
- **`data/balance/account_settings_defaults.tres` grew 57 -> 97 rows** and
  `AccountSettingsData.KEYS` with it, so a key the panel writes is a key the
  validator can carry. Forty rows the panel authored had no shape entry at all.
- **`test_settings_panel_options` now gates the whole panel.** Every authored
  key must be in the shape AND reach a reader outside the panel, with a
  synthetic key as the negative control (it was Graphics-only, with the rest
  reported as notes).
- **The Graphics tab's tiers are one record.** `game/data/balance/graphics_presets.tres`
  (schema `core/schemas/graphics_presets_data.gd`) authors the resolution list,
  the window modes, the quality ladder, the anti-aliasing modes and the shadow
  ladder, so a tier is retuned without touching code and a dropdown's index
  means the same thing to the panel that writes it and the service that reads
  it. A missing or malformed record refuses by name instead of falling back to
  a literal copy.
- **`GraphicsService` reads the eleven engine-backed Graphics settings.**
  `max_fps`, quality (render scale + mesh LOD), anti-aliasing (MSAA), shadow
  tiers (atlas + directional mode/blur), bloom and ambient occlusion (the
  world's `Environment`), particle effects (a `world_particles` group),
  resolution, window mode, VSync and the interface scale. Boot and
  `setting_changed` run the same install path, and the three DisplayServer keys
  record their resolved intent under a headless driver instead of skipping
  silently.
- **Authored balance records, one per concept.** Repair pricing (#184),
  vault sizes/caps/expansion prices (#183), the kill-reward curve (#180), the
  royale storm ladder (#182) and the vendor location ladder (#185). Each is a
  schema in `game/core/schemas/`, a `.tres` in `game/data/balance/`, and a
  named refusal: a missing or malformed record refuses the operation by name
  and leaves the last good record installed instead of inventing a default.
- **Container capacity is one authored catalog (#181).** Nine container rows
  and the ten-tier expansion ladder live in
  `game/data/containers/container_configs.tres`; `InventoryComponent` and
  `SlotService` both read it, and `test_container_capacity` pins the equality
  between what the mounted component reports and what the record declares.
- **The Forest Devourer has a place to spawn (#254).**
  `game/data/landmarks/landmark_gloamwood_meadow.tres` anchors it at the mean
  of the four bearing/reach clusters the Gloamwood treeline spawn table
  already authors, so it no longer resolves to the planet's core.
  `test_world_boss_placement` drives `SpawnService.scheduled_spawn_position`
  itself and lands the boss on the atlas point to 0.00 m.

### Changed

- **The pixel probe was photographing a theme the game does not use.**
  `probe_hud_pixels.gd` parented the Settings panel to the bare Window without
  `UITheme.apply_root`, so all three `04_settings_*` frames rendered in Godot's
  STOCK theme. That is the whole of last round's "OFF CheckButton draws a bare
  dot" finding. The probe now applies the real theme first, waits for the
  minimap's async terrain bake before capturing (its "white disc with a black
  lower half" was a half-painted radar), and asserts INK inside the chat dock's
  rect instead of trusting the rect -- a collapsed dock had a rect and drew
  nothing. 17 checks became 21.
- **`A11yService.surface_rows()` no longer walks the world it cannot read.**
  `AgentDriver.observe()` builds rows on every call, and an in-page `wait_for`
  polls `observe()` every 25 ms, so the walk ran ~40 times a second while an
  agent waited. It descended into the globe's geometry -- 4,400 of the 7,740
  nodes in a live world, not one of them a `Control` -- and into hidden menus
  (1,860 controls behind a single hidden layer). That is 6.6 ms per call --
  288 ms of every second -- spent to produce the rows a UI-only walk already
  produces.
  Two prunes, both exact rather than heuristic: a subtree with no `Control` or
  `CanvasLayer` in it is never descended into (marked as UI enters the tree,
  so the test is one dictionary lookup per node), and a hidden `Control` or
  `CanvasLayer` is not walked either -- `is_visible_in_tree()` is already false
  for every descendant, so nothing under it could have become a row. A live
  globe's call drops to 54 us (122x). The marks follow UI in: a control added
  under a bare `Node3D` after boot, a `PopupMenu` (a `Window`, not a `Control`,
  whose items are rows of their own), and a control reparented into a new host
  are all still read -- `test_a11y_surface_rows` pins each, and the reparent
  leg fails against the cheaper "stop at the first marked ancestor" variant.

- **Channel filters are one authored dictionary, not seven flat keys.** The
  panel wrote `chat_channel_global` etc. while `AccountSettingsData` already
  declared a validated `channel_toggles` record; the rows now read and write
  that record, and ChatUI reads the same one.
- **`auto_accept_party` / `auto_accept_guild` became the `*_invites` keys the
  shape already had**, and both are toggles rather than 4-option dropdowns that
  wrote an index into a `TYPE_BOOL` row.
- **`chat_timestamps` is an index (Off / 12h / 24h), not a bool.** Shape and
  record moved to `TYPE_INT` together; `test_account_settings_record` names the
  retype explicitly in its `RETYPED_ROWS` table.
- **Six rows are now `unavailable: <reason>` instead of inert controls:**
  auto-loot, voice volume, voice chat, subtitles, language and profile
  visibility (plus add-friend-on-whisper). A named refusal beats a control that
  saves a value nothing can honour.
- **The Graphics dropdowns build from the preset record, not a literal.**
  `settings_panel.gd` no longer hardcodes the option labels for resolution,
  quality, window mode, shadows and anti-aliasing (it also carried a stray
  "Windowed" row in the resolution list, where window mode is the setting that
  owns it); an unresolvable list shows a named refusal row instead of an empty
  `OptionButton`.
- **One owner for the interface scale.** The panel's own
  `content_scale_factor` write is gone - `GraphicsService` owns it, so a saved
  scale applies at boot instead of only when Settings is reopened.
- `GameConfig.Inventory` no longer holds a second copy of the capacity
  numbers: `max_inventory_slots` / `max_equipment_slots` of `0` means "the
  record decides", and a positive value is a deliberate per-instance override.

### Fixed

- **The chat dock was invisible, and the test could not tell.** `ChatDock` was
  the last child of `ChatBody`, which IS `_panel_root`, so folding the dock set
  `_panel_root.visible = false` and hid the bar together with the body: the
  collapsed dock drew NOTHING, and the only way into chat was a key nobody was
  told about. The bar is now a sibling of the body; measured rect went from
  `(12,688) 8x31` to `(12,680) 392x31` with real ink. Found while proving it:
  once the bar could take focus, Enter expanded the dock and left the caret on
  the door, so `expand_dock()` now always lands in `_chat_input`. `test_chat_dock`
  asserts `is_visible_in_tree()`, the flag that would have caught the original.

- **A dead read in the forge.** `blacksmith_service._consume_id` read
  `inventory.get_all_items()[0]` into a variable it never used (and which would
  have burned the wrong item had it been used -- that is the mistake
  `_consume_instance` documents). Removed.

- **Two of last round's four visual defects did not exist**, and one was
  misattributed: the toasts overlap the buff-bar column and the minimap panel,
  not the action bar's slots, and in a correctly themed tree they clear both
  (the probe now asserts it). Only the chat dock was a real defect.

- **A cycle beside a valid root was accepted** by the scope hierarchy
  (`core/frame/srv/scope_hierarchy.gd`): the old walk started at roots only, so
  a two-node loop that also declared one root was unreachable and invisible.
  The existing "cycle rejected" leg passed for the wrong reason (its loop
  declared zero roots, which the root-count check already refused). The new leg
  failed on the old code and passes now. `world_state.gd`'s header claimed `/`
  was rejected while `SAFE_CHARS` keeps it as the separator; the doc and the new
  legs agree now.

- **`--lint-sets` was 20 pinned deep and four sets short**: the round's new
  tests (`test_action_slots`, `test_input_consumers`,
  `test_economy_vault_refusal`, `srv/test_world_state`) each landed without a
  home and would have been orphan failures in CI. Sets now declare 500 names
  against 520 runnable tests, 20 still pinned.

- **Four keys did two jobs each; each now does one.** Q was dodge AND the quest
  log (Q keeps dodge, the quest log is J), J was the quest log AND the
  chronicle (the chronicle moves to F7), O was settings AND friends (O is
  settings, F is friends), R was the ultimate AND the trade window (the ultimate
  keeps R, trade moves to F6), and ESC was settings AND the back stack (ESC is
  the back stack, settings is O). `test_input_law` fails on any new duplicate.
- **`notify_guild_online` has an emitter.** `GuildService` bridges
  `FriendsService.player_status_changed` -- the tree's one presence book -- and
  announces a guild member's offline->online flip once, never for the local
  seat, with the member id as the dedupe key.

- **The colour-blind setting did nothing.** `SettingsPanel._apply_colorblind_shader`
  logged the mode name and applied no shader; `core/ui/colorblind_filter.gd` now
  mounts one post-process layer over `data/shaders/colorblind.gdshader`, chosen
  by type, removed when off, and refused by name when the shader is missing.
- **`PartyService.accept_invite` joined the OLDEST pending invite**, so an
  auto-accept could join the wrong party; it now takes the invite id and still
  runs one join body.
- **`ThirdPersonCamera` referenced bare `GameLog` / `PlayerConfig`**, so it could
  not compile under the runner's script mode at all; it uses the tree-safe
  accessors now.
- **`get_setting_metadata` carried a second, wider interface-scale band**
  (0.5..2.0) than the panel's (0.9..1.4); it reads the panel's band.
- **Twelve Graphics switches saved a value and changed nothing.** `resolution`,
  `graphics_quality`, `window_mode`, `vsync_enabled`, `max_fps`,
  `show_fps_counter`, `bloom_effects`, `particle_effects`,
  `ambient_occlusion`, `shadow_quality`, `antialiasing` and `show_health_bars`
  had no reader anywhere in the tree; four of them were not even in
  `AccountSettingsData.KEYS`, so the panel wrote keys the shape validator would
  refuse. The shape now carries all four (`57` rows), `GraphicsService` reads
  the engine-backed eleven and `HudLayer` reads the two HUD ones.
- **Two sliders called themselves "UI Text Scale".** `UIPanel` read `ui_scale`
  - the whole-interface canvas scale - into the value it feeds
  `UIStyles.apply_text_scaling`, while every other text reader used
  `ui_text_scale`, so a panel's boot size and the accessibility broadcast
  disagreed about the player's choice. Panels read `ui_text_scale` (clamped to
  the same 0.8-1.5 band `UIStyles` applies), and the Graphics slider is now
  "Interface Scale:".
- **The container record had never loaded.** In Godot 4.7.2 a `#` comment line
  placed immediately before a multi-line value inside a text resource silently
  swallows that value - property arrives empty, no error. The shipped record
  was inert and the code fallback was the live catalog; the notes in that file
  now sit at the end, with a comment saying why (`ca7a3321`).
- **Dead scheduled world bosses never left the registry.**
  `SpawnService._on_scheduled_boss_died` cleared the schedule's `boss_id` but
  left the corpse in `_world_bosses` and registered in `EntityService`, so the
  registry grew with every kill and a scan for "the boss" found the dead one
  (#274).
- **`/horde` called a busy zone an unknown config.** A known config that could
  not start was reported as `Unknown config 'haven_siege'. Available: ...,
  haven_siege, ...` - listing the config it had just claimed not to know. A
  busy zone and a typo now say different things (#274).
- Mixed indentation in `game/scenes/worlds/terrain_gen.gd` failed the
  indentation lint outright; mixed indentation is a parse error in 4.7.2, not a
  warning (#274).
- `inventory_service._bag_model` read the raw capacity export, which is now
  `0`, so every record-backed bag looked one slot deep (`ca7a3321`).

### Tests

- **`test_economy_vault_refusal` grew 13 -> 28 legs**: the ceiling the service
  enforces is the one the record authors, a retuned record reaches the service
  (lower to 50, ask, restore), a deposit exactly at the ceiling lands and one
  over refuses, and withdraw's five reasons are each reachable with an
  over-large ask leaving the vault untouched.

- **`test_ui_theme` grew 12 legs** for the toggle: six icon names resolve, the
  icon size is the rung math, ON and OFF differ, OFF coverage is >= 55%, the
  knob centroid is left on OFF and right on ON, ON is the brand green, disabled
  is dimmer, a bare `Theme.new()` has no CheckButton icon (negative control),
  and the track clears 3:1.

- **The docs site was rendered for the first time.** Ruby 3.2.3 installed
  without root (`apt-get download` + `dpkg -x` into a prefix, gems into
  `GEM_HOME`), `bundle install` against the repo's own `Gemfile.lock`, then
  `bundle exec jekyll build`: clean, 0.34 s, no warnings.
  `access/controls/index.html` has 3 tables / 46 rows, the nav entry resolves to
  `/synmergia/access/controls/`, and the whole site is 19 pages with no Liquid
  leftovers.

- **`test_action_slots` (20 legs)** pins the schema to the bar
  (`SLOTS_PER_BAR x BAR_COUNT == ACTION_SLOT_COUNT`), round-trips bars 2/3 and
  index 35, refuses 36/-1/-2, and proves an old eight-slot save keeps slots 0-7
  verbatim after a bar-2 write. It also pins `EXPECTED_LEGS`: the lane's first
  version silently ran 14 of its 19 legs because an untyped `Array` assignment
  raised `SCRIPT ERROR`, which aborts the *function* and still exits 0 -- the
  same blindness class the sets lint exists to catch, one level down.

- **`test_input_consumers` (159 legs)** names every action's consumer, allows
  TAB's double meaning and U's dismount/stable share by name, re-asserts
  uniqueness through `KeybindLaw.duplicate_keys()`, and carries a negative
  control that runs the same scanner over a fabricated action so a scanner that
  stopped discriminating cannot pass.

- **`srv/test_world_state` (33 legs)** is the first co-located gate for
  `WorldState` (only probes touched it): erase is a delta (a cleared key keeps a
  `{cleared: true}` tombstone naming the clearer and is revived by a later
  write), and `harvest` / `harvest/iron_1` are different paths. Break-first
  proven by neutering the tombstone write.

- **`test_economy_vault_refusal` (13 legs)** distinguishes the four ways a
  deposit can fail and proves the whole amount lands when it should (no clamp).
  Before the service change the leg died on `Invalid access to property
  'last_gold_refusal'` -- the reason did not exist to read.

- **`probe_forge` was miscounting its own equation**, which is why it flipped
  one shard in three: it counted every `forge_ate_it` as a scar, but a failure
  at level 0 cannot scar (`old_level > 0` guard), and it also demanded
  `upgrade_level > baseline_level`, which the law never said. Now it prints its
  terms (`max 17 = 16 + lv 1 + downgrades 0 (failures 0)`) and passed 25/25
  consecutive runs.

- **`docs/access/controls.md`** ships the keyboard map to a player for the first
  time, derived from the law (47 keys in the law, 47 documented, none invented)
  with the five resolved clashes as a before/after table and the two deliberate
  shares named. `python3 scripts/check_docs_links.py` -> `Markdown links OK (216
  files)`.

- **Two load-sensitive legs stopped flaking in a full shard.** `test_damage_numbers_fade`
  demanded `is_equal_approx(alpha, 0.5)` from a tween sampled at `_process(0.0)`
  (a real reading is 0.499333) and now reads a band; `test_full_boot_live`
  sampled one physics frame after its last swing, so on a loaded CI shard the
  hitbox landed late and both dummy legs failed -- it now waits for the damage
  inside a bounded window. Both passed alone and failed only in the 130-test
  shard, which is exactly the shape of a fragile assertion, not a product bug.
- **`test_input_law`**: no duplicate keys, the resolved clashes, every
  `open_*` action reaching a MenuManager panel or a HUD child, no keycode match
  left in `hud_hotkeys.gd`, no copy of the defaults left in `input_manager.gd`,
  and a saved rebind changing what the resolver answers. Plus
  **`test_ultimate_slot`** and **`test_guild_online_notify`**.
- **`scripts/probe_hud_pixels.sh`** renders the real thing: 17 checks over
  `xvfb-run` (a colour-blind filter that changes 100% of sampled pixels and
  restores the control frame byte-for-byte, three Settings tabs, and the mounted
  HUD). A manual receipt, not a CI set: it needs a software GL stack.

- `test_keybinds` (26 legs), `test_chat_settings` (26), `test_notification_settings`
  (55), `test_social_settings` (54), `test_camera_settings` (35) and
  `test_a11y_visuals` (55) are the new suites; `test_settings_panel_options`
  gained the whole-panel shape and reader legs (the gate found that `auto_loot`
  in `loot_service.gd` is a loot-table field, not the account setting).
- `probe_shipwreck_quay` was stale, not the dock: it hardcoded two clock
  instants and called one of them "outside the boarding window" when the
  authored window is a quarter hour. Both instants derive from
  `FerrySchedule.BOARDING_WINDOW_H` now.
- `play_full_flow` pressed a Guest button `login.gd` retired, and called
  `LoginService.register()` with three arguments after it began requiring an
  email. It registers through the real form; its combat legs are still red.
- New: `test_container_capacity`, `test_world_boss_placement`,
  `test_graphics_presets`, `test_graphics_service`, `test_settings_panel_options`.
  `test_settings_panel_options` is the anti-recurrence gate: every key the
  settings panel authors must exist in the settings shape AND appear in a
  reader outside the panel, with a synthetic key as the negative control.

## 2026-12-04 - monolith round on `feat/wild-1204`, not yet on `staging` (#275)

One long-lived branch carrying the records round, the CI selector fix, the
world and water records, the UI doors and two waves of parallel lanes. Every
change below was re-run and committed by hand; CI has not been observed on this
branch, so this entry claims tests, not a green workflow. The narrative is in
[`labs/TASKS.md`](./labs/TASKS.md) under `2026-12-04j` through `2026-12-04m`.

### Added

- **Sixteen class starter weapons, one per class** (`cc469dd1`).
  `starter_kits.tres` gained `items_by_class` and `data/weapons/` gained
  sixteen `wep_*_starter.tres` rows usable at level 1, so a fresh character
  starts with a weapon of its own class instead of none at all.
- **The town rosters and the town watch are world content (#192 slice 2)**
  (`c44da669`). `world_content_main.tres` authors `npc_id`/`bearing_deg`/
  `reach_rad`/`frame` per roster row and `guard_id`/`bearing_deg`/`reach_rad`
  per posted guard, and a frame typo is a named refusal.
- **The player lock policy and the cooldown catalog are authored records**
  (`bd32f63b`): `player_locks.tres` and `cooldowns.tres`, installers in
  `DataService`, both under `test_record_install_contract`.
- **Gates for things that had none:** `test_gateway_transition_window`
  (`75c20933`), `test_quest_completability` (`45b873ad`, every shipped quest's
  objectives resolve against live data), `test_ui_doors` (`9a0f1a54`, every
  feature has a mounted, openable path), `test_panel_a11y` (`de55f638`),
  `test_player_lock_config` and `test_cooldown_balance` (`bd32f63b`).

### Changed

- **A body with no world position is refused, not read.** `WorldService`
  stopped resolving a gateway for a body that is mid-transition, which was the
  last red leg in `play_full_flow` (`75c20933`).
- **Voting, reporting and the cooldown bar moved to the HUD and the menu
  stack** before the Islands chain that used to mount them was deleted
  (`9a0f1a54`): `island_manager`, `island_registry`, `island_placeholder` and
  `test_islands` are gone.
- **A bank tier with no price is refused** (`8ccd78ad`). The container ladder
  no longer advertises rows the shared 10-tier ladder cannot price;
  `SlotService` reads the same law.

### Fixed

- **Six caster classes could not hold their own starter weapon**
  (`ab353837`): `class_akkan_seer`, `akkan_shaman`, `human_sorcerer`,
  `synthetic_conduit`, `synthetic_overclocker` and `synthetic_psion` authored
  `can_use_staves = false` while their kit handed them a staff.
- **The dead bank capacity constant is gone**, `docs/build/testing.md` no
  longer describes a retired runner, and `test_xss_bbcode` gained 40 lines of
  escape legs (`d8ec16a9`).

### Tests

- The `[untriaged]` ratchet went 181 -> 19. Measured with the runner's own set
  lint at this writing: 481 names declared, 500 runnable tests on disk, 19
  pinned, set lint OK. Every survivor carries a reason in
  `scripts/testsets.conf`.
- The far-batch question is answered with a number instead of a change:
  `probe_world_perf` reports the near set as 40 chunks, 344 nodes, 58
  `MeshInstance3D` and 199 `MultiMesh` at 6639 instances, so far chunks are
  already batched and a distance LOD was deliberately not shipped (`82d36216`).
- No engine window was opened anywhere in this round; nothing here is a claim
  about how any of it looks.

## 2026-12-03 - promoted to `main` (#248, #256)

- **The map has a producer for every surface.** The spinnable globe map and
  waypoints read the same producers the world does.
- **The respawn seat is the body's own snap (#265)** - and the check that
  guards it reads the same law.
- **Horde wave spawns seat on the world's surface, not a flat XZ ring (#266).**
- **The sky law reaches the globe (#263).**
- **The loader and the declaration cannot drift (#260, #261).**
- **One veil: the modal is the screen (#259).**
- **The six touch HUD verbs are icons, not abbreviations (#237).**
- **The playthrough driver is four area slices (#236)**, not one 107 s run.
- **The UI gap scanner rejects any spacing literal (#234)**; the rung ladder is
  the only gap.
- `test_full_boot_live` no longer races wall clock against game time.

## 2026-12-02 - promoted to `main` in several rounds (#200-#243)

### World

- **Rivers converted from the terrain's own hydrology**, swimmable and drawn
  (#173); the visible water is the water you can swim (`f3d60d9f`); the Haven
  runs from the range, past the village, to the sea (`8a84a149`).
- **The road table (#172)** - cobblestone to the capitol, dirt to the
  mountains - plus **a cartway bridges a channel instead of filling it**
  (`401916d6`).
- **No surface interpenetrates**: wade, water and river laws agree (#208).
- **Macro variation on the terrain skin**, so the 6 m repeat stops reading as a
  grid (`63ac2e80`); sky signs scale to the planet and follow the player
  (`3b4a838c`).
- **Props seat on the DRAWN surface** (`8a5f4329`) - the renderer pushes the
  lift it draws at, and the prop layer adds it, so nothing floats or sinks.
- **One heading law for the globe**, with a pin that keeps it (#231).

### Combat

- **Skill cooldowns tick**; before, a cooldown skill was castable once
  (`5d59f662`).
- Blinks and target-less swings follow the body's facing on the globe
  (`9856a460`).
- A freed body is not a target (#211).

### Performance

- Game runtime, combat log, site route-splitting and R2 304s (#206);
  the prop-chunk centre cache is keyed by int, not a formatted string
  (`fbea0836`); a grass carpet is replaced in place instead of stacked
  (`ddc1ba09`).

### UI and accessibility

- The wider surfaces are named, and the report dialog a palette typo had
  emptied works again (#213).

### Tooling

- **The default test set is split into named sets**, so a bare run is 23 s
  instead of a full sweep (#215).
- **The full sweep fans out over four runners**; pull requests stay one job
  (#218).
- The in-page agent lane (#201, #214), the spinnable map (#210) and the zone's
  authored respawn delay (#233) all landed in this window, on top of a
  repo-wide bug sweep across economy, persistence, combat, networking, HUD and
  the website (#207).

---

Earlier history (2026-11 and before) is in
[`labs/AGENTS_LOG.md`](./labs/AGENTS_LOG.md); `git log` remains the durable
record. The repo's own readiness audit is
[`labs/OSS-AUDIT.md`](./labs/OSS-AUDIT.md).
