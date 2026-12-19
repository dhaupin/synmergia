# PRD -- Lane D: Asset / Art Pipeline (modeling, textures, GPU generation)

> **Status:** SCOPED 2026-11-06; round 15 (2026-12-19) wired the Colab rig:
> the TripoSR image-to-3D adapter, the diffusers text-to-image helper, the
> batch job runner, the Colab notebook and the CPU selftest are implemented.
> Follow-up (2026-12-19) added the push-a-job queue (`colab_poll.py` on the
> `gpu-jobs` branch + `queue_submit.py`), CPU-tested against a local bare
> remote. Still GPU-unproven: no weights have been run from the sandbox
> (no GPU). TRELLIS / Hunyuan3D-2 / InstantMesh stay honest hooks that raise.
>
> **Current model state:** the seven GLBs under `game/data/models/` each have
> a `ModelData` record and resolve through `DataService`. The route through
> `game/data` is the contract.
>
> **Law it obeys:** `labs/prd-3d-pipeline.md` (the pipeline law),
> `labs/prd-models.md` (the ModelData record and registry),
> `DEPLOY-GPU.md` (the GPU surface + artifact contract), and the locked
> decisions in `labs/prd-spherical-mvp.md` sec 2.5/2.6 (no resource
> packs; Blender MCP NOT adopted).

## 1. What Lane D is

Lane D is the asset lane: it turns a reference (concept art, a prompt, a
description) into a shipped `.glb` (or texture) in `game/data/models/`, and it
runs for a LONG time -- model generation and Blender batch exports are
minutes-to-hours. That unbounded runtime is exactly why it is its own
lane: it must never block the code lanes (A/B/C).

## 2. The two halves (CPU vs GPU)

| Half | Runs on | Tools | Must work with no GPU? |
|---|---|---|---|
| Deterministic: rig, UV, export, import, probes | CPU (the sandbox) | Blender + `scripts/gen_*_model.py` + `model_export_lib.py` | **YES** -- this is the proven path and the floor |
| Neural: image-to-3D, text-to-image, texture diffusion | GPU surface | `scripts/gpu/` + a suite | No -- it is an ACCELERATOR, not a dependency |

The CPU path is the contract. The GPU path only adds generation muscle;
if the GPU box is gone tomorrow, every committed asset still imports and
every probe still passes.

## 3. The GPU surface (Colab first)

Provisioning + the artifact contract live in `DEPLOY-GPU.md`. Summary:

- **First provider: Google Colab** (free T4; zero setup). Ephemeral --
  re-run `scripts/gpu/setup_gpu_env.sh` each session.
- **Later: RunPod / Vast / Lambda / cloud** -- same script, same contract.
  The script IS the interface.
- **Artifacts** flow `game/data/art/src/` (references, tracked) -> GPU -> `game/data/art/out/`
  (scratch, gitignored) -> `game/data/models/<family>/<data_id>.glb` (tracked).

## 4. The suites (what to reach for)

Image-to-3D: **TripoSR** (fast, ~6-8 GB), **InstantMesh** (~8 GB),
**Stable Fast 3D** (~7 GB), **TRELLIS** (~16 GB), **Hunyuan3D-2**
(~16-24 GB), **DreamGaussian** (~8 GB). Text-to-image: **SDXL**, **Flux**.

Rule: cheapest suite that clears the quality bar. TripoSR/InstantMesh to
iterate; TRELLIS/Hunyuan3D for hero assets.

## 5. What is shipped vs what is a hook

SHIPPED (works today, no GPU needed to verify):
- `DEPLOY-GPU.md` -- the provider-agnostic guide (Colab worked path).
- `scripts/gpu/README.md` -- the human steps, per-file status and
  troubleshooting.
- `scripts/gpu/setup_gpu_env.sh` -- provisioning (flags, dry-run,
  idempotent; mirrors `setup-dev.sh`). Round 15 added `--with-triposr`
  (TripoSR has no setup.py, so it clones to
  `${SYN_TRIPOSR_DIR:-$HOME/.cache/synmergia/TripoSR}` and installs its
  runtime deps). `bash -n` clean; dry-run verified.
- `scripts/gpu/gpu_smoke_test.sh` -- the box-ready proof.
- `scripts/gpu/gen_from_image.py` -- the image-to-3D helper. **The
  `--normalize` path is CPU-only and needs only trimesh**: it scales a
  mesh to a target height, drops it to base-at-origin, centers X/Z, and
  writes `game/data/models/<name>.glb` (or `--out`); move it into its
  family directory before committing. Imports are lazy, so `--help` works
  without torch/trimesh. **`--suite triposr` is wired end to end** against
  TripoSR's real API (`TSR.from_pretrained` -> background removal ->
  `model([image])` -> `extract_mesh`), with an actionable error when the
  suite or CUDA is missing. Scratch default fixed to
  `game/data/art/out/` (was `art/out/`, which nothing ignored).
- `scripts/gpu/gen_from_text.py` -- text-to-image reference generator
  (diffusers `AutoPipelineForText2Image`; SD-Turbo default: 1 step,
  guidance 0.0; SDXL via `--model`); writes a PNG into the tracked
  `game/data/art/src/<name>.png`.
- `scripts/gpu/run_jobs.py` + `scripts/gpu/jobs.example.json` -- batch
  job runner (kinds `text`, `image`, `normalize`) with schema validation,
  `--validate-only`, `--dry-run`, and a `manifest.json` row per job;
  exit non-zero on any failed job.
- `scripts/gpu/colab_poll.py` -- Colab-side queue worker. Polls branch
  `gpu-jobs` every 20 s, stages `queue/inputs/` (reference PNGs uploaded
  with the batch) into the checkout so image jobs can use
  `"image": "queue/inputs/<name>.png"` without committing them to `cairn`,
  runs `queue/inbox/<batch>.json` through `run_jobs.py` (text -> PNG,
  image -> TripoSR -> normalized GLB, normalize), commits `queue/done/`,
  `queue/outbox/<batch>.json` (status, per-job rows, errors, staged
  inputs, artifacts, GPU name) and `queue/artifacts/<batch>/...`, and
  pushes back with retry/rebase. `--once` = one sweep; `--jobs FILE` =
  local one-shot; `--max-minutes` bounds a session. The GitHub token
  reaches git only through a `GIT_ASKPASS` helper (`SYN_GIT_TOKEN` env),
  never a remote URL or log.
- `scripts/gpu/queue_submit.py` -- CPU-side submit helper: validates a job
  file, uploads `--image <path>` reference PNGs to `queue/inputs/<name>.png`
  (PNG magic + slug checked), writes `queue/inbox/<batch>.json` on
  `gpu-jobs`, commits and pushes from a throwaway queue clone; refuses
  duplicate batch ids, missing referenced inputs and conflicting input
  content.
- `scripts/gpu/synmergia_colab.ipynb` -- nbformat 4 Colab notebook:
  secrets via `google.colab.userdata` (`HF_TOKEN`, `GITHUB_TOKEN`),
  clone/update the repo, provision `--with-triposr --with-diffusion`, smoke
  test, queue worker cell (Option A, long-running), manual one-shot +
  zip/download (Option B, Drive copy when mounted), and the CPU
  landing/verification steps.
- `scripts/gpu/selftest.py` -- CPU-only selftest of the rig (lazy imports,
  notebook structure, job schema, missing-suite error messages, shell
  syntax, provisioning dry-run, queue protocol against a temporary local
  bare git remote, including reference PNG upload to `queue/inputs/`):
  75 checks, all passing in the sandbox.
- `game/data/art/src/` (tracked) + `game/data/art/out/` (gitignored).

HOOKS (need a real GPU box to fill in):
- `_suite_trellis`, `_suite_hunyuan` and `_suite_instantmesh` in
  `gen_from_image.py` still raise an actionable install message -- **never
  a silent fake**. Filling them in is a GPU-box task.
- GPU-unproven (code written to the documented model APIs, no weights run
  here): the TripoSR adapter, `gen_from_text.py`, and the Colab notebook
  cells. The first Colab run is the proof.

## 6. The receipt

An asset is DONE when, on CPU:
1. `sh ./scripts/blender_smoke_test.sh` passes (chain healthy),
2. `tests/test_data_naming_lint.gd` passes (filename == data id, no
   phantom `.tres` refs),
3. the in-engine probe sees the mesh + skeleton + clips
   (`probe_blacksmith_model.gd` shape).
"Looks good in the render" is not a receipt.

## 7. Next steps

1. On a Colab box: open `scripts/gpu/synmergia_colab.ipynb` (T4 GPU), add
   the `HF_TOKEN` and `GITHUB_TOKEN` Colab Secrets, run cells 1-5, start
   the queue worker cell, then submit a first batch with
   `queue_submit.py` and land the first real reference PNG + TripoSR `.glb`;
   move any per-suite quirk into `scripts/gpu/README.md`.
2. Wire TRELLIS / Hunyuan3D-2 when a T4 is too small for the hero assets.
3. Decide the first real asset to generate with the rig (a mount? a
   biome landmark?).
