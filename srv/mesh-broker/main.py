"""mesh-broker -- line-delimited JSON TCP fan-out broker for the shard mesh.

Each shard or coordinator process opens one TCP connection and speaks one
JSON object per line:

    {"op": "hello", "id": "shard_1"}
    {"op": "sub", "topic": "coordinator:shard:shard_1"}
    {"op": "unsub", "topic": "..."}
    {"op": "pub", "topic": "...", "message": <any JSON>}
    {"op": "stats"}

The broker fans a publish out to every OTHER connection subscribed to the
topic (no echo to the publishing connection, even if ids collide) as a line
`{"topic": "...", "message": <same message>}`. Fan-out is O(subscribers of
the topic), so a targeted per-shard topic reaches exactly that shard.

Env:
  MESH_BROKER_HOST  default 127.0.0.1 (address clients dial)
  MESH_BROKER_BIND  default MESH_BROKER_HOST (local listen address; 0.0.0.0 for all)
  MESH_BROKER_PORT  default 8095

Stdlib only. Prints one `MESH BROKER READY pid=<pid> host=<host> port=<port>`
line on startup.
"""
from __future__ import annotations

import json
import os
import resource
import signal
import socketserver
import sys
import threading
import time


def process_rss_kb() -> int:
    """Current resident set size in KiB, falling back to peak RSS."""
    try:
        with open("/proc/self/status", "r", encoding="utf-8") as handle:
            for line in handle:
                if line.startswith("VmRSS:"):
                    return int(line.split()[1])
    except (OSError, ValueError, IndexError):
        pass
    return int(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss)


class Broker:
    """Lock-protected connection + topic registry with fan-out counters."""

    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.clients = set()
        self.topics = {}  # topic -> set of handler
        self.published = 0
        self.delivered = 0
        self.started_cpu = time.process_time()

    def add(self, handler) -> None:
        with self.lock:
            self.clients.add(handler)

    def remove(self, handler) -> None:
        # Only the topics this handler subscribed to: O(subscriptions of the
        # leaving client), not O(all topics in the mesh).
        with self.lock:
            self.clients.discard(handler)
            for topic in list(getattr(handler, "topics", ())):
                subscribers = self.topics.get(topic)
                if subscribers is None:
                    continue
                subscribers.discard(handler)
                if not subscribers:
                    del self.topics[topic]
            if hasattr(handler, "topics"):
                handler.topics.clear()

    def subscribe(self, handler, topic: str) -> None:
        with self.lock:
            self.topics.setdefault(topic, set()).add(handler)
            if not hasattr(handler, "topics"):
                handler.topics = set()
            handler.topics.add(topic)

    def unsubscribe(self, handler, topic: str) -> None:
        with self.lock:
            subscribers = self.topics.get(topic)
            if subscribers is None:
                return
            subscribers.discard(handler)
            if hasattr(handler, "topics"):
                handler.topics.discard(topic)
            if not subscribers:
                del self.topics[topic]

    def publish(self, sender, topic: str, message) -> int:
        line = json.dumps({"topic": topic, "message": message},
                          separators=(",", ":")) + "\n"
        data = line.encode("utf-8")
        with self.lock:
            targets = [h for h in self.topics.get(topic, ()) if h is not sender]
            self.published += 1
        delivered = 0
        dead = []
        for handler in targets:
            if handler.send_bytes(data):
                delivered += 1
            else:
                dead.append(handler)
        if dead:
            for handler in dead:
                self.remove(handler)
        with self.lock:
            self.delivered += delivered
        return delivered

    def stats(self) -> dict:
        with self.lock:
            subscriptions = sum(len(s) for s in self.topics.values())
            return {
                "published": self.published,
                "delivered": self.delivered,
                "subscriptions": subscriptions,
                "topics": len(self.topics),
                "clients": len(self.clients),
                "cpu_ms": int((time.process_time() - self.started_cpu) * 1000.0),
                "rss_kb": process_rss_kb(),
            }


class MeshHandler(socketserver.StreamRequestHandler):
    wbufsize = 0

    def setup(self) -> None:
        super().setup()
        self.self_id = ""
        self.topics = set()
        self.send_lock = threading.Lock()
        self.broker = self.server.broker
        self.broker.add(self)

    def finish(self) -> None:
        self.broker.remove(self)
        try:
            super().finish()
        except OSError:
            pass

    def send_bytes(self, data: bytes) -> bool:
        with self.send_lock:
            try:
                self.wfile.write(data)
                self.wfile.flush()
                return True
            except OSError:
                return False

    def send_obj(self, obj: dict) -> bool:
        line = json.dumps(obj, separators=(",", ":")) + "\n"
        return self.send_bytes(line.encode("utf-8"))

    def handle(self) -> None:
        while True:
            try:
                raw = self.rfile.readline(1 << 20)
            except OSError:
                break
            if not raw:
                break
            text = raw.decode("utf-8", "replace").strip()
            if not text:
                continue
            try:
                msg = json.loads(text)
            except (ValueError, TypeError):
                continue
            if not isinstance(msg, dict):
                continue
            op = msg.get("op", "")
            if op == "hello":
                self.self_id = str(msg.get("id", ""))
            elif op == "sub":
                topic = str(msg.get("topic", ""))
                if topic:
                    self.broker.subscribe(self, topic)
            elif op == "unsub":
                topic = str(msg.get("topic", ""))
                if topic:
                    self.broker.unsubscribe(self, topic)
            elif op == "pub":
                topic = str(msg.get("topic", ""))
                if topic:
                    self.broker.publish(self, topic, msg.get("message"))
            elif op == "stats":
                self.send_obj({"stats": self.broker.stats()})
            # Unknown ops are ignored: a bad client never breaks the mesh.


class MeshServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True
    request_queue_size = 128


def main() -> int:
    # MESH_BROKER_HOST is the address clients dial (README default 127.0.0.1).
    # MESH_BROKER_BIND is the local listen address; when unset it falls back to
    # MESH_BROKER_HOST so existing single-host runs are unchanged. Set
    # MESH_BROKER_BIND=0.0.0.0 (or a public/private interface address) for a
    # non-loopback listener while clients keep dialing MESH_BROKER_HOST.
    host = os.environ.get("MESH_BROKER_HOST", "127.0.0.1").strip() or "127.0.0.1"
    bind = os.environ.get("MESH_BROKER_BIND", "").strip() or host
    port = int(os.environ.get("MESH_BROKER_PORT", "8095").strip() or "8095")
    broker = Broker()
    server = MeshServer((bind, port), MeshHandler)
    server.broker = broker

    def _shutdown(_signum, _frame):
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, _shutdown)
    signal.signal(signal.SIGINT, _shutdown)

    print("MESH BROKER READY pid=%d host=%s bind=%s port=%d" % (
        os.getpid(), host, bind, port))
    sys.stdout.flush()
    try:
        server.serve_forever(poll_interval=0.2)
    finally:
        stats = broker.stats()
        print("MESH BROKER STATS published=%d delivered=%d subscriptions=%d "
              "topics=%d clients=%d cpu_ms=%d rss_kb=%d" % (
                  stats["published"], stats["delivered"],
                  stats["subscriptions"], stats["topics"], stats["clients"],
                  stats["cpu_ms"], stats["rss_kb"]))
        sys.stdout.flush()
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
