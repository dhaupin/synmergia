#!/usr/bin/env python3
"""GPU-side asset generation helper (Lane D).

Two honest modes:

  1. SUITE MODE -- run an image-to-3D suite on a reference image:
       python3 scripts/gpu/gen_from_image.py --suite triposr \
           --image game/data/art/src/enemy_wolf.png --name enemy_wolf --height 1.2

     TripoSR is WIRED for real (lazy imports: torch + tsr are only imported
     when the suite runs). The other suites (trellis, hunyuan, instantmesh)
     stay honest hooks that raise an actionable install message. The produced
     mesh is normalized (below) and written to game/data/models/<name>.glb by
     default -- move it into its family directory (game/data/models/<family>/)
     before committing, so the filename equals the data id.

  2. NORMALIZE MODE -- fix an already-generated mesh to the artifact
     contract (this part is CPU-only and needs only trimesh):
       python3 scripts/gpu/gen_from_image.py --normalize game/data/art/out/raw.glb \
           --name enemy_wolf --height 1.2

     Law (DEPLOY-GPU.md sec 2 / labs/prd-3d-pipeline.md sec 2):
       - origin at the base (min Y == 0)
       - +Y up, 1 unit == 1 meter
       - output filename == the data id, written as .glb (or --out)

Nothing here downloads model weights automatically; a suite's first run
will fetch them (set HF_TOKEN for gated ones). GPU scratch lives in
game/data/art/out/ (gitignored); references live in game/data/art/src/.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
MODELS_DIR = REPO_ROOT / "game" / "data" / "models"
SRC_DIR = REPO_ROOT / "game" / "data" / "art" / "src"
# The gitignored GPU scratch dir (.gitignore: game/data/art/out/).
SCRATCH_DIR = REPO_ROOT / "game" / "data" / "art" / "out"

DEFAULT_TRIPOSR_MODEL = "stabilityai/TripoSR"
# TripoSR ships no setup.py/pyproject.toml, so it is cloned and put on
# sys.path rather than pip-installed from git. This is where
# setup_gpu_env.sh --with-triposr clones it.
DEFAULT_TRIPOSR_DIR = Path.home() / ".cache" / "synmergia" / "TripoSR"
TRIPOSR_DEPS = (
    "omegaconf trimesh einops transformers "
    "\"git+https://github.com/tatsy/torchmcubes.git\" rembg onnxruntime "
    "pillow huggingface_hub imageio"
)
TRIPOSR_INSTALL_HINT = (
    "bash scripts/gpu/setup_gpu_env.sh --with-triposr "
    "(clones TripoSR to ~/.cache/synmergia/TripoSR and installs: "
    + TRIPOSR_DEPS + ")"
)


# --------------------------------------------------------------------------
# Lazy dependency helpers. Nothing heavy is imported at module load, so
# --help and --normalize stay usable without torch / tsr / trimesh.
# --------------------------------------------------------------------------
def _require_trimesh():
    try:
        import trimesh  # type: ignore
    except ImportError as exc:
        raise RuntimeError(
            "trimesh is required to normalize a mesh: python3 -m pip install trimesh"
        ) from exc
    return trimesh


def _triposr_dir() -> Path:
    override = os.environ.get("SYN_TRIPOSR_DIR", "").strip()
    return Path(override) if override else DEFAULT_TRIPOSR_DIR


def _import_tsr():
    """Import tsr.system / tsr.utils, adding the cloned TripoSR dir to sys.path."""
    try:
        from tsr.system import TSR  # type: ignore
        from tsr.utils import remove_background, resize_foreground  # type: ignore
        return TSR, remove_background, resize_foreground
    except ImportError:
        pass
    src = _triposr_dir()
    if src.is_dir() and str(src) not in sys.path:
        sys.path.insert(0, str(src))
    try:
        from tsr.system import TSR  # type: ignore
        from tsr.utils import remove_background, resize_foreground  # type: ignore
        return TSR, remove_background, resize_foreground
    except ImportError as exc:
        raise RuntimeError(
            "TripoSR is not installed (%s). On the GPU box run:\n  %s"
            % (exc, TRIPOSR_INSTALL_HINT)
        ) from exc


# --------------------------------------------------------------------------
# Suite adapters. Each returns a path to a raw mesh on disk (any format
# trimesh can load); normalization happens after. Adapters raise a clear,
# actionable error if their suite is missing -- no silent fallback.
# --------------------------------------------------------------------------
def _suite_triposr(
    image: Path,
    name: str,
    out_dir: Path | None = None,
    *,
    device: str = "cuda:0",
    model_id: str | None = None,
    chunk_size: int = 8192,
    mc_resolution: int = 256,
    no_remove_bg: bool = False,
    foreground_ratio: float = 0.85,
) -> Path:
    """Run TripoSR on one reference image and save the raw mesh to out_dir.

    Follows TripoSR's own run.py: model = TSR.from_pretrained(...), renderer
    chunk size, background removal + foreground resize, scene_codes =
    model([image]), extract_mesh(scene_codes, has_vertex_color=True).
    Needs a CUDA GPU unless --device cpu is passed explicitly.
    """
    try:
        import torch  # type: ignore
        import numpy as np  # type: ignore
        from PIL import Image  # type: ignore
    except ImportError as exc:
        raise RuntimeError(
            "TripoSR needs torch, numpy and pillow (%s). On the GPU box run:\n  %s"
            % (exc, TRIPOSR_INSTALL_HINT)
        ) from exc
    try:
        import rembg  # type: ignore
    except ImportError as exc:
        raise RuntimeError(
            "rembg is required for TripoSR background removal (%s); pass "
            "--no-remove-bg with an RGBA/plain-background image to skip it, or run:\n  %s"
            % (exc, TRIPOSR_INSTALL_HINT)
        ) from exc

    dev = (device or os.environ.get("SYN_GPU_DEVICE", "cuda:0")).strip()
    if dev.startswith("cuda") and not torch.cuda.is_available():
        raise RuntimeError(
            "TripoSR needs a CUDA GPU and none is visible (torch.cuda.is_available() "
            "is False). Run on a GPU box (Google Colab: Runtime > Change runtime type "
            "> T4 GPU), or pass --device cpu explicitly (slow). Install command:\n  "
            + TRIPOSR_INSTALL_HINT
        )

    TSR, remove_background, resize_foreground = _import_tsr()
    model_name = model_id or os.environ.get("SYN_TRIPOSR_MODEL", DEFAULT_TRIPOSR_MODEL)
    print(f"[gen] loading TripoSR '{model_name}' on {dev} ...")
    model = TSR.from_pretrained(
        model_name, config_name="config.yaml", weight_name="model.ckpt"
    )
    model.renderer.set_chunk_size(int(chunk_size))
    model.to(dev)

    if no_remove_bg:
        pil_image = Image.open(image).convert("RGB")
    else:
        session = rembg.new_session()
        cut = remove_background(Image.open(image), session)
        cut = resize_foreground(cut, float(foreground_ratio))
        arr = np.array(cut).astype("float32") / 255.0
        arr = arr[:, :, :3] * arr[:, :, 3:4] + (1.0 - arr[:, :, 3:4]) * 0.5
        pil_image = Image.fromarray((arr * 255.0).astype("uint8"))

    with torch.no_grad():
        scene_codes = model([pil_image], device=dev)
    meshes = model.extract_mesh(scene_codes, True, resolution=int(mc_resolution))
    mesh = meshes[0]

    target_dir = Path(out_dir) if out_dir is not None else SCRATCH_DIR
    target_dir.mkdir(parents=True, exist_ok=True)
    raw_path = target_dir / f"{name}_raw.glb"
    mesh.export(str(raw_path))
    if not raw_path.exists() or raw_path.stat().st_size == 0:
        raise RuntimeError(f"TripoSR produced no mesh at {raw_path}")
    print(f"[gen] TripoSR raw mesh -> {raw_path}")
    return raw_path


def _suite_instantmesh(image: Path, name: str, out_dir: Path | None = None) -> Path:
    raise RuntimeError(
        "InstantMesh adapter is not wired. Install per DEPLOY-GPU.md sec 3.4, "
        "export a mesh to game/data/art/out/, then run --normalize."
    )


def _suite_trellis(image: Path, name: str, out_dir: Path | None = None) -> Path:
    raise RuntimeError(
        "TRELLIS adapter is not wired. Install with "
        "'bash scripts/gpu/setup_gpu_env.sh --with-trellis', export a mesh to "
        "game/data/art/out/, then run --normalize. (TRELLIS wants ~16 GB VRAM.)"
    )


def _suite_hunyuan(image: Path, name: str, out_dir: Path | None = None) -> Path:
    raise RuntimeError(
        "Hunyuan3D-2 adapter is not wired. Install with "
        "'bash scripts/gpu/setup_gpu_env.sh --with-hunyuan', export a mesh to "
        "game/data/art/out/, then run --normalize. (Wants ~16-24 GB VRAM.)"
    )


SUITES = {
    "triposr": _suite_triposr,
    "instantmesh": _suite_instantmesh,
    "trellis": _suite_trellis,
    "hunyuan": _suite_hunyuan,
}


def run_suite(suite: str, image: Path, name: str, out_dir: Path | None = None, **kwargs) -> Path:
    """Dispatch to a suite adapter; returns the raw mesh path on disk."""
    adapter = SUITES.get(suite)
    if adapter is None:
        raise RuntimeError(
            "unknown suite '%s' (known: %s)" % (suite, ", ".join(sorted(SUITES)))
        )
    return adapter(Path(image), name, out_dir, **kwargs)


# --------------------------------------------------------------------------
# Normalization -- the artifact contract, implemented for real.
# --------------------------------------------------------------------------
def normalize_to_contract(mesh_path: Path, name: str, height: float,
                          out: Path | None) -> Path:
    """Load a mesh, apply the pivot/scale/axis law, write a .glb.

    - scale so the mesh's height (Y extent) == `height` meters
    - drop it so min Y == 0 (origin at the base)
    - center X/Z at 0
    - export as .glb (Y-up; trimesh writes glTF Y-up by default)
    """
    trimesh = _require_trimesh()
    loaded = trimesh.load(str(mesh_path), force="mesh")
    if isinstance(loaded, trimesh.Scene):
        # flatten a scene into a single mesh for a prop/creature export
        loaded = trimesh.util.concatenate(
            [g for g in loaded.geometry.values()]
        )
    mesh = loaded
    if mesh.is_empty:
        raise RuntimeError(f"loaded mesh is empty: {mesh_path}")

    bounds = mesh.bounds
    extent = bounds[1] - bounds[0]
    if extent[1] <= 1e-9:
        raise RuntimeError("mesh has zero height; cannot scale to meters")

    scale = height / float(extent[1])
    mesh.apply_scale(scale)

    bounds = mesh.bounds
    # origin at the base, centered on X/Z
    mesh.apply_translation([
        -(bounds[0][0] + bounds[1][0]) / 2.0,
        -bounds[0][1],
        -(bounds[0][2] + bounds[1][2]) / 2.0,
    ])

    target = out if out is not None else (MODELS_DIR / f"{name}.glb")
    target.parent.mkdir(parents=True, exist_ok=True)
    mesh.export(str(target), file_type="glb")
    print(f"[gen] normalized -> {target}  (height {height} m, base at origin)")
    return target


def generate_from_image(suite: str, image: Path, name: str, height: float = 1.0,
                        out: Path | None = None, out_dir: Path | None = None,
                        **kwargs) -> Path:
    """Run a suite then normalize the result. Returns the normalized path."""
    raw = run_suite(suite, image, name, out_dir, **kwargs)
    return normalize_to_contract(raw, name, height, out)


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------
def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Lane D image-to-3D helper (TripoSR wired; --normalize is CPU-only)."
    )
    ap.add_argument("--suite", choices=sorted(SUITES),
                    help="image-to-3D suite to run on --image")
    ap.add_argument("--image", type=Path, help="reference image (game/data/art/src/...)")
    ap.add_argument("--normalize", type=Path,
                    help="normalize an existing mesh to the artifact contract")
    ap.add_argument("--name", required=True,
                    help="data id (filename == id, e.g. enemy_wolf)")
    ap.add_argument("--height", type=float, default=1.0,
                    help="target height in meters (default 1.0)")
    ap.add_argument("--out", type=Path,
                    help="output path (default game/data/models/<name>.glb; move into "
                         "game/data/models/<family>/ before committing)")
    ap.add_argument("--out-dir", type=Path,
                    help="raw GPU scratch dir (default game/data/art/out/)")
    ap.add_argument("--device", default="cuda:0",
                    help="torch device for TripoSR (default cuda:0; 'cpu' is slow)")
    ap.add_argument("--model", default=None,
                    help="TripoSR model id or path (default stabilityai/TripoSR)")
    ap.add_argument("--mc-resolution", type=int, default=256,
                    help="TripoSR marching-cubes grid resolution (default 256)")
    ap.add_argument("--chunk-size", type=int, default=8192,
                    help="TripoSR renderer chunk size; lower saves VRAM (default 8192)")
    ap.add_argument("--no-remove-bg", action="store_true",
                    help="skip rembg background removal (use a plain-background image)")
    args = ap.parse_args(argv)

    try:
        if args.normalize is not None:
            normalize_to_contract(args.normalize, args.name, args.height, args.out)
            return 0

        if args.suite is None or args.image is None:
            ap.error("either --normalize MESH, or --suite + --image, is required")
        if not args.image.exists():
            print(f"[gen] reference image not found: {args.image}", file=sys.stderr)
            return 2

        kwargs = {"device": args.device, "model_id": args.model,
                  "chunk_size": args.chunk_size, "mc_resolution": args.mc_resolution,
                  "no_remove_bg": args.no_remove_bg}
        raw = run_suite(args.suite, args.image, args.name, args.out_dir, **kwargs)
        normalize_to_contract(raw, args.name, args.height, args.out)
        return 0
    except RuntimeError as exc:
        print(f"[gen] {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
