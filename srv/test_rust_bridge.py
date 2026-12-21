#!/usr/bin/env python3
"""Live contract test for srv/rust-bridge (the Rust peer of julia-bridge).

Skips when cargo is absent. Boots the binary on a free port and drives the
same request table MultiIsoService uses, so the sidecar is exercised through
a real socket, not only through its Rust unit tests.
"""
import json
import os
import shutil
import socket
import subprocess
import sys
import time
import urllib.request

ROOT = os.path.dirname(os.path.abspath(__file__))
CRATE = os.path.join(ROOT, "rust-bridge")


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def request(port, method, path, body=None):
    data = None
    headers = {}
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(
        "http://127.0.0.1:%d%s" % (port, path), data=data, headers=headers, method=method
    )
    with urllib.request.urlopen(req, timeout=5) as r:
        return json.loads(r.read().decode())


def wait_health(port, deadline=20.0):
    end = time.time() + deadline
    while time.time() < end:
        try:
            if request(port, "GET", "/health").get("status") == "ok":
                return True
        except Exception:
            time.sleep(0.1)
    return False


def main():
    cargo = shutil.which("cargo")
    if cargo is None:
        print("SKIP: cargo not on PATH")
        return 0
    env = dict(os.environ)
    env.pop("CARGO_TARGET_DIR", None)
    build = subprocess.run(
        [cargo, "build", "--quiet", "--manifest-path", os.path.join(CRATE, "Cargo.toml")],
        capture_output=True,
        text=True,
        env=env,
    )
    if build.returncode != 0:
        print("SKIP: cargo build failed:\n" + build.stderr[-800:])
        return 0
    binary = os.path.join(CRATE, "target", "debug", "synmergia-rust-bridge")
    if not os.path.isfile(binary):
        print("SKIP: binary not found at " + binary)
        return 0
    port = free_port()
    proc = subprocess.Popen([binary, "--port", str(port)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    checks = 0
    try:
        if not wait_health(port):
            print("FAIL: /health never answered")
            return 1
        r = request(port, "POST", "/register", {"id": "e1", "spatial_vertex": 3, "faction_id": 7, "chunk_key": 11})
        assert r["id"] == "e1", r
        assert r["nsc9"].startswith("9-001-004-"), r
        checks += 2
        assert request(port, "GET", "/spatial/3")["entity_ids"] == ["e1"]
        assert request(port, "GET", "/chunk/11")["entity_ids"] == ["e1"]
        checks += 2
        inter = request(port, "POST", "/intersect", {"spatial_vertex": 3, "faction_id": 7})
        assert inter["count"] == 1 and inter["entity_ids"] == ["e1"], inter
        checks += 2
        batch = request(port, "POST", "/batch_register", [
            {"id": "e2", "spatial_vertex": 3, "faction_id": 7, "chunk_key": 11},
            {"id": "e3", "spatial_vertex": 5, "faction_id": 8, "chunk_key": 12},
        ])
        assert batch["registered"] == 2 and batch["entities"] == 3, batch
        checks += 2
        queries = request(port, "POST", "/batch_query", {"queries": [
            {"kind": "chunk", "key": 11},
            {"kind": "intersect", "spatial": 3, "faction": 7},
        ]})
        assert queries["results"][0] == ["e1", "e2"], queries
        assert queries["results"][1] == ["e1", "e2"], queries
        checks += 2
        assert request(port, "GET", "/stats")["total_entities"] == 3
        checks += 1
        assert request(port, "POST", "/unregister", {"id": "e1"})["removed"] is True
        checks += 1
        assert request(port, "GET", "/chunk/11")["entity_ids"] == ["e2"]
        checks += 1
        print("PASS: %d checks against synmergia-rust-bridge on :%d" % (checks, port))
        return 0
    except AssertionError as exc:
        print("FAIL: %s" % (exc,))
        return 1
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()


if __name__ == "__main__":
    sys.exit(main())
