#!/usr/bin/env python3
"""Synmergia's world-ledger save/restore slice (mycelium PRD_GAMES G11).

A save is a checkpoint over the world ledger: each tick commits its state hash
with the actions that produced it, a checkpoint is a compact store copy, and a
restore re-verifies the chain and replays it to the same hashes.

The ledger lives in mycelium (``mycelium/world.py``); this module is the door
synmergia uses, so a save path never touches the store directly.

    PYTHONPATH=../mycelium python3 srv/mycelium/test_world_save.py
"""

from mycelium import MyceliumDB, World, digest


class SaveError(RuntimeError):
    pass


class WorldLedger:
    """Create, tick, save and restore one world ledger."""

    def __init__(self, path, world_id="synmergia", dim=8):
        self.path = str(path)
        self.world_id = world_id
        self.dim = dim
        self.db = None
        self.world = None

    def open(self, seed=1, tick_rate=20):
        self.db = MyceliumDB.open(
            self.path,
            dim=self.dim,
            compact=True,
            auto_flush=False,
            log=False,
            fsync=False,
        )
        self.world = World.create(
            self.db, self.world_id, seed=seed, tick_rate=tick_rate
        )
        return self.world

    def tick(self, index, state, actions):
        """Commit one tick: the state digest plus the actions that made it."""
        self.world.record_tick(index, digest(state), actions)

    def save(self, path):
        """Write a checkpoint of the ledger and answer its manifest."""
        if self.world is None:
            raise SaveError("the ledger is not open")
        self.db.flush()
        return self.world.checkpoint(path)

    def verify(self):
        return self.world.verify()

    def replay(self, handler, from_tick=0, to_tick=None):
        return self.world.replay(handler, from_tick=from_tick, to_tick=to_tick)

    def close(self):
        if self.db is not None:
            self.db.close()
            self.db = None
            self.world = None

    @classmethod
    def load(cls, path, world_id="synmergia", dim=8, working_path=None):
        """Open a checkpoint as a live ledger (the restore door).

        Without ``working_path`` the checkpoint opens read-only, which is what
        a re-verify or a replay needs. With one, the checkpoint is copied into
        a local store and the ledger can CONTINUE ticking from its head.
        """
        ledger = cls(working_path or path, world_id=world_id, dim=dim)
        try:
            if working_path is None:
                ledger.world = World.restore(str(path), world_id)
                ledger.db = ledger.world.db
                return ledger
            source = MyceliumDB.open_portable(str(path))
            try:
                dim = source.dim
                source.store.save(str(working_path))
            finally:
                source.close()
            ledger.dim = dim
            ledger.db = MyceliumDB.open(
                str(working_path),
                dim=dim,
                compact=True,
                auto_flush=False,
                log=False,
                fsync=False,
            )
            ledger.world = World.open(ledger.db, world_id)
            return ledger
        except Exception as error:  # noqa: BLE001 - the door names every refusal
            raise SaveError("cannot restore %s: %s" % (path, error)) from error
