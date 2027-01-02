#!/usr/bin/env python3
"""mesh_soak_summary.py -- summarize a mesh scale/soak run from its logs.

Reads the per-process logs written by scripts/mesh_scale_harness.sh with
KEEP_LOGS=1 in one directory:
  mesh_coordinator.<stamp>.log   (COORDINATOR RESULT, COORDINATOR MEM)
  mesh_broker.<stamp>.log        (MESH BROKER READY / STATS)
  mesh_shard.<stamp>.<n>.log     (SHARD RESULT, SHARD MEM)
  mesh_client.<stamp>.<n>.log    (CLIENT RESULT, CLIENT MEM)

Prints a concise `[soak]` drift summary and PASS/FAIL checks. Exits nonzero on
a failed check. Stdlib only.

Usage:
  python3 scripts/mesh_soak_summary.py --dir /path/to/logs \
      [--prefix mesh] [--stamp 12345] \
      [--max-rss-drift-mb 64] [--max-coordinator-drift-mb 32] \
      [--max-shard-drift-mb 64] [--max-guest-drift-mb 32] \
      [--max-rss-drift-pct 2.0] [--max-post5-drift-pct 1.0] \
      [--post5-min-drift-mb 1.0]

For long soaks (wall >= 300 s) the summary also enforces the round 11 memory
law: every RSS series must drift less than 2 percent from its t>=30 s baseline
to the end, and must not keep growing after the first 5 minutes (first sample
at/after t=300 s to the last sample stays within max(1 MiB, 1 percent)).
"""
from __future__ import annotations

import argparse
import glob
import os
import re
import statistics
import sys

KV_RE = re.compile(r'(\w+)=("([^"]*)"|\S+)')


def kv(line: str) -> dict:
    row = {}
    for m in KV_RE.finditer(line):
        row[m.group(1)] = m.group(3) if m.group(3) is not None else m.group(2)
    return row


def read(path: str) -> str:
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            return handle.read()
    except OSError:
        return ""


def first_line(text: str, tag: str):
    for line in text.splitlines():
        if line.startswith(tag):
            return line
    return None


def lines_with(text: str, tag: str) -> list:
    return [line for line in text.splitlines() if line.startswith(tag)]


def num(row: dict, key: str, default: float = -1.0) -> float:
    try:
        return float(row[key])
    except (KeyError, TypeError, ValueError):
        return default


def parse_mem(text: str, tag: str) -> list:
    """Return [(t_ms, rss_kb)] for one process log's MEM samples."""
    samples = []
    for line in lines_with(text, tag):
        row = kv(line)
        t = num(row, "t", -1.0)
        rss = num(row, "rss_kb", -1.0)
        if t >= 0.0 and rss > 0.0:
            samples.append((t, rss))
    return samples


def combine_series(series_list: list) -> list:
    """Sum several process time series sample-by-sample (min common length)."""
    usable = [s for s in series_list if s]
    if not usable:
        return []
    n = min(len(s) for s in usable)
    out = []
    for i in range(n):
        t = max(s[i][0] for s in usable)
        rss = sum(s[i][1] for s in usable)
        out.append((t, rss))
    return out


def series_stats(series: list, process_series: list, wall_ms: float) -> dict | None:
    if not series:
        return None
    min_t = 30000.0 if wall_ms >= 30000.0 else 5000.0
    selected = [rss for t, rss in series if t >= min_t]
    if not selected:
        selected = [rss for _t, rss in series]
    first = float(selected[0])
    last = float(selected[-1])
    drift_kb = last - first
    drift_mb = drift_kb / 1000.0
    pct = (drift_kb / first * 100.0) if first > 0.0 else 0.0
    max_process = 0.0
    for s in process_series:
        if s:
            max_process = max(max_process, max(rss for _t, rss in s))
    return {
        "n": len(series),
        "sel_n": len(selected),
        "t_first": series[0][0],
        "t_last": series[-1][0],
        "first": first,
        "last": last,
        "min": min(selected),
        "max": max(selected),
        "median": statistics.median(selected),
        "max_rss": max(rss for _t, rss in series),
        "max_process": max_process,
        "drift_kb": drift_kb,
        "drift_mb": drift_mb,
        "pct": pct,
    }


def post_five_stats(series: list, min_t_ms: float = 300000.0) -> dict | None:
    """Compare the first sample at/after 5 minutes with the final sample."""
    if not series:
        return None
    after = [(t, rss) for t, rss in series if t >= min_t_ms]
    if not after:
        return None
    first_t, first = after[0]
    last_t, last = series[-1]
    drift_kb = last - first
    pct = (drift_kb / first * 100.0) if first > 0.0 else 0.0
    return {
        "t_first": first_t,
        "t_last": last_t,
        "first": first,
        "last": last,
        "drift_kb": drift_kb,
        "drift_mb": drift_kb / 1000.0,
        "pct": pct,
    }


def print_post5(label: str, stats: dict | None) -> None:
    if stats is None:
        print("[soak] rss post5 %s: no sample at/after t=300000 ms" % label)
        return
    print(
        "[soak] rss post5 %s: t=%.0f..%.0f ms first=%.0f KB last=%.0f KB "
        "drift=%+.1f MB (%+.2f%%)"
        % (
            label, stats["t_first"], stats["t_last"], stats["first"],
            stats["last"], stats["drift_mb"], stats["pct"],
        )
    )


def print_rss(label: str, stats: dict | None, has_process_max: bool) -> None:
    if stats is None:
        print("[soak] rss %s: no MEM samples" % label)
        return
    extra = ""
    if has_process_max:
        extra = " max_process_kb=%.0f" % stats["max_process"]
    print(
        "[soak] rss %s: samples=%d t=%.0f..%.0f ms first=%.0f KB last=%.0f KB "
        "min=%.0f KB max=%.0f KB median=%.0f KB drift=%+.1f MB (%+.2f%%) "
        "max_rss_kb=%.0f%s"
        % (
            label, stats["n"], stats["t_first"], stats["t_last"],
            stats["first"], stats["last"], stats["min"], stats["max"],
            stats["median"], stats["drift_mb"], stats["pct"],
            stats["max_rss"], extra,
        )
    )


def main() -> int:
    ap = argparse.ArgumentParser(description="Summarize mesh soak logs")
    ap.add_argument("--dir", required=True, help="directory with mesh_*.log files")
    ap.add_argument("--prefix", default="mesh", help="log file prefix (default mesh)")
    ap.add_argument("--stamp", default="", help="run stamp (default: newest coordinator log)")
    ap.add_argument("--max-rss-drift-mb", type=float, default=64.0,
                    help="total RSS drift threshold in MB (default 64)")
    ap.add_argument("--max-coordinator-drift-mb", type=float, default=32.0,
                    help="coordinator RSS drift threshold in MB (default 32)")
    ap.add_argument("--max-shard-drift-mb", type=float, default=64.0,
                    help="shard-group RSS drift threshold in MB (default 64)")
    ap.add_argument("--max-guest-drift-mb", type=float, default=32.0,
                    help="guest-group RSS drift threshold in MB (default 32)")
    ap.add_argument("--max-rss-drift-pct", type=float, default=2.0,
                    help="long-soak RSS drift limit in percent after 30 s (default 2.0)")
    ap.add_argument("--max-post5-drift-pct", type=float, default=1.0,
                    help="long-soak post-5-minute RSS growth limit in percent (default 1.0)")
    ap.add_argument("--post5-min-drift-mb", type=float, default=1.0,
                    help="minimum post-5-minute RSS growth allowance in MB (default 1.0)")
    ap.add_argument("--max-bytes-per-peer-tick", type=float, default=2048.0,
                    help="wire ceiling per peer per tick, in bytes (default 2048; the "
                         "100-peer AOI+delta ladder measured 163 still / 1199 with every "
                         "row moving, and 9287 for the flat unscoped broadcast)")
    args = ap.parse_args()

    log_dir = args.dir
    prefix = args.prefix
    if not os.path.isdir(log_dir):
        print("FAIL: log dir does not exist: %s" % log_dir)
        return 1
    stamp = args.stamp
    if not stamp:
        pattern = os.path.join(log_dir, "%s_coordinator.*.log" % prefix)
        candidates = glob.glob(pattern)
        if not candidates:
            print("FAIL: no coordinator log matches %s" % pattern)
            return 1
        newest = max(candidates, key=os.path.getmtime)
        base = os.path.basename(newest)
        head = "%s_coordinator." % prefix
        stamp = base[len(head):-4] if base.startswith(head) and base.endswith(".log") else ""

    coord_path = os.path.join(log_dir, "%s_coordinator.%s.log" % (prefix, stamp))
    broker_path = os.path.join(log_dir, "%s_broker.%s.log" % (prefix, stamp))

    def numbered(kind: str) -> list:
        items = []
        pat = os.path.join(log_dir, "%s_%s.%s.*.log" % (prefix, kind, stamp))
        for path in glob.glob(pat):
            tail = os.path.basename(path)[len("%s_%s.%s." % (prefix, kind, stamp)):-4]
            if tail.isdigit():
                items.append((int(tail), path))
        items.sort()
        return [p for _i, p in items]

    shard_paths = numbered("shard")
    client_paths = numbered("client")
    coord_text = read(coord_path)
    broker_text = read(broker_path)
    coord_line = first_line(coord_text, "COORDINATOR RESULT ")
    coord = kv(coord_line) if coord_line else {}
    if not coord:
        print("FAIL: no COORDINATOR RESULT in %s" % coord_path)
        return 1
    shard_texts = [read(p) for p in shard_paths]
    client_texts = [read(p) for p in client_paths]
    shard_rows = []
    for text in shard_texts:
        for line in lines_with(text, "SHARD RESULT "):
            shard_rows.append(kv(line))
    by_shard_id = {}
    for row in shard_rows:
        by_shard_id[str(row.get("shard_id", ""))] = row
    if all(("shard_%d" % i) in by_shard_id for i in range(1, len(by_shard_id) + 1)):
        shard_rows = [by_shard_id["shard_%d" % i]
                      for i in range(1, len(by_shard_id) + 1)]
    bytes_rows = []
    for text in shard_texts:
        for line in lines_with(text, "SHARD BYTES "):
            bytes_rows.append(kv(line))
    client_rows = [kv(first_line(t, "CLIENT RESULT ")) for t in client_texts
                   if first_line(t, "CLIENT RESULT ") is not None]

    fail_labels = []

    def check(ok: bool, label: str, detail: str = "") -> None:
        print(("PASS: " if ok else "FAIL: ") + label + (" " + detail if detail else ""))
        if not ok:
            fail_labels.append(label)

    wall_ms = num(coord, "wall_ms", -1.0)
    if wall_ms < 0.0:
        walls = [num(r, "wall_ms", -1.0) for r in shard_rows]
        wall_ms = max(walls) if walls and max(walls) > 0 else 0.0
    print("[soak] files: dir=%s stamp=%s coordinator=yes shard_processes=%d shards=%d clients=%d broker=%s" % (
        log_dir, stamp, len(shard_paths), len(shard_rows), len(client_rows),
        "yes" if broker_text else "no"))

    # --- churn / refusals ---
    guest_joins = sum(int(num(r, "joins", 0)) for r in client_rows)
    guest_leaves = sum(int(num(r, "leaves", 0)) for r in client_rows)
    guest_failures = sum(int(num(r, "failures", 0)) for r in client_rows)
    total_clients = sum(int(num(r, "peers", 0)) for r in client_rows)
    if total_clients <= 0:
        total_clients = sum(int(num(r, "peak_peers", 0)) for r in shard_rows)
    shard_joins = sum(int(num(r, "joins", 0)) for r in shard_rows)
    shard_leaves = sum(int(num(r, "leaves", 0)) for r in shard_rows)
    refusal_pct = (guest_failures * 100.0 / guest_joins) if guest_joins > 0 else 0.0
    print("[soak] run: wall=%.1f s clients=%d guest_joins=%d guest_leaves=%d guest_failures=%d "
          "refusal_rate=%.3f%% shard_joins=%d shard_leaves=%d roster_peak=%s" % (
              wall_ms / 1000.0, total_clients, guest_joins, guest_leaves,
              guest_failures, refusal_pct, shard_joins, shard_leaves,
              coord.get("roster_peak", "?")))
    check(guest_joins > 0 and guest_failures * 100 <= guest_joins,
          "guest churn refusals stay within 1 percent of joins",
          "(failures=%d joins=%d rate=%.3f%%)" % (
              guest_failures, guest_joins, refusal_pct))

    # --- routing / dropped ---
    emitted = sum(int(num(r, "route_emitted", 0)) for r in shard_rows)
    pub_fail = sum(int(num(r, "route_publish_fail", 0)) for r in shard_rows)
    routed = int(num(coord, "routed_total", 0))
    dropped = int(num(coord, "dropped_total", -1))
    print("[soak] routing: emitted=%d routed=%d dropped=%d publish_fail=%d "
          "by_player=%s by_shard=%s roster_messages=%s" % (
              emitted, routed, dropped, pub_fail, coord.get("by_player_total", "?"),
              coord.get("by_shard_total", "?"), coord.get("roster_messages", "?")))
    check(dropped == 0, "coordinator dropped no route requests", "(dropped=%d)" % dropped)
    check(pub_fail == 0, "shards had no route publish failures", "(publish_fail=%d)" % pub_fail)

    # Wire cost: what the tick actually put on the socket. A time-only budget
    # let a flat 100-peer broadcast read as healthy while it shipped 936 KB per
    # tick, so the byte number is reported AND gated (T0G2W3-SYN-SES4E).
    if bytes_rows:
        worst_peer_tick = max(num(r, "bytes_per_peer_tick", -1.0) for r in bytes_rows)
        tick_bytes = sum(num(r, "bytes_per_tick", 0.0) for r in bytes_rows)
        worst_sec = max(num(r, "bytes_per_sec", -1.0) for r in bytes_rows)
        rows_sent = sum(num(r, "rows_total", 0.0) for r in bytes_rows)
        skipped = sum(num(r, "skipped_total", 0.0) for r in bytes_rows)
        print("[soak] wire: bytes_per_tick=%d bytes_per_sec=%d worst_bytes_per_peer_tick=%d "
              "rows_sent=%d skipped_peer_ticks=%d ceiling=%.0f"
              % (tick_bytes, worst_sec, worst_peer_tick, rows_sent, skipped,
                 args.max_bytes_per_peer_tick))
        check(worst_peer_tick <= args.max_bytes_per_peer_tick,
              "the tick's wire cost stays under the per-peer ceiling",
              "(worst_bytes_per_peer_tick=%.0f ceiling=%.0f)"
              % (worst_peer_tick, args.max_bytes_per_peer_tick))
    else:
        check(False, "the ladder reported its wire cost",
              "(no SHARD BYTES line: a budget with no bytes is the hole this gates)")

    # --- coordinator tick cost ---
    budget_us = num(coord, "budget_ms", 50.0) * 1000.0
    route_ticks = int(num(coord, "route_ticks", 0))
    route_p50 = num(coord, "route_tick_p50_us", -1.0)
    route_p99 = num(coord, "route_tick_p99_us", -1.0)
    route_max = num(coord, "route_tick_max_us", -1.0)
    route_over = int(num(coord, "route_tick_over_budget", 0))
    tick_p50 = num(coord, "tick_p50_us", -1.0)
    tick_p99 = num(coord, "tick_p99_us", -1.0)
    tick_max = num(coord, "tick_max_us", -1.0)
    tick_over = int(num(coord, "tick_over_budget", 0))
    print("[soak] coordinator ticks: p50=%.3f ms p99=%.3f ms max=%.3f ms over=%d/%d" % (
        tick_p50 / 1000.0, tick_p99 / 1000.0, tick_max / 1000.0,
        tick_over, int(num(coord, "ticks", 0))))
    print("[soak] coordinator route ticks: p50=%.3f ms p99=%.3f ms max=%.3f ms over=%d/%d "
          "budget=%.1f ms" % (
              route_p50 / 1000.0, route_p99 / 1000.0, route_max / 1000.0,
              route_over, route_ticks, budget_us / 1000.0))
    print("[soak] coordinator phases max_us: ingest=%s poll=%s route=%s publish=%s" % (
        coord.get("phase_ingest_max_us", "?"), coord.get("phase_poll_max_us", "?"),
        coord.get("phase_route_max_us", "?"), coord.get("phase_publish_max_us", "?")))
    check(route_ticks > 0, "coordinator processed route traffic", "(route_ticks=%d)" % route_ticks)
    check(route_p99 <= budget_us and route_over == 0,
          "coordinator route-tick p99 is under 50 ms with 0 ticks over",
          "(p99=%.3f ms max=%.3f ms over=%d/%d)" % (
              route_p99 / 1000.0, route_max / 1000.0, route_over, route_ticks))
    check(tick_p99 <= budget_us and tick_over == 0,
          "coordinator all-tick p99 is under 50 ms with 0 ticks over",
          "(p99=%.3f ms max=%.3f ms over=%d)" % (
              tick_p99 / 1000.0, tick_max / 1000.0, tick_over))
    if "tick_budget_us" in coord:
        pre_mesh = int(num(coord, "pending_mesh_end_preflush", 0))
        pre_route = int(num(coord, "pending_route_end_preflush", 0))
        pre_publish = int(num(coord, "pending_publish_end_preflush", 0))
        coord_deferred = int(num(coord, "tick_budget_deferred_ticks", 0))
        coord_pending_route_max = int(num(coord, "tick_pending_route_max", 0))
        coord_pending_publish_max = int(num(coord, "tick_pending_publish_max", 0))
        print("[soak] coordinator tick budget: budget_us=%s deferred_ticks=%d "
              "pending_route_max=%d pending_publish_max=%d "
              "pending_end_preflush=%d/%d/%d" % (
                  coord.get("tick_budget_us"), coord_deferred,
                  coord_pending_route_max, coord_pending_publish_max,
                  pre_mesh, pre_route, pre_publish))
        check(pre_mesh == 0 and pre_route == 0 and pre_publish == 0,
              "coordinator drained carried mesh/route/publish work with 0 pending before the exit flush",
              "(pending=%d/%d/%d)" % (pre_mesh, pre_route, pre_publish))

    # --- shard tick cost ---
    shard_p50 = max([num(r, "tick_p50_us", -1.0) for r in shard_rows] or [-1.0])
    shard_p99 = max([num(r, "tick_p99_us", -1.0) for r in shard_rows] or [-1.0])
    shard_max = max([num(r, "tick_max_us", -1.0) for r in shard_rows] or [-1.0])
    shard_over = sum(int(num(r, "tick_over_budget", 0)) for r in shard_rows)
    shard_ticks = sum(int(num(r, "ticks", 0)) for r in shard_rows)
    has_deferred = any("tick_slices_deferred" in r or "tick_deferred" in r for r in shard_rows)
    deferred = sum(int(num(r, "tick_slices_deferred", num(r, "tick_deferred", 0))) for r in shard_rows)
    deferred_peers_max = max([num(r, "tick_peers_deferred_max", num(r, "tick_deferred_peers_max", 0.0)) for r in shard_rows] or [0.0])
    deferred_peers_total = sum(int(num(r, "tick_peers_deferred_total", 0)) for r in shard_rows)
    processed_total = sum(int(num(r, "tick_processed_total", 0)) for r in shard_rows)
    slice_budget = max([num(r, "tick_slice_budget_us", -1.0) for r in shard_rows] or [-1.0])
    shard_line = ("[soak] shard ticks: p50_max=%.1f us p99_max=%.1f us max=%.1f us "
                  "over=%d/%d" % (shard_p50, shard_p99, shard_max, shard_over, shard_ticks))
    if has_deferred:
        shard_line += " slice_budget_us=%.0f ticks_deferred=%d peers_deferred_max=%.0f peers_deferred_total=%d processed_total=%d" % (
            slice_budget, deferred, deferred_peers_max, deferred_peers_total,
            processed_total)
    print(shard_line)
    has_tick_budget = any("tick_budget_us" in r for r in shard_rows)
    if has_tick_budget:
        tick_budget_values = [int(num(r, "tick_budget_us", -1)) for r in shard_rows]
        tick_budget_max = max(tick_budget_values or [-1])
        budget_deferred_ticks = sum(int(num(r, "tick_budget_deferred_ticks", 0)) for r in shard_rows)
        pending_routed_max = max([int(num(r, "tick_pending_routed_max", 0)) for r in shard_rows] or [0])
        pending_routed_end = sum(int(num(r, "tick_pending_routed_end", 0)) for r in shard_rows)
        pending_emit_end = sum(int(num(r, "tick_pending_emit_end", 0)) for r in shard_rows)
        bus_rx_deferred_max = max([int(num(r, "tick_bus_rx_deferred_max", 0)) for r in shard_rows] or [0])
        print("[soak] shard tick budget: budget_us=%d deferred_ticks=%d pending_routed_max=%d "
              "pending_routed_end=%d pending_emit_end=%d bus_rx_deferred_bytes_max=%d" % (
                  tick_budget_max, budget_deferred_ticks, pending_routed_max,
                  pending_routed_end, pending_emit_end, bus_rx_deferred_max))
        check(tick_budget_values and all(v == 50000 for v in tick_budget_values),
              "every shard enforced the 50 ms per-tick work budget",
              "(values=%s)" % ",".join(str(v) for v in tick_budget_values))
        check(pending_routed_end == 0 and pending_emit_end == 0,
              "every shard drained carried routed and emit work with 0 pending at exit",
              "(pending_routed_end=%d pending_emit_end=%d)" % (
                  pending_routed_end, pending_emit_end))
    # --- measured client cap (SCALE: the cap is derived from a measured
    # per-client tick cost, not asserted). Skipped on a stall run, where a
    # freeze legitimately inflates one tick and the p99 check above owns it.
    has_cap = any("cap_honest" in r for r in shard_rows)
    if has_cap and int(num(coord, "stall_seen", 0)) == 0:
        cap_derived = [int(num(r, "cap_derived", -1)) for r in shard_rows]
        per_client_p99 = [int(num(r, "tick_us_per_client_p99", -1)) for r in shard_rows]
        per_client_worst = [int(num(r, "tick_us_per_client_max", -1)) for r in shard_rows]
        expected = [int(num(r, "expected", 0)) for r in shard_rows]
        honest = all(int(num(r, "cap_honest", 0)) == 1 for r in shard_rows)
        print("[soak] measured client cap (p99 of one full state pass per client, worst pass beside it): "
              "cap_derived=%s per_client_p99=%s per_client_max=%s expected=%s" % (
                  ",".join(str(v) for v in cap_derived),
                  ",".join(str(v) for v in per_client_p99),
                  ",".join(str(v) for v in per_client_worst),
                  ",".join(str(v) for v in expected)))
        short = ["%s carries %d at a %d-client cap (p99 %d us/peer, worst pass %d us/peer)"
                 % (r.get("shard_id", "?"), exp, cap, p99, worst)
                 for r, cap, p99, worst, exp in zip(shard_rows, cap_derived, per_client_p99,
                                                    per_client_worst, expected)
                 if cap < exp]
        check(honest,
              "every shard's client count fits the cap derived from its own measured per-client cost",
              "(%s)" % ("; ".join(short) if short else "cap_derived=%s expected=%s" % (
                  cap_derived, expected)))
    if int(num(coord, "stall_seen", 0)) > 0:
        check(shard_p99 >= 0 and shard_p99 <= budget_us,
              "stall run: every shard tick p99 is under 50 ms (freeze ticks reported)",
              "(shard_tick_p99_max=%.1f us shard_tick_max=%.1f us over=%d/%d)" % (
                  shard_p99, shard_max, shard_over, shard_ticks))
    else:
        check(shard_p99 >= 0 and shard_p99 <= budget_us and shard_over == 0,
              "every shard tick p99 is under 50 ms with 0 wall ticks over 50 ms",
              "(shard_tick_p99_max=%.1f us shard_tick_max=%.1f us over=%d/%d)" % (
                  shard_p99, shard_max, shard_over, shard_ticks))

    # --- broker stats ---
    broker_line = first_line(broker_text, "MESH BROKER STATS ")
    if broker_line:
        br = kv(broker_line)
        print("[soak] broker: published=%s delivered=%s subscriptions=%s topics=%s "
              "clients=%s cpu_ms=%s rss_kb=%s" % (
                  br.get("published", "?"), br.get("delivered", "?"),
                  br.get("subscriptions", "?"), br.get("topics", "?"),
                  br.get("clients", "?"), br.get("cpu_ms", "?"), br.get("rss_kb", "?")))
    else:
        print("[soak] broker: MESH BROKER STATS not present")

    # --- guest joins ---
    join_p50 = max([num(r, "join_p50_ms", -1.0) for r in client_rows] or [-1.0])
    join_p99 = max([num(r, "join_p99_ms", -1.0) for r in client_rows] or [-1.0])
    join_max = max([num(r, "join_max_ms", -1.0) for r in client_rows] or [-1.0])
    close_p99 = max([num(r, "close_p99_ms", -1.0) for r in client_rows] or [-1.0])
    print("[soak] guests: join_p50_ms_max=%.0f join_p99_ms_max=%.0f join_max_ms_max=%.0f "
          "close_p99_ms_max=%.0f close_timeouts=%d" % (
              join_p50, join_p99, join_max, close_p99,
              sum(int(num(r, "close_timeouts", 0)) for r in client_rows)))

    # --- RSS drift ---
    coord_series = parse_mem(coord_text, "COORDINATOR MEM ")
    shard_series = [parse_mem(t, "SHARD MEM ") for t in shard_texts]
    client_series = [parse_mem(t, "CLIENT MEM ") for t in client_texts]
    shard_group = combine_series(shard_series)
    client_group = combine_series(client_series)
    total_parts = [coord_series]
    if shard_group:
        total_parts.append(shard_group)
    if client_group:
        total_parts.append(client_group)
    total_series = combine_series(total_parts)
    coord_stats = series_stats(coord_series, [coord_series], wall_ms)
    shard_stats = series_stats(shard_group, shard_series, wall_ms)
    client_stats = series_stats(client_group, client_series, wall_ms)
    total_stats = series_stats(total_series, [total_series], wall_ms)
    print("[soak] rss thresholds_mb: coordinator=%.0f shards=%.0f guests=%.0f total=%.0f" % (
        args.max_coordinator_drift_mb, args.max_shard_drift_mb,
        args.max_guest_drift_mb, args.max_rss_drift_mb))
    print_rss("coordinator", coord_stats, False)
    print_rss("shards", shard_stats, True)
    print_rss("guests", client_stats, True)
    print_rss("total", total_stats, False)
    if coord_stats is not None:
        check(coord_stats["drift_mb"] <= args.max_coordinator_drift_mb,
              "coordinator RSS drift is within threshold",
              "(%+.1f MB <= %.0f MB)" % (
                  coord_stats["drift_mb"], args.max_coordinator_drift_mb))
    if shard_stats is not None:
        check(shard_stats["drift_mb"] <= args.max_shard_drift_mb,
              "shard-group RSS drift is within threshold",
              "(%+.1f MB <= %.0f MB)" % (
                  shard_stats["drift_mb"], args.max_shard_drift_mb))
    if client_stats is not None:
        check(client_stats["drift_mb"] <= args.max_guest_drift_mb,
              "guest-group RSS drift is within threshold",
              "(%+.1f MB <= %.0f MB)" % (
                  client_stats["drift_mb"], args.max_guest_drift_mb))
    if total_stats is not None:
        check(total_stats["drift_mb"] <= args.max_rss_drift_mb,
              "total RSS drift is within threshold",
              "(%+.1f MB <= %.0f MB)" % (
                  total_stats["drift_mb"], args.max_rss_drift_mb))
    if coord_stats is None:
        print("[soak] note: no COORDINATOR MEM samples; coordinator drift not checked")
    if shard_stats is None:
        print("[soak] note: no SHARD MEM samples; shard drift not checked")
    if client_stats is None:
        print("[soak] note: no CLIENT MEM samples; guest drift not checked")

    # --- long-soak memory law: <2% drift and flat after the first 5 minutes ---
    long_soak = wall_ms >= 300000.0
    if long_soak:
        for label, stats in (("coordinator", coord_stats), ("shards", shard_stats),
                             ("guests", client_stats), ("total", total_stats)):
            if stats is not None:
                check(stats["pct"] < args.max_rss_drift_pct,
                      "%s RSS drift after 30 s is under %.2f%%" % (
                          label, args.max_rss_drift_pct),
                      "(%+.2f%% < %.2f%%)" % (stats["pct"], args.max_rss_drift_pct))
        print("[soak] post-5-minute RSS growth limit: max(%.1f MB, %.2f%%)" % (
            args.post5_min_drift_mb, args.max_post5_drift_pct))
        for label, series in (("coordinator", coord_series), ("shards", shard_group),
                              ("guests", client_group), ("total", total_series)):
            p5 = post_five_stats(series)
            print_post5(label, p5)
            if p5 is None:
                check(False, "%s has RSS samples through the first 5 minutes" % label,
                      "(wall=%.1f s)" % (wall_ms / 1000.0))
                continue
            limit_kb = max(args.post5_min_drift_mb * 1000.0,
                           p5["first"] * args.max_post5_drift_pct / 100.0)
            check(p5["drift_kb"] <= limit_kb,
                  "%s RSS does not grow after the first 5 minutes" % label,
                  "(%+.1f MB / %+.2f%% <= %.1f MB limit)" % (
                      p5["drift_mb"], p5["pct"], limit_kb / 1000.0))
    else:
        print("[soak] note: short run (wall=%.1f s < 300 s); 2%% and post-5-minute memory gates skipped" % (
            wall_ms / 1000.0))

    # --- engine noise (same two signatures the harness gates) ---
    noise_needles = {
        "invalid_target_peer": "Invalid target peer",
        "unable_to_send_packet": "Unable to send packet",
    }
    noise_counts = {k: 0 for k in noise_needles}
    all_texts = [coord_text, broker_text] + shard_texts + client_texts
    for text in all_texts:
        for key, needle in noise_needles.items():
            noise_counts[key] += text.count(needle)
    noise_total = sum(noise_counts.values())
    print("[soak] engine_noise: invalid_target_peer=%d unable_to_send_packet=%d total=%d" % (
        noise_counts["invalid_target_peer"], noise_counts["unable_to_send_packet"],
        noise_total))
    check(noise_total == 0, "engine logs hold no Invalid target peer / Unable to send packet lines",
          "(total=%d)" % noise_total)

    if fail_labels:
        print("SOAK SUMMARY: FAIL (%d checks failed)" % len(fail_labels))
        return 1
    print("SOAK SUMMARY: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
