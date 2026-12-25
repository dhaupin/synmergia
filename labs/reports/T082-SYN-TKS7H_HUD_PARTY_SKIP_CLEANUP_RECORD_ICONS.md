# T082-SYN-TKS7H: HUD party poll skips unchanged rows, workspace cleanup, 21 record icons

Task key: T082-SYN-TKS7H. Branch `freebuff/c3e5782064b794bec2c2f60a` (PR #358 on
`cairn`), on top of `b62fd543`.

## 1. HudIntegrator skips an unchanged party row list

`game/ui/hud/hud_integrator.gd` rebuilt the rows every 0.5 s and always called
`_party_frames.update_party(rows)`. With no party it pushed `[]` every tick,
which hid rows another owner had pushed straight into the column.

- New fields `_party_rows` and `_party_rows_known`, reset in `bind()`.
- `_refresh_party_frames()` returns before `update_party` when
  `_party_rows_known and rows == _party_rows`. Godot 4 compares arrays and
  dictionaries by value: a scratch check printed
  `{"a":1,"b":[1.0],"c":true} == {"a":1,"b":[1.0],"c":true}` -> `true`.
- A changed list (membership, leader, health, mana, level, role, distance,
  online) is copied with `duplicate(true)` and pushed as before.

## 2. The `_party_frames` test holds are gone

- `game/tests/test_combat_hud_panel.gd`: the hold block is removed. After the
  2-row and the 5-row push the leg forces one `_refresh_party_frames()` poll
  before its checks, so the skip law is part of the test.
- `game/tests/test_hud_widgets.gd`: the hold block is removed;
  `_run_party_checks` takes the integrator and forces one poll right after the
  fake member push.

Fails-first, with the skip disabled (`if false and _party_rows_known ...`):

```
test_hud_widgets: PartyFrames did not render the member (visible=false count=0)
test_combat_hud_panel: a pushed party makes the party column visible
test_combat_hud_panel: the log docks right under the party cards (log top 108.0, party bottom 104.0)
test_combat_hud_panel: five member rows grow the column (bottom 104.0)
```

With the skip: `test_combat_hud_panel test_hud_widgets test_party_hud_live`
3 passed, 0 failed; `test_combat_hud_panel test_hud_widgets` passed 5 of 5
repeat runs. `test_party_hud_live` still passes its 2 Hz legs (health 40/100,
Offline state) because those rows differ from the cached list.

## 3. Art lane: 21 record icons

### 3.1 Audit

Before the change: all 180 icon PNGs under `game/icons/`, `game/ui/icons/`
and `game/ui/textures/icons/` were painted (0 flat, 0 at 32 px), and no
`res://` asset path in `game/data`, `game/ui` or `game/scenes` was missing.
The gaps were data records with an empty or absent `icon_path`:

| folder | records | empty before | after |
| --- | --- | --- | --- |
| `game/data/classes` | 21 | 11 (painted icon already shipped under `res://ui/icons/classes/`) | 0 |
| `game/data/accessories` | 51 | 8 (`acc_tablet_*`) | 0 |
| `game/data/mounts` | 11 | 8 | 0 |
| `game/data/quests` | 40 | 4 (3 empty, 1 no field) | 0 |
| `game/data/gateways` | 11 | 1 (`dungeon_sunken_vault_entrance`) | 0 |

Still open after this round: 31 enemy `icon_path`s, 85 status-effect
`icon_path`s, 259 skill records (none sets `icon_path`; the action bar falls
back to the skill-type icon), 3 signs, 2 titles, 11 furnishings with no
`model_path`/`thumbnail_path`, and 10 NPC records that borrow a player body.

### 3.2 Icons painted (21 of 21)

Rendered with the built-in image tool on the 3x2 style sheet with the fixed
prompt, imported (`--import`), white-ground cut (`--cut`) and viewed on
contact sheets:

- items (64 px): `tablet_clay`, `tablet_ember`, `tablet_mycel`,
  `tablet_rime`, `tablet_storm`, `tablet_tide`, `tablet_void`,
  `tablet_wayfarer`
- quests (64 px): `cross_the_cistern`, `intro_core_npcs`,
  `listen_to_the_deep`, `watch_the_sky`
- mounts (96 px): `moonwing_moth`, `pearl_ray`, `reef_glider`,
  `skyreef_soarer`, `storm_lancer`, `trench_wyrm`, `vesper_whale`,
  `gm_skywarden`
- portals (96 px): `sunken_vault`

The image tool answered "very busy" / "limit reached" three times; retries
after the window refilled finished the set. Every shipped PNG has 947-3665
opaque colours (flat threshold is 100).

### 3.3 Data and tool

- 32 `.tres` files changed: 21 new `icon_path` values plus the 11 class
  `icon_path` links to the existing painted icons.
- `scripts/icon_art.py`: `SPECS` grew from 67 to 88 ids; docstrings and
  comments updated.
- `src/data/godot_data.json` synced with `npx -y tsx scripts/sync_godot_data.ts`
  (58 categories; accessories 51, mounts 11, quests 40, gateways 11,
  classes 39 including base archetypes).
- Archive `game/data/art/src/icons/`: 21 new 512 px WebP + manifest rows
  (88 entries in `manifest.json`).

### 3.4 Checks

- `~/.venvs/art/bin/python scripts/icon_art.py --check` ->
  `icon pack: 88 listed, 0 still flat, 0 bad`, exit 0
- `python3 scripts/gen_icons.py --check` ->
  `gen_icons: 210 referenced, 0 mints, 210 kept, residue 0`, exit 0
- `python3 scripts/gen_hud_icons.py --check` -> match, exit 0
- `godot --headless --path game --import` -> exit 0
- `sh scripts/godot_test_runner.sh test_icon_paths test_data_naming_lint -j 1`
  -> 2 passed, 0 failed
- `npx -y tsx scripts/sync_godot_data.ts --check` -> web mirror is current
- `python3 scripts/task_ids.py check` -> ok

## 4. Workspace cleanup

Removed: `game/.godot` (35 MB import cache; rebuilt by `godot --import`),
`artifacts/art_work/` (raw renders and review sheets, untracked scratch),
`~/.npm` (24 MB npx cache), `~/.cache/godot` (3.2 MB), `~/.cache/pip`
(7.4 MB), `/tmp` test logs and tsx scratch.

- Workspace: 146 MB -> 107 MB (`game` 82 MB, `artifacts` 12 MB with all 80
  tracked files intact, `labs` 7.2 MB).
- Chat home: 338 MB -> 311 MB. The remaining 273 MB under `~/.local` is the
  pinned Godot 4.7.2 binary and export templates (kept); `~/.venvs/art` is
  37 MB (Pillow for the icon workflow).
- Ignored files left: `*.uid` and `*.import` (7.6 MB, regenerated on import).
