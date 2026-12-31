#!/bin/sh
# export_web_wasm.sh -- the full Web wasm bundle export.
#
# One owner for the export, called by web-ci.yml (only when the diff can move
# it) and by ci-nightly.yml (every night). The engine writes the stock shell
# into builds/web-shell/ because web/index.html is the hand-maintained shell
# the site actually serves; a stock-shell export straight into web/ would
# clobber it.
#
# Prints an Actions ::warning:: when the tracked web/game.js no longer matches
# the exported loader. That is a human commit (the shell is served from the
# checkout), not something this script may silently overwrite.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "${ROOT_DIR}"

mkdir -p builds/web-shell
echo "[wasm] exporting the Web build..."
godot --headless --path game/ --export-release "Web" "../builds/web-shell/game.html"

for f in game.js game.wasm game.png; do
	[ -f "builds/web-shell/${f}" ] || {
		echo "[wasm] ERROR: the export did not write builds/web-shell/${f}" >&2
		exit 1
	}
done

if [ -f web/game.js ] && ! cmp -s builds/web-shell/game.js web/game.js; then
	echo "::warning::web/game.js changed with this export -- commit the refreshed shell (it is tracked; Pages serves the checkout)"
	echo "[wasm] WARNING: web/game.js is stale against the exported loader"
fi

cp builds/web-shell/game.js builds/web-shell/game.wasm builds/web-shell/game.png web/
cp builds/web-shell/*.worklet.js web/ 2>/dev/null || true
ls -lh web/game.wasm web/game.pck 2>/dev/null || ls -lh web/ builds/web-shell/
