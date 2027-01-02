# The six sewn wings: a silhouette brief

> **Status:** brief only. No silhouette is remodelled yet -- a later row does
> that with sculta. This document states what each wing should LOOK like and
> which laws a change has to keep.
>
> Rows: `T0G2JK-SYN-XANEQ` (the six icons, shipped) ·
> `T0G2JK-SYN-AKY2C` (the storm spine's door) · `T0G2JK-SYN-CFV2G` (this
> brief).

## What exists today

Six `GliderData` records under `game/data/gliders/`, one mesh each under
`game/data/models/gliders/`, one `.sculta` source each under
`game/data/art/src/`. The wings are worn above the body (not ridden), carry
the flight law (`sink_mps`, `level_speed_mps`, `dive_speed_mps`) and reach the
bag through four doors: the starter kit, a recipe, and the stable's vendor
catalog.

| Wing | id | plan span m | plan chord m | aspect | record `span_m` | `lift_m` | speed x | level | gold |
|---|---|---|---|---|---|---|---|---|---|
| Drift Kite | `glider_drift_kite` | 6.32 | 2.30 | 2.75 | 6.598 | 0.641 | 1.25 | 5 | 120 |
| Gullwing Shade | `glider_gullwing_shade` | 5.82 | 2.12 | 2.74 | 6.200 | 0.988 | 1.65 | 25 | 1100 |
| Reclaimer Ribs | `glider_reclaimer_ribs` | 6.60 | 2.40 | 2.75 | 6.900 | 0.641 | 1.8 | 30 | 400 |
| Sewn Swallow | `glider_sewn_swallow` | 6.51 | 2.37 | 2.75 | 6.798 | 0.641 | 1.45 | 15 | 450 |
| Storm Spine | `glider_storm_spine` | 6.70 | 2.44 | 2.75 | 6.998 | 0.642 | 1.95 | 35 | 2200 |
| Weaver's Kite | `glider_weaver_kite` | 6.12 | 2.23 | 2.75 | 6.398 | 0.641 | 1.25 | 5 | craft |

*(Plan span/chord are the shipped GLB's own bounding box on Godot X/Z, measured
by `scripts/gen_glider_icons.py`; `span_m`/`lift_m` are the record's authored
measurements, which `test_glider_equip` re-derives from the mesh at 0.02 m
tolerance.)*

## The finding: six wings, one shape

Every wing is the SAME plan at a different size -- aspect 2.74-2.75 on all six,
the same swept delta, the same spar pair, the same harness. Only the tip
decoration differs (the storm spine's four struts, the reclaimer's notches).
So a player looking at a wing in the world sees one silhouette six times, and
identity lives entirely in the NUMBERS: `speed_multiplier` 1.25 -> 1.95,
`span_m` 6.20 -> 7.00, level 5 -> 35.

That is the gap this brief closes. The next modelling row should give the three
named exemplars their own plans, so the numbers stop being the only difference.

## The brief

Each wing gets a plan (aspect = span / chord), a front elevation (dihedral) and
one readable feature. Aspect is the lever: a wing's speed identity is legible
from above before any number is read.

1. **Drift Kite -- wide and slow** (aspect ~2.1, chord ~3.1 m). A linen kite:
   the widest chord in the family, low sweep, boxy square tips, a fat
   trailing edge with visible batten pockets. Front elevation: flat, a shallow
   V of 4-6 deg. Reads as "a sheet of cloth that catches everything and goes
   nowhere fast". Its `speed_multiplier` 1.25 and the 4.50 m/s sink are the
   numbers that match it.
2. **Storm Spine -- narrow and fast** (aspect ~4.4, chord ~1.6 m). A blade:
   the thinnest chord, a deep leading-edge sweep (30-35 deg), a sharp tip that
   trails BEHIND the grip bar, and the four storm struts kept as the spine
   ridge. Front elevation: a strong 12-15 deg anhedral droop at the tips.
   Reads as "a wing that cuts". Its 1.95 x and 3.20 m/s sink are the numbers
   that match it.
3. **Reclaimer Ribs -- ragged** (aspect ~2.9). A patched salvage wing: exposed
   alloy ribs proud of the membrane, a trailing edge with three torn notches
   and two mismatched patches (one riveted, one stitched), an asymmetric tip
   repair on the left only. Front elevation: a kink where a rib was
   straightened by hand. Reads as "made of what was left". 1.80 x.

The other three, in one line each:

4. **Sewn Swallow** (aspect ~3.2): a forked swallow tail behind the grip bar,
   thin chord, a sewn seam down the centre of each half. 1.45 x.
5. **Gullwing Shade** (aspect ~2.6): a gull's dihedral -- a shallow W seen from
   the front, tips curled up, dyed canvas darker at the tips. This is the one
   wing with a HIGH lift (`lift_m` 0.988), so its crown rides highest; keep the
   arch that produces it. 1.65 x.
6. **Weaver's Kite** (aspect ~2.4): a box kite -- rectangular cells with a
   visible frame lattice and a warm canvas (`tint` 0.68/0.62/0.50 is the only
   warm wing). 1.25 x, and it is the CRAFTED wing, so it should read as
   hand-made.

## Laws a silhouette change has to keep

- **`span_m` and `lift_m` are MEASURED facts, not opinions.**
  `test_glider_equip` re-measures every shipped GLB (span = X extent, lift =
  the skin's height above the grip bar) and fails a record more than 0.02 m
  off. Change the geometry, re-measure, then update the record in the same
  commit.
- **The grip bar is the pivot.** Every `.sculta` source authors its harness at
  sculta `z = 0`, so the export's `pivot("base")` IS the bar the body's hands
  hold; `GliderVisual` lifts the model to shoulder height from there. Moving
  the harness moves every worn wing off the body.
- **The layer law keeps the scene lint clean.** The airframe slab (keel,
  crossbar, spars) rides under the skin and every contact is a flush tangent;
  members that must cross are boolean-unioned into ONE part. `sculta eval
  --scene --critique --json` must answer `watertight: true`,
  `non_manifold_edges: 0`, `boolean_approximate: false` for every part.
- **The glide camera seat is derived from the span.** `GlobePlayer
  .glide_camera_seat` anchors the seat on the wing's own span (the widest wing
  reproduces the receipted `(0, 3.9, 9.5)`), and `test_hero_framing` asserts
  the seat clears the worn wing's MEASURED top. A taller wing needs the seat
  re-derived, not nudged.
- **`GLIDE_MAX_SPEED` is a cheat bound, not a design target**
  (`anticheat_service.gd`, 24 m/s): a faster wing raises `dive_speed_mps`, and
  23 m/s is already the storm spine's dive. Do not push past the bound.
- **The icons follow the mesh.** `scripts/gen_glider_icons.py` cuts each icon's
  silhouette from the shipped GLB plan, so a new plan re-cuts its icon with one
  command (`--sheet labs/tasks/reports/<key>_wing_icons.png`). The per-wing
  MARK stays until the shapes do the work themselves.

## How the modelling row runs (sculta)

```sh
npx --yes sculta-3d@0.6.0 eval --scene --critique --json \
  -o game/data/models/gliders/glider_storm_spine.glb \
  --render /tmp/storm.png --size 512 \
  game/data/art/src/glider_storm_spine/glider_storm_spine.sculta
sh scripts/model_import.sh game/data/models/gliders/glider_storm_spine.glb \
  glider_storm_spine gliders --check
python3 scripts/gen_glider_icons.py --only glider_storm_spine
godot --headless --path game --import
JOBS=2 sh scripts/godot_test_runner.sh test_glider_equip test_glider_visual test_ride_seat
```

Look at the render before trusting the numbers: the studio render is a picture
(no alpha, no shadow control -- see `labs/art-tooling.md` sec 2), and the
`--view top` render is the plan the icon will use.
