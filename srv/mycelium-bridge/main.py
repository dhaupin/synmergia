"""
main.py -- serve the pg-bridge wire from mycelium.

    MYCELIUM_BRIDGE_PORT=3790 MYCELIUM_DATA=/var/lib/synmyc \
    MYCELIUM_SRC=/path/to/mycelium python3 srv/mycelium-bridge/main.py

The HTTP handler is pg-bridge's own (``srv/pg-bridge/server.py``); only the
engine behind it changes. Point the game at it with the same env it already
uses for pg-bridge:

    STORAGE_BACKEND=postgres PG_BRIDGE_URL=http://127.0.0.1:3790

``MYCELIUM_FSYNC=1`` makes every WAL append fsync (slower, durable against a
host crash); the default leaves fsync to the snapshot written on commit/close.
"""
from __future__ import annotations

import os
import sys
from http.server import ThreadingHTTPServer
from pathlib import Path

_HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(_HERE))
sys.path.insert(0, str(_HERE.parent / "pg-bridge"))

from server import make_handler  # noqa: E402  (pg-bridge's own wire)

from mycelium_backend import MyceliumBackend  # noqa: E402

DEFAULT_PORT = 3790


def build_backend() -> MyceliumBackend:
    root = os.environ.get("MYCELIUM_DATA", "srv/mycelium-bridge/data")
    fsync = os.environ.get("MYCELIUM_FSYNC", "0").strip() not in ("", "0", "false")
    backend = MyceliumBackend(root, fsync=fsync)
    backend.connect({})
    return backend


def main() -> int:
    port = int(os.environ.get("MYCELIUM_BRIDGE_PORT", DEFAULT_PORT))
    backend = build_backend()
    httpd = ThreadingHTTPServer(("127.0.0.1", port), make_handler(backend))
    print(
        "mycelium-bridge on http://127.0.0.1:%d (root=%s, fsync=%s)"
        % (port, backend.root, backend.fsync),
        flush=True,
    )
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()
        backend.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
