"""
mycelium_backend.py -- the pg-bridge wire, answered by mycelium.

pg-bridge defines ONE HTTP surface for durable state (``/query``, ``/execute``,
``/tx/*``, ``/insert_many``, ``/batch``, ``/health``) and two engines behind it
(SQLite for dev, Postgres for prod). This module adds the third engine:
mycelium's SQL arm. The wire is not redefined here -- ``main.py`` hands this
object to pg-bridge's own ``make_handler``, so both sidecars answer the same
protocol from the same code, and ``game/adapters/persistence/postgres_store.gd``
does not change at all.

One store per table. mycelium's SQL arm maps a table onto a store whose primary
key is the table's key column, so a table without a PRIMARY KEY has nowhere to
put its identity; the bridge refuses such a table by name instead of inventing
a rowid the consumer never asked for. synmergia's schema declares a key on every
table (``kv.key``, ``shard_snapshots.shard_id``, ``schema_migrations.version``).

A transaction is connection-scoped on the pg wire (``/tx/begin`` then plain
``/execute``), so the bridge begins on every store it holds and commits each one.
A commit is therefore per store: a crash between two stores' commits can leave
one ahead, the same window a multi-database Postgres cluster has without 2PC.
"""
from __future__ import annotations

import functools
import json
import os
import re
import sys
from pathlib import Path
from typing import Any, Sequence

_IDENTIFIER = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")


def _relation_name(name: Any) -> str:
    """The one gate a relation name passes before it can become a FILE name.

    ``_engine_for`` turns a table into ``<root>/<table>.myc``, so a name that
    arrives off the wire is a path as well as a SQL identifier: a table spelled
    ``../../tmp/pwn`` would open (and create) a store outside MYCELIUM_DATA.
    Every legal relation on this wire is a plain identifier, so anything else is
    refused by name rather than sanitised -- a rewrite would let a caller believe
    it addressed a table it did not.
    """
    if not isinstance(name, str) or not _IDENTIFIER.match(name):
        raise MyceliumBridgeError("relation name is not an identifier: %r" % (name,))
    return name


_MYCELIUM_SRC = os.environ.get("MYCELIUM_SRC", "").strip()
if _MYCELIUM_SRC and _MYCELIUM_SRC not in sys.path:
    sys.path.insert(0, _MYCELIUM_SRC)

from mycelium import MyceliumDB  # noqa: E402
from mycelium_ext.adapters.sql.catalog import Catalog  # noqa: E402
from mycelium_ext.adapters.sql.executor import Engine  # noqa: E402
from mycelium_ext.adapters.sql.parser import (  # noqa: E402
    CreateTableStatement,
    parse,
)


class MyceliumBridgeError(Exception):
    """A refusal the HTTP layer turns into a 500 with ``ok: false``."""


class MyceliumBackend:
    """Backend with the same surface as pg-bridge's SQLite/Postgres backends."""

    def __init__(
        self,
        root: str | Path,
        dim: int = 4,
        fsync: bool = False,
        flush_on_commit: bool = False,
    ) -> None:
        self.root = Path(root)
        self.root.mkdir(parents=True, exist_ok=True)
        self.dim = dim
        self.fsync = fsync
        # A commit already appended to the WAL; a snapshot per commit is a
        # full-store write and cost the batch path 1.4x for no gain.
        self.flush_on_commit = flush_on_commit
        self._meta_path = self.root / "tables.json"
        self._keys: dict[str, str] = self._load_meta()
        self._dbs: dict[str, MyceliumDB] = {}
        self._engines: dict[str, Engine] = {}
        self._tx_active = False
        self._next_tx = 0

    # --- lifecycle -------------------------------------------------------

    def connect(self, config: dict | None = None) -> int:
        config = config or {}
        self.dim = int(config.get("dim", self.dim))
        self.fsync = bool(config.get("fsync", self.fsync))
        self.root.mkdir(parents=True, exist_ok=True)
        return 0

    def close(self) -> None:
        for db in self._dbs.values():
            try:
                db.flush()
            except Exception:  # noqa: BLE001 -- close must not raise
                pass
            try:
                db.close()
            except Exception:  # noqa: BLE001
                pass
        self._dbs.clear()
        self._engines.clear()
        self._tx_active = False

    def healthy(self) -> bool:
        try:
            self.root.mkdir(parents=True, exist_ok=True)
            probe = self.root / ".health"
            probe.write_text("ok")
            probe.unlink()
        except OSError:
            return False
        for engine in self._engines.values():
            try:
                engine.execute("SELECT 1")
            except Exception:  # noqa: BLE001
                return False
        return True

    # --- query / execute -------------------------------------------------

    def query(self, sql: str, params: Sequence[Any] | None = None) -> list[dict]:
        result = self._run(sql, params)
        names = [column.name for column in result.columns]
        return [dict(zip(names, row)) for row in result.rows]

    def execute(self, sql: str, params: Sequence[Any] | None = None) -> int:
        return _affected(self._run(sql, params).tag)

    def insert_many(self, table: str, rows: list, columns: list[str]) -> int:
        if not rows or not columns:
            return 0
        engine = self._engine_for(table)
        columns = [_relation_name(column) for column in columns]
        width = len(columns)
        groups = []
        params: list[Any] = []
        for row in rows:
            values = list(row)[:width]
            if len(values) != width:
                raise MyceliumBridgeError(
                    "insert_many row has %d values for %d columns"
                    % (len(values), width)
                )
            start = len(params)
            groups.append(
                "(" + ",".join("$%d" % (start + i + 1) for i in range(width)) + ")"
            )
            params.extend(values)
        sql = "INSERT INTO %s (%s) VALUES %s" % (
            table,
            ",".join(columns),
            ",".join(groups),
        )
        return _affected(engine.execute(sql, params).tag)

    def execute_batch(self, statements: list) -> bool:
        try:
            self._begin()
            for statement in statements:
                sql, params = _statement_parts(statement)
                if sql.strip():
                    self._run(sql, params)
            self._commit()
            return True
        except Exception:  # noqa: BLE001 -- the wire reports a bool here
            try:
                self._rollback()
            except Exception:  # noqa: BLE001
                pass
            return False

    # --- transactions ----------------------------------------------------

    def begin(self) -> int:
        self._begin()
        self._next_tx += 1
        return self._next_tx

    def commit(self, tx_id: int) -> bool:
        if not self._tx_active:
            return False
        return self._commit()

    def rollback(self, tx_id: int) -> bool:
        if not self._tx_active:
            return False
        return self._rollback()

    # --- internals -------------------------------------------------------

    def _run(self, sql: str, params: Sequence[Any] | None):
        table, primary_key = _route(sql)
        engine = self._engine_for(table, primary_key)
        try:
            return engine.execute(sql, list(params) if params else [])
        except MyceliumBridgeError:
            raise
        except Exception as error:  # noqa: BLE001 -- the wire turns it into a 500
            raise MyceliumBridgeError(str(error) or error.__class__.__name__) from error

    def _begin(self) -> None:
        if self._tx_active:
            return
        for engine in self._engines.values():
            engine.execute("BEGIN")
        self._tx_active = True

    def _commit(self) -> bool:
        ok = True
        for engine in self._engines.values():
            try:
                engine.execute("COMMIT")
            except Exception:  # noqa: BLE001
                ok = False
        self._tx_active = False
        if self.flush_on_commit:
            for db in self._dbs.values():
                try:
                    db.flush()
                except Exception:  # noqa: BLE001
                    ok = False
        return ok

    def _rollback(self) -> bool:
        ok = True
        for engine in self._engines.values():
            try:
                engine.execute("ROLLBACK")
            except Exception:  # noqa: BLE001
                ok = False
        self._tx_active = False
        return ok

    def _engine_for(self, table: str, primary_key: str | None = None) -> Engine:
        table = _relation_name(table)
        key = table.lower()
        engine = self._engines.get(key)
        if engine is not None:
            return engine
        known = self._keys.get(key)
        if known is None:
            if primary_key is None:
                raise MyceliumBridgeError("relation does not exist: %s" % table)
            known = primary_key
            self._keys[key] = known
            self._save_meta()
        db = MyceliumDB.open(
            self.root / ("%s.myc" % key),
            dim=self.dim,
            fsync=self.fsync,
            log=False,
        )
        catalog = Catalog.from_store(db, table=key, key=known, vector=None)
        engine = Engine(db, catalog, dialect="postgres")
        if self._tx_active:
            engine.execute("BEGIN")
        self._dbs[key] = db
        self._engines[key] = engine
        return engine

    def _load_meta(self) -> dict[str, str]:
        if not self._meta_path.is_file():
            return {}
        try:
            data = json.loads(self._meta_path.read_text())
        except (OSError, ValueError):
            return {}
        if not isinstance(data, dict):
            return {}
        return {str(k).lower(): str(v) for k, v in data.items() if v}

    def _save_meta(self) -> None:
        self._meta_path.write_text(json.dumps(self._keys, indent=2, sort_keys=True))


@functools.lru_cache(maxsize=512)
def _route(sql: str) -> tuple[str, str | None]:
    """The table a statement addresses, and its key when it declares one.

    Cached by SQL text: the engine keeps its own parse cache, and a second
    uncached parse per statement cost 57 us of a 120 us batched statement.
    """
    try:
        statement = parse(sql, "postgres")
    except Exception as error:  # noqa: BLE001 -- the engine reports syntax in full
        raise MyceliumBridgeError(str(error) or "unparsable statement") from error
    table = getattr(statement, "table", None)
    if not isinstance(table, str) or not table:
        raise MyceliumBridgeError(
            "the statement names no table; the mycelium bridge routes one table per store"
        )
    primary_key = None
    if isinstance(statement, CreateTableStatement):
        keys = [column.name for column in statement.columns if column.primary_key]
        if not keys:
            raise MyceliumBridgeError(
                "CREATE TABLE %s declares no PRIMARY KEY; the mycelium SQL arm "
                "keys every table, so a keyless table has nowhere to store its "
                "identity" % table
            )
        if len(keys) > 1:
            raise MyceliumBridgeError(
                "CREATE TABLE %s declares a composite PRIMARY KEY (%s); the "
                "mycelium SQL arm keys a table on one column"
                % (table, ", ".join(keys))
            )
        primary_key = keys[0]
    return table, primary_key


def _affected(tag: str) -> int:
    """Rows a statement touched, read off the tag mycelium reports."""
    parts = (tag or "").split()
    if not parts:
        return 0
    try:
        return int(parts[-1])
    except ValueError:
        return 0


def _statement_parts(statement) -> tuple[str, list]:
    if isinstance(statement, str):
        return statement, []
    if isinstance(statement, dict):
        return str(statement.get("sql", "")), list(statement.get("params") or [])
    raise MyceliumBridgeError("batch statements must be SQL text or {sql, params}")
