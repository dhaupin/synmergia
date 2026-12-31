"""
test_mycelium_bridge.py -- the pg-bridge wire, answered by mycelium.

The oracle is pg-bridge's own harness: this file starts the SAME handler
(``srv/pg-bridge/server.py`` ``make_handler``) over a ``MyceliumBackend`` and
walks the wire legs the SQLite backend already passes. A leg that passes here
and there means the game cannot tell the engines apart.

Two divergences are deliberate and pinned at the bottom:

- the mycelium SQL arm keys every table, so a keyless ``CREATE TABLE`` is
  refused by name (SQLite invents a rowid; mycelium has no place to put one);
- the ``%``-escaping legs belong to pg-bridge's psycopg translation, which
  mycelium never performs, so they are not run here.

Run:  python3 -m pytest srv/mycelium-bridge -q
"""
from __future__ import annotations

import os
import sys
import tempfile
import unittest

_HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, _HERE)
sys.path.insert(0, os.path.join(_HERE, "..", "pg-bridge"))

from test_pg_bridge import PgBridgeHarness  # noqa: E402

from mycelium_backend import MyceliumBackend, MyceliumBridgeError  # noqa: E402

KV_DDL = (
    "CREATE TABLE IF NOT EXISTS kv ("
    "key VARCHAR(255) PRIMARY KEY, "
    "value TEXT NOT NULL, "
    "updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW())"
)
UPSERT_KV = (
    "INSERT INTO kv (key, value) VALUES ($1, $2) "
    "ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value"
)


class MyceliumHarness(PgBridgeHarness):
    """pg-bridge's harness, with the engine swapped for mycelium."""

    def __init__(self, root=None):
        self.root = root or tempfile.mkdtemp(prefix="myc-bridge-")
        super().__init__(backend=MyceliumBackend(self.root))
        self.backend.connect({})


class TestMyceliumBridge(unittest.TestCase):
    def setUp(self):
        self.h = MyceliumHarness()

    def tearDown(self):
        self.h.stop()

    # --- health ----------------------------------------------------------

    def test_health_names_the_mycelium_backend(self):
        status, body = self.h.get("/health")
        self.assertEqual(status, 200)
        self.assertTrue(body["ok"])
        self.assertEqual(body["backend"], "MyceliumBackend")
        self.assertIn("version", body)

    # --- query / execute -------------------------------------------------

    def test_query_returns_rows(self):
        self.h.post("/execute", {"sql": "CREATE TABLE people (id TEXT PRIMARY KEY, name TEXT)"})
        self.h.post("/execute", {"sql": "INSERT INTO people (id, name) VALUES ($1, $2)", "params": ["a1", "alice"]})
        self.h.post("/execute", {"sql": "INSERT INTO people (id, name) VALUES ($1, $2)", "params": ["a2", "bob"]})
        status, body = self.h.post("/query", {"sql": "SELECT * FROM people ORDER BY name"})
        self.assertEqual(status, 200)
        self.assertEqual([row["name"] for row in body["rows"]], ["alice", "bob"])

    def test_query_no_rows(self):
        self.h.post("/execute", {"sql": "CREATE TABLE e (id TEXT PRIMARY KEY)"})
        _, body = self.h.post("/query", {"sql": "SELECT * FROM e"})
        self.assertEqual(body["rows"], [])

    def test_execute_returns_affected(self):
        self.h.post("/execute", {"sql": "CREATE TABLE p (id TEXT PRIMARY KEY)"})
        _, body = self.h.post("/execute", {"sql": "INSERT INTO p (id) VALUES ($1)", "params": ["x"]})
        self.assertEqual(body["affected"], 1)

    def test_query_with_where(self):
        self.h.post("/execute", {"sql": "CREATE TABLE p (id TEXT PRIMARY KEY, lvl INT)"})
        for i in range(3):
            self.h.post("/execute", {"sql": "INSERT INTO p (id, lvl) VALUES ($1, $2)", "params": ["id%d" % i, i]})
        _, body = self.h.post("/query", {"sql": "SELECT * FROM p WHERE lvl = $1", "params": [2]})
        self.assertEqual(len(body["rows"]), 1)
        self.assertEqual(body["rows"][0]["id"], "id2")

    # --- the consumer's own statements -----------------------------------

    def test_kv_upsert_and_in_select(self):
        self.h.post("/execute", {"sql": KV_DDL})
        self.h.post("/execute", {"sql": UPSERT_KV, "params": ["acct:1", '{"level":3}']})
        self.h.post("/execute", {"sql": UPSERT_KV, "params": ["acct:1", '{"level":4}']})
        _, body = self.h.post("/query", {
            "sql": "SELECT key, value FROM kv WHERE key IN ($1,$2)",
            "params": ["acct:1", "acct:2"],
        })
        self.assertEqual(len(body["rows"]), 1)
        self.assertEqual(body["rows"][0]["value"], '{"level":4}')

    def test_kv_delete_many(self):
        self.h.post("/execute", {"sql": KV_DDL})
        for key in ("a", "b", "c"):
            self.h.post("/execute", {"sql": UPSERT_KV, "params": [key, "1"]})
        _, body = self.h.post("/execute", {
            "sql": "DELETE FROM kv WHERE key IN ($1,$2)", "params": ["a", "b"],
        })
        self.assertEqual(body["affected"], 2)
        _, rows = self.h.post("/query", {"sql": "SELECT key FROM kv"})
        self.assertEqual([row["key"] for row in rows["rows"]], ["c"])

    def test_shard_snapshot_upsert(self):
        self.h.post("/execute", {
            "sql": "CREATE TABLE shard_snapshots (shard_id VARCHAR(64) PRIMARY KEY, "
                   "state_tree TEXT NOT NULL, created_at TIMESTAMPTZ NOT NULL DEFAULT NOW())",
        })
        upsert = (
            "INSERT INTO shard_snapshots (shard_id, state_tree, created_at) "
            "VALUES ($1, $2, NOW()) ON CONFLICT (shard_id) DO UPDATE "
            "SET state_tree = EXCLUDED.state_tree, created_at = NOW()"
        )
        self.h.post("/execute", {"sql": upsert, "params": ["s1", "{}"]})
        self.h.post("/execute", {"sql": upsert, "params": ["s1", '{"a":1}']})
        _, body = self.h.post("/query", {"sql": "SELECT state_tree, created_at FROM shard_snapshots"})
        self.assertEqual(len(body["rows"]), 1)
        self.assertEqual(body["rows"][0]["state_tree"], '{"a":1}')
        self.assertTrue(body["rows"][0]["created_at"])

    # --- transactions ----------------------------------------------------

    def test_tx_rollback_reverts(self):
        self.h.post("/execute", {"sql": "CREATE TABLE t (v TEXT PRIMARY KEY)"})
        self.h.post("/execute", {"sql": "INSERT INTO t (v) VALUES ($1)", "params": ["before"]})
        _, begun = self.h.post("/tx/begin", {})
        self.h.post("/execute", {"sql": "INSERT INTO t (v) VALUES ($1)", "params": ["inner"]})
        _, body = self.h.post("/tx/rollback", {"tx_id": begun["tx_id"]})
        self.assertTrue(body["ok"])
        _, rows = self.h.post("/query", {"sql": "SELECT v FROM t"})
        self.assertEqual([row["v"] for row in rows["rows"]], ["before"])

    def test_tx_commit_persists(self):
        self.h.post("/execute", {"sql": "CREATE TABLE t (v TEXT PRIMARY KEY)"})
        _, begun = self.h.post("/tx/begin", {})
        self.h.post("/execute", {"sql": "INSERT INTO t (v) VALUES ($1)", "params": ["kept"]})
        _, body = self.h.post("/tx/commit", {"tx_id": begun["tx_id"]})
        self.assertTrue(body["ok"])
        _, rows = self.h.post("/query", {"sql": "SELECT v FROM t"})
        self.assertEqual([row["v"] for row in rows["rows"]], ["kept"])

    def test_a_transaction_spans_two_tables(self):
        self.h.post("/execute", {"sql": "CREATE TABLE a (id TEXT PRIMARY KEY)"})
        self.h.post("/execute", {"sql": "CREATE TABLE b (id TEXT PRIMARY KEY)"})
        _, begun = self.h.post("/tx/begin", {})
        self.h.post("/execute", {"sql": "INSERT INTO a (id) VALUES ($1)", "params": ["1"]})
        self.h.post("/execute", {"sql": "INSERT INTO b (id) VALUES ($1)", "params": ["1"]})
        self.h.post("/tx/rollback", {"tx_id": begun["tx_id"]})
        for table in ("a", "b"):
            _, rows = self.h.post("/query", {"sql": "SELECT id FROM %s" % table})
            self.assertEqual(rows["rows"], [], "%s should have rolled back" % table)

    # --- bulk ------------------------------------------------------------

    def test_batch_applies_multiple(self):
        self.h.post("/execute", {"sql": "CREATE TABLE bt (id TEXT PRIMARY KEY)"})
        _, body = self.h.post("/batch", {"statements": [
            {"sql": "INSERT INTO bt (id) VALUES ($1)", "params": ["x"]},
            {"sql": "INSERT INTO bt (id) VALUES ($1)", "params": ["y"]},
        ]})
        self.assertTrue(body["ok"])
        _, rows = self.h.post("/query", {"sql": "SELECT id FROM bt"})
        self.assertEqual(len(rows["rows"]), 2)

    def test_insert_many(self):
        self.h.post("/execute", {"sql": "CREATE TABLE im (id TEXT PRIMARY KEY, val INT)"})
        _, body = self.h.post("/insert_many", {
            "table": "im", "columns": ["id", "val"],
            "rows": [["a", 1], ["b", 2], ["c", 3]],
        })
        self.assertEqual(body["affected"], 3)
        _, rows = self.h.post("/query", {"sql": "SELECT * FROM im ORDER BY id"})
        self.assertEqual(len(rows["rows"]), 3)

    # --- errors ----------------------------------------------------------

    def test_execute_failure_is_a_500_not_a_crash(self):
        import urllib.error

        try:
            self.h.post("/execute", {"sql": "INSERT INTO nonexistent_table VALUES (1)"})
        except urllib.error.HTTPError as error:
            self.assertEqual(error.code, 500)
        else:
            self.fail("an unknown table must surface as a 500")

    def test_a_relation_name_is_an_identifier_not_a_path(self):
        """A table name off the wire becomes a FILE name, so it must be one name.

        ``_engine_for`` opens ``<root>/<table>.myc`` (and a ``.lock`` beside it),
        so a table spelled ``../escape`` is a path, not an identifier. Measured
        with the validator removed: the lock file landed OUTSIDE the root and
        ``tables.json`` gained ``"../escape": "id"`` -- an arbitrary name written
        to disk by whoever can name a table. The wire's SQL parser also refuses
        a non-identifier, but ``insert_many`` calls ``_engine_for`` BEFORE any
        parsing, so this is the door that has to hold on its own.

        The negative control is the last block: a plain identifier still works,
        so the gate refuses the spelling and not the feature.
        """
        import urllib.error

        parent = os.path.dirname(self.h.root)
        stray = [n for n in ("escape.myc", "escape.myc.lock") if os.path.exists(os.path.join(parent, n))]
        self.assertEqual(stray, [], "a previous leg left a store outside the root")

        with self.assertRaises(MyceliumBridgeError) as caught:
            self.h.backend._engine_for("../escape", "id")
        self.assertIn("not an identifier", str(caught.exception))
        self.assertFalse(os.path.exists(os.path.join(parent, "escape.myc.lock")),
                         "a lock file was created outside the root")

        try:
            self.h.post("/insert_many", {"table": "../escape", "columns": ["id"],
                                         "rows": [["a"]]})
        except urllib.error.HTTPError as error:
            self.assertEqual(error.code, 500)
            self.assertIn("identifier", error.read().decode())
        else:
            self.fail("a traversal in a table name must be refused")

        # a column is interpolated too, and the table has to exist for the
        # column gate to be the one that answers.
        self.h.post("/execute", {"sql": "CREATE TABLE legal_name (id TEXT PRIMARY KEY)"})
        try:
            self.h.post("/insert_many", {"table": "legal_name",
                                         "columns": ["id); DROP TABLE legal_name; --"],
                                         "rows": [["a"]]})
        except urllib.error.HTTPError as error:
            self.assertEqual(error.code, 500)
            self.assertIn("identifier", error.read().decode())
        else:
            self.fail("a column name that is not an identifier must be refused")

        # the negative control: a plain identifier still works.
        _, body = self.h.post("/insert_many", {"table": "legal_name", "columns": ["id"],
                                               "rows": [["a"]]})
        self.assertEqual(body["affected"], 1)

    def test_a_keyless_table_is_refused_by_name(self):
        import urllib.error

        try:
            self.h.post("/execute", {"sql": "CREATE TABLE people (id TEXT, name TEXT)"})
        except urllib.error.HTTPError as error:
            body = error.read().decode()
            self.assertEqual(error.code, 500)
            self.assertIn("PRIMARY KEY", body)
        else:
            self.fail("a keyless table must be refused, not given an invented rowid")

    def test_a_composite_key_is_refused_by_name(self):
        import urllib.error

        try:
            self.h.post("/execute", {
                "sql": "CREATE TABLE pair (a TEXT, b TEXT, PRIMARY KEY (a, b))",
            })
        except urllib.error.HTTPError as error:
            self.assertEqual(error.code, 500)
            self.assertIn("composite PRIMARY KEY", error.read().decode())
        else:
            self.fail("a composite key must be refused, not silently narrowed to one column")

    # --- the migration contract ------------------------------------------

    def test_bridge_applies_the_consumer_migration_and_records_the_version(self):
        migration = [
            KV_DDL,
            "CREATE TABLE IF NOT EXISTS schema_migrations ("
            "version VARCHAR(128) PRIMARY KEY, "
            "applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW(), "
            "checksum VARCHAR(64))",
        ]
        for statement in migration:
            self.h.post("/execute", {"sql": statement})
        self.h.post("/execute", {
            "sql": "INSERT INTO schema_migrations (version, checksum) VALUES ($1, $2) "
                   "ON CONFLICT DO NOTHING",
            "params": ["V20260909_001", "abc123"],
        })
        self.h.post("/execute", {
            "sql": "INSERT INTO schema_migrations (version, checksum) VALUES ($1, $2) "
                   "ON CONFLICT DO NOTHING",
            "params": ["V20260909_001", "abc123"],
        })
        _, body = self.h.post("/query", {"sql": "SELECT version, applied_at FROM schema_migrations"})
        self.assertEqual(len(body["rows"]), 1)
        self.assertEqual(body["rows"][0]["version"], "V20260909_001")
        self.assertTrue(body["rows"][0]["applied_at"])


class TestMyceliumBridgeRestart(unittest.TestCase):
    def test_the_data_survives_a_bridge_restart(self):
        root = tempfile.mkdtemp(prefix="myc-bridge-restart-")
        first = MyceliumHarness(root)
        try:
            first.post("/execute", {"sql": KV_DDL})
            first.post("/execute", {"sql": UPSERT_KV, "params": ["acct:9", '{"level":9}']})
        finally:
            first.stop()

        second = MyceliumHarness(root)
        try:
            _, body = second.post("/query", {
                "sql": "SELECT key, value FROM kv WHERE key = $1", "params": ["acct:9"],
            })
            self.assertEqual(body["rows"][0]["value"], '{"level":9}')
        finally:
            second.stop()


if __name__ == "__main__":
    unittest.main(verbosity=2)
