# T030-SYN-0962Y -- AAA UI polish pass for World Map, Bank, Market, Guild and Party at 1280x720

Task key: T030-SYN-0962Y

## What I checked

I captured and read these panels and states in the Freebuff preview at
1280x720:

- Market with own listing: seller column read `by offlin...` before the fix.
- Bank Account tab: empty status clipped at the right edge.
- Bank Guild tab after guild creation: the tab stayed disabled.
- Guild Settings after Create Guild: the disabled Create Guild button kept a
  yellow focus ring.
- Guild Create dialog, Guild Settings, Members, Invites and Invite dialog.
- Party Invite dialog and a populated Party panel.
- World Map in globe, flat 1.0x and flat zoom views: the Zone pill read
  `Zone`, labels were clipped by the waypoint panel, overlapped each other,
  the title/hint band and pin dots.

Local captures are in the untracked `artifacts/ui_pass_round124/` folder.
The fixed states are `15_world_map_flat_final_1280.png`,
`16_world_map_flat_zoom_final_1280.png`,
`18_world_map_globe_settled_1280.png`,
`19_bank_account_fixed_1280.png`,
`20_guild_settings_focus_fixed_1280.png`,
`21_bank_guild_fixed_1280.png` and
`22_market_listings_fixed_1280.png`.

## What I fixed

1. **WORLD MAP ZONE PILL.** Zone registration can run before the HUD builds
   the map. `_apply_zone_record` now handles both paths, and
   `expand_to_fullscreen` seeds the pill from the local body's live zone with
   `_seed_zone_from_body`. The Zone pill shows `Haven`.

2. **WORLD MAP LABEL LAYOUT.** `_declutter_labels` now:
   - restores labels hidden by an earlier crowded pass;
   - reserves pin dot rects so a dot never draws over a label;
   - keeps labels out of the title, hint and chart status band, and out of
     the waypoint panel;
   - offers a column to the right of the waypoint panel when the left side
     is covered;
   - tries a nearby column of spots and hides a label if no clear spot
     exists.
   `_toggle_waypoint_panel` re-runs the layout when the panel opens or
   closes. These keep-outs apply only on the real full-screen map, so the
   bare probe keeps the authored two-pin fan and lone-pin offset.

3. **BANK TABS AND GUILD VAULT.** `_on_open` refreshes the tab locks on every
   open, so the Guild tab enables after guild creation and falls back to
   Personal if the player is no longer in a guild. `GuildService.create_guild`
   now asks `VaultService.init_guild_vault` to create the guild vault, so the
   Guild tab opens as an empty 0/200 vault instead of saying "No vault is open
   on this tab." The Account and Guild empty lines drop the leading `The `
   so they fit at 1280 while still saying "Use Deposit to store items from
   your bag."

4. **MARKET SELLER COLUMN.** The seller label minimum width grows from 72 to
   120 px, so `by offline_295548` reads whole.

5. **MODAL FOCUS RETURN.** `InteractionModal.close_modal` restores focus only
   to a valid, visible, enabled control. The disabled Create Guild button no
   longer keeps a yellow focus ring after the guild is created.

## Checks

- `test_parse_check`: passes.
- `test_world_map_panel`: 43 passed.
- `test_world_map`: 19 checks passed.
- `test_world_map_globe_controls`: 40 passed.
- `test_map_tracking_and_regions`: 62 checks passed (including the two-pin
  fan and lone-pin offset legs).
- `test_market_panel`: 30/30 passed.
- `test_bank_pane`: 36 passed.
- `test_interaction_modal`: 35 passed.
- `test_guild_panel`: 38 passed.
- `test_party_panel`: 42 passed.
- `test_crafting_trade_pass13`: 67 passed.
- `test_economy_vault_refusal`: 28 passed.

The temporary preview export was not committed; `web/game.pck.hash` is
unchanged and the untracked captures were not committed.
