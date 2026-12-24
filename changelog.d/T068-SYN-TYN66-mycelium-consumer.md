### Added
- `srv/mycelium/`: synmergia's first consumer of the mycelium vector store.
  A stdlib `/srv` client, a cross-repo parity test (Rust top-k == the Python
  reader), and a benchmark that drove mycelium's `search_batch` and decoded
  snapshot cache: 20k x 64, `search` p50 3.74 ms (267 q/s), `search_batch`
  339 q/s, numpy baseline 236 q/s.
