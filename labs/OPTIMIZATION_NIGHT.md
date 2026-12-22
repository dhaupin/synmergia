# Optimization night: the 10,000-ft review + round system

Fresh eyes, measured evidence, no guesses. Every claim below was probed on
`cairn` on 2026-12-21; every round is gated by a test or a probe so it cannot
"succeed" without a receipt. Run the rounds top to bottom; each is one sitting.

## The stack at 10,000 ft

    browser (wasm)  ->  Godot 4.7.2 (threaded wasm, Compatibility renderer)
      |  engine: 38.8 MB wasm (CF-brotli ~9.8 MB wire; COMPILE is the boot cost)
      |  content: 24.4 MB game.pck (terrain/models/audio/scripts) + streamed tiles
      |  render: clipmap terrain (budgeted 4 ms/frame) + MultiMesh props + actor GLBs
      |  logic: 1379 scripts, 113 autoloads, 96 _process tickers
      v  authoritative server (frames/state tree) -- not the web bill

We are optimizing THREE budgets, in this order of pain: **time-to-playable**
(download + wasm compile), **steady-state fps** (draw calls + fill + VRAM), and
**memory** (wasm heap + texture VRAM). Keep them separate; a win in one is not a
win in another.

## Evidence ledger (measured, 2026-12-21)

- Bill: pck **24.4 MB** raw (octet-stream -> CF does NOT compress; we added pck
  brotli, -3.8 MB). wasm **38.8 MB** raw, **CF edge-brotli (~9.8 MB wire)**.
- Content: glb **4.5 MB** (72), wav **3.0 MB** (20), terrain 512 tiles ~6.7 MB;
  scripts 1379; autoloads **113**; `_process` tickers **96**, `_physics_process`
  13.
- Terrain: fully MEMOIZED (sector caches) + clipmap builds on a **4 ms/frame**
  budget. Props are **MultiMesh-batched** near + far. Physics **60 Hz**.
- Per-frame tree walks in tick funcs: **~0** (all event-driven). Per-frame string
  rebuilds: avoided (2 Hz accumulators). => the micro-CPU is already tuned
  (91 prior perf rounds). Do NOT spend rounds here.

## Bottleneck ranking (impact x confidence / risk)

**T1 -- biggest, real, measurable**
1. **Time-to-playable = wasm COMPILE + pck download.** The 38.8 MB threaded wasm
   is ~9.8 MB on the wire but still a large compile; the 24.4 MB pck streams raw.
   Terrain is out (done); **models 4.5 MB + audio 3.0 MB are the next chunks**
   (primitives PROVEN: GLTFDocument + AudioStreamWAV.load_from_buffer).
2. **113 autoloads.** Every one is a Node built at boot and held for the session
   -- boot order fragility, memory, coupling. Most are lazily usable; few are
   boot-critical. A service audit is the single biggest *architectural* win.
3. **Draw calls at scale.** Props batch (good); **actors do not** -- each enemy /
   NPC / animal is its own GLB scene => one+ draw per actor. Hundreds of actors =
   hundreds of draws. #196 LOD cuts vertices AND enables instancing/merging.
4. **Texture VRAM ~20 MB, uncompressed-ish** (15 x 512x512 RGBA + mips). VRAM
   compression is blocked only by the untracked `*.import`; a deterministic
   reimport unblocks ~65% VRAM and less bandwidth.

**T2 -- structural quality (enables T1)**
5. **Monoliths**: terrain_gen 191 KB, prop_layer 185 KB, globe_world 142 KB,
   globe_player 135 KB. Hard to test in isolation; every perf change risks a
   regression the 625-test suite may not catch quickly.
6. **Threading gap**: threads are ON, but chunk/prop generation still runs on the
   main thread under a 4 ms budget. WorkerThreadPool for the pure-math gen would
   cut frame-time spikes and pop-in.
7. **`.import` untracked**: non-reproducible imports + blocks (4). Track it (or
   add a `reimport --check` gate) -- a reproducibility fix that unblocks perf.

**T3 -- correctness / velocity**
8. 625 tests: CI wall-clock. Group + cache the boot.
9. Model/audio streaming wiring (the foundation is proven; do the 5 sites + the
   AudioService async preload).

## The round system (one sitting each; measure -> change -> re-measure -> gate)

**R0 -- MEASURE (do this first; it gates every other round).**
Build a `PerfReceipt` probe that reports, headless AND in-browser: boot ms,
first-frame ms, steady frame ms p50/p99, **draw calls**, primitives, VRAM MB,
wasm heap MB, pck/wasm wire bytes. Land it as `test_perf_receipt` (headless
budget of the numbers it CAN see: draw calls from a real globe scene, VRAM from
`RenderingServer`) + a `play.mjs`-driven browser read. Without this, no round is
provable. Gate: the probe prints a stable table.

**R1 -- finish the LOAD bill.**
- Models: `ModelStreamer.node_for(model)` (native load / web fetch+GLTFDocument+
  in-place swap), route the 5 sites (npc_entity, player_body_model, marker_body,
  gear_mount, inventory_component); `functions/game/models.js`; web preset
  exclude `data/models/*`; vite copy; web-ci upload. Gate: `test_asset_stream_loaders`
  (already green) + a scene test that a streamed model instantiates.
- Audio: `AudioService.ensure_initialized` fetch-on-web into the caches;
  `functions/game/audio.js`; exclude `audio/*`. Gate: `test_audio_service`
  (structural) + a device check by the owner.
- wasm: trim the export template (drop unused GDExtensions/modules if the build
  allows) -- needs export templates; measure wire + compile before/after.
Expected: pck 24.4 -> ~10 MB; wasm wire stays ~9.8 MB. Time-to-playable down.

**R2 -- autoload audit (biggest architecture win).**
Classify all 113: BOOT-CRITICAL / LAZY / DEAD / MERGEABLE. Convert LAZY services
to on-first-use (the `load()` + `has_method` door the HUD already uses); delete
DEAD; merge one-concept pairs. Gate: `test_autoload_audit` (already exists) +
R0 boot/memory delta. Expected: fewer boot Nodes, less memory, clearer order.

**R3 -- actor draw calls.**
#196 decimation -> `_lod1`/`_lod2` in `ModelData` (fields already exist!) +
`PropLayer`-style distance pick for actors; batch same-model actors with
MultiMesh where they share a model (crowds/wildlife herds). Gate: R0 draw-call
count on a crowded scene. Expected: draw calls down with actor count.

**R4 -- VRAM / the .import policy.**
Track `*.import` (or a `reimport --check` reproducibility gate), then enable
VRAM compression (BC/ETC2) on the 512 terrains + model textures. Keep the 512
contract (size unchanged, format changes). Gate: `test_terrain_splat_skin`
(512) + R0 VRAM MB. Expected: ~-65% texture VRAM.

**R5 -- threaded generation.**
Move the pure-math chunk/prop gen to `WorkerThreadPool`; keep the node insert on
the main thread. Gate: R0 frame p99 on a teleport + `test_prop_ground_agreement`
/ terrain tests. Expected: p99 frame time down, pop-in smoother.

**R6 -- monolith split (quality).**
terrain_gen / prop_layer into focused modules with their own tests. No behavior
change; gate is the existing suites staying green. Expected: faster future rounds.

**R7 -- CI velocity.**
Group the 625 tests, cache the boot (warm `.godot`), trim wall-clock. Gate: the
runner's own timing.

## Do NOT touch (evidence-backed; a round spent here is wasted)
- Per-frame tree walks (0 in tick funcs), per-frame string rebuilds (accumulated),
  clipmap budget (4 ms), prop batching (MultiMesh), physics tick (60 Hz sane).

## How to run a round
1. R0 receipt BEFORE (save the table to the round's note).
2. Make the change minimal + focused.
3. R0 receipt AFTER; the delta is the receipt (numbers, not vibes).
4. Gate: the named test/probe green; the 512/contract laws intact.
5. Commit one round per commit; fold a changelog.d fragment; the TASKS board
   records the delta.
