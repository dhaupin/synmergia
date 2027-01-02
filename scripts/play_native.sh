#!/bin/sh
# play_native.sh -- boot the real client WITH PIXELS and open the agent door.
#
# The door is the same wire `--headless --server` serves. The difference is the
# renderer: with one, `see` answers mode:"image" (a PNG of the frame the player
# is looking at); without one it answers mode:"structure" (a labelled tree).
# Use this script when the question is "does it LOOK right", not "is the state
# right" -- and read the PNG with your own vision.
#
# Usage:
#   sh scripts/play_native.sh              # 800x450, throwaway X display
#   sh scripts/play_native.sh 1280 720     # bigger frames, slower
#   RENDERER=opengl3 sh scripts/play_native.sh    # a host whose X server has GLX
#   GL_PREFIX=/path/to/root sh scripts/play_native.sh   # reuse a staged Mesa
#
# It prints nothing until Godot does; run it in the background with a log:
#   sh scripts/play_native.sh > /tmp/play.log 2>&1 &
#   curl -s http://127.0.0.1:3789/health
#   curl -s -X POST http://127.0.0.1:3789/see
#
# Why Vulkan by default: a bare Xvfb (the usual CI/dev display) has NO GLX --
# it has no `-modulepath` flag and its module directory is a root path -- so
# `--rendering-driver opengl3` crashes on EGL init. Mesa's software Vulkan
# driver (lavapipe) needs no X extension at all, so it is the lane that works
# on a machine with no GPU. Set RENDERER=opengl3 on a host with real GL.
#
# scripts/probe_hud_pixels.sh is the OTHER receipt (fixed colour-blind frames,
# `+extension GLX`, opengl3); it cannot run where the X server has no GLX.
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
W=${1:-800}
H=${2:-450}
PORT=${SYN_AGENT_DOOR_PORT:-3789}
GODOT_BIN=${GODOT_BIN:-godot}

# The driver staging lives in ONE place: scripts/gl_stage.sh (shot_scene.sh
# sources the same helper, so a native frame and a receipt frame cannot drift).
. "$REPO_ROOT/scripts/gl_stage.sh"
gl_stage_env "$W" "$H"

echo "[play] door=127.0.0.1:$PORT" >&2
echo "[play] see: curl -s -X POST http://127.0.0.1:$PORT/see" >&2

cd "$REPO_ROOT"
gl_stage_run "$W" "$H" env SYN_AGENT=1 SYN_AGENT_DOOR_PORT="$PORT" \
"$GODOT_BIN" --path game/ --rendering-driver "$RENDERER" \
--resolution "${W}x${H}"
