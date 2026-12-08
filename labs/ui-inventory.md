# UI inventory -- every script under `game/ui/`, and what is actually built

Opened by issue #197 ("UI: audit the half-built panels and file the inventory").
This file is the list that issue asked for. **No UI code is changed here**: #174
(the UI-theme consistency lane) is active in the same directory, and a fix list
that is also a fix is unmergeable. The only decisions this file makes are
"reachable or not" and "state", each with the evidence that settles it.

90 scripts. States used:

- **COMPLETE** -- named widely, header matches body, no stub found. (Wide use is
  not proof of correctness; it is proof someone would notice a break.)
- **OK** -- a documented base class or a deliberate idiom; the stub-looking line
  has a reason stated in the file itself.
- **GAP** -- one concrete hole, named with file:line.
- **HALF-BUILT** -- a panel that opens but whose contract, binding or closing
  leg is missing.
- **DEAD-IN-PRACTICE** -- the script exists and may even be tested, but nothing
  the running game builds can reach it.
- **UNVERIFIED** -- no gap found by the mechanical pass below; not read line by
  line. Treat as "nobody has looked yet", not as "clean".

## How this was produced (and what it cannot see)

Three mechanical passes over all 90 files, plus targeted reads of the ~25 files
the passes flagged:

1. **Header pass** -- the first `##` line of each file, verbatim. A script with
   no header block has no stated purpose; seven do (see finding 5).
2. **Stub pass** -- every `func` whose whole body is `pass`, `return`,
   `return null` or `return false`, and every `TODO`/`FIXME`/`XXX`.
3. **Reference pass** -- every mention of the file's basename or its `ui/...`
   path in any `.gd`, `.tscn`, `.tres` or `project.godot`, split into "named
   outside `ui/`" (reachable by a scene/autoload/service) versus "named only by
   tests".

What the passes cannot see, and why 25 files were opened by hand:

- **A base-class reference is invisible to a filename scan.** `ui_widget.gd`
  looks referenced by nothing; it is reached as `extends UIWidget`
  (`ui/admin/admin_toolbar.gd:3`). Same trap for every `extends UIPanel`.
- **A scene script slot is a reference.** `boss_health_bar.gd`, `buff_bar.gd`,
  `waypoint_ui.gd`, `compass.gd`, `party_frames.gd` and 20 more are attached as
  `script = ExtResource(...)` in `ui/hud/hud_layer.tscn` (25 widget nodes, plus
  the layer root and `MenuManager`), so they are reachable even though no code
  `load()`s them.
- **`MenuManager` is a second producer.** It instantiates 28 panels by
  `preload(...).new()` (`ui/components/menu_manager.gd:191-407`), which is the
  reachability answer for most of `ui/components/` and `ui/social/`.
- **A registry preload is a load, not a mount.** `ui/islands/island_registry.gd`
  preloads 25 UI scripts and scenes as "islands" (lines 16-30). Every one of
  those files therefore has a parse-time referencer, and a naive scan calls all
  25 reachable. Nothing mounts the registry, so the rows below treat it as
  *registry-only* and say so.
- **A common word in a comment is not a reference.** "lobby", "compass",
  "minimap" and "report" appear in prose all over `core/`; those hits were
  discarded before any row claimed reachability.
- **A `pass` body is not automatically a stub** -- finding 6 is the counter-case.

## Six findings worth acting on before any panel

**Status table, verified at `a18226b7` (round 29).** The prose below is the
original finding, kept as history. Two of the six were already fixed by the
commit that shipped this file's own Islands decision (`e204ed6`, #275), and one
list was incomplete -- a status page that lies costs a round, so the state is
recorded here rather than inferred from the prose.

| # | finding | verified at `a18226b7` | state |
|---|---|---|---|
| 1 | `CharacterStatsUI` facade | `close()`/`toggle()`/`is_open()` are real `UIPanel` behaviour; the panel records open state | **STALE** -- fixed by `e204ed6` (#275); reworked in `707a4e3` |
| 2 | `_setup_accessibility()` is `pass` in eight panels | every one names its surface through `UIStyles.apply_accessibility` (tabs, lists, inputs), and `test_panel_a11y` scans the source for the `pass` body and fails the panel by name | **STALE** -- fixed by `e204ed6` (#275); gated |
| 3 | Islands registry mounts nothing | `res://ui/islands/` does not exist as a source dir; all three consumers have doors | **RESOLVED** -- `e204ed6` (#275) |
| 4 | "half-built" is not "tested" | still true; a principle, not a defect | **ADVICE** |
| 5 | scripts state no purpose | **12** scripts had no `##` header, not 7 (`friends_list`, `cooldown_indicator`, `target_tooltip` were missing from the list too); all 12 state their purpose now | **FIXED in round 29**, gated by `test_lint_general` `_check_ui_headers` |
| 6 | a `pass` body can be correct | still true for `channel_settings_ui` / `ignore_book_ui` | **OK** |

### 1. STALE at `a18226b7` -- fixed in `e204ed6`. `CharacterStatsUI` could not be closed and lied about being open

`ui/menus/character_stats_ui.gd:21-42` overrides the whole `UIPanel` surface
with a facade:

```
func close()   -> void   { pass }
func is_open() -> bool   { return false }
func toggle()  -> void   { pass }
func get_panel()/get_content() -> null
func set_title/set_panel_size/show_notification -> pass
```

`open()` calls `_open_impl()` (line 350), which sets `_player_id`, picks up
`character_data` and calls `_refresh()` -- it never records an open state and
never hides itself. So: the panel opens, and nothing in the game can close it;
any caller asking `is_open()` is told `false` while the panel is on screen. It
is reachable from `entities/globe_player.gd:2206` (the NPC menu's "Character
Stats" leg), which is exactly why it matters.

### 2. STALE at `a18226b7` -- fixed in `e204ed6`. The accessibility hook was a no-op in eight panels

`_setup_accessibility()` is called from each panel's `_ready`, and eight panels
define it as `pass`:

`ui/components/skill_academy_ui.gd:151`, `ui/components/chat_ui.gd:88`,
`ui/components/blacksmith_ui.gd:69`, `ui/components/quest_ui.gd:53`,
`ui/social/party_ui.gd:30`, `ui/social/friends_list.gd:39`,
`ui/social/achievement_ui.gd:18`, `ui/social/guild_ui.gd:27`.

`UIPanel` still speaks its own name (`_apply_accessibility`, 267), so these
panels announce a label and nothing else -- no row names, no hints. The hook
exists and is called; it just does not build anything in these eight.

### 3. RESOLVED -- the Islands subsystem is retired and its three consumers were re-homed

The finding was real and the decision is made: **retire the Islands scaffolding,
re-home its three consumers.** It shipped in `e204ed6` (#275) -- the `.gd` files
are gone -- and every consumer has a door now, so none of them is dead:

- `voting_ui` -- MenuManager instantiates it (`menu_manager.gd:393`) and
  `keybind_law` opens it on **F9** (`"open_voting": {"key": KEY_F9, "panel":
  "voting"}`).
- `report_dialog` -- MenuManager instantiates it (`:402`) and the targeting
  action closes the chain: `TargetingManager` answers `action =
  "open_report_dialog"` (`targeting_manager.gd:564`), `hud_integrator.gd:938`
  consumes it and calls `open_player_report(reporter, target)` (`:945`).
- `cooldown_bar` / `cooldown_indicator` -- `hud_layer.tscn` places the scene
  (`ext_resource ... cooldown_bar.tscn id="29_cooldown"`).

**The artifact trap this left behind.** Deleting the three scripts left their
ignored `*.uid` files, which kept `res://ui/islands/` alive. `test_ui_doors`
asserted `not dir_exists("res://ui/islands")`, so it failed on any checkout that
once had the `.gd` files and passed on a fresh clone (and on CI). A green CI
plus a red local is the worst pair: it invites "delete the assertion". The leg
now asks the law's question -- does any islands **source** (`.gd`) ship? -- and
the negative control still fires (a planted `island_registry.gd` fails it).

### 4. "Half-built" and "tested" are different claims

The three dead panels above are *tested* (`tests/test_islands.gd`,
`probe_round2_ui.gd` and friends build them directly). A green test says the
script works, not that a player can reach it. Any future "is this panel real?"
check has to walk a producer chain, not a test.

### 5. FIXED in round 29 (the list undercounted). Scripts that stated no purpose at all

No `##` header block in: `ui/components/quest_ui.gd`,
`ui/components/skill_academy_ui.gd`, `ui/player/report_dialog.gd`,
`ui/menus/main_menu.gd`, `ui/social/trade_ui.gd`, `ui/social/faction_ui.gd`,
`ui/social/character_transfer_ui.gd` (and `title_ui.gd` and `party_ui.gd` open
with autoload-lookup boilerplate instead). This is the cheapest fix in the file:
one `##` line each, stating what the panel is for and who opens it.

### 6. The counter-case: a `pass` body that is correct

`ui/components/channel_settings_ui.gd:31` and `ui/components/ignore_book_ui.gd:26`
define `_setup_content() -> void: pass` **on purpose**. Their headers say so: the
content is built lazily by `_ensure_content()` inside `UIPanel`'s standard
`Panel/Main` box, so the base's eager build is deliberately suppressed. A stub
audit that counts `pass` bodies would flag both as broken; they are the two
healthiest panels in the list. Judge the hook, not the keyword.

## The consolidation backlog -- RESOLVED (2026-12-04s sweep, 2026-12-04u finish)

A mechanical pass over `game/ui/**/*.gd` found the four shapes that make a panel
drift from the base. All four are now closed:

| Shape | Then | Now | Gate |
|---|---|---|---|
| builds its own `Panel` node | 13 | **2, both reasoned** | `test_panel_contract` leg 11 (exemption map, stale entry fails, list may not grow) |
| overrides `_setup_header()` | 9 | **0** | `test_panel_contract` leg 12 (extend `_setup_standard_header` instead) |
| hand-rolls a close `Button.new()` | 4 | 2 non-panel surfaces + 2 content footers | not applicable (see below) |
| legacy `_setup_ui()` hook | 2 exempt | 2 exempt | `test_panel_contract` leg 8 |

**The two own-Panel exemptions**, with reasons:

- `action_menu` -- the context menu is built lazily by `show_menu()` on first
  use, so it cannot exist during `_ready`.
- `dialog_ui` -- the dialogue box is a bottom-anchored, full-rect sheet with no
  header row by design; the base's header pass would put a title bar inside a
  speech box.

**The close-X note:** `world_map` and `waypoint_ui` extend `Control`, not
`UIPanel`, so `create_close_button()` is not theirs to call -- they are
full-screen surfaces with their own affordance (`waypoint_ui` names it for
a11y). `workbench_ui` and `blacksmith_ui` carry a wide footer **Close** button
in their content, which is a second door, not the header X. Nothing here is
backlog.

**The conversion shape** (every panel now follows it):

```gdscript
func _setup_panel() -> void:
set_title("Guild Management")
set_panel_size(Vector2(450, 550))

func _setup_base_panel() -> PanelContainer:      # only when the tint differs
var panel := super()
panel.add_theme_stylebox_override("panel",
UIStyles.create_panel_style(UIStyles.COLORS.background_dark))
return panel

func _setup_content() -> void:
var main := add_content_to_panel(get_panel())
# ... body ...

func _setup_standard_header() -> void:           # only to add to the row
super._setup_standard_header()
# ... append labels, keep CloseButton last; guard against the second pass
```

Two traps the conversions surfaced, both now written into the code:

1. **The base runs the header pass twice** (`_ready` + a deferred call). An
   override of `_setup_standard_header()` must be idempotent -- without a guard
   `inventory_ui` added a second GoldLabel/LedgerLabel pair.
2. **A panel whose body is not a VBox** (trade's HBox) used to replace `Main`
   with a "Wrapper" to get a header above it. With the base, `Main` IS the
   VBox and the body is its child -- the wrapper hack is gone.

## The table

Columns: the script, its own header line (verbatim, truncated), state, and the
evidence. "named by" lists code/scene sites that reference it, excluding tests.

| script | what it says it is | state | evidence |
|---|---|---|---|
| `ui/admin/admin_dashboard.gd` | AdminDashboard - In-game admin UI panel | UNVERIFIED | named by `ui/admin/admin_dashboard.tscn`, `ui/admin/admin_toolbar.gd`, `ui/components/menu_manager.gd` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/admin/admin_toolbar.gd` | AdminToolbar - Quick access admin toolbar for HUD. | UNVERIFIED | named by `ui/admin/admin_toolbar.tscn`, `ui/hud/hud_layer.gd`, `ui/hud/hud_services.gd` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/community/voting_ui.gd` | VotingUI - In-game UI for community voting | DEAD-IN-PRACTICE | *registry-only*: `island_registry.gd:21,48` preloads it and nothing mounts the registry -- no other site names it, and its own `.tscn` is not loaded anywhere else. |
| `ui/components/action_bar.gd` | ActionBar - Enhanced skill hotbar component | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/hud/hud_integrator.gd`, `ui/hud/hud_layer.tscn` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/action_menu.gd` | ActionMenu - Context/right-click action menu for entities | UNVERIFIED | named by `ui/hud/hud_integrator.gd`, `ui/hud/hud_layer.tscn`, `ui/components/party_frames.gd` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/agent_roster_ui.gd` | AgentRosterUI - the agent roster panel (MenuManager "agents"). | UNVERIFIED | named by `ui/components/menu_manager.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/bank_ui.gd` | BankUI - Vault/Bank interface panel | UNVERIFIED | named by `ui/components/menu_manager.gd`, `ui/components/ui_panel.gd`, `core/services/vault_service.gd` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/blacksmith_ui.gd` | BlacksmithUI - Equipment repair interface | UNVERIFIED | `_setup_accessibility()` names the surface (the 2026-12-04s no-op was fixed in `e204ed6`); no gap found by the mechanical pass |
| `ui/components/boss_health_bar.gd` | BossHealthBar - Raid boss health display | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/hud/hud_integrator.gd`, `ui/hud/hud_layer.tscn`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/buff_bar.gd` | BuffBar - Active effects display | COMPLETE | named widely (98 sites); also preloaded by IslandRegistry |
| `ui/components/channel_settings_ui.gd` | ChannelSettingsUI - the channel-mute consumer (MenuManager panel) | OK | `_setup_content()` 31 is `pass` **on purpose**: content is built lazily by `_ensure_content()` (35) inside the standard Panel/Main shell. Not a stub -- see finding 6 |
| `ui/components/character_panel.gd` | CharacterPanel - Unified in-game character management | UNVERIFIED | named by `ui/components/menu_manager.gd`, `ui/components/ui_panel.gd` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/chat_ui.gd` | ChatUI - In-game chat panel with channels | COMPLETE | names its channels, transcript and message field; `test_chat_dock` + `test_panel_a11y` |
| `ui/components/chronicle_ui.gd` | ChronicleUI -- the Concord Chronicle reader (labs/prd-psy.md section 5) | UNVERIFIED | named by `ui/components/menu_manager.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/combat_log.gd` | CombatLog - Floating combat log and notifications | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/hud/hud_integrator.gd`, `ui/hud/hud_hotkeys.gd` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/compass.gd` | Compass - Directional indicator for waypoints and points of interest | COMPLETE | named widely (15 sites) |
| `ui/components/container_ui.gd` | ContainerUI - the container_opened consumer (MenuManager panel) | UNVERIFIED | named by `ui/components/menu_manager.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/cooldown_indicator.gd` | CooldownIndicator - Visual feedback for rate-limited actions | DEAD-IN-PRACTICE | *registry-only, two hops*: `island_registry.gd:16,43` preloads `cooldown_bar.tscn`, which is the only thing that loads this script (`cooldown_indicator.gd:57`). Nothing mounts the registry. |
| `ui/components/damage_numbers.gd` | DamageNumbers - Floating combat text system | UNVERIFIED | named by `ui/hud/combat_feedback_bridge.gd`, `ui/components/settings_panel.gd`, `core/services/player_config.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/debug_overlay.gd` | DebugOverlay - Visual debug layer for UI inspection | UNVERIFIED | named by `project.godot`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/dialog_ui.gd` | DialogUI - NPC dialog system | COMPLETE | named widely (8 sites); also preloaded by IslandRegistry |
| `ui/components/drag_scroll.gd` | DragScroll - the ONE drag-scroll law for every menu body. | COMPLETE | named widely (20 sites) |
| `ui/components/ferry_dock_ui.gd` | FerryDockUI - the dock front-end (S16.10, prd-ocean-depths sec 9). | UNVERIFIED | named by `ui/components/menu_manager.gd`, `tools/diagnostics/receipts/deck_ride_probe.gd`, `tools/diagnostics/receipts/pans_builds_probe.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/follow_manager.gd` | FollowManager - UI for showing follow status and controls | UNVERIFIED | named by `ui/hud/hud_layer.tscn`, `ui/components/follow_manager.tscn`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/horde_bar.gd` | HordeBar - wave/encounter HUD widget for horde events. | OK | installed by `ui/hud/hud_layer.gd:150` |
| `ui/components/ignore_book_ui.gd` | IgnoreBookUI - the ignore-book consumer (MenuManager panel) | OK | `_setup_content()` 26 is `pass` on purpose, same lazy-build idiom as ChannelSettingsUI |
| `ui/components/interaction_modal.gd` | InteractionModal - an in-canvas modal dialog (play-test round 9) | UNVERIFIED | named by `ui/components/menu_manager.gd`, `ui/social/friends_list.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/inventory_ui.gd` | InventoryUI - Player inventory panel | UNVERIFIED | named by `ui/components/menu_manager.gd`, `ui/components/ui_panel.gd` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/loading_ui.gd` | LoadingUI - the unified loading overlay (round-5 redesign). | UNVERIFIED | named by `ui/hud/hud_layer.tscn`, `ui/components/ui_panel.gd`, `core/autoload/game_manager.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/lobby_ui.gd` | LobbyUI - the S11 lobby panel (owner decision: the lobby is | UNVERIFIED | named by `ui/components/menu_manager.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/loot_drop_visual.gd` | LootDropVisual - floating 3D marker over a ground loot drop. | UNVERIFIED | named by `core/services/ground_loot_service.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/main_menu_bar.gd` | MainMenuBar - In-game menu bar for mobile/desktop panel access | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/hud/hud_layer.tscn`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/menu_manager.gd` | MenuManager - Central HUD manager for Synmergia | COMPLETE | named widely (13 sites) |
| `ui/components/minimap.gd` | Minimap - Enhanced world map component | COMPLETE | named widely (29 sites); also preloaded by IslandRegistry |
| `ui/components/mount_ui.gd` | MountUI - the rider's stable panel (R45, labs/prd-mounts.md sec 9). | UNVERIFIED | named by `ui/components/menu_manager.gd` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/notification_toast.gd` | NotificationToast - Toast notification system | UNVERIFIED | named by `ui/hud/hud_integrator.gd`, `ui/hud/hud_layer.tscn`, `ui/components/tooltip_manager.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/party_frames.gd` | PartyFrames - Party member frames display | UNVERIFIED | named by `ui/hud/hud_layer.tscn`, `ui/components/action_menu.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/premium_shop_ui.gd` | PremiumShopUI - the Concord Sigil vault panel (MenuManager "premium"). | OK | one dead `_unused(_x)` placeholder remains (harmless, no caller); the panel reads BlackMarketService and is gated by `test_premium_lock` |
| `ui/components/quest_ui.gd` | QuestUI - the quest journal panel plus the always-on quest tracker. | COMPLETE | names the journal, its sections and both columns; header added in round 29 |
| `ui/components/quick_access_bar.gd` | QuickAccessBar - Enhanced consumable items hotbar | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/hud/hud_integrator.gd`, `ui/hud/hud_layer.tscn` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/responsive.gd` | Responsive - viewport-class helpers for the UI frame (play-test round 9) | UNVERIFIED | named by `ui/menus/character_select.gd`, `ui/components/world_chart.gd`, `entities/ambience_driver.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/scroll_frame.gd` | ScrollFrame - a scrollable body with overflow hint arrows. | UNVERIFIED | named by `ui/components/main_menu_bar.gd`, `ui/components/settings_panel.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/sea_bar.gd` | SeaBar - the sea-state chip (S14.7.3, the swim book's HUD leg). | OK | installed by `ui/hud/hud_layer.gd:181` |
| `ui/components/secondary_gesture.gd` | SecondaryGesture - one "secondary click" for a pointer and for a finger. | REVIEW | *registry-only*: named by nothing but *no site* -- verify before touching |
| `ui/components/settings_panel.gd` | SettingsPanel - Game settings UI | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/hud/hud_hotkeys.gd`, `ui/hud/hud_layer.tscn` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/shop_ui.gd` | ShopUI - NPC vendor buy/sell panel | COMPLETE | named widely (8 sites); also preloaded by IslandRegistry |
| `ui/components/skill_academy_ui.gd` | SkillAcademyUI - the skill academy panel (learn, train and upgrade skills). | OK | the `get_panel()`/`set_title()` facade is gone (base-box sweep `0a2b1509`); the a11y hook names the surface; header added in round 29 |
| `ui/components/sky_almanac_ui.gd` | SkyAlmanacUI -- the Concord's sky almanac (labs/prd-psy.md section 7) | UNVERIFIED | named by `ui/components/menu_manager.gd`, `tools/diagnostics/receipts/pans_builds_probe.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/sky_totem.gd` | SkyTotem - aurora-window HUD widget. | OK | installed by `ui/hud/hud_layer.gd:159` |
| `ui/components/slot_drag.gd` | SlotDrag - one drag law for slot grids (action bar, quick access, inventory). | UNVERIFIED | named by `ui/components/inventory_ui.gd`, `ui/components/quick_access_bar.gd`, `ui/components/action_bar.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/storm_bar.gd` | StormBar - ROYALE fog-wall HUD widget (S13). | OK | installed by `ui/hud/hud_layer.gd:168` |
| `ui/components/target_frame.gd` | TargetFrame - Target information display | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/hud/hud_integrator.gd`, `ui/hud/hud_layer.tscn` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/title_ui.gd` | Runtime autoload lookups (script-mode-safe; the bare identifiers | OK | no header doc (autoload-lookup boilerplate first) |
| `ui/components/tooltip_manager.gd` | TooltipManager - Unified tooltip system | UNVERIFIED | named by `ui/hud/hud_layer.tscn`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/ui_panel.gd` | UIPanel - Base class for Synmergia UI panels with common functionality | OK | base class; `_setup_panel/_setup_header/_setup_content/_on_open/_on_close` are documented hooks |
| `ui/components/ui_styles.gd` | UIStyles - Common styling constants and factory methods for Synmergia UI | COMPLETE | named widely (44 sites) |
| `ui/components/ui_widget.gd` | UIWidget - Base class for HUD chrome (buff bar, action bar, status bar, | OK | base class reached as `extends UIWidget` from `ui/admin/admin_toolbar.gd:3` -- a class-name reference, invisible to a text scan for its filename |
| `ui/components/virtual_joystick.gd` | VirtualJoystick - COD Mobile-style touch HUD (CanvasLayer). | UNVERIFIED | named by `entities/globe_player.gd`, `scenes/worlds/globe_world.gd`, `core/autoload/input_manager.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/waypoint_beacon.gd` | WaypointBeacon - Visual indicator for waypoints in game world | UNVERIFIED | named by `core/services/waypoint_service.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/waypoint_icon.gd` | WaypointIcon - a waypoint's icon, DRAWN, not a font glyph. | UNVERIFIED | named by `ui/components/waypoint_ui.gd`, `ui/components/compass.gd`, `ui/components/world_map.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/waypoint_ui.gd` | WaypointUI - UI for managing player waypoints | UNVERIFIED | named by `ui/hud/hud_layer.tscn`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/workbench_ui.gd` | WorkbenchUI - the crafting recipe table (S16.9, prd-crafting.md). | UNVERIFIED | named by `entities/globe_player.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/world_chart.gd` | WorldChart - the full map's equirectangular terrain chart. | UNVERIFIED | named by `ui/components/world_map.gd`, `tools/bake_world_chart.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/components/world_map.gd` | WorldMap - the full-screen world map: a spinnable globe with waypoints. | COMPLETE | named widely (9 sites) |
| `ui/hud/combat_feedback_bridge.gd` | CombatFeedbackBridge - the shared in-world combat feedback rows. | UNVERIFIED | named by `ui/hud/hud_layer.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/hud/hud_hotkeys.gd` | HudHotkeys - Single authority for all HUD panel keybinds. | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/components/world_map.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/hud/hud_integrator.gd` | HudIntegrator - Wires the HUD widgets to live game data. | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/components/menu_manager.gd`, `ui/components/container_ui.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/hud/hud_layer.gd` | HudLayer - Top-level CanvasLayer that hosts every in-world HUD widget. | COMPLETE | named widely (11 sites) |
| `ui/hud/hud_services.gd` | HudServices - Wires HUD social panels and admin tools to their | UNVERIFIED | named by `ui/hud/hud_layer.gd`, `ui/components/character_panel.gd`, `core/services/achievement_service.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/islands/island_manager.gd` | Mount orchestrator for the Islands system. | DEAD-IN-PRACTICE | referenced only by `tests/test_islands.gd`; no scene, service or autoload calls `mount_placeholders` |
| `ui/islands/island_placeholder.gd` | Placeholder node for the Islands system. | DEAD-IN-PRACTICE | only `ui/islands/island_manager.gd` names it, and no `.tscn` places one in a world |
| `ui/islands/island_registry.gd` | Static registry mapping island names to UI resources. | DEAD-IN-PRACTICE | referenced only by `tests/test_islands.gd`. It preloads 25 UI scripts/scenes as "islands" (lines 16-30) -- which is why a filename scan makes half this directory look alive. |
| `ui/menus/character_select.gd` | CharacterSelect - Species and class selection screen | COMPLETE | named widely (9 sites) |
| `ui/menus/character_stats_ui.gd` | CharacterStatsUI - In-game character stats panel | HALF-BUILT | the whole UIPanel contract is a facade (lines 21-42): `close()` pass, `is_open()` **always false**, `toggle()` pass, `get_panel()`/`get_content()` null, `set_title`/`set_panel_size`/`show_notification` pass. `open()` -> `_open_impl()` (350) only loads data + refreshes, so the panel can never be closed and any "is it open" caller is told false while it is on screen. Reachable from `entities/globe_player.gd:2206`. |
| `ui/menus/class_card.gd` | ClassCard - Class selection card for character select | UNVERIFIED | named by `ui/menus/character_select.gd`, `ui/menus/class_card.tscn`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/menus/lobby.gd` | LobbyUI - Per-account character list and selection | COMPLETE | named widely (29 sites) |
| `ui/menus/login.gd` | LoginUI - Account login and register (guest play is RETIRED). | COMPLETE | named widely (27 sites) |
| `ui/menus/main_menu.gd` | Runtime autoload lookups (script-mode-safe; the bare identifiers | OK | no header doc (first comment block is autoload-lookup boilerplate); loaded by `project.godot` and `game_manager.gd` |
| `ui/menus/species_card.gd` | SpeciesCard - Species selection card for character select | UNVERIFIED | named by `ui/menus/species_card.tscn`, `ui/menus/character_select.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/player/report_dialog.gd` | *(no header doc)* | DEAD-IN-PRACTICE | *registry-only*: `island_registry.gd:17,44`. No other site names it. Also has no header doc. |
| `ui/respawn/respawn_ui.gd` | RespawnUI - Death screen with respawn options | OK | built by `ui/respawn/respawn_ui_manager.gd:37` (autoload `RespawnUIManager`, `project.godot:93`) |
| `ui/respawn/respawn_ui_manager.gd` | RespawnUIManager - Manages the death/respawn UI | UNVERIFIED | named by `project.godot`, `ui/hud/hud_layer.gd`, `core/services/respawn_service.gd`; no gap found by the mechanical pass and the file was not read line by line |
| `ui/social/achievement_ui.gd` | AchievementUI - Achievement display and progress tracking | GAP | `_setup_accessibility()` 18 is a no-op |
| `ui/social/character_transfer_ui.gd` | Runtime autoload lookups (script-mode-safe; the bare identifiers | OK | no header doc (autoload-lookup boilerplate first) |
| `ui/social/faction_ui.gd` | Runtime autoload lookups (script-mode-safe; the bare identifiers | OK | no header doc (autoload-lookup boilerplate first) |
| `ui/social/friends_list.gd` | Preload const (NOT the bare global class): the --script-mode global | GAP | `_setup_accessibility()` 39 is a no-op |
| `ui/social/guild_ui.gd` | GuildUI - Guild management panel | GAP | `_setup_accessibility()` 27 is a no-op |
| `ui/social/party_ui.gd` | Runtime autoload lookups (script-mode-safe; the bare identifiers | GAP | `_setup_accessibility()` 30 is a no-op; no header doc |
| `ui/social/trade_ui.gd` | Runtime autoload lookups (script-mode-safe; the bare identifiers | OK | no header doc (first lines are autoload-lookup boilerplate) |
| `ui/targeting/target_tooltip.gd` | TargetTooltip - Generic tooltip for any targeting system | UNVERIFIED | named by `ui/components/target_frame.gd`, `ui/player/player_target_tooltip.tscn`, `core/ui/ui_manager.gd` (+IslandRegistry); no gap found by the mechanical pass and the file was not read line by line |

## The 5 panels to fix next

> **Closed 2026-12-04 (the contract round):** 1 (`character_stats_ui` rides the
> base's `_on_open`/`_on_close` now), 3 (`skill_academy_ui`'s nine stubs are
> deleted; the base owns them), 4 (the a11y no-ops were closed by the settings
> round: every panel in the old eight now names its rows) and 5 (`quest_ui` has a
> header and a real a11y pass). Item 2 (the Islands subsystem) is still open and
> is CLOSED: the scaffolding was retired in #275 and its three consumers were
> re-homed (F9 voting, the report action chain, the HUD cooldown bar) -- see
> section 3. Finding 5's "no header" list is cosmetic and
> partly stale: several of those files grew a header below the autoload helpers.
> The 13-panel "still predate the shapes" backlog (2026-11-29j) closed too:
> ten moved onto `_setup_content()`, `admin_dashboard` became a real panel (and
> gained the `closed` signal its toolbar already connected to), and seven
> (`mount_ui`, `ferry_dock_ui`, `premium_shop_ui`, `agent_roster_ui`,
> `channel_settings_ui`, `container_ui`, `ignore_book_ui`) were already standard.
> `test_panel_contract` legs 8-10 fail a re-added `_setup_ui()` hook.

1. **`ui/menus/character_stats_ui.gd`** -- cheapest real win in the list. Either
   implement `open/close/toggle/is_open` against `MenuManager`'s z-stack, or
   delete the surface and move its rows into `CharacterPanel`'s existing Stats
   tab (`ui/components/character_panel.gd`), which already exists and is
   reachable. Today the game ships two stats surfaces and one of them cannot be
   closed.
2. **`ui/islands/*` (with `voting_ui.gd`, `report_dialog.gd`,
   `cooldown_indicator.gd`)** -- a decision, not a build: mount the manager or
   retire the subsystem. Either answer is ~1 commit and unblocks three features
   or removes a dead loader.
3. **`ui/components/skill_academy_ui.gd`** -- five contract methods are
   `null`/`pass` (76-88). It is the clearest evidence that `UIPanel` does not
   actually own its contract: `open/close/toggle` are re-implemented per panel.
   Fixing the base to own them, and deleting the per-panel copies, is the change
   that stops this recurring.
4. **The a11y no-op set (finding 2)** -- eight panels. One shared
   implementation in `UIPanel` (or delete the hook from all eight) turns a
   declared feature into a real one; today every one of those eight claims
   accessibility and delivers a label.
5. **`ui/components/quest_ui.gd`** -- the highest-traffic panel with no header
   and a no-op a11y hook; quest state is the thing a new player meets first.
   Start by writing down what it renders (it has no header to say).

## What this file does not do

- No UI code was changed, so no UI gate was run and nothing was re-verified.
- #174 (theme consistency) was not audited here; where a fix belongs to the
  theme (`ui_styles.gd`, `ui_theme.gd`) this file says so instead of touching it.
- No engine window was opened: "renders" above is the code's account of itself,
  never a screenshot.
- `UNVERIFIED` rows are exactly that -- the mechanical passes found no hole, and
  nobody has read them line by line.
