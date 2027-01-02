#!/usr/bin/env python3
"""seam_verdict.py -- the gate for scripts/shard_seam_harness.sh.

Reads the two shard receipts and the coordinator's log line and decides one
leg of the two-process seam read receipt (T0G33P-SYN-8ZKNJ).

LEG on      -- the read happened: every crossing client holds rows that exist
               only in the owner's tree, the owner served them with ONE band for
               the UNION, the coordinator carried them, nothing was refused, and
               the seat asked for ALL its clients in ONE message per tick (the
               box list, T0G3AM-SYN-C347A).
LEG off     -- COORD_ROUTE_READ_MAX_US=0: the seat holds ZERO foreign rows, the
               refusal is by name (read_budget_spent), and it is COUNTED on both
               sides. This leg is the fails-first door: a run that still shows
               foreign rows here proves the read was never really gated.
LEG control -- the OLD protocol (`--per-client`): one request per client. It
               must show the DEFECT this hop removes -- many messages, and
               clients whose band is EMPTY because they shared the owner's one
               baseline root -- so the batch's win is measured, not asserted.

Exit 0 = leg passes, 1 = leg fails.
"""
from __future__ import annotations

import argparse
import json
import re
import sys

READ_BUDGET = "read_budget_spent"


def load(path: str) -> dict:
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def coord_fields(path: str) -> dict:
    """The coordinator's RESULT line, as key=value pairs."""
    out: dict = {}
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith("COORDINATOR RESULT"):
                for token in line.split()[2:]:
                    if "=" in token:
                        k, v = token.split("=", 1)
                        out[k] = v
    return out


def as_int(d: dict, key: str) -> int:
    try:
        return int(d.get(key, 0))
    except (TypeError, ValueError):
        return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--leg", required=True, choices=["on", "off", "control"])
    ap.add_argument("--seat", required=True)
    ap.add_argument("--owner", required=True)
    ap.add_argument("--coord", required=True)
    a = ap.parse_args()

    seat = load(a.seat)
    owner = load(a.owner)
    coord = coord_fields(a.coord)
    reader = seat.get("reader", {})
    served = owner.get("owner", {})

    seat_foreign = as_int(seat, "best_foreign")
    owner_served = as_int(served, "rows_served")
    coord_rows = as_int(coord, "band_rows")
    coord_refused = as_int(coord, "band_refused")
    coord_forwarded = as_int(coord, "band_forwarded")
    seat_refusals = as_int(reader, "refusals")
    last_refusal = str(reader.get("last_refusal", ""))
    seat_requests = as_int(reader, "requests")

    crossing = as_int(seat, "crossing")
    with_band = as_int(seat, "clients_with_band")
    boxes_carried = as_int(seat, "boxes_carried")
    boxes_per_request = (float(boxes_carried) / float(seat_requests)) if seat_requests > 0 else 0.0
    budget_us = as_int(coord, "band_budget_us")
    stage_us = max(1, as_int(coord, "band_us_max"))
    messages_at_cap = budget_us // stage_us if budget_us > 0 else 0
    clients_at_cap = int(messages_at_cap * boxes_per_request)

    ticks = as_int(seat, "ticks")
    print(f"[seam] leg={a.leg} clients={as_int(seat, 'clients')} crossing={crossing} ticks={ticks} "
          f"clients_with_band={with_band} boxes_carried={boxes_carried} "
          f"seat_foreign={seat_foreign} owner_rows_served={owner_served} "
          f"coord_band_rows={coord_rows} coord_band_forwarded={coord_forwarded} "
          f"coord_band_refused={coord_refused} seat_requests={seat_requests} "
          f"seat_refusals={seat_refusals} last_refusal={last_refusal or '-'}")
    if budget_us > 0:
        print(f"[seam] cost leg={a.leg} band_us_max={stage_us} band_budget_us={budget_us} "
              f"boxes_per_request={boxes_per_request:.1f} messages_at_cap={messages_at_cap} "
              f"clients_at_cap={clients_at_cap}")

    fails: list[str] = []
    if a.leg == "control":
        if crossing <= 0:
            fails.append("the control run had no crossing client")
        if seat_requests < crossing:
            fails.append(f"the control asked {seat_requests} time(s) for {crossing} client(s) "
                         f"-- it is meant to be one request PER CLIENT")
        if with_band >= crossing:
            fails.append(f"the control served every client ({with_band}/{crossing}) -- the "
                         f"defect it exists to show did not appear")
        for f in fails:
            print(f"SEAM HARNESS FAIL leg={a.leg} {f}", file=sys.stderr)
        if fails:
            return 1
        print(f"SEAM CONTROL OK leg=control {seat_requests} messages for {crossing} clients over "
              f"{ticks} tick(s), {with_band} client(s) with a band -- the per-client protocol "
              f"loses the rest")
        return 0
    if a.leg == "on":
        if seat_requests <= 0:
            fails.append("the seat never asked for a band")
        if seat_foreign <= 0:
            fails.append("the seat holds NO foreign rows (the read did not land)")
        if owner_served <= 0:
            fails.append("the owner served no rows")
        if coord_rows <= 0:
            fails.append("the coordinator carried no rows")
        if seat_refusals > 0:
            fails.append(f"a refusal on the read-on leg ({last_refusal})")
        if boxes_carried < crossing:
            fails.append(f"the box list carried {boxes_carried} box(es) for {crossing} "
                         f"client(s) -- every crossing client rides the SAME message")
        if with_band < crossing:
            fails.append(f"{crossing - with_band} of {crossing} crossing client(s) hold NO "
                         f"band (the batch is meant to serve them all in one message)")
        # ONE message per pair per tick is the law: requests follow ROUND TRIPS,
        # never the number of clients. A per-client protocol asks once per client
        # per round trip, which this bound refuses.
        if ticks > 0 and seat_requests > ticks + 2:
            fails.append(f"the seat asked {seat_requests} times in {ticks} tick(s) -- more than "
                         f"one request per tick, so the clients did NOT ride one message")
    else:
        if seat_requests <= 0:
            fails.append("the seat never asked for a band (nothing to refuse)")
        if seat_foreign != 0:
            fails.append(f"the seat still holds {seat_foreign} foreign row(s) at a ZERO read budget")
        if seat_refusals <= 0:
            fails.append("the seat counted no refusal")
        if last_refusal != READ_BUDGET:
            fails.append(f"the seat's refusal is '{last_refusal}', expected '{READ_BUDGET}'")
        if coord_refused <= 0:
            fails.append("the coordinator counted no refusal")
        if coord_rows != 0:
            fails.append(f"the coordinator carried {coord_rows} row(s) at a ZERO read budget")

    if fails:
        for f in fails:
            print(f"SEAM HARNESS FAIL leg={a.leg} {f}", file=sys.stderr)
        return 1
    print(f"SEAM HARNESS PASS leg={a.leg}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
