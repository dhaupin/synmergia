#!/usr/bin/env python3
"""Minimal stdlib client for a mycelium /srv runtime (Rust, Julia, or Python).

The wire is the one in mycelium's ``srv/CONTRACT.md``: ``GET /health``,
``POST /call`` with ``{function, args}``, and the typed function names.
"""

import json
import urllib.error
import urllib.request

DEFAULT_BASE = "http://127.0.0.1:8767"


class MyceliumError(RuntimeError):
    pass


class MyceliumClient:
    def __init__(self, base=DEFAULT_BASE, token="", timeout=30.0):
        self.base = base.rstrip("/")
        self.token = token
        self.timeout = timeout

    def _request(self, method, path, payload=None):
        data = None if payload is None else json.dumps(payload).encode()
        headers = {"Content-Type": "application/json"}
        if self.token:
            headers["X-Mycelium-Token"] = self.token
        request = urllib.request.Request(
            self.base + path, data=data, headers=headers, method=method
        )
        try:
            with urllib.request.urlopen(request, timeout=self.timeout) as response:
                return json.loads(response.read().decode())
        except urllib.error.HTTPError as error:
            body = error.read().decode(errors="replace")
            raise MyceliumError("HTTP %s: %s" % (error.code, body)) from error

    def health(self):
        return self._request("GET", "/health")

    def call(self, name, args):
        answer = self._request("POST", "/call", {"function": name, "args": args})
        if not answer.get("ok"):
            raise MyceliumError(answer.get("error", answer.get("code", "call failed")))
        return answer["result"]

    def snapshot_stats(self, name):
        return self.call("snapshot_stats", {"name": name})

    def search(self, name, query, k=10):
        return self.call("search", {"name": name, "query": list(query), "k": k})

    def search_batch(self, name, queries, k=10):
        return self.call(
            "search_batch",
            {"name": name, "queries": [list(query) for query in queries], "k": k},
        )
