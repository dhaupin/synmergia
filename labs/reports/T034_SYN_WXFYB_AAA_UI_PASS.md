# T034-SYN-WXFYB -- AAA UI pass: Waypoints, Faction, Titles, Progress panels, Notification Center, Friends, Trade and Rooms at 1280x720

Task key: T034-SYN-WXFYB

## What I checked

I captured and read these panels and weak states in the Freebuff preview at
1280x720:

- Waypoints with no saved waypoints.
- Faction with all four standings.
- Achievements, Titles, Sky Almanac, Chronicle and the Vote Board.
- Notification Center with an empty history.
- Friends with an empty list.
- Trade with no trade in progress.
- Rooms with the full room list.

Local captures are in the untracked `artifacts/ui_pass_round125/` folder.

## What I fixed

1. **WAYPOINT FLOOR SIZES.** The panel is built once at boot. When the boot
   glass was smaller than 1280x720, the footer verbs (`+ New Waypoint`,
   `Clear All`) and the edit/create sheets kept a 112 px floor. Controls that
   stand at the tap floor are now tagged, and `_refresh_floor_sizes` resets
   them on open, on refresh and when the viewport resizes. The fixed capture
   is `11_waypoints_fixed_1280.png`.

2. **ONE KEY, ONE JOB FOR N.** N opened the Notification Center and the
   Faction panel at the same time. The Faction panel stayed behind the center
   after it closed. The Faction shortcut moved to `Home` in `KeybindLaw`, so N
   opens only the Notification Center. `test_notification_center` now fails if
   another panel key claims N.

3. **NOTIFICATION CENTER EMPTY STATE.** An empty history drew a bare sentence
   near the top of a tall empty box, and Clear All was still enabled. The empty
   state is now the shared centred card: gold `No notifications yet.` title,
   one hint line, and Clear All is disabled with `Nothing to clear.` while the
   history is empty. The fixed capture is
   `10_notification_center_fixed_1280.png`.

4. **TRADE OFFER STRIP FLOOR.** `_refresh_floor_sizes` reset the four action
   buttons but not the `+ Item` / `+ Gold` row or the matching right-column
   spacer. On a small boot glass those kept the boot floor and drew 156 px
   tall at 1280x720. Both containers now re-read the live floor with the
   buttons. The fix is pinned by `test_trade_panel`; I did not capture a new
   browser frame after this last change.

## What looked clean

Faction, Achievements, Titles, Sky Almanac, Chronicle, the Vote Board,
Friends and Rooms fit the 1280x720 frame with readable text and no clipped
controls. `12_friends_clean_1280.png` records Friends without the stray
Notification Center behind it.

## Checks

- `test_parse_check`: passes.
- `test_waypoint_roster_panel`: 120 passed, 0 failed.
- `test_notification_center`: 11 passed, 0 failed.
- `test_menu_feedback_pass13`: 67 passed, 0 failed.
- `test_input_law`: 35 passed, 0 failed.
- `test_menu_keys`: 47 passed, 0 failed.
- `test_hud_hotkeys`: 26 passed, 0 failed.
- `test_trade_panel`: 48 passed, 0 failed.

The temporary preview export was not committed; `web/game.pck.hash` is
unchanged and the untracked captures were not committed.
