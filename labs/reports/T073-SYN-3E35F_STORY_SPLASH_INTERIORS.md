# T073-SYN-3E35F -- art lane round 2: zone splashes, boss intro splash, service interiors

Task key: T073-SYN-3E35F
Lane: art / graphics / images / models (parallel with the UX, terrain and
performance lanes; no file they own was touched).

## What was asked

1. Use the image-generation capability available in this workspace.
2. Install Blender somewhere other than `/tmp`.
3. Try [sculta](https://github.com/wrong-nebula/sculta).
4. Continue the art lane with the boss intro splash, zone splashes and service
   interiors, verified in live web frames.

## What changed

### 1. Story art sources and the cutter (`scripts/gen_story_art.py`)

- **28 generated stills** (1392x752 JPEG) were made with the built-in image
  generation tool (image-to-image, with style references cut from the concept
  sheets: `artifacts/art_work/gen/ref_style.jpg`, `ref_devourer.jpg`,
  `ref_clockwork.jpg`, `ref_interior.jpg`). Prompts come from the canon text:
  `labs/art-direction.md` sec. 8.11 (zone shots) and the world-boss / interior
  descriptions in the `.tres` data.
  - zones (`z_<zone_key>.jpg`, 19): every playable zone, not only the six canon
    shots in sec. 8.11.
  - bosses (`b_<boss_id>.jpg`, 5): `forest_void_lord`, `clockwork_saint`,
    `mossbound_herald`, `trench_sentinel`, `vault_warden`.
  - interiors (`i_<key>.jpg`, 4): `storekeeper`, `inn`, `dwelling`, `gateway`.
- **3 canon interior crops** come straight from the archived sheets 45
  (blacksmith), 46 (academy) and 47 (vault): the art area is cropped above the
  caption strip so no caption words leak into the backdrop.
- Sources are archived in-repo as WebP q90 under
  `game/data/art/src/generated/` (31 files, 6.0 MB) with a `manifest.json`
  (`source`, `items[]`: id, kind, title, file, width, height, note).
- `scripts/gen_story_art.py` (Pillow; run with `~/.venvs/art/bin/python`)
  writes the engine textures (WebP q88, 3.89 MB):
  - `game/ui/textures/zones/splash_<zone_key>.webp` -- 19 files, 1024x576.
  - `game/ui/textures/bosses/splash_<boss_id>.webp` -- 5 files, 1280x720.
  - `game/ui/textures/interiors/interior_<key>.webp` -- 7 files, 1152x600:
    `vault`, `blacksmith`, `academy`, `storekeeper`, `inn`, `dwelling`,
    `gateway`.
  - `--review DIR` writes contact sheets (`artifacts/art_work/review_story/`).

### 2. `SplashBanner` -- the HUD arrival card (`game/ui/components/splash_banner.gd`)

New `class_name SplashBanner extends Control`, mounted once on the HUD layer
(`game/ui/hud/hud_layer.tscn`, node `SplashBanner`, z_index 480, full rect,
`mouse_filter = IGNORE`).

- **Look:** a 16:9 card (max width 1040 px, side margin 48, top/bottom 40)
  centred on a `background_dark` scrim at alpha 0.6. Art = `card_art.gd`
  (`top_veil` 0.18, `foot_veil` 0.95, `focus` 0.5/0.42). Text block bottom-left:
  kicker (`accent_gold`, `small` rung), title (`DisplayLabel`, display rung x
  1.75), gold rule 96x3, one-line sub (`body`, `text_primary`, wrapped).
  Every colour is from `UIStyles.COLORS`; sizes come from `UIStyles.font_rung`.
- **Playback:** fade in 0.35 s -> hold 3.4 s (zone) / 4.6 s (boss) -> fade out
  0.6 s, then hidden. A zone card may repeat but not within 8 s
  (`REPEAT_GUARD_MS`); a boss card shows once per session (`force` re-shows).
- **Sources** (connected in `_ready`, so no other file needs to know the banner
  exists):
  - `ZoneManager.player_entered_zone(player, zone)` -> zone card. Local player
    only; zones without art stay silent; title = `zone.display_name`.
  - `EventHub.entity_spawned(entity, metadata)` with
    `SpawnMetadata.SpawnType.WORLD_BOSS` -> boss card; the boss id resolves
    from id candidates or the arrival name (`resolve_boss_id`).
  - `hud_integrator._update_boss_visibility(target)` calls
    `show_boss_for_target(target)` so a boss met in the open still gets its
    intro when the spawn announcement was missed.
- **World-entry zone card.** Loading into the world (saved position / login)
  places the player in a zone WITHOUT emitting `player_entered_zone`, so the
  first card never ran. The banner now asks `PlayerManager.local_player` +
  `ZoneManager.get_entity_zone(player)` on its first frames (up to 20 s) and
  plays that zone's card through the same filter. Confirmed live:
  `artifacts/preview/35_zone_first_live.png`.
- **Loading-cover pause.** The zone event fires inside the scene swap while
  the boot loading overlay still covers the HUD, so the card burned its hold
  behind the overlay and vanished unseen. While
  `BootLoadingLayer/BootLoadingOverlay` or the HUD's `LoadingUI` is visible,
  fade-in and hold do not advance; the card plays its full time once the world
  is on screen.
- **Accessibility:** `UIStyles.apply_accessibility(self, title, sub)`.

### 3. Service-panel interiors (`game/ui/components/ui_panel.gd` + 6 panels)

- `UIPanel.set_interior_art(path)` attaches ONE `InteriorArt` node
  (`card_art.gd`, `top_veil` 0.6, `foot_veil` 0.94, `focus` 0.5/0.4) as the
  FIRST child of `Panel`, behind the content box. A PanelContainer fits all
  children to the content rect, so the art costs zero layout height; the node
  is mouse-transparent and `expand_mode` ignore. A missing file attaches
  nothing. Re-applied on `open()` and after `_setup_base_panel`.
- Wired:
  | Panel | Interior |
  |---|---|
  | `bank_ui.gd`, `premium_shop_ui.gd` | `interior_vault.webp` |
  | `blacksmith_ui.gd` | `interior_blacksmith.webp` |
  | `skill_academy_ui.gd` | `interior_academy.webp` |
  | `shop_ui.gd` | `interior_storekeeper.webp` |
  | `housing_ui.gd` | `interior_dwelling.webp` |
- `interior_inn.webp` and `interior_gateway.webp` are cut and archived but no
  UIPanel exists for a tavern or a gateway yet (unwired on purpose).

### 4. Tooling

- **Image generation:** the built-in image tool worked (28 stills, one
  transient limit). The inference.sh `belt` CLI (v1.30.19) is installed at
  `~/.local/bin/belt` but not logged in (needs device login or
  `INFERENCE_API_KEY`), so no inference.sh model was run.
- **Blender 4.5.18 LTS** installed under
  `~/.local/share/synmergia-tools/blender/` (NOT `/tmp`) with its X11/GL
  shared libraries unpacked with `dpkg-deb -x` under
  `~/.local/share/synmergia-tools/blender_sys/root` (no root on this host);
  launcher `~/.local/bin/blender` sets `LD_LIBRARY_PATH`. One early run printed
  `Blender 4.5.18 LTS (hash 4b433dc91dcc built 2026-12-15 01:32:49)`; every
  later run (including `--background --version` and a `--python-expr` print)
  stalled in the loader/startup for 90-100 s with no output (high sys time,
  only two mappings in `/proc/<pid>/maps`), so NO background Python session,
  model or render was produced in this round. `ldd` with the private libs
  reports no missing shared objects.
- **sculta 0.4.7** (`npx -y sculta-3d`, WASM headless polyhedral modeller):
  tried with one prop, `artifacts/art_work/sculta/waystone.sculta` (a waystone
  obelisk: plinth, step, 8-sided tapered shaft, crown, finial, rune ring, rune
  bar). `sculta eval --scene --critique --json -o waystone.glb --render
  waystone.png --size 512` returns `ok:true`, every part watertight / 0
  non-manifold edges (strict), 38 KB GLB + 4-view studio render. Not wired
  into the game yet.

## Checks

- `sh scripts/godot_test_runner.sh test_story_splash test_ui_theme
  test_ui_type_scale test_parse_check test_ui_loading test_ui_buttons
  test_character_select_fit test_class_card_a11y test_bank_pane
  test_blacksmith_panel test_housing_plot test_shop_panel_lifecycle
  test_panel_tab_ring` -> 13 passed, 0 failed (first run: `test_story_splash`
  2 failures, fixed by making `advance()` step in small slices).
- Final `test_story_splash` -> **62 passed, 0 failed**.
- Import: exit 0; 62 imported entries for the new textures.
- Web pack: `--export-pack "Web Default" ../web/game.pck` -> 34,498,124 B
  (was 16,929,020 B after round 1).

## Live web frames (untracked `artifacts/preview/`)

Server: `python3 artifacts/serve_web.py 3002` (static `web/`, COOP/COEP; a dev
POST sink `/__save/<name>.png` writes engine frames into `artifacts/preview/`).
Frames were grabbed in the live wasm client with the in-page agent
(`SynmergiaAgent.observe()` / `.act()` / `.see({inline:true})`), at the cloud
browser's glass size (416-500 px wide -> the wide "narrow glass" layout).

| Frame | What it shows |
|---|---|
| `35_zone_first_live.png` | Zone card on **entering the world** ("ENTERING / Haven / The one warm hearth on the starter continent.") over the village |
| `28_zone_probe_a.png`, `28_zone_probe_b.png` | Zone card on a **zone crossing** to Gloamwood Meadow (`go_to {zone: zone_forest_meadow}`), hold phase, over the world |
| `36_zone_dark_highlands.png` | Zone card for Dark Highlands via `go_to` (captured mid fade-in) |
| `38_shop_storekeeper.png` | A cleaner Haven card on the crossing back from Dark Highlands, with the General Merchant dialog open |
| `40_shop_storekeeper.png` | **ShopUI** opened at the Village Smithy with the storekeeper interior art (wooden shelves, casks, stone forge arch) behind the panel (narrow glass) |
| `30_bank_vault.png`, `30_bank_zoom.png` | **BankUI** opened from the Village Banker dialog ("Open the vault.") with the vault interior art behind the panel (narrow glass) |
| `33_bank_clean_wide.png` | BankUI + vault interior after the dialog was closed, 1280x720 viewport (engine frame 640x360) |
| `31_bank_wide_inline.png` | BankUI + vault interior with the banker dialog still on top (1280x720 viewport) |
| (none) | **Boss intro splash was NOT captured live in this round.** See "Boss intro splash: what was tried" below |

### Boss intro splash: what was tried

- Two live sessions were watched for world-boss cards (`WORLD BOSS` kicker row
  in `SynmergiaAgent.observe()`): 13 min in the first (boot 06:03 UTC, watcher
  running through the 600 s / 900 s / 1800 s marks; the page main thread
  stalled from 06:28 after the in-world main menu was opened) and 16 min in
  the second (boot 06:35 UTC, watcher live from 06:38 through 07:04, covering
  `trench_sentinel` at +600 s and `forest_void_lord` at +900 s). No card fired
  in either window and no spawn announcement row appeared.
- The EntityService ids reachable from the player (`entity_20`..`entity_44`)
  were targeted one by one through the agent `target` verb (the
  `hud_integrator._update_boss_visibility` -> `show_boss_for_target` path);
  none of them raised a `WORLD BOSS` card.
- `/boss schedule run` is admin-gated (`_require_admin`, WardGate fail-closed)
  and was not used.
- What IS pinned: `test_story_splash` (the spawn-metadata bridge, the target
  resolver for dict and object targets, the once-per-session rule) and the
  code path `SpawnService._spawn_scheduled_world_boss` -> `spawn_boss` ->
  `EntityService.register_entity` -> `EventHub.entity_spawned(entity,
  metadata)` -> `SplashBanner._on_entity_spawned`.
- Open question for the next round: why the scheduled spawn produced no
  banner in the web world (spawn refused/failed in the release client, or the
  event never reached the HUD). The release web log is not visible from the
  page, so the next check should run the same watch on a native build or add a
  GameLog line the agent can read.

What could NOT be verified live in this round (state is pinned by
`test_story_splash` only):

- SkillAcademyUI / BlacksmithUI / HousingUI / PremiumShopUI interior
  backdrops: those panels open only through gated flows the in-page agent
  cannot reach from the world (the blacksmith and academy panels open from
  the NPC context menu or a hotkey next to the service NPC; HousingUI lives
  on the main menu bar; PremiumShopUI has its own gate). BankUI and ShopUI
  were reachable end to end and were captured. The smithy's NPC opened
  ShopUI directly; the General Merchant's dialog choice led to a closing
  line, not to the shop.
- Blender background session / render; sculta model in-engine.

## Open / next

- Wire `interior_inn` / `interior_gateway` when a tavern or gateway panel
  exists.
- Reuse `SplashBanner` for the menu/zone-select map previews (art-direction
  sec. 9 item 9, world-map half).
- Give the smithy / academy context-menu rows an agent handle so their panel
  interiors can be captured live.
- Finish the Blender background smoke run outside this sandbox (or on a host
  with system X11/GL libs) and decide which props to build with sculta
  (waystone first).
