#!/usr/bin/env python3
"""GPU-side text-to-image reference generator (Lane D).

Turns a text prompt into a concept reference PNG in game/data/art/src/, the
tracked source tree. That PNG is then the input for gen_from_image.py (for
example the TripoSR image-to-3D suite).

    python3 scripts/gpu/gen_from_text.py --prompt "a lean grey wolf, full body, \
        plain light grey background, concept art" --name enemy_wolf --seed 11

Defaults: SD-Turbo (fast, T4-friendly: 1 step, guidance 0.0). Set
SYN_T2I_MODEL or --model to "stabilityai/stable-diffusion-xl-base-1.0" for
SDXL (25 steps, guidance 5.0). The model weights download on first run and
are cached by huggingface_hub; set HF_TOKEN for gated checkpoints.

Lazy imports: torch and diffusers are only imported when generation runs, so
--help works on a CPU box.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SRC_DIR = REPO_ROOT / "game" / "data" / "art" / "src"

DEFAULT_MODEL = "stabilityai/sd-turbo"
DIFFUSERS_INSTALL_HINT = (
    "python3 -m pip install diffusers transformers accelerate safetensors pillow "
    "(or run: bash scripts/gpu/setup_gpu_env.sh --with-diffusion)"
)


def default_steps_guidance(model_id: str) -> tuple[int, float]:
    """SD-Turbo wants 1 step and no guidance; SDXL wants 25 steps and 5.0."""
    if "turbo" in model_id.lower():
        return 1, 0.0
    return 25, 5.0


def generate(
    prompt: str,
    name: str,
    out: Path | None = None,
    *,
    negative_prompt: str = "",
    seed: int = 0,
    steps: int | None = None,
    guidance: float | None = None,
    width: int = 1024,
    height: int = 1024,
    model: str | None = None,
    cpu_offload: bool = False,
    device: str | None = None,
) -> Path:
    """Generate one PNG from a prompt and return its path (default art/src)."""
    try:
        import torch  # type: ignore
        from diffusers import AutoPipelineForText2Image  # type: ignore
    except ImportError as exc:
        raise RuntimeError(
            "text-to-image needs torch + diffusers (%s). On the GPU box run:\n  %s"
            % (exc, DIFFUSERS_INSTALL_HINT)
        ) from exc

    model_id = model or os.environ.get("SYN_T2I_MODEL", DEFAULT_MODEL)
    dev = (device or os.environ.get("SYN_GPU_DEVICE", "")).strip()
    if not dev:
        dev = "cuda" if torch.cuda.is_available() else "cpu"
    if dev.startswith("cuda") and not torch.cuda.is_available():
        raise RuntimeError(
            "device '%s' asked for but no CUDA GPU is visible. Use a GPU box "
            "(Google Colab: Runtime > Change runtime type > T4 GPU), or pass "
            "--device cpu explicitly (slow)." % dev
        )

    dtype = torch.float16 if dev.startswith("cuda") else torch.float32
    n_steps, g_scale = default_steps_guidance(model_id)
    n_steps = n_steps if steps is None else int(steps)
    g_scale = g_scale if guidance is None else float(guidance)

    print(f"[text] loading '{model_id}' on {dev} ({n_steps} steps, guidance {g_scale}) ...")
    load_kwargs = {"torch_dtype": dtype}
    try:
        pipe = AutoPipelineForText2Image.from_pretrained(
            model_id, variant="fp16" if dev.startswith("cuda") else None, **load_kwargs
        )
    except Exception:
        # Some checkpoints ship no fp16 variant: retry without the variant.
        pipe = AutoPipelineForText2Image.from_pretrained(model_id, **load_kwargs)
    if cpu_offload and dev.startswith("cuda"):
        pipe.enable_model_cpu_offload()
    else:
        pipe.to(dev)

    gen = torch.Generator(device="cpu").manual_seed(int(seed))
    result = pipe(
        prompt=prompt,
        negative_prompt=negative_prompt or None,
        num_inference_steps=n_steps,
        guidance_scale=g_scale,
        width=int(width),
        height=int(height),
        generator=gen,
    )
    image = result.images[0]

    target = Path(out) if out is not None else (SRC_DIR / f"{name}.png")
    target.parent.mkdir(parents=True, exist_ok=True)
    image.save(str(target))
    print(f"[text] reference -> {target}")
    return target


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Lane D text-to-image helper (diffusers; SD-Turbo or SDXL)."
    )
    ap.add_argument("--prompt", required=True, help="text prompt for the reference")
    ap.add_argument("--name", required=True,
                    help="reference id (writes game/data/art/src/<name>.png)")
    ap.add_argument("--negative-prompt", default="", help="things to avoid")
    ap.add_argument("--seed", type=int, default=0, help="deterministic seed (default 0)")
    ap.add_argument("--steps", type=int, default=None,
                    help="inference steps (default 1 for turbo, 25 otherwise)")
    ap.add_argument("--guidance", type=float, default=None,
                    help="guidance scale (default 0.0 for turbo, 5.0 otherwise)")
    ap.add_argument("--width", type=int, default=1024)
    ap.add_argument("--height", type=int, default=1024)
    ap.add_argument("--model", default=None,
                    help="diffusers model id (default SYN_T2I_MODEL or stabilityai/sd-turbo)")
    ap.add_argument("--cpu-offload", action="store_true",
                    help="offload model weights to CPU RAM between steps (low VRAM)")
    ap.add_argument("--device", default=None,
                    help="torch device (default cuda when available, else cpu)")
    ap.add_argument("--out", type=Path, default=None,
                    help="output PNG path (default game/data/art/src/<name>.png)")
    args = ap.parse_args(argv)

    if not args.prompt.strip():
        ap.error("--prompt must not be empty")
    try:
        generate(
            args.prompt,
            args.name,
            args.out,
            negative_prompt=args.negative_prompt,
            seed=args.seed,
            steps=args.steps,
            guidance=args.guidance,
            width=args.width,
            height=args.height,
            model=args.model,
            cpu_offload=args.cpu_offload,
            device=args.device,
        )
        return 0
    except RuntimeError as exc:
        print(f"[text] {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
