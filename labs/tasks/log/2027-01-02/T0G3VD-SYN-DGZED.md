# T0G3VD-SYN-DGZED -- the probe's map law was a second copy of the painter

`probe_playtest_r12` leg A11 ("canvas is north-up, not mirrored") was RED on the
cairn tip: **6/14** discriminating samples matched. The map was not mirrored.
The probe was grading a law the painter had stopped painting.

## The defect

`WorldChart.build` paints the chart with `TerrainGen.land_map_color(d, seed,
sea)` -- the climate biome base plus shaped snow cover, with `map_color`'s depth
bands under the shoreline. That is the change that stopped the Haven plain
reading as one flat mountain-grey disk.

The probe's `_canvas_expected` re-implemented the painter as
`map._canvas_color(Gen.terrain_height(d), sea)`, i.e. the absolute-height
`TerrainGen.map_color`. So the leg compared the shipped PNG against a palette
the map no longer uses, and `world_map._canvas_color` existed only to serve
that probe: a dead seam whose one reader was the stale copy.

## The fix (three small things, one PR)

1. `probe_playtest_r12._canvas_expected` reads `Gen.land_map_color(d, seed, sea)`
   -- the painter's own law. Measured: **6/14 -> 10/10**.
2. `world_map._canvas_color` is DELETED (no product caller; the chart, globe
   detail pass and minimap all resolve through `TerrainGen` directly).
3. `test_world_map_chart` (the shipped PNG graded pixel-by-pixel against
   `land_map_color`, 7 s) is filed in **`[smoke]`**. Every map test lived in a
   FULL-tier set (`[world]`, `[ui]`), so a PR touching `game/ui/components/
   world_map.gd` selected `ui`, the tier map dropped it, and no PR ever ran a
   map law -- which is how this red survived.

## Receipts

- `probe_playtest_r12`: FAIL (6/14) -> PASS (10/10), 6 s.
- Negative control: mirroring the law's direction (`d.y = -d.y`) gives
  **0/10** and the probe fails -- the leg still grades orientation, it is not
  a tautology.
- The four map tests: `probe_playtest_r12`, `test_world_map_globe_controls`,
  `probe_world_map_gen`, `test_quest_chart_pass12` -- 4 passed, 21 s.
- `[smoke]`: **29 passed, 0 failed, 157 s** (28 before; `test_world_map_chart`
  is the +1, 7 s).
- `--lint-sets`: OK (896 names declared, 945 runnable, 49 pinned).
- `gen_fleet_packs.mjs` regenerated (the unfiled-fleet pack follows the sets).

## Board hygiene found on the way

Three rows read `in progress` while their PRs were merged: T178-SYN-PK885
(#580), T0G2W6-SYN-C3KPJ (#579), T0G2W6-SYN-N631A (#578). Each law was checked
in the tree (`testtiers.conf` + its one reader `test_tier.sh`; the docs gate's
"no committed merge-conflict markers" step; the three-state verdict in
`security_service.gd`) before closing them -- a row is closed on evidence, not
on a commit subject.

## Honest limits

- A11 now keeps **10** discriminating pairs, not 14: the land palette makes
  more +lat/-lat pairs the same colour (both snow, both the same biome), so
  fewer samples can tell the orientation apart. Ten is still 10 independent
  chances to catch a mirror, and the negative control shows they do.
- The probe reads the SHIPPED chart PNG (`data/maps/`), not a fresh bake, so a
  chart baked from an older palette fails this leg too. That is deliberate: the
  file is what a player sees.
- `[smoke]` now costs 7 s more per PR (157 s local, 2 jobs). That is the price
  of a map law that runs at all.
