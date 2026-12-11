#!/usr/bin/env python3
"""Fail when a file the shipped web client loads is not in git.

The browser client has two delivery paths, and they are not the same one:

  * Cloudflare Pages builds dist/game/ by copying web/ FROM THE CHECKOUT
    (vite.config.ts copyGodotWebToDist), so a shell file that .gitignore
    hides is a file the deployed page cannot load.
  * Only two artifacts are streamed from R2 by a Pages Function: game.wasm
    (>25 MiB per-file cap) and game.pck (content, rewritten on every push).

That split is the law this gate checks. On 2026-12-11 web/game.js sat in
.gitignore, so https://synmergia.creadev.org/game/game.js answered 404,
index.html found no Engine, and every visit died with "game.js failed to
load (Engine unavailable)" -- while /game/game.wasm and /game/game.pck
answered 200 from R2. The page had an engine it could not reach.

Usage: python3 scripts/check_web_shell.py   (exit 0 clean, 1 per violation)
"""
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# What the shell page loads, or reads as a boot anchor. Every entry ships in
# the Pages bundle, so every entry must be TRACKED.
TRACKED = [
	"web/index.html",
	"web/config.js",
	"web/style.css",
	"web/icon.svg",
	"web/game.js",
	"web/game.png",
	"web/game.audio.worklet.js",
	"web/game.audio.position.worklet.js",
	"web/game.pck.hash",
	"web/shared/agent-client.js",
	"web/shared/gamestruct-embedded.js",
	"web/shared/input.js",
]

# Streamed from R2 by functions/game/*.js. Tracking either one is the
# opposite defect: game.wasm breaks the 25 MiB Pages cap, and game.pck adds
# history on every content push.
R2_SERVED = ["web/game.wasm", "web/game.pck"]


def git(*args):
	return subprocess.run(["git", "-C", ROOT] + list(args), capture_output=True, text=True)


def tracked(path):
	# --error-unmatch: exit 1 when the path is not in the index.
	return git("ls-files", "--error-unmatch", "--", path).returncode == 0


def read(path):
	with open(os.path.join(ROOT, path), "r", encoding="utf-8", errors="replace") as fh:
		return fh.read()


def main():
	bad = []
	for path in TRACKED:
		full = os.path.join(ROOT, path)
		if not os.path.isfile(full):
			bad.append("%s is missing on disk" % path)
		elif not tracked(path):
			bad.append(
				"%s is not tracked by git (Pages serves the checkout; a .gitignore rule here is a dead client)" % path
			)
	for path in R2_SERVED:
		if tracked(path):
			bad.append(
				"%s is tracked but must stay out of git (Pages 25 MiB cap / pack churn); it is streamed from R2" % path
			)

	# The loader is the file the page cannot boot without. A stub named
	# game.js would pass a presence check and still fail in the browser.
	if os.path.isfile(os.path.join(ROOT, "web/game.js")):
		if "window['Engine'] = Engine" not in read("web/game.js"):
			bad.append("web/game.js does not define window.Engine -- it is not a Godot web loader")
	if os.path.isfile(os.path.join(ROOT, "web/index.html")):
		page = read("web/index.html")
		for needle in ('src="game.js"', 'src="config.js"'):
			if needle not in page:
				bad.append("web/index.html no longer loads %s" % needle)

	if bad:
		print("web shell gate: FAIL")
		for line in bad:
			print("  - " + line)
		print("fix: copy the exported shell into web/ (see web/README.md) and commit it;")
		print("     only game.wasm and game.pck stay out of git.")
		return 1
	print(
		"web shell gate: OK (%d tracked shell files, %d R2-served files absent)" % (len(TRACKED), len(R2_SERVED))
	)
	return 0


if __name__ == "__main__":
	sys.exit(main())
