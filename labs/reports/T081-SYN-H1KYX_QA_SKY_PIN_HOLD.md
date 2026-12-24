# T081-SYN-H1KYX: PR #358 CI watch, the two red fixes, and a held QA sky pin

Task key: T081-SYN-H1KYX. Branch `freebuff/c3e5782064b794bec2c2f60a` (PR #358 on
`cairn`), on top of `248c70f8`.

## 1. PR #358 CI for `248c70f8`

`gh` is not installed here, so the status comes from the public GitHub REST API
(`/repos/dhaupin/synmergia/check-runs`, `/actions/runs`, and the check-run
annotations; the job logs answer 403 without auth).

| check | result |
| --- | --- |
| plan | success |
| links (Docs Link Gate) | success |
| check (Task Keys, x2) | success |
| Validate & Export Web PCK | success |
| Cloudflare Pages | success |
| godot (g1), Godot Tests | failure: 785 passed, 2 failed |

The annotations of check-run 159010615145 (run 51456394325, job
`godot (g1)`) name the two red tests: `probe_terrain_planet` and
`test_combat_hud_panel`.

### 1.1 The first push ran into the 45-minute job timeout

Commit `53995c09` (the fixes below) ran as run 51466884774: six of seven checks
turned green (`plan`, `links`, both Task Keys `check`s, `Validate & Export Web
PCK`, `Cloudflare Pages`), and `godot (g1)` was cancelled. Its annotations say
`The job has exceeded the maximum execution time of 45m0s`; the `Run the group`
step ran 44m38s and got no verdict.

The group is the whole suite in one job (787 tests): the PR diff against
`origin/staging` touches `scripts/testsets.conf`, so `test_select.sh` answers
`all`, and the plan step still hard-coded one group for every PR ("smoke + one
area is a couple of minutes"). The `248c70f8` run finished that one group in
44m16s, just under the limit; the next run was 20 s slower and was cut off.

## 2. `probe_terrain_planet`: fan triangles with no real area

Reproduced locally: `FAIL mesh: clipmap winding is front-facing (28035 front /
4 back)`. Four micron-thin sliver triangles came out of `_fan_polys` at the cap
fan: the cross product was ~1e-10, so `IcosahedralFaces.has_area` (a relative
test) accepted the triangle while `front_facing` (an absolute 1e-18 cutoff)
rejected it. The mesh is correct; the fan just must not emit triangles with no
area.

Fix (`game/scenes/worlds/globe_clipmap.gd`, `_fan_polys`): skip a fan triangle
when `n.length_squared() < 1e-18 or not IcosahedralFaces.has_area(va, vb, vc)`.
After the fix the probe prints `28035 front / 0 back` and passes;
`test_clipmap_near_cover` still passes.

## 3. `test_combat_hud_panel`: the 2 Hz party poll cleared the injected rows

Intermittent. One local run failed with

```
FAIL  the opened chip rows sit inside the docked log (log [P: (10.0, 412.0), S: (340.0, 172.0)], bar [P: (18.0, 168.0), S: (324.0, 92.0)], header [P: (18.0, 116.0), S: (324.0, 44.0)])
```

and the next six runs passed. The numbers are the tell: the log rect is the
docked strip under the five-member column (10, 412) 340x172, while the header
(18, 116) and the chip bar (18, 168) sit where the full-height log at its
authored slot (10, 108) 340x340 puts them.

Cause: the HUD in this leg is live, and `HudIntegrator._process` polls
`PartyService` every 0.5 s (`PARTY_REFRESH_SEC`) and pushes its own rows into
`PartyFrames.update_party` -- empty here, because this test injects its rows
directly. When a poll tick lands between a push and its check,
`update_party([])` hides the column, the HUD's `visibility_changed` re-solves
the layout without a party and the log returns to its authored slot (with the
full-height layout, chips visible). The test then compares its stale docked
`dr` with the full-height chip bar and fails.

Fails-first: forcing `HudIntegrator._refresh_party_frames()` right after the
Filter chip press in the unmodified test produced the same failure with the
same numbers.

Fix (`game/tests/test_combat_hud_panel.gd`): the party leg holds the
integrator's party poll while it owns the column (`_party_frames = null`, with
the column restored at the end of the leg), so the rows stay the ones the leg
pushed. With the hold, a forced `_refresh_party_frames()` after each push
leaves the column up; the test passes with `134 passed, 0 failed`, and 8 of 8
repeated runs pass.

## 4. QA sky pin holds the phase

The T080 report said the QA pin was only a start phase and the phase drifted
~0.00014/s after boot. That note was wrong: `apply_sky_phase_pin()` already
sets a fixed `_clock_override`, and the booted pack printed `sky phase pinned
to 0.13 (QA)` (native and exported-pack headless boots both read phase
0.130000 twice, 2.5 s apart). The hold was implicit, though: it lasted only
while that one override value stood.

Now the pin owns the phase:

- `SignService._sky_pin_phase` stores the pinned fraction of a SKY day
  (-1 = live).
- `apply_sky_phase_pin()` sets `_sky_pin_phase = fposmod(pin, 1.0)` and the
  boot override, so the calendar still starts at the pinned sky day.
- `sky_epoch_days()` returns `floor(_now_unix() / SKY_DAY_SECONDS) +
  _sky_pin_phase` while pinned. A later clock move (admin time travel, a
  test override) or a cleared override changes the day but not the phase, so
  a pinned 0.13 frame cannot drift to a higher sun.
- Unpinned builds (`world/sky_phase = -1.0`) take the old path unchanged.
- `game/project.godot` comment states that a set pin holds the phase for the
  whole run; the T080 report carries a correction note.

### 1.2 Run for `8c8fbd8c`: the four shards, and `test_hud_widgets`

Run 51474795332 (commit `8c8fbd8c`, the 4-group plan) gave `godot (g1)`,
`godot (g2)` and `godot (g3)` success in 9-11 min each; `godot (g4)` was red
with one failure: `test_hud_widgets` (`group g4 red: 195 passed, 1 failed`).

Same cause as section 3: the live HUD's `HudIntegrator` 2 Hz party poll clears
the fake member this test pushes straight into `PartyFrames.update_party`. The
check waits one frame, so a tick in that frame hides the column:
`PartyFrames did not render the member (visible=false count=0)`. Forcing
`HudIntegrator._refresh_party_frames()` after the push reproduced the same
failure; the test now holds the poll while `_run_party_checks` runs and hands
it back after. With the hold, the forced poll passes (`Passed: 10 Failed: 0`),
and 10 of 10 repeated runs pass.

## 5. Full selection fans out to 4 groups

`.github/workflows/godot-ci.yml`, plan step: when the chosen sets contain `all`
(the whole 782-name suite), `groups_n` is 4 instead of 1. Small selections
(smoke + one area) still run in one group. The matrix comes from the existing
`godot_test_runner.sh --groups 4`; run locally on the sets this PR selects it
prints four groups of 197 / 197 / 197 / 196 tests. `timeout-minutes: 45` stays:
each group should need about a quarter of the old time. No Godot test pins the
workflow, and the YAML change only touches the plan step's shell.

- Final batch: `test_combat_hud_panel test_sign_service probe_terrain_planet
  test_clipmap_near_cover` (4 passed, 0 failed; `test_combat_hud_panel` 134
  passed, `probe_terrain_planet` prints `28035 front / 0 back`).
- `test_combat_hud_panel` repeated 8 times: 8 passed, 0 failed.
- `test_sign_service` (1 passed): new leg `_test_sky_pin_holds` pins 0.13,
  moves the clock +0.05 sky day (the unpinned sun would be `0.180000`), then
  clears the override; the phase stays 0.13 each time. Unpin returns the live
  epoch (negative control).
- Fails-first for the pin: with the `sky_epoch_days()` hold removed the leg
  fails with `pinned phase drifted after the clock moved (0.180000)`; restored,
  it passes.
- `test_marker_night_floor test_village_look test_sky_look_aaa`: 3 passed,
  0 failed.
- `test_hud_widgets`: 11-line hold added; forced-poll fails-first reproduced;
  with the hold `Passed: 10 Failed: 0`; 10 of 10 repeated runs pass.
