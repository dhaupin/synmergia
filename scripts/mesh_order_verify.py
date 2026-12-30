#!/usr/bin/env python3
## mesh_order_verify.py -- cross-shard ordering verifier (T151-SYN-16B6T round 12).
##
## Reads the ORDER-EMIT / ORDER-PROBE lines a shard prints when ORDER_PROBE=1
## (game/tests/support/mesh_shard.gd) and asserts, for every (receiver, source)
## pair:
##   - the source's seqs arrived in strictly increasing order (ordered=1),
##   - with no duplicates (dups=0), no gaps (gaps=0), no reordering
##     (unordered=0), starting at 0 and ending at received-1,
##   - and the receiver's delivery count EQUALS the source's emit count
##     (nothing lost, nothing invented).
##
## This is a correctness proof, not a throughput one: it fails on the first lost,
## duplicated or reordered event, so a broken mesh cannot pass silently.
import argparse
import glob
import os
import re
import sys

EMIT_RE = re.compile(r"^ORDER-EMIT shard_id=(\S+) emitted=(\d+)$")
PROBE_RE = re.compile(
    r"^ORDER-PROBE shard_id=(\S+) source=(\S+) first=(-?\d+) last=(-?\d+) "
    r"received=(\d+) dups=(\d+) gaps=(\d+) unordered=(\d+) ordered=(\d+)$")


def parse(logdir):
    emit = {}
    recv = {}
    for path in sorted(glob.glob(os.path.join(logdir, "mesh_shard.*.log"))):
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                m = EMIT_RE.match(line.strip())
                if m:
                    emit[m.group(1)] = int(m.group(2))
                    continue
                m = PROBE_RE.match(line.strip())
                if m:
                    r, s = m.group(1), m.group(2)
                    recv[(r, s)] = {
                        "first": int(m.group(3)),
                        "last": int(m.group(4)),
                        "received": int(m.group(5)),
                        "dups": int(m.group(6)),
                        "gaps": int(m.group(7)),
                        "unordered": int(m.group(8)),
                        "ordered": int(m.group(9)),
                    }
    return emit, recv


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", required=True)
    ap.add_argument("--label", required=True)
    ap.add_argument("--expect-sources", type=int, default=1,
                    help="expected number of distinct source shards each receiver sees")
    ap.add_argument("--min-events", type=int, default=1,
                    help="minimum events a source must have emitted")
    args = ap.parse_args()

    emit, recv = parse(args.dir)
    fails = []
    if not emit:
        fails.append("no ORDER-EMIT lines found (ORDER_PROBE not enabled?)")
    if not recv:
        fails.append("no ORDER-PROBE lines found (no routed events observed)")
    for shard, n in sorted(emit.items()):
        if n < args.min_events:
            fails.append("%s emitted only %d events (< %d)" % (shard, n, args.min_events))

    # Per receiver: how many distinct sources did it see?
    sources_by_recv = {}
    for (r, s) in recv:
        sources_by_recv.setdefault(r, set()).add(s)
    for r, srcs in sources_by_recv.items():
        if len(srcs) != args.expect_sources:
            fails.append("receiver %s saw %d source(s) %s, expected %d" % (
                r, len(srcs), sorted(srcs), args.expect_sources))

    total_received = 0
    for (r, s), v in sorted(recv.items()):
        total_received += v["received"]
        if v["ordered"] != 1:
            fails.append("%s<-%s NOT ordered (ordered=0 dups=%d gaps=%d unordered=%d first=%d last=%d received=%d)" % (
                r, s, v["dups"], v["gaps"], v["unordered"], v["first"], v["last"], v["received"]))
        if v["dups"] != 0:
            fails.append("%s<-%s duplicated %d event(s)" % (r, s, v["dups"]))
        if v["gaps"] != 0:
            fails.append("%s<-%s dropped %d event(s) (gaps)" % (r, s, v["gaps"]))
        if v["first"] != 0:
            fails.append("%s<-%s first seq %d != 0" % (r, s, v["first"]))
        if v["received"] != v["last"] + 1:
            fails.append("%s<-%s received %d != last+1 (%d)" % (r, s, v["received"], v["last"] + 1))
        if s in emit and v["received"] != emit[s]:
            fails.append("%s<-%s delivery count %d != source emit count %d" % (
                r, s, v["received"], emit[s]))
        if s not in emit:
            fails.append("%s<-%s source %s never printed ORDER-EMIT" % (r, s, s))

    print("[order] %s: sources=%d receivers=%d pairs=%d total_received=%d" % (
        args.label, len(emit), len(sources_by_recv), len(recv), total_received))
    for (r, s), v in sorted(recv.items()):
        print("[order] %s  %s <- %s  emitted=%s received=%d first=%d last=%d dups=%d gaps=%d unordered=%d ordered=%d" % (
            args.label, r, s, emit.get(s, "?"), v["received"], v["first"], v["last"],
            v["dups"], v["gaps"], v["unordered"], v["ordered"]))
    if fails:
        for f in fails:
            print("ORDER FAIL: " + f)
        print("MESH ORDER PROBE: FAIL (%s)" % args.label)
        sys.exit(1)
    print("MESH ORDER PROBE: PASS (%s)" % args.label)


if __name__ == "__main__":
    main()
