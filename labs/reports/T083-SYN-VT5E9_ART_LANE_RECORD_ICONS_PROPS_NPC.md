# T083-SYN-VT5E9: 374 record icons in 4x4 sheets, 11 furnishing props, 18 NPC bodies

Task key: T083-SYN-VT5E9. Branch `freebuff/c3e5782064b794bec2c2f60a`, on top
of `15bf7cfd` (T082, PR #360 on `cairn`).

## 1. Record icons: 374 new icons, SPECS 88 -> 463

| Family | Icons cut | Records wired |
| --- | --- | --- |
| `enemies/` | 31 new (plus `slime` from T082) | 31 enemy records; all 32 now have `icon_path` |
| `buffs/` | 48 (45 `buff_*` + 3 `stealth_*`) | 48 status-effect records |
| `status/` | 36 new (35 `debuff_*` + `knockback_common`) | 36 records; `debuff_stun` reuses the already-painted `game/icons/status/stun.png` (`status/stun` joined `SPECS`) |
| `skills/` | 259 | all 259 skill records (161 had no `icon_path` field, 98 had `""`) |

`SPECS` grew from 88 to 463 ids; `manifest.json` from 88 to 462 entries
(`status/stun` pre-dates the manifest and already had a painted PNG). Every
new icon is a `res://icons/<family>/<slug>.png` file, wired into its `.tres`
record (status-effect records got the line appended; skill records replaced
`icon_path = ""` or got the line after `description`).

### 1.1 Sheet workflow (24 renders)

- New `scripts/icon_art.py --import-sheet SHEET --ids ID... [--url URL]
  [--cols 4]`: finds occupied column/row bands on the pure-white sheet, takes
  filled cells row-major, archives one 512 px WebP per cell, records `sheet`,
  `sheet_cell`, `sheet_grid` in the manifest. When a tight sheet returns
  fewer row bands than `ceil(ids/cols)`, the tallest band splits at the
  quietest row near its middle; the crop trims 2 px on every band edge.
- New `--review-only ID...`: labelled contact sheet of just those ids (4
  columns up to 16 tiles).
- 23 sheets of 16 icons + sheet 24 of 6 icons (3 columns, 2 rows,
  `--cols 3`) = 374 icons from 24 image calls instead of 374.
- Every kept sheet was viewed on its labelled review sheet before data
  wiring and matched its ids. One early render (sheet 9, frost theme) was
  produced from a prompt recalled from memory instead of the plan file; it
  matched none of its ids, was removed un-cut (`sheet_09_rejected_frost.png`
  under untracked scratch) and the 16 ids were rendered again from the plan
  text. A second mismatch (the singularity sheet imported under the wrong
  ids) was moved to its correct 16 ids and the frost-named files deleted.
- The image tool answered "very busy" 8 times; retries about 10 minutes
  later completed all 24 sheets.

### 1.2 Data wiring

- 397 tracked files modified: the `.tres` records, `manifest.json`,
  `icon_art.py`, `item.gd`, `test_model_lod.gd`, docs and `godot_data.json`.
  New untracked files: 374 shipped PNGs, 374 WebP archive copies, 11 sculta
  sources, 11 GLBs and 11 model records.
- Wired records: 31 enemies, 85 status effects (48 buffs + 36 new status
  files + `debuff_stun` on `stun.png`), 259 skills.
- `src/data/godot_data.json` re-synced (`npx -y tsx scripts/sync_godot_data.ts`,
  exit 0).

### 1.3 Gates

- `scripts/icon_art.py --check` -> `icon pack: 463 listed, 0 still flat, 0 bad`,
  exit 0.
- `python3 scripts/gen_icons.py --check` -> `gen_icons: 584 referenced, 0
  mints, 584 kept, residue 0`, exit 0.
- `godot --headless --path game --import` -> exit 0.
- `scripts/godot_test_runner.sh test_icon_paths test_data_naming_lint
  test_model_lod -j 1` -> 3 passed, 0 failed.
- `test_status_effect_tres test_data_family_parity probe_data_boot
  test_item_catalog` -> 4 passed, 0 failed.
- `test_house_catalog test_item_catalog probe_placeable_stations
  test_npc_anim_roots` -> 4 passed, 0 failed.

## 2. Eleven furnishing props with model + thumbnail data

Built with sculta (`npx -y sculta-3d eval --scene --critique --json`), one
source per prop at `game/data/art/src/<id>/<id>.sculta` (tracked), exported
to `game/data/models/props/<id>.glb` and registered through
`scripts/model_import.sh` as `kind = PROP` records (pivot at base centre):

`furn_anvil_iron`, `furn_plank_bed`, `furn_bookshelf`, `furn_cauldron_brew`,
`furn_wooden_chair`, `furn_coat_rack`, `furn_fireplace_stone`,
`furn_forge_coal`, `furn_lantern_post`, `furn_potted_megaseed`,
`furn_workbench_oak`.

- Model registry: 73 -> 84 entries (`game/tests/test_model_lod.gd` pin
  updated to 84).
- `game/core/schemas/item.gd`: `Item` gained `thumbnail_path` (exported,
  `to_dict`, `from_dict`).
- The 11 records in `game/data/furnishings/` now set
  `model_path = "res://data/models/props/<id>.glb"` and
  `thumbnail_path = "res://icons/furnishings/<slug>.png"`.
- `game/data/models/README.md`: registry rows for the 11 props and a note in
  the sculta section.

## 3. "Ten NPCs borrow a player body" was stale

No NPC or enemy record carries a `player_*` `model_id`. All 20 NPC records
wear a generated NPC body over 18 GLBs: the nine original bodies, five
capital bodies (`scripts/gen_capital_npc_models.py`) and four trade bodies
(`scripts/gen_trade_npc_models.py`). Three bodies are shared on purpose:
`npc_blacksmith_village` (village and capital smithy), `npc_herbalist_village`
(village and capital herbalist) and `npc_academy_trainer` (village and capital
skill academy); the other 16 records wear their own body.

`game/data/models/README.md` section retitled "Eighteen bespoke NPC bodies,
twenty records over them" with the full table; `labs/mvp-status.md` bullet
updated from "the rest of the cast still reuses player bodies" to CLOSED. No
data change was needed.

## 4. Docs

- `labs/art-tooling.md`: tactic 7 (4x4 sheets, plan file, busy windows) and
  the furnishing-prop wave.
- `labs/prompts/icon_art_workflow.md`: T083 inventory, `--import-sheet` /
  `--review-only`, a "4x4 sheets" section and the T083 status + gate lines.
- `game/data/models/README.md`, `labs/mvp-status.md` as above.
