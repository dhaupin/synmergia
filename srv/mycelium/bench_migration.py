#!/usr/bin/env python3
"""Migration benchmark: synmergia's persistence + cache workloads on mycelium arms.

Three workloads, each against the engine synmergia would migrate to:

  KV   store/fetch/exists/delete/scan/count over cache keys
  SQL  accounts insert/select/update/delete/count over a table
  VEC  exact top-k over a vector snapshot

Backends: python dict + sqlite3 (synmergia's memory/sqlite baselines),
MyceliumDB (mycelium's KV/vector arm), mycelium_ext Engine (mycelium's SQL
arm), numpy (vector baseline).

    python3 srv/mycelium/bench_migration.py
    python3 srv/mycelium/bench_migration.py --json > report.json

The GAPS section is the point: every line is a synmergia contract the arm
does not yet meet.
"""

import argparse
import json
import os
import sqlite3
import statistics
import tempfile
import time

import numpy as np


def rate(count, fn):
    start = time.perf_counter()
    fn()
    elapsed = time.perf_counter() - start
    return round(count / elapsed, 1)


def p50(count, fn):
    samples = []
    for _ in range(count):
        start = time.perf_counter()
        fn()
        samples.append((time.perf_counter() - start) * 1000.0)
    samples.sort()
    return {
        "p50_ms": round(statistics.median(samples), 3),
        "p95_ms": round(samples[min(len(samples) - 1, int(len(samples) * 0.95))], 3),
    }


class DictKV:
    name = "dict"

    def __init__(self, _root):
        self.data = {}

    def put(self, key, payload):
        self.data[key] = payload

    def get(self, key):
        return self.data.get(key)

    def exists(self, key):
        return key in self.data

    def delete(self, key):
        self.data.pop(key, None)

    def put_many(self, items):
        self.data.update(items)

    def delete_many(self, keys):
        for key in keys:
            self.data.pop(key, None)

    def count(self, prefix=""):
        return sum(1 for key in self.data if key.startswith(prefix))

    def scan(self, prefix, limit):
        return [key for key in self.data if key.startswith(prefix)][:limit]

    def close(self):
        pass


class SqliteKV:
    name = "sqlite3"

    def __init__(self, root):
        self.conn = sqlite3.connect(os.path.join(root, "kv.sqlite"))
        self.conn.execute("CREATE TABLE kv(key TEXT PRIMARY KEY, payload TEXT)")

    def put(self, key, payload):
        self.conn.execute(
            "INSERT OR REPLACE INTO kv(key, payload) VALUES (?, ?)",
            (key, json.dumps(payload)),
        )

    def get(self, key):
        row = self.conn.execute("SELECT payload FROM kv WHERE key = ?", (key,)).fetchone()
        return None if row is None else json.loads(row[0])

    def exists(self, key):
        return (
            self.conn.execute("SELECT 1 FROM kv WHERE key = ?", (key,)).fetchone()
            is not None
        )

    def delete(self, key):
        self.conn.execute("DELETE FROM kv WHERE key = ?", (key,))

    def put_many(self, items):
        self.conn.executemany(
            "INSERT OR REPLACE INTO kv(key, payload) VALUES (?, ?)",
            [(key, json.dumps(payload)) for key, payload in items],
        )

    def delete_many(self, keys):
        self.conn.executemany(
            "DELETE FROM kv WHERE key = ?", [(key,) for key in keys]
        )

    def count(self, prefix=""):
        return self.conn.execute(
            "SELECT COUNT(*) FROM kv WHERE key LIKE ?", (prefix + "%",)
        ).fetchone()[0]

    def scan(self, prefix, limit):
        return [
            row[0]
            for row in self.conn.execute(
                "SELECT key FROM kv WHERE key LIKE ? LIMIT ?", (prefix + "%", limit)
            )
        ]

    def close(self):
        self.conn.commit()
        self.conn.close()


class MyceliumKV:
    name = "mycelium-db"

    def __init__(self, root, dim=8):
        from mycelium import MyceliumDB

        self.db = MyceliumDB.open(
            os.path.join(root, "kv.npz"),
            dim=dim,
            compact=False,
            auto_flush=False,
            log=False,
            fsync=False,
        )
        self.zero = [0.0] * dim

    def put(self, key, payload):
        self.db.put(key, self.zero, payload)

    def get(self, key):
        got = self.db.get(key)
        return None if got is None else got[1]

    def exists(self, key):
        return self.db.get(key) is not None

    def delete(self, key):
        self.db.delete(key)

    def put_many(self, items):
        self.db.put_many(
            [key for key, _ in items], None, [payload for _, payload in items]
        )

    def delete_many(self, keys):
        self.db.delete_many(list(keys))

    def count(self, prefix=""):
        return self.db.count(prefix=prefix or None)

    def scan(self, prefix, limit):
        page = self.db.scan(prefix=prefix or None, limit=limit)
        return [item.key for item in page.items]

    def close(self):
        self.db.flush()
        self.db.close()


def run_kv(backend, root, keys, gets, deletes, scans, rng):
    backend = backend(root)
    payload = {"level": 3, "faction": "human", "name": "hero", "gold": 120}
    result = {
        "put": rate(keys, lambda: [backend.put("acct:%06d" % i, payload) for i in range(keys)]),
    }
    picks = [int(rng.integers(0, keys)) for _ in range(gets)]
    result["get"] = rate(gets, lambda: [backend.get("acct:%06d" % i) for i in picks])
    result["exists"] = rate(
        gets, lambda: [backend.exists("acct:%06d" % i) for i in picks]
    )
    result["scan"] = rate(
        scans, lambda: [backend.scan("acct:", 100) for _ in range(scans)]
    )
    result["count"] = p50(20, lambda: backend.count("acct:"))
    result["delete"] = rate(
        deletes, lambda: [backend.delete("acct:%06d" % i) for i in range(deletes)]
    )
    batch = [("acct:%06d" % i, payload) for i in range(keys)]
    result["put_batch"] = rate(keys, lambda: backend.put_many(batch))
    tail = ["acct:%06d" % i for i in range(keys - deletes, keys)]
    result["delete_batch"] = rate(deletes, lambda: backend.delete_many(tail))
    backend.close()
    return result


def run_sql_sqlite(root, accounts, selects, updates, deletes):
    conn = sqlite3.connect(os.path.join(root, "sql.sqlite"))
    conn.execute(
        "CREATE TABLE accounts(id TEXT PRIMARY KEY, level INTEGER, faction TEXT)"
    )
    rows = [("acct:%06d" % i, (i % 60) + 1, "human" if i % 2 else "beast") for i in range(accounts)]
    start = time.perf_counter()
    conn.executemany("INSERT INTO accounts VALUES (?, ?, ?)", rows)
    conn.commit()
    result = {"insert": round(accounts / (time.perf_counter() - start), 1)}
    picks = [int(i) for i in np.random.default_rng(3).integers(0, accounts, selects)]
    result["select"] = rate(
        selects,
        lambda: [
            conn.execute("SELECT id, level FROM accounts WHERE id = ?", ("acct:%06d" % i,)).fetchone()
            for i in picks
        ],
    )
    result["range"] = rate(
        max(1, selects // 10),
        lambda: [
            conn.execute("SELECT id FROM accounts WHERE level > ?", (50,)).fetchall()
            for _ in range(max(1, selects // 10))
        ],
    )
    result["update"] = rate(
        updates,
        lambda: [
            conn.execute(
                "UPDATE accounts SET level = ? WHERE id = ?", (7, "acct:%06d" % i)
            )
            for i in picks[:updates]
        ],
    )
    result["bulk_update"] = rate(
        20,
        lambda: [
            conn.execute("UPDATE accounts SET level = 41 WHERE level < ?", (50,))
            for _ in range(20)
        ],
    )
    result["delete"] = rate(
        deletes,
        lambda: [
            conn.execute("DELETE FROM accounts WHERE id = ?", ("acct:%06d" % i,))
            for i in picks[:deletes]
        ],
    )
    result["count"] = p50(
        20, lambda: conn.execute("SELECT COUNT(*) FROM accounts").fetchone()
    )
    conn.commit()
    conn.close()
    return result


def run_sql_mycelium(root, accounts, selects, updates, deletes):
    from mycelium import MyceliumDB
    from mycelium_ext.adapters.sql.catalog import Catalog
    from mycelium_ext.adapters.sql.executor import Engine

    db = MyceliumDB.open(
        os.path.join(root, "sql.npz"),
        dim=8,
        compact=False,
        auto_flush=False,
        log=False,
        fsync=False,
    )
    zero = [0.0] * 8
    start = time.perf_counter()
    for i in range(accounts):
        db.put(
            "acct:%06d" % i,
            zero,
            {"level": (i % 60) + 1, "faction": "human" if i % 2 else "beast"},
        )
    db.flush()
    db.build_payload_index()
    result = {"insert": round(accounts / (time.perf_counter() - start), 1)}
    catalog = Catalog.from_store(db, table="accounts", key="id", vector="vector")
    engine = Engine(db, catalog, dialect="sqlite")
    picks = [int(i) for i in np.random.default_rng(3).integers(0, accounts, selects)]
    result["select"] = rate(
        selects,
        lambda: [
            engine.execute(
                "SELECT id, level FROM accounts WHERE id = ?", ["acct:%06d" % i]
            )
            for i in picks
        ],
    )
    result["range"] = rate(
        max(1, selects // 10),
        lambda: [
            engine.execute("SELECT id FROM accounts WHERE level > ?", [50])
            for _ in range(max(1, selects // 10))
        ],
    )
    result["update"] = rate(
        updates,
        lambda: [
            engine.execute(
                "UPDATE accounts SET level = ? WHERE id = ?", [7, "acct:%06d" % i]
            )
            for i in picks[:updates]
        ],
    )
    result["bulk_update"] = rate(
        20,
        lambda: [
            engine.execute("UPDATE accounts SET level = 41 WHERE level < ?", [50])
            for _ in range(20)
        ],
    )
    result["delete"] = rate(
        deletes,
        lambda: [
            engine.execute("DELETE FROM accounts WHERE id = ?", ["acct:%06d" % i])
            for i in picks[:deletes]
        ],
    )
    result["count"] = p50(20, lambda: engine.execute("SELECT COUNT(*) FROM accounts"))
    db.close()
    return result


def run_vec(root, rows, dim, queries, k):
    from mycelium import MyceliumDB

    rng = np.random.default_rng(7)
    matrix = rng.standard_normal((rows, dim)).astype("float32")
    db = MyceliumDB.open(
        os.path.join(root, "vec.npz"),
        dim=dim,
        compact=False,
        auto_flush=False,
        log=False,
        fsync=False,
    )
    for index, vector in enumerate(matrix):
        db.put("v%06d" % index, vector, {"i": index})
    db.flush()
    probes = rng.standard_normal((queries, dim)).astype("float32")
    numpy_result = rate(
        queries,
        lambda: [
            np.argsort(((matrix - probe) ** 2).sum(axis=1), kind="stable")[:k]
            for probe in probes
        ],
    )
    mycelium_result = rate(
        queries, lambda: [db.search(probe, k) for probe in probes]
    )
    from mycelium import IvfIndex

    index = IvfIndex.from_db(db, nlist=32, nprobe=8)
    ann_result = rate(
        queries, lambda: [index.search_keys(probe, k) for probe in probes]
    )
    exact = [{hit.key for hit in db.search(probe, k)} for probe in probes]
    approximate = [
        {key for key, _ in index.search_keys(probe, k)} for probe in probes
    ]
    recall = sum(
        len(left & right) / k for left, right in zip(exact, approximate)
    ) / len(probes)
    db.close()
    return {
        "numpy": numpy_result,
        "mycelium-db": mycelium_result,
        "ann-nprobe-8": ann_result,
        "ann-recall-at-%d" % k: round(recall, 3),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--keys", type=int, default=20000)
    ap.add_argument("--gets", type=int, default=50000)
    ap.add_argument("--deletes", type=int, default=2000)
    ap.add_argument("--scans", type=int, default=1000)
    ap.add_argument("--accounts", type=int, default=5000)
    ap.add_argument("--selects", type=int, default=5000)
    ap.add_argument("--updates", type=int, default=1000)
    ap.add_argument("--sql-deletes", type=int, default=500)
    ap.add_argument("--vec-rows", type=int, default=5000)
    ap.add_argument("--vec-dim", type=int, default=32)
    ap.add_argument("--queries", type=int, default=200)
    ap.add_argument("--k", type=int, default=10)
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    root = tempfile.mkdtemp(prefix="syn-migration-")
    rng = np.random.default_rng(11)
    report = {"kv": {}, "sql": {}, "vec": {}}

    for backend in (DictKV, SqliteKV, MyceliumKV):
        report["kv"][backend.name] = run_kv(
            backend, root, args.keys, args.gets, args.deletes, args.scans, rng
        )

    report["sql"]["sqlite3"] = run_sql_sqlite(
        root, args.accounts, args.selects, args.updates, args.sql_deletes
    )
    report["sql"]["mycelium-sql"] = run_sql_mycelium(
        root, args.accounts, args.selects, args.updates, args.sql_deletes
    )

    report["vec"] = run_vec(
        root, args.vec_rows, args.vec_dim, args.queries, args.k
    )

    report["gaps"] = [
        "KV: per-key delete is far slower than delete_many; eviction must use the batch door.",
        "KV: TTL/incr/set_nx live in mycelium.cache.MyceliumCache (Python arm, not the Rust door).",
        "SQL: a range pushdown needs a single-kind field; a mixed column keeps the full scan.",
        "SQL: the catalog (table/key/vector) is derived from the store; DDL is a new store.",
        "SQL: the dialect must be declared; the default engine rejects '?' placeholders.",
        "VEC: exact search only (no ANN); the Rust sidecar cache is per-process.",
        "PERSIST: transactions exist (begin/commit/rollback), but insert_many/execute_batch need a mapping.",
    ]

    if args.json:
        print(json.dumps(report, indent=1))
        return

    print("=== KV (%d keys, %d gets) ===" % (args.keys, args.gets))
    for name, row in report["kv"].items():
        print(
            "%-12s put=%-8s put_batch=%-9s get=%-8s exists=%-8s scan=%-8s "
            "count=%s delete=%s delete_batch=%s"
            % (
                name,
                row["put"],
                row["put_batch"],
                row["get"],
                row["exists"],
                row["scan"],
                row["count"]["p50_ms"],
                row["delete"],
                row["delete_batch"],
            )
        )
    print("\n=== SQL (%d accounts) ===" % args.accounts)
    for name, row in report["sql"].items():
        print(
            "%-12s insert=%-8s select=%-8s range=%-8s update=%-8s "
            "bulk_update=%-9s delete=%-8s count=%s"
            % (
                name,
                row["insert"],
                row["select"],
                row["range"],
                row["update"],
                row["bulk_update"],
                row["delete"],
                row["count"]["p50_ms"],
            )
        )
    print("\n=== VEC (%d x %d, %d queries) queries/s ===" % (
        args.vec_rows, args.vec_dim, args.queries
    ))
    for name, value in report["vec"].items():
        print("%-12s %s" % (name, value))
    print("\n=== GAPS ===")
    for gap in report["gaps"]:
        print("-", gap)


if __name__ == "__main__":
    main()
