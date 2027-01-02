# T0G06V-SYN-0XPWG -- art/models round 2: the six sewn gliders reach the body

Task key: `T0G06V-SYN-0XPWG`. Branch `art/glider-models` off `cairn`. PR into
`cairn`.

The catalog already had six `MountData` records of kind `GLIDER`
(`game/data/gliders/`), and every one carried `model_path = ""` -- the registry
had no `models/gliders` family at all. So a glide drew NOTHING: the body flew
with its hands empty. This round authors the family and gives the wear a door.

1. **Models.** Six sculta sources (`game/data/art/src/<id>/<id>.sculta`), each
   linted clean (`sculta lint --scene --critique`, 0 findings) before import:
   `glider_drift_kite` (ridged linen on a willow frame, teal leading seams),
   `glider_gullwing_shade` (slate panels bent up at the tips), 
   `glider_reclaimer_ribs` (salvaged alloy ribs over patched parchment),
   `glider_sewn_swallow` (indigo flax, cream stitching, forked tail),
   `glider_storm_spine` (steel sail over four ventral struts), and
   `glider_weaver_kite` (reed spars, ochre web, weft strips).
2. **Registry.** Imported through the one door (`scripts/model_import.sh <glb>
   <id> gliders`) into `game/data/models/gliders/`: six `PROP` records with
   provenance (`generator`, `source_path`, `license`), a `grip` attachment
   point and no LODs. Each glider's own record now names its model. The
   registry needed no change -- `RelationFamilies` already folds `data/gliders`
   into the `mounts` category, so `get_mount` serves both families.
3. **Door.** `game/entities/glider_visual.gd` (`GliderVisual`) resolves
   `MountData.model_path -> ModelData -> GLB` through `DataService`, and
   `GlobePlayer` wears it on the `GLIDING` state and stows it when the wing
   closes (mount visual cleared the same way). A glider with no model draws
   nothing, which is exactly the old behaviour.
4. **The socket is a law, not a guess.** The record authors
   `attachment_points.grip` (metres above the model base where the hands hold);
   `origin_lift()` places the model so the grip lands at
   `GRIP_ABOVE_FEET_M`, so the skin sits over the head by construction -- the
   saddle law pointed the other way. The worn frames set that number: 1.55 m
   buried the bar in the skull, 1.90 m left it hanging in the air, 1.70 m (the
   crown of a 1.70 m body) reads as held.
5. **Gate.** `game/tests/test_glider_visual.gd` (data set) pins the chain: all
   six records resolve to GLBs that exist on disk, each mesh's base IS the grip
   bar at y = 0, the skin rides 0.5-1.3 m above it, the span beats a body, the
   grip law reads the authored point (and a saddle point is not a grip),
   wear/clear work, and the body's default glider names a record with a real
   GLB -- a door nothing opens is a phantom.
6. **Four stale graders, one predicate.** `probe_mount_models` M5 asserted "the
   gliders author no model"; `probe_mount_seat_width` and `test_ride_seat` S5
   measured a saddle on every catalog record; and `test_model_lod` pinned the
   registry at 114 records. The saddle graders now skip the family by name
   (`MountData.is_glider()` -- a wing has no saddle to straddle), and the count
   moved to 120 with a changelog line. CI's full sweep
   is what caught the last two (g4/g7 red); the local loop had run smoke and
   the data set, not the net/mount group.
7. **Frames (the receipt).** `game/tests/probe_glider_worn.gd` stages a ground
   plane, a stand-in body and the real `GliderVisual`, then photographs the
   worn wing under Xvfb + lavapipe. Eight frames, all read with vision:
   `labs/reports/T0G06V-SYN-0XPWG-worn_<glider>_<view>.png` (front and side and
   top for the starter, front for the other five). It is a STAGED model frame,
   not a gameplay frame: it proves what the wing looks like where the body
   wears it and says nothing about glide physics.
8. **Gates.** smoke 26/0, `test_glider_visual`, `test_mount_visual`,
   `test_model_stream`, `test_equipment_vocabulary`, `test_data_naming_lint`,
   `test_parse_check`, the four data-graph walkers, `--lint-sets` (852 names,
   911 runnable, 59 pinned) and both touched probes pass.
9. **A bare `npx @creadev.org/tasks@0.5.0 check` is a SILENT NO-OP.** It exits 0
   without checking anything (npm installs the bin as a symlink, so the CLI's
   `process.argv[1]` guard skips the run), which is why "the tasks gate passes"
   was reported while CI's `check` was red on a stale lane index. The gate is
   `sh scripts/tasks_gate.sh` -- it resolves the real `cli.js` and refuses to
   report a pass unless `--version` answers `0.5.0`. Same for `fmt`/`index`: a
   status change in `labs/tasks/SYN.md` needs `node <cli.js> fmt labs/tasks`,
   because `README.md` is generated and the gate compares it to the rows.
10. **`test_touch_live` is flaky under a full-sweep group.** It failed in g6 of
   the first full run (104 passed, 1 failed) and passed alone in 36 s and in
   the next full run. Nothing in this round touches touch input; treat a lone
   g6 red on it as the boot-timing flake it is, and re-run before digging.

Not yet a door: a glider is not equippable (no slot, no acquisition), so every
body wears the starter wing. `GlobePlayer.glider_id` is the field an equip
system will override, and the test fails if that default stops resolving.

Open for the next art round: the six wings span ~3.6 m over a 1.7 m body,
which reads as a kite; a hang-glider silhouette wants 6-7 m of span. The
contact sheets are the place to judge it (`glider_<name>.png`).
