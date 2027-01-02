# World round 27: mail posts, Nexus chain, relay_kin title, fourth housing plot

Closed T0G06T-SYN-2MQPM with PR #492. Added the mail_posts family (11 hub postboxes opening the Mail pane via MenuManager.open_mail), Nexus Central's first 3-step quest chain on concord_herald_intro, the first quest-granted title relay_kin (title_reward parity pinned), and a fourth housing catalog plot plot_nexus_gantry. Data graph regenerated: 62 families, 1615 records, 5894 Codex edges, 150 declared edges; focused Godot tests, codex/doc/data checks and tasks_gate strict pass.


Task key: `T0G08Q-SYN-6515B`. Branch `scale/T0G08Q-SYN-6515B-soak-cap-p99` off
`cairn` `82a96a10`. Row links `#488`.

`cairn` at `db20d6bc` carries a red `Godot Tests`: the `mesh soak (6x100 + wide)`
job fails "every shard's client count fits its own measured per-client tick
cap" with `cap_derived=512,82,387,111,85,181` against `expected=100`. It is a
false red: the same run reports every shard tick p99 at 4100 us with 0/7480
ticks over the 50 ms budget, so all six shards really carried their 100 clients.

Two CI rounds were needed to see why, and both are worth keeping. #488's
estimator was `max(bundle/live + broadcast/visited)` over full-load ticks.
Round 1 (this branch's first push) switched the MAX to the p99 of those samples
and still failed: `per_client_p99=600` on shard 5 with the same shard's tick p99
at 4.6 ms for ~100 peers. The samples were wrong, not just their statistic --
the broadcast SLICES under a wall budget, so one tick visits a handful of peers
and its slice's fixed overhead, divided by those peers, reads as a per-peer cost
the whole set never pays.

A sample is now one COMPLETE pass: bundle and broadcast summed over the ticks
that carried it, divided by the clients it served (`_pass_cost_us`,
`_pass_peers`, `_tick_slice_done`), p99 of those applied to the 50 ms budget in
a fixed-memory `TickLatencyHist`. That answers what the tick-p99 law cannot
under slicing: deferring keeps every tick short, so a shard whose pass costs 55
ms for 100 clients shows healthy ticks and derives a 90-client cap, which fails.
Reported per shard: worst pass, the new `tick_us_per_client_p99`, `full_passes`,
`cap_derived`, `cap_honest`; the summary names a short shard with its numbers.

Receipts: a real 6x100 rung here (cap_derived 375,512,512,512,510,512 at p99
133,92,79,88,98,89, tick p99 4200 us, 0/3880 over) PASS; a real 1x100 rung (59
passes, 56 us/peer, cap 512); a replay of CI's own shape (worst pass 604, p99
healthy) PASS where the max-based estimator derives 82; the same real logs with
p99 patched to 900 still FAIL, naming shard_1. The plan job's "is the soak
owed" regex now also matches the harness support files it failed to name.
Gates: `test_shard_client_capacity` 38 legs, `--set smoke --set net` 80/0,
`--lint-sets` OK, tasks gate PASS. Report:
[labs/tasks/reports/T0G08Q-SYN-6515B_SOAK_CAP_P99.md](../../reports/T0G08Q-SYN-6515B_SOAK_CAP_P99.md).

PR #497 into `cairn`; changelog `changelog.d/497-soak-cap-p99.md`.
