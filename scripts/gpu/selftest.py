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
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[1]
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import colab_poll  # noqa: E402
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
    for script in ("gen_from_image.py", "gen_from_text.py", "run_jobs.py",
                   "colab_poll.py", "queue_submit.py"):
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
    check("secrets cell also reads GITHUB_TOKEN",
          "GITHUB_TOKEN" in code_src and "userdata.get(" in code_src)
    check("queue worker cell runs colab_poll.py on the gpu-jobs branch",
          "colab_poll.py" in code_src and "gpu-jobs" in code_src
          and "--queue-dir" in code_src and "--poll-seconds" in code_src)
    check("markdown documents the queue layout",
          "queue/inbox" in md_src and "queue/outbox" in md_src
          and "queue/artifacts" in md_src and "queue/inputs" in md_src)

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

    # --- 8. Queue protocol (branch gpu-jobs) on CPU -------------------------
    _queue_checks(py)

    print(f"\ngpu rig selftest: {PASSED} passed, {FAILED} failed")
    return 0 if FAILED == 0 else 1


def _queue_checks(py: str) -> None:
    """Prove submit -> poll -> push on a local bare git remote (no GPU)."""
    with tempfile.TemporaryDirectory(prefix="syn_gpu_queue_test_") as td_str:
        td = Path(td_str)
        remote = td / "remote.git"
        init = subprocess.run(["git", "init", "--bare", "-q", str(remote)],
                              capture_output=True, text=True)
        check("queue: bare test remote created", init.returncode == 0,
              init.stderr.strip()[:120])
        root = td / "repo"
        (root / "game" / "data" / "art" / "src").mkdir(parents=True)
        (root / "game" / "data" / "art" / "out").mkdir(parents=True)

        batch_one = td / "first_batch.json"
        batch_one.write_text(json.dumps({"jobs": [{
            "kind": "text",
            "name": "enemy_wolf",
            "prompt": "a lean grey wolf, full body, plain background",
        }]}), encoding="utf-8")

        # Submit a valid batch (creates the gpu-jobs branch on the bare remote).
        r = run([py, str(HERE / "queue_submit.py"), "--jobs", str(batch_one),
                 "--batch", "first_batch", "--remote", str(remote)])
        check("queue_submit pushes a valid batch", r.returncode == 0,
              (r.stderr or r.stdout).strip()[-200:])
        r = run(["git", "--git-dir", str(remote), "show",
                 "gpu-jobs:queue/inbox/first_batch.json"])
        check("submitted job lands at gpu-jobs:queue/inbox/<batch>.json",
              r.returncode == 0 and "enemy_wolf" in r.stdout, r.stderr.strip()[:160])

        r = run([py, str(HERE / "queue_submit.py"), "--jobs", str(batch_one),
                 "--batch", "first_batch", "--remote", str(remote)])
        check("duplicate batch id is refused",
              r.returncode == 1 and "already exists" in (r.stderr + r.stdout),
              (r.stderr + r.stdout)[-160:])

        bad = td / "bad_jobs.json"
        bad.write_text(json.dumps({"jobs": [{"kind": "teleport", "name": "x"}]}),
                       encoding="utf-8")
        r = run([py, str(HERE / "queue_submit.py"), "--jobs", str(bad),
                 "--batch", "bad_batch", "--remote", str(remote)])
        check("invalid job file is refused before it reaches the queue",
              r.returncode == 2 and "unknown kind" in (r.stderr + r.stdout),
              (r.stderr + r.stdout)[-160:])

        queue_dir = td / "queue"
        poll_base = [py, str(HERE / "colab_poll.py"), "--remote", str(remote),
                     "--branch", "gpu-jobs", "--queue-dir", str(queue_dir),
                     "--root", str(root), "--once"]

        # On CPU the text job fails cleanly (no torch/diffusers) and is recorded.
        r = run(poll_base)
        check("colab_poll --once exits 1 when a job fails", r.returncode == 1,
              f"rc={r.returncode} out={r.stdout[-160:]} err={r.stderr[-160:]}")
        show = run(["git", "--git-dir", str(remote), "show",
                    "gpu-jobs:queue/outbox/first_batch.json"])
        outbox = {}
        try:
            outbox = json.loads(show.stdout) if show.returncode == 0 else {}
        except json.JSONDecodeError:
            outbox = {}
        check("poller writes outbox status failed with the job error",
              outbox.get("status") == "failed" and outbox.get("failed") == 1
              and any("diffusers" in str(j.get("error") or "")
                      for j in outbox.get("jobs", [])),
              str(outbox)[:200])
        r = run(["git", "--git-dir", str(remote), "show",
                 "gpu-jobs:queue/done/first_batch.json"])
        check("finished batch moves inbox -> done", r.returncode == 0)
        r = run(["git", "--git-dir", str(remote), "cat-file", "-e",
                 "gpu-jobs:queue/inbox/first_batch.json"])
        check("processed batch is removed from inbox", r.returncode != 0)
        r = run(["git", "--git-dir", str(remote), "cat-file", "-e",
                 "gpu-jobs:queue/artifacts/first_batch/out/manifest_first_batch.json"])
        check("poller stores the manifest artifact", r.returncode == 0)
        url = run(["git", "-C", str(queue_dir), "remote", "get-url", "origin"])
        check("queue clone remote URL carries no token",
              url.returncode == 0 and "@" not in url.stdout.strip()
              and url.stdout.strip() == str(remote))
        helper = colab_poll.write_askpass(queue_dir)
        helper_text = helper.read_text(encoding="ascii")
        env = colab_poll.git_env("probe-token-xyz", helper)
        check("askpass helper reads the token from env, never from the script",
              "probe-token-xyz" not in helper_text
              and "$SYN_GIT_TOKEN" in helper_text
              and env.get("SYN_GIT_TOKEN") == "probe-token-xyz")
        check("askpass helper is owner-only executable",
              (helper.stat().st_mode & 0o777) == 0o700,
              oct(helper.stat().st_mode & 0o777))

        # A schema-invalid file that was pushed by hand is recorded, not fatal.
        askpass = colab_poll.write_askpass(queue_dir)
        bad_on_queue = queue_dir / colab_poll.INBOX / "bad_on_queue.json"
        bad_on_queue.parent.mkdir(parents=True, exist_ok=True)
        bad_on_queue.write_text(json.dumps({"jobs": [{"kind": "teleport", "name": "x"}]}),
                                encoding="utf-8")
        colab_poll.commit_and_push(queue_dir, "gpu-jobs", None, askpass,
                                   "test: invalid batch", log=lambda *a, **k: None)
        r = run(poll_base)
        show = run(["git", "--git-dir", str(remote), "show",
                    "gpu-jobs:queue/outbox/bad_on_queue.json"])
        bad_out = {}
        try:
            bad_out = json.loads(show.stdout) if show.returncode == 0 else {}
        except json.JSONDecodeError:
            bad_out = {}
        check("invalid batch pushed by hand is recorded as invalid and moved to done",
              r.returncode == 1 and bad_out.get("status") == "invalid"
              and any("unknown kind" in e for e in bad_out.get("errors", []))
              and run(["git", "--git-dir", str(remote), "cat-file", "-e",
                       "gpu-jobs:queue/done/bad_on_queue.json"]).returncode == 0,
              str(bad_out)[:200])

        # Reference PNG uploads: queue/inputs/<name>.png travels with the batch.
        png_bytes = b"\x89PNG\r\n\x1a\n" + b"fake-body"
        ref_png = td / "wolf_ref.png"
        ref_png.write_bytes(png_bytes)

        missing_batch = td / "missing_input.json"
        missing_batch.write_text(json.dumps({"jobs": [{
            "kind": "image", "suite": "triposr", "name": "ref_wolf",
            "image": "queue/inputs/not_there.png", "height": 1.0,
        }]}), encoding="utf-8")
        r = run([py, str(HERE / "queue_submit.py"), "--jobs", str(missing_batch),
                 "--batch", "missing_input", "--remote", str(remote)])
        check("missing queue reference input is refused before push",
              r.returncode == 2 and "not uploaded" in (r.stderr + r.stdout),
              (r.stderr + r.stdout)[-200:])

        fake_png = td / "not_a_png.png"
        fake_png.write_bytes(b"plain text, not a png")
        r = run([py, str(HERE / "queue_submit.py"), "--jobs", str(batch_one),
                 "--batch", "bad_png", "--image", str(fake_png),
                 "--remote", str(remote)])
        check("non-PNG reference image is refused",
              r.returncode == 2 and "not a PNG" in (r.stderr + r.stdout),
              (r.stderr + r.stdout)[-160:])

        # Success path with a fake runner (no trimesh/torch in the sandbox).
        batch_two = td / "second_batch.json"
        batch_two.write_text(json.dumps({"jobs": [
            {"kind": "image", "suite": "triposr", "name": "ref_wolf",
             "image": "queue/inputs/wolf_ref.png", "height": 1.0},
            {"kind": "normalize", "mesh": "raw.glb", "name": "fake_prop",
             "height": 1.0},
        ]}), encoding="utf-8")
        r = run([py, str(HERE / "queue_submit.py"), "--jobs", str(batch_two),
                 "--batch", "second_batch", "--image", str(ref_png),
                 "--remote", str(remote)])
        check("batch with a reference PNG submits to the existing queue branch",
              r.returncode == 0, (r.stderr or r.stdout).strip()[-200:])
        r = run(["git", "--git-dir", str(remote), "cat-file", "-e",
                 "gpu-jobs:queue/inputs/wolf_ref.png"])
        size = run(["git", "--git-dir", str(remote), "cat-file", "-s",
                    "gpu-jobs:queue/inputs/wolf_ref.png"])
        check("reference PNG lands at gpu-jobs:queue/inputs/<name>.png",
              r.returncode == 0 and size.stdout.strip() == str(len(png_bytes)),
              f"rc={r.returncode} size={size.stdout.strip()}")

        alt_dir = td / "alt"
        alt_dir.mkdir()
        alt_ref = alt_dir / "wolf_ref.png"
        alt_ref.write_bytes(png_bytes + b"different")
        r = run([py, str(HERE / "queue_submit.py"), "--jobs", str(batch_two),
                 "--batch", "dupe_input", "--image", str(alt_ref),
                 "--remote", str(remote)])
        check("queue input with different content under the same name is refused",
              r.returncode == 1 and "different content" in (r.stderr + r.stdout),
              (r.stderr + r.stdout)[-160:])

        orig_run = colab_poll.run_jobs.run_jobs
        staged_seen: list[str] = []

        def _fake_run_jobs(jobs, run_root, manifest_path=None):
            run_root = Path(run_root)
            rows = []
            for i, j in enumerate(jobs):
                name = str(j.get("name"))
                image_ref = str(j.get("image", ""))
                if image_ref.startswith(colab_poll.INPUTS + "/"):
                    staged_path = run_root / image_ref
                    if staged_path.is_file() and staged_path.read_bytes() == png_bytes:
                        staged_seen.append(image_ref)
                out = run_root / "game" / "data" / "art" / "out" / f"{name}.glb"
                out.parent.mkdir(parents=True, exist_ok=True)
                out.write_bytes(b"glb-bytes-" + name.encode("ascii"))
                rows.append({
                    "index": i, "kind": j.get("kind"), "name": name,
                    "status": "ok", "result": str(out), "error": None,
                })
            manifest = {"total": len(jobs), "ok": len(jobs), "failed": 0,
                        "jobs": rows}
            if manifest_path is not None:
                Path(manifest_path).write_text(json.dumps(manifest), encoding="utf-8")
            return manifest

        colab_poll.run_jobs.run_jobs = _fake_run_jobs
        try:
            results = colab_poll.process_sweep(queue_dir, root, "gpu-jobs", None,
                                               askpass, log=lambda *a, **k: None)
        finally:
            colab_poll.run_jobs.run_jobs = orig_run
        ok_status = results[0] if results else {}
        check("successful batch reports status ok",
              ok_status.get("status") == "ok" and ok_status.get("ok") == 2,
              str(ok_status)[:200])
        check("queue reference PNG is staged into the checkout for the job",
              staged_seen == ["queue/inputs/wolf_ref.png"]
              and ok_status.get("inputs") == ["queue/inputs/wolf_ref.png"],
              f"seen={staged_seen} inputs={ok_status.get('inputs')}")
        check("successful batch copies artifacts into queue/artifacts/<batch>/",
              {"out/ref_wolf.glb", "out/fake_prop.glb",
               "out/manifest_second_batch.json"}.issubset(set(ok_status.get("artifacts", []))),
              str(ok_status.get("artifacts"))[:200])
        check("staged reference inputs are not copied back as artifacts",
              not any(str(a).startswith("queue/inputs") or str(a).startswith("inputs/")
                      for a in ok_status.get("artifacts", [])),
              str(ok_status.get("artifacts"))[:200])
        check("artifacts are pushed back to the queue branch",
              run(["git", "--git-dir", str(remote), "cat-file", "-e",
                   "gpu-jobs:queue/artifacts/second_batch/out/ref_wolf.glb"]).returncode == 0
              and run(["git", "--git-dir", str(remote), "cat-file", "-e",
                       "gpu-jobs:queue/done/second_batch.json"]).returncode == 0)
        show = run(["git", "--git-dir", str(remote), "show",
                    "gpu-jobs:queue/outbox/second_batch.json"])
        ok_outbox = {}
        try:
            ok_outbox = json.loads(show.stdout) if show.returncode == 0 else {}
        except json.JSONDecodeError:
            ok_outbox = {}
        check("outbox on the remote is ok with the artifact list",
              ok_outbox.get("status") == "ok"
              and "out/ref_wolf.glb" in ok_outbox.get("artifacts", []),
              str(ok_outbox)[:200])
        results = colab_poll.process_sweep(queue_dir, root, "gpu-jobs", None,
                                           askpass, log=lambda *a, **k: None)
        check("empty inbox sweep does nothing", results == [], str(results)[:120])


if __name__ == "__main__":
    sys.exit(main())
