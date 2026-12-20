# T037-SYN-CEF1Q -- AAA UX pass: Trade check, Lobby, Session, Mounts, Market, Agent Roster and Report Player at 1280x720

Task key: T037-SYN-CEF1Q

## What I checked

I captured and read these panels in the Freebuff preview at 1280x720:

- Trade with no trade in progress, after the offer-strip floor fix.
- Lobby on the Bouts tab.
- Session offline with no seats.
- Mounts with no mounts.
- Market with an empty bag and no listings.
- Agent Roster with no attached agents.
- Report Player with the default abuse type.

Local captures are in the untracked `artifacts/ui_pass_round126/` folder.

## What I fixed

1. **TRADE STRIP CONFIRMED.** `01_trade_fixed_1280.png` shows `+ Item` and
   `+ Gold` at 44 px, level with the Accept and Cancel verbs. The empty cards
   sit centred in both columns.

2. **AGENT ROSTER HINT.** The bottom hint was cut to one ellipsised line
   ("Agents do not respawn on their own. Re-enable one to send its body back
   into the ..."). It now shows two authored caption lines in full, with the
   whole sentence as one line in the tooltip. The empty card and the
   `Re-enable all` footer are unchanged. Fixed capture:
   `08_agent_roster_fixed_1280.png`.

3. **REPORT PLAYER FORM.** Six full-width type stops pushed the `Player Name`
   field and the `Description` box below the scroll fold, so the first view
   ended on a clipped heading. The type picker is now a two-column grid of the
   same six `TabButton` stops in the same order and one `ButtonGroup`. At
   1280x720 the first view shows all six types, the full `Player Name` field
   and the top of the description box. Fixed capture:
   `09_report_fixed_1280.png`.

4. **SESSION LOBBY EMPTY STATE.** An offline lobby had two offline lines
   ("Session: offline" under the buttons and "Session offline. Press Host or
   Join." at the bottom), a large blank scroll box, and a lone "Nobody has
   joined." pinned under it. The seat area now uses the shared centred card
   ("No one has joined yet" in the gold title variation, one caption hint).
   The blank seat scroll stays hidden until a seat exists. The duplicate
   "Session: offline" row is gone; the bottom live status line stays as the
   one place that names the state and the next step. Fixed capture:
   `10_session_fixed_1280.png`.

## What looked clean

Lobby (Bouts), Mounts, and Market fit the 1280x720 frame with readable text
and tap-floor controls. I changed nothing in those panels.

## Checks

- `test_parse_check`: passes.
- `test_shop_report_panel`: 68 passed, 0 failed.
- `test_waypoint_roster_panel`: 120 passed, 0 failed.
- `test_net_lobby`: 39 passed, 0 failed.
- `test_net_lobby_admin_panel`: 146 passed, 0 failed.

The temporary preview export was not committed; `web/game.pck.hash` is
unchanged and the untracked captures were not committed.
