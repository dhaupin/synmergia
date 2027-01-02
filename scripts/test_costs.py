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

PASS_RE = re.compile(r"^\[runner\]\s+PASS (\S+) (\d+)s\s*$")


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
    return [{"name": f"g{i + 1}", "tests": " ".join(sorted(g))} for i, g in enumerate(groups) if g]


def from_log(log: pathlib.Path) -> dict[str, float]:
    seen: dict[str, float] = {}
    for line in log.read_text(errors="replace").splitlines():
        m = PASS_RE.match(line.rstrip())
        if m:
            seen[m.group(1)] = float(m.group(2))
    return seen


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("pack")
    p.add_argument("--n", type=int, required=True)
    p.add_argument("--costs", default="scripts/testcosts.conf")
    p.add_argument("--tests", required=True)
    p.add_argument("--loads", action="store_true", help="report each group's weight on stderr")

    f = sub.add_parser("from-log")
    f.add_argument("log")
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

    log = pathlib.Path(a.log)
    if not log.is_file():
        print(f"test_costs: no such log: {log}", file=sys.stderr)
        return 2
    seen = from_log(log)
    if not seen:
        print("test_costs: no per-test timings in the log (does the runner print them?)", file=sys.stderr)
        return 2
    if a.merge and a.out:
        merged = read_costs(pathlib.Path(a.out))
        merged.update(seen)
        seen = merged
    body = ["# Measured test costs (seconds, one CI runner). Generated -- do not hand-edit.",
            "# `python3 scripts/test_costs.py from-log <log> --out scripts/testcosts.conf`",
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
