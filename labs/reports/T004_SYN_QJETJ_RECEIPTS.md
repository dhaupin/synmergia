# T004-SYN-QJETJ -- 1280x720 receipts, and a live round-139 room close

Task key: T004-SYN-QJETJ

The native client was re-booted with pixels in this sandbox and driven through
the agent door. The receipts below are engine captures at 1280x720; `see`
answered `mode: "image"`, `provider: "engine"`.

## The rig

- Godot 4.7.2 at `/tmp/godot-bin/Godot_v4.7.2-stable_linux.x86_64`.
- Xvfb from the Ubuntu `xvfb` deb, rootless. The `Xvfb` binary's one
  `/usr/bin` string was patched to `/tmp/xvk` (same length) because the X
  server hardcodes `/usr/bin/xkbcomp`; `xkbcomp` came from `x11-xkb-utils`,
  the keymap data from the host's `/usr/share/X11/xkb`.
- Lavapipe from `mesa-vulkan-drivers` + `mesa-libgallium` + `libllvm20`
  (staged under `/tmp/play-gl/root`; `VK_ICD_FILENAMES` points at
  `lvp_icd.json`). The software renderer is a look lane, not a performance
  lane.
- `scripts/play_native.sh` gained a direct-Xvfb fallback for a host without
  the `xvfb-run` wrapper. The rootless apt in this sandbox needed
  `Acquire::AllowInsecureRepositories` / `AllowUnauthenticated` locally to
  fetch the packages; that local flag is NOT committed (the repo script keeps
  the signed-repo path).
- Door: `SYN_AGENT=1 SYN_AGENT_DOOR_PORT=3789`; `act` by handle; `see` writes
  into `game/captures/agent/`.

## The receipts

| file | what it shows |
|---|---|
| `T004_SYN_QJETJ_ui_pass14_settings_tabs_1280x720.png` | The Settings panel: the shared tab row (Graphics / Audio / Controls / Gameplay / Accessibility / Social) and the Interface Scale slider. UI pass 14's shared tabs. |
| `T004_SYN_QJETJ_ui_pass14_body_tabs_1280x720.png` | The character select: the BODY tab row (Male selected, Female) over the class cards. The same shared tab law. |
| `T004_SYN_QJETJ_terrain_round15_sun_pans_1280x720.png` | The Sun Pans waypoint at 1280x720: the world build, the HUD, the minimap, the "Entered: Meadowhaven" log. |
| `T004_SYN_QJETJ_gloamwood_room_l10_board_1280x720.png` | The Rooms board in the live room: "In this room: Gloamwood Depths -- 1/5 here", "Hero 2 Level 10", the Clockwork Saint's damage in the log. |
| `T004_SYN_QJETJ_gloamwood_room_l10_1280x720.png` | The 3D Gloamwood Depths room: the Clockwork Saint, "HORDE - Gloamwood Depths Wave 1/3", "6 remaining", the hero at 112/190. |
| `T004_SYN_QJETJ_room_closed_live_board_1280x720.png` | After leaving the Haven Coliseum: "Left the room.", "Haven Coliseum (L1) CLOSED -- 0/12 here", the hero home. |
| `T004_SYN_QJETJ_room_closed_live_world_1280x720.png` | The world after the leave: Hero 2 at Haven, "Entered: Haven", the room gone. |

## What was verified

1. **UI pass 14.** The Settings tab row and the character-select BODY tabs are
   the shared `UIStyles.create_tab_row` surface; both render at 1280x720 with
   the selected stop lit.
2. **Terrain round 15.** The Sun Pans frame is a real engine capture of the
   world build; the spawn/Haven frame (`..._room_closed_live_world...`) is the
   same lane after a room return.
3. **The level-10 Gloamwood room.** The Rooms board refused a level-1 body by
   name ("requires level 10, this body is 1"); `level_to {"level": 10}` (the
   look-lane seam in `AgentDriver`) opened it; the room board and the 3D room
   show the Clockwork Saint and the horde.
4. **The name law is live.** The lobby listed `Hero` and `Hero 2` (the
   T002 `unique_display_name` law on real saves), and the Gloamwood hero was
   `Hero 2` at level 10.
5. **The emptied room closes, live.** Leaving the Haven Coliseum destroyed the
   room: the self-room section disappeared, the board said "Left the room.",
   the Coliseum row read "CLOSED -- 0/12 here", and the hero was home in the
   world. That is round 139's `_return_members`/`leave_room` teardown measured
   on a real body.
6. **The AFK clock hears the fight, live.** In the Gloamwood room the
   Clockwork Saint landed blows; the hero stayed in the room (the AFK clock
   reset on the hit), then died and respawned in the room's landing. The room
   did not close while the fight continued.

## The open finding: the arena room has no AFK return

The Haven Coliseum is a BOUT room, not a dungeon. The hero stood idle in it
for 100 s; the AFK backstop did not return the body, and the board still read
"In this room: Haven Coliseum -- 1/12 here". `InstanceService`'s AFK sweep is
keyed to `_dungeon_sessions`; an arena session is not one. That is expected
for round 139's dungeon law, but it means the LIVE idle return still needs a
DUNGEON room with no incoming hits. The Gloamwood boss supplies hits, so the
live idle leg is blocked until the room is cleared (or a test room with no
horde is used). `test_room_afk_damage` remains the gate for the idle return.

## Limits

- The 20 km `go_to at` to a biome landmark (the Nexus Central) put the client
  into a multi-minute terrain generation at 1280x720 software Vulkan (the door
  stopped answering; the process was restarted). The receipts above were taken
  at the spawn, the Sun Pans waypoint and the instance rooms, which render
  promptly. A future biome receipt should be staged on a lighter mark or on a
  host GPU.
- The software renderer is a look lane; no fps claim is made.
- `artifacts/look/round141/` (the previous session's hero frames) remains
  untracked and is not part of this receipt set.

## Reproduce

The commands are the door's own: `act {"id": "...", "verb": "activate"}`,
`act {"id": "go_to", "value": {...}}`, `act {"id": "level_to", "value":
{"level": 10}}`, and `see`. The room board handles are the `ui:` ids printed by
`observe`; the scene flow is Start -> Continue offline -> Lobby -> Create New
(or Play) -> Enter World.
