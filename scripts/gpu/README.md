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
| Google Colab notebook | `synmergia_colab.ipynb` | SHIPPED, GPU-unproven |
| CPU-only selftest of the rig | `selftest.py` | PROVEN: `python3 scripts/gpu/selftest.py` |

"GPU-unproven" means the code calls the real documented model APIs
(TripoSR `TSR.from_pretrained` -> `model([image])` -> `extract_mesh`; diffusers
`AutoPipelineForText2Image`), but no weights have been run from this sandbox
(it has no GPU, no torch and no diffusers). The first Colab run is the proof.

## Human steps: the Colab flow

1. Open <https://colab.research.google.com> and sign in with a Google account.
2. Create or open a notebook: **File > Upload notebook** and choose
   `scripts/gpu/synmergia_colab.ipynb` from this repo (or **File > Open
   notebook > GitHub** and pick `dhaupin/synmergia`, path
   `scripts/gpu/synmergia_colab.ipynb`, branch `cairn`).
3. **Runtime > Change runtime type** -> Hardware accelerator: **T4 GPU** ->
   Save. (Free tier is fine: T4 has 16 GB VRAM; TripoSR needs ~6-8 GB, SD-Turbo
   ~4-8 GB.)
4. Optional: click the key icon (Secrets) and add `HF_TOKEN` if you hit a
   gated checkpoint. Never paste a token into a cell.
5. Run the cells top to bottom (**Runtime > Run all** works):
   - secrets cell (reads `google.colab.userdata`, guarded);
   - clone cell (clones `https://github.com/dhaupin/synmergia.git` into
     `/content/synmergia` and checks out `cairn`; set the env var
     `SYN_REPO_BRANCH` before running to use another branch);
   - provisioning cell: `bash scripts/gpu/setup_gpu_env.sh --with-triposr
     --with-diffusion` (first run takes a few minutes: clones TripoSR to
     `~/.cache/synmergia/TripoSR` and pip-installs torchmcubes/rembg/diffusers);
   - smoke cell: `bash scripts/gpu/gpu_smoke_test.sh` (CUDA visible + Blender
     exports a cube);
   - generate cell: `python3 scripts/gpu/run_jobs.py --jobs
     scripts/gpu/jobs.example.json`.
6. Choose what to generate:
   - to use your own reference art, upload PNGs into
     `game/data/art/src/` (the file browser on the left), or
   - edit `scripts/gpu/jobs.example.json` in Colab (just open the file from the
     file browser) to change prompts, names, heights or add jobs. Job kinds:
     `text` (prompt -> `game/data/art/src/<name>.png`), `image` (reference ->
     TripoSR raw mesh -> normalized GLB in `game/data/art/out/<name>.glb`),
     `normalize` (existing raw mesh -> normalized GLB).
7. Run the download cell. It zips `game/data/art/out/` and `game/data/art/src/`
   to `/content/synmergia_out.zip` and calls `google.colab.files.download`. If
   you mounted Google Drive (`drive.mount('/content/drive')`), the cell also
   copies the zip there.
8. Back on the CPU box, unzip and land the asset:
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

## Cheat sheet (what the cells run)

```bash
# provision (Colab, once per session -- the VM is ephemeral)
bash scripts/gpu/setup_gpu_env.sh --with-triposr --with-diffusion
bash scripts/gpu/gpu_smoke_test.sh

# one prompt -> reference PNG
python3 scripts/gpu/gen_from_text.py --prompt "a lean grey wolf, full body, \
  plain light grey background, concept art" --name enemy_wolf --seed 11

# one reference -> raw mesh -> contract-normalized GLB (GPU)
python3 scripts/gpu/gen_from_image.py --suite triposr \
  --image game/data/art/src/enemy_wolf.png --name enemy_wolf --height 1.2 \
  --out game/data/art/out/enemy_wolf.glb

# the whole flow from a job list
python3 scripts/gpu/run_jobs.py --jobs scripts/gpu/jobs.example.json

# CPU-only: validate a job file / fix an existing mesh
python3 scripts/gpu/run_jobs.py --jobs scripts/gpu/jobs.example.json --validate-only
python3 scripts/gpu/gen_from_image.py --normalize game/data/art/out/enemy_wolf_raw.glb \
  --name enemy_wolf_alt --height 1.2 --out game/data/art/out/enemy_wolf_alt.glb

# CPU-only selftest of this rig (no GPU, no torch needed)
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

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `CUDA out of memory` in TripoSR | chunk size / mc resolution too big for T4 | add `--chunk-size 4096` or `--mc-resolution 192` (or `256` -> `192`), or a bigger tier |
| `TripoSR is not installed` | `--with-triposr` not run this session, or `SYN_TRIPOSR_DIR` points elsewhere | re-run `bash scripts/gpu/setup_gpu_env.sh --with-triposr`; check `~/.cache/synmergia/TripoSR` exists |
| `torchmcubes` CUDA error | torchmcubes built without CUDA / torch CUDA mismatch | `pip uninstall torchmcubes` then `pip install git+https://github.com/tatsy/torchmcubes.git` |
| `401` / gated model | missing HF token | add `HF_TOKEN` in Colab Secrets (key icon), never in a cell |
| lost session after restart | Colab VM is ephemeral | re-run from the clone + provisioning cells; outputs live on your CPU box after download |
| `.glb` wrong scale/pivot | raw mesh not normalized | run `gen_from_image.py --normalize RAW --name <id> --height <m>`; law is origin at base, +Y up, 1 m |
| naming lint fails | filename != data id | rename the `.glb` to the record id in the right `game/data/models/<family>/` directory |
| diffusers import/version error | Colab changed transformers/diffusers | `pip install -U diffusers transformers accelerate safetensors`; TripoSR upstream pins `transformers==4.35.0` if the TripoSR import breaks |
| `python: command not found` | some images only ship `python3` | the scripts fall back to `python3`; run with `python3` explicitly |
