# T021-SYN-TDRKZ -- AAA UI polish pass: Bank, World Map, Market, Guild, Party

Task key: T021-SYN-TDRKZ

## What I checked

I captured and read these panels at 1280x720 in the Freebuff preview:

- Bank (opened near the Village Banker; the menu gate needs a banker close by);
- Market;
- World Map (full screen);
- Guild Management;
- Party.

Local captures are in the untracked `artifacts/ui_pass_round123/` folder.
`06_bank_gate_toast_1280.png` records the Bank gate toast away from a banker.

## What was clean

Bank, Market, Guild Management, and Party fit the 1280x720 frame with tap-floor
controls, readable columns, and no clipped text. I did not change their layout.

## What I fixed

1. **CHAT DOCK DREW OVER THE FULL WORLD MAP.** The chat dock lives on the
   MenuManager CanvasLayer above the map's HudLayer. `WorldMap` now hides the
   chat dock while the full map is open and restores its previous visibility
   when the map closes. The recapture shows the map and controls without the
   chat bar over the bottom-left corner.

2. **MAP LABELS HALF-HIDDEN BY THE ZONE PILL.** Map pin labels were only kept
   above the bottom control bar, so a label near the foot of the globe could
   sit behind the Zone pill. `_declutter_labels` now caps label tops above the
   Zone pill's top edge (canvas height - 128 px).

3. **BANK GATE TOAST COVERED THE COMBAT LOG HEADER.** At 1280x720 the minimap
   and buff bar blocked the top-right toast column, so the placement ladder fell
   to the left column and painted "Find a banker to access the vault." over the
   Combat Log title. `NotificationToast._wide_column` now has one more fallback:
   a full column at the right frame edge dropped below the panels that block it.
   The toast now draws at the right, under the buff bar, clear of the Combat Log.

4. **INVENTORY DOCK GUARD ON SHORT FRAMES.** The previous pass slid a
   left-docked bag below the top-centre Hero plate. On an 800x450 frame that
   left too little height for the bag's own content, so the bag grew down over
   the self frame (caught by `test_chrome_no_overlap`). The yield now applies
   only when at least 280 px remain below the plate; at 1280x720 it still slides
   down, and at 800x450 it keeps the old non-overlapping rect.

## Notes

The first World Map capture showed "Charting the world... 93%" with the flat
blue placeholder square. A later capture after charting finished showed the
globe map. The full map draws the globe disk centered in the 1280x720 frame.

## Checks

- Runner: `test_world_map_panel`, `test_world_map`,
  `test_map_tracking_and_regions`, `test_toast_band`, `test_toast_viewport`,
  `test_notification_toast`, and `test_parse_check` passed.
  The shared runner could not write `/tmp/syn_test_chrome_no_overlap.log` or
  `/tmp/syn_test_parse_check.log` (permission denied from another user's /tmp
  files), so those two were run directly with Godot.
- Direct: `test_chrome_no_overlap` 123 passed, 0 failed;
  `test_inventory_readout` 41 passed, 0 failed; `test_parse_check` exit 0.

The temporary preview export hash in `web/game.pck.hash` was reverted; the
untracked captures were not committed.
