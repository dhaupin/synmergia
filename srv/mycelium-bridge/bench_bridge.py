"""
bench_bridge.py -- the same wire, two engines, synmergia's real statements.

Both sidecars answer the identical HTTP surface (pg-bridge's handler), so this
measures the ENGINE plus the JSON hop, not a protocol difference. The statement
mix is what the game actually sends (``game/adapters/persistence/postgres_store.gd``):

  upsert      INSERT INTO kv (key, value) VALUES ($1,$2)
              ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value
  batch       the same upsert, N statements in one /batch (DictStore.set_many)
  get_many    SELECT key, value FROM kv WHERE key IN (...)  (20 keys)
  delete_many DELETE FROM kv WHERE key IN (...)             (20 keys)
  insert_many /insert_many of 500 rows into one table
  snapshot    INSERT INTO shard_snapshots ... ON CONFLICT (shard_id) DO UPDATE
              with a ~200 KB state tree

pg-bridge's SQLite backend is in-memory (its dev/test shape), so the disk side
is mycelium's; the HTTP hop and the JSON body are common to both.

    MYCELIUM_SRC=/path/to/mycelium python3 srv/mycelium-bridge/bench_bridge.py \\
        --rows 2000 --out labs/data/mycelium_bridge_bench.json
"""
from __future__ import annotations

import argparse
import json
import os
import statistics
import sys
import tempfile
import threading
import time
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

_HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(_HERE))
sys.path.insert(0, str(_HERE.parent / "pg-bridge"))

from server import build_backend as build_pg_backend, make_handler  # noqa: E402

from mycelium_backend import MyceliumBackend  # noqa: E402

# CURRENT_TIMESTAMP rather than NOW(): SQLite refuses the latter, and the DDL is
# not what this bench measures. The consumer's own file says NOW() and mycelium
# accepts it -- test_mycelium_bridge.py pins that leg.
KV_DDL = (
    "CREATE TABLE IF NOT EXISTS kv ("
    "key VARCHAR(255) PRIMARY KEY, value TEXT NOT NULL, "
    "updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP)"
)
SNAP_DDL = (
    "CREATE TABLE IF NOT EXISTS shard_snapshots ("
    "shard_id VARCHAR(64) PRIMARY KEY, state_tree TEXT NOT NULL, "
    "created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP)"
)
UPSERT = (
    "INSERT INTO kv (key, value) VALUES ($1, $2) "
    "ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value"
)
SNAP_UPSERT = (
    "INSERT INTO shard_snapshots (shard_id, state_tree, created_at) "
    "VALUES ($1, $2, CURRENT_TIMESTAMP) ON CONFLICT (shard_id) DO UPDATE "
    "SET state_tree = EXCLUDED.state_tree, created_at = CURRENT_TIMESTAMP"
)


class Sidecar:
    def __init__(self, backend):
        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(backend))
        self.port = self.httpd.server_address[1]
        self.backend = backend
        self._thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self._thread.start()

    def stop(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.backend.close()

    def post(self, path, body):
        data = json.dumps(body).encode()
        request = urllib.request.Request(
            "http://127.0.0.1:%d%s" % (self.port, path),
            data=data,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(request, timeout=120) as response:
            return json.loads(response.read())


def _timed(fn, count):
    started = time.perf_counter()
    fn()
    elapsed = time.perf_counter() - started
    return {
        "rows": count,
        "ms": round(elapsed * 1000, 2),
        "per_s": round(count / elapsed, 1) if elapsed > 0 else None,
    }


def run_suite(sidecar, rows, keys_per_read=20):
    sidecar.post("/execute", {"sql": KV_DDL})
    sidecar.post("/execute", {"sql": SNAP_DDL})
    payload = '{"level":1,"bag":[1,2,3],"name":"hero"}'

    def upsert_loop():
        for i in range(rows):
            sidecar.post("/execute", {"sql": UPSERT, "params": ["acct:%d" % i, payload]})

    results = {"upsert": _timed(upsert_loop, rows)}

    batch_size = 200
    statements = [
        {"sql": UPSERT, "params": ["acct:%d" % (i % rows), payload]}
        for i in range(batch_size)
    ]

    def batch_loop():
        for _ in range(max(1, rows // batch_size)):
            sidecar.post("/batch", {"statements": statements})

    results["batch_200"] = _timed(batch_loop, batch_size * max(1, rows // batch_size))

    def get_loop():
        for start in range(0, rows, keys_per_read):
            keys = ["acct:%d" % i for i in range(start, min(start + keys_per_read, rows))]
            placeholders = ",".join("$%d" % (i + 1) for i in range(len(keys)))
            sidecar.post(
                "/query",
                {"sql": "SELECT key, value FROM kv WHERE key IN (%s)" % placeholders, "params": keys},
            )

    results["get_many_20"] = _timed(get_loop, rows)

    def delete_loop():
        for start in range(0, rows, keys_per_read):
            keys = ["acct:%d" % i for i in range(start, min(start + keys_per_read, rows))]
            placeholders = ",".join("$%d" % (i + 1) for i in range(len(keys)))
            sidecar.post(
                "/execute",
                {"sql": "DELETE FROM kv WHERE key IN (%s)" % placeholders, "params": keys},
            )

    results["delete_many_20"] = _timed(delete_loop, rows)

    many = [["im:%d" % i, i] for i in range(500)]
    sidecar.post("/execute", {"sql": "CREATE TABLE IF NOT EXISTS im (id TEXT PRIMARY KEY, val INT)"})
    results["insert_many_500"] = _timed(
        lambda: sidecar.post(
            "/insert_many", {"table": "im", "columns": ["id", "val"], "rows": many}
        ),
        500,
    )

    state_tree = json.dumps({"entities": {str(i): {"x": i} for i in range(6000)}})
    results["snapshot_200kb"] = _timed(
        lambda: sidecar.post("/execute", {"sql": SNAP_UPSERT, "params": ["shard:0", state_tree]}),
        1,
    )
    results["snapshot_bytes"] = len(state_tree)
    return results


def _median_suite(builder, rows, repeats):
    runs = []
    for _ in range(repeats):
        sidecar = Sidecar(builder())
        try:
            runs.append(run_suite(sidecar, rows))
        finally:
            sidecar.stop()
    merged = {}
    for name in runs[0]:
        if name == "snapshot_bytes":
            merged[name] = runs[0][name]
            continue
        merged[name] = {
            "ms": round(statistics.median(r[name]["ms"] for r in runs), 2),
            "per_s": round(statistics.median(r[name]["per_s"] for r in runs), 1),
        }
    return merged


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--rows", type=int, default=2000)
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--out", default="")
    args = parser.parse_args()

    root = tempfile.mkdtemp(prefix="myc-bench-")

    sqlite = _median_suite(lambda: build_pg_backend("sqlite"), args.rows, args.repeats)
    mycelium = _median_suite(
        lambda: MyceliumBackend(Path(root) / ("run-%f" % time.time())), args.rows, args.repeats
    )

    report = {
        "rows": args.rows,
        "repeats": args.repeats,
        "statement_mix": ["upsert", "batch_200", "get_many_20", "delete_many_20", "insert_many_500", "snapshot_200kb"],
        "pg_bridge_sqlite": sqlite,
        "mycelium_bridge": mycelium,
        "ratio_per_s_mycelium_over_sqlite": {
            name: (
                round(mycelium[name]["per_s"] / sqlite[name]["per_s"], 2)
                if sqlite[name]["per_s"]
                else None
            )
            for name in sqlite
            if name != "snapshot_bytes"
        },
    }
    print(json.dumps(report, indent=2))
    if args.out:
        Path(args.out).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out).write_text(json.dumps(report, indent=2) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
