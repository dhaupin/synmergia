# T056-SYN-73HWW: AAA UX pass (10 items + 1280x720 panel review)

Task key: T056-SYN-73HWW

Branch: `cairn` (draft PR #340). Base merged at `93718a15` after renumbering
because the shared cairn branch moved: T041-SYN-VB6M6 (taken by
T041-SYN-Y746E), T050-SYN-NX9EJ (taken by T050-SYN-P2TVS), and
T055-SYN-Q13VT (taken by T055-SYN-LOGSCALE).

## The 10 ranked items

1. **Combat Log opens clean.** It starts closed on spawn. F8 or the menu row
   opens it. The header X, F8, or Escape closes it. Escape only closes the log
   when it is the topmost surface (no menu, modal, open chat dock, or expanded
   menu bar). Open and close are announced, and the accessible description says
   "Press F8 to show or hide this log." (`combat_log.gd`, `hud_hotkeys.gd`).
2. **F11 is Report Player only.** The debug overlay no longer listens to F11;
   it toggles on backtick (`KEY_QUOTELEFT`) and its hint reads
   "Backtick = toggle" (`debug_overlay.gd`).
3. **Titles pane has no repeated empty copy.** The empty card owns the hint, the
   bottom status line hides while empty, and the panel is 520x460 instead of a
   500-tall box with a dead gap (`title_ui.gd`).
4. **Market empty and seller copy.** Empty-state copy now says
   "Spare items listed by players show up below." and "Items you list with the
   form above show up here." The empty picker row says "No listable items" and
   the SellHint owns the empty-bag reason. Listings store the hero's display
   name ("Hero") instead of the raw offline/account id, with the id kept as a
   fallback for headless tests (`market_ui.gd`, `market_service.gd`).
5. **Lobby Bouts empty state.** The queue uses the shared centred card
   ("No one is queued for this mode" / "Queue up above to be first in line.")
   and the mode line says "Groups in queue: %d" (`lobby_ui.gd`).
6. **Session pane wording and spacing.** The hint is "Host or join a session on
   this machine.", a separator divides the setup form from the roster, and the
   offline status reads "Offline. No session is running."
   (`net_lobby_ui.gd`).
7. **1280x720 panel sweep.** Captured and read every reachable panel at
   1280x720 (Character, Inventory, Equipment, Stats, Skills, Titles, Guild,
   Party, Friends, Quests, World Map, Waypoints, Market, Achievements, Rooms,
   Lobby Bouts, Session, Trade, Transfer, Settings tabs, Vendor Buy/Sell, Bank
   tabs, Workbench, Premium Sigil Vault). Panel-by-panel findings are listed
   under "Defects found and fixed in the sweep".
8. **Live-data review.** Built live states with the agent hook and a real hero:
   populated personal vault (2/100, stacks + toast), populated guild vault
   (1/200), created guild ("Haven Wardens [HW]", 1 member), market listing,
   joined Haven Coliseum (1/12), pending friend request, created waypoint,
   populated workbench and Sigil Vault. Friends requests populated and active
   Trade need a second live player, which offline mode cannot provide.
9. **Scroll tails on list panes.** Achievements and Room Board lists end in a
   `ScrollTail` spacer at `UIStyles.space("sm")`, so the last row clears the
   panel edge (`achievement_ui.gd`, `room_board_ui.gd`).
10. **Hero creation shows progress.** The Character Select play button guards
    against a second press and reads "Creating hero..." while creation runs
    (`character_select.gd`).

## Defects found and fixed in the sweep

- **Bank covered by the banker dialog.** A dialogue choice that opens a full
  panel (shop, vault, trade) now ends the conversation first. Bank, shop, and
  trade panels are no longer hidden behind the stale dialog box
  (`dialog_service.gd`). Live check: "Say: Open the vault." closed the dialog
  and showed Bank (`artifacts/ui_pass_round127/01_bank_fixed.png`).
- **Shop Sell repeated its empty sentence.** The empty card already says
  "Nothing to sell yet"; the info line no longer repeats it (`shop_ui.gd`).
- **Character Skills points math.** The old line double-subtracted spent
  points and used an ambiguous slash. It now reads
  "Skill Points: N available, N spent" from the earned/available pair
  (`character_panel.gd`).
- **Waypoints Clear All when empty.** The button is disabled with the reason
  "No waypoints to clear." until a row exists, then re-enables. Unnamed
  waypoints now number from the list ("Waypoint 1") instead of saving a Unix
  timestamp name (`waypoint_ui.gd`).
- **Action menus ignored NPC offerings and Craft opened station 0.**
  `TargetingManager.set_target` now ingests `npc_data` from the target node,
  like the raycast resolver. This filters each NPC menu to its real offerings
  (Underdeck Fixer: Talk, Trade, Sigil Vault; Tidewright: Talk, Quests, Trade,
  Craft) and routes Craft at Tidewright to station 2, "The Workbench", instead
  of "Hand Crafts" (`targeting_manager.gd`).
- **Workbench panel landed at (0,0) and under the HUD.** `UIPanel` now seats a
  centred panel through `seat_board` when its parent box is zero (a root
  UIPanel under a Node3D), and `globe_player` mounts the Workbench, Blacksmith,
  Skill Academy, and Character Stats panels on a high CanvasLayer above the
  HUD. Live check: Workbench is centred, readable, and its Close footer is on
  top of the action bar (`ui_panel.gd`, `globe_player.gd`,
  `artifacts/ui_pass_round127/37c_workbench_final.png`).
- **Raw ids in Room Board and Market.** Rooms shows "Hero (you)" instead of
  "offline_278269 (you)"; Market shows "by Hero" on listings. Both keep the id
  fallback when no hero names the seat (`room_board_ui.gd`, `market_ui.gd`,
  `market_service.gd`).
- **Developer copy in the Sigil Vault.** Pack price labels no longer say
  "(not wired)", and the Tide/Depths roll descriptions no longer leak
  "Documented shape: append real entries here..." instructions
  (`payment_skus.tres`, `loot_black_market_tide.tres`,
  `loot_black_market_depths.tres`). Live check:
  `artifacts/ui_pass_round127/36b_premium_fixed.png`.

## Tests (after merging base 8bacc4a5, before the T055 logging rebase)

Parse: `test_parse_check` 1373 compiled, 1 baselined, 0 BROKEN.

- `test_achievements_panel` 55/0, `test_room_board` 55/55,
  `test_character_inventory_pass13` 71/0, `test_shop_pane` 37/0,
  `test_dialog_flow_live` 40/0, `test_dialog_modal_panel` 74/0,
  `test_dialogue_quest_reward` 22/0, `test_waypoint_roster_panel` 122/0,
  `test_titles_panel` 54/0.
- `test_market_ui` 37/37, `test_market_panel` 31/31,
  `test_workbench_panel` 62/0, `test_crafting_trade_pass13` 67/0,
  `test_offering_doors` 22/0, `test_npc_press_one_door` 19/0,
  `test_action_menu_verbs` 105/0, `test_npc_menu_legs` 22/0,
  `test_blacksmith_panel` 54/0, `test_panel_contract` 48/0,
  `test_shop_report_panel` 68/0.
- `test_character_select_fit` 13/0, `test_character_select_zone` 11/0,
  `test_ui_loading` 33/0, `test_lobby_select_panel` 103/0,
  `test_menu_feedback_pass13` 67/0, `test_a11y_announcer` 39/0,
  `test_a11y_live_regions` 27/0, `test_combat_hud_panel` 134/0,
  `test_combat_log_readout` 39/0, `test_hud_hint_chrome` 78/0.
- `test_payment_skus` 20/0, `test_sigil_sink_catalog` all OK.

Note: `test_parse_check` still prints one baselined `login.gd` load error from
the existing parse baseline; the broken count is 0.

## Live preview limits

- Captures are 1280x720 PNGs in untracked
  `artifacts/ui_pass_round127/`; they are not part of the commit.
- `ContainerUI` has no gameplay caller of `SlotService.open_container` in this
  build, so it could not be opened live. It was not changed. The live storage
  path is the bank vault in `BankUI` / `VaultService`; house storage and
  saddlebags are not shipped (`labs/prd-housing.md`).
- Populated Friends/Requests and an active two-player Trade need a second live
  player; offline mode could not seed them. The pending friend request toast,
  requests empty state, and the populated guild/bank states were reviewed.
- Web PCK was rebuilt for preview; `web/game.pck.hash` was restored after each
  export.
