# Mycelium Engine — cherry-pick vs adopt (2026-12-21)

Reviewed `stevepryde/mycelium-engine` (created 2026-11-19; 0 stars; Rust edition
2024, `wasm32-unknown-unknown`). Read: README, docs/README, specs/architecture,
specs/rendering-and-media, specs/ecs-and-hot-reload.

## What it actually is
An **AI-first Rust game engine on SGL (WebGPU)** -- not a 3D-iso renderer, a full
engine:
- **Render:** PBR, glTF/GLB + skeletal anim, DDGI (4-cascade), ray-traced shadows,
  TAA, decals, particles, water/ocean, WGSL hot-reload, **floating-origin
  chunk-aligned** (REN-2), per-frame upload budgets, pipeline precompilation (no
  shader hitch), Low/Med/High/Ultra presets.
- **ECS:** generational ids, `#[repr(C)]` value components (arena strings via
  SymbolId/AssetId/BlobId), **64 KiB CoW pages**, `<100us` snapshot of 100k
  entities, **`<1 ms` world fork**, **60 s rewind ring**, **BLAKE3 canonical world
  digest**, deterministic fixed-step with topological system order.
- **Agent-native:** MCP tools; screenshot from any camera (AgentView),
  pixel->source, **fork the live world and playtest many seeds**, replay
  deterministic **tapes**; **Director Mode** (Tab to pause/annotate/scrub 60 s).

## Verdict: CHERRY-PICK the ideas; do NOT adopt the engine (yet)
Mycelium is architecturally ahead of Godot on determinism, forks/replay and agent
tooling -- exactly the ideas worth stealing. But **adopting it wholesale is a full
Godot->Rust rewrite of Synmergia**: 1379 GDScript files, the .tres pipeline, the
globe/clipmap, combat/quest/economy/AI, the editor workflow -- months of work on a
1-month-old 0-star engine with no GUI editor. That is a bet-the-project risk, not
an optimization. Keep Godot; import mycelium's best patterns.

## Cherry-pick list (highest value first, mapped to Synmergia)
1. **Deterministic world digest + input tapes (ECS-9 + tapes).** THE one. 625
   tests, yet sim regressions slip through. A canonical BLAKE3 digest over (tick,
   rng, entity ids, authoritative bytes) + a recorded input tape replayed headless
   = a regression receipt that proves a sim change inert (or catches it).
2. **`<1 ms` world fork + fork-playtest (ECS-8).** We have the agent door
   (`/observe`, `/act`, `walk_to`); add "fork into a headless copy, playtest N
   seeds, discard" -- cheap because the state tree is content-hash keyed.
3. **Pipeline precompilation / no shader hitch (REN-8).** A first-cast shader
   compile mid-game is a visible hitch on web; precompile behind the load gate.
4. **Floating-origin discipline (REN-2).** A 20 km sphere is near float-precision
   limits; audit the clipmap against chunk-aligned origin shifts (distance jitter).
5. **AgentView (REN-1, D-13).** Our `/see` moves the player camera; mycelium
   captures from ANY camera without moving the player's view.
6. **`myce audit` spatial/NavMesh/lighting QA (CLI).** Package our probes as one
   `audit` verb (floating props, unreachable paths, lighting).

## The early-adopter / marketing play (honest)
Adopting the PATTERNS early is a real relationship asset: upstream issues/PRs with
measured case studies ("a 20 km spherical MMO adopted these two patterns; here is
what broke") earn backlinks and, per the owner's read, goodwill to shape their
extension system. **Posting publicly is outreach -- it needs the owner's explicit
go-ahead and their voice. Draft it; don't send it unasked.**

## Do this order
R0 measure (labs/OPTIMIZATION_NIGHT.md) -> cherry-pick 1 (digest + tapes) -> 2
(fork-playtest on the door) -> 3 (pipeline precompile) -> 4 (float-origin audit).
Each is gated by the same PerfReceipt so the delta is a number.
