#!/usr/bin/env python3
"""Measured test costs, and the group splitter that uses them.

A CI group's wall is its SLOWEST schedule, so how the tests are dealt matters
as much as how many groups there are. The splitter dealt them round-robin by
COUNT, which is only balanced when every test costs the same: measured on run
53275633922, eight groups of 50 ran 96 s to 208 s of tests, so the run paid
208 s for a 158 s average.

Two subcommands:

    pack --n N [--costs FILE] --tests "a b c"   JSON matrix, longest-first
    from-log FILE [--out FILE] [--merge]        runner log -> cost table

`pack` is longest-processing-time first: every test goes to the group that has
the least weight so far. With a cost for every test that lands within
`max(total/N, slowest)`; a test with no entry costs the MEDIAN of the entries it
does have, so a new test is treated as typical rather than free.

The table is a WEIGHT LIST, not a gate: a stale entry mis-balances a group, it
never fails a run, and a test missing from it is not an error. `from-log` reads
the seconds the runner prints per test (`[runner]    PASS <name> 12s`), so a
table is refreshed by one command against a real run -- see the round file
`labs/tasks/log/2027-01-02/T0G366-SYN-*.md`.
"""
from __future__ import annotations

import argparse
import json
import pathlib
import re
import statistics
import sys

PASS_RE = re.compile(r"\[runner\]\s+PASS (\S+) (\d+)s\s*$")


def read_costs(path: pathlib.Path) -> dict[str, float]:
    costs: dict[str, float] = {}
    if not path.is_file():
        return costs
    for line in path.read_text().splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) != 2:
            continue
        try:
            costs[parts[0]] = float(parts[1])
        except ValueError:
            continue
    return costs


def pack(tests: list[str], n: int, costs: dict[str, float]) -> list[dict[str, str]]:
    if not tests:
        return []
    n = max(1, min(n, len(tests)))
    default = statistics.median(costs.values()) if costs else 1.0
    weighted = [(costs.get(t, default), t) for t in tests]
    weighted.sort(key=lambda pair: (-pair[0], pair[1]))
    groups: list[list[str]] = [[] for _ in range(n)]
    load = [0.0] * n
    for weight, name in weighted:
        k = min(range(n), key=lambda i: (load[i], i))
        groups[k].append(name)
        load[k] += weight
    # Tests stay in weight order INSIDE the group: the runner feeds them to
    # xargs -P4 in the order it is handed them, so a 145 s test that arrives
    # last becomes a 145 s tail with three idle cores. Longest-first is the
    # same law one level down, and it costs nothing to emit it.
    return [{"name": f"g{i + 1}", "tests": " ".join(g)} for i, g in enumerate(groups) if g]


def from_log(log: pathlib.Path) -> dict[str, float]:
    seen: dict[str, float] = {}
    for line in log.read_text(errors="replace").splitlines():
        m = PASS_RE.search(line.rstrip())
        if m:
            seen[m.group(1)] = float(m.group(2))
    return seen


def self_test() -> int:
    """The splitter's laws. A deal that cannot be shown to balance is a guess."""
    bad = 0

    def leg(name: str, ok: bool, detail: str = "") -> None:
        nonlocal bad
        print(f"  {'PASS' if ok else 'FAIL'} {name}{'' if ok else ' -- ' + detail}")
        if not ok:
            bad += 1

    def load_of(groups: list[dict[str, str]], costs: dict[str, float], default: float) -> list[float]:
        return [sum(costs.get(t, default) for t in g["tests"].split()) for g in groups]

    # Equal costs deal evenly: six 10 s tests over two groups is 30 s each.
    costs = {f"t{i}": 10.0 for i in range(6)}
    groups = pack(list(costs), 2, costs)
    loads = load_of(groups, costs, 10.0)
    leg("equal costs deal evenly", loads == [30.0, 30.0], f"loads={loads}")

    # A monster is unavoidable, but it must not drag a second test with it:
    # 100 s + eight 1 s tests over three groups -> the monster stands alone and
    # the other two groups split the rest evenly.
    costs = {"monster": 100.0, **{f"t{i}": 1.0 for i in range(8)}}
    groups = pack(list(costs), 3, costs)
    monster = [g for g in groups if "monster" in g["tests"].split()][0]
    others = sorted(load_of([g for g in groups if g is not monster], costs, 1.0))
    leg("the monster is alone", monster["tests"].split() == ["monster"] and others[-1] - others[0] <= 1.0,
        f"monster={monster['tests']} others={others}")

    # An unknown test costs the MEDIAN of the table, not zero: a new test is
    # treated as typical, so it cannot be piled into one group for free.
    costs = {"a": 10.0, "b": 20.0}
    groups = pack(["u1", "u2", "u3", "u4"], 2, costs)
    loads = load_of(groups, costs, statistics.median(costs.values()))
    leg("unknown tests cost the median", loads == [30.0, 30.0], f"loads={loads}")

    # Every test exactly once, no empty group, names g1..gN, and the same input
    # twice is the same plan (a splitter that shuffles cannot be reproduced).
    costs = {"a": 5.0, "b": 2.0, "c": 9.0, "d": 1.0, "e": 4.0}
    first = pack(list(costs), 6, costs)
    second = pack(list(costs), 6, costs)
    members = sorted(t for g in first for t in g["tests"].split())
    leg("every test once, in every group", members == sorted(costs), f"{members}")
    leg("no empty group", all(g["tests"] for g in first), f"{first}")
    leg("deterministic", first == second, f"{first} != {second}")
    leg("names are g1..gN", [g["name"] for g in first] == [f"g{i}" for i in range(1, len(first) + 1)])

    # A group is handed to `xargs -P4` in order, so its own tests are dealt
    # longest-first too -- a monster that arrives last is a tail on one core.
    heavy = {"monster": 100.0, "big": 40.0, "small": 2.0}
    groups = pack(list(heavy), 1, heavy)
    leg("tests inside a group are longest-first", groups[0]["tests"].split() == ["monster", "big", "small"],
        groups[0]["tests"])

    # An empty selection is an empty plan, and more groups than tests is capped.
    leg("empty selection", pack([], 4, {}) == [])
    leg("groups capped at the test count", len(pack(["x", "y"], 8, {})) == 2)

    print(f"test_costs: {'FAIL' if bad else 'PASS'} ({bad} leg(s) red)")
    return 1 if bad else 0


def main(argv: list[str]) -> int:
    if argv[:1] == ["--self-test"]:
        return self_test()

    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("pack")
    p.add_argument("--n", type=int, required=True)
    p.add_argument("--costs", default="scripts/testcosts.conf")
    p.add_argument("--tests", required=True)
    p.add_argument("--loads", action="store_true", help="report each group's weight on stderr")

    f = sub.add_parser("from-log")
    f.add_argument("logs", nargs="+", help="one or more runner logs; repeated tests are AVERAGED")
    f.add_argument("--out", default="")
    f.add_argument("--merge", action="store_true", help="keep entries the log does not mention")

    a = ap.parse_args(argv)

    if a.cmd == "pack":
        tests = a.tests.split()
        costs = read_costs(pathlib.Path(a.costs))
        groups = pack(tests, a.n, costs)
        if a.loads:
            by_name = {g["name"]: g["tests"].split() for g in groups}
            default = statistics.median(costs.values()) if costs else 1.0
            for name, members in by_name.items():
                total = sum(costs.get(t, default) for t in members)
                print(f"{name}: {len(members)} tests, {total:.0f}s", file=sys.stderr)
        print(json.dumps(groups))
        return 0

    seen: dict[str, float] = {}
    samples: dict[str, list[float]] = {}
    for name in a.logs:
        log = pathlib.Path(name)
        if not log.is_file():
            print(f"test_costs: no such log: {log}", file=sys.stderr)
            return 2
        for test, secs in from_log(log).items():
            samples.setdefault(test, []).append(secs)
    # More than one sample is a MEDIAN, not a mean: one run's contention spike
    # (a group that happened to seat three world boots together) must not
    # decide a test's weight.
    seen = {t: statistics.median(v) for t, v in samples.items()}
    if not seen:
        print("test_costs: no per-test timings in the logs (does the runner print them?)", file=sys.stderr)
        return 2
    if a.merge and a.out:
        merged = read_costs(pathlib.Path(a.out))
        merged.update(seen)
        seen = merged
    body = ["# Measured test costs (seconds, one CI runner). Generated -- do not hand-edit.",
            "# `python3 scripts/test_costs.py from-log <log> [more logs...] --out scripts/testcosts.conf`",
            "# Repeated tests are the MEDIAN of their samples.",
            "# A test with no entry costs the table's median, and a stale entry only",
            "# mis-balances a group: this is a weight list, never a gate."]
    body += [f"{name} {seen[name]:g}" for name in sorted(seen)]
    text = "\n".join(body) + "\n"
    if a.out:
        pathlib.Path(a.out).write_text(text)
        print(f"test_costs: {len(seen)} entries -> {a.out}", file=sys.stderr)
    else:
        print(text, end="")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
