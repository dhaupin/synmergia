#!/usr/bin/env python3
"""seam_verdict.py -- the gate for scripts/shard_seam_harness.sh.

Reads the two shard receipts and the coordinator's log line and decides one
leg of the two-process seam read receipt (T0G33P-SYN-8ZKNJ).

LEG on  -- the read happened: the seat holds rows that exist only in the
           owner's tree, the owner served them, the coordinator carried them,
           and nothing was refused.
LEG off -- COORD_ROUTE_READ_MAX_US=0: the seat holds ZERO foreign rows, the
           refusal is by name (read_budget_spent), and it is COUNTED on both
           sides. This leg is the fails-first door: a run that still shows
           foreign rows here proves the read was never really gated.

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
    ap.add_argument("--leg", required=True, choices=["on", "off"])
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

    print(f"[seam] leg={a.leg} seat_foreign={seat_foreign} owner_rows_served={owner_served} "
          f"coord_band_rows={coord_rows} coord_band_forwarded={coord_forwarded} "
          f"coord_band_refused={coord_refused} seat_requests={seat_requests} "
          f"seat_refusals={seat_refusals} last_refusal={last_refusal or '-'}")

    fails: list[str] = []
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
