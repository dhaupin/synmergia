# T014-SYN-CGZ8E -- AAA UI pass: grass-green CTA, steppers, Market, Transfer, Admin, tabs

Task key: T014-SYN-CGZ8E

This pass replaces the mint/emerald "AI green" primary button with a darker
grass-green family, finishes the shared stepper and tab laws, tightens the
Market sell form and Admin catalog, and carries the same AAA treatment across
the menu, social, community and HUD panels. The named screens were captured and
checked at 1280x720 in the Freebuff preview.

## What changed

- `game/ui/components/ui_styles.gd`: the palette's green CTA family is now
  grass green (`accent_green` 0.32/0.68/0.20, `accent_green_dark`
  0.24/0.52/0.14, `accent_green_deep` 0.13/0.29/0.08) in place of the old
  emerald values. Every pane reads these tokens through the one palette.
  `create_tab_button` now takes the live tap floor as its minimum height, not
  only a 100 px width.
- `game/core/ui/ui_theme.gd`, `game/tests/test_a11y_contrast.gd`: comments now
  name the grass-green primary; the contrast gate keeps passing with the
  near-black CTA ink.
- `game/ui/components/quantity_stepper.gd`: the value label widens with its
  digit count, the minus/more buttons disable at the min/max bounds, and the
  floor refreshes on viewport `size_changed`.
- `game/ui/components/market_ui.gd`: the sell form is split into two rows
  (`SellItemRow`: bag picker + List it; `SellValueRow`: Qty + Price steppers),
  captions are centred, bag picker tooltips name their action, and `PANEL_H`
  rises to 650 so the empty board and proceeds row fit with no scroll.
- `game/ui/components/lobby_ui.gd`: "Send Challenge" and "Post / Update" now
  expand across the row.
- `game/core/admin/admin_catalog.gd`: the Catalog title uses the shared panel
  title, the spawn row has a "Qty" label, and an empty-state caption is toggled
  when the list has no rows.
- `game/ui/admin/admin_toolbar.gd`: opening the dashboard now builds the same
  script-built `UIPanel` the MenuManager and gates use, mounts it on the HUD
  layer above the HUD, and calls `open()`. The old `.tscn` root was a full-rect
  `PanelContainer` that ignored the base panel seat, and `UIPanel` boots hidden,
  so the toolbar previously left the dashboard in the tree and never drew it.
- AAA passes from the parallel lanes across the remaining UI levels:
  - menus: `character_select.gd/.tscn`, `lobby.gd/.tscn`, `menu_backdrop.gd`,
    `respawn_ui.tscn` move scene colour literals onto palette tokens;
  - panels and dialogs: `character_panel.gd` modal actions and equip picker are
    themed, named and at the live tap floor; `bank_ui.gd` deposit rows are
    focusable and named; `chat_ui.gd`, `damage_numbers.gd`,
    `combat_feedback_bridge.gd` use palette tokens;
  - social/community: `friends_list.gd`, `guild_ui.gd`, `trade_ui.gd`,
    `voting_ui.gd` add accessible names/live regions and tap-floor controls;
  - shared chrome: `main_menu_bar.gd` uses palette fallbacks and
    `scroll_frame.gd` arrows take the tap floor.

## Preview check (1280x720)

Captured in the Freebuff preview and inspected at 1280x720 (local untracked
artifacts under `artifacts/ui_pass_round121/`):

- Lobby Bouts tab: shared tab row at 100 px wide and tap floor high; Queue Up
  reads grass green; layout fits.
- Lobby LFG tab: Lvl steppers at the tap floor, minus disabled at the minimum,
  Post / Update expands full width.
- Market panel: two-row sell form fits, captions centred, empty board and
  proceeds row visible with no scroll.
- Transfer panel: Gold stepper spreads minus, expanding value and plus across
  the row at 44 px stops; all content fits.
- Admin Dashboard Shell and Catalog tabs: the panel opens through the toolbar
  at 1100x700, title and six shared tabs draw, the shell shows its welcome and
  status bar, and Catalog shows its title, search field, category tabs, list
  and Qty/Spawn/Refresh row. The toolbar fix above came out of this capture:
  the dashboard had been invisible and drawn under the HUD.

Issues fixed during the pass: the Admin dashboard mount/visibility bug; Market
height and sell-form fit; stepper bounds and value width; LFG/Lobby button
expansion; tab tap-floor height; Catalog title/label/empty state.

## Checks

Godot 4.7.2 headless, on `cairn`:

- UI gates and related panel tests, 26 passed, 0 failed:
  `test_ui_theme`, `test_a11y_contrast`, `test_ui_buttons`, `test_ui_type_scale`,
  `test_ui_runtime_pass14`, `test_lobby_select_panel`, `test_market_panel`,
  `test_market_ui`, `test_transfer_panel`, `test_net_lobby_admin_panel`,
  `test_admin_catalog`, `test_shop_pane`, `test_trade_panel`,
  `test_panel_reseat`, `test_panel_a11y`, `test_friends_panel`,
  `test_guild_panel`, `test_party_panel`, `test_achievements_panel`,
  `test_faction_panel`, `test_voting_panel`,
  `test_character_panel_readability`, `test_character_panel_tab_nav`,
  `test_chat_dock`, `test_damage_numbers_fade`, `test_crafting_trade_pass13`.
- Additional UI gates, 9 passed through the runner (`test_ui_motion`,
  `test_ui_doors`, `test_menu_bar_fit`, `test_bank_pane`,
  `test_chat_header_doors`, `test_equip_pane_rows`, `test_panel_bounds`,
  `test_a11y_live_regions`, `test_a11y_surface_rows`).
  `test_chrome_no_overlap` and `test_combat_hud_panel` could not write the
  runner's shared `/tmp/syn_*.log` (owned by another user) and were run
  directly: 123 passed / 0 failed and 128 passed / 0 failed.
- `python3 scripts/task_ids.py check`: task keys ok.

Not run: full `--all`; live admin access (the preview used a temporary local
visibility flag that was reverted before the final export and is not in this
change).
