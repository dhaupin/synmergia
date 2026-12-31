# T0G08Q-SYN-6515B -- the soak's client cap is measured over ONE FULL PASS

Task key: `T0G08Q-SYN-6515B`. Lane: SYN (SCALE). Branch
`scale/T0G08Q-SYN-6515B-soak-cap-p99` off `cairn` `82a96a10`. Row links `#488`.
PR #497.

## What was wrong, measured

`cairn` at `db20d6bc` has a red `Godot Tests` on the `mesh soak (6x100 + wide)`
job:

```
[soak] shard ticks: p50_max=3300.0 us p99_max=4100.0 us max=5036.0 us over=0/7480
PASS: every shard tick p99 is under 50 ms with 0 wall ticks over 50 ms
[soak] measured client cap: cap_derived=512,82,387,111,85,181
     tick_us_per_client_max=75.0,604.0,129.0,448.0,582.0,276.0
     expected=100,100,100,100,100,100
FAIL: every shard's client count fits its own measured per-client tick cap
```

Every shard carried its 100 clients with a 4.1 ms tick p99 and **zero** ticks
over the 50 ms budget, and four of six were still declared too small. #488's
estimator was `max(bundle/live + broadcast/visited)` over full-load ticks. Two
different distortions live in that expression, and CI hit both in two rounds:

1. **The MAX obeys one hiccup.** Run 1: `tick_us_per_client_max=604` on a
   shared 4-core runner derives an 82-client cap for a shard that paid ~41
   us/peer the rest of the run. A cost paid once is not a capacity.
2. **A sliced tick's `broadcast/visited` is not a per-peer cost.** Run 2, with
   the p99 of those samples: `per_client_p99=600` -- while the same shard's tick
   p99 was 4.6 ms for ~100 peers (`peers_deferred_total=177474`). The broadcast
   slices under a wall budget, so one tick visits a handful of peers; dividing
   its slice by those peers turns the slice's fixed overhead into a per-peer
   cost the whole set never pays, then projects it onto 100.

## The law now

A sample is **one complete state pass at full load**: the bundle and broadcast
cost summed over the ticks that carried it, divided by the clients it served
(`_pass_cost_us`, `_pass_peers`, `_tick_slice_done` in `mesh_shard.gd`). The cap
is the p99 of those samples applied to the 50 ms tick budget; `cap_honest` is 0
when the shard's own `expected` count exceeds it.

That is the question the tick p99 law cannot answer under slicing: slicing keeps
any tick short by deferring peers, so a shard whose pass costs 55 ms for 100
clients still shows healthy ticks -- and derives a 90-client cap, which fails.
The 30-minute soak stays flat: the samples land in a fixed-memory
`TickLatencyHist` (T157's law), and the worst pass is reported beside the p99.

Reported per shard: `tick_us_per_client_max` (worst pass), the new
`tick_us_per_client_p99`, `full_passes`, `cap_derived`, `cap_honest`. The summary
prints all of them and names a short shard with its numbers.

## Receipts

1. **A real 6x100 rung on this host** (`SOAK_SECONDS=30`, other rungs off):
   `cap_derived=375,512,512,512,510,512`, `per_client_p99=133,92,79,88,98,89`,
   `expected=100,...`, tick p99 4200 us with 0/3880 over the budget -> PASS.
2. **A real 1x100 rung** (kept logs): `tick_us_per_client_max=56
   tick_us_per_client_p99=56 full_passes=59 cap_derived=512 cap_honest=1` -- 59
   measured passes, 56 us/peer, i.e. ~890 clients fit a tick.
3. **CI's own shape replayed** on those logs (worst pass 604 us/peer, p99 left
   at 100): PASS, printing `cap_derived=500 per_client_p99=100
   per_client_max=604`. The max-based estimator derives 82 there, which is the
   CI failure reproduced offline.
4. **Negative control, same real logs**, p99 patched to 900 us/peer:

   ```
   FAIL: every shard's client count fits the cap derived from its own measured
   per-client cost (shard_1 carries 100 at a 55-client cap (p99 900 us/peer,
   worst pass 950 us/peer))
   SOAK SUMMARY: FAIL (1 checks failed)   # exit 1
   ```

5. `test_shard_client_capacity` PASS, 38 legs. Leg F pins the wiring (a sample
   sums one pass, only a completed pass is a sample, the shard reports
   `full_passes`, and the retired `broadcast/visited` projection is a negative
   control); leg G pins the estimator (the CI shape passes; 99 samples at 700
   us/peer still derive a cap under 100; the 500 us boundary is inclusive).

## One more blind spot, same surface

The plan job decides whether the soak is owed from a path regex, and it matched
`scripts/mesh_*` but not the files the harness actually boots
(`game/tests/support/mesh_shard.gd`, `mesh_coordinator.gd`,
`nm_scale_client.gd`), so a change to the shard's measurement alone ran no soak.
The regex gains `game/tests/support/mesh_|nm_scale`; dry run of the same
pipeline:

```
$ printf 'game/tests/support/mesh_shard.gd\n.../mesh_coordinator.gd\n.../nm_scale_client.gd\n' | grep -cE '<pattern>'
3
$ printf 'docs/readme.md\ngame/ui/chat_ui.gd\n' | grep -cE '<pattern>'
0
```

## Gates

- `test_shard_client_capacity` PASS.
- `--set smoke --set net` 80 passed / 0 failed (the soak lives in `[net]`).
- `--lint-sets` OK (852 names declared, 911 runnable, 59 pinned).
- `scripts/tasks_gate.sh` PASS.
- CI on this PR: `mesh soak (6x100 + wide)` green, `godot (g1)` green.

## Notes

- The shard still samples only at full load (`live_n >= expected`); that
  join-ramp law is #488's and is untouched.
- The `godot (g4)` failure on the same `cairn` push is a different job; it
  passed on this branch's head and is not part of this row.
