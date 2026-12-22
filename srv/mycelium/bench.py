#!/usr/bin/env python3
"""Benchmark synmergia's vector workload against the mycelium /srv runtime.

Builds a MYCS3 snapshot with the mycelium Python package, starts the
mycelium Rust sidecar, and measures snapshot_stats, search, search_batch, and
an in-process numpy baseline over the SAME decoded vectors. The batch call
decodes the snapshot once, so its per-query cost is the sidecar's floor.

    python3 srv/mycelium/bench.py --vectors 20000 --dim 64 --queries 200
"""

import argparse
import os
import socket
import statistics
import subprocess
import tempfile
import time
import urllib.request

from client import MyceliumClient

DEFAULT_BIN = os.path.join(
    os.path.dirname(os.path.abspath(__file__)),
    "..",
    "..",
    "..",
    "mycelium",
    "srv",
    "rust",
    "target",
    "release",
    "mycelium-rust-srv",
)


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def wait_health(port, deadline=20.0):
    end = time.time() + deadline
    while time.time() < end:
        try:
            with urllib.request.urlopen(
                "http://127.0.0.1:%d/health" % port, timeout=1
            ) as response:
                if response.status == 200:
                    return True
        except Exception:
            time.sleep(0.05)
    return False


def build(root, vectors, dim, seed):
    import numpy as np
    from mycelium import MyceliumDB, open_collection

    rng = np.random.default_rng(seed)
    matrix = rng.standard_normal((vectors, dim)).astype("float32")
    store = MyceliumDB(os.path.join(root, "store.myc"), dim=dim)
    for index, vector in enumerate(matrix):
        store.put("v%d" % index, vector, {"i": index})
    store.flush()
    store.export_portable(os.path.join(root, "corpus.mycs3"), release_lane=True)
    store.close()
    reader = open_collection(os.path.join(root, "corpus.mycs3"))
    decoded = np.stack([reader.get("v%d" % index)[0] for index in range(vectors)])
    return matrix, decoded, reader


def samples(call, repeat):
    out = []
    for _ in range(repeat):
        start = time.perf_counter()
        call()
        out.append((time.perf_counter() - start) * 1000.0)
    out.sort()
    return out


def report(label, ms):
    p50 = statistics.median(ms)
    p95 = ms[min(len(ms) - 1, int(len(ms) * 0.95))]
    print(
        "%-30s p50=%8.2f ms  p95=%8.2f ms  %10.0f queries/s"
        % (label, p50, p95, 1000.0 / p50)
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--vectors", type=int, default=20000)
    ap.add_argument("--dim", type=int, default=64)
    ap.add_argument("--queries", type=int, default=200)
    ap.add_argument("--k", type=int, default=10)
    ap.add_argument("--batch", type=int, default=50)
    ap.add_argument(
        "--srv-bin", default=os.environ.get("MYCELIUM_SRV_BIN", DEFAULT_BIN)
    )
    ap.add_argument("--port", type=int, default=0)
    args = ap.parse_args()

    import numpy as np

    root = tempfile.mkdtemp(prefix="syn-mycelium-bench-")
    print("building %d x %d snapshot ..." % (args.vectors, args.dim))
    matrix, decoded, reader = build(root, args.vectors, args.dim, seed=7)
    del matrix
    queries = (
        np.random.default_rng(99)
        .standard_normal((args.queries, args.dim))
        .astype("float32")
    )

    if not os.path.isfile(args.srv_bin):
        print("sidecar binary not found: %s" % args.srv_bin)
        print("build it with: cd ../mycelium/srv/rust && cargo build --release")
        return 2
    port = args.port or free_port()
    env = dict(os.environ, MYCELIUM_SRV_DATA=root, MYCELIUM_SRV_PORT=str(port))
    proc = subprocess.Popen(
        [args.srv_bin], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE
    )
    if not wait_health(port):
        print("FAIL: sidecar did not become healthy")
        proc.terminate()
        return 1
    client = MyceliumClient("http://127.0.0.1:%d" % port)
    try:
        stats = client.snapshot_stats("corpus.mycs3")
        print(
            "snapshot: count=%s dim=%s codec=%s"
            % (stats["count"], stats["dim"], stats["codec"])
        )
        rust = client.search("corpus.mycs3", queries[0].tolist(), args.k)
        python = [int(match.key[1:]) for match in reader.search(queries[0], k=args.k)]
        print("parity (query 0):", "ok" if rust["indices"] == python else "MISMATCH")

        ms = samples(
            lambda: client.search("corpus.mycs3", queries[0].tolist(), args.k),
            max(20, args.queries // 4),
        )
        report("search (single, same query)", ms)

        start = time.perf_counter()
        for query in queries:
            client.search("corpus.mycs3", query.tolist(), args.k)
        elapsed = time.perf_counter() - start
        print(
            "%-30s %d queries in %.3fs = %.0f queries/s"
            % ("search loop", len(queries), elapsed, len(queries) / elapsed)
        )

        batches = [queries[i : i + args.batch] for i in range(0, len(queries), args.batch)]
        start = time.perf_counter()
        for batch in batches:
            answer = client.search_batch("corpus.mycs3", batch.tolist(), args.k)
            assert len(answer["results"]) == len(batch)
        elapsed = time.perf_counter() - start
        print(
            "%-30s %d queries in %.3fs = %.0f queries/s"
            % ("search_batch (%d/req)" % args.batch, len(queries), elapsed, len(queries) / elapsed)
        )

        def baseline(query):
            distances = ((decoded - query) ** 2).sum(axis=1)
            return np.argsort(distances, kind="stable")[: args.k]

        ms = samples(lambda: baseline(queries[0]), max(20, args.queries // 4))
        report("numpy (same decoded rows)", ms)
        start = time.perf_counter()
        for query in queries:
            baseline(query)
        elapsed = time.perf_counter() - start
        print(
            "%-30s %d queries in %.3fs = %.0f queries/s"
            % ("numpy loop", len(queries), elapsed, len(queries) / elapsed)
        )
        return 0
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()


if __name__ == "__main__":
    raise SystemExit(main())
