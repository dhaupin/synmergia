#!/usr/bin/env python3
"""GPU-side batch job runner (Lane D).

Reads a JSON job list and calls the generation helpers in order, then writes
a manifest of every result. This is the one command a Colab session runs:

    python3 scripts/gpu/run_jobs.py --jobs scripts/gpu/jobs.example.json

Job kinds (all relative paths resolve against --root, default the repo root):
  text       prompt -> reference PNG in game/data/art/src/<name>.png
             keys: name, prompt, optional seed/steps/guidance/width/height/
                   model/negative_prompt/out
  image      reference image -> raw mesh (suite) -> normalized GLB
             keys: name, suite ("triposr", ...), image, optional height (m),
                   out (default game/data/art/out/<name>.glb), plus TripoSR
                   keys device/mc_resolution/chunk_size/no_remove_bg
             (in a queue batch image may be queue/inputs/<name>.png, a
             reference PNG uploaded with queue_submit.py --image)
  normalize  an existing raw mesh -> normalized GLB (CPU-only, needs trimesh)
             keys: name, mesh, optional height (m), out (default
                   game/data/art/out/<name>.glb)

A job that writes no `out` never touches game/data/models/: the GPU scratch
goes to game/data/art/out/ (gitignored), and a human copies the verified GLB
into game/data/models/<family>/<data_id>.glb on the CPU box.

Exit 0 = every job succeeded; 1 = at least one job failed (manifest still
written); 2 = the job file itself is invalid.
"""

from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import gen_from_image  # noqa: E402
import gen_from_text  # noqa: E402

REPO_ROOT = HERE.parents[1]
JOB_KINDS = ("text", "image", "normalize")


def _slug_ok(name: object) -> bool:
    if not isinstance(name, str) or not name:
        return False
    return all(ch.isalnum() or ch in "_-" for ch in name)


def scratch_dir(root: Path) -> Path:
    return root / "game" / "data" / "art" / "out"


def src_dir(root: Path) -> Path:
    return root / "game" / "data" / "art" / "src"


def load_jobs(path: Path) -> list:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if isinstance(data, dict) and "jobs" in data:
        data = data["jobs"]
    if not isinstance(data, list):
        raise ValueError('job file must be a JSON list or {"jobs": [...]}')
    return data


def validate_jobs(jobs: object) -> list[str]:
    """Return a list of human-readable schema errors (empty = valid)."""
    errors: list[str] = []
    if not isinstance(jobs, list):
        return ['jobs must be a list or {"jobs": [...]}']
    for i, job in enumerate(jobs):
        if not isinstance(job, dict):
            errors.append(f"job {i}: not an object")
            continue
        kind = job.get("kind")
        if kind not in JOB_KINDS:
            errors.append(
                f"job {i}: unknown kind {kind!r} (known: {', '.join(JOB_KINDS)})"
            )
            continue
        if not _slug_ok(job.get("name")):
            errors.append(
                f"job {i} ({kind}): needs a slug name (letters, digits, '-', '_')"
            )
        if kind == "text":
            prompt = job.get("prompt")
            if not isinstance(prompt, str) or not prompt.strip():
                errors.append(f"job {i} (text): needs a non-empty prompt")
        elif kind == "image":
            if job.get("suite") not in gen_from_image.SUITES:
                errors.append(
                    f"job {i} (image): unknown suite {job.get('suite')!r} "
                    f"(known: {', '.join(sorted(gen_from_image.SUITES))})"
                )
            image = job.get("image")
            if not isinstance(image, str) or not image.strip():
                errors.append(f"job {i} (image): needs an image path")
            if "height" in job and not isinstance(job["height"], (int, float)):
                errors.append(f"job {i} (image): height must be a number")
        elif kind == "normalize":
            mesh = job.get("mesh")
            if not isinstance(mesh, str) or not mesh.strip():
                errors.append(f"job {i} (normalize): needs a mesh path")
            if "height" in job and not isinstance(job["height"], (int, float)):
                errors.append(f"job {i} (normalize): height must be a number")
        if "out" in job and (not isinstance(job["out"], str) or not job["out"]):
            errors.append(f"job {i} ({kind}): out must be a path string")
        if "seed" in job and not isinstance(job["seed"], int):
            errors.append(f"job {i} ({kind}): seed must be an integer")
    return errors


def _resolve(root: Path, value: str) -> Path:
    p = Path(value)
    return p if p.is_absolute() else (root / p)


def _run_one(index: int, job: dict, root: Path) -> dict:
    kind = str(job.get("kind"))
    name = str(job.get("name"))
    entry = {
        "index": index,
        "kind": kind,
        "name": name,
        "status": "failed",
        "result": None,
        "error": None,
    }
    try:
        if kind == "text":
            out = _resolve(root, job["out"]) if job.get("out") else (src_dir(root) / f"{name}.png")
            result = gen_from_text.generate(
                str(job["prompt"]),
                name,
                out,
                negative_prompt=str(job.get("negative_prompt", "")),
                seed=int(job.get("seed", 0)),
                steps=job.get("steps"),
                guidance=job.get("guidance"),
                width=int(job.get("width", 1024)),
                height=int(job.get("height", 1024)),
                model=job.get("model"),
                cpu_offload=bool(job.get("cpu_offload", False)),
                device=job.get("device"),
            )
        elif kind == "image":
            image_path = _resolve(root, str(job["image"]))
            if not image_path.exists():
                raise RuntimeError(f"reference image not found: {image_path}")
            out = _resolve(root, job["out"]) if job.get("out") else (scratch_dir(root) / f"{name}.glb")
            raw = gen_from_image.run_suite(
                str(job["suite"]),
                image_path,
                name,
                scratch_dir(root),
                device=str(job.get("device", "cuda:0")),
                model_id=job.get("model"),
                chunk_size=int(job.get("chunk_size", 8192)),
                mc_resolution=int(job.get("mc_resolution", 256)),
                no_remove_bg=bool(job.get("no_remove_bg", False)),
            )
            result = gen_from_image.normalize_to_contract(
                raw, name, float(job.get("height", 1.0)), out
            )
        elif kind == "normalize":
            mesh_path = _resolve(root, str(job["mesh"]))
            if not mesh_path.exists():
                raise RuntimeError(f"raw mesh not found: {mesh_path}")
            out = _resolve(root, job["out"]) if job.get("out") else (scratch_dir(root) / f"{name}.glb")
            result = gen_from_image.normalize_to_contract(
                mesh_path, name, float(job.get("height", 1.0)), out
            )
        else:
            raise RuntimeError(f"unknown kind {kind!r}")
        entry["status"] = "ok"
        entry["result"] = str(result)
    except Exception as exc:  # noqa: BLE001 -- the manifest records every failure
        entry["error"] = f"{type(exc).__name__}: {exc}"
        print(f"[jobs] job {index} ({kind} {name}) FAILED: {entry['error']}", file=sys.stderr)
    return entry


def run_jobs(jobs: list, root: Path, manifest_path: Path | None = None) -> dict:
    """Run every job, write the manifest, and return it."""
    root = Path(root)
    results: list[dict] = []
    for i, job in enumerate(jobs):
        print(f"[jobs] job {i + 1}/{len(jobs)}: {job.get('kind')} '{job.get('name')}'")
        results.append(_run_one(i, job, root))
    manifest = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "root": str(root),
        "total": len(results),
        "ok": sum(1 for r in results if r["status"] == "ok"),
        "failed": sum(1 for r in results if r["status"] != "ok"),
        "jobs": results,
    }
    target = Path(manifest_path) if manifest_path is not None else (scratch_dir(root) / "manifest.json")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[jobs] manifest -> {target} ({manifest['ok']} ok, {manifest['failed']} failed)")
    return manifest


def _describe(job: dict) -> str:
    kind = job.get("kind")
    if kind == "text":
        return f"text '{job.get('name')}' -> game/data/art/src/{job.get('name')}.png"
    if kind == "image":
        return (
            f"image '{job.get('name')}' suite={job.get('suite')} "
            f"image={job.get('image')} height={job.get('height', 1.0)}"
        )
    return (
        f"normalize '{job.get('name')}' mesh={job.get('mesh')} "
        f"height={job.get('height', 1.0)}"
    )


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Lane D batch job runner (text -> image -> normalize)."
    )
    ap.add_argument("--jobs", required=True, type=Path,
                    help="JSON job file (see scripts/gpu/jobs.example.json)")
    ap.add_argument("--root", type=Path, default=REPO_ROOT,
                    help="repo root for relative paths (default: this checkout)")
    ap.add_argument("--manifest", type=Path, default=None,
                    help="manifest path (default game/data/art/out/manifest.json)")
    ap.add_argument("--validate-only", action="store_true",
                    help="validate the job file and exit without running anything")
    ap.add_argument("--dry-run", action="store_true",
                    help="validate and print the planned jobs; run nothing")
    args = ap.parse_args(argv)

    try:
        jobs = load_jobs(args.jobs)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(f"[jobs] cannot read job file {args.jobs}: {exc}", file=sys.stderr)
        return 2
    errors = validate_jobs(jobs)
    if errors:
        print(f"[jobs] invalid job file {args.jobs}:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 2
    print(f"[jobs] {len(jobs)} job(s) valid")
    if args.validate_only:
        return 0
    if args.dry_run:
        for i, job in enumerate(jobs):
            print(f"[dry-run] job {i + 1}: {_describe(job)}")
        return 0

    manifest = run_jobs(jobs, args.root, args.manifest)
    return 0 if manifest["failed"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
