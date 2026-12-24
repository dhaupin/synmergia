#!/usr/bin/env python3
"""G11 probe: synmergia's save/restore over the mycelium world ledger.

Skips when the mycelium Python package is unavailable (the synmergia checkout
does not vendor mycelium). Run beside a mycelium checkout:

    PYTHONPATH=../mycelium python3 srv/mycelium/test_world_save.py
"""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

try:
    from mycelium import digest
except ImportError:  # pragma: no cover - cross-repo probe
    digest = None

if digest is not None:
    from world import SaveError, WorldLedger


class Player:
    """The save shape a player really has: position, gold, inventory."""

    def __init__(self):
        self.position = [0, 0, 0]
        self.gold = 50
        self.inventory = []

    def state(self):
        return {
            "position": list(self.position),
            "gold": self.gold,
            "inventory": list(self.inventory),
        }

    def apply(self, index, actions):
        for action in actions:
            op = action["op"]
            args = action.get("args", {})
            if op == "move":
                self.position[0] += int(args.get("dx", 0))
                self.position[1] += int(args.get("dy", 0))
            elif op == "pickup":
                self.inventory.append(args["item"])
            elif op == "spend":
                self.gold -= int(args.get("amount", 1))
        return digest(self.state())


def _actions(index, player):
    if index % 7 == 0:
        return [{"actor": "hero", "op": "pickup", "args": {"item": "orb-%d" % index}}]
    if index % 11 == 0 and player.gold > 0:
        return [{"actor": "hero", "op": "spend", "args": {"amount": 1}}]
    return [{"actor": "hero", "op": "move", "args": {"dx": 1, "dy": index % 3}}]


def _record(ledger, ticks):
    player = Player()
    for index in range(ticks):
        actions = _actions(index, player)
        player.apply(index, actions)
        ledger.tick(index, player.state(), actions)
    return player


@unittest.skipIf(digest is None, "mycelium is not importable (run beside a checkout)")
class WorldSaveTest(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="synmergia-save-")

    def test_save_and_restore_round_trip(self):
        ledger = WorldLedger(os.path.join(self.root, "live.npz"))
        ledger.open(seed=5)
        player = _record(ledger, 120)
        manifest = ledger.save(os.path.join(self.root, "save.mycs"))
        self.assertEqual(manifest["tick"], 119)
        ledger.close()

        restored = WorldLedger.load(os.path.join(self.root, "save.mycs"))
        try:
            self.assertTrue(restored.verify()["ok"])
            replay = restored.replay(Player().apply)
            self.assertTrue(replay["verified"], replay)
            self.assertEqual(replay["hashes_checked"], 120)
        finally:
            restored.close()

    def test_restore_continues_the_ledger(self):
        ledger = WorldLedger(os.path.join(self.root, "live.npz"))
        ledger.open(seed=5)
        _record(ledger, 40)
        ledger.save(os.path.join(self.root, "save.mycs"))
        ledger.close()

        restored = WorldLedger.load(
            os.path.join(self.root, "save.mycs"),
            working_path=os.path.join(self.root, "work.npz"),
        )
        try:
            player = Player()
            for index in range(40):
                player.apply(index, _actions(index, player))
            actions = _actions(40, player)
            player.apply(40, actions)
            restored.tick(40, player.state(), actions)
            self.assertTrue(restored.verify()["ok"])
            self.assertTrue(restored.replay(Player().apply)["verified"])
        finally:
            restored.close()

    def test_a_tampered_save_is_refused(self):
        ledger = WorldLedger(os.path.join(self.root, "live.npz"))
        ledger.open(seed=5)
        _record(ledger, 20)
        path = os.path.join(self.root, "save.mycs")
        ledger.save(path)
        ledger.close()
        with open(path, "r+b") as handle:
            handle.seek(64)
            original = handle.read(1)
            handle.seek(64)
            handle.write(bytes([original[0] ^ 0xFF]))
        with self.assertRaises((SaveError, Exception)):
            WorldLedger.load(path)


if __name__ == "__main__":
    unittest.main(verbosity=2)
