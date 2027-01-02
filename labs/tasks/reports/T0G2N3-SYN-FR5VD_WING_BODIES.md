# T0G2N3-SYN-FR5VD -- six wings, six silhouettes

**Row:** ART: six wing bodies, one silhouette each, from sculta
**Lane:** SYN (art) · **PR:** #554 · **Base:** cairn
**Follows:** #547 (T0G2JK-SYN-XANEQ, the six icons and the silhouette brief)

## The defect this closes

All six gliders shipped **one plan**. Measured on the tree before this round:
every body was the same swept delta scaled to its record's span, so the
Drift Kite and the Storm Spine wore the same wing and the identity lived only
in the numbers. The brief (#547) recorded it as the reason the icons carried
an emblem: *"the six wings currently share one plan (aspect 2.75 on all six),
which is why the MARK carries the identity the silhouettes do not yet."*

## What landed

`scripts/gen_glider_bodies.py` is the new authoring lane. It holds each wing's
PLAN as data and emits one Sculta-Pipe source per body, then evals it to the
shipped GLB. The six plans, each carrying the claim its record already made:

| wing | plan | aspect | span | lift | the claim |
|---|---|---|---|---|---|
| Drift Kite | wide, deep delta, rounded tip | 2.54 | 6.600 m | 0.636 m | slow (1.25x), the widest chord |
| Storm Spine | narrow blade, five dorsal blades | 4.67 | 7.000 m | 0.860 m | fastest (1.95x), the longest span |
| Reclaimer Ribs | four bare ribs, torn panels, gaps | 2.85 | 6.849 m | 0.632 m | salvaged, nothing spare |
| Gullwing Shade | gull elbow: inner panel low, tip raised | 3.12 | 6.240 m | 0.960 m | the most lift (0.96 m tall body) |
| Sewn Swallow | swept points + a deep forked tail | 3.40 | 6.800 m | 0.636 m | the forked tail it is named for |
| Weaver's Kite | hexagonal kite face, lattice, streamer | 2.29 | 6.400 m | 0.638 m | a kite, not a delta |

Receipts (committed beside this file):

- `T0G2N3-SYN-FR5VD_wing_bodies.png` -- each wing's iso render and its plan,
  with the measured span/lift/chord/aspect under it.
- `T0G2N3-SYN-FR5VD_wing_icons.png` -- the six 96 px icons and the same six at
  the bag's own 48 px.

The measured read, from the gate itself (`test_glider_equip` leg A prints it):

```
glider_drift_kite        span 6.600 / 6.600   lift 0.636 / 0.636
glider_gullwing_shade    span 6.240 / 6.240   lift 0.960 / 0.960
glider_reclaimer_ribs    span 6.849 / 6.849   lift 0.632 / 0.632
glider_sewn_swallow      span 6.800 / 6.800   lift 0.636 / 0.636
glider_storm_spine       span 7.000 / 7.000   lift 0.860 / 0.860
glider_weaver_kite       span 6.400 / 6.400   lift 0.638 / 0.638
```

(measured / record -- the two agree by construction, and the leg fails if a
hand edit ever separates them.)

## Records whose numbers moved

The bodies are new, so the measured facts moved with them. Four records keep
their span; three keep their lift:

| record | span | lift |
|---|---|---|
| glider_drift_kite | 6.598 -> **6.600** | 0.641 -> **0.636** |
| glider_gullwing_shade | 6.200 -> **6.240** | 0.988 -> **0.960** |
| glider_reclaimer_ribs | 6.900 -> **6.849** | 0.641 -> **0.632** |
| glider_sewn_swallow | 6.798 -> **6.800** | 0.641 -> **0.636** |
| glider_storm_spine | 6.998 -> **7.000** | 0.642 -> **0.860** |
| glider_weaver_kite | 6.398 -> **6.400** | 0.641 -> **0.638** |

Two are more than a rounding: the Storm Spine's lift rises 0.642 -> 0.860
because its five dorsal blades stand above the sail (the shape now shows the
"spined" in its name), and the Gullwing Shade's falls 0.988 -> 0.960 because
the raised tip is a measured 0.96 m elbow rather than an authored round number.
Both stay the extremes they claim: the gull is still the tallest body in the
family, the storm still carries the only raised structure on the centreline.
Nothing gameplay-facing reads `lift_m` except the glide seat's crown
(`GLIDE_SEAT_CROWN_M + lift_m`) and the seat test still passes.

## The gate: the catalog can change again without lying

`test_glider_equip` leg A grew two things:

1. **The receipt print** -- each wing's measured span and lift beside its
   record, so a reader sees the agreement rather than trusting it.
2. **"Six wings fly six distinct PLANS"** -- a plan signature of (aspect,
   triangle count, projected cover). A *scaled copy keeps all three*, which is
   exactly the drift that shipped, so the leg refuses a re-scaled family.
   **Negative control:** duplicating one signature (`copies[1] = copies[0]`)
   makes the leg fail, and that leg is in the same run.

The first cut of that leg compared only the aspect and it **failed on the real
bodies** -- the Gullwing (3.120) and the Reclaimer (3.113) differ by 0.007
because a ratio is not a shape. The signature replaced it, and the cover
column is what separates them (1.90 vs 1.73: the reclaimer is mostly holes).

`test_mount_panel` still passes unchanged: the catalog did not grow or shrink,
only the bodies behind it, so the 12-row plate and the status-line bound from
#547 are untouched.

## Sculta laws learned here (all measured, not guessed)

1. **A member that only TOUCHES `x = 0` makes `mirror(x)` a shifted-tool
   boolean.** The swallow's spar started exactly at the centreline and the
   mirror refused it: `SCULTA_BOOLEAN_APPROXIMATE ... vertex displacement
   4.35 m`. Starting every centreline member 8 cm ACROSS the axis (an overlap)
   unions cleanly and keeps the frame one shell.
2. **A grazing union is a non-manifold refusal.** A torn panel whose outboard
   corner landed exactly on a rib's end cap failed with `19 bad edges`; stopping
   the panel 3 % inside the tube makes the junction a crossing.
3. **A coplanar overlap is the same failure one dimension down.** Two panels
   that shared a rib line at the same z read as one non-manifold sheet; the
   panels are inset 2 cm from each rib and torn on the OUTBOARD edge, where a
   player sees the tear (teeth at the keel read as a solid slab -- the first
   cut did that and the plan looked like a box).
4. **A reclaimer's ribs cannot be one union with its salvage.** They cross each
   other at the keel and cross their own panels; a single union was refused
   (`109 bad edges`). They ship as two parts -- `ribs` and `salvage` -- which is
   what a salvaged wing physically is.
5. **A GLB part is a NODE with its own translation.** Reading the vertex
   buffers without walking the node transforms reports every wing as "lift
   0.510 m" (the harness's own height). `gen_glider_bodies.measure()` walks
   them; the Godot gate walks them too, which is why the two agree.

## Icons

`scripts/gen_glider_icons.py` projects each shipped GLB onto the ground, so the
six icons changed with the bodies for free. The emblem is now **opt-in**
(`--mark`): it existed because the silhouettes could not tell the wings apart,
and they can now. The receipt sheet shows the six at 96 px and at the bag's
48 px, where a fork, a serrated edge, a spine and a hexagon are all still
distinguishable.

## Gates run

| set | result |
|---|---|
| `test_glider_equip` | 1 passed |
| `test_icon_paths test_mount_panel test_glider_visual` | 3 passed |
| `--set smoke` | 27 passed |
| `--set data` | 68 passed |
| `--set economy` | 29 passed |
| `--set ui` | 43 passed |

## Files

- `scripts/gen_glider_bodies.py` (new) -- the six plans, the emitter, the eval
  lane, `--measure`, `--check`, `--sheet`.
- `game/data/art/src/glider_*/*.sculta` (six, regenerated) -- the bodies.
- `game/data/models/gliders/*.glb` (six, re-exported) -- the shipped meshes.
- `game/data/models/gliders/*.tres` -- descriptions carry each plan and its
  measured heights.
- `game/data/gliders/*.tres` -- `span_m` / `lift_m` are the measured facts.
- `game/icons/mounts/*.png` (six, re-minted from the new GLBs).
- `game/tests/test_glider_equip.gd` -- the receipt print and the six-plans leg
  with its negative control.
- `scripts/gen_glider_icons.py` -- the emblem is opt-in.
- `labs/art-tooling.md` -- the bodies lane and the five sculta laws.
