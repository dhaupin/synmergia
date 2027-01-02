# T159-SYN-RAMPF - mount models (art & models round 1)

Branch `cairn`. Eleven `MountData` records summoned a mount with no visual:
`MountData.model_path` had no reader anywhere in the tree and no
`models/mounts` family existed, so a rider kept a humanoid pose on nothing.
This round authors the family, wires the path, and pins the seat.

## What was wrong (measured before the change)

- `MountData.model_path` -- declared in `game/core/schemas/mount_data.gd`,
  authored by 11 records in `game/data/mounts/` -- had **0 readers** (grep over
  `game/`, tests excluded). `RideService` changed movement and cooldowns, and
  nothing was drawn.
- `game/data/models/` had no `mounts/` directory, so even a reader would have
  resolved nothing.
- The rider's lift while mounted was the walk-surface snap only; the body stood
  at the ground with no saddle height, so there was no seat to place a model
  against.

## What shipped

### 1. Eleven sculta models

| id | parts | form |
|---|---|---|
| `mount_plains_runner` | 36 | lean quadruped, long neck, saddle blanket |
| `mount_meadow_pacer` | 34 | sturdier quadruped, deep chest, saddlebags |
| `mount_storm_lancer` | 25 | tall armoured quadruped, plate chanfron |
| `mount_gm_skywarden` | 34 | broad-winged sky beast, gold trim (role 0) |
| `mount_gullwing` | 25 | swept gull wings, tail fan |
| `mount_moonwing_moth` | 29 | pale moth, four wings, antennae |
| `mount_skyreef_soarer` | 22 | reef-crest glider, fin keel |
| `mount_vesper_whale` | 17 | leviathan, pectoral fins, fluke, howdah |
| `mount_trench_wyrm` | 20 | segmented serpent, dorsal ridge |
| `mount_pearl_ray` | 16 | broad flat ray, wing-fins |
| `mount_reef_glider` | 16 | low reef skimmer, swept fins |

Sources `game/data/art/src/<id>/<id>.sculta`; GLBs and `ModelData` records in
`game/data/models/mounts/` via `sh scripts/model_import.sh <glb> <id> mounts`.
Every model pivots at its base, `+Y` up, `-Z` forward (the head), and carries a
saddle pad whose top is at 1.35 m. Four-view contact sheets:
`labs/reports/T159-SYN-RAMPF-mount_<name>.png`.

### 2. The family and its edge

- `scripts/gen-relations.mjs`: a `models/mounts` virtual family and a
  `mounts.model_path -> models/mounts/<id>.glb` path edge (the same shape as
  `houses.model_path` and `houses.interior_model_path`).
- Regenerated `game/data/relations.json` (one new path edge: the declaration
  went from 3 to **4** path edges on this round's base, and the merged tree
  reads 60 families, 137 edges + 4 path edges + 1 deep edge), `game/data/leaf_manifest.json`,
  `game/core/data/relation_families.gd`, and the baseline doc tables.
- Repinned `test_data_graph_receipt` (edge count + new edge-table hash),
  `test_data_graph_walker` and `test_model_lod` (103 -> 114 records). The
  counts were recomputed after rebasing onto round 24, so they carry both
  rounds' additions.

### 3. The path is read

`game/entities/mount_visual.gd` (new):

- `wear(mount)`: resolves `mount.model_path` -> `DataService.get_model(id)` ->
  instantiates `asset_path` at `ModelData.scale`. A missing record or scene
  refuses by name (`GameLog.warn`) and leaves the node empty -- no placeholder
  sphere, no crash.
- `seat_height()`: reads `attachment_points.seat_driver` off the record;
  `DEFAULT_SEAT_M` (0.4) is the fallback for a record that authors none.
- `seat(seat)`: places the model at `-(SKIN + seat)` on the body's `-Y`, so the
  model's base is the body's ground point and its pad top is the rider's soles.
- `clear()` / `is_wearing()`: a dismount hands the model back.

`game/entities/globe_player.gd`:

- `mount_visual` child, `saddle_lift()` (the record's seat, 0 when no model),
  `_clear_mount()`, and the snap block now lifts the body by
  `SKIN + saddle_lift()` instead of `SKIN`.
- `_adopt_mount` wears the model; `_clear_mount` (dismount, unmount, zone
  change) clears it.

## Receipts

`test_mount_visual` (36 legs, `data` set): records resolve, every GLB is a real
mesh at its base, every record authors the seat, `MountVisual` wears the model
at the authored seat, a real body rides at `SKIN + seat`, and the static wiring
(both handlers connected) holds.

`probe_mount_models` (13 legs, `world` set) -- the same chain WHERE A PLAYER
STANDS, on the real 20 km globe at the hero's spawn seat in Haven
(`zone_village_center`), through `RideService.grant_mount` + `summon`:

```
PASS M1 the hero stands in Haven -- zone 'zone_village_center'
PASS M2 the whistle: granted + summoned
PASS M2 the body adopted the mount's laws -- mounted=true
PASS M2 the body WEARS the mount's model -- wearing=true
PASS M3 the mount's hooves stand on the ground the body rides
     -- base 26.650 m above the shell vs the walk surface 26.650 m
PASS M4 the saddle pad is under the rider's soles -- 0.000 m gap
PASS M4 the rider rides the record's seat -- saddle lift 1.350 m
PASS M5 the eleven mount records author a model (gliders are not mounts)
     -- 11 modelled, 6 unmodelled (gliders)
PASS M5 every modelled mount wears a mesh whose base is on the ground -- 11/11
PASS M5 every mount's pad top is its authored seat -- 11/11
PASS M6 the dismiss clears the model
PASS M6 the dismiss hands back the humanoid lift -- 0.000 m
MOUNT MODELS: 13 passed, 0 failed
```

M3 is the interesting number: at the Haven seat the terrain displacement puts
the walk surface **26.65 m** above the bare shell, and the mount's base lands
on that surface exactly. The first cut of the probe compared the base with the
bare shell and reported "26.650 m off" -- the probe was wrong, the geometry was
right; the baseline is the walk surface the body's own ride lift carries.

## Suites run

- `smoke`: 25 passed, 0 failed (121 s).
- `data`: 56 passed, 3 failed before the repins (`test_data_graph_receipt`,
  `test_data_graph_walker`, `test_model_lod` -- the pinned counts moved by
  design), all three green after; `test_mount_visual` green in the same set.
- Named: `probe_riding` 118 legs green (the saddle law did not disturb the
  stable / purchase / journey door legs), `test_mount_panel` 52 legs green,
  `test_data_naming_lint` 68 legs green, `probe_mount_models` 13 green.
- `npm run check:data`: green (58 categories, models 114, mounts 11).
- `sh scripts/godot_test_runner.sh --lint-sets`: green (841 declared names).
- After rebasing onto round 24 (T159-SYN-T12QY): `--set data --set world`
  **270 passed, 0 failed** (882 s), and the graph pins were recomputed on the
  merged tree (60 families, 137 edges + 4 path edges + 1 deep edge, 104
  leaves).

## The pixel receipt: `probe_mount_frames`

`game/tests/probe_mount_frames.gd` (pinned in `[untriaged]`: it needs a GL
stack) puts each mount's model through `MountVisual` under the real human male
body on a daylight stage, seats the body by the game's OWN law
(`_seat_species_model`: the model's lowest point lands `SKIN` below the body
origin; the origin rides `seat` above the ground), and shoots an A/B pair --
the mount hidden for the baseline, shown for the frame. 1280x720, Vulkan
llvmpipe under Xvfb:

```
sh: SYN_MOUNT_FRAMES_DIR=/tmp/mount_frames xvfb-run -a godot --path game \
      --rendering-driver vulkan --resolution 1280x720 \
      --script res://tests/probe_mount_frames.gd
MOUNT FRAMES: 81 passed, 0 failed
```

Every mount draws real ink (3.86% - 6.60% of sampled pixels change between the
hidden and shown frames) and the lineup draws 5.36% across eleven models.
Frames: `labs/reports/T159-SYN-RAMPF-frame_mount_<name>.png` and
`..._frame_mount_lineup.png`.

Two staging mistakes were caught by the pixels that the numbers could not see,
and both are now the probe's law:

- The host must sit `SKIN + seat` above the ground (the body origin's height),
  not at the ground, or the model hangs under the floor.
- The body model's feet are NOT at its root: `_seat_species_model` puts the
  lowest drawn point `SKIN` below the origin. A probe that assumes feet-at-root
  floats the rider ~1.2 m above the pad while every numeric leg still reads
  0.000 m (the numeric legs define soles as `origin - SKIN`, which is right,
  and the model is what the picture checks).

The frames also show the honest limit of the current law: the rider STANDS on
the pad. There is no sit pose on the humanoid body, so `SKIN + seat` puts the
soles on the saddle rather than a seated pelvis. A `sit` pose (or a seat law
that swaps to it) is the next art/animation step, not a mount-model defect.

## Not done (next rounds)

- **A seated rider.** See above: the model is right, the pose is a standing one.
- **Glider models.** The six `glider_*` records are mounts too (MountKind
  GLIDER) and still author no `model_path`; they ride the same door when
  someone models them.
- **Other unread path fields.** This round closed one (`MountData.model_path`).
  `VehicleData`'s model path and the `MountData.icon_path` readers were out of
  scope; the leaf manifest lists what still has no reader.
