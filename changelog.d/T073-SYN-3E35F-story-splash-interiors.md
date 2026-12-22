### Added

- **Zone-entry splashes, world-boss intro splashes and service-panel
  interiors.** A new `SplashBanner` on the HUD layer
  (`game/ui/hud/hud_layer.tscn`, `game/ui/components/splash_banner.gd`) paints
  a 16:9 story render over a dark veil with a kicker, a name and one flavor
  line:
  - `ENTERING` + the zone name on every zone entry (19 zones, from
    `ZoneManager.player_entered_zone`). The zone the player loads into on world
    entry shows its card too, even though that path emits no crossing signal.
  - `WORLD BOSS` + the boss's arrival name when a world boss spawns
    (`EventHub.entity_spawned`, `SpawnMetadata.SpawnType.WORLD_BOSS`) or
    becomes the target (`hud_integrator._update_boss_visibility`), once per
    boss per session.
  - The card waits while a loading overlay covers the HUD, never takes the
    mouse, guards a repeat zone for 8 s, and sets accessibility name and
    description.
- **`UIPanel.set_interior_art(path)`** paints a cover-fitted interior backdrop
  (`InteriorArt`, first child of `Panel`, zero layout cost). Wired: BankUI and
  PremiumShopUI (vault), BlacksmithUI (forge), SkillAcademyUI (academy), ShopUI
  (storekeeper), HousingUI (dwelling).
- **Story art.** 28 generated stills (19 zones, 5 bosses, 4 interiors) plus 3
  canon sheet crops (blacksmith, academy, vault) are archived as WebP under
  `game/data/art/src/generated/` with `manifest.json`.
  `scripts/gen_story_art.py` cuts `ui/textures/zones/splash_<zone>.webp` (19),
  `ui/textures/bosses/splash_<boss>.webp` (5) and
  `ui/textures/interiors/interior_<key>.webp` (7; `inn` and `gateway` are cut
  and archived but no panel is wired to them yet).
- **New test** `game/tests/test_story_splash.gd` (62 checks) in
  `scripts/testsets.conf` `[ui]`.
- Read-only agent verb `boss_schedules` (`game/core/services/agent_driver.gd`)
  reports the authored world-boss schedules, their state and countdown, and
  the engine uptime.

### Fixed

- **The HUD target frame's right-click action menu ran nothing.**
  `target_frame._open_target_menu` built an `ActionMenu` and never connected
  `action_selected`, so every NPC row (Talk, Quests, Trade, Sigil Vault,
  Blacksmith, ...) and every enemy/player row closed the box with no effect.
  The pick now goes to `globe_player.handle_context_action()` (the body's one
  context fan-out). New test `game/tests/test_target_menu_forward.gd` in
  `scripts/testsets.conf` `[ui]`.
