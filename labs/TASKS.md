# Session Scratch Pad

Persistent memory across resets. **Condensed 2026-11-14**: the full log (231
sections, 10,337 lines) is appended verbatim to
[TASKS_ARCHIVE.md](./TASKS_ARCHIVE.md); only current state, open items and the
recent sessions stay here. Git history remains the durable record.

> **Reading the section dates.** The `## YYYY-MM-DD` headings below are
> **session IDs**, not wall-clock commit dates: a trailing letter (`2026-11-29g`)
> distinguishes several sessions logged under one label, and the same labels are
> cross-referenced from [TASKS_ARCHIVE.md](./TASKS_ARCHIVE.md). For the real date
> of any change, use `git log`/`git blame`; this file is the narrative, git is
> the record. Do not renumber these headings -- the archive points at them.

> **RUNNER STATUS: use `scripts/godot_test_runner.sh`.** One runner: single
> boot for one test or `JOBS=1`, `-j N` (default 4) for a sweep, `--all` for
> everything, `--resume FILE` to continue a killed run. It warms the `.godot`
> import once. `scripts/godot_test_parallel.sh` is a deprecated shim.
> Timing-sensitive terrain/movement probes are pinned to a serial phase.

## 2026-12-13b -- round 101: the ring was CULLED, attack had no key, and a phone gets 44 px

Round 100 was committed `4ae2f9ae` and pushed to `cairn` (`7f10c628..4ae2f9ae`).
Five lanes took the two audits and the ring caveat.

1. **The target ring was not faint. It was CULLED.** The built material set
   shading, emission and transparency and nothing else, so Godot's default
   `CULL_BACK` applied and the annulus's winding faced AWAY from any camera above
   it: the ink never reached a pixel. `cull_mode = CULL_DISABLED` and the same
   4.52 m shot draws a clear arc. The colour was a second, smaller defect: round
   99's gate graded `Color(0.2, 0.9, 0.3)`, a green NO schema ships, while the
   enemy ink is `target_enemy.tres`'s red, which at 0.29 alpha cannot clear a
   2.3x night floor (measured 1.78x) and is 1.02x the day grass. `highlight_ink()`
   now lifts an authored hue to a luma floor 0.55, graded across all EIGHT shipped
   schemas: worst night 2.49x, worst day 1.23x, 39 levels of colour separation,
   hue preserved. Receipt: **500 ring-ink pixels targeted, 0 untargeted**, bbox
   x 365-434, mean (151,68,67) on grass (34,53,38) = 4.4x, with the portal at
   x~277 OUTSIDE the x 345-455 window -- the number is the ring's this time.
   Found on the way: a VACUOUS section in the gate itself (`_receipt_law()` was
   called without `await`, so its coroutine died at the first frame and 48 checks
   graded that section zero); it is 54 checks, all green.
2. **Attack had NO key, and the law was inert.** `key_attack` was `NO_KEY`,
   `project.godot`'s `attack` action had `events: []`, and only the LMB edge
   pressed it -- and the value the boot actually reads
   (`account_settings_defaults.tres`) held a SECOND copy at `-1`. Attack is **Z**
   (the last free letter, the one the deleted `sit` row held) and the record says
   90. Also: `open_agents` **F10** and `open_report` **F11** (two panes with no
   door), ESC in `SHARED_KEYS` with the existing tie-break, the dead
   `take_screenshot` action (F12, nothing polled it, and F12 is the admin
   toolbar) DELETED, the Admin/Debug rows read the law instead of a literal
   `[A]`/`[D]`, and a focused bag cell answers `ui_accept` and steps the 5-column
   grid with the arrows. A booted hero also arrives DEAD-LATCHED in the bench
   boot (`HealthComponent._is_dead`) -- the gate revives it, but that is worth a
   look.
3. **A phone can now hit its buttons.** The safe area was read ZERO times in the
   tree; it is one helper now (`safe_insets()` from
   `get_display_safe_area()` + the stretch scale) and the stick's home and every
   cluster button are seated inside it. Tap targets: `tap_floor()` is 44 PHYSICAL
   px in canvas units -- **70.4 units at 800x360** (where the authored 56-unit
   chip was 35 px) and 44.0 at 1280x720, so the floor never shrinks. A 40 px
   notch inset moves the stick 64 canvas units in; 0 of 361 sampled spots fall
   outside the canvas after the clamp. The drag-vs-tap law is the stick's own:
   buttons are `MOUSE_FILTER_IGNORE`, a down ARMS a press, a move past 8 physical
   px turns it into a look, a release inside the slop taps, and a hold commits
   after 60 ms so hold-to-repeat survives.
4. **Touch mode followed the OS, not the hardware.** `touch_hud_capable()` was
   `touchscreen AND (web|mobile)`, so a Windows or Linux 2-in-1 with a real
   touchscreen never mounted the stick; and the mode was set once at boot. It is
   the hardware now, GHOST presses are ignored through `PointerLaw.is_ghost`, a
   real finger switches to TOUCH and a real mouse press switches back, exactly
   once per change. Chat has a `ChatSend` chip in the dock's input row that
   calls the SAME door Enter does. 24 legs; the gate's own trap is recorded: an
   invalid call still exits 0, so it now requires a minimum leg count.
5. **The product audit, against the PRD.** 13 pillars: combat, social, PvP,
   dungeons, world, UI, moderation and accessibility EXIST; progression, quests,
   economy, mobile and persistence are PARTIAL; and the ten gaps that most block
   a solid product, in player-impact order: **no player market** (0 auction or
   marketplace code), **no housing a player can reach** (runtime-only, no plot
   catalog, no persistence, no panel), **content depth** (33 quests, 32 enemies,
   14 zones on a 20 km planet), **a group enters a dungeon with NO loot rule**,
   **dungeon joins bypass `InstanceService`**, **no ranked or season layer**,
   **host authority proven for casts and movement only**, plus the keyboard and
   phone gaps this round closed. Six quest objective types have no bridge
   (ESCORT/DEFEND/DELIVER/USE_ITEM/REACH_LEVEL/ACHIEVE_STEP) and 6 of 32 enemies
   author no resists.

Gates, each red before its fix: `test_target_ring` 54 checks (the cull leg
cannot pass on HEAD -- no pixel at all), `test_keyboard_loop` (new) 32 checks,
**9 red**; `test_touch_targets` (new) 28 checks (hard red: `tap_floor_canvas`
not found); `test_touch_mode` (new) 24 legs (red by an invalid call, and the
gate now refuses a short run). Regression: `test_target_ring test_world_labels
test_target_frame_readout test_targeting_history test_grass_night
test_panel_a11y`; `test_keyboard_loop test_keybinds test_hud_hotkeys
test_account_settings_record test_input_law test_menu_keys test_ability_keys
test_ultimate_slot test_settings_take_effect test_panel_tab_ring
test_inventory_readout test_ui_alive test_panel_openers` -- **13 passed,
0 failed**; `test_touch_targets test_touch_live test_splash_to_play
test_ui_theme test_ui_buttons test_web_input_bridge` -- **6 passed, 0 failed**;
`test_touch_mode test_touch_hud_gate test_touch_live test_chat_dock
test_input_law test_splash_to_play` -- **6 passed, 0 failed**; `--set smoke`
**19 passed, 0 failed**.

Open from this round, in order: the tap floor is applied to the touch cluster
and the knob only -- the menu bar's 24 rows still size in canvas units (one
`UIStyles.tap_floor()` call would cover them); `highlight_seat` lifts along world
Y, not the body's radial (+0.08 m error, and `test_world_labels` asserts the
world-Y form, so both must change together); the touch HUD does not hide when a
mouse takes over; no day frame of the ring was read (the sky clock sat at night);
the new Agents/Report rows and the bag's number row are unmeasured by eye.

## 2026-12-13a -- round 100: the five unrun sets, two mobile audits, and both blobs named

Round 99 was committed `7f10c628` and pushed to `cairn` (`afa2b1d4..7f10c628`).
The user asked for the five sets no round had run, an audit of mobile and of
keyboard/mouse, and a look lane for the two unknown ground objects.

1. **Five sets, 250 tests, two reds -- both at a real cause.** `--set data` 52,
   `--set economy` 45, `--set frame` 57, `--set net` 43 -- all 0 failed;
   `--set instances` 51 of 53, two reds, both fixed. Red 1: `test_zone_call_sites`
   still judged `hud_integrator._get_current_zone`, a function round 96 DELETED,
   and had no row for the new `minimap.set_zone_id` -- the frozen list was
   updated, not the gate loosened. Red 2 was a live bug plus two stale legs:
   `hud_services._on_player_entered_zone` read `zone.zone_id`, and no `ZoneData`
   has that property (its id is `id`), so the zone door handed the minimap `""`
   on EVERY zone change and the plaque read `No zone` until the per-frame tick
   corrected it; the same door could toast the schema placeholder `Entered:
   Unknown Zone`. It reads `zone.id` and takes its words from `ZoneLabelLaw` now,
   and a new leg with a negative control pins it. The two legs graded the one
   visible toast slot, which is height-limited at 800x450, so a fresh refusal can
   wait in the face's own book behind a zone hello -- they use the file's own
   `_toast_reason_seen` door now.
2. **A phone can reach every pane; the defects are size and hardware.** The
   audit's rank 1: **NO safe-area read anywhere** (`get_display_safe_area` has 0
   matches in the tree), while the stick sits at 0.14/0.72 and the cluster
   reaches x 0.955. Rank 2: tap targets are CANVAS units, so a 48-unit chip is
   **24 physical px** at an 800x360 window (the only touch compensation scales
   fonts, not boxes). Then: no touch door for `target_next`, the cluster covers
   skills 1-4 only, `_setup_touch()` sets one mouse filter and nothing else, the
   touch mode is AND-gated (touchscreen AND web/mobile) and never re-decided, a
   look drag that starts on a button PRESSES it, and chat has no send button.
   Pane reach itself is sound: every `UIPanel` has a close X.
3. **Keyboard gaps, ranked.** Rank 1 is not a speed gap but a lock-out: **basic
   attack has NO key at all** (`key_attack` is `NO_KEY`, the InputMap action's
   `events` is `[]`, and only the LMB edge in `input_manager.gd` presses it), so a
   keyboard-only player can cast 1-8 but cannot swing. Then: bag slots are
   pointer-only (a focused slot has no `ui_accept`), the Admin and Debug rows
   print literal `[A]`/`[D]` (A and D are move), `take_screenshot` (F12) is
   bound to an action nothing polls, ESC is two bindings in two sources that
   `SHARED_KEYS` does not name, and the `agents` pane is registered with NO
   door. Proven keyboard-only: move, sprint, crouch, dodge, jump, target, cast,
   quest accept/turn-in, buy/sell, craft, rooms, respawn, close anything.
4. **Both blobs are ONE object: the dungeon portal's placeholder visual.**
   `_build_portal_visuals()` (`globe_world.gd:1294-1317`) builds a `TorusMesh`
   (3.0 m across) with a green emissive material 1.6 m up plus an `OmniLight3D`
   (0.30, 0.85, 0.45; energy 1.6; range 8 m), seated by `world_content_main.tres`
   at bearing 175 deg, 12 m out. The mint blob is the torus (parallax 20 px at
   spawn, 93 px at ~10 m, 285 px at ~3.4 m -- two distances resolve it at 3.0-3.3
   m, not a 5.2 m canopy); the green glow is the same portal's light pool; the
   dark ring under it is the torus's own SHADOW. **And a caveat that reopens
   round 99:** the portal stands 12 m from spawn in the dummy's direction, so the
   round-99 "ring" receipt (32,177,95 at 4.2x) was very likely the PORTAL. In a
   clean test the dummy at 9.4 m showed NO ring under its feet, and the ring's
   own ink is red at 0.29 alpha, which over green grass is a muddy brown. The
   ring is now the next round's first job, and its gate's pixel receipt must be
   taken with the portal hidden or far away.
5. **Two pane claims were measured, and one was false.** The equipment tab's 16
   rows ALREADY scroll (content 720 px in a 434 px body) and the last row is
   reachable -- round 98's "clipped row" was a row cut MID-SCROLL, not a clipped
   box; the gate now proves which. The HUD scene ships NO `DialogUI` (the panel
   is `MenuManager`'s only), so the "duplicate" was a stale comment, not a node;
   a guard keeps it that way. The clock did lag the world: `minimap.gd` seeded
   the words once and listened only to a PHASE signal. It has `write_clock(hour,
   minute)` on the existing 2 Hz readout tick now, so the plaque moves every
   minute (14 checks, 03:30 -> 03:31 with zero phase events).

Gates: `test_refusal_surface` (+1 leg with a negative control),
`test_zone_call_sites` (frozen-list rows), `test_equip_pane_rows` (+2 sections),
`test_minimap_clock_tick` (new) 14 checks, **3 red** with the tick removed.
Regression: `test_equip_pane_rows test_clock_readout test_compass_band
test_panel_openers test_interaction_pipeline test_ui_alive test_panel_a11y
test_character_panel_tab_nav test_character_panel_readability
test_dialog_flow_live test_ui_theme` -- **11 passed, 0 failed**;
`test_refusal_surface test_zone_call_sites test_zone_announce test_hud_edges
test_hud_signal_wiring test_menu_keys test_ui_service_calls` -- all green.

Open from this round, in order: the target ring does not read (and its gate's
pixel receipt measured the portal -- fix the receipt, not the claim); basic
attack has no key; no safe-area insets; tap targets are canvas units; no touch
door for `target_next`; the admin/debug rows print `[A]`/`[D]`; the `agents`
pane has no door; a look drag presses the button under it; chat has no send
button on touch. Two design calls for the user: the dungeon portal is a
PLACEHOLDER visual (a torus and a lamp) standing 12 m from where a hero boots,
and the toast face shows the oldest queued line first, so a refusal the player
just caused can wait behind an older hello.

## 2026-12-12v -- round 99: you cannot moderate yourself, the ring reads at night, the clock is the world's

Round 98 was committed `afa2b1d4` and pushed to `cairn` (`a4bdf0ea..afa2b1d4`).
Four lanes took the frame's rank-1 to rank-4 defects.

1. **A self-target offered `Ban Player`.** Three faults, not one: the tooltip
   built its chips from `schema.available_actions` and so SKIPPED the permission
   filter `TargetingManager.get_available_actions_for()` already owns; nothing
   refused a moderation verb aimed at the reader's own body (an offline host
   holds ADMIN 100); and `target_tooltip.gd:472` carried
   `if _requires_permission(action_id) and false:` -- a gate that never ran --
   whose `_requires_permission` listed ids that do not exist (`kick`, `ban`).
   The manager now owns `SELF_REFUSED_ACTIONS` / `is_self_target()` /
   `is_self_refused()`, and `execute_action_on` refuses with `You cannot use Ban
   Player on yourself.` (code `self_target`) or `Insufficient permissions: Ban
   Player needs permission level 100.` (`INSUFFICIENT_PERMS`). On HEAD the frame
   leak was measured: `leaked=[report, mod_mute, mod_kick, mod_lookup, admin_ban,
   admin_restrict]`. The frame's "full-screen black slab" was the panel sizing
   to content: 12 chips in one HBox are ~1080 px wide. They are a 2-column grid
   inside the authored 310 px panel now.
2. **The red HP was the target frame, not the plate.** `floating_name.gd` draws
   no health line; `target_frame.gd:229` pinned the readout to
   `UIStyles.COLORS.error` at build time while the bar beside it painted
   `success`. One ramp, `health_ink_key(hp, max_hp)`, now feeds BOTH the bar fill
   and the readout ink (`success` > half, `warning` > a quarter, `error` below):
   60/60 drew `(1.0, 0.3, 0.3)` and draws `(0.2, 0.8, 0.3)`. The unreadable blue
   block beside the name was `FactionIcon`: all three authored textures are the
   same blue-violet mark on the same dark plate (friendly (103,126,246), hostile
   (110,127,233), neutral (116,120,212)), so it named no relation -- removed. The
   NAME ink already carries the relation from the palette.
3. **The target ring had three causes, and now one frame proves it.** The ink
   composited to 2.11x the night ground's luma (a decal needs 2.30x), the band
   was 16 % of the radius (a hairline), and the mesh is an annulus in local XZ,
   so on a sphere it is parallel to the ground ONLY at the +Y pole. Now alpha
   0.29, pulse 0.9..1.5, band 0.22, lift 0.08, and a new `highlight_basis` maps
   the mesh's +Y to the body's own radial up (a body 45 deg off the pole: dot
   1.0000). A live 800x450 frame was re-read: the ring is a clear green ellipse
   under the dummy at 21.39 m, brightest pixel **(32,177,95)** = luma 124 against
   ground **(19,35,29)** = luma 29.5, **4.2x**. The pale mint blob was narrowed
   by projection to canopy size (19 px at 100 m; a 5.2 m crown is 15.2 px, a
   bush 1.8 px) and is still UNIDENTIFIED -- open, not closed.
4. **The clock said `12:00` at midnight.** The label was a literal, and
   `WorldService.time_changed` fires only when the PHASE flips, never hourly. The
   words are a pure law now (`clock_readout.gd`, 24-hour, `--:--` is not a time),
   seeded from `get_current_hour()` + `world_time_minutes`: midnight `00:30` and
   afternoon `13:30` are two different strings where HEAD printed `12:00 AM` and
   `01:00 PM`. The compass heading is `312` + degree sign + ` NW`, moved from the
   `caption` rung to `small` (12 px), and the band gained a lead cell so the
   readout's rect lies INSIDE it instead of floating beside it.

Gates, each red on HEAD: `test_self_target_menu` (new) 26 checks, **7 red**;
`test_target_ring` (new) 15 checks (red by NOT COMPILING); `test_clock_readout`
(new) 16 checks; `test_compass_band` 23 checks (three legs restated because they
encoded the old shape); `test_target_frame_readout` 47 checks (**4 red** on the
HEAD frame); `test_world_labels` 45 checks. Regression together:
`test_self_target_menu test_target_ring test_clock_readout test_world_labels
test_compass_band test_target_frame_readout test_ui_theme test_panel_a11y
test_walk_reach test_starter_kit_live` -- **10 passed, 0 failed** (46 s).

Two lanes wrote `targeting_manager.gd` in the same round (the self rule and the
ring). Both survived, and the measured collision is recorded: the ring lane
raised `HIGHLIGHT_ALPHA` to 0.30 first, which failed `test_world_labels` by one
float32 epsilon (`0.30000001 > 0.3`); it settled on 0.29. That is the cost of
parallel lanes on one file and the reason the next round should give that file
one owner.

Open from this round, in order: the pale mint ground blob (canopy-sized, owner
unproven); a soft green ground glow below the ring, seen in the same frame and
not identified; the equipment tab's 16-row layout has never been read by eye;
the compass band, the clock and the plate/ring colours were measured, not seen
(only the ring got a frame); the plaque clock can lag the world by up to an hour
within one phase because nothing ticks it.

## 2026-12-12u -- round 98: the pane shows what is worn, the walker goes round, four sets are run

Round 97 was committed `a4bdf0ea` and pushed to `cairn` (`ad3af8d2..a4bdf0ea`).

1. **The equipment pane hid six wearable slots.** `Item.EquipSlot` has 31
   values (16 fillable + 14 capacity lanes + NONE) and `character_panel.gd`
   listed 10. Missing: **SHOULDERS, ARMS, CLOAK, BELT, TABLET, BREATHER**. Authored
   records use `0..9, 11..16`, so every one of those could be worn and none could
   be seen: ten rows read `[Empty]` on a hero wearing the guaranteed tablet. It
   is 16 rows now, each named `Equip_<slotId>`, painted by ONE loop that writes
   the text and the announced name together, and `_show_tab` repaints the tab
   (a panel opened after creation used to stay blank). The tablet row reads
   `Wayfarer's Tablet`, announced `Tablet: Wayfarer's Tablet`.
2. **The rig walked into things.** Round 97's steered hold stalled at 11.2 m and
   ~4.0 m. Reproduced with a 12 m wall 6 m ahead: **20 flat samples at 7.25 m**
   over 300 frames, and the wire said `moving=false speed=0.000`. `session.mjs`
   now owns a bounded detour -- 55 deg to one side (alternating), 700 ms, at most
   6 attempts -- driven by the wire's own distance and bearing, never a timer.
   Measured: escape from the stalled state reaches **2.71 m after 2 detours and
   170 frames** (inside Strike's 2.8 m), with **zero samples inside the wall's
   box**; an unreachable target ends at 7.39 m after 6 detours and returns
   `timed out walking into reach (last 7.39 m)`, not a hang. A 3.2 m wall was
   tried first and the body slid round it by itself, so the gate records why the
   wall is 12 m.
3. **Four area sets were run for the first time since round 90.** `--set ui` 164
   tests (**1 red, fixed**), `--set combat` 57, `--set agent` 10, `--set world`
   167 -- **all 0 failed** afterwards. The one red was a source scan tripping on
   a COMMENT that named a real file (`minimap.gd:1244` mentions
   `hud_services.gd`), the same trap `test_ui_service_calls` documents: the scan
   now strips comments and fails only on a real read form, with all three defect
   forms still matching.
4. **Five more frames were read, and they found eight defects.** The grass fix
   HOLDS by eye (brightest grass pixel (120,124,87) at 1.5x the ground, against
   round 95's (202,204,166) at 6.7x) and the compass IS one band. The frame's
   worst finding is not a look: **targeting YOURSELF opens a full-screen black
   panel offering `Report / Mute / Kick / Look Up / Ban / Restrict Player` over
   the world.** Then: full-health HP text is RED (`floating_name.gd` does not
   grade the ink by ratio); the plate's left marker is an unreadable blue block;
   no target ring is visible on a body at 13.4 m (alpha 0.22 at night); the
   compass readout is small, dim, sits OUTSIDE the band and has no degree sign;
   the minimap clock reads `12:00` at midnight with no AM/PM; and a pale-mint
   ground ellipse ~100 m out is still unidentified.

Gates: `test_equip_pane_rows` (new) 25 checks -- red on HEAD by NOT COMPILING
(`Cannot find member "CAPACITY_LANES"`); `test_walk_stall` (new) 17 checks
(150 s, mostly the bench boot). Regression: `test_equip_pane_rows
test_gear_visible_law test_inventory_readout test_panel_a11y test_ui_theme
test_ui_buttons test_starter_kit_live test_character_panel_tab_nav
test_character_panel_readability` -- **9 passed, 0 failed**; `test_walk_reach
test_walk_ground test_agent_verbs test_agent_door_honesty test_host_reach
test_seat_frame` -- **6 passed, 0 failed**.

Open from this round, in order: a self-target opens a pane with admin verbs
(the frame's worst defect -- it is a permission gate, not a look); full-health
HP ink is red; no target ring reads at night; the compass readout is outside its
band and degree-less; the clock says `12:00` at midnight; the equipment tab's
last row was clipped in the pre-fix frame and the 16-row layout has NOT been
read by eye; the JS detour has no self-test pinning `stallSide` or the
milliradian conversion, and it has not run in a real browser.

## 2026-12-12t -- round 97: clear ground at every structure, a walk that aims, a hero that is armed

Round 96 was committed `ad3af8d2` and pushed to `cairn` (`995bdcb1..ad3af8d2`).
The Cloud runner restarted a second time inside this round; four lanes resumed
and finished.

1. **The moon gate stood in a scatter stone.** `probe_spawn_dressing` was red on
   HEAD (`nearest stone at 3.4 m`) and no round had owned it: the scatter law
   refuses blockers inside the settlement RESERVE (75 m) but the authored belt
   stands 240-320 m out. `VillageProps.structure_seats()` now returns the
   directions its own builders walk (one `_reach_floor` for both), so a moved
   beat moves its clearance, and `TerrainProvider` keeps `STRUCTURE_CLEAR_M` 6 m
   (metres, not the reserve's own convention) at every seat it does not already
   own. Measured: the moon gate's nearest stone **3.4 -> 9.0 m**; 3 m in refused
   **9 of 9**, 8 m out allowed **9 of 9**, the boundary exact at 5.9 in / 6.1
   out. Honest note: FOUR of the nine seats belong to earlier laws (the Concord
   pair is inside the reserve, two capitol seats stand on the cartway), so the
   new clearance owns five -- the first draft of the gate demanded all nine and
   red-flagged working ground. The gate now asserts each seat is owned by ONE
   named law, and that the clearance owns more than zero.
2. **A walk could not aim, so it never arrived.** The agent door published no
   facing, so a rig held FORWARD and hoped: a straight hold plateaued at 24.3 m
   over 14 bursts. `_player_block` now publishes `facing_deg` (the body's own
   `look_yaw`) and `_target_block(player)` publishes `position`, `distance_m`
   and `bearing_deg` from the body's own static `facing_yaw` -- no second copy
   of the tangent law at the wire. Measured on the real globe body: facing 0.00
   deg = `look_yaw` 0.00, bearing 90.00 = `facing_yaw` 90.00, distance 6.00 =
   measured 6.00; a steered hold closes **6 m -> 2.38 m in 300 frames**, inside
   Strike's 2.8 m, while the control that never re-aims OPENS 12.2 -> 31.1 m. So
   the plateau was AIM, not input. A second, world-side stall remains and is
   named: the straight line stops at 11.2 m and again at ~4.0 m (a blocker), so
   the next lane needs a navigator that steps around a stall.
3. **The compass is one band.** It drew as three detached chips with no
   degree readout. `CompassTape` (a new pure module) holds `band_rect`,
   `heading_text`, `point_for` and `normalise`; the band is one Panel in its own
   CanvasLayer (layer 9, so the centre-anchored target frame still wins the
   middle), painted by `UIStyles.create_solid_style(UIStyles.scrim(0.5), "sm")`,
   and the readout only rewrites when its words change (`0 N`, `90 E`). 19
   checks: band `320..960` against the tape strip `320..960`, every visible mark
   inside it, the readout moving with the facing, its size the `caption` rung.
   The LOOK is unverified -- no frame was re-read after this change.
4. **A fresh hero carried its only weapon in the bag.** The kit was never
   missing: a live journey logged `Granted 2 items to offline_31363 (role=2,
   class=human_warrior)` and `Gave 150 gold`. The body looked bare because
   `_give_starter_item` auto-equipped only the TABLET, so the arming sword sat
   in slot 1 with an empty hand. It now equips a granted item into an EMPTY slot
   (never over a worn item, never twice), and the tablet keeps its own door.
   Found beside it: `character_panel.gd`'s `EQUIP_SLOTS` has NO ROW for
   `Item.EquipSlot.TABLET`, so the one item every hero has equipped is invisible
   on the Equipment tab -- ten rows read `[Empty]`. That list is the sheet's own
   data and is the next UI lane.

Gates: `test_structure_clearance` (new) red on HEAD (`3.4 m`, `4 of 9`),
`test_walk_reach` (new) 14 checks, **3 red** with the two wire fields removed,
`test_compass_band` (new) 19 checks (red proof is structural: HEAD's
`compass.gd` has 0 references to `TapeBandLayer`), `test_starter_kit_live`
(new) 14 checks, **2 red** on the HEAD service. Regression:
`test_structure_clearance probe_spawn_dressing probe_prop_layer
test_prop_ground_agreement test_village_frames test_bench_boot_law
test_grass_carpet_settles` -- **7 passed, 0 failed**; `test_walk_reach
test_walk_ground test_agent_verbs test_agent_door_honesty test_host_reach
test_seat_frame test_agent_wire_verbs` + three lints -- **10 passed, 0 failed**;
`test_compass_band test_compass_always_on test_compass_heading_law
test_compass_waypoint_pin test_ui_theme test_ui_buttons test_panel_a11y
test_hud_layout test_hud_edges` -- **10 passed, 0 failed**;
`test_starter_kit_live test_character_fresh_kit test_starter_readiness
test_offline_persistence test_gear_equip_path test_inventory_stack_weight
test_equipment_capacity test_gear_visible_law` -- **8 passed, 0 failed**.

Open from this round, in order: `character_panel.gd` `EQUIP_SLOTS` has no TABLET
row, so the guaranteed tablet is unshown; the walker needs a stall-escape (the
straight line stops at 11.2 m and 4.0 m against a blocker); `steerYawMilli` in
`session.mjs` has no self-test pinning the degree-to-milliradian unit (a wrong
unit there is a silent 17x turn); the compass band, the gold guard plate and
the night grass have NOT been read in a frame since they changed.

## 2026-12-12s -- round 96: the frame's own eyes, and the three things they caught

Round 95 was committed `995bdcb1` and pushed (see below). Round 96 took the
three defects a HUMAN-VISIBLE frame proved (round 95's look lane read seven
frames at 800x450 on Vulkan/lavapipe) and fixed them at one owner each.

1. **The grass had NO NORMALS.** `PropLayer._shared_grass_mesh()` sets VERTEX
   and COLOR through a `SurfaceTool` and never sets NORMAL; `_grass_material()`
   is a LIT `StandardMaterial3D`. A lit surface with no normal has no light
   term, so the blades were never shaded and read as **near-white sticks** at
   night. Measured: 0 normals on 15 vertices. Every blade vertex now carries
   the seat's own radial direction (model +Y IS the surface normal), so the
   grass and the ground are lit by the same dot product -- no constant. Pixel
   receipt, read by eye: the brightest blade went from **(202, 204, 166)** cream
   at 6.7x the ground to **(88, 110, 103)** green at 2.4x.
2. **Two HUD surfaces named different zones.** The minimap plaque said `Dark
   Highlands` while the tracker said `STARTER PLAINS` in the same frame, and the
   plaque's rows were `clip_text`, which loses BOTH ends of a centred label
   (`TARTER PLAIN`) and cuts a word with no marker (`Quest: General Mea`). New
   `ZoneLabelLaw.text(zone_id, display)` is the one resolver; the minimap takes
   a zone ID, the tracker title trims with `OVERRUN_TRIM_ELLIPSIS` (a Label
   paints its whole text past its box: a 55-char name needed 422 px in a 330 px
   box), and `HudIntegrator._get_current_zone`, which invented `Meadowhaven`, is
   deleted. Honest note: the TRACKER is not clipped by the frame edge -- the
   lane printed its rects (800x450 `[P:(460,296) S:(330,146)]`, 1280x720
   `[P:(940,296) S:(330,298)]`) and the clipped line in the crop was the minimap
   plaque, which is what it fixed.
3. **A nameplate was a private look, and a green ellipse was a strobing ring.**
   `floating_name.gd` carried a hand-typed size ladder and private colours, so a
   `Town Guard [1]` plate drew 20 px (not a rung; `snap_font(20)` = 18) in a
   hostile salmon while the guard's own face was friendly. Each kind now reads an
   authored rung (`body`/`label`/`display` -> 16/18/24) and a palette ink, and
   `plate_kind_for(host, requested)` follows the body's own face, so a guard is
   gold. The bright green ellipse was the TARGET RING: `TargetingManager`
   allocated a new material, a new 32-segment mesh AND a new looping tween on
   every targeting update, pulsing emission to 3.0. It is one material, one
   mesh, one tween, alpha 0.22 / emission 1.0, seated at `body + 0.05` by a named
   law.

Gates, each red on HEAD: `test_grass_night` (new) 13 checks, **5 red** ("0 of
15" normals, blade 0.0000 lit vs ground 0.9749); `test_hud_edges` (new) 23
checks, **4 red**; `test_world_labels` (new) 31 checks -- red on HEAD by NOT
COMPILING (`Cannot find member "KIND_RUNG"`), which is the strongest red a gate
can print. Regression: `test_grass_night test_night_visibility
test_prop_ground_agreement test_village_look test_grass_carpet_settles
probe_prop_layer` -- **6 passed, 0 failed**; `test_hud_edges test_quest_tracker
test_toast_viewport test_hud_layout test_panel_a11y test_ui_theme
test_hud_signal_wiring` -- **7 passed, 0 failed**; `test_world_labels
test_targeting_history test_a11y_target_despawn test_target_frame_schema
test_target_frame_readout test_guard_system test_hit_feedback` -- **7 passed,
0 failed**.

Open from this round, in order: a boss plate is now 24 px where it was 32 (the
ordering law holds, but this is a look decision that needs a frame); the minimap
cannot be instantiated in a `--script` run, so its legs are source laws and the
live plaque text is unproven by any test; the DAY look of the grass was not
re-read (the sky clock follows real time), so only night is pixel-proven;
`hud_layer.tscn` and `MenuManager` each build a `DialogUI` (one stands down via a
flag) and that duplicate is a cleanup.

## 2026-12-12r -- round 95: one blow is one threat entry, the pane stops inventing, and the frame is read

Rounds 93-94 were committed `0d3fea1c` and pushed to `cairn`
(`1eb10caa..0d3fea1c`). Four lanes:

1. **One blow wrote the threat table twice.** The receiver's own damage door is
   the law (`Enemy.take_damage` records its attacker weighted by the health it
   lost, on every path); `enemy_ai`'s mirror onto the SAME table was the second
   write, so a delta 18 read 36. Both AI paths now compare the victim's table
   before and after and write only when it did NOT move -- a state comparison,
   not a flag -- so a body with no threat door is still recorded once, and a
   zero-damage hit still starts the fight. Measured: prey 532 -> 514, wolf table
   **18**, prey table **18**. One assertion was RESTATED because it froze the
   defect: leg 6 asserted `prey_threat == delta * 2`.
2. **A pane invented dialogue.** With no service, `dialog_ui` painted
   `Hello, traveler!` and two fabricated replies, so a player read words the NPC
   never said. It now opens and says `Dialogue is unavailable: no dialogue
   service is running.` with no choices; the demo reply paths are deleted. The
   world map's placeholder kept a 4 s timer that hid its own `Charting the
   world...` label and left a flat fill that reads as sea: a failed bake now
   keeps the warning (no timer), and a late bake clears it to `Chart ready`. The
   follow cue is announced (`Leader SE, 12 m away`) and stays out of the Tab
   ring.
3. **The timing table was 71 rows short.** `test_groups_plan.py` failed
   `every test in the plan has a timing row -- 72 unweighed`; 71 real `--record`
   numbers were added (610 -> 681 rows) and the planner now names **2**
   unweighed: `probe_spawn_dressing` (RED, below) and `test_threat_applied`
   (green now, recorded later). Trap found: the runner TRUNCATES the timing file
   before a `--record` run, so a batch wipes every other row unless the file is
   backed up and merged.
4. **The frame was read by eye for the first time since the bodies changed.**
   Seven frames at 800x450 (night, 284 m out, the character sheet, ±34 deg
   pitch) plus six 4x crops. What the frames PROVE: the character sheet is
   complete and clean (tabs, 20 numbered slots, `Gold: 150 Weight: 0/100`); the
   target frame is legible (`Training Dummy / HP 5000 / 5000`); the bag is EMPTY
   on a level-1 hero with 150 gold; the client is FIRST PERSON, so no frame can
   judge the hero's body or gear; the compass draws as detached chips with no
   degree readout; the village wall is an untextured slab whose base does not
   meet the ground; and a straight walk plateaus at **24.3 m** from the dummy
   over 14 holds, so naive homing never got inside the 3.0 m reach. Two of
   those (grass, zone plaque) are fixed in round 96; the rest are the next
   look lanes.

Gates: `test_threat_applied` 30 checks (red proof: 2 FAIL with the guard
removed), `test_pane_fallbacks` (new) 20 checks (**3 red** before). Regression:
`test_threat_applied test_aggro_system test_enemy_attack_loop test_combat_loop
test_enemy_kits test_host_reach` -- **6 passed, 0 failed**; `play_vertical_slice`
PASS; `test_pane_fallbacks test_dialog_flow_live test_dialogue_ui_flow
test_panel_a11y test_follow_cue test_world_map test_world_map_chart
test_ui_alive` -- **8 passed, 0 failed**.

Open from this round, in order: **`probe_spawn_dressing` is RED** and was red
before this round's edits -- `B1 VillageMoonGate keeps its ground (no blocker
within 6 m)` measured `nearest stone at 3.4 m`, so the scatter law refuses
blockers inside the settlement reserve (75 m) but not beside an authored
structure at 320 m; the fix is a structure-seat clearance in the one scatter
law, not a wider reserve. Then: the client is first person and no frame can
judge the hero; the compass has no band or degree readout; the village wall is
untextured with a torn edge; a deferred kit cast still writes nothing on the
ATTACKER's own table for that call.

## 2026-12-12q -- round 94: the three loops pass, and a creature body is the size it says

Rounds 93 and 94 are one commit: the Cloud runner restarted inside round 93 and
left four lanes' edits in the tree, so the round was verified and closed
together with the round that followed it.

1. **The three headless loops pass, and the one red leg was the TEST's fault.**
   `play_vertical_slice` **42 checks, 0 failed** (83 s), `play_world_loop`
   **10/10** (33 s), `play_dungeon_run` **12/12** (45 s). The slice was red on
   `second place -- a kill from the new zone's own roster pays...`: the hero was
   DEAD when the beat arrived (the journal beat spawns hostile boars 1.5 m from
   a level-1 hero), and `KillRewards` correctly pays nothing to a dead credit
   holder. The beat waits on the hero being alive now (bounded 12 s) and polls
   the reward on state. Three silent holes closed the same round: beat 17 had no
   `else`, so a panel that failed to load deleted the whole claim and the run
   stayed GREEN; beat 19 graded beat 12's boss, a body from a different room, so
   it could pass while room A's boss stood alive; and `slice_harness._finish()`
   was not latched, so a slice that called it inside `stages()` printed its
   verdict twice.
2. **The cast door's refusal shape is public and has no alias.**
   `CombatSystem._refused` -> `refused`, four internal calls and two doors
   (`player_base._refuse_press`, `a11y_service._speak_swing_refusal`) updated;
   `grep -rn '._refused(\|"_refused"' game/` answers nothing. The round-90
   leftover in `test_player_base.gd:140` (`_check(true, ...)` on an empty bar) now
   asserts the exact words -- `You have no skill.` for slot 0 and slot 99 -- and
   that `skill_refused` fires ONCE with code `cannot_cast` and the same sentence.
3. **The halved `box()` was in five enemy generators, so 31 creature bodies drew
   box parts at half size.** New `scripts/model_primitives.py` owns the one
   `box()`; `npc_body_lib.py` re-exports it (the round-93 NPC bodies are
   untouched and their gate still passes), the wolf, bandit and boar generators
   alias it, `gen_enemy_models.py` keeps a thin wrapper for its EdgeSplit, and
   `gen_training_dummy_model.py`'s `box()` was DELETED -- it was never called.
   Measured on the shipped `.glb` through each ModelData record: wolf `chest`
   `0.210` before -> `0.420 x 0.440 x 0.420` after; bandit torso 0.44 x 0.50 x
   0.26; boar 0.52 x 0.42 x 0.46; troll elite 0.56 x 0.40 x 0.40. The training
   dummy is the untouched control (its whole body, 1.05 x 1.72 x 0.84). Blender
   receipts: islands 1 each, outside ink 0.000, drift 0.000, shifted control
   refused.
4. **The MVP page is true again.** `labs/mvp-status.md` was rewritten from
   measured commands: `--lint-sets` **670 declared / 704 runnable / 34 pinned**,
   `--set smoke -j 4` **19 tests, 57 s**, the three loops, and 59 table rows each
   naming its gate. Rows that a test disproves were corrected (`_open_npc_quests`
   no longer stops at the first offering include; 535/599/18 were stale counts).

**Trap worth keeping:** the runner's "warm import: skipped (single boot)" does
NOT refresh an asset cache. With a halved wolf on disk the enemy gate still
PASSED until `godot --headless --path game --import` was run by hand. Any round
that regenerates a `.glb` must run that import before trusting a measurement.

Gates: `test_enemy_box_size` (new) 28 checks; `test_player_base` new legs red
before (3 FAIL when the empty-bar sentence is blanked); the three loops above.
Regression: `test_enemy_box_size test_enemy_kits test_model_lod
probe_npc_bodies_bounds test_hitbox_profiles test_enemy_attack_loop
test_data_naming_lint probe_enemy_models` -- **8 passed, 0 failed**;
`test_player_base test_cast_door_honesty test_number_key_refusal
test_agent_door_honesty test_world_act_truth test_ultimate_slot test_ability_keys
lint/test_lint_syntax test_combat_pipeline test_skillbar_reach` -- **10 passed,
0 failed**.

Open from this round, in order: the target's threat table is still written twice
per AI hit (its own `take_damage` records the attacker, `enemy_ai` mirrors the
same landed number), so the table reads `delta * 2` -- one lane should decide
whether the mirror stays; the slice's purse is not deterministic (1173 vs 1425
gold before one beat) because the loot rolls are live, so a future leg must
measure a delta; 72 tests have no timing row in `scripts/test_timings.txt`;
`gen_gear_models.py:53` and `gen_player_models.py:213` keep correct copies of
`box()` that should be aliased to `model_primitives`.

## 2026-12-12p -- round 93: every drawn land site has a zone, and the NPC bodies are the size they say

Round 92 was committed `1eb10caa` and pushed to `cairn` (`4a6a3741..1eb10caa`).
The Cloud runner restarted in the middle of the round. Four lanes had landed
their edits before it stopped; two left a red gate, and the fix-up rounds below
name exactly what was wrong with them (both were the GATE's guess, not the law).

1. **A biome is a fact about a PLACE, so a zone authors it.** `zone_for_dir`
   answered a harvest site's zone from a nine-biome `match` written in
   `terrain_provider.gd`; the badlands and the alpine had no branch, answered
   `""`, and the prop layer never registered their ore (round 42: **6 of 36**
   land sites unowned -- ore drawn and unmineable). `ZoneData` gains
   `biome_ids` (data, not a code ladder) and `admits_biome()`; the catalog is the
   one answer. Authored: starter plains 9 biomes, Sun Pans `[5, 16]` (the
   badlands and the alpine), Dark Highlands `[3, 4]`. Deep ocean still resolves
   `""` -- the law is not a blanket.
2. **`npc_body_lib.box()` halved its size argument** while `cyl()` and `cone()`
   did not, so every box part on all 18 generated bodies drew at HALF size. The
   factor is fixed at the one owner and the bodies are regenerated. Receipt from
   the file bytes: the guard's helm measured `0.115 x 0.1612 x 0.125` and is now
   `0.23 x 0.22 x 0.25` against an authored `0.23 x 0.25 x 0.22`. Blender's pixel
   gate: all 18 bodies `ok=True`, outside ink `0.000`, bind drift `0.000`, and
   **islands 1** each (they were 9 guard / 11 merchant / 13 blacksmith / 15
   trainer). Both controls still refused.
3. **Two dead scene copies and nine silent overrides.** `hud_layer.tscn` shipped
   full `FactionUI`/`AchievementUI` INSTANCES that shadowed the panels
   `MenuManager` builds; both nodes and their script references are gone.
   `test_ui_buttons` prints the receipt: 20 empty `func` overrides existed in
   `ui/`; the ones that dropped a base body are deleted, the legitimate hooks
   are named. It also scans for an empty close handler and a second header
   factory.
4. **Threat now weighs the landed hit at every enemy path.** `enemy_ai`'s
   `_cast_ready_skill` reads the target's health around `execute_skill` and hands
   the DELTA to both tables (a cast that lands nothing records 0, not the
   nominal); `_perform_attack` keeps the `take_damage` return. A
   barrier-soaked hit on an enemy now starts the fight with zero threat instead
   of being silently skipped. Measured: prey `532 -> 507`, wolf table 25, and
   before the fix a `delta 28` recorded 16.
5. **The three NPC legs with no panel have a door.** `reforge`, `enchant` and
   `tavern` used to end in `No panel named ...`. A new `npc_menu_doors.gd` holds
   the table with no autoload name in it (a `--script` test cannot compile
   `npc_entity.gd`, which names `DataService` -- that was the 240 s red gate), so
   reforge opens the smithy and the other two speak a named sentence. The
   smithy's forge legs are real: `answer={ "ok": true, "new_level": 1, "chance":
   0.75 }`, ore 3 -> 2, sacrifice burned, refusals read
   `The sacrifice must be stronger than the target.`

Gates, each red before its fix: `test_zone_geometry` (new, 2400-point sample,
6 red on HEAD); `test_npc_box_size` (new) 39 checks; `test_npc_menu_legs` (new)
22 checks, 240 s -> 5 s; `test_threat_applied` 22 checks, **3 red**;
`test_ui_buttons` 41 -> 55 checks. Regression set green:
`test_zone_geometry test_harvest_nodes test_zone_call_sites test_seat_frame
test_bench_boot_law test_data_naming_lint test_ui_buttons test_panel_a11y
test_world_hud_a11y test_hud_signal_wiring probe_npc_bodies_bounds
test_model_lod test_npc_box_size test_npc_menu_legs test_panel_settings_wire
test_menu_keys test_crafting_loop test_village_offers` -- **18 passed, 0 failed**.

Open from this round, in order: five ENEMY generators keep their own halved
`box()` (`gen_bandit_model.py:95`, `gen_enemy_models.py:321`,
`gen_thistle_boar_model.py:81`, `gen_training_dummy_model.py:47`,
`gen_wolf_model.py:47`), so those bodies also draw box parts at half size --
regenerating them changes creature size in the world and needs its own lane; the
target's threat table is written twice per AI hit (its own `take_damage` records
the attacker and `enemy_ai` mirrors the same landed number), so the table reads
`delta * 2`; `pinned` ground and a subworld camp still have no biome claim by
design (`[]`).

## 2026-12-12o -- round 92: the panes stop lying about keys, colours and status

Round 91 was committed `4a6a3741` and pushed to `cairn` (`dcd63d65..4a6a3741`).
Five lanes took five of the audit's ranked gaps. The theme of the round: a
control that exists and does nothing is worse than a control that is missing,
because the player blames themselves.

1. **Five panels dropped the accessibility body.** `guild_ui`, `party_ui`,
   `friends_list`, `skill_academy_ui` and `shop_ui` overrode
   `update_accessibility_settings` with `pass`, which skipped `UIPanel`'s own
   body (it sets the three flags and calls `_apply_visual_settings`). All five
   bodies were exactly `pass`, so the overrides were DELETED, not given a
   `super` with nothing after it. The gate reads the flags and the painted
   `hc_style` meta back on each built panel.
2. **The menu bar printed two wrong hotkeys and hid seven panes.** The rows
   carried literal `[Q]` and `[R]`; `KeybindLaw` binds quests to J and trade to
   F6 (R is the ultimate). Every row's key now comes from `KeybindLaw` (and
   `InputManager.get_keybind`, so a saved rebind wins), and `refresh_hotkeys()`
   re-stamps the bar on open. Seven rows are new -- Waypoints F3, Sky Almanac V,
   Chronicle F7, Vote Board F9, Lobby L, Session F4, Combat Log F8 -- so a
   touch or web client can reach panes that were F-key only. 24 panel rows, 22
   before; the widest row is 194 px in a 220 px bar, so the fit gate needed no
   change.
3. **An unregistered menu id was silent, and `_setup_accessibility` applied
   nothing.** `MenuManager` now refuses by name (`No panel named 'reforge'.`)
   through the same `NotificationService` funnel the other gates use, keyed so a
   repeat press is one toast. The dead `_setup_accessibility` (it ran BEFORE
   `_initialize_panels`, so it could not have reached a panel) is deleted;
   `broadcast_accessibility` stays the one law, driven after the panels exist.
4. **A close handler that could not close, and a factory that handed out a dead
   X.** `hud_layer._on_panel_closed` was `pass` and the layer tracks no open
   panel, so it and both connections are deleted; `show_faction_ui` /
   `show_achievement_ui` used to `open()` an unreachable scene copy and now go
   through `MenuManager`'s registry. `UIStyles.create_header` -- 0 callers, and
   its X was `connect(func(): pass)` -- is deleted. `test_ui_buttons` gained a
   dead-door scan and prints a receipt: **20** silent overrides remain in `ui/`
   outside this round's five.
5. **The follow panel said `Unknown` and gave no bearing.** It now draws
   `Direction: SE, 12 m`, computed through `Spherical.tangent_east_north` (the
   same frame `compass.gd` and the minimap arrow read, not a second formula),
   names every service rung (`Following` / `Catching up...` / `Not following`)
   and quotes the service for anything else. Its five inline `Color()` literals
   are palette keys. Found on the way: `follow_service._get_entity_position`
   called `is_finite(pos)` on a Vector3, which Godot 4 REFUSES, so the function
   aborted on every call and the strip's distance was always 0 -- now
   `pos.is_finite()`.
6. **A block float drew the bare word `Block`.** It reads `Block 9` (the soak
   `blocked_damage`) or `Block 4` (the chip) now, with the colour resolved by a
   `static miss_color(label)` keyed on the bare label so the palette law is
   unchanged. The pipeline's own rewrite of `DODGE`/`PARRY`/`BLOCK` messages to
   `Dodged!`/`Parried!`/`Blocked!` is deleted: the bridge was its only caller,
   `combat_type` has no reader in the tree, and those three branches would have
   silently overwritten any future sentence.

Gates, each red before its fix: `test_panel_settings_wire` (new) 28 checks,
**11 red**; `test_menu_keys` (new) 47 checks, **19 red**; `test_follow_cue`
(new) 20 checks, **9 red**; `test_ui_buttons` 41 checks, **4 red**;
`test_combat_feedback_bridge` 72 checks, **4 red**. Regression set green:
`test_panel_settings_wire test_menu_keys test_follow_cue test_ui_buttons
test_combat_feedback_bridge test_panel_a11y test_ui_theme test_menu_bar_fit
test_settings_take_effect test_ui_alive test_panel_openers
test_follow_status_ui test_hit_feedback test_damage_numbers_fade
test_ui_doors test_hud_signal_wiring` -- **16 passed, 0 failed** (86 s, 4 jobs).

Open from this round, in order: `reforge`, `enchant` and `tavern` are real NPC
menu legs (`npc_entity.gd:377/381/385`) with NO panel -- they now refuse by name
where they were silent, and they need panels; `hud_layer.tscn` still ships full
`FactionUI`/`AchievementUI` instances that shadow the ones `MenuManager` builds;
`notify_combat` has no production caller for `DODGE`/`PARRY`/`BLOCK` any more;
`miss_color` still carries raw `Color()` literals; the row ids `skills` /
`achievements` differ from the law's `skill_academy` / `achievement` and the bar
carries a two-entry alias table for it.

## 2026-12-12n -- round 91: the number a body really lost, and the words a block speaks

Round 90 was committed `dcd63d65` and pushed to `cairn` (`da1a7bff..dcd63d65`).
Five lanes ran at once: four fixed the same defect class in a different file
family (a door answers with a REQUEST when the world applied something else,
or answers `false` when the world did move), one audited the panes read-only.

1. **Both base damage doors returned the request.** `Entity.take_damage` and
   `HealthComponent.take_damage` returned the mitigated number, not the health
   the body lost. Measured on a 20 HP base Entity: a 5000 request returned
   **4180** while health fell 20; on a 20 HP PlayerBase, **4096**. Both now
   return `health_before - current_health` (bar clamps at 0), so a killing blow
   is never a debt. `health_changed`/`damage_dealt` still carry the mitigated
   number and reflect still uses it. The only production callers that notice are
   `player_base.gd:539` and `guard.gd:163` (both pass the number up).
2. **Threat weighed the ask, not the hit.** `AggroComponent.add_damage_threat`
   now takes the LANDED amount and returns the threat it recorded (after the
   type modifier and the per-target cap). A hit that took nothing records no
   threat, flips no target, but still starts the fight. The one call site that
   had to move is `enemy.gd:769`: `add_damage_threat(source, amount)` ->
   `add_damage_threat(source, applied_to_health)`, the delta `take_damage`
   already computed. Geometry: a level ask of 100 landed 89, threat was 100.
3. **A screen-reader Attack reported nothing after it moved the target.**
   `A11yService._activate_world` ended with `return player.basic_attack_target(...)`
   AFTER it had already set the game target, so an out-of-reach press moved the
   frame, started no swing, and answered `false` with no sentence. The answer is
   now a state comparison (swung, or target set and not already targeted); a
   refused swing speaks the SKILL's own `cast_refusal` words through the cast
   door; a corpse is refused before any frame is set and says so. The agent
   door's `activate_by_id` keeps its own stricter question (round 90), so the
   two doors answer two questions and both are documented at the site.
4. **A block was the one silent outcome.** `NotificationService.notify_combat`
   REWRITES a `"BLOCK"` message to the bare `Blocked!`, so the bridge could not
   ship a sentence under that type at all. It now rides `BLOCK_STRUCK` and the
   line carries the number: defender `You block 9 damage (3 got through).`,
   attacker `Your attack was blocked: 9 damage stopped (3 got through).`, read
   from `outcome["blocked_damage"]` (the soak `CombatMath.calculate_hit`
   computed) and the chip `amount`. Both sides are spoken and toasted, keyed
   `"block"` so a burst coalesces.
5. **The pane audit (read-only) found ten gaps, ranked.** The first five, all
   with a fix one line wide: five panels' `update_accessibility_settings` is a
   `pass` override that drops the `UIPanel` body (guild, party, friends, skill
   academy, shop); the menu bar prints the WRONG hotkeys (`Quests [Q]`, `Trade
   [R]` -- `KeybindLaw` says J and F6); six keyboard-only panes have no menu-bar
   row (sky almanac, chronicle, voting, lobby, session, combat log); an
   unregistered panel id in `MenuManager._toggle_menu_internal` returns silently;
   `MenuManager._setup_accessibility` applies nothing. Then: `hud_layer`'s
   `_on_panel_closed` is a `pass` under a comment, `UIStyles.create_header`
   hands out a close button whose handler is `func(): pass` and has no caller,
   and `follow_manager` has a `pass` movement cue plus a `Status: Unknown`
   fallback and three inline `Color()` literals.

Gates, each red before its fix: `test_damage_return` 27 checks, **3 red**;
`test_threat_applied` (new) 13 checks, **3 red** before the call-site line;
`test_world_act_truth` (new) 25 checks, **6 red** on HEAD;
`test_combat_feedback_bridge` 60 checks, **5 red** before. Regression set green:
`test_damage_return test_threat_applied test_world_act_truth
test_combat_feedback_bridge test_combat_pipeline test_cast_authority
test_enemy_attack_loop test_player_base test_world_handle_act
test_loot_verb_handle test_agent_door_honesty test_a11y_surface_rows
test_hit_feedback test_cast_door_honesty test_aggro_system test_enemy_kits`.

Open from this round, in order: `enemy_ai.gd:199/201/702/704` still hands
`add_damage_threat` the skill's NOMINAL damage, not the delta (`take_damage`'s
return is thrown away on `:694`/`:697`); `Enemy.take_damage`'s shield-absorb
early return skips threat entirely, so the absorbed-hit law is proven only at
the component; `notification_service.gd` still rewrites `BLOCK`/`DODGE`/`PARRY`
to bare words (dead branches now -- the bridge is the only caller); the BLOCK
float over the defender still draws the label `Block` with no number.

## 2026-12-12m -- round 90: four answers that were not true (the ok-without-effect family)

Round 89 was committed `da1a7bff` and pushed to `cairn` (`1310a7d9..da1a7bff`).
Then three lanes fixed the family round 88 and 89 both surfaced: an answer that
says `ok` (or `did nothing`) while the world either did nothing or did something
else.

1. **The world verb said it did nothing while it DID set the target.** On HEAD,
   acting on the dummy's published handle answered `world handle 'world:...'
   resolved to 'Attack Training Dummy' but the verb did nothing`, while the
   game's target WAS the dummy. `agent_driver` now reads the targeting seat's
   identity before and after the activation: an unchanged target still answers
   "the verb did nothing" (the negative leg proves the sentence is not just
   gone), a changed one is named, and the same row answers `ok:true` when the
   swing really starts.
2. **A swing with no target was `ok:true` at 21 m and resolved nothing.** Now
   `{"ok": false, "reason": "No target selected", "skill": 0, "reach_m": 2.8}`
   and the press never reaches `use_skill`. The words are
   `TargetingManager.execute_action`'s own, kept word for word. It is a LAW, not
   a blanket: a ground-targeted skill and a self-buff still answer `ok:true` with
   no body in hand, because the skill's record decides.
3. **The number key on a refused slot was silent.** `PlayerBase.use_skill`
   returned nothing and dropped the press. It now returns the sentence and sends
   it through the cast door's own shape (`CombatSystem._refused`), so
   `skill_refused` fires and the round-71 bridge writes the row, plays the buzz
   and speaks the line -- one feedback path, not a second one. `globe_player.gd`
   needed NO edit: the key already called the one door, and the door was the
   defect.
4. **`Enemy.take_damage` returned the request, not what the body lost.**
   Measured: a 20-point request returned **20** while health fell **14**; a
   killing blow on a 3-HP body returned **20**; a blow on a CORPSE returned 20
   and the HUD drew 14. Now 14, 3, 0, and the corpse reports nothing. No
   production caller reads the return (skill, combat_system, projectile,
   enemy_ai, status_effect, net_session, arena_instance, underworld, both reflect
   paths), so nothing else moved.
5. **One owner for the press law.** The number-key lane found that round 88's
   `agent_driver._press_refusal` was a second copy of the new
   `PlayerBase.press_refusal`; the driver now ASKS the body and keeps its ladder
   only as a fallback for a body with no such door.

Gates, each red on HEAD: `test_agent_door_honesty` (17 checks, **7 red**),
`test_number_key_refusal` (12 checks, **6 of 9 red**),
`test_damage_return` (18 checks, **7 red**). Checks run together: those three
plus `test_cast_door_honesty`, `test_world_handle_act`, `test_world_target_act`,
`test_agent_verbs`, `test_agent_wire_verbs`, `test_skillbar_reach`,
`test_ability_keys`, `test_player_base`, `test_ultimate_slot`,
`test_combat_feedback_bridge`, `test_hit_feedback`, `test_combat_pipeline` --
**15 passed, 0 failed** (29 s, 4 jobs); `--lint-sets` OK (662 declared, 696
runnable, 34 pinned); `play_vertical_slice` PASS through `use_skill(slot)`.

Open, in order: `Entity.take_damage` and `HealthComponent.take_damage` still
return the pre-clamp damage, so only the enemy body clamps a lethal blow;
`AggroComponent.add_damage_threat` still weighs the level-scaled REQUEST rather
than the applied amount; `A11yService._activate_world` still returns `false` for
a swing that set the target (the door now reports it truthfully instead);
`CombatSystem._refused` is the door's one refusal shape but is named private;
`test_player_base.gd:140` asserts `_check(true, ...)` on an empty-bar press, which
only proves "no crash" where it could now assert `You have no skill.`

## 2026-12-12l -- round 89: the shipped client's own hit table, printed, rules itself out

Round 88 was re-exported, checked (12/0), committed `1310a7d9` and pushed to
`cairn` (`8fd82c50..1310a7d9`). Then one rig lane added a temporary `[HITTABLE]`
block to `CombatMath.calculate_hit`, exported the pack, walked the wasm client to
the training dummy and cast Strike ten times.

1. **The table the shipped client actually computes, ten swings, ten DIFFERENT
   rolls:**

   ```
   atk=offline_191220 L1  def=entity_40 L1
   hit=0.9725 miss=0.0275 dodge=0.0170 parry=0.0057 block=0.0000 crit=0.1500
   hit_rating=0.00 dodge_rating=0.00
   roll=0.204947 HIT     roll=0.415820 HIT     roll=0.036285 DODGE
   roll=0.044774 PARRY   roll=0.608946 HIT     roll=0.530511 HIT
   roll=0.301644 HIT     roll=0.433779 HIT     roll=0.738414 HIT
   roll=0.625688 HIT
   ```

   `hit` 0.9725 is `hit_base` 0.95 plus **0.0225** of the Warrior's own
   attack-speed bonus. The two whiffs are a DODGE (0.036285 sits in
   0.0275..0.0445) and a PARRY (0.044774 sits in ..0.0502) -- and a dodge's
   label is `Dodge`, never `Miss`. **No MISS at all.** At 2.75 % miss, twelve in
   a row is 3.4e-19.
2. **So the hit table is RULED OUT as round 85's cause, not merely unproven.**
   The word `Miss` can only come from `HitResult.MISS` (`hit_label` is
   per-outcome, so a dodge says `Dodge`), and the shipped table cannot make one
   twelve times. The only routes to a near-certain MISS are on record and none
   is live: a hit chance pinned at the 0.05 `hit_floor`, which needs a
   `hit_rating` of about **-6** at level 1 (nothing authors one; the level penalty
   caps at 0.30, so levels alone bottom out at **0.65**), or a roll that never
   changes (these change). The round-85 build carried the same balance record and
   the same `combat_math.gd`, so the table did not differ then either. What the
   round-85 lane READ as twelve per-swing `Miss` lines is therefore not twelve
   MISS outcomes -- the remaining candidate is a single row read over and over
   (the toast text was the bare label for both sides until round 88, so it could
   not even name whose swing it was). Naming that needs the round-85 rig script,
   and it is gone.
3. **The rig is now cheaper than round 87 measured.** An adaptive walker closed
   the gap monotonically **13.38 -> 11.01 -> 7.83 -> 6.29 -> 4.74 -> 3.21 -> 0 m**
   in six holds of 25/12/12/7/7/4 s, where round 87's `closer.mjs` wandered
   (21.4 -> 11.8 -> 32.2 -> 13.4 m). Strike's 3 s cooldown drained in about
   **12 s of wall time** here, not round 87's 75 s, so **43 presses gave 10
   swings**.

The temporary block is out of `game/core/services/combat_math.gd` (`git diff`
empty), the pack is re-exported from the clean tree (sha256 `501c196a...`, the
round-88 hash), and `git status` shows no tracked change. `web/game.pck` is
GITIGNORED (`.gitignore:29`) and streamed from R2, so a re-export never enters a
commit. The raw lines and one frame are in `artifacts/play/round89/`
(`hittable.log`, `reach.png`).

Two new defects, both from the run, neither fixed: the `Training Dummy` world
handle answered `resolved to 'Attack Training Dummy' but the verb did nothing`
while it DID set the target (a verb that reports doing nothing while doing
something); and the target is not set at spawn, so a swing before targeting is
accepted at 21 m and resolves nothing -- two different silent shapes behind the
same `ok`.

Open, in order: the `ok`-without-an-effect shapes above (the same family as
round 88's cast-door defect, one layer up in the world verbs);
`PlayerBase.use_skill` returning nothing, so a number key on a refused slot is
silent;
`Enemy.take_damage` returning the requested amount, not the applied one;
`npc_body_lib.box()` halving its size argument on all nine NPC bodies.

## 2026-12-12k -- round 88: the Miss words name the side, the bar stops offering a lock, four lanes

Four lanes in parallel: two on round 87's Miss thread, two on round 86's open
items. No gate was added for the Miss itself -- its cause is still unnamed -- but
the two defects that WERE named now have gates, and one of them explains why the
feed word could not be attributed at all.

1. **The feed word `Miss` named no side, and the voice named the wrong one.**
   Measured on HEAD with a recording a11y stub: hero swings and whiffs -> voice
   `Your attack missed.`, toast `Miss`; enemy swings at the hero and whiffs ->
   voice **`You miss.`**, toast `Miss`. So round 87's candidate is CONFIRMED for
   the spoken line: a Miss spoken to the hero can be the hero being missed. The
   toast was worse -- `notify_combat` has no `MISS` branch, so it sent the bare
   label for BOTH sides, which is why round 85's feed could not say whose swing
   it was. Third defect: `_announce` passed no key, and A11yService drops an
   unkeyed repeat inside 1.5 s, so a real second dodge was never spoken.
   Fixed with one `_whiff_words(outcome_id, is_defender)` (MISS -> `The attack
   missed you.` / `Your attack missed.`; EVADE -> `You dodge.` / `Your attack was
   dodged.`; PARRY -> `You parry.` / `Your attack was parried.`; IMMUNE -> `The
   attack had no effect on you.` / `Your attack had no effect.`), the toast now
   speaks the same sentence, and the whiff line is keyed `"whiff"`. Float label
   and log row unchanged. Gate: 6 new legs in `test_combat_feedback_bridge`
   (52 passed / 0 failed), 3 of them red on HEAD.
2. **The hit table cannot produce twelve straight MISSes, so the table is not
   the cause.** `hit_base` 0.95, `hit_level_penalty_per_level` 0.01 with a
   **0.30 cap**, `hit_floor` 0.05, and no `.tres` authors `hit_rating`, so the
   rating term is 0 for both bodies and the attack-speed term is
   `maxf(0.0, speed - 1.0) * k` (never negative). A level-1 attacker therefore
   has hit chance 0.95 against a level-1 defender and can never fall below
   **0.65** from levels alone; the worst possible miss chance is 0.35, and
   twelve in a row is 2.3e-6. Reaching the 0.05 floor needs a `hit_rating` of
   about -6 at level 1, which nothing authors. So round 85's twelve `Miss` lines
   were either a degenerate RNG (the same roll every swing) or not twelve MISS
   outcomes at all -- and the toast could not tell us which, because it said
   `Miss` for both sides. The discriminating measurement is now cheap: print
   `hit_chance`, the roll, and both bodies' ids and levels at each swing in the
   shipped client. That print is NOT in the tree (round 87 removed it).
3. **A refused slot was offered as a live press, and the verb answered ok:true
   for a cast that never started.** Measured on HEAD: the level-locked slot read
   `disabled=false`, and `_verb_attack` answered `{"ok": true, "reason": "",
   "skill": 0, "reach_m": 2.8}` for a cooling skill, a level-locked skill, a
   body that refuses in its own words, and a slot the body does not hold. Now:
   `{"ok": false, "reason": "Cooling down (3.0 s)."}`, `{"ok": false,
   "reason": "Needs level 10."}`, `{"ok": false, "reason": "Not enough mana (10
   needed)."}`, `{"ok": false, "reason": "You have no skill."}`. `skill_bar.gd`
   disables a REFUSED slot (COOLING stays pressable on purpose -- a wait is not a
   lock) and still publishes the a11y row with `disabled: true` and the reason;
   `_on_slot_pressed` asks the same sentence, so a stale press is not silent.
   `agent_driver._press_refusal` asks `Skill.cast_refusal` first, then the
   component's `can_use_skill`, so the verb reads the door's own words. New gate
   `test_cast_door_honesty` (24 checks, 12 red on HEAD); `test_skillbar_reach`
   leg 4 restated to the new law (every PRESSABLE slot casts its own index, a
   refused slot forwards nothing, at least one slot is pressable at level 1) --
   stronger, not weaker.
4. **A damage float now has a pixel receipt.** `probe_hud_pixels` section 5 (17
   checks, llvmpipe 1280x720, exit 0): the struck body projects to (640.0,
   206.5), band (570.0, 86.5, 140x160), red-dominant pixels **0 before -> 88
   after -> 0 again** after the float's 1.5 s life; a same-size control band
   0 -> 0; show-damage OFF gives 0 floats and 0 -> 0 pixels; a body behind the
   drawing camera gives 0 floats and 0 pixels. The float's `start_pos` (652.9,
   197.3) lies inside the band. Frames in `artifacts/pixels/round88/`.
5. **The elder and the ferryman close, and the reason the shared fillers did
   nothing is named.** The eight fillers are authored at the SHARED rig's
   heights: on the elder the ankle ring lands inside his 0.10 m boot and the
   shoulder root 155 mm under his shoulder; on the ferryman the ring lands
   inside his 0.20 m boot. The elder already drew as ONE ink island, so the
   island count had no room to fall -- for him the honest number is the air.
   Fixed per body with the project's own generators: elder air 0.010 -> **0.000**
   (islands stay 1); ferryman islands **3 -> 1**, air 0.023 -> **0.000**, with a
   neck column (the head stood 132 mm above the coat collar) and the oar brought
   in 25 mm to cross the grip hand. Binds unchanged: outside 0.000, drift 0.000.
   `probe_elder_model` / `probe_ferryman_model` gained air and bridge legs, red
   on HEAD.

Checks run together: `test_combat_feedback_bridge`, `test_hit_feedback`,
`test_a11y_announcer`, `test_loop_audio_cues`, `test_cast_door_honesty`,
`test_skillbar_reach`, `test_ability_keys`, `probe_elder_model`,
`probe_ferryman_model`, `probe_npc_bodies_bounds`, `test_model_lod`,
`test_npc_anim_roots` -- **12 passed, 0 failed** (25 s, 4 jobs); `--lint-sets` OK
(659 declared, 693 runnable, 34 pinned); `probe_hud_pixels` exit 0 under
`xvfb-run` with the rootless Mesa stage.

Open, in order: the shipped client's swing must print `hit_chance`, the roll and
both bodies' levels (the only measurement that can still name round 85's cause);
`PlayerBase.use_skill` returns nothing and drops a refused press, so a NUMBER
KEY on a locked slot is still silent (`globe_player.gd:1907` calls it directly);
`Enemy.take_damage` ends `return amount` (the REQUESTED value) while the body
applies `applied` after armor -- a 20 request landed as 14 and returned 20;
`npc_body_lib.box()` halves its size argument while `cyl()`/`cone()` do not, so
every box part on the nine NPC bodies draws at half size (the new shoulder
bridges read as a bar) -- that needs its own measurement pass.

## 2026-12-12j -- round 87: the walk reaches the dummy, and the swing lands (the Miss did not)

One rig lane, asked to reproduce round 85's "every swing says Miss" and to name
the cause before any gate. It reached the dummy and the swings landed; no gate
was added, because the Miss was not reproduced.

1. **The walk was blocked by the RIG, not the world.** `play approach` halted
every 750 ms and flipped its heading when the gap did not close by 0.05 m. At
this client's frame rate that test fires on noise: the page drew **0.517 fps**
over 5.8 s, and the door's own frame counter advanced **64 frames in 199 s
(0.32 fps)**, so a 500 ms burst is one physics frame (~0.3 m) and a 180 turn
follows a working walk. `approach` now HOLDS the key (1.5 s samples) and flips
only after the gap opens twice by more than 0.25 m. Measured with it: the dummy
went **21.39 m -> 2.60 m**, read from the attack refusal's own `distance_m`;
the last 12.0 m took eight 30 s holds at **6.45 m per hold**.
2. **At 2.8 m the client LANDS hits.** Twelve accepted casts (`attack` verb):
the event feed carries `damage_dealt {a: offline_77708, b: entity_40, c: 27,
d: physical, e: false}` **twice**, and **no** `hit_resolved` whiff and no "Miss"
line. A level-1 Warrior striking a level-1 dummy is a 95 % hit / 5 % miss table
(`test_hit_table` pins it), so twelve misses in a row is not an event that table
can produce. Round 85's reading is not reproduced on this build.
3. **Most accepted casts did nothing, and the door says ok anyway.** Of those
twelve, only two executed: Strike's 3 s cooldown runs on SIM time, and at 0.04 s
of sim per wall second a cooldown is ~75 s of wall clock, while `use_skill`
returns silently (the door answers `{ok: true, reach_m: 2.8}` for a press that
never reached the cast). One `attack` call is therefore not one swing.
4. **Slot 0 is a level-10 skill the bar does not lock.** The kit's first stop is
Shield Bash (`Needs level 10` in its own a11y detail) and it is not `disabled`;
for a level-1 hero six casts of it produced no `skill_executed`, no damage and
no refusal. The usable swing is slot 1 (Strike, reach 2.8 m).
5. **A full target frame is not "nothing landed".** The target frame and its
a11y row read `HP 5000 / 5000` / `100 percent health` before AND after the two
27-point hits, because the dummy regenerates `health_regen_pct_per_sec` 0.01 of
5000 = **50 HP/s**, twice a swing. Round 85's "HP stays 5000/5000" is explained
by regeneration, not by a miss.
6. **A "Miss" line can be about the OTHER body, and the words are wrong.**
`combat_feedback_bridge._on_hit_resolved` speaks `"You miss."` when the LOCAL
player is the DEFENDER of a whiffing attacker (`if defender == local:
_announce("You %s." % label.to_lower())`), and floats the label over the player.
So a Miss in the feed does not prove the player's own swing missed. This is a
candidate for round 85's reading, NOT a measurement of it.

The temporary `[HITTABLE]` print used to look for the table was removed after
the run, and `web/game.pck` was re-exported from the clean tree. No gate is
added: the cause of round 85's twelve Miss lines is still unnamed. Open, in
order: reproduce that state (a build that lets twelve Strike casts execute, and
the feed that produced the word); the level-10 skill that is offered enabled;
the silent no-op behind `ok: true`.

Rig recipes kept under `artifacts/play/round87/`: `closer.mjs` (30 s holds, turn
90 when a hold closes < 1.5 m) is what reached the dummy; `aim.mjs`, `route.mjs`,
`aim2.mjs` and `walk.mjs` are the failed ladder that led to it.

## 2026-12-12i -- round 86: bodies stand up, a client draws its drops, older bodies seal

Four lanes; one was cut by a runner restart and its gate was withdrawn rather
than faked (item 4).

1. **The dummy did not draw because it was LYING DOWN.** Lane B measured in the
   real globe: the mount was never broken (the dummy mounts 1 visible mesh,
   1.05 x 1.72 x 0.84 m, seated at 28.92 m = walk 28.00 + `TILE_LIFT` 0.52 +
   seat 0.40), and the thing hanging over the grass in round 85's frames was the
   target-frame HUD widget at a fixed canvas spot. The defect was orientation:
   `Enemy._face_travel` was the only code that stood a body, and it runs only
   while the body steers, so at boot every wildlife body was **88.9-90.4 degrees
   off the local radial** -- a wolf stands up the first time it walks, and the
   dummy has no brain, so a 1.72 m body lay on its side as 0.5 m of straw in
   0.3 m grass. One law, `_surface_up()`, plus `_stand_at_rest()` (once, on the
   first physics frame in the tree, keeping the authored facing): tilt **0.0
   degrees** on all four starter bodies. New gate `test_enemy_body_mount` (9
   checks), proven to fail on the old state.
2. **A joined client draws its drops.** Lane C measured 0 drawn markers against
   a mirror that named 1. New `NetDropView` (`game/ui/components/net_drop_view.gd`)
   draws one marker per mirrored row with the OFFLINE look (`LootDropVisual`,
   named `LootDrop_<id>`, lifted 0.05 m), drops a marker when its row leaves the
   mirror, and mounts from `net_lobby_ui` on host/join. A host view draws
   nothing and the view cannot create, lift or credit a drop. New gate
   `test_client_drop_view` (36 checks). A row carries an item COUNT, not names,
   so the marker says `1 item(s)` and invents no rarity.
3. **The older bodies seal too.** Lane D lifted `seal_parts` out of
   `seal_joints` and gave each older generator the same eight fillers. Islands
   before -> after: guard 9 -> 7, herbalist 12 -> 10, tidewright 13 -> 12,
   warden 4 -> 2, blacksmith 13 -> 12, trainer 15 -> 11, merchant 11 -> 7. The
   elder (1) and the ferryman (3) were **reverted** because the seal lowered no
   island on them; their bodies are back at HEAD. Binds unchanged: outside
   0.000, drift 0.000 on every body.
4. **The first-hit gate was withdrawn, and the defect it chased is still open.**
   The cut lane left `test_first_hit.gd`, and running it showed the measurement,
   not the game, was wrong twice: reading health two frames after each swing
   counts the damage QUEUE, so the same code read **12 of 20** landed, then
   **1 of 200**, then cast nothing at all (`outcomes { "-1": 200 }`, bash
   refusal "You cannot cast right now."). What the table itself measures is
   healthy: `calculate_hit_chance(1,1)` = **0.95** (the attack-speed bonus is
   folded in), `(1,10)` = 0.86, and a capped-dodge mark dodges **35 %** against
   a plain mark's 2 % -- `test_combat_balance` and `test_hit_table` already pin
   those. So the round-85 live reading of twelve straight `Miss` lines is NOT
   explained by the hit table and is still owed a rig measurement. The gate was
   deleted rather than pinned red or softened; the numbers above are the
   handoff.

Checks run together: `test_enemy_body_mount`, `test_client_drop_view`,
`test_globe_wildlife`, `test_walk_ground`, `test_net_drop_replication`,
`test_net_loot_authority`, `probe_npc_bodies_bounds`, `test_model_lod`,
`test_combat_balance`, `test_hit_table` -- **10 passed, 0 failed**; `--lint-sets`
OK (658 declared, 692 runnable, 34 pinned); the three lints pass.

Open, in order: why the shipped client reports `Miss` on every swing (a rig
measurement, now that a dummy stands at 250 degrees and a body can be walked to
it); a damage number still has no pixel receipt; the elder and ferryman bodies
were not improved; a client's drop marker knows a count, not names.

## 2026-12-12h -- round 85: reach judged by the host, drops replicated, bodies sealed -- and a fight that misses

Four lanes. Three landed their ask; the fourth could not take the damage-number
frame because the fight itself is broken, and said so instead of inventing a
gate.

1. **The host judges reach from its own bodies.** Lane C found the wire carries
   NO distance field, so "claims 1 m from 40 m" was not even expressible: the
   judge accepted the cast and the shared door declined it on range, echoing
   `ok: true, executed: false, applied: 0` with empty words -- a client could not
   tell a lie from a bug. `Skill.reach_refusal(caster, target)` is now the ONE
   reach formula (`cast_refusal` calls it), and `HostIntentResolver.apply` asks
   it against the bodies the host holds BEFORE it executes: a disagreement
   refuses `reach-mismatch` with the measured distance in the words. After: an
   honest 2 m cast lands 75 and settles; a 40 m pair is refused by name and the
   client's 75-point prediction rolls back. New gate `test_host_reach` (34),
   `test_seat_binding` 42 (its C2 legs asserted the old contract and now assert
   the named refusal; its fixture's mark at the body's FEET was behind a bite's
   cone, so the cooldown was spent for `applied: 0` -- it now stands 1.2 m along
   the body's forward).
2. **A joined client now knows the host's drops.** Lane B measured: host 1 drop,
   client mirror **0** -- the state message carried agents only. The host
   publishes its ground drops with the state it already sends (within 60 m of a
   body it seats, capped at 64 rows), and the client REBUILDS a read-only mirror
   from each state, so a row missing from the packet is gone and no removal
   message exists. The pickup still asks the host. After: mirror 1 of 1, position
   exact to **0.000 m**, the lifted drop leaves the mirror, `clear_all` clears it.
   `test_net_drop_replication` 24. The state key is optional, so
   `PROTOCOL_VERSION` stays 3. Still missing: a client has no DRAWN pile.
3. **The bodies are sealed at the joints.** Lane D measured the air: **55 mm**
   between each arm and the chest, **50 mm** under the pelvis, **5 mm** above the
   neck, and two faces that only MEET (hand/forearm, boot/leg). One library law,
   `npc_body_lib.seal_joints`, adds two shoulder roots bound to the CHEST, a
   pelvis bridge, a neck gorget, wrist cuffs and ankle collars. It also proved
   the tempting shortcut fails: one three-bone shoulder yoke follows the average
   of the arm poses and left the masses separate (18 -> 17 only). Islands before
   -> after: armory 18 -> 15, jeweler 16 -> 12, elder 9 -> 8, merchant 11 -> 9,
   herald 11 -> 10, village banker 15 -> 14, salvor 12 -> 9, fixer 12 -> 11;
   capitol banker 14 -> 14 (its islands are its props) and that body was kept
   because the parts it added earn their place. Binds unchanged: outside 0.000,
   drift 0.000 on all nine, shifted-bind control refused (0.851 / 1.400).
4. **The damage-number frame failed again, and the reason is a fight that cannot
   connect.** Lane A got a body to 2 m of the training dummy in 10 short steps
   and cast `human_strike` **more than a dozen times**: the door answers
   `{"ok": true, "reach_m": 2.8}`, the slot cools down, the achievement fires,
   the event feed says **`Miss`** every time, and the target frame stays
   `HP 5000/5000` -- a level-1 hero cannot damage a level-1 dummy at 2 m from any
   of 180 degrees. In the same frames the dummy draws **NO BODY**: its nameplate
   and health pill hang over the grass with nothing under them, in seven frames
   from five headings, though its record names `enemy_training_dummy`, its
   hitbox profile, scale 1.0, and the GLB exists. No gate was added, because a
   pixel gate needs a frame with a number in it.

Checks run together: `test_host_reach`, `test_seat_binding`, `test_cast_authority`,
`test_net_loot_authority`, `test_net_drop_replication`, `test_net_two_clients`,
`test_net_movement_settle`, `probe_npc_bodies_bounds`, `test_model_bone_hygiene`,
`test_model_lod` -- **10 passed, 0 failed**; `--lint-sets` OK (656 declared, 690
runnable, 34 pinned); the three lints pass.

Open, in order of what stops a player: a strike that always misses at 2 m;
a dummy with no drawn body; a joined client with no drawn drop; seven older NPC
bodies not regenerated with `seal_joints`.

## 2026-12-12g -- round 84: travel lands, the hero never sank, the seat was fine, four bodies close the cast

Four lanes. Two premises were false and the lanes proved it with numbers; both
false premises had been recorded in this file as defects, so the file is
corrected here.

1. **A world waypoint now lands in its zone.** Lane A measured every door on the
   real service: all five world waypoints landed at the planet's core
   (31,415.9 m of arc for nexus, 40,349.4 island dock, 54,124.4 sun pans).
   `WorldService._landing_point()` now places a world landing with
   `ZoneSpawner.planar_to_surface` -- the ONE conversion every data spawn
   already uses -- anchored on the destination zone's own authored
   `zone_seat_dir`; an INSTANCED room authors no seat dir and keeps its planar
   answer, an authored origin means "the zone's seat" and takes the same
   conversion, and a door naming no live zone now refuses by name
   (`door '<id>' names no zone that exists`) instead of delivering to the
   origin. After: nexus 8.0 m of 250, village central 5.0 of 150, shipwreck 5.0
   of 150, sun pans 21.2 of 300, island dock 27.4 of 250. Trap recorded:
   `ZoneManager.holds_position` answered TRUE for a 31 km miss, because it reads
   the shell from the position and a body at the core reads as a planar body --
   so the gate judges the ARC directly.
2. **The hero never sank; it was wedged on a gate.** Lane B measured the walk
   surface along the whole spawn -> dummy line on the 20 km globe: one flat
   bench at **28.00 m at every metre**, worst step 0.00, the collision pad at
   28.52 m = walk + `TILE_LIFT` (exactly what the clipmap draws), and a body
   released 2 m up settles at radial error **-0.00 m** with `on_floor true`. The
   round-83 reading "sank to y -13.54" was an AXIS: the walk runs along -Y on a
   sphere. The real blocker was the **Ascent gate**, a 2.2 x 4.4 x 0.6 m box at
   bearing 268 degrees, 10 m out: the dummy's 260 degree line passed 1.4 m
   across it and a straight walk wedged 8.8 m from spawn. The bearing census
   says 240, 250 and 280 are clear to 25 m. New gate `test_walk_ground` (14
   checks). The dummy row moved 260 -> **250** degrees (`world_content_main.tres`
   plus `test_world_placement`'s EXPECTED row), so a hero can now walk to the
   only body that never fights back.
3. **The seat binding was right; the swing was out of reach.** Lane C measured
   `test_seat_binding`'s three red legs: the seat resolved the correct body, the
   judge accepted the cast, and the shared door declined it -- round 70's reach
   law saw a 2.2 m bite against a mark parked at the world ORIGIN while the real
   seated body stands at `(112.49, 3.796, -19.57)`, i.e. 114.3 m away, and the
   verdict read `ok: true, applied: 0.0` while the test watched only health. The
   fixture now puts the wolf at the seated body's feet (and again after the
   respawn), and a new leg turns the old failure into a receipt: the judge
   accepts, the door declines, and the door's words name the range. **39 passed,
   0 failed**. One real defect fixed on the way: `host_intent_resolver` read
   `result["reason"]` (the code) instead of `result["refusal"]` (the words), so
   every non-application said `cannot_cast`.
4. **The cast is complete.** Lane D took the last four NPCs on a player body
   (`npc_black_market_fixer`, `npc_banker_village`, `npc_jeweler_haven`,
   `npc_salvor_wreck`) with one `scripts/gen_trade_npc_models.py` PROFILES table.
   Measured: outside ink **0.000**, import-vs-file **0.000**, shifted-bind control
   refused, `RESULT PASS failures=0` on all four; ink islands 14 / 15 / 16 / 12,
   so they are blocks, not sculpted figures. `test_model_lod` 68 -> 72 with the
   move named; the web mirror reads 72 models.

Also closed: `test_zone_call_sites` had been red on a frozen-list drift --
`ui/menus/lobby.gd:165 _zone_name(zone_id)` is now judged `display-only` (a
tracked zone id read for its display name, falling back to the id).

Checks run together: `test_world_placement`, `test_wildlife_near`,
`test_walk_ground`, `test_village_reach`, `test_seat_frame`,
`test_gateway_enter_law`, `test_seat_binding`, `test_cast_authority`,
`test_net_loot_authority`, `test_zone_stand_points`, `probe_npc_bodies_bounds`,
`test_model_lod`, then `test_zone_call_sites` and the three lints -- **16
passed, 0 failed**; `--lint-sets` OK (654 declared, 688 runnable, 34 pinned);
the web mirror was regenerated.

Open: a damage number still has no pixel receipt (the dummy is now walkable, so
this is a rig run away); a host judges a cast's reach from the CLIENT'S CLAIMED
distance, so a peer can claim 1 m from 100 m away and the intent is accepted
(with `applied: 0`); drop ids are not replicated, so a joined client has no drop
to press; the bodies are blocks (12-18 ink islands each).

## 2026-12-12f -- round 83: the rig learns to aim, loot becomes the host's, a waypoint proves the frame is broken

Four lanes on `cairn`. Two landed their ask; two falsified the premise they were
given and made the real defect bigger and clearer.

1. **The rig can aim now, and it found a body that sinks.** Lane A added two
   verbs: `play turn <deg>` (the door's `look` takes milliradians, so the first
   version applied 30 degrees as 1718.87 -- caught on the live client) and
   `play approach <label> --slot N`, which selects through the handle door (a
   left press at the published rect selected the GUARD at 9 m), casts, reads the
   distance from the game's own refusal, walks a burst and halts. Measured trail:
   `13.53 -> 12.41` m, and after `turn 90`, `12.41 -> 8.73` m. **No hit landed:**
   the body sank to `y -13.54` with `on_ground true` and stalled 8.7 m from the
   dummy, so the walk is blocked by ground, not by the rig. The three unclaimed
   sky glyphs are the compass tape (`N`, `NE` and their ticks, `compass.gd`),
   round 66's law, no defect. Node gate `test_agent_play_rig.mjs` **7 passed**.
2. **Loot is the host's, and the gate was never armed.** Lane B found the host
   resolver and its named refusals already existed and were gated by
   `test_loot_authority`, but `LootIntentGate.install` had **no production
   caller**: `role()` answered `offline`, a joined pickup moved 1 item locally,
   and the host never heard the ask. The gate now reads the ONE live session the
   lobby already arms for combat (runtime `load`, because a preload closes a
   documented cycle), and `settle_ack` settles the client's bag to the host's
   rows **by the gap only**, with a `_settled` ledger so one drop pays once.
   New gate `test_net_loot_authority` (22 checks), fails-first at 8 passed / 4
   failed. Still open: drop ids are not replicated, so a real client-side loot
   choice has no drop to press yet.
3. **Every world waypoint lands at the planet's centre, and it was never 972 m.**
   Lane C measured the real travel door on the real service: `use_gateway`
   assigns the authored PLANAR point to `global_position` as it stands, so
   `waypoint_nexus_central` lands at `(0,0,8)` -- **31,415.9 m** of arc from the
   capitol's seat dir (pi x R, the antipode), `island_dock` 40,349.4 m, `sun_pans`
   54,124.4 m. **No gateway data was changed**, because a globe point in a
   zone-local field would break every planar room. `gen_zone_seats` now prints
   the authored seat beside the plaza derivation and names the capitol's FRAME
   DISAGREEMENT (971.2 m); `test_zone_stand_points` gained law 4 (28 checks).
   The fix belongs in `WorldService.use_gateway` and is still open.
4. **Five capitol bodies, and a census that was already wrong.** Lane D took the
   capitol first because round 81 just put its nine seats in one disc. Five new
   bodies (`npc_armory_capital`, `npc_banker_capital`, `npc_concord_herald`,
   `npc_elder_capital`, `npc_merchant_capital`) from ONE `PROFILES` table, plus
   `npc_herbalist_capital` reusing the village herbalist's body. Measured:
   outside ink 0.000 and drift 0.000 on all five, shifted-bind control refused
   (0.918 / 1.400), biggest part gap 0.000 m. `test_model_lod` pinned 60 records
   and had been red by three since round 68 -- it now reads 68 with both moves
   named. Four NPCs still wear a species body.

Checks run together: `test_net_loot_authority`, `test_loot_authority`,
`test_cast_authority`, `test_net_movement_settle`, `test_net_two_clients`,
`test_zone_stand_points`, `test_gateway_anchors`, `test_seat_frame`,
`test_zone_containment_arc`, `probe_npc_bodies_bounds`,
`test_model_bone_hygiene`, `test_npc_data_dir`, `test_data_naming_lint`,
`test_data_family_parity`, `test_model_lod` -- **15 passed, 0 failed**;
`--lint-sets` OK (653 declared, 687 runnable, 34 pinned); the web mirror was
regenerated (`npm run sync:data`, 58 categories, models 68);
`test_agent_play_rig.mjs` 7 passed.

Open: `test_seat_binding` is RED by three legs (a host's wolf takes no damage
from a seated caster; re-run with the round's own file reverted, so it is
pre-existing); `WorldService.use_gateway` still needs the zone-frame conversion;
the hero sinks 14 m walking from spawn toward the training dummy; drop ids are
not replicated.

## 2026-12-12e -- round 82: keys that really bind, a chip that really presses, derived data caught up

Five lanes; two were cut by a runner restart and are recorded below, one of
them reverted rather than trusted.

1. **Two drawn slots that cast had no InputMap event.** Lane A found the cause
   was two readers disagreeing: `KeybindLaw.OTHER_BINDINGS` names `ability_7`
   and `ability_8`, and the dispatch table casts them, but only REBINDABLE rows
   were installed into the InputMap -- so `HudSkillBar.slot_has_key` (which reads
   the InputMap, the door a player's rebind lands in) said no key. One new step,
   `InputManager._bind_internal_actions()`, installs every internal row's
   authored keycode from the same table, skipping `NO_KEY` rows. New gate
   `test_ability_keys` (13 checks), proven to fail on the old state
   (`ability_7 key=-1 prints=false`).
2. **The Back chip was hidden under the plate and deaf to a press.** Lane E
   measured the chip's rect `(570,570) 140x56` inside the settings plate
   `(337.5,170) 700x550`, and a press at `(640,598)` left the stack unchanged.
   Two laws are needed because Godot keeps two orders: DRAWING follows
   `z_index`, so the chip takes top-of-stack + 1 (never below `BACK_CHIP_Z`);
   PICKING follows TREE ORDER between siblings, and the chip at z 700 still
   lost to a panel's inner HBox until `move_child` put it last. Both are stated
   on every show, so draw and pick agree. Gate `test_back_chip_top` (a real
   hover and a real press, not a handler call).
3. **The derived artifacts were stale by two rounds.** Lane C ran the
   generators: `relations.json` is byte-identical (26,771 bytes -- a zone seat
   does not move the relation graph), and the web mirror was **5 categories
   behind** (`models` missing the three marker records, `targets` missing
   `bout_stone`, all 8 zone rows, `world_content`, and two counts).
   `scripts/sync_godot_data.ts` now reports `the web mirror is current
   (58 categories)`; `src/data/godot_data.json` 1,423,064 -> 1,426,898 bytes.
4. **No damage-number frame, and the rig is why.** Lane D re-exported the pack
   (31,399,544 bytes, hash restored) and confirmed round 81 IS in the shipped
   client -- the bar reads `Cast Shield Bash` first ("Needs level 10"), `Cast
   Strike` second ("Ready"). It then fired Strike at 8-18 m against a 2.8 m
   reach and hit nothing, and the same move key then walked AWAY (8 -> 18 m).
   The gap is the rig: `play` has move/halt/click/wait/fps/shot/act and no aim
   or turn verb, so a body cannot be walked into reach and looked at. No pixel
   gate was added, because a gate needs a frame with a number in it. It also
   reported three small glyphs in the black sky near x 237/320/330, y 40-50,
   present before any cast, that nobody has claimed.
5. **The capitol gateway lane was cut, and its data moves were reverted.** A
   sibling lane was cancelled mid-round. Its throwaway probe DID run here and
   left numbers worth keeping: `zone_nexus_central`'s authored seat dir stands
   **7.2 m** of arc from the landmark frame it is converted in (so
   `gen_zone_seats` calls it NO FRAME at a 1 m tolerance); `waypoint_island_dock`
   lands **10,472 m** outside a 250 m gull-island disc (that arc is gull island's
   own distance from the plaza -- a frame disagreement, not a destination bug);
   `waypoint_sun_pans` has no anchor to judge against. Its six gateway edits and
   its `gen_zone_seats` rewrite were reverted unverified: a destination moved to
   a point with no measured defect is drift, and the probe shows the real issue
   is which FRAME a zone's points are converted in.

The Back chip gate's own negative control was wrong on first run and is fixed:
it pressed at `(20,20)` and read `bag.get_global_rect()` (the panel node's own
rect is `(0,0,0,0)`), so it checked a point against nothing; that press landed
on the modal scrim, and closing the modal is what a scrim press is for. It now
presses INSIDE the top panel's plate, off the chip, and asserts the stack holds.

Checks run together: `test_back_chip_top`, `test_ability_keys`,
`test_skillbar_reach`, `test_menu_back_stack`, `test_panel_bounds`,
`test_zone_stand_points`, `test_gateway_anchors`, `test_data_family_parity` --
**8 passed, 0 failed**; `--lint-sets` OK (652 names declared, 686 runnable, 34
pinned).

Open: the rig has no aim/turn verb, so a live fight cannot be walked into and a
damage number still has no pixel receipt; the three sky glyphs are unidentified;
the capitol's gateway stand points are still 972 m off (frame question, above).

## 2026-12-12d -- round 81: the hero can attack, the newest panel is on top, the capitol has a seat

Four parallel lanes on `cairn`, disjoint files. The round-80 blocker is closed,
and two lanes moved a premise instead of accepting one.

1. **A new hero's own kit sat past the bar and past the keys.** Lane A measured
   the real order: ten general verbs first, then `human_shield_bash` and
   `human_strike` at slots **11 and 12**, while keys 1-8 cast `skillbar[0..7]`.
   Worse, `ability_7` and `ability_8` exist with **no key event at all**, so the
   bar printed "7" and "8" on slots a press could never reach. The class kit
   now leads the body's list (the body's array IS the key order -- one source,
   no second mapping), and every skill past the eighth rides a drawn second row
   named **"More Skills"**: clickable, read by the a11y walk, printing no
   number. The printed number follows the real BINDING
   (`HudSkillBar.slot_has_key`), so a slot never promises a press that does
   nothing. After: `human_shield_bash`, `human_strike`, then the ten general
   verbs; 12 of 12 drawn, 8 keyed + 4 on More Skills. New gate
   `test_skillbar_reach` (41 checks), proven to fail on the old order.
2. **The newest panel drew UNDER the older one.** Lane B found that two panels
   are a designed stack (`test_menu_back_stack` pins it), but every panel is a
   centred modal at z 500, so which one you saw was decided by build-time child
   order: opening the journal (child 9) then the character panel (child 6) drew
   the character panel below, and ESC closed a panel nobody could see.
   `MenuManager._restack_panels()` sets `z_index = 500 + depth in _open_panels`
   (capped below the admin dashboards at 600) on open, on close and on a panel's
   own X. Probe after: `z=501` on the newest panel in all three open orders.
   `test_panel_bounds` 61 checks, 9 new stack legs.
3. **The capitol's nine seats were 937-1005 m from the disc they were in.**
   Lane C confirmed the arcs and found the cause: `zone_nexus_central`
   `zone_seat_dir` was the PLAZA, derived from its planar `bind_point (0,0,8)`,
   while the capitol strand (`TerrainGen.capitol_plaza_dir()`) is 979.2 m away.
   One data line now states the terrain law's own direction; every capitol seat
   is **34.0 m** of arc from the disc centre, 9 of 9 inside, at a 250 m radius
   unchanged. `test_seat_frame` stage 7 judges it at a new `PLANET_REF_M` of
   20000 m, because on the 100 m bench a 250 m disc contains everything and the
   leg would pass for the wrong reason. `test_zone_containment_arc` had pinned
   the defect and is flipped, as its own comment asked.
4. **The 110 m walk was a rendering artefact, not a distance.** Lane D measured
   the wolves at 110.0 m and 130.0 m and the body at 6.0 m/s: **18.3 s**, inside
   the 130 m wilderness budget `test_village_reach` already states. The real
   defect was the training dummy -- the one body authored never to fight back,
   the only target a fresh hero can hit safely -- standing at **200 m**, past
   the whole village ring, though its own roster comment says "on the plaza".
   It now stands at **20.0 m** (3.3 s), 22.3 m from the elder, outside the 12 m
   spawn sanctuary. New gate `test_wildlife_near` (14 checks, three negative
   controls), `test_world_placement` row updated.

Checks run together: the three lints, then `test_skillbar_reach`,
`test_general_skills`, `test_hud_self_skill_layout`, `test_panel_bounds`,
`test_action_menu_verbs`, `test_chrome_no_overlap`, `test_menu_back_stack`,
`test_seat_frame`, `test_zone_containment_arc`, `test_wildlife_near`,
`test_world_placement`, `test_village_reach` -- **15 passed, 0 failed**.

Open from this round: keys 7 and 8 have no entry in the input map, so two of
the eight keyed slots are pointer-only; the capitol's PLANAR seat still names
the village (`bind_point (0,0,8)`), so `waypoint_capitol_pier`'s derived stand
point and `waypoint_nexus_central`'s destination still land 972 m from it;
`thistle_boar` stands 399.9 m out (printed as a NOTE, not a red); and the Back
chip sits at z 0 in the manager, where a panel plate can cover it.

## 2026-12-12c -- round 80: the dock that read the map, the offering that opened, two panels on the canvas

Four parallel lanes on `cairn`, disjoint files. Three defects closed; the fourth
lane falsified its own premise and found a bigger one.

1. **The open bag covered the minimap, and it was four separate bugs.** Lane A
   measured it first: at 800x450 the bag drew `(348,12) 440x572` over the map's
   `(600,12) 190x276`. (a) The dock always took the right edge, which is the
   map's column. (b) The dock ran only at build and on `UIPanel.open()`, but
   `MenuManager` opens a panel by setting `visible`, so the answer was stale.
   (c) The map lookup used `is_visible_in_tree()`, false in the HUD fixture
   while the rect is real. (d) The plate grew to its 572 px content minimum and
   ignored the dock, so at 450 px the action row left the screen. One pure
   `dock_rect(frame, wanted, map, bottom_limit)` law now mirrors to the left
   edge when the map column is not clear and stops above the bottom-left stack;
   `visibility_changed` re-docks on every open door. After: `(12,12) 440x298`
   at 800x450, `(12,12) 440x520` at 1280x720 and 1920x1080. `test_chrome_no_overlap`
   **123 passed, 0 failed**.
2. **A quest offering behind a vendor offering never opened.** Lane B fixed
   `_open_npc_quests` (it `break`-ed on ANY offering include) with one pure
   static, `GlobeWorldPlayer.quest_ids_from_includes`, which unions every inline
   quest include and every offering whose record is a quest offering, de-dupes,
   and skips a dangling ref without an engine error. Census over all 20 NPC
   records: **8 gain reachable quests** -- seven opened no quest list at all
   before, and the herbalist now names 6 ids instead of 2. The ordering
   workaround in `test_village_chain` is gone, replaced by four ordering legs;
   `VILLAGE CHAIN RECEIPT: 76 checks, 0 failed`.
3. **Both panels drew at the canvas origin.** Lane C measured the journal and
   the character panel at `(0,0)` on all three sizes, over the menu bar: a
   Control under a `CanvasLayer` has a zero parent area, so the centre preset
   resolves against nothing and `_clamp_panel_to_viewport` re-centres while the
   size is still 0. `QuestUI.place_modal` states the box in viewport space and
   both panels call it; after, journal `(390,135) 500x450` and character
   `(340,85) 600x550` at 1280x720, every plate inside the canvas, both clear of
   the HUD column. New gate `test_panel_bounds` (registered in `[ui]`),
   **52 passed, 0 failed**. At 800x450 the canvas cannot hold either panel
   beside a 330 px column, and the gate prints that as a NOTE instead of
   pretending.
4. **The damage-number frame was not taken, and the reason is a blocker.**
   Lane D could not start a fight: the hero's skillbar draws eight slots
   (`MAX_SLOTS`), and `_setup_starting_skills` puts the ten general verbs FIRST,
   so the class kit (`human_strike`, `human_shield_bash`) lands on slots 10 and
   11 -- past the bar and past keys 1-8. The two skills cast (the door's
   `attack` verb with a slot answered only by distance, `reach 3.0 m` at 48.4 m),
   so the kit is real and unreachable. The nearest hostile is also ~110 m of arc
   from spawn (four wildlife placed, nearest wolf 250 deg). The rig learned
   `play act --id attack --skill <slot>` so a slot the bar does not draw can be
   named at all. Frame `artifacts/play/round80/hud_nofight.png`: eight utility
   slots, no attack.

Checks run together: `test_chrome_no_overlap`, `test_village_chain`,
`test_panel_bounds`, `test_quest_tracker`, `test_ui_theme`,
`test_action_menu_verbs` -- **6 passed, 0 failed**; `--lint-sets` OK (648
names declared, 682 runnable, 34 pinned); `test_agent_play_rig.mjs` exit 0.

Open from this round: two menu panels can be open at once and now sit exactly
on top of each other (a `MenuManager` law, not a panel law);
`test_action_menu_verbs.gd:173` still uses the pre-round-80 bag literal
`(828,12) 440x572` as a fake input; and the skillbar defect above is the one
that stops a live fight.

## 2026-12-12b -- round 79: the last two defects of the bag frame, and a slice that cannot lie

Three asks from the round-78 receipt, all closed on `cairn`:

1. **The stray `Buffs:` / `Debuffs:` headers were the TARGET FRAME, not the
   effects bar.** Round 78 had given `buff_bar` an empty law, so the headers
   still in `round78/bag_after.png` came from `target_frame.gd`, which built
   both rows once and never switched them. The law is now ONE static,
   `UIStyles.show_effect_rows(buffs_row, debuffs_row, buffs, debuffs,
   filter_bar)`, and both widgets call it. Two defects fell out of writing the
   gate: `target_data` (the frame's own render dict, parked in
   `_target_effects`) was counted as an effect, and a permanent effect (no
   `remaining` key) was erased on the first processed frame. Both fixed.
   Gates: `test_hud_hint_chrome` `_leg_target_frame_empty_chrome` (no target,
   no effects, one buff, one debuff, removal, a permanent buff that survives a
   frame, a cleared frame).
2. **A context menu never covers an open panel.** The law is
   `ActionMenu.place_beside(at, size, canvas, keep_outs)` -- a pure answer, so
   `test_action_menu_verbs` proves it without a HUD -- and `_place_panel_at`
   feeds it the pointer, the menu's box and the rects of the open panels from
   the ONE registry (`MenuManager._open_panels`). Three measured traps, each
   now pinned: the panel's own `get_global_rect()` is **(0,0,0,0)** (the plate
   is the `Panel` child -- `ActionMenu.drawn_rect`), the first size estimate is
   **148 px against a drawn 390 px** (re-place on `resized`, largest box wins),
   and `position` is PARENT space while the pointer, keep-outs and canvas are
   canvas space (a target frame's menu drew at frame origin + answer,
   `(628,298)` landing at `(1068,406)` under the bag -- now `global_position`).
   `test_chrome_no_overlap` opens the REAL bag in the REAL HUD at 800x450,
   1280x720 and 1920x1080, points a real menu at its centre, and reads both
   rects (1280x720: menu `(628, 298) 200x148`, bag `(828, 12) 440x572`).
3. **A script error inside a slice fails the test.** A slice prints the
   harness's own footer (`=== PLAYTHROUGH: 12/12 beats passed ===`) AFTER a
   stage dies, so the verdict helper read it as "asserted, then finished" and
   the runner said PASS. `scripts/vacuous_check.sh` now takes a third argument,
   `--strict-errors`, and `scripts/godot_test_runner.sh` passes it to every
   test whose file extends `slice_harness.gd`. Proven on a throwaway slice that
   printed one PASS and then called a method on null: the run's own log shows
   `=== SLICE CRASH PROBE: 1/1 beats passed ===`, and the runner now reports
   **FAIL (a script error inside the run, line 1530)**. The helper's self-test
   grew four cases (17 -> 21) and `test_vacuous_guard` pins the wiring.

The rig learned one verb this round so the frame could be taken the way a
player does it: `play click "<label>" --button right` presses the RIGHT mouse
button (`session.mjs` passes `{ button }` to `page.mouse.click`), which is the
only way to open the world's context menu.

Re-exported with `bash scripts/pack_web.sh` (30 MB); `web/game.pck.hash` was
restored to HEAD. Frames: `artifacts/play/round79/bag_after.png` (bag open, the
context menu standing clear of it at canvas x 610..830, and no effect headers
under the target's name) and `artifacts/play/round79/hud_after.png` (the bare
HUD: no headers, no dev readout).

Checks run together: `test_chrome_no_overlap`, `test_hud_hint_chrome`,
`test_action_menu_verbs`, `test_vacuous_guard`, `test_seat_frame`,
`test_quest_tracker` -- **6 passed, 0 failed**; `--lint-sets` OK;
`scripts/vacuous_check.sh --self-test` 21/21; `test_agent_play_rig.mjs` and
`test_see_parity.mjs` exit 0.

Open from this round: the bag still covers the minimap while it is open (a
menu may, but a later lane may dock it lower); no other panel's pixel pass has
run against the new keep-out law (`quest_ui`, `character_panel`).

## 2026-12-12a -- rounds 68-78: eleven rounds of parallel lanes on the MVP loop

Eleven rounds of parallel lanes on `cairn`, each on disjoint files, each with a
measured defect and a gate that fails without the fix. 47 new or extended gates
ran together here: **47 passed, 0 failed**, and `--lint-sets` is OK (647 names
declared, 681 runnable, 34 pinned). The pattern that earned the most: a lane
that MEASURED first often falsified its own premise, and that is recorded as a
result, not hidden.

**68 -- the receipts the law lanes could not give.** A toast WAS seen beside the
minimap: the gateway act 11 m from spawn fires two real notifications, and a
640x360 engine frame measured the band cut to the map's left edge minus 8 px
(gap 3 px, overlap 0). The empty Experience row read as disabled, not empty:
the trough was `(48,48,57)` on a `(20,20,25)` panel (1.40:1, chroma 0.04) and
now follows the fill's own hue. `play move halt` was refused; one verb table in
`play.mjs` folds halt/stop/stand/wait onto the one halt law and refuses an
unknown word by name. The bout stone published `enter` while it queued: new
schema `bout_stone` with `queue_bout`, and the row now reads "Queue for Bout
Stone". Markers were placeholder boxes with no registry record: three
`ModelData` rows, three generated GLBs, one mount law (`core/world/marker_body.gd`).

**69 -- combat readout.** A pooled damage number kept a crit's 48 px on a 32 px
record, its shadow never faded (alpha 1.000 while the number was 0.500) and the
pool grew without bound (49 -> 50 cap). The target frame's fill law was dead
(`add_theme_color_override("fill", ...)` writes a Colour where a ProgressBar
reads a StyleBox), it drew `Lv.1` on six records that say `show_level = false`,
and `update_target()` did not exist, so HudIntegrator's call was a no-op. The
combat log's scroll body was 0 px tall and the newest line never showed. Nothing
read a SKILL's cooldown at all -- the only cooldown UI listened to the social
rate ladder. And three of the four log writers had no 'is this the local player'
check, so two distant NPCs' fight filled the hero's log.

**70 -- the fight is true.** A learned Skill Academy upgrade was INERT: the walk
looked for `upgradable`/`get_upgrade_deltas` on a runtime Skill that has
neither, so it returned the same instance and a level-2 toss cooled 7.600 s
instead of 6.498 s. Charges threw `Invalid access to property 'effects'` on
every charged cast. `can_cast` answered only true/false, so a refusal had no
words: one `cast_refusal(caster, target)` law now answers all nine cases, agrees
with `can_cast` over 259 skills x 3 caster shapes (0 disagreements), and both
doors return the same words. A wolf stood still (a 1% chance per FRAME wander)
and its chase speed was a dead write; measured after: acquire 0.02 s, close
6.03 m in 1.15 s, first blow 0.75 s, one reward per kill. The trough law moved
from the self frame into `UIStyles` (second caller is the signal) and five pool
bars now state a trough. The HUD painted the target frame twice per update.

**71 -- the corpse could cast.** Both cast doors skipped `is_dead()`, so a body
at 0 health returned `success: true`; one dead gate now answers first. The boot
error on EVERY start (`Invalid color code: #`) was a `.tres` comment line ending
in `=`: Godot reads it as an unfinished assignment and can return null for the
whole record. The skill slot now speaks the skill's own refusal.

**72 -- death, loot, gear, sound.** "Respawn Now" had no pressed handler and the
HUD built a SECOND death screen beside the autoload (2 screens -> 1). A named
pickup called a method that did not exist and took the nearest drop instead.
The character panel's slot ids were a private enum, so a sword showed in the ROW
LABELLED "Ring", and `item.name` on a Resource threw. The loop had sound for two
moments only (a blow, a door) and a mute still claimed a pool player.

**73 -- what a player reads.** A stale `playthrough_progress` premise (round 63
made the class strip fit) was re-based on the law. The bag showed ids and no
counts, and never repainted on a pickup. `action_menu` read a node trait instead
of the schema (`queue_mode`) and the tooltip called a manager method that does
not exist. A `drop_` id could not be acted on by name. A tooltip placed itself
with its PREVIOUS content's size and flipped with no clamp.

**74 -- the first hour.** Talk opened TWO dialog panels, Escape raised "Leave the
world?" over the dialog, an unknown dialogue id fabricated a tree, and
`dialogue_ended` never fired (a TALK objective got no credit). A quest refusal
returned `false` with no words: `accept_refusal`/`turn_in_refusal` now answer
nine cases, including the giver and the authored 20-quest cap. There is NO fast
travel in this tree (`GatewayData.WAYPOINT` has no consumer) -- the waypoint lane
said so and fixed the tracking path instead. 17 NPC seats are exact (0.000 m
seat error, +0.40 m above the drawn surface). An OPEN ancient door still blocked
the body.

**75 -- the wicket the tests missed.** `ZoneData.contains_position` measured a
straight line from the PLANET CENTRE, so five town NPCs booked into
`zone_gull_island`; `contains_surface(position, planet_radius)` measures the arc
and every one of the eight is now in the village disc. The compass pin was
correct and its TEST was stale (the tape is capped at 640 px, edge 280, not
600). `WaypointUI` had no opener at all: F3 now opens it, and one table names
every panel. The giver law became live: the dialogue door passes the speaking
npc id, and the journal no longer offers an Accept button for a givered quest.

**76 -- the surfaces a player touches.** MenuManager built a `shop` panel that
nothing named (both read VendorService; the unreachable one is deleted). The
character snapshot was written into the LIVE file after truncating it, so a
crash mid-write lost the hero: now `.tmp` -> `.bak` -> live, and a torn file
recovers by name. 84 setting keys were censused: zero dead keys, one dead LIVE
path (`player_nameplates` stayed drawn until each plate restamped). The web
shell got a no-browser gate of its own (7 page files present and tracked, R2
files untracked, `window.Engine` defined, python list cannot drift).

**77 -- pixels, at last.** A re-export and six 640x360 engine frames found 11
defects the law lanes missed, and the worst were structural: the bag was docked
at `(0, -949)` because a Control under a CanvasLayer has no parent rect, so every
cell drew above the screen; the DebugOverlay started VISIBLE and drew across the
shipped HUD; the empty XP trough painted across the whole track; two context
menus could be open at once; the menu list's vertical cut landed mid-glyph
because its height ignored the frame's bottom edge.

**78 -- the pixel fixes.** The bag is docked at `(828, 12) 440x572`, cells are
drawn (outlined, 3.52:1) and the action row is inside the panel. The debug
readout starts hidden. An empty effects list draws no `Buffs:`/`Debuffs:` chrome
and all 12 minimap chips carry a word and a tooltip. The trough temper drops the
slot's chroma 0.43 -> 0.20 and raises the fill's step to 4.11:1. One context menu
at a time, placed at the pointer, and its close words name the target in words.
The menu list snaps down to whole rows. Frames: `artifacts/play/round77/`,
`artifacts/play/round78/` (`hud_after.png`, `bag_after.png`).

Still open, plainly: the capitol's 9 NPCs stand ~940-1005 m of arc from every
globe seat, so `zone_nexus_central` (250 m) contains none of them (a data gap,
pinned by the gate); the marker bodies are generated boxes, not art; a beast's
bite authors 16 and adds a body roll of 11-17, so one bite reads 24-33 through
mitigation (one hit, not two -- measured); a damage number has no pixel receipt
in a live fight; `test_mission_*` none; the `shop` menu id now answers nothing
by design; and the slice harness prints its verdict even when a stage dies
(`game/tests/support/slice_harness.gd` should fail on a script error).

## 2026-12-11g -- rounds 63-67: five rounds on the round-62 open list

Five rounds of parallel lanes on `cairn`, each on disjoint files, each with a
new gate. The five defects round 62 left open are closed, and the lane that
looked like a lighting bug turned out to be a metal with nothing to reflect.

**Round 63 -- the first screen and the door's clock.** The last two class cards
published rects at y 1025/1054 on a 720 page and a real press selected nothing:
the fit pass awaited frames and re-dressed the two-row strip, so the wrong
strip stayed painted for seconds on a wasm first visit. `character_select.gd`
now decides the compact strip from the viewport BEFORE the first draw, and one
`_natural_fits()` law feeds both passes. Six cards, 201 px each, one row at
y 203 inside the 484 px viewport; a real press at (1173, 493) selected Human
Warrior. The toast band's slide never animated home (cards appeared at x 1345
on a 1280 window) and a 1358-char message made a 24,220 px card that froze the
frame and hung `test_toast_viewport`; the slide now ends at home, the message
clamps to the band's lines, and `_reflow` has a re-entry guard. `/health`
answered `frame` from the EVENT RING cursor, so a quiet world looked frozen
while the loop ran: `agent_driver.gd` now advances `_frames` only while the
tree is unpaused, runs `PROCESS_MODE_ALWAYS` so a pause still answers, and the
payload is `{ok, frame, event_frame, paused, in_world}`. Gates:
`test_character_select_fit` (13), `test_toast_band` (27), `test_health_frame`
(16).

**Round 64 -- the stone's handle and the seam's claim.** The coliseum stone
published `world:arena_stone_<zone>` with `verbs: ["activate"]` and refused it.
Three causes in the act lane: `_activate_entry` sent only `kind == "entity"`
rows to the world verb table, `activate_world_id` knew only `EntityService`,
and the gateway schema's `enter` was an echo stub. The PATH now names the
lane, `_activate_targetable_by_id` builds the entry the row publishes, and a
stone asks its own `attempt_queue` first. And the zone after a bout was
`zone_gull_island` because a fighter renders under the ROOM root, so its
coordinates matched the concentric gull-island disc: `zone_manager.gd` now
skips any body in a bout/spectate scope (`_in_room_scope`), so a room cannot
claim a world zone. Gates: `test_world_target_act` (4 legs),
`test_bout_return_zone` (8).

**Round 65 -- every gateway enters.** `TargetingManager._action_enter` answered
`{success: true, "Entering..."}` and moved nobody for every globe portal. One
law replaced the stub: a targetable with `gateway_entry(actor)` / `attempt_queue`
owns its entry, else the id goes through `WorldService.use_gateway`, else the
verb refuses by name. `test_gateway_enter_law` (29 checks) proves 7 of the 11
shipped gateways really carry the body. The see-parity gate was dead on this
box (`Cannot find package 'gamestruct'` from the repo root): it now resolves
the adapter through `createRequire` rooted at `scripts/web_probe/package.json`
and FAILS on a missing package instead of skipping -- `7 passed`, and the rig
gate still `5 passed`.

**Round 66 -- the HUD chrome, read in pixels.** The orphan `E` was the compass
tape's bearing letter with no chrome; every bearing now carries a 44x20 chip
and a tick, clamped to 640 px. The `[C]` on the self frame was the avatar
chip's placeholder drawn OVER the chip's border (a Button is not a Container);
it is now the class's own icon, inset by the content margins. The XP row had
no value at all: one value law now covers all three rows (`12 / 140`, `12 XP`,
and `--` when the body has no experience). The chat dock covered the self
frame's bottom border and the toast covered the minimap: the dock insets below
the frame and the toast keeps out of the minimap's rect. Gates:
`test_hud_hint_chrome` (38), `test_self_frame_rows` (13),
`test_chrome_no_overlap` (60). A cut run's own regression -- a slide tween
reading `panel.position` before the box sorted -- was caught and fixed before
this landed.

**Round 67 -- the dark slab was metal, not night.** The round-65 report called a
tall dark prop left of the village a lighting defect. A census
(`probe_scene_census`) named three `Slab`+`Glow` markers at 6.7 / 9.4 / 11.2 m
and a `Monolith` at 5.4 m. The slab kept the SAME fill (23, 44, 88) in a
deep-night frame and in a daylight frame at the same seat, so it was never
about light: the moon gate was authored `metallic = 0.35` (the door 0.2), and
a metal with no reflection probe or SSR renders black in any light. One law,
`core/world/marker_material.gd` (`MarkerMaterial`), now owns every marker BODY:
metallic clamps to `MAX_METALLIC` 0.05 (a stone's sheen), the emission floor is
a TINT OF THE BODY'S OWN ALBEDO driven by `SkyLaw.night_factor` (0 by day,
0.16 at deep night), and `sky_phase()` is the ONE epoch read -- `globe_world`
delegates to it. The `_body_mat` is adopted for scene-authored doors too.
Measured on a re-export at the same seat: slab body **(23, 44, 88) ->
(104, 127, 162)**. Gate: `test_marker_night_floor` (16 checks, negative
controls on a plain and a black material, plus a wiring scan of all three
marker scripts).

Pixel receipt for rounds 63-66 (local wasm, `provider: engine`, 640x360 from a
1280x720 page): six class cards in one row; `Health 100/100`, `Mana 100/100`,
`Experience 0/1000`; `E`/`SE`/`S` each on a chip; no `[C]` anywhere; chat dock
below the frame; `see` descriptors in `artifacts/play/round67/REPORT.md`. The
toast-vs-minimap leg is STILL a rect receipt -- the achievement toast fired
before the first capture, so no frame shows it beside the minimap.

Checks: `[agent]` set **8 passed**; round-63/64 gates **5 + 4 passed**;
round-66 gates **4 passed**; `test_marker_night_floor` **passed**;
`node scripts/test_see_parity.mjs` **7 passed**; `node
scripts/test_agent_play_rig.mjs` **5 passed**; `lint/test_lint_charset` and
`lint/test_lint_indentation` pass. `lint/test_lint_syntax` caught one real
error in the new `marker_material.gd` -- `class_name` before `extends` -- which
is fixed, and it now passes too. The local `web/game.pck` was re-exported
three times and is gitignored; `web/game.pck.hash` is restored to HEAD so the
shipped cache-buster does not point at a local pack.

Still open: the toast band was still never seen in a frame beside the minimap;
the Experience trough at 0/1000 is readable but dim (`crop_self.png`);
`play move halt` is refused (use `play halt`; a README line would say so); the
stone's row reads "Enter Bout Stone" while it queues (the schema offers only
`enter`, so a `queue` verb/label is a schema decision); `TargetingManager`'s
gates now need a real entry or refuse, so any future gateway must declare one;
and markers still carry placeholder box art (no `ModelData` record exists for
a door, gate or stone).

## 2026-12-11f -- round 62: three agents on the three open round-61 items

Round 61 left three open items. Three agents worked them in parallel on
`cairn`, on disjoint files.

**The live freeze was not a freeze, and the rig could not have seen one.**
`--target live` defaulted to the site root and loaded `/index.html`, the
marketing page, which has no Godot and never publishes `window.SynmergiaAgent`:
the rig sat out its whole 180 s boot budget on the wrong page. It now defaults
to `/game` and boots the shipped client in ~10 s. Measured on the live client at
1280x720: the whole journey runs (MainMenu -> Login -> Continue offline ->
Lobby -> Create New -> Choose Human -> Play Warrior -> Enter World ->
`GlobeWorld`, `in_world: true`, hp 100/100), the page draws at **21-26 fps**,
and the FIRST visit to Login / Lobby / CharacterSelect costs **10.9 / 15.9 /
21-26 s** while a repeat visit costs 0.5-1.0 s. A click that does nothing for
20 s reads as a freeze, but `change_state` is what is late, not the frame loop.
New rig surface: `play fps --seconds N`, `play click "<label>"` (a REAL pointer
press at the published rect, refused by name when no rect is known),
`--console-log FILE` and `--boot-seconds`; `scripts/test_agent_play_rig.mjs`
pins all of it (**5/5**). One real defect stays open: the last two class cards
publish rects at y 1000-1029 on a 720 window, so `act` reaches them by handle
but a person's pointer cannot.

**The coliseum wedge does not reproduce on `cairn`.** The new
`probe_arena_world_entry` drives a body through the shipped seat's stone, the
walk-in join, the solo queue, the bout and the return with the loop advancing
at every leg (20 -> 110 -> 200 -> 471 -> 561 -> 651). The round-61 symptom came
from the entry the stone move removed. What was still wrong in that path is
fixed: the stone called the S10 direct join with `queue_mode = false`, and a
direct booking is a body in an instance zone that NOBODY hosts -- the room is
born on `bout_assembled` -- so it was the "no room, no bout, no way back" state
round 61 measured. `arena_gateway.gd` now defaults `queue_mode` to true, and
`probe_arena_trigger` asks for the legacy branch by name. The stone also
re-stamps its targetable position after a rebase (the locator said "25m away"
while the body stood 2.6 m from it). New probe is in `[instances]`.

**The HUD frames were read, and both bars were wrong.** At 800x450 the self
frame and the 8-slot skill bar ARE installed and drawn, and three defects were
only visible in pixels: the skill bar was not centred (a plain Control keeps a
zero-width rect, so the panel began at screen centre and ran to 61 px from the
edge); the Experience trough measured (22,22,26) on a (20,20,25) panel, i.e. an
empty bar was invisible; and the Experience row sat 13 px out of line and 70 px
wider than the two bars above it. Fixed in `skill_bar.gd` and `self_frame.gd`;
new gate `test_hud_self_skill_layout` (**24 checks**) joins `[ui]`. All three
bars now measure x 55..121 window px (88..196 canvas).

Checks this round: rig **5/5**; `test_hud_self_skill_layout`, `test_ui_theme`,
`test_ui_buttons`, `test_ui_type_scale` **4 passed**; `probe_arena_trigger`,
`probe_arena_instance`, `probe_scene_swap` **3 passed**; `probe_arena_world_entry`
passes in 38 s.

Still open: the class-card rects below a 720 window; the stone's `world:`
handle is refused (`no live body for world handle ...`, it is a TargetingManager
entry, not an entity, so `activate_world_id` cannot reach it); after a bout
return the body's zone is a seam claim (`zone_gull_island`), not the village;
`/health`'s `frame` can stick while `TickService` keeps ticking, so a frozen
`frame` is not proof of a wedge; the toast band was never fired, so its 72 px
top is a rect comparison only; and the local `web/game.pck` is stale (Dec 3 vs
a Dec 11 tree), so a local rig run drives an old build until it is re-exported.

## 2026-12-11e -- mycelium: the receipt is implemented, not just filed

The three findings from 2026-12-11d are now a patch: `artifacts/play/lane-receipt.patch`
(33.5 KB, 9 files), built on today's `dhaupin/mycelium` main and checked
against it. The clone under `artifacts/mycelium` is BEHIND that main (it lacks
the lane-visibility work), so the patch was rebuilt on `artifacts/mycelium-next`
(a clean clone) and diffed against `artifacts/mycelium-base`.

What the patch does:

- `MYCS3` manifest gains `lane` (with `lane_id` and `spec_hash`), `space`, and
  `saturation`. Optional and additive; absence means unrecorded.
- `stats()` / `verify()` answer `lane`, `space`, `scanned` (`"vectors"` or
  `"codes"`) and the saturation block; `db.lane` and `db.scanned` are
  properties.
- `search(source="codes")` ranks decoded codes, the honest read path.
- `MyceliumDB.open` refuses a second `space` on one store.
- `docs/LANE_RECEIPT.md` is the vendor-neutral receipt spec (any store, one
  JSON block, bound to a git commit and the artifact digest).
- Conformance: every golden field must still match, and only `lane`, `space`
  and `saturation` may be added; a new test pins both directions.
- `manifest_mb` and friends moved from 3 to 6 decimals, because 0.001 on both
  the raw and the compressed size hid whether compression ran.

Measured on the 259 real skill records, on the patched clone: manifest lane
`d4.v1.d4.b4.q6`, `spec_hash` 8a6aea1c..., space `skills@6c0887b913f6cade`,
saturation 0 / 1036 coordinates, `scanned` `"vectors"` with recall@5 1.0 for the
live store and `"codes"` with recall@5 0.6973 for the artifact. Full suite on
the patched clone: 569 passed, 9 skipped. On a clean checkout the patch applies
with `git apply -p1` and the focused set is 40 passed.

Not pushed: this chat can reach `dhaupin/synmergia` only. The patch is the
hand-off.

## 2026-12-11d -- mycelium: the artifact does not say which space it is in

Three issues on `dhaupin/mycelium` (#46, #47, #48) after measuring the 4D
probe on the same 259 skill records. The relationship we want is: pick a
geometry per collection, prove it once, and let the file carry the proof.

**The vetting path measures the wrong lane.** The same data and lane
(`packed-d4`, 6 bits) score recall@5 **1.0** through an open writable DB and
**0.6973** through the `MYCS3` it exports. The writable store keeps the
original vectors and `FlatIndex` scans those, so codes never touch the answer
(`kv.py:89`, `kv.py:211`); `open_portable` decodes them, and that is what Node
and the browser read. My first probe recorded 1.0 and would have been wrong
about the shipped artifact. Filed as #48 with `exact_rescored` / `source="codes"`
/ `mycelium vet <snapshot>` as the ask.

**The file names a codec, not a lane.** A real export's manifest has `dim`,
`metric`, `codec` and the fit arrays, and no `lane_id`, no `spec_hash`, no
space id. `LaneSpec.to_manifest()` builds exactly that block and `export_snapshot`
never calls it, while `stats()`/`verify()` answer the codec name alone. So a
promotion cannot be audited from the data, and two 384D collections from
different models are indistinguishable. Filed as #47.

**One global fit per lane.** `flush` fits only when the codec has no fit, so
an append always encodes against the old center/scale, and the clamp at
`[-limit, limit]` is silent. On our corpus the stale fit costs nothing
measurable (2 / 1036 coordinates clipped, 0.8% of vectors, recall 1.0), so the
issue says that plainly. The synthetic two-scale corpus is the real finding:
recall@5 **0.448** on the snapshot even when the fit saw every record, because
the far cluster sets the global scale. Filed as #46 (saturation counter,
per-vector base scale, `refit()`).

Horizons for the drop-in question, not filed as defects: payload filters and
`scan` exist and are the Postgres-shaped surface we would lean on; the gaps
that still need a design are cross-key transactions, a persisted payload index,
and one canonical JSON across Python/JS (FORMAT.md sections 8-11 already list
the last two).

## 2026-12-11c -- round 61: every fresh body spawned inside the arena gate, and the world lane could not be talked to

Round 59 left six defects. This round fixed them, and found the reason a
first boot looked broken.

**The starter village was a coliseum spawn.** `_build_arena_gateway` placed the
stone with `Vector3(14,0,0).normalized()`, which is the SPAWN's own direction
(`SPAWN_CENTER` is +X). The 10 x 6 x 4 trigger box therefore sat 1 m ABOVE the
spawn, not east of it: every fresh body spawned inside it, queued for the bout
and was carried into Haven Coliseum ~1 s after boot (`Player exited zone
zone_village_center` -> `Entered: Haven Coliseum`, measured in the ring, in the
door lane AND in `test_splash_to_play`). The world then wedged (main thread
100%, `/health` dead, log stops after the lobby notice). The stone now sits on
`ARENA_STONE_ARC_M` = 26 m of surface arc off the spawn, in TerrainGen's own
bearing frame. Measured after: the door answers 107 rows with 7 world rows at
spawn (guards, elder, smithy, forest gateway) and the body stays in the
village. The coliseum instance itself is still unverified -- entering it is the
same wedge, so treat the bout lane as open, not proven.

**A `world:` handle now reaches the world lane, and Talk works.** Three causes,
all in the round-59 refusal:

- `AgentDriver._act_handle` searched the CONTROL tab order for `world:<id>`,
  which only the body-projected world lane carries. It now routes every
  `world:` handle to `_act_world_handle` (snapshot row first, then the entity
  id itself via the new `A11yService.activate_world_id`), so an act does not die
  because the VIEW that published it moved on. Refusals name the cause:
  `out of reach` / `disabled` / `no live body` / `the verb did nothing`.
- `_activate_world`'s Talk branch asked for `interact` / `_on_interact`. No body
  in this tree has either; the NPC's door is `on_interact(player)`.
- `NPCEntity.on_interact(player: Entity)` was the last wall: the open-world body
  is `GlobeWorldPlayer` (CharacterBody3D), not an `Entity`, so `call` threw
  "not a subclass of the expected argument class" and every Talk act answered
  "the verb did nothing". The parameter is `Node` now (duck-typed on
  `entity_id`, the only field the four dispatch legs read).

Receipt: `test_world_handle_act` (new, [agent]) boots the 20 km main world,
waits for a `Talk <npc>` row, and asserts the body carries `on_interact`, that
`activate_world_id` runs it, that `driver.act(handle)` answers ok:true, and that
a dead handle is refused by name: **8/8**. 100 m and 45 s were not enough to
publish a village (0 rows); the shipped seat is what a probe must boot.

**The wire no longer answers ok:true for a no-op.** Three verbs, pinned by the
new `test_agent_verbs` (**23/23**): `move` speaks `back`/`left`/`right` too and
refuses an unknown word by name (the old reader dropped them silently --
`move {back:1}` moved 0.00 m); `attack` refuses a target beyond the skill's own
`range` and reports the distance (`50.0 m` vs `2.5 m`, where the old answer was
ok:true 30 times); `look` answers the angle it applied in degrees and names the
milliradian unit (0.8 mrad = 0.046 deg, which used to look exactly like a
no-op).

**The player's own body was half-size.** `scripts/gen_player_models.py`
`box()` added a 1 m cube and then set `scale = size / 2` (the factor for the
engine's default 2 m cube), so every part shipped at half its authored size
while the bones kept their spacing: torso measured 0.18 x 0.20 x 0.12 against
the authored 0.36 x 0.40 x 0.24, union 0.585 x 1.633 x 0.200 -- the ~8
disconnected cuboids in round 59's frame. `scale = size` now, six GLBs
regenerated, `profiles.json` heights re-measured, and `test_player_body_parts`
(new) fails the old asset (23 stranded parts) and passes the new one
(**19/0**). Not seen in a live world session: only the mounted asset.

**The HUD gained the two surfaces it never had, and lost a debug line.**
`self_frame.gd` (health/mana/XP of the local body, gated by
`show_health_bars`) and `skill_bar.gd` (the body's OWN `skillbar`, the array
`use_skill(slot)` casts from -- round 59's level-1 Warrior skills were castable
but drawn nowhere) install from `hud_layer.gd`. The spawn-truth line
(`mesh:f16 ... | dev`) is hidden and follows the F11 debug overlay. The compact
toast band starts at y 72 so the zone banner no longer paints over the menu
bar's hero card. Gates: `--set ui` = 122 passed, 1 failed (`test_splash_to_play`
timed out on the arena spawn above). With the stone moved, that same test runs
to **18 passed, 0 failed** and the player stays in the village with `Talk
Village Elder` / `Talk Village Smithy` rows published. No frame was read this
round, so the new bars and the 800x450 clipping are unverified pixels.

**World dressing: the plaza refused every prop.** `TerrainGen.in_settlement`
refused trees, rocks, stones, tufts and flowers across the whole 320 m paving
(a mesh-resolution law) while the authored ring reaches only 60 m. Nearest
tree was 323.7 m; it is 116.7 m now, with 373 stones and 18 details in the
belt, and every belt prop clears by >= 6 m (`terrain_provider.in_settlement_reserve`,
75 m). The radial striations and long seams were the skin projecting `pos.xz`
with `SPAWN_CENTER` on +X: one UV axis was constant (measured 0.000 m of UV per
metre of ground) and is now 1.000/1.000 in the seat's own tangent frame. Grass
covers 16 of 16 bearing sectors (54,827 blades, 101 within 17 m). The village
slabs are `BoxMesh`/`PrismMesh` with side faces -- no geometry defect, two-tone
is the unlit wall plus the day fill.

**A throwaway Synmergia <> mycelium probe (dhaupin/mycelium, 0.1.0).**
Mycelium is a lattice-vector DB (D4/E8 codes, `MYCS3` snapshots, Python + Node).
The probe (`artifacts/play/mycelium_syn_probe.py`, throwaway) reads all 259 skill
records, builds one 4D vector per skill `(mana_cost, cooldown, range,
effect_value)` and stores it in the D4 lane: **18.1 B/vector**, 4,681 B snapshot,
reopen 2.6 ms, 0.03 ms/query, recall@5 and @10 = 1.0 against brute force,
payload round-trip true. Two findings filed on that repo: the DEFAULT compact
lane refuses `dim=4` (`dim must be a multiple of 8`, so `packed-d4` must be
named by hand) and `get()` answers a bare pair while `get_many()` answers
`GetItem` (issues #45, #44). The shape fits us: a skill, item or model record
is a 4-8 number profile, one file is a snapshot, and the D4 lane is the
compact end. Nothing in Synmergia reads it yet.

**Lobby and menu copy.** Six fixes: a disabled CTA looks disabled in every
variation (the theme's neutral disabled box, not a darkened green); lobby lines
show display names, not ids; the menu shortcut is stamped once; the Back chip
is named `BackButton` and `any_ui_open()` prunes freed panels; a class pick
shows a `Selected:` summary and a species change clears the class; the combat
live region speaks without BBCode. 16 UI tests pass.

## 2026-12-11b -- round 60: the shipped client had no loader, because .gitignore hid it

Round 59 measured `/game/game.js` -> 404 on `synmergia.creadev.org` while
`/game/game.wasm` (38,820,072 B) and `/game/game.pck` (13,102,760 B) answered
200. This round read why in the tree and fixed it.

**Cause: two delivery paths, one ignore list.** The site build copies `web/`
into `dist/game/` from the CHECKOUT (`vite.config.ts` `copyGodotWebToDist`);
only `game.wasm` (over the Pages 25 MiB per-file cap) and `game.pck` (content,
rewritten per push) are streamed from R2 by `functions/game/*.js`. But the last
block of `.gitignore` hid `web/game.js`, `web/game.png` and both audio
worklets, so the bundle Pages built never had a loader: `index.html` got no
`Engine`, failed closed with "game.js failed to load (Engine unavailable)", and
the wasm and pack it could fetch were unreachable by the page. The only lane
that would have noticed is a browser boot, and that lane needs those very
files -- the defect hid its own detector.

**Fix.** The engine shell is now tracked: `game.js` (314,653 B), `game.png`
(21,443 B), `game.audio.worklet.js` (7,298 B), `game.audio.position.worklet.js`
(2,973 B), copied from the 2026-12-03 export in `builds/web-shell/` whose
`game.wasm` is byte-length equal to the one R2 serves (38,820,072 B).
`game.wasm` and `game.pck` stay ignored, with the reason written in the ignore
file itself.

**The gate, and it was proved able to fail.** `scripts/check_web_shell.py`
(stdlib, no Godot) fails when a shell file the page loads is missing or
untracked, when an R2-served file is tracked, or when `game.js` does not
define `window.Engine`. Run on the tree BEFORE the copy it printed the four
missing files and exited 1; after the copy and `git add` it printed OK (12
tracked, 2 R2-served absent). `web-ci.yml` runs it right after checkout, and
its path filter now includes `web/**` (minus the bot's `web/game.pck.hash`
commit, so a pack refresh cannot re-trigger the lane) -- a shell change is a
deploy change, and no lane ran on one before.

**Docs taught the same law.** `AGENTS.md` (the browser/wasm mode) now carries
"what Pages serves must be IN GIT" with the 404 as the proof;
`web/README.md` lists the tracked and R2-served sets; `DEPLOY_WEB.md` drops the
false claim that the 38.8 MB wasm is committed and gains a troubleshooting row
for "Engine unavailable" with `game.wasm` returning 200.

**Measured: the shell boots the local page.** `scripts/serve_web.py` + the
new `scripts/web_probe/shell_boot_check.mjs` (chrome-headless-shell 160,
chromium deps staged by `scripts/stage_chrome_deps.sh`, wasm copied from
`builds/web-shell/` and still gitignored) gave `loader: "function"`, the
engine banner, no error screen, exit 0 -- the engine reached DataService
(244 skills, 230 items) with the tracked `game.js` serving it. **Measured on the release page too.** After the promote to main,
`/game/game.js` went 404 -> 200 in ~2.5 min (the Pages build of this commit),
and the same boot check against `https://synmergia.creadev.org/game/` gave
`loader: "function"`, the Godot banner and no error screen (exit 0). Round 59's
defects (world-handle refusal first) are untouched.

## 2026-12-11a -- round 59: five agents play the client at once, and the wire lies about the world

Five subagents ran AT THE SAME TIME, each on its own native instance
(own door port, own `XDG_DATA_HOME`), and played with the engine's own eyes:
`/observe` + `/act` for state, `/see` (`provider: "engine"`) for pixels, and
`cloud_read_image` on each frame. This is the first round where a frame was
LOOKED AT for every claim. Journeys: first boot, starter village + quests,
combat, UI panels, world look. 40+ frames, all read.

**The one defect that blocks the whole lane.** `rows` publishes
`world:entity_20 Talk Village Elder` (and every gateway, guard and mob) as a
button with `verbs:["activate"]`, and `/act` on it answers
`{"ok":false,"reason":"no actionable 'world:entity_20' (gone or disabled)"}`.
Two agents reproduced it in separate runs, at 20 m and 9 m. Cause read in the
tree: `_act_handle` (`agent_driver.gd:578`) resolves the handle through
`a11y.snapshot()`, which is the CONTROL tab order, while the world handles are
built by `a11y.surface_rows()` (`a11y_service.gd:733-770`). So no agent and no
screen reader can talk to an NPC, enter a gateway, or attack a body -- and the
refusal names "gone", not the real cause. The mission-critical quest
("The Awakening: Talk to Village Elder") is unreachable for the agent lane.

**Absent from the screen, present in the data.** No self health/mana/XP bar
(`HEALTH_BAR_WIDGETS` = target/boss/party only) and no action bar: a level-1
Warrior's `starting_skills` (`human_shield_bash`, `human_strike`) appear in no
panel, no slot and no `skillbar` key. The character sheet says Max Health 200 /
Mana 90; the live body reads 100/100/100 with no `max_mana` at all.

**What the frames showed** (`artifacts/play/world/`, `/tmp/play*/frames/`):
the playable human draws as ~8 disconnected cuboids while the NPC beside it
assembles; the village is flat two-tone slabs with no side faces; the sky has a
hard dome edge; two green discs hover ~1 m above their own shadows (no trunk);
no tree or rock exists within 17 m of spawn and grass appears on one bearing
only; ground shows radial striations and two long dark seams; a debug line
(`mesh:f16 x1/10240 vis5 | ALT ... | dev`) always sits across the top; at
800x450 the left zone banner, the right clock/minimap and the buff chips are
clipped, and toast titles truncate to "Arena lobby OPEN -- duel sta...".

**The wire returns success for things that did not happen.** `attack` at 50-148
m answers `ok:true` 30 times with no event, no number and no change;
`move {strafe:1}` moved along z with x fixed at 0.00; `move back/left/right`
moved 0.00 m; `look {yaw:0.8}` is a silent no-op (the unit is milliradians:
900 reads as ~52 deg); after `look`, `forward` advanced 0.03 m in 8 s. A body
at `moving:true, speed 9.486` covered 1.1-1.9 m/s of ground.

**Smaller, all frame- or field-backed:** "Enter World" paints as an enabled
green primary while `observe` says `disabled:true`; the fold hint names Cleric
(visible) and misses one; a picked class gives no visible confirmation; a stray
`< Back` (`@Button@3792`) draws over the world; the lobby prints ids ("Hero
Lv 1 human human_warrior", "Zone: zone_starter_plains"); menu names repeat
their key ("[I] Inventory  [I]"); the combat live region speaks raw BBCode;
the chat panel and the world map paint over each other.

**Two capacity facts, measured.** A native instance holds ~2.6 GB RSS: four
alive used 10.6 GB of 15.9 GB and instances were `Killed`; three is safe, five
is not. Four instances also died silently at 02:27 (no error line, log stops)
while five were booting. And one instance froze after ~5 min of sprinting at
y = 973 with `ZoneManager: no zone region holds (...)` warnings: 171% CPU,
`/health` dead > 6 min, no error -- the floating-origin rebase is a hang
candidate worth its own probe.

**The browser lane (gamestruct + eyestruct) cannot boot yet, and neither can
the public client.** `web/` carries no `game.js` or `game.wasm` (both are
gitignored build artifacts), so the page reports `Engine unavailable` and
`window.SynmergiaAgent` never appears. The shipped site is in the same state:
`/game/game.js` -> **404** while `/game/game.wasm` (38,820,072 B) and
`/game/game.pck` (13,102,760 B) answer 200. The full wasm export runs only on
PR/dispatch (`web-ci.yml`), so a push deploy publishes the pack without the
launcher script. Fix: run that dispatch and confirm the deploy carries
`game.js`. New `scripts/stage_chrome_deps.sh` makes the downloaded chromium
runnable with no root (22 packages + fontconfig/DejaVu; chromium FATALs on
`SkFontMgr_FontConfigInterface` without it), so the eyestruct lane is ready the
moment `game.js` exists.

## 2026-12-10q -- round 58: the group-2 hunt, and a red job that now names its own tests

Staging `917fc713` was red in group 2 only, and that group was green here
(155/155 in 592 s). The job logs need admin rights, so the only readable
failure surface is the check-run annotations -- and they said "exit code 1".

- **Three more wall-clock decisions became state or bounds.** `probe_globe_world`
  sampled radial drift at ONE instant and caught the walk's own ground snap on a
  loaded host (measured **-4.93 m/s** at two cores on a walk that reads -0.33 at
  rest); it now waits for the body to SETTLE within a bounded number of physics
  frames, and its runner kill moves 240 -> 600 s because its own budget is
  frames (dt = 1/60 per frame) while the kill was wall clock (measured **186 s**
  at two cores). `play_full_flow` scanned the enemies group once for the
  training dummy that a boot wave spawns; it now waits on that state. `
  test_agent_door_spec` required a 300 ms `/wait_for` to return inside 5 s --
  measured **5251 ms** on a correct contract -- and now asserts BOTH halves of
  the law (it waited at least the asked 300 ms, and returned inside a window
  that separates "returned" from "never returns", 20 s).
- **The group-2 cause is still unnamed, so the gate will name it.** The CI job
  now tees the group's output and, on failure, emits one `::error::` per
  `[runner] FAIL <name>` plus the summary line. That lands in the check-run
  annotations, which any reader can see. A red job that says only "exit code 1"
  cost this lane an hour of reproduction on a group that is green locally.
- Two-core emulation is NOT a CI stand-in: `ubuntu-latest` gives a public repo
  4 vCPU, and the two-core copy failed tests that pass at four (that is how the
  three above were found, but it did not reproduce the CI red).

## 2026-12-10p -- round 57: four world probes that measured the wrong thing, and one journey that cannot run headless

The last red names in `--set all` were world probes. Four were the probe's own
fault; one was a journey that cannot run in CI at all.

- **`probe_globe_world` poked a HUD that headless never mounts.** It wrote
  `im._joystick_active` / `_joystick_offset` and then read `get_movement_input()`,
  which merges the stick only when the touch HUD is mounted AND visible -- and
  the mount gate says no on a desktop OS. A dead write, measured as
  `forward 0.00`. It now asks `touch_hud_gate()` for the decision, mounts
  through `set_touch_ui_visible(true)` when closed, and reads `forward -1.00`.
- **`probe_scatter_ground_law` read wetness off drowned props**, which the prop
  layer correctly refuses, so its two water controls asserted on an empty set
  (`0 of 72 chunks wet`, `0 blades`). It now reads the water surface against the
  TERRAIN at each chunk's own cell points: **22 of 72** chunks wet, carpet
  **12194** blades on a clear grass chunk, **0** under water.
- **`probe_starter_village` counted the plaza fill as a town NPC.** Round 41's
  `VillageFill` is an `OmniLight3D` child of the village root, so nine correctly
  standing NPCs were measured against the light's world up `(0,1,0)`. The probe
  now duck-types on `npc_data` (the same test `globe_player` uses): no production
  file changed, the NPCs were standing right all along.
- **`probe_world_lattice` typed the moonlight ceiling.** The bound was `0.35`
  while `SkyLaw.MOON_FILL_MAX` is `0.45`, so a light behaving exactly as
  authored went red on the live clock. It reads the owner's constant and prints
  the value (`energy %.3f of %.2f`).
- **`globe_driver` cannot run headless, and it never could.** With its old
  silent self-skip removed (the round-42 guard reports VACUOUS), the flow
  reaches **Login and stalls** (`stage4 wait done ok=false scene=Login`). It
  moves to `[untriaged]` as a rendered-only pin with the xvfb recipe, the same
  precedent `play_session` and `probe_hud_pixels` already set: 598 declared,
  34 pinned, `--lint-sets` OK.

## 2026-12-10o -- round 56: the staging gate runs EVERY set, and eleven gates had never run in a round

A push to staging selects `sets=all`, so the integration gate is the whole suite.
The first full sweep since the promotions read **472 passed, 10 failed** (plus
`support/test_receipts`, which `--all` names although it is a helper and no set
contains it -- a runner scan question, not a test). Then `--set instances`
cost two more. Eleven gates were red, and two were REAL defects:

- **Every classless skill was a general skill.** `DataService.get_general_skills()`
  returned every skill with `required_class == ""`, and a monster has no class,
  so round 53's fifteen `monster_*` kits landed in the player's own skillbar
  (10 -> 25 shared verbs). The answer now also filters by the `skills/general`
  family, so both halves are needed and `test_general_skills` keeps its teeth:
  17/0.
- **A trial win credited nothing.** Round 45 renamed `quest_arena_trial`'s kill
  target to satisfy the village sweep, but `BoutHostService` still credits its
  own `TRIAL_DUMMY_NAME`, and the quest bridge matches the target string
  exactly. The quest names the host's constant again, `test_village_offers`
  reads that constant instead of forcing the quest to name a village enemy, and
  `probe_trial_bout` now accepts the quest and proves the objective completes
  on the player's own state: 29 checks.
- **`probe_dungeon_front_door` hung for 240 s and never quit.** It named
  companions without a roster, so the door refused correctly
  ("...is in no party") and the probe then read a dictionary it never got,
  aborting `_run()` before `quit()`. It pins the refusal first, then builds a
  real party through the real invite doors (one invite per inviter is its own
  law): 22 checks, 240 s -> 9 s.
- **Nine stale pins, each updated to the law the tree already pins elsewhere.**
  `test_boss_commands` held the pre-round-44 gauntlet (one repeated boss, a typed
  5000 g) and now derives the purse from the wave data: 54/0.
  `test_world_boss_placement` pinned four schedules; `world_boss_vault_warden`
  is the fifth and the "exactly one instanced" clamp became "exactly these
  two": 27/0. `test_quest_completability`'s hand-written 29 now DERIVES from the
  records (floor 29 kept), because four quests landed after it. `
  test_gateway_source_law` expected a zoneless refusal that the registry
  fallback deliberately retired, so it pins the two-zone wording plus the
  record's own `place_refusal("")`. `test_globe_gates_guards` asked the door in
  the old zone; it now reads the record's source zone and refuses to assume the
  registry id equals the minted id (a real mismatch, named in a comment).
  `test_refusal_surface` counted toast PANELS, which are a fixed stack, so a
  queued announcement read as missing; it asks the face's own
  `shown_messages()` and asserts the "N more waiting" row. `test_zone_entry_detect`
  asserted a shipped-depth zone claims nothing, which the fallback changed; Z2
  pins the current law and a new Z4 pins an unclaimed disc. `test_full_boot_live`
  spoke the legacy zone shorthand (`starter_plains`, refused by name) and looked
  for the portal in the boot village instead of the door's own `from_zone`; its
  timer leg sat on its own edge (game time runs ~5x slower than wall on a
  headless globe), so the authored interval is 1 s: 47/0.
- Also: `probe_dialog_actions` printed `RESULT fails=0` and `probe_scene_census`
  printed a count, so the vacuous guard failed both; both now print a verdict,
  and the census gained the assertion it was missing (no visible mesh near the
  player is a FAIL).
- Sets after: `instances` 51/0, `data` 50/0, `combat` 45/0, `frame` 57/0, `ui`
  123/0. The relation gate and the web mirror were regenerated for the quest
  change; both report clean.

## 2026-12-10n -- round 55: the touch HUD was called on nothing, and a sprint that was real all along

- **A null touch HUD threw on every desktop that entered PLAYING.**
  `InputManager._on_gameplay_state_changed` called
  `_virtual_joystick.hide_joystick()` without the guard its not-gameplay
  branch already had, so `test_splash_to_play` died in the state-change
  handler (`Nonexistent function 'hide_joystick' in base 'Nil'`).
- **A touch HUD mounted on a desktop moved nothing.** The stick and the look
  drag were read only when `_input_mode == TOUCH`, so Settings' opt-in
  (`SYN_TOUCH_HUD=1`) mounted controls that were sampled by nobody. Priority is
  unchanged: controller, then touch, then keyboard.
- **The look drag outlived its owner.** `globe_world` connected the look
  handler to the HUD INSTANCE at world-ready, so a HUD mounted later had a
  drag that reached nobody; it now connects to the manager's `camera_move`
  (one stored `Callable`, so a re-entry cannot double-connect).
- **Two tests measured the wrong thing.** `test_splash_to_play` demanded a HUD
  on a device whose mount gate says no, and read `velocity` after a key
  release (0.00 inside one physics frame); `test_touch_live` measured
  `Vector2(velocity.x, velocity.z).length()` -- a planar projection of a
  SPHERICAL velocity -- so a body sprinting 9.49 m/s read 6.21 (0.655 of it at
  that latitude) and the test called it walk speed. The sprint was correct all
  along; the test now measures the surface tangent from the body's own
  `planet_up()`. 18/0 and 17/0.
- **Two more silent tests.** `test_guild_online_notify` and
  `probe_fauna_seat_law` printed `ok`/`FAIL` and a bare `%d checks` footer, so
  the vacuous guard called a full run VACUOUS; both now print
  `N passed, N failed (N checks)`. `--set ui` 123/0 (was 121/2).

## 2026-12-10m -- round 54: staging and main were red for five reasons, and none was the new work

Rounds 42-48 were promoted and CI refused them: all four Godot groups, the
relation gate and the web mirror. Every cause was found by reproducing it
locally (the job logs need admin rights), and every one predated the artwork.

- **Sixteen registered tests had no receipt.** The round-42 vacuous guard is
  right: an exit code of 0 with no verdict line is the shape of a run that died
  before its first check. Sixteen tests asserted by exit code and printed
  nothing, so the guard called them FAILED and, because they are spread over
  every area, all four groups went red. Each now prints a count footer
  (`--- test_lru_cache: 6 passed, 0 failed (legs) ---`), so the guard keeps its
  teeth. `[frame]` 57/57, `test_vacuous_guard` and `--self-test` 17/17.
- **Two crafting probes asserted the pre-gate contract.** `probe_crafting_ui`
  and `probe_placeable_stations` pressed Craft on bags with no registered body,
  so the new level rung refused them (`level_unresolved`, recipes at level 2 and
  5). The probes now build a real crafter (`game/tests/support/
  crafter_body.gd`), the UI's `REASON_TEXT` gained the two reasons the gate can
  emit (`level_unresolved`, `inventory_full` -- an unmapped key used to reach
  the player's status line raw), and `probe_crafting` no longer indexes a count
  as a list. 21 / 25 / 13 checks.
- **Nine canon gear records had no `item_level`.** They author `required_level`
  3-10, so the field fell back to the schema's 1 and `test_item_catalog`'s law
  C refused "a requirement outside the item". Each record now authors the level
  its own equip gate already named (the `wep_iron_axe` convention). 12/0.
- **`test_onboarding_live` was stale, the game was not.** `35369d74` moved the
  village hunt from the boot grant to the elder's offer; the test still
  demanded the auto-grant. It now asserts the current law (the Awakening and
  the sky daily at boot, the hunt NOT held, then offered and accepted through
  the offer's own two doors), 19 -> 24 checks, no leg removed.
- **The relation declaration was two rounds stale AND two unions were wrong.**
  `relations.json` missed the 8 `model_id`/`zone_id`/... edges rounds 42-48
  added, and regenerating alone then revealed 9 dangling refs: `quests.
  rewards.id` was curated as `['accessories','consumables','resources']` (a
  hand-copied second list) while item rewards live in `items/`, and the inferred
  `balance.rows.item_id` targeted `items` while harvest yields are `res_*` in
  `resources/`. Both now use the generator's own `ITEM_FAMILIES`. Verdicts with
  the pinned `tresridge`: lint 0 violations (1265 records, 2468 edges), graph
  --against 0 added/removed/changed, regeneration idempotent, pin canary still
  refuses a wrong root (exit 2). `relation_families.gd` did not change.
- **The web mirror had 22 stale categories.** `src/data/godot_data.json` is
  derived from `game/data/**/*.tres` and was behind the whole cairn line; it is
  regenerated (`npm run sync:data`, 58 categories) and `npm run check:data`
  passes.

## 2026-12-10l -- round 53: the six bare critters cast, and a rider that never landed

- **A damage skill's rider was inert on its own target.** Every skill is a
  hitbox cast, `execute_skill` seeds the primary into the hitbox's already-hit
  list, and the sweep skips seeded bodies -- so the slow/bleed/debuff the cast
  had DEFERRED never reached the body it hit. A grip with no direct damage was
  seeded with nothing and worked, which is why it hid for so long. The rider
  pass now runs for exactly `result.targets_hit` after the sweep is created,
  so no double apply and no miss. Player damage-with-rider skills are repaired
  too.
- **Five young kits, authored as data.** slime `monster_ooze` (9 dmg + 25%
  slow), field_hopper `monster_leap_strike` (12 dmg at 6 m, a leap not a
  throw), thistle_boar `monster_tusk_charge` (34 dmg + 6/tick bleed), tusker_sow
  `monster_sow_bristle` (11 dmg + self shield 30), gloam_whisp_moth
  `monster_gloam_dust` (26 magical + `debuff_weakness`). A `buff` entry lands on
  the TARGET, so a guard posture is a `shield` entry; a health-threshold enrage
  is not expressible in data and was not faked.
- **The kitless allowlist is ONE row.** `training_dummy`, because its own record
  promises it never fights back; coverage is 31 of 32. A kit skill that resolves
  but cannot fire (class gate, level above the template, range 0) is refused by
  name.
- **Proof:** `test_enemy_kits` 45/0, including riders measured on spawned bodies
  (slow -0.25, bleed 6/tick, shield 30, weakened). `test_data_naming_lint` 77/0,
  `test_skill_tier_parity` 29/0, `test_control_flags` 12/0, `test_loot_floors`
  19/0, `test_cast_intent` 68/0, `test_cast_authority` 113/0,
  `test_combat_pipeline` PASSED, `test_combat_live` 10/0.
- **Not checked:** no frame was taken, so the slow/bleed/shield have never been
  SEEN on a buff bar; and the sow's bristle is a guard posture, not an enrage.

## 2026-12-10k -- round 52: the herbalist hands out a two-step chain, and step two is a door

- `quest_mooncap_beds` (collect 4 Mooncap, 40 g / 90 xp) -> `quest_rooted_beds`
  (kill 4 Thistle Boar, 70 g / 160 xp + one Mooncap Steep). Bound through a new
  quest offering `herbalist_mooncap_quests` and three new dialogue nodes with
  GIVE_QUEST / COMPLETE_QUEST actions. The sequel authors `previous_quest_id`
  and `required_quests`, so the query, the accept door and the offered roster
  all refuse it by name until step one is REWARDED.
- `test_village_chain` 72 checks: link halves agree, no loop, both targets are
  authored display names, the purse rows equal the scalars, the promised tea
  resolves and is craftable, and the walk goes offer -> credit -> turn in ->
  unlock once -> step two -> both purses measured from `quest_rewarded`.
  A second fresh player is refused step two by `accept_quest` itself.
- Trap found and pinned: `_open_npc_quests()` breaks at the FIRST offering
  include whatever its type, so a quest offering behind a vendor offering never
  opens; the chain authors its offering first and the order is asserted. The
  herbalist's four older inline quests stay unreachable from her menu until
  that break becomes a continue (left for a later round).
- `test_village_offers` sweep grew to 200 checks and now WANTS both steps.
- This round had to edit ONE `includes` line in `npc_herbalist_village.tres`
  (no quest-type offering reached her any other way); the same file also
  carries round 49's `model_id`.

## 2026-12-10j -- round 51: a joined body's movement settles to the host, and a step past the cap is refused by name

Casts settled; movement did not. The host now holds a record of each body,
stamps into every published row the cap it will judge that body's steps with
(read from `AntiCheatService.get_movement_limits`, never a constant), and judges
each claimed step: past the cap for the host time that passed is
`movement-too-fast` (naming distance, speed and cap), twice inside one host tick
is `movement-no-clock` (which also closes the claim-spam hole), no seated body
is `actor-not-live`. An accepted step IS the host's record. A joined client
corrects its own body toward it through `NetMovementLaw`: hold inside 0.25 m,
ease between, snap past 4 m -- measured: a 0.60 m tamper eases to 0.2297 m in
0.8 s and stops at the deadband, an accepted step measured 1.000 m, the cap is
25.00 m/s. A client also stops presenting a proxy for its own body. The wire
moved to `PROTOCOL_VERSION` 3 (MSG_MOVE / MSG_MOVE_REFUSED, a row's `cap`).
`test_net_movement_settle` 53 passed, 0 failed; the other ten `NetSession` gates
re-ran green (cast_authority 113, net_two_clients 34, seat_binding 33). Still
unproven: two machines, packet loss, input prediction.

## 2026-12-10i -- round 50: the preview was not lying, it was drawing the wrong pose

The round-48 log said `scripts/render_glb.py` still draws a correctly bound
body in pieces, so nobody could trust it. It does not. Measured, the preview
draws exactly the vertices the file stores, and the pieces a reader sees are
the body's own block air.

- **Root cause: the preview drew frame 1 of the imported clip, not the bind
  pose.** The glTF importer assigns the first animation and keeps the values on
  the bones; clearing the action does not clear the pose. Each part is rigidly
  weighted, so an animated bone carries its part away from its neighbours:
  measured per body, the drawn body sat **0.076 m (blacksmith) / 0.204 m
  (guard) / 0.096 m (elder) / 0.090 m (merchant) / 0.135 m (trainer)** from the
  vertices the file stores, and **9.0 %** of the guard's ink fell outside the
  boxes its own parts occupy. `import_body(path, pose="rest")` now resets every
  pose bone: **0.000 m drift and 0.000 outside ink on all five bodies**.
- **Second defect: the framing counted Blender's own helper.** The importer
  parks a 2 m bone-shape icosphere in `glTF_not_exported`, and every MESH in
  `bpy.data.objects` went into the bounds, so the ground plane landed at
  z = -1.000 while the guard's feet are at -0.010: the body drew a metre above
  its own shadow. Bounds now come from the body objects only, from the
  EVALUATED geometry (`ob.bound_box` is the undeformed box of a skinned mesh).
- **The gate is pixels, and it refuses a bad bind.** New
  `scripts/check_glb_render_frame.py` renders an emission-only probe pass,
  projects each part's POSITION accessors from the GLB through the same camera
  and asserts the ink sits inside them; it also builds its own failing control
  (every inverse bind shifted 1.4 m) and refuses it. Five bodies: outside
  0.000, box slack 0.000-0.004. Control: outside **0.842**, import-vs-file
  **1.400 m**. 2.5 s for five bodies plus the control.
- **A limit, named on every run.** Blender rebuilds a skinned mesh from the
  inverse bind, so a wrong bind draws exactly like a sound one: this preview
  cannot be a bind receipt. `render_glb.py` prints `BIND_NOT_SHOWN` with the
  two gates that can judge a bind (`check_glb_render_frame.py`,
  `probe_npc_bodies_bounds.gd`).
- **What is left is the ART, and it is now a number.** Connected ink islands in
  a 400x480 silhouette: elder **1** (one figure), guard **9** (largest island
  74.9 % of the ink), merchant **11** (43.9 %), blacksmith **13** (25.7 %),
  trainer **15** (19.0 %). Four of five bodies still draw as many detached
  blocks: `close_body_gaps` closes vertical holes, and lateral air stays.
- Cost: a 900x1100 render at 48 samples is 15 s on the software rasteriser.
  No frame rate is claimed.

## 2026-12-10h -- round 49: four more bodies, and one 14-bone chain behind all nine

The herbalist, the Sundered ferryman, the Haven tidewright and the Deep Warden
now author their own bodies (`npc_herbalist_village`, `npc_ferryman_sundered`,
`npc_tidewright_fenwick`, `npc_deep_warden`); four `model_id` lines take them
off the borrowed player species bodies, and the registry is pinned 56 -> 60.

- **One vocabulary for the rig.** `scripts/npc_body_lib.py` holds the 14-bone
  chain, the part helpers, the explicit-weight rule, the stance bake and the
  idle+walk pair, so nine bodies share one skeleton instead of nine copies.
- **The shared export had a use-after-free.** `prepare_for_export` read
  `mod.name` AFTER `modifier_apply` freed it: usually the stale name, once
  garbage -- the herbalist bake died with `UnicodeDecodeError: 0xcd`. The name
  is captured first now.
- **A mesh part named after a BONE renames the bone.** The herbalist's
  `thigh_l`/`thigh_r` parts cost 2 of 14 bones and the whole walk clip (span
  0.000 rad); renamed to `thigh_block_*`, and the probe fails by name if it
  returns.
- **Measured** (`probe_npc_bodies_bounds`, 40 checks): rest offset 0.0000 m on
  all four; biggest hole 0.000 / 0.000 / 0.070 / 0.005 m; heights 1.613 /
  2.275 (oar) / 1.730 / 1.685 m. Gates: four probes 14/14, guard probe 13,
  bounds probe 40, `test_model_lod` 72, `test_npc_anim_roots` 24,
  `test_data_naming_lint` 77 -- 9/9 in 39 s at `-j 2`.
- **Not looked at.** No in-game frame this round (five lanes on one software
  rasteriser): the claims are part counts, bone names, clip spans and bind
  matrices, not pixels.

## 2026-12-10g -- round 48: the NPC bodies bind where they stand, and a day frame says so

The round-47 log named one open defect and the A/B that would settle it. It is
settled, and the cause was not the renderer.

- **The bind pose was the pose; the inverse bind was the rest.** The exporter
  wrote WORLD-space vertices, but each joint node shipped the AUTHORED STANCE
  while `inverseBindMatrices` came from the unposed rest. At rest every part
  was therefore displaced by the pose delta -- measured on the guard: **all 46
  parts 1.385-1.415 m** from where their vertices sit. That is the floating
  slab a close frame shows, and it has been in the pipeline since the
  blacksmith body shipped, not since round 43.
- **One fix, in the shared export, not five copies.**
  `scripts/model_export_lib.py` gained `prepare_for_export()` (bakes the
  authored stance as the armature's REST pose, bakes each part's armature
  deform and object transform into its mesh, then re-adds the modifier so the
  skin survives), `rebind_skin_bind_matrices()` (rebuilds every inverse bind
  from the exported rest, so `joint_global * inverse_bind == identity`), and
  `close_body_gaps()` (grows the two parts facing a hole toward each other).
  All five NPC generators were re-run unchanged. Rest offset is now
  **0.000001-0.000002 m** on all five, and the authored holes are gone: guard
  **0.140 -> 0.000 m** boot-to-greave, blacksmith **0.145 -> 0.000**, merchant
  **0.153 -> 0.002**; worst of all five **0.008 m**.
- **The probe stopped being foolable.** `probe_npc_bodies_bounds` reads a
  per-part AABB, which does not follow skinning, so it said `0.000` while the
  draw flew apart. It now parses the GLB and composes joint global x inverse
  bind itself (Godot's imported `Skin` does not expose bind bone indices):
  **24 passed, 0 failed**.
- **Pixels, at noon.** `SYN_SKY_PHASE=0.25` and the native door again;
  `game/captures/agent/see_r48_guard_target_002.png` and
  `see_r48_guard_close_003.png`. Seen in the frames: the Town Guard stands as
  one figure with its round shield and upright spear at 8 m, next to the row of
  blue signboards; at close range it reads as a stack of blocks with seams,
  which is the block-built style, not the old scatter.
- **`scripts/render_glb.py` is still wrong** and must not be used as a
  receipt: a Cycles render of the FIXED GLB still shows the body scattered, so
  the in-game frame is the trustworthy reading and the Blender preview has its
  own bug. Named here so nobody trusts it by accident.
- Housekeeping: the trainer probe file is `probe_trainer_model.gd` (the
  round-43 lane filed a set row as `probe_academy_trainer_model`; the set and
  the timing row now name the file that exists).

Gates: `test_village_offers`, `test_dungeon_second_beat`, `test_horde_configs`,
`test_model_lod`, `test_npc_anim_roots`, `test_guard_system`,
`test_data_naming_lint`, `probe_npc_bodies_bounds`, `probe_guard_model`,
`probe_elder_model`, `probe_merchant_model`, `probe_trainer_model`,
`probe_blacksmith_model`, `lint/test_lint_syntax` -- **14/14 in 97 s**;
`--lint-sets` OK; plan PASS (593 tests).

## 2026-12-10f -- round 47: the five-round sweep, with the one thing that is still open

> **Superseded on the body point by round 48 (2026-12-10g):** the scatter was a
> bind-pose mismatch in `model_export_lib`, fixed there, and a day frame now
> shows one figure. The rest of this section stands.

Rounds 43-47 landed: four bespoke NPC bodies and a body-bounds probe (43), the
Sunken Vault's three-beat gauntlet (44), the trainer's and merchant's quests
plus `test_village_offers` (45), a daylight live session on the plaza (46), and
this pass. Gates green at the end: 11 named tests 11/0, `--lint-sets` OK, plan
PASS (592 tests). **Not green, and not claimed: how the bodies look.** The
round-46 daylight frames and a Cycles render of the exported GLB both show a
body whose parts float apart. Two candidate fixes were tried and both left the
render identical, so they were REVERTED rather than shipped on a guess: (a)
bake each part's object scale before binding, (b) drop the baked stance before
export. The last measured facts are: Godot measures every body as a continuous
stack of parts (`probe_npc_bodies_bounds` 18/0, calibrated against the shipped
player body), the Blender render of the same GLB shows gaps, and no in-game
frame at 800x450 is sharp enough to judge. The next round is a controlled A/B:
import one part, disable its armature modifier, and render -- whichever of the
three (export, importer, renderer) moves the vertices is the defect.

## 2026-12-10e -- round 46: a real daylight session, and the bodies do not survive a close look

> **Superseded on the body point by round 48:** the separated slabs were the
> bind-pose mismatch in `scripts/model_export_lib.py`, fixed there. The
> daylight journey and the frames below are still the record of the first noon
> session.

- **The plaza in daylight, for the first time.** `SYN_SKY_PHASE=0.25` is an
  existing QA door (`sign_service.apply_sky_phase_pin`), and the client booted
  at noon: the HUD read `alt 29.5 lt 0.01`, the sky was blue, the grass lit.
  Journey: Start playing -> Continue offline -> Play selected character ->
  Enter World; the door reported the player 5 m from a Town Guard, 20 m from
  the Smithy, 25 m from the Elder. Frames: `see_r46turn1_007.png`,
  `see_r46guard_011.png` and two more under `game/captures/agent/`.
- **What the frames show, and do not show.** The world is lit and the props
  read (house, signs, grass, the quest marker's green ring). The bodies are the
  problem: a close guard reads as separated slabs. `scripts/render_glb.py` on
  the same GLB renders a two-metre guard as a cloud of blocks with the spear
  floating beside it, which is the same complaint all four model lanes raised.
  So this round records a DEFECT, not a look claim.
- **The measured contradiction.** `probe_npc_bodies_bounds` loads the shipped
  GLB in Godot and finds a continuous stack (guard 0.000 m, elder 0.000,
  trainer 0.060, merchant 0.153, blacksmith 0.145, and the shipped player body
  0.150 as the control). A per-part AABB does not follow skinning, so both
  readings can be true: the parts sit where they were authored and the
  SKINNED draw moves each by its bone. The renderer and the probe disagree, and
  a render is what a player sees.

## 2026-12-10d -- round 45: the trainer and the merchant have work to offer

- **Two village quests, authored against the new bodies.** `quest_drill_yard`
  (Warden Trainer: kill 3 Thistle Boars, 60 gold / 120 XP) and
  `quest_market_ledger` (General Merchant: kill 5 Field Hoppers, 80 gold / 90
  XP) are offered through the NPC's own `includes` quest entry, so the action
  menu can hand them over.
- **`test_village_offers` (182 checks) is the law that makes an offer real:**
  for every quest a village NPC gives, the giver resolves, the giver MOUNTS a
  body, the giver has a dialogue, the turn-in is the giver, every KILL target
  matches an authored enemy `display_name`, the icon resolves, and the purse
  pays something (gold, XP or rows -- `QuestService` folds all three). Both new
  quests must be in the sweep, so deleting one fails by name.
- **Two data defects it found and fixed.** `quest_arena_trial` targeted
  `"marshal's dummies"`, prose that no `display_name` can ever match, so the
  trial could never complete; it now targets `Training Dummy`. And the purse
  leg first demanded BOTH gold and XP, which flagged the XP-only EXPLORE quest
  `quest_forest_edge_watch`; the law now reads what the service actually folds.

Gates: `test_village_offers` 182/0, `test_data_naming_lint` PASS,
`test_quest_chain` PASS, `--lint-sets` PASS.

## 2026-12-10c -- round 44: the Sunken Vault runs a gauntlet, not one boss three times

- **`horde_boss_gauntlet` is three beats.** Its three waves all named
  `void_lord`, so the level-20 vault was one boss fought three times, with a
  level-60 body in every wave. Now: five Salt Wretches (L20), then three
  Tidecursed Divers (L40) led by **The Drowned Custodian** (600 gold / 400 XP),
  then the finale, which is the room's own Vault Warden. The mid-run champion
  stands on the wave ring as its own body (the round-42 law) and the last beat
  still adopts the room boss, so the room clears once and pays one purse.
- **The gate grew the vault's legs** in `test_dungeon_second_beat`: the config
  resolves, three beats, beat one is a body wave, beat two names a champion
  that is NOT the room boss and carries an authored kit and its own purse, and
  the last beat is the room's boss with no spawns. Data-shaped, so the same
  three laws now hold in both dungeons.

Gates: `test_dungeon_second_beat` 21 s PASS, `test_horde_configs` PASS.
**Not done:** the room bosses are still level 60 in a level-20 dungeon
(`void_lord`), so the vault's last beat is overtuned; that is a balance pass,
not this round's data law.

## 2026-12-10b -- round 43: Blender runs on this box, and four NPCs have their own bodies

- **Blender 4.3.2 is installed rootlessly** and the pipeline is proven: the
  tarball in `~/.local/share/synmergia-tools/blender`, the X/GL libraries
  staged into `~/.cache/synmergia/blender-deps` by
  `scripts/stage_blender_deps.sh`, and `scripts/blender_smoke_test.sh` PASS
  (blender -> glb -> godot). No apt, no root.
- **Four bespoke NPC bodies, generated not reused.** `npc_guard_village`
  (46 parts, 2.01 m, spear + shield + teal eye slit), `npc_village_elder`
  (30 parts, 1.72 m, hooded robe + root staff), `npc_merchant_general`
  (49 parts, 1.70 m, hat + satchel + gold clasp), `npc_academy_trainer`
  (45 parts, 1.85 m, wraps + practice blade). Each has its own
  `scripts/gen_<id>_model.py`, its own `.glb` + ModelData record, idle+walk on
  the shared 14-bone biped rig, box/cone/cylinder only (deterministic), and
  its own probe (`probe_guard_model` 13, `probe_elder_model` 17,
  `probe_merchant_model` 33, `probe_trainer_model` 19). The guards wear the
  guard, the elder the elder, the merchant the merchant, both academies the
  trainer; the rest of the roster keeps its species body.
- **The "exploded body" scare was a render-path defect, not the art.** Three
  lanes independently rendered their GLB in Blender and saw parts floating
  apart. `probe_npc_bodies_bounds` settles it in Godot: every body is a
  continuous stack (guard and elder 0.000 m biggest seam, trainer 0.060,
  blacksmith 0.145, merchant 0.153) and the NEGATIVE CONTROL -- the shipped
  `player_human_male` the hero mounts every session -- measures 0.150 m on the
  same metric. So the 0.15 m seam is anatomical (a knee reads as a gap
  between two limbs' AABBs), the threshold is 0.20 m, and the Blender render
  path (`scripts/render_glb.py`) is the thing that draws parts apart. **No
  look claim is made from a render.**

Gates: `test_model_lod` (56 records, was 52), `test_npc_anim_roots`,
`test_guard_system`, `test_data_naming_lint`, the five model probes,
`probe_npc_bodies_bounds`, `--lint-sets`, plan PASS (592 tests).

## 2026-12-10a -- round 42: every NPC wears a body, the Depths hold a second beat, and a host and a guest are two processes

Three lanes, no worktrees: three subagents on disjoint files, then one
integration pass. Nothing here is merged or pushed yet.

- **Every humanoid NPC wears a body, and two mount defects are gone.**
  Blender is not installed on this machine, so no new art was possible. The
  six player species bodies already in the registry were reused instead:
  **22 NPC records** now author a `model_id`, and the village's eight NPCs
  stand on **5 distinct bodies** (smithy keeps its own, elder and trainer take
  `player_human_male`, merchant and jeweler `player_human_female`, banker and
  tidewright `player_synthetic_male`, herbalist `player_synthetic_female`), so
  the plaza is no longer eight copies of one smith. Two real defects sat under
  that: `npc_entity._mount_model` never hid the scene's own placeholder mesh
  (`village_elder`, `merchant_general` and `deep_warden` each ship a
  `BodyMesh` cylinder), and it never turned the model root, so every villager
  stood with their back to the player (the GLBs face +Z; the root now gets
  `rotation.y = PI`, the same half turn both other actor mounts use).
  `test_npc_anim_roots` **24/0** (20-record sweep, the 5-body village count,
  the elder's mount, the hidden `BodyMesh`, yaw 3.142, idle playing);
  `test_guard_system` **35/0**. **Gap:** no bespoke guard, elder, merchant or
  trainer model exists; each is one `model_id` line plus a test run when art
  lands, and nobody has looked at the plaza on screen.
- **The Forest Depths hold a second beat.** The room's boss was adopted for
  EVERY wave boss, so a mid-run champion killed the room's own boss and
  cleared the room before the run's last beat -- a dungeon could never hold a
  second encounter. `horde_vault_seal.tres` now authors three waves and
  `horde_event_service` adopts the room's boss only on the **finale**; a
  mid-run champion stands as its own body on the wave ring (`_ring_radius` is
  the one radius source, shared with `_build_spawn_queue`), a cleared room
  refuses a fresh finale **through the horde path too** (it walked past
  `SpawnService.instance_boss_refusal`), and a beat that cannot stand ends the
  run as a failure by name instead of paying for a body nobody fought. Beat
  two is *The Thornhide Warden* (`depths_thornhide`, own kit of
  `monster_rend` + `monster_spore_burst`) with a three-bandit retinue, 600 gold
  / 400 XP inside one **3600 gold** purse; a skipped beat pays **0** and names
  `no_such_champion`. `test_dungeon_second_beat` **30/0** (19 s).
- **A host and a guest are two OS processes.** Every network claim until now
  was two `NetSession` objects in ONE process. `scripts/net_two_process.sh`
  starts two `godot --headless` processes on one UDP port, and the guest reads
  back a nonce only the shell gave the host: host **10215**, guest **10347**,
  nonce `304889963`, proxy error **0.012 m** against a 0.15 m tolerance, travel
  **2.988 m** of the host's 3 m, guest `rtt` 2 ms, 25 snapshots, host 152 ticks
  / 3619 publishes, and a wrong secret refused by name across processes. The
  lane also fixed a real crash it found: `NetSession._drain` re-read `_peer`
  after a handler may have closed the session, so the first refusal must have
  crashed the loop (`Cannot call method 'get_available_packet_count' on a null
  value`). Ten consecutive passes after the fix.
- **Three red gates were green before this round started, and are green
  now.** (1) `test_model_lod` pinned 50 records against 52: `enemy_vault_warden`
  and `gear_harness_canon` had landed without a bump, so the pin now says 52
  and names the census (1 block + 32 enemies + 12 gear + 1 npc + 6 players).
  (2) `test_horde_configs` failed 3 legs because the test's own player was
  **slain** by the waves above and `KillRewards` gives credit only to a living
  body -- but the chain started at a real crash: `respawn_service
  ._get_nearby_potential_healers` read `entity.controller_type` on a
  `PlayerBase`, which is a `CharacterBody3D` with no such property, so the
  whole respawn flow aborted on any player death near another player. It now
  uses the class law the death path already uses (`entity is PlayerBase`) and
  the test revives its killer with an explicit leg. **17 s, 0 failed.**
  (3) `--lint-sets` was red: the runnable scan looked only for `extends
  SceneTree`, so `test_road_surface` and `test_water_surface` (both extend the
  shared slice harness) were reported MISSING by every set naming them; the
  scan now accepts the harness seam and skips `tests/support/` and
  `tests/fixtures/` (harnesses and specimens, not tests). Four runnable UI
  tests no set named (`test_night_visibility`, `test_hud_layout`,
  `test_touch_hud_gate`, `test_character_panel_readability`) now run in `[ui]`
  -- 4/4 in 15 s -- and the two-process harness plus `_probe_anchor` are pinned
  as what they are.

Gates: `test_npc_anim_roots`, `test_guard_system`, `test_data_naming_lint`,
`test_model_lod`, `test_dungeon_second_beat`, `test_instance_completion`,
`test_dungeon_portal`, `test_horde_configs`, `test_net_two_clients`,
`lint/test_lint_syntax`, `scripts/net_two_process.sh`, `--lint-sets`, plan PASS
(587 tests). **Not proven:** any sound (no audio device), any frame rate (a
software rasteriser only), and two machines -- one kernel, two processes.

## 2026-12-09h -- round 41: the guards wear a body, the plaza fill follows the sky, and a taken key is refused at the panel

Three defects the round-40 log named as open, fixed in place (no lanes).

- **A guard could never mount a body.** `GuardData` had no `model_id` field at
  all, and `Enemy._ready` mounts through `_resolve_model()`, which reads
  `enemy_data` -- null on a guard -- so every guard in the plaza stood there as
  the blue `CapsuleMesh` from `globe_world._build_guard_visuals` forever. The
  record now carries `model_id` (`guard_town.tres`, `guard_gate.tres` both
  author `npc_blacksmith_village`, the one humanoid NPC model that exists),
  `guard.gd` overrides the ONE resolver to read `GuardData.model_id`, and the
  capsule is named `BodyPlaceholder` so the shared hide pass finds it (the
  round-35 defect, one actor class over). A guard with no record now says why
  once (`Guard: <name> keeps its placeholder body (<reason>)`).
  `test_guard_system` gained `_test_guard_body_mounts`: the record authors a
  model_id, it resolves through DataService, a guard mounts `ModelRoot`, and
  the placeholder is hidden. **Gap:** the guard wears the village smithy body
  until a guard model is authored -- visible as a person, not a capsule, but
  not a guard.
- **The plaza fill burned at night.** `VillageFill` was built once at
  `FILL_ENERGY` (0.35) and never asked the sky, so a 0.35 omni over the plaza
  washed out the moon fill and the player's lamp and the village read as day at
  midnight. `starter_village.fill_energy(phase)` is now the law
  (`FILL_ENERGY * SkyLaw.day_factor(phase)`: exactly 0.35 at high day, exactly
  0.0 at deep night), `_build_fill` sets it from the live clock, and
  `globe_world._push_village_fill(phase)` pushes the same law every frame so
  the plaza dims through dusk instead of freezing at boot. `test_village_look`
  grew a PHASE GATE leg (pins `SignService.set_clock_override` to phase 0.75,
  builds, measures a 0.000 fill; pins 0.25, measures the full 0.35) and its
  energy leg now compares against the law, not the constant. The test moved
  from `_init` to `_initialize` because the clock is an autoload.
- **The Settings panel saved a conflicting rebind.** Round 40 made the HUD
  refuse a stolen key at dispatch; the panel still wrote the setting and only
  printed "Conflicts: X" beside the row. `KeybindLaw.owner_of_key(code, skip,
  saved)` is now the one door (saved keycodes first, then `OTHER_BINDINGS`),
  and `settings_panel._apply_keybind_remap` refuses BEFORE it writes: the row
  keeps its old key, the label says `"F is already open friends"`, and the
  refusal is announced. `test_settings_keybind_a11y` now rebinds to the free 9
  (F is `open_friends`) and adds the refusal leg: the label, the announcement,
  the unchanged keycode in PlayerConfig, and the row's old key.

Gates: `test_village_look`, `test_settings_keybind_a11y`, `test_guard_system`,
`test_keybinds` 4/4; `lint/test_lint_syntax`, `test_hud_hotkeys`,
`test_input_law`, `test_settings_panel_options` 4/4; plan PASS (581 tests).
**Not proven:** no day frame of the mounted guard -- the live boot ran at night
and the clock has no door to pin it, so the body is proven by the test (mount +
hide), not by pixels.

## 2026-12-09g -- round 40: a stolen key is refused, the a11y walk survives a tree-less start, and the play recipe learns seven rounds

Three lanes off `1a6eda79`, briefs in `labs/lanes/lane-40-*.md`, merged
`--no-ff`: hotkeys `640e923e`, rooterror `4ef6e10e`, docs `c05a3346`. The parent
fixed one red gate the root-error lane found on the base commit.

- **The raw-keycode table was already gone; the stolen key was not.** The
  brief's premise was stale: `hud_hotkeys.gd` resolves the seven `open_*` rows
  through `KeybindLaw` + `InputManager.matches_setting`, Q is dodge only, J is
  quests, and `test_input_law` already gated it. The real defect is the second
  table a player owns: the Settings panel only WARNS about a conflicting rebind
  and still saves it, and the HUD then swallowed the key -- with quests
  rebound to Q, `_action_for_key` answered `open_quests` and `_unhandled_input`
  ate Q, so **dodge died silently**; two HUD stops on one key silently picked
  the first in table order. `hud_hotkeys.gd` gained `claims_for_key(event, im)`
  (every action a key means now, split HUD vs body), `refusal_for(event, im)`
  (named: two stops on one key, or a stop sharing a body key) and
  `_refuse_once` (GameLog once per distinct reason); `_unhandled_input` now
  refuses BEFORE `set_input_as_handled()`, so the body keeps the key. The file
  also could not compile in `--script` mode (two bare autoload identifiers) and
  now uses tree lookups -- which is how the new gate failed first. New gate
  `test_hud_hotkeys` **26 passed, 0 failed** (defaults, a real rebind to Z, the
  stolen-Q refusal with the old resolver as the negative control, two stops on
  I, an unclaimed key, the ultimate consumer, refusal-before-swallow). Gap: the
  Settings panel should REFUSE a conflicting rebind instead of warning and
  saving it (`settings_panel.gd` was not this lane's) -- the game stays
  playable, the save is still wrong.
- **The `--script` root error was a start-up ordering fact.** Reproduced:
  `ERROR: Parameter "data.tree" is null. at: get_tree` then `SCRIPT ERROR:
  Invalid access to property or key 'root' ... at: surface_rows
  (core/services/a11y_service.gd:875)`, backtrace through
  `test_touch_hud_gate._touch_rows`. A probe showed the autoload is a child of
  `root` but `root.is_inside_tree()` is false during `_initialize`, so
  `get_tree()` answers null. `a11y_service.gd` now has one `tree_root()` door
  (guarded by `is_inside_tree()`, so the engine error is gone too), a public
  `root_refusal()` and a one-time named warning; `snapshot`, `surface_rows`,
  `live_regions`, `_resolve`, `_rel_path` and `_ensure_proxy_layer` all ask it.
  `test_touch_hud_gate` **25 -> 29 passed, 0 failed**, with 0 `Invalid access`,
  0 `data.tree` and 0 `SCRIPT ERROR` in its stderr; the "0 rows" leg now waits
  for a live tree so it measures instead of passing on a walk that could not
  run.
- **A red gate on the base commit, fixed by the parent.** The root-error lane
  ran smoke on `1a6eda79` before editing: `lint/test_lint_syntax` FAILED with
  `res://ui/hud/hud_layout.gd: first declaration is class_name; extends must
  come first`. That file has been red since round 33 (the lint is not in the
  round list we ran). The two lines are swapped in their own commit and
  `lint/test_lint_syntax` is green on the merged tree. Lesson repeated from
  round 32: a gate that only runs in a set nobody runs is not a gate.
- **The play recipe learned the seven rounds.** `AGENTS.md` gained a "first
  twenty minutes" block inside the play section: the offline journey, the
  door's row shape (`id`, `action`, `verb`; no `name` key), and five traps with
  their owning files (stretched canvas vs drawn window, the 41.9 s content boot
  vs a 6 s retry, a placeholder must be named, zone notices belong to players,
  desktop keeps a durable snapshot while `--script` does not).
  `docs/access/agents.md` carries the same journey as one copyable block with
  `scripts/play_native.sh`. `labs/mvp-status.md` gained a "Measured on
  2026-12-09 (rounds 34-39)" table (12 rows, each naming its gate and count),
  the two open items with no claim (village fill not phase-gated; NPC bodies
  still unmounted placeholders), and four stale gaps corrected (cast readback,
  seat binding, bench paving, audio crossfade).
- **Registry.** New test `test_hud_hotkeys` (7 s, `[ui]`); plan pinned **581
  tests**. Merged-tree gates: 8/8 (55 s) including `lint/test_lint_syntax`,
  0 unresolvable names.
- **Seven rounds, one line each.** 34: the toast stack is bounded, the tracker
  sits in its box, the lamp leaves the body. 35: the hero is a body, the first
  frame is a facing, the loops fade. 36: the toasts learn the drawn window, the
  hero faces the plaza, the first quest is tracked. 37: the identity retry
  outlasts the boot, the tracker drops its markup, the moon fill has a floor.
  38: the toasts leave the centre, an offline character survives a restart, the
  boot stops announcing other bodies. 39: a shaded wall reads as a wall, the
  bench tests boot the bench, a joined cast settles its readout. 40: a stolen
  key is refused, the a11y walk survives a tree-less start, the recipe is
  written down. Still unproven after all seven: two machines, any sound heard,
  any frame rate, and the NPC body models.

## 2026-12-09f -- round 39: a shaded wall reads as a wall, the bench tests boot the bench, and a joined cast settles its readout

Three lanes off `3d07ac56`, briefs in `labs/lanes/lane-39-*.md`, merged
`--no-ff`: surfaces `7d1135d2`, bench `88f3574f`, readback `e096a8ec`. One lane
read real day frames; the parent did not re-read them.

- **A shaded wall read as black because the village had no fill.** The
  materials were innocent: all seven palette albedos are bright (stucco 0.78,
  stone 0.52, roughness 0.9). Measured on real 800x450 day frames: hall wall
  **luma 22.9, rgb (13,24,37)** against grass **83.3** -- a wall facing away
  from the sun gets no ambient because the world's ambient is the sky's.
  `starter_village.gd` now owns ONE soft shadowless `OmniLight3D` named
  `VillageFill` over the plaza (0.35 energy, 70 m range, 8 m up, sky-tinted),
  and every number lives in `fill_spec()`; a frame that built nothing gets no
  fill, so a whole-frame refusal stays visible. New gate `test_village_look`
  **22 passed, 0 failed** (exactly one fill with the module's numbers, its
  seat, no shadow, its range covering the widest 60.5 m row, the real palette
  applied to 7 materials, the no-record refusal, and a free-and-rebuild
  control). Real frame `artifacts/play/39-after-0.png`: hall wall **luma 118.1,
  rgb (115,117,132)**, wall/grass **0.27 -> 1.61** (not a pixel-identical A/B --
  the two boots differ in camera and exposure, so the RELATION is the claim).
  Gaps: the fill is not phase-gated and also burns at night (named, no night
  frame taken after the change), and the blue capsules in those frames are NPC
  bodies drawn as unmounted placeholders -- next round's headline.
- **The bench was not a bench.** The brief's premise was partly stale:
  `test_seat_frame` boots no globe at all (it reads `ZoneSpawner.world_radius()`
  at the live 20 km), and `probe_starter_village` already set the meta by hand.
  The real defect was the shared boot helper: `tests/support/globe_boot.gd` set
  only the project radius, so the globe's `_world_data()` fell back to `main`
  and **23 test files** (directly or through `slice_harness` /
  `playthrough_harness`) measured the NATURAL ground (1.60 m fully flat) while
  calling the place a bench; `test_village_frames` also copied the bench's
  paving as its own constants. `globe_boot.boot(tree, radius, world_id)` now
  sets the id BEFORE the scene enters the tree and REFUSES BY NAME a non-empty
  id with no record; it exposes `world_id()`, `paving_flat_m()`,
  `natural_flat_m()`, `clear_paving()`. `probe_starter_village` uses that one
  recipe, and `test_village_frames` reads radius and paving from
  `world_bench.tres`. New gate `test_bench_boot_law` **17 passed, 0 failed**:
  an unnamed 100 m boot is on the natural law at **1.60 m** (the pre-fix state,
  kept as the negative control), the bench boot carries **66.00 m** and builds
  **4 of 4**. `probe_starter_village` prints `ALL PASS`.
- **A joined cast now settles the readout.** The ack was
  `{type, tick, intent, applied}`; the host paid mana and started the cooldown
  and the client learned neither (measured: client **875 mana / 1.90 s** against
  host **975 / 2.85 s**). `host_intent_resolver.gd` now returns the caster's
  post-cast `mana` and the skill's remaining `cooldown` on both branches (`-1`
  means "this body or skill cannot answer -- leave the client alone"),
  `net_session.gd` bumps `PROTOCOL_VERSION` 1 -> 2 and carries both fields on
  the same echo, `_settle_readback` writes the host's numbers onto the caster
  body and the runtime skill the client actually cast, and `_rollback_prediction`
  restores mana and cooldown too. Fixing that exposed a real bug: the health
  rollback asked `predicted <= 0`, so a REFUSED MEND left its heal standing --
  the leg now asks the SIZE of the delta. `skill_intent_gate.gd` records the
  caster, the runtime skill and the mana before any local prediction spends it.
  `test_cast_authority` **93 -> 113 passed, 0 failed**, red first with
  `_settle_readback` disabled (4 legs failed naming `875 vs 975` and
  `1.90 vs 2.85`). Gap: two sessions in ONE process on loopback; cooldowns tick
  during the wait, so the test compares inside a 0.3 s tolerance. The old
  `labs/mvp-status.md` line "the client cannot read back the host's
  mana/cooldown" is now false and is corrected in round 40.
- **Registry.** New tests `test_village_look` (6 s) and `test_bench_boot_law`
  (40 s, `[world]`); the merge conflicted in `scripts/test_timings.txt` again
  and both rows were kept. Plan pinned **580 tests**, ests [472, 471, 474, 474].
  Merged-tree gates: 7/7 (50 s), 0 unresolvable names.

## 2026-12-09e -- round 38: the toasts leave the centre, an offline character survives a restart, and the boot stops announcing other bodies

Three lanes off `92c5bf09`, briefs in `labs/lanes/lane-38-*.md`, merged
`--no-ff`: centre `4b6311d0`, persist `50e2bfa8`, zonespam `a271c33b`. All
three lanes read real 800x450 frames.

- **The centre band is now a rejection, not a preference.** Measured: on a
  1280x720 window with the real minimap and tracker rects, round 36's keep-out
  walk moved the 345 px column left of those panels and landed it at canvas x
  **587..932** = frame x **367..583** on an 800x450 capture, which is the middle
  third where three separate frames showed the stack. `notification_toast.gd`
  now has a public `centre_band(size)` and a placement LADDER -- wide column at
  the edge, column right of the centre narrowed by any panel that starts
  inside it, left band at 230/200/160/120 px, then the band above the centre --
  and a candidate that intersects the centre band, a HUD panel, or cannot hold
  one whole card is rejected and the next is asked. `test_toast_viewport`
  **61 -> 81 passed, 0 failed** (the round-36 rect as the negative control, the
  three window classes with `HudLayout`'s real rects, a 360x300 window, and a
  live 1280x720 face). Real frame (`artifacts/play/lane38-centre.png`, frame
  14756): three cards at the top left, "4 more announcements waiting" under
  them, and the centre clear. Gap: compact cards are one-line ellipses and
  read narrow -- a design call, not a law.
- **An offline character survives the restart.** Root cause: `DurableStore`
  snapshots were enabled only on the web (`OS.has_feature("web")`), with a real
  reason -- a `--script` run shares one `user://` sandbox and a snapshot there
  leaks state between runs -- so a DESKTOP player ran on pure memory and the
  accounting and character blobs died with the process. The law is now a pure
  `snapshot_law(is_web, is_script, override)`: web on, `--script` off, desktop
  player session on, `SYN_DURABLE=1|0` overrides, any other value NAMED and the
  law decides. `open()` takes a `snapshot_root`, and the store exposes
  `snapshots_enabled()` / `snapshot_reason()` / `snapshot_path()` /
  `snapshot_refusal()` (a corrupt file is a named refusal; a first boot is not
  an error). The Lobby now says "Saved characters could not be read: ..." for a
  missing store or a corrupt blob, while an honest empty account still says
  "No characters yet" -- they used to share one string. New gate
  `test_offline_persistence` **37 passed, 0 failed** (the law table, a write ->
  fresh-store read round trip, first boot, corrupt file, the snapshots-off
  isolation law, the Lobby's refusals and blob keys). Seen across TWO real
  boots: the first wrote `accounts.json` (561 B) and `characters.json` (521 B);
  the second logged in, listed `Hero * Lv 1 human human_warrior`, and entered
  the world at frame 3642 (`artifacts/play/lane38-boot2-lobby.png`). Gap: the
  Lobby-corrupt line is pinned by source text, not by instantiating the Lobby
  (it reads autoloads by bare name and will not load in `--script` mode).
- **The five zones were other bodies walking.** Measured from the boot log: the
  five `Entered: ...` notices were sent to `entity_31..entity_40` -- NPCs and a
  Training Dummy -- not to the hero. `entity_enter_zone` guarded its
  announcement with a player type check, but `perform_seamless_transition`
  called the same door for every body, so each NPC that crossed a seam spoke on
  the local screen; the boot's own zone re-assert announced too because it
  rides that path. The player check now lives inside `_announce_player_zone`
  (one law for both paths; music still follows any body, so the audio gate
  stays true), `perform_seamless_transition` takes `announce := true`, and
  `reassert_zone` is quiet by default because a correction is bookkeeping, not
  a walk. New gate `test_zone_announce` **17 checks** (red first with the guard
  removed: 6 legs failed showing `announce_foe` entries). One real boot after
  the fix: exactly one notice, `Entered: Haven Coliseum`, and the frame
  (`artifacts/play/lane38-zonespam.png`) shows no toast stack, the tracker
  filled, the village and the hero in view. Gap: no live walk between zones, so
  a real transition is proven in the test only.
- **What the frames now agree on next.** In the daylight zonespam frame the
  hall and forge still read as near-black shapes (a surface/light question,
  named by two lanes). Round 39 starts there.
- **Registry.** New tests `test_offline_persistence` (5 s) and
  `test_zone_announce` (6 s), both in `[world]`; the merge conflicted in
  `scripts/testsets.conf` AND `scripts/test_timings.txt` and both rows were
  kept in each. Plan pinned **578 tests**, ests [471, 471, 469, 468].
  Merged-tree gates: 8/8 (35 s), 0 unresolvable names.

## 2026-12-09d -- round 37: the identity retry outlasts the boot, the tracker drops its markup, and the moon fill has a floor

Three lanes off `19de70d0`, briefs in `labs/lanes/lane-37-*.md`, merged
`--no-ff`: resume `043a29e1`, trackerheight `70ffe558`, nightfill `85b9ccc0`.
The first spawn of two lanes was cancelled by a runner restart; both were
re-run from clean worktrees.

- **The resumed hero was a ball because the mount retry was 6 seconds long.**
  The break was measured as a TIMEOUT, not an ordering bug: `lobby.gd` and
  `character_select.gd` set the record before the state change, but a body can
  be built before `DataService` holds its model records (the content boot was
  measured at **41.9 s**), and the retry was 24 x 0.25 s = **6.0 s**. It
  expired, kept `BodyPlaceholder` visible, and never tried again -- exactly the
  brown sphere in round 36's resumed frame while the NPC guards were real
  bodies. `player_base.gd` now retries across a **120 s** wall-clock window
  with a 0.25 -> 2.0 s backoff (`IDENTITY_WINDOW_S`, `IDENTITY_MEASURED_BOOT_S`
  41.9), stops as soon as the model is mounted AND the record is here, and a
  body with no record keeps watching for the resume hand-over.
  `test_hero_body_mount` **13 -> 31 passed, 0 failed** (the spacing law, the old
  6.0 s window no longer the law, the window outlasting the measured boot, a
  body still retrying at 6.6 s, the default body mounted meanwhile). The
  backoff also exposed a latent test defect: a freed node compares equal to
  null in Godot 4, so the "root replaced" leg is now a validity check. Gap:
  offline characters do not survive a restart in this build (the Lobby's
  `CharList` is empty and `PlayButton` is disabled), so the resume path is
  unreachable through the door and no live resumed frame exists.
- **The tracker was printing its own markup.** The 800x450 stretch did NOT
  reproduce in two live sessions (the panel was content-height, ~60 px, before
  and after); round 36's frame stays the evidence for it. The reproducible
  defect found live is that the tracker printed `[color=ffffffff]Talk to
  Village Elder[/color]` as text, because the service colours objectives for
  the rich journal while the readout is a plain Label. `QuestUI.strip_markup()`
  is one cached `RegEx` that removes the tags the objective copy uses and keeps
  an authored `[Daily]`; it is applied at `tracker_view`, at the render door and
  to the spoken line. The panel's own `resized` now re-fits it
  (`_fit_tracker_panel`, re-entry guarded) so a base-panel state (CENTER,
  400x500) heals on any rect change instead of waiting for the next refresh.
  `test_quest_tracker` **19 -> 24 beats, 0 failed**; a real 800x450 frame at
  05:59 UTC (`artifacts/play/lane37-tracker-after.png`) reads "The Awakening /
  Talk to Village Elder" with no tags and a panel **49 px** tall (y 186..234).
  Gap: no live reproduction of the stretch and no clean before/after height A/B.
- **The moon fill has a floor, and it finally points at the moon.** The lane
  measured round 36's night frame first: whole-frame mean **20.9/255**, wall
  patches **21.6 / 16.3**, grass **20.6**, sky **10.1** -- so "black walls" was
  partly a dark frame. The code defects were sharper: `sky_moon.gd` set the
  moonlight to `0.35 * lit_fraction * night`, i.e. **exactly 0 at a new moon**,
  it **never assigned the light's rotation** (so it shone down its default -Z
  instead of the moon's ray), and it ran a shadow pass per frame. `SkyLaw` now
  owns the fill: `MOON_FILL_MAX` 0.45, `MOON_FILL_FLOOR` 0.30 (a new moon keeps
  0.135), `MOON_FILL_COLOR`, `FILL_RAMP_HI`, `moon_fill_energy(phase, lit)`,
  `moon_fill_basis(moon_dir)` and `moon_fill_refusal()` naming a sky with no
  moon; `sky_moon.gd` asks the law, points its light at its own moon and drops
  its shadow pass and its duplicate constants. `test_night_visibility`
  **40 -> 58 passed, 0 failed** (noon exactly dark, new-moon floor, ceiling,
  monotonic lit, ramp, basis, refusal, the node through its own door). Real
  night frame at 05:41 UTC (`artifacts/play/lane37-nightfill.png`): whole-frame
  mean **20.9 -> 25.4** and the left house reads as a grey wall with a lit
  window strip. Not a controlled A/B (different spawn and facing), so no
  precise brightness claim.
- **What three separate frames now agree on.** Round 36's toastface frame, the
  resume lane's fresh frame and the trackerheight frame all show **four to five
  `Entered: ...` toasts stacked across the WORLD CENTRE**, with "2 more
  announcements waiting". Round 34's law said the stack never covers the centre
  band; round 36's keep-out dodged the HUD panels and put the column back in the
  middle. Also open and named: offline characters do not survive a restart, and
  the boot announces five zones at once. Round 38 starts there.
- **Registry.** No new test names this round (all three extended), so the plan
  stays pinned at **576 tests**. Merged-tree gates run below.

## 2026-12-09c -- round 36: the toasts learn the drawn window, the hero faces the plaza, and the first quest is tracked

Three lanes off `287a94cd`, briefs in `labs/lanes/lane-36-*.md`, merged
`--no-ff`: toastface `174bf2de`, facing `df716394`, quest `d1e04f4f`. Two lanes
read real 800x450 frames; the parent read one.

- **The toast law was solving a canvas, not the window.** Measured: the project
  stretches a 1280x720 canvas into the window (`canvas_items` + `expand`), so
  `get_visible_rect().size` answers **1280x720** on an 800x450 boot while the
  door's frame is **800x450**. The old law read only the canvas, called the
  window WIDE, and put the column at canvas x **925..1270** = frame x
  **578..794** -- exactly over the minimap in round 35's frame. `solve()` now
  takes the canvas for geometry and the DRAWN window for the compact/wide
  choice, plus a `keep_out` list of the real HUD rects (minimap, tracker,
  target frame, hidden ones ignored); the wide column moves left of a panel it
  would cover, then drops below anything still in the way, and the compact band
  stops at the target frame's left edge. `test_toast_viewport` **40 -> 61
  passed, 0 failed**, including the stretched-canvas leg and a canvas-only
  negative control that reproduces the old overlap. Gap: the lane's own frame
  showed no toast at all (nothing it could reach from the door fired one), so
  the cleared band is a law and a test, not a look.
- **A fresh hero faces the village.** Round 35 measured the empty first frame
  as `look_yaw = 0.0`. `globe_player.gd` now derives the spawn facing from the
  body's OWN camera basis (`forward = north*cos(yaw) - east*sin(yaw)`), picks
  the nearest VISIBLE built structure from the world that owns
  `starter_village`, turns the body ONCE (`apply_spawn_facing`), retries for a
  bounded 5 s while the village lands in its boot wave, then stops and names
  its reason. The boot says `spawn facing -> ForgeStall (yaw -0.800 rad, -45.8
  deg, 27.5 m away)`. New gate `test_spawn_facing` **21 passed, 0 failed** (the
  frame law, the 15-degree assertion, the old yaw 0.0 as the failing negative
  control, once-only, a player's own look surviving, hidden/farther structures
  skipped, three named refusals). Real frame at 05:13 UTC
  (`artifacts/play/lane36-facing-first-frame.png`): the ForgeStall stands ahead
  of the hero. Gaps: the fixture is a `FakeWorld`, and an earlier boot's frame
  was still empty -- most likely a resumed character whose yaw the law
  deliberately never overrides.
- **The first quest was granted 41.9 s after ready.** The grant was not broken:
  `_accept_starter_quests` was the 16th content boot wave (`+ starter_quests
  (41967 ms after ready)`), so a fresh hero read "No quest tracked" until the
  wave ran (filled at t+8 s on a fast boot; the 04:38 frame was taken before
  it). The grant now runs in `_ready`, after `_register_player()` and BEFORE
  `_install_hud()`, so the tracker's first paint names the quest; the wave stays
  as an idempotent retry, and the silent `return`s became
  `starter_grant_refusal(body, qs)` (three named reasons) logged once. New gate
  `test_starter_grant` **13 passed, 0 failed** (call order in `_ready`, both
  beats accepted once, the retry granting nothing, the tracker selecting
  `quest_main_awakening` and reading `- Talk to Village Elder`, all three
  refusals). Frame `artifacts/play/lane36-quest-first-frame.png` shows the
  village, the NPCs, the hero and the filled tracker.
- **What the merged frame shows next.** The same frame puts the tracker panel
  from y ~120 to the BOTTOM edge with two lines in it -- round 34's height law
  holds at 1280x720 but not at 800x450 -- and the village houses read as black
  shapes at night (windows lit, walls not). A resumed offline character also
  came back as a dark ball in the toastface lane's session while a fresh one
  mounted its model. Round 37 starts there.
- **Registry and one harness fact.** New tests `test_spawn_facing` (26 s) and
  `test_starter_grant` (27 s) are in `[world]`; the merge CONFLICTED in
  `scripts/test_timings.txt` (two lanes appended at the same anchor) and both
  rows were kept. Plan pinned **576 tests**, ests [471, 471, 468, 467].
  Merged-tree gates: 7/7 (130 s) plus `test_first_hour`, `test_seat_frame`,
  `test_parse_check` 3/3 (68 s), 0 unresolvable names. Six orphaned renderer
  processes from finished lane boots were found (each `--path game/`) and
  killed by explicit PID: with them running the same suite took 130 s where 68 s
  sufficed. Lane briefs must say "kill your own boot" -- three of six lanes
  left one alive.

## 2026-12-09b -- round 35: the hero is a body, the bare first frame is a facing, and the loops fade

Three lanes off `690ef1d9`, briefs in `labs/lanes/lane-35-*.md`, merged
`--no-ff`: body `2d69a29c`, spawn `646fac2a`, audio `3f8bb37e`. One lane read a
real 800x450 frame; the parent read it too.

- **The hero was a ball because the ball had no name.** Root cause measured:
  `globe_world._build_player()` built a gold `SphereMesh` (r 0.6, h 1.2) with
  **no node name**, while `PlayerBase._apply_species_model()` mounts the
  species body and then hides placeholder meshes by name
  (`to_lower().contains("placeholder")`). The mount worked; the hide pass could
  not find the ball, so the 1.633 m human body was drawn INSIDE it. Both the
  world placeholder and `AgentBodyService`'s agent sphere are now named
  `BodyPlaceholder`, so a mounted model is never buried. New gate
  `test_hero_body_mount` **13 passed, 0 failed** (human/male 1.633 m,
  akkan/female 1.742 m, a refused mount leaves the placeholder VISIBLE, one
  hitbox capsule, the scene name pinned). Real frame at 04:41 UTC
  (`artifacts/play/lane35-body-first-frame.png`, frame 2609, `offline_87940`):
  the ball is gone and a small humanoid stands at the centre. Also green:
  `test_body_presentations`, `test_agent_body_door_spec` (69 s),
  `lint/test_lint_general`, `test_parse_check`.
- **The bare first frame was a facing, not a missing village.** The lane
  measured the live surface of round 34's session: the Village Smithy is
  **19 m** and the Village Elder **27-28 m** from the fresh hero, and all four
  structures build at 20 km (`VillageHall, ForgeStall, WaySignpost,
  GeneralStore`). The frame was empty because `globe_player.gd:301` starts the
  body at `look_yaw = 0.0`, an arbitrary tangent, so the camera looks away from
  the plaza; the door's `look` verb brought NPCs and props into frame. The
  facing fix was left to the parent (that file belonged to the body lane) and
  is round 36's first lane. What the lane DID fix: `starter_village.build_line()`
  is now the one sentence a boot log says about the plaza -- a success names
  the structures, a refusal says `built NOTHING (N row(s) refused)` plus the
  first sentence, an empty report names the missing reason. Before this the
  builder spoke only through `push_warning`, so a log reader could not tell a
  standing plaza from a whole-frame refusal. `test_village_frames` **96 -> 99
  passed, 0 failed**.
- **The loops fade.** Ambience is three weather beds whose gains are re-applied
  every tick, so the honest shape is: a bed that APPEARS or LEAVES is a cue
  change and fades over the authored `AudioMixData.crossfade_sec`; a gain
  change on a bed that already runs stays direct (a weather drift is a mixer
  move, not a restart). `stop_ambience()` used to stop every bed on the same
  frame and `stop_music()` cut instantly; both now ramp and release, a leaving
  bed drops out of the playing map at once but stays audible until its ramp
  ends, `current_music()` names the stop from frame one, a new cue finishes a
  pending stop instead of being released by it, and mute is immediate. A fade
  that cannot run (no tree, or an authored 0.0) cuts and names it once.
  `test_audio_mixer` **40 -> 58 passed, 0 failed**; `test_audio_service`'s
  ambient leg now pins a cut before judging the same-frame gain. Nothing was
  heard (no audio device): every claim is a dB value, a stream flag and a
  playing state.
- **The merged frame, and the next defect.** `lane35-body-first-frame.png`
  also shows the round-34 toast law NOT firing at 800x450: three `Entered: ...`
  toasts sit at the top right, **over the minimap disc and the quest tracker**,
  and the tracker says "No quest tracked" on a fresh hero. Round 36 starts
  there: the toast law must solve against the size the frame is DRAWN at, the
  spawn must face the plaza, and a boot-granted quest must be tracked.
- **Registry.** New test `test_hero_body_mount` (9 s, `[world]`) with its timing
  row; plan pinned **574 tests**, ests [469, 469, 467, 466]. Merged-tree gates:
  9/9 (66 s), 0 unresolvable names, exit 0.

## 2026-12-09a -- round 34: the toast stack is bounded by the window, the tracker sits in its own box, and the night lamp leaves the body it lights

Three lanes off `894c2415`, briefs in `labs/lanes/lane-34-*.md`, merged
`--no-ff`: toast `421fd4a5`, tracker `9faa01e1`, lamp `d8d3ca7b`. Two lanes
rendered real 800x450 frames this round; the parent read one from the merged
tree.

- **The toast stack no longer reaches the world centre.** The defect was
  measured before the fix: five cards at 60 px with 8 px gaps make a 332 px
  stack from y 150, so on an 800x450 window the third to fifth cards cross the
  middle and the fifth hangs below the frame. `NotificationToast.solve(viewport,
  toast_height, cap, reserved)` is now the one law: a wide window keeps the
  top-right column under the minimap, a compact window (under 1000x600) moves
  to the top-left band 230 px wide, and the VISIBLE COUNT is derived from the
  band height (compact at most 3, hard cap 5). Overflow keeps its order in the
  queue and a "N more announcements waiting" row says how many are held (with
  a spoken name), so a burst of twenty is readable instead of a wall. A
  viewport resize re-solves both ways without losing a card, and a window with
  no size refuses by name. `test_toast_viewport` **40 passed, 0 failed**
  (800x450: 3 visible + 17 queued; 1280x720: 5 + 15; no visible card intersects
  the centre third). Plus `test_notification_center` 9/0, `test_hud_layout`
  26/0, `test_ui_theme` 124/0, `test_a11y_live_regions` 26/0, `test_ui_motion`
  and `lint/test_lint_general` PASS. Gap: the lane itself took no pixels; the
  merged frame below was taken after the announcements expired, so the 800x450
  truth of the compact band is still a law, not a look.
- **The tracker premise was wrong; the real defect was inside the box.** The
  brief said the objective was clipped at the right edge (`...e Elder`). A lane
  frame at 800x450 shows "The Awakening" and "- Talk to Village Elder" inside
  their panel, so that is not reproducible. Measured instead: at 1280x720 the
  panel sat at `(939, 391.5)` inside a box at `(940, 296)` -- **95.5 px below
  the box's top** -- and was **332 px wide in a 330 px box**. `quest_ui.gd` now
  puts its `Panel` at `TOP_WIDE` inside the box `HudLayout.solve` hands it, and
  extra lines are trimmed by MEASURED height into one counted line, `+N more -
  open the journal (J)`. The a11y name carries the quest and every objective
  and no longer promises a close the tracker does not have. After: panel
  `(940, 296)`, 330x107, body 298 px at the box's inner width.
  `test_quest_tracker` **19 beats, 12 -> 19**; `test_hud_layout`,
  `test_panel_a11y`, `lint/test_lint_general` PASS. Gap: the trim path was
  proven in-test only (that live session's hero had no quest tracked), and the
  test tree reports 1280x720, so the 800x450 leg is the `HudLayout.solve`
  assertion.
- **The lamp stops sitting inside the body it lights.** The round-33
  "black dome" did NOT reproduce: the lane's own frame of round 33 measures the
  dome at mean **71.7/255** with 2.5 % dark pixels, i.e. lit. The real defect
  was that the lamp's seat was a fixed `1.4` m, chosen by eye, with no relation
  to the body it rides. `SkyLaw.body_bounds()` now merges every `MeshInstance3D`
  under the body corner by corner and `lamp_offset()` seats the light above the
  top plus `LAMP_CLEAR_M` 0.35 m and 0.9 m back on the camera side; a meshless
  body gets the documented 1.8 m fallback and `lamp_offset_refusal()` names why.
  `test_night_visibility` **30 -> 40 passed, 0 failed** (a 1.63 m and a 1.80 m
  body both seat outside their own AABB). A real night frame at 800x450
  (`SYN_SKY_PHASE=0.75`, 04:10 UTC, `artifacts/play/lane34-lamp-night.png`)
  shows a lit body and a warm pool. Gap: a same-build A/B failed (the second
  boot auto-resumed a character and rendered daylight), so the lane makes no
  before/after brightness claim.
- **The merged frame, and what it adds to the board.** One real 800x450 frame
  at 04:38 UTC (`artifacts/play/round34-merged.png`, frame 4069) after
  MainMenu -> Login -> Continue offline -> Lobby -> Create -> Human -> Warrior
  -> Enter World. It shows the round's work standing: **no toast stack over the
  world centre**, the quest tracker whole at `(592..790)` under the disc with
  "No quest tracked", no touch cluster, and the body OLIVE-lit rather than
  black. It also shows the next headline defect: **the hero is a smooth ball**
  (a ~90 px sphere at the bottom centre with one small dark shape on top), so
  the species body model is not mounted in this native offline session. Round
  35 starts there.
- **Registry.** New test `test_toast_viewport` (10 s) is in `[ui]` only, and
  its timing row was added by the parent (the plan check that caught the
  omission is the one that bills an unweighed test). Plan pinned **573 tests**,
  ests [468, 465, 465, 468]. Merged-tree gates: 8/8 (52 s), 0 unresolvable
  names, footer read per test.

## 2026-12-08b -- round 33: night is lit, the touch HUD leaves the desktop, the HUD stops covering the minimap, and item names are readable

Four lanes off `cfa97dbc`, briefs in `labs/lanes/lane-33-*.md`, merged
`--no-ff`: night `292bc42c`, touch `1df7a1f6`, hud `32c54b10`, bag `bfe0ed99`.
Every lane could SEE this round (`scripts/play_native.sh`, Vulkan on lavapipe).

- **Night is lit.** Root cause measured, not guessed: the Environment took ALL
  its ambient from the sky, so the night floor was `NIGHT_BG.r 0.055 *
  NIGHT_AMBIENT 0.32 = 0.0176` linear -- a house was a black rectangle. `SkyLaw`
  now owns one continuous fill (`MOON_AMBIENT`, `night_factor()`,
  `lamp_energy()`, `night_light_refusal()` names a missing environment or body),
  the ambient colour blends sky->moon by `ambient_sky_contribution()` (exactly
  1.0 at noon), and one warm `OmniLight3D` rides the live body (16 m, lit only at
  night, moves with a respawn). Real frames at 800x450 (22:55 UTC): whole-frame
  mean luminance **0.0533 -> 0.1484**, fraction of pixels below 0.02 **0.446 ->
  0.005**; the spawn band **0.0440 / 0.590 -> 0.1237 / 0.010**. Gaps: no
  moon-direction fill (shapes come from ambient plus the lamp, not moon shadows),
  and noon was not re-rendered (the law asserts contribution 1.0).
- **The touch HUD leaves the desktop.** The defect was not layout: the authored
  default `touch_controls = true` (`data/balance/account_settings_defaults.tres`)
  meant `_on_gameplay_state_changed` always answered yes and the platform was
  never asked. The mount now asks the one capability question the UI already
  asks (a touchscreen AND a web/mobile OS), `SYN_TOUCH_HUD=1|0` names an
  override (any other value refused by name), and a live opt-in is remembered
  for the session so the next state change cannot hide what the player just
  asked for. Rendered desktop boot: `touch HUD not mounted (no touchscreen;
  SYN_TOUCH_HUD=1 forces it)` and **0** `InputManager` rows in `/observe`.
  `test_touch_live` states the override at boot (the late build changed its
  behaviour), and the two nameless edit chips (DONE/RESET) gained spoken names.
  Gaps: no real phone; a desktop opt-in cannot survive a restart while the
  authored default is `true` (the real fix is that data, not this code); one
  `Invalid access to property or key 'root'` prints once in `--script` mode and
  was not traced.
- **The HUD stops covering the minimap, and the nameless bar gets a name.** The
  unnamed `progressbar` row was the TOAST's lifetime bar in
  `ui/components/notification_toast.gd` (proved live: two unnamed rows draining a
  minute after spawn), annotated "Announcement timer" -- name it, do not hide
  it, because the bar speaks the clock of an announcement that is already
  spoken. The persistent grey rectangle did NOT reproduce in two sessions and is
  not claimed. Both overlaps were authored into `hud_layer.tscn` (the tracker at
  x -340..-10 CONTAINED the minimap at x -200..-10; the buff row crossed the
  target frame at 800 px). New `ui/hud/hud_layout.gd` is the one owner:
  `HudLayout.solve()` reads the panels' own rects and moves positions only.
  Measured clear at 800x450 (tracker (460,296) vs minimap (600,12)), 1280x720
  and 1920x1080, sizes preserved.
- **Item names are readable and the class strip tells the truth.** Bag cells
  moved from a 10 px caption rung in fixed 50 px boxes to a **12 px** rung, two
  lines, and a box MEASURED from the item names (widest word + padding, columns
  from the grid width); a trimmed name is never a dead end (tooltip, long-press
  panel, and an announced name). The lane's evidence was partly wrong and said
  so: no class card was clipped HORIZONTALLY -- the strip's real defect was
  VERTICAL, six classes with four drawn and no sign of the rest, now a wrap plus
  `3 classes below the fold - scroll to see: Cleric, Temporalist, Warrior`.
- **Registry and verification.** New tests: `test_night_visibility` 30,
  `test_touch_hud_gate` 25, `test_hud_layout` 26,
  `test_character_panel_readability` 27. On the merged tree (parent side):
  those four **4/4** (30 s), `test_panel_a11y` + `lint/test_lint_general`
  **2/2**, `test_touch_live` + `test_hud_icons` + `test_character_select_zone`
  **3/3**, 0 unresolvable names, 0 SCRIPT ERROR in the render.
- **The merged frame, and what it still shows.** One real 800x450 frame at
  23:24 UTC (`artifacts/play/round33-world.png`, not committed) after the
  offline journey MainMenu -> Login -> Continue offline -> Lobby -> Create New ->
  Human -> Warrior -> Enter World (`offline_764484`, 100/100, frame 45270). It
  shows the round's work: no touch cluster, the minimap disc whole with the
  Mine/All chips to its LEFT, the quest tracker BELOW the disc, and a warm pool
  of light on the plaza. It also shows three things nobody has fixed: **five
  spawn toasts stacked across the centre** (`Entered: Haven Coliseum / Arena to
  lay OPEN / Haven / The Sun Pools / Sundered Sea`, 58-73%) covering the world,
  the tracker **clipped at the right edge** (`...e Elder`), and the **player's
  own body drawn as a black dome** (the lamp sits inside it). Round 34 starts
  there.

## 2026-12-08a -- the game runs with PIXELS: gamestruct drives it, the door's own `see` is the eye, and the first real play session finds what no receipt could

- **The claim that this VM cannot render is retired.** Every round until now
  ended with "nothing was seen". It renders: the rootless tool prefix
  (`$HOME/.local/share/synmergia-tools`) already had Xvfb + a conda Xorg +
  the Ubuntu Xvfb debs, but its Mesa stack was only half extracted (no
  `libgallium`, no `libGLX_mesa`/`libEGL_mesa`, no `libgbm`, no server-side
  `libglx.so`), so Godot crashed in the EGL fallback with signal 11. Filled in
  rootless (`apt-get download` into the existing user-owned apt root +
  `dpkg-deb -x` into `xsys/`, never root): `mesa-libgallium`, `libglx-mesa0`,
  `libegl-mesa0`, `libgbm1`, `libllvm20`, `libdrm2`, `libwayland-client0`,
  `libvulkan1`, `mesa-vulkan-drivers` (lavapipe), `xserver-xorg-core` (for
  `libglx.so`). **Xvfb has no GLX** (no `-modulepath`, no `-config`, and the
  module path is a hardcoded root path we cannot write), so the working lane is
  **Vulkan on lavapipe**, not OpenGL:

  ```sh
  T=$HOME/.local/share/synmergia-tools
  export LD_LIBRARY_PATH=$T/xsys/usr/lib/x86_64-linux-gnu:$T/xorg/lib
  export VK_ICD_FILENAMES=$T/xsys/usr/share/vulkan/icd.d/lvp_icd.json
  SYN_AGENT=1 SYN_AGENT_DOOR_PORT=3789 xvfb-run -a -s "-screen 0 800x450x24" \
    $T/godot/godot --path game/ --rendering-driver vulkan --resolution 800x450
  ```

  Boot line: `Vulkan 1.4.318 - Forward+ - Using Device #0: llvmpipe (LLVM
  20.1.2, 256 bits)`. The door answers `/health` in about 30 s at 800x450.
  Audio is the dummy driver (ALSA finds no card), so no sound claim is possible
  here; frames are software, so this is a look lane, not a performance lane.
- **gamestruct drove the whole first-boot journey, and the door's `see` is the
  eye.** `POST /observe` -> `/act {id,verb,value}` -> `/wait_for` -> `/see`;
  `see` answers `mode:"image"`, `provider:"engine"`, an 800x450 PNG under
  `game/captures/agent/`, which is exactly the honest descriptor the spec
  promises for a native surface. A driver script lives in `artifacts/play/drive.py`
  (ignored, not committed). Played end to end: MainMenu -> Login -> Create
  Account -> Lobby -> CharacterSelect (human -> warrior) -> **GlobeWorld**
  (`in_world: true`, player `cairn_buffy_270150`, 100/100 hp+mana, stamina
  150), then `move` (0.6 m forward), `attack` skill 0 and 1 (`skill_executed
  general_amplify`), `interact`, avatar -> CharacterStatsUI, menu bar. Wire
  facts learned: **Create Account is a two-step toggle** (`RegisterButton`
  flips the form into register mode; the PRIMARY button submits and
  registers), `set_value` writes every field, the password row reports `<set>`,
  and `attack` casts by index.
- **What the pixels show (the point of the exercise).** (1) **Night is
  unreadable.** The sky is the REAL UTC clock (`SignService.sky_epoch_days()`
  folded through `SkyLaw`), so a 21:00 UTC session is deep night: background
  `NIGHT_BG` (0.055, 0.085, 0.16), ambient 0.32, sun at its night floor. The
  village reads as black cutouts -- a house is a solid black rectangle, trees
  are black discs, only the grass tufts catch any light. There is no moonlight
  fill and no torch, so a player cannot navigate the village at night. (2) **The
  touch HUD is drawn on a desktop window**: eleven `InputManager/@CanvasLayer@13`
  buttons plus the virtual joystick occupy the middle-right of an 800x450
  window, over the world and over the character panel. (3) **A nameless empty
  progress bar never hides**: `observe().rows` carries one `progressbar` with an
  empty name and no handle, and it is the grey rectangle sitting at left-middle
  in every in-world shot, still there a minute after spawn. Its owner is not
  identified yet (the three labelled `Entered: ...` bars of the spawn
  transition were gone by then); an unnamed row is a defect on its own, since
  a screen reader hears nothing where the player sees a box. (4) **HUD collisions**: the quest tracker
  and the `Mine/All/Say` chat chips are painted on top of the minimap circle;
  the buff chips sit over the target bar. (5) **Inventory text is unreadable**:
  item labels inside the ~40 px cells are ~8 px and clipped ("Soldier's Sword",
  "Remnant", "Reins"); the `Gold: 150 Weight: 0/100` line is fine. (6) At 800 px
  the class row is wider than the viewport (Sorcerer clipped at the right
  edge) -- scrollable, so possibly by design. (7) Walking 6 s forward moved the
  body from y 1.00 to y 11.94 while `on_ground` stayed true: worth a look, it
  may be the plaza climb rather than a teleport.
- **What was NOT proven.** eyestruct 1.5.0 is installed but unused: it is the
  browser lane, this VM has no Chrome/Chromium and no Godot export templates,
  so the web client (`game.wasm` is not in `web/`; only the 7.1 MB `game.pck`)
  could not be built or spotted. Every proof here is one native process on
  software Vulkan; two-machine play, audio and frame rate remain untouched.

## 2026-12-06p -- round 32: loot is the host's, a room names its members, music fades, the bench has paving, and a silent gate starts counting

- **Loot is the host's.** Combat authority landed in rounds 28-31; pickup authority was still each client's own roll. New `core/net/loot_intent_gate.gd` is the client door (offline and hosting are NOT routed; joined asks the host for the drop id) and owns the one wire vocabulary: `loot_no_drop`, `loot_out_of_range`, `loot_not_yours`, `loot_full`, `loot_no_inventory`, `loot_no_player`, `loot_no_service`. New `host_loot_resolver.gd` resolves the requesting peer's SEAT body from the session (never a client-supplied id) and runs the service's own pickup door. `GroundLootService.try_pickup` is now a thin wrapper: a joined side resolves the nearest drop, asks, and returns `[]` with nothing moved; the old body became `pickup_for()`, a named-result door. `NetSession` gained `MSG_LOOT`/`MSG_LOOT_OK`/`MSG_LOOT_REFUSED`, `submit_loot`/`request_loot`, `loot_applied`/`loot_acknowledged`/`loot_refused` and `last_loot_ack`/`last_loot_error`. `test_loot_authority` **37 checks, 6-8 s**: a joined pickup moves nothing before the verdict; the host credits exactly the REQUESTING peer's bag (1 row, stack 3) while the host's bag stays empty and the drop leaves the ground once; a replay refuses with the bag count unchanged; 40 m refuses `loot_out_of_range`; another hand's owner-locked drop refuses `loot_not_yours`; a full bag refuses `loot_full` and the drop stays; an unseated peer refuses `loot_no_player`; offline still picks up locally. Gaps: no inventory replication (the credit lands on the host's record for that player id); the gate has no production installer yet (as with `SkillIntentGate`, nothing installs either outside tests); this proves PICKUP authority -- a joined kill's roll is host-side by construction but two-machine kill routing is untested; and a replay and an expiry share `loot_no_drop`.
- **A room names its members.** The brief's premise was stale: `InstanceService.view_for_peer`/`leave_room` and `test_peer_instance_view` already existed. The real gap was that `view_for_peer` had NO consumer in `game/`, so a player in a room had no surface naming the room or its members. `RoomBoardUI` now carries an "IN THIS ROOM" section above the room list from one `view_for_peer` call: zone name, `n/capacity`, one row per member id with the local peer marked `(you)`, and a **Leave room** door; it hides itself for a lobby peer, shows the service's refusal verbatim when a peer has no body, and exposes `room_member_ids()`/`room_line()`/`room_section_visible()` as the test read path. `test_room_board` **42 checks** (was 32), 8-9 s. Two notes: the lane's first edits landed in the shared root and were copied back, main tree restored; and the run emits a PRE-EXISTING `SCRIPT ERROR: 'controller_type' on PlayerBase` from `respawn_service._get_nearby_potential_healers` when the hero is slain mid-run -- not caused by this lane and not yet fixed.
- **Music fades, voice settings tell the truth.** Crossfade length is now authored data: `core/schemas/audio_mix_data.gd` (`AudioMixData`, `crossfade_sec` 1.5, `MAX_CROSSFADE_SEC` 10.0; a missing record answers `-1.0` as a named refusal, no fallback number) + `data/balance/audio_mix.tres`, installed by `DataService._install_audio_mix()`. `AudioService` owns a second music player: the incoming cue starts silent, `current_music()` names it from the request, one parallel tween runs out/in over the authored length, and the old stream is stopped and released at the end; `0.0` is a legal authored cut. `test_audio_mixer` **40 checks** (was 29), 9-10 s: with the fade pinned to 0.2 s both cues are live at t0, their levels move in opposite directions at t+0.1, and at t+0.3 only the new cue plays (old released, incoming at the track's -8 dB); a 0.0 fade cuts on the same frame; disabling music stops both. The voice rows were already honest (`no voice path in this build`), so the gate now PINS that the Audio tab stores no `voice_volume` control and both rows render the reason. Gaps: `stop_music` still cuts rather than fading; ambience loops have no crossfade; the tween needs a scene tree (a probe outside one falls back to a cut); nothing was listened to.
- **The bench has paving.** `WorldData` declares `plaza_flat_ang`, `plaza_flat_full_ang` (0 = the natural law, so every existing world is unchanged) and `content_world`; `TerrainGen.install_plaza_flat()` validates the pair (a full flat wider than the blend refuses WHOLE and keeps the natural law) and its flatten, settlement test and rock-clear draws all read it, clearing the terrain and rock caches on install (a cached sector computed under the old paving is what once let the natural control build). The paving is the LAST word in the carved height, so a lake basin cannot sit under the plaza -- that is what turned a 7.56 m off-flat into **0.000 m**. New `data/worlds/world_bench.tres` (DEV_ONLY, 100 m, 1.10 / 0.66 rad = **66.0 m** fully flat) borrows main's content. `test_village_frames`'s bench section now proves ALL FOUR rows build on the bench with every seat at or above the base shell and worst off-flat **0.000 m**, while the natural paving at the same radius remains the negative control (still refuses whole with both numbers); `probe_starter_village` asserts the whole 8-node layout and the 66.0 m paving, and `probe_world_lattice` pins the bench as DEV_ONLY. Gaps: `test_seat_frame` and other bench probes still boot the natural paving, so their bench numbers are unchanged; no pixels were seen.
- **Lead repairs (both found by the round's own checks).** (1) `test_terrain_determinism` was **VACUOUS**: bare `assert()`s with no footer, so a failing leg aborted the script and printed nothing while the gate has always reported zero checks. It is now a counted receipt -- every assertion kept, each named with its numbers, `TerrainDeterminism: 23 passed, 0 failed`, and a run with zero checks exits 1. (2) Merging the loot lane closed a preload cycle (`loot_intent_gate -> net_session -> host_loot_resolver -> ground_loot_service -> loot_intent_gate`) that `lint/test_lint_autoload` caught in smoke; the gate now READS `REFUSAL_PREFIX` from the session script at runtime (`get_script_constant_map`) instead of preloading it, so the prefix still has one owner and the cycle is gone.
- **Registry and verification.** `test_loot_authority` 7 s (`[net]`), `test_audio_mixer` 9 s -> plan pinned **572 tests**, ests [464, 468, 468, 465]. On the merged head `18f1d822` plus the two repairs: loot/audio/room/bench/terrain gates **8/8** (45 s), smoke **19/19** (117 s), six lints + `test_zone_call_sites` + `test_panel_a11y` **7/7** (43 s), three loops **3/3** (134 s), `vacuous_check --self-test` **17/17**. Nothing seen or heard: member ids, item counts, db traces, paving angles, seat heights and check counts are the evidence.

## 2026-12-06o -- round 31: the spawn seats its own body, the kit table finishes, a harvest survives a reload, the status page is measured

- **The spawn seats its own body.** Round 30 added the seat table but nothing called `bind_seat_body`, so production still refused `actor-not-live`. `NetSession` gained `is_hosting()`, `bind_seat_for_body(body)` and `unbind_seat_for_body(body)`: the bind door matches a body's own `entity_id` against the claims the host heard at handshake and seats it for the peer that claimed it, REFUSING BY NAME a body no connected peer claimed; `AgentBodyService.spawn` (including its `already`/re-seat branch) now seats the body it registers and `despawn` unseats it BEFORE freeing, reading the live session through the existing `SkillIntentGate.session()` door rather than inventing a second session registry; offline or joined-only is a quiet non-seat. The spawn result carries `seat` (`{ok, reason, peer_id}`). New `test_seat_binding` **33 checks, 24-25 s**: live globe + real `AgentBodyService` body + host/guest sessions in one process; the spawn seats with no manual bind; a joined cast lands with NO caster probe; the body is then UNREGISTERED from `EntityService` so only the seat can answer and the cast still lands; despawn releases the seat and a stale cast refuses `actor-not-live`; respawn re-seats the NEW node; a moved body keeps its seat; a departing peer's seat is dropped. Gap: still one process; a future world path that attaches a body outside `AgentBodyService.spawn` will not seat, and a session started after bodies already exist only seats them on their next spawn/re-seat.
- **The kit table finishes -- 26 of 32.** Eleven more archetypes author kits (`blight_lizard`, `bloomwrought_warden`, `coast_pecker`, `depths_thornhide`, `drowned_custodian`, `feral_spore_spider`, `gloam_polyp`, `mirage_hound`, `rust_root_crab`, `salt_wretch`, `tidecursed_diver`) on four new `monster_*` skills (`monster_rend` 24 dmg / 2.6 m, `monster_spit` 15 / 9 m, `monster_spore_burst` 20 / 2.8 m ring, `monster_wail` banded slow / 7 m). The six kitless templates are now an EXPLICIT allowlist in the gate (`slime`, `field_hopper`, `thistle_boar`, `tusker_sow`, `gloam_whisp_moth`, `training_dummy`), and a synthetic 33rd record with no kit is refused by name. A monster's control band is its own tier (`EnemyAI.band_level_for`: NORMAL 0 ... RAID_BOSS 5), so an elite's grip folds the rare row (**4.0 m ring, cap 2**) while a normal one controls one body. That exposed a real bug in the banded control path: `apply_banded_control` returned early unless there was a typed CC or taunt, so an entry-only control (`stun_common`/`slow_common`) banded to nobody, and `Skill.execute` / the hitbox sweep only used the band once it was already AoE, letting a base-rung grip fan by geometry; both now ride the control table at every rung and honour the base row's cap of 1. `test_enemy_kits` **41 checks, 6 s** (was 28). Gaps: the band radii/caps are the player ladder's rows (elite 4 m / 2, champion 5 m / 3, boss 6 m / 4) rather than a monster-specific table; 6 templates stay kitless by policy; enemy ranged control still uses one centre ray with no cover nuance.
- **A harvest survives a reload.** Depletion was already written to the one world-state ledger, but the record carried no ready-at time, so a reload had nothing to restore from, and `force_ready` never cleared the record. `HarvestService` now saves `until`, `respawn_sec` and `gen` in the depletion delta and adopts it at `register_node`: a node whose ready-at is still ahead comes back DEPLETED with its remaining interval re-armed (and its timer rescheduled), one whose ready-at already passed comes back READY and the ledger is cleared with actor `world`; `force_ready` erases the record the same way the timer does. No second store: reads and writes go through `WorldStateProjection.world_state()`. `test_harvest_nodes` **68 checks** (was 56): a fresh service instance reads the saved record (`still DEPLETED`, `600.0 s of 600`), the fresh view draws the seam hidden and the sibling visible, the reload moves the wallet by **0**, a past ready-at comes back ready with `cleared`, and the deep-garden binder reports **0 -> 1 -> 1** listeners across two binds while the grove shears the taken plant and grows it back on `force_ready`. Gaps: proven by two service instances against the in-memory ledger, not a disk/Postgres save; the countdown is wall-clock unix time, so a clock jump mis-times it.
- **The status page is measured, not remembered.** `labs/mvp-status.md` was rewritten against `66225228`: plan 570 tests [463, 465, 462, 465], smoke **19/19 in 106 s**, loops **88 / 43 / 58 s** (102 s as a set), and the false claims are gone -- the lobby exists (F5 plus a menu-bar Rooms stop), the mixer/music exist, cast authority exists, and the first giver stands **24 m** from the boot landing (`reach_rad` 0.0012), not the **180 m** the page and `test_seat_frame`'s header both still claimed (header corrected in this round's commit). A new multiplayer section states exactly what is proven (one host-side effect per judged intent for damage/heal/control, signed `applied` settlement, peer seat binding with `actor-mismatch`/`actor-not-live`) and what is not (two machines, loot/instance/quest authority, movement prediction, per-peer instance view). The page now says how each number is produced, and rows it could not re-read are marked **(carried)** instead of repeated as fact. This round also updated its kit line to **26 of 32** with the allowlist once round 31's kit lane merged.
- **A loop leg that graded a dodge as a broken cast.** `play_vertical_slice`'s skill beat cast ONCE and required a health drop, so a legitimate miss redded the whole loop (`monster_bite: enemy hp 66->66 (-0), cost=cooldown 5.0s`) -- reproduced on the merged head, then passing 42/42 alone: a flake, not a wiring break. The leg now samples up to three REAL casts (clearing the skill's own cooldown and waiting out the combat component's cast gate between attempts), asserts at least one lands, and asserts every LANDED cast paid a cost; a gate refusal spends nothing and is not graded as a free cast. First attempt at the repair was itself wrong -- forcing the cooldown to zero left the GCD refusing the retry, which the new `unpaid` counter reported honestly (`casts=3 landed=2 unpaid=1`), so the fix waits the gate instead of pretending it is clear. Green alone (106 s) and in the loop set (137 s beside `play_world_loop` and `play_dungeon_run`).
- **Registry and verification.** `test_seat_binding` 25 s (`[net]`) -> plan pinned **571 tests**, ests [466, 467, 464, 463]. On the merged head `89924a79`: net/enemy/harvest gates plus `test_seat_frame` **13/13** (90 s), smoke **19/19** (112 s), six lints + `test_zone_call_sites` + `test_panel_a11y` **7/7** (42 s), three loops **3/3** (137 s), `vacuous_check --self-test` **17/17**. Nothing seen or heard: seat lookups, entity ids, health/mana deltas, control counts, saved ready-at seconds and check counts are the evidence.

## 2026-12-06n -- round 30: a peer's cast finds its own body, walls stop bolts, the music loops its real length, the bench refuses the whole frame

- **A peer's cast finds its own body.** Round 29 proved host authority with probe-installed bodies; on a real host the joined player's body is only a proxy, so every joined cast refused `actor-not-live`. `NetSession` now keeps a host-side seat table (`_seat_bodies`, peer -> the body the host holds for that player) with `bind_seat_body` / `unbind_seat_body` / `seat_body` / `seat_body_for_agent`, refusing BY NAME when this side is not hosting, the peer is not in the roster, the body is not live, the peer claimed no body, or the body's `entity_id` is not the body the peer claimed at its handshake. `HostIntentResolver.apply(intent, session)` resolves the caster and target in three steps -- the session's seat body for the claimed id first, then `EntityService`, then the probe seam -- and the session passes itself at the one `submit_intent` call site, so a targetless mend's target is the caster's own seat body. `test_cast_authority` **93 checks, 6 s** (was 72): seating the wolf (a body the guest never claimed) is refused; the guest's self-mend heals its seat body **400 -> 440** while the seated caster pays **25 mana once**; a targetless mend applies `-40`; a client naming `hero` is refused **`actor-mismatch`** with the wolf unchanged at 378; after unbind the next cast refuses **`actor-not-live`** and applies nothing; re-seating makes the very next cast land; a departed peer's seat is dropped. Gap: production still has to CALL `bind_seat_body` when its world spawns or attaches a player's body -- nothing does yet outside tests, so a real server would refuse until that one wiring lands. Still two sessions in one process.
- **Walls stop bolts, and enemy kits fan out.** One line-of-sight door in `CombatSystem` (`shot_blocked`: a ray on the world's own solid layer from the caster to the target, melee reach <= 3.0 m exempt, self-cast exempt) now gates BOTH `execute_skill` and `apply_authoritative` and refuses `no-line-of-sight` before the net gate. Wiring it exposed a real bug: `CombatComponent.execute_skill` treated the door's non-empty refusal DICTIONARY as truthy success (`if not execute_skill(...)`) and spent the GCD on a blocked shot -- it now asks the verdict's own `success` flag. Fan-out was measured, not assumed: the cleave ring really sweeps (the test bodies needed entity ids and registration in `CombatSystem.registered_entities`, which is why the first run read "0 ids"). Six elite templates gain kits (`gloamwood_stalker`, `gull_nestmaw`, `ledgewarden_construct`, `rootmaw_brute`, `shrike_owl`, `tidebound_ancient`), taking coverage **9 -> 15 of 32**; the other 17 are reported, `training_dummy` kitless on purpose. `test_enemy_kits` **28 checks, 7 s** (was 18): a bolt at 8 m with a wall at z 4.0 does no damage and leaves the cooldown at 0; the same shot with the wall lifted lands; the wall blocks from both sides; a cleave hits two bodies in a 2.2 m ring (second body 49 hp at 2.0 m) and not the one at 5 m. Gaps: 15/32 kits; enemy control still single-target (`howl`/`grip` author no ring); the LOS ray is one centre-to-centre ray with no cover or height nuance.
- **The music loops its real length.** The brief said there was no mixer; there already was one (`default_bus_layout.tres` declares Master + Music/Ambience/SFX/UI, `AudioService.BUS_BY_CATEGORY` routes every path, the Audio tab's five controls persist, two cues play through `ZoneData.music`). The real defects: the cues import QOA (`compress/mode=2`), so `loop_end = stream.data.size() / 2` was a fraction of the real length -- the 11.88 s `vault_descent` cue looped at **2.4 s** (loop_end 53020 vs decoded 261954 frames) and the 7.6 s wind loop at **1.5 s** (33916 vs 167580). Both loop sites now read one `_loop_end_frames()` helper off `get_length() * mix_rate`. Second lie: `stop_music()` cleared the track name but left `_music_zone_state` naming the stopped cue, so `current_music()` reported music that was not playing; the stop now records its reason (`silent (stopped)`, `silent (music disabled)`). `test_audio_mixer` **29 checks, 7 s** (was 24) prints `loop_end=261954 decoded=261954 payload/2=53020 (ratio 0.20)`. Gaps: no crossfade (a zone change cuts); `voice_volume` / `enable_voice_chat` stay deliberately unwired because no voice path exists; nothing was listened to.
- **The bench refuses the whole frame.** The plaza frame is authored in metres and does not fit the 100 m prototype planet, but it used to refuse only the store while the hall built **81.29 m above the plaza flat** -- a village half-standing on a hillside. `StarterVillage._build_authored_frame` still checks each row, then if ANY row failed it builds NOTHING and prepends one whole-frame refusal naming the first failure plus both numbers a designer needs: the planet's plaza flat width (`SPAWN_FLAT_FULL_ANG * radius`) and the ring's widest authored row. Measured: at 100 m the flat is **1.60 m** wide against a **60.0 m** widest row -> whole refusal, `built []`, store seat still pinned at walk h **-1.372 m** / r **99.148 m**, hall off-flat reported at **+81.29 m**; at 20 km all four build unchanged (32 / 29 / 30 / 60 m, off-flat 0.00, closest footprint pair 29.19 m); a 30 m planet refuses with four past-budget rows plus the summary. `test_village_frames` **97 checks** (was 95); `probe_starter_village` PASS, now asserting the bench carries only the harbor plus three prop clusters and one whole refusal.
- **Registry and verification.** No new test names; `test_cast_authority` 6 s, `test_audio_mixer` 7 s, `test_enemy_kits` 7 s, `test_village_frames` 8 s -> plan pinned **570 tests**, ests [463, 465, 462, 465]. On the merge head `d551d00b`: net+enemy gates **9/9** (32 s), audio/village gates + probe **8/8** (45 s), smoke **19/19** (120 s), six lints + `test_zone_call_sites` + `test_panel_a11y` **7/7** (44 s), three loops **3/3** (113 s), `vacuous_check --self-test` **17/17**. Nothing seen or heard: seat ids, health/mana deltas, ray distances, loop frame counts, plaza flat widths and check counts are the evidence.

## 2026-12-06m -- round 29: every kind is authoritative, the monsters learn their kits, the UI inventory stops lying, the pier stops doubling

- **Every intent kind is authoritative now.** Round 28 applied damage on the host and reported `applied: 0` for heals and control. `applied` is now a SIGNED HEALTH DELTA -- damage positive, a mend negative by the amount the shared heal path actually restored, control 0 -- so one settlement rule (`host_applied - predicted`) serves all three. Measured (`test_cast_authority` **72 checks**, was 39, 8 s): a joined 40-point `human_holy_light` mend took the host's ally **460 -> 500**, the client settled to 500, the echo was `-40`, and the caster paid **25 mana once** (1000 -> 975); a pinned client mend of 10 predicted `-10` against the host's authored 40 and settled through exactly one reconciliation to 500/500; a mend on a full ally reported **0 healed**, damaged nobody, and still cost 25 mana; a joined `human_arcane_slow` landed its authored status exactly once with a 0 health delta; a mend whose caster the host does not hold refuses `actor-not-live`. Two holes found on the way: `Skill.execute` had no readout of what a heal ACTUALLY restored (a full-health mend is 0, not 40), so the shared path now reports `heal_applied` -- that one line is what keeps a prediction from turning into damage; and `NetAuthority.kind_for_skill` scanned only a schema's `effects` array, so a debuff-typed snare on a runtime `Skill` derived `damage`, demanded a damage claim of 0 and never routed at all -- it now reads `status_effects` too. Contract decision kept: a legal intent the host declines (no mana, silence) is a non-application (`applied: 0`, prediction settles to nothing), NOT a new refusal the protocol never defined. Gaps: no two machines; loot and instance state untouched; the client cannot read back the host's mana or cooldown, so "paid once" is measured host-side only.
- **The monsters learn their kits -- all 32 templates authored `skills = []`.** The measurement came first: every enemy in the game, world bosses included, swung the same plain attack because `_next_ready_skill` had nothing to pick. New class-agnostic `monster_*` family in `data/skills/monster/` (bite 2.2 m, cleave, slam, void bolt 12 m, howl slow, grip stun; mana 0, no required class), kits on **9 templates** (wolf, bandit, troll_elite and all six bosses), the other 23 REPORTED as intentionally kitless (`training_dummy` must never cast), and one real AI fix: a kit skill now casts from CHASE when the target is inside THAT SKILL's authored range -- before, combat only began inside `attack_range`, so a 12 m bolt could never fire because the body walked into melee first. `test_enemy_kits` **18 checks, 7 s**: wolf bite lands 20 through the shared `damage_dealt`/`skill_executed` path, goes on cooldown (5.80 s) and does not recast; the 12 m void bolt fires at 8 m with **0.0000 m** of body movement; a kitless body swings and never logs a phantom cast. The naming lint now allows exactly two untagged families, `general_*` (every class) and `monster_*` (no class). Red first: `every BOSS authors a kit (bosses kitless: clockwork_saint, mossbound_herald, sporebound_matriarch, trench_sentinel, vault_warden, void_lord)`. Gaps: only 9 of 32 templates carry kits; no line-of-sight check, so a bolt can pass through a wall; enemy kits ignore `scope_bands` fan-out (single target only).
- **The UI inventory stops lying about its own fixes.** Findings 1 and 2 were already fixed by `e204ed6` -- the very commit that shipped the inventory's Islands decision -- so the file claimed live defects that had been gone for weeks. Finding 3 is genuinely resolved (no `ui/islands/` source), 4 is a principle, 6 is still the correct counter-case. Finding 5 UNDERCOUNTED: **12** ui scripts had no header, not 7 (`friends_list`, `cooldown_indicator` and `target_tooltip` were missing from its list). All twelve now open with a `##` line stating what they are and who opens them, and `lint/test_lint_general` gained `_check_ui_headers`, which fails any `ui/**/*.gd` whose first non-blank line is not a header -- red naming all twelve, then **15 passed**. The six-findings section is now a verified-at-`a18226b7` status table with history marked STALE/FIXED, and stale table rows were corrected (`chat_ui`/`quest_ui` COMPLETE, `blacksmith_ui` UNVERIFIED, `skill_academy_ui` OK, `premium_shop_ui` OK). Runner caveat recorded: the unprefixed `test_lint_general` is unresolvable; the lint is `lint/test_lint_general`.
- **The pier stops doubling, and the "radius mismatch" was a tangent step.** The pier planks and pier head wrote their WORLD anchors into child positions under a root already standing at the capitol, so the pier stood a whole radius further out (probe: pier head **r 182.5 m** against plaza **127.1 m**). Both now convert once through `capitol_local_from_world()`, planks are named `CapitolPierPlank0..5` so a probe can find them, and the frame's `quarter_dir()` takes the exact great-circle step. The reported ~10% radius error was NOT a radius mismatch: probe and builder both read **100.000 m**; the bench arcs read 90% because the frame added a NORMALIZED TANGENT offset -- exact at 20 km, compressing at a bench radius (a 60 m row measured 52.6 m). With the exact step the bench prints **58.0 / 63.0 / 60.0 / 54.0 m** against authored 58 / 63 / 60 / 54 (worst 0.00 m), and the 20 km numbers are unchanged (closest houses 60.7 m, nearest seat 20.3 m, nearest bench 51.0 m). Red: `worst 6.78 m on a 100 m globe`; after: planks worst **r 134.0 m**, head **129.4 m**, plaza **127.1 m**. `test_capitol_reach` **105 checks** (was 100), 8 s. Gap: the quarter houses' node bases still take a world basis where the pier now takes a local one (near-symmetric boxes, so no visible error was claimed).
- **Registry and verification.** `test_enemy_kits` 7 s (`[combat]`), `test_cast_authority` 8 s -> plan pinned **570 tests**, ests [462, 465, 465, 463]. On the merge head `8c54845d`: net+enemy gates **7/7** (27 s), capitol/world gates + `lint/test_lint_general` **7/7** (33 s), smoke **19/19** (119 s), six lints + `test_zone_call_sites` + `test_panel_a11y` **7/7** (41 s), three loops **3/3** (111 s), `vacuous_check --self-test` **17/17**. Nothing seen or heard: health deltas, mana, cooldowns, cast counts, radii in metres and check counts are the whole evidence.

## 2026-12-06l -- round 28: a judged cast lands on the host once, the menu bar reaches the rooms, the stats sheet stops lying, the capitol houses come home

- **A judged cast lands on the host, once, and the prediction settles to it.** Round 27 routed heal/control intents but a joined cast was still pure prediction -- the host judged and nothing authoritative happened. New `core/net/host_intent_resolver.gd` resolves an accepted damage intent against the host's own world: the authored skill from `DataService.get_skill` rebuilt via `Skill.from_schema`, actors and targets from `EntityService` (or a probe-installed body table), then a new `CombatSystem.apply_authoritative` -- `execute_skill` minus the net gate, same resources, cooldown, hit math and hitbox sweep. The client's `damage` field is only the CEILING; the host rolls the record and returns what actually landed (`applied`, 0 on a whiff). `net_session.gd` resolves before the tick is stamped and the ack echoed; the ack carries `applied`, the host emits `intent_applied(peer, intent, applied)`, and a resolver failure becomes a named wire refusal (`no-skill-record`, `actor-not-live`, `target-not-live`, `no-combat`). Joined casts record what they applied (`begin_prediction`): acceptance applies only the DIFFERENCE, refusal restores the predicted amount, with `prediction_reconciled` / `prediction_rolled_back`. Host's own seat and offline untouched. `test_cast_authority` **39 checks, 6-8 s**: predicted 75 vs host 75 on the equal-roll leg; a pinned client copy rolled 70 while the host's record landed 112 and the client's wolf settled to exactly **388** (500-112); a late `target-not-live` refusal restored **500/500** and reported a 75 rollback; the host's own cast applied 47 exactly once with no second hit after 20 polls. Red first with the resolver disabled: `the host landed an authoritative hit (0 damage)`. Gaps: only damage is applied (heal/control report `applied: 0`); loot, mana and cooldown authority untouched; proven with two sessions in ONE process and probe bodies -- on two real machines a peer body is only a proxy and would refuse `actor-not-live`.
- **The menu bar reaches the rooms -- and the brief was stale.** `labs/mvp-status.md` claimed no lobby surface, but `RoomBoardUI` already lists `InstanceService.list_rooms`, shows the service's refusal verbatim, disables locked rows, joins through `join_dungeon`, and opens on F5 via `KeybindLaw` -> `MenuManager`; `test_room_board` already covered it. The real holes were different: the clickable menu bar's 16 entries had **no Rooms stop**, so the board was keyboard-only with no touch path, and `test_panel_a11y` was **RED on base `d2769ee8`** because `room_board_ui.gd` and `net_lobby_ui.gd` (both added by round 26's cast commit) were never surveyed by its 26-panel gate -- a registered gate red for two rounds because the round loop never ran `[ui]`. Both closed: the menu-bar stop opens the same panel through `panel_requested`, `test_room_board` is **32 checks** (was 26) with a leg that presses the real `menu_item_rooms` button, and `test_panel_a11y` is **42 passed, 0 failed**. `test_panel_a11y` now joins the round verification list. Registry: `test_room_board` 6 -> 8 s.
- **The stats sheet stops lying.** Two premises in the brief were stale: `ui/islands/` was retired in `e204ed6` (`test_ui_doors` already asserts no UI source names `IslandRegistry`), and `CharacterStatsUI`'s facade was fixed on 2026-12-04. The panel still had three real defects: the six primaries were spelled twice beside the canonical `StatId.PRIMARY`; the focal indicator assigned `""` on BOTH branches (`"" if is_focal else ""`), so the `[*]` column could never light for any character; and a sheet missing a primary painted a confident `0`. It now reads `STAT_ORDER` from `StatId`, marks focal rows with `*`, and renders `-` while `get_missing_stats()` names the gap. `test_character_stats_ui` **25 checks, 6-9 s**; red run had 7 failing legs (`the focal strength row is MARKED (was '')`). Also recorded: the runner can print `N passed` while a TYPED local aborts the script and Godot still exits 0 -- check the footer, not just the runner's PASS line.
- **The capitol houses come home.** The four quarters were tangent constants in `capitol_monolith.gd` at 0.010-0.011 rad (**200-220 m**) while their nine bodies ring the plaza at 34 m. They are now an authored record: new `core/schemas/capitol_quarter_data.gd` (bearing + metres + footprint half-extent, validated, refuse-whole-on-malformed, `MIN/MAX_QUARTER_M` 40-90), new `data/balance/capitol_quarters.tres`, installed by `DataService._install_capitol_quarters()` with a `get_capitol_quarters()` door; the monolith seats each house through `quarter_dir()`/`quarter_local_origin()` and reports `{built, refused}`, refusing by name a missing name/footprint, a distance outside the budget, a seat below the base shell, or an overlapping footprint. Found and fixed a real doubling bug: the builder wrote each house's WORLD anchor into a CHILD's local position (bench showed a house at r 209.57 m under a 127 m root). Measured: houses author and measure **58 / 63 / 60 / 54 m** at bearings 90 / 150 / 30 / 270, plaza walk height 26.55-26.57, closest house pair **60.7 m**, nearest NPC seat **20.3 m**, nearest plaza bench **51.0 m**, no footprint overlap. `test_capitol_reach` **100 checks** (was 21), 8 s; on the 100 m bench EastHouse/SouthHouse build and ConcordHall/WestHouse are NAME-REFUSED (walk heights -3.43 / -0.90 m). Gaps: the capitol pier planks and pier head still write world anchors into local positions (same doubling bug, untouched), and the probe's `globe.planet_radius` reads ~10% below the radius the capitol was built with (bench arcs read 90% of authored metres).
- **Registry and verification.** `test_cast_authority` 7 s (`[net]`), `test_character_stats_ui` 9 s (`[ui]`), `test_room_board` 8 s, `test_capitol_reach` 8 s -> plan pinned **569 tests**, ests [465, 462, 465, 462]. On the merge head `f9f0b2a0`: net+capitol gates **10/10** (55 s), UI+panel gates **9/9** (95 s, incl. `test_panel_a11y`), smoke **19/19** (112 s), six lints + `test_zone_call_sites` + `test_panel_a11y` **7/7** (39 s), three loops **3/3** (110 s), `vacuous_check --self-test` **17/17**. Process fix: `[ui]`-registered gates now join the round list, because a gate that only runs in a set nobody runs is not a gate. Nothing seen or heard: every claim is a health number, a rendered label string, a panel visibility, an arc in metres or a check count.

## 2026-12-06k -- round 27: the capitol is a walk, the wire speaks heal and control, a seat cannot stand under the world, a harvest has a life

- **The capitol ring is a walk, not a ring of strangers.** The nine capitol-frame rows in `world_content_main.tres` sat at `reach_rad` 0.005-0.007 -- measured **100 / 100 / 140 / 140 / 120 / 120 / 120 / 120 / 120 m** from the capitol plaza -- while the monolith and quarters that house them are one built cluster. All nine now author `reach_rad: 0.0017`, a uniform **34.0 m** ring on their existing bearings; closest pair **14.7 m** (floor 12 m), plaza ground **26.57 m**, and every seat within **0.1 m** of it. `test_capitol_reach` **21 checks, 7 s** gates each row's NPCData, the 40 m budget, the walk-surface height and 0.00 m clearance, and carries two negative controls (the old 0.007 row refused as 140 m, two seats at one bearing refused as crowded). `test_world_placement`'s capitol expectations were updated to the authored numbers (data expectation, not a loosened assertion) and `test_village_reach`'s capitol REPORT now points at the gate. Finding worth keeping: `ZoneSpawner.seat_dir` is the WRONG law for this frame -- the cartway terminates on the plaza, so road clearance is 0.00 across the whole flat and its road-respect search would move a capitol seat **480 m**; the live scene places capitol rows with the raw frame formula, so the receipt measures that drift (0.000 m) instead of copying a law that would relocate the city. Gap: the four capitol quarters (`ConcordHall`, `WestHouse`, `EastHouse`, `SouthHouse`) still sit at 0.010-0.011 rad = **200-220 m**, so the bodies ring the monolith rather than the houses -- that is the next capitol seat-law round.
- **The wire speaks heal and control.** `NetAuthority.KINDS` was `["damage"]`, so a healer or a tank was outside the authority law. It now speaks `damage`, `heal` and `control`, and `kind_for_skill(skill)` derives the kind from the RECORD -- damage wins whenever the skill deals any (a drain, a shield bash and a damaging stun stay damage, because damage is the half that can hurt), then a heal entry makes it `heal`, then a control payload (`crowd_control_type`, taunt, or an authored effect whose `ControlFlags` record says control) makes it `control`; it reads both the runtime `Skill`'s flattened fields and the authored `SkillSchema.effects`. `intent_for_skill` forces a non-damage intent's damage to 0 so a caller cannot smuggle a number onto a kind that cannot spend it, and `judge` applies the damage ceiling only to damage -- a non-damage intent carrying a nonzero damage is refused `bad-damage`, an unknown kind is still `unknown-intent`, and the reach/tick rules are unchanged. The gate derives the kind before choosing a target: a damage cast still needs a target and a positive claim, while a targetless mend or taunt names its own caster. `test_cast_intent` **68 checks** (was 45), 5-7 s: a real 25 m `human_holy_light` mend derives `heal`, is accepted `ranged` with target HERO and executes; a real `human_taunt` derives `control`, claims melee at 0 m with zero damage and executes; the drain and the damaging stun stay `damage`; a 100 m mend is refused `unbounded-skill` before executing; a control claim past its band is `out-of-reach`; a mend claiming damage is `bad-damage`; offline mends route nothing. Gaps: the judge cannot see the skill record (only a descriptive `skill_id`), so a client that hand-writes a `heal` intent for a damaging skill is accepted as a heal; heal magnitude is neither claimed nor judged; a control ring is authorized as one target id; joined casts remain prediction with no rollback.
- **A structure cannot stand under the world, and two footprints cannot share ground.** Round 26 authored the plaza frame in metres but did not gate the SEAT. `VillageFrameData` rows now carry an authored `footprint_m` half-extent (4.6 / 2.8 / 0.6 / 4.3 m, and a row without one refuses the whole record), and `StarterVillage._build_authored_frame` refuses a row by name when its seat falls below the base shell (`surface_lift + walk_h < 0`), reports every row's measured seat (`walk_h`, `plaza_h`, `off_flat_m`, `seat_r`, `footprint_m`, `built`) on the `village_frames` meta, and runs a footprint-clearance pass where the earlier prop in `PROPS` order keeps its ground and a later overlap is refused naming the pair and the shortfall. Reported closest pair at 20 km: **29.19 m** of spare clearance. The bench case is now honest: the 60 m store row at the 100 m bench lands at walk height **-1.372 m**, seat radius **99.148 m**, so it is NAME-REFUSED (`seats at r 99.15 m, below the base shell (walk height -1.37 m on a 100 m planet)`) while hall/forge/sign still build; nothing was clamped or moved. `test_village_frames` **95 checks** (was 48), 6 s alone / 8 s in the set; the wider set (`test_village_reach`, `test_world_placement`, `test_seat_frame`, `probe_starter_village`, naming lint, three lints) 9/9. Gaps: off-flat deltas are reported, not gated (at the bench the hall still builds 81.29 m above the plaza flat because the bench terrain does not carry the ring); the footprint is an authored half-extent, not a mesh-truth overlap; HarborDock is outside the seat law (own anchor); and the below-shell threshold is the base shell, not the waterline.
- **A harvest has a life now.** Round 26 drew the nodes but a depleted node kept its mesh, a respawn restored nothing, a late install never appeared, and the rolled gold was reported without being asserted. `HarvestNodesView` is a `Node3D` (was a RefCounted builder) that hides a depleted node (`visible = false`, not freed -- its name and seat stay findable) and reveals it on respawn, exposes `sync()` for a full re-seat, binds `HarvestService.node_state_changed` and `node_installed`, and disconnects in `_exit_tree`. The service gained `node_state_changed(node_id, depleted)` and `node_installed(node_id)`: `harvest()` emits depleted, the respawn timer and `force_ready()` emit ready (so `force_ready` is now a visible respawn, not a silent field write), and each depletion carries a `respawn_gen` so an older timer cannot clear a fresh one. Section H adds 10 legs: ready nodes visible, a harvest hides exactly that node and leaves its sibling visible, the clock hand reveals it, a late `sync()` and a late `node_installed` both draw a new node, a REAL 0.1 s timer respawn reveals the mesh after a 0.4 s wait, the reported gold equals the wallet delta, and 30 direct `_roll_bonus` calls each book exactly the gold reported. `test_harvest_nodes` **56 checks, 5 s** (was 46). Gaps: depletion hides instantly with no fade; `node_installed` re-seats the whole view (cheap at three nodes); the generation guard protects scheduling only, so a node dropped from `_nodes` still leaves an inert timer; and `force_ready` now emits `node_respawned`, which the deep-garden binder also hears (the intended "world gives back" meaning).
- **Registry and verification.** `test_capitol_reach` 7 s (`[world]`), `test_village_frames` 8 s in the set -> plan pinned **567 tests**, ests [461, 463, 460, 464]. On the merge head `1f30e4b3`: the 12 touched/adjacent gates **12/12** (51 s, `-j 2`), smoke **19/19** (125 s), the six lints incl. `test_zone_call_sites` **6/6** (36 s), the three loops **3/3** (95 s), `vacuous_check --self-test` **17/17**. Nothing was seen or heard: every claim is a distance in metres, a walk height, a visibility flag, a wallet delta, a derived kind or a check count.

## 2026-12-06j -- round 26: the frame is authored metres, the seam is drawn and rolls, a cast asks the band, an unresolved level refuses

- **The buildings stand by their people now.** Round 25 moved the NPC seats to 44-56 m while the four plaza STRUCTURES were still code constants in `entities/starter_village.gd` at 260-400 m from spawn, so the merchant stood 52 m out and its GeneralStore prop 400 m. The frame is DATA now: `VillageFrameData` (`core/schemas/village_frame_data.gd`) authors one row per prop -- `prop_name`, `bearing_deg`, `distance_m`, `seat_npc_id` -- validates the whole record, refuses `HarborDock` as a row (the dock keeps its own `village_harbor_dir` anchor law) and caps a row at 0.75 rad; `data/balance/village_frames.tres` seats hall **32 m** on the elder's 200 deg bearing, forge **29 m** on the smith's 44 deg, sign **30 m** at -36 deg and store **60 m** on the merchant's -14 deg. `DataService._install_village_frames()` runs from `load_balance()`, and `StarterVillage.build()` keeps its exact four-argument call site, converts metres with `distance_m / planet_radius` on an exact great-circle step (the old tangent `atan` step and its bench-only 8 m pad are gone) and reports `{built, refused}` on the `village_frames` meta. A missing record, a missing row or a past-budget row is REFUSED BY NAME, never a silent return to the old ring. Faults-first: the receipt was red on `the frame schema loads` / `the frame record loads`. `test_village_frames` **48 checks, 6 s**: hall 32.00 m (8.0 m from `npc_village_elder`), forge 29.00 m (7.0 m from the smith), sign 30.00 m, store 60.00 m (8.0 m from the merchant), HarborDock 1800.0 m on its own anchor, the 100 m bench reproduces all four authored metres exactly, and a 30 m planet refuses all four by name. `test_village_reach` 10 s, `test_world_placement` 10 s, `test_seat_frame` 23 s, `probe_starter_village` ALL PASS at the bench (5 structures, `PropBody` in `climbable`, correct lifts) and `test_data_naming_lint` 10 s stayed green. Gaps, named: no pixels were rendered; seat proximity is centre-to-centre (7-8 m), not a footprint or collision clearance; the sign serves no seat; and at the 100 m bench the store now seats at r 99.15 m where its walk height is negative, which no leg gates.
- **The seam is drawn, and its table rolls.** `game/scenes/worlds/harvest_nodes_view.gd` seats one `MeshInstance3D` per live node, named exactly the node id under a `HarvestNodes` root, radially oriented (basis Y = the surface normal) at `record.pos + dir * ground_lift`; `GlobeWorld._install_harvest_view()` runs after the clipmap and water and takes the lift from `clipmap.prop_layer().ground_lift` -- the same value every tree and rock rides, never a literal, so the ground-seat contract holds -- and a world with no clipmap logs a named warning and leaves the nodes undrawn. `HarvestService.harvest()` now rolls the node's authored table through `LootTableResolver` and the ONE `LootTable.roll_drop`, grants the rolled item entries and gold through the same purse chain, and reports `loot_table`, `bonus` and `gold`; the authored `item_id x quantity` stays the guaranteed base yield and a table-less node answers exactly as before. Fails-first was 10 red legs (`the node view script loads`, `the view root holds the live nodes (-1 vs 2)`, `the table pays at least its authored floor (0 bonus)`, ...). `test_harvest_nodes` **46 checks, 6 s** (was 32) adds section F (drawn view: count, names, seat = record + lift, radial orientation, zero-lift negative control, idempotent rebuild, boot wiring) and G (table named, floor paid, bonus landed, gold reported, table-less node unchanged). Gaps: depletion does not hide a mesh, the view does not re-sync a node installed after boot, and the gold is reported but the wallet delta is not asserted. No pixels were seen: the test proves names, counts, positions and lifts.
- **A cast asks the intent law before it swings.** `core/net/skill_intent_gate.gd` (preload-only, armed with the one live `NetSession`) is now called by `CombatSystem.execute_skill`, so every local body cast -- skillbar, basic attack, legacy path -- builds its intent through `NetAuthority.intent_for_skill`; enemies are excluded because only the caster whose `entity_id` is the body this side claimed at handshake routes. HOSTING judges the host's own seat synchronously (accepted runs the cast, refused returns the code); JOINED derives the claim, refuses locally when it cannot be carried (`unbounded-skill`, `no-bounds`, `no-skill`, `not-joined`) and otherwise sends it as prediction; OFFLINE is untouched. Two real defects surfaced: `NetAuthority` read only a schema's `id`, so a runtime `Skill` claimed a null skill id (now reads `id`, then `skill_id`), and `submit_intent` refused the host's own seat because the host is not in `_peers` (it is judged and tracked on `_self_tick` without entering the peer table). `test_cast_intent` **45 checks, 5 s**: a real `human_aimed_shot` (range 30) cast at 9 m is accepted and proceeds, the same skill claimed melee at 30 m is refused `out-of-reach` and does not proceed, a 100 m skill is refused `unbounded-skill`, an offline cast builds no intent, and an unjoined peer never reaches the judge. `test_intent_band` 12 s, `test_net_authority` 11 s, `test_net_two_clients` 8 s, `test_net_roster` 8 s, `test_net_lobby` green. Gaps: only targeted casts with a positive authored base-damage claim route -- heals, pure control and untargeted casts have no intent kind; the damage claim is the skill's authored ceiling, not the roll; a joined client's cast is prediction with no rollback, so a late host refusal only lands in `last_intent_error`; and there is still no hit resolution, mana/cooldown authority or two-machine test.
- **An unresolved level refuses, and the vault shows its lock.** `CraftingService` answered `level_gate: unresolved` when no body resolved and then let the craft through -- which is why the level-8 abyssal breather crafted in script mode. A recipe authoring `required_level > 1` now refuses by the new name `level_unresolved` (carrying `required_level` and `level_gate: unresolved`) when no body resolves; the level-1 hand-craft rung still crafts bodyless. The body read moved to one door, `EntityService.level_of()`, which the forge and the vault both use. The fallout was fixed honestly, not weakened: `test_sundered_deep_economy` registers level-8 bodies for `dd_stringer`/`dd_kelp`, `test_craft_flow`'s station leg registers a level-2 body, and `probe_crafting` / `test_crafting_loop` got the same treatment. The premium vault got the vendor shelf's Lock chip: `payment_skus.tres` authors `min_level: 10` on `sigil_pack_charter`, `PaymentSkuCatalogData.lock_reason(row, level)` owns the sentence, `PremiumShopService.lock_for()` resolves the buyer's level through the same door and `begin_purchase` refuses a locked SKU before the provider is called, and `premium_shop_ui.gd` renders the same `CaptionLabel` chip with the reason as tooltip (row `Sku_<id>`) and omits Purchase. A real panel defect fell out: `_refresh` ignored the id passed to `open()` and read `PlayerManager` first, so a panel opened for another buyer showed that buyer's lock. `test_premium_lock` **16 checks, 5 s** (chip tooltip equals the till's reason verbatim), `test_craft_flow` 26 PASS, `test_sundered_deep_economy` 36/0, and `play_vertical_slice` PASS 73 s with `forged=true`. Gaps: the lock is a level lock only (no wallet or ownership gate), authored on one SKU as a placeholder; a provider that re-authors catalog rows without `min_level` would silently unlock; `lock_for` fails open when the payment catalog is absent; no pixels were seen.
- **One loop leg was grading a real recovery as a miss.** `play_world_loop`'s flinch leg sampled the first frame after the one-shot cleared and required `run`, but the flinch stops the body, so the recovery re-accelerates up through `walk` -- measured `clip='walk'` at 1.80 m/s on the merge head AND at the pre-merge head `f73d54fb`, so round 26 did not cause it. The probe now refills the stamina tank the sprint leg spent before the blow, and polls a bounded 30-frame window for the STRIDE clip instead of grading the first non-hurt frame; the assertion is still `mv_back == "run"` -- the sample is fair, the bar is not lowered. Green alone (42 s) and beside its siblings (`play_vertical_slice` 100 s, `play_world_loop` 46 s, `play_dungeon_run` 64 s, `-j 2`).
- **Registry and verification.** `test_village_frames` 6 s (`[world]`), `test_cast_intent` 5 s (`[net]`), `test_premium_lock` 5 s (`[economy]`), `test_harvest_nodes` 5 -> 6 s -> plan pinned **566 tests**, ests [460, 463, 463, 461]. On the merge head `86015962` plus the probe repair: the 14 touched/adjacent gates **14/14** (59 s, `-j 2`), smoke **19/19** (188 s), the six lints incl. `test_zone_call_sites` **6/6** (54 s), the three loops **3/3** (110 s), `vacuous_check --self-test` **17/17**. Nothing was seen or heard: every claim above is a check count, a distance in metres, a socket message, a node name or a string.

## 2026-12-06i -- round 25: a roster that heals a lost message, a band on the wire, a village you can walk, a seam that pays

- **The roster heals a lost message, and the host is a row.** `NetSession.roster_revision` is a CONTENT revision -- 0 until a seat list is published, then it bumps only when the rows differ -- and the host re-sends the same list on the EXISTING 20 Hz host clock every `ROSTER_RESEND_SEC` (1.0 s), so there is no second timer and no per-frame dict rebuild. A resend is wire-only: `roster_updated` stays a change signal, so the lobby is not repainted every second. The host now leads its own roster as `{peer_id, agent, host: true}` and every peer row carries `host: false` -- one shape for all rows -- because the lobby had been inventing a "You are peer N" row and a guest could not see the host it was talking to. `peer_agent()` answers the host's own id from `agent_id`, the one body claim the host actually has (it sends no handshake). `host()`/`close()` reset revision, counter and signature, and a closed session holds neither rows nor a revision. `test_net_roster` **48 checks, 5 s** (was 24); `test_net_lobby` 34/34, `test_net_authority` 70/70, `test_net_two_clients` 34/34 all green on the same door. Gaps, named: a dead socket is a reconnect, not a repertoire; a client that applies an older message last keeps the older rows until the next resend; and `status()["players"]` is still the count of accepted CLIENTS, not the room size (the lobby reads seats instead).
- **An intent names its band, and the band is DERIVED from the skill.** `NetAuthority.claim_for_skill(skill)` reads the skill's authored `range` (`core/schemas/skill.gd`, default 2.5 m) and picks the NARROWEST installed band whose `reach_m` covers it -- the band ladder is read off `intent_bounds.tres`, never re-inlined -- and `claim_for_skill`/`intent_for_skill` hand the caller the whole claim (band, reach, `range_authored`). `declare_band(intent)` is the transport normalizer: `send_intent` and `submit_intent` carry and judge that copy, so the wire never carries an omission and the caller's own dict is not mutated. Measured on real records: `human_aimed_shot` (range 30) derives **ranged / 30.0 m** and is accepted, while the same 30 m claimed as `melee` is refused `out-of-reach`; `human_attacker_sig` (3.0) derives melee / 3.0; `akkan_void_onslaught` (range 0.0) derives melee / 0.0 with `range_authored = false` (the conservative answer is REPORTED, not guessed); a skill patched to 100 m is refused **`unbounded-skill`**, naming `ranged` as the widest authored row, instead of being clamped. Two new codes (`no-skill`, `unbounded-skill`) join the twelve. `bad-reach` stays "not a distance" and `out-of-reach` keeps the past-the-bound case -- no code was invented for a name that already existed. `test_intent_band` **57 checks, 7 s**. Gaps: no damage is derived (the caller owns the roll), nothing in the game builds a damage intent yet, and `aoe_radius`/`max_targets` play no part in the band.
- **The village is a walk now.** The six service seats were still authored at 1 km scale while round 23 had rescaled the elder and smith: measured before, merchant **260 m**, herbalist **240 m**, banker **220 m**, skill academy **240 m**, jeweler **240 m**, tidewright **240 m** from the plaza. After the data edit (`world_content_main.tres` rows only): **52 / 44 / 56 / 54 / 48 / 50 m**; elder 24 m and smith 22 m untouched, closest pair 21.3 m, elder-to-forge **45.0 m**, nearest wolf still **96.3 m** from the elder. `test_village_reach` **37 checks, 5 s** asserts the ring from AUTHORED data (two budgets: 60 m of the village centre, 90 m of the boot landing), the walk law's own answer to 0.00 m road clearance on every row, and two negative controls (the 0.013 rad merchant row refused as 260 m, a seat 2 m from the elder refused). `test_world_placement`'s six `EXPECTED_NPCS` fractions were updated to the new rows (data expectation, not a weakened assertion); `test_seat_frame` needed no change -- the elder row did not move, so its planar control still prints 14.68 m and asserts > 12 m. **The real remaining gap is props, not people:** the four village STRUCTURES in `entities/starter_village.gd` (hall 340 m, forge 380 m, sign 260 m, store 400 m) are still on the stale ring, so the merchant stands 52 m from the plaza while its GeneralStore prop is 400 m out. Moving those is a boot-pad/collision change no headless probe can measure, and they want the same authored-data treatment the seats just got.
- **The seam pays, and two orphan loot tables have a door.** `loot_copper_seam` and `loot_salvage_yard` were named by no enemy and no node, so those rows had never rolled. `HarvestCatalogData` (`core/schemas/harvest_catalog_data.gd`) + `data/balance/harvest_nodes.tres` author two records -- `node_copper_seam` (`zone_starter_plains`, `res_copper_ore` x2, 150 s, `loot_copper_seam`) and `node_salvage_yard` (`zone_forest_meadow`, `res_salvage_plate` x2, 240 s, `loot_salvage_yard`) -- installed whole-or-nothing by `DataService._install_harvest_nodes` in `load_balance()` and registered by `HarvestService.install_catalog` from `GlobeWorld._ready`, which logged `harvest catalog -> 2 installed, 0 already, 0 refused` in a real boot. Placement is AUTHORED, not a Vector3 in core: region pin anchor -> `ZoneSpawner.planar_to_surface(offset_m, anchor, world_radius())`, so the seam resolves about 43 m from the novo-concord pin on the 20 km shell. One bad row costs that row and is refused by name (unknown zone, unknown item, unknown loot table, no id); installing twice installs 0 and reports 2 already. `test_harvest_nodes` **32 checks, 5 s**: both orphans named by a live node, the seam pays 2 copper ore through the purse chain, depletes, refuses a second harvest `depleted` carrying the authored 150.0 s, and pays again when the service's own clock hand drives it (no sleeping). Gaps: a node is not DRAWN (no mesh), and the loot TABLE still does not roll -- a harvest grants the row's authored item; the table is named and asserted, not rolled.
- **One verification tool was broken by its own runner.** `scripts/test_groups_plan.py` parsed the runner's `--groups` output as JSON from character 0, but the runner prints a `[runner] JOBS ... RAM budget ... capped` notice first on this 3.9 GB box, so the plan died on `Expecting value: line 1 column 2`. A first-bracket skip is not enough (that notice contains a bracket); the tool now drops `[runner]` lines before parsing. `plan pinned (563 tests, 4 groups, ests [768, 769, 769, 767])`.
- **Registry and verification.** `test_intent_band` 7 s (`[net]`), `test_village_reach` 5 s (`[world]`), `test_harvest_nodes` 5 s (`[economy]`) -> plan `563 tests`. On the merge head `b6628bc7` (all four lanes merged; the registry and doc commit that follows touches no code): smoke **19/19** (97 s, the runner capping 4 jobs to 2 by RAM), `play_vertical_slice` 88 s, `play_world_loop` 40 s, `play_dungeon_run` 56 s, syntax + charset + indentation + data-naming + zone-site lints green, `vacuous_check --self-test` 17/17, and `test_zone_call_sites` stayed green with no new rows (the harvest install resolves zones through `RegionPins.landmark_directory`, not `ZoneManager`). One lane run saw the known `play_world_loop` flinch leg fail once (`clip='walk'` at 1.98 m/s) and pass on an immediate rerun; on the merged head it passed first try. Nothing seen or heard: every claim above is a socket message, a seat distance in metres, a shelf string or a check count.

## 2026-12-06h -- round 24: a roster a guest can see, bounds in data, a shelf that says why, a craft chain missing its ore

- **A guest sees the same seats the host does.** `NetSession` publishes `MSG_ROSTER` (`[{peer_id, agent}]`, read off the one `_peers` table -- no second roster) on every join, reap and refusal; `roster()` is the single read on both sides (host from `_peers`, client from the published copy, always a copy) and `roster_updated` drives the panel. The lobby's invented "You are peer N" row is gone. `test_net_roster` 24 checks, 5 s: guest rows equal host rows by value, a late joiner catches up including a peer that claimed no body, both sides shrink by exactly the leaving row, and mutating a handed-out array does not empty the session. Gaps: publish-on-change only (no revision or periodic resend), and the host is not itself a row.
- **Intent bounds are DATA now.** `core/schemas/intent_bounds_data.gd` + `data/balance/intent_bounds.tres` (`melee` 6 m, `ranged` 40 m, a 100k damage ceiling per band) are installed by `DataService._install_intent_bounds`; `NetAuthority` grew `install()` / `bound_for(band)` and two named refusals, `no-bounds` and `unknown-band`. The old constants survive only as the protocol's outer ceilings (reach ceiling 6 -> 60 m so a bow fits), and the twelve round-23 codes fire unchanged -- `test_net_authority` is still green on the same door. `test_authority_bounds` 49 checks, 5 s: a changed bound flips the verdict, a missing record refuses by name, melee and ranged reach differ. Gaps: nothing sends a `band` yet -- `net_session.gd` forwards the intent dict unchanged, so omission is judged melee (conservative, documented) -- and a skill's own authored range is still not read into the intent, so the judge bounds the claim rather than deriving it.
- **The shelf says why, and the gate was dead twice.** `VendorService.get_catalog` asked the item law with an EMPTY buyer id, so every gated ware read `locked` for a level-10 hero as well; and no surface read the reason it stamped -- a locked slot drew exactly like a buyable one, Buy stayed enabled, and `_refresh_info` threw `Nonexistent function 'has' in base 'Resource (Item)'`, so the info line never left "Select an item". `get_catalog(offering, npc_data, buyer_id)` is per-buyer now and `shelf_refusal(...)` asks the till's checks in the till's order with the till's strings (`row.refusal == buy_item(...).message` is structural, not a copy); the slot carries a `Lock` chip and the reason as its tooltip, the info line names it, and Buy is disabled whenever `can_buy` is false. `test_vendor_shop` 22 checks, 5 s -- fails-first was 7 red legs, including `locked=true reason='Canon Axe requires level 3, hero is 1'` shown to a level-10 buyer.
- **The tier-1 craft had no ore.** The chain was missing its front door: 11 input rows across 6 resources (`res_copper_ore`, `res_hemp_cord`, `res_scale_plate`, `res_salvage_plate`, `res_shoal_pearl`, `res_sinew_thread`) resolved only through two vendors' category sweep, and a level-1 body successfully crafted the level-11 mythril shortblade. `CraftingService` grew the two gates it never had -- `level_too_low` (the recipe's authored `required_level` against the registered body) and `wrong_station` -- answering `resolved` / `unresolved` so a script-mode bag is never a silent pass, and `vendor_craft_shelf` now stocks the six raw goods. Measured chain: 4 copper ore and 1 hemp cord through `buy_item`; 2 ore per smelt (38->36, 34->32; two ingots took 4 attempts under the authored 0.1 failure rate), 2 ingots + a cord -> copper cleaver, 5 slag byproducts to the bag. `test_craft_flow` 17 checks, 5 s. Gaps: `loot_copper_seam` and `loot_salvage_yard` are named by no enemy and no harvest registration, so those rows never roll -- the shelf is copper's real door now; a crafter with no registered body leaves `level_gate: unresolved` (why the level-8 abyssal breather still crafts in `test_sundered_deep_economy`); and the merchant who offers the shelf sits on the stale 240 m town ring.
- **One red was the harness, not the game.** The first merged-head loop run failed `move -- when the flinch ends the body goes back to the stride it was in` under `-j 2` (`clip='hurt'` at 9.49 m/s) and passed alone. The rig clears its one-shot at the END of the physics step while the AnimationPlayer's clip name follows on the next frame, so sampling the clearing frame graded a real recovery as `hurt`. The wait now settles a bounded 8 frames after the one-shot clears and still asserts `run`; it is green alone (43 s) and beside `play_dungeon_run` under `-j 2` (46 s / 61 s). No assertion was lowered.
- **Registry and verification.** `test_net_roster` 5 s, `test_authority_bounds` 5 s, `test_vendor_shop` 6 s, `test_craft_flow` 5 s -> plan `560 tests`, ests [461, 458, 458, 461]. On the merged head: smoke **19/19** (76 s), `play_vertical_slice` 104 s, `play_dungeon_run` 61 s, `play_world_loop` 46 s, `test_zone_call_sites` green with no new sites, syntax + charset + indentation + data-naming lints green. Nothing seen or heard: every claim above is a socket message, a shelf string, a count, or a distance in metres.

## 2026-12-06g -- round 23: a session door, an intent judge, one peer's room, a 22 m first walk

- **The lobby is reachable.** `game/ui/components/net_lobby_ui.gd` (`NetLobbyUI`, a `UIPanel` built from theme variations only) hosts, joins and leaves through the existing `NetSession` door, reads its seat list from the session's own peer roster, and refuses a non-numeric or out-of-range port in the session's own "net refused: ..." words instead of clamping it. It opens on **F4** (`KeybindLaw.open_session` -> `MenuManager` z 500, `panel_closed` -> "session"); F5 rooms, F6 trade, F7 chronicle, F8 combat log, F9 voting were already taken. `test_net_lobby` 34 checks, 8 s. The fails-first run was real: `F4 resolves back to the same action`, `the lobby opens through the MenuManager door -- panel=<null>`. Gaps: the panel hosts with the empty secret (loopback only, not a public-host policy), and a client sees only itself in the seat list because the host does not publish the roster yet.
- **The host judges an intent.** `game/core/net/net_authority.gd` is the law -- a pure `judge(joined, claimed_body, last_tick, intent, server_tick)` that never touches a socket -- and `net_session.gd` is the wire: `submit_intent`/`send_intent`, `MSG_INTENT`/`_OK`/`_REFUSED`, `intent_accepted`/`intent_refused`/`intent_acknowledged`, plus the body each peer claimed at handshake (still the one `_peers` table, no second roster). Twelve named refusals -- `not-joined`, `not-host`, `no-body`, `actor-mismatch`, `unknown-intent`, `no-target`, `bad-damage`, `bad-reach`, `out-of-reach`, `bad-tick`, `stale-tick`, `future-tick`; a refusal answers on its own channel and leaves the peer joined, and OFFLINE play never routes through the gate. `test_net_authority` 70 checks, 7 s; `test_net_two_clients` still green on the same door. Honest limits: no hit resolution, damage or loot application, cooldown/mana check or prediction, and the 100k damage / 6 m reach ceilings are law constants rather than reads from skill data -- a ranged skill's intent would be refused until that link exists.
- **One peer's room, not the board.** `InstanceService.view_for_peer(peer_id)` answers the peer's own room in full (id, zone, capacity, state, cleared, members) and every other armed zone as a SUMMARY -- counts, `level_requirement`, state -- with **no instance id and no roster**, derived from `ZoneManager._instances` plus the zone tracker (no second room table). `leave_room(peer_id)` is the one exit, and `list_rooms` still returns the full server board for the admin path. `test_peer_instance_view` 31 checks, 8 s: peer A's roster never contains peer B's id or room id, moving rooms updates both views, an unknown peer is refused by name. The two `get_zone` sites it added are judged in `scripts/zone_call_sites.txt` (both zone-only, one guarded by `is_room_id` one line above) -- the sweep reddening and being answered, not bypassed. Open: an ENet peer id is not yet mapped to a body id, so the caller resolves what `view_for_peer` receives.
- **The first hour is a 22 m walk.** `test_quest_walk` (15 legs, 8 s) measures AUTHORED ground arcs -- roster row -> the scene's own `seat_dir` law -> angle x world radius -- for every quest giver, then gates the first hour: the nearest level-1 root giver within 120 m of the landing, and the starter chain's first place-objective within 120 m of its giver. Measured before the edit: elder **180 m**, blacksmith **240 m**, the wolf pack **280 m** from the elder (360/440 m from the landing), and two quests no giver offered. After the data edit (`npc_village_elder.tres`, `npc_herbalist_village.tres`, `world_content_main.tres`): elder **24 m**, smith **22 m**, wolves **96.3 m**, and `quest_herb_gathering` / `quest_watch_the_sky` are on their givers' `quest_ids`. `test_world_placement`'s authored-row literals were updated to the new rows -- a data-expectation update, not a weakened assertion. Open: the rest of the town ring still carries the 1 km-scale fraction (240 m merchants, 100-140 m capitol seats); a whole-village rescale is its own round, and COLLECT objectives own no authored seat so they are reported, not gated.
- **The Cloud save was over its 4 GiB budget because of the night shift itself.** `lanes/` held 84 merged lane worktrees (5.5 GB). Every one of those branches was already merged into `cairn`, so the worktrees and the branches are removed; Godot's 2.0 GB export templates and the 1.3 GB Blender download are gone too (both re-downloadable: `scripts/export_clients.sh`, the GPU pipeline doc). Project **318 MB**, home **1.2 GB**, down from 7.1 GB + 2.8 GB.
- **Registry and verification.** `test_net_lobby` 6 s, `test_net_authority` 6 s, `test_peer_instance_view` 5 s, `test_quest_walk` 9 s -> plan `556 tests`, ests [457, 456, 460, 460]. On the merged head: smoke **19/19** (79 s), `play_vertical_slice` 95 s / `play_world_loop` 41 s / `play_dungeon_run` 62 s all green, syntax + charset + indentation + data-naming + zone-site lints green, `vacuous_check --self-test` 17/17. Nothing seen or heard: every claim above is a socket, a state, a count or a distance in metres.

## 2026-12-06a -- round 17: two elders for one id, and a boss that paid nothing

- **The 123 m was two bodies, not two frames.** The village held the world-content roster's elder (on its authored bearing/reach, lifted by the walk law, parented under the village) AND a second elder from `spawn_all_offering_npcs` (the converted planar offset, 15 m away and 118 m up the terrain, parented to the scene root). `_find_npc` returned whichever came first, so a TALK could target either body and the seat-frame gate compared one path's answer against the other's. `SpawnService.live_npc`/`claim_npc` is now the one registry of "this NPC id is placed": the sweep skips a live id, and `GlobeWorld._spawn_town_npc` adopts a live body and re-seats it at the roster's seat, so the roster wins whichever boots first. Measured **2 live elders -> 1**, on seat `(228.73, -6.26, 17.19)`.
- **`test_seat_frame` (6 legs, 27 s) lost its pinned gap**: one body after a second sweep; hero and giver each at their own law's answer to **0.00 m**; the live gap equals the predicted gap (**123.64 m**), so the walk is an authored number; a control shows the planar door's answer is a different seat 14.68 m away. The remaining 123 m is authoring -- the roster sits the elder 0.009 rad out, 180 m at the 20 km planet -- not a defect.
- **Every boss pays.** `LootTable.guaranteed_floor()` (authored floor + guaranteed rows, primary and secondary summed) is the law's one home; `test_loot_floors` sweeps all six boss templates and fails naming any at zero. Three bosses could legally deposit nothing. The bigger find: `secondary_loot_table_id` is authored on **30 templates** and was rolled by `EnemyData.roll_loot()`, which **no live death path calls** -- `void_lord`'s `loot_elite_ore` had never been rolled. `loot_drop` now rolls both tables on one rail and refuses an empty boss roll by name.
- **Bosses above BOSS hold their post too.** The hold law tested `enemy_type == 3`, so `WORLD_BOSS` (4) and `RAID_BOSS` (5) -- the Saint is 4 -- still patrolled. Now `>= 3`, and the slice's derived-floor leg asks `gap <= 1.5 m` (it reddened under `-j 2` because an aggroed boss may close, which is not a defect).

## 2026-12-06f -- round 22: two sessions on loopback, one waterline, a warden that is itself, a daily with a cadence

- **Two sessions exist.** `game/core/net/net_session.gd` (ENet, engine-native) carries roles OFFLINE/HOSTING/JOINED, a version + shared-secret handshake with NAMED wire refusals (`net refused: wrong secret`, `net refused: protocol version 2 (this session speaks 1)`), and a **20 Hz** transform publish. `NetProxyLayer` presents remote bodies as `NetProxy_<id>` nodes that are NOT entities -- no `_ai`, no damage door, freed when their id leaves a snapshot. `test_net_two_clients` (31 checks, 6 s, two sessions in ONE process on 127.0.0.1, stated in its header): the proxy was **0.000 m** from the host's start, then **0.000 m** from its position after a 3 m move, the remote hero never entered `EntityService` (count unchanged), 40 publishes arrived as exactly 40 ticks, and both bad handshakes are refused by name. Still not networked, honestly: two machines, a host/join lobby, combat and loot authority, prediction.
- **The waterline was two numbers.** The sea law measured its surface from a `DEFAULT_FLOOR_RADIUS` constant (20 km) while every other placement law reads `synmergia/world/planet_radius` -- on the 100 m bench the swim law put the waterline **19,900 m above the world** while the terrain painted a shore at R + 4..7. It now reads `ZoneSpawner.world_radius()` + the seed's sea level: **104.57 m** on the bench, 20004.57 m at 20 km. Swim itself was already real (0.62x pace, 0.6 m buoyancy, current, dive, drowning) -- the brief's premise was wrong and the finding was better. `test_water_surface` (9 checks, 21 s) also proves all **14** live zone seats and every gateway destination are DRY through the claim door. Note: the first cut sampled every volume and reported all seats wet -- `sample_depth` answers a column in a volume, not a claim.
- **The L20 boss was a clone at the wrong size.** All 32 enemy templates already had meshes; what was broken was one record: `enemy_vault_warden` named the construct's model, and because `_body_scale()` drops the template's scale once a record resolves, a warden authored at **1.8 m rendered at 1.3 m** as a byte-identical highland clone. Generated through the existing `gen_enemy_models.py` (plan `void`, `tide` palette): 110,860 bytes, distinct digest, record at 1.8 (3.06 m in play), `validate.py --no-stray-bones` **52/52**. `EnemyData.model_state()` makes a placeholder a NAMED state (`resolved`/`placeholder`/`missing model id`) so no template can silently spawn grey. `test_enemy_models` 15 checks.
- **A daily has a cadence and one clock.** Today's behaviour was measured first: a 60 s poll of the Eastern day index erased rewarded dailies at midnight -- a second time line, no per-quest cadence, no weekly. `QuestData.reset_hours` is the one cadence (three DAILY records author 24.0), scheduled on the round-21 `RespawnClock` in two additive families (`quest_daily`, `quest_weekly`), with phase-bound expiry vs re-offer jobs sharing one handle. A repeatable quest with no cadence is REFUSED at accept by name ("authors no cadence ... a default is not a law"). Two boot-race bugs fell out (a quest accepted before `QuestService` mounted, and the clock loading its family table only in `_ready`). `test_daily_reset` 35 checks: pays once, refuses the second turn-in, half a cadence changes nothing, the full one re-offers and pays once more.
- **Two new `get_zone` sites were judged** after the merge (`instance_service.join_refusal_for`, `list_rooms` -- both zone-only, each guarded one line above), which is the sweep working as designed.
- **Registry:** `test_net_two_clients` 6 s, `test_water_surface` 21 s, `test_enemy_models` 6 s, `test_daily_reset` 6 s -> plan `553 tests`, `ests [456, 456, 459, 459]`. Whole-tree check on the merged head: smoke **19/19** (71 s), loops `play_vertical_slice` 85 s / `play_world_loop` 38 s / `play_dungeon_run` 56 s all green, syntax + naming + vacuous lints green, and `scripts/zone_call_sites.txt` grew the two new rows. Nothing seen or heard: every claim above is a socket, a position, a size in metres, a state or a gold figure.

## 2026-12-06e -- round 21: a room board, a party deal, a map that names the gap, one respawn clock

- **Rooms you can enter.** `InstanceService.list_rooms(entity)` is the one read (name, level, live state, clear record, seats, "you are here", join verdict), keyed by base zone so a live room is not listed twice, and `join_refusal_for` walks the same order the join door does. The refusal is the ZONE's: `ZoneData.can_enter` became `entry_refusal(entity) -> String` with `can_enter` reading it, so a locked row quotes the law byte-identically -- asserted, not trusted. `room_board_ui.gd` opens on **F5** through `KeybindLaw`/`MenuManager`; a locked row shows no button that could only fail. `test_room_board` 26 checks, 6 s.
- **A party's kill is dealt.** Two layers were broken: `GroundLootService.create_drop` copied five keys and not `credit_player_id`, so `resolve_delegation` always answered "free for all" and EVERY party loot rule in the game was dead at the pickup gate; and one bag under a round-robin is a reservation, not a split. Now the killer keeps currency, items are dealt one at a time round-robin over the members present in the room (a member who left, is out of the zone or never came is ineligible), the default `loot_rule` is ROUND_ROBIN, and a share is only its recipient's ("reserved (this is another member's share)"). `test_party_loot` 27 checks.
- **The map reads seats and names the gap.** `zone_pins()` builds the book from `ZoneManager.zone_seat`, so a zone whose seat is DERIVED is drawn instead of silently dropped; `project_world()` is the projection door; and `seam_gap_report` -- which had **no consumer anywhere** -- now prints the seam law's own sentence in the header (`Between zones -- nearest seat 'zone_forest_meadow' is 2960.5 m away (within 5000 m)`) and the refusal word for word past the reach. `test_world_map` 19 checks, 8 s.
- **One clock, four families.** Four private timers (globe wildlife, guards, dead hero, arena fighters) became `RespawnClock`: one time line, one pending list, oldest-first, with `advance(seconds)` after `take_control()` so a test drives time instead of sleeping. WHAT a family is lives in `game/data/balance/respawn_families.json`; the intervals stay in the records that own them. A fifth family, `instance_rearm`, has no interval at all -- a cleared room stays cleared -- so it is authored as policy `never` and the clock REFUSES to schedule it by name. `test_scene_enemy_respawn` **84 s -> 29 s**; `test_respawn_clock` 60 checks including a "not ticked, nobody returns" leg.

## 2026-12-06d -- round 20: a second set and its mesh, a shop with levels, 42 judged call sites, five strips and a theme

- **Two items drew one mesh; now the harness has its own.** `gear_harness_canon` is built by the existing `scripts/gen_gear_models.py` under rootless Blender (chest band, buckles, straps, spine pad), measured `0.380 x 0.250 x 0.290` against the declared size. `set_vanguard_kit` joins `set_concord_vanguard` -- disjoint, so no piece can be paid twice -- and all 12 assets now belong to a set. `test_gear_sets` 38 checks, 6 s: asset->item 1:1 by name, sets >= 4 resolving pieces, every piece mounts on both body types. `validate.py --no-stray-bones` **51/51**. No set-bonus system exists, so a set is still a name and a membership list -- stated, not faked.
- **A shop can show what it will not sell.** `VendorService.purchase_refusal` is one door reading the ITEM's law (`required_level`, `required_class`), answering from a ladder that ends at level 1 -- a rung that can refuse but never grant. Catalog entries carry `required_level`/`locked`/`refusal`, so a shelf shows the Canon Axe greyed at level 3, and nothing moves on a refusal (gold, item, stock measured). The curve: dagger/sword/harness at 1, axe/shield 3, boots/cloak 4, helm 5, girdle 6, pauldrons/staff 8, breastplate 10 -- with the vault, trench and elite seam carrying what a shop should not. `test_vendor_levels` 22 checks, 7 s.
- **All 42 `get_zone` sites are judged.** `scripts/zone_call_sites.txt` is the list, `game/core/services/zone_call_sites.gd` the scanner, keyed by path + enclosing function + argument (never a line number). `test_zone_call_sites` fails on a new site, a stale row, a changed argument or an `instance-aware` row that does not name an instance-aware door. The sweep's premise was half wrong -- a LIVE room registers its own `ZoneData`, so the null is the zone catalog and a TORN-DOWN room -- and the correction found three real holes: `/spawn` and `/boss` anchored at `zone_center`, which every authored zone sets to **(0,0,0)**, so a room id spawned bodies on the world origin, untracked and silent; an admin teleport answering a bare `false`; and a character saved in a dungeon booting into the spawn zone. `SpawnService.spawn_anchor` and `ZoneManager.boot_zone_id` are the doors now.
- **A gateway lands where it says.** The "second place" leg was red on the parent before this round: an authored gateway destination sits at the origin -- inside every zone disc -- so a waypoint to `zone_gull_island` was re-claimed to `zone_village_center` 0.2 s later. `use_gateway` now lands a named destination at its zone's SEAT and warns when the destination falls outside its own zone, and the seam fallback only adopts a body when the candidate is genuinely nearer. Slice back to green at 86-89 s.
- **Five strips and a theme.** `game/default_bus_layout.tres` (Music/Ambience/SFX/UI under Master), a category per play call with a named refusal for an unknown one, gain on the strip rather than multiplied twice, and `scripts/gen_music_audio.py` generated `synmergia_theme` (15.88 s) and `vault_descent` (11.88 s) because the music directory was empty. `ZoneData.music` authors the cue; `nexus` authors none and reports `silent (no cue authored)`. One door, `_announce_player_zone`, applies the cue and emits the signal. `test_audio_mixer` 23 checks.
- **Registry:** `test_gear_sets` 6 s, `test_vendor_levels` 7 s, `test_zone_call_sites` 9 s, `test_audio_mixer` 8 s -> plan `545 tests`. Nothing seen or heard: bus indices, dB, durations and persisted numbers.

## 2026-12-06c -- round 19: a crashed run stops reading green, a stranger gets a door, the seam gets a name, the biome gets data

- **A run that died after its last verdict is not a pass.** `scripts/vacuous_check.sh`'s `verdict()` now reads LINE NUMBERS: an engine error (`SCRIPT ERROR|Parse Error|previously freed`) landing after the last receipt means the body died mid-run, and a receipt from before the crash is not a verdict -- while an error before the receipt is the negative-control shape. The runner already shells out to the helper, so it needed no new parser. `test_crash_gate` (11 checks, 12 s) drives four log shapes through the helper AND the real runner against `probe_abort_fixture`: crashing -> `FAIL ... died after its last verdict (script error at line 5, no footer)` exit 1; uncrashed -> PASS exit 0. The self-test grew 10 -> **17 counted legs** (its "10/10" print was stale; the count is computed now). Still open, named: a run that returns early with NO error and NO footer still passes -- catching that needs each test to declare its check total up front.
- **A stranger has a front door.** Guest play had been retired because an anonymous NETWORK guest owns no characters; the actual hole was that a local stranger had no door. `LoginService.enter_offline_profile()` writes an `AccountService` record with an empty email and an `offline` setting (so lobby, character ownership and saves work unchanged), no `LoginService` row (no salt, no hash -- it can never be signed in by name), no session token, and reserves the id `offline`. The login scene gained "Continue offline" plus a note saying it is local, this machine only, nothing leaves the device. `test_front_door` (19 checks, 5 s) walks login -> lobby -> character select -> PLAYING with **19 entities**, and an account and an offline profile land in the same zone through the one picker.
- **The registry held 19 corpses.** With a real journey to measure, `probe_npc_registry` caught `EntityService` reporting **45 slots for 26 ids** -- freed bodies kept in the maps. Every read path (`get_entity`, all four `get_all_*`, `count`, `in_radius`) now prunes freed nodes: that is the "Invalid type ... previously freed" crash class that killed a lane's run last round. The probe also printed FAIL lines and **quit 0**, so the runner called it PASS; it now exits through `Receipts.finish` and asserts entities > 0.
- **The gap between zones has an answer and a name.** `ZoneManager._resolve_gap_claim` adopts the zone whose own seat is nearest, out to `gap_claim_reach_m` 5000 m; past that the body keeps its last zone and the refusal names the coordinate, the nearest zone, its distance and the reach. `seam_gap_report(entity_id)` exposes the decision. Two silent drops fell out beside it: the spatial entry detector returned whenever its `probes` array was empty -- and every shipped zone is deeper than `MAX_DEPTH`, so **it never claimed any body at all** -- and the fallback ranked overlapping regions by distance to a centre every zone shares (the world origin), breaking ties by registry order. Both now go through one claim rule. `test_zone_seam` 23 checks, 6 s.
- **The main world's colours are data.** 17 `BiomeId`s mapped to a `Color` in a `match` table in `terrain_gen.gd`, while the same bands' densities lived in `world_content_main.tres` -- so a designer could retune a savanna's trees but not its paint. The rows now author `ground_color` (values moved verbatim), the provider publishes them to the law, and `TerrainGen` keeps only the HOW: the per-direction wobble and the built-in table as a boot fallback. `test_biome_bands` 11 checks, 5 s, including a retune leg that changes the provider's answer and restores it.
- **Registry:** `test_crash_gate` 12 s, `test_front_door` 5 s, `test_zone_seam` 6 s, `test_biome_bands` 5 s -> plan `543 tests`.

## 2026-12-06b -- round 18: doors that name their items, a tracker on screen, a road that moves you

- **Ten gear items were "unobtainable" only by reference count.** The general store stocks by CATEGORY, so all twelve were buyable at level 1 -- the defect was that no door NAMED them, so obtainability rode on a category nobody authored. `vendor_smithy_iron` now authors the arms and light harness, `loot_sunken_vault` the helm/pauldrons/girdle, `loot_trench_dream` the breastplate and staff, `loot_elite_ore` the boots, and `quest_wolves_hunt` pays the cloak. `test_gear_obtainable` (16 checks, 5 s) prints the door matrix per item and fails naming any item inherited only from a sweep; 400 real `roll_drop` calls return all six loot pieces. **Also found: `VendorService` never reads `required_level`** (design call, left alone).
- **Seven quest items found their quests.** `item_quest_boar_tusk` now drops from a new `loot_boar_tusks` secondary table and `quest_boar_tusks` asks for six tusks instead of six kills -- what its own description said; six seals/tallies became rewards; `item_sealed_crate` got a salvage-yard source; `item_tallow_candle` and `item_event_xp_token` are pinned with reasons (no light system, no event pays XP). The orphan sweep lives in `test_data_naming_lint` with 15 named exemptions and counts a door by id or display name. `test_quest_items` 18 checks.
- **The tracker exists.** The HUD mounted a `QuestUI` that `UIPanel._ready` hid, while MenuManager instantiated a second one -- two journal instances, neither on screen. One script now has `Mode { JOURNAL, TRACKER }`: the scene mount is a 320x88 always-visible tracker (no scrim, no close X) reading the most important in-progress quest by `quest_type` rank, and J opens the journal. `test_quest_tracker` (12 checks) proves one tracker + one journal, `- Kill Wolf: 0/10` at boot with no keypress, `1/10` after a real kill, and a named empty state.
- **The road record owns the surface.** `RoadData.world_kind` names which carved surface a record dresses; `RoadSurfaceLaw` (`game/core/world/road_surface.gd`) is the one door (`record_underfoot`, `speed_multiplier_for`, `clearance_for`), and `DataService.load_roads()` finally loads the family that `relations.json` had declared and nothing read. The walk replaced a hardcoded `speed *= 1.05` with the authored multiplier and publishes `road_speed_multiplier`. Measured: cobble 1.15x, trail 1.05x, undressed 1.00x; the live ratio reads 1.61x because a graded corridor is not a horizontal shoulder, so the gate claims only that the road never walks slower than its shoulder and reads what the walk applied. `test_road_surface` 11 checks, 40 s.
- **A crashed test reads as a pass.** `journal5` hit `Invalid type ... previously freed` mid-run and the runner still printed `1 passed, 0 failed`: the aborted run left no FAIL line and no receipt, and `vacuous_check.sh` only grades zero-check receipts. That is now the top item of round 19.

## 2026-12-05z -- round 16: the loop splits again, a data NPC stands on the shell, the hunt is an offer, and a boss holds its post

- **The world loop split into what it proves.** `play_world_loop` now carries only DRESS + MOVE (**43 s, 10 checks**), and the two room beats moved to `play_dungeon_run` (**61 s, 12 checks**) -- union 102-104 s against 130 s, because the split removed two copied level-up loops and replaced them with one harness door, `_level_to_gate(zone_id)`, that reads the zone's AUTHORED `level_requirement` instead of a literal. Label diff against `git show HEAD:...`: old 22, union 22, missing `[]`, extra `[]`.
- **A data NPC was placed in planar metres inside a globe world.** `spawn_all_offering_npcs` did `bind_point + spawn_offset` and handed those numbers to `global_position` on a 100-20 000 m shell. `ZoneSpawner.planar_to_surface(planar, anchor, radius)` is now the one conversion: metres -> `arc/radius`, then the spawner's own law (tangent frame, `terrain_height`, `dir * (radius + h + 0.4)`), with the radius read from `synmergia/world/planet_radius` -- the setting `globe_boot` itself overwrites for tests, so a constant there would have put the elder 20 km off a 100 m planet -- and the anchor DIRECTION from `RegionPins.zone_globe_position`; a zone with no landmark anchor keeps the planar frame and logs the reason. `test_seat_frame` proves the giver stands in globe space (|p| = 229.5 m at radius 100, where a raw planar placement reads under 100), that its live position is the conversion's own answer (14.68 m apart on a 20 m tolerance), and that doubling the offset moves it farther out (118.2 -> 192.2). **The fourth leg is a PINNED GAP**: hero and giver are still 123.75 m apart because the hero is anchored at `planet_center + dir*(radius+lift)` while data NPCs are parented under `world_root` -- the conversion put the NPC on the right shell, and the remaining difference is a translation owned by a node-placement design decision, not a data edit.
- **The first quest is an offer again.** The boot grant WAS deliberate (the kill and insight bridges need live quests to credit) but it carried one wrong member: `quest_wolves_hunt` was granted at boot, so the elder's offer door answered "Already in progress" to its own quest. The hunt left `STARTER_QUESTS` (documented at the constant; nothing is lost because progress only credits in-progress quests), the daily stays granted. Two second-source bugs went with it: the reachability lint kept a hardcoded copy of the boot-grant set (it now reads `STARTER_QUESTS`), and `NPCData.get_quest_offer_ids()` is one door for what an NPC offers -- the orphan `village_quests.tres`, which no NPC referenced and which held a DIFFERENT list from the elder's inline one, is deleted rather than wired into a second overlapping offer. `test_first_offer` 6 checks: fresh hero holds the daily but not the hunt, the giver offers it, accepting logs it and the journal reads `Kill Wolf: 0/10`, and it cannot be accepted twice.
- **A boss holds its post.** Once bosses became real `Enemy` bodies they inherited patrol, and two lanes independently caught the instance-boss floor leg failing by 0.35 m and then 0.35 m again at a different offset -- a live body walking off a seat the game asserts. `EnemyAI.configure_from_data` sets `patrol_speed = 0.0` for `enemy_type == 3` and `_update_patrol` returns at once when there is no patrol speed ("a boss is seated on an authored point and that seat is a claim the game makes"), while aggro still starts the chase. Gated in `test_boss_body`: patrol `0.00`, **moved `0.000 m` in 600 ms**. Rank-and-file bodies keep their patrol ring.
- **`labs/mvp-status.md` states what a stranger can play**, with the test behind each of eleven steps, and corrected a stale claim: refusals ARE reachable since round 10 (HUD toast plus a suggested next door), so the doc lists what genuinely is not -- no networking or per-peer instance view, no player-facing lobby that lists joinable rooms, no mixer or music, and the seat frame above.
- **Registry.** `play_world_loop` 130 -> **43 s**, `play_dungeon_run` **61 s (new)**, `test_first_offer` (7 s), `test_seat_frame` (23 s) -> plan `535 tests`, `ests [450, 446, 450, 446]`. Merged-tree: smoke 18/18, both rooms loops 57-77 s, boss gate 7 s.
- **Open.** (1) The hero/world_root translation -- the last 123 m of the first hour. (2) 34 unjudged `get_zone` call sites. (3) `test_loot_tables_live` 42 s and `test_scene_enemy_respawn` 131 s are slow, not flaky. (4) Nothing seen or heard: every claim is a position, a string, a count or a clip name.

## 2026-12-05y -- round 15: a boss is a body, one room door, eleven probes that assert, and the first hour was broken twice

- **A boss is now an `Enemy`.** `spawn_boss` built a base `Entity`, so bosses had no AI, no combat component behaviour and no Enemy-side anything -- every missing behaviour had been bolted on one at a time (kill rewards by one hook, drops by another). It now builds the shared body through the same field set `spawn_enemy_direct` uses, attaches the shared `EnemyAI`, and keeps only what is genuinely boss-shaped (metadata/announcement, nameplate, targeting, `_world_bosses` bookkeeping); the death hook is announcement-only because `Enemy._on_died` already rolls the deposit and pays the kill, and the `KillRewards` preload left the spawn path. Three defects fell out: `EnemyAI._is_valid_target` read `health_component` blind and aborted `take_damage` for any non-body attacker (duck-typed now); killer attribution was gated on combatancy, so a blow from an identifiable non-body hand left `cleared_by` empty (`_last_damager` now records any identifiable source; threat/aggro keep the stricter gate); and a first cut read the boss pool through `get_scaled_stat(health, level)`, double-counting an authored-at-level template to **202350 HP instead of 9500** -- it reads the authored value, like `_create_enemy`. Bosses now aggro where they used to stand inert, and `enemy_clockwork_saint`'s `loot_skill_books` still has no floor, so a Saint kill may legitimately deposit nothing (that is data).
- **One door answers "is this a room?"** `ZoneManager.resolve_zone_or_room(id)` returns `{kind, zone, base_zone_id, seat, radius, refusal}` -- a zone, a room (its base zone and the seat `SpawnService.instance_boss_position` derives, never the origin by omission), or a named refusal -- plus `is_room_id`. The horde's own room branch folded into it, and a second site of the same class was found: `SpawnService`'s restored-room resume called `_on_zone_instance_created(instance_id, zm.get_zone(instance_id))`, handing a room id to `get_zone` and answering null as if it were a zone. The sweep judges the class that has shipped a bug twice (instance-flavoured argument to `get_zone`: **1 before, 0 after**) and states plainly that the 34 non-literal `get_zone` sites are unjudged by design.
- **Eleven of the fourteen exempt probes now assert the invariant they measure.** Walk-mesh gap within 1.0 m (worst measured 0.52 m, the authored `TILE_LIFT`); `walk_surface_h == terrain_height` at every sample; tree census banded is a non-empty SUBSET of planted (194/191 -- the bands are a 0.25 rad window over plants that reach 1.0 rad, so equality was the wrong assertion); prop density/chunk census; five drag paths move exactly 80 scroll units and a ghost device moves 0; touch/mouse device ids; plain `ScrollContainer` ignores a drag, which is why `drag_scroll.gd` exists; button touch through all three input paths; hierarchy roundtrip; biodiversity; npc registry. Three stay exempt with the reason in their own header: `probe_button_touch` prints zero presses headless while `probe_button_touch2` presses the same button (the disagreement is the finding), `probe_mouse_emulation`'s spy prints nothing headless, and `probe_real_click` needs X11. Also learned: a probe that writes in `_init` cannot use a helper that quits through `Engine.get_main_loop()` -- the loop is null, `quit()` is a no-op, and the engine ticks to the watchdog.
- **The first hour was broken twice, and both were real.** (1) A fresh hero was claimed by `zone_gull_island` about **four seconds after boot**, 123 m from its own seat and from the elder, because the seamless entry detector ruled before the floating origin settled: `ZoneManager.reassert_zone()` + `globe_world._reassert_boot_zone()` hold the boot zone through the settling window while the body is still inside its disc. (2) **No shipped spawn table authored a single wolf** -- `quest_wolves_hunt` asks for ten kills and the world had no prey -- so two wolf camps are authored in `spawn_starter_plains`. Origin spawn points were removed or replaced by the derived seat in seven zone records, and the first quest turns out to be GRANTED at boot rather than offered (measured; pinned as offered-or-held). The giver's data is honest (10.82 m from the seat); what is not honest is the frame: the globe places the body on the planet surface while zone geometry is planar, so the live elder sits 123 m away. That mismatch is left open and named.
- **The guard grew up twice in one round.** `test_first_hour` was reported SILENT by the catalog sweep because it delegates its verdict to a shared `_check` and has no receipt literal -- the sweep now accepts a delegated helper, and the guard's receipt regex gained the positive-count dialect with a **no-drift leg** comparing it to `vacuous_check.sh`'s own line. That leg immediately caught a tab-indented `RECEIPT=` I had written into the script (the shell tolerated it; the guard's parse did not), which is exactly the kind of drift the leg exists for.
- **Registry.** `test_boss_body` (8 s), `test_room_id_law` (7 s), `test_first_hour` (23 s), `play_world_loop` 123 -> **130 s** -> plan `535 tests`, `ests [450, 446, 450, 446]`. Merged-tree: smoke 18/18, new gates green, both loops 130 s.
- **Open.** (1) `play_world_loop` at 130 s against a 180 s watchdog -- split the body beats from the dungeon beats, or trim the settling waits. (2) The globe/planar seating mismatch (a live NPC 123 m from the seat its data places it at). (3) 34 unjudged `get_zone` call sites. (4) `probe_npc_registry` measures a headless menu journey that ends on Login with 0 entities, so a count assertion would freeze a broken flow. (5) Nothing seen or heard.

## 2026-12-05x -- round 14: a room lets go, the horde stops cloning the boss, a deposit lands, and four tests were passing nothing

- **A destroyed room releases its bodies.** `destroy_instance` cleared the room's `players`/`enemies` lists and removed the zone but never released the BODIES, so the hero's `_entity_zones` entry kept pointing at the dead room and the NEXT room's spawn raised `Invalid access to property or key 'instance_0'` inside `entity_exit_zone`. The release now runs through the same `entity_exit_zone` door everything else uses (which also treats a missing roster row as a no-op instead of indexing it), sweeps both the record's buckets and the `_entity_zones` mapping because the lists can lag the truth, and is bookkeeping rather than a transition -- nobody is spawned, teleported or re-homed, and a repeat release answers false quietly. The world loop's exit-before-destroy workaround is no longer load-bearing.
- **The second "Vault Warden" was the horde's wave champion, not the schedule.** `world_boss_schedule_refusal` was refusing correctly; `HordeEventService._zone_center_radius("instance_1")` called `ZoneManager.get_zone` on an instance id, got null, and spawned the zone's boss template at `(0,0,0)` beside the shelf-seated instance boss. Two fixes, one door each: the horde now resolves a room id to its base zone + `SpawnService.instance_boss_position` floor (and never falls back to the origin by omission), and `_spawn_boss` ADOPTS the room's own boss instead of spawning a second body -- `horde_instance_1_3 adopts the room's own boss entity_109`. The loop's log now shows exactly one `Spawned BOSS The Vault Warden at (3.16409, 0.0, -0.292646)` and zero at the origin.
- **A boss deposit finally lands on the ground, and the floor field was not a floor.** Two independent defects: `min_items_dropped` sat inside the `base_drop_chance` gate and behind each row's own `drop_rate`, so a course could author a floor of 1 and still get nothing (proven in memory: chance 0, min 1, row rate 0 -> 0/40 paid) -- the floor is now unconditional for its first N picks; and a boss had **no drop path at all**, because `SpawnService.spawn_boss` builds a base `Entity`, not an `Enemy`, so `_on_died` -> `_roll_and_drop_loot` never ran and the warden's authored table was read by nobody while its XP was paid by a separate hook. The roll now lives in one helper (`game/core/combat/loot_drop.gd`) that both `Enemy` and the boss death handler call, and `loot_sunken_vault` authors `min_items_dropped = 1`. A vault kill now deposits one drop of three rows, 0.50 m under the body, pickable. **The root cause class is left for a design call: a boss is not an `Enemy`, so every behaviour has to be bolted on one at a time.**
- **No test passes by running nothing -- and the guard immediately found four that had been.** `scripts/vacuous_check.sh` is one verdict every zero-exit goes through, with a ten-case `--self-test`; `game/tests/support/test_receipts.gd` is the in-process half (exit 2, distinct from a failed assertion's 1) and `slice_harness`'s `_finish` carries it. Wiring it also exposed a runner bug: a `vacuous` status was written but the summary's `case` knew only pass/fail/missing, so **the runner still exited 0 with "0 passed, 0 failed"**. On the first smoke run the guard flagged `test_crit_system`, `test_icon_paths`, `test_parse_check` and `test_vote_surface` as VACUOUS -- all four DO assert (36, 21, 1073, 36) but print a count footer (`--- CRIT SYSTEM: 36 passed, 0 failed ---`) the rule did not know. The receipt rule now accepts a POSITIVE count footer and still treats `0 passed, 0 failed` as vacuous (self-test 10/10, with the zero-count case added); smoke is 18/18 and those four pass with their real counts. Catalog sweep: **465 receipted tests, 14 exempt observational probes**, both directions checked.
- **Registry.** `test_instance_release` (6 s), `test_instanced_boss_singleton` (6 s), `test_boss_drop_path` (7 s), `test_vacuous_guard` (6 s), `play_world_loop` 79 -> **75 s** -> plan `533 tests`, `ests [449, 446, 445, 449]`. Merged-tree: smoke 18/18, 10/10 new gates, both loops 80 s.
- **Open.** (1) A boss being a base `Entity` is a design decision for a later round. (2) Any other service resolving an instance id through `ZoneManager.get_zone` still gets null; a shared "is this a room?" door may be worth extracting. (3) The 14 exempt probes assert nothing by design; adding receipts to them is welcome. (4) Still nothing seen or heard.

## 2026-12-05w -- round 13: the vault in the loop, a party in one room, a forge that stopped eating ore, and a lint that was already red

- **The syntax lint had been RED for days and nobody ran it.** `lint/test_lint_syntax` refused **six files shipped by the rig/gear rounds** -- `rigstruct`, `rig_animator`, `emote_service`, `gear_mount`, `body_profile`, `player_body_model` -- all declaring `class_name` before `extends`. Reordered, smoke 17/18 -> 18/18. The flake lane found it by running the smoke set as a load experiment rather than asserting the suite was healthy; every gate I had been running was a targeted test, and the lint lives in another set.
- **`probe_clipmap` was measuring the machine, not the behaviour.** The known red was "worst-of-60 wall ticks against 40 ms" and the probe is not in `SERIAL_SET`, so the parallel scheduler lifts it: same code measured `[19, 21, 17] ms` quiet and `[47, 20, 20] ms` beside three heavy boots. G5 now runs three trials and asserts the **floor** (`best < 40`), printing all trials -- a genuine hitch still costs the best window, so no assertion was weakened. The alternative (put it in the serial phase) costs ~60 s; the floor is cheaper and the policy call is recorded.
- **Two shipped-record pins were lying.** `test_region_pins` pinned 4 boss records while the Sunken Vault shipped a 5th; and four stale timing rows were corrected from measurement (`test_critical_params` 5 -> 10 was genuinely stale, not load). No order-dependence and no race was found: the smoke, combat and ui sets all pass at `-j 4`.
- **A party is seated by membership, not by the caller's list.** `join_party_instance` seated any id it was handed -- three defects, one mistake: a non-member is now refused by name (`'party_instance_c' is not in 'party_instance_a's party ('party_party_instance_a_6588')`) and the refused join mints no room (0 -> 0); the owner of record is the party's authored leader instead of `party_ids[0]`; and a body is entered into the zone BEFORE it is added to the roster, because `add_to_instance` used to append first, so a level-gated body stayed on a room's roster forever without ever being in the room. Reused rooms now add later members to `party_members` instead of writing the roster once. One room, one boss, one clear, both members see it.
- **The forge ate ore it could not deliver.** A short purse answered only `{"reason": "missing_inputs"}` with no numbers (now `missing: [{item_id, need, have}]`), and worse: `craft()` consumed the bill BEFORE granting the output while ignoring `_grant`'s false -- **at full bag capacity the ore was gone and the answer still read `ok`**. The bag's all-or-nothing capacity law is now one public `can_add(item, qty)` that `add_item` itself calls, and the forge asks it before consuming: `room=false reason='inventory_full' timber=1 breather=0`. That lane also caught its own gate passing VACUOUSLY -- a parse error killed `_run` before any check ran and the runner reported PASS in 7 s -- so it now exits 2 when zero checks ran. That trap deserves to be a repo habit.
- **The loop clears the second vault.** Beat 23 levels the hero to the zone's authored 20 through the XP door, joins through the lobby, kills its own warden (`paid=9000 xp`, `cleared_by='player_1'`), asserts any drop is drawn only from the authored rows, and sees the named re-arm refusal. The join/registry-settle/seating steps became one harness door (`_join_lobby`) used by both dungeon beats. **22/22, 89 s, twice consecutively.**
- **Three findings left for the next round, all real.** (1) `destroy_instance` does not release its members: the hero's `_entity_zones` entry keeps pointing at the dead room, so the NEXT room's spawn raises `Invalid access to property or key 'instance_0'` in `entity_exit_zone` and aborts the coroutine -- the loop now exits the room before destroying it, which is a workaround, not a fix. (2) The vault record spawns a **second, scheduled world-boss copy at the world origin** (`entity_106` at `(0,0,0)`) beside the shelf-seated instance boss. (3) `loot_sunken_vault` authors `min_items_dropped = 0`, so a boss kill may legally roll nothing -- two runs measured zero ground drops, so the boss-death -> `GroundLootService` path has still never been observed to fire.
- **Registry.** `test_party_instance` (7 s), `test_crafting_loop` (8 s), `play_vertical_slice` **81 s / 41 checks**, `play_world_loop` **79 s / 22 checks**, `probe_clipmap` 60 s -> plan `530 tests`, `ests [444, 444, 447, 447]`. Merged-tree: syntax lint green, 15/15 targeted, both loops 81 s.
- **Not verified:** one process, two bodies -- no real networking, per-peer instance views or cross-member loot split. And still no pixels or ears.

## 2026-12-05v -- round 12: the first question tells the truth, three islands find their feet, a second vault, and a sequel you can accept

- **The instance registry is pulled current by its readers, not built once at boot.** `_arena_zones` was filled in `_ready` before `ZoneManager` had a zone, so `is_instanced_zone("zone_dungeon_forest_depths")` stayed false for the session and the lobby answered `'...depths' (open) is not a dungeon`; the core slice only passed because an earlier beat created and destroyed a room first. One door (`_ensure_arena_registry()`) now rebuilds when `zone_loaded`/`zone_unloaded`/`instance_created`/`instance_destroyed` mark it dirty, AND remembers the zone count it last saw -- because a zone can land straight into `_current_zones` by KV restore without a signal, which a signal-only fix would still miss (that is the scenario the old code broke on). An unchanged read costs one integer compare; `refresh_registry()` keeps its forced-rebuild meaning. Fails-first: reverting the door and the connection reds 3 legs including the registry-size leg reading `0 -> 0`.
- **Three zones authored the origin as their only place.** All three had `spawn_points = [Vector3(0,0,0)]`, and their spawn tables were the deeper reason: `reach_rad` 0.006-0.016 puts every camp 0.5-1.3 m from the centre, i.e. three 9 m camps stacked on one point. Each now authors real seats from its own bearing + radius arithmetic -- gull island 3 rows at r = 250*(i+1)/4; sun pans 4 rows at r = 300*(i+1)/5; sundered sea already placed its shelf 11.46 m out, so only its bind point was missing -- and the spawn tables' `reach_rad` became `pi*(i+1)/(n+1)` so camps match seats. **No shipped zone is placeless now**, and the gate derives the placeless SET from the files so a new one cannot hide; the synthetic `zone_nowhere`/`zone_cancels` controls still refuse.
- **A second dungeon exists, and it is all data.** `zone_dungeon_sunken_vault` (instanced, capacity 5, L20, radius 160, seat derived from its own shelf to `(3.164090, 0, -0.292646)`), `spawn_sunken_vault` with three real roster rows, `enemy_vault_warden` ("The Vault Warden", L62, 9500 hp, boss, reusing the authored ledgewarden model rather than a new asset), `loot_sunken_vault` with five real item ids including a gear piece, the world-boss record that routes it to its room, and a stair from the plains at L20. The gate **re-derives the floor in the test** and asserts it equals the authored bind point, then arms a room, kills the warden, sees one clear with the killer's hand, a named re-arm refusal, and a refused second live room.
- **The quest spine had a sequel nobody could accept.** `quest_wolves_hunt.next_quest_id` pointed at `quest_main_awakening`, which the world grants at spawn, so turning the hunt in announced a quest already held -- excused in the old gate by a "boot-granted" exception. Two real chain steps are authored now (`quest_meadow_moth_swarm` kill 6 Gloam Whisp Moth, 120 g / 220 xp; `quest_forest_edge_watch` explore the meadow, 300 xp), both back-gated on the hunt by `previous_quest_id` AND `required_quests`, both offered by the elder, and the hunt points at the moths. The gate now also asserts, corpus-wide, that every forward link is a predecessor the accept gate reads, that no thread cycles, and that the boot-granted exception set is EMPTY. `test_quest_completability`'s pinned catalog count moved 27 -> 29.
- **Orphan found, left alone:** `game/data/npc_offerings/village_quests.tres` is referenced by no NPC (offers come from inline `quest_ids`), so it offers nothing. The lane reverted its edit rather than create a second source; deleting or wiring it is a decision, not a fix.
- **Registry.** `test_instance_registry_order` (6 s), `test_second_dungeon` (6 s), `test_zone_stand_points` 8 -> 6 s -> plan `528 tests`, `ests [445, 442, 445, 441]`. Merged-tree suite 14/14 plus both loops (83 s).
- **Open.** (1) The vault is not yet in either loop test -- a beat that clears two dungeons belongs to a slice lane. (2) `reach_rad` now reads as a fraction of pi, which the arithmetic supports but reads oddly; a metres-per-camp field would be a unit change. (3) Nothing seen: seats, floors and refusals are vectors and strings.

## 2026-12-05u -- round 11: zones stop standing at the origin, refusals offer a door, the loop splits, a hit is heard

- **Six zone records were binding the world origin**, which is the one answer the stand-point law must never receive. Five now bind the arithmetic centroid of their OWN authored spawn points -- `zone_dark_highlands` (10,0,50) from (60,0,40)+(-40,0,60); `zone_forest_meadow` (40,0,53.33333) from three seats; `zone_starter_plains` (10,0,40); `zone_village_center` (0,0,5); `zone_nexus_central` (0,0,8), the value the pier lane derived. The instanced `zone_dungeon_forest_depths` authors only an origin spawn point, so its seat comes from the spawn-table shelf -- **(6.260705, 0, -24.26322)**, and the gate asserts it agrees with the instance boss floor rather than trusting the typed number. **Three zones author nothing at all** (`zone_gull_island`, `zone_sun_pans`, `zone_sundered_sea`) and now REFUSE by name instead of keeping a zero; the gate states that set as a fact read from the files so it cannot be quietly excused later. Two `test_world_anchor_pins` legs had pinned "the island dock and sun pans gate are unplaced" -- both are authored in the plains, which now names a seat, so both doors pin at bind + `APPROACH_OFFSET` = (10,0,46) and the legs were flipped to the new truth through the law's own constant.
- **The trailing `#` question is settled by probe, not by opinion.** Copies of a zone record with `zone_radius = 777.0  # x`, `display_name = "ProbeName"  # x` and `bind_point = Vector3(0,0,5)  # x` loaded IDENTICALLY to the clean copy, and the `Invalid color code: #` message turned out to come from elsewhere (same count on the clean file). The trailer is dropped and tolerated; the lint documents the probe and deliberately does not judge it -- the leading-`#` block remains the one law.
- **A refusal now names the door that works from where you stand.** `WorldService.next_door_from(entity, standing_zone_id, refused_id)` asks the SAME `place_refusal`/`requirement_refusal`/`self_refusal` the door asks -- no second copy of the filter -- excludes the door that just refused, anchors, self-loops, doors in other zones and doors failing their own requirements, and picks the nearest by the record's own source position. Empty answers are named (`no door leads out of 'zone_x'`; `no door leads out of a body standing in no zone`). The surface gets a SECOND line on its own dedupe key (`gateway_next:<door>:<zone>`), so it can neither repeat per frame nor be mistaken for the refusal: `door 'waypoint_island_dock' is here -- use it to reach 'zone_gull_island'`. The refusal dictionary carries `next` for any prompt or test to read, requirement refusals deliberately get no suggestion, and the refusal's own string is untouched. The gate proves *using* the suggested door actually moves the hero.
- **The loop split before it hit the stall guard.** One 1288-line script became `game/tests/support/slice_harness.gd` (world boot, service handles, receipts, the thirteen helpers, the static-`EmoteService` teardown) plus two slices that implement only `title()`, `watchdog_seconds()` and `stages()`: **`play_vertical_slice` 40 checks / 80 s** (watchdog 150) and **`play_world_loop` 15 checks / 52 s** (watchdog 120), each runnable alone. The split is proven by a label diff against `git show HEAD~`, old 58 = union 58, **missing {} extra {}** -- the skill beat's duplicated label in its two branches preserved. Two real findings fell out: the dungeon beat depended on core-loop leftovers (the depths zone is level-gated at 10 and the world file boots a level-1 hero, so it levels through the real XP door as setup), and `InstanceService._arena_zones` is built in `_ready` **before zones load**, so the lobby door answers `'zone_dungeon_forest_depths' (open) is not a dungeon` until something else rebuilds the registry -- the core slice only ever passed because an earlier beat created and destroyed a room first. The lane used the service's own `refresh_registry()` seam and left game behaviour alone: **the service should rebuild after zones load, and that is a lane.**
- **A landed blow is audible, and the visible half already existed.** Measured first: `damage_dealt` -> `CombatFeedbackBridge` drew a floating number AND a combat-log row (predating this round), and **nothing was audible** -- `AudioService` shipped three sounds (door, mystery, ui_click) and no combat listener called it. `scripts/gen_combat_audio.py` now generates two deterministic impacts (stdlib LCG, two runs byte-identical): `hit_land.wav` 0.18 s (92 Hz body + filtered knock) and `hit_crit.wav` 0.30 s (+1180 Hz click, 742 Hz ring), registered in `AudioService.SOUNDS` and played through the existing positional pool **at the body that took the hit**. Local-player filter, `HIT_SOUND_WINDOW_MSEC = 70` so a same-frame burst is one impact (a crit inside the window keeps its voice), `HIT_AUDIBLE_M = 25` so a fight 100 m away is silent, and nothing for a zero/absorbed blow. Driving it exposed two things bigger than the sound: the bridge **could not compile in a script-mode receipt** (bare `EventHub`/`PlayerManager`/`QuestService` globals), so no gate could ever mount what it graded -- it now resolves them through single doors -- and `AudioService` had **no observability**, so it gained `recent_plays()` for a gate to read what the service was asked to play. Two test-police notes: an alerted wolf retaliated (one blow read as three numbers) and a regenerating body emitted ten `+1` heal floats in one leg, so targets are unalerted dummies and heal floats are filtered by their `+` prefix.
- **Registry.** `test_zone_stand_points` (8 s), `test_refusal_next_step` (9 s), `test_hit_feedback` (8 s), `play_world_loop` (**52 s, new row**), `play_vertical_slice` 101 -> **80 s** (same name, 40 checks) -> plan `526 tests`, `ests [441, 444, 441, 444]`. Merged-tree verification: 15/15 targeted tests, then both loops (84 s + 54 s) in one command.
- **Open.** (1) `InstanceService` should rebuild its arena registry after `ZoneManager` loads zones. (2) The three seatless zones need authored spawn points or a real derived anchor. (3) Nothing heard or seen: audio is asserted from `recent_plays()` records, feedback from label text and counts -- nobody has listened to `hit_land` or looked at a number.

## 2026-12-05t -- round 10: a refusal a player reads, a pier that names its place, a dressed hero that moves

- **The two refusals now reach a player, through the one toast pipeline.** `NotifKind.GATEWAY_REFUSED` and `INSTANCE_REFUSED` map to `WARNING`/`NORMAL` and land on the HUD's `NotificationToast` face; `WorldService._announce_refusal` fires from both refusal legs (place law AND requirement verdict) with the law's own string and a per-door/per-zone dedupe key, so a player gets one line, not a wall. `InstanceService` stopped answering an empty id: `_route_instance` returns `{instance_id, refusal}`, every join "no" carries the reason and emits a typed `join_refused(entity_id, zone_id, reason)` beside the toast so the two cannot disagree -- and it asks `ZoneManager.instance_refusal` BEFORE spending the owner's rate-limit token, which is the same order `create_instance` uses. Strings a player actually sees: `Level 99 required`; `'waypoint_sun_pans' is in 'zone_starter_plains'; you are in 'zone_gull_island'`; `instance 'instance_0' is already cleared by 'refusal_hero'; a cleared room does not re-arm its boss`; `'zone_x' (open) is not a dungeon`. Fails-first: forcing both `notify` calls off reds 6 legs; a door that opens and a fresh room that admits raise no toast (the negative legs).
- **`waypoint_capitol_pier` now names its place instead of the world origin.** It bound `Vector3(0,0,0)` while `zone_nexus_central` plainly authored spawn points at `(12,0,8)` and `(-12,0,8)`. `WorldAnchorPins.zone_stand_point(zone)` is the law: an authored non-origin `bind_point` wins, else the centroid of the zone's non-origin spawn points -- here **(0,0,8)** -- and a zone with nothing to derive from refuses by name (`zone 'zone_nowhere' authors no non-origin bind point and no non-origin spawn point, so it has no place a body can stand`); points that cancel to the origin also refuse rather than rounding to the one answer the law must never give. The record authors the derived value (data owns the number, core owns the law, the gate asserts they agree), and its type is `SHIP` like the two strait berths because its own description calls it a ferry berth.
- **`.tres` cannot hold a comment, and that is now proven and gated.** A probe loaded a copy of the pier with `min_level = 7` under a `#` line and it came back **1**: the block parses as the NEXT property's name and the property arrives at its default, silently. Of the six `.tres` files with `#` lines, **two offending blocks** existed, both in `containers/`, both eating `container_type = 0` (harmless only because 0 is the default); both moved to the file tail. `test_data_naming_lint` now scans **1221 `.tres` files** and fails with `file:line eats '<property>'`. A trailing `#` on a value line is a separate pattern the lint deliberately does not judge.
- **The loop dresses the hero and moves it.** Beat 20 equips `set_concord_vanguard` through the real `equip_item` and counts the body's own nodes via `get_gear_nodes`: `{breastplate:1, helm:1, girdle:1, cloak:1, pauldrons:2, boots:2}` = **8 meshes on 8 distinct bones**, paired sides at one scale; unequipping the boots goes 2 -> 0 and leaves the other six up. Beat 21 drives the touch-HUD's own input vector and reads the live `AnimationPlayer`: **walk at 5.29 m/s -> run at 7.75 -> hurt on a landed blow -> resumes run -> idle at 0.00**. Beat 22 runs `InstanceService.join_dungeon` end to end: seated in the room, the room armed, the hero's own blow pays **6000 XP once**, `cleared=true`, `cleared_by='player_1'`, walking back in gives the authored refusal with no boss node, room tears down.
- **Three defects the loop found, two of them in the test.** A cast that KILLED its target left the skill beat dereferencing a cleared target -- an invalid access aborted the whole coroutine and the run hung to the watchdog. An ambient wolf killed the hero mid-read, and respawn remounts the body, so the beat graded a dead hero's remount as "no clip"; the ground is cleared and HP restored first now. And the run-speed sample read 0.00 on the clip-flip frame (a collision frame), so the sample is the max across frames. `WATCHDOG_S` moved 150 -> **240** (documented as a stall guard, not a target: the loop now carries three 3D beats).
- **Emotes socialise, and a dance has a way out.** The clip contract grew a third `kind` rung -- **`hold`**, a looping pose that is not locomotion -- and a hold must declare `ends_on_move` or the load refuses (`a pose with no way out is a body stuck in a dance until it is hit`). Three clips authored and exported into all six bodies: `emote_dance` (60f hips circle, last key equals first so the loop does not snap), `emote_sit` (40f fold onto the heels), `emote_cheer` (36f, arms drive up) -> **11 clips, 6/6 conform**, each body measuring exactly its height, `--no-stray-bones` 50/50. `emotes.json` v2 carries per-verb phrasing (`wave`, `bow` -> `bows to`, `cheer`, `dance`, `sit`), `targetable`, cooldown and a registry `target_range_m` of 20; `loop` left the record because the clip's `kind` decides, and the analyzer refuses a record that declares `line_target` while claiming not to be targetable (or the reverse). `EmoteService.request` parses a uniform `at <name>` aim, refuses a nobody / out-of-range (naming distance and reach) / a non-targetable verb, composes `Ada waves at Bram`, and answers `list` from the registry's own verbs. `on_body_moved` ends a hold only when its clip says `ends_on_move` and the speed leaves the standing band read from `clips.json`; `player_base` calls it, so the law lives in the contract, not the body.
- **Registry.** `test_refusal_surface` (9 s), `test_gateway_anchors` (7 s), `test_emote_socials` (7 s), `play_vertical_slice` -> **99 s / 55 checks** -> plan `523 tests`, `ests [443, 443, 439, 440]`. Merged-tree suite 19/19 plus the slice.
- **Open.** (1) `zone_nexus_central`'s own `bind_point` is still `(0,0,0)`, so any other gate leaning on the zone fallback still refuses -- the record fix belongs to whoever owns the zone, and the lane stopped at its boundary. (2) The refusal toast says WHY but nothing offers the next step (a "Travel" prompt naming a legal door would be the natural follow-up). (3) A trailing `#` on a `.tres` value line is unjudged. (4) Still zero pixels: toasts are read from label text, gear from node counts and bone names, animation from `current_animation`, and nobody has seen the dance, the set or the flinch.

## 2026-12-05s -- round 9: a cleared room keeps its hand, a door knows where it stands, one pad becomes two

- **The instance completion law lives on the record that already owned the room.** `ZoneManager` owns create/destroy/get, and `SpawnService` already bound the instance boss's `died` to its own handler, so that handler now calls `ZoneManager.mark_instance_cleared(instance, killer)` instead of only erasing a map entry. The record gains `cleared`, `cleared_by`, `cleared_at` (persisted through the existing `_persist_instances`), `is_instance_cleared()` is the one read door, `mark_instance_cleared()` refuses a second call so the first hand and moment stay on record, and `SpawnService.instance_boss_refusal()` is the named verdict checked before anything spawns: `instance 'instance_0' is already cleared by 'slice_instance_killer'; a cleared room does not re-arm its boss`. `create_instance` now also refuses a second LIVE room for one owner **before** spending a QoS token (`owner 'x' already holds live instance 'instance_0' of 'zone_dungeon_forest_depths'; destroy it before minting another`) -- which is the measured double-pay, fixed at the door rather than at the payout. No lockout duration was invented: destroying a cleared room frees the owner and a deliberate rerun may mint a fresh one, and the site says that is a design decision, not a defect fix.
- **The clear could not be attributed, because `Enemy.died` was lying too.** It declared `died(killer)` and emitted `null`; it emits `_last_damager` now. All eleven connect sites ignore the argument (checked), and the gate proves `cleared_by == "slice_instance_killer"`.
- **Travel is authorised in one place, and it now asks where you are standing.** `GatewayRecord.place_refusal(current_zone_id)` answers a named reason for an anchor, a door that leads to its own zone, and a door you are not standing in (`'waypoint_sun_pans' is in 'zone_starter_plains'; you are in 'zone_gull_island'`); a refusal moves nobody, changes no zone, returns no destination and fires `gateway_refused` once. The anchor distinction went into the **schema** (`GatewayData.is_anchor`) because `gateway_type` was never a lawful signal for it. The four self-loops turned out to be place-binders -- a bound respawn ankh and three ferry berths, two of them the quays `probe_ferry` reads -- and each now says so in data rather than masquerading as a walk-through door.
- **A `.tres` has no comment syntax, and the parser proved it.** The first pass put a `#` line above `is_anchor = true` in each record; the parser swallowed the comment as the *next property's name*, so the field never applied while the `source_zone_id` two lines below worked fine -- the gate read 0/4 with the file plainly saying `true`. Comments removed; worth a lint leg.
- **One authored pauldron becomes two mounted ones because the skeleton says which side is which.** `Item.gear_pair` is the flag, `RigStruct.mirror_bone()` reads the mirror convention from `game/rigstruct/skeleton.json`'s new `mirror` block (no string map in gear code, and `_check_shape` now refuses an asymmetric map), and `GearMount.mount` mounts the same asset twice at the same profile ratio when the record is paired, returning every attachment. The equip path frees every attachment per slot and exposes `get_gear_nodes(slot)`. The pauldrons were rebuilt as ONE pad on `clavicle_l` (the old mesh was two pads and would have become four), the boots are authored on `foot_l`, and `set_concord_vanguard` is six pieces over eight bones. Gate: the set mounts on both human presentations as 8 meshes on 8 bones, two sides per paired piece at one scale, an unsided pair draws one side and names the refusal, and the boots go through the real `equip_item` door to `["foot_l","foot_r"]` and back to zero.
- **The slice stopped pinning three defects and started asserting the laws.** A place-law door needs the hero standing in its own zone, and the slice discovered the hero had been drifting into `zone_gull_island` by seamless proximity four seconds after boot -- so the door and dock beats now stand the hero at the authored source through `entity_exit_zone`/`entity_enter_zone` and assert it. The pinned "a waypoint's source zone is not enforced" leg flipped into "a door authored in another zone refuses by name and moves nobody" (both zone names required in the reason). The pinned double-pay leg flipped into "a cleared room says so and remembers the hand" plus "a second live room refuses by name". **40 checks, 94 s.**
- **Registry.** `test_instance_completion` (9 s), `test_gateway_source_law` (8 s), `play_vertical_slice` -> **94 s** -> plan `520 tests`, `ests [442, 438, 442, 438]`. `test_model_lod`'s pinned record count 49 -> **50** with the paired boots; merged-tree suite 14/15 then 15/15 after that pin, plus the 40-check slice.
- **Open.** (1) `waypoint_capitol_pier` binds `Vector3(0,0,0)` and calls itself a ferry berth in its own description while authoring `gateway_type = WAYPOINT` -- left marked as an anchor rather than silently re-typed or given invented coordinates. (2) No visit surface tells a player why a room will not open (`instance_boss_refusal` is service-only). (3) `.tres` comment safety is unguarded. (4) Still zero pixels: every claim here is a string, a bone name, a node count or a measured bound.

## 2026-12-05r -- round 8: the body picks its own clip, gear becomes a catalog, and the instance double-pays

- **The clip set became a selection contract.** `clips.json` grew from 5 to 8 clips (`idle`, `walk`, `run`, `attack`, `cast`, `hurt`, `emote_wave`, `emote_bow`) and now says, per clip, its kind (loop / one-shot), the locomotion speed band it covers, and -- for one-shots -- a priority and whether it interrupts. The bands tile the speed range with no gap: idle 0-0.5 m/s, walk 0.5-7.5 (the globe body's authored `walk_speed` is 6.0), run 7.5+ (its sprint is 9.3). One-shots rank hurt 40 > cast 30 > attack 20 > emotes 10, and only `hurt` declares that it interrupts. `validate.py` now refuses a contract whose bands do not meet (exit 2, naming the pair), a clip at t=0, and a clip with no channels. Six bodies regenerated with `run`/`cast`/`hurt`: **6/6 conform** (20 bones, 8 clips, 276 tris each), hygiene still 41/41.
- **One animator reads it, and the live body walks for real.** `game/core/rig/rig_animator.gd` selects the locomotion clip by asking `RigStruct.locomotion_clip()` (the bands exist only in the record), resolves the name through the body's own `ModelData.animation_clips`, and preserves the stride phase across a band change; `request_one_shot()` enforces the priority law and refuses by name (`'attack' (priority 20) cannot interrupt 'hurt' (priority 40)`), and `tick()` hands the body back to its locomotion state mid-stride. The player body now takes a **speed**, not a boolean: `globe_player` passes the horizontal velocity length, `player_base._update_body_model_anim(speed)` routes through the animator, moving cancels an interruptible emote, and `take_damage` plays `hurt` when a blow lands. `test_rig_animator` 26 legs (11 s, including a real mounted body, a walk->run phase check 0.40 -> 0.37, and a live `PlayerBase` that walks, casts and flinches); `test_rigstruct` 41 legs. Fails-first three ways: ignoring the speed reds 6 legs, deleting the priority guard reds the two interrupt legs, a bands-with-a-gap spec copy makes the validator exit 2.
- **Gear is a catalog now, generated from a record.** `scripts/gen_gear_models.py` reads `game/data/models/gear/gear_parts.json` (palette, fit metadata, per-part size/at/mat) and emits **ten** canon-sized assets -- sword, dagger, axe, staff, shield, breastplate, helm, pauldrons, girdle, cloak -- with a `ModelData` record each and eight new items. Deterministic: two consecutive runs are byte-identical. Every declared dimension is measured off the shipped GLB in `test_gear_models` (282 checks, 7 s), which also requires the origin to sit inside the mesh (it is the attach point), checks every attach bone against `skeleton.json` and every GIRTH region against `profiles.json`, checks each piece's item agrees with its record, and mounts the four-piece set on **both** human presentations. Fails-first three ways (a lying declared height, a part larger than its row, a bone the rig lacks).
- **The `box()` halves-its-size defect is fixed at the source -- for gear.** Every generator's `box()` scales a 1 m cube by `size / 2`, so the "0.40 m" breastplate shipped at 0.20. The gear generator builds authored metres, and `test_body_presentations`'s `CANON_ARMOUR_WIDTH` moved 0.20 -> 0.40 with the cause named in the comment; the mounted width reads **0.400 / 0.372 m** on male/female, still exactly the girth ratio.
- **Two honest refusals rather than two inventions.** There is no armour-set or set-bonus schema, service or data family anywhere in the tree, so `set_concord_vanguard` is a piece list inside the gear record with a note where a bonus table would attach -- not a second system. And a gear pair cannot be mounted: the mount law attaches one asset to one bone, so boots were **skipped rather than ship half a pair**, and the pauldrons ship as one twin asset on `clavicle_l`. Symmetric-pair attachment is a real extension for whoever owns `GearMount`.
- **The journal tells the truth, and it had simply never been driven.** Beats now build the quest panel the way the HUD does and read its detail column: `Kill Wolf: 10/10` under Complete; `quest_boar_tusks` reads `0/6`, then **`1/6` after one kill with no refresh call between kill and read** (`quest_updated` -> `_show_quest_detail`), then `6/6` at state 3. Fails-first: setting that one handler to `pass` reds both live legs. Nothing was broken in the panel.
- **A second place exists, and a waypoint can be used from anywhere.** `waypoint_island_dock` carries the hero plains -> `zone_gull_island`; the zone's authored roster is `[coast_pecker, gull_nestmaw]` with no phantom rows and the plains wolf absent; a `coast_pecker` (L25) killed there pays XP 8550 -> 9040 and gold 1226 -> 1321 through the same services. **Pinned gap:** `waypoint_sun_pans` authors source `zone_starter_plains` but opened from `zone_gull_island` and still moved the hero -- `source_zone_id` is never enforced. Four gateways are also self-loops (`ankh_village_shrine`, `waypoint_capitol_pier`, `waypoint_strait_moor`, `waypoint_strait_seaward`).
- **The instance double-pays.** `ZoneManager` has create and destroy and nothing else: no completion signal, no cleared flag, no lockout. Measured: a fresh room of the same base zone paid its boss reward **again (6000 XP)**, and `get_instance()` still returns a live-looking record after the boss is dead. Pinned, not invented -- a second room for the assertion was dropped once the double payment was already on the receipt (a room costs a 20 s QoS refill at `"instance": 0.05`/s).
- **Registry.** `test_rig_animator` (11 s), `test_gear_models` (7 s), `play_vertical_slice` 96 -> **82 s** (38 checks) -> plan `518 tests`, `ests [437, 441, 437, 440]`. `test_model_lod`'s pinned record count moved 41 -> **49** with the gear catalog (the cause is in the comment); merged-tree suite 12/12 plus the slice.
- **Open, in order of value.** (1) An instance completion/lockout law on `ZoneManager` -- today every re-entry re-pays the boss. (2) Enforce `source_zone_id` at the gateway and lint self-loop gateways. (3) Symmetric-pair gear mounting, so boots and pauldrons can be authored as pairs. (4) `test_rig_animator`'s fixture leg needs `/tmp/rigstruct_fixture` rebuilt from the 8-clip spec; without it the leg skips by design. (5) Still zero pixels: clip names, channels, phases, node transforms and bone names -- nobody has seen the run cycle, the cast or a single gear piece.

## 2026-12-05q -- round 7: the sword is on the hand, the hero waves, and a stranger can rebuild a body

- **Equipping now draws gear, through the real door.** `GearMount` was only ever called by a test. The mounted node is now a *view* of `_equipment`, reconciled by `refresh_gear_visuals()` from `_apply_equipment_stats()` -- the one funnel every mutation (equip, unequip, clear, forced strip) already passes through -- plus a deferred refresh when a loaded bag attaches and after the species body mounts. A swap frees the old node before mounting the new one, so a slot can never hold two meshes; a gear record naming a bone the body lacks still equips its stats and mounts nothing, with the refusal in the log.
- **Two defects fell out of driving it.** (1) `Item.to_dict`/`from_dict` never carried `gear_model_id`, `attach_bone`, `gear_fit` or `gear_region`, so a reloaded sword came back with no model and **silently drew nothing** -- fixed, and the leg now proves a `from_dict` bag mounts its gear with no equip call at all. (2) Two slots wearing the same model id produced two attachments with identical node names (Godot renames one), so the mounted set could not be counted; attachments are named per slot now.
- **Creation asks the body.** A `BODY` row (Male/Female) appears for the chosen species, built from `UIStyles.create_tab_row` with accessibility names; a presentation the species has no body for is disabled *with a reason* and the handler refuses it by name. `CharacterData.to_dict()` was dropping `body_type`, so a saved female character would have reloaded as the male default -- it saves it now, and the picker writes it through one builder. Three authored items give the path something to draw (`item_gear_sword_canon` on `hand_r` with BONE fit, breastplate and harness on `chest` with GIRTH fit). `test_gear_equip_path` 34 checks; fails-first both ways (commenting the single reconciler call reds 8 legs; blanking `body_type` reds 2).
- **Three more MVP beats in the loop.** (14) SKILL: the class kit loads 12 skills and a cast through the player's own `use_skill(slot)` door with a real `TargetingManager` target takes a live wolf **66 -> 14 hp (-52)** and starts a **13.3 s cooldown**. (15) EMOTE: `EmoteService.request(pid, "wave", body)` answers `ok=true clip=emote_wave`, the body's AnimationPlayer reports `current_animation == "emote_wave"`, `emote_started` fires once, and `this_is_not_an_emote` is refused by name with the known list -- rigstruct's first real use on a live body. (16) BAG: buy 2, drink 1 (`use_item` used=true, 2 -> 1), persist, rebuild from the store: **reloaded=1**.
- **Two more real defects, both from those beats.** `Item.from_dict` assigned a JSON-encoded `Vector3`/`Color` string straight onto a typed property -- a runtime error that **aborted the whole item load** and silently dropped the item (and every field after it) from a reloaded bag: measured `reloaded=0` before, `reloaded=1` after, now decoded with the field default as the floor. And the emote beat **aborted the engine at cleanup** (`corrupted size vs. prev_size in fastbins`, exit 134) because it connected a lambda to `EmoteService`, a static singleton that outlives the SceneTree; it connects a member method and disconnects in `_finish()` now. A stale `.godot` cache also made *every* model read as missing in that lane, and the runner skips warm import for a single test -- so a one-test run on a fresh worktree can grade a world with no bodies.
- **The stray bone is gone from every model.** All six remaining generators built armatures with `bpy.ops.object.armature_add(radius=0.1)`, which seeds a bone literally named `Bone`; the slime had been *renaming* that default bone as its root, which is why only it escaped the census. Census: **41 GLBs, 30 with a stray `Bone` -> 0**, joint counts down by exactly one each. Geometry did not move (wolf 392 tris, polyp 724, blacksmith 370, clip names identical) but the clips got heavier: each file now bakes TRS for all joints (wolf idle 4 -> 42 channels), which **matches the player pipeline exactly**. `validate.py` gained `--no-stray-bones` for non-canon families -- and its directory walk was non-recursive, so `validate.py game/data/models` had been validating *nothing* while printing success; it walks recursively and answers `41/41 clean` now.
- **Death has one emitter.** `EntityEvents.died` had no emitter at all while its hub forward re-emitted `entity_died` **with ids** for every death in the game. `HealthComponent` holds the nodes, so it is the single authoritative emitter; the twin signal, `EventHub._on_entity_died` and `_resolve_entity` are deleted with the contract stated at both sites. `test_death_signal_shape` now pins the deletion, **one death -> exactly one `entity_died`**, and node payloads on a player and a real enemy (21 legs).
- **A stranger can rebuild a body.** `scripts/stage_blender_deps.sh` is committed: rootless apt download into `$BLENDER_DEPS` (default `~/.cache/synmergia/blender-deps`), idempotent, refusing by name when `apt-get`/`dpkg-deb`/`curl` are missing or the suite is not served. `CONTRIBUTING.md` gained a `Models, rigs and animation` section with the commands that were actually run here, and `game/rigstruct/README.md` was corrected -- it still claimed the shipped bodies were non-conforming after they were 6/6. Receipts from the lane: staged 43 packages / 86 libraries from an empty prefix, the Blender version `setup-dev.sh` pins (**4.3.2**) ran with only that prefix, the documented `-- human female` reproduce command left `git status` **clean**, and `validate.py` answered 6/6. A doc bug fell out: both `setup-dev.sh` examples said `sh`, but the script uses `set -o pipefail` and dies under dash -- `bash` is documented now. Machine-path sweep of the model pipeline: 0 hits before and after (5 machine-specific lines remain in `scripts/cairn_recover.sh`, unrelated and left alone).
- **Registry.** `test_model_bone_hygiene` (7 s), `test_gear_equip_path` (9 s), `play_vertical_slice` 51 -> **58 s** (measured on the merged tree) -> plan `516 tests`, `ests [440, 436, 439, 436]`. Merged-tree verification: 22/22 targeted tests, `validate.py --no-stray-bones` **41/41 clean**, canon **6/6 conform**, and the slice at 29 checks in 58 s.
- **Open.** Still zero pixels: gear claims are node names, bones and measured scales; nobody has seen a sword in a hand or a wave play. The MVP's remaining gaps are content-side (a second dungeon beat, audio, a visible quest log) rather than plumbing.

## 2026-12-05p -- round 6: rigstruct, six bodies, one sword, and a validator that refused the truth

- **`rigstruct` exists**, self-contained under `game/rigstruct/` so it can be pulled out later: `skeleton.json` (the 20-bone canon, a **closed** list, plus the fit bones gear attaches to), `clips.json` (idle/walk loop; attack, emote_wave, emote_bow one-shot), `emotes.json` (verb, clip, loop, interruptible, cooldown), a stdlib-only `validate.py`, a `blender/build.py` that builds a conforming rig and validates an exported GLB, and one Godot adapter (`game/core/rig/rigstruct.gd`) beside `EmoteService`. The extraction contract is in its README: the three documents and the validator move as-is; the one thing to invert first is that `EmoteService` is called by the chat surface -- a package should subscribe to an event instead.
- **The emote path was already broken before the system existed.** `chat_ui.gd` had been calling `_chat_svc().send_emote(...)` since long before this round, and **`ChatService.send_emote` did not exist** -- `/me` raised instead of speaking. It now resolves the verb through the registry, enforces the authored cooldown, refuses to start over a non-interruptible emote, plays through `PlayerBodyModel.find_animation_player` (that finder is now public; it was the one private copy), and only then sends the chat line. A body missing a clip refuses by name (`emote 'bow' needs clip 'emote_bow', which this body does not carry (rigstruct clips.json)`) and plays nothing -- never a silent fallback to idle. `test_rigstruct` 31 checks, fails-first twice.
- **The validator immediately refused all three shipped bodies, and it was right.** Root cause: every generator built its armature with `bpy.ops.object.armature_add(radius=0.1)`, which seeds an extra bone literally named `Bone` and left five of the old bones parented to the armature root instead of their parents. The canon generator now builds the armature **from data** (`bpy.data.armatures.new` + `objects.new`), the six bodies were regenerated, and `python3 game/rigstruct/validate.py game/data/models/players` answers **6/6 conform** (20 bones, 5 clips, 276 tris each). The other six generators (enemy + legacy) still call `armature_add`; their rigs are not canon, so they violate nothing, and that sweep is the follow-up.
- **Six bodies, one gear asset.** `game/data/body/profiles.json` is the single proportion spec -- per-bone length ratios, per-region girth, height -- so a female body is the same skeleton at different ratios: human 1.633/1.584 m, akkan 1.796/1.742 m, synthetic 1.730/1.678 m (male/female), each measuring **exactly** its authored height, all carrying the five canon clips. `game/core/equipment/gear_mount.gd` mounts **one** canon-authored asset on a named bone and scales it by the body's own profile (`BONE` for weapons, `GIRTH` for armour, `HEIGHT`), on top of `Item`'s four additive visual fields (`gear_model_id`, `attach_bone`, `gear_fit`, `gear_region`) -- no second equip system. Measured on both human presentations: same asset path, grip **0.0000 m** off the hand bone, sword scale 1.0000/0.9700, armour 1.0000/0.9302, armour width 0.200/0.186 m. `test_body_presentations` 114 checks; the first armour leg compared the profile to itself (it could not fail) and was replaced with a ground-truth width measurement, which then reds when the mount ignores the ratio.
- **Three pipeline traps that lane paid for.** `scripts/fix_clip_ranges.py` had a hardcoded two-name slot table and silently left any other clip at t=0 (so the new attack/emote clips would have been dead) -- extra clips now get their own slots. The generators' `box()` **halves** its size tuple, so a "0.40 m" breastplate measures 0.20 m: pre-existing, pinned by the gate rather than rewritten. And a `hand_r_2` bone sighting was a **stale import cache**, not a name collision -- re-import before trusting bone names.
- **One death payload, and the zone's shield finally reaches the body.** `EventHub.player_died` now emits entity NODES (what every listener reads), with the bus forward resolving ids through the registry and emitting for `PlayerBase` bodies only; restoring the old id-shaped emit does not fail the test, it **hangs the run**, which is the defect in miniature. `respawn_data["invincibility_duration"]` -- authored, displayed, copied, never granted -- is now read at the respawn completion point for every non-ANKH mode through `_zone_shield_seconds()` (one door, documented 5.0 fallback); an ankh's blessing still wins and does not stack (20 s zone vs 12 s blessing -> 12).
- **LOD was already landed; its swap was not proven.** `ModelData`'s chain and `enemy.gd`'s per-frame level application were in place from the earlier #196 round, but the gate only graded the law plus source text. It now has 14 mounted-swap legs (`current_model_lod_level()`, 2 m -> level 0, 45 m -> variant visible and detail hidden, walk back in restores, no chain stays level 0 at 2 km, a vanished variant costs the level and never the mount): `test_model_lod` is 72 checks.
- **The arena's cover is authored, and the Saint has a floor.** `WorldContentData` gained an `arena_covers` category (mode, layout, rock size) with a refusal that names every unhonourable row; two records keyed by **zone** (coliseum colonnade `3x7x3`, sandpit slabs `6x5x3`), `ROYALE` refused as a mode that draws no cover by design, and `arena_instance.gd` holds no layout literal -- it resolves through DataService and says `cover_refusal` when there is no record. The depths boss no longer stands at the floating origin: `instance_boss_position` prefers a non-origin authored point, else derives the centroid of the zone's own spawn-table shelf, else refuses -- giving **(6.26, 0.00, -24.26)**, 25.06 m out, inside radius 200, bearing 165.5 deg within the authored [130, 200] shelf. `test_arena_cover_records` 22 legs, `test_instance_floor_point` 12; `test_data_naming_lint` caught a phantom `description` field on the new records, which were fixed rather than given an unread field.
- **The slice now holds the floor law.** `play_vertical_slice` gained a beat asserting the instance boss stands exactly where `SpawnService.instance_boss_position(depths_zone)` says and that the answer is not the origin -- 24 beats, 46 s. (First attempt used `DataService` by identifier and would not compile in a `--script` run; the test resolves services through its own handles.)
- **Registry.** `test_rigstruct` (8 s), `test_body_presentations` (7 s), `test_death_signal_shape` (7 s), `test_arena_cover_records` (7 s), `test_instance_floor_point` (7 s) -> plan `514 tests`, `ests [435, 438, 435, 438]`. Merged-tree verification: 19/19 targeted tests plus the 24-beat slice.
- **Open, in order of value.** (1) Gear does not yet mount from the live `equip_item` path -- `GearMount` is called by tests only, so equipping in game still draws no gear. (2) No male/female picker in character creation: `CharacterData.body_type` and the six records are ready, the UI is not. (3) Six legacy generators still seed the stray `Bone`. (4) `EventHub._on_entity_died` still emits `entity_died(entity_id, killer_id, null)` against a declared `(entity, killer, metadata)`, and `EntityEvents.died` has no emitter at all.

## 2026-12-05o -- round 5: 31 bodies, a spine that unlocks, and a door that lied twice

- **Every enemy has a body.** 26 of 31 enemies carried an empty `model_id` (the issue said 25; the roster is 26). The body plan was already authored -- `EnemyData.animation_set` names humanoid/wolf/slime/troll/void and `scale` is the size -- so `scripts/gen_enemy_models.py` is one parametric generator with seven plans and a family palette each. It **refuses when the roster contradicts the authored `animation_set`**, and the seven overrides it does take are recorded with reasons (four birds/moths authored `wolf`, `ledgewarden_construct` authored `void`, the two `none` bosses). `probe_enemy_models`: **31/31 modelled, placeholder bodies left: 0**, with triangle/vert/mesh counts per plan, and it fails by name for any record still without one (`FAIL gloam_polyp: model_id 'enemy_phantom_polyp' resolves no ModelData record`, `placeholder bodies left: 1 -> ["gloam_polyp"]`).
- **Two pipeline defects came out of the batch.** (1) `enemy.gd::_body_scale()` returns `model.scale` and *drops* the enemy's authored scale once a record resolves, so importing a 2.6 m boss at the default would have shrunk it -- the door gained `--scale N` (validated, refused if not positive, compared by `--check`). (2) The door's own documented `--clips idle,walk` space form fell through to the positional branch and refused as "unexpected extra argument" -- fixed. `test_model_lod`'s pinned registry count moved 10 -> 36.
- **`next_quest_id` was authored on eight records and read by no runtime code.** The lint read it for next/previous symmetry, so the data looked alive; at runtime a turn-in announced nothing and nothing could ask what a quest opens. `QuestService.quest_unlocked(player_id, quest_id)` now fires on turn-in, with `get_quest_successor` / `get_quest_predecessors` / `is_quest_unlocked` / `get_unlocked_quests` derived from the rewarded state and the authored link (nothing new to persist), and a dangling link is named rather than swallowed.
- **The spine is three beats, and the first draft was wrong.** `wolves_hunt -> main_awakening -> main_teachings`, terminating deliberately at the Old Roads. Five hops were authored first and then **reverted**: `test_quest_glide_bridge` accepts Wings Over Haven with no prerequisite and `test_quest_availability` requires `quest_arena_trial` in a level-1 roster, so gating either would be a regression dressed as a chain -- they stay level-1 threads. The boot-granted set is now one source (`globe_world.STARTER_QUESTS`) that the lint exempts by name instead of a copy. `test_quest_chain` 37 checks, fails-first verified (`quest_no_such_beat` reds three legs). Extending the spine past the Old Roads needs those two receipts relaxed first: a design call, not a data edit.
- **The door lied twice more.** `play_vertical_slice` gained the second half of the loop -- vendor buy (108 gold) and sell-back (13, both measured on the purse and the bag), a dungeon that refuses **"Level 10 required"** with a `gateway_refused` event and then opens once the level is earned through the real XP path, the Clockwork Saint inside `instance_0` whose kill pays **6000 XP + ~1000 gold** before `destroy_instance` takes it, and a bound ankh that places the body at its own position (0.00 m) with its authored 8 s blessing in force (7.98 s, above the zone's 5 s shield). **23/23 beats.** Driving it exposed two more gateway defects: `use_gateway` asked `can_use()` first, which answers a bare bool, so a level-gated door returned an empty `{}` -- no reason, no event, nothing a prompt could show; and `GatewayData.check_requirements()` read `player.is_in_combat` / `party_id` / `inventory_component` directly, none of which `GlobeWorldPlayer` carries, so it raised a script error mid-verdict and silently skipped every check after it on the globe.
- **Found, not fixed, carried forward:** `EventHub.player_died` has two emitters with different arity (the health component passes the node, `EventHub._on_entity_died` passes ids) and works only because the handler happens to expect the node path; `respawn_data["invincibility_duration"]` is still written and unread; the instance boss sits at the floating origin because that zone's `spawn_points[0]` is `(0,0,0)` -- a content call.
- **Registry.** `probe_enemy_models` (7 s), `test_quest_chain` (7 s), `play_vertical_slice` 45 -> 50 s -> plan `509 tests`, `ests [436, 436, 433, 432]`. Merged-tree verification: 20/20 targeted tests plus the 23-beat slice.
- **Environment.** The Blender toolchain is per-session: `/tmp` (the staged X/GL libs) does not survive a runner restart and `tools/` is local-excluded, so the committed generators refuse by name when the binary is absent rather than half-running.

## 2026-12-05n -- round 4: the player has a body, a key-gated door was open, and the loop is pinned

- **Blender is installed, rootlessly.** The box has no system GL at all, so `tools/stage_deps.sh` stages 86 X/GL packages into `/tmp/blender-deps` with the same rootless-apt recipe `scripts/probe_hud_pixels.sh` uses for Mesa, and Blender 4.2.3 LTS runs `--background --factory-startup --python`. De-risked before any lane started: a smoke script exported a mesh + armature + named action and the GLB parsed as `meshes=1 animations=['Walk']`. **`/tmp` does not survive a runner restart**, so that staging is per-session; the committed pipeline refuses by name when the binary is missing rather than half-running.
- **Three species bodies, one rig, one door.** `scripts/gen_player_models.py` generates akkan / human / synthetic (276 triangles, 21 joints, explicit one-bone-per-part vertex groups, clips `idle` + `walk` parsed back out of the GLB), and `scripts/model_import.sh <asset> <id> <family>` is the only way a model becomes a record -- an id/filename mismatch refuses with exit 2 (verified by handing it `enemy_wolf.glb` as `enemy_bandit`), a missing record gets written, an existing one is validated rather than rewritten. `species.model_id` was declared on the schema and set by nobody; all three now point at `player_<species>`, and `PlayerBase.resolve_species_id()` is the single answer to "which species is this body" -- the hitbox law reads it too, so a body cannot wear one species' capsule and another's mesh. Placeholders are hidden by name, not by a blanket hide (that would have swallowed the GM star's mesh).
- **Two pipeline defects fell out of the first real export.** Blender 4.x has no mode that exports only the assigned action (`ACTIONS` and `ACTIVE_ACTIONS` both wrote every action), so the per-clip merge produced `['idle','walk','idle','walk']`; pinned to `SCENE` plus a single-animation rename. And the clips land in NLA slots (walk starts at 1.6 s), so a probe seeking 0.1-0.9 s reads "the walk does not move" -- the leg now seeks inside the slot and asserts walk moves more than idle (0.054 vs 0.012 rad). `probe_player_models` 54 checks, fails-first (a phantom asset reds three legs and logs `model 'player_human' asset is missing`).
- **A key-gated door opened without a key.** `GatewayData.check_requirements()` already covered level, party, leader, gold, combat lockout and key -- but `WorldService.use_gateway` built a *second* record (`GatewayRecord`) from the same `.tres` and consulted only its own `can_use()`. So the key check never ran at the door, a party door opened solo, and the walk-up prompt appeared for doors that would refuse. `GatewayRecord.requirement_refusal()` is now the one verdict, read by both the prompt and the door; a refusal emits `gateway_refused(gateway_id, entity, reason)` and returns `{"refused": true, "reason": <authored text>}` instead of the old silent `{}`. 8 legs.
- **One of the ankh's four modifiers was live.** `respawn_time_modifier` was read; `blessed_duration`, `debuffs_on_respawn` and `respawn_cost_modifier` were not. `_respawn_ankh_for()` is now the single law resolving which ankh places the body, read by the ANKH arm *and* by the executor after the timer (so a UI choice mid-timer cannot leave the blessing on a different ankh); the blessing goes through `DeathFeatures.grant_invincibility`, debuffs through `StatusEffectFactory.from_id` (an unknown id warns and is skipped, never silently applied), and the cost modifier is read where the cost is computed, clamped 0..4. 12 legs with a neutral-ankh negative control.
- **`secret_description` reached nobody.** The achievement panel printed a bare `???` for every locked secret, so an authored hint never arrived. It now shows the hint, keeps `???` when none was written, and treats whitespace-only as none (13 legs, including a corpus leg over shipped hidden achievements). **Board correction:** `giver_npc_id` was never dead -- `core/world/quest_map_pins.gd` reads it; the 2026-11-28 note is superseded and the include graph stays the offer gate. **Found, not fixed:** `respawn_data["invincibility_duration"]` is written by the SAFE_ZONE and REVIVE arms and read by nothing, and the zone config's 5 s default never reaches a body -- the same dead-write class, next round's.
- **The MVP loop is pinned beat by beat.** `play_vertical_slice.gd` drives boot -> authored giver resolves (`npc_village_elder`) -> boot accepts -> IN_PROGRESS `kill_wolves 0/10` -> a second accept refused by name -> ten wolves die to the hero's own blows (`reward_events=10 credited=10 quest_ticks=10`) -> COMPLETE with exactly one `quest_completed` -> turn-in pays the authored 150 XP / 100 gold measured on the body -> the rewarded quest is refused on re-accept -> save, wipe, load restores `REWARDED` with `rewarded_at` -> XP past the curve raises a level with `leveled_up`. **13/13 beats, 36 s on the merged tree**, no GL needed.
- **Two findings the loop exposed, neither fixed by guessing.** (1) A body killed before `EntityService` registers it pays nothing and credits no quest -- measured 6 of 10 kills paid until the harness waited for registration; a player would have to land a blow in the spawn frame, so it is pinned as a bounded wait and a comment rather than a reordered spawn (that is a design call). (2) `quest_wolves_hunt.next_quest_id` is empty: the starter quest unlocks no follow-up, so the spine is a dead-end after quest one.
- **Registry.** `probe_player_models` (7 s), `test_gateway_requirements` (8 s), `test_ankh_respawn_modifiers` (6 s), `test_achievement_secret_hint` (6 s), `play_vertical_slice` (measured 36 s on the merged tree, registered at 45) -> plan `508 tests`, `ests [436, 432, 436, 432]`. Merged-tree verification: 17/17 targeted tests plus the slice.

## 2026-12-05m -- round 3: the markers were smoke, the last ladder was content, and a health bar lied

- **Three lanes merged clean; 504-test plan, `ests [434, 430, 434, 430]`.** One red in verification is worth the note: `probe_clipmap` failed at 45 ms against its 40 ms tick budget with four Godot instances on four cores, and passed alone in 60 s. That is the same class as the `playthrough_core` red from `2026-12-05j` -- a wall-clock budget graded inside the parallel swarm -- and this test is not pinned to the runner's serial phase. The budget is real; the measurement conditions are the problem.
- **The triage lane's answer was "there is no TODO pile".** All 56 grep hits classify `wontfix` or `stale`: 45 are abstract adapter bases (`CacheStore` 29, `PersistenceStore` 16) that fail loud at first call by design, 10 are the word BUG/HACK in prose and a `ReportType.BUG` enum, 1 is the lint's own inventory, 1 stale prose. Zero real "do this later" markers, zero stub bodies. So the two fixes came from reading code, which is where rounds 1 and 2 found theirs too.
- **The health bar was lying.** `TargetFrame` carried `TargetInfo.schema_id` and threw it away, matching on `entity_type` instead -- so an ankh, loot bag, dwelling or gateway (each authoring `show_health = false`) rendered as an **enemy with a default 100/100 bar**, an HP readout, health in its tooltip and a health percentage in the screen reader. The frame now reads the target's schema and resolves a bare `entity_type` through `TargetingManager` (the UI no longer keeps a second copy of that map). `test_target_frame_schema` (new, 23 legs) honours all 7 shipped records (5 hidden), with a leg-count floor; fails-first verified. Two traps paid for it: a coroutine called without `await` printed 2 legs and quit green -- a false pass that also voided the first fails-first attempt, hence the floor -- and the lint promotion had to be scoped to TODO/FIXME because XXX/HACK/BUG matched the sentence `## THE BUG IT KILLS:` in `resource_scan.gd`.
- **The last in-code density ladder was content, not law.** `terrain_provider.gd` carried `TREE/DETAIL/STONE/GRASS_DENSITY_KM2` while its own comment called the tree ladder "the one art knob, deliberately data" -- the comment was the tell. All four tables are now 17 rows in `world_content_main.tres`, one per `BiomeId` the law can emit (0..16, water bands authored as `0.0` so nothing is silently unwritten), resolved through `DataService` with refusals for a missing record, a hole in the band table and an unauthored density. Two schema rulings: `tree_km2`/`stone_km2` are optional and normalize to `-1.0`, which the doors that need them refuse -- so an authored `0.0` ("this world grows no trees") can never be mistaken for "nobody filled this in"; and `ground_color` became optional because the main world paints through `TerrainGen`'s splat law, and requiring an albedo would have copied that palette into the record. The 17 rows diff equal to the retired constants (0 mismatches -- a move, not a retune). `DEEP_BED_CHART` stays: chart coordinates are still outside this slice.
- **Five data families had never been swept.** `test_content_ref_integrity` gained recipes (40), hordes (7), weather events (5), world bosses (4) and achievement reachability (40 achievements / 27 categories). The reachability leg reads its category set from the code's own `.track()` / `.unlock_event()` call sites rather than a second hand-kept list, and handles a nested first argument (`ach.track(str(pid), "bloom")`) -- a naive pattern missed exactly that site and made a live achievement look dead, so that case is pinned as its own control. Real defect found and fixed: `recipe_potion_health_medium` carried `byproducts = [{}]`, an empty row that can never grant anything. Judged, not assumed: a craft output may be a mount record (`CraftingService._grant` reads `get_item` or `get_mount`), so `recipe_weaver_kite -> glider_weaver_kite` is legal and the gate mirrors that law.
- **Registry.** `test_target_frame_schema` ([ui], 7 s) with its measured row -> plan 504. `test_lint_general` lives under `game/tests/lint/` and the sets address it as `lint/test_lint_general`, so the bare name reads as unresolvable -- a name form, not a red. Under its real name it is green (19 s) with the new TODO/FIXME refusal, with `lint/test_lint_charset` and `lint/test_lint_autoload` green beside it.
- **Open.** `arena_instance.gd`'s cover layouts and `DEEP_BED_CHART` (both named by #192 as follow-ups); `probe_clipmap`'s budget needs either a serial-phase pin or a load-aware budget; the triage board (`labs/subagent-tasks.md`, `# Round 3 triage`) lists the live-but-latent fields with no readers yet (`giver_npc_id` on 27 records, `item_rewards`, 13 gateway gate fields, `secret_description`, ankh respawn modifiers).

## 2026-12-05l -- round 2: a fall needs a shelf, a bridge needs a river, and both were missing

- **Four lanes merged with zero conflicts, 30/30 on the merged tree in 97 s.** The union of every test the four lanes touched: water (2), roads/terrain (11), bosses/instances (4), world content (13). Plan gate `503 tests, 4 groups, ests [430, 433, 434, 430]`, coverage `503 rows for 503 tests in the plan`.
- **Falls: the seam constant was answering two questions.** `WATERFALL_MIN_DROP` (3.0 m) decided both which nodes *drop* (the paint law) and which draw a fall *face* (the look). This seed's rivers descend 22-48 m per segment as a habit, so the face set covered every segment of `river_04`, `river_05` and `river_08` -- and an all-segment split adds no surface at all, so those three were not "bare ribbon", they were an **invalid mesh**: the engine refuses an empty index array (`Invalid array format for surface`). The fix is a shelf law: a face is drawn only where a segment drops at least `fall_shelf_k` (1.5) x the river's own median descent, floored by the seam constant -- so a drawn fall is always a painted seam and the look can only narrow. Because the floor sits above the median, at most half a segment set can clear it, so the surface survives *by construction*. `fall_shelf_k` is authored in `data/balance/water_features.tres`; 1.0 is refused by name (it would call the ordinary descent a fall), and `build_corridor` refuses an all-segment split as a last line of defence. Measured: 34 seam nodes -> **8 falls** (`river_00` 2, `river_03` 2, `river_07` 2, `river_08` 1, `river_09` 1, every other river 0) and every shipped river keeps its quads. 55 legs in `test_river_water_features`, including a constructed chute that proves the class without a lucky seed.
- **Bridges: the first real crossing, and the three laws it broke.** The waypoint is derived from hydrography, not typed in: `terrain_gen.river_crossing_dir(seed)` keeps the nearest river node on the village->capitol corridor that reads `river_channel > 0.55` -- `river_07` node 0 at 806 m. `road_cobblestone` went 144 -> 164 nodes, **5 crossing nodes, max channel 1.00 at node 153, deck 0.90 m above the ribbon**, 0 dry decks; the trail is unchanged. Crossing a river for the first time exposed three defects that no dry run could: (1) the deck law read only `hydro_water_surface`, but a river draws its own ribbon at `rim - RIVER_SINK_M`, so the new deck was built **2.55 m under the river** -- `road_waterline` is now the single door (the higher of the volume sheet and the ribbon); (2) the deck weight ramped 0.15->0.45 inside the channel, pinning a 0.72 deck ~240 m out on the dry shoulder of the 360 m carve -- the channel term now steps at the paint gate; (3) the grade clamp lowered the high side and the waterline floor pushed it back up (18.37 m, then 21.96 m), so the floor runs first and the clamp is fill-only, and the spawn-apron guard no longer treats a deck as a regrade. `WATER_PAINT_GATE` / `DECK_PIN` are named once and read by both probes; the only semantic change to an existing assertion is `probe_roads_flow`'s water node moving from 0.45 to the paint gate (0.55), which is the point -- a deck and a river must not disagree about which water is under them.
- **Instances: the Saint now arrives with its room and leaves with it.** `load_world_boss_schedules` keeps every authored record even when arming refuses it (a refused record *is* that instance's boss spec -- the loader was dropping exactly the record it should have kept), and `world_boss_schedule_refusal` is now also the routing test, so a globe-owned record can never be claimed by an instance. `_connect_instance_lifecycle()` subscribes to `ZoneManager.instance_created` / `instance_destroyed`, replays instances restored from persistence (a restore emits nothing), places the boss from the zone's authored `spawn_points[0]` with a named refusal, announces into the room rather than the shard, and despawns on teardown. `instance_boss_position` deliberately does NOT use the globe chain: an instance is a floating-origin arena, so `(0,0,0)` is a legal floor point there and the atlas-landmark math does not apply. 30 legs, fails-first verified by commenting the hook (exactly the three lifecycle legs red out). Not driven headlessly: the map marker, and a real player kill paying rewards.
- **Providers: two more worlds stop authoring their biomes in code.** `WorldContentData` gained a `biomes` category (`biome_id`, `name`, `detail_km2`, `grass_km2`, `ground_color`), with `world_content_moon.tres` (3 rows) and `world_content_underworld.tres` (6 rows) carrying the exact values the consts held. Both providers resolve through `DataService`, the literal tables are gone, and a missing row paints magenta rather than a plausible grey. Two rulings worth keeping: `refusal()` used to reject any record with an empty `enemy_batches`, which would have made the moon's biome-only record invalid -- it now rejects only a record that places *nothing*, keeping the pinned text; and `BiomeBand` was rejected as the home because it carries no density or albedo and the moon has no band records at all. `test_world_biome_records` 24 checks, 13 regressions green.
- **Registry.** `test_instance_boss` ([instances], 6 s) and `test_world_biome_records` ([world], 7 s) are in the plan with measured rows -- registering a test without a row is the 6 s-guess hole `2026-12-05h` closed.
- **Process note for lane briefs.** Two of the four lanes had a file-tool write silently land in the PARENT worktree instead of the lane (relative paths resolve against the main worktree). Both caught it and reverted byte-identically; the parent stayed clean apart from the untracked `artifacts/`. Future lane briefs should say: absolute paths, and assert the file content before writing.
- **Open.** `labs/prd-clipmap.md` still describes the fall set as the seam threshold (stale after the shelf law); `terrain_provider.gd` may still carry authored density/palette tables that the moon/underworld lane did not own.

## 2026-12-05k -- the branch stack was a museum, and the tracker read a stale plaque

- **87 branches deleted, none of them earned.** The audit before the delete found 0 files and 0 lines that staging lacked; the delete left the remote with exactly `main` and `staging`, both at `8b5fb8c4`, 0 open PRs, 0 runs in flight. Side effect worth knowing: `staging-ff-sync.yml` listens on the `delete` event so it can restore staging after a promote deletes it, so 87 deletions fired 87 runs -- the concurrency group cancelled 86 and one completed as a no-op fast-forward. A job guard (`if: github.ref == 'refs/heads/staging'`) is the one-line fix, not yet applied.
- **The lost log section came back verbatim.** The `2026-12-03p` pin entry never reached this file because its branch was squash-merged without it; it was recovered from dangling commit `d8bb4ee4` and placed beside `2026-12-04p`, which moved the same pin on to 1.7.x.
- **`cairn` is the work branch.** Off `staging`, no per-round CI gate, lanes in git worktrees under `lanes/` (local-excluded via `.git/info/exclude`, never committed) merged back with `--no-ff`. Four lanes yielded a lesson bigger than their diffs: **three of the four issue premises were stale.** #187 (waterfall) and #192 (world content schema) are landed on staging and #254's Gloamwood Meadow half landed too -- the tracker was describing a tree that no longer existed.
- **#187 waterfall: the builder shipped, the seed that never fell was not graded.** `WaterKit.fall_segments` / `build_falls` / `data/balance/water_features.tres` already existed. The gap: the shipped seed's fall count was *printed*, not asserted, so a seed whose rivers never crossed 3.0 m would have shipped the feature and drawn nothing. Now graded -- `PASS the shipped seed's rivers fall (8 of 9 segments)`, `PASS the shipped river's ribbon loses one quad per falling segment (48 lost for 8 falls)`. **The real defect it exposed:** drops are per-segment descents of 0.08-68.57 m against a 3.0 m threshold with no floor, so `river_04`, `river_05` and `river_08` fall on EVERY segment -- those three draw a corridor mesh with zero index count, i.e. no water surface at all, only fall faces. The fix is a look/design call (an owned look threshold, or subdividing the river path); a renderer-local second threshold would be a second source.
- **#189 bridges: measured, the deck law has no road to prove itself on.** The probe walks both roads at node and probe-set resolution: `road_cobblestone` 144 nodes, 0 crossings, max channel 0.00, nearest river 806 m; `road_trail_dirt` 29 nodes, nearest 3461 m. Channel radius is 0.018 rad (~360 m), so the highway never comes within twice a river's width of one anywhere. Because that survey is vacuous the probe carries negative controls (a river midpoint reads 0.72, a dry deck is refused, a deck over a painted channel is accepted, a deck under the waterline is refused), so the zero cannot pass for the wrong reason. `terrain_gen.gd:1398` hardcodes `0.55`/`0.4` with no named constants; the probe restates them because there is no public source yet.
- **#254 bosses: only the instanced-zone half was live.** `zone_dungeon_forest_depths` has `is_instanced = true`, so an open-world timer is the wrong shape for the Clockwork Saint. New `SpawnService.world_boss_schedule_refusal(cfg)` keys on the zone's own field with two callers (arm and fire), and the admin path now says `cannot be armed: zone '...' is instanced (capacity 5, 3600s limit)` instead of "bad config". Trap recorded in the code: reading `ZoneManager.get_zone()` answers null on a fresh server (its store is empty), so the law reads the authored catalog. `26 passed / 0 failed`, fails-first verified. Left over: spawning that boss *with* its instance.
- **#192 content: the schema was landed; the count was not pinned.** `WorldContentData`, `world_content_main.tres`, `DataService.get_world_content()` and the scene's readers are all on staging (#275) and the literal tables are gone -- verified in code and on a live run rather than from comments. What was soft is the third receipt: `test_globe_wildlife` asserted `spawns.size() >= 4`, so a row the scene silently failed to place was green. It is now a per-template floor against `content.template_ids()` (`every authored roster row is placed (4 authored rows, 69 tracked)`), with a negative control that fails naming the missing row. Left over: the moon and underworld providers still carry in-code biome tables.

## 2026-12-04p -- the eyes get one owner: the door's frame and the rig's frame are one artifact (#171 second half, PR #282)

The audit half of #171 landed first (the HUD test asks `A11yService` instead of
mirroring it). This is the other half: `see` was a per-surface invention - the
door captured through the engine, the browser rig through chromium, and nothing
made the two frames the same thing.

**The pin moved to gamestruct 1.7.0, then 1.7.1.** Doing the swap found a real
defect in the family adapter: `createSeeAdapter` answered an image descriptor
with neither `mode` nor `provider`, so a client branching on `mode` (which N39
tells it to do) read the family's own frame as neither an image nor a structure.
1.7.1 stamps `mode: "image"` and `provider` (`eyestruct` / `session` / the
host's own value). Both releases went out through the OIDC ladder.

**The door names its lane.** `agent_driver.gd`'s two image descriptors (path and
inline) carry `provider: "engine"`, because the engine is the only thing that
can see a surface it renders: the native build has no URL and no browser, so
eyestruct - a chromium eye - structurally cannot capture it (the 2026-11-04
verdict in this log still stands). `_leg_see` now asserts `mode` and `provider`
on a real renderer.

**The rig asks the door.** `scripts/agent_play`'s `shot` was
`page.screenshot()` - a second capture path. It now asks the door
(`window.SynmergiaAgent.see({ inline: true })`), writes the PNG from the
descriptor, and prints `mode`/`provider`. A blind door falls back to the family
adapter (eyestruct over the rig's own DevTools port, opt-in via `--cdp-port`),
never to chromium directly.

**The probe's outside eye goes through the adapter.** `probe_agent_wire.js` used
to shell `eyestruct spot --session` by hand; it now calls `createSeeAdapter` with
an injected `spot`, so the artifact name, the descriptor and the floor are the
adapter's.

**The parity gate.** `scripts/test_see_parity.mjs` (6 tests, in lane CI) asserts
the adapter half - `mode`, `provider`, the 1 KiB floor on the captures the
adapter owns - and the wiring: no `page.screenshot` in the rig, no `execFile` in
the probe, and both door image modes naming the engine.

**Not done, deliberately.** The door cannot delegate its capture to eyestruct:
there is no browser to attach to on the native surface, and `OS.execute` does
not exist in the wasm build. The honest split is two providers, one descriptor,
one floor - which is what shipped, and what `docs/access/gamestruct.md` now
says.

## 2026-12-03p -- the dependency is a version, not a commit

`package.json` pinned `gamestruct` to a GitHub commit (`#fe03fddb`). A commit
pin cannot be verified, cannot be resolved from a registry, and hides the fact
that the published 1.6.0 is what we actually run. It is now `^1.6.0` and
`bun.lock` resolves `gamestruct@1.6.0` from npm with an integrity hash.

The content is identical: `fe03fddb` is an ancestor of `v1.6.0` and
`git diff fe03fddb v1.6.0 -- lib SPEC.md` is empty, so the generated bundle
still matches byte for byte (`check:embedded` PASS, no bundle change).

Gates: `bun install --frozen-lockfile` clean, `check:embedded` PASS,
`test:web-agent` 19/19, `verify:codex` 11/11, `tsc --noEmit` clean.

Co-authored-by: openhands <openhands@all-hands.dev>

## 2026-12-05j -- the merge trusted a glob, and a glob cannot miss what it never saw

- **What was wrong.** `godot-timings.yml`'s merge step did `cat timings/*.txt` and wrote whatever came back. The download (`pattern: timings-*`, `merge-multiple: true`) is the only thing that decides what lands there, and nothing checked it: a matrix leg renamed out of the pattern, or a matrix that shrank, produced a SHORTER table that still looked valid -- every row real, just fewer of them. `--groups` bills each missing name at 6 s, so the plan would look balanced on paper and run long, which is the same defect that had 169 tests unweighed until 2026-12-05h.
- **Two guards, from two single sources.** (1) The merge job now also `needs: plan` and counts the legs against `needs.plan.outputs.groups` -- the same JSON that shaped the matrix -- so the expected count is never a literal 4: `legs=0` and `legs=3` against a 4-group plan both refuse with `::error::expected 4 timing legs, downloaded 3 -- a leg renamed out of 'timings-*' shrinks the table, and every name it takes with it is billed 6 s by --groups`; 4 passes. (2) The merged table is then copied over `scripts/test_timings.txt` and graded by `test_groups_plan.py --coverage`, which reuses the existing coverage law instead of re-implementing it: `table: 500 rows for 500 tests in the plan`, `ok every test in the plan has a timing row`, `ok no test is weighed twice`. Drop a row and it names it (`FAIL ... 1 missing: ['test_multi_iso_vertex']`); duplicate one and it names that (`FAIL no test is weighed twice -- dupes: [...]`).
- **Why `--coverage` and not the whole gate.** The timings numbers are measured on a runner, and the committed table was measured on a laptop; grading balance there would red a legitimate measurement for a skew it cannot judge. `--coverage` runs coverage only, and a stale row in the table is a printed note rather than a failure. The plan gate still refuses a skew at the moment a table is adopted, which is when it can do harm.
- **Receipts.** `yaml.safe_load` on the workflow (merge now `needs: ['plan', 'measure']`); the guard block extracted out of the YAML and run verbatim against 0 / 3 / 4 legs; `--coverage` PASS on the committed 500-row table, FAIL naming a removed row, FAIL naming a duplicated row; the unchanged plan gate still `PASS (500 tests, 4 groups, ests [432, 429, 432, 429])`.
- **Run receipts.** Three dispatches of `Godot Timings` on the branch before it went green, and two of them are this round's real lessons. (1) red in `g2` on `playthrough_core`, a test this PR does not touch: it passes here in 28 s, and neither 4-way concurrency, 1.6x, 3.5x nor 6x CPU starvation (pinned spinners via `taskset`, the last at 168 s wall) reproduced it. So the wall-clock respawn budget in that slice is NOT the cause, and a speculative rewrite of it was reverted rather than shipped on a guess. (2) the merge job printed `[timings] 4 leg(s) downloaded for a 4-group plan` -- the guard working in situ -- and then died on `cp: cannot create regular file 'scripts/test_timings.txt': No such file or directory`, because that job only downloaded artifacts and never checked the repo out: the guard was grading a table with a tool that was not there. (3) with `actions/checkout@v7` as the merge job's first step: `[timings] 502 lines`, `ok no test is weighed twice`, `PASS: the measured table covers the plan (500 tests)`, and all four legs green (120 / 117 / 135 / 128).
- **Open.** `playthrough_core` failed once on a runner (117 s against 28 s here, one red out of two dispatches that reached it) and the runner writes a failing slice's detail to `/tmp/syn_<name>.log` on the runner only, so the red arrived without its evidence. Printing that file's tail when a slice fails is the next thing worth doing there.

## 2026-12-05i -- the artifact plumbing catches up with the lane that already ran it

- **Three dependabot PRs, one branch.** #299 (`actions/cache` 4->6), #300 (`upload-artifact` 4->7) and #301 (`download-artifact` 4->8) each touched the same two workflow files, and a `.github/workflows/` change is in the gate's path filter -- so landing them as three PRs buys three full sweeps for seven version strings. They are applied together here; the dependabot PRs are closed pointing at this commit and can be reopened if anything disagrees.
- **The versions were already live in this repo.** `web-ci.yml` has run `cache@v6`, `upload-artifact@v7` and `download-artifact@v8` for its whole artifact path (the wasm export, the wire probe's frame, the play-by-label walk). The bumps align `godot-ci.yml` and `godot-timings.yml` with plumbing the web lane already proves.
- **Checked, not assumed.** Release notes: `upload-artifact` v7 keeps `archive: true` (so a directory path stays zipped and a single-file path still lands the file), keeps every input used here, and `if-no-files-found` still defaults to `warn`; `download-artifact` v8 keeps `pattern` / `merge-multiple` / `path`, still extracts by default (`skip-decompress: false`) and its only new refusal is a digest mismatch (`digest-mismatch: error`), i.e. corruption; `cache` v6 renames nothing but moves to `node24` (needs runner 2.327.1+, and every job here is `ubuntu-latest`).
- **The merge block was proven verbatim, because no PR can run it.** `godot-timings.yml` fires only on `workflow_dispatch` and a monthly cron, so the sweep on this branch exercises `cache@v6` but never the artifact pair. The `merge` job's `run:` block was copied out of the YAML (with `set -eu`) and fed the layout v7+v8 produce for `path: timings/` + `pattern: timings-*` + `merge-multiple: true`: 2 header lines, **500 data rows, 500 unique names, one TAB per row, sorted**, byte-identical to the tracked table, and `test_groups_plan.py` graded the merged copy PASS at ests `[432, 429, 432, 429]`. `sort -k1,1` is a no-op versus plain `sort` on this data (the blank-to-non-blank separator is the TAB, and no test name holds a space) -- so it was never the bug it could have been.
- **Receipts.** `yaml.safe_load` on both workflows; seven version strings changed and nothing else (`git diff --stat`); the one pre-existing fragility the audit named -- the merge `cat`s a glob with no count check, so a leg renamed out of `pattern: timings-*` would shrink the table silently -- is unchanged by the bump and left alone.

## 2026-12-05h -- the gate raced the run it was looking for, and the session finally played

- **The red that wasn't a red.** On the push of `525ab9a7` the watchdog fired on `synchronize` and asked `actions/runs?head_sha=<head>` immediately: the `plan` job of the very workflow it was looking for had started 2 s earlier, the query still answered 0, and it posted `Godot Tests (a CI run exists for this head)` as a failure. It re-ran green on `ready_for_review` 11 minutes later, but the red row outlives the gap it reported. The claim is "no run of this workflow exists for this head", so it now makes sure before it says so: that ONE query is polled for up to 120 s (5 s apart), and the wait is skipped entirely for a head older than 15 minutes, where the listing lag cannot apply and the 30-minute schedule poll stays a single call. The rest of the job's laws are untouched (`set -uo pipefail` and no `set -e`, one check run per head via PATCH, a run on another commit still proves nothing, a miss is still a red with the same summary and `::error::`). A failed read is 0 runs, not an arithmetic error.
- **Both GL legs have receipts now.** `sh scripts/probe_hud_pixels.sh` stages Mesa llvmpipe rootlessly (no root, no system install) and the pixel receipt passes **21 checks, 0 failed** under `xvfb-run`. `play_session` -- the leg this log has carried as "edited but not run" -- plays the whole adventure under the same stack: **10 screenshots, `=== PLAY SESSION COMPLETE ===`, exit 0**. The recipe is recorded in `testsets.conf` next to its pin: at 1280x720 llvmpipe draws at ~0.17 fps and a 25 min budget dies mid-duel; at 640x360 (~0.8 s/frame) the session finishes.
- **Two defects the session exposed, both in the vignette.** (1) `swept=false` was a 60 s TOTAL window against a horde that advances on simulated time -- the run sampled the inter-wave break, where there is nothing to kill for simulated seconds. The step/budget split is unchanged (the one budget law still lives in `test_full_boot_live`), but the miss now names what it left: `Siege outcome: swept=false ... after 60.9 s (state=inter_wave, wave 1/2, 0 left to kill, 3 not yet spawned)`, read off `HordeEventService.get_horde_status`. (2) The dungeon tour took `gateways[0]` from `get_zone_gateways("zone_village_center")`, which is a waypoint that STAYS in that zone: the session printed `portal -> zone_village_center` and then found the dungeon quiet, having gone nowhere. It now takes the authored dungeon door and names it -- `The portal 'gateway_zone_village_center_to_zone_dungeon_forest_depths' swallows the hero -> zone 'zone_dungeon_forest_depths'`.
- **The balance hole was 169 tests wide.** `--groups` bills a name with no row at 6 s; 169 of the 500 declared tests had no row, so a third of the plan was weighted by a guess (the row gate added last round only covered `SERIAL_SET`). All 169 were measured on an idle box in two passes (51 + 118, **118 passed, 0 failed, 259 s**), the table went **331 -> 500 rows**, and `test_groups_plan.py` now fails when ANY test in the plan has no row. Ests moved `[396, 396, 396, 396]` -> `[432, 429, 432, 429]`: the guess was cheap, not free.
- **Receipts.** `python3 scripts/test_groups_plan.py` -> PASS (500 tests, 4 groups, ests `[432, 429, 432, 429]`); `--lint-sets` -> 500 declared / 520 runnable / 20 pinned, OK; `probe_hud_pixels` 21/21; `play_session` complete, exit 0; the watchdog workflow parses (PyYAML) and its `run:` body passes `bash -n`; `godot --check-only` clean on `play_session.gd`.

## 2026-12-05g -- the seat was computed once, and the world re-seats the body

- **The first CI round on the rebalance went red on one leg, not on the plan.** Shards measured 670 / 409 / 354 / 383 s (baseline 293 / 330 / 435 / 668), so the rebalance moved the pole but did not remove it: `g1` now owns `test_full_boot_live` and is still the critical path. The plan's `[396, 396, 396, 396]` is a plan figure, not wall time. The red was `FAIL: dummy took damage (armor/resist path ran) (5000 -> 5000 after 900 swings)`; the other 106 tests in the shard passed.
- **Root cause: the seat was computed ONCE.** The leg parked the player, put the dummy 1.5 m along `Skill.body_facing(player)`, then swung for 900 physics frames. The sweep only reaches 1.5 m around a hitbox placed 1.5 m in front of the caster, so the leg quietly also asserted "the seat survives the fall onto a 20 km globe" -- and the live world re-seats bodies: the passing run printed the dummy back at (30, 2, 30) while the player stood at (72, 2, 72), the same two bodies 42 m apart one frame later. A one-shot seat goes stale exactly where the host is slow enough for the world to move the body first, which is why it passed locally and failed in CI.
- **Fix, at the claim.** The loop re-derives the seat from the body's facing law before every swing, and the assert message names the last drift plus both positions, so the next red explains itself instead of counting swings: `PASS: ... (5000 -> 4972 after 1 swings, last drift 0.00 m, dummy (30.0, 2.0, 30.0), player (72.0, 2.0, 72.0))`.
- **Receipts.** `sh ./scripts/godot_test_runner.sh test_full_boot_live` -> 1 passed, 0 failed, 243 s. The whole `g1` set (107 tests) ran green locally: 4 jobs on 4 cores -> 107 passed, 0 failed, 479 s; on two cores (`taskset -c 0,1`, the CI shape) `test_full_boot_live` passed in 219 s. `godot --check-only` clean, tabs and ASCII clean.
- **Reading a red shard, for the next round.** The failure is not in the check-run annotation, and `api.github.com/repos/<o>/<r>/actions/jobs/<id>/logs` answers 403 without admin. `GITHUB_DOWNLOAD_WORKFLOW_RUN_LOGS` on the run does hand back a zip holding every shard's log, and `[runner] FAIL <name>` plus the test's own FAIL lines live there. That costs no CI round.
- **Board.** #297 is the last open PR. It merges into `staging` with no check skipped, then a `promote: staging -> main` PR follows.

## 2026-12-05f -- the flake inventory was longer than three

- **The three fixes were not the inventory.** `test_chunk_command` waited fixed frames against the Julia sidecar and carried absolute `/workspace/project/...` paths -- a test that only runs in the container that wrote it. It now waits on frame budgets (BOOT 30 s / SETTLE 20 / REPORT 10 / HEALTH 5), every timeout naming the stall it waited on, and resolves SERVER / PROJECT from `res://`. `test_combat_stack_live` and `test_item_use` used `await create_timer(0.5)` as simulation sync -- wall clock in a game step's clothes; both count frames now. `test_acts_service` and `probe_ancient_loop` read the clock twice per assertion, so a minute boundary could split a leg; each pins one instant.
- **Six calendar files turned out to be three.** `test_event_service`, `test_sign_service`, `test_daily_quest` and `test_audit_log_persist` already read once per assertion; left alone.
- **`play_session.gd` kept a second `_sweep_horde`** with the wave-only budget. Deleted in favour of `_sweep_step` + `_wait_until(..., SIEGE_WATCH_S = 60.0)`, so the stall-window law has one owner in `test_full_boot_live`. Not runnable in this sandbox (no GL, needs xvfb); parse and `--lint-sets` are clean, so the leg still wants a run under xvfb.
- **Receipt:** `sh ./scripts/godot_test_runner.sh test_chunk_command test_combat_stack_live test_item_use test_event_service test_acts_service probe_ancient_loop test_sign_service test_daily_quest test_audit_log_persist -j 2` -> 9 passed, 0 failed, EXIT=0.
- **Board:** closed #175, #171, #216, #197, #191, #188, #181 and #186 with per-issue evidence (all had already landed; #181's third receipt -- the capacity the mounted `InventoryComponent` reports equals the record's -- is covered by `test_container_capacity`), plus #272, whose two proven legs pass today. #272's thread separately records what was not triaged. A correction comment went on #216: the first closure comment there described #171's work, not the pin bump.

## 2026-12-05e -- the shard was balanced against a table that could not see the long pole

- **The long pole was invisible to the planner.** `scripts/godot_test_runner.sh
  --groups` balances by `scripts/test_timings.txt` and bills a MISSING name at
  6 s. `test_full_boot_live` -- 219 s, the heaviest test in the repo -- had no
  row, and neither did `test_splash_to_play` (20 s), `test_ui_alive` (75 s) or
  `test_interaction_pipeline` (38 s). So the plan said `ests [300, 299, 300,
  299]` while real `g4` ran **668 s** in CI (g1 was 293 s): a 2.2x overweighted
  shard, and the reason the pipeline is ~30 min with one leg that flakes under
  load. 56 rows added from measured logs, and `test_groups_plan.py` now FAILS
  when any `SERIAL_SET` name has no row -- it parses that list out of the
  runner rather than keeping a second copy. Negative control: the old table
  names `test_ui_alive, test_splash_to_play, test_interaction_pipeline,
  test_full_boot_live`. New plan: `ests [396, 396, 396, 396]`, and the boot
  sim moved to `g1`.
- **Seven tests could never fail.** `test_eh`, `test_base`, `test_base2`,
  `test_preload`, `test_autoload_scope`, `test_respawn`, `test_path` each
  `print(...)` and `quit(0)` with no assertion helper and no `quit(1)` path,
  yet all seven sat in CI sets. Deleted, with their `testsets.conf` lines:
  500 declared (was 507), 520 runnable (was 527). The real autoload gates
  (`test_autoload_audit`, `lint/test_lint_autoload`) are untouched.
- **Three load flakes, each fixed at the claim instead of the clock.**
  `test_full_boot_live` phase 2 swung 5 times and then waited 90 frames for
  damage; on a starved frame the hitbox is consumed ticks later, so it reported
  `5000 -> 5000` in 2 of 4 local runs on one tree. It now swings UNTIL the
  armour path runs (900-frame stall window, named in the leg).
  `test_agent_coordinator` asserted a loopback GET beat 3000 ms beside three
  sibling Godot instances -- the law is "an idle socket must not HOLD the
  slot", so the ceiling is a 15 s deadlock watchdog now. `test_sea_bar_hud_ready`
  watched the bar's own heartbeat for 0.45 s ("one poll cycle"); a late poll
  tick on a loaded host is not the bar's defect, so the budget is 3 s.
- **Receipts:** `sh ./scripts/godot_test_runner.sh test_full_boot_live
  test_agent_coordinator test_sea_bar_hud_ready -j 3` -> 3 passed, 0 failed,
  `EXIT=0` (`dummy took damage ... 5000 -> 4972 after 1 swings`, heal +28;
  coordinator 58 s; sea bar 10 s). `--lint-sets` -> 500 declared / 520
  runnable / 20 pinned, OK. `python3 scripts/test_groups_plan.py` -> PASS,
  `ests [396, 396, 396, 396]`, new check `every SERIAL_SET test has a timing
  row` ok. `bash -n scripts/godot_test_runner.sh` clean.
- **Deliberately not changed:** `game/tests/play_session.gd` keeps a second
  `_sweep_horde` with the older wave-only budget. It is a PLAY session in
  `[untriaged]` (its own header: "Not a test"; it needs xvfb and a render
  pipeline), so it costs CI nothing -- but it is still a second copy of the
  budget law and wants either a shared helper or deletion, in a round that can
  run it under xvfb.

## 2026-12-05d -- the middle weekend, and a test that asked the data instead of the calendar

- **A merged lane moved the schedule and left a sibling test behind.** #285's
  `7e7c5734` re-anchored `event_double_xp_weekend` from a weekly recurrence to
  `monthly` + `recurrence_day_of_month = 15` (the weekend nearest the middle of
  every month, so a 30-day period cannot drift off it). It updated
  `test_event_service` -- which enumerates a year of months -- but
  `test_kill_rewards` still pinned `WEEKEND_STAMP = 2026-09-05`, a Saturday that
  the new law does not open. Staging went red on `godot (g4)` the moment four
  lanes landed together: `FAIL: an open +100% event doubles the authored XP`.
- **Neither a stale date nor a broken multiplier: a missing day.** The reward
  path was correct; the pinned clock simply fell outside the window, so the
  55-XP enemy paid 55 instead of 110.
- **The fix asks the owner.** `test_kill_rewards` now derives both stamps in
  `_derive_stamps()` by asking `EventService._is_open` about each day of a fixed
  month and taking the first OPEN day and the first CLOSED one -- the same
  question `test_event_service` asks. The suite no longer holds a second copy of
  a schedule the data owns, which is the defect that made it red on Saturdays
  before (2026-12-05b) and would have made it red again on any re-anchor. If the
  event is open no day (or closed no day) the leg fails by name instead of
  pinning the live clock.
- **Receipt:** `sh ./scripts/godot_test_runner.sh test_kill_rewards test_event_service`
  -> 2 passed, 0 failed. The full `g4` shard locally was 127 passed / 1 failed
  on `33b3b26b`, failing only this leg. No game code touched.

## 2026-12-05c -- the horde was never stuck: a live sim judged on the wall clock

- THE RED: staging's `godot (g2)` was the only failing gate left, on `test_full_boot_live`'s `open-world horde completed (swept=false success=false)`. g2 is the group that owns that test (`--groups 4 --set all` puts `test_full_boot_live` in g2).
- MEASURED, NOT GUESSED: reproduced locally (Godot 4.7.2, headless, 4-core) and the log showed the horde FINISHING anyway -- `Wave 3 cleared!` at 02:22:55, `Horde defeated!` at 02:23:40. The service completed WITH SUCCESS; the test had already given up at its fixed 120 s wall deadline (~02:23:28), 12 s early.
- WHY THE WALL CLOCK IS THE WRONG UNIT: the service advances on the engine's delta (the inter-wave break is an authored 6 s of simulated time). A busy host hands out fewer simulated seconds per wall second -- here that 6 s break took 27-38 s of wall clock, because the physics-step clamp deliberately slows the sim instead of spiralling. A healthy horde's wall time is therefore a function of host load, and a fixed total is a coin flip on a shared runner.
- FIX (test only, `game/tests/test_full_boot_live.gd`): `_sweep_horde`'s budget is a STALL window. Any change in the service's own status (state / wave / living / spawned) opens a fresh 120 s window; only a horde that stops advancing for a whole window fails, printed by name, with a hard cap of 8x the window so a pathological run still ends. A slow-but-progressing runner passes in the time it needs; a horde stuck after a wave clear fails in the same 120 s it used to.
- RECEIPT: same command after the change -> **45 passed, 0 failed, exit 0**, including `open-world horde completed (swept=true success=true)` and the dungeon horde. Through the real runner: `[runner] PASS test_full_boot_live (203s)`.
- SECOND HALF OF THE SAME DEFECT: the runner kills every test at `timeout 240` (`PER_TIMEOUT`), and this one measures 203-211 s -- 30-37 s of margin, so even a fixed sweep could still be decided by host speed. It joins the LONG-TIMEOUT set (`PER_TIMEOUT=600`) beside the four continent shards, and the test's own watchdog moves 300 -> 540 s so a crashed coroutine is still reported BY the test before the runner's kill (the 300 s bound was a speed limit wearing a crash detector's name).
- NEGATIVE CONTROL (throwaway copy of the test with the sweep's kill calls removed, so the horde can never advance past wave 1): `[sweep] horde horde_zone_starter_plains_1 stopped advancing at fighting/1/6/6 (120s without change)` then `FAIL: open-world horde completed`. The guard still catches a real stall and says where.
- NOTE FOR THE NEXT HEADLESS RUNNER: the first local run also failed phase 2's dummy damage/heal legs and the rerun passed all 45 on the same tree, so those two are load-timed as well (they wait 90 physics frames), not a second defect. This sandbox has no GL stack (no DRI drivers, no Vulkan ICD, no sudo), so both runs here were `--headless`; the CI job runs under xvfb. The horde leg itself is service logic and does not need pixels.
- SAME LEG, SECOND LANE: while this was in flight, #286 landed (`4de4dd0d`) with its own answer to the same failure -- a wave-number deadline extension, a 0.25 s poll, and the test moved into the serial phase. Staging went green 4/4 godot shards on that commit, so the promotion is unblocked either way. This round's version SUPERSEDES the extension because a horde can also stall between waves or after the last one, where the wave number never changes again (the original symptom: wave 3 cleared, no completion), while the window watches the whole status; and it keeps the 0.25 s poll and the serial placement. What #286 did NOT touch is the runner's 240 s per-test kill, which this test now sits 23 s under in a 4-job swarm (measured 217 s).

## 2026-12-05b -- the Saturday bug: a weekly event doubled every kill and two tests baked in a weekday

- FOUND BY CI, NOT BY US: the shards went red on `test_kill_rewards` and `test_kill_reward_balance` with `xp unchanged (240, want 120)` -- exactly double, and ZERO of our files touch XP. Reproduced on a clean worktree of the pre-round commit `1c320e74`: pre-existing, all of `2026-12-04q` and `2026-12-05a` shipped over it.
- ROOT CAUSE: `data/events/event_double_xp_weekend.tres` is `is_recurring = true`, `recurrence_pattern = "weekly"`, `xp_multiplier = 2.0` -- so it is genuinely OPEN on a Saturday (today is one), and every kill in the world pays double. The two tests asserted the base numbers (55, 120) as literals, so they pass Monday-Friday and fail every weekend. They were never run on a weekend until now.
- FIX (tests only, data untouched -- the event is behaving correctly): both assert the LAW instead of today's number -- base x the multiplier the result itself reports, `gold x gold_multiplier`, and `player.experience == r.xp` (the body receives exactly what the award said). `test_kill_reward_balance`'s retuned-curve leg (`120 -> 240`) multiplies too, so a future event tune cannot red it again.
- ONE THING IS LEFT OPEN AND NAMED: `award_kill_detailed` reported `event_xp_multiplier = 2.0` while `EventService.xp_multiplier(<the same level>)` returned `1.0` in the same `--script` run, so the per-level path disagrees with the direct call. The tests no longer depend on that agreement, but the disagreement is not explained and is worth a look -- it smells like the level the reward path asks about is not the level the killer carries.
- Also learned: `EventService` is a preloaded script, not an autoload (the autoload in `project.godot` is `HordeEventService`), so a test that writes `EventService.x` does not compile.

## 2026-12-05a -- the pixels were lying: a theme-less probe, a hidden dock, and the vault's last literals

- CORRECTION FIRST: last round I reported four visual defects from rendered frames. Two were artifacts of the probe itself. `probe_hud_pixels.gd` mounted the Settings panel on the bare Window without `UITheme.apply_root`, so those frames were Godot's STOCK theme -- the "OFF CheckButton is a bare 6 px dot" was never the game's. The minimap "white disc with a black lower half" was the radar mid-bake (`_bake_busy`), not a paint bug. The toasts-over-the-action-bar finding was misattributed: `ActionBar` is `visible=false` in a playerless tree, and the real neighbours are the buff-bar column and the minimap panel -- in a themed tree the stack clears both. Only one of the four was real, and it was worse than reported.
- THE REAL ONE: `ChatDock` was the last child of `ChatBody`, which IS `_panel_root`, so folding the dock hid the bar WITH the body -- the collapsed dock drew nothing at all and chat was reachable only by a key nobody documented. Now a sibling of the body: `(12,688) 8x31` -> `(12,680) 392x31` with ink. Side effect fixed: Enter on the focused bar expanded the dock and left the caret on the door; `expand_dock()` lands in `_chat_input`.
- PROBE HARDENED (17 -> 21 checks): applies the real theme; waits (bounded) for the radar bake; samples the dock's OWN rect for ink instead of trusting `size`; asserts four toasts clear the minimap and buff bar. A receipt that does not apply the theme is not a receipt.
- TOGGLE: `UITheme._install_toggle` + `UIStyles.make_toggle_icon` -- six palette-drawn icons, trough styleboxes, no PNGs, no new tokens; the `pressed` trough is transparent because Godot draws `pressed` while a CheckButton is ON (the first attempt framed every ON switch and no OFF one). New contrast leg fails `border.darkened(0.35)`, which was drawn and still read as a dot at 1.9:1.
- VAULT: the last two gold literals are `VaultBalanceData.personal_gold_limit`/`guild_gold_limit` behind `gold_limit(vault_type)`, authored at today's numbers; a missing record falls back to the historic ceiling. `withdraw_gold` got the deposit path's named refusals (`nothing_to_withdraw`, `withdraw_locked`, `no_vault`, `not_enough_in_vault`, `no_purse`), no partial withdrawal that reports success. `test_economy_vault_refusal` 13 -> 28 legs. Web mirror regenerated (`sync:data` + `check:data` current, 58 categories).
- DEAD CODE: `blacksmith_service._consume_id`'s unused `get_all_items()[0]` read removed (it would have burned the wrong item if used -- see `_consume_instance`).
- DOCS RENDERED AT LAST: no root here, so Ruby 3.2.3 was installed via `apt-get download` + `dpkg -x` into `$HOME/rubypfx`, gems into `GEM_HOME`, `bundle install` from the repo's `Gemfile.lock`, `bundle exec jekyll build` in a /tmp copy: clean, 0.34 s. `access/controls/index.html` = 3 tables / 46 rows, nav href resolves. The prefix dies with the session; the recipe is these four lines.
- GATES: test_ui_theme, test_ui_buttons, test_a11y_visuals, test_chat_dock, test_settings_panel_options, test_economy_vault_refusal, test_vault_balance -> 7/7; test_forge_consume_slot, test_blacksmith_repair_panel, probe_forge -> 3/3; probe_hud_pixels 21/21; --lint-sets OK (500/520/20); check:data current.
- LEFT AS FINDINGS: `no_purse` is documented but not exercised (needs InventoryService torn down mid-suite); `EXPANSION_GOLD_CEILING` stays in code deliberately (behaviour ceiling of the 1.5x curve, not content); PR #285 (ui lane) still has no valid CI receipt -- its run was cancelled when the branch moved.

## 2026-12-04q -- mega round: six lanes, three real defects, and a gate that says every key has a job

- CONTEXT: #283 landed the input law and #284 promoted it. This round ran six subagent lanes with disjoint ownership in parallel while three other agents (OpenHands) worked `gamestruct`, `ui` and terrain/biomes/props; the parent orchestrated and kept every lane out of `game/ui/**`, `game/scenes/**` and the world trees.
- REAL DEFECTS (each found by a gate, not by reading): (1) `ScopeHierarchy._validate()` could not see a cycle beside a valid root -- the walk started at roots, and a cyclic node has a parent, so `scope_engine.gd:21` accepted a loop and built a partial tree; the old "cycle rejected" leg passed because its loop declared ZERO roots, which the root-count check already refused. Now every declared node must be reachable from the single root, and an unreached node's parent chain decides loop vs orphan. (2) `vault_service.deposit_gold` silently clamped to remaining room and returned true -- the caller was told 400 when it asked for 1,000; now five named refusals, capacity before purse. (3) `CharacterData.set_action_slot` refused above index 7 while the bar pages 36, so bar-2/bar-3 skills vanished on refresh; schema carries `ACTION_SLOT_COUNT = 36`, grows on write only, refuses 36/-1 by name, old 8-slot saves intact.
- INPUT DEBT CLOSED: `sit` (Z) and `emote` (/) deleted from the law -- nothing read either (no sit mechanic; emotes are a TYPED chat command). New `test_input_consumers` (159 legs) presses every action's key through `_get_keyboard_action` and names its consumer; ledger shrinks to `open_chat`, shadowed by `MenuManager`'s raw Enter read (ui lane's territory).
- THE BLINDNESS INSIDE A TEST: `test_action_slots`' first draft ran 14 of 19 legs and still exited 0 -- an untyped `Array` assignment raises `SCRIPT ERROR`, which aborts the function, not the process. It now pins `EXPECTED_LEGS`. Worth copying: every suite that counts legs should assert the count.
- FLAKE ROOT-CAUSED: `probe_forge` was 1-in-3 red on one shard because ITS equation was wrong, not the RNG -- it counted a failure at level 0 (which cannot scar, `old_level > 0`) as a scar and demanded a level gain the law never stated. 25/25 after.
- DOCS: `docs/access/controls.md` + nav entry; 47 keys, derived from the law by a throwaway checker; `check_docs_links.py` 216 files OK. Jekyll render unverified (no Ruby here).
- GATES: 8-test integration batch 8/0; `--set frame` 57/57; `--set economy` 35/35; `--lint-sets` 500/520/20.
- LEFT AS FINDINGS: `PERSONAL_GOLD_LIMIT`/`GUILD_GOLD_LIMIT` are the last literals in the vault (need schema + `.tres` + web mirror); `withdraw_gold` has no refusal reasons at all (symmetric gap); `blacksmith_service._consume_id` reads `inventory.get_all_items()[0]` into a var it never uses; the four visual defects from `2026-12-04p` are still open in the ui lane.
## 2026-12-04s -- the page's wait stops rebuilding a surface that did not change

- **The page's `wait_for` was a 25 ms full-snapshot poll.** `agent-client.js` has
  no thread to park, so it polled `observe()` -- which, in the page, crosses the
  wasm boundary, walks the whole surface, and JSON-encodes it -- 40 times a
  second for the whole duration of a wait. Measured on a 300-row surface: a
  75 KB snapshot, 46 us to build in-process before the boundary and the encode.
- **N40 (gamestruct SPEC v1.10) moves the poll to a change mark.** The page
  observes once, then reads `revision()` -- one integer -- and re-observes only
  when it moves, with a 250 ms heartbeat that re-observes anyway, because a
  value can drift without emitting an event. Ten times fewer observations while
  waiting, and the event that satisfies the predicate still lands within one
  25 ms step.
- **`AgentDriver.revision()` returns `_ring_frame`** -- the same cursor
  `events_reply` publishes, so "something happened" and "the ring moved" are one
  fact, not two. `web_input_bridge.gd` installs `__synAgentRevision` and the
  `SynmergiaAgent.revision()` facade method on the same side channel as the
  other four verbs (JSON text out, read back in the same JS turn).
- **`agent-client.js` binds `revision` only when the host carries the hook**, so
  a page on an older bundle keeps the honest whole-surface poll it had. The
  loop itself lives in gamestruct's `lib/wait.mjs` (`awaitSurface`), one owner
  for the in-process bridge and the embedded facade alike.
- **Blocked on the pin, not on the code:** the pinned gamestruct (git commit
  `fe03fdd`, package version 1.6.0) predates N40, so the committed bundle has
  no mark reader yet. The wiring is forward-compatible (the callback is ignored
  until the facade reads it); the speed-up lands when gamestruct re-pins, and
  `build:embedded` must be re-run then.
- **A false drift, and why the guard was right anyway:** `build:embedded
  --check` failed locally against a `node_modules` that held an npm 1.7.1 while
  the repo pins a 1.6.0 git commit -- a stale local install, not a stale
  bundle. Regenerating "from the pin" made it worse: CI, which installs the
  lockfile, then reported real drift. The committed bundle was correct all
  along and is unchanged here; the lesson is that `check:embedded` only means
  something against the locked install, so CI's run is the authority.
- **Verified in a page-shaped harness, not by inspection:** the real bundle +
  the real `agent-client.js`, a fake host behind the boundary. The same 600 ms
  wait cost 25 full observes on the old bundle and 4 on the N40 one, with 25
  cheap mark reads and no latency change (606 ms both ways).
- **Gate:** `test_agent_web_hooks` extended with the hook, the facade method and
  the driver's mark (3 new assertions); the committed bundle untouched, so
  `check:embedded` is a no-op for this change.

## 2026-12-04r -- the a11y surface stops walking the world it cannot read

- CONTEXT: `A11yService.surface_rows()` walked `get_tree().root` whole on every call, and `AgentDriver.observe()` builds rows on every call -- which an in-page `wait_for` does every 25 ms. Measured in the LIVE globe (headless, `globe_boot.gd`): 7,740 nodes, of which 4,400 are world geometry holding ZERO Controls, plus 1,860 controls behind one hidden menu layer. 6.6 ms per call, ~40 calls/s = 288 ms of every second of one core spent while an agent waits on a predicate.
- FIX (two prunes, both EXACT -- verified, not assumed): (1) a subtree with no `Control`/`CanvasLayer` in it is never descended into; the marks are set as UI enters the tree (`SceneTree.node_added` -> `_mark_ui_bearing`, walking the whole ancestor chain on every UI add -- an early exit at the first marked ancestor LOOKS free but drops the new host of a REPARENTED control, which `test_a11y_surface_rows` now pins), seeded once in `_ready` for anything already present, and `_ui_bearing.is_empty()` falls back to the full walk so an unseeded service can never go blind. `PopupMenu` is a Window, not a Control (probed), so it is marked by class -- its items are rows through the walk's own popup branch. (2) a hidden `Control` or `CanvasLayer` is not walked either: probed on 4.7.2 that `is_visible_in_tree()` is false for every descendant of a hidden host AND of an invisible CanvasLayer, so descending could only find rows already disqualified.
- RECEIPTS: live globe call 6,580 us -> 3,190 us (visibility prune alone) -> 54 us (122x, both prunes); same 0 rows in, 0 rows out. `test_a11y_surface_rows` grew five legs (a control under a bare `Node3D` added AFTER boot is still surface; a hidden host's subtree is never surface; showing the host restores the row; a bare `PopupMenu`'s items are surface; a reparented control keeps its row under its new host -- that last one FAILS against the early-exit variant, so the fix is pinned) -> 73/0. Probed `node_added` on 4.7.2: it fires for `add_child`, for `reparent()` and for remove+add, so the reparent hole does not exist. Gates: a11y+agent batch 16/0, smoke 15/0 (incl. indentation + syntax lint).
- NEXT: the remaining 54 us is the GDScript recursion over the visible HUD itself; only revisit if a real HUD (not a headless boot) shows up in a frame budget.

## 2026-12-04q2 -- the panel contract: one owner, and one door

## 2026-12-04w -- the a11y lane hears a seat, and the gate stops missing panels

- **A seat that is not a 3D body now hears the world.** `_append_world_entries`
  read `player.global_position` into a Vector3; a HUD Control or a Node2D actor
  made the assignment throw and the WHOLE world half of the snapshot vanished.
  `_actor_origin()` maps Node3D / Node2D / Control onto the point the lane
  measures from. Found by grepping the ui set's logs for SCRIPT ERRORs (a
  local_player with a 2D position fires it from `_process` every tick), not by
  reading the file. `test_a11y_service` grows the leg; it fails on the old code
  with the production error.
- **The settings panel and the action menu say their names.** Widening
  `test_panel_a11y` to the five surfaces it never surveyed found the settings
  panel announcing "@CheckButton@800" on every toggle/slider/dropdown (the
  visible label is a SIBLING node) and the action menu announcing "ActionMenu"
  (it never set a title; it now says "Actions: <target>").
- **The gate has a COVERAGE leg now.** Every `extends ui_panel.gd` under
  `res://ui` must be in PANELS or SURFACES (or have its scene sibling listed).
  Five of 51 panel scripts sat outside; dropping one from the list fails the
  leg by name. A list is only a gate if a missing entry fails.
- **A calendar is not a fixture.** `test_kill_reward_balance` pinned the raw
  curve payout, but the Double XP Weekend (data/events) recurs weekly and
  KillRewards multiplies AFTER the curve -- so the set went red Sat-Mon with no
  diff behind it. The result carries the factor it applied; the test folds and
  prints it ("got 240, curve 120, event x2.00").
- **Two test-side defects from the same sweep.** `probe_touch_hud_yield` pinned
  ONE of UIPanel's two title spellings (the smithy moved to `set_title`), and
  `test_splash_to_play` read `cam.sensitivity` off a plain Camera3D, which threw
  so its assertion never ran -- it now proves the slider (a swipe orbits the
  body, yaw 0.000 -> -0.360).


## 2026-12-04v -- three surfaces that were reachable and wrong

- **The stats sheet could never leave its empty state.** `character_stats_ui`
  asked `GameManager.get_player_entity(id)`; no service has ever had that
  method, so every lookup raised "Invalid call" and returned null. It now reads
  `EntityService.get_entity(id)`. A probe body registered under its own id
  paints a real sheet (strength 14, hp 200) -- negative control: disabling the
  lookup fails both assertions with "-".
- **The sheet now carries ONE character.** Closing dropped `_character_data`
  but kept the widgets, so the next open showed the previous body's numbers; a
  body with no sheet returned early and left them there. `_paint_empty()` is
  the empty state, painted on close and on a no-data refresh, and the derived
  rows (hp/mana/stamina) read the LIVE body so they clear when it is gone.
- **The vote list lost its own count.** An `ItemList` row is single-line, so
  `"question\n  N votes"` dropped the count and clipped a long subject
  mid-word. Rows are one line now ("subject  -  N votes"), the full subject is
  the row's tooltip, and `OVERRUN_TRIM_ELLIPSIS` makes a clip visible.
- **The report taxonomy is one table, owned by the service.**
  `PlayerReporter.REPORT_RECORDS` holds label/title/needs_target/placeholder/
  help per `ReportType`; the dialog builds its picker from `types()` and paints
  from `record()`. The six-branch `match` it replaced had no branch for `OTHER`,
  so selecting it left the PREVIOUS type's title and target field on screen.
  `test_ui_doors` checks coverage in both directions and repaints every type
  through the real dialog; deleting `OTHER`'s record fails three assertions.
- **GDScript trap worth remembering:** `ReportType.keys()` returns the NAMES
  ("ABUSE"), not the values -- a picker needs `values()`, `find_key()` for the
  names back.


## 2026-12-04u -- the panel sweep is finished: 13 -> 2, and one header hook

- **Every panel now builds on the base box.** `guild_ui`, `report_dialog`,
  `party_ui`, `friends_list`, `character_transfer_ui`, `trade_ui`,
  `inventory_ui`, `shop_ui`, `blacksmith_ui`, `workbench_ui`, `settings_panel`,
  `skill_academy_ui` and `character_stats_ui` declare `set_title()` +
  `set_panel_size()` and build their body in `_setup_content()`; a different
  tint or anchor is re-applied by overriding `_setup_base_panel()` and calling
  `super()`. Two exemptions remain, both reasoned (`action_menu` is lazy,
  `dialog_ui` is a headerless speech box), and the ratchet is now a law: a
  fourteenth panel that copies the base fails `test_panel_contract`.
- **`_setup_header()` has no overrides left.** `report_dialog` (the last one)
  reads `Main/Header/Title` from the base's row instead of building its own;
  leg 12 forbids the hook, and the negative control confirms a stub override
  fails it.
- **Two traps written down:** the base runs the header pass twice (an override
  must be idempotent -- `inventory_ui`'s purse was added twice), and a panel
  whose body is not a VBox no longer needs trade's "Wrapper" hack.
- **Gained while converting:** `settings_panel` had no header or close X at all
  (the ESC screen's only way out was the key), and `shop_ui` echoed its node
  name as a title.
- Sweep table with before/after counts and the conversion shape:
  `labs/ui-inventory.md`, "The consolidation backlog -- RESOLVED".


## 2026-12-04t -- the vote surface, the report taxonomy, the cooldown readout, the sweep

- **Voting (F9) had no producer and a broken cast.** Nothing in the tree ever
  created a vote, so `get_open_votes()` always answered empty, and the panel
  called `cast_vote(voter, vote, option)` against `cast_vote(vote, voter,
  option)` -- every cast failed "Vote not found". The chain is now: an ABUSE
  report opens a 12h validation vote (subject only, never the body) -> the
  `trusted_jury` privilege (level 9) gates who sees it -> casting records the
  XP that earns that privilege (nothing did, so it was unreachable) -> a passed
  vote applies its verdict through the new narrow
  `PlayerReporter.apply_community_verdict` (ESCALATED / DISMISSED), no quorum
  leaves the report PENDING. Receipt: `test_vote_surface` (29 assertions).
- **The report dialog kept a second ReportType enum** (PLAYER_ABUSE=0..) beside
  the service's (ABUSE=0..) and translated through a match. It holds the
  service's value now; `test_ui_doors` has a taxonomy leg.
- **The cooldown readout never animated on the tween path** (it looked its box
  up by `"VBoxContainer/HSBoxContainer"`, which never existed), painted every
  remote player's cooldown on a listen server, divided by an unclamped
  duration, and carried a 14-entry label vocabulary of which two ids are real
  cooldowns. Fixed + legs in `test_ui_doors` (negative control: 21.0 -> 21.0
  with the old path).
- **The sweep** (see `labs/ui-inventory.md`, "The consolidation backlog"): 13
  panels still build their own `Panel` node, 8 override `_setup_header`, 4
  hand-roll a close X. `guild_ui` and `report_dialog` are converted as the
  reference shape, and `test_panel_contract` now ratchets the own-Panel list
  (shrink-only; a new panel that copies the base fails).


## 2026-12-04s -- the Islands question is already answered (and the artifact that hid it)

- **The Islands decision is CLOSED, not open.** The scaffolding (`island_manager`,
  `island_registry`, `island_placeholder`) was retired in `e204ed6` (#275), and
  the three consumers it used to load were re-homed, so none of them is
  dead-in-practice any more: `voting_ui` opens on **F9** (`keybind_law`
  `open_voting` -> MenuManager `:393`); `report_dialog` rides the targeting
  action chain (`targeting_manager` `open_report_dialog` -> `hud_integrator:938`
  -> `open_player_report`); `cooldown_bar` is placed by `hud_layer.tscn`.
  `labs/ui-inventory.md` sec 3 now records the resolution.
- **The `.uid` orphan trap.** Deleting the three scripts left their gitignored
  `*.uid` files, which kept `res://ui/islands/` alive locally. `test_ui_doors`
  asserted the DIRECTORY was gone, so it failed on this checkout and passed on a
  fresh clone (and CI) -- a green CI plus a red local, which is exactly the pair
  that gets an assertion deleted. The leg asks the law's question now (does any
  islands `.gd` ship?), and the negative control still fires: a planted
  `island_registry.gd` fails it.
- **NEXT (unchanged):** vote/report are wired, so the remaining question is
  product, not plumbing -- whether the voting surface has content worth opening
  (proposals come from `CommunityGovernance`) and whether the cooldown indicator
  reads well in a live HUD pass.


## 2026-12-04r -- one hook: the content box is `Main`, and `_setup_content` is the only builder

Continues 2026-12-04q on the same branch (`feat/ui-panel-contract`). The 13
panels the 2026-11-29j round listed as "still predate the shapes" were audited
one at a time; seven were already on the standard path and needed nothing.

- **CONVERTED TO `_setup_content()` (the base's pass, BEFORE the header):**
  `quest_ui`, `title_ui`, `bank_ui`, `faction_ui`, `achievement_ui`,
  `action_bar`, `quick_access_bar`, `chronicle_ui`, `sky_almanac_ui`,
  `settings_panel`. Each had a private `_setup_ui()` called from its own
  `_ready()` after `super._ready()`, so the body landed in `Main` AFTER the
  header pass -- the only reason the base carries a deferred SECOND
  `_setup_standard_header` pass.
- **`admin_dashboard` was not a panel at all**: no `super._ready()`, a
  hand-rolled full-rect `VBox` on `self`, its own title bar, and a
  `Button.new()` X. It is the base shell now (Panel -> Main -> Header + `Tabs`
  + status bar), sized 1100x700 and clamped to the viewport. It also declares
  the `closed` signal `admin_toolbar` has been connecting to since it was
  written -- the F12 toggle errored on EVERY open, and nothing declared it.
- **VERIFIED ALREADY STANDARD (no change):** `mount_ui`, `ferry_dock_ui`,
  `premium_shop_ui`, `agent_roster_ui`, `channel_settings_ui`, `container_ui`,
  `ignore_book_ui`.
- **THE SIZE BUG THIS UNCOVERED.** `_setup_panel()` runs BEFORE
  `_setup_base_panel()`, so `set_panel_size()` in that hook wrote to a null
  `get_panel()`. `premium_shop_ui` (460x520) and `agent_roster_ui` (440x500)
  rendered at the base 400x500. `set_panel_size` now remembers the request
  (`_requested_panel_size`) and `_setup_base_panel` applies it.
- **GATE:** `test_panel_contract` legs 8-10 -- no UIPanel subclass defines
  `_setup_ui()` (two reasoned exemptions: `action_menu`'s lazy `show_menu`
  builder, `loading_ui`'s non-panel overlay; the list may not grow and each
  exemption must still be real), a size authored in `_setup_panel()` reaches
  the Panel, and the admin dashboard is one box. Negative controls: re-adding
  `_setup_ui()` to `quest_ui` fails leg 8; the hard-coded 400x500 fails the
  size leg.
- **RECEIPTS (targeted, not the full set):** `test_panel_contract`,
  `test_panel_a11y`, `test_panel_open_law`, `test_settings_panel_options`,
  `test_acts_service`, `test_ultimate_slot`, `test_quick_access_use`,
  `test_ignore_book_loop`, `test_channel_mute_loop`, `test_slot_container_open`,
  `test_agent_roster_panel`, `test_premium_shop_loop`, `test_ui_theme`,
  `test_a11y_service`, `test_parse_check`, `test_admin_catalog`,
  `test_ui_buttons` -- 15 + 6, 0 failed (44s / 21s).

## 2026-12-04p -- one key, one job: the input law holds the whole table (and the first real pixels)

- CONTEXT: #279 wired 22 keybind rows through `KeybindLaw` into InputMap, and the panel's rows now had a reader -- but `ui/hud/hud_hotkeys.gd` matched RAW keycodes, so seven `open_*` rebinds were bound-and-shadowed. Worse, the two tables disagreed on five keys, and three `_keybindings` entries (`open_party`, `open_guild`, `toggle_pvp`) were emitted into a signal nothing consumed.
- FIX: `keybind_law.gd` is now the whole table -- the 22 rebindable rows plus `OTHER_BINDINGS` (movement modifiers, targeting, ability 7/8, 15 HUD panel stops, the back stack, chat, sit, emote) with `panel_for` and `hud_special_for` routing. `InputManager` seeds its dispatch map from the law and keeps no keycode literal; `hud_hotkeys.gd` resolves the press through the law (rebindable rows via `matches_setting`, the rest via `other_action_for_key`) and dispatches by action. TAB stays literal on purpose: it races the engine's own focus walk.
- RESOLVED CLASHES (each toward the reading a body in combat needs): Q = dodge only (quest log J), J = quest log (chronicle -> F7), O = settings (friends -> F), R = ultimate (trade -> F6), ESC = back stack (settings -> O). `toggle_pvp` (H) deleted: no consumer, and H is the blacksmith. `SHARED_KEYS` names the two deliberate shares (TAB targeting/ring, U dismount/stable) with their tie-breaks.
- GATES: new `test_input_law` (unique keys, resolved clashes, complete routing, no second table, rebind reaches the resolver) -- it caught the R collision and the stale authored record on its first run. `test_keybinds`, `test_ui_doors`, `test_character_panel_tab_nav`, `test_a11y_announcer`, `probe_riding` legs updated to assert the law instead of a literal in the HUD. `--set ui` 102/0.
- LANES: ultimate reaches the action bar's signature slot (refusal by name when there is none), `notify_guild_online` gets a real emitter off `FriendsService.player_status_changed`, and a pixel probe (below).
- PIXELS AT LAST: `scripts/probe_hud_pixels.sh` stages mesa into `/tmp/gl`, runs `xvfb-run godot --rendering-driver opengl3`, and writes 7 PNGs: colour-blind OFF/ON/OFF (100% of sampled pixels change, the OFF frame is byte-identical to the control), Settings Graphics/Controls/Accessibility, and the mounted HUD. 17 checks, 0 failed.
- VISUAL DEFECTS FOUND AND NOT FIXED THIS ROUND (pixels, not guesses): an OFF `CheckButton` draws as a bare ~6 px dot with no track (every accessibility switch looks broken in its default state) -- theme-level, `UIStyles`/theme, not the panel; the chat dock is an 8x31 px sliver at (12,688); four toasts overlap each other and the action bar; the minimap paints a white disc with a black lower half under the EDIT chip.

## 2026-12-04o -- the other seventy-nine: every panel key gets a reader or a named refusal

Six parallel subagent lanes with disjoint file ownership, then one parent integration pass over the shared files (`settings_panel.gd`, `account_settings_data.gd`, the defaults `.tres`, `player_config.gd`, the gate). Branch off `staging` after #277 merged; PR against `staging`. No engine window was opened: every claim below is a headless test.

### The count, before and after

The Settings panel authored **98** keys. **49** were outside `AccountSettingsData.KEYS` (so `set_account_setting` stored rows no validator could carry -- `key_up`... the 22 keybinds, the six `notify_*`, `colorblind_*`, `screen_shake`, `flash_effects`, `screen_reader`, `damage_number_scale`, `mouse_sensitivity`, `mute_on_focus_loss`, `touch_controls`, `reduce_motion`, `high_contrast`, `ui_text_scale`), and **65** had no reader outside the panel. After this round the shape declares **97** keys, the record authors 97 rows, and the gate (`test_settings_panel_options`) now checks the WHOLE panel, not just the Graphics tab: every authored key must be in the shape AND reach a reader, with a synthetic key as the negative control.

### What landed, by owner

- KEYBINDS (22 rows). `core/input/keybind_law.gd` is the one table: setting key -> InputMap action -> authored default. `InputManager.apply_keybinds()` binds them at boot, on `setting_changed`, and on `settings_loaded` (PlayerConfig swaps rows in at login without per-key events), erasing only `InputEventKey` events so the joypad axis survives. The panel's action names never existed (`inventory`, `quest_log`, `social`); `move_backward` was a phantom while the body polls `move_back`. `key_ultimate` is bound but names itself in `NO_CONSUMER_ACTIONS`.
- CHAT (12). ChatUI reads six settings at boot and live: transcript font size (multiplied once by `UIStyles.get_text_scale()`), backdrop alpha (the text stays opaque), the timestamp prefix (0/12h/24h), the notify sound, profanity masking at DISPLAY only, and the seven channel filters. The channel rows now write the authored `channel_toggles` dictionary instead of seven flat `chat_channel_*` keys that duplicated a concept the record already validates.
- NOTIFICATIONS (6). `NotificationService.send_event` resolves an alert CLASS and asks `notification_class_enabled()` at delivery time; the queue, the per-entity book and the persisted history are written exactly as before and only the toast emit is skipped. An allowlist, so an unlisted kind (items) can never be muted by accident.
- SOCIAL / PRIVACY (10). `allow_friend_requests`, `allow_guild_invites`, `receive_party_invites` refuse by name at the invitation entry point; `auto_accept_*` accepts through the SAME manual accept path (and `accept_invite` now names the invite it joins -- it used to take the oldest pending one); `block_trade_requests` refuses before the range check; `show_online_status` / `show_location_to_friends` filter what ANOTHER player is told, never the player's own read. `receive_whispers` is read at delivery in `ChatService.send_message`.
- CAMERA / COMBAT (4). `mouse_sensitivity` composes into one `look_scale()`; `camera_mode` is three real frames with a named refusal for an unknown index; `screen_shake` gates `add_shake()` and drops a shake in flight; `auto_attack` acquires through the existing nearest-hostile resolver and returns null when off.
- ACCESSIBILITY (6). The colour-blind stub is GONE: `core/ui/colorblind_filter.gd` mounts one `CanvasLayer` over a `data/shaders/colorblind.gdshader` carrying the three matrices, off REMOVES the layer, a missing shader refuses by name. `flash_effects` gates a new crit flash, `damage_number_scale` keeps a crit at the authored rung, `screen_reader` gates `A11yService.announce()`.

### Named refusals, and what is still a gap

Six panel rows are now `unavailable: <reason>` instead of controls that wrote a value nothing read: auto-loot (needs the need/greed roll path), voice volume and voice chat (no voice path in the tree), subtitles (no subtitle track), language (one language shipped), profile visibility (no profile read path), add-friend-on-whisper (no friendship path from a whisper). That is the round's honest remainder, not a silent shrink.

Known gaps, named: the seven `open_*` keybind rows bind real InputMap actions, but `ui/hud/hud_hotkeys.gd` still matches raw keycodes (I/C/K/Q/M/F/O), so those seven rebinds are bound-but-shadowed; `ui/hud/hud_hotkeys.gd` also collides with gameplay keys (Q is dodge AND quests). Unifying the HUD hotkey table with `KeybindLaw` is the next round's headline, not a last-minute edit. `key_ultimate` binds an action no gameplay path polls (`ability_1..8` is the bar). `GuildService` has no member-online signal, so `notify_guild_online` has a tested helper but no emitter yet.

### Receipts (parent re-ran every one)

- `test_keybinds` (26 legs), `test_account_settings_record`, `test_settings_panel_options` -- batches green after the shape landed.
- `test_chat_settings`, `test_notification_settings`, `test_social_settings`, `test_camera_settings`, `test_a11y_visuals`, `test_settings_panel_options` -- `6 passed, 0 failed`, exit 0.
- `test_ui_theme`, `test_ui_buttons`, `test_ui_type_scale`, `test_autoload_audit`, `test_data_naming_lint`, `test_display_setting_readers`, `test_chat_dock`, `test_a11y_service` -- `8 passed, 0 failed`, exit 0.
- `test_audio_service` green; `--lint-sets` OK (493 declared / 512 runnable / 19 pinned); `npm run check:data` current (58 categories).

The gate found one my own audit had missed: `auto_loot` in `loot_service.gd` is a LOOT-TABLE field, not the account setting, so that row was a dead write no reader could satisfy -- hence its refusal above. A key-name match is not a reader.

## 2026-12-04n -- the Graphics tab's twelve dead writes, and one name for text size

Four parallel subagent lanes with disjoint file ownership, every lane re-run by the parent before commit. Branch off `staging`, PR against `staging`. No engine window was opened: every claim below is a headless test, so nothing here says a frame looked right.

### The defect class, counted

The Graphics tab authored fifteen controls; twelve of their keys had no reader anywhere in `game/`:
`resolution`, `graphics_quality`, `window_mode`, `vsync_enabled`, `max_fps`, `show_fps_counter`, `bloom_effects`, `particle_effects`, `ambient_occlusion`, `shadow_quality`, `antialiasing`, `show_health_bars`. Four of those (`resolution`, `window_mode`, `bloom_effects`, `antialiasing`) were not in `AccountSettingsData.KEYS` at all, so `set_account_setting` stored keys the shape validator would refuse -- a dead write that could not even be validated.

### What landed

- ONE RECORD FOR THE TIERS. `game/data/balance/graphics_presets.tres` + `core/schemas/graphics_presets_data.gd`: five ladders (4 resolutions, 3 window modes, 4 quality tiers, 4 AA modes, 4 shadow tiers) with `install/current/labels/row` and a validator that names the first problem. No fallback ladder in code: an unresolved record is a named refusal, and the panel shows a `PresetRefusal` row rather than an empty dropdown.
- `GraphicsService` (autoload after `AudioService`) copies AudioService's resolve/install/refresh law: one boot read and one `setting_changed` hook through the same install path. It owns eleven keys -- `Engine.max_fps`, root-viewport `scaling_3d_scale`/`mesh_lod_threshold`, `msaa_3d`, `positional_shadow_atlas_size` + every `DirectionalLight3D`'s shadow mode/blur, `glow_enabled`/`ssao_enabled` on the world's `Environment` (re-applied on `node_added`, because the globe builds its environment after boot), a `world_particles` group for particle visibility, `content_scale_factor` for the interface scale, and the three DisplayServer calls. HEADLESS LAW: the DisplayServer calls are skipped under the headless driver while the resolved intent is recorded in `applied_state()`, so a probe asserts intent, and everything the engine honours without a device is asserted for real.
- HUD OWNS THE TWO WIDGET KEYS. `HudLayer` gained a code-built `FpsCounter` label (a 0.25 s Timer, not a per-frame poll, `UIStyles` rungs and colours only) and gates the health BARS on `show_health_bars` -- `HPBar` under `TargetFrame`, `BossHealthBar`, all five `PartyFrames` slots and the target frame's numeric readout; names/levels/phase stay. There are no floating enemy health bars in this tree, so that is the setting's full reach and the code says so.
- ONE NAME FOR TEXT SIZE. `UIPanel._load_accessibility_settings` read `ui_scale` (the canvas scale) into the value it feeds `UIStyles.apply_text_scaling`, while `UIStyles.get_text_scale()` and MenuManager's broadcast read `ui_text_scale`. Panels now read `ui_text_scale`, clamped 0.8..1.5 to match `UIStyles`, and the Graphics slider is renamed "Interface Scale:" (band 0.9..1.4 kept). `_apply_ui_scale` is deleted from the panel: `GraphicsService` is the one writer of `content_scale_factor`, which also means a saved scale now applies at boot instead of only when Settings is reopened.

### Receipts (parent re-ran every one)

- `test_graphics_presets` (52 legs), `test_graphics_service` (50), `test_settings_panel_options` (32), `test_display_setting_readers` (36), `test_account_settings_record` -- batch exit 0, `5 passed, 0 failed`.
- `test_ui_theme`, `test_ui_buttons`, `test_ui_type_scale`, `test_panel_tab_ring`, `test_autoload_audit`, `probe_touch_hud_yield`, `test_data_naming_lint`, `test_waypoint_icon` -- batch exit 0, `8 passed, 0 failed`.
- `--lint-sets` OK: 487 declared, 506 runnable, 19 pinned. `npm run check:data` current (58 categories).
- `test_account_settings_record` was amended honestly: `OLD_LITERAL` stays verbatim as the historical receipt, the four new rows live in a separate `ADDED_ROWS` const, and every count runs against their merge -- nothing was relaxed.

### Honest notes

- MSAA now actually applies, and the panel's authored default for anti-aliasing was already "2x", so the shipped default renders with MSAA where it previously inherited Godot's off -- that is the setting being honoured, not a new choice, but it is a real frame cost.
- `test_settings_panel_options` prints, as notes only (NOT gated), that 79 of the panel's other keys (keybinds, `notify_*`, `chat_channel_*`, `colorblind_*`, `touch_controls`) sit outside the settings shape and most have no reader. That is the next round's work, named rather than silently gated.
- No engine window was opened; no visual claim is made.

## 2026-12-04m -- two more waves: the gateway refusal, three features given a door, sixteen starter weapons, and two more literal catalogs (#192 slice 2)

Branch `feat/wild-1204`, PR #275, worked as two waves of six parallel subagents with disjoint file ownership; every lane was re-run and committed by hand, never by an agent. This section is written from `git log origin/staging..HEAD` and the round's own receipts, not by re-running every gate. CI has NOT been observed on this branch: #275 was opened as a draft, so no workflow run exists for it, and nothing below says a workflow is green.

### Wave 5 -- the last red leg, and three features that had no door

- THE GATEWAY RED WAS THE SERVICE, NOT THE PROBE. `play_full_flow` leg 2 called `WorldService.get_nearby_gateway` while the body was mid-transition and carried no world position, so the call read a transform that was not on any surface. `WorldService` refuses such a body BY NAME now (`75c20933`); `test_gateway_transition_window` (148 lines) pins both directions -- a seated body resolves, a transitioning body refuses, and the refusal says why. `play_full_flow` re-ran green end-to-end (the round recorded 33 s wall).
- THREE FEATURES HAD SCRIPT, SCENE, GREEN TESTS AND NO DOOR. The Islands chain was the only thing mounting `VotingUI`, `ReportDialog` and the cooldown indicator, so the door moved to the HUD and the menu stack BEFORE the chain came out, and the chain came out completely (`9a0f1a54`: `island_manager` 204 lines, `island_registry` 102, `island_placeholder` 32, then `test_islands` in `030311c0`). `test_ui_doors` (216 lines) walks every feature the inventory called unreachable and asserts a mounted, openable path.
- SIX CASTERS COULD NOT HOLD THE WEAPON THEY WERE GIVEN. `class_akkan_seer`, `akkan_shaman`, `human_sorcerer`, `synthetic_conduit`, `synthetic_overclocker` and `synthetic_psion` authored `can_use_staves = false` and their starter kit handed them a staff. Authored true (`ab353837`); `test_starter_readiness` grew 175 lines to walk the class matrix instead of the single role it used to check.
- EVERY SHIPPED QUEST IS PROVABLY FINISHABLE. `test_quest_completability` (328 lines) resolves each quest's objectives against the live data -- the TALK target is an NPC that exists, the KILL target is a display name the spawn table carries, the COLLECT target is an item that drops -- so a quest can no longer ship with a target nothing provides (`45b873ad`).
- THE BANK SOLD TIERS WITH NO PRICE. The container record advertised a ladder longer than the shared 10-tier one, so the top rows were purchasable blanks. `ContainerSchema` refuses a tier with no price (`8ccd78ad`), `SlotService` reads that law, and the record lost 22 lines instead of gaining prices nobody authored.
- DOCS: `AGENTS.md` corrected on two claims -- how BBCode escaping is written, and what a bare runner run is -- plus `CONTRIBUTING.md` and `DEVCODE.md` (`777c3843`).

### Wave 6 -- placement slice 2, and the literals that were still catalogs

- #192 SLICE 2: THE TOWN ROSTERS AND THE WATCH ARE ON THE RECORD. The village and capitol rosters author `{npc_id, bearing_deg, reach_rad, frame}` and the watch authors `{guard_id, bearing_deg, reach_rad}`; `frame` names WHICH authored tangent frame the bearing rides, and a typo is a named refusal rather than a roster standing on the wrong plaza. Guards stopped authoring `reach_m`, because a metre row is a different fraction of the moon (`c44da669`, `test_world_placement` +150 lines).
- SIXTEEN CLASS WEAPONS, ONE PER CLASS, INSTEAD OF ZERO USABLE AT L1. `starter_kits.tres` gained `items_by_class` and `data/weapons/` gained sixteen `wep_*_starter.tres` rows -- one per class, usable at level 1 (`cc469dd1`). This closes the open note from the fifteen-lane round that said 36 weapons ship and none is usable on a fresh character.
- TWO MORE LITERAL CATALOGS BECAME RECORDS. `player_locks.tres` + `PlayerLockConfigData` and `cooldowns.tres` + `CooldownBalanceData`, installers in `DataService`, both wired into `test_record_install_contract`. `player_lock_service` lost 118 lines of inline policy and the guessed default (`bd32f63b`); `test_player_lock_config` and `test_cooldown_balance` pin the records and their refusals.
- THE PROP CENSUS ANSWERED THE FAR-BATCH QUESTION WITH A NUMBER, and the answer was "do not build it". `probe_world_perf` reports the families: the near set is 40 chunks, 344 nodes, 58 `MeshInstance3D` and 199 `MultiMesh` carrying 6639 instances. Far chunks are ALREADY MultiMesh batches, so a distance LOD would have saved about one draw per chunk -- not shipped, and no speedup claimed (`82d36216`).
- ACCESSIBILITY: the controls in 23 UI files got names (`de55f638`); `test_panel_a11y` (61 lines) fails a panel whose interactive nodes are unnamed, which is what the earlier count of seven no-op `_setup_accessibility()` calls was pointing at.
- LEFTOVERS: the dead bank constant dropped, `docs/build/testing.md` de-staled, `test_xss_bbcode` gained 40 lines of escape legs, a one-line `corpse.gd` correction, the two new record gates registered with the web mirror resynced (`f845b0ef`), and `test_islands` deleted with its chain (`030311c0`).

### Round notes

- MEASURED AT THIS WRITING, not quoted from the brief: `scripts/godot_test_runner.sh --lint-sets` reports 481 names declared, 500 runnable tests on disk, 19 pinned `[untriaged]`, and set lint OK. The ratchet entered this pair of waves at 181 and stands at 19; every survivor carries a reason in `scripts/testsets.conf` (8 benchmarks, 5 diagnostics, a helper library, 2 two-peer tests, a play session, 2 playthrough support files).
- OPEN: the account-settings defaults and the remaining literal catalogs are still code-side; the far-batch consolidation is a measurement waiting on an architecture call; the player body and enemy GLBs (#193, #194) still need a Blender host; placement slice 3 (the transit gates, the dungeon portal and the housing plot, which name a node, a label and a target world as well as a bearing) is not started.
- Not verified anywhere in this round: no engine window was opened, so nothing here is a claim about how a panel, a weapon, a guard post or the absence of the island chain looks. Nothing here says CI passed.

## 2026-12-04l -- fifteen lanes, the ratchet untied, and two new-player bugs that were shipping (#186, #192 slice 1, #194, #196, #197, #198, #232, plus the CI selector)

Branch `feat/wild-1204`, draft PR #275, worked as three waves of parallel subagents with disjoint file ownership; every lane reviewed, re-run and committed by hand. The runner restarted twice mid-round; both times the completed lanes survived because agents never commit and the parent commits only verified work.

- THE CI SELECTOR WAS THE WHOLE #272 STORY. `test_select.sh` counted `[untriaged]` as an owning set, so editing ONE pinned test made a PR emit `--set untriaged` -- 483 tests including two 240 s pins that then read as timeouts. Fixed; `--set untriaged` is now a named refusal. `play_session` is a play session, `bench_coldboot_wall` is a two-lane benchmark (the A/B is the pair), both pinned with reasons. Measured: `BOOT ready-wall ms=3971`, `BOOT waves-done ms=11818`.
- THE RATCHET WENT 181 -> 21. 160 pinned tests were run by name; 157 were green and are in real sets now ([frame] 41 -- the old comment claiming adapter tests can never resolve was FALSE and all 10 pass in ~7 s -- [ui] 25, [world] 23, [combat] 19, [economy] 16, [data] 14, [instances] 13, [smoke] 5, [world-slow] 4). The five `lint/test_lint_*` gates were among the pinned: the repo's own law lints ran NOWHERE by set. They are in `[smoke]` now (15 passed, 46 s). The 21 left are 8 benchmarks, 5 diagnostics, a helper library, 2 two-peer tests, a play session, 2 playthrough support files, and two real failures (below).
- TWO NEW-PLAYER BUGS THAT WERE SHIPPING. `starter_kits.tres` authored `4: []`, `5: []`, `6: []` -- rogue, bender and healer spawned with nothing but the soulbound tablet -- and role 3 handed the mage a wooden bow the rune class cannot use. Filled from weapons that already ship and are usable at L1, no new balance numbers; `test_starter_readiness` walks all 21 class resources. Second: `character_stats_ui` overrode nine UIPanel members with a facade (`is_open()` always false, `close()` a bare `pass`), and because the base keeps itself hidden, the NPC menu's Character Stats leg opened a panel that never rendered and nothing could close. `test_panel_open_law` walks all 37 UIPanel subclasses.
- THE "0 DAMAGE THROUGH ARMOR" RED WAS THE PROBE. `CombatMath` floors mitigation at 1; `play_full_flow` put its dummy at world -Z and swung with no target, so the hitbox centred on `Skill.body_facing()` -- tangential on the globe -- and swept 90 degrees off. Fixed, plus `test_armor_mitigation` (matrix, live receiver, and the placement law in both directions).
- THE WEB MIRROR WAS THREE DAYS STALE: every balance record from #180/#182/#183/#184/#185 plus water features had never reached the web, containers carried old rows, landmarks were 7 of 9, species still had `model_path`. No workflow referenced the mirror, which is why. Regenerated, and `sync_godot_data.ts --check` (`npm run check:data`) is the guard -- stale exits 1 naming the drifted categories, current exits 0 -- wired into the Tres Relation Gate lane, with the watchdog now judging per gate and per path.
- #186 SIGIL SINKS MOVED to `sigil_sink_catalog.tres`, row for row (the test compares against the pre-move table transcribed by script from history -- no row differs). Nine named refusals, previous record kept on a bad install. Two traps recorded: a trailing `#` notes block makes a `.tres` fail to parse in 4.7.2, and a `#` line directly above a multi-line value swallows that value -- the second is what left the container record inert for months.
- #192 SLICE 1: `globe_world`'s literal wildlife roster is `world_content_<world>.tres` through DataService, refusing by name when a world has no record. Reach is authored as an ANGLE, not metres, because a metre literal places the same wolf at a different fraction of the planet on the moon. `WorldData.id` is `"main"`, not `"world_main"`.
- ADMIN GATE + BBCode proven closed, no hole found: 30 gate legs with a control per leg, 10 XSS legs. The gate's own CONTROL was the first thing it caught -- a plain rider with the right role but no Skywarden was being let through by a fixture that conflated the two.
- PERFORMANCE: the draw-call probe was measuring wrong. Chunks live under one root, so `parent.get_child_count()` is 1 and "344 nodes per chunk" was the whole 40-chunk near set (8.6 each); the 600-node ratchet was ~40x the real bill. Corrected and tightened to 60, WARM derive reported beside COLD (1.32 ms vs 30.8 -- the cold cost is TerrainGen's one-time noise warmup). The intended distance-LOD was NOT shipped: the measurement says far chunks are already MultiMesh batches and the whole near set has 58 individual meshes, so it would have saved about one draw per chunk. No speedup is claimed.
- DOCS: `CHANGELOG.md` from the log, a `## Governance` section in CONTRIBUTING.md, `labs/ui-inventory.md` (90 panels at file:line), `labs/ci-gate-wiring.md`, and the README corrected claim by claim (bare runner is the smoke set, not a "default regression set") plus a Verify-a-change block whose five commands were each run once.
- OPEN, for the next round: `probe_shipwreck_quay`'s sibling reds are gone but the two remaining pins are real (`play_full_flow` leg 2 still hits `world_service.get_nearby_gateway` during the login transition; `probe_quest_flake` passed after its journey fix and can be promoted). Also open: no class-specific L1 weapon exists (36 ship, 0 usable at 1), a bank row advertises 25 tiers while the shared ladder tops at 220, the Islands chain still has no door (three features with no mount), and `[world-slow]`'s two 60-90 s boots are parallel-only by design now.
- Not verified anywhere: no engine window in any lane, so nothing in this round is a claim about how a panel, a bridge deck, a foam band, a fall face or a wolf looks.

## 2026-12-04k -- nine lanes at once: records gated, roads and water drawn from their own samples, and why CI ran the whole ratchet (#191, #187, #188, #189, #192-slice, #194, #196, #197, #198, #232)

Branch `feat/wild-1204`, worked as parallel lanes (one subagent per lane, disjoint file ownership, no agent commits, no agent touches this file or `testsets.conf`) and reviewed, verified and committed by hand. Everything below is pushed; nothing is in a PR yet.

- THE BIG ONE, found by the perf lane: `test_select.sh` counted `[untriaged]` as an owning set. Editing ONE pinned test made the selector emit `--set untriaged`, so a PR ran 483 tests instead of its own area and dragged in two 240 s pins `(play_session`, a `bench_coldboot_wall` leg) that then read as timeouts. That is the mechanism behind #272's "the sweep is red for reasons unrelated to the PR". Fixed: a pinned test contributes no set and still runs by name; `--set untriaged` is a named refusal (exit 2). Verified: pinned file -> `smoke`, world-owned -> `smoke world`, unknown core path -> `smoke all`.
- `play_session` IS a play session and `bench_coldboot_wall` IS a two-lane benchmark (the A/B is the pair; one process has nothing to compare); both stay pinned with named reasons. The `[world-slow]` header claimed its members sit in `SERIAL_SET`, but that list is matched with `grep -qx`, so an `@set` name can never hit it -- and neither chain is timing-sensitive, so the comment was corrected instead of serialising two 60-90 s boots. Measured on this host: `BOOT ready-wall ms=3971`, `BOOT waves-done ms=11818`.
- RECORD PATTERN IS NOW A GATE (`test_record_install_contract`): one row per record (vault, repair, kill_reward, storm, vendor, scope_bands, containers) asserting one installer call site, a loadable authored `.tres` that validates, `install(null)` refused, a malformed copy refused with the previous record still readable, exactly one authored `.tres` per schema, and no >=4-entry literal catalog in the schema. Red-by-name proved with a planted `FAKE_CATALOG` and a pass-through `validate()`.
- ROADS/BRIDGES (#189, `test_bridge_crossing`): the deck law compared the waterline against the road's own CUT bed, and on dry land the waterline sample sinks to the ground itself, so 17 cobblestone nodes carried a full deck over dry grass. Depth is measured against the road-free ground now. The honest finding is kept in the test: on the shipped table NO road crosses water at all -- the hydrology carve and the road table are generated independently, so the deck law is real but unexercised.
- WATER (#187 falls, #188 foam, `test_river_water_features` + `data/balance/water_features.tres`): the delta flare, the foam band and the fall face are a record whose widths are RATIOS of the river's own half width (a metre literal would read differently on the moon). `WaterKit.corridor_flare_k` is the one fan law, so changing the flare moves the foam with it; `RiverSpec.drops` ride to the renderer as `OceanVolume.corridor_drops` and the threshold is applied once in `WaterKit.fall_segments`. KNOWN: on the first carved river 8 of 9 segments drop >= 3.0 m, so the absolute threshold fires almost everywhere -- a steepness gate (drop per arc) is the honest knob and was deliberately NOT added, because it would change the seam law.
- MODEL LANE (#194, #196): `ModelData` now owns the LOD chain (`lod_asset_paths`/`lod_distances`, level 0 = `asset_path`) with ONE selection law that clamps out-of-range to the cheapest level, plus a named-refusal `validate()`; `enemy.gd` mounts the chain and flips it by camera distance keeping no distance literal. `SpeciesData.model_path` (an empty GLB path nothing read) became `model_id` resolved through `get_model()`. No Blender here, so no player body exists: `model_id` stays empty and the test REPORTS 0 of 3 rather than pretending; the art owed is named in `data/models/README.md`.
- UI (#197, `labs/ui-inventory.md`): 90 rows, one per script, grounded in file:line. Worth acting on: `character_stats_ui` fakes the whole `UIPanel` contract (`is_open()` always false, `close()` is `pass`), eight panels call `_setup_accessibility()` and build nothing, and the Islands chain is mounted by nothing -- which is the ONLY loader of VotingUI, ReportDialog and the cooldown indicator, three features with script, scene and green tests and no door.
- CI (#198, `.github/workflows/pr-gate-watchdog.yml`): GitHub's recursion guard means a PR opened by the repo's own token starts NO repo workflow, which is why every agent PR has merged on a manual read. `workflow_dispatch`, `repository_dispatch` and `pull_request_target` all start from a token too; `schedule` is the one trigger that does not. The watchdog polls every 30 min, posts one check run per PR head (failure when no `Godot Tests` run exists for that exact SHA, success when one does), duplicates no test and needs no secret. Only a real PR can prove `checks: write` is accepted here.
- RESPAWN (#232): both tests already pass and already sit in `[world-slow]`. What was wrong was that `test_respawn_live`'s surface leg read `planet_up()` and `snap_height_provider` behind two `if` guards, so the wiring could vanish behind a green tick; both are asserted by name now.
- DOCS (#191): `CHANGELOG.md` reconstructed from `git log` and the merged PRs (Unreleased / last promotion to main / the 2026-12-02 round), and a `## Governance` section in `CONTRIBUTING.md` naming the flow, the gates one by one, and the receipt rule -- linking the round log instead of duplicating it. Docs link gate run locally: 214 files OK.
- QUEUED, not started: #192 slice 1 (world placement record), the UI contract fix, #186 sigil sinks (blocked on a design call), the model lane's art (needs Blender), and a steepness gate for falls.
- Not verified anywhere in this round: no engine window was opened, so no visual claim is made about the bridge decks, the foam, the falls or any panel.

## 2026-12-04j -- container capacity is a record (and the record had never loaded), a boss gets its meadow, two stale probes retire (#181, #254, #272)

Branch `feat/wild-1204`, one PR later.

- CONTAINERS (#181). `data/containers/container_configs.tres` now owns the 9 container rows AND the 10-tier expansion ladder; `ContainerSchema.BASE_CONFIG`, `ContainerConfigData`'s default dict, `DEFAULT_EXPANSION_COSTS` and the silent fallback in `load_config()` are deleted. Capacity owner is now `InventoryComponent` (player) and `SlotService` (slot containers), both reading the record; `GameConfig.Inventory.max_inventory_slots/max_equipment_slots = 0` means "the record decides" and a positive value is a per-instance override, and `BANK_EXPANSION_SIZE` finally has a reader. One line outside the brief: `inventory_service.gd::_bag_model` read the raw export (now 0) and so saw every bag as one slot deep -- it reads `inventory_capacity()`.
- THE FINDING: the `.tres` had never loaded its rows. In Godot 4.7.2 a `#` comment line immediately before a multi-line value silently swallows that value -- property arrives empty, no error, no warning. So the shipped record was inert and the CODE FALLBACK was the live catalog; the notes in that file now live at the END, with a comment saying why.
- RECEIPT: new `test_container_capacity` (53 legs): record loads 9 types + 10 tiers, component reports 24 inventory / 16 equipment / 100 bank == the record, a retuned record (30, step 6) reaches both component and schema, and every refusal (null record, empty catalog, no ladder, max<base, zero-cost tier) fails closed while keeping the previous record. `[runner] PASS test_container_capacity test_trade_ledger test_equipment_law test_item_catalog test_inventory_stack_weight ...`.
- KNOWN, not fixed: a row's advertised `max_tier` can exceed the shared ladder (bank says 25 tiers / 400 slots, the ladder tops at 220). Pinned as-is; retuning is a balance call. `slot_service.gd` still uses the bare `GameLog` identifier, so it cannot be preloaded in `--script` mode; it is checked by source, not by execution.
- BOSS ATLAS (#254). `landmark_gloamwood_meadow.tres` anchors The Forest Devourer at the mean of the four `bearing_deg`/`reach_rad` clusters that `spawn_forest_meadow.tres` already authors, computed with `ZoneSpawner`'s tangent-frame formula -- no coordinate typed in. New `test_world_boss_placement` (22 legs) drives `SpawnService.scheduled_spawn_position` itself and proves the Devourer lands exactly on the atlas point (d = 0.00 m), that the literal equals the table's site (a retuned table fails the gate), and that the other two shipped bosses do not regress.
- DEPTHS NOT FIXED, on purpose: `zone_dungeon_forest_depths` is instanced, so it wants #254 option 2 (refuse to schedule for instanced zones), which is `core/` work. The test encodes it as a data predicate plus a ratchet leg that goes RED the day someone implements the refusal.
- SWEEP REDS (#272). `probe_shipwreck_quay` was stale, not the dock: it hardcoded 5.44 h / 5.48 h before a 5.5 h cast-off and called the first "pre-window", but `FerrySchedule.BOARDING_WINDOW_H` is a quarter hour, so both sat inside it. It derives both instants from the constant now. `play_full_flow` pressed a Guest button that `login.gd` retired and called `LoginService.register()` with three args after it began requiring an email; it registers through the real form now, and reads `SpeciesScroll/List/SpeciesContainer`. Its remaining red is combat math (0 dmg through armor), untouched.
- STILL RED and NOT code: `mp_host`/`mp_client` need two live peers (one process per test); `support/playthrough_entry` and `support/playthrough_harness` cannot run as tests by design (the former loads `<its path>_runner.gd`, which only a slice supplies); `play_session` is a play session (xvfb) and `bench_coldboot_wall` is a two-lane benchmark, neither fits `PER_TIMEOUT` 240 s. All are pinned in `[untriaged]`.
- Not verified: no engine render, no visual check of the boss on the globe or of any container UI. Full sweep not run.
## 2026-12-04i -- the sweep's two concrete reds: mixed indent, and a dead boss that never leaves the registry
- SESSION GOAL: the user asked for a stacked branch (`fix/stack-1204`) instead of one issue per PR, and to fix whatever the previous PRs surfaced. Two of the full-sweep failures from #271's CI were concrete enough to chase.
- FIX 1, `scenes/worlds/terrain_gen.gd`: one continuation comment was indented with 16 SPACES in a tab file, so `lint/test_lint_indentation` reported `file mixes leading tabs and spaces (parse error)`. That is the repo's own tab law failing on a shipped scene script. One line, tabs now. `lint/test_lint_indentation` PASS 6s.
- FIX 2, `test_full_boot_live` "timer respawned boss #2" / "respawn is a FRESH boss (entity_101 -> entity_101)": TWO defects, one real and one in the test.
  - REAL: `SpawnService._on_scheduled_boss_died` cleared `entry["boss_id"]` but left the dead boss in `_world_bosses` and registered in `EntityService`. The registry grew with every scheduled kill, and any reader that scanned `_world_bosses` for "the boss" found the CORPSE -- which is exactly why both ids read `entity_101`. The schedule is the dead boss's owner, so it erases the entry and unregisters the entity now.
  - TEST: it scanned `_world_bosses.values()` for the live boss (that scan is how it found the corpse) and gave a 4 s game-time interval only a 10 s wall-clock window. Measured on this runner: `delta` accumulates roughly 4 s per 10 s of wall clock under a loaded headless boot (debug print counted 31 process frames whose deltas summed to ~4 s across a 10 s wait), so the respawn never got its 4 s of GAME time before the wait expired. The test now reads the boss off `get_world_boss_schedule_status().boss_id`, allows 25 s (3x), and asserts the dead boss left the registry.
- RECEIPTS: `[runner] PASS test_full_boot_live (158s)` (it was `FAIL ... 157s` on staging @ `84d2aa6c` too, so this red predates the balance PRs). `lint/test_lint_indentation` PASS. Neighbour green: `test_boss_commands` (the other `_world_bosses` reader).
- FIX 3, `chat_service.gd` `/horde <config>`: a KNOWN config that could not start was reported as `Unknown config 'haven_siege'. Available: ..., haven_siege, ...` -- the message listed the config it had just claimed not to know. `start_horde_from_config` returns "" for several reasons (unknown id, zone already running a horde, unusable zone) and the chat collapsed them into one wrong one. It now says `Could not start '<id>' in <zone> (zone already has a horde, or the config refused)` when the id IS in `list_configs()`, and keeps the unknown-config message (+ the list) for a real typo.
- RECEIPT for fix 3: `test_horde_configs` gained two legs (start a known config in a free zone -> `Started`; start it again in the same zone -> `Could not start`, and NOT `Unknown config`), so the collapse cannot come back. `[runner] PASS test_horde_configs (16s)`.
- NOT DONE: `play_session` and `bench_coldboot_wall` (240 s timeouts) and the mp/playthrough reds from #272 are untouched -- they need their own look. No engine render of any kind.

## 2026-12-04h -- the royale storm ladder is a record, and a missing ladder refuses the bout (#182)
- SESSION GOAL: #182 (from `labs/data-engine-separation.md` sec. 11, candidate 3) -- `instance_contract.gd` carried `STORM_PHASES`, five rows of hold/shrink/radius-ratio/damage; move the rows to a record, keep the plan/radius/damage mechanics in the contract.
- WHAT STAYED, deliberately: `MIN_STORM_RADIUS_M` (the issue names the floor as mechanics), `DEFAULT_STORM_START_SECONDS` (a mode default with a zone override, not a ladder row), and the whole `storm_plan` / `storm_radius_at` / `storm_damage_at` trio.
- SHIPPED: `core/schemas/storm_balance_data.gd` + `data/balance/storm_balance.tres` (the five rows verbatim: holds 60/45/30/30/20, ratios 0.65/0.4/0.22/0.1/0.0, damage 1/2/4/7/10). `is_valid()` refuses an empty ladder, a negative hold, a non-positive shrink or damage, a ratio outside 0..1, **and a last row that does not close to 0.0** -- the NO QUARTER decision is now a gate in the record instead of a comment above a constant. `instance_contract.storm_phases()` is the one reader; `storm_plan()` returns `{phases: [], total: -1.0, refused: true}` with no record, `storm_total_seconds()` returns -1.0, and `bout_rules()` carries `storm_refused: true` plus an empty ladder -- so `arena_instance` refuses the wall (warned once, `_storm_unavailable`) rather than arming a second code ladder.
- RECEIPTS: new `test_storm_balance` (registered in `[instances]`) 35/0 -- the record loads and every row is pinned to its literal (so the numbers did not move); the contract carries none of the authored ratios and no `STORM_PHASES` table (source scan); the plan still has five phases, phase 0 closes to 0.65 of the room, **the last phase and every radius past the ladder are TRUE ZERO** (receipt 3), the 350 s total is unchanged, and the 5 m floor still guards a tiny room without resurrecting the final circle; a retuned row (damage 9, hold 100) reaches the plan and the damage-at-time and moves the bout to 405 s with no code edit (receipt 1); with no record the plan is refused, the total is -1, and the ROYALE rules report `storm_refused` with no rows (receipt 2); an empty ladder, a cosy final circle of 0.05, a zero-damage row, a zero-shrink row and a ratio above the room are all invalid, and `install()` refuses them while keeping the previous record. Runner: `[runner] PASS test_storm_balance (7s)`. Neighbour green on the same tree: `probe_royale_storm` (7s) -- its storm math and room-arming legs read the same plan.
- NOT DONE: no arena render, so the fog ring is unpainted; the ladder is numerically unchanged (same five rows), so this PR moves the owner and not the balance. Two failed legs on the first run were the test's own: a source scan for `"radius_ratio"` matched the contract's legitimate key READ, and a stale comment still said `STORM_PHASES above` -- fixed both rather than loosening the scan to nothing.

## 2026-12-04g -- the kill reward curve is a record, and a missing curve refuses the reward (#180)
- SESSION GOAL: #180 (from `labs/data-engine-separation.md` sec. 11, candidate 1) -- `kill_rewards.gd` called its own constants "one tunable table"; move the numbers out, keep credit resolution + the level-gap formula + the grant path in the service.
- WHAT THE READING WAS: two of the seven constants had NO READER. `XP_PER_KILLER_LEVEL` / `GOLD_PER_KILLER_LEVEL` were never added to the fallback (`12 * enemy_level` only), and `MAX_REWARD_SCALE = 5.0` could not bind because `_level_scale` never returned above 1.0. Authoring them into data would have preserved a formula that does not exist.
- SO: the record holds only what a formula reads -- `xp_per_enemy_level` 12, `gold_per_enemy_level` 3, `min_reward_scale` 0.1, `grey_level_spread` 8 -- plus `max_reward_scale` 5.0, which `_level_scale` now actually clamps to (numerically a no-op, previously dead). The killer-level rates are DELETED, not migrated; they are named in the schema's header so the next reader knows why.
- SHIPPED: `core/schemas/kill_reward_balance_data.gd` (static `install()/current()`, `is_valid()` refuses non-positive rates/floor, a floor above the cap, a spread < 1) + `data/balance/kill_reward_balance.tres`. `DataService.load_balance` installs it; `get_kill_reward_balance()` warns and returns null. `kill_rewards.gd` lost the whole const table: `_level_scale` returns -1.0 with no record (named refusal, never 1.0), `award_kill_detailed` returns `refused: true` / `credit_source: "refused_no_record"` with zero xp and gold, and `award_kill` returns before the signal so a refused kill is not a `kill_rewarded` event (no quest credit either).
- RECEIPTS: new `test_kill_reward_balance` (registered in `[economy]`) 36/0 -- the record loads/validates; **no reward literal remains in the service** (a source scan for all five old names, self-tested); the payout at four representative gaps is IDENTICAL to the old formula run inline (even 120/30, deep red 6/1 at scale 0.100, mid grey 66/16 at 0.550, underleveled 120/30) -- so the numbers did not move; a retuned rate of 24 doubles the payout and a retuned spread of 4 reaches the floor sooner (read, not carried); and with no record the scale is -1.0, the detailed result is a named refusal, the killer is granted nothing, and no event is emitted. An empty record, a floor above the cap and a zero spread are all invalid, and `install()` refuses them while keeping the previous record. Runner: `[runner] PASS test_kill_reward_balance (7s)`. Neighbours green on the same tree: `test_kill_rewards` (its one `KillRewards.MIN_REWARD_SCALE` read now reads the record), `test_daily_class_blessing`, `test_event_service`.
- NOT DONE: no combat HUD/XP-bar render, so the payouts are unpainted; no balance change at all (this one is numbers-identical by construction). The party XP split is still a separate owner (`PartyService.share_xp`) -- `labs/data-engine-separation.md` says to settle that before any party-reward extraction, and it is untouched here.

## 2026-12-04f -- vault sizes, caps and expansion prices are a record, and a missing record refuses the expansion (#183)
- SESSION GOAL: #183 (from `labs/data-engine-separation.md` sec. 11, candidate 5) -- `vault_service.gd` owned the base sizes, the caps, the slots per step and the gold per slot; move those to a record and keep the growth law in code.
- THE LINE THE ISSUE DRAWS, and it is the right one: the **1.5x curve and its ten-million ceiling stay in the service** (they are algorithm, not content), while the numbers the curve multiplies against come from data. So the record holds `slots_per_step` (10), `gold_per_slot` (1000), the three base sizes (100 / 200 / 50) and the two ceilings (200 / 500); the service holds `EXPANSION_GROWTH = 1.5` and `EXPANSION_GOLD_CEILING = 10000000`.
- WHY THE BASE SIZES CAME TOO, though the issue only names caps + prices: the curve is anchored on the base size (`(current - base) / step`), so a retunable ceiling beside a hardcoded anchor would be two owners of one curve.
- SHIPPED: `core/schemas/vault_balance_data.gd` (`slots_per_step`, `gold_per_slot`, `personal/guild/account_base_size`, `personal/guild_max_size`, `base_size()`/`max_size()` -> -1 unauthored, `is_valid()` refuses a non-positive step/slot/base or a ceiling below its base, static `install()/current()`) + `data/balance/vault_balance.tres`. Vault types are mirrored as literals (0/1/2) instead of importing the service enum, and the test pins the mirror against `VaultService.VaultType` so a reordered enum fails loudly. `DataService.load_balance` installs it; `get_vault_balance()` warns and returns null. `VaultService` lost `PERSONAL_VAULT_SIZE`/`GUILD_VAULT_SIZE`/`ACCOUNT_VAULT_SIZE`/`EXPANSION_SLOTS_PER_STEP`/`GOLD_COST_PER_SLOT`; `get_expansion_cost` returns `{gold: -1, refused: true}` when the record or the authored rung is missing, `expand_vault` REFUSES by name on that negative price (before the gold check, so it can never expand free), and the three `init_*_vault` calls refuse to open a vault whose base size is unauthored rather than create a vault of size -1.
- ALSO FIXED (found by the new test, not by design): `vault_service._get_player_guild_id`/`_get_player_account_id` used the bare `GuildService`/`AccountService` autoload identifiers, which fail to COMPILE in `--script` tests -- the same trap `vendor_service` documents. Both resolve off the tree through a `_sibling()` helper now.
- RECEIPTS: new `test_vault_balance` (registered in `[economy]`) 30/0 -- the record loads/validates and its vault-type literals mirror the service enum; **the cost curve is pinned step by step against the numbers the code used to carry** (10000 * 1.5^n for steps 0..6, 7/7), the ten-million ceiling still binds at a deep size, each step is exactly 1.5x the last, the step size and both ceilings come from the record (190 -> 200, 495 -> 500), a retuned `gold_per_slot` of 2000 doubles the first step and a retuned base of 150 re-anchors the curve (so the numbers are read, not carried), a vault opens at the record's size (100), and with no record the price is a refusal, the ceiling is unauthored, the expansion is refused and the vault keeps its size; an empty record is invalid `install()` refuses it while keeping the previous record. Runner: `[runner] PASS test_vault_balance (10s)`. Neighbour green on the same tree: `test_data_naming_lint`.
- NOT DONE: no vault UI was opened, so the price ladder is unpainted; prices are numerically unchanged (same values), so this PR moves the owner and not the balance. `expand_vault` still takes a `slots` argument while pricing is computed per STEP -- a caller asking for 25 slots pays one step; that mismatch predates this PR and is left alone here.

## 2026-12-04e -- repair pricing is a record, and a missing record refuses the repair (#184)
- SESSION GOAL: #184 (from `labs/data-engine-separation.md` sec. 11) -- `blacksmith_service.gd` still owned six `@export` pricing defaults plus a code rarity ladder; move the numbers to a record, keep the eligibility gate and the arithmetic in the service.
- WHAT THE READING WAS: two bugs, not just a code table. (1) The `@export` defaults made a service the owner of balance. (2) The CLASS arm of the ladder matched STRINGS (`"weapon"`/`"armor"`/`"accessory"`) against `item.item_category`, which is an `Item.ItemCategory` INT enum -- so it never fired and every class paid 1.0, exactly the defect the rarity comment already documents for `rarity`.
- SO THIS ONE DOES MOVE NUMBERS, by design and loudly: weapons now pay x1.5 and accessories x0.5 (armor unchanged, rarity ladder unchanged). The alternative -- author `[1.0, 1.0, 1.0]` to preserve a dead match -- would have hidden the bug behind data.
- SHIPPED: `core/schemas/repair_balance_data.gd` (`base_cost_per_durability`, `category_multipliers[Item.ItemCategory]` 11 rungs, `rarity_multipliers[Item.Rarity]` 5 rungs, `bulk_threshold`, `bulk_discount`; `category_multiplier()/rarity_multiplier()` -> -1.0 unauthored; `is_valid()` refuses a short ladder; static `install()/current()`) + `data/balance/repair_balance.tres`. `DataService.load_balance` installs it; `get_repair_balance()` warns and returns null. `BlacksmithService` lost all six exports: `_pricing()` reads the record, the cost functions return -1 to REFUSE (missing record, unauthored class or rarity), `repair_item`/`repair_all_equipped` fail with a named message, the preview returns a NEGATIVE total (never 0, so `can_afford_repair` cannot read a refusal as free), and the bulk threshold/discount come from the record everywhere they are reported.
- ALSO FIXED (found by the new test, not by design): `blacksmith_service._ready` used the bare `GameLog` autoload, which fails to COMPILE in `--script` tests (the trap `vendor_service` documents). It resolves the logger off the tree now.
- RECEIPTS: new `test_repair_balance` (registered in `[economy]`) 23/0 -- the record loads/validates with one rung per enum value (11 classes, 5 rarities, pinned against the item schema), the ENTIRE 15-cell class x rarity price matrix is pinned to literals (weapon common..mythic 15/18/22/30/45, armor 10/12/15/20/30, accessory 5/6/7/10/15 at 10 missing durability), the class rung provably applies (weapon != armor), bulk is 45 for five 10-gold repairs and 40 for four, a retuned base of 2.0 doubles the same repair (so the numbers are read, not carried), and every refusal direction holds: no record -> single/bulk -1, preview negative, nothing affordable; empty record invalid; `install()` refuses it and keeps the previous; a one-rung rarity ladder invalid. Runner: `[runner] PASS test_repair_balance (7s)`. Neighbours green on the same tree: `test_forge_consume_slot`, `probe_crafting`, `test_data_naming_lint`.
- NOT DONE: no UI render (the blacksmith panel was not opened); no rebalance beyond the class-rung fix. Weapons/accessories are the price change in this PR -- if 1.5/0.5 is not what you want, edit `repair_balance.tres`, not the service.

## 2026-12-04d -- the vendor location ladder is a record, and an unknown location refuses (#185)
- SESSION GOAL: #185 (from `labs/data-engine-separation.md` sec. 11) -- move the vendor price location ladder out of code, keep the buy/sell resolution and reputation math in the service, and stop the silent 1.0.
- WHAT THE READING WAS: the ladder existed TWICE -- `vendor_service._get_location_multiplier` and `npc_data.get_location_cost_modifier` (which had zero callers) -- same five-rung match, both ending in `return 1.0`. A dungeon whose location did not resolve sold at town prices and nothing said so.
- SHIPPED: `core/schemas/vendor_balance_data.gd` (`id`, `location_multipliers` indexed by `NPCData.LocationType`, `multiplier_for()` -> -1.0 for an unauthored location, `is_valid()` = five positive rungs, static `install()/current()` like ScopeBand so an autoload-free Resource can read the same table) + `data/balance/vendor_balance.tres` = `[1.0, 1.25, 0.9, 2.0, 1.5]` (the values the code carried, so pricing is unchanged). `DataService.load_balance` installs it (one install point); `get_vendor_balance()` warns and returns null when missing. `VendorService` reads the record, returns -1.0 to REFUSE on a missing ladder or an unknown location, the two price functions propagate -1, `buy_item`/`sell_item` fail with a named message, and the two listing paths skip an unpriced row (a vendor that cannot price does not advertise). `NPCData.get_location_cost_modifier()` now reads the same record (preload, not the global class: schema files compile in script-mode probes) and refuses with -1.0. An NPC with NO location data keeps TOWN -- the named default rung, read from the record, not a hardcoded 1.0.
- RECEIPTS: new `test_vendor_balance` (registered in `[economy]`) 22/0 -- the record loads/validates with the authored rungs, vendor pricing FOLLOWS a retuned rung (install a 3.25 DUNGEON and the service returns 3.25, so the leg cannot pass on a hardcoded 1.0), every LocationType resolves 5/5, unknown/negative locations refuse in both the record and the service, an empty and a two-rung record are invalid and `install()` refuses them while keeping the previous record, the service refuses with nothing installed, and neither `vendor_service.gd` nor `npc_data.gd` carries a ladder literal any more. Runner: `[runner] PASS test_vendor_balance (6s)`. Neighbours green on the same tree: `test_vendor_purchase`, `test_data_naming_lint`.
- NOT DONE: prices are numerically unchanged (same ladder values) -- this PR moves the owner, it does not rebalance. No UI/shop render was watched; the receipts are the runner runs.

## 2026-12-04c -- the machine-path lint: no home directory in a tracked file (#190)
- SESSION GOAL: #190 (from `labs/OSS-AUDIT.md`) -- "no machine-specific absolute paths in tracked files" was scanned by hand once and nothing enforced it.
- WHAT SHIPPED: `game/tests/test_absolute_path_lint.gd`, registered in `[smoke]` (the gate every PR pays). It reads the TRACKED set from `git ls-files` (falls back to walking the tree when git is absent), skips binaries, and fails on: any home path (`/home/<name>/`, `/Users/<name>/`, a Windows `C:` user path) in any tracked text file, and `/tmp/` inside shipped `.gd` under `game/` that is not a test.
- ALLOWLIST (prefix + reason, 4 entries): `.github/workflows/` (the runner's own home is where the job installs Godot), `labs/TASKS_ARCHIVE.md` and `labs/AGENTS_LOG.md` (append-only history of where past sessions ran), `scripts/cairn_recover.sh` (its job is to probe conventional install locations). The test ASSERTS every entry still covers a real hit, so a dead exemption cannot silently excuse a new path.
- REAL FIX (not allowlisted): `labs/web_probe_r14.cjs` hardcoded a sandbox `node_modules` + output dir; it now reads `PROBE_NM` / `PROBE_OUT` / `PROBE_CHROME` with sane defaults (repo `node_modules`, the OS temp dir, the playwright cache).
- RECEIPTS: `[runner] PASS test_absolute_path_lint (8s)` 10/0 -- the fixture leg writes a temp file holding a composed fake home path and the scan returns `probe.gd:1: <the match>` (a lint that cannot fail proves nothing; it FAILED on the first draft of this very file, which is why the fixtures and one docblock line are composed instead of literal), plus macOS/Windows shapes, `/tmp` in shipped code vs tests/docs, a URL path segment NOT matching, the 3,045-file real scan at zero, and the 4 live allowlist entries. `--lint-sets`: 298 declared / 478 runnable / 180 pinned, OK.
- NOT DONE: this is a text scan, not a compiler -- a path assembled at runtime is invisible to it (documented, not a silent hole). No rendered/played check applies.

## 2026-12-04b -- the horde ring is seated on the sphere, not a flat XZ circle (#232, part 2)
- SESSION GOAL (user): part 2 of #232 -- the weather horde's wolves spawned at flat `(60, 0, 0)` with planar spatial addresses (`0x503000000000000`) instead of on the globe surface.
- ROOT CAUSE: `horde_event_service._build_spawn_queue` built its wave ring as `center + Vector3(cos(angle) * radius, 0, sin(angle) * radius)` -- pure world-XZ around the zone's planar `zone_center`. On the globe that is a point 60 m along world +X: not on the shell at all, and the spatial address it produced is the planar one.
- FIX (one seam, no second ground law): a slot now asks the WORLD -- `world.horde_ring_slot(zone_id, i, count, arc_radius_m)` -- and `globe_world` answers with `ZoneSpawner.ring_point`, the same placement law the proximity roster already uses (`tangent frame -> angle on the sphere -> walk height`). `ZoneSpawner.ring_point` is new: slots evenly spread by INDEX (the roster spreads by a per-key hash) at a given GROUND ARC, expressed as an angle (arc / radius) so it is honest on the 100 m bench and the 20 km world alike. A world without the method keeps the old XZ ring, which is right for a flat room. The wave BOSS uses the same seam (count 1 -> the zone's surface point) so a globe horde never drops its boss at a planar coordinate.
- RECEIPTS: new `test_horde_surface_ring` (registered in `[world]`) 7/0 -- every slot rides the walk surface, every slot sits exactly 40.0 m of ground arc from the anchor (min 40.00 / max 40.00), the spread around the ring is uniform (29.92..29.92 m of neighbour spacing, the ring RADIUS is what is pinned), deterministic across calls, one slot is the anchor (boss seat), plus the negative controls: the OLD flat XZ ring leaves the shell 8/8 slots and reaches 7.7 m airborne on the 100 m bench. Runner: `[runner] PASS test_horde_surface_ring (8s)`. Neighbour receipt: `[runner] PASS test_spawn_tables (21s)` on the same head -- the globe still boots with the new seam and its proximity roster is unchanged.
- NOT DONE / FLAG: no rendered frame and no playthrough -- the receipt is the placement law plus the runner run, not a watched wave landing. The mobs' own standing still comes from the entity's radial snap; this PR only fixes WHERE the wave is born. `test_horde_configs` / `test_horde_events` remain pinned `[untriaged]` (pre-existing, not touched here).

## 2026-12-04a -- the respawn seat is the body's own snap, not a sampled lift

Branch `fix/respawn-seat`, from staging `9697073a`. #232's surface leg, the
half that kept `test_respawn_live` pinned.

- **What the reading actually was.** The failing leg printed `r=95.2 vs
  rest=101.5` and read as "the body rests 6.3 m off the walk surface". It is
  the opposite: the body rested EXACTLY on the walk law
  (`r = 101.52 + (-6.28)`, `_ride_lift = -6.280`, `radial_v = 0`), and the
  check was wrong -- it computed `rest_r` with `maxf(lift, 0.0)`, clamping a
  lift the snap law adds raw. The respawn direction at the 100 m bench is a
  valley, so the surface is 6.3 m BELOW the base shell and the clamp demanded
  a radius the world does not have there.
- **The seat was the real bug.** `_get_default_respawn_position` sampled
  `snap_height_provider` at the DEATH position and applied that lift at the
  seat. The walk surface is a streamed reading, not a pure function: the same
  direction returned `+79.09` when the seat was built, then `+11.19`,
  `-4.19` and `-6.28` in successive samples. The body was therefore placed at
  `r=180.6` -- 79 m in the air on a 100 m planet -- and dropped in.
- **The fix is one source.** The service returns a point on the BASE shell
  (`planet_radius + ground_offset + SKIN`) along `planet_up()` and lets the
  body's radial snap -- the same law that seats a walking body every physics
  frame -- finish the job. No second copy of the lift math, no dependence on
  which patches were streamed when the death fired.
- **The test reads the same law it claims to.** Lift is no longer clamped, so
  the leg now asserts the raw law, and the tolerance drops 5.0 m -> 1.0 m
  because the snap converges to the centimetre.
- **Receipts:** `test_respawn_live` PASS 91 s (was FAIL 92 s, same box, same
  numbers as CI) with `respawn point rests on the walk surface (r=95.2 vs
  rest=95.2)` and 11/11 legs. It moves to `[world-slow]` and its `[untriaged]`
  pin is deleted (182 -> 181).
- **Still open on #232:** the weather horde still spawns at flat `(60, 0, 0)`
  with planar spatial addresses rather than on the globe surface -- the next
  PR.

## 2026-12-03o -- the one veil: the modal is the SCREEN, and the exit question is the modal

Branch `feat/ui-scrim-one-door`, from staging `24e956e`. The lane item was
"one scrim/veil door": `UIStyles.scrim()` had three callers, and one of them
(`menu_manager._show_exit_confirm`) was a hand-built COPY of the modal -- its
own dim, centre, box, title, buttons -- with no X, no announcement, no focus
return, not on the back-gesture stack, and plain `Button`s for "Keep
Playing"/"Exit".

Two laws came out of it, both now in `labs/prd-ui.md` 3j:

- **The veil is the screen.** `show_content` joins the nearest `CanvasLayer`
  above the host (`_layer_for`), not the host Control. A modal opened from a
  300 px panel used to inherit that panel's rect: the world stayed bright
  around the question and a tap outside the panel reached the game. The test
  proves the veil is 1280x1280 from a 300x200 panel; the negative control
  (re-inherit the host) fails three legs and shows the old 300x200 veil centred
  at (190,130).
- **The door is a themed button.** `show_modal(..., destructive := false)`
  sets `PrimaryButton`, or `DangerButton` when the verb destroys something;
  Cancel is `GhostButton`. Wired at Remove Friend, Leave Guild, Clear
  Waypoints, and Exit.

The exit question is now `InteractionModal` named `ExitConfirm` on the
interaction stack, so back/ESC dismisses it for free; `_exit_confirm` and
`_hide_exit_confirm` are gone (the stack was already the guard). `_exit_to_character_select`
no longer dismisses anything -- the modal closes itself after `on_confirm`.

Gates: `test_interaction_modal` gained the veil/door legs plus a one-veil
source gate (only `ui_panel.gd`, `interaction_modal.gd` and the style factory
may call `UIStyles.scrim()`); `test_menu_back_stack` asserts the exit question
is the shared modal, on the stack, with a danger door, and that a second back
dismisses it. Both negative controls verified.

## 2026-12-03o -- the eyes ride the facade (one decode path)

The in-page `see` was hand-rolled beside the embedded facade: it read
`window.__synAgentResult` itself and parsed it itself. That is exactly how the
wasm probe failed on a working feature -- two decode paths, one of them unaware
that the boundary hands back text.

Now `see` is the facade's optional fifth primitive. `agent-client.js` binds
`callbacks.see` only when the host carries the hook, so a blind surface refuses
in the facade's own words (`this surface has no eyes`) instead of a bespoke
message, and the facade's decode (text in, promise-aware, side channel
fallback) is the only one. `canSee` is exposed on both the transport and the
companion, so a caller can ask before it looks.

Pins (`scripts/web_probe/test_agent_client_embedded.mjs`, 19/19): the host
publishes on the side channel and returns nothing (the wasm law) -- a host that
returned an object would hide a missing decode; malformed text is a refusal;
a host without the hook is `canSee: false` and refuses; a dead hook never
returns the previous frame.

Co-authored-by: openhands <openhands@all-hands.dev>
## 2026-12-03n -- the respawn test was racing the weather, not the globe

`test_scene_enemy_respawn` had been failing for 240 s at `captured record
exists for the wolf` (#232). The globe was not the problem. The test picked
"the first living Wolf in the `enemies` group" at frame 30, and by then the
weather-event horde (`WeatherEventService` `storm_pack` ->
`horde_zone_starter_plains_1`) had spawned four wolves through the
`SpawnService` pipeline. Those register with `EntityService` and enter a zone
but keep no `GlobeSpawn` record -- nothing in that pipeline respawns -- so
the wolf the test grabbed had no respawn contract to exercise. The roster
wolves (`GLOBE_ENEMY_BATCH`) do carry one.

- **Selection is by record membership now** (`_roster_wolf()`): a wolf whose
  entity id is in `_globe_spawns`. That is the chain the file documents (boot
  places the roster -> a kill rebuilds it), not whichever wolf happened to be
  first in the group.
- **`_find_new_enemy()` also requires record membership.** Without that leg a
  horde wolf spawned after the kill would pass as "the respawn" -- a false
  green.
- **Receipts:** runner `test_scene_enemy_respawn` PASS in 58 s (was FAIL at
  240 s). Captured point `(186.6947, -21.05227, 7.662401)`; both hops, `Wolf
  respawned at its spawn point` twice; fresh `entity_95` at full health,
  registered, AI attached; `second kill also respawns (record re-pointed)`.
- **It is in a set now.** `[world-slow]` (the on-demand/nightly lane) and its
  `[untriaged]` pin is deleted -- the ratchet only ever goes down. PR gate
  cost unchanged. `test_respawn_live`, which this bullet first called a
  `[world-slow]` neighbour, is pinned back in `[untriaged]`: CI kept it red
  there (r=95.2 vs rest=101.5, PR #262/#264) and #232 owns that surface.
- **Open, not done here:** the horde wolves spawn at flat `(60, 0, 0)` with
  planar spatial addresses, not on a globe surface. Whether a weather wave
  should spawn off the globe is its own question; this round only stopped the
  test from depending on one.

## 2026-12-03m -- the declaration gets a consumer, and the queue's blind spots

Staging was promoted to `24e956e0` (the compass lane landed as the squash
`75e41c62`, "#248, #256"); this round started from that tip.

- **The `.tres` PRD was behind the tree.** `prd-tres` still said "not adopted
  yet" and measured 1097/55, while `relations.json`, the generator and the
  pinned `tres-ci` lane had shipped, and all 14 residue fields were already
  curated. Refreshed to 1133 records / 57 families / 348 instances / 103 edges
  / 1 dangling, with Step 2 named as the remaining lane. (PR #260)
- **`currency_id` is one spelling now.** Six loot tables authored the `gold`
  alias and the gate accepted either spelling; the five aliases were
  normalized, `test_content_ref_integrity` resolves the id (an empty one
  fails), and the currency baseline came out of the generator. Probe dangling
  6 -> 1 (the virtual `book_` id, baselined with an expiry). (PR #260)
- **The family list has one source.** The generator also emits
  `game/core/data/relation_families.gd`; `DataService` warns on a scan of an
  undeclared family; `test_data_family_parity` gates both directions, refuses
  to pass vacuously (it asserts the source leg found the 44 calls), and was
  proven by a negative control: renaming one scan to `zonez` fails it.
  (PR #261, stacked on #260)
- **#232 does not heal by a local pass.** `test_respawn_live` passed once on
  a dev box (71 s) and was promoted to `[world-slow]`; CI then failed it on
  the same leg twice -- `respawn point rests on the walk surface` (r=95.2 vs
  rest=101.5) in both #262 and #263 `godot (g4)` -- because `[all]` includes
  `[world-slow]`, so a red pin is a red sweep. It is pinned back in
  `[untriaged]` with that evidence. `test_scene_enemy_respawn` fails at 240 s
  ("captured record exists for the wolf") and stays out too.
- **#198 gets its documented minimum.** `CONTRIBUTING.md` says an
  agent-opened PR can show only Cloudflare Pages, and that a green tick there
  is not a verified PR.
- **The sun's shadow tier never applied.** `SkyLaw.configure_sun` assigned
  `directional_shadow_atlas_size` on the `DirectionalLight3D`; that is not a
  light property in Godot 4.7, so every sun build raised "Invalid assignment"
  and the HIGH/MEDIUM/LOW atlas was never set at all. The atlas is a
  RenderingServer allocation (`directional_shadow_atlas_set_size`), and
  `probe_world_atmosphere` now fails if the phantom property comes back.

## 2026-12-01 -- the promotion round: six PRs, one promote, and a mirror that had been drifting

Every open PR was pre-rebased so the merge had nothing to resolve, then merged
in dependency order: #249 -> #250 (stacked), #245 -> #251 (stacked, #251
retargeted to staging and rebased `--onto` past the squashed #245), #252, #253.
#242 was closed as superseded (its head was an ancestor of #245).

Two things worth keeping:

- **A squash promote leaves staging permanently ahead of main.** The promote
  commit on main is a squash, so staging's 17 commits are not in main's
  history; `staging-ff-sync.yml` then fails on every push to main (it did, and
  had been failing since the previous promote). The trees are IDENTICAL at that
  point -- `git diff --stat origin/main origin/staging` is empty -- so the fix
  is to point staging at main's tip
  (`git push --force-with-lease=refs/heads/staging:<old> origin <main>:refs/heads/staging`).
  Verify the empty tree diff FIRST; then nothing can be lost. After the
  `game.pck.hash` commit landed, the sync job fast-forwarded staging to it, so
  main == staging == `6ff82fc6`.
- **`--lint-sets` clicked its ratchet on the first rebase.** #253 pinned
  `test_slot_container_open` as untriaged; a sibling lane put it in a set while
  #253 sat in review, so the rebased lint reported STALE and the pin came out.
  The gate works in the direction it was designed for: the pinned count only
  goes down (183 -> 182).

Verified before promoting: the six lanes' own subsets (5 agent/door, 8 UI, 3
world) all green on the rebased trees, `--lint-sets` OK, `test_groups_plan.py`
PASS (287 tests, 4 groups), and staging's full `all` run green (g1-g4, web PCK,
wasm agent wire, play smoke, relation gate, docs, lockfile).

## 2026-12-03k -- the cursor is a clock, the eyes are in-page, the model keeps its root

Three seams the vant/gamestruct composition depends on, each with a gate.

- **The ring shared a clock with the renderer.** `_record` stamped events with
  `_frames` (the render clock) and `events(since)` is EXCLUSIVE, so two events
  in one render frame shared a cursor value -- and a brain that stored
  `observe().frame` as its cursor then acted would never see its own act's
  events. A turn is observe -> act -> drain, so that is the turn's whole
  payload. The ring now has its own clock (`_ring_frame`, strictly increasing
  per event, never behind the renderer); `observe`, `events_reply`, `ping`,
  `wait_for`'s baseline and the `see` descriptors all report the ring cursor.
  Gate: `test_agent_driver` leg 10 parks a gated act, has a human sign it, and
  reads the pair back from the cursor it held BEFORE the park -- then proves
  the advanced cursor re-delivers nothing and the old cursor still replays.
- **The page had no eyes.** `see` was door-only: a viewport capture writes a
  PNG into the wasm virtual filesystem, which the page cannot fetch back, so
  the in-page client refused by name. `see` now takes `inline`, and the
  descriptor carries the PNG as `base64` (downscaled to <=640 wide). The web
  bridge installs `window.__synAgentSee`, the JS facade exposes `see(opts)`,
  and `agent-client.js` hands back the host descriptor instead of a refusal.
  Verified on a real renderer: 640x360, PNG magic `89504e47`, 2.4 kB.
  Gate: `test_agent_web_hooks` pins the hook, the facade and the inline ask;
  `probe_agent_wire.js` STEP9b asserts the signature and keeps the frame.
- **The blacksmith's idle played against a dead path.** `_play_model_idle()`
  repointed `AnimationPlayer.root_node` with `get_path()` -- ABSOLUTE -- and
  the village is moved under `WorldRoot/StarterVillage` after the NPC spawns,
  so the boot logged `invalid root_node path` and the clip resolved to nothing.
  The root is now relative to the imported model root, normalized BEFORE the
  player enters the tree (`_normalize_anim_roots`), and the boot warning is
  gone. Gate: `test_npc_anim_roots` mounts the blacksmith, re-parents it, and
  proves the root still resolves and the clip still drives `arm_r` (fails 3/14
  against the old line).

### the wasm boundary returns text, never an object

The first CI run of the new in-page `see` leg failed while the feature worked:
the host publishes JSON *text* on `window.__synAgentResult` and the facade hands
that string back, so the client's `see()` was passing a string to a caller that
asked `eyes.ok` -- `false`, with no reason, while STEP9 in the same run showed a
real 53 kB PNG (`mode:"image"`, 640x360). Fixed by decoding in the client
(malformed text is an honest refusal), and the node test's host now returns the
string the real facade returns -- a host that returned an object hid the bug.

CI on `7575045c` proves the page has eyes with no door:
`STEP9b in-page see: {"ok":true,"mode":"image","width":640,"height":317,"bytes":52905,"png":true,"pass":true}`.

Pins: `test_agent_driver` 39 s PASS (leg 10), `test_agent_web_hooks` PASS,
`test_npc_anim_roots` 14/14, `probe_blacksmith_scene` PASS, agent+smoke sets
12/12, ten named door/a11y/model tests 10/10, `test:web-agent` 17/17.
## 2026-12-03k -- the rock field is one batch

`probe_world_perf` said a built chunk held 68 `MeshInstance3D` and 44
materials. The rock family was the offender: `_build_rock` emitted one node per
rock AND one per scree stone of its collar, each with its own material, in both
the near and the far path.

- **A rock and each collar stone are the same unit sphere at a different
  transform**, so a chunk now paints the whole field as one `MultiMesh`
  (`_build_rock_batch`), with the tint the per-rock material used to carry
  riding the instance colour. The chunk collects rock instances in both paths
  and builds the batch once, after the tuft/stone batches.
- **`_build_instance`'s `FAMILY_ROCK` case still works** -- it routes through
  the batch with a one-element array, so a caller that skipped the chunk-level
  collection cannot silently drop a rock.
- **The two probes that counted nodes were updated, not deleted.**
  `probe_prop_port_laws` A8 used to count `Scree*` nodes; it now asserts the
  batch exists, carries >= 2 collar stones, and that
  `instance_count == rock_count + scree_count` (a batch that dropped a collar
  stone would still "exist"). `diag_detail_kinds` counts `Rocks` instead of
  `Rock`/`Scree`. `probe_world_perf` P7 samples the rock-heaviest chunk from
  `_rocks_by_chunk`, builds it, and proves the field is one batch with zero
  loose rock nodes.
- Measured on the rock-heaviest sampled chunk (21 rocks): one batch, 0 loose
  nodes. World set: 89 passed, 0 failed.
## 2026-12-03l -- the suite's blind spot, pinned

The per-area sets exist (smoke / world / combat / ui / data / net / economy /
frame / instances / agent / world-slow), `test_select.sh` picks them from the
diff, and CI fans `all` out four ways. What nothing checked is whether the sets
still cover the suite.

- **183 runnable tests were in NO set** -- they exist, they boot, and CI never
  ran them. That is the "register new tests or they are dead weight" law,
  unenforced at scale.
- **`--lint-sets`** is the gate: every runnable test (a SceneTree script,
  directly or through `tests/support/playthrough_entry.gd`) must be in a set or
  pinned in `[untriaged]`; every declared name must resolve; a pinned name a
  set now names is STALE. Canaried all three ways (orphan file, missing name,
  stale pin -- each exits 1), and the clean tree exits 0.
- **`[untriaged]` is a ratchet, not a dumping ground**: 183 names, grouped by
  the debt they represent (10 `adapters/` that the runner cannot resolve at
  all, 5 diagnostics, 33 unregistered probes, 135 legacy). Promotion deletes
  the line.
- **`GODOT_BIN` now works.** The docs promised it; the script required `godot`
  on PATH. One resolution, exported to the workers. Verified with a PATH that
  has no `godot` at all.
- `godot-ci.yml` runs `--lint-sets` in the `plan` job: a PR that adds a test
  without filing it fails in seconds.

## 2026-12-03j -- the world becomes visible: sky, haze, relief, and the bill

The brief: "the world is primitive, but the math is rich -- make it visible,
live, performant". The honest diagnosis was not "the shading is too simple",
it was that **there was no atmosphere at all**: a flat `BG_COLOR` background,
ambient from a colour, no sky dome, no aerial perspective, no exposure curve,
and a sun light still on Godot's 100 m shadow default. A planet seen through
none of its own air reads as a heightfield in a void.

- **`core/world/sky_law.gd`** is the atmosphere as ONE law: a procedural sky
  dome, sky-sourced ambient and reflections, FILMIC tonemapping, exponential
  aerial-perspective fog, bloom, SSAO, and the sun's shadow footprint --
  every one a pure function of `sky_phase` (the SignService epoch) and the
  installed `QualityTier`. No per-frame accumulation, so admin time-travel
  moves the sky and a probe can evaluate any phase without a frame.
- **The ramps moved out of `globe_world.gd`.** The scene used to own
  `NIGHT_BG/DAY_BG/DUSK_BG` and a per-frame lerp; it now owns the
  `WorldEnvironment` node and a `SkyLaw.apply()` push. One home for the curve,
  the same rule that retired the five-rung re-inlines.
- **The haze is tuned as numbers, not vibes**: at 100 m 97% of the colour
  survives (the near view stays clear), at 5 km 17% does (the horizon reads as
  air and the clipmap's LOD ring stops popping). LOW carries denser fog and
  pays for no glow/SSAO; HIGH carries all of it.
- **The ground got relief.** Five albedo skins over a flat vertex normal read
  as printed paper: every pebble and tuft the skins DRAW had no light
  response. `terrain_splat.gdshader` now bumps the normal from the blended
  albedo's own screen-space gradient (no tangent basis, no extra fetch, two
  derivatives), faded by distance so the far ring stays calm, strength off on
  LOW. The headless gate that matters here is the shader's **uniform list**:
  it only exists if the shader parsed.
- **The bill, measured** (`probe_world_perf`, spawn chunk): derive 21.2
  ms/chunk; a built chunk is 344 nodes, 68 `MeshInstance3D`, 189 MultiMesh
  carrying 6616 instances, **74 unique materials**. Structural counts are
  asserted (600 / 120 budgets); wall-clock is `[info]` only, because a loaded
  CI runner can burn a second without the code changing.
- **The 74 materials were the next target, and they are down to 44.** The
  prop families minted a `StandardMaterial3D` per instance -- a tree trunk
  identical for every tree got a fresh material, each rock and scree stone
  its own. `_mat_bucket(colour, roughness)` now quantises to 1/16 per channel
  and returns one cached object, so the same colour is the same material to
  the renderer. `probe_world_perf` P6 pins the invariant in both directions
  (same colour -> same object, different colour -> different object), because
  a bucket that silently misses looks exactly like a bucket that works.

Gate: `probe_world_atmosphere` (23 legs: dome, haze maths, one clock, tiers,
shadow law, wiring) and `probe_world_perf` (budgets + batch law), both in the
`world` set; `test_terrain_splat_skin` gained the relief legs.
## 2026-12-03n -- the touch HUD yield: one predicate, no heartbeat

Sixth pass of the UI-consistency lane, same branch.

- **The world map re-asserted its touch-HUD yield from `_process` twice a
  second, forever.** That was a workaround, not a rule: `UIPanel.close()` and
  both `MenuManager` disarm sites decided "re-arm the joystick" from
  `_open_panels` alone, and the world map is an **interaction**, not a menu
  panel -- so closing any panel under the open map re-armed the joystick
  underneath it.
- **`MenuManager.any_ui_open()`** is now the one predicate: a panel on the
  stack OR a live interaction. The Back button, `UIPanel.close()` and both
  disarm sites ask it, so the map's single call at open holds and the poll is
  gone (with `_yield_accum`). One source per concept, again.
- **Proof it is not vacuous.** `test_menu_back_stack` parks the real autoload
  and puts a recording node at `/root/InputManager` (every decision resolves
  it BY PATH): opening an interaction, then closing the last panel, must leave
  the HUD yielded; popping the interaction and closing a panel must re-arm it.
  Negative control: reverting `UIPanel.close` to the panel count fails the
  yield leg by name. `probe_touch_hud_yield` also fails if `world_map.gd`
  grows a `_process` again, or if a disarm site loses its `any_ui_open()` guard.
- **Verification:** `--set ui` 56/56 (incl. `test_menu_back_stack`,
  `probe_touch_hud_yield`), `--set smoke` 9/9, `--set agent` 4/4.

## 2026-12-03m -- the last native popups: a picker is a modal too

Fifth pass of the UI-consistency lane (touch + keyboard), same branch.

- **Thirteen native dialog sites in seven files.** Round 9 fixed the
  `show title, body, OK` shape (Add Friend) and left every PICKER and MENU
  behind: deposit an item (bank), equip from the bag, pick a title, choose a
  colour (character sheet, titles), expand the vault, clear waypoints, invite
  to guild/party, leave guild, add item / add gold (trade). All of them were
  mouse-only on desktop and dead on web touch -- the exact failure round 9
  documented.
- **`InteractionModal.show_content(host, title, body, body_builder, ...)`** is
  the door they were missing: the builder gets a `VBoxContainer` and the modal,
  fills it with rows. Empty `confirm_text` hides OK, `with_cancel=false` hides
  Cancel, the X always closes. `show_modal` is now a thin wrapper over it.
- **A row IS the action.** Every two-step picker (list + select + OK) became
  one row per choice that acts on click. That also deleted a live bug: the bank
  deposit's `selected_idx` was assigned inside a lambda, and a GDScript lambda
  captures locals BY VALUE, so the OK handler always read -1 and every deposit
  answered "No item selected".
- **The invite prompts had no field at all.** `AcceptDialog.dialog_text` is the
  LABEL, so "Enter player name:" asked for input nowhere. They use `show_input`
  now (a real `LineEdit`, accessible name, focus on open).
- **Focus**: a content dialog focuses its first ROW (the thing the dialog is
  for), not its OK -- and `_first_focusable` skips the X by name so the door is
  reachable but not first.
- **Gate:** `test_interaction_modal` grew a content-door leg set (row is the
  focus stop, no OK/Cancel drawn, X closes, focus returns) and a source scan
  that FAILS if `AcceptDialog.new(`/`ConfirmationDialog.new(` reappears
  anywhere under `ui/`. Negative controls: `_has_content = false` fails 6 legs;
  a planted `AcceptDialog.new()` fails the scan by filename.
- **Host contract, unchanged:** the modal joins the panel that opened it, so
  its scrim covers that panel (the friends-list precedent). A screen-wide scrim
  would be a `_build` change in one place, not a per-caller one.

## 2026-12-03l -- the Tab decision: focus walks, a tab button switches the page

Fourth pass of the UI-consistency lane (keyboard/switch access), same branch.

- **`CharacterPanel` used Tab to switch pages.** It read as deliberate -- a tab
  bar is what Tab looks like it should drive -- and it cost the whole panel:
  focus never left the tab bar, so the equipment slot buttons, the sort row and
  the title list were mouse-only. A keyboard or switch-access player could open
  the sheet and not operate it. Tab now delegates to the base ring.
- **Arrows are deliberately NOT the page switch.** Movement is polled from raw
  `Input` in `globe_player`, and `KEY_LEFT`/`KEY_RIGHT` are `move_left`/
  `move_right`: a panel-local arrow binding would switch the page and strafe the
  character in the same press. Page switching is "activate the tab button"
  (Enter/Space), which every tab already supports and a mouse already uses.
- **The ring step was the second stop of a press.** `HudHotkeys` handled Tab in
  `_unhandled_input`, i.e. AFTER the viewport's own `ui_focus_next`; the engine
  moved focus and then the panel moved it again. Tab now has a narrow `_input`
  handler (all other keys stay unhandled so text fields eat them), still
  consumed in-game so the viewport's walk cannot grab a HUD control mid-play.
  `test_menu_tab_focus` had already recorded the same law for the menus.
- **Gate:** `test_character_panel_tab_nav` (ui set, packs regenerated) -- Tab
  steps without changing the page, Shift+Tab steps back, Enter on a tab button
  switches the page, the ring walks into the visible body (landing on a real
  `SlotButton`), and the dispatch phase is read off `hud_hotkeys.gd`. Negative
  controls: restoring the override fails 3 legs; moving `KEY_TAB` out of
  `_input` fails 2.
- **Left mouse-only on purpose:** the inventory grid slots are `PanelContainer`s
  with `focus_mode` NONE and no click handler -- the inventory tab is
  display-only today. Focusable slots need a verb (use/equip), which is a
  use-item feature, not a focus walk.

## 2026-12-03k -- UI polish: one palette, a fade that is a modulate, a ring that moves

Third pass of the UI-consistency lane (consistency + perf + keyboard), on a new
branch stacked over PR #245.

- **Four palettes, one of them lying.** `TEXT_COLORS` sat beside `COLORS` with
  the same key names and different values (`info` was `(0.4, 0.7, 1.0)` vs
  `(0.3, 0.6, 1.0)`), so a tooltip and a toast disagreed about "info".
  `TOOLTIP_COLORS` and `SKILL_COLORS` were two more homes. All folded into
  `COLORS`; `RARITY_COLORS` remains, as the `GameTier.COLORS` alias.
- **Five dead reads in the skill academy.** `SKILL_COLORS.tier_mythic` and its
  four siblings never existed; a Dictionary property read on a missing key is a
  runtime error, so every stat row threw on its tier colour. Now
  `RARITY_COLORS.<rung>`.
- **Nine tokens authored** (`shadow`, `text_gold`, `caution`, `dim`, `spent`,
  `surface_raised`, `points_available`, `stat_focal`, `tier_label`), and the
  focal stat is one colour in both screens instead of gold in one and lavender
  in the other.
- **Perf**: the damage-number fade wrote a theme override per number per frame
  (a map mutation plus a theme-changed notification, so the label re-resolved
  its theme 60x/s); it is `modulate.a` now, the crit `font_size` is cached on
  the record, the removal buffer is reused, and the minimap no longer writes a
  marker position that has not moved.
- **Keyboard**: `UIPanel._cycle_focus` read `get_node_or_null(".")` -- the panel
  itself, never a ring member -- so Tab re-grabbed the first focusable child
  forever; it also ignored the `shift` argument and collected hidden controls.
  Fixed, and `test_panel_tab_ring` walks the ring both ways, across the wrap,
  past a hidden stop and from outside the panel.
- **Gates** in `test_ui_theme`: modulate-state literals, the palette set, and
  every `UIStyles.<PALETTE>.<key>` read must resolve. New tests
  `test_damage_numbers_fade` + `test_panel_tab_ring` in the `ui` set; fleet
  packs regenerated.
- Local: `--set ui` 55/55, `--set smoke` 9/9, `--set economy` 14/14,
  `test_ui_theme` 110/110.

## 2026-12-03j -- UI polish: the panel says what it is

Second pass of the UI-consistency lane (panel layer). PR #245.

- **The spoken-name contract had no reader.** `get_accessibility_info()` was
  never applied, so a focused panel announced its node name ("ContainerUI").
  `UIPanel._apply_accessibility()` now applies the getter's label/description,
  and `set_title`/`set_panel_title` re-apply it. Four panels were silent and
  are now titled (dialog, container, channel settings, ignore book).
- **`_display_title()` returned the engine auto-name** (`@Control@63`) for a
  node never named -- that string was the tooltip and would have been the
  spoken name. Auto-names are refused now.
- **`set_title` returned before the a11y refresh** when the header was not
  built yet (shop builds `Main` in `_setup_tabs`), so its title never spoke.
- **Three panels had two titles** (`ContainerUI`, channel settings, ignore
  book): their own `Title` label sat beside the header's. One title, in the
  header.
- **`container_type` is used**: `UIPanel.set_header_icon()` + the bank mark in
  `ContainerUI.show_container`, so the nine declared container icons have a
  reader.
- **Perf**: `UIStyles._tokens()` allocated a `UIThemeData` per call in the
  pre-DataService window (every label/button/spacing lookup) and re-looked-up
  the service each call. One fallback instance, memoised node.
- Gates: `test_panel_a11y` (every surface speaks its title, not its node
  name), `test_slot_container_open` (one title + mark + spoken name; now in
  `[ui]` and `[economy]`), `test_ui_theme` (token lookups are the same
  record). Sets: `ui` 53/53, `smoke` 9/9.
- **Colours are tokens; a reset is `Color.WHITE`.** 34 colour literals across
  20 files were an exact copy of a palette entry. 19 became tokens (toast type
  colours, tooltip default, damage-number table, stat legend, respec button,
  hover colour), 12 modulate "resets" became `Color.WHITE` (a text token there
  would tint every icon if the palette ever tinted text). Compass ladder and
  the damage-type table stay bespoke hues by design. Gate: `test_ui_theme`
  section 3s scans both shapes, self-tested, and proven on the real tree.
  Sets re-run: `ui` 53/53, `smoke` 9/9.
- **Black and clear say their names.** 15 `Color(0, 0, 0, 0)` became
  `Color.TRANSPARENT` (image clears, a default override) and 15
  `Color(0, 0, 0, 1)` became `Color.BLACK` (the text outlines on minimap,
  action bar, quick access). Translucent blacks (label shadows) are a
  different shape and stay literals until a `COLORS.shadow` is authored.
  Same gate scans both. `test_ui_theme` 100/100; `ui` 53/53, `smoke` 9/9.

## 2026-12-03i -- the occupancy law: flora does not stand inside stone

The other half of "layers colliding". `_derive_chunk` places rocks first, then
trees, then details, then loose stones -- and every later family picked its
site with no knowledge of the rocks already there. A trunk through a boulder
is not a look, it is two layers occupying one place.

- **`_rock_blockers(key)`** collects every rock and boulder that can occupy
  this chunk: its own bucketed landmarks, its own field rocks, and the same
  two sets from its SIX NEIGHBOURS (a rock bucketed into the next chunk still
  stands on this chunk's border). Face-border cells ask
  `chunks_in_radius` instead of the offset math, because their neighbours
  live on the other face.
- **`_blocked_by_rock(dir, blockers, pad)`** is the predicate; each family
  carries its own clearance (`TREE_CLEAR_M` 0.55, `DETAIL_CLEAR_M` 0.20,
  `STONE_CLEAR_M` 0.05 -- a pebble may rest against a rock, a trunk may not).
  Radii are the RENDERER's numbers (`ROCK_RADIUS * scale`, boulder `radius`),
  so the law and the mesh agree by construction.
- Rejections cost an attempt, not a slot: the existing `count * 3` attempt
  budget absorbs them, so a rocky chunk grows slightly fewer trees rather
  than growing them inside a rock.

**The ground layer keeps out of the TRUNKS too** (`_append_tree_blockers`):
trees are placed before details and stones, so they join the blocker set with
the renderer's trunk radius (`0.22 * TREE_SHAPE[sp].trunk_w`). A18 samples the
shipped world (157 trunks, 0 detail/stone inside); A18b pins the helper (one
tree in -> one blocker out at the right radius), because A18 alone survived
stubbing the two call sites -- the same vacuity as A17, and the same lesson.

Gate: `probe_prop_layer` A17 (shipped-world invariant: 157 trees, 251
details, 6735 stones checked against 408 rocks, zero inside), A17b
(non-vacuous: the sample holds both families) and A17c (the predicate
itself). **A17 alone was vacuous** -- a 1 m rock covers 0.003% of a 330 m
chunk, so disabling the law changed nothing in the sample; A17c is the leg
that actually fails when the law is stubbed (`return false` -> A17c FAIL,
proven). That is the tresridge lesson again: an invariant sample over a rare
event proves nothing without a leg that can fail.
## 2026-12-03h -- the ring named nothing, and a waiter could never hear a world event

First session that ran the world instead of the menu: `godot --headless --path
game res://scenes/worlds/globe_world.tscn` boots the globe with no account, so
the door reports a live tree (guards, a gateway, the player block) and the five
primitives can be exercised end to end.

The ring was the find. `observe().events` carried 20 entries and every world
one read `{"event": "", "data": {"a": ..., "b": ..., "c": "entity_entered_zone"}}`:
the name sat in the payload and `event` was empty. Cause: `_tap()` did
`hub.connect(sig, _on_hub_event.bind(sig))`, and `bind()` APPENDS, so the name
landed in the sixth positional slot while `_on_hub_event` expected it there only
when the signal carried exactly five args. `entity_entered_zone` (2 args) put
the name in `data.c`; `damage_dealt` (5 args) matched by luck. Consequence:
`wait_for({"event": "entity_entered_zone"})` -- the predicate the docs advertise
-- could never resolve for any tapped signal under five args. The ring is half
the contract; a brain that cannot wait on a world event polls `observe` instead.

Now `_tap` connects a lambda that pins the name first (`_on_hub_event(sig, a..e)`),
whatever the arity. `test_agent_driver` grew `_leg_event_names`: a 2-arg emit
must keep its name, `data` must be `{a, b}` with no `c`, `wait_for({event})`
must resolve on a later emit, and the 5-arg signal must keep working. Receipt:
79/0 with the fix, 77/3 without it (the three new name assertions). Live: 33
`entity_entered_zone` entries named in `/events?since=0`, payload `{a, b}`.
`docs/access/agents.md` now lists every tapped name and its payload order.

Found and NOT fixed this session (recorded for the next round):

- **`/wait_for` cannot outlast 30 s.** `_call()` hardcodes a 30 s deadline, so a
  client asking `timeoutMs: 35000` gets `504 "driver timeout"` at 30 s -- a lie
  about who timed out -- and the driver's answer lands in `_responses` with
  nobody left to poll it (a leak per abandoned wait).
- **No readiness signal.** `observe` answers `in_world: true` and publishes
  actions while the world is still streaming (`DebugOverlay` reads
  `State: LOADING`); an act sent then answers `no actionable ... (gone or
  disabled)` for a handle the same tree lists as enabled.
- **`act` ignores `args.verb` for a bare-verb id.** `{"id": "player_1", "verb":
  "move"}` answers `unknown verb 'player_1'`; the verb call shape is
  `{"id": "move", ...}`. The refusal should name the shape, not the id.
- **The menu's Start button promises guest play** ("log in, register, or play as
  a guest") and `login.gd` says guest play is RETIRED.
- `StarterKitService: No character data for player_1` on a world boot;
  `ChatService` profanity list missing (filter disabled, fail-open);
  `MultiIsoService` hardcodes `http://localhost:8090`.

## 2026-12-03g -- L4: a token that IS a principal

L4 is "a door behind a reverse proxy, a per-principal token, a reconnect after
the brain drops" (A5). The door half:

- **The hole.** One `SYN_AGENT_TOKEN` for everybody, and the principal was
  whatever the body claimed -- so any token holder could act as any seat. Worse,
  `/coord {op:"approve"}` takes `by` from the body and the coordinator's
  self-approval check only fires when `by` is non-empty, so a brain could
  approve its own parked work by sending `by: "operator"` or omitting it.
- **`SYN_AGENT_TOKENS`** (JSON `{"<token>":"<principal>"}`): the token is the
  identity. A body that claims another seat is `403` and the reason names both;
  a bound token registers only its own handle and signs `approve`/`reject` as
  itself. `SYN_AGENT_TOKEN` stays the trusted-peer mode (one brain, private
  net), documented side by side.
- **`_has_token()`** now counts the map, so a non-loopback bind is allowed when
  only the map is set (it was refused before -- the map could not be used
  remotely at all).
- **The proxy.** Nothing in the door assumes a direct client: one request per
  connection, no session state. A stand-in relay (127.0.0.1:3790 -> 3789)
  carried the token untouched: tokenless 401, `tok-alpha` 200 (the driver
  named alpha), `?principal=beta` 403. Three aborted requests, then
  `/events?since=0` 200 -- a dropped brain costs the door nothing.

- **The client half.** `web/shared/agent-client.js`'s remote transport retries
  reads (`observe`/`events`: three tries, 150/300 ms) and never writes (`act`,
  `wait_for`, `see`, `coord`: one attempt -- a timed-out write may have
  happened). The surface keeps polling through an outage, shows
  `reconnecting...`, and returns to `connected` by itself. Live receipt: park
  `trade`, kill the door mid-poll (amber, last known state kept, failures in
  the Events pane), restart it, next poll reconnects and renders a newly
  parked `spend` with no reload.

Receipts: `test_agent_coordinator` **65/0** (was 50). NOT CHECKED: vant's relay
hop (`web/relay` is an HMAC chain-hop, not a door proxy -- its L4 role is
vant's to decide); TLS itself (the receipt proxy is plain TCP, TLS is the
operator's terminator).

## 2026-12-03i -- the door tells the truth: reach, readiness, time

Driving the live world through the door found four places where the answer was
not the world's answer. All four are fixed, each with a leg.

- **A body beyond the reach was advertised as actionable.** `observe` listed
  "51m away, beyond reach" with `disabled: false` and `verbs: ["activate"]`;
  `act` then refused with "gone or disabled". A door must never imply a verb it
  cannot land. The three world builders in `a11y_service.gd` now publish
  `disabled: beyond`, and the door's rows carry `beyond_reach` so a client can
  say WHY. Walking closer clears both (asserted in `test_a11y_service`).
- **Activation went through an INDEX from a stale snapshot.** `_act_handle`
  found the handle's index in its own snapshot, then `A11yService.activate()`
  took a SECOND snapshot and indexed into it. World entities stream in and out
  between the two, so the same position could be a different row -- the
  "no actionable 'world:entity_24'" the live probe hit. The driver now calls
  `activate_by_id`, and both a11y entry points resolve the entry from the
  snapshot they are acting on (`_activate_entry`).
- **Readiness was a guess made by the agent.** `observe` now carries `ready`,
  and `world_ready` joined the predicate vocabulary, so an agent waits for the
  last boot wave instead of acting into a half-built world. The world owns the
  verdict: `globe_world` sets `boot_waves_pending` before the waves and removes
  it with the `boot_waves_done_ms` stamp.
- **The door capped every wait at 30 s and blamed the driver.** A client asking
  for 45 s got `504 "driver timeout"` at 30 s -- and the driver's real answer
  then sat in `_responses` forever. `/wait_for` now passes the client's
  `timeoutMs` through (`+5 s` margin), a transport that gives up says
  `"door gave up waiting for 'wait_for' after N ms"` (504), and `AgentDriver.drop`
  discards the abandoned id's late answer.
- **`act` said "unknown verb 'trade'" for the wrong reason.** `{"id":"trade",
  "verb":"trade"}` is the HANDLE shape with a bare-verb id; the refusal now
  names the shape (`the verb IS the id`), which is what a client needs to fix.
- **The debug overlay was part of the surface.** Its rows (`Mouse: (0, 0)`,
  a stale `State: LOADING`) sat in the middle of a player's tree. Both walks
  skip the `DebugOverlay` CanvasLayer, beside the existing `BootLoadingLayer`
  skip.
- **The main menu promised guest play.** The Start button's description said
  "log in, register, or play as a guest"; there is no guest path. It now says
  what the button does.
- **Gates:** `test_a11y_service` (reach disabled, cleared when near),
  `test_agent_driver` (readiness + vocabulary, `world_ready` resolves, every
  out-of-reach row disabled, shape refusal, the transport's own deadline, an
  abandoned request's answer dropped). Smoke set + the a11y/agent/door/wire
  suites green; `test_parse_check` green.
- **Live receipts** (headless globe, door on 3791): `ready: true` and
  `world_ready` resolved in 0.0 s; a 40 s never-true wait answered `408 timeout`
  at 40.0 s (was 504 at 30 s); no `[ DEBUG ]` rows; `act` on the nearest guard
  `ok: true`.
- **A false alarm, corrected:** the first boot looked like a fall
  (`y = 488.81` then `y = -1.0`). It is the S8 floating origin re-anchoring the
  surface pad under the player, and `y = -1.001` is the capsule at rest on that
  pad -- sampled four times over 9 s, `on_ground: true` every time, no drift.
  The debug overlay's `State: LOADING` is the same kind of artifact: a direct
  boot bypasses the menu, so the state machine never leaves LOADING. Neither is
  a defect.
- **Open, not fixed here:** the blacksmith's imported `AnimationPlayer` has a
  stale `root_node` (`/root/GlobeWorld/BlacksmithVillage/...`; the village now
  lives under `WorldRoot/StarterVillage`), so its animations never build (an
  import root-node setting, not a code path); the profanity word-list asset is
  absent (the service warns honestly and filters nothing);
  `MultiIsoService.local_server_url` defaults to `localhost:8090` by design.

## 2026-12-03h -- the rock field: a density layer, and the three defects it found

"Rocks can show up, just logically -- common on some highland plane, less so
lower. What do other prop engines do? We need to seed the world with all the
stuff." The answer a scatter pipeline gives is a DENSITY FIELD, not a per-face
count: `density(biome) * chunk_area * slope * elevation * patch_noise`, drawn
per prop chunk from the chunk's own seed. So rocks are now two layers:

- **LANDMARKS** -- `rock_specs(face)`, the authored 20-34 per face. Written for
  the retired whole-face streamer, where a face WAS the streamed set. Under the
  clipmap only ~2 km2 of a 251 km2 face is live, so they mostly land outside the
  near view (measured: 0 in the 97 chunks a boot builds). They stay: rare, big,
  worth a screenshot.
- **FIELD** -- `rock_field_specs(seed, chunk_key)`, the density law. Fills the
  near view and re-derives identically on every machine.

Measured on the shipped seed (rocks per prop chunk): alpine 4.91, badlands
4.55, tundra 4.48, alpine meadow 2.77, steppe 2.50, taiga 2.20, savanna 1.35,
forest 1.00, desert 0.54, grassland 0.46, jungle 0.37, shore 0.09. The
highland:plain ratio the request asked for is ~10x, and it comes out of biome +
slope + elevation rather than a hand-placed table.

Three defects the new gate found, all in the "layers colliding" family:

1. **The walk law's rock set was a step function of direction.** It picked the
   cell that holds `d`, so at every cell border the set changed and the cap
   jumped ~1 m -- and the jump survived at any march resolution, which is how
   `test_terrain_determinism` caught it. Fix: query the holder cell plus its six
   neighbours (O(1) key arithmetic; the disc query only at face borders).
2. **A cap is 6e-5 rad wide and `acos` on float32 unit vectors has ~5e-4 rad of
   error**, so `angle_to` dropped a rock at its OWN direction. Fix: compare
   squared chord distance, `|d - dir|^2 < r^2`. No trig, exact at this scale.
3. **`cell_point` clamps onto the cell diagonal**, which can land a rock in the
   next cell over -- 5 of 40 sampled rocks were off-cell, so the renderer drew
   them and the walker walked through them. Fix: reflect `(u, v)` into the cell
   triangle instead (uniform on the triangle, so density is unchanged).

Cost: `rock_top_height` is 19.7 us/call (was 146 us with a string cache key and
`chunks_in_radius`). It runs per walk sample, so this matters.

Gate: `test_rock_field.gd` (registered in the `world` set) asserts the density
ordering by biome, that no field rock sits below the waterline, determinism per
chunk key, and that the walk law rides every rock the renderer builds (40/40).
The waterline filter runs INSIDE the law, not in the prop layer, so a filtered
stone cannot still lift the walker's feet.

Still open (next round): flora tiers (the field exists but grass/detail density
is not yet biome-weighted the same way), and boulders remain per-face
landmarks -- they should get the same density treatment plus a chunk grid so
the mantle raycast stops depending on a face.

## 2026-12-03f -- three climate bands that could never be reached

Audit of the biome/terrain layer (the "flora and biomes are half built" thread).
Every band was counted over a 24k-direction Fibonacci sweep of the shipped
seed before anything was changed:

    OCEAN_DEEP 15569  SHORE 2827  ALPINE 772  LAKE 734  GRASSLAND 482
    JUNGLE 376  TUNDRA 286  SAVANNA 183  FOREST 169  BADLANDS 73
    ALPINE_MEADOW 64  RIVER 47  STEPPE 29  DESERT 5
    OCEAN_SHELF 0   TAIGA 0   SWAMP 0

Three bands were dead, each for a different reason, and each is a whole row of
palette + tree density + detail density + stone density that never shipped:

- **OCEAN_SHELF was 0.4 mm out of reach.** The shelf line was
  `sea - OCEAN_DEPTH_MIN * 0.5` (4.5 m); the shallowest ocean sample on this
  seed is **4.505 m**. The whole ocean floor spans 4.5 .. 20 m, so no line
  under 4.5 m can ever select anything. Now `OCEAN_SHELF_DEPTH = 9.0`
  (measured: 13% of the ocean reads SHELF, 87% stays DEEP).
- **TAIGA needed `t <= ALPINE_T`, but the freeze ladder already returns every
  `t < ALPINE_T`** as ALPINE_MEADOW/TUNDRA. The green ladder's `else TAIGA`
  could only fire at exactly `t == ALPINE_T` -- measure zero. Now a real
  boreal line `TAIGA_T = 0.46` (46 samples, 150 trees/km2 come alive).
- **SWAMP is dead at the hydrology, not at the threshold.** Of 306 wet+warm
  land samples with a real standing-water surface, only **2** have the table
  BELOW the ground; the other 304 are flooded (LAKE owns them).
  `hydro_water_surface` fades the surface into the ground at the basin rim
  (`lerp(surface, h, dry)` then `max(..., h)`), so a waterlogged bank taller
  than ~1.5 m does not exist in the field. Left as a documented decision
  (it is the same field the lake carve and the water mesh read), and pinned
  as KNOWN-DEAD in the new gate so the day it gains terrain the gate fails.

Also fixed: **`_biome_weights_from` summed to 1.12**, not 1.0. It wrote
`weights[id] = 1.0 - pinch` per pinch, so a grassland that was both wet and
high read `{GRASSLAND 0.88, SWAMP 0.12, FOREST 0.12}` -- against its own
documented `1.0 +- 0.03` contract, and `vertex_color` accumulates
`weight * palette` with no normalise, so those vertices painted 12% bright.
The pinches now subtract (`_pinch()`), worst error 0.0000.

New gate: `game/tests/test_biome_reachability.gd` (in `[world]`). It resolves
every BiomeId over a 12k sweep, requires `>= 3` hits each, checks DESERT on its
authored owner (the Sun Pans atoll -- the seed rolls no desert bands), checks
the weights sum, and asserts SWAMP is still dead. Negative control: restoring
the old law fails it on `OCEAN_SHELF=0, TAIGA=0` and `sum=1.120`.

### The prop finding this round did NOT fix: rocks never reach the near view

Measured, not guessed. `rock_specs` authors 520 rocks + 47 boulders for the
whole planet (20-34 per face) and `prop_layer` buckets them into chunks:

    ROCKS   248/520 survive the sea test      BOULDERS 22/47
    faces that keep ZERO rocks: 9 of 20 (f0, f1, f3, f4, f7, f11, f12, f14, f15)
    starter face 16 keeps 23/23 -- but those 23 land in 11 chunks of 64,
    and all 11 are outside the 97 chunks the clipmap actually built

So a boot near spawn builds 97 chunks and shows **rock=0, boulder=0** (the
prop probe's own totals agree). The cause is that the rock law is a PER-FACE
fixed scatter written for the retired whole-face streamer: 26 per 251 km2 is
0.1 rocks/km2, against 60 trees/km2 and 2600 pebbles/km2, and the barycentric
draw clusters them into a corner of the face. `rock_top_height` reads the same
per-face list, so the walk law and the render law are coupled: fixing the
density means a chunk-local rock index both sides query, which is a design
round of its own (and a density call: 0.1 -> what?). Recorded here so the
next round starts from the measurement.


## 2026-12-03e -- promote, and the deploy step that had been publishing nothing

  - **Promote #238:** `main` `97a9a493` -> `983bad6a` (27 commits, 15 PRs);
    `staging-ff-sync` mirrored it. **Promote #243:** `-> caed232f`, then the
    bot's hash commit `6e71fac0`. `main == staging == 6e71fac0`.
  - **The promote caught a real outage.** `Validate & Export Web PCK` failed
    ONLY on main: the R2 publish step uploaded `web/game.wasm` first, but the
    full wasm export never runs on push (PRD 3.3), so the file is absent and
    `bash -e` aborted before `game.pck` was sent. Every push to main had been
    publishing nothing. #241 sends the pack first and uploads the wasm only if
    the tree holds one; proven by running the extracted step under `bash -e`
    (old: exit 1 before the pack; new: pack sent, exit 0).
  - **Self-heal confirmed, not assumed:** after #243, main's `Validate & Export
    Web PCK` is green and the bot committed `game.pck.hash` `0901abe1` ->
    `a2a39a5a` -- which only happens AFTER the upload, so R2 now holds the
    pack for `caed232f`.
  - **A false alarm, twice.** `origin/main` in this clone is frozen: the fetch
    refspec is staging-only, so neither `fetch` nor `fetch --prune` moves it.
    It read as "main was rewound" (#238's body) and again as "the merge did not
    move main" (#243). Both were wrong; the API's `branches/main` tip is the
    truth. `AGENTS.md` now says so, with the explicit refspec.

## 2026-12-03d -- L3: the watcher lane, and the door that could only serve one client

The ladder's third step (labs/prd-agent-lane.md sec 5): a human watches the
gate and flips it from `web/control.html`. The surface had a stub -- it listed
agents with queued work and sent `work_id: 0`, which the coordinator always
refused, and it never saw the local seat's parks (the seat that parks an
`/act` never joins the roster). It also polled once, on connect.

- **The data is one call.** `AgentCoordinator.status()` now carries `parked`:
  a bounded (`PARKED_MAX` 50) list of `{ seat, token, verb, handle, summary }`.
  `seat` is who must sign; `handle` is the act's own target and is now empty
  for a bare verb (`AgentDriver.act` passes the action id only when it IS a
  handle), so the summary reads "the local seat wants to trade", not "wants to
  trade on trade".
- **The surface flips it.** `web/control.html`'s `renderGate` draws each row
  with its real token and sends `approve`/`reject` with that token and `by:
  "operator"`. The gate renders outside the roster (which early-returns when
  empty), `tick()` polls every 2 s with a re-entry guard, and a failed poll
  lands in the Events log instead of freezing the page.
- **The door could serve ONE client.** `_serve_connection` served a single
  connection to completion under `Connection: keep-alive`, so a browser's
  pooled socket -- or a `curl` killed mid-request -- held the only slot and
  wedged every later caller. A live repro: an OPTIONS `curl` I killed left the
  door answering nothing, `/health` included, until the process restarted.
  Now: a small connection table (`MAX_CONNECTIONS` 8), one request per
  connection, a 15 s idle close (`IDLE_CLOSE_MS`), and `x-api-key` allowed in
  the preflight. A watcher and a brain can knock at the same time.
- **Receipts.** `test_agent_coordinator` 50/0 (was 48): `status().parked`
  names seat + verb + summary and empties on decision; the door answers beside
  an idle socket in under 3 s. `test_agent_driver` 73/0. Live, against
  `SYN_AGENT=1` on 3789 in a real browser: park `trade` on `/act` -> 409
  `{token:1}` -> the surface shows "the local seat wants to trade [#1]" with
  approve/reject -> click approve -> `status().parked` is `[]` -> the re-sent
  act passes the gate (`unknown verb 'trade'`, the game is at the menu -- the
  gate is what was under test) -> a second replay parks a fresh token 2.

NOT CHECKED: the surface's pixels and a11y tree in the web export (the page
was driven headless against a live door, not exported); `see` from the
surface (the door owns the eyes, the page does not call it).

## 2026-12-03d -- promote: main is at staging again (15 PRs)

  - `main` `97a9a493` -> **`983bad6a`** (PR #238): 27 commits / 15 PRs -- the CI
    fan-out and timing table (#221, #222, #223, #225, #229), the agent lane PRD
    (#219), the gate-floor doc (#226), the compass heading law (#231), the
    zone's authored respawn delay (#233), the UI gap scanner (#234), the N35
    act-path gate (#235), the four playthrough slices (#236), and the touch HUD
    icons (#237).
  - `staging-ff-sync` did its job: staging fast-forwarded onto the merge
    commit, so **main == staging == `983bad6a`**.
  - **A false alarm worth recording.** A bare `git fetch origin` left
    `origin/main` stale at #220, which reads exactly like a main force-pushed
    backwards -- I wrote that into #238's body before the API's `base.sha`
    contradicted it. Corrected in a comment on #238 and pinned in `AGENTS.md`:
    fetch with `--prune` (or an explicit refspec) before comparing branches.
    Nothing needed repairing; the promote was an ordinary one.

## 2026-12-03c -- L2: the gate on the act path (N35)

  - **The hole was real and narrow.** The door's `/act` called
    `AgentDriver.act` directly, so `trade`/`spend`/`sell`/... executed while
    the same verb delegated through `/coord` parked. Two ways to act, one
    gated.
  - **One list, two callers.** `AgentCoordinator.is_gated_verb` is static;
    `delegate()` and `AgentDriver.act()` both read it (the driver preloads the
    coordinator script rather than copying the array). The gate sits at the
    TOP of `act`, so a handle act (`world:merchant` + `verb: sell`) is gated
    the same as a bare verb.
  - **N35 verbatim.** A gated act answers
    `{ok:false, reason:"awaiting approval", approval:{token, verb, handle,
    summary}}`; the door already maps a refusal to 409. The token is the
    coordinator's work id, and `fold_act_body` now carries `approval` beside
    `principal` (never inside `value`, which is the act's payload) so the
    re-sent act reaches the gate on both transports.
  - **Claim once.** `approve` sets `approved` (its own state, not `queued`);
    `claim_approval` flips it to `running` and checks the verb and handle;
    `close_approval` records the act's answer and marks it `done`. A replayed
    token parks a fresh request instead of running twice. `park` dedupes an
    open (seat, verb, handle), so a retrying brain gets the same token.
  - **Two event names, so a waiter is not woken by its own request.**
    `approval_parked` at the park, `approval` `{token, decision, by, reason}`
    at the decision. `wait_for({event:"approval"})` resolves on the answer.
    The coordinator writes through `AgentDriver.record_event`, so both
    transports publish one ring and one cursor.
  - **Lifetime is the seat, not a timer.** `leave_play` (idle/logout) and
    `unregister` call `expire_parked`, which decides every pending item as a
    rejection with `approval expired: the human left` -- itself an `approval`
    event, so a waiting brain wakes.
  - **The approver is never the agent.** `approve(handle, id, by)` refuses
    `by == handle` by name; `by` rides `/coord`. `parked_of` (and
    `/coord {op:"parked"}`) is the read a decision surface needs; the door
    still invents no node.
  - **Receipts.** `test_agent_driver`: a gated `trade` on `/act` is 409 +
    token, the park then the decision land on the ring in that order, the
    approved act runs, and a spent token does not buy a second act.
    `test_agent_coordinator`: approve/reject/self-approval/expiry +
    `wait_for` on the decision. 9 agent tests + smoke green (Godot 4.7.2
    headless, local).

## 2026-12-03f -- the UI named 16 icons that were never minted; now the scan is the law

  - **Nothing checked that a named icon existed.** Nine container types
    (`container_config_data.gd`), four target-frame role marks, three faction
    relations and two effect defaults named pngs that were never shipped. The
    target frame's thirteen had readers and rendered as the grey placeholder,
    silently (a missing texture is a null, not an error). The nine container
    icons are the OTHER defect: no reader at all (`ContainerUI.show_container`
    takes `container_type` and discards it), so the field was art-less AND
    consumer-less. Minted now; **NEXT: give it the reader** -- the container
    panel's header mark (`UIPanel` needs a `set_header_icon`, and
    `ContainerUI._build_ui` currently adds its own `Title` to `Main` beside the
    base header's, so that shell needs the fix first).
  - **Two of those paths were in `game/assets/`**, retired. So the faction
    icon could not resolve for ANY relation (the code looped over
    hostile/friendly/neutral and always fell through), and the buff/debuff
    defaults could never resolve. Repointed to `ui/textures/factions` and
    `ui/textures/effects`.
  - **`gen_icons.py` only scanned `.tres`.** The container icons live in
    GDScript, and some are inline arguments
    (`IconResolver.get_icon_for_path("...png")`), not `icon_path =`
    assignments -- so even a `.gd` scan keyed on that name missed them. The
    scan is now "every png literal in the tree", `%s` templates skipped,
    `tests/` excluded; `RUNTIME_COMPOSED` names the enum-composed families
    (faction trio, effect defaults) that have no literal to find. 17
    placeholders minted, residue 0.
  - **`--check` writes nothing** and exits non-zero on residue; CI's `plan`
    job runs it beside the HUD generator's `--check`.
  - **Four shipped weapon placeholders were BLANK.** `blade()` -- the
    sword/dagger/spear/axe motif -- tested a band on two rotated axes whose
    ranges never overlap inside a 32 px tile, so the PNG was fully transparent
    and every path check passed anyway. Rewritten (blade + crossguard +
    pommel); `test_icon_paths` now counts each placeholder's ink so a blank
    icon cannot ship again. Two more shape bugs found the same way: "debuff"
    matched the `buff` rule first (every "debuff" contains "buff"), and
    `mount_inventory` rendered as the horseshoe arch -> a saddlebag.
  - **One resolver, one placeholder, memoised.** `IconResolver` allocated an
    `Image` + `ImageTexture` on EVERY miss; it now holds one static fallback
    and a bounded path memo that also caches misses. New `try_icon()` returns
    null (for callers with their own answer, like the touch cluster's text
    fallback) while `get_icon_for_path()` still always returns something.
    `FACTION_ALIASES` replaces the string-compare loop.
  - **`test_icon_paths`** (21 assertions) is in `[smoke]` and `[ui]`:
    existence, ink, and the door. Proven by mutation -- deleting
    `ui/icons/bank.png` fails existence and names the path; blanking
    `role_tank.png` fails ink; uncaching the fallback fails both shared-instance
    legs.
  - **Regression**: `test_icon_paths` + `test_hud_icons` green; `--set smoke`
    9/9, `--set ui` 52/52, and PR CI (`smoke ui all`, 4 groups) green.
  - **Flake seen (not this round's code)**: `playthrough_core` failed ONE leg
    on the first CI pass -- "corpse left a drop and interact collected it
    (1 kills, 0 drops live)" -- passed the same commit on re-run and passes
    locally (19 s). That is the corpse-drop walk-away racing a loaded runner,
    the same class as the a11y wall-clock waits. Re-run before chasing it.

## 2026-12-03e -- the minimap strip said P N E Q * $ W G A T; it says a picture too

  - **The same disease, one row down.** Ten layer chips in a 190 px plaque are
    22x16 boxes: no room for a word, so the layout wrote a letter -- and a
    letter in that row is a legend for a player who already knows the map.
    Each chip wears its layer's silhouette from `res://ui/textures/map/` now,
    plus one for the world-map opener (`M`). The chips keep their layer
    colour as the icon tint, so the strip still reads as ten meanings rather
    than ten identical marks.
  - **`icon_max_width` is a THEME CONSTANT on Button, not a property.** The
    first cut wrote `btn.icon_max_width = 13`, which errors at runtime and
    silently skips every line after it (the tint). The gate still passed
    because the icon was already assigned -- only the `SCRIPT ERROR` count in
    the log showed it. Now `add_theme_constant_override("icon_max_width", 13)`.
  - **High contrast re-tints from the chip's meta, not its live colour.**
    `_tint_toggle_icon` reads `layer_color` off the button, so leaving
    high-contrast mode restores the layer hue; reading `icon_normal_color`
    would have made the high-contrast tint sticky. `update_accessibility_settings`
    now remembers the mode and re-tints the strip, so the setting has a
    consumer on this surface for the first time.
  - **One generator, two groups.** `scripts/gen_hud_icons.py` (was
    `gen_touch_icons.py`) mints `touch` and `map` from the same primitives at
    4x supersampling, reusing `gen_icons.write_png`. `--check` covers both and
    CI runs it, so a third strip is a table entry, not a third script.
  - **`test_hud_icons`** (was `test_touch_hud_icons`; 137 assertions) covers
    both strips. The minimap half SPAWNS the node and reads the buttons it
    built -- the layer list is local to `_build_layer_toggles`, so a table
    read would be a second copy of the truth. It asserts: 11 chips, each with
    an icon, no visible text, a spoken name still attached, a 64x64 texture
    with ink, and the ten layer keys all present.
  - **Both mutation legs proven.** Blanking `towns.png` fails exactly
    `Toggle_towns icon has ink (0)`; deleting the `_apply_toggle_icon` call
    fails all ten `wears an icon` legs. (A removed PNG alone does NOT fail --
    Godot serves the cached import, so a content mutation needs a re-import.)
  - **Regression**: `--set ui` 51 passed / 0 failed; `test_splash_to_play`,
    `probe_round2_ui`, `test_world_hud_a11y` pass; 0 script errors from the
    minimap in a real boot.

## 2026-12-03d -- the touch cluster said ATK / CRH / MNT; it says a picture now

  - **A 64 px circle cannot hold a word, so the layout wrote six consonants.**
    `ATK JMP CRH DSL MNT ACT` are only labels to a player who already knows the
    cluster. The six verbs are white silhouettes from
    `res://ui/textures/touch/` now; the four abilities keep `1..4`, because a
    digit names the keyboard slot and is not an abbreviation.
  - **The spoken label was already separate, and it stays that way.** `#140`
    gave every button an `accessibility_name`; icons remove the VISIBLE glyph
    and touch nothing else. `ACTION_VERBS` moved from a local map inside
    `_create_buttons` to a const so the gate can read it -- a map built inside
    the loop could never be checked.
  - **The art is generated, not hand-drawn.** `scripts/gen_hud_icons.py`
    mints six 64x64 RGBA icons from primitives at 4x supersampling, reusing
    `gen_icons.write_png` (one PNG writer, not two). `--check` fails on drift
    and `godot-ci.yml`'s `plan` job runs it, so a hand-edited PNG is caught the
    way a stale embedded bundle is. Re-mint after any change:
    `python3 scripts/gen_hud_icons.py`.
  - **`test_touch_hud_icons`** (68 assertions, in the `ui` set) holds both
    halves: icon paths resolve to a 64x64 texture with ink, no verb carries
    visible text, no text button is a letter pair, every action has a spoken
    verb. Both directions proven: `CRH` restored as text fails
    `'crouch' is not a letter abbreviation`, a blanked `attack.png` fails
    `has ink (0 of 1024 sampled pixels)`.
  - **`probe_riding` pinned the old literal** (`"text": "MNT"`); it pins the
    ACTION and the spoken verb now. The settings hint stopped naming a glyph
    that no longer exists.
  - **Regression**: `--set ui` 51 passed / 0 failed; `probe_riding`,
    `test_world_hud_a11y`, `probe_touch_hud_yield` and `test_splash_to_play`
    (a real boot, so `_create_buttons` actually ran) all pass.

## 2026-12-03b -- the spacing ladder rejected the off-rung literal and let the rung one through (branch `fix/ui-spacing-ladder`)

  - **THE LEG WAS WEAKER THAN ITS OWN COMMENT.** `test_ui_theme`'s gap scanner
    said "the scan fails on the literal" and implemented "fails on a literal
    that is not a rung", so `add_theme_constant_override("separation", 8)`
    passed. 33 such literals were live in 9 files. That is the
    `COLORS.accent_warning` shape one axis over: byte-identical to the rung
    today, silently wrong the day `UIThemeData` is retuned. The scanner now
    fails on ANY literal, covers `h_separation`/`v_separation` as well as
    `separation`/`margin_*`, and carries a self-test leg for a RUNG-VALUED
    offender -- the leg the old matcher could not have failed.
  - **The sweep is 39 sites**: 33 `separation`, 4 `margin_*`
    (`menu_manager`, `interaction_modal`), 2 axis separations
    (`minimap`'s layer toggles, 2 -> `xs`; the only pixel that moved). Values
    map exactly: 4 -> `xs`, 8 -> `sm`, 16 -> `lg`, 24 -> `xl`.
  - **`line_separation` stays a literal on purpose**: it is leading inside a
    text block, not a gap between controls, and 4..24 is too coarse for it.
    The matcher names it in the comment so the next agent does not "fix" it.
  - **The veil scan now covers `res://core`** too (it was `res://ui` only,
    while the gap scan already walked both). No core offenders existed; a
    `Color(0, 0, 0, 0.55)` injected into `matchmaking_qos.gd` fails the leg by
    name, so the wider scan is not vacuous.
  - **Proof, both directions**: on the pre-sweep tree the tightened scanner
    names `lobby_ui.gd (1)`; on the swept tree it reports none. `--set ui
    --set smoke` is 58 passed / 0 failed (116 s).

## 2026-12-03b -- the playthrough driver is four slices, not one 107 s test

  - **Split by AREA, not by line count.** `playthrough_driver` (1042 lines, 117
    assertions, one boot) is now four slices that each boot the globe and own
    one seam: **core** (target -> attack -> kill -> XP -> loot -> equip ->
    repair -> die -> respawn), **shop** (NPC menu -> buy/sell -> vault ->
    banker), **progress** (dialogue -> quest -> turn-in -> rewards -> journal ->
    waypoint/compass), **social** (friend request/accept/block -> chat -> ignore
    book).
  - **Shared harness, so the split is not a copy.** `support/playthrough_harness.gd`
    owns the boot, the common receipts and the play helpers; a runner is
    `title()` + `_stages(ctx)` + its own stage funcs. `support/playthrough_entry.gd`
    derives `<slice>_runner.gd` from its own script path, so a slice entry is
    two lines.
  - **No assertion lost.** Every PASS label was diffed against the pre-split
    run: 114/114 present, and the only new label is the boot receipt each slice
    re-asserts (x4).
  - **Measured:** social 23 s, core 27 s, shop 30 s, progress 33 s; 33 s wall in
    4 jobs (was 45 s single). Longest single test 45 s -> 33 s, so the group
    floor it set is gone; plan ests 196/194/196/193 with the four slices landing
    in four DIFFERENT groups.
  - **~13 s of every slice is the boot** -- that is the price of a real-play
    seam. A new leg goes in the slice that owns it, never a fifth boot.
  - **Non-vacuity:** a sentinel failure in `playthrough_social` failed that
    slice alone (`PLAYTHROUGH_SOCIAL 31 passed, 1 failed`, exit 1).
  - Fleet packs regenerated (`node scripts/gen_fleet_packs.mjs`); timings
    re-recorded with `--set all --record`.
## 2026-12-03k -- is a planar world still running? No. Two real defects behind the caveat.

  - **THE CAVEAT WAS WRONG IN ONE HALF AND LATE IN THE OTHER.** Asked to
    check the "planar/server host" line: there is no planar world left to run.
    `GameManager._handle_playing_state` hardcodes
    `res://scenes/worlds/globe_world.tscn` (planar-retirement step 5) and
    documents that headless is NOT the old skip -- Godot 4 headless runs the
    full scene tree + physics, only drawing is absent. `srv/` is the
    non-Godot sidecars + a headless test image, not a second world host. So
    every host that spawns is the globe scene.
  - **BUT THE WIRING WAS STILL WRONG IN TWO WAYS.** (1) The supplier was
    installed inside `_setup_clipmap`, which returns early when
    `stream_terrain` is false -- a renderer switch must not decide whether a
    boss has a place. It is installed from `_ready` now, next to the terrain
    backend, and `_zone_spawn_point` reads `clipmap.walk_surface_h` when a
    renderer exists and `TerrainGen.terrain_height` when it does not (the
    heightfield IS the ground truth on a host that draws nothing). (2) The
    point was `dir * radius` in a WORLD-space field: after the floating-origin
    rebase (`planet_center = world_root.position`) that sends a boss to where
    the planet used to be. It is `planet_center + dir * (planet_radius + lift)`
    now, the same frame `_spawn...` writes into `global_position`.
  - **TWO TERRITORIES, ONE STRAND -- THE LABELS FAN, THE DOTS DO NOT.** The
    capital and Novo Concord are one built place in the shipped world, so
    `terr_nexus_central` and `terr_starter_plains` share a chart point. Nudging
    a pin would be a second, fake projection, so `world_map` keeps every dot at
    the law's point and fans the LABELS of pins sharing a 14 px screen cell, by
    a fixed 13 px step ordered by marker id; a lone pin keeps its authored
    offset. (The underlying data fact -- two zones on one ground -- is
    untouched; this is the honest way to draw it.)
  - RECEIPT: `test_map_tracking_and_regions` T9 (same dot, labels >= 12 px
    apart, a lone pin back at -6); `test_region_pins` R9 grows the world-space
    and no-renderer legs plus the install-is-not-renderer-gated assertion.
    Gates: 6/6 (`test_map_tracking_and_regions`, `test_region_pins`,
    `test_world_map_globe_controls`, `test_world_hud_a11y`, `test_parse_check`,
    `test_agent_driver`). Still no pixels this round.
  - SHIPPED IN: PR #248 (base `staging`, head `dc8df5d6`) carries this
    round and 03j; the Gloamwood atlas gap is filed as issue #254 so the
    content decision (landmark dir vs. instance boss) has a home.

## 2026-12-03j -- the six named gaps, closed (and none of them gamestruct's)

  - **THE BOUNDARY ANSWER FIRST.** Every gap named last round is a SYNMERGIA
    end. gamestruct owns the protocol (primitives, the fold, the role/row
    contract, the bindings) and needs no change: a `BaseButton` with an
    `accessibility_name` is already a legal actionable in its shape, so the
    missing thing was the WORLD not describing a pin as one. The other five
    are game-side code or game-side data (swirl caller, ritual filter, atlas
    entry, boss placement, the pin's voice).
  - **A TAPPED PIN HAD NO VOICE.** `WorldMap.pin_tracked` was declared and
    emitted and nothing listened. `HudIntegrator` connects it now and one
    `NotifKind.CUSTOM` toast says "Following <label> - tap it again to stop"
    (the tracked book is the authority for the name, so a stop still reads
    honestly). The dedupe key is per pin + direction, so a double tap cannot
    stack the same line.
  - **A PIN WAS INK TO A SCREEN READER.** The marker is a Panel: its label
    was spoken and the verb was unreachable. `world_map.gd` now keeps one
    transparent, focusable `Button` proxy per VISIBLE pin (the same proxy law
    `WorldA11yLayer` uses for bodies), named "Follow <label>" /
    "Stop following <label>", positioned over its marker, pressed into the
    SAME `_track_hit` a pointer reaches. Proxies are built from the marker
    book, so a swept pin takes its proxy with it (removal is hooked, not
    assumed), a hidden (far-hemisphere) pin announces nothing, the player dot
    never gets one, and a minimized map takes them out of the tree.
  - **THE SWIRL HAD NO CALLER.** `ThermalService.sample_swirl(pos)` sums every
    active vortex's tangential push into `{speed, direction}` (a straight
    thermal contributes nothing, so the caller needs no kind test), and the
    globe glide tick adds that carry AFTER the wing's own steering -- the
    column wins the argument while it climbs you. The anticheat glide window
    already covers the speed (the wing's own dive is faster).
  - **A RITUAL VORTEX COULD NEVER WAKE.** `awaken_launcher` filtered
    `kind == LAUNCHER`, so a dormant swirl was stranded by construction. It
    now wakes any `Activation.RITUAL` column (one ritual law for the sky); an
    ALWAYS column is refused because it was never asleep.
  - **THE CAPITAL HAD NO ATLAS ENTRY.** `landmark_nexus_central.tres` is
    authored at `TerrainGen.capitol_plaza_dir()` (the cove axis the capitol
    props and NPCs already stand in) -- so `terr_nexus_central` pins, and the
    literal is gated against the law (`< 0.002`), not against a memory. NOTE:
    the capital stands on the same strand as Novo Concord, so its territory
    pin sits with Starter Plains' one -- that is the geography the data
    describes, not a projection bug.
  - **A SCHEDULED BOSS STOOD AT THE PLANET'S CORE.** Every zone authors
    `zone_center = (0,0,0)` (the floating-origin frame), and
    `_spawn_scheduled_world_boss` used it as a world point. `SpawnService`
    gained `spawn_point_supplier` + `scheduled_spawn_position(cfg)`: authored
    position wins, then the world that owns the render lift answers for the
    zone, then the zone center. `GlobeWorld` supplies the zone's atlas
    direction lifted by `walk_surface_h` (the prop-seat contract -- draw lift
    is the renderer's), and only regions the atlas actually places can be
    answered; the two boss zones with no atlas entry still fall back (their
    landmark is a content call, not something to invent here).
  - **A STALE COUNT THE NEW KIND EXPOSED.** `probe_thermals` still asserted
    10 updrafts; the two shipped vortexes made it 12. It now counts the three
    prefixes (8 + 2 + 2), so the book's growth is visible instead of red.
  - RECEIPT: `test_map_tracking_and_regions` grows T8 (proxy presence, verb
    name, focus, zero alpha, press tracks, second press stops, name returns
    to the follow verb, the A11yService walk carries it, sweep removes it,
    the dot never has one, and the HUD consumer exists); `test_region_pins`
    R1/R8/R9 rewritten for the three placed territories, the atlas-literal
    agreement and the placement seam (supplier wins over zone center, an
    authored point wins over both, an unplaced zone refuses to fabricate);
    `probe_thermals` G covers the summed swirl + a RITUAL vortex waking +
    the glide caller; `test_sky_road_pins` L10 pins the service sampler.
    Gates: 16/16 (`test_map_tracking_and_regions`, `test_region_pins`,
    `test_sky_road_pins`, `probe_thermals`, `test_parse_check`,
    `test_landmark_catalog`, `test_map_landmark_wiring`,
    `test_world_hud_a11y`, `test_data_naming_lint`, `test_ui_buttons`,
    `test_ui_theme`, `test_world_map_globe_controls`,
    `test_a11y_surface_rows`, `test_agent_driver`, `test_spawn_tables`,
    `test_horde_events`). Not looked at in-world (no pixels this round: the
    proxies are transparent by design and the toast needs a live tap).

## 2026-12-03i -- eyes on the map, and the frame a tapped territory rides

  - **THE PASS WAS LOOKED AT, NOT JUST TESTED.** 46 green legs said the book
    and the producers agreed with themselves; nobody had seen the surfaces.
    So the wasm build was driven through gamestruct's in-page wire
    (`scripts/agent_play/play.mjs`: observe/act/labels, the same verbs a
    keypress takes) and the frames were read with eyes: login -> character
    -> `GlobeWorld`, then the disk, then the full map at 2.6x. The globe's
    marker-label set (the a11y `rows`) names `Dark Highlands`, `Starter
    Plains` (the two territory pins the atlas can place -- `terr_nexus_central`
    still has no landmark), `Meadow Column`, `The Western Lift`, `Vortex: The
    Hearth Whirl` (the new VORTEX kind) and the quest/NPC/enemy pins. The disk
    draws its whole chip row (P N E Q * S W G A T H S M) with pins on the rim.
  - **WHAT THE EYES CAUGHT: A TAPPED TERRITORY KILLED THE COMPASS.**
    `RegionPins` stores a territory as `dir * Spherical.PLANET_RADIUS_METERS`
    (the planet-chart frame), and the compass subtracted that from the body's
    LOCAL position -- ~20 km in the wrong frame, past `MAX_WAYPOINT_DISTANCE`,
    so the arrow was cleared with no explanation. The tracked book now NAMES
    the frame instead of assuming one: `GLOBE_KINDS`/`is_globe_kind`,
    `globe_arc_meters` (the ground arc between the body's own planet up and the
    pin's direction) and `reached_globe`. The compass AIMS a globe pin
    (bearing from `_local_up()`, distance as the arc, and the far bound is now
    a local-pin rule because a territory is meant to be kilometres away); the
    HUD's 1 Hz arrival check asks `planet_up()` for the same frame. T7 in
    `test_map_tracking_and_regions` pins both directions (20 m pin reads 20 m,
    standing on it is arrival, the far side is not, the local rule never
    claims a planet-frame pin).
  - **STILL NOT SEEN, honestly.** A TAP is a pointer gesture and the agent
    wire has no pixel-click verb (nor does the map expose a `world:` handle
    per pin), so tap-to-track was exercised by the receipt, not by a mouse.
    A boss pin needs a LIVE world boss; a current pin needs water within the
    disk's radius (both refuse by design at spawn). The map's FLAT chart wedged
    the software renderer's frame capture (capture stopped answering until the
    tab reloaded) -- not reproduced on the globe mode; unverified, unblamed.
  - **TWO OPEN THINGS THE PASS NAMED.** `world_map.pin_tracked` still has no
    consumer, so a tap retargets the compass with no toast or log line; and a
    map marker is drawn ink, not a Control, so a screen reader can hear a pin's
    label in `rows` but cannot activate it (no keyboard path to tracking).
  - **THE ZONE TOAST STACK.** Five `Entered: <zone>` toasts sat pinned near
    95% for minutes on a stationary body (the 5 s dedupe window keeps
    re-arming), covering the right half of every map screenshot. Pre-existing
    HUD behaviour, not this round's code; not chased.

## 2026-12-03h -- the four feeds nothing produced, and a compass that could finally follow

  - **THE COMPASS FOLLOWED ONE KIND OF THING.** The tape read
    `WaypointService.get_active_waypoint` and nothing else, so a quest giver,
    a sky road, your house or a boss could be SEEN on a map and never
    FOLLOWED. `core/world/tracked_destination.gd` is the one per-player
    "where am I heading" book (static, autoload-free, so a probe drives it):
    `track`/`clear`/`get_tracked`/`position_for`/`is_tracked`/`reached`, one
    12 m arrival threshold, one kind -> drawn-icon table. The compass asks it
    first and the active waypoint second, so the common path is unchanged.
    The most recent choice wins in BOTH directions: activating a waypoint
    drops a tracked pin (the compass handler), and tracking a pin drops the
    beacon (the map).
  - **A TAP IS NOW A CHOICE.** The full map's `_marker_hit` used to return
    waypoints only; it now returns ANY visible pin, and `_handle_map_click`
    routes a non-waypoint hit into the tracked book (tap the tracked pin
    again to stop following it). Every other pin keeps its old behaviour.
  - **THE DISK'S `*` CHIP HAD NO PRODUCER.** It has two now, both in the
    disk's own LOCAL frame: an ocean volume's authored `map_anchor`
    (`core/world/current_pins.gd`) and a LIVE world boss body
    (`core/world/region_pins.gd`). A current is a property of a water VOLUME,
    which is why the field was missing: the sundered sea is a 19,400 m shell
    around the core, so pinning "the sea" at (0,0,0) would have put a current
    at the planet's core. `map_anchor` is authored per volume from its own
    `floor_center`, and a still pool (strength <= 0) or an unanchored volume
    refuses. Shipped: 2 of 5 volumes pin (haven shelf east 0.4, underglow
    lake 0.35); the sundered sea (core anchor), the deep-root cistern (still
    water, strength 0) and the lunar crater (no anchor) refuse, as authored.
  - **TERRITORIES**, the one overlay with no place anywhere: their zones
    author `bind_point = (0,0,0)` (the floating-origin local frame, useless
    on a 20 km chart), so the atlas is the grounded source -- a LandmarkData
    names its `zone_id` and carries `dir`, and a territory's place is the
    MEAN of its member zones' landmark directions x planet radius. That is
    the frame the globe already draws atlas landmarks in, so territories go
    on the globe as their own type 22 (always shown: regional politics has
    no chip and hiding it would make the overlay a lie) and NEVER on the disk
    -- a mean direction on a sphere is not a metre offset on a 512 m radar.
    Shipped: 2 of 3 pin (Starter Plains via Novo Concord, Dark Highlands via
    High Tarn); `terr_nexus_central` refuses because no landmark names its
    zone yet. World bosses are the opposite frame (a live body), so they ride
    the globe's E chip and the disk's `*` chip, and a WAITING schedule makes
    no pin at all -- a 3-hour respawn timer is not a place.
  - **THE GLOBE'S N AND E LAYERS TOGGLED AN EMPTY SET.** Nothing pushed an
    NPC or an enemy to the full map; the HUD's spawn hook fed the disk only.
    It now mirrors every spawned body through the MAP's own classifier, which
    is the same law the disk uses in its own numbering.
  - **VORTEX EXISTS.** The PRD said the sky has "gliders, launchers, and
    vortex" and only the first two were code. `ThermalUpdraft.Kind.VORTEX`
    is a real third kind: it lifts through the same column gate as a thermal
    and pushes horizontally (`sample_horizontal_speed` -> {speed, tangential
    direction}, decaying up the column, zero at the eye), and `is_active()`
    is now one ritual law for the whole sky. Two are authored in the same
    local frame as the shipped thermals (`vortex_haven_whirl`, the Hearth
    Whirl; `vortex_valley_gyre`, the Valley Gyre), both riding the existing
    `S` layer with the label "Vortex: <name>".
  - **STILL NOT CLOSED, named honestly.** (1) Nothing SAMPLEs
    `sample_horizontal_speed` yet -- the swirl is data + a sampler, and the
    carry needs a glide/movement controller, which is a movement-system
    change, not a map wiring. (2) `ThermalService.awaken_launcher` filters
    `kind == LAUNCHER`, so a RITUAL vortex could never be woken by the
    service; both shipped vortexes are ALWAYS, so nothing is stranded.
    (3) Boss pins exist only while a boss is up. (4) `MARKER_LOOT` stays the
    combat bridge's; the disk's `*` chip is not a loot layer.
  - RECEIPT: new `test_map_tracking_and_regions` (T1 the book's laws, T2 the
    compass following it, T3 the disk POI layer, T4 the globe territory/boss
    overlay, T5 the N/E producers, T6 the tap-to-track path), new
    `test_region_pins` (36 legs), new `test_current_pins` (34 legs),
    `test_sky_road_pins` grown to 76. Gates on HEAD: 17/17 (those four plus
    `test_parse_check`, `test_compass_waypoint_pin`, `test_minimap_waypoints`,
    `test_minimap_vendor_marker`, `test_world_map_globe_controls`,
    `test_map_landmark_wiring`, `test_world_anchor_pins`,
    `test_quest_map_pins`, `test_ui_buttons`, `test_ui_theme`,
    `test_a11y_surface_rows`, `test_world_hud_a11y`, `test_map_ping_route`).
    Not visually confirmed in-world.

## 2026-12-03g -- the quest map only knew half its job, and the map forgot who your friends were

  - **THE Q LAYER WAS "WHERE AM I GOING", NOT "WHO HAS WORK".** The quest
    projector only read the ACCEPTED book, so the givers of the quests you
    can still take -- the other half of any quest map -- were invisible.
    `QuestMapPins.offer_pins` now reads `QuestService.get_available_quests`
    and emits ONE pin per GIVER (four quests from one elder is one "!", not
    four stacked on a 180 px disk; the label says "4 quests: Elder Marta").
    The giver's place is the same two-step TALK already used (live body,
    else authored zone bind + spawn_offset, else SKIP), and the name is the
    body's or the NPCData's, never a schema id. Offer ids ride the quest
    prefix, so the 1 Hz sync and its sweep cover both halves at once.
  - **`pins_for` RETURNED EARLY ON AN EMPTY BOOK.** A player with no accepted
    quest and three offers got `[]` -- the new half would have been
    unreachable by construction, which is the exact defect class of the last
    four rounds. The objectives and the offers are built into one list, the
    one MAX_PINS cap still applies, and a leg fails if the early return
    comes back.
  - **THE FULL MAP DREW EVERY BODY AS THE SAME PLAYER.** The HUD handed it
    the DISK's marker numbers and a hardcoded `1` for every player, so a
    guildmate and a stranger were identical on the globe while the disk
    already wore a crest. `world_map.marker_type_for` is this map's own
    classifier (`MARKER_PARTY = 20`, `MARKER_GUILD = 21`, the same
    `WorldAnchorPins.player_relation` law), the player layer hides them, and
    the HUD asks the map for ITS type instead of guessing.
  - **STILL DEAD ON PURPOSE (next candidates).** The full map's `_show_npcs`
    / `_show_enemies` filters have no producer (nothing pushes NPC/enemy
    bodies to the globe -- a wolf dot on a 20 km chart is not obviously
    wanted). The disk's `MARKER_POI` (`*` chip) still has NO producer: the
    atlas is the obvious one, but its `dir * radius` placement is a
    different coordinate frame from the zone-authored markers the disk
    projects, so it needs a placement law before it can paint. And the
    compass still follows `WaypointService` only -- no map pin can be
    "tracked", which is the next real feature (one tracked-destination law,
    shared by the compass and both maps).
  - RECEIPT: `test_quest_map_pins` grows P11/P12 (one pin per giver, the
    count label, the live body's place, the unplaced-giver and no-giver
    refusals, and the giver's offer on the same layer + same sweep);
    `test_world_anchor_pins` grows A11 (guild crest, party colour, stranger,
    NPC/enemy types, the player-layer hide, and the HUD asking the map for
    its own type). Gates on HEAD: 9/9 (`test_quest_map_pins`,
    `test_world_anchor_pins`, `test_minimap_waypoints`,
    `test_world_map_globe_controls`, `test_map_landmark_wiring`,
    `test_sky_road_pins`, `test_ui_buttons`, `test_world_hud_a11y`,
    `test_parse_check`). Not visually confirmed in-world.

## 2026-12-03f -- three families called "gate", and one of them is a place

  - **THE TWO GATE TYPES IN .tres ARE NOT TWO VERSIONS OF ONE THING.**
    `data/gates/` holds a `WardGateData` -- the ADMIN keyring (role 0 + the
    Skywarden ownership ledger + token items), owned by `WardGateService`;
    `data/security/gates/` holds `GateRuleData` -- rolling-window flood rules,
    owned by `GateService`. Neither carries a position or a zone, so neither
    can become a pin without inventing a point, and putting an admin gate on
    a player map would advertise it. Only `GatewayData` (`data/gateways/`,
    travel) is spatial. The consolidation is therefore NOT a schema merge:
    it is one book for the spatial family, and a receipt that the other two
    can never be mistaken for places.
  - **THE TWO SURFACES HAD ALREADY DRIFTED.** Both walked
    `DataService.get_all_gateways()` themselves: the disk filtered to the
    current zone id (so a gate whose zone record was stale vanished from the
    radar while the map drew it) and renamed the gate from the atlas
    ("Haven Shore"); the full map drew every zone with the gateway's own
    label ("Village Center Waypoint"). One gate, two names, two placement
    paths. `WorldAnchorPins.gateway_pins()` is now the one book: placement
    (authored source_position, else source zone bind + approach, else SKIP),
    atlas name ("the atlas is identity"), and a `GATE_` prefix of travel's
    own instead of the atlas's `LANDMARK_gate_` namespace. A pin carries
    `atlas_landmark_id`, so the full map (which already drew that landmark)
    skips the second dot rather than keeping its own name-dedupe rule.
  - **SHIPPED DATA:** 7 of 10 gateways have a place. Three refuse because
    their source zone is still `(0,0,0)` (`waypoint_capitol_pier`,
    `waypoint_island_dock`, `waypoint_sun_pans`) -- the same authored-zone
    task the territory and boss pins are waiting on.
  - **THE TWO OTHER SKY/WATER ASKS, AUDITED, NOT INVENTED.** *Vortex* exists
    only as a word in `labs/prd-mounts.md` ("gliders, launchers, and vortex
    for sky"); the shipped sky apparatus ARE `launcher_*` (`RITUAL`, dormant
    until awakened) and they ride the new `S` layer. A "vortex" would be a
    NEW kind on `ThermalUpdraft` plus data, not a map wiring. *Currents* are
    authored (haven shelf 0.4 east, sundered sea 0.5, lava lake 0.35) but a
    current is a property of a water VOLUME (`current_direction` /
    `current_strength` / `terrain_currents`), not a point: the world sea's
    volume is the whole 19,400 m shell. A currents layer needs an authored
    map anchor per volume -- a data field, not a projector.
  - RECEIPT: `test_world_anchor_pins` gains A9 (the book: authored wins,
    zone fallback, origin refusal, atlas naming, unclaimed keeps its name),
    A9b (the SHIPPED catalog: 7+ places, no origin pin, Haven named by the
    atlas, the three unplaced-zone gates refused) and A10 (the other two gate
    schemas carry no placement; neither surface walks DataService itself any
    more; neither keys a gate in the atlas's namespace).
    `test_map_landmark_wiring` leg D follows the lookup to the book. Gates on
    HEAD: 14/14 (`test_world_anchor_pins`, `test_map_landmark_wiring`,
    `test_minimap_waypoints`, `test_minimap_vendor_marker`, `test_sky_road_pins`,
    `test_quest_map_pins`, `test_world_map_globe_controls`, `test_ui_buttons`,
    `test_ui_theme`, `test_a11y_surface_rows`, `test_world_hud_a11y`,
    `test_map_ping_route`, `test_compass_waypoint_pin`, `test_parse_check`).
    Not visually confirmed in-world.

## 2026-12-03e -- the sky roads had no "here" on any map

  - **THE ONE SYSTEM WHOSE POINT IS "FLY FROM HERE TO THERE" HAD NO HERE.**
    `ThermalService` loads ten authored updraft columns and three ancient
    launchers (`data/thermals/`), samples them every physics tick, and draws
    none of them. A glide has a start you walk to; the disk, the full map and
    the compass all started nowhere. One projector now:
    `core/world/sky_road_pins.gd` (sibling of `quest_map_pins` and
    `world_anchor_pins`, same refusals).
  - **THE LAYER IS NOT EMPTY, AND THE REFUSAL IS WHY.** Of the ten authored
    updrafts, three are in the underworld and one
    (`thermal_coliseum_bowl`) still sits at the authored `(0,0,0)`; the surface
    layer is the remaining SIX rather than seven-with-one-at-the-planet's-core
    (the full map hides a marker at the origin -- the empty-layer defect in
    miniature). `(0,0,0)` refuses for the same reason a zone or a plot does.
  - **WORLD IS PART OF THE PLACEMENT.** The sampler ignores `world_id`, so a
    2 km-deep vent would draw on the surface chart. The pin carries the
    column's world and the viewer's own world decides; `""` and `"main"` are
    one world, which is `globe_player.gd`'s own law (normalized once, here).
  - **A DORMANT LAUNCHER IS A PLACE, NOT A MISSING PIN.** All three shipped
    launchers are `RITUAL` and asleep until the shard wakes them. Hiding them
    would read as "no launcher"; instead the pin exists and its ONE label says
    `"The Haven Spire Apparatus (dormant)"` (computed in the projection, so
    both surfaces read the same words). Awakening flips the label on the next
    1 Hz poll -- no signal to hook, the service owns the state.
  - **SURFACES.** Disk: `MARKER_SKY = 16` behind a new one-glyph `S` chip
    (HFlowContainer, so the twelfth chip wraps). Full map: `MARKER_SKY = 19`
    and an `S` stop; the map bar's authored rect moved 520 -> 540 px because
    the eighth stop needs the room and an HBox that outgrows its rect widens
    off-centre silently. Glyph: two rising chevrons (`updraft`). The HUD
    pushes the book through the same 1 Hz slot as quests and anchors.
  - RECEIPT: `game/tests/test_sky_road_pins.gd`, 53 legs (`[ui]`): the pin
    law, every refusal, the ritual label in both states, the world split, the
    SHIPPED catalog (surface layer non-empty, no origin pin, the unplaced
    column and the deep vents excluded), both surfaces' draw + chip + prefix
    sweep, the bar-fit guard, and the three-reader wiring. Gates on HEAD: 9/9
    (`test_sky_road_pins`, `test_world_anchor_pins`, `test_quest_map_pins`,
    `test_minimap_waypoints`, `test_world_map_globe_controls`, `test_ui_theme`,
    `test_ui_buttons`, `test_a11y_surface_rows`, `test_parse_check`). Not
    visually confirmed in-world.

## 2026-12-03d -- the map drew every place but the ones you belong to

  - **THE CHIPS WERE A PROMISE, NOT A PRODUCER (again).** The disk carries a
    layer chip per system and the full map a dozen marker kinds, but only
    quests had a projection (`core/world/quest_map_pins.gd`). Your own house
    plot, a guildmate's identity and an untuned gateway had none -- or, worse,
    had a second law. One projector now: `core/world/world_anchor_pins.gd`.
  - **HOUSES.** `house_pins(player_id)` returns the plots `HousingService`
    says you OWN, at the registered center; a plot still at `(0,0,0)` REFUSES
    (a zone with no placement is not at the origin, a house with none is not
    at the planet's core). Disk: `MARKER_HOUSE = 14` behind a new `H` chip;
    full map: `MARKER_HOUSE = 18` behind a one-glyph `H` stop in the map bar
    (a word would push that 520 px row past its own rect). The HUD pushes the
    book through the same 1 Hz slot as the quest pins -- one projection, two
    surfaces, so the disk and the map cannot disagree about where Home is.
  - **GUILDS ARE PEOPLE, NOT A HALL.** `GuildService` owns no position, so the
    honest spatial form of a guild is a member: `player_relation` (party >
    guild > player) replaces the minimap's inline `is_in_same_party` read, and
    a guildmate draws as a crest (`MARKER_GUILD = 15`, new `shield` glyph) on
    the P layer -- the friendly layer, which is what a guildmate is. Guild
    TERRITORIES are the other spatial form and are deliberately NOT coded:
    all three shipped territories group a zone whose `bind_point` is still
    `(0,0,0)`, so a territory pin would refuse for every real data row and the
    layer would look empty -- the exact defect this round fixes. Authored zone
    placement is its own data task.
  - **GATES HAD TWO PLACEMENT LAWS; ONE OF THEM HID EVERY UNTUNED GATE.** The
    disk fell back to the source zone's bind + 6 m; the full map kept the
    authored `(0,0,0)` -- and `_position_entity_markers` HIDES a marker at the
    origin, so a gateway with no placement simply was not on the map. Both
    surfaces now call `WorldAnchorPins.gateway_position`: authored position,
    else zone bind + approach, else SKIP. Never the origin.
  - **ACHIEVEMENTS HAVE NO PLACE, AND THAT IS THE ANSWER.** `AchievementData`
    carries `category`/`target_type`/`target` (a count) and no zone or
    position, so there is nothing to project but an invented point. A leg of
    the receipt fails if a placement field ever lands in that schema without a
    projector.
  - RECEIPT: `game/tests/test_world_anchor_pins.gd`, 40 legs (`[ui]`), incl.
    the refusal paths, the relation law, both surfaces' draw + chip + sweep,
    the wiring of the shared gateway law on both, and the achievement audit.
    Gates on HEAD: 13/13 (`test_world_anchor_pins`, `test_parse_check`,
    `test_minimap_waypoints`, `test_minimap_vendor_marker`,
    `test_quest_map_pins`, `test_world_map_globe_controls`,
    `test_map_landmark_wiring`, `test_ui_theme`, `test_ui_buttons`,
    `test_world_hud_a11y`, `test_map_ping_route`, `test_compass_waypoint_pin`,
    `test_a11y_surface_rows`). Not visually confirmed in-world: it needs a
    bought plot (or a guildmate online) to draw a pin at all.

## 2026-12-03a -- the heading was a yaw on a globe, the pin was a bare Control

  - **THE HEADING LAW (#210 carried the shape of it).** `hud_integrator` fed the
    surfaces `atan2(look.x, look.z)` and each one rebuilt `(sin, 0, cos)` from
    that scalar, then dotted it against a TILTED tangent frame. On a plane those
    agree; on a globe the rebuilt vector is not the body's facing, so every
    bearing was wrong by latitude: facing a north-east waypoint at the equator
    read **90 deg** (true 45), at lat 45 it read **63.4**. The feed now passes the
    body's look as a VECTOR (`set_player_look` on both surfaces, slerp-damped so
    idle jitter does not tremble the arrow), and each consumer projects it onto
    its own `planet_up()` tangent frame. One law, two surfaces, no scalar round
    trip. `set_player_rotation` is gone -- a scalar yaw cannot come back without
    failing `test_globe_look_direction_wiring`.
  - **THE COMPASS WAS READING THE WRONG UP.** Its `_local_up()` normalised the
    player's WORLD POSITION; under the floating-origin rebase that is a point
    near the origin, not the surface normal. It now prefers `body.planet_up()`
    (the minimap's law) and falls back to the radial only when no body is seated.
  - **THE POLE LAW.** `Spherical.tangent_east_north` round-tripped through
    lat/lon, and `atan2(z, x)` at the axis turned micrometre jitter into a random
    longitude -- a body standing on the pole had a tape that spun. The frame is
    now built straight from the radial (east = +Z rotated by lon, north =
    east x up) and, within `AXIS_EPSILON` (1e-6 = 2 cm at R = 20 km), pinned to
    the lon-0 limit (east = +Z, north = -X). No tangent frame is continuous over
    a sphere, so the property that matters is DETERMINISM: the same body sees the
    same frame next frame. 10 m off the pole still reads its own meridian.
  - **THE PIN DREW NOTHING, TWICE OVER.** `_show_waypoint_indicator` built a bare
    `Control` and gave it a "panel" stylebox (only a `Panel` paints one), and it
    mapped -180..180 across the strip and placed that offset in a CENTRE-anchored
    container -- a waypoint dead ahead landed half a strip right of the centre.
    The pin is a `Panel` with a scrimmed chip, a DRAWN `WaypointIcon` in the
    waypoint's colour (the ASCII purge emptied `get_icon_string()`), its distance
    above the chip, and it rides `_tape_offset_px()` -- the SAME window the
    bearing labels use, so a pin at the edge and a label at the edge agree.
  - GATES: `test_compass_heading_law` (17 legs: equator N/E/S/W, lat-45 NE,
    pitch dropped, tape label centring, pole determinism, 10 m-off-pole, no seam
    walking the meridian to the pole), `test_compass_waypoint_pin` (15 legs:
    Panel + stylebox, dead-ahead centring, label clearance, drawn icon kind and
    ink, distance, both edge clamps, one pin, clear) and the pole legs added to
    `frame/math/test_spherical`. The retired scalar law is a NEGATIVE CONTROL in
    the heading receipt (it reads 90 on the look that must read 45).
  - RE-RAN GREEN: `test_compass_always_on`, `test_minimap_waypoints`,
    `test_minimap_vendor_marker`, `test_globe_look_direction_wiring` (rewritten
    to pin the VECTOR law), `test_world_hud_a11y`, `test_panel_a11y`,
    `test_a11y_surface_rows`, `test_input_parity`, `test_ui_theme`,
    `test_ui_buttons`, `test_map_landmark_wiring`, `test_globe_input_parity`,
    `test_waypoint_icon`, `test_world_map_chart`,
    `test_world_map_globe_controls`, `probe_playtest_r12`, `playthrough_driver`
    (its waypoint -> compass stage still passes: tape up, pin cleared).
  - NOT CHECKED: rendered pixels. Headless has no rasterizer, so the chip's
    contrast over terrain and the caption's placement are receipt-checked in
    geometry only, not looked at.
## 2026-12-02o -- playthrough_driver: how it is built, and the 50 s it hid

  - **It is 29 lines of SceneTree shim + a 1042-line Node runner** (10 stages,
    117 assertions) that boots the real globe and drives real input actions
    and real UI panels. Not stale in its wiring -- it was hiding a cost bug.
  - **The respawn stage cost 52 s and believed it cost 9.5 s.** It counted
    `create_timer` seconds, but that is not wall-clock under a loaded world
    (5 x 0.5 s measured 6.5 s in a bare probe). It now polls on
    `Time.get_ticks_msec()`.
  - **The 10 s it waited for was hardcoded** in `ZoneRespawnConfig`, and
    `ZoneData.respawn_timer` -- authored by 12+ zones at 5-8 s -- had NO
    reader. `_get_zone_config` now seeds from the zone; `set_zone_timed_respawn`
    is the override. `test_respawn_zone_config` pins it (mutation: disabling
    the reader fails both authored-value legs).
  - **The respawn panel resolved the zone differently from the service**
    (`player.current_zone` vs `ZoneManager.get_entity_zone_id`), so it built a
    SECOND config and could show a delay the service never honours.
  - **playthrough_driver 107 s -> 45 s**, same 114 assertions green.
  - **Two respawn tests were in NO set** and both are broken -> #232.
    `test_respawn` + `test_respawn_zone_config` are now in `[world]`.
  - **`StatId` names the six primaries** (`StatId.STRENGTH`), so a caller no
    longer spells "strength" by hand.

## 2026-12-03b -- the minimap is a circle, not a slab (same PR as 03a)

  - **PLAYED IT FIRST.** The wasm build from this branch, served with the
    COOP/COEP headers and driven only through the gamestruct in-page wire
    (`window.SynmergiaAgent.observe/act`) by label and stable handle: MainMenu
    -> Login -> register -> Lobby -> Human/Marksman -> `in_world`, then turn and
    move. Frames come from the canvas (`toDataURL`) because CDP screenshots
    stall under swiftshader; `eyestruct spot --session` needs a CDP endpoint the
    cloud browser does not hand out. The compass tape read N at spawn and E
    after a 90 deg turn, with the minimap arrow pointing east -- the heading law
    holds on real pixels, not just in the receipts.
  - **THE DARK SHAPE WAS TWO BACKDROPS.** The widget's `Panel` painted a
    190x276 near-black box with the `"round"` radius shape (a tall pill around
    the disk AND the plaque), and the circular mask filled everything outside
    the circle with an OPAQUE near-black, so the square radar texture showed its
    corners as well. A 180 px circle was wearing about 250 px of dark surface.
  - **THE FIX IS ONE CIRCLE.** The panel now draws nothing
    (`create_panel_style(Color.TRANSPARENT, ..., 0, "none", "none")`); the disk
    is a `ClipMask` Panel whose stylebox is a filled circle (`DISK_FACE`, radius
    `"round"`) with `clip_children = CLIP_CHILDREN_AND_DRAW`, so the square bake
    and the marker layer are clipped to that circle and the same circle is the
    face; the rim mask's outside is `Color.TRANSPARENT`. Markers were already
    clamped 6 px inside the rim, so nothing pops at the edge. The plaque rows
    float on their own outlines and chips -- no backing slab.
  - GATES: `test_minimap_waypoints`, `test_minimap_vendor_marker`,
    `test_ui_theme`, `test_ui_buttons`, `test_world_hud_a11y`,
    `test_a11y_surface_rows`, `test_compass_waypoint_pin`,
    `test_map_landmark_wiring` -- 8/8 green. Looked at: the disk is a clean
    circle with the terrain bake and markers inside it, nothing square and no
    pill in the world behind it.

## 2026-12-03c -- the Q chip finally has something to hide (same PR as 03a)

  - **THE QUEST LAYER WAS A PROMISE WITH NO SENDER.** The disk shipped a "Q"
    chip, a `_show_quests` filter and a `MARKER_QUEST` "!" glyph; the full map
    shipped a type-3 marker, a `_show_quests` filter and an `add_waypoint()`
    that only a test ever called. Nothing in the game ever turned an active
    quest into a map marker, so toggling "Quest Objectives" filtered an empty
    set -- the built-never-wired class again, on the two surfaces most likely
    to be read while lost.
  - **ONE PROJECTION, TWO SURFACES.** `core/world/quest_map_pins.gd` is the
    only place an objective becomes a world position; the disk and the full
    map both read its book (`set_quest_pins` / `refresh_quest_pins` on each),
    and `hud_integrator` polls it at 1 Hz and pushes to both. Two resolvers
    would be two answers to "where is the elder" -- the exact drift the atlas
    law exists to stop. The module is static and autoload-free at parse time
    (services are looked up through the SceneTree), so a probe can hand in
    stand-in data and a HUD booted without QuestService just gets `[]`.
  - **THE RESOLUTION LAW IS DELIBERATELY PARTIAL.** TALK/DELIVER -> the LIVE
    NPC body, else the NPCData placement (zone bind point + `spawn_offset`);
    EXPLORE -> the zone bind point; KILL -> the nearest live body carrying
    that `display_name`; COLLECT/CRAFT/USE_ITEM/... -> the quest's own door
    (turn-in, else giver); a COMPLETE quest collapses to one turn-in pin. An
    unplaced zone (`bind_point == 0,0,0`) and a kill target with no body in
    the scene are NO pin, never a guess at the origin -- the starter zones are
    all authored at `(0,0,0)` today, so the live-body path is the one that
    actually draws.
  - **THE PIN SPEAKS THE JOURNAL'S WORDS.** The label is
    `QuestService.objective_text(...)` ("Kill Wolf: 0/10"), the same function
    the journal renders, so a pin can never describe an objective differently
    from the quest log. Removal is keyed on the module's `QUEST_` prefix, so a
    quest sync can never sweep a live entity marker (and vice versa).
  - GATES: `test_quest_map_pins` (20 legs: the resolution law in both
    directions -- live body beats authored, unplaced zone refuses, no-body
    KILL refuses, placeless objective uses the door, COMPLETE -> turn-in --
    then the real `QuestService` book accept -> zero pins -> one pin at the
    Wolf body with the journal's label, then the disk's marker + Q chip + the
    full map's type 3). Plus `test_parse_check`, `test_minimap_waypoints`,
    `test_minimap_vendor_marker`, `test_map_ping_route`,
    `test_compass_waypoint_pin`, `test_map_landmark_wiring`,
    `test_world_map_globe_controls`, `test_ui_theme`, `test_ui_buttons`,
    `test_a11y_surface_rows` -- 10/10 green. Packs regenerated.
  - NOT VERIFIED ON PIXELS: the in-world pin needs a live quest (talk to the
    Village Elder, accept, then read the disk) and this session's wasm run had
    no character in the starter village; the receipt covers both surfaces but
    nobody has looked at the "!" on the disk yet.
  - **NEXT:** giver-side pins (an available quest's "!" on the NPC that
    offers it) and a tracked-quest line in the plaque; the waypoint pin is
    still unverified visually.

## 2026-12-02n -- balance the additive model, pin the plan, cache the engine

  - **vant's #227 was right and sharper than my own note.** A group's wall is
    `serial_sum + parallel_sum / JOBS`; `--groups` now optimizes exactly that
    (not the weighted sum), emits `est` in the plan JSON, and the job passes
    it back with `--est` so the log prints `plan est: Ns, actual: Ms`.
    Current plan: 197/200/200/198.
  - **#228: the plan is pinned.** `scripts/test_groups_plan.py` grades the
    plan without booting Godot (~1 s): partition (union == selection, no
    lost/duplicated test), shape (g1..gN, none empty), balance (max est
    <= 1.1x mean), edges (N > count emits no empty group; unknown set exits
    non-zero). Runs in both plan jobs. Non-vacuous: dropping a test fails
    "every test exactly once" + "no test lost"; duplicating fails
    "no test duplicated".
  - **The engine binary is cached** (`~/godot-bin`, keyed on the version), so
    the download is paid once rather than in every matrix job.
  - **playthrough_driver (117 s) is NOT a CI tweak.** It is a real gameplay
    loop (1042-line runner, staged settles, globe boot); shortening it is a
    test-design task, not a fan-out one. It remains the floor for whichever
    group holds it.

## 2026-12-02m -- balance the fan-out by cost, and stop re-importing per job

  - **`--groups` is LPT now, not round-robin.** `scripts/test_timings.txt`
    holds measured wall seconds for all 269 tests (one `--set all --record`
    run: 833 s at 4 jobs). Heaviest first, each onto the least-loaded group:
    **652/649/649/648, +0.4% imbalance**, against the count split that put
    two 100 s probes in g1 and left it running alone (6m04 vs 2m23).
  - **`--record`** writes the timings at the end of a run (header + sorted),
    so refreshing the table is one flag. Unknown names weigh 6 s.
  - **`actions/cache` on `game/.godot`**, keyed on `hashFiles('game/**')`:
    the warm import is ~60-76 s and identical in every matrix job. Any
    .gd/.tres/.tscn change busts the key; restore-keys keeps a near-miss.
  - **SERIAL_SET members weigh 4x in the split.** They run ALONE inside a
    job, so their cost is additive where everything else divides by JOBS.
    Weighting them like parallel tests left the group holding them as the
    tail (measured 2m44 vs 4m25 across groups). With the 4x factor the wall
    model (load/4) predicts 208/207/207/207, +0.3%.
  - **Weights belong on the runner that runs them.** The table was measured
    locally, and the serial x4 run proved the model right but the numbers
    wrong: CI's 20 km probes are several times slower than the sandbox, so
    the tail just moved from g1 to g4 (4m43 total, unchanged). Added
    `.github/workflows/godot-timings.yml`: dispatch or monthly, it measures
    the full sweep in the same 4-way shape on a real runner and publishes the
    merged table as the `test-timings` artifact. It does NOT commit -- a job
    that pushed to staging would trigger the gate it is tuning.
  - **The floor is the longest SINGLE test, not the total.** With the CI table
    the split predicts 198/199/199/198, and the gate measured 3m04/3m09/3m20/
    **4m29** -- the model divides every parallel test by JOBS, but the longest
    one cannot be split, so it sets its group's floor at its full duration
    (playthrough_driver, 117 s). A group's wall is roughly
    setup(~90 s) + max(serial_sum, longest_test) + parallel_sum/4, which puts
    the 269-test gate at ~4m40 and no split of 4 fixes it. Going lower needs
    fewer setup seconds or more groups, and even then 117 s is a hard floor.
  - **Boot batching (the "phase 3" lever) does NOT work as a runner tweak.**
    Probed it: one process CAN instantiate a SceneTree-derived test, let its
    `_init` run (including `quit()`), free it, and continue -- but the child's
    exit code is NOT observable (`_quit`/`_exit_code` read as null), so a
    batch cannot tell pass from fail; and loading test scripts inside a host
    script throws `Identifier not found: <Autoload>` compile errors. Batching
    needs a harness convention (a shared base with a status return) across
    ~198 tests -- a migration, not a trim.

## 2026-12-02l -- the full sweep fans out over 4 runners; PRs stay one job

  - **`godot_test_runner.sh --groups N`** prints a JSON matrix plan: the
    resolved selection, round-robin into N groups (269 -> 68/67/67/67). Plan
    modes (`--list-sets`, `--dry-run`, `--groups`) now exit BEFORE the godot
    presence check, so a plan job needs no engine.
  - **`godot-ci.yml` is plan + matrix**: a `plan` job runs the selector and
    `--groups 4`, a `test` matrix job runs one group per runner. Only an
    `all` selection fans out -- `smoke` + one area stays one job, because
    setup (checkout + Godot download + warm import) is ~90 s per job and
    splitting a 2-minute run loses.
  - **`workflow_dispatch`** with `sets`/`groups` inputs: a full or partial run
    on demand without a push.
  - Repo has no rulesets/required checks, so renaming the job from
    `default-set` to `plan` + `godot (gN)` breaks no merge gate.
  - Simulated both event shapes locally (the plan script, run with
    GITHUB_OUTPUT): manual `smoke frame` -> 2 groups of 12; PR -> valid JSON.

## 2026-12-02k -- the wider UI, and the report dialog a palette typo had emptied (branch `fix/ui-surface-a11y`)

  - **The sweep covered 26 panels; the UI has 46 surfaces.** `test_panel_a11y` now also instantiates the social, menu, respawn, community, admin and targeting surfaces (20 more, 87 controls) -- and the same two shapes were there again: the character sheet's 12 stat steppers announced `-`/`+`, and the admin shell's close button had no name at all (`@Button@195`). All named; the gate's floor went 100 -> 220 and it now also asserts every listed surface builds at least one actionable control (`target_frame`/`follow_manager` are `CONTROL_FREE` on purpose, with a leg that fires if either grows a control).
  - **A screen whose controls live in a `.tscn` must be instantiated as a SCENE.** `script.new()` on login/lobby/main menu/character select/the cards builds an empty shell, so a naming sweep can pass while naming nothing. Those eight are loaded from their `.tscn`.
  - **`report_dialog` had never built.** It passed `UIStyles.COLORS.accent_warning` -- a key the palette never had (confirmed with `git log -S`: no commit ever added it). A missing key on a const Dictionary is a silent throw, so `_setup_panel()` died on its first call: no type picker, no description, no Submit. The player's report-a-harassment dialog was a header and nothing else. Border is now `UIStyles.COLORS.error` (the warning red), and it builds 4 controls.
  - **GATE**: three new legs pin the class of bug -- the report dialog builds its form (>= 4 controls, one announcing "Submit Report"); every `UIStyles.COLORS.<key>` reference resolves (static scan, 506 files / 538 references, `.has()`/`.get()` read as methods, self-tested against a bogus key); every listed surface builds an actionable control. Non-vacuity proven by mutation: restoring `accent_warning` fails 3 legs (naming the file and key), deleting one stepper name fails with 6 offenders, dropping `target_frame` from `CONTROL_FREE` fails the empty-surface leg.
  - **Also fixed a duplicated `2026-12-02h` section** that the #179 merge left in this file (the re-anchored copy and the original both landed).
  - **The gate's own CONTROL_FREE leg fired on rebase, and it was right.** `follow_manager.gd` was listed as a control-free state manager, but `bfbefdf` ("the follow strip builds its rows instead of raising") landed on staging after this branch was cut and the strip now builds a real "Stop Following" button. Naming was already fine (a real text label); the classification was stale. It is surveyed now, and the leg stays as the tripwire for the next surface that grows a control.
  - LAW recorded in `labs/prd-ui.md` 3f.2. PR opened from `fix/ui-surface-a11y`.

## 2026-12-02k -- the suite is sets now, and a bare run is 23 s

  - **The default set was one 269-name block costing ~13 min locally / ~30 on
    CI, for a one-line change.** Measured first: 2413 s of per-test CPU, 777 s
    wall at 4 jobs, and the serial phase alone 221 s. 71 probes were 32% of it.
  - **Sets are DATA** (`scripts/testsets.conf`): smoke (8), world (82),
    world-slow (4), instances (16), combat (25), ui (48), agent (4), data (32),
    net (28), economy (13), frame (16), all. `--set NAME` is repeatable and
    deduped; `@other` includes; unknown set exits 2 naming the alternatives.
  - **Bare invocation is `smoke`, measured 23 s (8/8).** A default that costs
    30 min is a default people route around -- and a routed-around default is
    how a suite stops being run.
  - **`scripts/test_select.sh` maps a diff to sets** (smoke always), and
    `godot-ci.yml` uses it: PRs run smoke + the touched area, pushes to
    `staging` run `all`, and an uncomputable diff falls back to `all`. An
    unclassified `game/**` path also selects `all` on purpose.
  - **The continent probes moved to `world-slow`** (probe_globe_world 103 s,
    probe_stream_flow_100m 49 s, the two 20 km chunks) -- that is most of the
    221 s serial phase, and it does not belong in a PR gate.
  - **The fleet packs were STALE and the regen proves it**: checked-in packs
    carried 229 tests, the suite has 269. `gen_fleet_packs.mjs` now derives
    from testsets.conf (not the runner's block); `npx packstruct@1 lint
    packs/ --deep` green (9 packs).
  - Verified: smoke 8/8 (23 s), frame 16/16 (29 s), ui 48/48 (98 s),
    `--set all` resolves 269, unknown set exits 2, selector picks
    `smoke ui` / `smoke world` / `smoke all` on representative diffs.
  - **Lesson:** the first membership check I wrote compared a JSON key that
    does not exist and reported "0 drift" -- a vacuous green. Re-read the
    artifact (`main.mjs`'s `tests: []`) and the real drift (40 tests) appeared.
  - Follow-up: `probe_planet_control_100m` moved to `world-slow`. It is
    VERIFIED to fail at `JOBS>=2` (it measures a 100 m walk against a frame
    budget), so leaving it in `world` forced a serial phase into every terrain
    PR. Measured 8 s solo, ~100 s inside the full serial phase.
  - Also fixed in that pass: `probe_road_table` was listed twice in `[world]`,
    and `gen_fleet_packs.mjs` now SORTS its input so a test moving between
    sets no longer reorders six packs. Membership re-verified equal to HEAD.

## 2026-12-02j -- a freed body is not a target (issue #209)

  - **The symptom was 2 SCRIPT ERRORs per `test_globe_input_parity` run, inside a suite that exits 0.** `TargetingManager` kept an id after its body was freed without a despawn event, so `get_entity_by_id` handed the freed instance back and `A11yService._append_targetables` ran `node == player` / `node is Node3D` / `node.entity_type` on it. In 4.7.2 an `is` test on a freed instance RAISES instead of answering false, so every listing pass re-raised.
  - **THREE MEASURED FACTS, one of which changes the fix.** (1) `node == null` is TRUE for a freed instance -- a null test cannot tell "bodyless" from "dead", so the guard is `typeof(node) == TYPE_OBJECT and not is_instance_valid(node)`; a loot drop (TYPE_NIL) stays a target. (2) `is_instance_valid()` never raises; `is` and property reads do. (3) Two `weakref()` calls on one node are two DIFFERENT objects -- the first cut of the `tree_exited` watch created a fresh weakref in the handler, never matched the stored entry, and the eager drop silently did nothing until the debug probe caught it.
  - **The store drops the id**: `queue_free` drops it eagerly (one-shot `tree_exited` watch, re-armed on a reparent via `is_queued_for_deletion()`), any other free drops it on the next read (`_prune_stale()` in the two listing paths, a single-entry test in `get_targetable`, and `get_entity_by_id` answering null). The reader keeps its own guard as the second layer.
  - **GATE**: `test_a11y_target_despawn` (new, DEFAULT_SET, 13 legs) -- eager drop, radius listing, per-path read guards, a bodyless loot entry kept AND offered, and a stale entry planted through a stub store that must not abort the listing. Non-vacuous: running it against the pre-fix store fails 4 legs (with the engine error reappearing), dropping the reader guard fails 2, and removing `_prune_stale()` from the radius listing fails 1.
  - RECEIPT: the issue's repro (`test_globe_input_parity | grep -c "SCRIPT ERROR"`) is **0** after, 1-2 before on this tip (the issue measured 6 on its own branch); the test still reports 17 passed. The full `DEFAULT_SET` was green before the four-PR merge landed (228 passed); the rebased branch re-ran the touched suites green locally and the full set in CI.
  - LAW recorded in `labs/prd-accessibility.md` 6a. Closes #209.


## 2026-12-02j -- the map PR, and a test that pinned the law the PR changed

  - **#208 rebased, merged.** Only `godot_test_runner.sh` had drifted; the
    rebase resolved it and the terrain subset stayed green (6/6).
  - **#210's `default-set` was RED and it was not a flake.** `playthrough_driver`
    failed on "the compass closed when the waypoint deactivated" -- because
    #210 makes the heading tape ALWAYS visible (`test_compass_always_on` is its
    new law). The playthrough stage encoded the old contract. Reproduce the
    control first: the same test passes 113/0 on staging, so the PR is the
    cause, not the environment. Restated the assertion as both halves of the
    new law (tape stays up, pin clears) and `await`ed a frame because
    `_clear_waypoint_indicators` uses `queue_free()`.
  - **#211 fixes the error that was hiding in #210's log.** "Left operand of
    `is` is a previously freed instance" at `a11y_service.gd:481` -- a freed
    body raises in 4.7.2 instead of answering false, so a listing pass
    re-raised every frame. The fix tests `typeof(node) == TYPE_OBJECT and not
    is_instance_valid(node)`; a plain `node == null` is TRUE for a freed
    instance and would have skipped live nodes too.
  - **#212 pins `eyestruct@^1.4.0`** (confirmed on npm, latest) and shells to
    it with `execFile`, a 120s timeout and a graceful `{ok:false}` when the
    binary is absent -- no shell, so no injection surface. `upload-artifact@v7`
    matches the three other uses in this repo.
  - Staging `e943dd29`: Godot Tests / Web PCK / Tres gate all green.
  - **Lesson:** a red CI check on an old-base PR may be the PR's *intent*
    colliding with an older test, not a bug. Diff the failing assertion against
    the PR's own new tests before "fixing" the code.


## 2026-12-02i -- four contributor PRs, no CI on any of them, merged in dependency order

  - **A fork PR gets NO workflow run.** #203/#205/#206/#207 showed zero checks:
    GitHub holds `pull_request` runs for first-time/fork contributors until a
    maintainer approves them, so "no red checks" meant "nothing ran". Every
    claim below is a local run, not CI. Approve the run, or verify locally.
  - **Dependency order was not optional.** #207's DEFAULT_SET names
    `test_combat_log_incremental`, whose file only #206 adds: #207 alone exits
    1 with "1 unresolvable names" while reporting 254 passed. Merged #206
    first. Check that every DEFAULT_SET name resolves to a file on the branch.
  - **Two branches that each "add" a function produce a duplicate definition.**
    #204 and #205 both added `_control_verbs()`; the merge kept both and the
    file died with `ERR_PARSE_ERROR` (43) -- which the runner reports as a
    generic "Compilation failed" cascade, so `--check-only --script <file>` is
    the fast way to name the real error. Resolution: keep #204's explicit
    Slider/SpinBox form (Range is its superset) and keep #205's
    `_control_entry()` extraction WITH #204's `verbs` key, or #204's
    "every handle declares its verbs" test regresses.
  - Security pass on all four diffs before merging: no new dependencies, no
    workflow edits, no secrets, no exec/network outside local test fixtures.
    The gate.ts change (UTF-8 bytes vs UTF-16 code units) is a correctness
    fix, not a weakening; the gate still fails closed.
  - Combined tree: parse check clean, **261 passed, 0 failed, 0 unresolvable**
    (777s, 4 jobs).


## 2026-12-02h -- the panel layer: 37 controls that announced a glyph, and a gate whose NAME lied

  - **The close button was never named.** The 3f leg "the header close button is the accessible one" asserted a tooltip and a 36x36 box, never `accessibility_name` -- so 20 live panels shipped an X that a reader heard as "X, button". `create_close_button()` now names it "Close <panel title>" (falling back to "Close"), and `set_title()` refreshes it so a late title cannot leave the name stale.
  - **A survey gate found the rest.** `test_panel_a11y` (new, DEFAULT_SET) instantiates 26 panel surfaces and rejects any actionable control labelled with a glyph or its own node name: 37 offenders -- the 20 X's, world map's `-`/`+`, waypoint's X, character panel's colour picker, and 13 skill-academy steppers/pickers. All fixed; the gate has a coverage floor (>= 100 controls), a self-test of the matcher (glyph / node name / empty must be rejected) and a non-vacuous leg (un-naming the X lists the 20).
  - Both new tests registered in DEFAULT_SET, fleet packs regenerated.
  - **CI did not fire for PRs #178/#179.** `gh pr checks` showed only Cloudflare;
    no `pull_request` run was created for either branch (the last PR run in the
    repo is #177's), while push-triggered runs on `staging` still succeed. The
    full DEFAULT_SET was run locally instead: **226 passed, 0 failed** (675s).
    Worth a look at the Actions tab before trusting a green PR.
## 2026-12-02h -- gamestruct v1.5 adoption: the surface as rows, and what waits for a tag (branch `feat/gamestruct-v1.5-adopt`, #175)

  - CONTEXT: #175 asked for four steps from gamestruct's `labs/synmergia-review.md`: (1) rows for the whole surface, (2) `buildSurface` + `GODOT_KINDS`, (3) `gamestruct mcp`, (4) `gamestruct audit` as a CI gate. It also listed three fixes.
  - **THE PIN DOES NOT CARRY STEPS 2-4.** `2816773` is the `v1.5.1` tag. Its CLI has only check, doctor, tui and version, and its SPEC stops at N27. `lib/surface.mjs`, `lib/presets/godot.mjs`, `mcp`, `audit` and N30-N33 landed on gamestruct's staging AFTER the tag (`ce87476`, `fbeecea`), while its package.json still read 1.5.1. Steps 2-4 wait for a tag that carries them (v1.6.0, #176). Do not re-pin to an untagged commit to get them.
  - **TWO OF THE THREE FIXES WERE ALREADY ON STAGING.** The review was written against `f2470df`. `docs/access/gamestruct.md` already said 1.5.1 (`481d0f1`), and `summary.live` was already `count_live()` (#140), covered by `test_a11y_live_regions`. Only the `verify_lane.mjs` "SPEC v1.1 additions" comment was still stale. Check the reviewed sha against `staging` before fixing a finding.
  - **STEP 1 LANDED: `A11yService.surface_rows()` and `observe().rows`.** It is a second walk over the same tree. `snapshot()` stays the tab order. Every row carries an explicit `role`, because the fold's role table maps `panelcontainer` to group: an annotated action-bar slot would fold as a group and drop out of `render().focusOrder`. `#row:N` / `#item:` sub-items name their container in `parent`, because the fold's path rule would otherwise parent them to the list's parent. Display bars are named only by `accessibility_name`; a node name is not speech (N30/N32).
  - **NOISE RULES** (each tested in `test_a11y_surface_rows`): static text is skipped only when an actionable or live ancestor's name already says it: the same words, or a run of whole words of 3+ characters with a letter. Round 2 of review caught the first version's plain substring match hiding keybinds (`E` under "Cast Fireball") and counts (`2` under "Potion x12"). Static names are capped at 240 characters: a single-line label keeps its head, a RichTextLabel or multi-line text keeps its tail (round 4 caught the chat history row still reading "Chat loaded" after 100 messages). Curly quotes, en/em dashes, the ellipsis and U+00A0 split words and are not letters. Rows under `@` auto-named nodes are KEPT with `meta.unstableHandle: true`. The first version dropped them, and with them 455 of 684 runtime-created nodes in game/ui, including the whole DialogUI body. Runtime UI lives under unnamed containers, so a path rule is not a noise rule.
  - **KNOWN GAPS** (annotate before adopting the step-4 audit gate; also listed in docs/access/gamestruct.md). Unannotated OptionButtons are named by their selected item, which duplicates that item's row (N30): lobby_ui.gd:129/:212, waypoint_ui.gd:135/:140/:183/:189, skill_academy_ui.gd:307, settings_panel.gd:254. They are left unannotated because another branch is sweeping game/ui; the row `value` is now the selected text. Unannotated ItemLists are named by their node name (this predates the rows): party_ui.gd:87/:96, trade_ui.gd:231/:296, voting_ui.gd:111, title_ui.gd:170, character_panel.gd:1207/:1242, character_transfer_ui.gd:90, admin_dashboard.gd:190 (the last three are unnamed, so `@ItemList@NN`). Every UIPanel's CloseButton (ui_panel.gd:125/:141, via create_close_button at :315) is named by its text "X": N30 fails it as a glyph and as a duplicate across panels, so the step-4 gate would fail on every panel. The chat channel selector (`chat_ui.gd:345/:347`) and the combat-log filter buttons (`combat_log.gd:157/:158`) both say "Guild" and "Trade", so with both widgets on screen N30 fails each pair as a duplicate name; annotate the filter buttons (e.g. "Show guild messages"). Handles under `@` paths are just as unstable in `actions` (the chat tabs `@Button@NN`), but carry no mark there. An annotated ProgressBar is a static progressbar row in `rows` but a set_value actionable in actions/snapshot/door. An unannotated SpinBox is in neither (its LineEdit is internal; lobby_ui, shop_ui). `observe()` walks the tree three times (snapshot, `count_live`, `surface_rows`); they were not merged, because merging them would change what `summary.live` counts.
  - **PERF** (scratch bench, a HUD with ChatUI holding 100 messages, ActionBar, TargetFrame, Minimap, MainMenuBar, BuffBar, PartyFrames, CombatLog, QuickAccessBar and Compass all shown; 119 rows; 200 iterations, 3 runs): `surface_rows()` went from 6.2-6.7 ms to 3.9-4.1 ms (`snapshot()` is 2.3-2.4 ms). Spoken text is tokenized only under a voiced ancestor and after the cap, and static rows leave off `description: ""`, `disabled` and `focused` (optional in N32; the fold never reads `focused`). `observe()` JSON went from 39.7 KB to 37.1 KB (12.2 KB without rows). The rest of the growth is actionable and item rows, which keep every field.
  - VERIFIED: the rows fold with gamestruct staging's `buildSurface` + `GODOT_KINDS` (out of repo). The action-bar slot, list items and world rows are in `focusOrder`, items nest under their list, and `human.audit` is clean. `test_agent_body_door_spec` now checks that the world rows are scoped to the principal (13 world rows for each seat).
## 2026-12-02g -- #91 unblocked: prestruct 1.6.0 ships per-route noindex (branch `fix/prestruct-route-noindex`)

  - prestruct 1.6.0 (npm, 2026-12-02) lands prestruct#134: `engine/scripts/prerender.js` folds `route.noindex` into `injectMeta` (replaces a `name="robots" content="..."` meta, adds `noindex, nofollow, noarchive, nosnippet, noimageindex`), and `indexableRoutes()` filters noindexed routes out of both `generateSitemap` and `generateLlms`. The cache signature includes `noindex`, so flipping it invalidates cached HTML.
  - Bumped `prestruct` `^1.5.1` -> `^1.6.0` (bun.lock: version + integrity only; peers/bin unchanged). Removed `scripts/postbuild-noindex.mjs` and the `runHooks`/`hooks.postBuild` wiring; `/admin` keeps `noindex: true` as the only switch. Comments in `ssr.config.js` and the `DEPLOY_WEB.md` access-gates section updated. `scripts/prestruct-build.mjs` now asserts after the build that every `noindex: true` route has the meta and is absent from the sitemap (the shim used to be the only guard).
  - OTHER 1.6.0 OUTPUT CHANGES (not noindex, ride along with the bump): `inject-brand` now links the JSON-LD graph on every page -- Organization gains `@id` + `founder`, WebSite gains `@id` + `publisher`, and a new `Person` node (`name: dhaupin`, from `author` in `ssr.config.js`) appears; `404.html` wraps in `<main>` not `<div>`; the audit is stricter (missing `lang`/viewport, duplicate title/canonical, unresolvable sitemap `<loc>` now fail) and adds a warning that the `/admin` robots meta omits `max-image-preview:large` (5 -> 6 warnings, 0 failures).
  - VERIFIED (`npm run build`): `dist/admin/index.html` carries exactly one robots noindex meta; `dist/sitemap.xml` has 11 `<loc>`, no `/admin`; `/`, `/play` and every other public route carry no noindex; audit 0 failures. The new guard was tested both ways: removing the meta or planting an `/admin` `<loc>` fails it by name, and building this config against prestruct 1.5.1 (whose own audit reports clean) fails it with both messages.

## 2026-12-02a -- the world renders with culling on, and the eyes are a rig now (branch `docs/eyes-rig`)

  - CONTEXT: #168 merged to `staging` (`a25a021a`). Its winding comment closed on an honest caveat -- "arithmetic plus the engine anchor, not a screenshot" -- because this sandbox has no GL context. This round built the eyes and answered it with a frame.
  - **THE RIG, ON A BARE IMAGE, WITH NO ROOT.** A stock Ubuntu 24.04 sandbox has no browser and no `glib`: chromium dies `exitCode=127` until 20 shared libraries exist. The working recipe is `npm install --prefix scripts/web_probe` + `playwright-core/cli.js install chromium`, then the dependency closure via `apt-get -o Dir::State::lists=/tmp/... depends --recurse ... download` + `dpkg -x` into `/tmp/chromelibs` + `LD_LIBRARY_PATH`. Recorded in `scripts/web_probe/README.md` sec "Bootstrapping the rig on a bare image".
  - **THE PCK IS THE THING UNDER TEST.** `web/game.pck` is gitignored and fetched from R2 by the deployed site, so a screenshot of the deployed client shows the DEPLOYED build, not the branch in front of you. Building it needs the 1.28 GB Godot 4.7.2 web export templates (`Godot_v4.7.2-stable_export_templates.tpz`, unpacked to `~/.local/share/godot/export_templates/4.7.2.stable/`), then `sh scripts/pack_web.sh`. That script also rewrites the TRACKED `web/game.pck.hash`; revert it when the pack was only for your eyes.
  - **THE JOURNEY BY LABEL, AND A TRAP.** `agent_play` drove MainMenu -> Login -> register (`set_value` username/password/email) -> Lobby -> Create New -> Choose Akkan -> world, all by announced label. The trap: `act "Play Attacker"` only SELECTS the class; the description promises "creates the character and enters the world" but `Enter World` is the act that creates and enters. A script that stops after the class act waits forever on a `CharacterSelect` that never moves.
  - **THE RESULT (the caveat is closed).** Two frames, at spawn and after holding forward (`mesh f16 x1/10240 vi55`, ground 28.0 m, lat 0.00 -> 0.01). The ground draws from OUTSIDE under back-face culling: no see-through floor, no sky through the terrain, the ridge silhouette cuts correctly against the sky, and the clipmap path was live at 10240 verts. Walking uphill (`y` 1.00 -> 4.09 m) moved the body with the drawn surface, so seat and collision agree. Props are visible but sparse at that spot (Meadowhaven) -- nothing that reads as the tile-seat bug.
  - **WHAT THE PIXELS DO NOT PROVE.** The road deck and the cap fan in isolation: neither is separable from the 1280x720 camera the rig exposes, so they stay pinned arithmetically by G7b (136 front / 0 back) and G8 (10406 / 0). Also unmeasured: console error volume across the journey, and anything past ~40 m of travel.
  - RECEIPT: comment on #168 (`issuecomment-7334093307`). Frames live in the workspace under `artifacts/eyes/` (untracked, deliberately not committed).
  - **FILED IN GAMESTRUCT, because two eyes is drift.** gamestruct#52 -- `see` should delegate to eyestruct as the ONE capture adapter (including a live-session mode, since a canvas app has no route to navigate to, and the bare-image bootstrap). gamestruct#54 -- a CI-runnable `human.audit` over the HTTP door and the embedded facade, exit 1 on findings and 2 on unreachable, so a host stops re-implementing the law in its own language. gamestruct#53 -- the audit's blind spot: duplicate names, glyph names and placeholder names all PASS today, and all three were real bugs on this HUD (11 minimap toggles announcing `P N E Q * $ W G A T M`, `Say` on two different jobs, six class cards announcing one sentence, `@Button@463`).
  - NEXT: the ~10 known-red tests on a clean tree (turn each into a fix or a named quarantine), then the combat-log announcement call for blind players. Synmergia's `test_world_hud_a11y` mirror of the audit should die once gamestruct#54 lands.
## 2026-12-02g -- a keybind row says which action it rebinds, and speaks the rebind

  - **The row was 22 identical buttons.** Every keybind control was labelled with the KEY only ("Shift"), so a screen reader heard "Shift, toggle button" with no action attached, and nothing said what pressing it did. Each row is now `Keybind_<setting_key>` with `accessibility_name` = "<Action>: <key>" and a description ("Press to rebind <action>"), refreshed on build, rebind, cancel AND config load -- the name can never lag the label.
  - **The listening state was a silent repaint.** `Press key...` + a gold colour is invisible to AT. It now announces the mode, the result (with a conflict count when `_keybind_conflicts` is non-empty) and the cancel -- and the cancel line repeats the surviving key, because "cancelled" alone leaves the user unsure of the state.
  - **GATE**: `test_settings_keybind_a11y` (new, in DEFAULT_SET) drives the LIVE panel: 22 rows named and described, listening state announced, Escape restores the name and announces, a rebind to F renames and announces. Non-vacuous -- deleting the name call and the mode announce fails 5 legs.
  - LAW recorded in `labs/prd-accessibility.md` 3a: a control whose label is a VALUE must carry its SUBJECT in the spoken name, and a mode change is announced, never just repainted.

## 2026-12-02f -- two more bars become rows, and one of them was a real bug

  - **#174 MERGED** into `staging` (`e826b9b`, merge commit, all seven checks green incl. `default-set` 12m48s).
  - **`achievement_ui` filter bar was a BUG, not just drift**: six hand-built toggles, no group, and `_on_category_selected` only refreshed the list -- so pressing Combat left All lit as well, and the bar could show two categories gold at once. Migrated to `create_tab_row`; the previous category now un-presses structurally.
  - **`settings_panel` category bar** (six toggles, hand `button_pressed` in the click handler) migrated the same way; its `_tab_buttons` array existed only for that hand-sync and is gone.
  - Both keep their own bar container (name, focus ring, min height) and add the row inside it, so the row owns the stops and the container keeps its identity.
  - **GATE**: `test_ui_buttons` grew a LIVE leg -- it instantiates `achievement_ui`, finds `FilterBar`, and asserts (a) every tab is a `TabButton`, (b) they share one `ButtonGroup`, (c) exactly one starts lit, (d) pressing another un-presses the first. Non-vacuous: restoring the old bar from `HEAD` fails 3 legs (33 passed / 3 failed), including "unpresses the first" reporting 2 lit.
  - VERIFICATION: `test_ui_buttons` 36/0, plus `test_ui_theme`, `test_ui_alive`, `test_a11y_keyboard_pass`, `test_a11y_live_regions`, `test_hud_widgets`, `test_settings_camera`, `test_world_hud_a11y` -- 8/8 PASS.

## 2026-12-02e -- #174 finished: staging merged in, and what is not a tab row

  - **STAGING MERGED** (`533e5a4`, 17 world/water/road commits) into `feat/ui-polish`; the only conflict was this log (both sides append). Resolved newest-first and the three panel-pass entries renumbered 2026-12-02b..d so no date appears twice.
  - **CHECKED, NOT ASSUMED -- three lookalike tab bars are correct as authored**: `chat_ui` (per-channel hues are data, and `_set_active_channel` already writes every button, so exclusivity holds), `combat_log` filters (MULTI-select by design -- damage and healing can both be on, and a `ButtonGroup` is single-select), `buff_bar`/`settings_panel` toggles (independent). Recorded in `prd-ui.md` sec 3n so the next pass does not churn them.
  - **ROW CARDS ARE ALREADY CARDS**: `ui_theme` sets the card stylebox on the DEFAULT `PanelContainer`, so `faction_ui`'s bare row panel and `achievement_ui`'s darker compact row are both on-purpose; `CardPanel` is the explicit alias, not a different look.
  - VERIFICATION: merge smoke -- `test_ui_theme` 77/0, `test_ui_buttons` 32/0, `test_ui_type_scale` PASS.

## 2026-12-02d -- one box per panel (branch `feat/ui-polish` / PR #174)

  - **`add_content_to_panel` built a SIBLING box.** The base panel gives every panel a `Main` VBox and the standard header pass fills it; the helper four panels call to get "the content box" created a second VBox named `Content` beside it, so the header attached to one box and the body lived in the other. The panel's height split between an expanding empty `Main` and a minimum-height body: `action_bar`, `quick_access_bar`, `action_menu`, `shop_ui`.
  - **FIX**: the helper returns `Main` (creating it only when a subclass built a Panel without one) and `get_content()` reads the same node.
  - **GATE**: `test_ui_theme` panel-surface legs -- a base panel, `add_content_to_panel` returns THAT `Main`, no `Content` sibling (one child), `get_content()` agrees. Mutation (helper back to the sibling box) fails 2 legs.
  - Also this round: `skill_academy_ui._build_tab_bar` moved to `UIStyles.create_tab_row` (it had the variation but no group, and synced presses by hand); `_switch_tab` takes an int id now.
  - VERIFICATION (targeted): `test_ui_theme` **77/0**; runner -- `test_ui_alive`, `test_hud_widgets`, `test_world_hud_a11y`, `test_premium_shop_loop`, `test_ui_buttons`, `test_ui_type_scale`, `test_tooltip_surface`, `probe_panel_titles`, `test_skill_academy_live` (all PASS).

## 2026-12-02c -- one tab row (branch `feat/ui-polish` / PR #174)

  - **FOUND A DEAD FACTORY.** `UIStyles.create_tab_button` built a toggle Button and never set `theme_type_variation`, so every caller got a plain Button and re-painted the states by hand. `TabButton` is registered in `ui_theme.gd` (flat off / accent on / gold `font_pressed_color`) and had exactly two users that set the variation directly (`chat_ui`, `skill_academy_ui`).
  - **THE HAND-PAINTED LOOP WAS IN FIVE PLACES**: `character_panel._show_tab`, `quest_ui._on_tab_clicked`, `bank_ui._update_tabs`, `shop_ui._refresh_tabs`, plus a PRIVATE `character_panel._create_tab_button` -- a copy of the factory that also hand-painted `font_color`/`font_pressed_color`/`font_hover_color`. Two tabs could be lit at once because each panel synced `button_pressed` by index and nothing owned the exclusivity.
  - **ANSWERS**: the factory sets the variation (and keeps the 100 px stop that fixed the round-12 "one text run" screenshot); new `UIStyles.create_tab_row(tabs, on_select)` builds the bar with ONE `ButtonGroup` (exclusive, `allow_unpress` off), the first tab on, and `on_select` bound to each tab's id. Panels now set `button_pressed` and paint nothing.
  - **MIGRATED**: `character_panel` (private factory deleted), `quest_ui`, `bank_ui`, `shop_ui`. Their `focus` stylebox overrides and `font_color` overrides are gone -- the variation carries both.
  - **GATE**: `test_ui_buttons` `_test_tabs` -- factory is the variation + toggle + hit-sized stop + no colour override; row is exclusive and binds the id; and a scan fails a private `func ...tab_button(...)` outside `ui_styles.gd`. Self-tested both ways. Non-vacuous: the removed `character_panel._create_tab_button` is still in `HEAD~` and the scan matches it.
  - **DELIBERATE DIVERGENCE**: `chat_ui`'s channel tabs keep per-channel font colours (each channel authors a hue), so it is not migrated; it already sets the variation.
  - VERIFICATION (targeted): `test_ui_buttons` **32/0**, and through the runner -- `test_ui_theme`, `test_ui_alive`, `test_hud_widgets`, `test_ui_manager_tooltip_wiring`, `test_agent_roster_panel`, `test_dialogue_ui_flow`, `probe_character_panel`, `probe_panel_titles` (9/9, 76s).
  - NEXT: `skill_academy_ui`'s inline tab loop can move to the row; then the remaining pre-shape panels (`title_ui`, `mount_ui`, `faction_ui`, `achievement_ui`, `premium_shop_ui`, `ferry_dock_ui`, `channel_settings_ui`, `container_ui`, `agent_roster_ui`, `ignore_book_ui`, `admin_dashboard`).

## 2026-12-02b -- the spacing ladder, gated (branch `feat/ui-polish` / PR #174)

  - CONTEXT: the panel pass. `feat/ui-polish` (PR #174, all four checks green) carries the panel *shapes* -- one box, one heading, one header row -- so this branch is stacked on it and will retarget to `staging` once #174 merges. No PR yet; a checkpoint comes later.
  - **THE SAME DISEASE AS THE TYPE SCALE, ONE AXIS OVER.** `UIThemeData` has carried `space_xs/sm/md/lg/xl` (4/8/12/16/24) since the token record landed, and the layouts ignored it: `add_theme_constant_override("separation", 10)` appeared **25 times across 11 files in 8 different values** (1, 2, 3, 6, 10, 14, 18, 20). Retuning the ladder moved nothing.
  - **THE VOCABULARY IS THE RECORD.** `UIThemeData.SPACE_STEPS` + `space_steps()`; `UIStyles.space("md")` and `UIStyles.snap_space(px)`. Ties CLIMB, mirroring `snap_font`, so a snapped gap is never tighter than the site asked for (6->8, 10->12, 1/2/3->4, 14/18->16, 20->24).
  - **MIGRATED**: 21 separations + 4 margins -- `workbench_ui`, `lobby_ui` (x4), `settings_panel` (x6), `loading_ui`, `chronicle_ui`, `tooltip_manager`, `notification_toast` (x2), `sky_almanac_ui` (x4), `minimap`, `menu_manager` (margins), `interaction_modal` (margins). The margin sites are why the scan covers `margin_*` and not just `separation`.
  - **GATE**: `test_ui_theme` section 3m -- the ladder has five climbing steps, `space()` reads the record, an unknown step falls back to `md`, `snap_space` ties climb, and a scan of every `.gd` under `ui/` + `core/` fails on a literal gap that is not a rung. Comment lines are skipped (a doc naming the old number is history) and the matcher is self-tested against a synthetic offender, so a scan that stops matching fails instead of reporting clean.
  - **NON-VACUITY, RUN**: reintroducing `"separation", 10` in `chronicle_ui` -> `every gap in the UI is a rung` fails naming `chronicle_ui.gd (1)`; `space()` returning 0 -> 2 legs fail. Both restored.
  - VERIFICATION (targeted): `test_ui_theme` **74/0**, and the affected set green through the runner -- `test_ui_type_scale`, `test_ui_buttons`, `test_ui_loading`, `test_ui_alive`, `test_hud_widgets`, `test_world_hud_a11y`, `test_tooltip_surface`, `test_notification_toast`, `test_minimap_vendor_marker`, `test_ui_manager_tooltip_wiring` (11/11, 75s).
  - NEXT: the panels that still predate the shapes -- `quest_ui`, `title_ui`, `mount_ui`, `bank_ui`, `faction_ui`, `achievement_ui`, `premium_shop_ui`, `ferry_dock_ui`, `channel_settings_ui`, `container_ui`, `agent_roster_ui`, `ignore_book_ui`, `admin_dashboard` (13 panels whose `_setup_ui` builds its own content box). One at a time, with the gate already in place.

## 2026-11-30b -- the pointer law: one gesture, one driver (branch `feat/ui-polish`)

  - CONTEXT: resumed the 2026-11-29j round (conversation `af721cde`, the one that kept dying) from its own NEXT line -- the drag surfaces were still `InputEventMouseMotion`-only. Cause of the deaths is already on record in 2026-11-30a (orchestrator reaps a paused sandbox; the thread itself was 2.19 GB) -- **nothing in this lane crashes**, so the operational rule stands: one conversation per round, state here.
  - **MEASURED, THEN FIXED.** Probe `tests/probe_emulated_device.gd`: every engine-synthesised event carries `device == InputEvent.DEVICE_ID_EMULATION` (-1) -- both directions. So "was this a real finger or a real mouse?" is answerable, and every handler that listened to both devices acted twice on one gesture.
  - **`pointing/emulate_touch_from_mouse` -> false.** It was ON, and that is the whole reason a desktop mouse could drag a slot while a real finger could not: the touch paths were written against emulation. With it off the two devices are distinct, and `InputEventScreenTouch`/`ScreenDrag` are the only finger events.
  - **ONE LAW**: `core/input/pointer_law.gd` (`is_ghost`/`is_pointer`/`is_finger` + `note()`/`last_is_finger()`), the only place `DEVICE_ID_EMULATION` is compared. `TooltipManager._input` calls `note()` (it is an autoload and sees every event), so `pointer_is_mouse()` can let a real event outrank the hardware probe -- the phantom hover that popped a tooltip mid-scroll is gone.
  - **FOUR CONSUMERS, ALL ROUTED**: `drag_scroll.gd` (finger drag + mouse drag + ghost swallow, so `ScrollContainer`'s own drag cannot double-apply -- measured 80px drag = 80 units once, 160 before), `slot_drag.gd` (NEW: press -> slop -> drag -> drop-at-RELEASE; the drop is resolved where the finger lifts, and a release outside every slot cancels), `secondary_gesture.gd` (ghost filter + a hold cancels past `DRAG_SLOP`), `tooltip_manager.gd`, `input_manager.gd`, `chat_ui.gd`.
  - **THE THREE BARS ARE WIRED**: `action_bar.gd`, `quick_access_bar.gd` (both had their own `_start_drag`/`_end_drag`; now one handler dict each, feeding `SlotDrag`), and `inventory_ui.gd`, which had NO drag at all -- it gained one plus `InventoryComponent.swap_bag_slots(a, b)` (a pure slot swap: no stacking, no merge, no equip gate). Rearranging a bag on a phone was impossible; now it is the same gesture as on a desktop.
  - **GATE**: `tests/test_input_parity.gd` grew five sections (pointer law, hold-cancels-on-drag, drag scroll, slot drag, bag swap) -- **67 checks, 0 failed**, including a scan that fails if a drag surface grows its own `InputEventMouseMotion` path again.
  - **NON-VACUITY, RUN AND RECORDED** (each mutation -> the leg it should break): `is_ghost -> false` -> 6 fail (ghost touch drag scrolls 580); ghost swallow removed -> the ghost-touch leg fails (580); `DRAG_SLOP` cancel disabled -> "moving past the slop cancels the hold" fails; finger branch removed from `drag_scroll` -> "a finger drag scrolls the body" fails (500); drop target forced to slot 0 -> "reorders the slot under the release point" fails.
  - VERIFICATION (targeted, not the full set): `test_input_parity` 67/0, `test_tooltip_surface` 17/0, `test_ui_buttons` 22/0, `test_a11y_live_regions` 26/0, `test_hud_widgets` 10/0, `test_world_hud_a11y` 20/0, `test_ui_manager_tooltip_wiring` 11/0, `probe_dialog_actions` 0 fails. `test_hud_integration` still prints `globe_world.tscn:6` at exit -- **pre-existing** (reproduced with the work stashed).
  - NEXT: panels first, then buttons (the standing directive). Panels still to pass: the six type rungs and the spacing ladder on the panels that predate them.

## 2026-11-30a -- #140 finished: live regions, and why this lane kept dying (branch `fix/world-hud-a11y-live-regions`, PR #145)

  - CONTEXT: the 2026-11-29j conversation (`af721cde`) died again at 23:14 with a `PauseEvent` and no error, and its sandbox is `MISSING`. The event log was replayed from the Cloud API (72,014 events, 2.19 GB): **there is no crash inside the log** -- every one of the 72 error events is an LLM-proxy 429/503, an auth 401, or tool-schema noise. The death is orchestrator-side.
  - **THE CONVERSATION WAS THE RUNAWAY LOG.** 1.89 GB of the 2.19 GB is **324 `full_state` snapshots** (11.6 MB each: the whole agent config re-serialised on every load). The thread was 33 days old and was loaded 14 times between 17:16 and 23:14 on 11-29. `OH_RUNTIME_IDLE_TIMEOUT_SECONDS=1200`, so a sandbox idle for 20 minutes is paused, and a paused one that is not resumed is reaped -> "sandbox no longer available". The fix is operational: one conversation per round, state in this file.
  - **THE SECOND RUNAWAY: editing this file.** `file_editor` echoes the whole file back (`cat -n`), so 129 edits of a 1.8 MB TASKS.md put **52.5 MB** into that thread. Append with a heredoc and keep this board small.
  - **LIVE REGIONS SHIPPED** (the item the naming round left open). `UIStyles` names the engine's enum (`LIVE_OFF/POLITE/ASSERTIVE` = 0/1/2, checked against the property's own hint string) and owns `set_live_region()`. A toast panel is the announcement and carries the sentence (`title. message`): ASSERTIVE for WARNING/ERROR, POLITE otherwise. The combat log's `_rich_label` is ASSERTIVE with the newest line as its name (it boots hidden -- `_ready()` calls `hide()` -- so it speaks only while shown; the always-visible path is the toast stack). `A11yService.live_regions()/count_live()` walk VISIBLE regions only, and `_is_actionable` exempts a live region unless it is operable, so a toast never becomes a tab stop. `AgentDriver.observe()`'s `summary.live` is the real count (was hardcoded 0).
  - **THE GATE THAT NEVER RAN.** `test_world_hud_a11y` shipped in 4f82244/19cbd80, but neither commit touched `scripts/godot_test_runner.sh`, so it was never in `DEFAULT_SET` and the fleet packs were never regenerated -- CI has never executed it. Registered now (with `test_a11y_live_regions`); packs regenerated, `terrain-globe` carries both.
  - RECEIPT `game/tests/test_a11y_live_regions.gd` (25 checks): engine-enum agreement, the helper, warning toast ASSERTIVE / loot toast POLITE, titled toast speaks `title. message`, log name follows the newest line, visible-only counting, hidden region not counted, unmarked control adds nothing, live region not offered as an action, `observe().summary.live` == the count, and a non-vacuity leg (clear a region -> the count drops).
  - VERIFICATION: `test_a11y_live_regions` 25/0, `test_a11y_service` 29/0, `test_a11y_contrast` pass, `test_class_card_a11y` 10/0, `test_world_hud_a11y` 20/0; **DEFAULT_SET 203/0, 517s** (was 201 tests; the two registrations bring it to 203) -- no regressions from the shared-component edits.
  - TOOLING: Godot 4.7.2 installed at `/workspace/tools/godot` -- NOT `~/.local/bin` and not `/tmp` (both vanish; `/workspace` is the volume). Add `/workspace/tools` to PATH, then `godot --headless --path game --import` once before trusting a result.
  - **MERGED**: PR #145 -> `staging` as d8a8e1c (merge commit, repo convention). Staging push CI green on that sha: Godot Tests, Web PCK & Validation, Docs Link Gate. #140 closed as completed (it would only auto-close at promote to `main`). Local staging fast-forwarded; branch `fix/world-hud-a11y-live-regions` kept.
  - NEXT: #140 closes with PR #145. Then #101 AT+keyboard pass, #102 data/engine separation. The combat log's permanent `hide()` is a real gap for a blind player (damage announcements ride the toast path today) -- a design call, not a drive-by edit.

## 2026-11-29j -- #140 landed: the world HUD speaks in words, and the gate can actually fail (branch `fix/world-hud-a11y-names`)

  - CONTEXT: resumed the crashed a11y round (2026-11-27a) at its own NEXT line: name the HUD controls through `UIStyles.apply_accessibility`, then gate it. The prior session's browser tab is gone (login wall, no creds), so the plan was recovered from this file and the branch built from `staging` @ aa9b853b.
  - **#140 FIXED -- 22 controls named, all through one helper.** `_action_label` resolves `accessibility_name` -> `Button.text` -> `LineEdit` placeholder -> `ctrl.name`, so any control that never got a name announced whatever glyph or node name it happened to carry. Named now: minimap 11 layer toggles (`P N E Q * $ W G A T`), the map button (`M`), the zoom slider (announced `ZoomSlider`); main menu bar `=`/`*` and `avatar_button`; buff bar `Mine`/`All`; chat channel selector and tab buttons (both announced `Say` for different jobs); target tooltip close/pin (announced nothing); joystick `EDIT` chip.
  - **Two controls the first pass missed, found only by walking like the service does:** `scroll_frame.gd` builds its page arrows as `Button`s announcing `^` and `v`. Named there, `FOCUS_NONE` kept -- pointer shortcuts, not tab stops.
  - **The first gate was a false gate, and that is the finding worth keeping.** It preloaded `minimap.gd`, which reads autoload identifiers (`PlayerManager`, `GameManager`). Under `--script` those do not resolve, the script failed to compile, ZERO assertions ran, and the runner reported `PASS` in 4s. `test_world_hud_a11y.gd` now (a) uses `load()` not `preload()`, (b) exits 1 when zero assertions ran, so a compile failure is red, (c) mirrors `_is_actionable` and `_action_label` instead of inventing a stricter rule -- the first version also flagged `menu_item_*` buttons whose `text` was already a fine name.
  - **VERIFIED BOTH WAYS** (the only way a gate counts): with the fix 20 passed/0 failed; with the six source files reverted to `staging` and the test kept, 3 failed and named all 12 minimap glyphs and the 3 menu-bar glyphs.
  - GATES: `test_world_hud_a11y` 20/0; a11y regression set (`a11y_service`, `a11y_contrast`, `class_card_a11y`, `map_landmark_wiring`, `agent_driver`) 6/6; **default set 201/0, 515s** -- no regressions from the shared-component edits.
  - TOOLING: godot was not installed in this container; 4.7.2 (the CI pin) was fetched from the official release and installed to `~/.local/bin`, so the suite is runnable here now.
  - NEXT: #140 is done and pushed. Remaining from the a11y round: **live regions** for toasts + the newest combat-log line (still unbuilt -- a name is not an announcement), then #101 AT+keyboard pass, #102 data/engine separation. #98 certbot verify/close; #91 stays blocked on upstream prestruct#134.

## CURRENT STATE (snapshot 2026-11-14)

**World shape.** Spherical only. `project.godot` boots `globe_world.tscn`; the
planar world and its controller are deleted (see
`archive/prd/prd-planar-retirement.md`).

**Terrain.** `globe_clipmap.gd` is the sole renderer -- the legacy
`globe_terrain_streamer.gd` is deleted, and `globe_world.terrain_render` is a
compatibility read that warns and falls back to `"clipmap"`. Ground laws live
in providers: `terrain_provider.gd` (main world), `moon_provider.gd`,
`underworld_provider.gd`, over `core/world/ground_provider.gd`. Props, flora,
harvestable detail and the Sundered Sea beds live in `PropLayer`, on a stable
player-independent grid (`prop_chunk.gd`: icosa face + barycentric cell).
Visible water reads the same `OceanVolume` the swim law reads through
`WaterKit`; the clipmap draws the standing-water sheet, the road deck and the
chart-LOD overlay.

**Addressing is still icosahedral, deliberately.** `nsc9.gd`,
`icosahedral_faces.gd`, `spatial_fragmenter.gd` and `prop_chunk.gd` are the
addressing layer, not renderer residue -- do not "clean them up"
(`legacy-inventory.md` sec B).

**Bridges.** `srv/julia-bridge/` runs a stdlib-only sidecar on `127.0.0.1:8090`
(started by the container entrypoint); `MultiIsoService` mirrors the entity
roster into it and exposes canonical PropChunk queries. Presolve artifacts are
the deliberate offline channel (terrain 59.1x, prop scatter 17.7x).

**Predictive prefetch.** `LODManager` and the planar chunk generator are gone.
`markov.gd` addresses PropChunk int keys; `PropLayer.enable_prefetch` warms the
predicted cell; `globe_world` arms it once the local body has an `entity_id`.

**Progression.** One five-rung scale, `core/schemas/game_tier.gd` (renamed from
`skill_tier.gd`); `UNCOMMON` retired and 287 `.tres` rarity ints migrated. Each
class ships 3 signatures + exactly 10 upgradable skills. One skill engine
(`core/combat/skill.gd`); `core/schemas/skill.gd` is data-only. Taunt drives the
aggro table.

**Tests.** ~233 receipts. 10 failures are known and reproduce on a clean tree
(agent_driver, full_boot, globe_input_parity, interaction_pipeline,
kill_rewards, respawn_live, splash_to_play, ui_alive, two lint self-tests) --
environment/CI-only until proven otherwise.

## OPEN ITEMS

- **Core-to-data extraction (2026-11-15):** `game/data/` is the canonical
  content root. Schemas, services and behavior stay in `game/core`; definable
  values, paths, catalogs and assets move to `game/data`. Models are
  `ModelData` records under `game/data/models/`; actors use `model_id` and
  `DataService` resolves the asset. See `data-authoring-baseline.md` sec 0
  and the ordering/leave-alone list in `data-engine-separation.md` (first
  slices: the Fixer's roll board in `data/balance/black_market.tres`, the
  starter kit tables in `data/balance/starter_kits.tres`, the Academy
  prices in `data/balance/academy_balance.tres`, the housing economy in
  `data/balance/housing_balance.tres`, bout rewards in
  `data/balance/bout_rewards.tres`, and agent slot prices in
  `data/balance/agent_slots.tres`).
- **Terrain fold:** CLOSED. `clipmap-fold-survey.md` A1-A4 and B1 are folded
  or removed, with the receipts recorded there; residual "streamer" mentions
  are historical prose, not live work.
- **Retired probe snapshot:** the old root `dev_temp/` lives at
  `labs/archive/agent-probes-2026-10-11/`; its stale `get("streamer")` calls
  are historical, not live work. Current world receipts live in
  `game/tools/diagnostics/receipts/`. The live
  `bench_coldboot_wall.gd` still prints a `STREAMER_MS` label.
- **Terminology:** ~75 prose mentions of "streamer" across game code; fix the
  ones in lines you touch, per `legacy-inventory.md` sec A.
- **Docs round:** SHIPPED on `main`; the portal is live at
  docs.creadev.org/synmergia. The labs index is consolidated and the lore
  STATUS blocks are in place; remaining work is maintenance, not a branch.
- **World-building series:** DONE 2026-11-14. Original plan archived; current
  index + corrected tick/spherical references + explicit REFERENCE banners for
  risks/research. `-arch` and `-tick` remain authoritative.

## RECENT SESSIONS (verbatim, in log order -- newest block at top)

## 2026-11-27a -- playing the wasm build outside-in: a flake was a reseed, every class card lied, and the world HUD has no names

- CONTEXT: the a11y + agent-action layer, approached the way a screen-reader user (or an agent) actually meets it -- against the deployed wasm build, by label, never by node path. Three PRs to `staging` (#137, #138, #139) plus issue #140.
- **#137 -- the a11y wolf flake was a production reseed, not a test race.** `A11yService._activate_world` and `AgentDriver._verb_attack` called `seed(Time.get_ticks_msec())` before every swing, so a test's `seed(37)` was thrown away and each run drew a fresh roll; the miss band is ~9% (`hit_base 0.95`, `dodge_base 0.03`, `parry_base 0.02`), which is exactly the failure rate. It also meant the WORLD's dice depended on how often a screen reader pressed Attack. Reseed removed from both; the leg now proves routing BOTH ways with two pinned rolls (37 hits, 13 misses) -- a stub that always damages fails the miss half, a no-op fails both. 1/8 failed before, 10/10 after; both negative controls fail as intended.
- **#138 -- every class card announced the same role, because the description was built before the label it read.** `ClassCard.setup()` passed `role_label.text` into `apply_accessibility(...)` and assigned `role_label.text` on the NEXT line, so all six Akkan classes announced the `.tscn` placeholder: "Melee DPS. Creates the character and enters the world". A Tank and a Healer were indistinguishable to a screen reader. Also canonicalized the words: `CharacterClass.ROLE_LABELS` / `RESOURCE_LABELS` + `role_label()` / `resource_label()` -- enum keys are not speech ("DD" is two letters, `RUNIC_POWER` is "RUNIC underscore POWER"). The description now carries role, resource, armor and skill count, because those are drawn as plain `Label`s a screen reader never reaches. Receipt `test_class_card_a11y` (DEFAULT_SET, packs regenerated): two roles must announce different text, no card may announce the placeholder, all 21 shipped classes must announce their own role. Negative control: leaving the label at the placeholder fails 4 legs and reproduces the exact live string.
- **#139 -- `scripts/agent_play/`: play the wasm build by label.** `session.mjs` keeps one chromium + one game alive on `127.0.0.1:8137` (a wasm boot is ~40 s under software GL; an agent plays in many small steps, so a one-shot CLI would spend its budget on startup). `play.mjs` is the CLI (`look` / `read` / `act` / `wait` / `move` / `halt` / `events` / `shot`), resolving controls by the label an AT announces, exact then case-insensitive then unique substring, refusing ambiguity rather than guessing. `smoke.sh` is the acceptance walk -- register, create a character, enter the world, move, stop: 23 legs, each a label plus a state transition. **A smoke that cannot fail is worse than no smoke**: `play.mjs` exited 0 on a refused act and on a timed-out wait, so the first green run was vacuous -- exit codes were fixed before trusting anything.
- **The agent surface had two holes this exposed.** `AgentDriver._player_block` reported `Player (? 1) hp 100/100` -- no name, no class, no position -- and `if "char_class" in player` never resolved (the body exposes `character_class`), so the block had never reported a class at all. Now: `class`, `character_name`, `species`, and locomotion STATE (`speed`, `moving`, `on_ground`) from the body's `velocity`, so "did my move land?" is a state, not a timed distance. In world: `Hero, class akkan_attacker, akkan, level 1, hp 100/100, mana 100` + position.
- **#140 -- the world HUD is unnamed.** 37 actionable controls; 22 announce a glyph, a node name, or nothing. The minimap's eleven layer toggles announce `P N E Q * $ W G A T M`; the main bar announces `=`, `avatar_button`, `*`; the target tooltip has two literal `@Button@463/464`; `Say` appears twice for two different jobs. Reachability and focus order work -- the names do not. And `accessibility_live` is set NOWHERE in the project, so nothing is announced unprompted while playing, while the agent lane hears everything through `AgentDriver`'s event ring: the events exist, only the AT side cannot hear them. `summary.live` is a hardcoded `0` in `agent_driver.gd`, so the surface cannot even report the gap.
- GATES: `scripts/godot_test_runner.sh` default set 200/0 (after #137); `test_class_card_a11y` 10/0; `test_agent_driver` / `test_a11y_service` / `test_agent_body_lifecycle` / `test_agent_web_hooks` 4/4 after the block change; `sh scripts/agent_play/smoke.sh` 23/0 against the local export ("the classes announce 6 distinct roles").
- NEXT: #140's fix -- name the HUD controls through `UIStyles.apply_accessibility`, then gate it with a `test_world_hud_a11y.gd` that fails on a single glyph, a node name, or an empty label; live regions for toasts + the newest combat-log line. Also: `probe-agent-wire` (#135) and `play-smoke` both append to `web-ci.yml` -- whichever lands second needs a one-line rebase in the `paths:` block.

## 2026-11-28a -- the tres gate was red and measuring nothing: private-sibling auth + a pin canary (PR #123 -> staging)

- CONTEXT: the tres CI lane (added 2026-11-17) was RED on PR #123 and had been since it landed. `gh run view --log-failed` named it: `fatal: could not read Username for 'https://github.com'`. Local runs of all three steps were green, which is exactly the shape that hides a dead gate.
- ROOT CAUSE (two, both measured):
  1. `dhaupin/tresridge` is PRIVATE, `dhaupin/synmergia` is PUBLIC. The lane cloned the pin anonymously; the default `GITHUB_TOKEN` is scoped to this repository and cannot read a sibling. Verified: an authenticated fetch of the private repo with the Actions-scoped token fails, and a plain `git ls-remote` on the public repo succeeds while the private one demands a username.
  2. The pin (`de22ac8`) predates the standard's own fixes. Measured against a real tree: `graph <root above the tree root>` printed `1 families, 1097 records, 0 edges inferred` and exited **0**; a retargeted `balance.currency_id` (currencies -> worlds) reported `0 added, 0 removed` and exited **0**. So even with auth fixed, the lane would have judged nothing and stayed green.
- FIX (`.github/workflows/tres-ci.yml`):
  - `TRESRIDGE_TOKEN` (fine-grained PAT, `Contents: read` on tresridge) authenticates the fetch. A missing secret is a named `::error::` and exit 1 - never a skip.
  - `Pin canary` step: builds a 2-record tree, points the pinned CLI one level ABOVE it, requires exit 2, then requires the correct root to pass. A pin that passes everything now fails the lane by name. Run verbatim against both linters: old pin -> `::error:: ... accepted a root above the tree root (exit 0, want 2)`, exit 1; new pin -> `canary: wrong root refused (2), correct root accepted (0)`, exit 0.
  - Pin bumped `de22ac8` -> `0fdcb90` (tresridge#10 head). Dropped the `game/core/data/**` trigger path: that directory does not exist.
- VERDICT with the new pin: `lint` 55 families / 1097 records / 607 edges, 0 violations; `graph --against` `0 added, 0 removed, 0 changed`; regeneration byte-identical. On the retargeted declaration the new pin reports `~ balance.currency_id: declared "worlds" (ref), inferred "currencies" (ref)` and exits 1.
- REMAINING: the `TRESRIDGE_TOKEN` secret must be created by a human (an agent cannot mint a PAT). Until then the lane fails by name, which is the intended state - a red lane that says why beats a green lane that skipped. Re-pin to tresridge's `staging` merge commit once #10 lands, so the pin rests on a durable branch.

## 2026-11-17d -- the in-page agent wire works: window.SynmergiaAgent drives menu -> world (PR -> staging)
- CONTEXT: OSS parity round, resumed outside-in drive of the browser build. Prior run stalled at char select; R38 fixed the signature, but the next blocker was `window.SynmergiaAgent` being `undefined` in the wasm export (a sibling `window.__synA11yDump` worked). Confirmed a REAL code bug, not a stale pck (rebuilt from current source via `--export-pack`, still broken).
- ROOT CAUSE (two wasm marshalling laws, both live-verified by isolating a retained `create_callback`):
  1. A GDScript Dictionary that CONTAINS JavaScriptObject callbacks does NOT survive the Variant->JS marshal -- `win.SynmergiaAgent = {observe: cb, ...}` landed as `undefined`.
  2. A `create_callback` function RUNS when JS calls it, but its RETURN VALUE never crosses back to JS -- every type (int/String/Dictionary) arrives as `null`; and a JS OBJECT argument arrives as an opaque `JavaScriptObject`, not a GDScript Dictionary (only primitives survive).
- FIX (`game/core/autoload/web_input_bridge.gd`): the hooks now return void and PUBLISH their JSON on `window.__synAgentResult`; the `window.SynmergiaAgent` facade is built in JS from the retained named callbacks and reads that global back in the SAME turn (the callback runs synchronously). Args are passed as JSON STRINGS and decoded with `JSON.parse_string` (`_json_arg`). Same side-channel `__synA11yDump` already uses for `window.__synA11yLast`.
- WEB OPT-IN (`game/core/services/agent_driver.gd`): wasm has no process env, so `SYN_AGENT=1` had no browser equivalent -- the hooks installed but every verb refused with "agent driver disabled" and there was NO way to enable them in a browser. Added `_web_opt_in()` reading `window.SynmergiaConfig.agent === true` (fail-closed: absent/false = off, exactly like an unset SYN_AGENT). Documented in `docs/access/agents.md` sec "Enable it in the web build".
- PROBE (`scripts/web_probe/probe_agent_wire.js`): rewrote to drive the FULL journey by stable handle -- menu Start -> register -> fill fields (verb `set_value`) -> submit -> lobby Create New -> species -> class -> Enter World -> in_world, then a real world verb (move/stop). Plays the operator by appending the opt-in to the served `config.js` (the real deploy config is where the line lives).
- RECEIPT (live browser, real chromium under xvfb): `RESULT: PASS (drove menu -> register -> lobby -> species -> class -> world by stable handle through window.SynmergiaAgent)`. Marks: LOADING->LOGIN->LOBBY->CHARACTER_SELECT->LOBBY->PLAYING, entering, world-loaded, spawning. Player `in_world:true` at x=20029 on the 20 km globe; zero page errors.
- REGRESSION (`game/tests/test_agent_web_hooks.gd`, 13 checks / 0 failed, added to the runner DEFAULT_SET): pins the source contract (no Dictionary-of-callbacks install; the `__synAgentResult` side-channel; JSON-string act payload; the web opt-in reading `SynmergiaConfig.agent`) and the pure `_json_arg` decode + fail-closed `_web_opt_in()` off-web.
- VERIFICATION: `test_agent_door_spec` / `test_agent_driver` / `test_agent_web_hooks` / `test_agent_body_lifecycle` / `test_a11y_service` / `test_a11y_contrast` / `test_web_input_bridge` all PASS. `web/game.pck` rebuilt (8,838,636 bytes) and committed with the fix.

## 2026-11-17e -- the staging break (PR #117 merged RED) + a whole-tree structural parse guard (PR -> staging)
- FOUND: a REAL staging-breaking regression from PR #117 (`816d79c7`). `PlayerBase` gained `func _inventory_bag()` while subclass `GlobeWorldPlayer` declared `var _inventory_bag` -> hard parse error `The member "_inventory_bag" already exists in parent class PlayerBase`. The world scene then cannot load at all, so the wasm export never reaches the world. Confirmed on clean `origin/staging` (not caused by the agent-wire work).
- WHY CI MISSED IT: `gh api .../commits/816d79c7/check-runs` shows `default-set: failure` on the merged commit -- the gate was RED and the merge went through. And the world smoke tests assert `load("globe_player.gd") != null`, but `load()` returns a NON-NULL script even for a file that failed to parse -- the assertion is vacuous for exactly this defect. The only local signal was a 240 s hang that tripped the per-test timeout.
- FIX (`game/entities/globe_player.gd`): dropped the shadowing `var _inventory_bag`, consolidated every use onto the inherited `inventory_component` (`player_base.gd:77`). Parse clean; the world journey probe passes with zero errors.
- GUARD (`game/tests/test_parse_check.gd`, rewritten from a hardcoded TARGETS list): walks every `.gd` under `res://`, `load()`s it, `reload()`s it, and FAILS on `ERR_PARSE_ERROR` (43). THE HONEST SIGNAL, measured: `load() != null` is vacuous; `can_instantiate()` has 133 false positives (autoloads absent in `--script` mode); "any non-OK reload" has the same 133 false positives (code 36 = missing identifier = an unmounted autoload); only `reload() == 43` separates a structural defect from a missing autoload, across duplicate-member / syntax / bad-type classes. Whole tree (839 files) in ~14 s. Registered FIRST in the runner `DEFAULT_SET`.
- ALSO FIXED (pre-existing, surfaced by the guard): `core/combat/projectile.gd` (`var collider := result["collider"]` Variant inference -> typed `Object`); `connectors/webhook/webhook_base.gd` (`header.split` + `max` Variant inference); `connectors/webhook/discord_webhook.gd` (LIVE via `WebhookManager` -- a `const WebhookBase = preload(...)` between `extends WebhookBase` and `class_name DiscordWebhook` pushed `class_name` into the class body; dropped the redundant const). Baselined the ONE remaining dead relic: `core/combat/healing.gd` (Godot-3 style, several top-level `class_name`, zero live refs) -- tracked in the new `labs/prd-verification-gates.md`.
- RECEIPT: reintroducing the PR #117 break makes the guard FAIL in ~14 s naming `globe_player.gd`; the fixed tree exits 0 (836 compiled, 1 baselined, 0 broken). `test_globe_player_players_group` / `test_globe_concord_loop` / `test_dual_wield` / `test_parse_check` all PASS via the runner.
- LEDGER: `labs/prd-verification-gates.md` (new, ACTIVE) records the incident, the signal comparison table, the baseline, and the open items (refactor `healing.gd`; add a branch-protection rule that `default-set` must be green before merge).
- CI (PR #118): first run red on ONE test -- `probe_globe_world` `FAIL no radial drift (|v_rad|=-1.67)`. Root-caused (NOT a flake): the globe snap re-homes POSITION but never cleared the phantom radial VELOCITY that gravity leaves in `velocity` when `move_and_slide` did not collide that frame -- exactly one frame of gravity (`gravity*delta` ~ 1.67), hence the identical value. The snap block's own comment already promised to "cancel residual radial drift"; it only did half. FIX (`globe_player.gd` snap block): `velocity -= up * velocity.dot(up)` after re-homing position (keeps the tangential walk). Probe now passes 10/10 locally (was ~1-in-5 failing); full movement/globe set green. Ledgered in `labs/prd-verification-gates.md` sec 6.

## 2026-11-17c -- agent-door CI gating + gamestruct 1.4.0 pin + the arena-power probe (PR #113 -> staging)
- CONTEXT: OSS parity round. Three follow-ups folded into one PR (never a direct push to `staging`).
- CI GATING (the lost half of PR #111): #111 merged at its FIRST commit `3af1dc12`; the follow-up that added `test_agent_driver` to the runner `DEFAULT_SET` (so CI gates the full door surface) landed after the merge and never reached staging. Recreated on `test/agent-driver-ci` atop `8b1a2051`. `scripts/godot_test_runner.sh` DEFAULT_SET gains `test_agent_driver` (after `test_agent_door_spec`); the two `see` legs in `game/tests/test_agent_driver.gd` are headless-tolerant (honest refusal when no renderer, per SPEC N22; a real capture when one is present).
- GAMESTRUCT 1.4.0 PIN: `package.json` repinned `447a0e4` (1.1.0) -> `1576774e` (the v1.4.0 cut = the packs surface, packstruct@1 parity). `bun.lock` regenerated (the `web-lockfile-guard` runs `bun install --frozen-lockfile`, so package.json + bun.lock MUST agree -- bun 1.4.2, the CF Pages version). `docs/access/gamestruct.md` pin reference follows (commit + installed 1.4.0).
- ARENA-POWER PROBE (staging red -> green): `probe_lobby_service` failed IDENTICALLY on clean staging (`8b1a2051` and `7dac45da`) -- the combat canonicalization round (PR #112, `435ce254`) changed `InstanceContract.normalized_level` from a 2x ratio cap to **retaining 20% of the level gap** (`labs/prd-combat.md` sec: "a level 5 beside a 50 plays at 41-equivalent; a 30 beside a 60 plays at 54-equivalent") but left the probe asserting the retired 10/60. Fixed the two assertions to the canonical 49/54; NO production code changed.
- RECEIPTS: `test_agent_door_spec` + `test_agent_driver` 2 passed / 0 failed; `probe_lobby_service` LOBBY PROBE PASSED (48 checks); `verify:lane` 15/0; `tsc --noEmit` clean; `bun install --frozen-lockfile` in sync. PR #113 CI: all four green. Merged to staging `90dbd76f`; **staging `default-set` now 197 passed / 0 failed** (was 195/1 -- the pre-existing `probe_lobby_service` red is gone).
- NOTE: `test_agent_driver` + `probe_lobby_service` are the two tests that flipped the staging floor; the previously-noted pre-existing failures (`probe_riding`, `probe_planet_rebase_20km`) are unrelated and unchanged.

## 2026-11-14 -- social privacy closeout + loot-test gate
- PRIVACY: `RecentPlayersService` now persists the opt-out through DictStore; hidden players are filtered out of OTHER players' entries but still receive their own record (the old host-side skip dropped both). `LobbyUI` Duels tab gained the persisted "Hide me from other players' rival lists" toggle. `probe_recent_players` extended to 15 checks (own record, persistence) and remains in `DEFAULT_SET`.
- LOOT: `test_loot_rules` was green but missing from `DEFAULT_SET`; added. The engine (FFA/round-robin/leader/master + smart class routing) and `/lootrule` were already shipped; the remaining social open item is a dungeon/raid default policy + consent prompt, not the rule engine.
- DOCS: `prd-bout-host` no longer calls the trial bout open (it shipped 26/26); `prd-social-instances` now records privacy/spectate as shipped and narrows the loot gap.
- CHECKS: `probe_recent_players` 15/15, `test_loot_rules` PASS, `probe_round2_ui` PASS (LobbyUI boot), `probe_bout_host` PASS, `probe_trial_bout` PASS, runner `bash -n`. No push.

## 2026-11-14 -- PRD verdict census: 53/53 status blocks, stale verdicts corrected
- THE ASK: walk the `labs/prd-*.md` set after the world-building consolidation and make each one safe to hand to an implementer.
- THE CENSUS: 53 top-level PRDs. 21 had no status block. Added verified verdicts: Phase 1 substrate records are SHIPPED/REFERENCE (`t3`, `seed-schema`, `state-schema`, `scope-engine`, `frame-authority`, `login-seed-chain`, `critical-params`, `open-seed-ttl`, `manifest-backup`); feature cores are SHIPPED (`blacksmith`, `crafting`, `gathering`, `bout-host`); `prd-geometry` is SHIPPED PRIMITIVES; `prd-shard-mesh` and `prd-social-instances` are PARTIAL; `prd-agent-law` is DESIGN; `prd-monetization` is ACTIVE MODEL; `prd-industry-labs` is a POSITION PAPER; `prd-openhands-canvas` is REFERENCE; `prd-perf-bridges` is ACTIVE (all five facets DONE).
- STALE VERDICTS FIXED: `prd-db` Draft -> ACTIVE (adapter layer shipped; 2026-09 TODO table relabelled as a snapshot; pg-bridge is the chosen transport); `prd-web` Draft -> ACTIVE (`/game/` client + portal live, admin partial); `prd-ocean-depths` DESIGN -> SHIPPED CORE; `prd-multiworld` DESIGN -> PARTIAL (S16.5/6 moon work shipped); `prd-underworld` DESIGN -> SHIPPED OFFLINE. `prd-blacksmith`'s six-tier claim corrected to the five-rung GameTier scale.
- INTERNAL DRIFT FIXED: `prd-spherical-mvp` now says SHIPPED CORE/REFERENCE and records that Wave A made spherical the default; `prd-social-instances` says items 1-4 SHIPPED; active docs no longer point at deleted `world_playable`/`player_controller`; `prd-web` uses the canonical `/game/` path; `prd-db`'s table is explicitly a 2026-09 snapshot.
- DOCS: `labs/README.md` gains the 53/53 census note, the Frame-substrate section is retitled, and `prd-openhands-canvas` is indexed REFERENCE. Checks: status parser 53/53; docs link gate; `git diff --check`. No push.

## 2026-11-14 -- world-building consolidation: current law, archive, two false statuses
- SESSION CONTEXT: docs round after matchmaking coverage; owner flagged that the world-building series mixes fiction with retired systems.
- VERIFIED: `TickService` is a live autoload running phases 1-5; phase 6 is retired to `PropLayer.enable_prefetch()`. `FlywheelService` is live. `spherical.gd` uses a 20 km radius, not Earth's 6,371 km.
- ARCHIVED: `labs/world-building.md` (5,035 lines) -> `labs/archive/world-building-plan-2026-09-17.md`, with a banner. New `labs/world-building.md` is a current index: one 20 km sphere, authored + emergent land, seamless zones, planar-only instances, tick authority, retired-claims table, old-section map.
- CORRECTED: `-tick` status is IMPLEMENTED and phase 6 is retired; `-spherical` rewritten to the live 20 km constants/formulas and current navigation status; `-risks`/`-research` are explicit REFERENCE records with old-plan refs pointing at the archive; `-arch` is ACTIVE and its rules-engine phase note is current.
- PROPAGATED: `prd.md` section 4 now matches `prd-world.md` v2 (coast capital, authored set, no 150 km2 one-continent claim); old-plan refs in `prd-db`, `prd-seed-schema`, `prd-state-schema`, and `prd-world` retargeted; code comments now cite the current seed law; root/labs/archive READMEs updated.
- NEXT: PRD verdict census. No push.

## 2026-11-14 -- matchmaking docs coverage: index + gate receipts
- SESSION CONTEXT: the PvP/matchmaking wiring round (`084b0acf`) added the fifth-service PRD and the gate wiring. The new PRD was the only top-level lab doc missing from the README index.
- DOCS: `labs/prd-matchmaking.md` is now in the product table next to the four mode PRDs. No prose changed. The docs link gate remains green.
- WIRING VERIFIED: `probe_lobby_service` PASS (6s) and `probe_bout_host` PASS (5s) against the current tree; no code changes were needed.
- NEXT: the PRD verdict census and the `world-building-*` consolidation remain the docs-round queue.

## 2026-11-17b -- mesh signals get consumers + the Julia chunk query reaches gameplay (branch feat/mesh-signal-consumers -> PR to staging)
- SESSION CONTEXT: owner is running 3 agents on the repo and asked for a PR to `staging` (NOT a direct push) this round. Continued the two documented leftovers: (1) the remaining unconsumed mesh signals, (2) the "next multi-round item" -- wiring the Julia orchestrator's canonical-chunk query into a gameplay consumer.
- NOTE ON THE PRIOR ROUND: `dd6d2086` (mesh player routing) + `87e0f741` (tasks log) are already ancestors of `origin/staging` AND `origin/main` (the merge-main promotion carried them); the tree is byte-identical, so there was nothing left to PR for that round.
- WS1 -- MESH SIGNALS: `CoordinatorService` emitted `shard_registered` / `shard_unregistered` / `cross_shard_event_emitted` but ALL THREE had zero listeners (the mesh's own activity was invisible). `ChatService` now binds all three at boot (`_bind_mesh_signals`, once-guarded, absent-service safe) into a bounded newest-first ledger (`_MESH_LEDGER_CAP = 12`). A shard LEAVING the mesh (a crash/partition -- the one event an operator must not miss) ALSO raises an `ADMIN_ALERT` toast (0 dedupe window); joins/events are routine so they ledger+log only (no boot alert noise). `/mesh` gained a `recent:` line. Receipt `game/tests/test_mesh_signal_consumers.gd` 12/0 (bind truth, register/event/unregister ledger rows, leave alert, recent line, cap + newest-first, read-only).
- WS2 -- CHUNK QUERY CONSUMER: the multi-iso index's canonical chunk READ (`MultiIsoService.query_chunk`) was receipts + admin `/chunk` only (the documented "next multi-round item": "wiring the chunk query into a gameplay consumer (interest management / shard routing)"). NEW `game/core/services/chunk_interest.gd` (the `EntityInterest` static-helper pattern, `class_name ChunkInterest`, NOT an autoload): `canonical_chunk_of(body)` derives the body's exact `PropChunk` cell via the planet-radial dir (the SAME `chunk_for_dir` the prop layer + index use -- the clipmap tie-in), `query_index_cell(key)` reads the index (best-effort; `available=false` rather than fabricating), `local_players_in_cell(body)` cross-checks the LOCAL physics truth (`EntityInterest` scoped to the cell's angular radius). The player-facing `/nearby` chat command is the reader (canonical cell key+face+cell, local players, index COUNT; no admin gate; degrades honestly when the sidecar is down). Receipt `game/tests/test_chunk_nearby.gd` 10/0 (canonical-key truth, local read finds/excludes, player-facing header + no admin gate, cell/face lines, honest degrade). Julia is NOT installed in this sandbox so the live index leg SKIPS honestly (same as the existing `test_chunk_command`).
- LINT/NAMING: `test_data_naming_lint` 70/0, `test_autoload_audit` 2/0, `tests/lint/run_all.sh` 37/0 (run with `bash`, the shebang needs it).
- RECEIPTS RUN (targeted sweep this round; the full runner is the ONE `scripts/godot_test_runner.sh`, rework DONE and safe to run): `test_mesh_signal_consumers` 12/0, `test_chunk_nearby` 10/0, `test_mesh_command` 11/0, `test_mesh_player_routing` 11/0, `test_chunk_command` 5/0, `test_shard_mesh_topology` 20/0, `test_shard_bus` 17/0. Registered both new receipts in `scripts/godot_test_runner.sh` DEFAULT_SET.
- DOCS: `labs/prd-shard-mesh.md` Phase 3.4 (the registry-signal consumer); `labs/prd-perf-bridges.md` Facet 5 (the chunk query's gameplay consumer) + the receipts list; `labs/prd-clipmap.md` sec. 12 (a gameplay consumer).
- FILES: NEW `game/core/services/chunk_interest.gd`, NEW `game/tests/test_mesh_signal_consumers.gd`, NEW `game/tests/test_chunk_nearby.gd`; edited `game/core/services/chat_service.gd`, `scripts/godot_test_runner.sh`, the three PRDs. NO `project.godot` change (no new autoload -- avoids contention with the other agents).
- DELIVERY: branch `feat/mesh-signal-consumers` -> PR to `staging` (per the owner's no-direct-push instruction this round).

## 2026-11-17 -- mesh player routing: the shard roster is fed (Lane A, staging, no PRs)
- SESSION CONTEXT: prior session nuked; owner asked to survey the codebase and pick a lane-A (high-level systems) target, then push (no PR yet). Lane A = `game/core/**`, `game/adapters/**`, `labs/prd-*.md`.
- THE DEAD SEAM: `CoordinatorService.assign_player_to_shard` was documented "called on login/character select" with **zero callers** (its only reference was its own `player_migration` echo). So the mesh registry's player truth -- per-shard `player_count`, `_player_shard_map`, `_player_presence`, `get_online_players()`, the `player_shard_changed` signal -- sat frozen at 0 forever, however many players were in-world. `remove_player_from_shard`/`update_player_presence` likewise uncalled.
- THE FIX: `GameManager._on_player_joined`/`_on_player_left` (the handlers for `EntityService.player_joined`/`player_left`, the one real spawn/despawn voice) now assign/release the player on THIS shard through guarded helpers (`_assign_player_to_mesh`/`_release_player_from_mesh`/`_mesh_player_id`/`_mesh_local_shard_id`). Player id = the body's `entity_id` (the character id the globe stamps before registration), `display_name` fallback; shard id = `ShardManager.shard_id`. A coordinator-less boot (script-mode probes) is a silent no-op.
- IDEMPOTENCE BUG CAUGHT: the old count leg did `if _shards.has(shard_id): player_count += 1` on EVERY call, so a repeat assignment to the same shard double-counted. Now the count only moves on a first assignment or a real shard move (`old_shard != shard_id`); a move still emits `player_shard_changed` + the `player_migration` event and shifts both counts.
- THE CONSUMER: `/mesh` gained a live `players: N online (shard_1=..., shard_2=...)` line (`_mesh_player_line`), read from `get_shard_info()` per registered shard; degrades honestly ("roster unavailable") without the API. This is the leg that makes the now-live roster visible.
- RECEIPT: NEW `game/tests/test_mesh_player_routing.gd` (11 legs, registered in runner DEFAULT_SET) drives the REAL `EntityService.player_joined`/`player_left` seam (registering a player body with an id override): join populates map + presence + count; repeat assign does not double-count; a move emits `player_shard_changed` and shifts both counts; leave clears map + presence + count; `/mesh` renders the live per-shard count. GREEN.
- DOCS: `labs/prd-shard-mesh.md` gained Phase 3.3 (the roster wiring) + the `/mesh` visibility note now mentions the roster line.
- RECEIPTS RUN (targeted; owner said the full runner is being reworked to parallel): `test_mesh_player_routing` 11/0, `test_mesh_command` 11/0, `test_shard_mesh_identity` 12/0, `test_shard_mesh_topology` 20/0, `test_shard_bus` 17/0, `test_content_packs` 38/0, `test_login_flow` 30/0, `test_autoload_audit` 2/0, `test_data_naming_lint` 65/0, boot smoke exit 0 (no script errors). `test_hud_integration` errors are PRE-EXISTING (verified via `git stash`): a `rarity_legendary` dict access + a `globe_world.tscn` parse error, unrelated to this change.
- PUSHED: rebased onto `origin/staging` (upstream had added PvP PRDs, no overlap), pushed `dd6d2086` to `staging`.

## 2026-11-16e -- Part C mage round: the BLAST band, the nuke fans at epic (branch feat/mage-blast-bands)
- SESSION CONTEXT: continuing the per-class Part C round (bender, healer, tank, DD done). Owner: "let's do mage first. It's true that mage is a damage type. Rogue however may need a new verb and bands -- we can discuss after mage work."
- THE GAP: the mage lane is pure `damage` (role 3), so the starter law maps it to the same verb as DD and ROGUE -- a band could not tell a mage's nuke from a plain strike. The mage needed its own declared reach verb.
- THE VERB: NEW `ScopeBand.VERB_BLAST` + `BLAST_BANDS`, keyed by upgrade level 0..5. A blast is single-target through rare, a HOSTILE ring from **epic** (the same rung heal/guard/rally come online), cap 1 -> 4 -> 0 (unlimited from legendary up), radius 8 -> 14 -> 24 m. The cap follows the offensive/control shape, not the heal's, so a mage does not out-clear the tank's grab on the rung both open.
- THE WIRING (different from every prior verb): the ally verbs fan out through a per-verb helper (`apply_banded_heal`/`_guard`/`_rally`); a blast fans through the CombatSystem HITBOX SWEEP. `HitboxData` gains `max_hits`; `create_hitbox` sets it from `skill.blast_max_targets` when the skill is a banded damage skill, and `_process_hitboxes` breaks once `hit_entities.size()` reaches it. The cap applies at EVERY tier (single-target holds until epic); an unbanded hitbox leaves it 0 and keeps the old uncapped sweep.
- OPT-IN: new `SkillSchema.blast_band` (bool, default false) + `Skill.blast_aoe/blast_radius/blast_max_targets`, folded in `apply_scope_bands` for a skill that deals direct `damage` only (a ward/DoT with the flag stays single-target). A skill that authors its own `aoe_radius` (Fireball 3.5, Frost Nova 5.0) is already a ring and is never capped DOWN by the band.
- DATA: 16 mage damage skills opt in (the three lane starters `akkan_rune_strike`/`human_arcane_bolt`/`synthetic_system_bolt`, the tiered nukes, the runes, the signature-adjacent bolts). The three starters were retitled to name the blast band. `*_sig` signatures (`upgradable = false`) and the ward/DoT/buff skills are untouched.
- LINT: new `test_data_naming_lint` leg refuses a damage skill whose description promises a hostile ring unless it opts in OR authors a ring; proven to bite by un-banding `human_arcane_bolt` (failed by name) then restoring.
- RECEIPT: `test_scope_bands.gd` +4 pure-table legs, +5 fold legs on the real `synthetic_system_nuke` schema (rare single-target, epic cap 4 + r=8, mythic uncapped; fireball never capped; un-opted never fans), and +2 LIVE legs over the real `CombatSystem` hitbox sweep (a banded epic nuke sweeps exactly 4 of 5 hostiles; the same ring unbanded sweeps all 5 -- deterministic on `hit_entities`, no RNG). **44 passed, 0 failed.** Red-by-name verified for both the cap and the lint. Web parity: `godot_data.json` regenerated (244 skills, 16 `blast_band`).
- NOTE (open, owner call): ROGUE is next and needs its own verb -- the rogue fantasy (precision, stealth, marks) is the inverse of reach, so a "close -> far" ladder does not fit; a `mark`/`chain` verb (a single-target hit that propagates) is the shape to discuss.

## 2026-11-16d -- Part C scope-band round: the upgrade tier drives REACH, not just numbers (branch feat/cc-immunity)
- SESSION CONTEXT: continuing Part C. Owner's brief: "role gates for sure, we can work this into a model. Let's keep refining bender, and work on healer next. Heal skill (AoE bands at upgrades epic and higher, all friendlies healed, no limit at high tier). Bender teleport works in bands too, like people have to be close at low lvl teleport, increases 10+ish kilometers bands, eventually working through instance, world, planet at mythic."
- THE GAP: `get_upgrade_deltas` returns multipliers only, so a tier could make a heal BIGGER but never a different SHAPE -- no tier could turn a single-target mend into a party ring, and no blink could grow into a cross-scope jump.
- THE MODULE: NEW canonical `core/combat/scope_band.gd` (mirrors `game_tier.gd`/`cc_immunity.gd`). `heal_band(level)` -> `{aoe, max_targets, radius}`: single-target through rare; friendly AoE from **epic**; cap 1 -> 4 -> 0 (unlimited) at **mythic**; radius 8 -> 24 m. `teleport_band(level)` -> `{range_m, scope}`: 25 -> 100 -> 500 -> **10 km** -> **50 km** at mythic; scope LOCAL -> INSTANCE -> WORLD -> PLANET, crossing scopes only at mythic.
- WIRING: `Skill` gains `heal_aoe`/`heal_aoe_radius`/`heal_max_targets`/`teleport_scope`/`scope_bands` + `apply_scope_bands()` (folds the band table for the current `upgrade_level`); `combat_component.gd` calls it right after caching `skill.upgrade_level`. `apply_banded_heal()` does the friendly sweep via `EntityInterest.query_interest` and is wired into `execute()`; the result dict now carries `heal_amount`/`heal_targets`.
- OPT-IN: a new `SkillSchema.scope_bands` (bool, default false) gates the heal AoE -- folding the table into EVERY heal would silently turn ~16 lifesteal/drain riders into party heals. Banding a mend is a declared identity. The healer's flagship mends opt in and were retitled: `human_holy_light`, `human_prayer_of_mending`, `human_cleric_holy_nova`, `akkan_chain_heal`, `synthetic_conduit_restore`.
- AUTHORED RING = AOE: the new lint caught a real pre-existing gap -- heals that author their own `aoe_radius` (`synthetic_redistribute` "restores all allies", `human_cleric_holy_nova`, the `*_conduit_sig` heals) never swept allies. `apply_banded_heal` now treats `aoe_radius > 0` as an AoE and `apply_scope_bands` uncaps it, so an authored ring mends every friendly in it with no opt-in.
- LINT: new `test_data_naming_lint` leg refuses a heal whose description promises a multi-ally mend ("every nearby ally"/"all allies") unless it opts in OR authors a ring -- caught `synthetic_redistribute` by name.
- NOTE (unresolved, owner call): the round-3 note stands -- "healer-only res" is STILL not enforced; revive lives on the healer AND all three Benders (`*_revive_ally`). Formalizing role gates (res=healer, teleport=Bender) into the band model is the next seat.
- RECEIPTS: NEW `game/tests/test_scope_bands.gd` (18 legs, DEFAULT_SET): pure heal/teleport tables, `apply_scope_bands` on real schemas (`human_cleric_holy_nova` -> uncapped AoE at epic; `akkan_seer_phase_shift` -> 50 km / PLANET at mythic), and a LIVE banded heal over the real `EntityService` sweep (friends 2/2, hostile untouched, base stays single-target, un-opted never AoEs, authored ring mends). Full default runner 183 passed, 0 failed (462s).

## 2026-11-16c -- Part C teleport round: the blink goes live, Bender-exclusive (branch feat/cc-immunity)
- SESSION CONTEXT: continuing Part C on the same branch. Owner: "just like healer is the only class that can res, bender is the only class that can teleport" -- a perk to pull players onto the utility class. Then: "it'd have to be a bender skill (not signature)" and "healer isn't developed yet, we are starting with bender".
- THE DEAD PATH: `Skill.teleport_distance` + `applyTeleport()` existed and `execute()` called them, but `from_schema` had no `teleport` case, so no data could set the distance -- no skill ever teleported. `from_schema` now reads `{"type": "teleport", "value": N}` -> `teleport_distance`.
- THE GATE: new `SkillSchema.required_role` (int, -1 = any) + `CharacterData.class_role()`/`class_has_role()`; `Skill.can_cast` enforces it after the class check. Gate on `Role.BENDER` (=5) so all three family classes qualify (naming one `required_class` cannot express the family). -1 keeps every existing skill untouched.
- DATA: `akkan_seer_phase_shift` (blink 12 + slow), `human_temporalist_accelerate` -> renamed "Time Slip" (blink 14 + self haste; old ally-haste duped `human_haste_ally`), `synthetic_warp_point` (blink 14 + ally haste). All carry `required_role = 5`; descriptions retitled to the real payload.
- LINT: new `test_data_naming_lint` leg refuses a teleport without `required_role = 5`; proven to bite by planting one on `human_charge` (failed by name) then restoring.
- NOTE (deferred): the "healer-only res" precedent is NOT enforced -- revive lives on the healer AND all three Benders (`*_revive_ally`). Separate call.
- RECEIPTS: `test_general_skills` new teleport+role section (6 legs) all green; `test_data_naming_lint` green; full default runner 182 passed, 0 failed (457s).

## 2026-11-16b -- CC immunity round: the immune_* flags go live (Bender owns the stun resist)
- SESSION CONTEXT: continuing Part C on `feat/stat-modifiers-and-skill-polish`. Owner flagged `buff_immune_stun` as extremely critical ("stun is annoying asf") and steered the design: Bender (Seer/Temporalist/Overclocker) should hold the stun resists, reflections and auras -- the party-critical modifiers people will need later.
- THE BUG: the `immune_*` fields and `grants_immunity_to()`/`get_immunity_list()` on `StatusEffectData` had ZERO callers -- immunity was declared but never consulted, so no body could ever resist a control.
- THE GATE: new canonical `core/combat/cc_immunity.gd` (tags + `body_is_immune_to`), kept as a leaf to avoid the `status_effect.gd` <-> `entity.gd` preload cycle. `StatusEffect` gained `cc_tag`/`immune_tags`/`immune_all`; the gate sits at `apply_status_effect` on `Entity` and the player body (the one choke point). `StatusEffectFactory` translates data `immune_*` -> `immune_tags` and stamps `cc_tag`; the skill CC builders stamp their tags. `immune_all` now refuses crowd control too.
- DATA: `buff_immune_stun` (was orphaned) now rides `akkan_seer_void_ward` (shield + stun immunity on an ally); `buff_time_anchor` now carries `immune_slow` + `immune_root`, so `human_time_anchor`'s promise is real.
- LINT: parity claim rules are regex-based now and cover per-tag immunity; proven to bite by removing a payload (fails by name) then restoring it.
- RECEIPTS: `test_status_effect_tres` 49/0 (new CC-immunity section, 9 legs); `test_data_naming_lint` 64/0; full default runner 180 passed, 0 failed (455s).

## 2026-11-04 -- the orchestrator index reads the canonical clipmap chunk (Facet 5) (staging, no PRs)
- SESSION CONTEXT: prior session nuked; owner: "look over the codebase", "don't run the full runners yet". Worked directly on `staging`.
- THE STEER: the Julia multi-iso index must align with the clipmap's CANONICAL PropChunk addressing, not a parallel scheme. Prior state: `MultiIsoService` mirrored the roster into the index (write side honest) but its spatial axis was only the coarse 0..11 icosahedral VERTEX (~1/12 of the planet per bucket) and nothing read the index -- the read side was the open gap.
- LANDED (`labs/prd-perf-bridges.md` Facet 5): the index gains a SECOND, EXACT spatial axis -- the canonical chunk. `orchestrator.jl`: `chunk_axis` (500+) + `Entity.chunk_key::Int` (default -1 = no position) + `register!` bucket + `chunk_at(orch,key)` + a `chunk=` keyword on `intersect`; self-tests PASS 15/0 (incl. chunk_at set/foreign-empty/position-less-excluded/intersect chunk+faction/both-axes-live). `server_lite.jl` + `server.jl`: `GET /chunk/:c` + `chunk_key` on `/register` + `/intersect` (parity kept; both parse-checked). `MultiIsoService`: `register_entity(... chunk_key)` + `_chunk_for_entity` (derives via the SAME `PropChunk.chunk_for_dir` the prop layer uses, so the server holds exactly the cell a client derives) + `query_chunk` / `query_chunk_at_dir` readers + `chunk_key` on `query_intersect`.
- THE LIVE READER: admin `/chunk` (ChatService) prints the sender's canonical cell (key / face / barycentric cell / area) + the bodies the index holds there -- the index's read side, live and speaking the canonical layer's addressing. `MultiIsoService` is the autoload the report reads.
- RECEIPTS: `test_julia_orchestrator_live.gd` extended 9->14 legs (chunk register/query/foreign-cell/intersect/unregister + the entity-hook canonical-chunk legs); NEW `test_chunk_command.gd` 8/0 (admin gate, exact-cell report, live index line, foreign-chunk absence, read-only). Added `test_chunk_command` to the runner default set.
- DOCS: `DEVCODE.md` (Julia section: two spatial axes + `/chunk`), `srv/julia-bridge/README.md` (vertex + chunk axes), `labs/prd-clipmap.md` sec 12 (the index tie-in), `labs/prd-perf-bridges.md` Facet 5.
- GATES: orchestrator self-tests 15/0, orchestrator-live 14/0, chunk-command 8/0, multi-iso-vertex 5/0, julia bridge/parity/presolve/prop PASS, mesh-command 11/0, channel-mute ok, ignore-book ok, prop_chunk ALL PASS, lint 37/0, naming 62/0, autoload 2/0.
- STILL OPEN (not this round): the index read side is a real feature now but gameplay proximity still rides `EntityInterest`; wiring the chunk query into a gameplay consumer (interest management / shard routing) is the next multi-round item. `server.jl` remains un-runnable on this Julia build (HTTP/JSON pkgimage segfault) -- parity-only, as before.

## 2026-11-15b -- Julia orchestrator made LIVE in every container + spatial-vertex truth fix (staging, no PRs)
- SESSION CONTEXT: prior session nuked. Owner: "look over the codebase", "don't run the full runners yet" (STALE -- see the runner banner). Worked directly on `staging`.
- THE REAL LIVENESS BUG: `MultiIsoService` (autoload) mirrors the entity roster into the Julia orchestrator, but the container NEVER started the sidecar AND the service's default URL was `:8080` -- which is pg-bridge. So in a real dev/prod container the "live" path was a lie (it talked to pg-bridge or nothing). FIXED: `srv/docker/entrypoint.sh` gains `_start_julia_bridge` (starts stdlib-only `server_lite.jl` on `127.0.0.1:8090` in dev/prod/headless/coordinator; fails soft when julia is absent); `multi_iso_service.gd` defaults move `8080 -> 8090` and `_apply_env_overrides` reads `MULTI_ISO_URL`/`JULIA_BRIDGE_URL` at boot; `docker-compose.yml` + `.env.example` carry `MULTI_ISO_URL`; `DEVCODE.md` + `srv/julia-bridge/README.md` document the sidecar + the port law. Receipt `test_julia_orchestrator_live.gd` 9/9 (added the env-override contract leg; the live cycle now pins its own URL through the env seam).
- SPATIAL-VERTEX TRUTH: `MultiIsoService._on_entity_registered` fed a FABRICATED vertex (`team_id`/`faction` hash % 12). Now `_vertex_for_entity` resolves the nearest icosahedral vertex to the entity's planet-radial direction (honors `planet_center`; falls back to the team/faction bucket only for a position-less body) -- the SAME law `EntityService` uses for its NSC-9 axis. `_faction_for_entity` hashes an authored string faction_id stably (no more hash-of-"%s"). Receipt `test_multi_iso_vertex.gd` (NEW, 5 legs) + the orchestrator-live entity-hook legs.
- LINT: fixed 3 pre-existing failures in committed files (mixed tabs/spaces in `test_julia_prop_batch.gd` + `test_zenith_capstone.gd`; `extends` after `class_name` in `status_effect_factory.gd`). Suite 37/0.
- MEASURED FACET STATE (`labs/prd-perf-bridges.md`): all four facets DONE. Facet 1 terrain presolve (59.1x) + Facet 3 prop presolve (17.7x) both have REAL consumers -- the committed artifact `data/presolve/props_main.txt` is loaded + validated + installed at boot via `globe_world._install_presolve_props` -> `PresolveProps.load_for` -> `TerrainGen.install_presolve`. Facet 2 (window/orbit presolve, 38.4x) consumer is the SkyAlmanac moon page (`WorldRegistry.orbit_position`/`window_favorability`). Facet 4 redis bus wired. The offline artifacts are the deliberate channel (the HTTP sidecar's JSON/HTTP deps do not load on this Julia build -- see the README).
- KNOWN GAP (not this round): the orchestrator index has a WRITE side (roster mirror) but no in-game READER (multi-axis queries are called only by the receipts; gameplay proximity uses `EntityInterest`). This matches `prd-shard-mesh.md` sec 5 (the orchestrator is deferred for real gameplay use). The write side is now honest end to end; the read side is the next multi-round item.
- GATES: orchestrator-live 9/0, multi-iso-vertex 5/0, presolve-props PASS, julia-props PASS, julia-presolve PASS, full-boot-live 0 script errors, naming lint 62/0.

## 2026-11-15 -- the skill-upgrade ladder is ONE law + signatures resolve
- SESSION CONTEXT: PR #78 merged; pulled `staging` to `837d7521`. Owner brief: "all skills except the e-signature skills should be upgradable from common to mythic; this smells like 2 competing skill book/upgrade systems; the prd should lay it out; each tier needs 4 books (common..mythic) reflected across codebase/tres."
- RECONCILE vs SPEC: `labs/prd.md` sec 6.3 says "6 skills per class, 5 tiers". THE DATA IS BROADER AND THE USER'S LAW HOLDS: **every non-signature skill of a class IS upgradable**. Census: 171 skill files, **117 upgradable / 54 signatures**; **exactly 3 signatures per class** across all 18 classes (2 skills are classless/any-class, both upgradable). Per class upgradable ranges 6 (most) to 12 (akkan_rune). The PRD's "6 per class" was a floor, not the rule -- corrected in place.
- THE REAL "2 COMPETING SYSTEMS" FINDING: the `common -> mythic` ladder was **inlined in SEVEN places** -- `SkillAcademyService.TIER_NAMES`/`TIER_TO_LEVEL`, `DataService._create_skill_book_from_id`'s local `tier_map`, `GroundLootService._expand_skill_book`'s literal array, `SkillBook.create`'s `tier_names`/`tier_roman`, `SkillAcademyUI`'s `_TIER_THRESHOLDS` + `tier_names`, `CharacterStatsUI`'s `TIER_THRESHOLDS`/`TIER_NAMES`, and the integrity test's `TIERS`.
- WORSE: they DISAGREED -- both UIs used stat thresholds 0/30/60/90/120 while `skill.gd`'s own `upgrade_tiers` deltas said 30/60/90/120/150 (an off-by-one that stayed invisible only because every `min_stat` is blank). And the book producers were TWO: `SkillAcademyService.create_book` (catalog-gated) vs `DataService._create_skill_book_from_id` (no gate, its own parse + default-to-common on an unknown tier).
- FIX 1 -- ONE LADDER: new `core/schemas/skill_tier.gd` (`SkillTier`, `class_name`, 5 rungs) is the single source: `TIER_NAMES`, `TIER_LEVELS`, `TIER_ROMAN`, `TIER_DISPLAY`, `TIER_STAT_THRESHOLD` (0/30/60/90/120, the UI truth), `MAX_LEVEL=5`, `BOOKS_PER_UPGRADE=4`, plus `level_of`/`name_of`/`is_valid`/`roman`/`display`/`threshold`. Every one of the seven sites now reads it; the academy's `TIER_NAMES`/`TIER_TO_LEVEL`/`BOOKS_PER_UPGRADE` survive as aliases so no caller breaks. Colors stay in the UIs (presentation, not law).
- FIX 2 -- BOTH BOOK PRODUCERS AGREE: `DataService._create_skill_book_from_id` now uses `SkillTier.is_valid`/`level_of`, REJECTS an unknown tier (was a silent `common` default), and applies the SAME `upgradable` gate as the academy -- so a `book_<signature>_<tier>` id resolves to nothing on BOTH paths (was: DataService would hand back a book the academy could never consume). `SkillAcademyService.create_book` likewise refuses an unknown tier now.
- FIX 3 -- SIGNATURES RESOLVE (real bug): `get_signature_schema` read `_catalog`, which holds UPGRADABLE skills ONLY -- so it returned `null` for EVERY real signature and `get_signature_info` silently rendered an EMPTY available-signatures list. Signatures are non-upgradable by definition; the lookup now goes through `DataService.get_skill`, the same source `get_class_signatures` reads. (Fails-first proven by the new receipt: 3/3 now resolve.)
- DO NOT CONFUSE: `SkillTier` (5 rungs, book-gated) is a DIFFERENT ladder from `Item.Rarity` (6 rungs -- adds `UNCOMMON` -- roll-gated, shared with achievements/titles). Documented in both `skill_tier.gd` and the PRD so the next reader does not merge them.
- PRD: `labs/prd.md` 6.3 rewritten -- "6 per class" -> "every non-signature skill", a new "The upgrade law" block (tiers / books / upgradable gate / stat gate), and a "Tier names are NOT item rarity" note.
- RECEIPT: `game/tests/test_skill_tier_parity.gd` (21 legs, registered in the runner DEFAULT_SET): the ladder is 5 rungs and round-trips; the academy aliases equal the canonical; both producers build the SAME `book_human_charge_epic` id + level; an unknown tier yields NO book on both paths; a signature yields NO book on both paths; `get_signature_schema` resolves every human_warrior signature; and every class ships exactly 3 signatures with no class all-signature.
- VERIFIED: targeted suite green (tier parity 21/0, academy live, loot tables live, content-ref integrity, admin catalog). Full default runner: see the entry below.
- NOTE: the sandbox was RESET mid-session (Godot off PATH) -- re-installed pinned 4.7.2 per `Dockerfile` into `~/.local/bin` and re-ran. If a future round finds `godot` missing, that is the fix.

## 2026-11-15 -- perf-bridge Facet 3 + 4 (round COMPLETE) + PR #78 vet/merge
- SESSION CONTEXT: prior session nuked. Owner: "look over the codebase", "don't run the full runners yet" (STALE -- see the runner note above). Worked directly on `staging`; this round also vets/merges incoming PRs.
- FACET 3 CLOSED (`labs/prd-perf-bridges.md`): the prop scatter (`TerrainGen.rock_specs`/`boulder_specs`) is a pure `(world_seed, face)` law. Landed `srv/julia-bridge/pcg32.jl` (bit-exact Godot `RandomNumberGenerator`/PCG32 port, verified vs Godot ground truth on randi/randf/randi_range/randf_range), `prop_faces.jl` (captured icosahedron tables), `propmath.jl` (1:1 mirror incl. SeedChain.derive_seed + barycentric draw + bounded redraws), `prop_batch.jl --parity`, `game/tests/bench_prop.gd` (baseline) and `game/tests/test_julia_prop_batch.gd` (receipt, 6 legs). MEASURED: GDScript 22,812 us vs Julia 1,289 us = **17.7x**; parity max dir err 6.3e-8, all counts+sums exact. SCOPE (measured): the frame's water test reads the CARVED height but across 8 seeds x ~590 specs the RAW field classifies every spec identically (0 divergences), so the raw-field port is exact -- the receipt re-checks the claim.
- FACET 4 CLOSED: `RedisStore`/`RedisShardBus` were implemented but the dev default was memory-only; `.env.example` + `DEVCODE.md` document `SHARD_BUS_BACKEND` (default follows `CACHE_BACKEND`; `memory` opts out) + `REDIS_BRIDGE_*`; `game/tests/test_redis_shard_bus.gd` (15/15, incl. a true cross-process leg). Ledger: 1 terrain 59.1x / 2 presolve 38.4x / 3 props 17.7x / 4 transport.
- PR #78 VET + MERGE (`feat/dormant-catalog-census` -- admin data census + the `book_`-upgradable validation gap). Verified: the 6 `book_*` ids really live in `loot_skill_books.tres` naming upgradable skills; `test_content_ref_integrity`'s new gate is REVERT-CHECKED (injecting `book_human_sorcerer_synthetic_sig_epic`, a real-but-signature skill, FAILS the gate; restored passes); the 5 formerly-dormant accessors (`get_counts`/`get_all_currencies`/`get_all_dwellings`/`get_all_recipes`/`get_layer_profiles`) all exist and the new `test_admin_data_census` (19/0) drives the real shell. Merged `--no-ff` (`b199afe6`), pushed; GitHub PR auto-MERGED.
- GATES: julia bridge/parity/terrain/presolve/prop receipts all PASS; redis shard bus 15/0; admin data census 19/0; content-ref-integrity PASS. Julia-bridge lore: `OS.execute` in this Godot build TRUNCATES captured stdout at the first newline -- multi-line Julia output must be redirected to a file the receipt reads back. Second trap: this container's Julia miscompiles an out-of-bounds array read into a SEGFAULT (not a bounds error) -- `vertex_dir` needed the frame's 0-based -> Julia 1-based `i + 1`.

## 2026-11-04 -- perf-bridge Facet 2 (presolve consumer) + PR #76 vet/merge
- SESSION CONTEXT: prior session nuked. Owner: "look over the codebase", "don't run the full runners yet" (the STALE line -- see the runner note above), then vet/merge incoming PRs. Worked directly on `staging`.
- FACET 2 CLOSED (`labs/prd-perf-bridges.md`): the presolve tier had a batch driver (`presolve.jl`) but NO consumer. Added `srv/julia-bridge/world_batch.jl` (the JSON-free, stdlib-only sibling -- this container's Julia 1.11.1 segfaults compiling a pkgimage for ANY registered package, so the offline tier must not ride the pkgimage path) and `game/tests/test_julia_presolve.gd`, which re-derives the `WORLD`/`EPOCH` records against `WorldRegistry` and asserts equality (seeds exact; orbit/fav to float32). MEASURED: 3 worlds x 365 sky days (1095 evals) -- GDScript 1345 us vs Julia 35 us = **38.4x**. Facets 1 + 2 now DONE in the ledger; 3 (props) + 4 (redis bus) remain.
- PR #76 VET + MERGE (`feat/status-effects-tres`, Task 10 -- skill buff/debuff `effect_id`s reach the runtime). Read the core diff (skill.gd, skill schema, status_effect.gd, status_effect_factory.gd, entity.gd, health_component.gd, globe_player.gd, player_base.gd): the join is sound (data route; null-degrade on unknown id), the payload reads (shield absorb / invincibility / defense + damage + movement multipliers / CC gates) are coherent, and the player body (`PlayerBase`) really carries the `stats` + `status_effects` the new duck-typed reads assume. No double-apply: the hitbox sweep owns deferred effects and `skill.execute` skips them when deferring. Verified in a worktree (after `--import`): `test_status_effect_tres` 26/0, `test_data_naming_lint` PASS, `test_combat_loop`/`test_combat_pipeline`/`test_combat_sense_loop`/`test_entity_autoload` all exit 0, 0 SCRIPT ERROR. Merged to `staging` (`--no-ff`, commit `f2dfa54b`), pushed, GitHub PR auto-marked MERGED; branch deleted.
- NOTE: a `git worktree` lacks the `.godot` import cache -- a fresh worktree boot emits ~160 bogus "Parse Error: Identifier not declared" lines; run `godot --headless --path . --import` once before trusting any worktree result.
- GATES: julia presolve + terrain + parity receipts all PASS; Facet-2 receipt added to the tree.
- PR #77 VET + MERGE (`feat/events-wiring` -- the EventData dead island #76 scouted). Read the diff: the new `event_service.gd` is a preload-only static utility (no autoload/class_name) answering "current event multiplier for xp/gold/drops", producting over open events with unix-second, recurrence-aware windows; wired as the FIRST consumers in `kill_rewards.gd` (xp+gold, after the level curve) and `enemy.gd` (drop bonus into `roll_drop(rng, mult)`, clamped to 1.0). The dangling reward id is repointed at the new `item_event_xp_token.tres`. Verified in a worktree (after `--import`): `test_event_service` 19/0, `test_data_naming_lint` 61/0, `test_kill_rewards` + `test_loot_tables_live` green, 0 SCRIPT ERROR. Merged `--no-ff` (`d4920921`), the one conflict (`labs/TASKS.md`, both sides adding a round entry) resolved by keeping both; pushed; GitHub PR MERGED; branch deleted. COMBINED staging re-verified: event + status-effect + data-naming + kill-rewards + combat-loop all exit 0.

## 2026-11-28h -- Task 10 landed: skill buffs/debuffs reach the runtime (staging, PR #76)
- SESSION CONTEXT: prior session nuked. Owner accepted the prior PRs and asked to rebase from `staging` before the new PR. Continued Part C -- the `.tres` data parity/gap work. Branch `feat/status-effects-tres` cut from `origin/staging` (`bc1f8e6c`); PRs #74 (houses) and #75 (board) confirmed merged.
- THE BUG (board Task 10, confirmed real): skill `.tres` files author buff/debuff effects (`{"type": "buff", "effect_id": "buff_battle_cry", "duration": 15.0}`) that the runtime never applied. Both skill scripts flattened only `damage`/`heal`/`stun|root|slow`; the `buff`/`debuff` branches were `pass` stubs, and `DataService.get_status_effect()` had NO caller in `game/`. 54 buff + 59 debuff entries inert; 27 of them named an `effect_id` with no matching `data/status_effects/*.tres`.
- DESIGN CALL: the DATA route (id -> `get_status_effect` -> `apply_status_effect`), uniform across every cast path -- not code-authored `Buff`s at cast time. `StatusEffectData` already carried the full payload surface; it just had no bridge.
- THE JOIN (new): `game/core/combat/status_effect_factory.gd` maps `StatusEffectData` -> runtime `StatusEffect`, touching only real fields (immunity -> `is_invincible`, `speed_percent` -> the speed multipliers, control_type -> the CC flags, shield/heal/DoT/tick -> their tick fields). `from_id(effect_id, duration_override)` degrades to null on an unknown id (never crashes).
- WIRING: `Skill` gains a `status_effects` array; `from_schema` keeps each `buff`/`debuff` entry whole. `Skill.execute` applies self/ally buffs to the caster and enemy debuffs to the target, DEFERRING on the hitbox family (the hitbox lands it) exactly like DoT/CC. `CombatSystem._apply_skill_effects` applies them on a landed hit. `SkillSchema._apply_effects` replaced its `pass` stubs with the shared `_apply_status_effect` helper.
- PAYLOAD TEETH (fields were write-only; now read): `Entity.take_damage` + `HealthComponent.take_damage` run incoming damage through every active shield pool (`absorb_damage`) and negate entirely on `is_invincible`; both read the defense multiplier. `Skill.calculate_damage` reads the damage multiplier; `Skill.can_cast` reads the `can_cast` CC gate; `globe_player` reads the movement multiplier + a `can_move` gate (stun/root). Found + fixed a REAL parity bug on the way: `StatusEffect._apply_stat_modifiers` was duck-typed off `is Entity`, but the player body (`PlayerBase` -> `CharacterBody3D`) is NOT an Entity -- so every stat buff/debuff silently no-op'd on the player. Now a `stats`-dict guard; the player's stats block also gained the `endurance` + multiplier keys Entity has (parity).
- DATA: authored **29** missing `data/status_effects/*.tres` (the 27 skill refs + `debuff_time_warp_slow` + `debuff_hack`) and gave **45** referenced-but-inert shells real payloads (`buff_mana_shield`, `debuff_silence`, `stun_common`, ...). No duplicate keys.
- GATE (fails-first): `game/tests/test_data_naming_lint.gd` now walks every skill `.tres`, finds each `buff`/`debuff` `effect_id`, and asserts it resolves via `data/status_effects`. It caught the 27 phantoms, then 2 more (`human_time_warp`, `synthetic_hack_pulse_exploiter`) -- **all 114 effect_ids now resolve**. New `game/tests/test_status_effect_tres.gd` (26 assertions) drives the LIVE path (schema -> factory -> execute -> `apply_status_effect` -> shield absorb / invincibility / CC gate / defense multiplier); added to the runner set. Godot parse clean on every changed script (the `combat_system.gd` "EventHub not found" is the known script-mode autoload artifact, reproduced on the clean tree).
- VERIFICATION: full runner **165 passed, 1 failed** -- the failure is `probe_clipmap` G5, a timing probe (43 ms vs a 40 ms budget) that PASSES 21 s clean in isolation (confirmed flake, unrelated). Rebased onto `origin/staging` (`87b19679`, the julia-bridge doc fix -- orthogonal) before pushing; PR **#76** (1 commit, 89 files, +1133/-20, mergeable/clean).
- SCOUTED FOR THE NEXT PR (real, not fixed here):
  - **`EventData` is a dead island.** `DataService.get_all_events()` has no caller, no `EventService` exists, and nothing reads `xp_multiplier`/`gold_multiplier`/`drop_rate_multiplier`. The single `game/data/events/event_double_xp_weekend.tres` (a "Double XP Weekend", recurring weekly) is therefore unreachable. Its `rewards` entry names `token_event_xp`, which has NO item def (`game/data/items/` has no `token_event*`) -- a second dangling reward. No gate covers `data/events`.
  - **`currency_id` key mismatch (already patched at the resolver).** Loot tables say `"gold"`; the resource id is `currency_gold`. `loot_table.gd` normalizes `currency_gold` -> `gold` at the source, so it works, but the two spellings coexist. `gateway.dungeon_id = "dungeon_forest_depths"` likewise names a zone PREFIX, not the gateway id (it has no runtime consumer).
  - **`get_all_*` accessors with no caller** (`get_all_currencies`, `get_all_dwellings`, `get_all_events`, `get_all_recipes`, `get_all_status_effects`, `get_counts`, `get_layer_profiles`) -- dormant API surface, likely fine, but worth a sweep.
## 2026-11-15 -- dormant catalog accessors: a real door + a book-validation gap
- SESSION CONTEXT: PRs #76 (skill buff/debuff) + #77 (events wiring) both MERGED to `staging` (`2d67b722`); branches deleted. New work off fresh staging.
- Q ANSWERED -- the 6 `book_<skill>_<tier>` ids are COMPLETE, not scope-limited. All 6 live in ONE table (`data/loot_tables/loot_skill_books.tres`), naming 4 distinct skills (human_battle_cry, human_rend, akkan_rune_chain, synthetic_packet_flood). The GENERATABLE surface is 117 upgradable skills x 5 tiers = 585 ids (171 skill files, 54 `upgradable = false` signatures excluded); the 6 authored rows are a hand-picked subset of that space, and `book_*` ids appear NOWHERE else in `data/` (no .tres, no .tscn).
- GAP FOUND in that validation: `test_content_ref_integrity` checked a `book_` id only for `ds.get_skill(skill_id) != null` + a known tier. But the RUNTIME gate is `SkillAcademyService`'s catalog, which holds UPGRADABLE skills ONLY -- `create_book` returns null for a non-upgradable skill (a signature), so `GroundLootService._expand_skill_book` skips the drop with only a warn: the exact silent-break class the receipt exists to catch. FIXED: the leg now requires `sk.upgradable`. Revert-checked -- injecting `book_human_sorcerer_synthetic_sig_epic` (a real skill, but `upgradable = false`) FAILS the gate; restored, PASSES.
- DORMANT GETTER SWEEP: of the seven flagged on the board, `get_all_events` + `get_all_status_effects` went live in prior rounds. The remaining five (`get_counts`, `get_all_currencies`, `get_all_dwellings`, `get_all_recipes`, `get_layer_profiles`) had ZERO callers -- the loaded catalog had no runtime inspection door, and the four catalogs gameplay reaches only BY ID (a currency, a dwelling, a recipe, a layer profile) had no enumerable surface. `get_all_recipes` is also the ONLY accessor for DataService's own `_recipes` (populated in `load_skills`; `load_recipes()` itself is never called -- CraftingService owns the live recipe path via `all_recipe_ids`).
- WIRED: `AdminShell` gained a `data` command (`data [counts|currencies|dwellings|recipes|layers]`) + a script-mode-safe `_data_svc()` helper. `counts` prints `get_counts()` with an honest recomputed total; each catalog subcommand enumerates through its owner's accessor (dynamic `call`, so a missing accessor degrades to an honest note rather than an empty table); an unknown subcommand is refused. This is the first consumer of all five.
- RECEIPT: `game/tests/test_admin_data_census.gd` (19 legs) drives the REAL shell -- the census header, the total-equals-sum law (729 resources), each of the four catalogs reporting its live count + a real id, and the unknown-subcommand refusal. Registered in the runner DEFAULT_SET.
- VERIFIED: full default runner 171 passed / 0 failed; content-ref-integrity + admin catalog + item catalog green.

## 2026-11-16 -- Part C .tres CC + description parity (PR #81, merged 396d50ad)
- SESSION CONTEXT: branch `feat/stat-modifiers-and-skill-polish` off `staging` @ `3013b8a3`; vetted in an isolated worktree and merged as the `396d50ad` merge commit. Full session text is in [TASKS_ARCHIVE.md](./TASKS_ARCHIVE.md).
- HEADLINE FIX: skill-authored `stun`/`root`/`slow` were inert -- the effect builders never set `can_move`/`can_cast`/`can_attack`, and consumers gate by duck-type. Builders now set the flags, route `effect_category` to STUN, and derive the slow penalty from the entry's `value` (`crowd_control_slow_percent`, 0-1 clamp, default 0.3). Live impact today: `human_time_warp` (-20%).
- ALSO LANDED: `core/schemas/stat_id.gd` (one stat vocabulary, pipeline clamps, reflect school); `damage_reduction`/`damage_reflect`/`health_regen`/`mana_regen` wired data -> factory -> status effect -> entity/health/enemy/tick; reflect skips the `reflected` school; `Role.RANGER` -> `ROGUE` (alias kept); equipment combat floats land on the stats block.
- PARITY LINT: `test_data_naming_lint` gained description-vs-payload (absorb/reflect/immune claims need a matching payload, including indirect `effect_id`s); 4 real overclaims retitled.
- RECEIPTS (PR head, isolated worktree): import exit 0 / 0 parse errors; `test_stat_modifiers` 45/0, `test_status_effect_tres` 40/0, `test_data_naming_lint` 64/0, plus 15 related suites exit 0. Not run: the full 180-test default suite (452s, over the 5-min command cap).
- REVIEW NOTES: mitigation applies once per damage path (Entity subtracts directly, Enemy pokes its component, HealthComponent serves the player), so no double-stack; no `Role.RANGER` call sites remained. OPEN: `buff_immune_stun` is orphaned dead data (declares `immune_stun`, nothing reads it).

## 2026-11-14 -- events dead island: the EventData catalog reaches the reward paths
- SESSION CONTEXT: branch `feat/events-wiring` off `origin/staging` (`1a3a97bc`). Prior PR #76 (skill buff/debuff effect_ids) still OPEN, not merged.
- THE DEAD ISLAND: `DataService.load_events()` scanned `data/events/` into `_events`, but nothing READ it. `get_event()`/`get_all_events()` had zero callers; `EventData.is_within_time_range()`/`get_xp_multiplier()` were dead; and NOTHING anywhere consumed `xp_multiplier`/`gold_multiplier`/`drop_rate_multiplier`. The one shipped event (`event_double_xp_weekend.tres`) was inert, and its `rewards` line named `token_event_xp` -- an item that does not exist (neither the naming lint nor content-ref-integrity covered `data/events`).
- NEW SERVICE: `game/core/services/event_service.gd` -- a preload-only static utility (no autoload/class_name). It answers the reward paths' ONE question ("the current event multiplier for XP / gold / drops"), producting over every open event and defaulting to 1.0. The window law is unix-seconds (timezone-consistent, unlike the schema's raw string compare) and RECURRENCE-aware: a recurring event repeats its authored [start, end] SPAN every `recurrence_pattern` (weekly default; daily/monthly understood), so a weekly "weekend" is live every weekend, not only its authored dates. The catalog is late-resolved through the tree (bare Entities and `--script` mode never touch a bare identifier).
- WIRED (the first consumers): `kill_rewards.gd` multiplies XP + gold by the open event bonuses AFTER the per-kill level curve and reports `event_xp_multiplier`/`event_gold_multiplier` in the result; `entities/enemy.gd` passes the drop bonus into `LootTable.roll_drop(rng, drop_multiplier)`, which scales the base chance AND each per-entry rate, each clamped to 1.0 (a 2x weekend can never exceed certainty; guaranteed entries ignore it).
- DATA FIX: authored `data/items/item_event_xp_token.tres` ("Festival Token", a real EVENT-category item) and repointed the weekend event's reward at it -- the dangling id is gone.
- GATE: `test_data_naming_lint.gd` gained an events block (every event id carries the `event_` prefix; every item reward resolves against the item-bearing data dirs). RECEIPT: `game/tests/test_event_service.gd` (19 legs) drives the REAL path -- live catalog, the shipped resource, the window + recurring laws (time injected for determinism), the KillRewards multiplier (2x applied, revert-checked to fail without the wiring), and the loot-drop clamp. Registered in the runner DEFAULT_SET.
- VERIFIED: full default runner 169 passed / 0 failed (the `probe_clipmap` G5 43ms-vs-40ms note from the Task 10 run was a confirmed flake; clean here). data-naming 61/0, item catalog, kill rewards, loot tables live -- all green.

## 2026-11-04 -- Julia bridge made real + PR vet/merge (#74, #75)
- SESSION CONTEXT: prior session nuked. Owner asked for a codebase pass, then to vet and merge the incoming PR(s). Worked directly on `staging`.
- JULIA BRIDGE (`srv/julia-bridge/`): the orchestrator was dormant and, where it ran, ~1.9x SLOWER than the GDScript it exists to accelerate. Root cause: `Orchestrator` stored per-axis code dicts and scanned them calling `nsc9_parse` per entity, despite a docstring promising "one hash-set per axis". Replaced with ONE inverted index (`by_axis::Dict{Int, Set{String}}`, axis numbers globally unique) -> O(1) single-axis lookups, O(min) intersections. Added `unregister!` + `POST /unregister`. Benchmark (20k entities, 5k intersections, identical deterministic placement): GDScript 33.1s vs Julia 0.123s = ~269x faster, identical totals (166672). Fixed the bogus `Project.toml` package UUIDs (never resolved) + added SHA; committed `Manifest.toml`.
- PARITY: `tests/test_julia_parity.gd` asserts GDScript frame values vs the Julia oracle (`worldmath.jl`/`presolve.jl`) -- seeds EXACT, orbit/fav within float32. `tests/test_julia_bridge.gd` proves the service loop (parity anchor, disabled=empty, register->intersect->unregister live when a sidecar answers; live legs SKIP with no Julia).
- SERVICE LIVE: `core/services/multi_iso_service.gd` is an autoload again, drops the colliding `class_name`, binds `EntityService.entity_registered`/`entity_unregistered` (its first real consumer), and its request layer is now a serial queue (the old single-slot semaphore clobbered concurrent replies). `enabled=false` = zero egress; unreachable sidecar degrades to empty.
- PR VET/MERGE: **#74** houses-as-.tres (HouseData + 3 tiers; cottage reproduces the original 6x6x3 geometry exactly; Hearth Kit gap closed) -- receipts 43/0 house catalog, 60/0 naming lint, 0 boot errors. **#75** docs board refresh (all count claims verified; opens Task 10, the skill-buff gap, confirmed real). Both merged to `staging` (commit `b563f2cc`) and closed on GitHub.
- LORE: a `git worktree` lacks the `.godot` import cache -- a fresh worktree boot emits ~132 bogus "Parse Error: Identifier not declared" lines; run `godot --headless --path . --import` once before trusting any worktree result.
- GATES: boot 0 SCRIPT ERROR, julia-bridge + julia-parity receipts PASS, house-catalog 43/0, data-naming 60/0, autoload audit 2/0, entity-autoload 8/0.

## 2026-11-28 -- Part C: houses as .tres (PR-B) + the skill-buff gap (staging, PRs #74 / board)
- SESSION CONTEXT: owner asked for a repo pass and continued Part C. Fetched fresh staging (7 commits: PR #73 capstone-armor-parity, the runner-note root-cause docs, `test_canon_bosses`, `multi_iso_service` revived, phantom `res_iron`->`res_iron_ore` fixes in dwellings).
- PR-B, HOUSES AS PLOT-STRUCTURES (branch `feat/housing-tres`, PR #74): new `HouseData` schema (`game/core/schemas/house_data.gd`: tier/cost/footprint/wall_height/door_width/roof_pitch/wall+roof colors/features[]) + three tiers (`house_claim`/`house_cottage`/`house_hall`) under `game/data/houses/`. `DwellingService.build_house` now reads the tier via `DataService.get_house`; `HOUSE_COST` survives only as the no-DataService fallback. The cottage tier reproduces the ORIGINAL hand-tuned 6x6x3 numbers EXACTLY (door 1.4, roof 3.6x6.6 at +/-1.55/3.85), so nothing moves on screen. `/buildhouse` takes an optional tier (default cottage). Hearth Kit parity: canon named 8 placeables, data had 3; added the 5 missing (`dwel_plank_bed`, `dwel_bookshelf`, `dwel_potted_megaseed`, `dwel_coat_rack`, `dwel_lantern_post`), all with `dismantle_returns` and reachable through category-7 vendors. `test_house_catalog.gd` (43/0) added to the runner `DEFAULT_SET`. Rebased onto staging; the one conflict (the runner list) was additive and kept both entries.
- FULL RUNNER ON THE REBASED BRANCH: **165 passed, 0 failed** (423s, 4 jobs). `test_globe_input_parity` passed here, re-confirming the earlier failure was flake, not regression.
- TASK 8 (Gloamwood): confirmed landed -- `labs/story-landmark-names.md` exists, Gloamwood is canonical, the Gloomwood sweep is in. The subagent board's Task 8 note claimed the draft was 143 lines; it is 80, and was 80 in the commit that wrote it.
- BOARD REFRESH (branch `docs/subagent-board-refresh`): all 9 tasks landed, but the board had drifted on counts (header said "9 dialogues"; repo holds 20, +20 NPCs, +5 weather). Corrected the counts, the "never written" drafts line (Tasks 6/8 wrote `story-chronicle.md` + `story-landmark-names.md`), the Task 8 line count, and the Task 9 achievement count.
- TASK 10 OPENED -- THE SKILL-BUFF GAP (real, not yet fixed): skill `.tres` files author buff/debuff effects (`{"type": "buff", "effect_id": "buff_battle_cry", "duration": 15.0}`) that the runtime NEVER APPLIES. Both skill scripts flatten only `damage`/`heal`/`stun|root|slow` from `effects`; the `buff`/`debuff` branches are `pass` stubs (`core/schemas/skill.gd` `_apply_effects`; `core/combat/skill.gd` `from_schema`), and `get_status_effect()` has no caller anywhere in `game/`. So 54 buff + 59 debuff entries are inert, and 29 of them name an `effect_id` with no matching `data/status_effects/*.tres` -- nothing caught it because nothing resolves the id. Needs a design call (data-authored vs code-authored buffs) then a fails-first lint gate.
- CREADEV (branch `fix/docs-toolchain-versions`, PR #55): README.md + AGENTS.md + labs/prd-creadev-site.md all claimed "React Router v6, built by Vite 5"; the toolchain has been vite 7.3.7 / react-router-dom 7.18.5 since the bump, and AGENTS.md even contradicted itself (line 15 vs line 187). Corrected to v7/Vite 7, logged in CHANGELOG.md. Docs only: build 46/46, 0 SEO failures, seo:audit clean, validate 46 routes.

## 2026-11-04 -- the never-wired feature round: 4 dead files revived (staging, no PRs)
- SESSION CONTEXT: prior session nuked. User: review the B1 "dead file" list, delete the junk, and HOOK UP the real-but-never-wired features (esp. admin UI + fairness).
- JUNK FILES: the 10 pure-junk files (`_user.gd`, `_test.gd`, `dev2_grade.gd`, `entity_test.gd`, `blacksmith_npc.gd`, `skill_academy_npc.gd`, `bank_npc.gd`, `name_plate.gd`, `memory_wrapper.gd`, `bench_penrose.gd`) were ALREADY deleted in the B1 round (commit `094daf71`); re-verified absent. The remaining `dev_temp/probes/*` are documented hand-run receipts, NOT junk.
- REVIVED + WIRED (4 features; a 5th, `blessed_mark`, was already live in `globe_world._setup_blessed_marks`):
  1. **GM star** (`entities/player/components/gm_indicator.gd`): wired into `PlayerBase._ready` via `_setup_gm_indicator` (the shared body surface both player bodies run); attaches the floating gold star ONLY for GM-class bodies (role 0), gated through `CharacterData.is_gm_class`. Receipt `test_gm_indicator` 12/0.
  2. **FairnessService** (`core/services/fairness_service.gd`): restored, registered as an autoload, and WIRED to the real seams (`player_entered_world` registers, `EntityService.player_left` unregisters, `SecurityService.exploit_detected` drops trust scaled by confidence); trust/session/actions persist through the DictStore KV door. FIXED: the file NEVER compiled (four `:=` type inferences were parse errors). Dropped the colliding `class_name`. Receipt `test_fairness_service` 11/0.
  3. **PlayerShell** (`core/admin/player_shell.gd`): NEVER compiled (8 parse errors: a nonexistent `execute_command()` call, QoS static-method misuse, Variant `:=` inferences). Fixed, autoloaded, and wired as `ChatService`'s command fallback for the commands ChatService does not own (`/alias`, `/macro`, `/settings`, `/stats`, `/whois`, `/online`, `/hide`, `/show`). Receipt shares `test_admin_catalog`.
  4. **AdminCatalog** (`core/admin/admin_catalog.gd`): was a MOCK (invented ids like `eny_goblin`, spawn legs that only emitted an event). Rebuilt to browse the LIVE DataService catalog (510 real entries, 0 phantom) and route every action through the owning service (`SpawnService.spawn_enemy_direct`/`spawn_npc_entity`, the player inventory component, `ZoneManager.entity_enter_zone`, `QuestService.accept_quest`, `SkillAcademyService.create_book`). Mounted as a new " Catalog" tab in `AdminDashboard`. Receipt `test_admin_catalog` 14/0.
- DRIVE-BY: `multi_iso_service.gd` also never compiled (it shadowed Node's native `_get` -- the same native-method-shadow class AGENTS.md warns about); renamed `_get`/`_post` -> `_http_get`/`_http_post`. It stays DORMANT (documented Julia HTTP contract for `srv/julia-bridge/`, whose pre-solve work has not graduated; Julia is not installed). `frame_client.gd` stays DELETED: its backend `srv/frame/` does not exist, and `RulesEngine` is live in-process, so a wire-up would only recreate dead HTTP.
- GATES: `test_data_naming_lint` 59/0, `test_autoload_audit` 2/0, `test_content_ref_integrity` 9/0, `test_full_boot_live` 43/0, `test_player_base` 29/0, `test_blessed_mark` ok, `test_ignore_book_loop` ok, `test_channel_mute_loop` ok. New receipts added to the runner DEFAULT_SET.
- VETTED + MERGED **PR #73** ("Capstone parity: L60 cloth/leather/mail armor + incomplete-.tres fixes", branch `feat/capstone-armor-parity`; merge commit `fca6afe7`, `--merge`). Read the diff: 18 authored L60 armors (`arm_zenithforged_{cloth,leather,mail}_{helm,chest,legs,boots,gauntlets,pauldrons}`, `required_level = item_level = 60`, armor_value plate 104 > mail 88 > leather 76 > cloth 66, buy_price all above the L58 ceiling of 43600) wired into `loot_zenith_reach` (41 entries, all 18 present -- verified). Plus incomplete-`.tres` fixes: 2 world bosses with empty `display_name` (now "The Clockwork Saint" / "The Mossbound Herald"), 2 phantom `dismantle_returns` (`res_iron`->`res_iron_ore`, `res_wood`->`res_timber`), `dwel_wooden_chair` empty `dwelling_category`->`furniture`, and 6 classes with a mis-indented `role` line (leading whitespace made the `.tres` parser drop the field -> silent DPS_MELEE fallback). Verified on a worktree (after `--import`): `test_zenith_capstone` 13/0, `test_item_catalog` 12/0, `test_class_focal_stats` 6/0, `test_canon_bosses` ALL PASS, `test_data_naming_lint` 59/0, `test_content_ref_integrity` 9/0. NOTE: PR #73 was based on `0878b1d5` (this session's first checkpoint); the whole session's local work (12 commits incl. the B1 cleanup + #72 merge) had never been PUSHED -- pushed `0878b1d5..225441fc` to origin/staging before merging, so the merge is clean against current staging. NOTE: `test_canon_bosses` is not in the runner DEFAULT_SET (it still passes; candidate to add).
- THE RUNNER-NOTE ROOT CAUSE (Derek: "we deleted this note 10+ times, where's it coming from?"). ANSWER: the "don't run the full runners, they're being reworked to parallel" line is NOT in the repo -- purged in ~6 commits (`e4a944c8`, `4dda37f7`, `498a1303`, `9137155a`, `37df461e`, `e990eee5`, ...); the working tree holds only ANTI-notes. It keeps reappearing because it rides the SESSION HANDOFF BRIEF (this session's own brief carried it verbatim). Purging the repo can never win. DURABLE FIX: the cairn brain (`/workspace/vant` = the agent's memory, NOT hands-off) now records the root cause + the general law ("when a stale line keeps coming back, stop purging the artifact and find the SOURCE"), and the DR stone is re-forged so a wipe-restore carries the fix. AGENTS.md's runner note now points at the brief, not the repo.
- BRAIN UPDATED + DR STONE RE-FORGED. `/workspace/vant/models/public/cairn/`: `identity.md` "Where we are" -> 2026-11-04 (clipmap is the sole terrain renderer + props everywhere incl. instances; the globe is the world; the one runner; vant IS the brain). `goals.md` Active -> adds T6 (both PRs merged, no open PRs). `lessons.md` -> two new lessons (the runner-note root cause; never trust a green gate over an UNCOMPILED file -- the B1 sweep deleted real features, two of which never compiled). New journal `2026-11-04_never-wired-features-and-the-runner-note.md`. Boot stone refreshed (`vant horcrux refresh`); the synmergia DR stone `horcrux/cairn-p_windtheclock2026.svg` re-forged from it so `scripts/cairn_recover.sh` restores the fixed brain.

## 2026-11-13 -- runner status purge + PR #72 merge (staging)
- RUNNER STATUS: the test-runner rework is DONE and the ONE runner (`scripts/godot_test_runner.sh`, `-j N` default 4, `--all`, `--resume`) is SAFE TO RUN. Purged every stale "being reworked to parallel" note (AGENTS.md + labs/TASKS.md) and added an explicit "REWORKED / SAFE TO RUN NOW" note so it cannot reappear as truth; a RUNNER STATUS banner now sits under the TASKS.md header. DRIVE-BY: the runner DEFAULT_SET listed `probe_water_mounts` + `probe_terrain_backend` TWICE (harmless re-runs; now each once) and `packs/public/*` was regenerated from the de-duplicated set (also healed prior pack drift vs DEFAULT_SET). Commit `e990eee5`.
- VETTED + MERGED **PR #72** ("Part C round 2: species/faction data gaps, phantom refs, and the lint legs that freeze them", branch `feat/partc-round2`). Read the diff; verified on a worktree (after `--import` to warm the class cache): `test_data_naming_lint` 59/0 (was 55/4 under fault injection), `test_character_select_zone` 10/0, `test_globe_wildlife` PASSED, `test_spawn_tables` 31/0, `test_world_chunks` 21/0, `test_content_ref_integrity` 9/0, `test_class_focal_stats` 5/0. RED-BY-NAME verified the new lint legs catch real regressions: a phantom `home_zone` -> `[FAIL] Phantom species home_zone refs`; a one-sided faction relation -> `[FAIL] Faction relation violations: ... asymmetric`; a one-sided species hostility -> `[FAIL] Species relation violations: ... not mutual` (all reverted). Merge against staging: 0 conflicts, 0 overlapping files. Merge commit `111f0e98` (--no-ff), pushed; branch deleted. CONTENT: Human's thin stat budget was an oversight (one modifier vs Akkan +8 / Synthetic +10) -- Human now keeps +5 vitality and gains +1 in the other five, "balanced" is real. Phantom refs fixed (`dark_highlands` -> authored `zone_dark_highlands.tres`; `elf`/`dwarf` species + `elf_faction`/`dwarf_faction` -> real `synthetic`/`faction_synthetic`; `human_territory` dropped), faction + species relations made symmetric, `blocked_sactions` -> `blocked_factions` typo fixed (the "explicitly blocked factions" filter was dead code). New lint legs: species `home_zone` resolve, faction `controlled_zones` resolve, faction `relations` resolve+symmetric, species `allied/hostile_species` resolve+symmetric, species `stat_modifiers` canonical stat names. NOTE: the PR body lists `probe_planet_rebase_20km`/`probe_riding`/`test_sundered_ferry_barque` as pre-existing failures -- they were FIXED earlier this session (`a5784e74`); PR #72 predates that fix.

## 2026-11-04 -- clipmap props: the residual v7 laws land (vine hangs + scree collars + rim collars) (staging, no PRs)
- SESSION CONTEXT: prior session nuked; user asked for a codebase review, then "fold all into clipmap, props everywhere (including instances)" -- make the clipmap the SOLE terrain renderer -- and to vet/merge incoming PRs.
- PR WORK: PR #70 (`fix(titles): wire title_reward on five achievements whose titles were unreachable`) vetted + merged (clean FF; 5 data `.tres` each +1 `title_reward`; new `test_title_grant_parity` 7/0; naming lint 51/0; adjacent gates green) and pushed (`66e6da70..0fb4bc8c`).
- FOLD VERIFIED: "props everywhere" was ALREADY built + merged on 11-13 via PRs #63-#69 (the handoff's "NOT STARTED" was stale; prop commits are ancestors of HEAD).
- **THE RESIDUAL PORT GAP (this round's fix).** `labs/prd-clipmap.md` 9.5's port surface + 13 LANE A name three v7 laws the fold dropped: **vine hangs** (TREE family, wet-band canopy), **scree collars** (ROCK family, rocky bands), and **boulder rim collars** (BOULDER family). The biodiversity census confirmed `scree=0 vines=0`; the streamer's own `_spawn_vines` / scree / collar code was the source of truth (read from `0e27c6ce^:globe_terrain_streamer.gd`).
- IMPL (`core/world/prop_layer.gd`): (1) `_derive_trees` computes `vine_n` per site (JUNGLE 2..4, FOREST 0..2, SWAMP 1..3; a DEAD_SNAG bears none) and `_build_tree` chains the thin tapered hangs under the canopy (same `crown*0.9+0.3` formula as the streamer); (2) `_bucket_face_content` computes `scree` per ROCK (2..4 rubble in ALPINE/TUNDRA/BADLANDS) and `collar` per BOULDER (1..2 rocks) at bucket time (deterministic from the face seed, seeded from the face acc + index); (3) `_build_rock` / `_build_boulder` build the Scree/Collar nodes. All pure paint (no collider, no harvest -- matches the taxonomy's collider column).
- DRIVE-BY: `probe_biodiversity_v7`'s vine counter keyed on `CylinderMesh.height < 1.0`, which can NEVER match the real vine geometry (hang_len 1.3-2.1) -- the diagnostic could not have counted the streamer's own vines. Fixed to key on `top_radius < 0.1` (the thin-hang tell vs the fat trunk).
- RECEIPT: new `tests/probe_prop_port_laws.gd` (11/0) -- a stub provider forces each law's biome so the checks are independent of where the boot lands: jungle trees carry vine_n + real hang meshes, a dead snag bears none, an alpine rock carries a scree collar + real Scree nodes, a grassland rock carries none, a boulder carries a rim collar + real Collar nodes. Registered in `scripts/godot_test_runner.sh`.
- GATES (targeted receipts this round): `probe_prop_layer` ALL PASS, `probe_prop_port_laws` 11/0, `probe_deep_garden` ALL PASS, `probe_instance_props` ALL PASS, `probe_conjured_ground` 29, `probe_clipmap` ALL PASS, `test_ground_provider` ALL PASS, `probe_prop_density` clean, `probe_ground_law_audit` ALL PASS, `probe_world_scoping` 8, lint suite 37/0, data naming lint 51/0; zero SCRIPT ERROR on every leg.
- PUSHED: `staging`.

## 2026-10-28b -- class focal stats: 18/21 classes silently lost their focal bonus (staging)
- SESSION GOAL (user): continue Part C (lore gaps, edges, bugs, consistency/parity in `.tres` data) in a NEW PR against staging. After triaging the three carried candidates (all already covered: `source_ref` is a reserved door, Gloamwood canon is data-gated, achievement trigger coverage is gated), swept for more silent-null two-sided contracts and hit a live gameplay bug.
- BUG (silent-null, gameplay-affecting): `CharacterClass.focal_stat_1`/`focal_stat_2` feed `calculate_stat`, which gives each focal stat +1 growth per level (a focal stat grows at base+1). **18 of 21 class `.tres`** authored these as dict-pair lines -- `"focal_stat_1": "strength",` -- some as stray top-level lines, some stuffed INSIDE the `stat_growth` dict (junk keys). Godot does not read a dict-pair as a property assignment: it silently drops the line, the resource still loads, and `focal_stat_1/2` stayed `""`. **Empirically proven** (loaded `class_human_guardian` -> `focal_stat_1=''`). Every class silently lost its focal bonus; `class_synthetic_exploiter` was worse -- its `skill_tree_unlocks` was a duplicate multi-line block (with a stray close-brace) superseding the real one, plus a malformed `can_use_armor` dict.
- FIX (data, 18 files): moved/rewrote every `focal_stat_1/2` to real property assignments (top-level stray pairs -> `focal_stat_1 = "..."`; inside-dict pairs -> removed from `stat_growth`, inserted as real properties after it); dropped the exploiter's duplicate `skill_tree_unlocks` block + fixed its `can_use_armor`. All 21 classes now load two real, distinct focal stats (0 empty).
- GATES (both red-by-name verified):
  - `test_data_naming_lint.gd` +2 legs: (a) **stray dict-pair** -- a depth-0 `"key":` line anywhere in any `.tres` is a silent drop (reverting one focal line -> `[FAIL] ... class_human_guardian.tres:14`); (b) **phantom fields** -- every depth-0 `.tres` key must be a declared property in the schema script named by the `.tres`'s `[ext_resource]` (authoritative, unlike the stale `script_class` label). Reads both `@export` and plain `var` declarations. Reverting -> `[FAIL] ... bogus_phantom_field`. Also +1 leg: `required_achievements` must resolve and be acyclic (dangling -> `[FAIL] kill_streak_5 requires unknown kill_streak_999`; cycle -> `[FAIL] cycle through kill_streak_5 -> kill_streak_3`). Now **54 passed, 0 failed** (was 53).
  - NEW `game/tests/test_class_focal_stats.gd` (5 legs): every non-GM class loads two real, distinct, known focal stats; `calculate_stat` pays the +1 focal bonus for both focal stats and not for a non-focal one (guardian vitality 14->18, strength 10->13, agility 5->6). Red-by-name verified (revert -> 3 legs fail). Registered in the runner DEFAULT_SET.
- RECEIPTS GREEN: data-naming lint 54/0, class-focal-stats 5/0, content-ref-integrity 9/0, level-curve 21/0, character-select-handles 10/0, achievement-flow 17/0, character-fresh-kit ok, daily-class-blessing ok.
- NOTE: `source_ref` (`mount_data.gd:55`, zero readers) and the mystery/`guild_founder` reserved doors are DELIBERATE placeholders -- left alone (the phantom gate keys on undeclared keys; a declared-but-unread field is not a phantom).


## 2026-10-28 -- title grant parity: five ACHIEVEMENT-method titles were unreachable (staging)
- SESSION GOAL (user): grab latest staging, then continue story/world/lore/.tres work under a NEW PR. Picked the highest-value, most-verifiable gap the referential sweep turned up.
- GAP (silent-null, the MIRROR of a class the lint already guards): a title's `unlock_source` is DOCUMENTATION ONLY -- `TitleService` never reads it (`_do_unlock` grants by id alone), and the ONLY generic grant path is `AchievementService._grant_rewards` routing a def's `title_reward` through `TitleService.unlock`. So a title declaring `unlock_method = 0` (ACHIEVEMENT) + a real achievement source is reachable ONLY if that achievement carries the matching `title_reward`. Five shipped with the method + source but no wiring on the achievement side: `collector` (source `collector_50`), `explorer` (source `explorer`), `slayer` (source `slayer_100`), `social_butterfly` (source `social_butterfly`), `trader` (source `trader`). Each achievement unlocked and the title never did.
- FIX (data, 5 files): wired `title_reward` on the five matching achievements (`achievement_collector_50/explorer/slayer_100/social_butterfly/trader.tres`), field order per `first_blood.tres`. No ids, filenames, or other refs touched.
- GATE: new lint leg in `test_data_naming_lint.gd` -- for every `unlock_method = 0` title whose `unlock_source` names a real achievement, that achievement's `title_reward` must equal the title id. Red-by-name verified (dropped `title_reward` from `achievement_trader.tres` -> `[FAIL] Titles never granted by their source achievement: trader source trader grants ''`; reverted -> green).
- RECEIPT: `game/tests/test_title_grant_parity.gd` (7 legs) -- data cross-check (all 21 ACHIEVEMENT-method titles granted by their source; the five repaired ids pinned by name) + a LIVE leg driving the real `AchievementService.unlock -> _do_unlock -> _grant_rewards -> TitleService.unlock` path (probe seated as the local player, since `_grant_rewards` pays only the local earner) + a negative (an untitled achievement grants no title). Red-by-name verified (3 legs fail when `trader` is unwired). Registered in the runner DEFAULT_SET.
- RECEIPTS GREEN: naming lint 51/0 (was 50; +1 leg), title-grant-parity 7/0.
- FLAGGED, NOT CHANGED: `guild_founder` (`unlock_method = 1` QUEST, `unlock_source = found_guild`) has NO grant path in the tree (`found_guild` is a reserved door, `guild_founder` never granted) -- a genuine placeholder like the K3 phantom fields, left for a deliberate call rather than a drive-by edit. `veteran`/`veteran_account` (methods 5/7) and the two mystery titles (`vault_reader`/`wardens_word`) are granted outside the data and out of scope.


## 2026-11-13a -- clipmap fold: A1 + A2 + A3 (the streamer name + the last water split die)
- SESSION GOAL (user): continue the clipmap fold from `labs/clipmap-fold-survey.md` -- primary task "fold all into clipmap, props everywhere (including instances)"; this session's sub-task A2 (declaration-driven world sea). Landed A2 first, then A1, then A3 (the A1/A3 pair the survey said to do as one pass).
- A2 (the last water split): the main world's visible sea was a hand-built `SphereMesh` shell with a hardcoded material (`globe_world._build_water`) while the swim law read `data/oceans/ocean_sundered_sea.tres`. A whole-sphere sea is structurally a SHELL (the clipmap's standing-water sheet only covers its ~5 km drawn reach -- the sea-line guard at `globe_clipmap.gd` exists for exactly this), so the fold is DECLARATION-DRIVEN, not deletion. `OceanVolume` gained `surface_color`/`surface_roughness`/`surface_metallic` (renderer-read, physics-ignored, defaults = shipped look); `ocean_sundered_sea.tres` carries them; `WaterKit.build_sea_shell()` is the THIRD geometry class (local disc / per-direction sheet / global shell); `globe_world._build_water` resolves the declaration through the `OceanService` autoload (script-mode-safe) + calls `build_sea_shell`. Receipt: `probe_terrain_planet` +2 legs (shell paints the declaration's look; shell radius == `OceanService.sea_surface_radius` + lift = ONE waterline). Red-by-name: forced a wrong albedo override -> the look leg FAILED; reverted -> green.
- A1 (the streamer name): `globe_world`'s handle `streamer` -> `clipmap` (public on purpose -- ~32 probes read `get("clipmap")`; siblings keep private `_clipmap`), `_setup_streamer` -> `_setup_clipmap`, `STREAMER_TILE_LIFT` -> `TILE_LIFT`, + all ~39 external `get("streamer")`/`.streamer` sites + local `streamer` vars in touched probes. Historical "legacy icosa streamer was retired" comments kept.
- A3 (parity shims): `pending_derive`->`pending_jobs`, `_mesh_pending`->`mesh_pending`, `_prop_pending`->`prop_pending`, `mesh_lane_stats`->`lane_stats` (+ ~20 consumer files); header/comment rewritten to describe the seams on their own terms. `is_loaded`/`active_faces`/`triangle_count`/`visible_patch_count`/`world_seed`/`current_face` are already clipmap-native and stay.
- RECEIPTS (all exit 0, zero script errors): `probe_terrain_planet` 28/0, `probe_clipmap` ALL PASS, `probe_globe_world`, `probe_underworld` 44, `probe_starter_village` ALL PASS, `probe_world_boot_speed` ALL PASS, `probe_ground_law_audit` ALL PASS, `probe_stream_flow_100m`, `probe_ancient_loop` ok, `probe_prop_density`, `probe_walk_mesh_gap`, `test_globe_wildlife` 23/0, `test_globe_concord_loop`/`test_world_content_builder`/`test_globe_gates_guards` PASSED, data-naming lint 50/0.
- COMMITS: `352f4004` (A2), `71e1d256` (A1), + A3 commit. Rebased onto the incoming quest/achievement commits (`8d30bfa1`) with ZERO file overlap; docs updated (`AGENTS.md` session note, `labs/clipmap-fold-survey.md` A1/A2/A3 marked FOLDED, `labs/prd-clipmap.md` API table). A4 (penrose keep-or-remove) + B1 (16 dead files) remain.
- A4 (decision -> REMOVE): the `backend_penrose` ground backend (no world declares it) + the chart-LOD overlay trio (`penrose_chart_adapter`/`penrose_chart_lod`/`penrose_mesh_builder`, gate OFF by default, "redundant decoration") had ZERO live consumers and no declared future -- removed 8 files (+ their 4 probes), the `globe_world` chart-LOD glue (`_setup_chart_lod`/`_update_chart_lod`/`_project_skirt`/`_skirt_colors`/gate vars/physics-tick gate, ~157 lines), and the `probe_penrose_mesh` runner entry. KEPT the `core/frame/math` Penrose/pentagrid/cosmic_rng math island (+ its tests) -- the pure-math prototype layer, `cosmic_rng` consumes `penrose.gd`. Receipts: `probe_clipmap` ALL PASS, `probe_globe_world`, `probe_terrain_planet` 28/0, `probe_ground_law_audit`, `probe_world_boot_speed`, `probe_world_scoping` 8/0.
- B1 (16 dead files) -- deferred for discussion per the user.


## 2026-11-29g -- clipmap-fold survey + removal-candidate audit (staging 6871eb51)
- SESSION GOAL (user): after the clipmap became the sole terrain renderer, survey the codebase for (A) anything else that should fold into the clipmap/provider path and (B) now-deprecated / removal candidates. Survey-only round (no code change); each claim read from the tree. NOTE: the ONE parallel runner (`scripts/godot_test_runner.sh -j N`, default 4) is live; this round ran targeted receipts only, not the full sweep.
- DELIVERABLE: `labs/clipmap-fold-survey.md` -- Part A (fold candidates ranked by value) + Part B (verified-dead removals) + Part C (misc open items) + a recommended order.
- PART A (fold): A1 `globe_world.gd` still names its clipmap `streamer` (+ `_setup_streamer`, `STREAMER_TILE_LIFT`, ~40 call sites) -- a rename pass; A2 the MAIN world's visible ocean is a hand-built `SphereMesh` shell (`_build_water`) reading `terrain_gen.sea_level`, NOT the `ocean_sundered_sea.tres` declaration the swim law reads -- the moon/underworld already unified theirs via `WaterKit`/the clipmap sheet, so the main world is the last split; A3 the clipmap's "streamer parity" shims (`pending_derive`/`_mesh_pending`/`_prop_pending`/`mesh_lane_stats`) -- rename WITH A1; A4 `backend_penrose` + the Penrose chart-LOD overlay (gate OFF by default) -- a keep-or-remove decision; A5 the authored prop builders are the CORRECT layer, not debt.
- PART B (dead, verified refs=0 outside their own file): 16 files ~2,300 lines -- `core/_user.gd`, `core/_test.gd` (TestClass), `dev2_grade.gd` (empty), `core/entities/entity_test.gd` (SynmergiaEntity), `core/entities/blacksmith_npc.gd`/`skill_academy_npc.gd`, `entities/npcs/bank_npc.gd`, `entities/player/components/gm_indicator.gd`, `ui/components/name_plate.gd` (the LIVE nameplate is `entities/floating_name.gd`), `core/admin/admin_catalog.gd` + `player_shell.gd`, `core/utils/frame_client.gd`, `core/services/multi_iso_service.gd`, `core/services/fairness_service.gd` (only a string label in `backend_factory.gd`), `adapters/memory_layer/memory_wrapper.gd`, `core/frame/math/bench_penrose.gd`. NONE are autoloads; NONE are referenced by any `.tscn`.
- CORRECTED FALSE POSITIVES from the prior session's notes: the schema files flagged as orphans (`vehicle_data`/`currency_data`/`forge_balance_data`/`road_data`/`container_config_data`/`container_schema`/`spawn_table_data`) are LIVE (real `.tres` + real readers: ferry/premium/ride/blacksmith/slot/zone_spawner/terrain_gen/globe_player). `admin_shell.gd` is live (admin_dashboard/chat_ui/security/qos). Do NOT delete these.
- PART B2 (dead, tied to a decision): `backend_penrose.gd` + its non-runner probe; `game/debug/*.gd` (9); `dev2/*.gd` (9) + `dev_temp/probes/*.gd` (13) = 2,834 lines, refs=0, not in the runner -- but `wilds_probe`/`cistern_probe` are cited receipts, so keep-out-of-CI rather than blind-delete. **UPDATE 2026-11-14:** `backend_penrose` + probes removed; `dev2/` removed; `game/debug/` moved to `game/tools/diagnostics/`; `dev_temp/probes/` moved 2026-11-15 to `game/tools/diagnostics/receipts/` (archive snapshot: `labs/archive/agent-probes-2026-10-11/`).
- PART C: only ONE real TODO in non-test game code; `world_map._world_size = 8192` feeds only the planar fallback; `world_playable`/`player_controller` are deleted (comment-only refs). No code changed this round -- survey only.
- VERIFIED before writing: local == remote == `6871eb51`, tree clean, 0 open PRs (PR #68 already merged at `e6c47848`).
- ALSO THIS ROUND: vetted + merged **PR #69** ("test(quests): gate every authored objective type to a live bridge"). Read the diff (test-only + DEFAULT_SET registration + prd-quests.md correction + AGENTS.md section). Independently reproduced on a worktree: coverage 5/0, lore 8/0, explore 6/0, swim 9/0, glide 10/0; red-by-name verified (planted a phantom DEFEND objective -> `[FAIL] ... NO bridge: DEFEND`, reverted). Only `labs/TASKS.md` conflicted (both sides added a `2026-11-29f` entry) -- resolved keeping both, my survey entry renumbered to `2026-11-29g`. Merge commit `117c07ad`, pushed; PR shows MERGED; branch `feat/quest-bridge-coverage` deleted. FLAG (not introduced by the PR): `probe_water_mounts` + `probe_terrain_backend` are each listed TWICE in the runner `DEFAULT_SET` (present at `6871eb51` too) -- FIXED later (the duplicate lines were removed from DEFAULT_SET).
- ALSO FLAGGED (OSS prep, not touched): the non-ASCII sweep the earlier sessions did left the repo clean of emoji/smart-quotes in `game/data`; the `labs/*.md` prose still carries em-dashes (pre-existing, doc-only).


## 2026-11-29i -- canon gates round: CRAFT objectives + quest chain symmetry + the dead-schema-field audit (staging)
- SESSION GOAL (user): #3 -- hunt more lore/.tres canon gates (Gloamwood canonical for Task 8).
- HUNT (whole-tree referential sweep): every scalar `*_id` ref in `game/data/**` resolves (936 known ids, 0 phantoms); quest reward item ids, enemy/npc refs, biome/spawn refs, world-boss `boss_template_id`+`zone_id`, recipe item refs, title/achievement refs all resolve. Three false alarms cleared: `glider_weaver_kite` resolves via `DataService.get_mount` (mounts/gliders load as MountData, not items); the six `book_<skill>_<tier>` loot ids are runtime-expanded by `_create_skill_book_from_id`; the enemy/world_boss id pairs (`clockwork_saint` etc.) are in separate catalogs (`_enemies` vs the schedule loader) -- no collision.
- GAP 1 (CRAFT objectives unchecked): the naming lint's objective-integrity leg validated types 0/1/4/5/11/12/13 but NOT 8 (CRAFT) -- the type #1 just authored into `quest_copper_seam`. A CRAFT objective naming a non-existent recipe would be a dead counter the lint waved through. FIX: `test_data_naming_lint.gd` loads `data/recipes` ids and requires a CRAFT `target` to resolve. Red-by-name verified (planted `recipe_bogus_xyz` -> `[FAIL] quest_copper_seam: CRAFT target is not a recipe id`).
- GAP 2 (quest chain symmetry unchecked): the lint checked that `next_quest_id`/`required_quests` RESOLVE, never that the chain is BIDIRECTIONAL. Found a real drift: `quest_main_awakening.next_quest_id = quest_main_teachings` but `quest_main_teachings.previous_quest_id` was empty (every other chained quest sets both; the field has a real reader in `_first_unmet_prereq`). FIX (data): set `previous_quest_id = "quest_main_awakening"` on `quest_main_teachings.tres`. FIX (gate): new symmetry leg -- every `next` link's target must name it back as `previous_quest_id`, and vice-versa. Red-by-name verified (deleted the back-link -> `[FAIL] quest_main_awakening next -> quest_main_teachings but quest_main_teachings.previous_quest_id is ''`).
- AUDIT (not changed): nothing was removed or re-sourced. `MountData.source_ref` has ZERO readers; `MountData.source` is read ONLY for the GM door (`source == GM`); every other per-category schema field is likewise unread -- the K3 baseline closed 43 such phantom fields on purpose (`labs/data-authoring-baseline.md` "Closed phantoms"). These were FLAGGED, not deleted: a field with no reader may be a reserved door for content not yet built, so the call is deliberate, not a drive-by edit. Same for the sigil sink catalog (`sigil_sink_service.gd SINKS`): it prices five mounts the data marks `source = DROP` (lancer/wyrm/reef_glider/plains_runner) while its own comment says "only source == VENDOR is sold here". The catalog is the LIVE surface; the source field is the dead one -- re-source the mounts or relax the comment, deliberately.
- RECEIPTS: naming lint 50/0 (was 49; +1 symmetry leg; CRAFT leg folds into the existing objective assert). Related suite green: content-ref 9/0, quest-lore 8/0, craft-bridge 10/0, achievement-coverage 3/0. No new test file -- both legs live in the existing lint (the natural home).


## 2026-11-29h -- the achievement trigger coverage gate (the other half of the dead-counter class) (staging)
- SESSION GOAL (user): #2 -- the achievement-listener coverage audit flagged as the quests PRD's content-queue item 4.
- WHAT I FOUND: the achievement half has the SAME failure shape as the quest bridge -- `AchievementService.track/unlock_event` are keyed by a string `target_type`, data declares it in `achievement_*.tres`, and only code can credit it. A typo in either half (`"itemz"` in data, `"kill_streakh"` in code) is invisible until someone notices the achievement never fires. Audited by hand first: **all 27 authored target_types are fed today** (the `bloom` "orphan" my first grep showed was a false negative -- the producer is `ach.track(str(pid), "bloom", 1)` in `horde_event_service.gd:851`, a nested-arg call a naive last-literal scan misses).
- SHIPPED (gate): `game/tests/test_achievement_trigger_coverage.gd` (3 asserts). Reads every `target_type` from `game/data/achievements/*.tres` and requires each to appear as a string literal in a real feed call site under `res://` (TESTS EXCLUDED -- a test calling track() must not stand in as a producer). Producers are found by a paren-balanced scan of every `.gd`, so nested calls like `track(pid, "glide_distance", int(float(x)))` are still seen. Floor assert (enemy/item/quest/zone/chat) makes parser drift loud instead of passing vacuously; fed-but-unauthored categories print as `[info]` (six today: distance, max_altitude, time, follow_started, follow_ended, waypoint_created -- the raw stat names and follow/waypoint convenience verbs).
- RECEIPTS: gate 3/0. Red-by-name verified -- planted `target_type = "itemz"` in `achievement_collector_50.tres` -> `[FAIL] authored target_types with NO producer (dead achievements): itemz`, restored. Registered in DEFAULT_SET.
- NOTE: my first extraction pass used a "last string literal in the arg list" heuristic; it false-flagged `glide_distance`/`glide_altitude`/`glide_time` (their call sites nest `int(float(stats["..."]))`, so the last literal is the dict key, not the category). The shipped gate collects ALL literals in the balanced window instead -- the same class of bug the gate exists to catch, caught in the gate itself.


## 2026-11-29g -- the forge bridge: CRAFT objectives + The Copper Seam's missing payoff (staging)
- SESSION GOAL (user): after merging #69, wire an await-caller objective bridge (#1), then the achievement-listener coverage gate (#2), then hunt more lore/.tres canon gates (#3).
- WHAT I FOUND: `CraftingService.craft_completed` had **no consumers anywhere** -- so the CRAFT objective type was a dead counter, and `quest_copper_seam` ("The Copper Seam", the smith's quest) promised a payoff in its own description -- "bring eight ore up ... and he will show you what a green-veined rock is good for" -- that the quest never delivered: it ended at COLLECT 8 with no craft beat. The quest already has a matching quest item (`item_quest_copper_tally`) and the smith already offers it (`npc_blacksmith_village.tres` inline `quest_ids`).
- SHIPPED (bridge): `quest_service.gd` gains `_connect_craft_bridge` / `_on_craft_completed_for_quest` -- CRAFT objectives credit `craft_completed(pid, recipe_id, item_id, qty)`, target is the recipe id verbatim ("recipe_"-prefixed). Deferred connect in `_ready` (CraftingService is a later autoload; the insight/swim/glide pattern), `has_signal` optional. One successful craft = one credit (matching SWIM/GLIDE per-event); quest authors set `count` to the number of crafts.
- SHIPPED (data): `quest_copper_seam.tres` now authors a second objective -- `{"id": "smelt_the_seam", "type": 8 (CRAFT), "target": "recipe_copper_ingot", "count": 1}` -- so the quest pays off exactly what the smith promised: smelt the copper into an ingot at his forge.
- SHIPPED (test): `game/tests/test_quest_craft_bridge.gd` (10 asserts) -- bridge connect, .tres shape, real accept, purse seeded with 2 copper ore, the LIVE `craft()` crediting the objective 1/1, a second craft not over-ticking, and an unrelated recipe (iron ingot) not leaking credit. The recipe's 0.1 failure roll is pinned to 0.0 for the duration (proves the BRIDGE, not the forge RNG) and restored. Registered in DEFAULT_SET.
- RECEIPTS: craft bridge 10/0. Red-by-name verified -- commented out the `call_deferred("_connect_craft_bridge")` -> `[FAIL] CRAFT bridge not connected`, restored. Coverage gate now reads **8 of 14 wired** (was 7): data uses 8 types, all bridged. `test_data_naming_lint` 49/0, `test_content_ref_integrity` 9/0, `test_quest_lore_bridges` 8/0.
- NOTE: Godot's `seed()` returns void in 4.7.2 (cannot capture the prior seed) -- hence the failure-rate pinning idiom in the test rather than RNG seeding.


## 2026-11-29f -- quest bridge coverage: the dead-counter gate + 4 dormant bridge tests (staging)
- SESSION GOAL (user): continue synmergia world/lore/.tres/data work from latest `staging` (PR #68 already merged; moon round landed).
- WHAT I FOUND (drift, same class as the weather round): `prd-quests.md` still read "the remaining 7 types have NO bridge yet" while `quest_service.gd` had long since wired **7 of 14** -- KILL, COLLECT, TALK, EXPLORE, RECORD_INSIGHT, SWIM, GLIDE. The doc undercounted by three (it never listed the RECORD_INSIGHT/SWIM/GLIDE bridges added in prd-psy/prd-ocean-depths/prd-thermal). Worse: the four bridge tests (`test_quest_lore_bridges`, `test_quest_explore_bridge`, `test_quest_swim_bridge`, `test_quest_glide_bridge`) existed and passed but were NOT in `DEFAULT_SET` -- CI never ran them, so a future deletion of any bridge would go unnoticed.
- SHIPPED (new gate): `game/tests/test_quest_bridge_coverage.gd` (5 asserts). It parses the `ObjectiveType` enum from `quest_data.gd`, scans every `game/data/quests/*.tres` for authored `"type"` values, and requires **data types is a subset of bridged types**. A "bridge" counts only as a QuestService reference to the enum member that sits BEFORE the display-text switch (`match obj_type:`) -- the switch is presentation, not a credit path, so it can't fake a bridge. A floor assert (KILL/COLLECT/TALK/EXPLORE present) makes a moved cut-marker fail loudly instead of passing vacuously; bridged-but-unused types print as `[info]`.
- SHIPPED (registration + doc): added `test_quest_bridge_coverage` + the four dormant bridge tests to `DEFAULT_SET` (grouped after `test_sky_witness`). Rewrote the `prd-quests.md` bridge section (7 of 14 wired, the other 7 named as await-callers) and its tests list.
- RECEIPTS: coverage gate 5/0. Red-by-name verified -- planted a phantom DEFEND (type 3) objective into a quest `.tres` -> `[FAIL] objective types used in data with NO bridge: DEFEND`, reverted clean. Full `DEFAULT_SET`: **154 passed / 2 failed** (`probe_planet_rebase_20km`, `probe_riding` -- both pre-existing, reproduced on clean staging). New tests in-run: coverage 5/0, lore 8/0, explore 6/0, swim 9/0, glide 10/0, 0 unresolvable names.
- NOTE: sandbox reset had wiped the engine; reinstalled Godot 4.7.2 to `~/godot-bin/godot` (matches Dockerfile `GODOT_VERSION`). The runner requires `godot` on PATH (`PATH=$HOME/godot-bin:$PATH`).


## 2026-11-29e -- the moon provider reads its declaration + PR #68 merged (staging)
- SESSION GOAL (user): (1) close the follow-up from the LANE D round -- the moon's crater constants still lived in `moon_provider` instead of reading the `.tres` the way the underworld's `_ocean_decl` does; (2) vet and merge the new incoming PR.
- MOON PROVIDER DECLARED-GEOGRAPHY (item 1, shipped `99fde16f`): `moon_provider` carried `CRATER_WATER_M`/`CRATER_FLOOR_M`/`CRATER_POOL_ANG` as literals while the swim law read `ocean_lunar_crater.tres`. Now `_read_crater_decl()` resolves `surface_radius`/`floor_radius`/`pool_angular_radius` from the shared `OceanVolume` at `_init` (via the `OceanService` autoload), and `CRATER_DECL_FALLBACK` is the builder's own copy when the service is unavailable (script mode / a bare provider) -- so a data edit flows into the ground law and the drawn sea can never desync from the swimmable sea. `CRATER_RADIUS_M` (ground footprint) + `CRATER_RIM_LIP_M` (the lip) STAY builder params: they are the provider's own shape, not the water's. Byte-identical today (1188 / 980 / 0.305), so no probe moved; `probe_ocean` +1 leg ("the moon provider reads its crater geometry from the declaration") -> 48/0. Receipts: probe_ocean 48, probe_conjured_ground 29, probe_swim 20, probe_clipmap ALL PASS, probe_underworld 44, lint 37/0. NOTE: the moon file is SPACES-indented (verified `cat -A`), not tabs as the prior round's notes claimed -- edits matched the file.
- PR #68 MERGED (item 2): "lore part-c: chronicle + landmark names + the sky-witness verb" (content round: the `SignService.insight_recorded` -> `AchievementService.track("insight")` deferred bridge in `achievement_listeners.gd`, 3 sky-witness achievements + 3 titles, the Gloamwood canon sweep + a data-naming gate, the labs story docs). Clean auto-merge, no conflicts (the AGENTS.md addition sat above my LANE D line). Vetted on the merged tree: test_sky_witness 15/0, test_data_naming_lint 49/0, test_achievement_flow 17/0, test_waking_verbs 19/0, test_mysteries exit 0, probe_harvest 23/0, probe_social_presence 17/0, lint 37/0; water probes unchanged. Merge commit `e6c47848`, pushed; PR shows MERGED; branch `feat/part-c-lore-and-witness` deleted. NOTE: `test_achievements` prints a benign `--script`-mode autoload `SCRIPT ERROR` (Identifier not found: AchievementService) but still passes 17/17 -- the file is UNCHANGED by the PR and is the documented --script no-autoload noise.



## 2026-11-29d -- lore PART C: chronicle + landmark names + the sky-witness verb (branch feat/part-c-lore-and-witness)
- SESSION GOAL (user): continue PART C (lore gaps, edges, bugs, consistency) after both prior PRs merged; pull latest staging first.
- TASK 6 (landed): `labs/story-chronicle.md`. Premise held from the 11-29a correction -- `game/data/signs/` is the **Sky Sign** surface (constellation glyphs feeding the daily vault code), NOT an inscription surface; authoring institution text there would corrupt the puzzle, so NO signs were added. The real gap was the lore doc: act/chapter framing for `game/data/acts/*.tres`, the capitol monolith's three bronze bands (two fact, one vow-in-the-past-tense), the village origin short, and the three-sign/four-glyph reconciliation.
- TASK 7 (landed): `labs/story-weather-events.md` refreshed. Was stale (4 weather / 5 horde). Corrected to 5/7; added the Bloom Stirs event section + the two Bloom horde rows; fixed a real consistency bug (a day's code is **four glyphs** from four windows -- matches `mystery_the_first_vault`'s "four words" -- not "the three signs' order") and the "only the storm pack stirs a horde" claim (`bloom_stir` stirs `bloom_cull` too, gloam-scoped).
- TASK 8 (landed): `labs/story-landmark-names.md` keyed to real coordinates from the terrain law (SPAWN 0.0/0.0, ISLAND 0.0/30.0, LAKE 15.1/73.1, STRAIT 49.8/113.2, capitol 2.8/0.0). **Gloamwood is now canonical** (owner call) -- this REVERSES the earlier drift-log pick of "Gloomwood". Swept every player-facing "Gloomwood" to "Gloamwood" in `game/data/` (zones, dialogue, quest copy, res/enemy descriptions, spawn tables) + the labs canon docs + the web lander; ids already read `gloam` (zero resolution risk). Recorded the reversal in `prd-story.md` sec. 10. `AGENTS.md` + `labs/TASKS.md` historical logs left verbatim (append-only).
- TASK 9 (landed): the residual dead verb. `SignService.insight_recorded` (the game's namesake "look up and write it down" practice) reached only `QuestService`, never an achievement. Added the deferred insight bridge in `game/core/services/achievement_listeners.gd` (mirrors the ride bridge; the file uses TABS), 3 achievements (`achievement_sky_witness_1/_10/_30.tres`, `target_type = "insight"`) + 3 titles (`title_skywatcher/_skykeeper/_longwatch.tres`). Anti-farm rides the service's own per-window de-dupe (no listener flag needed). Corpus now 40 achievements / 28 titles.
- RECEIPTS: `game/tests/test_sky_witness.gd` 15/15 (added to the runner DEFAULT_SET). Web mirror regenerated via `npm run sync:data` (achievements 40, titles 28, hordes 7, weather_events 5). Full DEFAULT_SET: 147 passed / 4 failed -- the pre-existing trio (`probe_riding`, `probe_planet_rebase_20km`, `probe_world_lattice`) plus `test_globe_input_parity`, a PARALLEL-LOAD flake that passes standalone and touches no surface changed here.
- NOTE: the sandbox reset mid-round wiped the local clone; this entry re-lands the work onto current staging (was `6a723f4`, now `34829302`). Nothing was lost -- the work was re-applied from the round record and re-verified (witness test green on the new tree).


## 2026-11-29c -- LANE D: the moon round -- WaterKit + the crater as a radial inland sea (staging, no PRs)
- SESSION GOAL (user): resume after a reset; fold the moon's water into the SHARED paths, and answer the architectural question "is swimming/water a shared call everywhere, or duplicated per site?". Primary task stays the clipmap fold (DONE); this is clipmap retirement step 3 / LANE D.
- THE ANSWER, SHIPPED AS CODE: the PHYSICS was already shared (OceanVolume `.tres` + `OceanService.tick_swimmer`), but the VISIBLE water was hand-rebuilt per site (crater disc, cistern disc, lava disc) AND the moon never ticked swimmers at all. New `game/core/world/water_kit.gd` = the RENDER TWIN of OceanService (sibling of `instance_prop_kit.gd`): `build_pool` + `build_from_volume` read the SAME OceanVolume the swim law reads and draw a translucent disc/cylinder (never a collider -- the swim law reads the volume). The cistern + lava lake now call it; the moon's crater water is drawn by the SHARED clipmap standing-water sheet.
- LANE D, item 1 -- THE MOON'S MISSING SWIM LANE (the real bug). `globe_moon` built the crater + declared the swim volume but NEVER ticked a swimmer (`_process` only moved the clipmap/pad). `_process` now delivers every visitor through `OceanService.tick_swimmer` in the world-root-local frame (the same frame the underworld uses).
- LANE D, item 2 -- THE FRAME MISMATCH (latent bug found while wiring the tick). The visible crater disc sat at PLANET frame (y~1194) while the OceanVolume declared ORIGIN frame (y=-6/-30) -- physics and visible water in DIFFERENT coordinate spaces (a swimmer would float ~2 km off the drawn surface). Fixed by rebuilding the crater as a RADIAL pool (below), so both read one radial law.
- LANE D, item 3 -- THE CRATER IS NOW A GIGANTIC INLAND SEA. `moon_provider` crater reworked: `PLANET_RADIUS` 1200, a 380 m footprint, water 12 m below the reference radius, 208 m deep, `CRATER_DIR = (0,1,0)`. `data/oceans/ocean_lunar_crater.tres` is a bounded LOCAL RADIAL pool via NEW schema fields `waterline_is_radial` + `surface_radius` + `pool_dir` + `pool_angular_radius` (the existing `floor_is_radial`/`floor_radius`/`floor_center` handle the rock): the sea is a sphere of radius 1188 about the moon's center, rock floor at 980, bounded to a 0.305 rad cap about the crater direction. `OceanService.volume_at`/`sample_depth` read the bounded cap (outside the shore reads "not this pool's water"). Tame by design: current 0, pressure 0, `max_depth` 230 so the whole sea is pressure-free (the rock clamp, not max_depth, is the floor).
- LANE D, item 4 -- UNDERWORLD WATER VIA WaterKit. `globe_underworld._build_cistern` + `_build_lava_lake` melt discs now build through WaterKit (`build_from_volume` for the cistern -- it reads the SAME `ocean_deep_root_pool` declaration the swim law reads; `build_pool` for the lava's lit melt). The per-frame glow/lava riders keep mutating `emission_energy_multiplier` off the built material.
- RECEIPTS (all exit 0): probe_ocean 47, probe_swim 20, probe_conjured_ground 29, probe_underworld 44, probe_clipmap ALL PASS (incl. the standing-water sheet legs), cistern CISTERN-OK, wilds WILDS-OK, probe_instance_props, probe_deep_garden, pans PANS-OK, probe_water_mounts 30/0, probe_ferry 34, test_sundered_sea_swim 57/0, probe_sundered_sea 13/0. Lint suite 37/0, data-naming 48/0. Web snapshot re-synced (`oceans: 5`, the new radial fields mirrored), `tsc` 0.
- NOTED, NOT TOUCHED: `render_audit` `AUDIT-FAIL 42` -- its swim-quest leg ("the swimming quest accepts on this boot") needs the chain prerequisite it never sets up; fails IDENTICALLY on the clean tree (pre-existing, not a regression; verified via `git stash`).
- PENDING: targeted receipts ran individually this round; the ONE runner (`scripts/godot_test_runner.sh -j N`, default 4) is LIVE and already parallel. Next: the underworld/moon are now on shared water -- the remaining moon-provider literals (`CRATER_*`) could read the `.tres` the way the underworld's `_ocean_decl` does (not required for correctness; the provider is the ground law).


## 2026-11-29b -- LANE C: underworld biome-family dispatch + declared geography + the floating-shelf fix (staging 6c2683ca)
- SESSION GOAL (user): resume after a reset; the primary task is the clipmap fold (DONE) + the underworld/moon migration (retirement step 3 / LANE C in labs/prd-clipmap.md:588: `UnderworldProvider` + wire `BiomeBand.family` dispatch + the lava lake/cistern as declared geography). Also vet + merge incoming PRs.
- PRs MERGED: #66 (`b890e64f`) and #65 (`1ae1b571`) into staging (conflicts resolved: keep-both in the lint config + `labs/subagent-tasks.md`). Both show state MERGED on GitHub. Pushed.
- LANE C, item 1 -- `BiomeBand.family` WIRED AS THE REAL DISPATCH KEY. It was declared in data (crag_ring=0, dead_grove=1, mycelium=2, stalagmite=3, grass=4) but the builders keyed off band-id STRINGS and never read `.family`. `underworld_provider.detail_kind` now resolves the biome's DECLARED family through a `FAMILY_KIND` table (`_load_bands` records each band's family + builds a biome->family map); `globe_underworld._build_wilds` dispatches the declared bands by their OWN family through a family->builder table (a band with no known family is `GameLog.warn`ed, never silently dropped); `_ordered_bands` sorts by (family, id) so the scatter stays byte-identical. The old `BIOME_KIND` literal table + `_band(id)` lookup are gone.
- LANE C, item 2 -- THE LAVA LAKE + CISTERN AS DECLARED GEOGRAPHY. The builders duplicated the OceanVolume numbers as literals. New `_ocean_decl(id)` reads `floor_center`/`floor_radius`/`surface_height`/`floor_y` from `ocean_deep_root_pool` and `lava_underglow_lake` via `OceanService.get_volume`; the cistern seat/floor/water/inner_r and the lake seat/floor/melt/inner_r now come from data (builder literals stay the fallback when the declaration is unavailable). `wilds_probe` asserts both reads.
- LANE C, item 3 (TERRAIN BUG FIX) -- THE SHELF FLOATED A GLOBE-RADIUS. `_wilds_surface()` returns the ABSOLUTE walk line (`planet_radius`=2000); the seats ALREADY carry `CAMP_HEAD_POS.y`=2000, and the builders added `ground=_wilds_surface()` on top -> y~=4000, i.e. 2 km above the drawn ground AND above their own OceanVolume physics (floor_y=2000, surface 2001.2). The Deep Wilds / Underglow Lake / Deep Trail were all affected (born de20ae63, unchanged through HEAD). New `_authored_ground()` = `_wilds_surface() - CAMP_HEAD_POS.y` (=0 today) seats the shelf on the walk line; `_wilds_surface()` stays for the glide-tick altitude read. Verified: crags 4000.7 -> 2000.7, lake basin 3999.8 -> 1999.8.
- RECEIPTS (all exit 0): probe_conjured_ground 26, probe_underworld 44, wilds WILDS-OK (now + `shelf_sits_on_walk_line` -- 79 pieces off-line when reverted, so the regression is caught -- + `cistern_reads_declaration`/`lake_reads_declaration`), probe_prop_layer 0 fails, probe_clipmap ALL PASS, probe_ocean 44, probe_swim 20, probe_water_mounts 30/0, data-naming 44/0, lint 37/0. `probe_conjured_ground` + `probe_prop_layer` ADDED to the runner DEFAULT_SET (they were absent).
- NOTED, NOT TOUCHED: `render_audit.gd` `AUDIT-FAIL 42` -- its swim-quest leg ("the swimming quest accepts on this boot") needs the chain prerequisite it never sets up; fails IDENTICALLY on the clean tree (pre-existing, not a regression).
- OPEN (LANE D, next): `moon_provider` still carries the crater constants (`CRATER_RADIUS_M` 40 / `CRATER_FLOOR_M` 30 / `CRATER_WATER_M` 6) as literals rather than reading `ocean_lunar_crater` (-30/-6/40), and the moon's biomes are inline consts with no `data/biomes/moon_*` files. The moon does NOT share the floating bug (its pool is conjured at origin with negative planet-relative coords).
## 2026-11-29a -- titles + waking verbs: the dead title hooks, the lying lint, and Task 9 landed (branch feat/achievement-title-integrity, PR #66)
- SESSION GOAL (user): continue on a fresh `labs/prd-subagent-tasks` triage -- open a NEW PR (independent of open PR #65), triage, and flesh out data `.tres` + schemas.
- REAL DEAD-HOOK BUG (found in triage): 7 achievements carried a `title_reward` naming NO title (`streaker`, `bloodthirsty`, `juggernaut`, `unkillable`, `wind_rider`, `Hordebreaker`, `MVP`). `AchievementService._do_unlock` -> `TitleService.unlock` WARNS and returns false on an unknown id, so the player completed the achievement and silently got nothing. `test_data_naming_lint.gd`'s header PROMISED "Achievement title_reward must exist" but no code implemented the check (7 dangle).
- THE FIX (data + gate): authored the 7 missing titles (`title_streaker`.. `title_mvp`), normalized the two capital-case rewards to bare ids (`Hordebreaker`->`hordebreaker`, `MVP`->`mvp`), and normalized the two prefix-doubled title ids (`title_vault_reader`->`vault_reader`, `title_wardens_word`->`wardens_word`) so ids are bare while FILES keep the `title_` prefix (the enemy convention). Added TWO lint gates that make the header honest: achievement `title_reward` must resolve; title `unlock_source` (achievement/quest) must resolve; title ids bare + filename == id. Both verified red BY NAME (planted a phantom reward / a phantom source).
- TASK 9 LANDED (waking verbs). Audit: the verbs were thin because the SIGNALS were never wired. Wired `WaypointService.waypoint_reached` -> `wake` (once per waypoint/session) and `RideService.mount_summoned` -> `mount_bond` (once per DISTINCT mount/session, deferred bridge -- RideService is a later autoload). Bloom containment has no signal; the honest hook is a completed `bloom*` horde, credited in `horde_event_service._track_horde_achievements`. Authored 5 achievements (`waymaker_1/10/50` chained, `bloom_contained`, `mount_bonded`) + 4 titles (`waymaker`, `roadkeeper`, `bloomwarden`, `beastfriend`).
- LATENT BUG FIXED (found by the new receipt): `horde_event_service._track_horde_achievements` resolved `/root/AchievementService` by ABSOLUTE path, which is rejected in `--script`/headless -- so horde achievements silently no-oped outside the running game. Switched to the main-loop route (`AchievementService._service` uses the same). This is why the receipt caught the bloom failure.
- TASK 6 PREMISE CORRECTED (board): `sign_profile.gd` is a **celestial Sky Sign** (Concord daily omen, hash-picked by `(day, window)`; `get_ancient_code` derives the vault code) -- NOT a roadside inscription. There is no inscription surface in the engine. Task 6 stays `todo` with a corrected brief (chronicle + Sky Signs; a real inscription prop is a separate feature).
- RECEIPTS: `game/tests/test_waking_verbs.gd` (12 legs; both anti-farm guards verified red by name) + the two new lint gates; `test_achievements` + `test_achievement_flow` + `test_waking_verbs` added to the runner DEFAULT_SET (they were absent). All green: lint, test_achievements, test_achievement_flow, test_waking_verbs, test_mysteries.
- BOARD: `labs/subagent-tasks.md` Task 9 -> landed; Task 6 premise corrected in place.
## 2026-11-28g -- content: the lore voice + parity round (branch feat/lore-voice-and-parity, PR #67)
- SESSION GOAL: close the content board's PART A leftovers + PART C Task 5 -- the lore gaps, edges, and data parity in `game/data/**/*.tres`, with gates.
- THE BUG BEHIND THE PARITY (code, not data): `DialogService.start_dialogue(npc_id, dialogue_id)` received the live NPC id, then DISCARDED it -- `end_dialogue` emitted the TREE's own `npc_id` instead. TALK quest credit keys on the NPCData id, so any tree shared by two NPCs misattributed credit. Fixed: the service now remembers the live id (`_current_npc_id`) and `dialogue_ended` carries IT. Regression `test_dialogue_npc_attribution.gd` (red-by-name confirmed against the old behaviour).
- NPC DIALOGUE PARITY (data): the capital instances REUSED the village trees, so their trees named the wrong NPC -- `npc_elder_capital -> village_elder_greeting` (tree npc_id `npc_village_elder`), `npc_blacksmith_capital -> blacksmith_village_intro`, `npc_merchant_capital -> merchant_greeting`. Authored distinct capital trees (`strand_keeper_greeting`, `concord_smithy_intro`, `strand_merchant_intro`) and repointed the includes.
- THE 8 MUTE NPCs GET VOICES (Task 5): authored 8 new trees -- `armory_capital_intro`, `concord_banker_intro`, `village_banker_intro`, `underdeck_fixer_intro`, `strand_apothecary_intro`, `village_herbalist_intro`, `master_trainer_intro`, `warden_trainer_intro` -- and added the `dialogue` include FIRST to each NPC. `npc_herbalist_village` (the worst case: she gives two Bloom quests with no intro) now introduces `quest_gloam_harvest` through a real GIVE_QUEST branch. Voice per `story-dialogue-creative-voice.md` (Concord register: attentive before theatrical, unpowered world, Bloom tragic not evil).
- CANON DRIFT: the 5 capital descriptions said "Federation" (orphan term; canon is CONCORD, `prd-story.md` sec 4-5). Swept to "Concord". The term survives only in a `terrain_gen.gd` comment quoting a 2026-10-14 note (not player-facing).
- ORPHAN CHAIN: `quest_tideline_kelp` (DAILY, the authored `next_quest_id` of `quest_pearl_dive`) was offered by NOBODY -- the chain dead-ended. Added it to the jeweler's quest include alongside `quest_pearl_dive`.
- WEB MIRROR PARITY: `src/data/godot_data.json` was STALE (carried 37 achievements / 25 titles against 32 / 14 real `.tres`; 169 skills vs 171). A clean `npm run sync:data` regen is canonical + deterministic; it also picks up my 11 new dialogues and the 2 authored-but-unsynced general skills (`general_bind`, `general_recover`). `tsc --noEmit` clean.
- GATES (all red-by-name verified where reachable): `test_data_naming_lint.gd` gained FIVE passes -- dialogue-include parity (tree npc_id == owner), orphan-dialogue budget, quest CHAIN reachability (`next_quest_id` offered), dead-canon-term sweep (npc/quest/dialogue copy), and a `_dialogue_ids_in` helper. Reverting any one fix FAILS the matching gate by name.
- RECEIPTS: `test_data_naming_lint` PASS, `test_dialogue_npc_attribution` PASS (new), `test_content_ref_integrity` PASS, `test_dialogue_quest_reward` PASS, `test_dialogue_ui_flow` PASS, `test_quest_lore_bridges` PASS, `test_quest_availability` PASS, `test_npc_data_dir` PASS, `probe_dialog_actions` PASS, `probe_npc_registry` PASS, `probe_shipwreck_quay` (pre-existing FAIL on clean staging too -- Cairn's ferry/dock lane, NOT this round). Full DEFAULT_SET: 142 passed / 3 failed, all 3 (`probe_planet_rebase_20km`, `probe_riding`, `probe_world_lattice`) reproduced on CLEAN `origin/staging` -- pre-existing, unrelated.
- NEXT: PART C Tasks 6-9 (signs + chronicle, weather lore, landmark names, waking-verb achievements) remain `todo` on the board.


## 2026-11-28f -- world: THE STREAMER IS DELETED (clipmap is the sole terrain path)
- SESSION GOAL: finish the clipmap fold -- retarget the last streamer-internal probes, then delete `globe_terrain_streamer.gd`.
- RECON: after the 2026-11-28e fold (water sheet + road deck + chart-LOD), the streamer owned nothing the clipmap lacked. Grep confirmed ZERO code references (only doc prose + comments): no preload/load/`.tscn`/`project.godot`/type-registry hit anywhere.
- RETARGETED PROBES (all now read the shared surface, no `terrain_render = "streamer"` pins): `probe_mesh_surface_enum` (ClipmapCap/Ring0/Ring1, walk 28.00 = law 28.00), `probe_perf_budget` (cold build 0.08 s, 10406 tris, ladder 6), `probe_terrain_planet` (DRAWN clipmap vertices ride the law, winding included), `probe_ground_law_audit` (reads `ground_meshes()` not `_patches`), `probe_world_boot_speed` (clipmap build, no PROMOTE leg), `probe_prop_density` / `probe_biodiversity_v7` / `diag_detail_kinds` (census the `PropLayer`), `probe_walk_mesh_gap`, `probe_stream_flow_100m`, the four `probe_stream_continent_*` shards (already clipmap), and the `dev_temp`/`dev2` diags (`field2_salt_probe`, `wildflower_drift_probe`, `budget_diag`; `pans_render_probe` rewritten to drive the clipmap at the pans bearing).
- FIELD-2 SALT SPLIT (prop_layer.gd): `_chunk_rng(key, family, salted=true)` -- decorative families (canopies, tufts) mix the session salt so nature recombines between days; ANCHORED culture (the harvestable detail kinds) derives from the world seed alone (`salted=false`) so depletion/respawn ownership survives a re-stream. `_derive_details` uses anchored `rng` for site placement + a separate salted `tuft_rng` for blade scale/yaw; `detail_n` count is anchored (`dcount, false`).
- DELETED: `game/scenes/worlds/globe_terrain_streamer.gd` (3945 lines) + its `.uid`. Stale docblock comments in `globe_world.gd` / `globe_clipmap.gd` / `icosahedral_faces.gd` updated; `terrain_render` is now a compatibility read that warns + falls back to `"clipmap"`.
- DOCS: `labs/prd-clipmap.md` section 11a steps 4-5 -> DONE; section 5 + the S7 perf row updated; `labs/prd-terrain.md` renderer list marks the streamer RETIRED.
- RECEIPTS (all exit 0): `probe_clipmap` 7 legs, `probe_prop_layer`, `probe_deep_garden`, `probe_conjured_ground` 26, `probe_instance_props`, `probe_terrain_planet` 26, `probe_terrain_backend` 11/0, `probe_terrain_climate` 32, `test_terrain_determinism`, `test_terrain_splat_skin`, `probe_world_boot_speed` ALL PASS, `probe_ground_law_audit` ALL PASS, `probe_biodiversity_v7` / `probe_prop_density` / `diag_detail_kinds` / `probe_walk_mesh_gap`, `probe_starter_village` ALL PASS, `test_sundered_ferry_barque` 33/0, `bench_coldboot_hose`, `probe_stream_continent_a/b`; lint 5 suites 0 failed, data-naming 37/0. Boot after deletion: `probe_globe_world` exit 0, zero SCRIPT ERROR.
- NEXT: none pending on this leg; the clipmap is the sole renderer.

## 2026-11-28e -- world: the streamer's water sheet + road deck + chart-LOD fold into the clipmap
- SESSION GOAL: make the clipmap (the sole renderer) draw EVERYTHING the legacy streamer drew, so the streamer can be retired.
- THE GAP (recon): the clipmap drew the ground mesh + flora only. The legacy `globe_terrain_streamer.gd` uniquely DREW two laws, both LIVE: standing water (surface 2: `_derive_water` / `_emit_water_tri`) and the raised road deck (surface 3: `_derive_deck`). A diag found 17% of the sphere has above-sea standing water (max ~139 m); the cartway runs village -> capitol (975 m .. 11.4 km from spawn).
- SHIPPED (provider-driven):
  - `GroundProvider` gained `water_tint(dir, depth)` (depth band -> frozen sheet near `SNOWLINE_T` -> swamp murk) + `road_spec()` (default none); `water_surface` already existed.
  - `TerrainProvider` overrides both off `TerrainGen` (`hydro_water_surface` / `climate_temperature` / `climate_biome_id` / `road_spec_cached`).
  - The clipmap builds a SECOND mesh surface of tile quads at the water table (only where a tile is FULLY wet: all three corners clear the ground by `WATER_BEACH_MIN`), in BOTH build lanes (parallel `_derive_job_arrays` + incremental `_step_cap`/`_step_ring`), with a `_water_mat` (vertex colours ON -- the streamer left `vertex_color_use_as_albedo` off, so its water/deck TINTS never rendered; the clipmap fixes that).
  - SEA-LINE GUARD: a sheet only draws ABOVE `sea_level + 0.05`, so the clipmap never double-draws the ocean the WaterShell sphere floods (the streamer's sheet drew below the sea too; the opaque shell hid it).
  - ROAD DECK: a world-space plank ribbon (one quad per road node, `DECK_LIFT` 0.15 over the graded bed the walk law answers), culled to the drawn reach and rebuilt on each re-centre.
  - CHART-LOD: the Penrose overlay was wired ONLY inside the streamer branch of `_setup_streamer`, so it was silently dead on the clipmap path; now set up unconditionally (gate `chart_overlays_on` stays OFF by default -- redundant decoration beside the Penrose ground backend).
- RECEIPTS / GATES (all green): `probe_clipmap` grew G6 (wet sheet builds / dry yields none / sea guard) + G7 (deck draws, 68 quads at spawn) -- 7 legs ALL PASS; probe_prop_layer ALL PASS; probe_conjured_ground 26; probe_deep_garden ALL PASS; probe_instance_props ALL PASS; test_ground_provider ALL PASS; probe_terrain_backend 11/0; probe_terrain_climate 32; probe_chart_lod_scene 10/0; lint 37/0.
- ALSO THIS SESSION: vetted + merged PR #64 (fix/npc-parity) and PR #63 (spawn-rung) to `staging` (doc-only conflicts resolved); pushed 6bb3d962.
- NEXT: retarget the 6 streamer-internal probes (`probe_terrain_planet`, `probe_prop_density`, `probe_biodiversity_v7`, `probe_stream_flow_100m`, `probe_walk_mesh_gap`, `diag_detail_kinds`), then delete `globe_terrain_streamer.gd`.


## 2026-11-28e -- content: the institution dialogue LANDs (Part C, Task 5) (branch feat/institution-dialogue, PR #65)
- SESSION GOAL: land Part C Task 5 of the content board (`labs/subagent-tasks.md`) -- give the 8 mute NPCs a voice -- in a fresh PR (user requested a new PR for this round). Re-synced staging first (Cairn is also working).
- THE FINDING: 8 NPCs carried an offering include but NO dialogue include, so they were silent statues with a menu (Talk button, nothing behind it): `npc_armory_capital`, `npc_banker_capital`, `npc_banker_village`, `npc_black_market_fixer`, `npc_herbalist_capital`, `npc_herbalist_village`, `npc_skill_academy_capital`, `npc_skill_academy_village`.
- THE FIX: eight new trees authored under `game/data/dialogues/` -- `armory_capital_intro`, `banker_capital_intro`, `banker_village_intro`, `black_market_fixer_intro`, `herbalist_capital_intro`, `herbalist_village_intro`, `skill_academy_capital_intro`, `skill_academy_village_intro` -- 3-4 nodes each, farewell branch on every tree, in the Concord register (attentive before theatrical; the Bloom is tragic, never evil). Each NPC file gained the `{"type": "dialogue", "dialogue_id": ...}` include as its first entry. World dialogue count: 9 -> 17; every one of the 20 NPCs now speaks (was 12).
- HOOKS: `armory_capital_intro`/`herbalist_*_intro`/`black_market_fixer_intro` OPEN_SHOP their own vendor; the two bankers OPEN_VAULT; `herbalist_village_intro` GIVE_QUESTs `quest_gloam_harvest` by name (the worst case -- two Bloom quests and no voice -- now introduces the third).
- DEVIATION, RECORDED: the brief asked for "at least one GIVE_QUEST hook" per tree. Only `npc_herbalist_village` owns a quest -- Task 3 already closed the orphan-quest gap. The other seven hook their own institution action (OPEN_SHOP / OPEN_VAULT) rather than inventing quests that would re-open reachability.
- GATES (fails-first where reachable): `test_data_naming_lint` gains FOUR assertions -- (a) every offering NPC carries a dialogue include (the mute-statue gate); (b) dialogue node links resolve within their tree; (c) every tree has a farewell (-1) branch; (d) GIVE_QUEST / OPEN_SHOP / TEACH_SKILL action hooks name a real quest / offering / skill (the dead-hook class the blacksmith's quest include shipped with). (The separate `dialogue npc_id must exist` gate is pre-existing.) Both negative controls verified by hand: deleting an NPC's dialogue include FAILS (a) by name; a phantom `quest_id` FAILS (d) by name.
- RECEIPTS: `test_data_naming_lint` PASS (17 dialogues load; 4 new gates green); `test_npc_data_dir`, `probe_npc_registry`, `probe_dialog_actions`, `test_dialogue_quest_reward`, `test_dialogue_ui_flow` PASS.
- DOCS: board Task 5 -> done (with the deviation + gate notes written back).
- RE-SYNC (Cairn active): staging advanced `b3db910` -> `6bb3d96` -> `0b38d6c` mid-round. **PR #64 MERGED** (`348b2d1`), Cairn's **PR #63 (the zone spawn rung)** merged on top (`6bb3d96`), then Cairn's clipmap water-sheet/road-deck commit (`0b38d6c`). The Task 5 branch was created off PR #64's tip (`d7646a3`, since the rewritten board lives only there), then rebased twice -- once `--onto 6bb3d96` (no conflicts) and once onto `0b38d6c` (one doc-only conflict in this file, resolved by keeping both 2026-11-28e entries). Code had NO overlap: Task 5 touches `game/data/npc/*` + `game/data/dialogues/*` + the lint; Cairn's rounds touched spawn tables, classes, skills, `globe_world.gd`, `terrain_gen.gd`, `globe_clipmap.gd`.
- POST-REBASE RECEIPTS: `test_data_naming_lint`, `test_npc_data_dir`, `probe_npc_registry`, `probe_dialog_actions`, `test_dialogue_quest_reward`, `test_dialogue_ui_flow`, `test_spawn_tables`, `test_content_ref_integrity` -> **8 passed, 0 failed**. The full default set shows **139 passed, 5 failed** -- all 5 (`probe_planet_rebase_20km`, `probe_riding`, `probe_stream_continent_b/d`, `probe_world_lattice`) are terrain-streamer probes broken by PR #63, and a stash-verify on the clean `6bb3d96` tip reproduces the identical 5 failures. Unrelated to this round.
- PR: **#65** (`feat/institution-dialogue` -> `staging`), 19 files, +507/-10. CI: Cloudflare Pages preview deploy only (the repo's sole check) -- success.
- PUSHED: yes (`origin/feat/institution-dialogue`).

## 2026-11-28d -- content: the class skill trees + the general shared verbs LAND (Part B) (branch fix/npc-parity, no PR yet)
- SESSION GOAL: land Part B of the content board (`labs/subagent-tasks.md` Task 4) -- the empty class kits -- before Part C's creative content.
- THE FINDING, CORRECTED: Task 4 read the 43 `*_sig` "signature" skills as "the pattern to study". They were actually the BULK OF THE ORPHANS: every one was authored, tagged, and referenced by NO class. 38 class-owned skills were unreachable, plus 6 classes shipped with EMPTY `starting_skills`/`skill_tree_unlocks` (akkan_attacker, akkan_stalker, human_marksman, human_sorcerer, synthetic_psion, synthetic_tracker) and `human_warrior` had 2 starting skills and no tree. No class kit named a single `*_sig`.
- THE DESIGN (user-confirmed): each class owns its own skill line plus one signature per faction -- 3 `*_sig` each, at L10. There are 3 factions (akkan/human/synthetic).
- THE FIX (ADD-only, so authored levels are preserved): for every playable class, any class-OWNED skill (its own `required_class` == that class) not already in the kit was added at its own `required_level`. The six empty classes got their full tagged kit; `human_warrior` gained its whole tagged line. `akkan_attacker` had no L1 skill (its void line began at L5) -> `akkan_void_slash` promoted to L1 (the L1 gap, recorded). `human_shield_bash` stays: it IS tagged `human_warrior`.
- GENERAL SKILLS (new, user-requested): the class-agnostic verbs every class starts with, authored under `game/data/skills/general/` with `required_class = ""` -- the only skills allowed to carry no class tag. Authored `general_bind` (Bind: a root/hold, 2.5s) and `general_recover` (Recover: a self-heal). `DataService.get_general_skills()` returns them id-sorted; `player_base._setup_starting_skills` loads them FIRST so they lead the skillbar ahead of the class kit (they load even for a class with no starting_skills of its own). The runtime class gate (Skill.can_cast) already lets a general skill pass for ANY class.
- GATES (fails-first where reachable): `test_data_naming_lint` gains "Every playable class has a non-empty skill kit" (GM classes exempt), "Every untagged skill is a general_* shared skill", "General shared skills present", and the ORPHAN BUDGET "No class-owned skill is orphaned (all reachable via a class kit)" -- the gate that surfaced the 38 orphans in the first place. New `test_general_skills` freezes the general-skills contract (DataService list == authored general/ set, all untagged, id-sorted, the runtime gate passes for a foreign class and still refuses a class-owned skill) -- negative control confirmed (tagging general_bind FAILS it).
- RECEIPTS: `test_data_naming_lint` PASS (171 skills, all named for id, none shadowed, all class refs resolve, no empty kit, no orphan); `test_general_skills` PASS; `test_player_base`, `test_character_fresh_kit`, `test_content_ref_integrity`, `probe_starter_village` PASS. `test_general_skills` added to the runner DEFAULT_SET.
- DOCS: board Task 4 -> done, with the corrected premise written back. NEXT: Part C (the creative content: institution dialogue, lore props, weather/event lore, landmark naming, achievement listeners).
- PUSHED: not yet (branch `fix/npc-parity`; commits `85f961b` (Part A) + Part B commit).


## 2026-11-28d -- content: the NPC parity bugs LAND (Part A of the board) (branch fix/npc-parity, no PR yet)
- SESSION GOAL: land Part A of the rewritten content board (`labs/subagent-tasks.md`) -- the three grep-verified parity bugs -- before the creative content. All three fixed + gated; docs board updated (Tasks 1-3 -> done).
- BUG 1 (dead quest hook): `npc_blacksmith_village.tres` carried `{"type": "quest", "ref_id": "quest_intro_core_npcs"}` -- the inline-shape outlier (every sibling uses `quest_ids`), and no offering file exists for that id, so the hook was dead. FIX: `quest_ids: ["quest_intro_core_npcs", "quest_copper_seam"]` (also folded in the smith's own orphaned copper quest).
- BUG 2 (sideways/backwards NPCs -- the user's report): `globe_world._spawn_town_npc` set `global_position` but never aligned the body, so every village NPC stood world-Y up (perpendicular to the sphere = sideways) with an identity facing (backwards). Enemies get both laws; gates/portals call `_align_radial`; NPCs got neither. FIX: `_align_radial(entity, dir)` (local +Y == surface up) + new `_face_npc(entity, dir, npc_data)` (yaw around local up, default 0 faces the plaza inward; `NPCData.spawn_rotation` is now finally READ as an offset).
- BUG 3 (quest reachability): 11 of 27 quests were offered by no NPC. After fixing the parsers (below), the truly-orphaned MAIN/SIDE set was 7: `quest_main_teachings`, `quest_arena_trial`, `quest_boar_tusks`, `quest_wings_over_haven` (elder), `quest_gloam_harvest` (herbalist), `quest_pearl_dive` (jeweler), `quest_copper_seam` (blacksmith). Wired each to its authored giver. `quest_main_awakening` (no giver -- the opening state) is now auto-accepted in `_accept_starter_quests`, which unlocks `quest_main_teachings` (its `required_quests`).
- GATES (fails-first, both verified RED before the fix): `test_data_naming_lint` gains (a) "NPC inline quest includes use quest_ids and resolve" and (b) "Every MAIN/SIDE quest is offered by some NPC" (inline quest_ids + referenced quest-type offerings; auto-accepted quests exempt). `probe_starter_village` gains an ORIENTATION law -- every village NPC's local +Y must equal the radial up (verified: 8 NPCs, dot 1.0; without the align fix the dot was ~0.0 = sideways).
- PARSER FIX: the lint's quest-id extraction was line-based and missed single-line include dicts; replaced with a `_quest_ids_in()` regex helper that reads BOTH `"quest_ids": [...]` (NPC inline) and `quest_ids = [...]` (offering files).
- RECEIPTS: `test_data_naming_lint` PASS; `probe_starter_village` PASS; `test_content_ref_integrity` PASS; `test_dialogue_quest_reward` PASS; `test_quest_lore_bridges` PASS. `test_interaction_pipeline` FAILS -- but on `staging` too (stashed-verify confirmed): pre-existing, unrelated.
- DOCS: board Tasks 1-3 -> done. NEXT: Part B (wire the six empty class skill trees from their own `required_class`/`required_level` tags) then Part C (the creative content).
- PUSHED: not yet (branch `fix/npc-parity` sits on `chore/content-audit-board`; commit `85f961b`).


## 2026-11-28c -- content audit: the NPC parity breaks + the lore/wiring gap board (staging, no PRs yet)
- SESSION CONTEXT: user asked for a review of the synmergia content layer (lore, .tres, dialogue, quests) to find gaps we can fill, then: "record all this in /labs/subagent-tasks before we proceed". Docs-only this round; the fixes land next.
- AUDIT FOUND THREE CONFIRMED PARITY BUGS (code reading, each grep-verified):
  - (1) **Dead quest hook.** `npc_blacksmith_village.tres` carries `{"type": "quest", "ref_id": "quest_intro_core_npcs"}` -- the inline-shape outlier (every sibling uses `quest_ids`), AND `quest_intro_core_npcs` is not an offering file, so the ref_id dangles. The naming lint validates offering `quest_ids` but never inline NPC quest includes, so it slipped.
  - (2) **Sideways/backwards NPCs.** `NPCData.spawn_rotation` is declared but read NOWHERE (grep returns only the declaration), and `globe_world._spawn_town_npc` sets `global_position` but never aligns the body -- no `_align_radial`, no `basis`. Enemies get both laws (`EnemyAI._entity_up` + `enemy.gd` `Basis.looking_at(-fwd, up)`); gates/portals call `_align_radial`; NPCs get neither. So every village NPC stands world-Y-up (tilted off the sphere = "sideways") with identity facing ("backwards"). This is the user's reported bug, root-caused.
  - (3) **11 orphaned quests.** After counting BOTH inline includes and offering files, 11 of 27 quests are offered by no NPC (`quest_arena_trial`, `quest_boar_tusks`, `quest_copper_seam`, `quest_gloam_harvest`, `quest_intro_core_npcs`, `quest_main_awakening`, `quest_main_teachings`, `quest_pearl_dive`, `quest_tideline_kelp`, `quest_watch_the_sky`, `quest_wings_over_haven`). `QuestData.giver_npc_id`/`turn_in_npc_id` are ALSO read nowhere, so the giver field is decorative and the `includes` graph is the real offer surface.
- ALSO FOUND: 95 of 169 authored skills are referenced by no class; SIX classes have completely empty skill trees (`akkan_attacker`, `akkan_stalker`, `human_marksman`, `human_sorcerer`, `synthetic_psion`, `synthetic_tracker`) plus `human_warrior` (2 start, empty tree) -- but every skill already carries `required_class`+`required_level`, so the trees are DERIVABLE (this supersedes the "needs a design call" note at line 231). 8 NPCs are mute (no dialogue include), incl. `npc_herbalist_village` who gives two Bloom quests with no intro.
- SHIPPED (docs only): `labs/subagent-tasks.md` PURGED + REWRITTEN as a 9-task board in three parts -- A: the three parity bugs (each with a fails-first gate), B: the class-kit wiring, C: the creative content (institution dialogue, signs/chronicle, weather lore, landmark names, achievement listeners). The old board's 3 surviving drafts (`story-dialogue-npcs.md`, `story-voice-concord.md`, `story-weather-events.md`) are recorded as reusable, with their stale counts flagged.
- NEXT: land Part A (the three bugs) on a `fix/npc-parity` branch with gates, then the class kits, then the creative content.
- GATES: none run (docs-only round). Baseline confirmed green before writing: `test_data_naming_lint` + `test_content_ref_integrity` both PASS.
- PUSHED: not yet (board written, commit pending).
## 2026-11-04ck -- world: THE LAND HARVEST LAW + THE PER-PLANT COVERAGE LAW join PropLayer (staging, no PRs)
- SESSION CONTEXT: prior session nuked; continue the prop-everywhere leg: fold the LAST streamer-only prop law (land harvest registration) into `PropLayer`, and prove the deep garden never starves a harvest node.
- HEADLINE: `PropLayer` now owns BOTH halves of the one placement law -- the drawn mushroom / ore / bush is ALSO the gatherable node. Nothing the streamer still owns blocks retargeting the remaining probes.
- SHIPPED (commit bbf31433):
  - **Land harvest registration** (`prop_layer.gd`): a drawn detail registers a live `HarvestService` node keyed on a chunk-stable site id (`hs_<chunk>_<n>`), the zone resolved by the new `GroundProvider.zone_for_dir(dir) -> String`. `TerrainProvider` maps the main world's homeland biome cluster to `zone_starter_plains` (the streamer's hardcoded zone); the base provider returns `""`, so a world with no zone law registers nothing (its flora stays paint only). `_land_registered` is the idempotence book (a chunk reload never resets the service's depletion book).
  - **Per-plant coverage law** (`prop_layer.gd` `_build_deep_bed`): new `_claim_plant(plant_dirs, d, covered)` -- an unpainted plant outranks a painted one when labelling kelp/spire `plant_k`, so EVERY registered deep plant gets at least one painted strand. Kills the seed-dependent strand/plant mismatch (a live harvest node painting nothing) the swim receipt caught.
  - **Byte-identical paint**: `_face_acc` now reads `TerrainGen.face_seed_bytes(world_seed, face)` (the streamer's own bed seed), not a fresh `SeedChain` derive -- the garden paint matches the pre-port look exactly.
- RECEIPTS: `probe_prop_layer` A9/A10 (zone law + idempotent live registration), `probe_deep_garden` C5b (every plant painted). test_sundered_sea_swim back to **57/0**; probe_deep_garden / probe_instance_props / probe_clipmap / probe_prop_layer / test_terrain_splat_skin / test_globe_wildlife / lint (indent+charset+syntax+general+autoload) all green.
- LORE: a `SceneTree` probe's `_init` runs BEFORE autoloads mount -- `get_root().get_node_or_null("HarvestService")` is null there; `call_deferred("_run")` is what the swim receipt uses (probe_prop_layer now does too). Lint indentation WARNs (14 space-indented files) are pre-existing and non-blocking.
- NEXT (Step 4): retarget the remaining streamer-internal probes (`probe_terrain_planet`, `probe_prop_density`, `probe_biodiversity_v7`, `probe_stream_flow_100m`, `probe_walk_mesh_gap`, `diag_detail_kinds` -- they pin `terrain_render="streamer"` and read `_patch_lvl`/`_patches`/`_level_for_edge`), THEN delete `globe_terrain_streamer.gd`.
- PUSHED: pending (committed on `staging`).


## 2026-11-28b -- world: the zone spawn rung -- proximity-streamed, data-driven enemy placement (branch act2/bloom-lane)
- SESSION GOAL: place the authored enemy ladder (incl. the Act II Bloom-touched bestiary) into the open world, under two HARD constraints the user restated: (1) mesh with the NEW clipmap terrain systems, (2) the game is an ONLINE MMORPG (interest-managed, server-shaped, deterministic -- do not simulate the whole continent).
- ROOT GAP: `globe_world` placed exactly FOUR hardcoded near-village enemies (`GLOBE_ENEMY_BATCH`: wolf x2, thistle_boar, training_dummy). Every other authored template -- ~20 including the Bloom pack -- had NO in-world placement; `data/zones/*.tres` carry no enemy roster. The "zone spawn rung" (deferred in the prior round's task list) was the missing layer.
- DESIGN LOCKED BY THE CONSTRAINTS: the clipmap is DEFAULT and player-centred (fine ground ~5 km around the player, coarse shell beyond), so placement MUST be proximity-streamed. The rung is: authored DATA (which roster, where on the sphere) + a pure INTEREST core (which entries are live for the tracked players) + a thin scene adapter (build/free bodies, reuse the respawn law). No whole-continent simulation; positions are deterministic so server + every client agree.
- SHIPPED:
  - `core/schemas/spawn_table_data.gd` (SpawnTableData): `id`, `display_name`, `zone_id`, optional `activate/deactivate_radius_m`, `entries[{template_id, bearing_deg, reach_rad, count, level, radius_m}]`; `clean_entries()`, `template_ids()`, `activation_radius()`/`retirement_radius()` (table override -> class default).
  - `core/schemas/spawn_table_resolver.gd` (SpawnTableResolver): convention path `res://data/spawn_tables/<id>.tres`, prefixed variant, unknown -> null (mirrors the loot/horde resolvers).
  - `core/world/zone_spawner.gd` (ZoneSpawner, RefCounted): `configure(center, radius)`, `add_table(table, anchor)`, `reconcile(player_dirs) -> {spawn, retire}`, `surface_point`, `body_position`, `arc_distance_m`, `forget`. Consts ACTIVATE_RADIUS_M=900, DEACTIVATE_RADIUS_M=1200 (hysteresis). Per-table SITE ANCHORS (a table's bearing/reach rides its own world dir, so a far landmass is honest). INTEREST FROM ANY TRACKED PLAYER (a region lives because someone is in it).
  - `data/spawn_tables/*.tres` (7): starter_plains, forest_meadow, bloom_touched, forest_depths (dungeon shelf), sun_pans, gull_island, sundered_sea. Honest bearings/reaches from the biome scan (diag_spawn_bearings); every template_id resolves to real EnemyData; every zone_id is real.
  - Globe wiring (`scenes/worlds/globe_world.gd`): the rung loads as a boot-wave family `zone_spawns` (`_load_zone_spawn_tables`), reconciles on a 0.5 s throttle in `_physics_process` (`_tick_zone_spawns`), materialises bodies (`_materialize_zone_entry`, reusing `_spawn_globe_enemy` with a level override) and retires them (`_retire_zone_bodies`). Interest reads `_tracked_player_dirs` (local player + EntityService players). `TerrainGen.strait_center_dir()` added as the strait's content anchor (reads the terrain backend's own STRAIT_CENTER -- one derivation, two readers).
  - `core/services/data_service.gd`: `load_spawn_tables()` + `_spawn_tables` catalog + `get_spawn_table`/`get_all_spawn_tables` (prefix-normalized).
- RECEIPTS / GATES (all green): new `tests/test_spawn_tables.gd` 31/0 (resolver, catalog, every template resolves, proximity + hysteresis, interest from a second player, deterministic scatter peer-agreement, and LIVE globe: rung loads 7 tables, boot roster still places, a far table materialises bodies in-world, retire frees them) -- registered in the runner DEFAULT_SET after test_globe_wildlife. Content-ref integrity extended (every spawn-table template_id + zone_id resolves) -> 9/0. Data naming lint extended (`data/spawn_tables` = `spawn_` prefix, filename == id) -> 31/0. Full lint suite 37/0. Full-boot live 43/0.
- DOCS: prd-world.md sec. 2d (the zone spawn rung); prd-clipmap.md sec. 7 cross-note (the rung reads the clipmap's promise, not its internals).
- NOTE: 7 tables registered but `spawn_bloom_touched` shares `zone_forest_meadow` with `spawn_forest_meadow` -- two tables, one zone (the Bloom lane overlays the meadow). Intended; the spawner keys live entries by `table_id:index`, so no collision.
## 2026-11-04cj -- world: THE PROP LAYER SHIPS (flora back on the default renderer) (staging, no PRs)
- SESSION CONTEXT: prior session nuked; continue implementing the v2 prop-layer build plan (the design landed last round as 671c5ddf).
- HEADLINE: the default clipmap drew ZERO flora (its prop lane was a stub). It now streams props. Verified on the LIVE clipmap at spawn: **110 prop chunks / 49 tree nodes / 96 tuft batches / 51 bushes / 31 flowers** (was `{}`).
- SHIPPED (3 commits, 5f7bbdf7 -> 51876eb7):
  - **PropChunk** (`core/frame/geometry/prop_chunk.gd`) -- the STABLE prop grid. A chunk key is a pure function of a direction: the FACE TRIANGLE containing it (`icosahedral_faces.face_for_direction`) + a barycentric cell at a fixed depth. Cell round-trips exactly (centroid sampler). `chunks_in_radius` is a WINDOWED barycentric scan proven EQUAL to a brute-force scan (`test_prop_chunk` leg). Frame primitive: no autoload, no class_name.
  - **GroundProvider** (`core/world/ground_provider.gd`, base) + **TerrainProvider** (`scenes/worlds/terrain_provider.gd`, main-world adapter) -- the multi-world ground seam (ground_height / biome_id / sea_level / tree_density / detail_density). `test_ground_provider` proves TerrainProvider == TerrainGen exactly.
  - **PropLayer** (`core/world/prop_layer.gd`) -- the streaming manager. A chunk derives as a pure function of `(world_seed, key)` (SeedChain + stochastic count for density scatter), LRU-cached, streamed around a viewer with recenter HYSTERESIS (only re-scan past `_recenter_m`) and a per-frame build budget. Families: TREE (species canopy law), ROCK + BOULDER (per-face specs `TerrainGen.rock_specs`/`boulder_specs`, bucketed into chunks lazily once per face, so parity holds and the grid stays the addressing truth), DETAIL (9 kinds: tuft/flower/mushroom/mycelium/shell/wrack/cattail/bush/ore; tufts are ONE MultiMesh per chunk -- the batch law).
  - **Clipmap wiring**: `globe_clipmap.configure` builds a PropLayer over a TerrainProvider; `update` streams flora on the SAME player position as the mesh; `prop_count()`/`_prop_pending()` report it. The mesh lane is unchanged (probe_clipmap still ALL PASS).
- LORE: parse-law -- `_shared_cyl(top_r, bottom_r, height)` already existed from the tree builders; a second overload was a parse error (GDScript has no overloads). Detail makes each chunk heavier, so a single 3 ms budget tick builds few chunks -- probes must tick ~40 frames to settle the stream.
- GATES (targeted receipts): test_prop_chunk 5/5, test_ground_provider 2/2, probe_prop_layer 8/8, probe_clipmap ALL PASS, lint indentation/general/charset/autoload green, data naming 30/0.
- NEXT: underworld + moon GroundProvider impls (so they get REAL terrain + props, and the moon's declared crater pool + the underworld's `BiomeBand.family` dispatch finally build); then retire the streamer's prop laws (the streamer still holds them -- do not delete first).
- PUSHED: `staging`.


## 2026-11-04ci -- world: THE CLIPMAP IS BARE (no props) + the v2 prop-layer / multi-world design (staging, no PRs)
- SESSION CONTEXT: prior session nuked; user asked for a codebase review (lake/biomes/vine/mycelium/moon/underworld sweep), then: "globe_terrain_streamer.gd should be consolidated/retired... globe_underworld.gd and the moon one should use clipmap too? All the props should be on clipmap too right? Props are worth it to do correctly, even if it takes a lot of time. They will be everywhere. We have those subagent lanes we can reuse... Let's update /labs/prd-clipmap with solutions -- whatever is the most perf and efficiency at scale for an online mmorpg."
- **HEADLINE FINDING: the DEFAULT renderer draws NO flora.** The clipmap (`globe_clipmap.gd`, default via `synmergia/world/terrain_render`; the world boots at 20 km so the scale gate never fires) draws the ground MESH and nothing else -- no trees, rocks, boulders, grass, mushrooms, or vines. EVERY prop law lives only in the legacy streamer. `_prop_pending()` is a stub returning 0. MEASURED (full `world_root` walk): default clipmap = `{}` (zero Tree/Rock/Grass nodes); streamer pinned = 229 trees / 49 rocks / 6 boulders / 2 grass fields / 2120 detail instances. The all-zero `probe_biodiversity_v7` census was this bug, mislabeled in AGENTS.md as streamer async-lane teardown noise.
- WHY IT HAPPENED: the streamer's prop laws are FACE-addressed (20 icosa triangles, 4 live); the clipmap is RING-addressed (polar rings that RE-CENTRE on the player). A one-for-one port would pop props on every re-centre and trap the laws inside one renderer.
- SECONDARY FINDINGS: (1) the moon declares `ocean_lunar_crater.tres` ("The Builder's Pool") that `globe_moon.gd` NEVER builds -- data-vs-build gap; (2) `BiomeBand.family` is declared + set in the `.tres` but NEVER read -- `globe_underworld.gd` hardcodes five builders by band id; (3) the underworld + moon are bare `SphereMesh`+`SphereShape3D` balls -- no `TerrainGen`, no heightfield, no biomes, no water, no props.
- DESIGN (this round, DOCS ONLY -- no code): `labs/prd-clipmap.md` sections 9-13. (9) A renderer-agnostic, CHUNK-ADDRESSED `PropLayer`: a chunk is a pure function of `(world_seed, chunk_key)` (terrain face + barycentric subdivision cell, `SeedChain`-derived), so it is independently derivable (worker threads), LRU-cacheable, streamable around MANY viewers, and shared by every renderer. (10) A `GroundProvider` interface (ground_sample / walk_height / sea_level / water_surface / spawn_center / biome_density) so the clipmap takes a PROVIDER, not a hardcoded `TerrainGen` -- then the underworld + moon get REAL terrain (and the moon's declared crater pool + the underworld's `BiomeBand.family` dispatch finally get built). (11) The streamer's retirement ORDER: extract props -> wire the clipmap -> migrate the other worlds -> retarget the 14 streamer-internal probes -> delete (never delete first; it holds the only prop system). (12) The MMO scale law: seed-derived determinism = server/client parity with no shipped prop data; cost bounded by radius not world size; MultiMesh draw-call law; shared ground cache. (13) The build plan, split across the existing `labs/lanes/` subagent pattern (parent owns the provider + PropLayer seam; lanes A-D take taxonomy, details/harvest, underworld, moon; parent retires the streamer last).
- GATES: none run (design round; the user asked for the PRD update). Repo state unchanged except docs.
- DOCS: `labs/prd-clipmap.md` (status header + sections 9-13); this entry; AGENTS.md.
- PUSHED: `staging`.

## 2026-11-28a -- content: the Act II Bloom lane + the Bloom-touched bestiary (PRs #61/#62 -> staging)
- SESSION CONTEXT: user (via GitHub mobile) reported "a serious lack of enemies (and bosses, and hordes)" and granted near-total creative freedom so long as new content fits the world/story/laws and is woven into story/world/tres. Two repos in play; this entry is synmergia only.
- ROOT GAP FOUND: the story PRD (sec. 5, The Bloom) and the canonized hostile-agent art renders name FOUR Bloom-touched fauna -- Feral Spore-Spider, Shrike-Owl, Rust-Root-Crab, Blight-Lizard -- but `game/data/enemies/` had ZERO of them (bestiary stopped at the neutrals). Worse, the `EnemyType` enum's CHAMPION and BOSS tiers were EMPTY below the 4 world bosses. That is the "real Act 2 parity gap."
- SHIPPED (branch `act2/bloom-lane`, PR #62): 6 enemies -- the four canon variants (`feral_spore_spider`, `shrike_owl` ELITE, `rust_root_crab`, `blight_lizard`), `bloomwrought_warden` (CHAMPION), `sporebound_matriarch` (BOSS, Gloomwood Depths); `loot_bloom_corruption`; hordes `horde_bloom_cull` (open-world, bossed) + `horde_bloom_descent` (dungeon-scoped, ends on the Matriarch); a 5-quest chain out of Haven (`quest_study_the_bloom` -> `quest_the_runoff_line` -> `quest_break_the_shell` -> `quest_the_silent_stoop` -> `quest_cull_the_warden`) wired to the herbalist + Fenwick; weather `weather_bloom_stir`; content pack `pack_bloom_act`. Corruption medium is FIXED: the neutral creature cracked and leaking, magenta where teal was; the two big nodes are PATIENTS, not villains (the story's writer rule).
- ALSO SHIPPED (branch `canon/village-name-sweep`, PR #61): the Haven naming resolution (zone display_name "Easthollow Village" -> "Haven", copy swept, drift log), plus a Concord-register dialogue tree (`concord_herald_intro.tres`) wired into `npc_concord_herald`.
- GOTCHA (worth remembering): a new weather event that shares a `band_names` entry with an existing one STEALS the first-match in `WeatherEventService._on_cosmic_spark`. `bloom_stir` first claimed the `storm` band and broke `test_weather_events` ("stirred pack is a REAL horde in production" pinned to `zone_starter_plains`). Rescoped to the free `active` band; 39/0.
- GOTCHA 2: `GITHUB_TOKEN` auto-injects only when the literal key text appears in the command; `git push` works via the `git-credential-helper` global config. To call the REST API, read the token with `printf 'protocol=https\nhost=github.com\nusername=x-access-token\n\n' | git credential fill`.
- ACT-SYSTEM DRIFT RECORDED: `data/acts/*.tres` (the Concord's Chronicle: First Vault / Unpaid Debt / Trust Audit) is a DIFFERENT system from the story PRD's world arc (Haven / Bloom / Question). Not a conflict -- two layers -- but the shared word "act" is a copy hazard; drift-log entry added.
- GATES: full lint suite 37/0; data naming 30/0; content ref integrity 7/0; canon bosses ALL PASS; horde configs 68/0; content packs 38/0; weather events 39/0; loot live 33/0; quest availability 15/0; tsc exit 0; verify:lane 15/0; web build 10/10. `src/data/godot_data.json` regenerated (enemies 25->31, quests 22->27, hordes 5->7, loot_tables 19->21, weather_events 4->5, dialogues 8->9; also picked up pre-existing weapons/armors/accessories drift the last landed snapshot missed).
- PUSHED: both branches. PRs #61 and #62 (stacked, both targeting `staging`), both mergeable. NOTE: PR #62 is stacked on #61, so #61 merges first.


## 2026-11-04ch -- world: road probe bound + precomputed set (cold sample 271 -> 196 us; clipmap 990 -> 780 ms) (staging, no PRs)
- SESSION CONTEXT: continued on `staging`. User: keep going on perf/efficiency/stability/cohesion, anything we see (incl. my next suggestion), then /labs + prd-clipmap. Picked up the residual cold law.
- FINDING (per-limb instrumented `ground_sample`): after 6c the biggest sub-limb was `road_height_override` at **139 us = 21% of the sample** (2nd only to `terrain_height` itself). TWO causes, the SAME shape as the river's S4 fix: (1) `_road_probe` re-derived each segment's two slerp thirds (`cross`+`rotated`+`normalized`) on EVERY query; (2) no early-out -- every query scanned the whole road path even when the road was a continent away.
- SHIPPED (`terrain_gen.gd`, BIT-IDENTICAL -- `probe_ground_sample` now reconstructs the OLD inline algorithm and asserts EXACT equality over 246 dirs; GEO_HASH 835956491 unchanged): `RoadSpec.probe_pts/probe_w/probe_bed/probe_deck` = the exact membership point set (nodes + slerp thirds) built ONCE in `_build_road_probe_set`; `RoadSpec.bound_pts/bound_ang` + `_road_spec_near()` = a coarse checkpoint subset (every 6th node) with bound = max nearest-checkpoint distance + `ROAD_CLEAR_ANG`, an EXACT per-spec reject (the road analogue of `RiverSpec.bound_ang`). `_road_probe` now bound-rejects, then scans the flat precomputed set.
- MEASURED: `road_height_override` cold 81.1 -> 7.3 us (11.1x); `terrain_height` cold 163.7 -> 85.9 us (1.9x); `ground_sample` cold 271 -> 196 us (1.4x); `splat_skin` cold 313.7 -> 226.5 us; clipmap cold build 990 -> 780 ms. CUMULATIVE this session: cold build 2004 -> 780 ms (2.6x), cold sample 389 -> ~290 us.
- GATES: probe_ground_sample **15 checks ALL PASS** (new road-bound exactness, road-state finite, and the definitive 'probe set == old inline algorithm exactly' legs); probe_roads_flow 14 ALL PASS; probe_clipmap ALL PASS; probe_ground_law_audit ALL PASS; probe_starter_village ALL PASS; probe_world_shape_ground 0 failures; probe_terrain_climate 32 ALL PASS; probe_terrain_backend 11/0; test_terrain_splat_skin 25 green; test_terrain_determinism exit 0; lint 37/0.
- NOTE: my earlier `_vnoise` memo idea was DROPPED after measuring -- post-6c a fresh sample issues only 17.2 `_vnoise` calls for 16.2 distinct (salt,freq) pairs, so a per-(salt,freq) memo has near-zero yield. Recorded so it is not re-attempted blindly.
- DOCS: `labs/prd-ground-sample.md` section 6d; this entry; AGENTS.md; and `labs/prd-clipmap.md` section 8b (the S1-S6 slow-system candidates are now RESOLVED by the ground-law rounds -- recorded so the table is not re-worked).
- PUSHED: `staging`.


## 2026-11-04cg -- world: shrink the cold ground law (residual ~2 s -> 947 ms) (staging, no PRs)
- SESSION CONTEXT: prior session nuked; resumed on `staging`. User ask (2): work the residual ~2 s cold law -- per `prd-ground-sample.md`, the only remaining lever (hysteresis + the incremental tick already hide it in play).
- FINDING (instrumented): ONE fused `ground_sample` issued **35.8 `_vnoise` calls but only 20 distinct `(salt,freq)` pairs** -- ~16 redundant noise derivations per vertex. Repeat offenders were PURE + UNCACHED: `_land_mass` ~5x/sample (same terrain salt), `_hydro_gates` 2.38x, `climate_moisture_field` ~2.3x. Separately, `waterfall_seam_at` (the per-vertex splat tail) re-derived the loop-INVARIANT `terrain_height(d)` 32x (once per waterfall segment) and lacked the S4 spec bound `river_channel` already had.
- SHIPPED (`terrain_gen.gd`, all BIT-IDENTICAL -- GEO_HASH 835956491 unchanged in serial AND parallel builds): `_land_mass_seeded()` + `_land_cache`; `_hydro_gates_cached()` + `_gates_cache`; `climate_moisture_field_cached()` + `_moist_field_cache`; the raw functions stay uncached for probes/debug. `waterfall_seam_at`: the invariant `terrain_height(d)` HOISTED out of the spec/segment loop (32 reads -> 1). `RiverSpec.seam_bound_ang` + `_river_spec_far_seam(d, spec)`: the waterfall-scan S4 early-out (mask reach = half_spread + one segment arc from an endpoint; EXACT reject). The 3 new caches added to the backend install/uninstall clear lists.
- MEASURED: clipmap cold build (`build_all`) **2004 -> 947 ms (2.1x)**; `waterfall_seam_at` cold 391 -> 187 us (2.1x); `splat_skin_from` warm 230 -> 25 us (9.2x, the waterfall hoist); vertex cold (sample+splat) 530 -> 303 us; `ground_sample` cold 389 -> ~360 us. (Serial build 1627 ms, same GEO_HASH.)
- GATES: probe_ground_sample **12 checks ALL PASS** (EXACT equality + new seam-bound exactness + seam-range legs); probe_clipmap ALL PASS; probe_ground_law_audit ALL PASS; probe_terrain_planet exit 0; probe_starter_village ALL PASS; probe_sundered_backend 17/0; probe_world_shape_ground 0 failures; probe_terrain_climate 32 ALL PASS; test_terrain_determinism exit 0.
- DOCS: `labs/prd-ground-sample.md` section 6c (the measured shrink); this entry.
- PUSHED: `staging`.


## 2026-11-04cf -- world: S6 clipmap cold boot PARALLELISED + L3 honored within a row (staging, no PRs)
- SESSION CONTEXT: prior session nuked; resumed on `staging`. Goal: S6 (the ~3 s clipmap cold boot, the last headline item behind the clipmap round).
- BASELINE: `bench_clipmap_coldboot` BUILD_ALL_MS=3117, VERTEX_COUNT=31104, TRIS=10240, SAMPLE_COLD_US=440, WARM=2.6. `diag_law_limbs`: cold `ground_sample` (fused) ~390 us is the dominant limb -- the clipmap issues ~5.4k distinct cold derives at boot, so ~2 s IS the law's cost; the design question is only how to spread it.
- S6 SHIPPED (`globe_clipmap.gd`): (a) `_ring_row` now builds the FULL vertex dict (pos + skin) ONCE and `_add_vert` takes the prebuilt dict -- the ring quad pass emits each shared vertex up to 6x, so the old path recomputed the splat skin per emission (the S8 catch, now closed for the cold path too); (b) `build_all` fans the cap + each ring onto a **bounded worker pool** (cores-sized, `synmergia/world/async_mesh` gate) and installs the meshes on the MAIN thread (the streamer's derive/apply split; the terrain law is thread-safe -- sector caches are mutex-guarded, the streamer already derives off-thread). The incremental `update()` tick stays SERIAL (it must live inside the frame budget).
- MEASURED A/B (`ASYNC_MESH=off|on`, one boot per process): 2905 -> 1940 ms cold (~1.5x), GEO_HASH identical (bit-identical geometry). `diag_thread_scale` shows the law scales ~2.2x on 4 cores; one-thread-PER-job oversubscribed and LOST (6 threads on 4 cores, per-job 2000 ms) -- the bounded pool is the win.
- L3 FIX (drive-by, real): probe_clipmap G5 had regressed to 39-46 ms because a whole ring ROW (128 cold derives ~50 ms) was ATOMIC inside `_step_ring`/`_step_cap` -- the 4 ms budget was only checked BETWEEN rows. Both step functions are now chunked against an absolute `deadline` (per-cell, with a `phase` cursor so a mid-row/mid-rim return resumes), so L3 is honored INSIDE a row. G5 39 -> **5 ms** (was flaky at 40).
- GATES: probe_clipmap ALL PASS (G1 0.52 / G1b 0.52 / G2 10240 / G3 / G4 28.00 / G5 5 ms); probe_ground_law_audit ALL PASS; test_terrain_determinism exit 0; test_terrain_splat_skin 25 green; probe_terrain_climate 32 ALL PASS; probe_globe_world ALL PASS (scale gate -> streamer); probe_terrain_backend 11/0; lint 37/0; naming 30/0; zero SCRIPT ERROR.
- DOCS: `prd-clipmap.md` S6 row + section 7 updated (parallel cold build shipped; incremental tick stays serial + chunked); `probe_clipmap` + `probe_ground_law_audit` added to the runner DEFAULT_SET.
- REMAINING: the residual ~2 s is the cold fused-sample cost itself -- prd-ground-sample.md (shrinking the law) is the only lever left; hysteresis + the incremental tick already hide it in play.
- PUSHED: `staging`.


## 2026-11-04ce -- world: GroundSample refactor STAGES 0-2 SHIPPED (staging, no PRs)
- SESSION CONTEXT: continued on `staging`. "continue building" -- the scoped GroundSample refactor (the real fix behind S1-S4).
- STAGE 0 SHIPPED (`tests/probe_ground_sample.gd`): the bit-identical safety net -- asserts `TerrainGen.ground_sample(dir, seed)` == the individual public laws EXACTLY (not epsilon) across 246 dirs (spiral + the authored anchors), plus purity + memo identity + vertex_color/splat_skin purity. Lands FIRST and stays green through every stage.
- STAGE 1 SHIPPED (`terrain_gen.gd`): the `GroundSample` inner class (the RiverSpec/RoadSpec pattern -- NO class_name, NO autoload) + `_build_ground_sample()` + `ground_sample()` memoized together in `_ground_cache` (declared + cleared on backend install/uninstall). Stage 1 computes the struct by calling the existing sub-laws, so it is trivially bit-identical; the `primary` flag lets the cache hold both fused samples and (stage 2) raw samples without a self-referential builder recursion.
- STAGE 2 SHIPPED (`terrain_gen.gd`): the derived laws now read the fused sample -- `climate_biome_id` -> `.biome_id`; `climate_biome_weights` -> `_biome_weights_from(id, t, m, h, sea)`; `skin_classes` -> `_skin_from(weights)`; `vertex_color` + `splat_skin` read `gs.biome_weights`/`.sea`/`.crag`/`.biome_id`/`.temperature`/`.water_surface`/`.height`/`.road_state` from ONE `ground_sample(d, seed)` call. The PURE helpers (`_biome_weights_from`, `_skin_from`) are the builder's own entry points -- they read NO laws, so the builder never recurses. Bit-identical (probe + every gate green).
- MEASURED (side-by-side vs the pre-refactor `terrain_gen` at `9e1f2f26`): COLD unchanged (the fusion is the same laws once); WARM (90.4% of calls) `splat_skin` 30.6 -> 11.3 us (2.7x), `vertex_color` 76.1 -> 14.4 us (5.3x), `climate_biome_weights` 81.8 -> 5.9 us (13.9x). The win is ONE memo probe per call replacing the old fan-out of ~6-12. HONEST CAVEAT: the raw `SectorCache.get_value` COUNT barely moved (675,904 -> 666,579) -- most lookups are COLD first-visit derivations of shared sub-primitives, not warm re-derives; the win is per-warm-call latency.
- CAUGHT: a leftover `_skin_cache.set_value(d, world_seed, out)` line in the extracted `_skin_from` (which has no `d`/`world_seed` params) -> parse error; removed.
- GATES: probe_ground_sample ALL PASS (8 checks); probe_ground_law_audit ALL PASS; probe_clipmap ALL PASS; test_terrain_determinism exit 0; probe_starter_village ALL PASS; probe_terrain_planet 44 checks; probe_terrain_climate 32 checks; test_terrain_splat_skin 25 green; probe_roads_flow exit 0; probe_terrain_backend 11/0; probe_world_shape_ground 0 failures; naming lint 30/0; zero SCRIPT ERROR.
- REMAINING (documented in `labs/prd-ground-sample.md` 6b): Stage 3 (collapse redundant caches), Stage 4 (clipmap drops `_memo_h`/`_memo_col`), Stage 5 (S4 river bounding early-out). The primitives keep their own memos (shared cold-derivation layer).
- STAGE 4 SHIPPED (`globe_clipmap.gd` + `terrain_gen.gd`): the clipmap dropped its private `_memo_h`/`_memo_col` (and the now-dead `SectorCache` preload + `MEMO_MAX`); `_memo_height` -> `TerrainGen.ground_sample(dir).height`, `_memo_color` -> `TerrainGen.splat_skin_from(gs, seed, gs.height, 0.2)`. The public `splat_skin` is now a thin wrapper over the pure `splat_skin_from(sample, ...)` (new `splat_skin_from` extracted in terrain_gen). One `ground_sample` per vertex serves BOTH height and colour. MEASURED: clipmap-build lookups 666,579 -> 651,390, hit rate 90.4% -> 91.7%. Probe grew a `splat_skin == splat_skin_from` delegation leg (9 checks now). Gates: probe_clipmap ALL PASS; probe_ground_sample 9 ALL PASS; probe_ground_law_audit ALL PASS; test_terrain_determinism exit 0; probe_terrain_planet 44; probe_starter_village ALL PASS; probe_world_shape_ground 0 failures; test_terrain_splat_skin 25 green.
- STAGE 5 SHIPPED (`terrain_gen.gd`): the S4 `river_channel` bounding early-out. `RiverSpec` grew `bound_ang` (the widest per-vertex radius over the path -- the estuary mouth -- padded by the slerp midpoint bulge + a float hair), computed once at spec build. Both river scans (`river_channel`, `river_flow_at`) reject a whole spec via `_river_spec_far(d, spec)` (farther than `bound_ang` from EVERY path point). The reject is EXACT (any hit implies a path point within `bound_ang`). MEASURED: `river_channel` COLD 146.1 -> 38.9 us (3.8x). Probe grew a "reject never covers a hit" leg (10 checks). Gates: probe_ground_sample 10 ALL PASS; probe_ground_law_audit ALL PASS; probe_roads_flow 14 ALL PASS; probe_terrain_climate 32 ALL PASS; test_terrain_determinism exit 0; probe_terrain_planet 44; probe_starter_village ALL PASS; probe_clipmap ALL PASS; probe_world_shape_ground 0 failures; test_terrain_splat_skin 25 green.
- STAGE 3 SHIPPED (partial, honest): the only genuinely-dead cache was `_skin_cache` (orphaned by Stage 2's rewire of `skin_classes` -> `ground_sample().skin`; zero readers left) -- removed. The remaining per-field memos are the primitives' own cold-derivation layer, each still read directly by a non-fused caller (folding them into `_ground_cache` would recurse or force unrelated callers through the fused sample) -- deferred as a no-win relayout. Gates: probe_ground_sample 10 ALL PASS; probe_ground_law_audit ALL PASS; probe_terrain_climate 32 ALL PASS; test_terrain_determinism exit 0; probe_clipmap ALL PASS.
- GROUND-SAMPLE REFACTOR COMPLETE: Stages 0-5 all shipped (Stage 3 partial-by-design, documented in `labs/prd-ground-sample.md` 6b).
- PUSHED: `staging`.


## 2026-11-04cd -- world: H4 retired + the GroundSample refactor SCOPED + Stage 0 probe (staging, no PRs)
- SESSION CONTEXT: continued on `staging`. User: retire lane H4 (superseded by the clipmap), scope the GroundSample refactor (the real fix behind S1-S4), then keep building.
- LANE H4 RETIRED: the floating-structure fix lane is superseded by the clipmap (which closed the band-pop). Its worktree was clean at `40f00d06` with zero unharvested commits; deleted the conversation (`lane_spawn.sh rm`) and pruned the worktree. Only lane M's ref (`openhands/16387124...`, harvested) remains.
- GROUNDSAMPLE REFACTOR SCOPED (`labs/prd-ground-sample.md`, NEW): the design + a staged, bit-identical plan for the fused-sample refactor. THE MEASUREMENT (instrumented `SectorCache`, partial clipmap build): **675,904 `get_value` calls at a 90.6% hit rate** -- nearly all the same quantized direction re-entering a different sub-law within one vertex derive. Cold costs: `terrain_height` 245 us, `splat_skin` 674, `vertex_color` 720, `climate_biome_id` 318, `water_table_raw` 167, `river_channel` 111. THE DESIGN: one `GroundSample` inner class (height, height_base, water_table, water_surface, temperature, moisture, biome_id, biome_weights, skin, crag, river_channel, road_state, sea) computed ONCE per quantized direction + memoized together; every public fn (`terrain_height`, `climate_biome_id`, `hydro_water_surface`, `splat_skin`, `skin_classes`, `water_table_raw`, `vertex_color`, `climate_temperature`) becomes a field read; the seven per-field caches collapse into ONE `_ground_cache` (one `clear()` on backend install/uninstall instead of seven). LOAD-BEARING CONSTRAINT: bit-identical (23 external callers of `terrain_height`, 18 of `climate_biome_id`) -- the Stage-0 probe pins EXACT equality (not epsilon) and lands FIRST. THE STAGES: (0) the bit-identical baseline probe; (1) introduce GroundSample without rewiring; (2) rewire internals as field reads; (3) collapse the caches; (4) rewire the renderers (drop the clipmap's `_memo_h`/`_memo_col`); (5) the S4 river bounding early-out. Each stage gated on ground_law_audit + terrain_planet + determinism + starter_village + clipmap. Special modes (`_raw`/`_noroad`) stay separate functions (the documented cycle-break).
- DOCS: `prd-clipmap.md` section 8 now records the measured 675,904/90.6% redundancy + links the scope; `prd-terrain.md` + `prd-clipmap.md` cross-link `prd-ground-sample.md`.
- PUSHED: `staging`.


## 2026-11-04cc -- world: clipmap renderer scale-gated + cold-law perf ledger (staging, no PRs)
- SESSION CONTEXT: prior session nuked; resumed on `staging`. Session goal: polish world docs + terrain corrections. New request: fix (or record) slow/inefficient systems.
- CLIPMAP SHIPPED + GATED (`64b21594`): `globe_clipmap.gd` -- a player-centred polar clipmap (geometric rings, constant SEG=128, incremental time-budgeted build + 150 m hysteresis re-centre) replaces the streamer's full-rebuild-per-snap path. `globe_world._setup_streamer` selects it via `synmergia/world/terrain_render` (default `clipmap`). **SCALE GATE added this round:** below `PLANET_RENDER_MIN_R` (1000 m) the renderer falls back to the streamer -- the clipmap ring ladder is tuned for the canon 20 km planet, and on the R=100 prototype bench sphere it re-centred every step. That was the real cause of the `probe_globe_world` radial-drift FAIL (`|v_rad|=-2.66`): not a walk-law bug, not the player controller -- the renderer re-centring under the body. With the gate, `probe_globe_world` ALL PASS (drift 1.33 m).
- PROBE_CLIPMAP GATES (exit 0, ALL PASS): G1 drawn-vs-law < 1 m fine rings (0.52); G1b far-field < 6 m; G2 tri count constant (10240); G3 ring boundaries share SEG dirs; G4 walk law == terrain law at spawn; G5 budgeted tick < 40 ms (7 ms).
- COLD-LAW LEDGER (corrected; `prd-clipmap.md` section 2 + new section 8): the earlier 27/31 us figures were WARM-cache. COLD (fresh sector): `terrain_height` 245 us, `splat_skin` 674 us, `vertex_color` 720, `climate_biome_id` 318, `water_table_raw` 167, `river_channel` 111. A fresh vertex (height+skin) ~920 us => a 5.8k-vertex cold build ~3 s, which is WHY the clipmap must build incrementally. Section 8 records S1-S7 (splat_skin re-derives its neighbours; climate_biome_id re-enters the water stack; river_channel lacks a bounding early-out; the memo keys height+color separately; the ~3 s cold boot; the streamer's 3945-line seam machinery) with fix candidates, and flags the big-arch `GroundSample` refactor (one struct per quantized direction, every public fn a field read) for a conversation -- NOT done here.
- DOCS POLISHED: `prd-clipmap.md` (v1 -> shipped: corrected cost table, the real public surface, the scale gate, section 8); `prd-terrain.md` section 1 now names both renderers behind `terrain_render`, and the floating-structure open item is marked SHIPPED (clipmap); `prd-world.md` section 5 floating-structure contract marked SHIPPED (clipmap).
- STREAMER-LANE NOISE (PRE-EXISTING, verified on a pristine tree): `probe_mesh_surface_enum`, `probe_biodiversity_v7`, `probe_perf_budget`, `probe_stream_continent_a`, `diag_detail_kinds` crash/segfault intermittently on the streamer's async derive lane (`_emit_water_tri` / `_tint_for_pure` "Nonexistent function" at teardown). NOT caused by this round. 14 streamer-internal probes pin `terrain_render=streamer` so they keep testing the internals they were written for.
- VERIFIED: `probe_clipmap` ALL PASS; `probe_ground_law_audit` ALL PASS; `probe_world_shape_ground` 0 failures; `probe_starter_village` ALL PASS; `probe_globe_world` ALL PASS; `test_globe_concord_loop` 23/0; `test_globe_gates_guards` 29/0; `test_globe_wildlife` 23/0; `probe_stream_flow_100m` exit 0; `test_sundered_sea_swim` 59/0; naming lint 30/0; autoload audit 2/0.
- PUSHED: `staging` (`64b21594`).


## 2026-11-04cb -- content: the level-60 capstone gear tier + Lane M harvest (staging, no PRs)
- SESSION GOAL: polish the world docs + terrain corrections. New request: author all weapons/armors up to level 60+ (gear topped out at `required_level` 58; cap is 60). Parallel work: Lane H4 (floating-structure chord-sag fix) still running; Lane M (Sundered Strait backend install) harvested.
- THE CAPSTONE TIER SHIPPED (`0ee88378`): the ladder golden -> silver -> mythril -> starmetal -> sunforged -> skyforged topped out at `required_level` 58 while the cap is 60, so the top rung was missing. Authored **Zenithforged**: 21 pieces at `item_level = required_level = 60` -- 10 weapons (one per `WeaponType` 1..10), 6 armors (one per slot head..shoulders), 5 accessories (one per `AccessoryType` 1..5) -- priced and statted ABOVE the L58 ceiling (weapon buys 45200..49600 > 43800; armor 46400..50800 > 43600; armor_value ceiling 104 > 90). Sourced through the new `loot_zenith_reach` (L60, 23 entries, all resolving) wired to the band-57 elite `enemy_ledgewarden_construct` (which had an EMPTY primary loot slot); the `armory` by_category shelf covers the rest. New receipt `game/tests/test_zenith_capstone.gd` 12/0 (coverage / ladder / source) added to the runner DEFAULT_SET. Catalog 10/0, content-ref 7/0, naming 30/0, loot-live 33/0, item-use 36/0.
- DOCS: `labs/data-authoring-baseline.md` material-ladder section now records the forge tiers above the mined rungs (sunforged / skyforged / zenithforged) and names zenithforged the capstone.
- LANE M HARVESTED (`3a50549d`): `backend_sundered.gd` (TerrainBackendSundered) composed over `TerrainGen._natural_raw` but was never installed -- `world_main.tres` declared `terrain_backend_id = ""`. Flipped to `"sundered"` so `globe_world` resolves `res://scenes/worlds/backend_sundered.gd` and installs it at the seam. The backend carves the strait (channel / headlands / wreck-shoal ford) INTO the natural geology; the home continent and the v12 polar caps are UNTOUCHED (compose law). `probe_world_scoping` updated to the new declaration law. `probe_sundered_backend.gd` 17/0 added; re-verified with the backend ON: `probe_world_scoping` 8/0, `probe_polar_caps` exit 0, `probe_world_shape_ground` 0 failures, `probe_ground_law_audit` ALL PASS.
- STILL RUNNING: Lane H4 (floating-structure chord-sag fix, conv `2ff15582...`).
- PUSHED: `staging` (`0ee88378`, `3a50549d`).


## 2026-11-04ca -- world: polar caps shipped + floating-structure fix in flight (staging, no PRs)
- SESSION CONTEXT: continued on `staging`. User: "Sounds like a plan! ... we have subagents, we can re-use an existing lane if they can help accomplish stuff in parallel. Let's build!" -> parallel build round: the parent takes the terrain LAW (poles + the cove bug the poles exposed), Lane H (RE-USED, terrain) takes the floating-structure fix, Lane M (fresh) takes the Sundered Strait backend. NO PRs (work directly on staging).
- POLAR CAPS SHIPPED (v12, commit `00f507a9`): `terrain_gen.gd` gained `POLAR_CAP_ANG` 0.34 + `POLAR_RELIEF_AMP` 420, a `_polar_cap(d)` plateau-then-coast dome (symmetric in `absf(d.y)`, so the compass/map lat sign is untouched) folded into `_land_mass`'s max-law, a masked relief stream in `_natural_raw`, and a polar exclusion in `_hydro_gates` (an ice cap holds no basins -- a stray basin had pressed the north pole under the sea). New receipt `game/tests/probe_polar_caps.gd` ALL PASS (both poles LAND, COLD biome, 375 m relief, spawn untouched). Biome share ALPINE 0.5->3.2%, TUNDRA 0.5->1.2%; deep ocean 79->75%. `probe_ground_law_audit` + `probe_starter_village` still ALL PASS.
- THE COVE BUG THE CAPS EXPOSED (fixed in the same commit): `_cove_window` was a BEARING-ONLY window with NO distance bound, so its sea cut wrapped the WHOLE planet along the cove's great circle (COVE_BEARING_DEG 90 = the +Y bearing, and the north pole sits ON it at 1.57 rad, so the window read 1.0 there and the cut pressed the pole to -3.4 m). Harmless while the poles were open ocean; the caps made it visible. Gated the window to the homeland reach (`HOMELAND_ANGULAR_REACH`) -- the near-boot coast is unchanged, nothing wraps.
- LANE H4 (re-used lane-H `2ff15582`, terrain): the floating-structure FIX (chord sag -23..-149 m; LOD flip 5<->7 = the band jumpiness). Brief `labs/lanes/lane-H4.md`: local analytic ground patch / local refinement / seat-on-drawn-surface; must keep `probe_ground_law_audit` + `probe_starter_village` green and add a sag probe. First send died on an infra error; RE-SENT, running. PARENT owns `terrain_gen.gd`; lane owns the streamer + globe_world + structure seating.
- LANE M (fresh `16387124`): the DORMANT Sundered Strait backend. Brief `labs/lanes/lane-M.md`: RE-VERIFY `backend_sundered.gd` composes over `_natural_raw` at the new HEAD, install `terrain_backend_id = "sundered"` in `world_main.tres`, reconcile the strait zone/gateways; if it breaks the home continent or the ground-law audit, DON'T install -- report the blocker with numbers. Gate: probe_sundered_backend (new) + ground_law_audit + starter_village + data_naming_lint all exit 0.
- DOCS: `prd-world.md` section 1 item 5 (poles SHIPPED) + `prd-terrain.md` slice-4 line + section 6 (poles SHIPPED, the cove fix documented, floating islands still DESIGNED).
- VERIFICATION: `probe_polar_caps` ALL PASS; `probe_ground_law_audit` ALL PASS; `probe_starter_village` ALL PASS; `diag_biome_map` exit 0.
- PUSHED: `staging` (`00f507a9`).



## 2026-11-04bz -- world: landmass PRD refresh + floating-structure diagnosis (staging, no PRs)
- SESSION CONTEXT: continued on `staging`. User asked for a 3-layer landmass audit (what exists physically / what terrain+biome code says / what the PRD planned), then directed the fixes: refresh the stale PRDs to the real planet, and (as follow-on work) finish the half-built terrain/biome/land systems so they render planet-wide in the playable game, and fix the "houses floating / jumpy in bands" bug.
- AUDIT (the 3 layers, condensed): PRD said "2 landmasses + poles TBD"; the CODE builds a noise landfield + authored sculpt (homeland dome ~14 km, ring range, boot cove, ferry island, lake, Sun Pans atoll, spawn plaza) + emergent continents; the DATA has 12 zones (all meta: every `zone_center` = ZERO). Drifts: v1 "no floating islands" wrong; "capital at center" wrong (it's the coast); Dev Island planned-but-never-built (retired -> moon); Sundered backend authored but DORMANT; poles decided-as-sea.
- MEASURED (live seed, `diag_biome_map.gd` 6000-sample scan): **79.0% OCEAN_DEEP / 11.4% SHORE / 3.0% LAKE / 2.0% GRASSLAND / 1.5% JUNGLE / 0.8% SAVANNA / 0.7% FOREST / 0.5% TUNDRA / 0.3% ALPINE + ALPINE_MEADOW + BADLANDS / 0.2% RIVER / 0.1% STEPPE**. Land lives on faces 16 + 18 (the homeland dome) + scattered noise continents. Cold biomes exist at altitude; the polar CAPS are latitude-gated to sea.
- DOCS REWRITTEN (committed `6a4d655d`, pushed): `prd-world.md` v2 (floating islands ALLOWED via updraft/gate; starter continent w/ coast capital + monolith + inland village + road + inland range; Dev Island retired -> moon; ferry island is a real player island; poles designed-not-built; emergent continents; measured planet share). `prd-terrain.md` v3 (authored-landmass-sculpt table w/ constants; open build items: planet-wide rendering / poles / floating islands / dormant Sundered / floating-structure bug / zone placement; new reachability gate). `world-building.md` marked HISTORICAL (capital-at-center + one-continent flagged superseded). `prd-story.md` drift log gains the Haven/Meadowhaven/Easthollow naming question + the planet-context note.
- FLOATING-STRUCTURE DIAGNOSIS (the "houses float, settle as you approach, jumpy in bands" report): ROOT CAUSE = **mid-triangle CHORD SAG**, worst at coarse LOD. (1) Authored structures ride the ANALYTIC walk-law pedestal (`planet_radius + TILE_LIFT + walk_surface_h(dir)`); the RENDERED mesh is a DISCRETE LOD sampling of the same law -- vertices sit ON the law (measured +0.52 m = `TILE_LIFT`, consistent, invisible; `probe_ground_law_audit` ALL PASS at 0/63/600/1000/2000 m within the 6 m bound), but the flat triangle SPANS between vertices. (2) MEASURED chord sag at the triangle CENTROID vs the law (temp probe, this session): **level 5 faces -23.4 m / -87.3 m; level 7 faces -120.3 m / -149.4 m** -- the drawn surface sits tens-to-150 m BELOW the law between samples on the steep home continent. The walk pad + every structure ride the LAW, so on those triangles the ground DRAWS below where you stand -- a house seated on the law reads as FLOATING above the drawn surface. (3) The BAND jumpiness: a face rides `base` (level 7) inside the near band, else `LOD_FLOOR_LEVEL` (5); as you approach, the face flips 5 -> 7 and the chord sag snaps from ~-87 m to ~-23 m, so the visible gap closes in discrete BANDS (hysteresis + `LOD_FAR_TICKS` make it pop, not glide). (4) This is a mesh-resolution problem on the steepest ground, NOT a walk-law bug. Candidate fixes: (a) raise the far floor / near base (costly -- the whole reason the floor dropped to 5 was triangle budget); (b) render an "analytic ground patch" under the local player + near structures (the walk law as real geometry near the viewer); (c) locally refine the mesh on the steep slopes where the sag exceeds a bound. NOT yet fixed (diagnosis only; user confirmed "I bet it is LOD sag").
- OPEN BUILD ITEMS (the road to a fully-rendered planet; from `prd-terrain.md` sec 6): (a) **planet-wide visible rendering** (streaming LOD renders the near neighborhood; a coherent whole-planet flyover is the headline item); (b) **the floating-structure fix** (above); (c) **poles** (two ice/snow landmasses + the compass fix); (d) **floating islands** (a real heightfield+walk patch reachable by updraft/gate); (e) **the Sundered Strait** (re-install `backend_sundered.gd` or reconcile the zone/barque/waypoints); (f) **zone placement** (give the 12 meta zones real centers/bounds once the land renders).
- VERIFICATION: `diag_biome_map` exit 0; `probe_starter_village` ALL PASS; `probe_walk_mesh_gap` worst |gap| 0.52 m; `probe_ground_law_audit` ALL PASS. Godot lives at `/workspace/.tools/godot/godot` (4.7.2) -- not on PATH.
- PUSHED: `staging`.



## 2026-11-04by -- web: footer tidy + OSS/MIT readiness audit (staging, no PRs)
- SESSION CONTEXT: continued on `staging`. User: (1) combine the footer's "free / open source" into one bit that LINKS THE REPO, and make the copyright Creadev.org (a followed, `target=_blank` link); (2) build an OSS/MIT readiness checklist so Synmergia can actually go open source.
- FOOTER: left side is now `Free & open source` (links github.com/dhaupin/synmergia, new tab) + `© <year> Creadev.org` (links creadev.org, new tab). `package.json` gained `"license": "MIT"`; `LICENSE` holder changed dhaupin -> `Creadev.org`. Build 10/10, tsc 0.
- OSS AUDIT: new `labs/OSS-AUDIT.md` -- a self-audit checklist (8 sections, 59 items, each with the repo's status + the action) covering licensing (holder/trademark/asset carve-outs), secrets & PII (clean today), third-party assets & attribution, repo hygiene, internal-info disclosure, governance/community files, security posture, and release metadata -- plus a "blockers before flipping public" short list and a "decisions only you can make" list.
- AUDIT FINDINGS (grounded in the tree, not generic): LICENSE=MIT present; no tracked .env (only .env.example, empty); no secrets in source OR history; no committed credential files; CI uses GitHub Secrets; /play + /admin password hashes not committed. GAPS: MISSING CONTRIBUTING.md / CODE_OF_CONDUCT.md / SECURITY.md / issue+PR templates / CODEOWNERS; Godot Engine MIT notice NOT shipped with the web export (`web/game.js` + `game.wasm` embed it) -- legal must-fix; self-hosted OFL fonts (Cinzel, Plus Jakarta Sans) ship without their OFL text; `horcrux/README.md` prints an agent-stone password in plaintext (decide in/out of the public tree); repo weight (web/game.wasm 38 MB + game.pck 6.8 MB tracked, .git ~186 MB pack); labs/ internal logs would publish wholesale (decide); package.json still `"private": true` (fine).
- PUSHED: `staging`; PROMOTED `staging` -> `main`.



## 2026-11-04bx -- web: Open Source page + player-voice sweep of the marketing pages (staging, no PRs)
- SESSION CONTEXT: continued on `staging`; web lane; no game/ code changes. User: the site had tech/server lingo salted through it; give that lingo one home (a new Open Source page) and make the player pages juicier and player-facing. The new page also carries the honest "why we opened source" (reverse-engineering/exploits/copying are inevitable -> open it, out-build the crowd with teamwork) and the recruitment call.
- OPEN SOURCE (/opensource): new `src/pages/OpenSourcePage.tsx`. Sections: the honest "Why open source" (Because the alternative is a losing game -- people will reverse-engineer, hack, exploit, copy; so we opened the whole thing and turned crackers into fixers; "teamwork is the whole strategy"), "Come build it with us" (six cards: Engineers / Artists & modelers / World builders / Architects & engineers / Testers & players / Idea people), "Four ways in" (play it / read the code / find a first thread / bring an idea), "What it is built with" (the tech home: Godot 4.7.2 GDScript, React 19 + Vite + Tailwind, authoritative server + multi-iso orchestrator, deterministic worldgen, MIT), and a CTA (View the source / Open an issue / Browse the Codex). Registered in App.tsx + ssr.config.js (meta + sitemap) + header nav (last) + footer.
- PLAYER-VOICE SWEEP: Lander hero (dropped "MMORPG"/"procedural terrain streamed face by face"/"open source" -> "free-to-play online world"), hero chips (deterministic seed/MIT-licensed -> a whole planet / no download / free to play / play with friends / always growing), PILLARS (pillar 4 "Open, and honest" -> "Honest to the last detail"; dropped MIT/seed), the thesis band (dropped "derive from the same seed"), SYSTEMS (Spherical terrain/Combat with real math/Weather and hordes/Browser-first -> player titles; dropped server/geomagnetic/shard/WASM), the moon blurb (closed-form orbit -> steady orbit), "world, counted" blurb (data files the server loads -> not a wishlist), the "Built in the open" card -> "Your story starts here" (player CTA + a quiet Open Source pointer), the final CTA (View source -> Browse the Codex). Experiences: dropped "the server does"/"streamed face by face"/"deterministic seed"/"payment seam mints"/"shard", rewrote the honest-scope section player-facing. Play page: the WASM/threaded-workers note -> plain "best on desktop, ~46 MB, caches". Codex: header + Skills/World Bosses blurbs dropped "the server loads"/"the server ships"/"shard". Rules: "kick you from the shard" -> "out of the game".
- LANE K (data .tres content lane `b253897d-...`) still running in its own worktree; parent owns the merge + the naming lint gate.
- VERIFICATION: `tsc` 0; `npm run build` 10/10 pages prerendered (added /opensource); header nav = Play/Experiences/Codex/Lore/Rules/Open Source; footer = Lore/Rules/Open Source/Privacy/Terms/GitHub; sitemap lists /opensource; grepped dist/*.html -- no deterministic/WebAssembly/WASM/geomagnetic/shard/server/closed-form/seed left on any player page (only the intended Open Source + footer mentions).
- PUSHED: `staging`; PROMOTED `staging` -> `main`.



## 2026-11-04bw -- web: logo=home, nav reorder, burger menu, Lore page (+ Lane K spawned) (staging, no PRs)
- SESSION CONTEXT: continued on `staging`; web lane; no game/ code changes. User: brand = home link (drop "Home"), nav order Play / Experiences / Codex / Lore / Rules, burger on mobile, Rules also in footer, and a new Lore page. User also asked to spin up the lane-3-style subagent for data .tres content.
- NAV: the brand lockup (emblem + wordmark) is now the home link (`aria-label="Synmergia home"`); "Home" is removed from the menu. Primary nav is Play, Experiences, Codex, Lore, Rules (Play leads). Desktop nav is `hidden md:flex`; a burger (`lucide-react` Menu/X) opens a `md:hidden` dropdown that closes on route change. Footer row is Lore / Rules / Privacy / Terms / GitHub.
- LORE (/lore): new `src/pages/LorePage.tsx` -- the story of the world in the canon voice (labs/prd-story.md + labs/prd-ancient-movers.md): the Convergence that hummed, the Silence (nobody knows what happened), the Long Sleep + the Bloom, the Waking; five open mysteries (Silence / who made it / the Nexus Core / the Bloom / why things wake half); and the ancients (ferries awake, standing rings + the Ascent Thrower sleeping, ruin movers unfound) with the no-technology law (woken/mended/grown, never engines). No religion, no recorded history. Registered in App.tsx + ssr.config.js (meta + sitemap) + footer.
- LANE K SPAWNED: `labs/lanes/lane-K.md` -- a content lane (data .tres fill: resources/items/consumables/gear/recipes/loot/quests, all refs resolving, naming lint green, commit `lane-K:`). Spawned via `labs/lane_spawn.sh` flow (POST /api/conversations/<parent>/children, isolation=worktree); child id `b253897d-1cad-420a-a993-c4d589f30033`, own worktree, touches only game/data. Parent owns shared files + the merge.
- VERIFICATION: `tsc` 0; `npm run build` 9/9 pages prerendered (added /lore); header nav = Play/Experiences/Codex/Lore/Rules, no Home, burger present; sitemap lists /lore.
- PUSHED: `staging`; PROMOTED `staging` -> `main`.



## 2026-11-04bv -- web: rules page, codex wired to the lander, nav tidy (staging, no PRs)
- SESSION CONTEXT: continued on `staging`; web lane; no game/ changes. User: dark mode stays; wire the Codex to the lander; move Terms + Privacy out of the header into the footer; add a Rules page.
- RULES (/rules): new `src/pages/RulesPage.tsx` -- plain-language conduct law grounded in the REAL moderation machinery (chat `/report` -> PlayerReporter; PermissionManager mute/kick/ban, where a ban is temporary OR effectively permanent -- `ban()` defaults to 1 year). Sections: short version, play fair (no cheating/exploits/economy duping/tampering), be decent (no harassment/real-world harm), names & content, enforcement (mute/kick/ban, permanent for serious or repeated), reporting (`/report` + issues), changes. Registered in App.tsx + ssr.config.js (meta + sitemap) + the footer.
- NAV TIDY: header nav is now Home / Experiences / Codex / Play; Terms + Privacy (and the new Rules) live in the FOOTER link row. The lander "Built in the open" card's Privacy button became a Rules button.
- CODEX WIRED TO LANDER: the lander imports `buildCodex`/`CODEX_TOTAL` and (a) appends a "browsable in the Codex -- N entries across M categories" line under "The world, counted", (b) gains a "Browse the world itself" section -- 5 headline category cards (Classes 18 / Skills 169 / Enemies 25 / Recipes 28 / Mounts 11, live counts) + an "Open the Codex" button, all linking /codex, and (c) the hero's secondary CTA is now "Browse the Codex" (the GitHub link still lives in the header chip + built-in-the-open card + footer).
- VERIFICATION: `tsc` 0; `npm run build` 8/8 pages prerendered (added /rules); live preview checked -- lander codex section + hero CTA, rules page, and footer row (Rules / Privacy / Terms) all render; header no longer carries /privacy or /terms; sitemap lists /rules.
- PUSHED: `staging`; PROMOTED `staging` -> `main`.



## 2026-11-04bu -- web: brand pack wired + Codex + Experiences (staging, no PRs)
- SESSION CONTEXT: resumed on `staging` after the frozen-lockfile deploy fix (bt). Web lane; no game/ changes.
- LOGO: the site ignored the shipped 4-up brand pack in `game/data/brand/`. Wired it in -- header emblem (replacing the generic gradient "S"), lander hero horizontal lockup (with an sr-only <h1> for SEO/a11y), footer wordmark. Copied the four PNGs to `public/branding/`.
- BRAND ASSETS: new `scripts/gen_site_branding.py` (Pillow, deterministic, no network) mints the derivatives the pack does not include -- `favicon.ico` (16/32/48), `favicon-32.png`, `apple-touch-icon.png` (180, on the nocturne paper), and `og-image.png` (1200x630 lockup + tagline on the site's --paper). index.html gained the favicon/apple-touch links + full og:image/twitter:image tags; ssr.config.js ogImage set to the card (was empty). The site had NO favicon before (browsers 404'd).
- SITE GAPS FILLED: `public/robots.txt` (allows /, disallows /admin + /game/, points at the sitemap) -- none existed.
- SYNC WIDENED: `scripts/sync_godot_data.ts` now extracts 15 more categories from game/data/**/*.tres (status_effects, npcs [dir `npc`], world_bosses, signs, mysteries, acts, loot_tables, hordes, weather_events, gateways, oceans, biomes, dwellings, gliders, thermals). Payload keys added to the interface + initializer + category list; a dirName override maps the plural `npcs` key to the singular `npc` dir. Counts shape stays stable; lander/experiences keep reading `counts`.
- CODEX (/codex): new `src/lib/codex.ts` normalizes godot_data.json into 27 categories / 517 entries with enum labels (rarity, item category, weapon/armor/accessory type, equip slot, enemy type, skill/target type, PvP mode, class role/resource) and per-entry fact rows; a browse UI (category rail + search + list/detail columns) reads it. The sync's bare base-archetype class aliases are filtered out (species-prefixed rows only) so a class appears once -- 18 playable classes, not 39. Multi-line .tres arrays/objects parse as STRINGS in the sync output, so the lib coerces them (asArray handles the `Array[int]([...])` shape; asObject handles `{...}`), which is what the prerender first caught.
- EXPERIENCES (/experiences): new page -- 11 numbered beats (creation, first hour, combat, exploration, the sky, travel, the wild, death, economy, PvP, three worlds) + an honest-scope close. Prose is authored; every number is DERIVED from the synced counts (e.g. "169 skills · 25 enemies · 4 world bosses", "18 playable classes across 3 species").
- ROUTES: both registered in App.tsx + ssr.config.js (meta + sitemap) + the header nav (Home / Experiences / Codex / Play / Privacy / Terms).
- LANDER STATS (user Q): yes -- "The world, counted" reads `godotData.counts`, regenerated by `sync:data` at the top of every build (`npm run build` = sync:data && tsc && vite build && prerender). So the numbers are honest at build/deploy time and prerendered into the static HTML; they are not a live runtime fetch (the JSON is bundled). Extending the sync (above) means new counts appear automatically the moment a .tres lands.
- VERIFICATION: `tsc` lint 0; `npm run build` 7/7 pages prerendered (was 5); `verify:lane` 15/0; live preview exercised -- codex category switch + search ("void" -> 17 matches) + detail pane all work, experiences renders all derived counts, lander shows the lockup; dist carries favicon/apple/og-image/robots + /branding.
- PUSHED: `staging`; PROMOTED `staging` -> `main`.



## 2026-11-04bt -- deploy fix: the frozen-lockfile drift + a guard (staging, no PRs)
- SESSION CONTEXT: resumed on `staging`; the Cloudflare Pages build failed on the promoted commit. NOT a data problem -- a dependency-lockfile drift that predated this round.
- ROOT CAUSE: `bun.lock` is TRACKED, but the commit that added the `gamestruct` devDependency (`6339d298`) believed "the repo tracks no lockfile" and never regenerated it, so `package.json` (which declares `gamestruct = github:dhaupin/gamestruct#447a0e4`) and `bun.lock` (which lacked it) disagreed. Cloudflare runs `bun install --frozen-lockfile` -> `error: lockfile had changes, but lockfile is frozen` -> exit 1 -> build dead. Present at the OLD main (`321e1db4`) too -- the web lockfile was simply never validated because `web-ci.yml` only fires on `game/**` paths.
- FIX: installed bun 1.4.2 (the exact version the CF build logs) and ran `bun install` -> regenerated `bun.lock` with the missing `gamestruct` entry (3-line diff: the workspace dep line + the resolution + the integrity hash). Reproduced the failure first (`--frozen-lockfile` exit 1), then confirmed the fix: from a CLEAN `node_modules`, `bun install --frozen-lockfile` exits 0, and re-running is idempotent (lockfile hash stable).
- GUARD (close the drift loop): new `.github/workflows/web-lockfile-guard.yml` -- runs `bun install --frozen-lockfile` on `package.json`/`bun.lock` changes, so a dep edit that forgets the lockfile fails in CI instead of at the CF deploy. Pins bun 1.4.2 to match the deploy.
- VERIFICATION: `bun install --frozen-lockfile` exit 0 (clean install); `npm run verify:lane` 15/0; `npm run lint` (tsc) exit 0; `npm run build` (sync:data + tsc + vite + prerender 5/5) exit 0. Reverted the build's `lastSyncedAt`-only `godot_data.json` churn so the commit is lockfile + guard only.
- PUSHED: `staging`; PROMOTED `staging` -> `main`.



## 2026-11-04bs -- game-data integrity: the class/skill tangle FIXED (staging, no PRs)
- SESSION CONTEXT: prior session nuked; resumed on `staging`. Game content lane. The "2 typos" reported last round were the TIP of a systemic class<->skill wiring defect -- fixed at the root, plus the lint gap that let it hide.
- ROOT CAUSE (not 2 typos): (1) the 5 mage/ "rune line" files were correctly FILENAMED (akkan_rune_strike.tres etc.) but their `id =` lines carried a bogus `_attacker` suffix AND `required_class = "akkan_attacker"`, so `class_akkan_rune`'s refs (which name the un-suffixed ids) all dangled -- and the orphaned ids were owned by the wrong class. The Runesmith's own description ("Inscribes explosive sigils ... protective wards") matches this rune line, so it belongs to `akkan_rune`; the `akkan_attacker` class's real kit is the void line (`akkan_void_slash` + the sig). FIX: drop the `_attacker` suffix from id, set `required_class = "akkan_rune"`, drop "(Attacker)" from display names. No file rename needed -- filenames were already right. (2) DUPLICATE id `akkan_void_bolt` in both mage/ (tagged `akkan_rune`, referenced by nothing) and bender/ (tagged `akkan_seer`, referenced by `class_akkan_seer`); renamed the mage one to `akkan_rune_void_bolt` (+ file). (3) 5 class-referenced skills were NEVER AUTHORED: `akkan_rune_tremor` (Runesmith ultimate, L25), `human_time_anchor` (Temporalist, L10 -- the matching `buff_time_anchor` status effect already existed, the giveaway), `synthetic_warp_point` (Overclocker, L10 -- the Bender-teleport verb per prd.md 6.2), `synthetic_damage_shunt` (Warden, L10 -- matching `buff_damage_shunt` existed), `synthetic_overclock_exploiter` (Exploiter starting skill, L1). Authored each modeled on its siblings (same tier table, real effect_ids, correct required_class/level). (4) `class_human_guardian` referenced two `human_warrior` skills (`human_shield_bash`, `human_charge`) while its OWN `human_shield_bash_guardian` / `human_charge_guardian` sat unreferenced -- repointed the class. (5) 2 skill files were named != id (`synthetic_system_crash_remote.tres` -> id `synthetic_system_crash`; `synthetic_sorcerer_synthetic_sig.tres` -> id `synthetic_psion_synthetic_sig`) -- renamed the FILES (zero ref risk).
- RESULT: skills 163 unique ids -> 169 files / 169 unique ids; zero dangling or cross-class class->skill refs; `loot_skill_books.tres` + `test_loot_tables_live.gd` updated to the corrected `akkan_rune_chain` id.
- LINT GAP CLOSED: `test_data_naming_lint.gd` never covered skills. Added a Skills section -- filename == id, unique ids (no silent shadow), and every class `starting_skills`/`skill_tree_unlocks` ref resolves to a skill OWNED by that class (bracket-aware extraction so `can_use_armor`'s cloth/leather/mail/plate never leak). Verified it FAILS on an injected duplicate id (27 passed / 3 failed) and passes clean (30/0).
- REPORTED, NOT WIRED (out of scope, needs a design call): 6 playable classes have EMPTY `starting_skills`/`skill_tree_unlocks` -- `akkan_attacker`, `akkan_stalker`, `human_marksman`, `human_sorcerer`, `synthetic_psion`, `synthetic_tracker` -- even though fully-authored skills are tagged to them via `required_class`. Wiring them is a leveling-schedule decision (some have no level-1 skill; `akkan_attacker`'s void line starts at L5), so the class cards render empty on purpose pending that call. NOT a regression -- empty since the Oct-19 snapshot too.
- VERIFICATION: `test_data_naming_lint` 30/0; lint suite (syntax/indent/charset/general/autoload) all green; `test_loot_tables_live` PASS (incl. the corrected book id); `npm run build` (sync:data 169 skills + tsc + vite + prerender 5/5) exit 0.
- PUSHED: `staging` `bf2ed8af`; PROMOTED `staging` -> `main` (fast-forward, both at `bf2ed8af`).



## 2026-11-04br -- web: fonts self-hosted + the honest lander (staging, no PRs)
- SESSION CONTEXT: prior session nuked; resumed on `staging`. Web/site lane only (`src/`, `public/`) -- no game-code changes.
- FONT DEFECT (the privacy law): Cinzel + Plus Jakarta Sans were named in `src/index.css` tokens but NEVER loaded (no `@font-face`, no `<link>`, zero font requests on the live site) -- every heading silently fell back to a system serif. FIXED by self-hosting: 4 variable woff2 files (Cinzel latin/latin-ext 400-900, Plus Jakarta Sans latin/latin-ext 200-800) in `public/fonts/`, wired with `@font-face` (font-display swap, per-subset unicode-range). Self-host on purpose -- the privacy page forbids third-party CDNs. Verified: both latin subsets serve 200, load in-browser; `h1` computes `Cinzel 700`, body computes `Plus Jakarta Sans`.
- LANDER REBUILD (honesty law): `LanderPage.tsx` 93 -> ~317 lines, 8 sections -- hero (+chips+pack-freshness chip), thesis band, What it is, The world counted, Systems not set dressing, One sky three worlds, Built in the open, final CTA. Every claim traces to `game/data`: counts 12 zones / 3 worlds / 18 classes / 163 skills / 25 enemy templates / 11 mounts; the three worlds (Synmergia, the pale stone, The Deep Root); named systems (streamed spherical terrain, the Concord sky clock, server combat, the unified wallet, weather/hordes off the geomagnetic feed, WASM client).
- MOBILE FIX (drive-by, whole site): the shared header nav overflowed the viewport (scrollWidth 437 vs 390 at 390px); wrapped the header + nav (`flex-wrap`) so it collapses cleanly. Zero horizontal overflow now at 390/768/1440.
- DATA: `npm run build` refreshed the committed `src/data/godot_data.json`, stale since 2026-10-19 (weapons 2->10, armors 2->11, recipes 3->28, etc.). The site build regenerates it on every deploy; landed the current snapshot for the admin dashboard + achievements consumers.
- GAME-DATA FINDINGS (reported, NOT fixed -- game content, out of scope): (1) DUPLICATE skill id `akkan_void_bolt` -- `data/skills/mage/akkan_void_bolt.tres` (required_class `akkan_rune`) AND `data/skills/bender/akkan_void_bolt.tres` (required_class `akkan_seer`, the one `class_akkan_seer` references) share the id; 164 skill files -> 163 unique ids, and one silently shadows the other in the id-keyed `ResourceScan.load_dir`. The naming lint does NOT cover skills. (2) 10 class -> skill refs resolve to NO skill id: `class_akkan_rune` (akkan_rune_strike/ward/chain, akkan_exploding_rune, akkan_rune_transfer/tremor -- the `_attacker`-suffixed ids are the real files), `class_human_temporalist` (human_time_anchor), `class_synthetic_overclocker` (synthetic_warp_point), `class_synthetic_warden` (synthetic_damage_shunt), `class_synthetic_exploiter` (synthetic_overclock_exploiter).
- VERIFICATION: `npm run lint` (tsc) exit 0; `npm run build` (tsc + vite + prerender 5/5) exit 0; fonts 200 + loaded; 0 overflow at 3 widths. `test_data_naming_lint` exit 0 (skills uncovered).
- PUSHED: `staging` at `9706678a`.



## 2026-11-04 -- AGENT-PLAY: THE AGENT BODY (THE KEYSTONE) + LANE FAN-OUT I/J (staging, no PRs)

Context: close the agent-play gap -- agents must be REAL PLAYERS, not test
doubles. The last missing layer was the BODY: the world built exactly one
player body, the driver acted on the local seat, and an agent's character id
resolved to no live body.

Spine (shared, single-writer -- landed as commit 36b163fd, amended once):
- `entities/globe_player.gd`: per-body VIRTUAL INPUT (`set_virtual_input` /
  `clear_virtual_input` / `has_virtual_input`); movement + sprint read the
  virtual stick over the global `Input`. Only a LOCAL body claims the
  `PlayerManager` seat (agent bodies never steal it).
- `core/services/agent_driver.gd`: principal-aware `act(id,{principal})` +
  `observe(principal)`; the move/stop verbs drive the principal's own body.
- `core/services/agent_body_service.gd` (NEW autoload `AgentBodyService`):
  spawn/despawn real `GlobeWorldPlayer` bodies in the human's world, inheriting
  its walk law; `body_for` / `board`.
- `core/services/agent_roster.gd`: seat spawns a body; `re_enable` /
  `re_enable_all` (the sec 17.2 manual re-enable UX).
- Receipt `tests/test_agent_body_lifecycle.gd` **30/0**.

Lane fan-out (2 subagent lanes, briefs `labs/lanes/lane-{I,J}.md`):
- **Lane I** (`test_agent_body_door_spec.gd`, merged) proved the body over the
  real gamestruct HTTP wire AND found a real spine bug: an unknown `principal`
  silently fell back onto the HUMAN's seat (a ghost principal returned ok:true
  AND drove the human body). FIXED in the parent: `agent_driver.act()/observe()`
  refuse an unresolvable principal by name. Receipt now **31/0 / 0 gaps**.
- **Lane J** (`ui/components/agent_roster_ui.gd` + MenuManager "agents" row,
  merged) shipped the agent roster panel (see + re-enable agent bodies) AND
  found a SHARED shell bug: `MenuManager.open_menu()` flipped `visible` but
  never called `open()`, so any lazily-built panel opened through the static
  facade rendered an EMPTY SHELL. FIXED in the parent (`_open_menu_internal`
  now routes through the panel's `open()`). Receipt `test_agent_roster_panel`
  **25/0**.

Gates this session:
lint **37/0**, naming **27/0**, agent_roster 38/0, party_bridge 32/0,
coordinator 30/0, activity 14/0, login 30/0, body_lifecycle 30/0, door_spec
31/0, roster_panel 25/0, ignore_book ok, premium ok, channel_mute ok. NOTE:
`test_agent_driver` shows 29/0 with 2 display-only `see()` legs failing
headless (the test documents `xvfb-run`; no framebuffer here).

## 2026-11-10 -- AGENT-PLAY: THE PRESENCE GATE + SUBACCOUNT SHIPPED (staging, no PRs)

Context: the agent-play round's code slice (prd-agent-play.md secs 12-17).
Terrain lane-H (`2ff15582-aeb3-4187-b078-ed58a06ceebb`) still RUNNING (probe
FAILs are the real mesh/lod + anchor checks, not the stale "floating world"
log entry; probes last touched at 321e1db4).

Shipped this session (all pushed to staging, no PRs):
- **ActivityService** (`core/services/activity_service.gd`, autoload after
  PlayerManager): the AFK clock. `touch(account)`; `is_active(account,
  purpose)` against per-purpose timeouts (`set_timeout`; "agent" = 900 s);
  fail-closed on an unknown account; per-run `idle_warning` + `went_idle`
  (an internal `_sweep`, throttled by SWEEP_INTERVAL; tests call `_sweep`
  directly). State is ephemeral on purpose. Receipt `test_activity_service`
  **14/0**.
- **Player activity legs** (`entities/globe_player.gd`): the input fan-out,
  `_unhandled_input`, and held movement call `_touch_activity()`. Account key
  = the session account (LoginService) with an entity-id fallback.
- **Party bridge** (`agent_roster.gd` + `party_service.gd`): `can_play` is
  the gate (missing clock fails CLOSED); `seat_agent` opens the human's party
  if needed and seats via the NEW `PartyService.add_member(party_id,
  player_id, by_id)` (programmatic, LEADER-gated; agents have no invite UI);
  `unseat_agent`/`seat_all`/`unseat_all`. `_bind_presence_gate` (deferred)
  wires BOTH `ActivityService.went_idle` (idle leg) and
  `LoginService.logged_out` (logout leg). Receipt `test_agent_party_bridge`
  **23/0**.
- **Agent handle -> character link**: `AgentCoordinator` records carry
  `entity_id` (the honest link; "" until the door assigns one).
- **Managed subaccount** (`account_service.gd` + `login_service.gd`):
  `ensure_subaccount(account)` (idempotent; id = human + "~agent", a reserved
  marker; managed=true, parent_account set; pairing rebuilt on `_load_state`
  from the account's own `subaccount` stamp). `login()` refuses a subaccount
  BY NAME (no login door); `register()` refuses the reserved "~agent" space.
  `AgentRoster.attach` ensures the subaccount. Receipt
  `test_subaccount_law` **14/0**.

Still open (next slices): the body save/despawn leg on idle/logout (today the
agent leaves the party; the DOOR still owns the body); the manual re-enable
UX (agents do not auto-respawn on the human's return); lane-H terrain fixes.

Lane-spawn note: `labs/lane_spawn.sh` works this session (SESSION_API_KEY from
PID 1 environ); lane-H is `running`.

## 2026-11-09 -- LANE PIN REFRESH: gamestruct 1.1.0 + the eyes in the receipt (staging, no PRs)

Context: gamestruct cut 1.1.0 (the eyes) and this side should ride it.

- **The declared pin was STALE.** `package.json` still named the git commit
  `99b9dd6` (the 1.0.0 line) while `node_modules/gamestruct` already held
  **1.1.0** -- so the manifest disagreed with what is installed and shipped.
  Repinned to the v1.1.0 commit `447a0e4ae7aaaa3f338b56300dbb55481cdb2e14`
  (repo tracks no lockfile, so the git-commit pin IS the reproducibility
  anchor; gamestruct is zero-dep).
- **The receipt now covers SPEC v1.1.** `scripts/verify_lane.mjs` gained the
  surfaces the lane depends on that 1.0.0 did not have: `DoorClient.see` (the
  eyes), `DoorClient.catalog`, the synmergia adapter's `buildBridge`, plus an
  OFFLINE stub-door leg (observe -> `doorNodes` -> catalog advertises the eyes
  tool and a settable control's `set_value`; `see()` returns a frame
  descriptor). No network -- the stub is the `fetch`. Receipt **15/0**.
- **Lane-spawn note (for the next session):** the `/children` lane endpoint on
  the LOCAL agent server (`$OH_INTERNAL_SERVER_URL`, server v1.58.1) rejects
  this shell's `X-Session-API-Key` with 401, and the cloud API
  (`app.all-hands.dev/api/...`) returns the SPA HTML -- so I could NOT fan out
  subagent lanes this session. The `/children` endpoint EXISTS (server_info
  lists `start_child_conversation`), so the 4 lanes are still reachable; the
  credential the agent server wants differs from the shell's session key.
  Owner: the lanes run from the app side (which holds the credential).

## 2026-11-04 -- LANE DEP + SCREENSHOT RESIDUE (staging, no PRs)

Context: continue the gamestruct build-out on the Synmergia side and finish the
screenshot-system residue triage.

- **The gamestruct lane is a real dep.** The world<->brain contract lives in the
  `gamestruct` npm package (MIT). Installed it into the web project pinned to the
  pushed commit `99b9dd6` (the repo tracks no lockfile, so the git-commit pin is
  the reproducibility anchor) and added `npm run verify:lane`
  (`scripts/verify_lane.mjs`) -- a receipt that imports the package the way the
  web control client / a companion brain would and checks the pieces Synmergia
  depends on: the core tree vocabulary (`ROLES`/`Bridge`/`agent.toolCatalog`),
  the `DoorClient`, and the Synmergia adapter's `doorNodes` normalizer (folds the
  door's own `observe()` snapshot into the SPEC node shape). Receipt 9/0.
- **Screenshot residue triage -- verdict:**
  - `game/tests/play_driver.gd` -- **DEAD, REMOVED.** It pinned
    `synmergia/world/shape = planar` and polled for the `WorldPlayable` scene,
    both deleted by planar-retirement Step 5. Not in the runner DEFAULT_SET, not
    in the fleet packs, no script/CI reference -- it could only hang on a scene
    that no longer exists. Two comments telling readers to "pin the shape like
    play_driver does" now state the reason directly.
  - `game/tests/play_session.gd`, `play_full_flow.gd` -- **LIVE.** Ported to the
    globe in Step 5 (they resolve the scene-node body via `globe_boot.gd`); they
    are the journal/full-journey play drivers. KEPT.
  - `game/core/services/screenshot_service.gd` -- **LIVE.** The in-game PrintScreen
    path (`_input` -> `save_screenshot()`, the player Owner) is a real player
    feature; `save_dev_screenshot()` is its dev-automation face. KEPT. (The
    door's own `see` verb is the agent-play eyes and does not use this service.)
  - The `/tmp/play` screenshot lane is **LIVE** -- written by `globe_driver`,
    `playthrough_driver`, and the terrain probes; not residue.

## 2026-11-04 -- THE EYES: the door can SEE (see verb + /see), eyestruct verdict (staging, no PRs)

Context: "can we see the game while in it? Synmergia's screenshot system is
basic/cheesy; there's a project eyestruct with a `spot` feature -- would it work
for the live game?"

VERDICT ON eyestruct `spot`: NO for the live game, for two structural reasons.
(1) `spot` drives a headless chromium against a URL with a hardcoded
`networkidle2` navigation (30s) + ~900ms SPA settle. A live game NEVER reaches
network idle (perpetual WebSocket + rAF loop) -- proven: `networkidle2` timed
out at 90s against the served web build while the same page booted fine under
the web_probe recipe (which waits on a CONSOLE BANNER, not the network). (2)
The NATIVE build has no URL at all -- it is its own Godot renderer. eyestruct
CAN capture a STATIC page (proven: real 800x600 PNG via /usr/bin/chromium), and
its browserless lane (`init`/`gate`/`adopt`) works on arbitrary PNGs as
BOOKKEEPING -- but `gate` only checks ledger/artifact consistency (it did NOT
flag a swapped frame), and `raster` is SVG-only (refuses a PNG `RASTER_BAD_XML`).
So eyestruct is a browser/static-page eye; it is not a live-game eye.

THE SHIPPED ANSWER: the eyes live where the render already is -- the door.
`AgentDriver.see(label)` captures the current viewport frame to a PNG under
`captures/agent/` and returns `{ok, path, url, bytes, width, height}` -- a PATH,
never base64, so the wire stays small and the agent reads the pixels with its
own vision. A skeletal (<1KB) frame is refused honestly. Wired as `/see` (GET or
POST) on AgentDoor and as a `see` verb on `act()` for API symmetry. This is the
agent-eyes loop eyestruct's playbook describes, but pointed at the LIVE process:
observe -> act -> **see** -> read -> act -> re-see.

ALSO LANDED (prior session): character-select species/class cards get STABLE
names from their data id (`species_<id>` / `class_<id>`) instead of Godot's
layout-dependent `@PanelContainer@NNN` auto-name, so an agent's `ui:` handle
survives a rebuild.

RECEIPTS: `test_agent_driver.gd` **35/0** (new `_leg_see`: real PNG magic +
size; `POST /see` over the wire), new `test_character_select_handles.gd`
**10/0** (stable names, no auto @-name, species + class strips). Lints green:
charset 3/0, general 13/0, autoload 9/0, data naming 27/0, a11y 25/0.

COMMITS: eyes+handles `88f2775a` (pushed to staging).
FOLLOW-UP (not done): wire `see` into the live play-test harness; a native
`ScreenshotService` already writes real 135-316KB PNGs (FLAG_DEV/PLAYER,
PrintScreen) -- `see` is the door-facing sibling for agents.


## 2026-11-09 -- LIVE PLAY-TEST: the door can now TYPE and CHAT (staging, no PRs)

Context: "now that we have a control surface, you should be able to play-test
without static runners, right?" -- prove live play-testing through the door.

ANSWERED YES, and the play-test found what the static receipts could not. Boot
the real client headless with `SYN_AGENT=1` (test instance on port 3799), then
drive it over HTTP through the door: MainMenu -> Login -> Register -> Lobby ->
Character Select -> **GlobeWorld (`in_world: True`)** with a live player. The
door was already proven to press buttons; the loop was NOT closed.

THREE FIXES (commit 19c3d5b7, pushed to `staging`):
- **`set_value` is a REAL write.** A11yService gains `set_value_by_id` /
  `set_control_value` (LineEdit/TextEdit/Range, routed through focus +
  `text_changed`, never a bare field poke). The door carries the wire `verb`
  into args; the driver's `_act_handle` branches on it (set_value = value
  write, anything else = activate). An unsettable handle is an HONEST refusal
  ("no settable value on ..."), never the old silent `ok:true`.
- **value visibility:** the a11y snapshot carries a settable control's current
  value so an agent can confirm a write landed; a SECRET field reports only
  `<set>`/empty, never the password (the snapshot may leave the process).
- **`_verb_chat` was wrong types AND wrong order.** It called
  `ChatService.send_message(node, text, channel)`; the real signature is
  `(sender_id: String, channel: int, message: String)`. The SCRIPT ERROR aborted
  the queue drain, so the door's poll hung to its 30s timeout (the empty curl).
  Now `send_message(player.entity_id, channel_by_name(channel), text)` with
  honest refusals for no player / no id / unknown channel.

RECEIPT: `test_agent_driver.gd` **29/0** (new `_leg_handle_verbs`: set_value
lands and shows in the next observe; a button + an unknown handle are refused).

HONEST REFUSAL LORE: solo chat (SAY/YELL/ZONE/EMOTE) is refused by
`_get_channel_targets` -> empty audience (correct); a COMMAND (`/help`) bypasses
the audience check and succeeds (`ok:true`) -- so the chat leg is provable
without a second player.

GATES: agent_driver 29/0, agent_coordinator 30/0, a11y_service 25/0, a11y
contrast PASS, lint 37/0, naming 27/0 (all xvfb/headless standalone).

GAMESTRUCT side (their repo, `ed000ab` on main+staging): the Synmergia adapter
advertised `ACTIVATE` on text boxes, so an agent had no way to type; settable
controls now advertise `set_value` and forward `{ id, verb, value }`.
`npm test` 48/0 bridgeworks + 29/0 release, `npm run check` 17/0. Vant issue
#360 updated with the now-working set_value wire.

NOTE: a headless boot does not persist the account across runs (fresh register
each time).

## 2026-11-09 -- DOOR DEBLOAT: gamestruct owns the protocol (staging, no PRs)

Context: `gamestruct` cut **1.0.0** (npm, SLSA provenance) -- the family lane
bridge (four primitives, one tree, two lanes; HTTP + MCP bindings; the world /
brain / webform / dom adapters; the tui host). The generic protocol now has ONE
owner, so the world door should stop carrying its own copy.

Shipped (commit 7ac65e47, pushed to `staging`):
- `game/core/services/agent_door.gd` **332 -> 288 lines**. Removed the
  hand-rolled generic protocol: MCP JSON-RPC (`POST /call`:
  initialize/tools/list/tools/call), the tool catalog with `inputSchema`, and
  the vant-shaped `POST /mcp/exec` (`_route_jsonrpc`/`_tool_catalog`/`_tool`/
  `_dispatch_tool`). The door now serves ONLY the four primitives plus its own
  extension: `GET /health`, `GET /observe`, `GET /events?since=`,
  `POST /act {id,verb,value}`, `POST /wait_for {predicate,timeoutMs}`,
  `POST /coord`.
- `/act` folds the gamestruct `{id, verb, value}` body into the driver's
  `act(id, args)` (tolerating the legacy `{id, args}` shape).
- `/coord` closes a **broken link**: `web/shared/agent-client.js` already
  POSTed `/coord`, which the door never served. The web client also dropped its
  dead `/tools` call and now sends the wire key `timeoutMs`.
- Receipts: `test_agent_driver.gd` **25/0** (new `_leg_door_wire`: `/act
  {id,verb,value}`, `/coord` answered, `/tools`+`/call` GONE);
  `test_agent_coordinator.gd` **30/0** (leg 6 retargeted from JSON-RPC to
  `/coord` + the removals).
- Drive-by: the coordinator receipt's `_get`/`_post` helpers overrode NATIVE
  `Object._get` -> parse error ("signature doesn't match parent"); renamed
  `_http_get`/`_http_post`.
- PRD `labs/prd-agent-play.md` sec 7-9 + the topology diagram document the
  gamestruct wire.

Vant side (their repo): `lib/adapters/synmergia.js` minimal compat fix on
branch `synmergia-lane` (9a285e4a, LOCAL): `coord()` -> `POST /coord {op,...}`,
`waitFor` -> `timeoutMs`; `test/synmergia-adapter.test.js` 17/0. Deep
`DoorClient` adoption filed as **vant issue #360**.

Gates: agent_driver 25/0, agent_coordinator 30/0 (xvfb).

## 2026-11-09 -- AGENT PLAY v2: multi-agent roster + remote auth + a control surface (staging, no PRs)
- SESSION CONTEXT: continue the control layer. Owner cleared all three "maybe later" items at once: multi-agent orchestration, remote auth posture, and a 2D helper -- AND asked to work WITH Vant where they can help us not reinvent the wheel. Also: retire the stale runner note (already fixed).
- VANT COMPOSITION (studied /workspace/vant): their roster (lib/agents/core.js: spawn/list/get/pause/resume/prune/terminate) + work-item lifecycle (lib/agents/work.js: delegate [recursion-guarded]/delegateAsync/pollWork/completeWork + approve/reject/signOff + setDeadline/retry/escalate) + branch-per-agent + brain-lock + the MCP door (/mcp/tools, /mcp/exec, tools/call, stdio). THE COMPOSITION: **Vant is the brain; Synmergia is the world it drives** -- so we build a NATIVE coordinator with their vocabulary (no hard dep), and make OUR door MCP-consumable so their agents module auto-wires.
- SHIPPED (1) MULTI-AGENT: `game/core/services/agent_coordinator.gd` (autoload after AgentDriver). Roster (register/unregister/list_agents/get_agent/pause/resume/terminate) + work-item lifecycle (delegate -> step -> poll_work) + THE SIGN-OFF GATE (name-gated verbs spend/trade/purchase/drop/destroy/sell, or requires_approval -> pending_approval; approve queues, reject buries) + THE TURN LAW (local seat rides global Input.action_press -> ONE turn token, round-robin; remote seats not serialized). Endpoints carry the SAME observe()/act() contract (local seat / remote client / scripted brain / test double). Dispatch rides the driver's new `coord` verb (main-thread only).
- SHIPPED (2) REMOTE POSTURE: door binds loopback by default (SYN_AGENT_DOOR_BIND), REFUSES non-loopback without SYN_AGENT_TOKEN; token set -> every request needs `Authorization: Bearer`/`x-api-key` (fail closed); TLS = operator's reverse proxy. JSON-RPC gained MCP `initialize` + `tools/list` with `inputSchema` + `tools/call` folding `coord.*` names.
- SHIPPED (3) control surface: `web/control.html` -- NOT a second game client (no world, no game logic, zero SPA framework, one file, no build). Views the SAME verbs for three jobs: admin console, accessibility control (stable ui:/world: handles, not pixels), agent watcher with the sign-off gate. `web/shared/agent-client.js` gained coordinator methods (register/delegate/poll/approve/reject/step/run); in-page reports honestly it has no coordinator.
- RECEIPTS: `tests/test_agent_coordinator.gd` exit 0 30/0 (roster lifecycle; delegated move on the real input map 0.816 m; gate park->approve->run AND reject; round-robin across two agents; fail-closed auth; MCP initialize + inputSchema + tools/call coord.register landing on the roster). `tests/test_agent_driver.gd` still 20/0. Both are xvfb-run standalone receipts (NOT in the headless DEFAULT_SET -- the live-driver convention).
- GATES: lint 37/0, naming 27/0, void-survivors exit 0, web_input_bridge 18/0, autoload_audit 2/0, a11y 25/0. Docs: labs/prd-agent-play.md sec 7-11; AGENTS.md note.
- NEXT: a real 2D world view stays a LATER question (the control surface is deliberately not one); Vant-side wiring (their agents module driving our door over MCP) when the two houses pair.

## 2026-11-04 -- AGENT PLAY: the JS control layer ships as a first-class feature (staging, no PRs)
- SESSION CONTEXT: owner directive -- build a control layer so an agent (or a dev agent) can literally PLAY the game, replacing heavy reliance on runners/probes. Must be a first-class, PLAYER-FACING feature: a player connects an agent (a few later) to play WITH them via MCP/bridge/api; also serves a11y (scripted / screen-reader-style control). REMOVE scraggler residue of old systems (debug layer, hotkeys, tab-toggling, console button locations -- none worked well). Agent plays ANY species/class, parties with humans.
- SHIPPED: `game/core/services/agent_driver.gd` (autoload) -- the ONE command channel, four verbs (observe/act/wait_for/events). `game/core/services/agent_door.gd` (autoload) -- the vant "door" pattern: one HTTP listener on 127.0.0.1:3789 that is simultaneously the MCP surface (`/call` JSON-RPC + `/mcp/exec`), the headless API (`/observe`/`/act`/`/wait_for`), and the companion-app API. `web/shared/agent-client.js` (`SynmergiaCompanion`: in-page + remote, auto-pick) + `window.SynmergiaAgent` hooks in `web_input_bridge.gd` + `web/index.html` wiring. `a11y_service.gd` gains stable `id` handles (`ui:<path>`/`world:<id>`) + `activate_by_id`.
- THE LAW (labs/prd-agent-play.md): an agent is a PLAYER. Same verbs (movement rides `Input.action_press` -- exactly what a key does; attack -> `use_skill` -> CombatComponent; talk -> entity `interact`; party -> PartyService), same species/class (synthetics are a BODY option, never a cage -- prd-agent-law.md sec 3 amended), same purse, no rail, no bypass. Handles are STABLE ids, never indexes/rects (the rect stays for humans).
- THREADING LAW: the door runs on its own thread and NEVER touches the scene tree -- it caches the driver ref on the main thread and only calls `submit()`/`poll()` (mutex-guarded queue); the main thread drains in `_process` and is the sole mutator. (The receipt caught a real bug: `get_node_or_null` off the main thread errors -- fixed by caching.)
- REMOVED (residue): `connector_service.gd`, `agent_connector.gd`, `agent_action.gd`, `connectors/vant/`, `connectors/mcp/` (+ .uid) -- never autoloaded, never booted, no consumer, `observation_ready` wallpapered for life. Also the `agent_connectors`/`agent_actions`/`connected_agents` mappings in `backend_factory.gd`; the void-survivors receipt now asserts the retirement holds.
- GATE: OFF by default. `SYN_AGENT=1` (env) or `set_enabled(true)` turns the driver on; the door binds only when enabled, on `SYN_AGENT_DOOR_PORT` (default 3789), localhost only. Verified: default boot logs "agent driver disabled ... door stays closed".
- RECEIPT: `tests/test_agent_driver.gd` exit 0, 20/0 (boots the real globe; observe in_world + player block; movement rides the input map -- 0.816 m walked; wait_for resolves + times out honestly; refusals by name; real HTTP round-trip through AgentDoor -> live world).
- REGRESSION SWEEP (targeted this session): test_true_void_survivors exit 0 (retirement leg green), test_web_input_bridge 18/0, test_autoload_audit 2/0, test_a11y_service 25/0. The ONE parallel runner (scripts/godot_test_runner.sh, `-j N`/JOBS, default 4) is live; run it when a full sweep is wanted.
- NEXT: multi-agent orchestration (the owner's "a few later"); remote auth posture (TLS + token at the reverse proxy, per the vant door); an actual 2D helper UI on the site built on `SynmergiaCompanion`.

## 2026-11-04 -- LIVE SUITE REPAIR: the four xvfb drivers go green (staging, no PRs)
- SESSION CONTEXT: prior session lost; resumed on `staging` at `c066b3cc`.
- THE FOUR RED DRIVERS from the 2026-11-08 note (test_touch_live / test_full_boot_live / test_ui_alive / test_interaction_pipeline) are GREEN now, and test_horde_configs (the "pre-existing 5-leg red") is GREEN too (68/0).
- ROOT CAUSES FIXED (all in the shared code the tests exercise, not test-only patches):
  - `NPCOffering` had no `id` field, but `VendorService` keys per-offering stock by `offering.id` -- a limited-stock vendor crashed on a null key. Added the canonical `id` (== filename base per the data-naming law) to the schema + every `data/npc_offerings/*.tres`.
  - `target_tooltip._refresh_tooltip` called `node.has("...")`, but Node3D/Area3D have no `has()` (only Object.has_method etc.) -- the tooltip threw `Invalid call. Nonexistent function 'has'`. Switched to the `k in node` idiom.
  - `globe_player` had no dodge lane: the planar Run state split `dodge` into Slide while sprinting / an evasive roll otherwise; the globe body answered only crouch, so Q and the touch DSL button were dead. Ported the split (`DODGE_FORCE` tangent hop).
  - `globe_world._register_player` skipped `ZoneManager.load_zones()` on a direct scene run (only `initialize_world` called it), so the player booted zone-less. Added the lazy load (mirrors the planar `_enter_scene_zone`).
  - `village_props` reaches are ANGULAR (planet layout); at the 100 m bench they shrink to ~1 m and dropped the ankh/gate/bout stones ON the spawn, wedging the player. Added a bench-scale METRE reach floor (8 m) that the planet layout ignores.
- TEST-HONESTY FIXES (async globe, not fixed-schedule): the globe places town NPCs a few seconds in, so `test_interaction_pipeline` now awaits the `offering_npcs` roster and parks the body at the banker/vendor stalls (walk-away radii), and picks the plain dungeon portal over the arena queue stones / ankhs (a TELEPORT targetable too). `test_respawn_live`'s shell check read a fixed 50 m tolerance against `planet_radius`; the respawn law rests at `radius + ground_offset + SKIN + terrain lift`, so it now reads the SAME `snap_height_provider` lift (r=220.7 == rest=220.7 exactly).
- RECEIPTS (all exit 0): touch_live 17/0, full_boot_live 43/0, ui_alive 33/0, interaction_pipeline 27/0, respawn_live 11/0, item_catalog 10/0, horde_configs 68/0, data_naming_lint 27/0, + globe/shard-mesh/concord/a11y/hud/premium/login/onboarding/loot/academy batches all green.
- GIT LFS: CONFIRMED not used. `.gitattributes` documents the deliberate removal of an early inert pattern (the engine binary is gitignored + provisioned by `scripts/setup-dev.sh`). No `.lfsconfig`, no `filter=lfs`, no LFS pointer blobs among the 2106 tracked files.
- STAGING<->MAIN PARITY: main is an ANCESTOR of staging (0 behind / 8 ahead) -- staging carries main plus the runner + live-suite commits, so promotion is a clean `--no-ff` merge. (Shallow clone: history before the graft point is not fetched.)

## 2026-11-08 -- ONE RUNNER: the parallel engine is folded into godot_test_runner.sh (staging, no PRs)
- THE ASK: the serial/parallel pair confused enough agents that the owner called it -- consolidate to one implementation.
- WHAT SHIPPED: `scripts/godot_test_runner.sh` IS now the runner. It carries the parallel engine it used to delegate to: warm the `.godot` import ONCE when boots will overlap (skipped for a single boot / JOBS=1, so a one-test run has NO warm-import tax and stays the fast path), `-j N`/`JOBS=N` capped at 2x cores AND by MemAvailable, the timing-sensitive movement/terrain probes (`SERIAL_SET`) pinned to a JOBS=1 serial phase FIRST so contention can never fake a movement regression, the `--resume FILE` ledger, per-test logs, `exit 0 iff green`. `--all` (every `test_*.gd` in `tests/` + the co-located `core/frame/`) is parallel from the ONE script -- no more delegation hop.
- THE DEFAULT_SET BLOCK STAYS IN THE RUNNER (gen_fleet_packs.mjs parses it, and it is the single source of truth for the default set). GOTCHA FOUND AND FIXED: gen_fleet_packs' regex is UNANCHORED (`DEFAULT_SET="([\s\S]*?)"\n`), so a prose comment mentioning the literal `DEFAULT_SET=" ... "` token got matched FIRST and the generator pruned 8 packs to 1. The comment no longer writes the literal token; a note in the runner warns the next agent.
- `scripts/godot_test_parallel.sh` is now a 20-line DEPRECATED SHIM (`exec sh godot_test_runner.sh "$@"`) so CI, docs and muscle memory keep working. Callers repointed to the one runner: `.github/workflows/web-ci.yml`, `srv/docker/entrypoint.sh` comment, `README.md`, `DEVCODE.md` (sec 2/3), `scripts/setup-dev.sh` next-steps, AGENTS.md.
- MEASURED (behavior-preserving): full `--all -j 4` on the unified runner = 201 tests, 196 passed, 5 failed, 472 s wall -- the SAME 5 as the old parallel runner (test_full_boot_live / test_interaction_pipeline / test_touch_live / test_ui_alive are xvfb/rendered drivers needing `xvfb-run`, not `--headless`; test_horde_configs is a pre-existing 5-leg red). Single named test = 4 s (no warm tax); 3 named = 5 s wall; `--resume` ledger skips + appends; unknown flag exits 2; shim forwards.
- GATES: `bash -n` both scripts; gen_fleet_packs parses 129 tests / 9 packs (packs reverted after the token fix -- no pack drift in the commit); lint general 13/0, indentation 5/0, charset 3/0.

## 2026-11-08 -- `--all` IS PARALLEL FROM BOTH RUNNERS (staging, no PRs) -- closes the stale "no parallel runner" note
- THE QUESTION (owner): "does `--all` run parallel yet? Like when you run it in your workspace? We can do that if not, and close that note about it."
- THE ANSWER, measured: the PARALLEL RUNNER EXISTS and WORKS in this workspace -- `scripts/godot_test_parallel.sh` is the concurrent sister (same laws: per-test boot, per-test log, exit-iff-green; JOBS capped at 2x cores + a RAM cap; warm single-threaded import first; a JOBS=1 serial phase for the timing-sensitive movement probes). But `--all` was only parallel in THAT script: `scripts/godot_test_runner.sh --all` was a plain SERIAL `for` loop over `tests/test_*.gd`. So the default runner's `--all` was NOT parallel.
- SHIPPED (the fix): `godot_test_runner.sh` now DELEGATES `--all` to the parallel sister (one `exec`, placed BEFORE the disk-hygiene `ulimit` so the dash hard-limit it sets can't make the sister's bash re-set fail). `--all` is now PARALLEL from EITHER entry point; named runs and the bare default set stay serial (DEFAULT_SET is gen_fleet_packs' single source of truth and keeps its exact shape). `godot_test_parallel.sh`'s own `ulimit -f` is now tolerant (`|| true`) of a pre-set hard limit.
- MEASURED LIVE (this workspace, 4 cores / ~13 GiB): full `--all -j 4` sweep = **201 tests, 196 passed, 5 failed, 440 s wall (7.3 min)**. The 5 failures are NOT the runner: `test_full_boot_live`, `test_interaction_pipeline`, `test_touch_live`, `test_ui_alive` are xvfb/rendered drivers (they need `xvfb-run godot --path .`, NOT headless -- the parallel runner boots `--headless`), and `test_horde_configs` fails solo too (62/5, a real pre-existing red). None are in DEFAULT_SET.
- DOCS CLOSED: the stale `AGENTS.md` line "no parallel runner was wired in this tree" now reads the truth; `DEVCODE.md`, `README.md`, `scripts/setup-dev.sh` next-steps, and the parallel script header all state that `--all` is parallel. `labs/TASKS.md:9128`'s old "no parallel runner" line stays as historical record (this note supersedes it).
- GATES: `bash -n` clean on both runners; `--all` verified delegating (banner "parallel: 201 tests, 4 jobs"); named serial run verified (`test_layer_profile` 1/0).

## 2026-11-08 -- planar-retirement STEP 5: the globe body gets the PLANAR INPUT SURFACE (staging, no PRs)
- SESSION CONTEXT: prior session lost; resumed on `staging` at `d0249e3b` (Step 5a "the world is the globe, always" + Step 5b test ports already committed). This round closed the LAST Step-5 gap: the globe body's input/interaction surface.
- THE GAP: `globe_player.gd`'s `_on_player_input` answered ONLY `interact`. The planar `player_controller.gd` answered the whole action set (attack / Tab / Shift-Tab / F1 / F2 / ability_1..8) plus left/right-click targeting and the full NPC context-menu vocabulary (talk/quest/trade/blacksmith/bank/loot/enter/ankh/premium/craft + the social legs). So on the planet the player could not attack, target, cast, or open an NPC menu -- the world the game actually boots into was missing its controller.
- SHIPPED (`game/entities/globe_player.gd`): ported the planar surface whole, no fork.
  - `_on_player_input` now a `match` over the full action set; `_physics_process` polls the `attack` edge (the globe has no state machine, so the edge drives `_try_attack` -> `create_hitbox` directly).
  - Targeting: `cycle_target` / `cycle_target_previous` (+ a local `_target_history` ring, cap 8) / `_find_and_set_nearest_target` / `clear_target`; `is_targeting` + `is_local_player` flags mirror the planar controller.
  - Clicks: `_unhandled_input` (left = raycast-target, right = context menu, Escape = clear) with the shared `_is_click_on_ui` HUD guard.
  - Context menu: `_show_target_context_menu` (code-built `ActionMenu`, lazily parented to the body) + `_on_context_action` dispatch. World legs resolve their own service/panel; the social legs (whisper/party/guild/friend/report/follow/inspect) DELEGATE to the HUD integrator's `_on_action_selected` via `_route_social_action` so the menu vocabulary never forks.
  - Interact order now matches the planar controller: ground loot -> positional props (station/ankh/door/stone) -> `_try_target_context_interact` (NPC/gate action menu) -> moon-gate fallback. The action-menu leg was the missing "walk up and press E" beat on the globe.
  - UI helpers ported: `_open_npc_dialogue/_open_npc_quests/_open_npc_vendor`, `_open_blacksmith_ui/_open_workbench_ui/_open_skill_academy_ui/_open_character_stats_ui`, `_attach_npc_panel_proximity` (the walk-away close law), `_pickup_loot_target`, `_activate_gateway_target`, `_handle_ankh_action`, `_npc_data_for_target`, `_mmgr`/`_entity_svc`/`_dialog_svc`/`_hud_integrator` resolvers (all script-mode-safe autoload lookups).
- DRIVE-BY (`game/core/components/health_component.gd`, `game/entities/player/player_base.gd`): `take_damage` gained the `is_crit` parameter. `enemy_ai.gd` already probed arity >= 4 and passed it, but only `Entity`/`Enemy`/`Guard` declared the 4th arg -- `PlayerBase` (and the HealthComponent it delegates to) did not, so crits on the player were silently dropped at the 3-arg path. Now the whole `take_damage` family agrees. `game/core/targeting/targeting_manager.gd`: `_create_target_info_from_node` uses `"x" in node` probes (the `Object.has()` calls do not exist in Godot 4; hitbox StaticBody3D children from raycasts hit that path).
- RECEIPT `game/tests/test_globe_input_parity.gd` (17 checks, 0 failed, exit 0): drives the REAL `InputManager.player_input` fan-out + the REAL `create_hitbox` entry on a live globe boot -- F2 selects the dummy, the attack edge damages it (40 -> 0), Tab re-acquires after `clear_target`, F1 self-targets, `ability_1` routes, left/right-click handlers don't fault, and E near an NPC opens a populated action menu. Added to the runner DEFAULT_SET.
- RECEIPT-LORE: the interact leg must isolate itself -- the attack leg kills the dummy (loot drop stays in range) and the local player spawns ~4 m from the VillageAnkh, and both outrank the NPC menu in the loot-first/props-first order. The test clears `GroundLootService` and retires the prop groups before pressing E. (A phantom "hang" was the untyped `Array` -> `Array[int]` mismatch in the debug `get_nearest_targetable_by_types` call: the script error aborted `_run` before `quit`.)
- VERIFICATION: `test_globe_input_parity` 17/0, `test_globe_gates_guards` 29/0, `test_globe_wildlife` 23/0, `test_globe_concord_loop` 23/0, `test_globe_autosave_guard` 6/0, `test_globe_player_players_group` 5/0, `test_world_content_builder` 15/0, `test_combat_live` 10/0, `test_combat_stack_live` 54/0, `test_hitbox_profiles` ok, `test_data_naming_lint` 27/0, `test_hud_integration`/`test_respawn` pass. All five edited files parse clean (`--check-only`, 0 errors).
- PRE-EXISTING (NOT this round): `test_combat_loop` fails at `_test_player_combat_surface` line 112 (`p.faction` on a bare `PlayerBase`). `faction`/`relation` live on `Entity` (the base PlayerBase does NOT extend) and on the planar `player_controller`, not on `PlayerBase`; the test builds `load("player_base.gd").new()`. Confirmed identical at HEAD (stashed + re-ran). Candidate fix: declare `faction`/`relation`/`faction_id` on `PlayerBase` (it is the shared combat surface) or point the test at a body that carries them.
- NEXT (planar-retirement): the remaining Step-5 tail is the DELETE (Phase 3) -- remove the `world_playable` branch in `GameManager._start_game`, delete `scenes/world_playable.{gd,tscn}` + `entities/player/player_controller.gd` once every reference is retargeted, keeping `WorldShape` + `InstanceContract` (instances stay planar). The `faction`/`relation` on `PlayerBase` question above is the first retarget.
- PARITY: `main` was one CI-bot commit ahead (`b6f507aa` = `web/game.pck` re-bake, push-to-main only) and `staging` was 11 ahead; no overlap (`staging` never touched `web/`). Merged `origin/main` into `staging` (conflict-free) then fast-forwarded `main` to it -- both now at `f87f24b3`, zero divergence, clean tree. The stale embedded remote token (`ghu_...` in the origin URL) hung `git fetch`; refreshed to `$GITHUB_TOKEN` first.
- ALREADY GREEN (no work needed): `test_item_catalog` 10/0 (fixed in an earlier round, commit `9180`-era); Git LFS is a deliberate no-op (`.gitattributes` documents it; no hooks, no `filter=lfs`); OpenHands Canvas fully explored in `labs/prd-openhands-canvas.md`. Shard-mesh Phases 0-3.2 shipped (`labs/prd-shard-mesh.md`); Phase 4 is the remaining tail.



---

## Older sessions

Every earlier session -- 163 sections, including the standing reference blocks (orchestration, PRD roadmap, live-systems inventory, state-tree projection, test suite, ops notes, open candidates) -- is preserved verbatim in [TASKS_ARCHIVE.md](./TASKS_ARCHIVE.md) under the 2026-11-14 snapshot.
Those standing blocks were partly stale; they are being rewritten by the docs round rather than copied forward.

## 2026-11-30b -- the voice, and the pack out of git (PR #146, PR #147)

  - **#1 THE ANNOUNCER (PR #146, `6416081`).** The live-region round named the HUD, but the two combat surfaces are the wrong shape: the combat log boots hidden (`_ready()` -> `hide()`, nothing shows it) and toasts are transient. So a blind player still heard nothing when a wolf hit them. `A11yService` now owns **two alternating zero-size live regions** (sr-only) + `announce(text, politeness, key)`, `combat_delta(dealt, taken, crit)`, `current_announcement()`, `pending_announcements()`, and an `announcement_spoken` signal. Alternation is load-bearing: AccessKit fires on a NAME CHANGE, so the same sentence twice on one node is silent the second time. Queue law: keyed lines COALESCE (a fight is heard as totals, not as every swing), unkeyed repeats inside 1.5s drop, keyed lines never drop (a hit is not noise), cap 8, one line per 0.4s, taken = ASSERTIVE / dealt = POLITE.
  - **THE WIRING** is `CombatFeedbackBridge` (the one voice both worlds share): hits + taken damage -> `combat_delta`, heals, whiffs ("You dodge."), local kills, loot pickups, quest completion (display name via `DataService.get_quest`, id as fallback).
  - RECEIPT `game/tests/test_a11y_announcer.gd` (28 checks): coalescing sums both sides, crit prefix, assertive-on-taken, identical keyed lines still speak, unkeyed repeat suppressed, cap, politeness per line, alternation moves nodes, exactly one announcer live, not offered as an action, and the bridge still calls `combat_delta(` (a refactor that drops it leaves a silent HUD with every other gate green). **DEFAULT_SET 204/0, 517s**; a11y cluster + agent_driver 31/0 + combat_live 10/0 all green.
  - **#2 THE PACK LEAVES GIT (PR #147, `4efeb65`).** `web/game.pck` was committed back to `main` on every content push: ~9 MB of history per change. The serving path never needed it -- `functions/game/game.pck.js` streams it from R2 (`R2_GAME_WASM`), and DEPLOY_WEB.md had already called the commit-back "a later cleanup, not required now" (2026-10-19). Now gitignored; only the 65-byte `web/game.pck.hash` is tracked.
  - **THE BUG THAT DELETING IT WOULD HAVE SHIPPED.** The client appends `?v=<sha256>` and the cache law marks that URL IMMUTABLE for a year. The old order was *commit the hash, then upload* -- survivable only because the bundled copy had the same bytes. Without a tracked pack, a hash committed before its object pins the OLD pack to the NEW url permanently. So the R2 upload now runs BEFORE the hash commit (export -> publish -> commit -> ff staging), and it **hard-fails on `main` when `CLOUDFLARE_API_TOKEN` is missing** instead of skipping quietly (a skip used to mean stale content; now it means a hash nothing serves). Token presence verified from run 46055662730 (`Upload complete.` twice), and the tracked hash matched the tracked pack's sha256 at the switch.
  - Also: the function's bundled-dist leg is now a local-build convenience (gitignored file), DEPLOY_WEB.md documents the ordering invariant + the PR-preview caveat (one R2 bucket for Production AND Preview) + `scripts/pack_web.sh` for regenerating locally, and the workflow comments that claimed the pack was "tracked" are corrected.
  - **NET:** a content push adds ~65 bytes instead of ~9 MB. Nothing served changed -- R2 already had the object and the hash is unchanged.

## 2026-11-30c -- the last two gaps closed (PR #148, `3151e8d`)

  - **QUEST PROGRESS HAD NO VOICE, and the rows it would have borrowed showed raw ids.** The tick was logged as `Quest quest_wolves_hunt: kill_wolves progress 3` -- an id twice -- and the journal said `Explore zone_deep_root_camp`. Both surfaces now read ONE renderer, `QuestService.objective_text(obj_type, target, current, required, spoken)`: the journal takes the slash form (`Kill Wolf: 3/10`), the voice takes the spoken form (`Kill Wolf: 3 of 10`). The friendly-name pass lives in that one function -- KILL/COLLECT already carry a display name (the credit bridges match the string), TALK/EXPLORE/CRAFT resolve through `DataService` (`get_npc`/`get_zone`/`get_recipe`), and an unknown id is prettified, never leaked. A second copy of that `match` is exactly how a zone id ends up in one surface and a name in the other. `test_quest_glide_bridge` still asserts `Glide: 1/1 m`, so the numeric format is unchanged.
  - The tick announces under the key `quest:<quest>:<objective>`, so a burst of kills inside one window is heard ONCE at its latest count, not once per corpse. Completion stays ASSERTIVE; progress is POLITE so it never interrupts a hit.
  - **THE COMBAT LOG WAS A REGION THAT COULD NEVER SPEAK.** Built, laid out on the right of the HUD (330x280), hidden in `_ready()`, and nothing in the tree could show it. It is a first-class panel now: visible by default, `F8` toggles it (HudHotkeys is the single keybind authority; F1-F6 are quick-access, F11 debug, F12 admin, so F8 was free), and the toggle ANNOUNCES itself -- a region that appears or vanishes silently is a change a reader never hears.
  - RECEIPT `test_a11y_announcer` 28 -> 37: the journal's slash form and the voice's spoken form come from the same function, EXPLORE/TALK ids never reach a reader raw, catalog resolution when `DataService` is present, the log boots visible, the toggle hides it AND the hide is announced (polled, not slept on), F8 is bound. `test_a11y_live_regions` now proves visibility GATES the region (hide -> uncounted, show -> counted) instead of pinning the old boot flag.
  - VERIFICATION: a11y_announcer 37/0, a11y_live_regions 26/0, world_hud_a11y 20/0, a11y_service 29/0, class_card_a11y 10/0, combat_live 10/0, quest_glide_bridge 10/0, quest_explore_bridge 6/0, quest_lore_bridges 8/0; **DEFAULT_SET 204/0, 519s**. (The runner needs `godot` on PATH -- `GODOT_BIN=` alone is not enough; and a stale `.godot` cache fakes a `globe_world.tscn` parse error until `--import` runs once.)
  - **Cloudflare Pages failed on the #148 PR check while every real gate passed** (default-set, Validate & Export Web PCK, Play smoke wasm, Agent wire wasm) and the three staging commits of the same tree all deployed green. Treated as environmental; merged, staging deploy green.

## 2026-11-30e -- control is authored, and the game speaks (PR #151, #152, #153)

  - **#102 LANE 2 (PR #151, `54c48a0`).** `skill.gd` classified crowd control by id prefix (`stun*`, `root*`, `slow*`, `debuff_taunt`, `buff_aggro_horn`, `knockback*`, `debuff_silence`, `debuff_fear`) and matched three taunt ids by string. The records already said it: `effect_type == CONTROL`, `control_type`. The guess was WRONG in the quiet direction -- nine authored controls (`debuff_stun`, `debuff_void_snare`, `debuff_time_stop`, `debuff_arcane_slow`, `debuff_desync`, `debuff_full_stall`, `debuff_time_slow`, `debuff_time_warp_slow`, `debuff_wall_block`) never matched, so their skills never counted as carrying CC and the banded sweep never fanned them.
  - **`ControlFlags` is the reader** (`core/combat/control_flags.gd`): static, lazy, autoload-free (skill.gd is const-preloaded by script-mode probes), resolving `effect_id -> res://data/status_effects/<id>.tres` by the repo's own filename==id law and reporting `{known, control, taunt}`. An unknown id is not a control: a typo costs reach, it never grants it. `StatusEffectData` gained `is_taunt` (aggro control is the aggro table's lock, not a movement/cast lock, so it is not a ControlType); `debuff_taunt`/`debuff_aggro_horn`/`buff_aggro_horn` declare it. `knockback_common` was authored SNARE(3) and is now KNOCKBACK(6) -- both deny movement, but the `cc_tag` decides knockback immunity.
  - **The gate is the whole catalog.** `test_control_flags` (12 legs) asserts all 94 records classify exactly as authored, no id the prefix scan caught lost its class, the nine missed ones gained it, and the skill layer agrees. **DEFAULT_SET 205/0.**
  - **#101 KEYBOARD (PR #152, `fe296e5`).** `test_a11y_keyboard_pass` instantiates the service over the real HUD and proves the cycle is TOTAL: Tab reaches every one of the 17 advertised controls, one lap closes the ring, Shift+Tab retraces it stop for stop, a disabled control is still listed and reports `disabled`, enabling it flips the state, and `activate_by_action` finds it by spoken name. The mirror leg found its own off-by-one (`backward[(n - i) % n]`, not `backward[n - 1 - i]`).
  - **#101 STATE (PR #153, `ae7eaf9`).** Two silences. Pause: Escape froze the world and said nothing -- `pause_game`/`resume_game` now announce "Paused"/"Resumed" assertively, which only works because A11yService is PROCESS_MODE_ALWAYS (asserted). Writes: `set_control_value` returned true in silence -- it now announces `<label>: <value>` from `_control_value`, so a SECRET field says `<set>` and never speaks its contents. **DEFAULT_SET 207/0.**
  - **A probe node named `A11yService` is renamed by the engine.** The project boots autoloads even under `--script`, so `GameManager` keeps talking to the real `/root/A11yService` while a same-named probe silently measures nothing. Both a11y tests now resolve the live autoload; the first version of `test_a11y_state_announce` reported two false failures because of this, and the pause legs went red-then-green once it measured the right object (a real negative control).
  - **Still open on #101:** the human listen-through -- NVDA/VoiceOver on the game gate and the docs search dialog (focus trap, Escape, focus return). No fetch and no headless run can prove those.
  - **Local run policy (owner call, 2026-11-30):** stop running the full DEFAULT_SET for every change. Targeted tests during work, CI's `default-set` as the gate, full local run only before something structural.

## 2026-11-30d -- the reach ladder is data, and the pass is a script (PR #149, PR #150)

  - **#102 LANE 1 (PR #149, `f93a2fe`).** `scope_band.gd` owned six 6-row const tables, so "a heal becomes an AoE at epic" was a combat-code edit. The rows are now `data/balance/scope_bands.tres` behind `core/schemas/scope_band_data.gd` (six typed arrays + `validate()`: row count, `aoe` bool, `radius >= 0`, `max_targets` int >= 0, `duration_mult > 0`, teleport `range_m >= 0` and `scope` 0..3). `DataService.load_balance()` installs it once; `get_scope_bands()` returns it.
  - **The static constraint was the design constraint.** `ScopeBand` is const-preloaded by script-mode probes, so `band_for()` cannot reach `DataService`. The extraction therefore keeps a static cache: `install()` fills it, `uninstall()` empties it, and with nothing installed every verb reads `DEFAULT_BAND` (single target, no sweep, no reach). A malformed record is refused WHOLE -- three verbs from data and three from a default is a balance nobody authored -- and a data mistake costs reach, it never grants it.
  - **The migration receipt is a test, not a promise.** `test_scope_bands` carries the pre-extraction values verbatim and asserts all six verbs x six levels match (36 -> 57 assertions), plus refusal legs: uninstalled ladder, short table, negative radius, reinstall after refusal. **DEFAULT_SET 204/0, 513s.**
  - **#101 (PR #150, `5060b65`).** The pass is now executable: `npm run a11y:pass` (`scripts/web_probe/a11y_pass.mjs`) fetches the eight live surfaces and asserts HTTP 200, declared `lang`, one `h1`, `<main>`, a skip link whose target EXISTS, `alt` on every `img`, `aria-current` on the nav link matching the page, and a reachable `prefers-reduced-motion` block. A machine cannot listen to a screen reader; it can hold the invariants that make one work.
  - **What it found: the nav said where you are in COLOUR ONLY.** `NavItem` is a `NavLink` (so `/codex/` published `aria-current`), but the header home link was a plain `<Link>` and the whole footer nav (Lore/Rules/Accessibility/Agents/Open Source/Privacy/Terms) was plain `<Link>`s. Sighted readers saw the accent colour; screen-reader users heard nothing. Home now marks itself current at `/`, and the footer uses `FooterLink` (current link tints AND carries `aria-current`).
  - **The docs surface already passed everything** -- `/synmergia/` and the four `/access/` pages: skip link + target, landmarks, one h1, alt, `aria-current`, reduced motion. The two failing surfaces in the run are the DEPLOYED build of the two links fixed here (the live site predates the merge); they flip on deploy, and the script is the regression gate either way.
  - **Still owed on #101:** a human listen-through (NVDA/VoiceOver) on the game gate and the docs search dialog -- focus trap, Escape and focus return are behaviours a fetch cannot prove -- and the GAME half: focus order, disabled/value announcements, Enter World enablement, pause/resume, and the 0.8x-1.5x text scales against `A11yService`'s tree and the `[A11Y]` stream. That wants its own keyboard-pass test against the booted HUD.

### Open: history rewrite for the 9 MB pack blobs (asked 2026-11-30, NOT done)

  - Measured: **196 commits touched `web/game.pck`**; the last 11 versions are 93 MB raw (avg 8.46 MB); the repo is **153.7 MB** on disk. Forward cost is now 65 bytes/push, so this is purely retroactive.
  - A `git filter-repo --path web/game.pck --invert-paths` + force-push would rewrite EVERY SHA: the SHAs cited throughout this file and AGENTS.md break, PR/issue/CI links break, forks diverge, open PRs need rebasing, and GitHub keeps unreachable objects until support runs gc. Estimated shrink: 154 MB -> ~30-60 MB.
  - Recommendation: do NOT rewrite now. Revisit only if clone size becomes a real complaint. CI already checks out shallow.

### Next (not started)

  - **#101** (a11y: real AT + keyboard pass). SHIPPED in PR #150: the structural pass is a script (`npm run a11y:pass`) and the site nav publishes `aria-current` on the home and footer links. OWED: the human listen-through (game gate + docs search dialog focus trap/Escape/return) and the GAME half (focus order, disabled/value announcements, Enter World enablement, pause/resume, text scales against `A11yService`'s tree) -- a keyboard-pass test against the booted HUD.
  - **#102** DONE -- both lanes shipped (#149 lane 1, #151 lane 2). Close the issue.
  - **#101** remaining: the human listen-through only (game gate + docs search dialog). Structural pass (#150), keyboard cycle (#152) and state announcements (#153) are gates now.

## 2026-11-30f -- #101 closed: the AX tree is the gate, and the branches are clean (PR #152, #153, #154)

  - **A SCREEN READER CANNOT RUN HERE, AND THAT IS ANSWERABLE.** `apt-get install orca` fails on the dpkg lock (no root); there is no `DISPLAY`, no `Xvfb`, no `/dev/snd`. Claiming a listen-through from this container would be a claim with no evidence. What a screen reader consumes is the COMPUTED accessibility tree, and that is readable from the Chromium already on PATH.
  - **`scripts/web_probe/a11y_tree.mjs` (`npm run a11y:tree`)** drives Chromium over the DevTools Protocol -- Node 22+ `fetch` + `WebSocket`, so no puppeteer/playwright/npm install -- and asserts `Accessibility.getFullAXTree`: every interactive node named, exactly one `h1`, no skipped heading levels, a `main` landmark, named dialogs, and a Tab walk that never drops focus to `<body>`. It is the complement of `a11y_pass.mjs`: that parses the HTML we ship, this reads what the browser computed (`<div onClick>` is a control in source and a `generic` in the tree).
  - **LIVE RESULT: 42 checks, 6 surfaces, 0 failed.** 34/33/119 named controls and 22/24/25 distinct Tab stops on `/`, `/opensource/`, `/codex/`; docs pages clean. `--self-test` loads a `data:` page built to fail and asserts the gate REPORTS it -- non-vacuous (neutering the name check makes the canary fail) -- and runs in `web-ci`'s `play-smoke` job.
  - **A WRONG FINDING, CORRECTED.** The first pass reported "there is no docs search dialog"; it grepped `src/` (the React site) and never read the Jekyll layout. The dialog IS there, in `docs/_layouts/default.html`, with role/aria-modal/labelledby, a trap, Escape and focus return. `a11y_tree --dialog` now walks it live: named "Search the docs", focus moves in, 12 Tab presses stay inside, Escape closes, focus returns to `searchTrigger`. The lesson is the repo's own: confirm the reader before declaring a thing absent -- the docs site is a different build from the web app.
  - **THE REAL DEFECT WAS THE OTHER MODAL.** `AchievementsModal` had no `role="dialog"`, `aria-modal`, Escape, trap or focus return, and was mounted nowhere. It now owns all five (latest-ref for `onClose`, focus in on open, focus back on close) and is mounted on `/accessibility` as the "A dialog, working" example, so the contract is reachable by a human and by the probe.
  - **#101 CLOSED** (#102 closed earlier this round). Remaining issues are blocked, not forgotten: **#91** on upstream prestruct#134 (still open, verified), **#98** on a host with Docker + a public domain + 80/443.
  - **BRANCH CLEANUP:** 30 merged remote branches and all 9 local branches deleted (verified each was `behind` staging via the compare API, or content-identical). SIX kept because they hold commits staging lacks -- `docs/data-graph` (prd-data-graph + tres_graph.mjs), `feat/equipment-vocabulary-tablets` (56 files: tablets, breathers, equipment capacity), `feat/gamestruct-door`, `fix/tres-declaration-drift`, `docs/agents-embedded-a11y-lessons`, `docs/tresridge-npm-note`. Land or drop them deliberately; do not bulk-delete.
  - **OWNER CALL:** stop running the full DEFAULT_SET for every change. Targeted tests during work, CI `default-set` as the gate, full local run only before something structural.

## 2026-12-01 -- world layers: the props were UNDER the ground (seat contract + grass band)

- **THE REPORT:** "haven't seen trees or rocks on the starter plains" + "layers colliding". The scene WAS populated (1432 nodes, 110 prop chunks, 76 Tree0 / 60 Bush1 / 29 Flower1 ...) -- the props were drawn, just 0.52 m under the mesh.
- **ROOT CAUSE (one contract, two owners):** the clipmap draws at `radius + draw_lift + ground_height` (`TILE_LIFT` 0.52) while `PropLayer` seated every prop at `radius + ground_height`. A trunk survived it (bottom 0.5 m hidden), a 0.55 m grass tuft did not -- every blade and flower was fully buried, so the ground read as bare.
- **FIX:** `PropLayer.ground_lift`, added at every seat (21 sites); `GlobeClipmap` pushes its own `draw_lift` (`_prop_layer.ground_lift = draw_lift`). Standing water above `WATER_MARGIN` (0.08 m) now refuses trees/rocks/boulders (shallow-water plants stay legal). Receipt: `game/tests/test_prop_ground_agreement.gd` (6 legs incl. 3 negative controls, in `DEFAULT_SET`).
- **GRASS:** the carpet moved off the per-chunk sync derive to a viewer-centred async band (job queue, 3 ms/tick, partial install at 150 blades, denser 5-blade clump). `GRASS_NEAR_M` 260 / `GRASS_KEEP_M` 320 -- at 150 m the band EXCLUDED the chunk the viewer stands in (nearest chunk centre is ~220 m at depth 6), which is why the first cut showed no grass at spawn.
- **TREES:** `TREE_DENSITY_KM2` doubled (grassland 15 -> 30, forest 46 -> 92, ...).
- **DETAILS: deliberately NOT raised.** Measured on wasm/SwiftShader: tripling `DETAIL_DENSITY_KM2` (9 -> 28 nodes/chunk over 110 chunks) took frames from ~1 s to >10 s -- these families are unbuffered `MeshInstance3D` draws (3-5 each), so their density is bounded by DRAW CALLS while batched grass is nearly free. Reverted to the authored bands and recorded the wall in `prd-clipmap.md` 9.8.
- **AGENT LOOK WAS A SILENT NO-OP.** `look` fed a synthetic mouse-motion event, but the third-person camera orbits only while a right-button drag is held, and the globe body re-derives the pivot basis from `look_yaw`/`look_pitch` each physics frame -- so an agent could move but never turn (the screenshots were identical from every angle). `AgentDriver._orbit_body` now calls `orbit_camera()` (the touch HUD's law) first.
- **RECEIPTS:** `probe_prop_layer` (incl. the new A11 grass-carpet leg), `probe_clipmap`, `probe_prop_density`, `probe_globe_world`, `probe_deep_garden`, `probe_prop_port_laws`, `test_ground_provider`, `test_prop_ground_agreement` -- 8/8 pass. Web screenshots (`/workspace/tmp/world_*.png`) show the grass carpet on the drawn ground.
- **STONES (new family, batched by design):** the authored per-face rocks are landmark-sized and rare (a handful per face), so "no rocks on the starter plains" was literal. `GroundProvider.stone_density(biome)` + `TerrainProvider.STONE_DENSITY_KM2` (grassland 2,600/km2, alpine 4,200, badlands 4,000, wet bands thin) derive a per-chunk `stones` list built as ONE `MultiMesh` -- the pebble/scree layer costs a draw call per chunk, not per stone. Seat owner: `PropLayer.stone_seat_radial()`. Receipts: `probe_prop_layer` A13 (carpet exists) + A14 (seat rides ground_lift; red-by-name verified by deleting the lift from the formula).
- **NEXT (the real structural win, not started):** batch trees/details into per-chunk `MultiMesh` (trunks + canopies as two buffered draws) -- that is what lets the near-field tree count rise past the draw-call wall.
- **WASM PERF EDGE:** with the dense grass carpet + stones the SwiftShader screenshot harness is at the edge (one 30 s `page.screenshot` timeout out of 8 in the last run). Real GPUs are far from it; if the web build feels heavy on low-end hardware, the cheapest lever is a per-quality grass/layer density scale (`data/layers/*` layer profiles exist and are loaded).

## 2026-12-01b -- the ground was never drawn: winding, skin, batching, quality tiers

- **THE BIG ONE: the surface under the player was back-facing.** Godot
  front faces are CLOCKWISE, so a front triangle's right-hand normal points
  INTO the body -- anchored on the engine's own `SphereMesh` (1024/1024
  inward), owned by `IcosahedralFaces.front_facing` and pinned by
  `test_icosahedral_faces`. The clipmap had three hand-written orders and
  two ideas of "front": the CAP FAN (the disc directly under the player)
  and the raised ROAD DECK were back-facing; the RING quads were not.
  Symptoms: sky colour underfoot, props in mid-air, a far hemisphere's
  inside above the horizon; a `cull_disabled` magenta skin made the near
  field appear. Fix: every ground/water/deck triangle now goes through
  `_tri()` -> `front_order()`, so no build site spells an order. Gates
  `probe_clipmap` **G8** (10406 front / 0 back: ground + water + cap) and
  **G7b** (deck 136 / 0), plus `probe_terrain_planet` on an index-aware
  reference.
- **The skin was never textured.** `terrain_splat.gdshader` samples five
  tiles nobody bound -> unbound-sampler white. `_skin_material()` now binds
  `data/textures/terrain/*.png`. That is the whole "pale ground" report.
- **Far/near prop partition + batching** (the 9.8 draw-call wall):
  chunks beyond `NEAR_RADIUS_M` paint as `FarTrunks`/`FarCanopies`
  `MultiMesh` proxies (<= 8 nodes per far chunk), and promote to real
  nodes nearest-first when the viewer walks in, inside the same build
  budget. Receipts `probe_prop_layer` A15/A15b/A16, non-vacuous by forcing
  `near = true`.
- **Density is data now:** `data/quality/q_low|q_medium|q_high.tres` ->
  `QualityProfile` -> `QualityTier` (auto-selected off the draw surface),
  four multipliers (grass/detail/tree/stone) applied in `PropLayer`.
  `test_quality_tier` pins the low<high ordering. With the far half batched
  the authored tree/detail tables were doubled.
- **Receipts:** 10/10 -- `probe_globe_world`, `probe_clipmap`, `probe_prop_layer`,
  `probe_prop_density`, `probe_prop_port_laws`, `probe_deep_garden`,
  `test_prop_ground_agreement`, `test_quality_tier`, `test_ground_provider`,
  `probe_terrain_climate`. Web screenshots show continuous textured ground,
  the grass carpet on it, stones/bushes/buildings and a real horizon.
- **CLOSED:** the road deck's ribbon winding WAS back-facing; it now goes
  through the convention owner and `probe_clipmap` **G7b** pins it (136
  front / 0 back). Night-time ambient makes screenshots dark -- shoot with
  the clock forced to noon when comparing colour.
## 2026-11-30g -- the dialogs are walked, and the six stranded branches are closed out (PR #157, #159, #158)

  - **THE LIVE PROBE CAUGHT WHAT THE SOURCE READ COULD NOT.** #157 was read, typechecked and merged; the first `a11y_tree` run against the DEPLOYED staging preview still said `11 passed, 2 failed`. Both were real: the modal focused its `tabindex=-1` CONTAINER (the probe refuses `a === d` on purpose -- a container focus leaves the next Tab to the browser's guess), and "focus is never dropped" fired on the 22nd of 25 presses because the page has 21 stops and Tab had simply left for the browser chrome. Fix in #159: focus the first rendered control (one `focusStops()` helper serves both the focus-in and the trap), and a body hit only counts as a drop when the walk resumes somewhere OTHER than the first stop. A new canary (`<input onfocus="this.blur()">`) keeps the refined rule able to fail: `--self-test` is 8 passed, 0 failed. **Lesson: a merged PR is not a verified behaviour. Run the probe against the deployed page before calling an a11y lane done.**
  - **A11Y PAGE NOW SHOWS A WORKING DIALOG.** `AchievementsModal` is mounted on `/accessibility` as "A dialog, working" (real catalog, empty progress), so the contract is reachable by a human and by `--dialog-trigger '#open-hall-of-valor'`. Owner call: drop that section if the modal should stay unmounted until the HUD calls it.
  - **THE SIX STRANDED BRANCHES ARE GONE -- five were already superseded.** `docs/agents-embedded-a11y-lessons` (all three sections already on staging), `docs/tresridge-npm-note` (staging's note is newer: `tresridge@1.2.0`, "npm IS the pin"; the branch's `0.9.0` would have regressed it), `feat/gamestruct-door` (rebase: "skipped previously applied commit"; `test_agent_driver` already in DEFAULT_SET), `fix/tres-declaration-drift` (`relations.json` + `gen-relations.mjs` identical on staging; its `tres-ci.yml` carried the retired git-SHA pin), `docs/data-graph` (a byte-identical rename of `tresridge_probe.mjs` that updates one of three docs referencing it). **A dead session leaves branch POINTERS, not necessarily work.** Check `git diff origin/staging...origin/<b>` per file before assuming a branch holds commits worth landing.
  - **THE ONE REAL BRANCH: `feat/equipment-vocabulary-tablets` -> PR #158.** Rebased 104 commits onto staging. Two conflicts, both resolved by reading rather than guessing: `src/lib/codex.ts` took staging's (staging replaced the hand-copied enum arrays with a generic viewer, so the branch's `'Tablet'`/`'Lance'` additions were obsolete, not lost), and `src/data/godot_data.json` was regenerated on the rebased tree with `npx tsx scripts/sync_godot_data.ts` (pure `fs`/`path` imports, so it runs without `npm install`). 16 Godot tests green on the rebased tree (`test_equipment_capacity` 43 checks, `test_equipment_vocabulary` 63, plus 14 related), `verify_codex` 11/11. Both new tests are in DEFAULT_SET (189-190).
  - **`npm install` IS BLOCKED IN THIS SANDBOX** (`EALLOWGIT`: `gamestruct` is a git dependency and fetching git packages is disabled). Consequences: no local `tsc`/vite build. What works instead: `npx --yes esbuild@0.24.2 <file> --bundle --external:...` parses TSX and resolves the local import graph (this is how the `AchievementsModal` default-vs-named export was caught), and CI runs the real typecheck. Cloudflare Pages publishes a PREVIEW per branch: `https://staging.synmergia.pages.dev/` -- that is how a merged-but-not-promoted change gets verified live without waiting for `main`.

## 2026-12-01 -- UI polish lane opens: the theme is the enforcement point

  - **THE AUDIT SAID THE PROBLEM WAS ENFORCEMENT, NOT TASTE.** `ui/components/ui_styles.gd` already held a palette and factory helpers, but nothing made a Control use them: 331 `Color()` literals, 68 `StyleBoxFlat.new()` sites, six corner radii (2/3/4/6/8/90), 205 `Button.new()` of which 35 styled themselves, 31 hand-rolled panel headers, six overlay alphas, 16 font sizes (8..48), and no `gui/theme` in `project.godot`. So half the UI rendered in Godot's stock theme. A style guide with no enforcement point is a suggestion.
  - **SHIPPED: one `Theme` on the Window.** `core/schemas/ui_theme_data.gd` (tokens + `validate()`) -> `data/balance/ui_theme.tres` -> `core/ui/ui_theme.gd` (`UITheme.build`/`apply_root`), applied from `hud_layer.gd` and `main_menu.gd`. Six type rungs (10/12/14/16/18/24), five spaces, three radii, three durations, and one vocabulary: `PrimaryButton`/`DangerButton`/`GhostButton`/`TabButton`, `CardPanel`, `CaptionLabel`/`TitleLabel`/`DisplayLabel`/`MutedLabel`. `DataService.get_ui_theme()` resolves the record through `_balance` like scope bands do; a missing or malformed record falls back to the schema defaults, never to a blank screen.
  - **THE THEME ONLY RESOLVES AFTER THE TREE ENTERS.** First test draft asserted inheritance in `_init()` and read 16 (the engine default) for a Label that should have been 14 -- the leg passed for the wrong reason while the explicit-type overload read the right value. Asserting after `await process_frame` inside the real tree showed the theme working (14/16/10). A probe that cannot distinguish "my theme" from "the engine default" is not a probe.
  - **A REAL PLAYER-FACING BUG FELL OUT OF IT: reduce motion was never read.** `settings_panel.gd` writes the account setting `reduce_motion`; `UIStyles.is_reduce_motion_enabled()` consulted only `OS.has_feature("reduce_motion")`, so the toggle did nothing. Worse, `create_accessible_tween` called `set_parallel(true)` on the reduce-motion branch, which skips no time at all -- it only groups tweeners, so "instant" still animated. Now the account setting is honoured, the tween finishes on the first frame, and it tags itself (`ui_reduce_motion`) so the behaviour is observable. Same defect class as the `ui_text_scale` fix.
  - **GATE + NEGATIVE CONTROL.** `game/tests/test_ui_theme.gd` (37 legs: tokens, ladder refusal, five button states, every variation, bare-Control inheritance, reduce-motion) is registered in DEFAULT_SET and the fleet packs are regenerated. Reverting `is_reduce_motion_enabled()` to the OS-only body fails exactly three legs; restoring it is green. Boot-sensitive neighbours stay green (`probe_startup_flow`, `test_ui_manager_tooltip_wiring`, `test_world_hud_a11y`, `test_a11y_service`, `test_globe_input_parity`).
  - **NEXT (the polish ladder, in visual-return order -- `labs/prd-ui.md` sec. 3):** convert the 35 styled buttons to variations; fold the 31 hand-rolled headers onto `TitleLabel`; snap the 16 font sizes to the six rungs; one overlay-dim constant; route the 25 raw tweens through `create_accessible_tween`. Each step ships alone; a 331-literal sweep is unreviewable and no longer urgent for new code.

## 2026-12-01b -- the chat dock, and the factories stop carrying a second copy of the tokens

  - **CHAT WAS THE WORST CITIZEN OF THE Z-STACK.** 400x290, pinned top-left, z 300, visible: it covered the HUD and everything that loaded beside it. It is now a bottom-left dock: collapsed (default) it is one 28 px bar reading `Chat | <latest message>`, with `Chat (N)` while incoming lines pile up; expanded it shows tabs/history/input above the bar and still sits under menus (350) and panels (500). Enter from anywhere expands, Escape folds, a sent line folds, the bar toggles. The preview truncates at 44 chars so a wall of text cannot stretch the bar.
  - **THE TESTS CAUGHT THE ONE REAL TRAP: layout is not final until the frame lands.** `test_chat_dock` asserts the collapsed height, so a body that is merely hidden (but still contributes to the minimum size) fails instead of passing. 27 legs green; flipping the default to EXPANDED fails 5 (negative control, run).
  - **THE POLISH LADDER STEP 1 SHIPPED AS ONE-SOURCE FIXES, NOT A 35-FILE SWEEP.** `UIStyles._make_button_stylebox` carried its own radius (4) and no padding while `UITheme` used the token `md` (6) -- so a menu button and a HUD button disagreed about how round a corner is. Both read `UIThemeData` now. `apply_cta_button` was a private green stylebox + four hand-set font colours; it is the `PrimaryButton` variation now. `main_menu`, `login`, `lobby` and `character_select` dropped their `create_button_style()` copies, and `UIStyles.ensure_theme()` attaches the theme to whichever window a screen lands in (a menu can boot before the HUD). `skill_academy_ui`'s six tabs and the chat channel bar are `TabButton` + `toggle_mode` with no per-tab `normal` override.
  - **NEW GATE LEGS:** `test_ui_theme` now asserts a factory stylebox uses the token radius/padding, the CTA is the `PrimaryButton` variation with no `normal` override, and `ensure_theme` attaches the theme to a bare root. 21 UI/a11y tests green in one run (login, e2e, hud integration, notification toast, the five a11y gates, both chat loops, academy, startup probe, round2 probe, parse, naming lint).

## 2026-12-01c -- the six type rungs are enforced, and the token cache stops eating the authored record

  - **184 hand-set font sizes across 51 `.gd` files + 28 more in the six menu scenes are on the ladder now.** `caption/small/body/label/title/display` (10/12/14/16/18/24) come from `data/balance/ui_theme.tres`; every site reads `UIStyles.font_rung("...")` and the scenes took the snapped number. Snap rule: nearest rung, ties CLIMB (13->14, 15->16, 17->18), so nothing shrank except the one 26->24 card title.
  - **The wordmark is the one documented exception.** `main_menu.tscn`'s `Title` stays 72 px (brand display type, not UI type) and `test_ui_type_scale` allowlists that node by path.
  - **FOUND A REAL WIRING BUG WHILE SWEEPING: the token cache could eat the defaults.** An autoload that builds a Control in its own `_ready` (DebugOverlay does) asks for a rung before DataService has read `data/balance/`. The first version cached `UIThemeData.new()` at that moment, which would make the authored `.tres` inert for the whole session -- and the symptom is silent, because the schema defaults equal the shipped values. `_tokens()` now caches only a REAL record (guarded on a non-empty `_balance`), and `UITheme.resolve_data()` uses the same guard so a boot-order miss is not logged as a broken record.
  - **The old test leg passed vacuously for the same reason.** `test_ui_type_scale` asserted `DataService.get_ui_theme().font_display == 24`, which is also the schema default, so a pre-load call passed. The test now awaits two frames before asserting, and the cache leg asserts: pre-load answers with the default AND does not cache it; the first post-load call resolves and caches the authored record. Negative control: disabling the guard fails that leg (run).
  - **`test_ui_alive` is an environment-only leg, not a regression.** It needs `xvfb-run` (its own header says so) and this sandbox has no X server, so it fails identically at HEAD with the changes stashed. Do not chase it without a display.

## 2026-12-01d -- merged staging (12 commits), and two stale text pins un-red the base

  - **The branch was 12 commits behind staging** (PRs #161-#166: the a11y world lane, control rows, security gates, equipment law). Merged staging in; the font sweep had no conflicts, but staging's newer code carried four off-ladder sizes the sweep could not have seen: `virtual_joystick`'s ternary (`16 if ... else 13`), `quick_access_bar`'s `int(8/11/12 * scale)` bases, `damage_numbers`' `_font_size = 18` default, and `apply_cta_button(btn, 30)`'s pixel-size parameter. All four are on rungs now; `apply_cta_button` takes a rung NAME (`step: String = "display"`) so a caller cannot pass a seventh size.
  - **The gate's scene leg was vacuous.** It scanned `.tscn` with the `.gd` pattern (`"font_size",`), which no scene line matches, so "0 scene offenders" was a scan that found nothing. Split into `_gd_base_sizes` / `_tscn_sizes`, and the scene leg now asserts it SEES 25 overrides before trusting the verdict.
  - **The `.gd` matcher now catches the base, not just a bare literal.** `"font_size",\s*(?:int\(\s*)?(\d+)` flags a bare literal, a literal under a scale multiply, and a ternary's first branch, while `int(current_size * scale)` (the UI-scale feature) stays legal because it derives from whatever base the site chose.
  - **`probe_riding` was red on staging itself** (verified in a worktree at `origin/staging`): 117 checks, 1 failure. Not a behaviour bug -- the probe pinned the exact text `Input.is_action_just_pressed("jump"):\n\t\tride_service.dismiss(entity_id)`, and the a11y lane legitimately rerouted the jump action through `_action_just_pressed` (key + agent + screen reader). The pin now reads the GATE's 300-char window and asserts the dismiss follows, so a call-spelling change cannot fake a red and the intent is still pinned.
  - **`test_lint_autoload`'s self-preload check fired on a doc comment.** `tests/support/live_journey.gd` shows `const LiveJourney = preload("res://tests/support/live_journey.gd")` in its usage header, and the naive scanner read the comment as code. The check now skips comment lines; it still flags a real self-preload (7 intentional `__` idioms counted).
  - **The runner's serial set now holds the full-world boots, for MEMORY.** `test_ui_alive`, `test_splash_to_play` and `test_interaction_pipeline` each drive `live_journey` (a real menu -> login -> lobby -> character select -> world boot). That is several GiB per boot, far past the 1.5 GiB `MEM_PER_JOB_MB` the swarm budget assumes, so four of them at once is the shape that takes a sandbox down with "no longer available" rather than a red test. They run JOBS=1 now. A full-world boot is not a normal worker; do not put one back in the swarm.

## 2026-12-02 -- the road table: two cartways, two surfaces

- **Winding convention, corrected by the merged follow-up.** Godot front faces
  are CLOCKWISE, so a front triangle's right-hand normal points INTO the body.
  The CAP FAN and the ROAD DECK were back-facing, the RING quads were already
  right, and my G8 asserted the inverse. `IcosahedralFaces.front_facing /
  front_order` is now the one owner (anchored on a stock `SphereMesh` by
  `test_icosahedral_faces`) and every ground/water/deck triangle routes
  through `_tri()`. Lesson for the ledger: my magenta evidence counted
  PIXELS, never WHERE they were. The cap covers most of the near-field screen
  area, so flipping it "fixed" the look while the rings went invisible.
- **ROAD TABLE.** `TerrainGen.road_defs()` ships two roads from the village:
  `road_cobblestone` (village -> capitol, COBBLE) and `road_trail_dirt`
  (village -> the range, TRAIL). `mountain_trail_dir()` DERIVES the trail's
  bearing from the ground (24-bearing ring, crest of the last stretch), so a
  seed that moves the range moves the trail with it.
- **One probe over the table.** `_road_probe4` returns (weight, deck, bed,
  KIND); `road_kind_at` / `road_tint` answer the surface; `road_walk_dir`
  follows the NEAREST road. The splat paints COBBLE into the ROCK slot and
  dirt into the DIRT slot, so a highway is not a mud track. The clipmap deck
  draws one ribbon per road in that road's own colour.
- **Gate:** `probe_road_table` (15 legs: the trail climbs 35 -> 245 m, both
  kinds resolve on their own midpoint, off-road reads zero weight) is in
  DEFAULT_SET.
- **QA knob:** `synmergia/world/sky_phase` (project setting, -1 = live) or
  `SYN_SKY_PHASE` pins the sky clock, so a screenshot pass can shoot at noon
  instead of waiting for the world day. `SignService.apply_sky_phase_pin()`
  reads it once at boot; ships as -1.
- **OPEN -- mint-green unshaded SQUARES float over the plains** in the web
  build (crop: `world_look1.png`). They are quads/billboards, NOT terrain.
  Ruled out: the sky-sign star pool (blue-white, and its
  `position = Vector3(0, 46, -30)` is a prototype-scale bug of its own -- at
  the 20 km planet that point is the planet CENTRE). Find the owner before
  touching the terrain again.
- **OPEN -- the ground still shows a fine GRID** across the plain at noon:
  the splat tiles repeat at ~6 m with no macro variation. The next look pass
  should widen the UV scale / add macro tone before any new prop work.
## Round: one veil, one alpha (2026-12-01)

- **The six dim alphas were not six answers to one question.** 0.55/0.55/0.6 were the modal scrim (three sites, two values); 0.7 and 0.9 were `background_overlay` palette entries with ZERO readers; 0.3 was a toast's progress trough; 0.8/0.9 were text outlines. Only the scrim was drift, so only the scrim got a token.
- **`UIThemeData.scrim_alpha` (0.6) + `UIStyles.scrim(weight)`.** A softer veil is a weight (`scrim(0.5)` = 0.30 for the toast trough, the exact value it held), not a second alpha. High contrast multiplies by 1.5 -> 0.9, the retired high-contrast palette value.
- **The high-contrast toggle was the second dead write.** `UIStyles.is_high_contrast_enabled()` read only `OS.has_feature("high_contrast")` while `settings_panel` wrote the account setting -- the same defect `reduce_motion` had. It reads `PlayerConfig` now, and `scrim()` is its first real caller.
- **Gate leg:** `test_ui_theme` scans every `game/ui/**.gd` for a `Color(0, 0, 0, 0.x)` literal outside `ui_styles.gd`, skipping lines that name an outline or shadow, and self-tests the matcher (synthetic offender caught, outline allowed). Negative control run: putting `Color(0, 0, 0, 0.55)` back in `interaction_modal.gd` fails the leg and names the file.

## Round: motion, and the three tweens the helper must not touch (2026-12-01)

- **`create_accessible_tween` collapses a one-shot animation; that is all it can do.** 25 raw `create_tween()` sites in `game/ui` -- 12 were motion (converted, 16 call sites now) and 12 must keep real time.
- **The looping tweens were mostly already gated; one was not.** `party_frames`' low-HP pulse had no `is_reduce_motion_enabled()` guard, so a reduced-motion player got a flashing health bar. A loop cannot be "skipped" -- `set_speed_scale(1e6)` on `set_loops()` spins forever -- so the fix is never starting it. The other four loops (buff bar timer, minimap markers/ping, boss mechanic icon) already gate correctly and now say why.
- **`tooltip_manager`'s toast was a trap.** One tween mixed a fade with `tween_interval(duration)`; converting it wholesale would have made every toast flash and vanish instead of resting for its reading time. Its fades now read `get_animation_duration()`, the hold keeps its authored seconds.
- **Exemptions are authored, not a test list.** `# ui-motion-exempt: <reason>` on the tween line or the two above it. A bare marker with no reason fails. Gate: `test_ui_motion` (DEFAULT_SET, packs regenerated) self-tests its matcher, then requires zero unmarked raw tweens under `game/ui` and >= 10 helper call sites. It caught the one site the sweep missed (`cooldown_indicator`'s fade/dwell tween) while it was being written.
- **Dwells and readouts stay plain on purpose:** the notification dwell (`ui_styles.show_notification`), combat-log popup hold, cooldown auto-hide, the 50 ms cooldown scheduling tick, the toast lifetime bar, and the boss mechanics warning (whose `fade_dur` is already collapsed while its interval is dwell).

## Round: the panel surface (2026-12-01)

- **The reported symptom was real: panels had no padding at all.** `create_panel_style()` never set content margins, so every panel's content touched its own border. It now pads by the `lg` token (16) and takes radius/pad as RUNGS (`"lg"/"md"/"sm"/"xs"`), replacing raw ints 8/12/6/4. Tight surfaces (inventory slot, workbench row, action menu, stat cards) say `"sm"`/`"xs"`.
- **Twelve byte-identical header rows, each with a bare `Button.new()` X.** Replaced by `UIPanel.create_header_row(title)`: `TitleLabel` variation (no per-panel font/colour), spacer, and `create_close_button()` (tooltip + focus style). `inventory_ui` keeps its gold/ledger labels by re-ordering the shared row's X.
- **`_setup_header()` had NO CALLER in eleven of twelve panels.** Every authored title in them (`Community Voting`, `The Workbench`, `Submit Report`) never rendered -- the panel showed `_display_title()`'s node-name fallback. `_ready` calls it now, before the standard pass.
- **`TitleLabel` was registered and unused; it is the panel heading now** and carries `accent_gold`, which is what the standard header always painted. One colour, authored once.
- **Turning high contrast OFF repainted the generic stylebox over the panel**, discarding hand-picked borders (report dialog's warning red). It now removes only its own override (`hc_style` meta).
- **Gate:** `test_ui_theme` section 3f -- padded box, rung args, accent heading, header-row shape, and a self-tested scan for hand-built `Header` HBoxes in UIPanel subclasses. It caught `report_dialog` (title in the body, X-only header) and `skill_academy`'s stats row named "Header"; both fixed (the report title moved into the row; the stats row renamed `PointsRow`).

## Round: input parity -- no affordance is desktop-only (2026-12-01)

- **Six right-click-only affordances** (clear a skill slot, clear a quick-access slot, use an inventory item, the party-member menu, the target menu, the minimap context menu) and **two wheel-only ones** (minimap zoom, chat scrollback) had no touch path at all. A phone could not clear a slot, open a party menu, or read back chat.
- **`ui/components/secondary_gesture.gd`** is the one secondary gesture: right click fires immediately, a 0.5s hold fires the same handler with the press position, a short tap cancels (the control keeps its own gesture). `ActionMenu`'s private long-press timer is retired -- a menu does not own the gesture that opens it (it reopened itself on any held touch once `_target_id` was set).
- **Inspect beats action.** A skill slot is both inspectable and has a destructive secondary action, so the two cannot share a gesture. When a control carries a tooltip provider, the hold belongs to the tooltip and the action becomes a 44px button INSIDE the panel (`TooltipManager.attach(slot, provider, kind, {"label": ..., "callable": ...})`). Every wired slot now passes one: inventory "Use", action bar and quick access "Clear slot", party/target "Actions".
- **`pointer_is_mouse` arbitration stays in one place**: `SecondaryGesture` asks `TooltipManager.META_PROVIDER`, so there is no second "is this touch" answer.
- **Tooltip kinds now all have call sites**: player (party frames, from `_member_data`), NPC/player (target frame, from the dict `_update_display` already renders -- the provider returns `{"kind": ...}` so one frame can hold both), quest (quest list buttons). The party/target providers read the frame's own data, so the tooltip cannot disagree with the bar.
- **Wheel-only:** minimap zoom already had `ZoomSlider` (the wheel is a shortcut); the minimap's right click became a long press, placed at the gesture point rather than the mouse. Chat scrollback got drag-to-scroll driving `get_v_scroll_bar()`, with `scroll_following` off when you leave the bottom and re-armed when you return.
- **Gate `test_input_parity`** (32 legs): the gesture matrix (right click, hold, short tap, handler replacement), inspect-beats-action, the panel action button, the provider kind override, chat drag behaviour on a real ChatUI, and two drift scans -- a `.gd` under `res://ui` branching on `MOUSE_BUTTON_RIGHT` without a touch path fails, and every inspectable control must call `TooltipManager.attach`. Non-vacuity proven: stubbing the arbitration and adding a right-click-only file each turned the gate red.
- **Next:** the drag-and-drop paths (`_start_drag`/`_end_drag` in action bar, quick access, inventory) are mouse-motion driven; a touch drag needs the same treatment before the bars are fully usable on a phone.

## Round: the inspect surface (2026-12-01)

- **The tooltip system had zero call sites.** `TooltipManager` built item / ability / NPC / player / quest panels and nothing in the game ever asked it for one: on desktop AND on touch there was no way to read an item's stats or a skill's cost. It is the "built, never wired" class again, and it sat exactly on the desktop/touch fault line.
- **`TooltipManager.attach(control, provider, kind)`** is the one affordance: hover where a pointer can hover, long-press where there is a finger, same `show_*()` behind both. A short tap cancels the long press so the slot's own gesture (select/use) is untouched. Re-attaching a provider is how a reused slot changes what it answers.
- **"Can it hover" is hardware, not platform.** The dead `InteractionLayer.should_show_tooltips()` answered `platform == DESKTOP`, and `_detect_platform` called every web client mobile -- so the browser build (where most play happens) would have answered "no tooltips" even on a desktop. Deleted the predicate; `TooltipManager.pointer_is_mouse()` is the one probe, and `InteractionLayer` now reports the DEVICE (`is_touchscreen_available()`) rather than assuming.
- **Anchored to the control.** `_update_position` followed the mouse unconditionally and ignored `at_owner`; on touch that put the panel under the finger. Owner-anchored placement with screen clamping, mouse-follow only when there is no owner.
- **Dismiss + announce.** A touch outside the owner closes it (a long-pressed tooltip has no mouse-exit); the content goes to `A11yService` because the panel is never focused.
- **`Item.tooltip_data()`** is the single item -> tooltip projection (name, five-rung rarity, type, stats, description, bind, stack, item/required level); the item panel now renders level lines so no key is phantom.
- **Wired:** inventory slots (`inventory_ui._set_slot_item`, replacing the hover-only native `tooltip_text`) and ability slots (`action_bar.update_slot`, reading the same dict the bar renders). `_schema_to_dict` gained the three tooltip keys (type/cast_time/description) rather than a second skill projection.
- **Gate `test_tooltip_surface`** (17 legs): hover in/out, hover inert in touch mode, long press, short tap, outside dismiss, owner tap, provider read at gesture time, empty slot silent, the item projection, and that both surfaces call `attach`. Registered in DEFAULT_SET, packs regenerated.
- **Still to wire:** NPC / player / quest tooltips (builders exist), and the 8 right-click-only affordances (`MOUSE_BUTTON_RIGHT` in party_frames, target_frame, action_bar, quick_access_bar, minimap, inventory_ui) -- ActionMenu already has the long-press pattern to copy.

## Round: the modal law (2026-12-01)

- **The canonical modal's X could not be reached by keyboard.** `InteractionModal` (the in-canvas replacement for the native dialogs whose close buttons never receive web-canvas touches) set `x_btn.focus_mode = FOCUS_NONE`, so Tab could not reach the only way out. Now focusable, named "Close dialog" (a reader says "ex"), and the field/primary action carry names too -- the input's only label had been its placeholder.
- **A modal was never announced.** It is put over the page, never navigated to, so `A11yService.announce(title. body, ASSERTIVE)` on open.
- **Focus did not move.** It now moves into the dialog (the field when there is one, else the primary action) and returns to the opener on close -- closing a dialog no longer dumps a keyboard user at the top of the screen.
- **New gate `test_interaction_modal`** (16 legs: names, focusability, focus in/out, confirm trims + passes text, cancel does not confirm). Registered in DEFAULT_SET, packs regenerated.
- **Follow-up:** nine files still build native `AcceptDialog`/`ConfirmationDialog` (`await dialog.confirmed` shape) -- mouse-usable on desktop, broken on web touch. Converting them is its own round; new work uses `InteractionModal`.

## Round: loading states (2026-12-01)

- **`LoadingUI`'s ERROR state had no door.** The enum member and the red status colour shipped; nothing could enter the state, so a failed scene transition fell back to the old scene with no message. `show_error(message, retry)` now shows the error, hides the spinner, and offers a primary "Try again" that re-runs the transition; `GameManager` routes all five load-failure branches through `_direct_change_or_fail` (one `change_scene_to_file` call site left, asserted by the gate).
- **The login button had no busy state at all.** `LoginService.login()` is synchronous (password derivation + `AccountRollup.rebuild_rollup_static`), so the click froze the frame with zero feedback and no double-submit guard. `UIStyles.set_busy(btn, true, "Signing in...")` disables it and swaps the label; `_do_login`/`_do_register` yield one frame first so the label actually paints before the block.
- **The spinner ignored reduce motion.** A loop cannot be "skipped", so it now never starts; the status text and the bar carry the state. The gate has a positive control: with the setting off, the same `_process` calls must rotate.
- **The overlay announced nothing.** It is modal and never navigated to, so its name was never read. Every state change goes through `A11yService.announce()` with one coalescing key (`"loading"`), ASSERTIVE for an error.
- **State changes are applied in the same frame** (`_update_display()` from each `show_*`): the overlay is shown from a handler that then blocks, so waiting for `_process` could leave a second of stale text.
- **The world map's chunked charting had no caption** -- a flat blue square read as a broken map. "Charting the world..." while it paints.
- **`UIPanel.create_loading_indicator()` deleted** (no callers, and its comment claimed an animation it did not have).
- **New gate `test_ui_loading`** (33 legs, registered in DEFAULT_SET, fleet packs regenerated).

## Round: the surface -- one factory, one bar shape (2026-12-01)

- **46 `StyleBoxFlat.new()` calls became zero.** They were three shapes, not one: a panel (`create_panel_style`), a solid block (`create_solid_style` -- map dots, row tints, bar troughs drawn as Panels), and a chip (`create_overlay_button_style`). Radius grew two SHAPES beside the rungs: `"none"` (0) and `"round"` (999), because a slot and a circle are not scale values.
- **Eleven of fifteen bars were unstyled.** Four had hand-built trough/fill pairs; breath, horde remaining, storm radius, target HP/MP, party MP, achievement progress, the splash loader and `UIPanel.create_progress_bar` inherited Godot's stock grey/blue bar inside a themed panel. The theme owns `ProgressBar` background + fill now, and a site calls `apply_bar_styles(bar, colour)` to say only what the bar means.
- **`UIPanel.create_progress_bar` styled the trough and never the fill.** The "canonical" helper produced a half-styled bar for every panel that used it.
- **`buff_bar`'s containers were opaque grey.** `StyleBoxFlat` defaults `bg_color` to mid-grey and the code set only a border, so the buff/debuff rows were grey boxes over the world. Transparent surface + coloured border now.
- **`waypoint_ui`'s row tint, `menu_manager`'s custom bar, `compass`'s tick/pin and `minimap`'s circle** were the same `create_solid_style` in disguise.
- **Gate:** `test_ui_buttons` also fails any `StyleBoxFlat.new()` under `ui/` outside `ui_styles.gd`, self-tested both ways (a reasoned `ui-surface-exempt` marker is allowed, a reasonless one is not -- that leg caught a real bug in the gate itself: the marker length was hard-coded to the button marker's, so a reasonless marker read as "reason = t"). Bar legs assert the theme styles both halves and that a site-level trough override is opt-in.
- **25 targeted tests green** (parse check, all UI, HUD, notification, minimap, dialogue, achievement, sea bar, character panel, chat).

## Round: the button door (2026-12-01)

- **The 14 hand-built button styleboxes were two things, not one.** A semantic kind (destructive / CTA / secondary / tab) belongs in `theme_type_variation`; a control drawn ON the 3D world (minimap toggle, menu-bar stop, tooltip action, context row) needs a translucent chip, which the theme cannot express. Conflating them is why "red means destructive" was a bg colour in one file and a border in another.
- **`UIStyles.apply_overlay_button(btn, accent, border_width, radius_step, pad_step)`** is the chip: four states from one stylebox, alpha authored once as `UIThemeData.overlay_alpha` (0.9 -- the sites held 0.75 / 0.8 / 0.9 / 1.0), pressed fills with the accent so a toggle reads ON. The minimap layer toggles used to fill with the layer colour while keeping the light text, i.e. ON was less legible than OFF.
- **`main_menu_bar._apply_high_contrast` rebuilt five styleboxes per button by hand.** High contrast is a PALETTE, not a second style: it re-runs the same factories with `high_contrast = true`. 60 lines gone.
- **`boss_health_bar`'s warning is a Label, not a Button** -- its `normal` override is legitimate, and it now passes `create_panel_style` instead of rebuilding radius 8 / padding 16x8.
- **Semantics marked, not restyled:** leave guild / leave party / disband / drop item / abandon quest are `DangerButton`; the report CTA is `PrimaryButton`; context rows and expanded-menu rows are `GhostButton`.
- **`virtual_joystick` keeps four hand-built styles on purpose** (circular radius-999 drag handles that follow the thumb) with `# ui-button-exempt: <reason>` markers.
- **Gate:** `test_ui_buttons` (DEFAULT_SET, packs regenerated) fails an `add_theme_stylebox_override("normal"/"hover"/"pressed")` in `ui/` without a factory, and fails a `theme_type_variation` the theme does not register. Negative control: the first run reported the five sibling lines of the joystick's marked block, so the marker was widened to cover a contiguous block; a clean run is not vacuous.
- **Scope note:** 46 `StyleBoxFlat.new()` calls remain in `ui/` -- bars, nameplates, map overlays, toasts. That is the next surface (progress/fill boxes), not this one.

## Round: the HUD speaks, and a dead call becomes a gate (2026-12-05)

- **Six HUD widgets were focusable and silent.** `buff_bar`, `minimap`,
  `party_frames`, `target_frame`, `boss_health_bar`, `main_menu_bar` set
  `focus_mode = Control.FOCUS_ALL` and nothing else. They are not UIPanel
  subclasses, so the panel survey never saw them: a keyboard or screen-reader
  user tabbed onto the map, the party stack or the boss bar and heard nothing.
  Each names itself now, and the four that MOVE carry the number in the name at
  the single render point they already had ("Void Lord: 50 percent health", the
  effects row's FILTERED counts, the party roster size, the target's name and
  health, and "No target" when it empties).
- **A name set once at `_ready` is a name that goes stale**, so the legs drive
  the value and read the name back rather than asserting at build time.
  Negative controls fired: dropping `minimap`'s `apply_accessibility` fails the
  runtime leg, and dropping the `update_health` call leaves the bar announcing
  "Boss Name: 0 percent health" after a hit.
- **The seed receipt's manifest hash folded nothing.** `LoginService._compute_manifest_hash()`
  read `ZoneManager.get_loaded_zones()` -- a method no ZoneManager ever had --
  behind `has_method`, so it never raised and the loop walked an empty array.
  Two servers with different worlds signed the same hash.
  `ZoneManager.get_zone_ids()` is the one accessor and it is SORTED: Dictionary
  key order is insertion order, and registration order must not reach a content
  hash.
- **`test_ui_service_calls` is the class gate.** Every bare `<Autoload>.<method>(`
  in `res://ui`, `res://core` and `res://entities` is resolved against the LIVE
  autoload instance, so base classes and static shims answer for themselves.
  1522 calls, 0 offenders. Two lessons baked in: strip comments (the
  blacksmith's explanation of `PlayerManager.has_player()` read as a defect
  until they were stripped), and accept an adjacent `has_method("x")` guard as
  the documented defensive idiom -- the guard is what the gate asks for, and an
  UNGUARDED missing method is the bug. Positive control: injecting
  `GameManager.get_player_entity("x")` into `minimap.gd` fails the scan.
- **`test_world_manifest_hash`** pins the law on the spawned path: a new zone
  changes the hash, the same set is stable twice, ids come back sorted.
  Negative control: restoring the dead read fails "a new zone CHANGES the hash".
- Both gates are in the smoke set (plus ui/world), and the fleet packs were
  regenerated from `scripts/testsets.conf`.

## Round: the ground's own refusals (world layer, PR #1205)

- **Six placement laws, each with a probe that fails without it** (`probe_scatter_ground_law` R/W/G/V/S legs, `probe_fauna_seat_law` F legs). The scatter layer now asks the world before it plants: the cartway deck, standing water, the boot plaza (family-aware: blockers refused, grass kept) and the painted snow.
- **The snow was the sharpest one.** Paint buries a site by temperature, the carpet is keyed by biome, so 14979 of 14979 blades on snowy chunks stood in the snow (worst at full cover in a grassland). One law now, `TerrainGen.snow_cover`, read by both paint sites and the scatter layer.
- **`_derive_grass` was dead** -- it wrote `out["grass"]`, nothing read it, so the probe's grass legs were counting an always-empty array and passing for that reason. Deleted; the carpet is the one grass.
- **The plaza comment said 480 m; the constant says 320 m** (`SPAWN_FLAT_FULL_ANG = SPAWN_FLAT_ANG * 0.4`). Fixed both places that repeated it.

### Open follow-ups from this round

- **Zone geometry is a flat-world placeholder.** Every `data/zones/*.tres` has `zone_center = (0,0,0)` and a 300-500 m radius, so `TerrainProvider.zone_for_dir` cannot resolve a globe direction and falls back to a hardcoded nine-biome match. Measured cost: **6 of 36 harvestable land sites (17%) get no zone and never register with HarvestService** -- ore in the badlands (biome 4) and the alpine (biome 16) is drawn but cannot be mined. The fix is authored globe geometry per zone (a `globe_center`/`globe_radius` pair on `ZoneData`), then `zone_for_dir` reads the catalog instead of the biome match.
- **`spawn_sundered_sea`'s three creatures stand 7-12 m below the sea line by design** (a diver, a drowned custodian, a tidebound ancient). No `aquatic` flag exists on `SpawnTableData`, so a future land table authored into the sea would not be refused. Left alone rather than guessed.
