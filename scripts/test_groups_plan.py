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
  5. weights    -- every test the runner pins into the SERIAL_SET has a row in
                   test_timings.txt, and so does every other test in the plan,
                   because a missing row is billed 6 s

`--coverage` grades a table that was just MEASURED instead of the committed
one: same coverage law, no balance law (the measuring hardware is not the
table's), no plan-shape laws. godot-timings.yml calls it on the table it just
merged, because a leg that quietly dropped out of the download shrinks that
table and the 6 s default hides every name it took with it.
"""
import json
import re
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
    # The runner may print notices (e.g. a RAM budget cap on JOBS) before
    # the JSON body, each on a `[runner] ...` line. Drop those first; a
    # notice contains brackets of its own, so "the first [" is not enough.
    kept = [ln for ln in r.stdout.splitlines() if not ln.startswith("[runner]")]
    out = "\n".join(kept).strip()
    if not out:
        return None
    return json.loads(out)


def serial_set():
    """The runner's SERIAL_SET names, read off the runner itself.

    One source per concept: the list lives in godot_test_runner.sh and is
    parsed here, never re-typed. It is the multi-line `SERIAL_SET="` ... `"`
    block -- names one per line, comments outside the quotes.
    """
    text = open(f"{ROOT}/scripts/godot_test_runner.sh", encoding="utf-8").read()
    m = re.search(r'^SERIAL_SET="\n(.*?)^"', text, re.S | re.M)
    if not m:
        return None
    return [line.strip() for line in m.group(1).splitlines() if line.strip()]


def timing_rows():
    """name -> seconds, as `--groups` reads them (header comments skipped)."""
    return dict(timing_names())


def timing_names():
    """The table's names IN ORDER, duplicates kept -- a dict would hide them."""
    names = []
    with open(f"{ROOT}/scripts/test_timings.txt", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip() or line.startswith("#"):
                continue
            name, _, secs = line.partition("\t")
            if secs.strip().isdigit():
                names.append((name.strip(), int(secs)))
    return names


def coverage():
    """Judge a freshly measured table: does it still cover the whole plan?

    A timings run downloads one artifact per matrix leg and concatenates them.
    Nothing about that download is checked by default, so a leg renamed out of
    `pattern: timings-*` (or a matrix that shrank) produces a shorter table
    that still looks valid: every row is real, there are just fewer of them,
    and `--groups` bills each missing name at 6 s. That is the same defect
    this file exists to catch, one step earlier and with no git diff to see.

    Balance is deliberately NOT graded here: these numbers were measured on a
    runner, and a skew is a note, not a red. The plan gate refuses a skew when
    the table is adopted, which is the moment it can do harm.
    """
    sel = selection("all")
    if not sel:
        print("FAIL: --set all --dry-run produced no names")
        return 1
    pairs = timing_names()
    names = [n for n, _ in pairs]
    seen = set(names)
    missing = [n for n in sel if n not in seen]
    dupes = sorted({n for n in names if names.count(n) > 1})
    stale = sorted(seen - set(sel))
    print(f"  table: {len(names)} rows for {len(sel)} tests in the plan")
    check("every test in the plan has a timing row", not missing,
          f"{len(missing)} missing: {missing[:8]}")
    check("no test is weighed twice", not dupes, f"dupes: {dupes[:8]}")
    if stale:
        print(f"  note {len(stale)} row(s) name no test in the plan (harmless, "
              f"the plan ignores them): {stale[:6]}")
    print()
    if failures:
        print(f"FAIL: the measured table does not cover the plan: {', '.join(failures)}")
        return 1
    print(f"PASS: the measured table covers the plan ({len(sel)} tests)")
    return 0


def main(argv=None):
    argv = sys.argv if argv is None else argv
    if len(argv) > 1 and argv[1] == "--coverage":
        return coverage()
    if len(argv) > 1:
        print(f"FAIL: unknown option {argv[1]} (only --coverage)")
        return 1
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

    # 4. weights
    serial = serial_set()
    rows = timing_rows()
    unweighed = [n for n in (serial or []) if n not in rows]
    check("every SERIAL_SET test has a timing row", serial is not None and not unweighed,
          f"unweighed: {unweighed} -- a missing row is billed 6 s, so the group "
          f"that owns a 200 s test looks balanced on paper and runs long")
    blind = [n for n in sel if n not in rows]
    check("every test in the plan has a timing row", not blind,
          f"{len(blind)} unweighed: {blind[:8]} -- each is billed 6 s, so a shard "
          f"that owns a 60 s test is planned as if the test cost nothing")

    # 5. edges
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
