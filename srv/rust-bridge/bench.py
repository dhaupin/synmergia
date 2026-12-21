#!/usr/bin/env python3
"""Throughput benchmark for the multi-iso orchestrator (Rust or Julia).

One workload, whichever sidecar answers on --port:

    python3 bench.py                          # boot the Rust release binary on 8091
    python3 bench.py --port 8090 --no-boot    # measure a running server_lite.jl
"""
import argparse
import json
import os
import subprocess
import time
import urllib.request

CRATE = os.path.dirname(os.path.abspath(__file__))


def post(port, path, body):
    req = urllib.request.Request(
        "http://127.0.0.1:%d%s" % (port, path),
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read().decode())


def wait_health(port, deadline=20.0):
    end = time.time() + deadline
    while time.time() < end:
        try:
            with urllib.request.urlopen("http://127.0.0.1:%d/health" % port, timeout=1) as r:
                if json.loads(r.read().decode()).get("status") == "ok":
                    return True
        except Exception:
            time.sleep(0.05)
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8091)
    ap.add_argument("--no-boot", action="store_true", help="measure an already-running sidecar")
    ap.add_argument("--entities", type=int, default=50000)
    ap.add_argument("--batch", type=int, default=1000)
    ap.add_argument("--per-request", type=int, default=100)
    ap.add_argument("--requests", type=int, default=200)
    args = ap.parse_args()

    proc = None
    if not args.no_boot:
        binary = os.path.join(CRATE, "target", "release", "synmergia-rust-bridge")
        if not os.path.isfile(binary):
            print("build first: cargo build --release")
            return 2
        proc = subprocess.Popen(
            [binary, "--port", str(args.port)], stdout=subprocess.PIPE, stderr=subprocess.PIPE
        )
    try:
        if not wait_health(args.port):
            print("FAIL: no healthy sidecar on :%d" % args.port)
            return 1
        n, batch = args.entities, args.batch
        t0 = time.perf_counter()
        for b in range(n // batch):
            ents = [
                {
                    "id": "e%d" % (b * batch + i),
                    "spatial_vertex": i % 12,
                    "faction_id": i % 20,
                    "chunk_key": i % 5000,
                }
                for i in range(batch)
            ]
            post(args.port, "/batch_register", ents)
        t1 = time.perf_counter()
        print("batch_register: %d entities in %.3fs = %d entities/s" % (n, t1 - t0, n / (t1 - t0)))
        total = args.requests * args.per_request
        t0 = time.perf_counter()
        for r in range(args.requests):
            specs = [
                {"kind": "chunk", "key": (r * args.per_request + i) % 5000}
                for i in range(args.per_request)
            ]
            out = post(args.port, "/batch_query", {"queries": specs})
            assert len(out["results"]) == args.per_request
        t1 = time.perf_counter()
        print("batch_query: %d queries in %.3fs = %d queries/s" % (total, t1 - t0, total / (t1 - t0)))
        t0 = time.perf_counter()
        for i in range(200):
            urllib.request.urlopen(
                "http://127.0.0.1:%d/chunk/%d" % (args.port, i % 5000), timeout=5
            ).read()
        t1 = time.perf_counter()
        print("single GET: %.2f ms/req" % ((t1 - t0) / 200 * 1000))
        return 0
    finally:
        if proc is not None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()


if __name__ == "__main__":
    raise SystemExit(main())
