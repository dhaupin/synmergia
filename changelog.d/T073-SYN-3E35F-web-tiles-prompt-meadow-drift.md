### Fixed

- **Web terrain tiles never bound (T073-SYN-3E35F).** On a web build the
  Haven ground drew as a pale flat sheet: the clipmap's tile fetch used a
  relative URL (`/game/terrain?tile=...`), and an `HTTPRequest` on web has no
  base URL (rc=31); the 20 s timeout also raised `RESULT_TIMEOUT` (13) on
  slow links. `game/scenes/worlds/globe_clipmap.gd` adds
  `terrain_tile_url(tile, origin)` and `_web_origin()`
  (`window.location.origin` via JavaScriptBridge on web), and
  `_fetch_terrain_tile` sets `timeout = 0.0`. All 15 tile requests now
  complete on the live web build. `test_terrain_tile_stream` pins the URL law.
- **HUD interact prompt was never drawn (T073-SYN-3E35F).**
  `globe_player.nearest_interact_prompt()` returns the nearest Concord
  prompt (`ancient_doors`, `concord_stones`, `waystones` within 4 m, e.g.
  `[E] Read the waystone`); `hud_layer.gd` installs an `InteractPrompt`
  label (`_install_interact_prompt`, `_sync_interact_prompt`,
  `_place_interact_prompt`) and `hud_layout.interact_prompt_rect(viewport,
  floor_top)` seats it just above the lowest visible bar (hotbar / horde
  bar). The first bottom-anchored placement landed under the hotbar in
  portrait. `test_hud_layout` adds 3 rect checks; `test_globe_concord_loop`
  checks the prompt near and away from the waystone.
- **LOW tier threw away the grassland dry/lush drift (T073-SYN-3E35F).**
  Live web frames (phone-sized canvas -> `QualityTier.auto_select` LOW) read
  as one flat bright-green lawn. The 26 m patch field is sampled on every
  tier (the meadow hue lean reads it), yet `GlobeClipmap._skin_material()`
  set `u_patch_tone = 0` on LOW and left `u_meadow_lush` at the 0.16 shader
  default. Now LOW keeps `u_patch_tone = 0.10` (same as MEDIUM) at no extra
  sample, and `u_meadow_lush` is tier-bound: LOW 0.40, MEDIUM 0.32, HIGH
  0.24 (crag strata still 0 on LOW). `test_terrain_splat_skin` pins both
  tiers.

### Added

- **Live waystone frames (T073-SYN-3E35F).** Night-rig web frames under
  untracked `artifacts/art_work/frames/`: `waystone_prompt.png` shows
  `[E] Read the waystone` above the hotbar at Haven; `waystone_tally.png`
  shows the prompt and the combat log line "The waystone reads the tally:
  0 of 4 glyphs known. The Wandering Grove waits for 3 more watchers."
  Noon/morning ground A/B frames (`before1..4.png` vs
  `morning1b/morning2b/morning3/morning4.png`) at the same view and sun:
  the plaza lawn's luma std rose 14.9 -> 20.5 and its p5..p95 spread
  102..151 -> 66..153, so the lawn reads with dry/lush mottling instead of
  one flat green.

### Changed

- **`skills/terrain/SKILL.md`**: lever 3 lists the `u_patch_tone` /
  `u_meadow_lush` tier values and the LOW-tier rule; new lever 7 records the
  web tile streaming law (absolute origin URL, no timeout, wait for all 15
  tiles before reading a frame); "See it in engine" records how to pin the
  sky phase for a before/after frame pair.
