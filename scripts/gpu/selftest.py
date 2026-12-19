#!/usr/bin/env python3
"""CPU-only selftest for the Lane D GPU rig (scripts/gpu/).

Runs with no GPU, no torch, no diffusers and no trimesh installed: it proves
the lazy-import paths, the Colab notebook structure, the job schema, the
honest failure messages and the shell provisioning dry-run.

    python3 scripts/gpu/selftest.py

Exit 0 = every check passed; 1 = at least one failed.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[1]
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import gen_from_image  # noqa: E402
import gen_from_text  # noqa: E402
import run_jobs  # noqa: E402

PASSED = 0
FAILED = 0


def check(label: str, cond: bool, detail: str = "") -> None:
    global PASSED, FAILED
    if cond:
        PASSED += 1
        print(f"  PASS {label}")
    else:
        FAILED += 1
        suffix = f" -- {detail}" if detail else ""
        print(f"  FAIL {label}{suffix}")


def run(cmd: list[str], **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=str(REPO_ROOT), capture_output=True, text=True, **kwargs)


def notebook_source(cell: dict) -> str:
    src = cell.get("source", "")
    if isinstance(src, list):
        return "".join(src)
    return str(src)


def main() -> int:
    py = sys.executable

    # --- 1. CLI --help proves lazy imports --------------------------------
    for script in ("gen_from_image.py", "gen_from_text.py", "run_jobs.py"):
        r = run([py, str(HERE / script), "--help"])
        check(f"{script} --help exits 0", r.returncode == 0, r.stderr.strip()[:200])
        check(f"{script} --help prints usage", "usage:" in (r.stdout or "").lower())

    # --- 2. Colab notebook structure --------------------------------------
    nb_path = HERE / "synmergia_colab.ipynb"
    check("synmergia_colab.ipynb exists", nb_path.is_file())
    nb = {}
    if nb_path.is_file():
        try:
            nb = json.loads(nb_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            check("notebook is valid JSON", False, str(exc))
    check("notebook is valid JSON", bool(nb))
    check("notebook nbformat == 4", nb.get("nbformat") == 4)
    cells = nb.get("cells", [])
    check("notebook has cells", isinstance(cells, list) and len(cells) >= 6)
    code_src = "\n".join(notebook_source(c) for c in cells if c.get("cell_type") == "code")
    md_src = "\n".join(notebook_source(c) for c in cells if c.get("cell_type") == "markdown")
    all_src = code_src + "\n" + md_src
    for cell in cells:
        if cell.get("cell_type") == "code":
            src = notebook_source(cell)
            src_ok = isinstance(cell.get("source"), list) and all(
                isinstance(line, str) and "\n" in line for line in cell["source"]
            )
            if not src_ok and src.strip():
                check("code cell source is a list with newline endings", False, src[:80])
    check("secrets cell reads google.colab.userdata", "userdata.get(" in code_src and "HF_TOKEN" in code_src)
    token_literal = re.search(r"hf_[A-Za-z0-9]{20,}", all_src)
    check("notebook contains no inline HF token", token_literal is None)
    check("clone cell clones the repo", "synmergia.git" in code_src and "git" in code_src)
    check("setup cell runs setup_gpu_env.sh --with-triposr",
          "setup_gpu_env.sh --with-triposr" in code_src)
    check("smoke cell runs gpu_smoke_test.sh", "gpu_smoke_test.sh" in code_src)
    check("generate cell runs run_jobs.py on the example jobs",
          "run_jobs.py --jobs scripts/gpu/jobs.example.json" in code_src)
    check("download cell zips outputs and calls files.download",
          "synmergia_out.zip" in code_src and "files.download" in code_src)
    check("markdown explains the CPU landing steps",
          "game/data/models" in md_src and ("verify" in md_src.lower() or "blender_smoke_test" in md_src))

    # --- 3. Job schema -----------------------------------------------------
    example_path = HERE / "jobs.example.json"
    check("jobs.example.json exists", example_path.is_file())
    examples = run_jobs.load_jobs(example_path)
    errs = run_jobs.validate_jobs(examples)
    check("jobs.example.json validates", errs == [], "; ".join(errs))
    kinds = {job.get("kind") for job in examples}
    check("jobs.example.json covers all kinds", kinds == set(run_jobs.JOB_KINDS), str(kinds))
    bad = run_jobs.validate_jobs([{"kind": "teleport", "name": "x"}])
    check("unknown kind is rejected by name", any("unknown kind" in e for e in bad))
    bad = run_jobs.validate_jobs([{"kind": "text", "name": "x", "prompt": "  "}])
    check("empty text prompt is rejected", any("prompt" in e for e in bad))
    bad = run_jobs.validate_jobs([{"kind": "image", "name": "x", "suite": "nope", "image": "a.png"}])
    check("unknown suite is rejected", any("unknown suite" in e for e in bad))
    check("validate_jobs rejects non-list input", bool(run_jobs.validate_jobs({"kind": "text"})))

    r = run([py, str(HERE / "run_jobs.py"), "--jobs", str(example_path), "--validate-only"])
    check("run_jobs --validate-only exits 0 on example jobs", r.returncode == 0, r.stderr.strip()[:200])
    r = run([py, str(HERE / "run_jobs.py"), "--jobs", str(example_path), "--dry-run"])
    check("run_jobs --dry-run exits 0 and prints the plan",
          r.returncode == 0 and "[dry-run] job 1:" in r.stdout, r.stderr.strip()[:200])

    # --- 4. Missing reference image fails cleanly --------------------------
    r = run([py, str(HERE / "gen_from_image.py"), "--suite", "triposr",
             "--image", "game/data/art/src/does_not_exist_xyz.png", "--name", "probe_missing"])
    check("missing reference image exits non-zero", r.returncode != 0)
    check("missing reference image names the path",
          "reference image not found" in (r.stderr + r.stdout))

    # --- 5. Adapters raise actionable errors when the suite is missing -----
    missing_img = REPO_ROOT / "game" / "data" / "art" / "src" / "does_not_exist_xyz.png"
    try:
        gen_from_image._suite_triposr(missing_img, "probe_missing")
        triposr_msg = ""
    except RuntimeError as exc:
        triposr_msg = str(exc)
    check("TripoSR adapter raises an actionable RuntimeError",
          "TripoSR" in triposr_msg and "setup_gpu_env.sh --with-triposr" in triposr_msg,
          triposr_msg[:160])
    check("TripoSR install hint names the real deps",
          "rembg" in triposr_msg and "omegaconf" in triposr_msg)
    try:
        gen_from_image.run_suite("trellis", missing_img, "probe_missing")
        trellis_msg = ""
    except RuntimeError as exc:
        trellis_msg = str(exc)
    check("unwired TRELLIS hook still refuses loudly",
          "TRELLIS adapter is not wired" in trellis_msg, trellis_msg[:120])
    try:
        gen_from_text.generate("a test prompt", "probe_missing_text")
        text_msg = ""
    except RuntimeError as exc:
        text_msg = str(exc)
    check("text-to-image raises an actionable RuntimeError when diffusers is absent",
          "diffusers" in text_msg and "pip install" in text_msg, text_msg[:160])

    # --- 6. trimesh is optional until normalization ------------------------
    try:
        import trimesh  # noqa: F401
        have_trimesh = True
    except ImportError:
        have_trimesh = False
    if not have_trimesh:
        try:
            gen_from_image.normalize_to_contract(missing_img, "probe_missing", 1.0, None)
            trim_msg = ""
        except RuntimeError as exc:
            trim_msg = str(exc)
        check("normalize without trimesh raises an install hint",
              "trimesh" in trim_msg and "pip install" in trim_msg, trim_msg[:160])
    else:
        print("  SKIP trimesh-missing normalize check (trimesh is installed)")

    # --- 7. Shell + python compile checks ----------------------------------
    for sh in ("setup_gpu_env.sh", "gpu_smoke_test.sh"):
        r = run(["bash", "-n", str(HERE / sh)])
        check(f"{sh} passes bash -n", r.returncode == 0, r.stderr.strip()[:160])
    py_files = sorted(str(p) for p in HERE.glob("*.py"))
    r = run([py, "-m", "py_compile", *py_files])
    check("all scripts/gpu/*.py compile", r.returncode == 0, r.stderr.strip()[:200])

    r = run(["bash", str(HERE / "setup_gpu_env.sh"), "--with-triposr", "--dry-run"])
    out = (r.stdout or "") + (r.stderr or "")
    check("setup --with-triposr --dry-run exits 0", r.returncode == 0, out.strip()[-200:])
    check("dry-run prints the TripoSR clone", "git clone" in out and "TripoSR" in out)
    check("dry-run prints the pip installs", "pip install" in out and "torchmcubes" in out)
    check("dry-run summary reports triposr=1", "triposr=1" in out)

    r = run(["bash", str(HERE / "setup_gpu_env.sh"), "--help"])
    check("setup --help documents --with-triposr", "--with-triposr" in r.stdout, r.stderr[:120])

    print(f"\ngpu rig selftest: {PASSED} passed, {FAILED} failed")
    return 0 if FAILED == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
