# T020-SYN-SX6KW -- AAA UI polish pass at 1280x720

Task key: T020-SYN-SX6KW

## What I checked

I captured and read the next panels in the Freebuff preview with the browser at
1280x720 before the world loaded (so the HUD was built at that size):

- world baseline;
- Settings;
- Quests;
- Skills;
- Housing;
- Mounts;
- Blacksmith;
- Inventory;
- Character.

Local captures are in the untracked `artifacts/ui_pass_round122/` folder
(`01_world_baseline_1280.png` through `09_character_1280.png`).

## What I fixed

1. **TAP-FLOOR REFRESH ON RESIZE.**
   - `UIStyles.create_tab_button` tags tab buttons with `tap_floor_tab`.
   - `UIPanel.refresh_floor_chip_sizes` refreshes the height of those tab
     buttons without changing their width.
   - `QuestUI._refresh_floor_sizes` resets each tab button to the live floor.
   - `ScrollFrame._refresh_arrow_floor` resets its arrow buttons to the live
     floor. The Settings down arrow no longer draws at 56x151; it is 56x44.
   - The Quest tabs no longer draw 157 high; they are 44 high.

2. **PANEL SEAT TRACKING.** `UIPanel._clamp_panel_to_viewport` moved a panel
   to keep it on screen but did not record that new seat position, so later
   re-seat passes skipped it and it kept an oversized box. It now records the
   shifted position. `open()` also asks for one deferred clamp after layout.
   `MountUI._reseat_if_open` re-measures from its authored minimum so the panel
   shrinks back to its rows. The Mounts board was 460x699 (past the 92 % cap,
   2 px from the bottom edge); it is now content-sized and centered.

3. **MOUNTS BOARD WIDTH.** `PANEL_W` is 520 and `ACTION_BTN_W` is 190. The
   "Reclaimer Ribs -- 400 Reclaimer Favor" row now shows its full label beside
   its Buy button, and all seven shop rows fit inside the centered board.

4. **INVENTORY HEADER UNDER THE HERO PLATE.** A left-docked bag overlapped the
   top-centre Hero / Level plate, hiding the Close X under it. `_dock_panel`
   now slides a left-docked sheet below the plate and keeps its bottom edge.

Blacksmith and Character were clean when opened alone. Skills and Settings
show the next scroll row clipped at the scroll viewport edge; that is normal
scroll content and I did not change it.

## Checks

- `test_mount_panel`, `test_housing_mount_pass12`, `test_panel_reseat`,
  `test_panel_bounds`: 4 passed.
- `test_inventory_readout`, `test_character_inventory_pass13`,
  `test_mount_panel`, `test_panel_reseat`, `test_panel_bounds`: 5 passed.
- `test_ui_runtime_pass14`, `test_ui_buttons`, `test_ui_theme`,
  `test_settings_panel_options`, `test_quest_chart_pass12`,
  `test_quest_ui_readout`, `test_back_chip_top`, `test_back_chip_doors`,
  `test_menu_back_stack`, `test_panel_openers`: 10 passed.
- A no-owned-mount probe (the live preview state) measured the Mounts board at
  520x546, centered at (380, 87) on the 1280x720 canvas, with 290 px labels.

The temporary preview export hash in `web/game.pck.hash` was reverted; the
untracked captures were not committed.
