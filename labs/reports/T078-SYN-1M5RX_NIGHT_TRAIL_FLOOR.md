# T078-SYN-1M5RX: night trail floor and live ride notes (PR #344 on cairn)

Task key: T078-SYN-1M5RX. Branch: `feat/T050-SYN-SX9SP-terrain-detail-batch`
(PR #344, base `cairn`). Base commit: merge `a50beac9` (cairn `46f0569b` merged
into the branch). One round key: T078-SYN-1M5RX.

## 1. PR merge + key renumbering

- Merged current `cairn` (`46f0569b`) into the branch; PR #344 became
  mergeable. Resolved the `labs/TASKS.md` tail conflict by keeping cairn's KV
  save-side / WAL sections before our blocks.
- cairn now owns T069 / T072 / T073, so our colliding keys were renamed (text
  refs and the three report filenames):
  T069-SYN-WWVAN -> T075-SYN-YYZGJ, T072-SYN-MNDW9 -> T076-SYN-99AS7,
  T073-SYN-CPQYS -> T077-SYN-R7BHC.
- `python3 scripts/task_ids.py check`: task keys ok. Docs links: ok.

## 2. Live ride (boot pack 69e60f21, before the fix)

Route: MainMenu -> Login (offline) -> Lobby -> GlobeWorld. Frames in
`game/captures/agent/` (gitignored):

- Spawn pan (night, heading N/E/S/W): `web_t078_spawn_y090.png`,
  `web_t078_spawn_y180.png`, `web_t078_spawn_y270.png` - stars, guards, huts,
  lit window, rune monoliths, glowing gate; the worn-trail ribbon around the
  hero and the trail to the monolith are **pitch black** blobs that read as
  holes in the meadow.
- Moon Gate seat (`go_to {-1.0, 10.4, 3.9}`): `web_t078_spawn_gate_a.png`.
- Coast (`go_to {-57.4, 1153.7, 150.8}`): `web_t078_coast_a/b/c.png` - wet
  dark shore with a foam line, beach with reeds / white-tipped plants / rock /
  hills, inland grass with red and white flowers, pier + hut + hills.
- Hill-trail mid (`go_to {44.4, 9.0, 709.2}`, zone Gull Island):
  `web_t078_vista_a/b.png` - a huge black ribbon winding up the hillside.

Pixel probes (tools/sampler, sRGB): trail (0,0,0)-(6,16,16) against grass
(29,62,60)-(65,110,100). The ribbon is the `u_trail_tint` worn-trail block in
`game/data/shaders/terrain_splat.gdshader`.

## 3. Fix: night earth floor + narrower ribbons

- Ribbon width (`game/scenes/worlds/terrain_gen.gd`):
  `WORN_TRAIL_GATE_HALF_M` 1.35 -> 0.95, `WORN_TRAIL_HILL_HALF_M` 1.9 ->
  1.30 m. The night blob was 5-7 m wide at the hub and read as a puddle.
- Shader (`terrain_splat.gdshader`): new uniform
  `u_trail_fill = vec3(0.250, 0.180, 0.100)` (full-night linear earth) and in
  the trail block:
  `EMISSION = u_trail_fill * trail_cover * (0.62 + 0.38 * grit) * mix(0.88, 1.04, near_core);`
- Night-only gate: `globe_clipmap.gd` owns `TRAIL_FILL_NIGHT` and
  `set_trail_fill(k)` (writes `TRAIL_FILL_NIGHT * clampf(k, 0, 1)`; binds 0 in
  `_bind_worn_trails`). `globe_world.gd` pushes it every frame in `_process`
  through `_push_trail_fill(phase)`:
  `smoothstep(TRAIL_FILL_NIGHT_LO = 0.88, TRAIL_FILL_NIGHT_HI = 0.97, SkyLaw.night_factor(phase))`.
  Fill is 0 through the day and 1 at deep night, so the sunlit earth is
  untouched.
- Tuning evidence (live web, software WebGL, frames pumped by `see`):
  - fill 0.030 (first cut, pack 343c2c93): still (0,0,0)-(2,6,6) at night - no
    visible lift on the live build.
  - probe fill 0.250 (pack 9396a9c2, pinned night 0.56):
    `web_t078_probe_fill_spawn.png` - trail (44,30,15) against grass
    (48,87,79): readable warm brown.
  - broad lamp ramp (0.15..0.75) in a low-sun live frame (pack 75d6271d):
    `web_t078_final_live_a.png` - trail washed to pale sand (205,200,188)
    against grass (234,247,228). Tight ramp (0.88..0.97) replaced it.
- Test pins (`game/tests/test_terrain_splat_skin.gd`): `u_trail_fill` value +
  EMISSION line, `TRAIL_FILL_NIGHT`, `set_trail_fill`, `_push_trail_fill` and
  the tight ramp.

## 4. Verification frames with the fix

- Pinned deep night (sky phase 0.56, pack b8aa2f8e):
  `web_t078_night_gated_spawn.png` - trail from hero to monolith reads as a
  warm-brown packed-earth path: core (47,30,12)-(48,31,12), foot blob
  (47,30,13), grass (30,62,60); tufts and flowers stay visible.
- Pinned noon (sky phase 0.25, pack 30994b1a):
  `web_t078_noon_pinned_a.png` - trail in the monolith shadow (23,24,31)-
  (26,29,35), foreground blob (35,38,37), grass (232,246,223): fill off, no
  pale patch.
- Final unpinned pack `775a01c45855949293a7ff2a40fb4ebf91c2a3ddf93b7084fc15f14e0b6978fb`,
  live clock at 15:00 UTC (dusk turning to night, pack pinned -1.0):
  `web_t078_final_day_a.png` (file name kept from the capture script) - starry
  sky, trail core (53,34,13)-(57,37,14), grass (28,61,60): readable brown on
  the live build.

## 5. Other live observations (not changed)

- Zone splash banner (cairn art lane, `ui/components/splash_banner.gd`): the
  "Haven" card shows on world entry and the "Gull Island" card on the hill
  teleport; the art and text render fine. In the cloud browser the game loop
  only advances frames on capture calls (software WebGL), so the
  0.35 + 3.4 + 0.6 s card needed ~260 pumped frames and blocked spawn views
  for minutes; it cleared once frames advanced. No code bug pinned; real-time
  card duration was not measured in a GPU browser.
- Pack size grew from 12.38 MB (T074) to 35.53 MB after the cairn merge: 92
  new UI `ctex` art files (about 23 MB, `compress/mode=0`). Follow-up, not
  changed here.
- `web/game.pck` is a local untracked build; `web/game.pck.hash` is updated.

## 6. Checks

- `test_terrain_splat_skin.gd`: 131 checks, ALL GREEN.
- `test_worn_trails.gd`: 28 passed, ALL GREEN.
- `test_globe_concord_loop.gd`: 23 checks, 0 failed.
- `python3 scripts/task_ids.py check`: ok.

## 7. Not viewed / limits

- No full-day live frame with the final pack (the live clock was at dusk/night
  when the final pack loaded); noon evidence is the pinned 0.25 frame.
- Hill-trail vista with the final night gate was not re-captured (pre-fix
  night `web_t078_vista_a/b.png` and the dawn frame
  `web_t078_fix_vista_n1.png` exist).
- Coast, moon and underworld seats were not re-visited this round.
- The `Haven` / `Gull Island` cards were not timed in a real GPU browser.

Report: [`labs/reports/T078-SYN-1M5RX_NIGHT_TRAIL_FLOOR.md`](./T078-SYN-1M5RX_NIGHT_TRAIL_FLOOR.md).
