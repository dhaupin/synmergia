#!/bin/sh
# probe_ui_screens.sh -- run the UX lane's screen audit under a virtual display.
#
# game/tests/probe_ui_screens.gd stages each player screen on the real theme,
# saves a PNG per screen into /tmp/ui and prints one line per measured defect
# (a clipped label, a box outside its board, a bare arrow, a zero-size box).
#
# Usage:  sh scripts/probe_ui_screens.sh
#         WIDTH=800 HEIGHT=450 sh scripts/probe_ui_screens.sh   # smaller glass
#
# Exit 0 = every screen drew and no defect class fired.
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GODOT_BIN=${GODOT_BIN:-godot}
LIBDIR=""
if [ ! -e /usr/lib/x86_64-linux-gnu/libGL.so.1 ]; then
echo "[ui] no system GL: stage Mesa first (scripts/probe_hud_pixels.sh stages one)" >&2
fi

# llvmpipe: the CPU rasterizer. Panels are cheap to draw (no 3D world), so the
# authored 1280x720 canvas is the default here -- unlike the HUD probe, which
# photographs a live globe.
LIBGL_ALWAYS_SOFTWARE=1
GALLIUM_DRIVER=llvmpipe
export LIBGL_ALWAYS_SOFTWARE GALLIUM_DRIVER

WIDTH="${WIDTH:-1280}"
HEIGHT="${HEIGHT:-720}"

cd "$REPO_ROOT"
exec xvfb-run -a -s "-screen 0 ${WIDTH}x${HEIGHT}x24 +extension GLX +render" \
"$GODOT_BIN" --path game --script res://tests/probe_ui_screens.gd \
--rendering-driver opengl3 --resolution "${WIDTH}x${HEIGHT}"
