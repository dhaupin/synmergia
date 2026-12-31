### Fixed

- **The mesh soak's client cap reads a percentile, not the worst tick (#497).**
  The `mesh soak (6x100 + wide)` job failed on `cairn` while every shard carried
  its 100 clients with a 4.1 ms tick p99 and zero ticks over the 50 ms budget:
  the cap was derived from the single worst full-load per-client sample, so one
  scheduler hiccup on a shared runner (604 us/peer) declared a healthy shard
  too small. The cap now reads the p99 of those samples (fixed memory, T157's
  law) and reports the worst sample beside it; a shard below its own derived cap
  is still a failure. The plan job also counts the harness's support files
  (`mesh_shard.gd`, `mesh_coordinator.gd`, `nm_scale_client.gd`) as soaking
  paths, so a change to the measurement runs the soak. T0G08Q-SYN-6515B.
