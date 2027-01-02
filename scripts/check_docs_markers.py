#!/usr/bin/env python3
"""Fail on a committed merge-conflict marker in a tracked Markdown file.

Tonight's incident: `labs/tasks/log/2027-01-0*.md` shipped `<<<<<<< HEAD` lines
in a rebase, and every gate stayed green -- the task gate regenerates those
pages from their rows (which is what removed them), the link gate only reads
link targets, and no workflow grepped the text. A resolution that lands half
applied is invisible to a reader and poisonous to a parser.

The rule is a MARKER AT THE START OF A LINE. `<<<<<<<`, `>>>>>>>` and the
diff3 base `|||||||` are never legitimate Markdown, so any of them outside a
fenced block is a defect. `=======` alone is NOT a defect: seven equals signs
are a setext heading underline, so it is reported only as context for a marker
that already failed.

A fenced block is skipped on purpose: a doc that TEACHES conflict resolution
shows a marker inside a fence, and that is a quotation, not a half-applied
merge (this repo's own AGENTS.md quotes payloads that way).

Usage:
    python3 scripts/check_docs_markers.py [path ...]
    python3 scripts/check_docs_markers.py --self-test
"""
from __future__ import annotations

import re
import subprocess
import sys
import tempfile
from pathlib import Path

MARKER_RE = re.compile(r"^(<{7}|>{7}|\|{7})(?:[ \t].*)?$")
BASE_RE = re.compile(r"^={7}$")
FENCE_RE = re.compile(r"^\s*(```|~~~)")


def tracked_markdown() -> list[Path]:
    out = subprocess.check_output(["git", "ls-files", "*.md"], text=True)
    return [Path(line) for line in out.splitlines() if line]


def find_markers(text: str) -> list[tuple[int, str]]:
    """Line-start markers outside a fenced block, as (line_number, line)."""
    hits: list[tuple[int, str]] = []
    in_fence = False
    for number, line in enumerate(text.splitlines(), start=1):
        if FENCE_RE.match(line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        if MARKER_RE.match(line):
            hits.append((number, line.strip()))
    return hits


def check_file(path: Path) -> list[str]:
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError as exc:  # pragma: no cover - unreadable file is its own defect
        return [f"{path}: cannot read ({exc})"]
    hits = find_markers(text)
    if not hits:
        return []
    bases = sum(1 for line in text.splitlines() if BASE_RE.match(line))
    out = [f'{path}:{number}: conflict marker "{line}"' for number, line in hits]
    if bases:
        out.append(f"{path}: {bases} '=======' line(s) look like a diff3 base")
    return out


def run(paths: list[Path]) -> int:
    problems: list[str] = []
    for path in paths:
        problems.extend(check_file(path))
    for problem in problems:
        print(f"docs markers: {problem}")
    if problems:
        print(
            f"docs markers: FAILED -- {len(problems)} problem(s) in "
            f"{len({p.split(':', 1)[0] for p in problems})} file(s). "
            "Resolve the merge, or quote the marker inside a fenced block."
        )
        return 1
    print(f"docs markers OK ({len(paths)} files)")
    return 0


def self_test() -> int:
    """Prove the gate can fail: a clean file passes, a marker does not."""
    cases: list[tuple[str, str, bool]] = [
        ("clean", "# Title\n\ntext\n", False),
        ("setext", "Heading\n=======\n", False),
        ("trio", "a\n<<<<<<< HEAD\nmine\n=======\ntheirs\n>>>>>>> other\n", True),
        ("end-only", "a\n>>>>>>> b21d5251 (docs: x)\n", True),
        ("diff3-base", "a\n<<<<<<< HEAD\nx\n||||||| base\ny\n>>>>>>> b\n", True),
        ("fenced-quote", "how to resolve:\n\n```\n<<<<<<< HEAD\nmine\n```\n", False),
    ]
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name, body, should_fail in cases:
            path = Path(tmp) / f"{name}.md"
            path.write_text(body, encoding="utf-8")
            failed = bool(check_file(path))
            if failed != should_fail:
                print(f"  FAIL {name}: reported={failed}, expected={should_fail}")
                failures += 1
            else:
                print(f"  ok   {name}: reported={failed}")
    print(f"=== DOCS MARKERS SELF-TEST: {len(cases)} cases, {failures} failed ===")
    return 1 if failures else 0


def main(argv: list[str]) -> int:
    if argv[:1] == ["--self-test"]:
        return self_test()
    paths = [Path(arg) for arg in argv] or tracked_markdown()
    return run(paths)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
