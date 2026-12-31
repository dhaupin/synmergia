#!/usr/bin/env python3
"""Focused regression test for srv/mesh-broker/main.py (T157-SYN-ZPJ83).

Covers three defects fixed in scale round 11:
  1. no-echo fan-out keeps working and stats are reported;
  2. an oversized line is discarded as one frame (its tail cannot execute as a
     command), and the connection stays usable;
  3. a subscriber that stops reading is dropped with a bounded send wait, so
     it cannot block publishers or deadlock fan-out.

Stdlib only. Runs a real broker subprocess on a free loopback port.
"""
from __future__ import annotations

import json
import os
import queue
import select
import signal
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BROKER = ROOT / "srv" / "mesh-broker" / "main.py"
MAX_LINE = 1 << 20
FAILURES: list[str] = []


def check(ok: bool, label: str, detail: str = "") -> None:
    print(("PASS: " if ok else "FAIL: ") + label + ((" " + detail) if detail else ""))
    if not ok:
        FAILURES.append(label)


def free_port() -> int:
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


class BrokerProc:
    def __init__(self, send_timeout_ms: int = 100) -> None:
        self.port = free_port()
        env = dict(os.environ)
        env["MESH_BROKER_HOST"] = "127.0.0.1"
        env["MESH_BROKER_BIND"] = "127.0.0.1"
        env["MESH_BROKER_PORT"] = str(self.port)
        env["MESH_BROKER_SEND_TIMEOUT_MS"] = str(send_timeout_ms)
        self.proc = subprocess.Popen(
            [sys.executable, str(BROKER)],
            cwd=str(ROOT),
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
        )
        self.lines: queue.Queue[str] = queue.Queue()
        self._reader = threading.Thread(target=self._read, daemon=True)
        self._reader.start()
        ready = self.wait_line("MESH BROKER READY", 5.0)
        if ready is None:
            self.stop()
            raise RuntimeError("broker did not print READY")

    def _read(self) -> None:
        assert self.proc.stdout is not None
        for line in self.proc.stdout:
            self.lines.put(line.rstrip("\n"))

    def wait_line(self, prefix: str, timeout: float) -> str | None:
        deadline = time.monotonic() + timeout
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                return None
            try:
                line = self.lines.get(timeout=left)
            except queue.Empty:
                return None
            if line.startswith(prefix):
                return line

    def stop(self) -> str:
        if self.proc.poll() is None:
            self.proc.send_signal(signal.SIGTERM)
        try:
            self.proc.wait(timeout=4.0)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait(timeout=2.0)
        stats = ""
        while True:
            try:
                line = self.lines.get_nowait()
            except queue.Empty:
                break
            if line.startswith("MESH BROKER STATS"):
                stats = line
        return stats


class Client:
    def __init__(self, port: int, rcvbuf: int | None = None) -> None:
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        if rcvbuf is not None:
            self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, rcvbuf)
        self.sock.settimeout(2.0)
        self.sock.connect(("127.0.0.1", port))
        self.buf = b""

    def send(self, obj: dict) -> None:
        data = (json.dumps(obj, separators=(",", ":")) + "\n").encode("utf-8")
        self.sock.sendall(data)

    def send_raw(self, data: bytes) -> None:
        self.sock.sendall(data)

    def read_line(self, timeout: float) -> bytes | None:
        deadline = time.monotonic() + timeout
        while b"\n" not in self.buf:
            left = deadline - time.monotonic()
            if left <= 0:
                return None
            readable, _, _ = select.select([self.sock], [], [], left)
            if not readable:
                return None
            try:
                chunk = self.sock.recv(65536)
            except OSError:
                return None
            if not chunk:
                return None
            self.buf += chunk
        line, self.buf = self.buf.split(b"\n", 1)
        return line

    def recv_obj(self, timeout: float) -> dict | None:
        line = self.read_line(timeout)
        if line is None:
            return None
        try:
            return json.loads(line.decode("utf-8"))
        except ValueError:
            return None

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass


def wait_subscriptions(port: int, expected: int, timeout: float = 2.0) -> None:
    """Sub commands are handled on per-client threads; wait until registered."""
    probe = Client(port)
    deadline = time.monotonic() + timeout
    try:
        while time.monotonic() < deadline:
            probe.send({"op": "stats"})
            stats = probe.recv_obj(0.5)
            row = stats.get("stats", {}) if isinstance(stats, dict) else {}
            if int(row.get("subscriptions", 0)) >= expected:
                return
            time.sleep(0.02)
    finally:
        probe.close()


def test_fanout_and_stats(port: int) -> None:
    a = Client(port)
    b = Client(port)
    c = Client(port)
    try:
        a.send({"op": "hello", "id": "a"})
        b.send({"op": "hello", "id": "b"})
        a.send({"op": "sub", "topic": "t:fan"})
        b.send({"op": "sub", "topic": "t:fan"})
        wait_subscriptions(port, 2)
        a.send({"op": "pub", "topic": "t:fan", "message": {"seq": 1}})
        got_b = b.recv_obj(2.0)
        check(got_b == {"topic": "t:fan", "message": {"seq": 1}},
              "subscriber receives published envelope", repr(got_b))
        check(a.recv_obj(0.25) is None,
              "publisher receives no echo of its own publish")
        c.send({"op": "stats"})
        stats = c.recv_obj(2.0)
        row = stats.get("stats", {}) if isinstance(stats, dict) else {}
        check(int(row.get("published", 0)) >= 1 and int(row.get("delivered", 0)) >= 1,
              "stats op reports publish/delivery counters", repr(row))
    finally:
        for cl in (a, b, c):
            cl.close()


def test_oversized_line(port: int) -> None:
    cl = Client(port)
    try:
        cl.send({"op": "sub", "topic": "t:frame"})
        # A valid command hidden in the tail of an oversized line must not run.
        hidden = b'{"op":"stats"}\n'
        cl.send_raw(b"x" * MAX_LINE + hidden)
        early = cl.recv_obj(0.4)
        check(early is None,
              "tail of an oversized line is discarded, not parsed as a command",
              repr(early))
        cl.send({"op": "stats"})
        stats = cl.recv_obj(2.0)
        check(isinstance(stats, dict) and "stats" in stats,
              "connection stays usable after an oversized line", repr(stats))
    finally:
        cl.close()


def test_slow_subscriber_bounded(port: int) -> None:
    slow = Client(port, rcvbuf=4096)
    fast = Client(port)
    pub = Client(port)
    fast_count = [0]
    stop_fast = threading.Event()

    def drain_fast() -> None:
        while not stop_fast.is_set():
            obj = fast.recv_obj(0.2)
            if obj is not None and obj.get("topic") == "t:slow":
                fast_count[0] += 1

    drain = threading.Thread(target=drain_fast, daemon=True)
    drain.start()
    try:
        slow.send({"op": "sub", "topic": "t:slow"})
        fast.send({"op": "sub", "topic": "t:slow"})
        time.sleep(0.1)
        blob = "z" * 65536
        started = time.monotonic()
        pub_ok = True
        for seq in range(80):
            try:
                pub.send({"op": "pub", "topic": "t:slow",
                          "message": {"seq": seq, "blob": blob}})
            except OSError:
                pub_ok = False
                break
        elapsed = time.monotonic() - started
        check(pub_ok and elapsed < 4.5,
              "publisher is not blocked by a non-reading subscriber",
              "(pub_ok=%s elapsed=%.2fs)" % (pub_ok, elapsed))
        pub.send({"op": "stats"})
        stats = pub.recv_obj(3.0)
        row = stats.get("stats", {}) if isinstance(stats, dict) else {}
        check(isinstance(stats, dict) and "stats" in stats,
              "broker answers stats after dropping the slow subscriber", repr(row))
        time.sleep(0.2)
        check(fast_count[0] > 0,
              "healthy subscriber keeps receiving after slow subscriber is dropped",
              "(fast_received=%d)" % fast_count[0])
    finally:
        stop_fast.set()
        drain.join(timeout=2.0)
        for cl in (slow, fast, pub):
            cl.close()


def main() -> int:
    broker = BrokerProc(send_timeout_ms=100)
    try:
        test_fanout_and_stats(broker.port)
        test_oversized_line(broker.port)
        test_slow_subscriber_bounded(broker.port)
    finally:
        stats = broker.stop()
    check("MESH BROKER STATS" in stats and broker.proc.returncode == 0,
          "broker shuts down cleanly and prints MESH BROKER STATS",
          "(rc=%s stats=%s)" % (broker.proc.returncode, stats))
    if FAILURES:
        print("MESH BUG BROKER TEST: FAIL (%d failed)" % len(FAILURES))
        return 1
    print("MESH BUG BROKER TEST: PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
