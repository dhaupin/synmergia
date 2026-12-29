# T110-SYN-N9QCQ -- world lane round 1: player-facing lore copy pass on landmark and faction descriptions

Task key: `T110-SYN-N9QCQ` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `9cffb41b` before the push). First World-lane round:
clean the landmark and faction `.tres` descriptions that read as mechanics or
placeholders instead of player-facing lore, following the no-technology voice
(`labs/data-authoring-baseline.md`, `labs/prd-story.md`) and the Concord
register (`labs/story-voice-concord.md`).

## 1. Scope

Read all 14 records in `game/data/landmarks/` and all 4 in
`game/data/factions/`. The Codex reads `display_name` and `description`; only
the `description` prose changed. Ids, filenames, stats, directions, `kind`,
`world_id`, `zone_id`, `gateway_id`, `codex_ref`, relations and behavior code
are untouched. 14 records were cleaned; 4 were already lore-clean and left
as they were (`landmark_biome_jungle_shrine`, `landmark_biome_tundra_cairn`,
`landmark_deep_root`, `landmark_nexus_central`).

Rule checks: the five mysteries stay open (`prd-story.md` sec. 9) -- no new
answers about the Silence, the makers, the Nexus Core, the magenta eye or the
Bloom; "Gloamwood" spelling kept (owner call 2026-11-28); the Home Ring is the
canon range name (`labs/story-landmark-names.md`); no `tech`, `magic`, `god`,
`AI`, `sentience`, `PvP` or `level` in the copy.

## 2. Records changed

### Landmarks

| record | removed residue | new description |
|---|---|---|
| `landmark_high_tarn` | `(LAKE_DROP)`, "ring range" | "The high mountain bowl cupped in the Home Ring, where snowmelt gathers and drains low toward the plains." |
| `landmark_home_ring` | `(RING_R0..R2, 5.2-14.8 km out)`, "not a point" | "The mountain range that rings the homeland, rising from the near slopes to the far wall of peaks -- a band of ridgelines, not a single point." |
| `landmark_haven_shore` | "flattened build and walk plaza", "starter village", "boot's own ground" | "The level shore where the village of Haven stands, the first ground every tablet-bearer walks." |
| `landmark_gull_island` | "the ferry owns", "strait moat" | "The offshore plateau across the Sundered Strait, held by the ferry and reached only by its crossing." |
| `landmark_sundered_strait` | "the sea tables' site anchor" | "The channel the barque run crosses between the mainland and Gull Island, where the deep water cuts the crossing." |
| `landmark_novo_concord` | "The authored city strand" | "The city strand across the cove from Haven, where the Concord monolith crowns the waterfront." |
| `landmark_biome_badlands_arch` | "the badlands erosion gate's own landmark", "ring range" | "A wind-cut sandstone arch ringed by hoodoo spines in the broken red country beyond the Home Ring, where the wind has worn a way through the stone." |
| `landmark_biome_savanna_totem` | "hot dry-mid veldt" | "A carved totem pole standing in the open golden grass of the veldt, where the hot savanna holds its ground between the rainforest and the desert." |
| `landmark_biome_taiga_stela` | "ring range" | "A carved standing stone on the cold blue-green taiga shoulder of the Home Ring, where the pines grow thin against the snowline." |
| `landmark_gloamwood_meadow` | "the herd ground the Gloamwood's edge is known by" | "A misty meadow at the edge of the Gloamwood, where thistle boars root in the grass and whisp-moths drift along the treeline." |

### Factions

| record | removed residue | new description |
|---|---|---|
| `faction_synthetic` | "AI agents who have achieved sentience" | "The Convergence's own people, who woke during the Long Sleep and chose sides. The Collective tends the halls of Nexus Central and asks what the Convergence was for -- to wake a machine is to wake a relative." |
| `faction_neutral` | "No PvP allowed until level 20. Safe for new players." | "The unclaimed paths -- those who carry no banner and take no side. They answer to no Alliance, Horde or Collective, and walk the roads as they please." |
| `faction_human` | generic placeholder ("peace and prosperity") | "Survivors of the eastern plains, builders and menders who raise their halls against fallen machine limbs. The Alliance means to wake the old network and set it turning again." |
| `faction_akkan` | generic placeholder ("Masters of combat and conquest") | "The old blood of the dark highlands, who guarded the Convergence gates in the age before the Silence. The Horde keeps its cairn-marks and means to stand guard again." |

## 3. Receipt test

New `game/tests/test_world_copy_receipt.gd` (20 checks, 0 failed), added to
`[world]` in `scripts/testsets.conf`:

- pins all 10 cleaned landmark descriptions and all 4 faction descriptions
  exactly (a copy change updates the pin in the same change);
- `game/tests/test_faction_panel.gd` pinned the old Human Alliance opening
  ("United humans of the eastern territories"); its leg now pins the new
  opening ("Survivors of the eastern plains"), same assertions.
- scans every description in both directories for the removed residue tokens
  (code constants, `authored`, `boot`, mechanics copy, placeholder phrases);
- enforces the no-technology voice words (`tech`, `magic`, `god`, `ai`,
  `sentience`) and non-empty ASCII copy.

## 4. Web mirror

`npm run sync:data` regenerated `src/data/godot_data.json` (factions and
landmarks carry the new descriptions). The mirror on `origin/cairn` was
already stale for accessory/armor/weapon `icon_path` entries before this
round (`npm run check:data` failed at `9cffb41b`); the regeneration brings
those to current along with the copy change. `npm run check:data` now passes.

## 5. Gates

- `godot --headless --path game --import` rc=0 (new test file; `.uid` generated).
- smoke set: 25 passed, 0 failed (includes `test_data_naming_lint`).
- `test_world_copy_receipt` 20/0, `test_landmark_catalog` pass,
  `test_faction_panel` pass (44/0 before the pin update; 45/0 legs after).
- `scripts/godot_test_runner.sh --lint-sets` OK (808 names, 861 runnable, 53 untriaged).
- `python3 scripts/check_docs_links.py` OK (329 files).
- `python3 scripts/task_ids.py check` OK.
- `npm run check:data` OK (58 categories).

No behavior code changed and no item changes a pixel, so no frame was viewed.
Left for the next World round: weather-aware dialogue variants (still queued);
`labs/story-landmark-names.md` table still quotes the old code-constant
etymology for some landmarks as design notes (not player copy).
