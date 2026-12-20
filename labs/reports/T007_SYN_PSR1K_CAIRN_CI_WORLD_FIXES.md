# T007-SYN-PSR1K -- round-15 world CI gates

Task key: T007-SYN-PSR1K

Fixes the four red tests filed from the `cairn` CI (#328, #329) that trace to
the round-15 world and prop-stream work. All four reproduced on `cairn` at
`df710f64` and pass after the changes below.

## What changed

- `game/data/zones/zone_biome_{badlands_arch,jungle_shrine,savanna_totem,taiga_stela,tundra_cairn}.tres`:
  author `bind_point = Vector3(0, 0, 8)` and two spawn points
  `Vector3(12, 0, 8)` / `Vector3(-12, 0, 8)` in the zone's own tangent frame
  (metres from its `zone_seat_dir`). The records had written the default
  origin and an empty spawn list, so `test_zone_stand_points` named all five
  as placeless. `src/data/godot_data.json` carries the same five zone records.
- `game/tests/test_horde_configs.gd`: the boss XP leg assumed `experience`
  always grows by the payout. `add_experience` subtracts each level's cost and
  banks the remainder, so a boss kill that levelled the hero 3 -> 6 left the
  banked value LOWER than before (measured: banked delta -687, payout 10000).
  The leg now counts the cleared level costs back in and asserts the payout
  landed (total +10000 >= reward 10000). The game code was already correct.
- `game/tests/test_sundered_sea_swim.gd`: the gather setup called `update()`
  a fixed number of times, but the stream build is time-sliced by a wall-clock
  budget (`DRIFT_SLICE_MS`). On a slow runner only 2 of the 3 shelf beds were
  built at update 90, so the second loop added the third bed's 3 kelp nodes
  and "re-streaming keeps the same nodes" failed. The test now pumps each
  bed's stream until its queue drains, and checks three plants per shelf and
  trench bed across the catalog (9 kelp, 9 pearl).
- `game/tests/probe_world_perf.gd`: P2 also assumed 40 updates would build a
  chunk. On the loaded CI runner it built 0 chunks and 0 batches. P2 now pumps
  (bounded to 1200 updates) until the first chunk lands; locally that took 32
  updates. The wall-clock timings stay `[info]` only.

Not changed: the CI `--all` split and whether `probe_world_perf` belongs in
the perf lane (T006's discussion).

## Checks

Godot 4.7.2 headless, on `cairn` at `df710f64` plus these changes:

- `test_zone_stand_points`: 28 passed, 0 failed (before: 25 passed, 3 failed)
- `test_horde_configs`: 72 passed, 0 failed (before: 71 passed, 1 failed)
- `test_sundered_sea_swim`: 57 checks, 0 failed (before: 57 checks, 1 failed)
- `probe_world_perf`: all checks passed (P2 built after 32 updates; before:
  0 chunks, 0 batches)
- Related: `test_biome_sites`, `test_biome_reachability`, `test_zone_geometry`,
  `test_first_hour`, `test_content_ref_integrity`, `test_data_naming_lint`,
  `test_region_pins`, `probe_prop_layer` -- 8 passed, 0 failed
- `python3 scripts/task_ids.py check`: task keys ok

Not run: full `--all`, Colab/GPU rig (still CPU-only proof), live client.
