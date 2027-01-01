# ART: six wing icons, the storm spine's door, and the silhouette brief

**Rows:** `T0G2JK-SYN-XANEQ` (icons) · `T0G2JK-SYN-AKY2C` (door) ·
`T0G2JK-SYN-CFV2G` (brief) -- one round, three rows, one branch.
**Receipt sheet:** [`T0G2JK-SYN-XANEQ_wing_icons.png`](./T0G2JK-SYN-XANEQ_wing_icons.png)
(six icons at 192 px, plus the same six at the bag's own 48 px).

## What was wrong

All six `GliderData` records pointed `icon_path` at
`res://icons/mounts/gullwing.png` -- a BEAST mount's icon. A bag row, a stable
shop row and a loot toast could not tell a Drift Kite from a Storm Spine, and
`test_icon_paths` could not see it: the path resolved, so every check passed.

While measuring the wings for the icons, the same class of gap showed up one
layer down: **the six meshes are one plan scaled six times** (aspect 2.74-2.75
on all six, the same swept delta and spar pair), so identity lived only in the
numbers. And the fastest wing in the game, `glider_storm_spine`
(`speed_multiplier` 1.95, the top of the ladder), carried `source = EVENT`,
`cost = 0` and no event anywhere -- unreachable, while the stable's shop listed
the four cheaper wings.

## 1. Six wing icons (`T0G2JK-SYN-XANEQ`)

`scripts/gen_glider_icons.py` mints one icon per record into the mount icon
surface, driven by the record itself:

- **the silhouette is the shipped GLB's own geometry** projected onto Godot
  X/Z (a plan mask), so the icon is the wing the player really wears;
- **the fill is the record's authored `tint`**, light to dark, with a sheen;
- **the mark is the wing's own emblem** (lozenge, gull in flight, rib bars,
  nested chevrons, bolt, six-arm star) in the family's pale-gold accent with a
  dark halo, because the six plans are identical today and something has to
  carry the identity until they are not;
- framing follows the painted pack (`scripts/icon_art.py`): transparent ground,
  dark ink outline, premultiplied LANCZOS resize to 96 px at 90 % fill.

| Wing | icon | colours (>= 100 = painted) |
|---|---|---|
| Drift Kite | `game/icons/mounts/drift_kite.png` | 466 |
| Gullwing Shade | `game/icons/mounts/gullwing_shade.png` | 486 |
| Reclaimer Ribs | `game/icons/mounts/reclaimer_ribs.png` | 744 |
| Sewn Swallow | `game/icons/mounts/sewn_swallow.png` | 595 |
| Storm Spine | `game/icons/mounts/storm_spine.png` | 526 |
| Weaver's Kite | `game/icons/mounts/weaver_kite.png` | 437 |

Each record now names its own file. **The gate** is `test_glider_equip`
section A: every wing's `icon_path` resolves, is named after the wing, and no
two wings share one (`six wings, six distinct icons (6)`). The receipt sheet's
bottom strip shows the six at 48 px, which is where a bag row reads them.

## 2. The storm spine reaches a door (`T0G2JK-SYN-AKY2C`)

`source = EVENT, cost = 0` -> `source = VENDOR (2), cost = 2200` gold, which
puts it at the top of the wing price ladder it leads on speed:

| wing | level | speed x | gold |
|---|---|---|---|
| Drift Kite | 5 | 1.25 | 120 (and the starter kit) |
| Weaver's Kite | 5 | 1.25 | crafted (`recipe_weaver_kite`) |
| Sewn Swallow | 15 | 1.45 | 450 |
| Gullwing Shade | 25 | 1.65 | 1100 |
| Reclaimer Ribs | 30 | 1.80 | 400 Reclaimer favour |
| **Storm Spine** | **35** | **1.95** | **2200** |

No service change was needed: `RideService.get_shop_catalog()` lists every
priced mount with a gold or vendor-kind currency, and the stable's shop rows
read that catalog, so the wing is on the shelf the moment the record prices it.

**The gate** is `test_glider_equip` section G2, which enumerates the doors the
game really has (starter kit, a hosted recipe's output, the vendor catalog),
refuses an orphan, and pins the storm spine at the top of BOTH ladders -- the
highest `speed_multiplier` and the highest price among priced wings. The
negative control proves the enumeration refuses a fabricated
`glider_no_door_control`.

## 3. The silhouette brief (`T0G2JK-SYN-CFV2G`)

[`labs/art-glider-silhouettes.md`](../../art-glider-silhouettes.md) states the
measured facts (span, chord, aspect, lift, speed, level, price, door per wing),
the finding that all six share one plan, the brief itself -- **wide slow kite**
(aspect ~2.1), **narrow fast spine** (~4.4), **ragged reclaimer** (~2.9), plus
one line each for the swallow, the gullwing and the box kite -- and the laws a
later modelling row has to keep (measured `span_m`/`lift_m` re-checked at
0.02 m, the grip bar as pivot, the layer law and scene lint, the span-derived
glide seat, `GLIDE_MAX_SPEED` as a cheat bound, and the icons following the
mesh). No silhouette was remodelled in this round.

## Tooling note

`sculta-3d` 0.6.0 (MIT) is the modelling engine behind the wing sources, and
this round used it headless through npm (`npx --yes sculta-3d@0.6.0 eval
--scene --view iso --size 512 --render ...`): a six-wing re-render is ~2 s of
CPU and no GPU. The studio render is a picture, not a cutout -- opaque
near-white ground plus a cast shadow, no alpha switch -- which is why the icons
take their silhouette from the GLB instead of keying a render. Both the tool
and Blender 4.3.2 are now credited in `CREDITS.md` under "Art & audio", and
`labs/art-tooling.md` records the command and the limits (its licence line said
GPL-3.0; the repository is MIT).

## Gates run

| gate | result |
|---|---|
| `godot --headless --path game --import` | clean (new icons imported) |
| `JOBS=1 sh scripts/godot_test_runner.sh test_glider_equip` | PASS -- 76 passed, 0 failed (69 before, +7 new legs) |
| `JOBS=2 sh scripts/godot_test_runner.sh --set smoke` | PASS -- 27 passed, 0 failed (128 s; carries `test_icon_paths` + `test_data_naming_lint`) |
| `JOBS=2 sh scripts/godot_test_runner.sh --set data` | PASS -- 68 passed, 0 failed (196 s; carries `test_glider_equip`) |
| `JOBS=2 sh scripts/godot_test_runner.sh --set economy` | PASS -- 55 passed, 0 failed (186 s; the price/listing lane) |
| `sh scripts/tasks_gate.sh` | PASS |
| `npx tsx scripts/sync_godot_data.ts` + `--check` | regenerated `src/data/godot_data.json` (6 icon paths, the storm spine's source/cost), then `the web mirror is current` |

The sets were picked from the diff: the change is data records, six new icons,
one generator and one test file, so `smoke` (icon existence + ink, naming lint,
charset), `data` (the glider gate) and `economy` (a price and a vendor listing)
are the lanes that can see it. No full sweep was run (lane rule 2).

## Two gates this change moved (both with a negative control)

The first CI run of this branch (the full sweep, selected because a new file
under `game/icons/` is an unclassified path) failed three groups. Two were
real and are fixed here; the third was a flake.

- **`test_mount_panel` leg E was a regression of MINE, and the leg was
  measuring the wrong thing.** A legitimate 12th catalog row (the six sewn
  wings now sell at the stable) made the plate 540 px, and the refusal's status
  line took it to 568 -- over the leg's absolute 560 px pin, which had been
  fitted to an 11-row catalog. The pin could not tell "the catalog grew" from
  "the status line misbehaved", which is the bug it exists for (a wrapping
  label at width 0 once made a 658 px board). Leg E now measures the status
  line ITSELF: its own height must be one caption line
  (`STATUS_LINE_MAX_H_PX` 32), the board may grow by no more than that plus one
  `md` gap, and the board must stay inside the panel's own 92 % seat cap.
  **Negative control:** letting the label wrap (`clip_text = false` +
  `autowrap`) grows the board 540 -> 706, past the 662 cap, and the leg fails
  on both counts; restoring the clip makes it pass. The panel source is
  unchanged.
- **`test_autoload_audit` was already red on `cairn`** (129,044 > 129,000). Not
  this change: the cross-shard handoff round (T0G08A-SYN-P142B, 4af8355c) added
  129 lines to `coordinator_service.gd`, an autoload. That round's owner landed
  the same ratchet bump while this branch was in review (`a17ef2be`, "reconcile
  the closure note with #548", ceiling 129,100), so the merge takes THEIR note
  and this branch contributes nothing to that file -- which is the right
  outcome: a ratchet is bumped once, by the round that spends it.
- **`test_room_party_clear` failed in CI and passes locally** (a real combat
  sim) -- load-dependent, and it touches nothing this change moves. Reported,
  not "fixed" blind.

## Follow-ups this round opens

- **Model the three exemplars** with sculta per the brief (`T0G2JK-SYN-CFV2G`
  names the shape of that row: re-measure, re-cut icons, re-derive the glide
  seat).
- **The stable's shop copy** still says only VENDOR is sold there while four
  priced mounts declare `DROP` -- the open call #186 left, unchanged here.
