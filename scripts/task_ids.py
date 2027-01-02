#!/usr/bin/env python3
"""Allocate and check Synmergia task keys.

A new task key is ``T<number>-<LANE>-<nonce>``. The numeric part is a shared
ordering hint; the lane suffix is part of the key; the nonce is five Crockford
Base32 characters generated at allocation. Allocation belongs to the store's
own CLI -- ``next`` asks that door and prints its answer; it never computes a
number itself:

    python3 scripts/task_ids.py next --lane SYN
    npx @creadev.org/tasks mint --lane SYN   # what `next` calls

The scan covers ``labs/TASKS.md``, ``labs/tasks/`` (the task store that replaced
the board), ``artifacts/``, ``labs/reports/``, and open pull request titles,
bodies, and changed files. A GitHub scan is required by default so draft PRs
cannot hide a claimed ID. Pass ``--offline`` only when GitHub auth is
unavailable.

``check`` validates the local tree and exits 1 on duplicate canonical keys,
missing lane or nonce suffixes, duplicate base keys, or artifacts without a
TASKS mention. ``check --legacy`` also reports duplicate legacy session IDs
and round numbers; those IDs stay frozen (the archive points at them), so the
report is a warning, not an error.

Synmergia convention: a session section carried a
``Task key: T###-SYN-<nonce>`` line. The lane token is ``SYN`` unless a
promotion proposal says otherwise. The board is retired (2026-12-31): new keys
are minted by ``npx @creadev.org/tasks add --lane SYN``, and this script keeps
the legacy checks -- an artifact still has to be mentioned somewhere, and the
frozen session ids still must not collide. A mention is read from the board OR
from the store, because the prose moved there.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TASK_ID = re.compile(r"\bT(\d{3})\b")
NONCE_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
NONCE_LENGTH = 5
NONCE_PATTERN = r"[0-9A-HJKMNP-TV-Z]{5}"
# A lane is a PATH, not one token: `SYN` is the lane and `SCALE` is the work
# inside it, so `T052-SYN-SCALE-EJ2DK` carries both. The segment is a WORD
# (`[A-Za-z][A-Za-z0-9]*`), never a hex chunk -- a trailing five-character
# base32 segment is the nonce and `split_key_tail` takes it off.
LANE_SEGMENT = r"[A-Za-z][A-Za-z0-9]*"
LANE_PATH_PATTERN = rf"{LANE_SEGMENT}(?:-{LANE_SEGMENT})*"
NONCE_ONLY = re.compile(rf"^{NONCE_PATTERN}$", re.IGNORECASE)
TASK_KEY = re.compile(rf"\bT(\d{{3}})-({LANE_PATH_PATTERN})\b", re.IGNORECASE)
TASK_ROW = re.compile(
    rf"^\|\s*T(\d{{3}})(?:\s*[-\u2013]\s*({LANE_PATH_PATTERN}))?\s*\|",
    re.IGNORECASE,
)
TASK_KEY_LINE = re.compile(
    rf"^\s*(?:[-*]\s*)?Task key:\s*T(\d{{3}})-({LANE_PATH_PATTERN})\b",
    re.IGNORECASE,
)

# Allocation is NOT this script's job. The sanctioned door is the store's own
# CLI (`npx @creadev.org/tasks mint --lane <LANE>`), which owns the numbering,
# the reservations and the lane file. Minting from `labs/TASKS.md`'s highest
# `T###` answered a number the store already held once the board became a
# pointer (2026-12-31), which is the collision this guard exists to stop.
MINT_COMMAND = ("npx", "--yes", "@creadev.org/tasks", "mint", "--lane")
MINT_TIMEOUT_S = 60
MINTED_KEY = re.compile(
    rf"^T[0-9A-Z]{{4,10}}-{LANE_PATH_PATTERN}-{NONCE_PATTERN}$"
)


class MintError(RuntimeError):
    """The sanctioned door did not answer with a task key."""


def split_key_tail(tail: str) -> tuple[str, str | None]:
    """`SYN-SCALE-EJ2DK` -> ("SYN-SCALE", "EJ2DK"); no trailing nonce, none."""
    lane, _, last = tail.rpartition("-")
    if lane and NONCE_ONLY.match(last):
        return lane, last
    return tail, None
NONCE_SUFFIX = re.compile(rf"-{NONCE_PATTERN}$", re.IGNORECASE)
REPORT_ID = re.compile(r"^T(\d{3})")
DATA_ID = re.compile(r"(?:^|[_-])t(\d{3})(?:[_.-]|$)", re.IGNORECASE)
DEFAULT_ARTIFACT_DIRS = ("artifacts/", "labs/reports/")
DEFAULT_LANE = "SYN"
LANE_ALIASES = {
    "syn": "SYN",
    "sql": "SQL",
    "perf": "PERF",
    "performance": "PERF",
    "rel": "REL",
    "reliability": "REL",
    "site": "SITE",
    "routing": "ROUTING",
    "web": "WEB",
    "core": "CORE",
    "ops": "OPS",
    "docs": "DOCS",
}
LANE_REQUIRED_FROM = 1
NONCE_REQUIRED_FROM = 1


def _base_key(key: str) -> str:
    if key.count("-") < 2 or not NONCE_SUFFIX.search(key):
        return key
    return key.rsplit("-", 1)[0]


@dataclass(frozen=True)
class TaskRow:
    number: int
    lane: str | None
    line: int
    nonce: str | None = None

    @property
    def base_key(self) -> str | None:
        if self.lane is None:
            return None
        return f"T{self.number:03d}-{self.lane}"

    @property
    def key(self) -> str | None:
        base = self.base_key
        if base is None:
            return None
        return base if self.nonce is None else f"{base}-{self.nonce}"


@dataclass(frozen=True)
class LegacyDuplicate:
    kind: str
    value: str
    lines: tuple[int, ...]


@dataclass
class LocalState:
    ids: set[int] = field(default_factory=set)
    rows: list[TaskRow] = field(default_factory=list)
    artifacts: dict[int, list[str]] = field(default_factory=dict)
    tasks_text: str = ""
    keys: set[str] = field(default_factory=set)
    mention_text: str = ""


@dataclass
class GitHubScan:
    prs: list[dict] = field(default_factory=list)
    ids: set[int] = field(default_factory=set)
    keys: dict[str, int] = field(default_factory=dict)
    warnings: list[str] = field(default_factory=list)


def canonical_lane(value: str | None) -> str | None:
    if value is None:
        return None
    token = value.strip().lower().replace("_", "-")
    token = re.sub(r"[^a-z0-9-]", "", token)
    if not token:
        return None
    return LANE_ALIASES.get(token, token.upper())


def parse_task_rows(text: str) -> list[TaskRow]:
    rows: list[TaskRow] = []
    for line_number, line in enumerate(text.splitlines(), 1):
        match = TASK_ROW.match(line)
        if match is None:
            match = TASK_KEY_LINE.match(line)
        if match:
            lane, nonce = split_key_tail(match.group(2) or "")
            rows.append(
                TaskRow(
                    number=int(match.group(1)),
                    lane=canonical_lane(lane) if lane else None,
                    line=line_number,
                    nonce=nonce.upper() if nonce else None,
                )
            )
    return rows


def legacy_duplicates(text: str) -> list[LegacyDuplicate]:
    sessions: dict[str, list[int]] = {}
    rounds: dict[int, list[int]] = {}
    for line_number, line in enumerate(text.splitlines(), 1):
        if not line.startswith("## "):
            continue
        body = line[3:].strip()
        token = body.split()[0] if body else ""
        if re.match(r"^\d{4}-\d{2}-\d{2}", token):
            sessions.setdefault(token, []).append(line_number)
        # Only the session form (``## <date> -- round N``) shares the round
        # namespace. A qualified series such as ``-- terrain round 15`` is a
        # different counter and is not a duplicate session round.
        match = re.search(r"--\s*round\s+(\d+)\b", line, re.IGNORECASE)
        if match:
            rounds.setdefault(int(match.group(1)), []).append(line_number)
    found: list[LegacyDuplicate] = []
    for token, lines in sorted(sessions.items()):
        if len(lines) > 1:
            found.append(LegacyDuplicate("session id", token, tuple(lines)))
    for number, lines in sorted(rounds.items()):
        if len(lines) > 1:
            found.append(LegacyDuplicate("round number", str(number), tuple(lines)))
    return found


def _collect_artifact(state: LocalState, path: Path, number: int) -> None:
    state.ids.add(number)
    state.artifacts.setdefault(number, []).append(path.as_posix())


def _mention_text(root: Path, tasks_text: str) -> str:
    """Everything a T### mention may live in: the board, then the store.

    The board became a pointer on 2026-12-31 and its prose moved into
    ``labs/tasks/log/``, so a mention has to be read from both. The store's
    receipts are not read here: a receipt cites a key, it is not the narrative.
    """
    parts = [tasks_text]
    store = root / "labs/tasks"
    if store.is_dir():
        for pattern in ("*.md", "log/*.md", "log/*/*.md"):
            for path in sorted(store.glob(pattern)):
                if path.is_file():
                    parts.append(path.read_text(encoding="utf-8"))
    return "\n".join(parts)


def collect_local(
    root: Path = ROOT,
    artifact_dirs: tuple[str, ...] = DEFAULT_ARTIFACT_DIRS,
    tasks_path: Path | None = None,
) -> LocalState:
    tasks_path = tasks_path or (root / "labs/TASKS.md")
    text = tasks_path.read_text(encoding="utf-8") if tasks_path.exists() else ""
    state = LocalState(
        tasks_text=text,
        rows=parse_task_rows(text),
        mention_text=_mention_text(root, text),
    )
    state.ids.update(int(value) for value in TASK_ID.findall(text))
    state.keys.update(row.key for row in state.rows if row.key)

    for relative in artifact_dirs:
        directory = root / relative
        if not directory.exists():
            continue
        for path in sorted(directory.rglob("*")):
            if not path.is_file():
                continue
            match = REPORT_ID.match(path.name) or DATA_ID.search(path.name)
            if match:
                _collect_artifact(state, path.relative_to(root), int(match.group(1)))
    return state


def collect_github(
    root: Path = ROOT, artifact_dirs: tuple[str, ...] = DEFAULT_ARTIFACT_DIRS
) -> GitHubScan:
    scan = GitHubScan()
    if not shutil.which("gh"):
        raise RuntimeError("gh is not installed")
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if not token:
        raise RuntimeError("GH_TOKEN or GITHUB_TOKEN is not set")
    env = dict(os.environ, GH_TOKEN=token)
    try:
        output = subprocess.check_output(
            [
                "gh",
                "pr",
                "list",
                "--state",
                "open",
                "--limit",
                "100",
                "--json",
                "number,title,body,files",
            ],
            cwd=root,
            text=True,
            env=env,
            stderr=subprocess.PIPE,
        )
    except (OSError, subprocess.CalledProcessError) as exc:
        detail = getattr(exc, "stderr", "") or str(exc)
        raise RuntimeError(detail.strip()) from exc

    scan.prs = json.loads(output)
    for pr in scan.prs:
        number = int(pr["number"])
        title = pr.get("title") or ""
        body = pr.get("body") or ""
        text = f"{title}\n{body}"
        scan.ids.update(int(value) for value in TASK_ID.findall(text))
        for match in TASK_KEY.finditer(text):
            lane, nonce = split_key_tail(match.group(2))
            base = f"T{int(match.group(1)):03d}-{canonical_lane(lane)}"
            key = f"{base}-{nonce.upper()}" if nonce else base
            scan.keys[key] = number
        for path in pr.get("files") or []:
            raw_path = path.get("path") or ""
            if not any(raw_path.startswith(prefix) for prefix in artifact_dirs):
                continue
            name = Path(raw_path).name
            match = REPORT_ID.match(name) or DATA_ID.search(name)
            if match:
                scan.ids.add(int(match.group(1)))
    return scan


def mint_key(lane: str, root: Path = ROOT, runner=None) -> str:
    """Ask the sanctioned door for a key -- never compute a number here.

    ``npx @creadev.org/tasks mint --lane <LANE>`` owns allocation (the store,
    the reservations and the numbering). This script used to mint from
    ``labs/TASKS.md``'s highest ``T###``, which after the 2026-12-31 board
    retirement meant ``next`` answered a number the store already held.
    """
    canonical = canonical_lane(lane)
    if canonical is None:
        raise ValueError("lane must not be empty")
    run = runner or MINT_RUNNER
    key = run(canonical, root).strip()
    if not MINTED_KEY.match(key):
        raise MintError(
            f"the mint door answered {key!r}, which is not a task key "
            f"(expected T<number>-{canonical}-<nonce>)"
        )
    return key


def _run_mint(lane: str, root: Path) -> str:
    try:
        proc = subprocess.run(
            [*MINT_COMMAND, lane],
            cwd=str(root),
            capture_output=True,
            text=True,
            check=False,
            timeout=MINT_TIMEOUT_S,
        )
    except FileNotFoundError as exc:
        raise MintError(
            "npx is not on PATH; the only allocation door is "
            f"`{' '.join(MINT_COMMAND)} <LANE>`"
        ) from exc
    except subprocess.TimeoutExpired as exc:
        raise MintError(
            f"`{' '.join(MINT_COMMAND)} {lane}` timed out after {MINT_TIMEOUT_S}s"
        ) from exc
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or "").strip().splitlines()
        raise MintError(
            f"`{' '.join(MINT_COMMAND)} {lane}` exited {proc.returncode}: "
            f"{detail[-1] if detail else 'no output'}"
        )
    lines = [line.strip() for line in proc.stdout.splitlines() if line.strip()]
    return lines[-1] if lines else ""


MINT_RUNNER = _run_mint


def key_already_claimed(key: str, mention_text: str) -> bool:
    """True when the board or the store already spends this key.

    The door is the allocator, but a duplicate key is the one failure the
    number gate refuses, so ``next`` checks its own answer before printing it
    (belt and braces -- the same law ``check`` enforces).
    """
    return bool(re.search(rf"(?<![0-9A-Za-z]){re.escape(key)}(?![0-9A-Za-z])", mention_text))



def check_local(
    state: LocalState,
    lane_required_from: int = LANE_REQUIRED_FROM,
    nonce_required_from: int = NONCE_REQUIRED_FROM,
) -> list[str]:
    errors: list[str] = []
    seen: dict[str, int] = {}
    bases: dict[str, list[tuple[str, int]]] = {}
    for row in state.rows:
        if row.key is None:
            if row.number >= lane_required_from:
                errors.append(
                    f"T{row.number:03d} at line {row.line} lacks a lane suffix"
                )
            continue
        if row.number >= nonce_required_from and row.nonce is None:
            errors.append(
                f"{row.base_key} at line {row.line} lacks a nonce suffix"
            )
        if row.key in seen:
            errors.append(
                f"duplicate task key {row.key} at lines "
                f"{seen[row.key]} and {row.line}"
            )
        else:
            seen[row.key] = row.line
        if row.base_key is not None:
            bases.setdefault(row.base_key, []).append((row.key, row.line))

    for base, entries in sorted(bases.items()):
        if len({key for key, _ in entries}) > 1:
            lines = ", ".join(str(line) for _, line in entries)
            errors.append(
                f"duplicate task base {base} at lines {lines}; renumber one task"
            )

    mentioned = {int(value) for value in TASK_ID.findall(state.mention_text or state.tasks_text)}
    for number, paths in sorted(state.artifacts.items()):
        if number not in mentioned:
            errors.append(
                f"T{number:03d} has artifacts but no TASKS.md mention: "
                f"{', '.join(paths)}"
            )
    return errors


def check_github(
    state: LocalState,
    scan: GitHubScan,
    nonce_required_from: int = NONCE_REQUIRED_FROM,
    artifact_dirs: tuple[str, ...] = DEFAULT_ARTIFACT_DIRS,
) -> list[str]:
    errors: list[str] = []
    local_keys = {row.key for row in state.rows if row.key}
    local_bases = {row.base_key for row in state.rows if row.base_key}
    seen: dict[str, int] = {}
    for pr in scan.prs:
        number = int(pr["number"])
        title = pr.get("title") or ""
        body = pr.get("body") or ""
        text = f"{title}\n{body}"
        declared: dict[str, str] = {}
        for match in TASK_KEY.finditer(text):
            lane, nonce = split_key_tail(match.group(2))
            task_number = match.group(1)
            base = f"T{int(task_number):03d}-{canonical_lane(lane)}"
            if int(task_number) >= nonce_required_from and nonce is None:
                errors.append(
                    f"PR #{number} declares {base} without a nonce suffix"
                )
                continue
            key = f"{base}-{nonce.upper()}" if nonce else base
            declared[key] = base
        if not declared:
            errors.append(
                f"PR #{number} title/body has no canonical T###-LANE key"
            )
        for key, base in sorted(declared.items()):
            if key in local_keys:
                errors.append(
                    f"PR #{number} declares {key}, already used in TASKS.md"
                )
            elif base in local_bases:
                errors.append(
                    f"PR #{number} declares {base}, whose base is already used "
                    "in TASKS.md; renumber one task"
                )
            if key in seen and seen[key] != number:
                errors.append(
                    f"PR #{number} and PR #{seen[key]} both declare {key}"
                )
            seen[key] = number

        declared_ids = {int(value) for value in TASK_ID.findall(text)}
        artifact_ids = set()
        for path in pr.get("files") or []:
            raw_path = path.get("path") or ""
            if not any(raw_path.startswith(prefix) for prefix in artifact_dirs):
                continue
            name = Path(raw_path).name
            match = REPORT_ID.match(name) or DATA_ID.search(name)
            if match:
                artifact_ids.add(int(match.group(1)))
        for artifact_id in sorted(artifact_ids - declared_ids):
            errors.append(
                f"PR #{number} adds a T{artifact_id:03d} artifact but does "
                "not declare that ID in its title or body"
            )
    return errors


def _print_warnings(warnings: list[str]) -> None:
    for warning in warnings:
        print(f"WARNING: {warning}", file=sys.stderr)


def _print_legacy(duplicates: list[LegacyDuplicate]) -> None:
    for duplicate in duplicates:
        lines = ", ".join(str(line) for line in duplicate.lines)
        print(
            f"WARNING: legacy {duplicate.kind} {duplicate.value} appears "
            f"{len(duplicate.lines)} times (lines {lines})",
            file=sys.stderr,
        )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument(
        "--tasks",
        type=Path,
        default=None,
        help="task log path, relative to --root or absolute",
    )
    parser.add_argument(
        "--artifact-dir",
        action="append",
        default=None,
        help="artifact directory relative to --root; repeatable",
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    next_parser = subparsers.add_parser(
        "next", help="ask the mint door for a key and print it"
    )
    next_parser.add_argument("--lane", default=DEFAULT_LANE)
    next_parser.add_argument("--json", action="store_true")

    check_parser = subparsers.add_parser("check", help="validate task keys")
    check_parser.add_argument(
        "--lane-required-from", type=int, default=LANE_REQUIRED_FROM
    )
    check_parser.add_argument(
        "--nonce-required-from", type=int, default=NONCE_REQUIRED_FROM
    )
    check_parser.add_argument(
        "--github",
        action="store_true",
        help="also validate open pull request declarations",
    )
    check_parser.add_argument(
        "--legacy",
        action="store_true",
        help="report duplicate legacy session IDs and round numbers",
    )

    subparsers.add_parser("used", help="print the highest used number")

    args = parser.parse_args(argv)
    artifact_dirs = tuple(args.artifact_dir) if args.artifact_dir else DEFAULT_ARTIFACT_DIRS
    tasks_path = args.tasks
    if tasks_path is not None and not tasks_path.is_absolute():
        tasks_path = args.root / tasks_path
    state = collect_local(args.root, artifact_dirs, tasks_path)

    if args.command == "next":
        try:
            key = mint_key(args.lane, args.root)
        except MintError as exc:
            print(
                f"ERROR: the mint door refused, so no key was allocated: {exc}",
                file=sys.stderr,
            )
            return 2
        if key_already_claimed(key, state.mention_text):
            print(
                f"ERROR: the mint door answered {key}, which the board or the "
                "store already spends; do not start work on it -- re-mint",
                file=sys.stderr,
            )
            return 2
        if args.json:
            base_key, nonce = key.rsplit("-", 1)
            print(
                json.dumps(
                    {
                        "task_key": key,
                        "base_key": base_key,
                        "nonce": nonce,
                        "lane": canonical_lane(args.lane),
                    },
                    sort_keys=True,
                )
            )
        else:
            print(key)
        return 0

    if args.command == "used":
        print(f"T{max(state.ids, default=0):03d}")
        return 0

    if args.legacy:
        _print_legacy(legacy_duplicates(state.tasks_text))
    errors = check_local(
        state, args.lane_required_from, args.nonce_required_from
    )
    if args.github:
        try:
            scan = collect_github(args.root, artifact_dirs)
        except RuntimeError as exc:
            errors.append(f"GitHub scan failed: {exc}")
        else:
            errors.extend(
                check_github(
                    state,
                    scan,
                    args.nonce_required_from,
                    artifact_dirs,
                )
            )
            _print_warnings(scan.warnings)
    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 1
    print(f"task keys ok ({len(state.rows)} rows, max T{max(state.ids, default=0):03d})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
