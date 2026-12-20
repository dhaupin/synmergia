# T011-SYN-5KYFQ -- the performance baseline

Task key: T011-SYN-5KYFQ

T009 put the perf probes in `[perf]`; this round records the baseline they
measure, and confirms that #329 (`probe_world_perf` 0 chunks / 0 batches) is
fixed by T007's world CI gate round.

## The world draw bill (`probe_world_perf`, 2026-12-20, Godot 4.7.2 headless)

- chunk derive **COLD 41.8 ms/chunk** (12 samples); **WARM 11.00 ms/chunk**.
- P2: the first chunk streams after **36 updates** (the 1200-update pump is
  bounded; a loaded runner used to build 0).
- near set (1 chunk): **41 nodes, 16 MeshInstance3D, 11 MultiMesh (7092
  instances), 8 unique materials**.
- **41.0 nodes/chunk** (budget 60); **8 materials** (budget 70).
- families: Wildflower/WildflowerStem 3457 instances each (batched), Stones
  141, Tufts 12, Berries 6; the only individual meshes are Limbs 4 and
  `@MeshInstance3D@` 12.
- rock field: 21 rocks + 0 scree in ONE batch; 0 loose rock nodes.
- `probe_world_perf`: PASS. **#329 is fixed by T007.**

## The other instruments

- `probe_clipmap`: G5 no per-tick hitch > 8 ms after warm; the round-15
  trials [29, 37, 35] ms; 38 PASS.
- `TickService`: `phase1_input` / `phase2_world` / `phase3_reroot` /
  `phase4_emit` are emitted on `tick_completed`; `Sync=0` in the headless
  single-player boot.
- `A11yService.surface_rows`: 54 us/observe after the prune (round 111).
- `test_room_render_scope`: 22 s (the room's own floor/boss/HUD, headless).
- Web: `game.wasm` ~25 MB, `game.pck` ~9 MB (R2; a local clone carries only
  the hash); the model records land ~41.9 s after ready; `IDENTITY_WINDOW_S`
  120. The loading overlay has a 700 ms floor so a fast load reads as
  intentional.
- The CI: smoke <= 90 s; `[all]` 768 names; `[all-heavy]` 777; the nightly
  `all-heavy` runs in two groups.

## The next performance work

1. **The draw bill**: the 12 individual `MeshInstance3D` in a near chunk
   (Limbs / `@MeshInstance3D@`) are the only unbatched families; a batch or a
   family LOD is the first candidate.
2. **The web boot**: the 41.9 s model-record wait and the 25 MB wasm.
3. **The server tick**: the phase timings on a populated world.
4. **The room**: the 7+ GB live saturation (#325).
