# T079-SYN-97J92: web stream restore, export-record guard, worn-trail tint, low-sun far-hill teal (PR #358 on cairn)

Task key: T079-SYN-97J92. Branch: `freebuff/c3e5782064b794bec2c2f60a`
(PR #358, base `cairn`). Commit `c0448a21`.

## 1. Web stream URLs + export filter (PR #346 regression)

`game/core/utils/web_stream_url.gd` (new) plus the R2 stream URLs in
`model_stream.gd`, `audio_stream.gd`, `model_stream_service.gd`,
`audio_service.gd` and the `export_presets.cfg` model filter were lost in PR
#346. Restored. `*_stream` tests extended.

## 2. Export test that catches dropped model records

`test_export_texture_quality.gd` now walks the real
`data/models/{players,enemies,npcs}/**` tree (56 `.tres`, 56 `.glb`): every
model record must name a file that exists, and the Web/native export presets
must keep the model folder in the filter. Negative controls (a dropped record
must fail the guard) are part of the test.

## 3. Worn trail tint

`u_trail_tint` is now linear `(0.180, 0.095, 0.048)` (warm mid-brown); the
near-black umber read as a black ribbon in a live morning frame.

## 4. Dark teal polygons on the far hillside at low sun

**Mechanism proven.** `terrain_splat.gdshader` built the lighting normal from
the distance-lifted normal `face_lit` (`u_far_relief` 2.8x). A headless clipmap
probe at the hill seat (LOW tier, 4 km radius) measured falsely unlit
(lifted N.L <= 0 while the true normal N.L > 0) triangle area:

| phase | sun elev | lift 1.0 (true) | lift 2.8 |
| --- | --- | --- | --- |
| 0.13 | 71 deg | 0.00 km2 | 0.00 km2 |
| 0.30 | 10 deg | 0.00 km2 | **3.58 km2** of 31.0 km2 |
| 0.33 | -0.8 deg | 0.00 km2 | 0.08 km2 |

Those facets get no sun at all and drop to sky-ambient only at hard triangle
edges: flat teal polygons that follow the light.

**Fix.** `wn = normalize(mix(wup, face_w, u_facet_normal))` (true smooth slope
normal for lighting). `face_lit` stays on the albedo `hill_form` term only, so
ridge form still reads. Gate added in `test_terrain_splat_skin.gd` (the lifted
normal must never be the lighting normal).

**Not explained.** The pinned-sun frame (phase 0.13, 71 deg sun) also showed
teal wedges, where the probe measures 0.00 km2 of falsely unlit area. That
case is NOT reproduced or fixed by this change; it is still open.

## 5. Checks run

- `godot --headless --path game --import`: exit 0, no script/parse errors.
- `scripts/godot_test_runner.sh test_export_texture_quality test_model_stream
  test_audio_stream test_terrain_splat_skin test_worn_trails
  test_clipmap_near_cover`: 6 passed, 0 failed.
- `web/game.pck.hash` untouched (no pack uploaded to R2). Built pack/wasm,
  `builds/`, `game/.godot`, scratch probes and logs removed; sky pin reverted
  to -1.0.

## 6. Not verified

- No live browser A/B render of the shader change (no headless renderer; the
  preview tab is too slow for another export cycle). The lighting cut is
  proven by the numeric probe only.
