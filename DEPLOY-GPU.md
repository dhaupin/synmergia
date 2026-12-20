# Synmergia -- GPU Compute Guide (asset generation)

> **Scope:** provisioning a GPU compute surface for **asset generation**
> (3D models, textures, concept art) -- the work Lane D does. This is NOT
> the game server or the web deploy; those are `DEPLOY.md` and
> `DEPLOY_WEB.md`.
>
> **Provider order:** **Google Colab first** (free, zero-setup, ships a
> GPU), then the rented-GPU providers (RunPod / Vast.ai / Lambda) as a
> later drop-in. The artifact contract in sec 2 is provider-independent --
> that is the whole point: the same generation step runs anywhere and
> the output lands the same way.

---

## 1. What actually needs a GPU (and what does not)

Do not rent a GPU for work a CPU does fine. The split:

| Task | Needs GPU? | Where it runs |
|---|---|---|
| Blender rigging / UV / export (`.blend` -> `.glb`) | **No** (CPU) | the sandbox, `blender --background` |
| The proven generator scripts (`scripts/gen_*_model.py`) | **No** (CPU) | the sandbox |
| **Image-to-3D** (concept art -> mesh: TRELLIS, Hunyuan3D-2, TripoSR, InstantMesh) | **Yes** | a GPU surface |
| **Text-to-image** (prompts -> concepts / textures: SD-Turbo, SDXL, Flux) | **Yes** | a GPU surface |
| Texture diffusion / upscaling / PBR baking | **Yes** | a GPU surface |
| Heavy **batch** Blender exports (dozens of clips) | Optional | GPU box is convenient, not required |
| Normalizing a raw mesh to the contract (`gen_from_image.py --normalize`) | **No** (CPU, trimesh) | the sandbox |

So the GPU surface exists for the *neural* half of the pipeline. The
deterministic half (rig, export, import, probes) stays on CPU in the
sandbox and must keep working with no GPU at all.

## 2. The artifact contract (provider-independent -- read this first)

Whatever GPU box you use, the output must enter the repo the SAME way.
This is the law from `labs/prd-3d-pipeline.md` sec 2; the GPU surface
does not get to change it:

1. **Source files live under `game/data/art/src/`**: the tree is hidden from Godot by `game/data/art/.gdignore` and holds `.blend`,
   source textures, and reference images. Versioned with the repo.
2. **Only exported `.glb` enters `game/data/models/<family>/`** -- never a
   `.blend`, never a raw `.obj`/`.fbx`/`.ply`. GPU scratch goes to
   `game/data/art/out/` (gitignored; `.gitignore` ignores that directory).
3. **The `.glb` filename IS the registry entry** -- it must equal the
   data id (`npc_village_elder.glb`, `mount_plains_runner.glb`) and sit in
   its family directory. No mapping code, ever.
4. **Pivot + scale law**: origin at the base, +Y up, 1 unit = 1 meter.
   Breaking this breaks housing grid placement.
5. **Textures**: packed into the `.glb` for props (2k max), external for
   hero assets.
6. **Rigs**: one skeleton per creature family (biped, quadruped, bird,
   fish); animations swap by skeleton id.
7. **Declare the `ModelData` record** -- `game/data/models/<family>/<id>.tres`
   names the GLB. Actor data points at `model_id`; no actor `.tres` carries a
   direct GLB path.
8. **`labs/prd-spherical-mvp.md` sec 2.5/2.6 are locked**: no resource
   packs (the `.glb` registry + pck flow stays), and **Blender MCP is
   NOT adopted** -- the python generator + `model_export_lib.py` +
   in-engine probes remain the asset path. A GPU surface that reaches
   for Blender MCP violates a locked owner decision.

**"Done" means imported and probed in-engine**, not "the render looks
good." A new model is finished when `scripts/blender_smoke_test.sh`
passes, the naming lint passes, and the in-engine probe
(`probe_blacksmith_model.gd` etc.) sees the mesh + skeleton + clips.

## 3. Google Colab (the first provider -- zero setup)

Colab gives a free GPU (T4 16 GB on the free tier; L4/A100 on paid) with
CUDA + PyTorch preinstalled. It is the fastest way to *try* a suite
before renting anything.

### 3.1 The honest caveats (know these before you rely on it)

- **Free tier is ephemeral**: ~12 h session cap, disconnects on idle, and the
  VM is wiped between sessions. Nothing persists unless you mount
  **Google Drive** or clone the repo fresh each session.
- **Re-install every session**: pip installs do not survive a restart.
  The provisioning script (sec 3.3) is written to be re-run.
- **VRAM limits**: a 16 GB T4 runs TripoSR / InstantMesh / Stable Fast 3D
  comfortably; TRELLIS and Hunyuan3D-2 want more headroom and may need
  the paid L4/A100 tier or 4-bit / low-memory flags.
- **Not for secrets**: never put a token in the notebook cell text. Use
  Colab's **Secrets** pane (key icon) and read it with
  `google.colab.userdata`, so the token never lands in the `.ipynb`. The
  queue worker additionally needs `GITHUB_TOKEN` (fine-grained PAT,
  Contents read/write on `dhaupin/synmergia`) so it can push results back.

### 3.2 The workflow (prompt / concept -> mesh -> repo)

```
   prompts / concept art                .glb
        |                                |
        v                                v
  +-------------+   GPU: text-to-image +--------------+
  | game/data/art/src/    | ------------------> | game/data/art/out/     |
  | (refs)      |   GPU: TripoSR      | (.glb + tex) |
  +-------------+                     +------+-------+
                                             |  download / copy
                                             v
                                     game/data/models/<family>/<id>.glb
                                             |
                                             v
                        blender_smoke_test.sh + naming lint + in-engine probe
```

Steps (all scripted in `scripts/gpu/`):

1. **Author the reference**: `gen_from_text.py --prompt ... --name <id>`
   writes `game/data/art/src/<id>.png`; alternatively drop an existing
   image into `game/data/art/src/` (directly in a job list as a `text` job
   is the usual way).
2. **Provision** the Colab env: `bash scripts/gpu/setup_gpu_env.sh
   --with-triposr --with-diffusion` (sec 3.3).
3. **Generate**: `python3 scripts/gpu/run_jobs.py --jobs
   scripts/gpu/jobs.example.json` runs the job list (text -> image ->
   normalize) and writes `game/data/art/out/manifest.json`. Single-shot
   alternative: `gen_from_image.py --suite triposr --image ... --name ...
   --height <m>`.
4. **Bring it back**: either let the **queue worker** push results to
   branch `gpu-jobs` (sec 3.5, recommended), or download
   `game/data/art/out/` (the notebook zips it to `synmergia_out.zip`) and
   copy the normalized `.glb` to `game/data/models/<family>/<data_id>.glb`.
5. **Verify on CPU**: `bash scripts/blender_smoke_test.sh`, then the
   naming lint (`test_data_naming_lint`), then the in-engine probe. Fix
   the pivot/scale/naming here if the generator got it wrong (sec 2).
6. **Declare it**: author the `ModelData` record and point actor data at its
   `model_id`. The data lint fails a phantom asset or an unresolved id.

### 3.3 Provisioning script

`scripts/gpu/setup_gpu_env.sh` installs the GPU-side toolchain and runs a
smoke check. Mirrors `scripts/setup-dev.sh` conventions (flags, dry-run,
idempotent, re-runnable):

```bash
# on the Colab box (or any GPU host)
bash scripts/gpu/setup_gpu_env.sh                  # torch check + blender + base deps
bash scripts/gpu/setup_gpu_env.sh --with-triposr   # + TripoSR (image-to-3D, real API wired)
bash scripts/gpu/setup_gpu_env.sh --with-diffusion # + diffusers (SD-Turbo / SDXL text-to-image)
bash scripts/gpu/setup_gpu_env.sh --with-trellis   # + TRELLIS (hook)
bash scripts/gpu/setup_gpu_env.sh --with-hunyuan   # + Hunyuan3D-2 (hook)
bash scripts/gpu/setup_gpu_env.sh --all            # all four suites
bash scripts/gpu/setup_gpu_env.sh --dry-run        # print the plan, install nothing
bash scripts/gpu/setup_gpu_env.sh --smoke-only     # just the GPU + Blender smoke check
```

`--with-triposr` clones `https://github.com/VAST-AI-Research/TripoSR.git`
to `${SYN_TRIPOSR_DIR:-$HOME/.cache/synmergia/TripoSR}` (upstream ships no
`setup.py`, so it is imported from that directory instead of pip-installed
from git) and pip-installs its runtime deps: omegaconf, trimesh, einops,
transformers, pillow, huggingface_hub, imageio, rembg, onnxruntime and
torchmcubes.

The script ends by printing the **artifact contract** (sec 2) so the
person on the GPU box cannot forget where the output goes.

### 3.4 The modeling suites and helpers (what to reach for)

Image-to-3D (a picture -> a mesh):

| Suite | Best for | VRAM | Status in `gen_from_image.py` |
|---|---|---|---|
| **TripoSR** | fast single-image mesh | ~6-8 GB | **WIRED** end to end (real `TSR` API; GPU-unproven) |
| **InstantMesh** | single-image mesh | ~8 GB | hook (raises install hint) |
| **Stable Fast 3D** | fast textured mesh | ~7 GB | not wired |
| **TRELLIS** | high-quality textured mesh | ~16 GB+ | hook (raises install hint) |
| **Hunyuan3D-2** | high-quality textured mesh | ~16-24 GB | hook (raises install hint) |

Text-to-image (prompts -> concepts / texture sources):

| Helper | Model | Notes |
|---|---|---|
| **`gen_from_text.py`** | `stabilityai/sd-turbo` (default) | 1024x1024, 1 step, guidance 0.0; T4-friendly; GPU-unproven |
| **`gen_from_text.py --model stabilityai/stable-diffusion-xl-base-1.0`** | SDXL base | 25 steps, guidance 5.0; slower |

Batch flow: `scripts/gpu/run_jobs.py` reads a JSON job list
(`scripts/gpu/jobs.example.json`) with three job kinds:

- `text`: prompt -> `game/data/art/src/<name>.png` (calls `gen_from_text.py`);
- `image`: reference -> suite (`triposr`) -> raw mesh in scratch ->
  normalized GLB in `game/data/art/out/<name>.glb` (calls
  `gen_from_image.py`);
- `normalize`: existing raw mesh -> normalized GLB (CPU-only, trimesh).

It writes `game/data/art/out/manifest.json` (one row per job: status,
result path, error) and exits non-zero if any job failed.
`--validate-only` and `--dry-run` work on a CPU box.

Pick the cheapest suite that clears the quality bar. TripoSR for
iteration; TRELLIS/Hunyuan3D for hero assets once those hooks are wired
on a GPU box.

### 3.5 Colab notebook and the push-a-job queue (the real files)

`scripts/gpu/synmergia_colab.ipynb` is the ready-to-run notebook
(nbformat 4): intro checklist -> secrets cell (`google.colab.userdata`,
guarded, no token literal; `HF_TOKEN` + `GITHUB_TOKEN`) -> clone/update the
repo (`cairn` branch by default, override with the `SYN_REPO_BRANCH` env
var) -> provisioning (`setup_gpu_env.sh --with-triposr --with-diffusion`) ->
smoke test -> **Option A queue worker** (`colab_poll.py`, long-running; do
not use Run all) -> Option B manual one-shot (`run_jobs.py --jobs
scripts/gpu/jobs.example.json`, zip + download, Drive copy when mounted) ->
markdown with the CPU landing and verification steps.

The queue lives on a dedicated git branch `gpu-jobs` (never merged into
`cairn`). There the CPU side adds work by pushing ONE small JSON file:

- `queue/inbox/<batch>.json` -- job list (`run_jobs.py` schema: `text`
  prompt->PNG, `image` PNG->TripoSR->normalized GLB, `normalize` mesh->GLB);
- `queue/inputs/<name>.png` -- your own reference PNGs, uploaded with the
  batch by `queue_submit.py --image <path>`;
- `queue/done/<batch>.json` -- the same file after the worker ran it;
- `queue/outbox/<batch>.json` -- status `ok` / `failed` / `invalid`, per-job
  rows, errors, staged input list, artifact list, GPU name;
- `queue/artifacts/<batch>/src/<name>.png`, `.../out/<name>.glb`,
  `.../out/manifest_<batch>.json` -- the generated files.

One batch can chain image generation into 3D: a `text` job writes
`game/data/art/src/<name>.png`, and the next `image` job reads that PNG. An
`image` job can also use your own art with `"image":
"queue/inputs/<name>.png"`; the worker copies `queue/inputs/` into the main
checkout before running the batch, so reference PNGs never have to be
committed to `cairn`. Inputs staged that way are not copied back as
artifacts.

CPU side: `python3 scripts/gpu/queue_submit.py --jobs <file.json> --batch
<id> [--image <ref.png> ...]` validates the file, commits
`queue/inbox/<id>.json` (and any `queue/inputs/<name>.png`) to `gpu-jobs`,
and pushes it (a hand-pushed file works too; duplicate/invalid batches are
refused or recorded `invalid` and moved to `done`; a missing referenced
input, a non-PNG file, or an input whose bytes differ under an existing
name is refused before the push). Colab side: `colab_poll.py` polls every
20 s (`--poll-seconds`), runs each pending batch through `run_jobs.py`,
commits the outbox + artifacts, and pushes back with retry/rebase (`--once`
= one sweep; `--jobs <file>` = local one-shot; `--max-minutes 600` default
safety stop). Fetch results on the CPU box with `git fetch origin gpu-jobs`
and `git show gpu-jobs:queue/artifacts/<batch>/... > <dest>`. Prune landed
batches from `gpu-jobs` so the branch stays light.

`colab_poll.py` and `queue_submit.py` are proven on CPU in `selftest.py`
against a temporary local bare git remote (submit with and without
reference PNGs -> poll -> artifacts and status pushed back, inputs staged
for the job and not echoed as artifacts, failed and invalid batches
recorded, duplicate batch/input refused, token kept out of the remote URL
and the helper script). The GPU half (weights, TripoSR, diffusers) still
needs the first real Colab run.

Human steps in order (also in `scripts/gpu/README.md`):

1. Open <https://colab.research.google.com> and upload
   `scripts/gpu/synmergia_colab.ipynb` (or open it from GitHub, repo
   `dhaupin/synmergia`, branch `cairn`).
2. **Runtime > Change runtime type > T4 GPU > Save** (L4/A100 are fine too).
3. In the Colab Secrets pane add `HF_TOKEN` (gated weights) and
   `GITHUB_TOKEN` (fine-grained PAT, Contents read/write on the repo).
4. Run cells 1-5 top to bottom, then start the queue worker cell (Option A)
   and leave it running (keep the browser tab open).
5. Add a batch from the CPU side with `queue_submit.py`; the worker picks it
   up within 20 s and pushes the outbox + artifacts to `gpu-jobs`.
6. On the CPU box: read `queue/outbox/<batch>.json`, fetch the reference
   PNGs to `game/data/art/src/` and the GLBs to
   `game/data/models/<family>/<data_id>.glb`, add the `ModelData` record,
   run `blender_smoke_test.sh` + naming lint + in-engine probe, commit.

### 3.6 CPU-side checks (no GPU needed)

```bash
python3 scripts/gpu/selftest.py        # the rig's own CPU selftest (75 checks)
python3 scripts/gpu/run_jobs.py --jobs scripts/gpu/jobs.example.json --validate-only
python3 scripts/gpu/queue_submit.py --jobs scripts/gpu/jobs.example.json --batch demo --dry-run
bash scripts/gpu/setup_gpu_env.sh --with-triposr --dry-run
bash -n scripts/gpu/setup_gpu_env.sh scripts/gpu/gpu_smoke_test.sh
python3 -m py_compile scripts/gpu/*.py
```

`selftest.py` proves: every CLI `--help` works without torch/diffusers/
trimesh (lazy imports), the notebook is valid nbformat 4 with the
required cells and no inline token, the job schema accepts the example
and rejects unknown kinds/suites/empty prompts, a missing reference
image exits non-zero, the missing-suite adapters raise actionable
RuntimeErrors, the provisioning dry-run prints the TripoSR clone +
pip plan, and the queue protocol works end to end on a temporary local
bare git remote (submit with and without reference PNGs, inputs staged
for the job and not echoed as artifacts, outbox/manifest/artifacts pushed
back, failed and invalid batches recorded, duplicate batch/input refused,
token kept out of the remote URL and helper script).

## 4. Other providers (drop in later -- same contract)

The artifact contract (sec 2) does not change. Only the provisioning
differs:

| Provider | Model | Why you'd pick it | Provisioning delta |
|---|---|---|---|
| **Google Colab** | free T4 / paid L4,A100 | zero setup, first try | `setup_gpu_env.sh` as-is |
| **RunPod** | per-hour pods | persistent volume, no session cap | same script; mount the volume at `/workspace` |
| **Vast.ai** | marketplace | cheapest per-hour | same script; pick a CUDA image |
| **Lambda** | on-demand A100/H100 | heavy batches, big VRAM | same script |
| **AWS / GCP** | EC2 `g5`/`g6`, GCE `L4`/`A100` | if already in that cloud | same script; you own the image |

The rule: **the script is the interface.** A new provider needs no repo
change beyond pointing `setup_gpu_env.sh` at a CUDA base image. That is
why Colab comes first -- it proves the contract with zero spend.

## 5. Secrets and hygiene

- **Hugging Face token** (gated model weights): store as a Colab Secret /
  provider secret; read via env; never commit it. The repo's `.gitignore`
  ignores `game/data/art/out/` (GPU scratch).
- **GitHub push token** (queue worker): store as a Colab Secret named
  `GITHUB_TOKEN` (fine-grained PAT, Contents read/write on
  `dhaupin/synmergia`). `colab_poll.py` passes it to git through a
  `GIT_ASKPASS` helper reading `SYN_GIT_TOKEN`; it never lands in a remote
  URL, a committed file, or a log line.
- **`game/data/art/out/` is scratch** -- the final `.glb` lands in `game/data/models/`;
  the scratch is gitignored and may be pruned.
- **Large binaries**: prefer `.glb` under a few MB; if a hero asset is
  large, note it -- this repo deliberately avoids Git LFS (see
  `AGENTS.md` "No Git LFS -- and why").
- **Bound the logs**: a generation run's stdout goes to a capped file,
  never an uncapped pipe (the disk-bomb lesson).

## 6. Smoke tests

`bash scripts/gpu/gpu_smoke_test.sh` proves a GPU box is ready:

1. a CUDA GPU is visible (`torch.cuda.is_available()`),
2. Blender runs headless and exports a `.glb`,
3. the artifact-contract banner prints.

Exit 0 = the box can generate and land an asset. Same shape as
`scripts/blender_smoke_test.sh`, which stays the CPU-side proof.
`python3 scripts/gpu/selftest.py` is the GPU-free rig selftest (sec 3.6).

## 7. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `CUDA out of memory` | model or grid too big for the T4 | use TripoSR/InstantMesh with `--chunk-size 4096` / `--mc-resolution 192` (or a 4-bit/low-mem flag / bigger tier) |
| `TripoSR is not installed` | `--with-triposr` not run this session, or `SYN_TRIPOSR_DIR` points elsewhere | re-run `bash scripts/gpu/setup_gpu_env.sh --with-triposr`; check `~/.cache/synmergia/TripoSR` |
| `torchmcubes` CUDA error | torchmcubes built without CUDA / torch CUDA mismatch | `pip uninstall torchmcubes` then `pip install git+https://github.com/tatsy/torchmcubes.git` |
| pip install lost after restart | Colab is ephemeral | re-run `setup_gpu_env.sh` (it is idempotent) |
| gated model 401 | missing HF token | set the Colab Secret and `HF_TOKEN` env |
| diffusers import/version error | Colab moved transformers/diffusers | `pip install -U diffusers transformers accelerate safetensors`; TripoSR upstream pins `transformers==4.35.0` if its import breaks |
| `.glb` imports at the wrong scale/pivot | generator ignored the law | run `gen_from_image.py --normalize RAW --name <id> --height <m>` (origin at base, +Y up, 1 m) -- sec 2.4 |
| naming lint fails | filename != data id | rename the `.glb` to the data id before committing |
| "Unable to open a display" | EEVEE/Workbench in headless Blender | use CYCLES + CPU (prd-3d-pipeline sec 6.5) |

---

**See also:** `scripts/gpu/README.md` (the human steps + per-file
status), `labs/prd-3d-pipeline.md` (the pipeline law),
`labs/prd-art-pipeline.md` (the Lane D PRD), `DEPLOY.md` (server),
`DEPLOY_WEB.md` (web), `labs/prd-openhands-canvas.md` (Lane D's lane).

---

**See also (root docs):** [README.md](./README.md) | [CONTRIBUTING.md](./CONTRIBUTING.md) |
[AGENTS.md](./AGENTS.md) | [CREDITS.md](./CREDITS.md) | [LICENSE](./LICENSE).
