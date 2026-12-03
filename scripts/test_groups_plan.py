#!/usr/bin/env python3
"""Pin what `--groups` decides.

The plan is the map of what the gate runs, so a regression there is invisible:
a dropped test, a duplicate, or a collapsed group all produce a GREEN, shorter
gate. Nothing else in CI can notice that, which is why this grades the plan
itself -- without booting Godot, in about a second.

Checks:
  1. partition  -- the union of the groups IS the resolved selection, each
                   test exactly once
  2. shape      -- N groups named g1..gN, none empty, names stable
  3. balance    -- max estimate within 1.1x the mean (catches an LPT regression)
  4. edges      -- N > test count does not emit empty groups, and an unknown
                   set still exits non-zero
"""
import json
import subprocess
import sys

ROOT = __file__.rsplit("/scripts/", 1)[0]
RUNNER = ["sh", f"{ROOT}/scripts/godot_test_runner.sh"]
failures = []


def check(name, ok, detail=""):
    print(f"  {'ok  ' if ok else 'FAIL'} {name}{(' -- ' + detail) if detail and not ok else ''}")
    if not ok:
        failures.append(name)


def run(args):
    return subprocess.run(RUNNER + args, capture_output=True, text=True)


def selection(sets):
    r = run(["--set", sets, "--dry-run"])
    if r.returncode != 0:
        return None
    return [line.strip() for line in r.stdout.splitlines() if line.startswith("  ")]


def plan(sets, n):
    r = run(["--groups", str(n), "--set", sets])
    if r.returncode != 0:
        return None
    return json.loads(r.stdout)


def main():
    sets = "all"
    sel = selection(sets)
    if not sel:
        print(f"FAIL: --set {sets} --dry-run produced no names")
        return 1

    p = plan(sets, 4)
    if not p:
        print("FAIL: --groups 4 exited non-zero")
        return 1

    # 1. partition
    names = []
    for g in p:
        names.extend(g["tests"].split())
    check("every test exactly once", sorted(names) == sorted(sel),
          f"{len(names)} placed vs {len(sel)} selected, "
          f"{len(set(names))} distinct")
    check("no test lost", set(sel) <= set(names), f"missing: {sorted(set(sel) - set(names))[:5]}")
    check("no test duplicated", len(names) == len(set(names)),
          f"dupes: {[n for n in set(names) if names.count(n) > 1][:5]}")

    # 2. shape
    check("4 groups emitted", len(p) == 4, f"got {len(p)}")
    check("names are g1..gN", [g["name"] for g in p] == [f"g{i + 1}" for i in range(len(p))],
          str([g["name"] for g in p]))
    check("no empty group", all(g["tests"].strip() for g in p))

    # 3. balance
    ests = [g["est"] for g in p]
    mean = sum(ests) / len(ests)
    check("balance within 1.1x of mean", max(ests) <= 1.1 * mean,
          f"ests {ests}, mean {mean:.0f}")

    # 4. edges
    many = plan(sets, len(sel) + 10)
    check("N > test count collapses to non-empty groups",
          many is not None and len(many) == len(sel) and all(g["tests"].strip() for g in many),
          f"{len(many) if many else 'None'} groups for {len(sel)} tests")
    check("unknown set exits non-zero",
          run(["--set", "nosuchset"]).returncode != 0)

    print()
    if failures:
        print(f"FAIL: {len(failures)} plan check(s) failed: {', '.join(failures)}")
        return 1
    print(f"PASS: plan pinned ({len(sel)} tests, 4 groups, ests {ests})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
