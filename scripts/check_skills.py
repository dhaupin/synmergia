#!/usr/bin/env python3
"""Fail on a repo skill an agent runtime cannot load.

A skill is `.agents/skills/<name>/SKILL.md`: a YAML head (`name`, `description`)
then the instructions. Two ways it silently disappears:

- the head is not valid YAML. An unquoted `description: Art tooling for X: ...`
  is a mapping value inside a plain scalar, so a strict parser refuses the whole
  document and the loader has nothing to register. All eight skills shipped that
  way while the folder was unloaded, which is why the value must be quoted.
- `name` disagrees with the folder name, so the loader registers a skill under a
  name no path points at.

Dependency-free on purpose (no pyyaml in CI): the head is two keys, so the check
is the two rules above plus a duplicate/empty test.

Usage:
    python3 scripts/check_skills.py [root]
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

KEY_RE = re.compile(r"^(name|description):\s*(.*)$")


def head_of(text: str) -> str | None:
    if not text.startswith("---\n"):
        return None
    rest = text[4:]
    end = rest.find("\n---\n")
    if end < 0:
        return None
    return rest[:end]


def check(path: Path) -> list[str]:
    bad: list[str] = []
    head = head_of(path.read_text())
    if head is None:
        return ["no '---' head block"]
    seen: dict[str, str] = {}
    for line in head.splitlines():
        m = KEY_RE.match(line)
        if not m:
            continue
        key, value = m.group(1), m.group(2).strip()
        if key in seen:
            bad.append(f"duplicate key '{key}'")
        seen[key] = value
        if not value:
            bad.append(f"'{key}' is empty")
            continue
        quoted = value.startswith('"') and value.endswith('"') and len(value) > 1
        if not quoted and (": " in value or value.endswith(":")):
            bad.append(
                f"'{key}' is an unquoted value holding ': ' -- invalid YAML, quote it"
            )
        if not quoted and value[:1] in "-?:,[]{}#&*!|>'" + '"':
            bad.append(f"'{key}' starts with a YAML indicator -- quote it")
    for key in ("name", "description"):
        if key not in seen:
            bad.append(f"'{key}' missing")
    name = seen.get("name", "").strip('"')
    if name and name != path.parent.name:
        bad.append(f"name '{name}' != folder '{path.parent.name}'")
    return bad


def main() -> int:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    skills = sorted((root / ".agents" / "skills").glob("*/SKILL.md"))
    if not skills:
        print("skills: no .agents/skills/*/SKILL.md found", file=sys.stderr)
        return 1
    failed = 0
    for path in skills:
        bad = check(path)
        if bad:
            failed += 1
            print(f"FAIL {path}")
            for line in bad:
                print(f"     {line}")
    print(f"skills: {len(skills) - failed}/{len(skills)} loadable")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
