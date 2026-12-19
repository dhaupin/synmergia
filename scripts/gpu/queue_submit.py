#!/usr/bin/env python3
"""Submit a job file to the GPU queue branch (CPU-side helper).

    python3 scripts/gpu/queue_submit.py --jobs scripts/gpu/jobs.example.json --batch wolf_01

Validates the job file, writes it to queue/inbox/<batch>.json on the
`gpu-jobs` branch, commits and pushes. The Colab poller (colab_poll.py) picks
it up on its next sweep and pushes the results to queue/outbox/<batch>.json
and queue/artifacts/<batch>/. The working tree is never touched: the helper
uses a throwaway queue clone in a temp dir.

Push auth: uses your normal git credentials; for HTTPS with a token, export
GITHUB_TOKEN (read through a GIT_ASKPASS helper, never put in a URL).

Exit 0 = queued and pushed; 1 = git/push error or duplicate batch id;
2 = invalid job file.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import colab_poll  # noqa: E402
import run_jobs  # noqa: E402

REPO_ROOT = HERE.parents[1]


def _remote_url(explicit: str | None) -> str:
    if explicit:
        return explicit
    proc = subprocess.run(
        ["git", "-C", str(REPO_ROOT), "remote", "get-url", "origin"],
        capture_output=True,
        text=True,
    )
    if proc.returncode == 0 and proc.stdout.strip():
        return proc.stdout.strip()
    return colab_poll.DEFAULT_REMOTE


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Submit a job file to the GPU queue branch (gpu-jobs)."
    )
    ap.add_argument("--jobs", required=True, type=Path,
                    help="job file to submit (run_jobs.py schema)")
    ap.add_argument("--batch", default=None,
                    help="batch id (default: the job file name without .json)")
    ap.add_argument("--branch", default=colab_poll.DEFAULT_BRANCH,
                    help=f"queue branch (default: {colab_poll.DEFAULT_BRANCH})")
    ap.add_argument("--remote", default=None,
                    help="git remote URL or path (default: origin URL)")
    ap.add_argument("--dry-run", action="store_true",
                    help="validate the job file and print the batch id; push nothing")
    ap.add_argument("--token-env", default="GITHUB_TOKEN",
                    help="env var holding the GitHub push token (default GITHUB_TOKEN)")
    args = ap.parse_args(argv)

    jobs_path = Path(args.jobs)
    try:
        jobs = run_jobs.load_jobs(jobs_path)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(f"[submit] cannot read job file {jobs_path}: {exc}", file=sys.stderr)
        return 2
    errors = run_jobs.validate_jobs(jobs)
    if errors:
        print(f"[submit] invalid job file {jobs_path}:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 2

    batch = args.batch or jobs_path.stem
    if not run_jobs._slug_ok(batch):
        print("[submit] batch id must be a slug (letters, digits, '-', '_')",
              file=sys.stderr)
        return 2
    if args.dry_run:
        print(f"[submit] dry run: {len(jobs)} job(s) valid for batch '{batch}' "
              f"on branch '{args.branch}'")
        return 0

    remote = _remote_url(args.remote)
    token = os.environ.get(args.token_env, "").strip() or None
    with tempfile.TemporaryDirectory(prefix="syn_gpu_queue_") as td:
        td_path = Path(td)
        q = td_path / "queue"
        askpass = colab_poll.write_askpass(q)
        try:
            colab_poll.ensure_queue_repo(q, remote, args.branch, token, askpass)
            colab_poll.sync_queue(q, args.branch, token, askpass)
        except RuntimeError as exc:
            print(f"[submit] cannot reach queue branch '{args.branch}': {exc}",
                  file=sys.stderr)
            return 1
        inbox = q / colab_poll.INBOX
        inbox.mkdir(parents=True, exist_ok=True)
        target = inbox / f"{batch}.json"
        if target.exists() or (q / colab_poll.DONE / f"{batch}.json").exists():
            print(f"[submit] batch '{batch}' already exists on {args.branch}; "
                  "pick a new --batch", file=sys.stderr)
            return 1
        shutil.copyfile(jobs_path, target)
        try:
            colab_poll.commit_and_push(
                q, args.branch, token, askpass,
                f"gpu queue: submit {batch}", log=lambda *a, **k: None,
            )
        except RuntimeError as exc:
            print(f"[submit] push failed: {exc}", file=sys.stderr)
            return 1

    print(f"[submit] queued batch '{batch}' ({len(jobs)} job(s)) on branch '{args.branch}'")
    return 0


if __name__ == "__main__":
    sys.exit(main())
