#!/usr/bin/env python3
"""pr_gate_rescue.py -- find PRs whose gate never ran, so CI can run it.

Why this exists (issue #198): GitHub starts NO workflow for an event caused by
the repository's own ``GITHUB_TOKEN`` (its recursion guard). A branch pushed and
a PR opened by that token therefore shows every external App check and none of
this repo's, and a green tick beside such a PR means "nothing ran". A human's
token, an App's token, or a PAT fires normally -- which is why the same bug is
invisible on some PRs and total on others.

``schedule`` is the one trigger that is not an event from a token, so it cannot
be suppressed. This script is what the scheduled lane calls: it lists the open
PRs into a base branch whose head commit has no ``Godot Tests`` run, and the
workflow then runs the gate for exactly those PRs and posts the check.

Safety: only PRs whose head lives in THIS repository are rescued. A fork PR is
never checked out by this lane, so untrusted code cannot run with the workflow's
``checks: write`` token.

Usage:
  python3 scripts/pr_gate_rescue.py --repo o/r --base cairn --list
  python3 scripts/pr_gate_rescue.py --self-test

Exit codes: 0 always for --list (an empty list is a valid answer); 1 for a
failed --self-test.
"""

import argparse
import json
import os
import subprocess
import sys

# The workflow whose runs satisfy the gate. A run of some OTHER workflow on the
# same head proves nothing about this one.
GATE_WORKFLOW = "godot-ci.yml"
GATE_WORKFLOW_NAME = "Godot Tests"

# The same paths godot-ci.yml triggers on. A PR that touches neither owes no
# Godot run, so flagging it would be noise.
GATED_PREFIXES = ("game/", "scripts/")


def _gh_api(path):
    """One GET through the gh CLI, which carries the workflow token."""
    out = subprocess.run(
        ["gh", "api", path],
        capture_output=True,
        text=True,
        check=False,
    )
    if out.returncode != 0:
        raise RuntimeError(f"gh api {path} failed: {out.stderr.strip()[:400]}")
    return json.loads(out.stdout)


class LiveSource:
    """Reads GitHub. Paginates the two endpoints that can exceed 100 rows."""

    def __init__(self, repo):
        self.repo = repo

    def open_pulls(self, base):
        pulls, page = [], 1
        while True:
            batch = _gh_api(
                f"repos/{self.repo}/pulls?state=open&base={base}&per_page=100&page={page}"
            )
            pulls.extend(batch)
            if len(batch) < 100:
                return pulls
            page += 1

    def changed_files(self, number):
        files, page = [], 1
        while True:
            batch = _gh_api(
                f"repos/{self.repo}/pulls/{number}/files?per_page=100&page={page}"
            )
            files.extend(f["filename"] for f in batch)
            if len(batch) < 100:
                return files
            page += 1

    def gate_runs(self, sha):
        """How many runs of the gate workflow exist for this exact head SHA."""
        data = _gh_api(
            f"repos/{self.repo}/actions/workflows/{GATE_WORKFLOW}/runs?head_sha={sha}&per_page=1"
        )
        return int(data.get("total_count", 0))


class FixtureSource:
    """Reads a directory of JSON files. The --self-test oracle."""

    def __init__(self, root):
        self.root = root

    def _read(self, name, default):
        path = os.path.join(self.root, name)
        if not os.path.exists(path):
            return default
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)

    def open_pulls(self, base):
        return self._read(f"pulls-{base}.json", [])

    def changed_files(self, number):
        rows = self._read(f"files-{number}.json", [])
        # The live endpoint answers objects; the fixtures may too. One shape
        # for the caller, so the classifier cannot care which source it has.
        return [row["filename"] if isinstance(row, dict) else row for row in rows]

    def gate_runs(self, sha):
        return int(self._read(f"runs-{sha}.json", {"total_count": 0})["total_count"])


def is_gated(files):
    return any(name.startswith(GATED_PREFIXES) for name in files)


def classify(pull, source, repo):
    """Decide one PR. Returns (rescued, reason)."""
    number = pull["number"]
    if pull.get("draft"):
        return False, "draft"
    head_repo = (pull.get("head") or {}).get("repo") or {}
    if head_repo.get("full_name") != repo:
        # A fork head is untrusted code; this lane has checks:write, so it
        # never checks one out. Fork PRs get the normal pull_request event.
        return False, "fork head (not rescued by a write-scoped lane)"
    sha = (pull.get("head") or {}).get("sha") or ""
    if not sha:
        return False, "no head sha"
    if not is_gated(source.changed_files(number)):
        return False, "touches neither game/ nor scripts/"
    runs = source.gate_runs(sha)
    if runs > 0:
        return False, f"{GATE_WORKFLOW_NAME} already has {runs} run(s) for this head"
    return True, f"no {GATE_WORKFLOW_NAME} run for head {sha[:7]}"


def find(repo, base, source):
    rescued = []
    for pull in source.open_pulls(base):
        keep, reason = classify(pull, source, repo)
        print(
            f"[rescue] #{pull['number']} {keep and 'RESCUE' or 'skip'}: {reason}",
            file=sys.stderr,
        )
        if keep:
            rescued.append(
                {
                    "name": f"pr-{pull['number']}",
                    "number": pull["number"],
                    "sha": pull["head"]["sha"],
                    "base_sha": (pull.get("base") or {}).get("sha", ""),
                }
            )
    return rescued


# ------------------------------------------------------------------ self-test

def _self_test():
    """Prove the detector bites, including the cases that must NOT bite."""
    import tempfile

    repo = "o/r"
    pulls = [
        # rescued: gated paths, no run
        {"number": 1, "draft": False, "head": {"sha": "aaa", "repo": {"full_name": repo}}, "base": {"sha": "b1"}},
        # skipped: a run already exists for this head
        {"number": 2, "draft": False, "head": {"sha": "bbb", "repo": {"full_name": repo}}, "base": {"sha": "b1"}},
        # skipped: draft
        {"number": 3, "draft": True, "head": {"sha": "ccc", "repo": {"full_name": repo}}, "base": {"sha": "b1"}},
        # skipped: fork head
        {"number": 4, "draft": False, "head": {"sha": "ddd", "repo": {"full_name": "someone/fork"}}, "base": {"sha": "b1"}},
        # skipped: docs only
        {"number": 5, "draft": False, "head": {"sha": "eee", "repo": {"full_name": repo}}, "base": {"sha": "b1"}},
        # rescued: a run exists but for ANOTHER workflow (head_sha filter is
        # per-workflow, so runs-fff is absent while some other run exists)
        {"number": 6, "draft": False, "head": {"sha": "fff", "repo": {"full_name": repo}}, "base": {"sha": "b1"}},
    ]
    files = {
        1: ["game/core/services/foo.gd"],
        2: ["scripts/godot_test_runner.sh"],
        3: ["game/ui/bar.gd"],
        4: ["game/ui/bar.gd"],
        5: ["docs/readme.md", "README.md"],
        6: ["game/tests/test_x.gd"],
    }
    runs = {"aaa": 0, "bbb": 1, "ccc": 0, "ddd": 0, "eee": 0, "fff": 0}

    with tempfile.TemporaryDirectory() as root:
        def write(name, payload):
            with open(os.path.join(root, name), "w", encoding="utf-8") as handle:
                json.dump(payload, handle)

        write("pulls-cairn.json", pulls)
        for number, names in files.items():
            write(f"files-{number}.json", [{"filename": n} for n in names])
        for sha, count in runs.items():
            write(f"runs-{sha}.json", {"total_count": count})

        got = find(repo, "cairn", FixtureSource(root))

    want = [1, 6]
    numbers = [row["number"] for row in got]
    if numbers != want:
        print(f"[self-test] FAIL: rescued {numbers}, want {want}", file=sys.stderr)
        return 1
    if got[0]["base_sha"] != "b1" or got[0]["sha"] != "aaa":
        print(f"[self-test] FAIL: bad row shape {got[0]}", file=sys.stderr)
        return 1
    # The negative control that matters most: a PR WITH a run must never be
    # rescued, or the lane would re-run the gate forever.
    if 2 in numbers:
        print("[self-test] FAIL: rescued a PR that already has a run", file=sys.stderr)
        return 1
    print(f"[self-test] OK: rescued {numbers}, skipped the rest (6 cases)")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", help="owner/name")
    parser.add_argument("--base", default="cairn", help="base branch to watch")
    parser.add_argument("--list", action="store_true", help="print the JSON matrix")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)

    if args.self_test:
        return _self_test()
    if not args.list or not args.repo:
        parser.error("--list needs --repo (or use --self-test)")

    rows = find(args.repo, args.base, LiveSource(args.repo))
    print(json.dumps(rows))
    print(f"[rescue] {len(rows)} PR(s) owe the gate", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
