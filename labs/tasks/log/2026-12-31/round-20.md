# Baseline + triage (2026-12-21, `cairn`)

BASELINE before the lanes restart:
- **Bill:** `web/game.pck` **24.4 MB** (still bundles the ~6.7 MB terrain) +
  `game.wasm` **38.8 MB** (served from R2). Page payload ~63 MB, and the **wasm
  is 61% of it**. After #342's terrain exclude (rebuild): pck ~17.7 MB, payload
  ~57 MB.
- **Tests:** 625 `test_*.gd` on disk; `smoke` = 22 names, 22/0 green.
- **Fixed on cairn this round** (close on PR merge): #342 terrain stream (T062),
  #338 parse-gate regression (T063), #343 changelog.d fragments (T064).

TRIAGE (open):
- **PERF/BILL (our lane):**
  - **#336 wasm 38.8 MB -- the elephant, and the EASIEST big win.** Cloudflare
    does NOT auto-compress `application/wasm`, so pre-compress `game.wasm` to
    brotli and serve it with `Content-Encoding: br` from
    `functions/game/game.wasm.js` (upload `game.wasm.br` beside it). Browsers
    decompress transparently; Godot's loader is unchanged. ~4x smaller download,
    **no engine rebuild / templates needed** -- do this first.
  - #196 model LOD (draw calls): decimation `_lod1`/`_lod2` + `PropLayer`
    distance pick; LOD distances in `ModelData`. Refactor lane (needs the model
    pipeline).
  - #337 gltfpack 1.3 -> newer (meshopt) could shrink the 4.53 MB GLBs.
- **TERRAIN (paused):** #341 -- 23 per-instance detail builders / near-cull.
- **MODEL (paused):** #339 webp-external GLB, #195 pipeline script, #194 player
  bodies, #193 25 enemy GLBs.
- **CONTENT:** #328 world round 15 (biome zones, horde XP).
- **INFRA/CI:** #309 dependabot->staging, #293 fleet /web, #292 eyestruct bump,
  #98 certbot, #318 T###-LANE keys.

REFACTOR LANES proposed (after the lanes restart): (1) **#336 wasm brotli**
(easy, biggest, no templates) -- start here; (2) #196 model LOD; (3) #337
gltfpack bump.

**CORRECTION (2026-12-21, after probing `synmergia.pages.dev`):** the **wasm is
ALREADY brotli-compressed by Cloudflare's edge** (`content-encoding: br`,
weak ETag) -- so #336's "38.8 MB" is R2/raw size, **not the download**. The
**pck is the uncompressed one**: `application/octet-stream` gets no edge
compression (strong ETag, no content-encoding) -> **24.4 MB raw -> 21.8 MB
brotli (-3.8 MB, 14%)**. Implemented (T065): `game.pck.js` serves
`game.pck.br` (Content-Encoding: br) on a full GET, Range stays raw; `web-ci`
brotli-compresses + uploads it. **Real lever order: #342 terrain out (-6.7 MB)
> pck brotli (-3.8 MB) >> wasm (already done).**
