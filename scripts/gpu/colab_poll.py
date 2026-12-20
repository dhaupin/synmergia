#!/usr/bin/env python3
"""Colab-side poll-and-run worker for the GPU job queue (Lane D, option 1).

The queue lives on a dedicated git branch (default `gpu-jobs`) of this repo,
so the CPU side adds work by pushing ONE small JSON file and the Colab
session pushes the results back:

    queue/inbox/<batch>.json     job list dropped by the CPU side
    queue/inputs/<name>.png      reference images uploaded with the batch
    queue/done/<batch>.json      the same file after the batch ran
    queue/outbox/<batch>.json    status: ok | failed | invalid + job rows
    queue/artifacts/<batch>/     generated files: src/<name>.png, out/<name>.glb, ...

An image job can point at a reference committed to cairn
(game/data/art/src/<name>.png), at a text job's output in the same batch, or
at a reference uploaded to the queue branch (queue/inputs/<name>.png). Before
a batch runs, queue/inputs/ is copied into the main checkout so those paths
resolve without committing the reference to cairn.

Colab cell (leave it running):

    python3 scripts/gpu/colab_poll.py \
        --remote https://github.com/dhaupin/synmergia.git \
        --branch gpu-jobs --queue-dir /content/synmergia_queue \
        --poll-seconds 20 --max-minutes 600

Push auth: put a GitHub fine-grained PAT (Contents: read and write on
dhaupin/synmergia) in Colab Secrets as GITHUB_TOKEN. The token reaches git
only through a GIT_ASKPASS helper (read from the SYN_GIT_TOKEN env var); it
is never written into a remote URL and never printed.

Modes:
  (default)   poll forever (bounded by --max-minutes; 0 = until stopped)
  --once      one sweep, then exit (0 = every pending batch ok, else 1)
  --jobs FILE run one local job file immediately (no queue, no git)

The job schema is the run_jobs.py schema (kinds: text, image, normalize).
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import run_jobs  # noqa: E402

REPO_ROOT = HERE.parents[1]
DEFAULT_REMOTE = "https://github.com/dhaupin/synmergia.git"
DEFAULT_BRANCH = "gpu-jobs"
INBOX = "queue/inbox"
INPUTS = "queue/inputs"
DONE = "queue/done"
OUTBOX = "queue/outbox"
ARTIFACTS = "queue/artifacts"
ART_PREFIX = "game/data/art/"


# --------------------------------------------------------------------------
# Git plumbing. All git calls go through run_git(); the token only reaches
# git as the SYN_GIT_TOKEN env var read by the GIT_ASKPASS helper script.
# --------------------------------------------------------------------------
def write_askpass(queue_dir: Path) -> Path:
    """Write the GIT_ASKPASS helper next to the queue repo and return it."""
    helper = Path(queue_dir).resolve().parent / ".syn_git_askpass.sh"
    helper.write_text(
        "#!/bin/sh\n"
        'case "$1" in\n'
        '  *Username*) echo "x-access-token" ;;\n'
        '  *) echo "$SYN_GIT_TOKEN" ;;\n'
        "esac\n",
        encoding="ascii",
    )
    helper.chmod(0o700)
    return helper


def git_env(token: str | None, askpass: Path | None) -> dict:
    env = os.environ.copy()
    env["GIT_TERMINAL_PROMPT"] = "0"
    if token:
        env["SYN_GIT_TOKEN"] = token
        if askpass is not None:
            env["GIT_ASKPASS"] = str(askpass)
    return env


def run_git(args: list[str], cwd: Path, token: str | None = None,
            askpass: Path | None = None, check: bool = True) -> subprocess.CompletedProcess:
    proc = subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        env=git_env(token, askpass),
        capture_output=True,
        text=True,
    )
    if check and proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or "").strip()[-400:]
        raise RuntimeError(f"git {args[0]} failed ({proc.returncode}): {detail}")
    return proc


def push_queue(queue_dir: Path, branch: str = DEFAULT_BRANCH, token: str | None = None,
               askpass: Path | None = None, retries: int = 3) -> None:
    """Push HEAD to origin/<branch>, rebasing on a rejected push."""
    q = Path(queue_dir)
    last = ""
    for _ in range(max(1, retries)):
        r = run_git(["push", "origin", f"HEAD:{branch}"], q, token, askpass, check=False)
        if r.returncode == 0:
            return
        last = (r.stderr or r.stdout or "").strip()[-400:]
        run_git(["fetch", "origin", branch], q, token, askpass, check=False)
        rb = run_git(["pull", "--rebase", "origin", branch], q, token, askpass, check=False)
        if rb.returncode != 0:
            run_git(["rebase", "--abort"], q, token, askpass, check=False)
            detail = (rb.stderr or rb.stdout or "").strip()[-200:]
            last = f"{last} | rebase: {detail}"
            break
    raise RuntimeError(f"git push origin {branch} failed: {last}")


def ensure_queue_repo(queue_dir: Path, remote_url: str, branch: str = DEFAULT_BRANCH,
                      token: str | None = None, askpass: Path | None = None) -> Path:
    """Create or refresh the small queue clone; create the branch if missing."""
    q = Path(queue_dir)
    if not (q / ".git").is_dir():
        if q.exists() and any(q.iterdir()):
            raise RuntimeError(f"queue dir exists and is not a git repository: {q}")
        q.mkdir(parents=True, exist_ok=True)
        run_git(["init", "-q"], q, token, askpass)
        run_git(["remote", "add", "origin", remote_url], q, token, askpass)
    else:
        cur = run_git(["remote", "get-url", "origin"], q, token, askpass, check=False)
        if cur.returncode != 0:
            run_git(["remote", "add", "origin", remote_url], q, token, askpass)
        elif cur.stdout.strip() != remote_url:
            run_git(["remote", "set-url", "origin", remote_url], q, token, askpass)
    for key, value in (("user.name", "synmergia-gpu-bot"),
                       ("user.email", "gpu-bot@synmergia.invalid")):
        have = run_git(["config", "--get", key], q, token, askpass, check=False)
        if have.returncode != 0:
            run_git(["config", key, value], q, token, askpass)
    fetched = run_git(["fetch", "origin", branch], q, token, askpass, check=False)
    if fetched.returncode == 0:
        run_git(["checkout", "-q", "-B", branch, f"origin/{branch}"], q, token, askpass)
        return q
    local = run_git(["rev-parse", "--verify", "--quiet", f"refs/heads/{branch}"],
                    q, token, askpass, check=False)
    if local.returncode != 0:
        run_git(["checkout", "-q", "--orphan", branch], q, token, askpass)
        run_git(["commit", "-q", "--allow-empty", "-m", "gpu queue: init"], q, token, askpass)
    else:
        run_git(["checkout", "-q", branch], q, token, askpass)
    push_queue(q, branch, token, askpass)
    return q


def sync_queue(queue_dir: Path, branch: str = DEFAULT_BRANCH, token: str | None = None,
               askpass: Path | None = None) -> None:
    """Push any leftover local commit, then reset to origin/<branch>."""
    q = Path(queue_dir)
    run_git(["fetch", "origin", branch], q, token, askpass)
    ahead = run_git(["rev-list", "--count", f"origin/{branch}..HEAD"], q, token, askpass)
    if int((ahead.stdout or "0").strip() or "0") > 0:
        push_queue(q, branch, token, askpass)
        run_git(["fetch", "origin", branch], q, token, askpass)
    run_git(["reset", "--hard", "-q", f"origin/{branch}"], q, token, askpass)
    run_git(["clean", "-fdq"], q, token, askpass)


def commit_and_push(queue_dir: Path, branch: str, token: str | None,
                    askpass: Path | None, message: str, log=print) -> None:
    q = Path(queue_dir)
    run_git(["add", "-A"], q, token, askpass)
    st = run_git(["status", "--porcelain"], q, token, askpass)
    if (st.stdout or "").strip():
        run_git(["commit", "-q", "-m", message], q, token, askpass)
        log(f"[poll] committed: {message}")
    push_queue(q, branch, token, askpass)


# --------------------------------------------------------------------------
# Batch execution + result packaging.
# --------------------------------------------------------------------------
def gpu_info() -> dict:
    info = {"device": None, "vram_gb": None}
    try:
        import torch  # type: ignore
        if torch.cuda.is_available():
            info["device"] = str(torch.cuda.get_device_name(0))
            props = torch.cuda.get_device_properties(0)
            info["vram_gb"] = round(props.total_memory / (1024 ** 3), 1)
    except Exception:  # noqa: BLE001 -- a CPU box simply reports no GPU
        pass
    return info


def artifact_rel(rel: str) -> str:
    """Map game/data/art/<x> to <x> inside queue/artifacts/<batch>/."""
    return rel[len(ART_PREFIX):] if rel.startswith(ART_PREFIX) else rel


def _snapshot(root: Path) -> dict:
    seen: dict[str, tuple[int, int]] = {}
    base = Path(root) / "game" / "data" / "art"
    for sub in ("src", "out"):
        d = base / sub
        if not d.is_dir():
            continue
        for p in sorted(d.rglob("*")):
            if p.is_file():
                st = p.stat()
                seen[p.relative_to(root).as_posix()] = (st.st_size, st.st_mtime_ns)
    return seen


def _changed_files(root: Path, before: dict, after: dict) -> list[str]:
    return sorted(k for k, v in after.items() if before.get(k) != v)


def stage_inputs(queue_dir: Path, root: Path) -> list[str]:
    """Copy queue/inputs/ from the queue branch into the main checkout.

    Image jobs that use their own reference art point at
    queue/inputs/<file>.png; staging keeps that path valid for run_jobs.py
    without committing the reference image to cairn.
    """
    src = Path(queue_dir) / INPUTS
    if not src.is_dir():
        return []
    dest = Path(root) / INPUTS
    dest.mkdir(parents=True, exist_ok=True)
    staged: list[str] = []
    for item in sorted(src.rglob("*")):
        if not item.is_file():
            continue
        rel = item.relative_to(src)
        target = dest / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(item, target)
        staged.append(f"{INPUTS}/{rel.as_posix()}")
    return staged


def process_batch(queue_dir: Path, root: Path, batch_file: Path,
                  token: str | None = None, askpass: Path | None = None,
                  branch: str = DEFAULT_BRANCH, log=print) -> dict:
    """Run one inbox batch file and write its outbox status + artifacts."""
    q = Path(queue_dir)
    root = Path(root)
    batch = Path(batch_file).stem
    stamp = datetime.now(timezone.utc).isoformat()
    status = {
        "batch": batch,
        "status": "failed",
        "generated_at": stamp,
        "gpu": gpu_info(),
        "total": 0,
        "ok": 0,
        "failed": 0,
        "errors": [],
        "jobs": [],
        "manifest": None,
        "inputs": [],
        "artifacts": [],
    }
    art_dir = q / ARTIFACTS / batch
    art_dir.mkdir(parents=True, exist_ok=True)

    try:
        jobs = run_jobs.load_jobs(batch_file)
    except Exception as exc:  # noqa: BLE001 -- invalid JSON is a recorded outcome
        status["status"] = "invalid"
        status["errors"] = [f"cannot read job file: {type(exc).__name__}: {exc}"]
        jobs = None

    if jobs is not None:
        errors = run_jobs.validate_jobs(jobs)
        if errors:
            status["status"] = "invalid"
            status["errors"] = errors
            status["total"] = len(jobs) if isinstance(jobs, list) else 0
        else:
            status["total"] = len(jobs)
            status["inputs"] = stage_inputs(q, root)
            before = _snapshot(root)
            manifest_path = root / "game" / "data" / "art" / "out" / f"manifest_{batch}.json"
            try:
                manifest = run_jobs.run_jobs(jobs, root, manifest_path)
                status["ok"] = int(manifest.get("ok", 0))
                status["failed"] = int(manifest.get("failed", 0))
                status["jobs"] = [
                    {
                        "index": row.get("index"),
                        "kind": row.get("kind"),
                        "name": row.get("name"),
                        "status": row.get("status"),
                        "result": row.get("result"),
                        "error": row.get("error"),
                    }
                    for row in manifest.get("jobs", [])
                ]
                status["status"] = "ok" if status["failed"] == 0 else "failed"
                rel_manifest = f"out/manifest_{batch}.json"
                if (art_dir / rel_manifest).is_file():
                    status["manifest"] = rel_manifest
            except Exception as exc:  # noqa: BLE001 -- record, never crash the worker
                status["status"] = "failed"
                status["errors"] = [f"{type(exc).__name__}: {exc}"]
            after = _snapshot(root)
            for rel in _changed_files(root, before, after):
                source = root / rel
                dest_rel = artifact_rel(rel)
                dest = art_dir / dest_rel
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(source, dest)
                status["artifacts"].append(dest_rel)

    outbox = q / OUTBOX / f"{batch}.json"
    outbox.parent.mkdir(parents=True, exist_ok=True)
    outbox.write_text(json.dumps(status, indent=2) + "\n", encoding="utf-8")
    done = q / DONE / Path(batch_file).name
    done.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(batch_file), str(done))
    log(f"[poll] batch {batch}: {status['status']} "
        f"({status['ok']} ok, {status['failed']} failed, "
        f"{len(status['artifacts'])} artifact(s))")
    return status


def process_sweep(queue_dir: Path, root: Path, branch: str = DEFAULT_BRANCH,
                  token: str | None = None, askpass: Path | None = None,
                  log=print) -> list[dict]:
    """Sync the queue, run every inbox batch in name order, push each result."""
    q = Path(queue_dir)
    root = Path(root)
    sync_queue(q, branch, token, askpass)
    inbox = q / INBOX
    batch_files = sorted(inbox.glob("*.json")) if inbox.is_dir() else []
    results: list[dict] = []
    for batch_file in batch_files:
        status = process_batch(q, root, batch_file, token, askpass, branch, log=log)
        commit_and_push(q, branch, token, askpass,
                        f"gpu queue: {status['batch']} {status['status']}", log=log)
        results.append(status)
    return results


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------
def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Colab-side poll-and-run worker for the GPU job queue."
    )
    ap.add_argument("--remote", default=DEFAULT_REMOTE,
                    help=f"git remote URL of the repo (default: {DEFAULT_REMOTE})")
    ap.add_argument("--branch", default=DEFAULT_BRANCH,
                    help=f"queue branch (default: {DEFAULT_BRANCH})")
    ap.add_argument("--queue-dir", type=Path, default=Path("/content/synmergia_queue"),
                    help="small queue clone directory (default /content/synmergia_queue)")
    ap.add_argument("--root", type=Path, default=REPO_ROOT,
                    help="main repo checkout that job paths resolve against")
    ap.add_argument("--poll-seconds", type=float, default=20.0,
                    help="seconds between queue checks (default 20)")
    ap.add_argument("--max-minutes", type=float, default=600.0,
                    help="stop after this many minutes; 0 = run until stopped (default 600)")
    ap.add_argument("--once", action="store_true",
                    help="run one sweep and exit (1 if any batch was not ok)")
    ap.add_argument("--jobs", type=Path, default=None,
                    help="run this local job file immediately (no queue, no git)")
    ap.add_argument("--token-env", default="GITHUB_TOKEN",
                    help="env var holding the GitHub push token (default GITHUB_TOKEN)")
    args = ap.parse_args(argv)

    root = Path(args.root)

    if args.jobs is not None:
        try:
            jobs = run_jobs.load_jobs(args.jobs)
        except (OSError, ValueError, json.JSONDecodeError) as exc:
            print(f"[poll] cannot read job file {args.jobs}: {exc}", file=sys.stderr)
            return 2
        errors = run_jobs.validate_jobs(jobs)
        if errors:
            print(f"[poll] invalid job file {args.jobs}:", file=sys.stderr)
            for err in errors:
                print(f"  - {err}", file=sys.stderr)
            return 2
        manifest = run_jobs.run_jobs(jobs, root)
        return 0 if manifest["failed"] == 0 else 1

    token = os.environ.get(args.token_env, "").strip() or None
    q = Path(args.queue_dir)
    q.parent.mkdir(parents=True, exist_ok=True)
    askpass = write_askpass(q)
    try:
        ensure_queue_repo(q, args.remote, args.branch, token, askpass)
    except RuntimeError as exc:
        print(f"[poll] cannot prepare queue repo: {exc}", file=sys.stderr)
        return 1

    if args.once:
        try:
            results = process_sweep(q, root, args.branch, token, askpass)
        except RuntimeError as exc:
            print(f"[poll] sweep error: {exc}", file=sys.stderr)
            return 1
        return 0 if all(r["status"] == "ok" for r in results) else 1

    if token is None:
        print(f"[poll] WARNING: {args.token_env} is not set; "
              "results cannot be pushed back.", flush=True)
    print(f"[poll] watching {args.remote} branch {args.branch} every "
          f"{args.poll_seconds:g}s (stop the cell to end)", flush=True)
    deadline = time.monotonic() + args.max_minutes * 60.0 if args.max_minutes > 0 else None
    errors_in_row = 0
    try:
        while True:
            try:
                results = process_sweep(q, root, args.branch, token, askpass)
                errors_in_row = 0
                for st in results:
                    print(f"[poll] batch {st['batch']}: {st['status']} "
                          f"({st['ok']} ok, {st['failed']} failed)", flush=True)
            except RuntimeError as exc:
                errors_in_row += 1
                print(f"[poll] sweep error ({errors_in_row}): {exc}",
                      file=sys.stderr, flush=True)
                if errors_in_row >= 5:
                    print("[poll] stopping after 5 sweep errors in a row",
                          file=sys.stderr, flush=True)
                    return 1
            if deadline is not None and time.monotonic() >= deadline:
                print("[poll] max minutes reached; stopping", flush=True)
                return 0
            time.sleep(max(0.0, args.poll_seconds))
    except KeyboardInterrupt:
        print("[poll] stopped by user", flush=True)
        return 0


if __name__ == "__main__":
    sys.exit(main())
