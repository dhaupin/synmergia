# Synmergia GPU rig (Lane D asset generation)

Everything on this page is the **GPU surface**: image-to-3D and text-to-image
model generation for concept references and raw meshes. The CPU pipeline
(Blender rig/export, Godot import, data lint, probes) is unchanged and stays
the contract. Read [`DEPLOY-GPU.md`](../../DEPLOY-GPU.md) sec 2 first: the
artifact contract is locked.

## What is wired today

| Piece | File | Status |
|---|---|---|
| Provisioning (torch check, blender, suites) | `setup_gpu_env.sh` --with-triposr/--with-trellis/--with-hunyuan/--with-diffusion | SHIPPED, dry-run verified here |
| GPU box smoke test | `gpu_smoke_test.sh` | SHIPPED, needs a real GPU box |
| Text-to-image reference (SD-Turbo or SDXL via diffusers) | `gen_from_text.py` | WIRED, GPU-unproven |
| Image-to-3D: TripoSR | `gen_from_image.py --suite triposr` | WIRED end to end, GPU-unproven |
| Image-to-3D: TRELLIS / Hunyuan3D-2 / InstantMesh | `gen_from_image.py --suite ...` | honest hooks (raise with install hint) |
| Normalize a raw mesh to the contract (CPU, trimesh) | `gen_from_image.py --normalize` | PROVEN on CPU |
| Batch flow (text -> image -> normalize + manifest) | `run_jobs.py` + `jobs.example.json` | WIRED, validator tested here |
| Queue worker: poll branch `gpu-jobs`, run, push results back | `colab_poll.py` | CPU-tested against a local bare git remote, GPU-unproven |
| Queue submit helper (CPU side) | `queue_submit.py` | CPU-tested |
| Google Colab notebook (queue worker + manual one-shot) | `synmergia_colab.ipynb` | SHIPPED, GPU-unproven |
| CPU-only selftest of the rig | `selftest.py` | PROVEN: `python3 scripts/gpu/selftest.py` (75 checks) |

"GPU-unproven" means the code calls the real documented model APIs
(TripoSR `TSR.from_pretrained` -> `model([image])` -> `extract_mesh`; diffusers
`AutoPipelineForText2Image`), but no weights have been run from this sandbox
(it has no GPU, no torch and no diffusers). The first Colab run is the proof.

## Queue workflow (option 1): push a job file, get results back

The queue lives on a dedicated git branch `gpu-jobs` (never merged into
`cairn`). The CPU side -- the assistant or you -- only pushes a small JSON
file; the Colab worker runs it and pushes the results back to the same branch.

```text
CPU side (assistant / you)                  Colab worker (colab_poll.py)
  queue_submit.py --jobs X --batch id  --->  pulls gpu-jobs every 20 s
  pushes queue/inbox/id.json                 runs it with run_jobs.py
                                             commits queue/outbox/id.json
                                             commits queue/artifacts/id/...
  fetch gpu-jobs, verify + land  <---        pushes results back
```

Layout on branch `gpu-jobs`:

| Path | Meaning |
|---|---|
| `queue/inbox/<batch>.json` | job file waiting to run (`run_jobs.py` schema) |
| `queue/inputs/<name>.png` | your own reference PNGs, uploaded with the batch |
| `queue/done/<batch>.json` | the same file after the batch ran (never runs twice) |
| `queue/outbox/<batch>.json` | status `ok` / `failed` / `invalid`, per-job rows, error text, artifact list, GPU name |
| `queue/artifacts/<batch>/src/<name>.png` | generated reference image |
| `queue/artifacts/<batch>/out/<name>.glb` | normalized mesh (base at origin, +Y up, 1 m) |
| `queue/artifacts/<batch>/out/manifest_<batch>.json` | the run manifest |
| `queue/inputs/<name>.png` | your own reference PNG shipped with the batch |

A batch is one JSON job list. It can mix image generation and 3D generation:
a `text` job writes `game/data/art/src/<name>.png` and the next `image` job
(`suite: "triposr"`) turns that PNG into a normalized GLB. You can also bring
your own reference PNG: upload it with the batch (`--image`) and point the
`image` job at `queue/inputs/<name>.png`. The worker copies `queue/inputs/`
into the Colab checkout before the batch runs, so the reference never has to
be committed to `cairn`. Example (`scripts/gpu/jobs.example.json` shows all
three kinds):

```json
{
  "jobs": [
    {"kind": "text", "name": "enemy_wolf", "seed": 11,
     "prompt": "a lean grey wolf standing in profile, full body, plain light grey studio background, game concept art, clean silhouette, no text"},
    {"kind": "image", "suite": "triposr", "name": "enemy_wolf",
     "image": "game/data/art/src/enemy_wolf.png", "height": 1.2}
  ]
}
```

CPU side:

Own reference PNG batch (`--image` uploads it to `queue/inputs/`):

```json
{
  "jobs": [
    {"kind": "image", "suite": "triposr", "name": "enemy_wolf",
     "image": "queue/inputs/wolf_ref.png", "height": 1.2}
  ]
}
```

CPU side:

```bash
# validate first (no GPU, no git needed)
python3 scripts/gpu/queue_submit.py --jobs my_batch.json --batch wolf_01 --dry-run

# push the batch to branch gpu-jobs (uses your git credentials / GITHUB_TOKEN)
python3 scripts/gpu/queue_submit.py --jobs my_batch.json --batch wolf_01

# push a batch with your own reference PNG (repeat --image per file)
python3 scripts/gpu/queue_submit.py --jobs wolf_ref.json --batch wolf_ref_01 \
  --image art/wolf_ref.png

# read the result back (batch id wolf_01)
git fetch origin gpu-jobs
git show origin/gpu-jobs:queue/outbox/wolf_01.json
git show origin/gpu-jobs:queue/artifacts/wolf_01/src/enemy_wolf.png > game/data/art/src/enemy_wolf.png
git show origin/gpu-jobs:queue/artifacts/wolf_01/out/enemy_wolf.glb > game/data/models/enemies/enemy_wolf.glb
```

Batch ids are slugs and are unique: the helper refuses an id that is already
in `queue/inbox/` or `queue/done/`. A file pushed by hand to
`queue/inbox/<id>.json` works too; the worker records an invalid file as
status `invalid` in the outbox and moves it to `queue/done/` instead of
looping on it. Reference uploads are checked before anything is pushed: the
file must be a real PNG, an `image` job that points at `queue/inputs/<name>`
must have that file uploaded (or already on the branch), and an existing
input with different bytes under the same name is refused (rename the file).
After you land the artifacts on `cairn`, delete the batch's files from
`gpu-jobs` to keep the branch light.

## Human steps: one-time Colab setup, then start the worker

1. Open <https://colab.research.google.com> and sign in with your Google
   account.
2. Create or open a notebook: **File > Upload notebook** and choose
   `scripts/gpu/synmergia_colab.ipynb` from this repo (or **File > Open
   notebook > GitHub** and pick `dhaupin/synmergia`, path
   `scripts/gpu/synmergia_colab.ipynb`, branch `cairn`).
3. **Runtime > Change runtime type** -> Hardware accelerator: **T4 GPU** ->
   Save. T4 (16 GB VRAM) is enough for TripoSR (~6-8 GB) and SD-Turbo
   (~4-8 GB). L4 / A100 are fine too if your plan offers them.
4. Click the key icon (Secrets) and add two secrets (never paste a token into
   a cell):
   - `HF_TOKEN` - Hugging Face read token for gated model weights
     (`stabilityai/sd-turbo`, `stabilityai/TripoSR`).
   - `GITHUB_TOKEN` - GitHub fine-grained PAT with **Contents: read and
     write** on `dhaupin/synmergia`, so the worker can push results back.
5. Run cells 1 to 5 top to bottom:
   - secrets cell (reads `google.colab.userdata`, guarded);
   - clone cell (clones `https://github.com/dhaupin/synmergia.git` into
     `/content/synmergia` and checks out `cairn`; set the env var
     `SYN_REPO_BRANCH` before running to use another branch);
   - provisioning cell: `bash scripts/gpu/setup_gpu_env.sh --with-triposr
     --with-diffusion` (first run takes a few minutes: clones TripoSR to
     `~/.cache/synmergia/TripoSR` and pip-installs torchmcubes/rembg/diffusers);
   - smoke cell: `bash scripts/gpu/gpu_smoke_test.sh` (CUDA visible + Blender
     exports a cube).
6. Start the **queue worker** cell (Option A) last and leave it running. Do
   not use **Runtime > Run all** with this notebook: the worker cell is
   long-running. It polls `gpu-jobs` every 20 s and prints a line for every
   batch it runs. The VM is ephemeral: on a new session re-run cells 1-5 and
   start the worker again. Keep the browser tab open (free tier disconnects on
   idle and has a ~12 h session cap; paid tiers allow longer).
7. Add jobs whenever you want by pushing a file to `gpu-jobs` (assistant or
   `queue_submit.py`). The worker picks it up within 20 s and pushes results
   back. Stop the cell (or let `--max-minutes 600` expire) to end the worker.
8. Back on the CPU box, read `queue/outbox/<batch>.json`, fetch the
   artifacts, and land the asset:
   1. copy the generated reference PNG to `game/data/art/src/<name>.png`
      (tracked source);
   2. copy the normalized GLB to its family directory with the data id name:
      `game/data/models/<family>/<data_id>.glb` (for example
      `game/data/models/enemies/enemy_wolf.glb`);
   3. add or update the `ModelData` record
      `game/data/models/<family>/<data_id>.tres` (the `.glb` file name must
      equal the record id);
   4. verify on CPU: `bash scripts/blender_smoke_test.sh`, then the data lint
      (`test_data_naming_lint` in the Godot test runner) and the in-engine
      probe for that family (for example `probe_blacksmith_model`);
   5. commit the `.glb`, `.tres` and reference PNG. Never commit
      `game/data/art/out/` (gitignored scratch).

**Option B (manual, no queue):** cells 6 and 7 run
`scripts/gpu/jobs.example.json` inside the VM and zip `game/data/art/` to
`synmergia_out.zip` for download (plus a Drive copy when Drive is mounted).
Use this to test a local job file without push access.

## Cheat sheet (what the cells run)

```bash
# provision (Colab, once per session -- the VM is ephemeral)
bash scripts/gpu/setup_gpu_env.sh --with-triposr --with-diffusion
bash scripts/gpu/gpu_smoke_test.sh

# queue worker on Colab (leave it running)
python3 scripts/gpu/colab_poll.py --remote https://github.com/dhaupin/synmergia.git \
  --branch gpu-jobs --queue-dir /content/synmergia_queue --poll-seconds 20 --max-minutes 600

# one sweep only (handy for tests), or one local job file without the queue
python3 scripts/gpu/colab_poll.py --once
python3 scripts/gpu/colab_poll.py --jobs scripts/gpu/jobs.example.json

# CPU side: submit a batch / with a reference PNG / validate only
python3 scripts/gpu/queue_submit.py --jobs scripts/gpu/jobs.example.json --batch wolf_01
python3 scripts/gpu/queue_submit.py --jobs wolf_ref.json --batch wolf_ref_01 --image art/wolf_ref.png
python3 scripts/gpu/queue_submit.py --jobs scripts/gpu/jobs.example.json --batch wolf_01 --dry-run

# one prompt -> reference PNG
python3 scripts/gpu/gen_from_text.py --prompt "a lean grey wolf, full body, \
  plain light grey background, concept art" --name enemy_wolf --seed 11

# one reference -> raw mesh -> contract-normalized GLB (GPU)
python3 scripts/gpu/gen_from_image.py --suite triposr \
  --image game/data/art/src/enemy_wolf.png --name enemy_wolf --height 1.2 \
  --out game/data/art/out/enemy_wolf.glb

# the whole flow from a job list (inside the GPU box)
python3 scripts/gpu/run_jobs.py --jobs scripts/gpu/jobs.example.json

# CPU-only: validate a job file / fix an existing mesh
python3 scripts/gpu/run_jobs.py --jobs scripts/gpu/jobs.example.json --validate-only
python3 scripts/gpu/gen_from_image.py --normalize game/data/art/out/enemy_wolf_raw.glb \
  --name enemy_wolf_alt --height 1.2 --out game/data/art/out/enemy_wolf_alt.glb

# CPU-only selftest of this rig (no GPU, no torch needed; includes the queue
# protocol test against a temporary local bare git remote)
python3 scripts/gpu/selftest.py
```

## Expectations and limits

- **Free Colab**: ~12 h session cap, disconnects on idle, VM wiped between
  sessions. Re-run provisioning every session. Paid L4/A100 tiers give more
  VRAM for TRELLIS/Hunyuan3D later.
- **TripoSR**: ~6-8 GB VRAM, a few seconds per image on a T4 (first call
  downloads the `stabilityai/TripoSR` weights). Output is a single un-rigged
  mesh; rigging/animation still goes through the CPU Blender generators or a
  later retopo pass.
- **SD-Turbo**: 1024x1024, 1 step, guidance 0.0 (default in
  `gen_from_text.py`). SDXL base: 25 steps, guidance 5.0, slower.
- **Write boundary**: GPU jobs default to writing only under
  `game/data/art/out/` (scratch) and `game/data/art/src/` (references). Only
  pass an explicit `out` pointing into `game/data/models/...` after the CPU
  verification step.
- **Queue branch hygiene**: `gpu-jobs` holds results as git binaries, not in
  `cairn`. Push only job files there. After the artifacts are landed on
  `cairn`, prune the batch from `gpu-jobs`; do not let the branch grow without
  bound.
- **Token hygiene**: `GITHUB_TOKEN` and `HF_TOKEN` live in Colab Secrets (or
  your environment). The worker hands the GitHub token to git through a
  `GIT_ASKPASS` helper that reads `SYN_GIT_TOKEN`; the token is never written
  to a remote URL, a file, or the chat.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `CUDA out of memory` in TripoSR | chunk size / mc resolution too big for T4 | add `--chunk-size 4096` or `--mc-resolution 192` (or `256` -> `192`), or a bigger tier |
| `TripoSR is not installed` | `--with-triposr` not run this session, or `SYN_TRIPOSR_DIR` points elsewhere | re-run `bash scripts/gpu/setup_gpu_env.sh --with-triposr`; check `~/.cache/synmergia/TripoSR` exists |
| `torchmcubes` CUDA error | torchmcubes built without CUDA / torch CUDA mismatch | `pip uninstall torchmcubes` then `pip install git+https://github.com/tatsy/torchmcubes.git` |
| `401` / gated model | missing HF token | add `HF_TOKEN` in Colab Secrets (key icon), never in a cell |
| `WARNING: GITHUB_TOKEN is not set` / push `403` / `could not read Username` | missing or read-only GitHub PAT | add `GITHUB_TOKEN` in Colab Secrets with Contents read/write on `dhaupin/synmergia`; restart the worker cell |
| batch never runs | worker cell not started, or batch json pushed to `cairn` instead of `gpu-jobs` | start the queue worker cell; check `git show origin/gpu-jobs:queue/inbox/<id>.json` |
| job error `reference image not found: .../queue/inputs/<name>.png` | the `image` job points at a queue input that was not uploaded | submit the batch with `--image <path/to/name.png>` (or fix the job path) and use a new batch id |
| `queue/inputs/<name>.png already exists ... different content` | the same file name is already on `gpu-jobs` with other bytes | rename your PNG and update the job's `image` path |
| batch status `failed` / `invalid` | inspect `queue/outbox/<id>.json` | each job row has `error`; invalid schema errors are in `errors`; fix the job file and submit with a new batch id |
| lost session after restart | Colab VM is ephemeral | re-run from the clone + provisioning cells, then start the queue worker again; finished batches already sit on `gpu-jobs` |
| `.glb` wrong scale/pivot | raw mesh not normalized | run `gen_from_image.py --normalize RAW --name <id> --height <m>`; law is origin at base, +Y up, 1 m |
| naming lint fails | filename != data id | rename the `.glb` to the record id in the right `game/data/models/<family>/` directory |
| diffusers import/version error | Colab changed transformers/diffusers | `pip install -U diffusers transformers accelerate safetensors`; TripoSR upstream pins `transformers==4.35.0` if the TripoSR import breaks |
| `python: command not found` | some images only ship `python3` | the scripts fall back to `python3`; run with `python3` explicitly |
