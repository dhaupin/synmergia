#!/usr/bin/env python3
"""Submit a job file to the GPU queue branch (CPU-side helper).

    python3 scripts/gpu/queue_submit.py --jobs scripts/gpu/jobs.example.json --batch wolf_01

Validates the job file, writes it to queue/inbox/<batch>.json on the
`gpu-jobs` branch, commits and pushes. The Colab poller (colab_poll.py) picks
it up on its next sweep and pushes the results to queue/outbox/<batch>.json
and queue/artifacts/<batch>/. The working tree is never touched: the helper
uses a throwaway queue clone in a temp dir.

Reference PNGs can travel with the batch instead of being committed to cairn:

    python3 scripts/gpu/queue_submit.py --jobs wolf_ref.json --batch wolf_ref_01 \
        --image art/wolf_ref.png

That uploads the file to queue/inputs/wolf_ref.png on `gpu-jobs`; an image
job uses it with "image": "queue/inputs/wolf_ref.png". Pass --image once per
file. A referenced input that is neither uploaded nor already on the branch
is refused before anything is pushed.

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
    ap.add_argument("--image", action="append", type=Path, default=[],
                    metavar="PATH",
                    help="reference PNG to upload to queue/inputs/<name>.png "
                         "on the queue branch (repeatable)")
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

    # Reference PNGs to upload (basename becomes queue/inputs/<basename>).
    uploads: dict[str, Path] = {}
    for img in args.image:
        img = Path(img)
        if not img.is_file():
            print(f"[submit] reference image not found: {img}", file=sys.stderr)
            return 2
        if img.suffix.lower() != ".png" or not run_jobs._slug_ok(img.stem):
            print(f"[submit] reference image must be a PNG with a slug name "
                  f"(letters, digits, '-', '_'): {img}", file=sys.stderr)
            return 2
        data = img.read_bytes()
        if len(data) < 8 or data[:8] != b"\x89PNG\r\n\x1a\n":
            print(f"[submit] not a PNG file: {img}", file=sys.stderr)
            return 2
        prev = uploads.get(img.name)
        if prev is not None and prev.resolve() != img.resolve():
            print(f"[submit] two --image files share the name {img.name}",
                  file=sys.stderr)
            return 2
        uploads[img.name] = img

    # Image jobs that point into the queue must have their reference uploaded
    # (or already present on the branch).
    input_prefix = colab_poll.INPUTS + "/"
    referenced: list[tuple[int, str]] = []
    for i, job in enumerate(jobs):
        if job.get("kind") != "image":
            continue
        image_ref = str(job.get("image", ""))
        if image_ref.startswith(input_prefix):
            name = image_ref[len(input_prefix):]
            if not name or "/" in name or name in (".", ".."):
                print(f"[submit] job {i} (image): bad queue input path {image_ref!r}; "
                      "use queue/inputs/<name>.png", file=sys.stderr)
                return 2
            referenced.append((i, name))

    batch = args.batch or jobs_path.stem
    if not run_jobs._slug_ok(batch):
        print("[submit] batch id must be a slug (letters, digits, '-', '_')",
              file=sys.stderr)
        return 2
    if args.dry_run:
        missing_local = [name for _, name in referenced if name not in uploads]
        note = f" (+{len(uploads)} reference image(s))" if uploads else ""
        if missing_local:
            note += " [note: queue input(s) not in --image: %s]" % ", ".join(
                sorted(set(missing_local)))
        print(f"[submit] dry run: {len(jobs)} job(s) valid for batch '{batch}' "
              f"on branch '{args.branch}'{note}")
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
        inputs = q / colab_poll.INPUTS
        missing = [
            (i, name) for i, name in referenced
            if name not in uploads and not (inputs / name).is_file()
        ]
        if missing:
            for i, name in missing:
                print(f"[submit] job {i} (image) references "
                      f"{colab_poll.INPUTS}/{name}, but it is not uploaded and "
                      f"not on {args.branch}; pass --image <path/to/{name}>",
                      file=sys.stderr)
            return 2
        for name, img in sorted(uploads.items()):
            inputs.mkdir(parents=True, exist_ok=True)
            dest = inputs / name
            data = img.read_bytes()
            if dest.is_file():
                if dest.read_bytes() == data:
                    continue
                print(f"[submit] {colab_poll.INPUTS}/{name} already exists on "
                      f"{args.branch} with different content; rename the file",
                      file=sys.stderr)
                return 1
            shutil.copyfile(img, dest)
        shutil.copyfile(jobs_path, target)
        try:
            colab_poll.commit_and_push(
                q, args.branch, token, askpass,
                f"gpu queue: submit {batch} ({len(uploads)} input(s))",
                log=lambda *a, **k: None,
            )
        except RuntimeError as exc:
            print(f"[submit] push failed: {exc}", file=sys.stderr)
            return 1

    extra = f" + {len(uploads)} reference image(s)" if uploads else ""
    print(f"[submit] queued batch '{batch}' ({len(jobs)} job(s){extra}) "
          f"on branch '{args.branch}'")
    return 0


if __name__ == "__main__":
    sys.exit(main())
