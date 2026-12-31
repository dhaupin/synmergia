### Fixed

- **The mesh soak's client cap is measured over one full state pass (#497).**
  The `mesh soak (6x100 + wide)` job failed on `cairn` while every shard carried
  its 100 clients with a 4.1 ms tick p99 and zero ticks over the 50 ms budget:
  the cap was derived from a single tick's slice, so one scheduler hiccup (604
  us/peer) or one sliced tick's fixed overhead (600 us/peer) declared a healthy
  shard too small. The sample is now one complete pass -- bundle and broadcast
  summed over the ticks that carried it, over the clients it served -- and the
  cap is the p99 of those; `full_passes` and the worst pass are reported beside
  it. A shard whose pass does not fit its own client count still fails. The plan
  job also counts the harness's support files (`mesh_shard.gd`,
  `mesh_coordinator.gd`, `nm_scale_client.gd`) as soaking paths, so a change to
  the measurement runs the soak. T0G08Q-SYN-6515B.
