# T0G08Q-SYN-6515B -- the soak's derived cap reads the p99, not the worst tick

Task key: `T0G08Q-SYN-6515B`. Lane: SYN (SCALE). Branch
`scale/T0G08Q-SYN-6515B-soak-cap-p99` off `cairn` `7f3de879`. Row links `#488`. PR #497.

## What was wrong, measured

`cairn` at `db20d6bc` has a red `Godot Tests` run (#488's push) on two jobs, and
the `mesh soak (6x100 + wide)` job fails at one check:

```
[soak] shard ticks: p50_max=3300.0 us p99_max=4100.0 us max=5036.0 us over=0/7480
PASS: every shard tick p99 is under 50 ms with 0 wall ticks over 50 ms
[soak] measured client cap: cap_derived=512,82,387,111,85,181
     tick_us_per_client_max=75.0,604.0,129.0,448.0,582.0,276.0
     expected=100,100,100,100,100,100
FAIL: every shard's client count fits its own measured per-client tick cap
```

Every shard carried its 100 clients with a 4.1 ms tick p99 and **zero** ticks
over the 50 ms budget, and four of six were still declared too small. The law
was answering a different question than it asked: `mesh_shard.gd` kept the
**running max** of the full-load per-client samples, so one scheduler hiccup in
one tick (604 us/peer on a 4-core shared runner) stood in for the shard's
capacity. A per-client cost paid once is not a capacity.

## What changed

- `game/tests/support/mesh_shard.gd`: the full-load per-client samples go into
  a fixed-memory `TickLatencyHist` -- the same shape the tick latencies already
  use, so a 30-minute soak does not grow RSS (T157's law). At exit the
  cap is `ClientCapacity.effective_cap(50000, p99)`; the WORST sample is still
  reported (`tick_us_per_client_max`) beside the new `tick_us_per_client_p99`
  and `full_load_ticks`, so the receipt says both numbers.
- `scripts/mesh_soak_summary.py`: prints `per_client_p99` beside
  `per_client_max`, and a failing shard is named with its numbers
  ("shard_1 carries 100 at a 55-client cap (p99 900 us/peer, worst tick ...)").
  The gate itself is unchanged: `cap_honest` is still 0 when the shard's own
  expected count exceeds the cap it derives.
- `game/tests/test_shard_client_capacity.gd`: legs F (wiring: the cap reads
  `percentile(0.99)`, and the worst-sample field feeds it nowhere -- a negative
  control) and G (the estimator: the CI shape passes, a genuine overload still
  fails, the boundary is inclusive).

Teeth kept: a shard that carries more clients than fit pays that cost on MOST
ticks, so its p99 is high and the cap still lands under `expected` -- leg G
pins it with 99 samples at 700 us/peer.

## Receipts

1. **A real 6x100 rung on this host** (`SOAK_SECONDS=30`, every other rung off):

   ```
   [soak] shard ticks: p50_max=3200.0 us p99_max=4200.0 us max=6574.0 us over=0/3880
   [soak] measured client cap (p99 of full-load ticks, worst tick beside it):
     cap_derived=250,500,500,500,500,500
     per_client_p99=200,100,100,100,100,100
     per_client_max=291,115,273,162,107,149
     expected=100,100,100,100,100,100
   PASS: every shard's client count fits the cap derived from its own measured per-client cost
   SOAK SUMMARY: PASS
   ```

2. **Replay of CI's own shape** (a real 1x100 log with the worst sample
   replaced by 604 us/peer, the p99 left healthy): the same cap check now
   PASSES and prints both numbers -- `cap_derived=500 per_client_p99=100
   per_client_max=604`. The pre-fix estimator would have derived 82 here, which
   is the CI failure reproduced offline.

3. **Negative control, same real logs**, `p99` replaced by 900 us/peer:

   ```
   FAIL: every shard's client count fits the cap derived from its own measured
   per-client cost (shard_1 carries 100 at a 55-client cap (p99 900 us/peer,
   worst tick 900 us/peer))
   SOAK SUMMARY: FAIL (1 checks failed)   # exit 1
   ```

4. `test_shard_client_capacity` PASS, 15 legs green (F and G listed above).

## One more blind spot, same surface

The plan job decides whether the soak is owed from a path regex, and it matched
`scripts/mesh_*` but not the files the harness actually boots
(`game/tests/support/mesh_shard.gd`, `mesh_coordinator.gd`,
`nm_scale_client.gd`). A change to the shard's measurement alone therefore ran
no soak -- exactly this row's surface. The regex gains
`game/tests/support/mesh_|nm_scale`; dry run of the same pipeline:

```
$ printf 'game/tests/support/mesh_shard.gd\n.../mesh_coordinator.gd\n.../nm_scale_client.gd\n' | grep -cE '<pattern>'
3
$ printf 'docs/readme.md\ngame/ui/chat_ui.gd\n' | grep -cE '<pattern>'
0
```

## Gates

- `test_shard_client_capacity` PASS.
- `--set smoke --set net` green (the soak lives in `[net]`; the run is the wide
  half of this receipt).
- `--lint-sets` OK (852 names declared, 911 runnable, 59 pinned).
- `scripts/tasks_gate.sh` PASS.

## Notes

- The shard still samples only at full load (`live_n >= expected`); that
  join-ramp law is #488's and is untouched.
- The `godot (g4)` failure on the same `cairn` push is a different job; it
  passed on this branch's head and is not part of this row.
