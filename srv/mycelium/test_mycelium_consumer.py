#!/usr/bin/env python3
"""Cross-repo probe: synmergia consumes the mycelium Rust /srv runtime.

Skips when the sidecar binary or the mycelium Python package is unavailable
(the synmergia checkout does not vendor mycelium). Run it beside a mycelium
checkout:

    MYCELIUM_SRV_BIN=../mycelium/srv/rust/target/release/mycelium-rust-srv \
      python3 srv/mycelium/test_mycelium_consumer.py
"""

import os
import socket
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from client import MyceliumClient, MyceliumError  # noqa: E402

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


def _free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def _wait_health(port, deadline=20.0):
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


class MyceliumConsumerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        binary = os.environ.get("MYCELIUM_SRV_BIN", DEFAULT_BIN)
        if not os.path.isfile(binary):
            raise unittest.SkipTest("sidecar binary not found: %s" % binary)
        try:
            import numpy as np
            from mycelium import MyceliumDB, open_collection
        except ImportError as error:
            raise unittest.SkipTest("mycelium Python package unavailable: %s" % error)

        cls.root = tempfile.mkdtemp(prefix="syn-mycelium-consumer-")
        rng = np.random.default_rng(11)
        cls.matrix = rng.standard_normal((64, 16)).astype("float32")
        store = MyceliumDB(os.path.join(cls.root, "store.myc"), dim=16)
        for index, vector in enumerate(cls.matrix):
            store.put("v%d" % index, vector, {"i": index})
        store.flush()
        store.export_portable(
            os.path.join(cls.root, "corpus.mycs3"), release_lane=True
        )
        store.close()
        cls.reader = open_collection(os.path.join(cls.root, "corpus.mycs3"))

        cls.port = _free_port()
        env = dict(
            os.environ,
            MYCELIUM_SRV_DATA=cls.root,
            MYCELIUM_SRV_PORT=str(cls.port),
        )
        cls.proc = subprocess.Popen(
            [binary], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE
        )
        if not _wait_health(cls.port):
            cls.proc.terminate()
            raise RuntimeError("sidecar did not become healthy")
        cls.client = MyceliumClient("http://127.0.0.1:%d" % cls.port)

    @classmethod
    def tearDownClass(cls):
        if getattr(cls, "proc", None) is not None:
            cls.proc.terminate()
            try:
                cls.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                cls.proc.kill()
        if getattr(cls, "root", None):
            import shutil

            shutil.rmtree(cls.root, ignore_errors=True)

    def test_health_lists_the_sidecar_functions(self):
        health = self.client.health()
        self.assertTrue(health["ok"])
        names = [item["name"] for item in health["functions"]]
        for name in ("l2_topk", "snapshot_stats", "search", "search_batch"):
            self.assertIn(name, names)

    def test_snapshot_stats(self):
        stats = self.client.snapshot_stats("corpus.mycs3")
        self.assertEqual(stats["count"], 64)
        self.assertEqual(stats["dim"], 16)

    def test_search_matches_the_python_reader(self):
        for index in range(5):
            query = self.matrix[index].tolist()
            rust = self.client.search("corpus.mycs3", query, k=5)
            python = self.reader.search(self.matrix[index], k=5)
            self.assertEqual(rust["indices"], [int(match.key[1:]) for match in python])

    def test_search_batch_answers_each_query(self):
        queries = self.matrix[:8].tolist()
        answer = self.client.search_batch("corpus.mycs3", queries, k=3)
        self.assertEqual(len(answer["results"]), 8)
        for index, result in enumerate(answer["results"]):
            python = self.reader.search(self.matrix[index], k=3)
            self.assertEqual(result["indices"], [int(match.key[1:]) for match in python])

    def test_path_traversal_is_refused(self):
        with self.assertRaises(MyceliumError):
            self.client.snapshot_stats("../etc/passwd")


if __name__ == "__main__":
    unittest.main(verbosity=2)
