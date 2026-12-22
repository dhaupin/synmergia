#!/usr/bin/env python3
"""Fold changelog.d/*.md fragments into CHANGELOG.md under "## Unreleased".

WHY (#343): CHANGELOG.md has one append point, so two PRs that both add an entry
edit the same lines and the second comes back CONFLICTING the moment the first
merges. A merge driver cannot fix that (GitHub's server-side merge ignores
.gitattributes). The fix is one FILE per change: changelog.d/<pr>-<slug>.md --
adding different files is the merge git never argues about.

FOLD: read every fragment (newest filename first), group by its leading
`### Added|Changed|Fixed|...` heading, merge each group's bullets to the TOP of
the matching `### Category` section under `## Unreleased` (creating the heading
if absent), and delete the folded fragments. Idempotent: no fragments = no-op.
Run before a promote.
"""
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHANGELOG = os.path.join(ROOT, "CHANGELOG.md")
FRAGDIR = os.path.join(ROOT, "changelog.d")
ORDER = ["Added", "Changed", "Fixed", "Removed", "Deprecated", "Security"]


def fragments():
    out = []
    for p in sorted(glob.glob(os.path.join(FRAGDIR, "*.md")), reverse=True):
        if os.path.basename(p).lower() == "readme.md":
            continue
        body = open(p, encoding="utf-8").read().strip()
        if body:
            out.append((p, body))
    return out


def split_cat(body):
    first, _, rest = body.partition("\n")
    m = re.match(r"^###\s+(.+?)\s*$", first)
    return (m.group(1).strip(), rest.strip()) if m else ("Changed", body)


def main():
    frags = fragments()
    if not frags:
        print("fold_changelog: no fragments to fold")
        return 0
    groups = {}
    for _p, body in frags:
        cat, rest = split_cat(body)
        groups.setdefault(cat, []).append(rest)
    cats = [c for c in ORDER if c in groups] + [c for c in groups if c not in ORDER]
    text = open(CHANGELOG, encoding="utf-8").read()
    lines = text.split("\n")
    idx = next((i for i, l in enumerate(lines) if l.startswith("## Unreleased")), None)
    if idx is None:
        text = text.rstrip("\n") + "\n\n## Unreleased (on `staging`)\n"
        lines = text.split("\n")
        idx = next(i for i, l in enumerate(lines) if l.startswith("## Unreleased"))
    end = next((i for i in range(idx + 1, len(lines)) if lines[i].startswith("## ")), len(lines))
    section = lines[idx + 1:end]
    missing = []
    for cat in cats:
        bullets = "\n\n".join(groups[cat])
        hit = next((k for k, l in enumerate(section) if l.strip() == "### " + cat), None)
        if hit is None:
            missing.append(cat)
            continue
        k = hit + 1
        while k < len(section) and section[k].strip() == "":
            k += 1
        section[k:k] = [bullets, ""]
    if missing:
        add = []
        for cat in missing:
            add += ["### " + cat, "", "\n\n".join(groups[cat]), ""]
        section[0:0] = add
    lines[idx + 1:end] = section
    open(CHANGELOG, "w", encoding="utf-8").write("\n".join(lines))
    for p, _b in frags:
        os.remove(p)
    print("fold_changelog: folded %d fragment(s) into CHANGELOG.md" % len(frags))
    return 0


if __name__ == "__main__":
    sys.exit(main())
