# Next lane: stream models + audio from R2 (the #336 bill, continued)

**Primitives PROVEN** (`test_asset_stream_loaders`, smoke): `GLTFDocument.append_from_buffer`
-> `generate_scene` builds a shipped GLB's `Node3D` from **bytes** (err 0, 1
mesh), and `AudioStreamWAV.load_from_buffer` parses a shipped WAV (0.05 s). Both
reject garbage. So streaming the two biggest streamable chunks is feasible -- the
work is the wiring, not the primitive.

**MODELS (4.53 MB, ~5 load sites):** add `ModelStreamer.node_for(model) -> Node`
-- native `load(asset_path).instantiate()`; web = a placeholder `Node3D` + async
`HTTPRequest` of `/game/models?m=<path>` -> `GLTFDocument` -> swap children in
place (keep the placeholder's identity so a caller's ref stays valid; guard
`is_instance_valid` so a swap never lands after the body is freed). Route the 5
sites through it: `npc_entity._mount_model`, `player_body_model`, `marker_body`,
`gear_mount`, `inventory_component` gear visuals. Plus `functions/game/models.js`
(allow-list `data/models/*.glb`), web preset exclude `data/models/*`, vite copy
for the bundled fallback, `web-ci` upload. Risk: bones/animations must survive
the swap.

**AUDIO (2.98 MB):** `AudioService.ensure_initialized` loads every sound
synchronously today; on web fetch `/game/audio?s=<name>` ->
`AudioStreamWAV.load_from_buffer` into the caches (a `play()` before the fetch
lands is a by-name miss, never a crash). `functions/game/audio.js`, exclude
`audio/*`, vite copy, web-ci upload. Needs a real audio device to verify (none
in CI/sandbox).

**Lever order once done:** pck 24.4 -> ~10 MB (terrain 6.7 + models 4.5 + audio
3.0 out, then pck brotli -14%).
