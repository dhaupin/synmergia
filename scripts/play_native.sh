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
RENDERER=${RENDERER:-}
GODOT_BIN=${GODOT_BIN:-godot}

GL_PREFIX="${GL_PREFIX:-/tmp/play-gl/root}"
LIBDIR="$GL_PREFIX/usr/lib/x86_64-linux-gnu"
VULKAN_ICD="$GL_PREFIX/usr/share/vulkan/icd.d/lvp_icd.json"
APT_OPTS="-o Dir::State=/tmp/apt/state -o Dir::Cache=/tmp/apt
-o Dir::Etc::sourcelist=/tmp/apt/etc/sources.list
-o Dir::Etc::sourceparts=/dev/null -o Debug::NoLocking=1"

stage_mesa() {
	echo "[play] no software Vulkan here; staging Mesa (lavapipe) into $GL_PREFIX" >&2
	mkdir -p /tmp/apt/lists /tmp/apt/archives/partial /tmp/apt/state/partial \
		/tmp/apt/etc "$GL_PREFIX"
	printf 'deb http://archive.ubuntu.com/ubuntu noble main universe\n' \
		>/tmp/apt/etc/sources.list
	printf 'deb http://archive.ubuntu.com/ubuntu noble-updates main universe\n' \
		>>/tmp/apt/etc/sources.list
	# shellcheck disable=SC2086
	apt-get $APT_OPTS update >/dev/null
	mkdir -p /tmp/play-gl
	(
		cd /tmp/play-gl
		# The Vulkan half (what a headless X display needs) plus the OpenGL half
		# (so RENDERER=opengl3 also works on a host that has GLX).
		# shellcheck disable=SC2086
		apt-get $APT_OPTS download \
			libvulkan1 mesa-vulkan-drivers mesa-libgallium libllvm20 \
			libdrm2 libwayland-client0 libgl1 libglx-mesa0 libegl-mesa0 \
			libgbm1 libglvnd0 libglx0 libegl1 libegl-mesa0 libxcb1 \
			libxcb-dri3-0 libxcb-present0 libxcb-sync1 libx11-6 \
			libx11-xcb1 libxext6 libxxf86vm1 libxau6 libxdmcp6 \
			libxshmfence1 libsensors5 libpciaccess0 >/dev/null
		for deb in ./*.deb; do
			dpkg-deb -x "$deb" "$GL_PREFIX"
		done
	)
	rm -f /tmp/play-gl/*.deb
}

if [ ! -f "$VULKAN_ICD" ]; then
	if [ -f /usr/share/vulkan/icd.d/lvp_icd.json ]; then
		echo "[play] using the system Vulkan stack" >&2
		LIBDIR=""
		VULKAN_ICD="/usr/share/vulkan/icd.d/lvp_icd.json"
	else
		stage_mesa
	fi
fi

if [ -n "$LIBDIR" ]; then
	LD_LIBRARY_PATH="$LIBDIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
	export LD_LIBRARY_PATH
fi

# The driver, chosen by what is actually there rather than by hope.
if [ -z "$RENDERER" ]; then
	if [ -f "$VULKAN_ICD" ]; then
		RENDERER=vulkan
	else
		RENDERER=opengl3
	fi
fi

if [ "$RENDERER" = vulkan ]; then
	VK_ICD_FILENAMES="$VULKAN_ICD"
	VK_DRIVER_FILES="$VULKAN_ICD"
	export VK_ICD_FILENAMES VK_DRIVER_FILES
fi
# llvmpipe: the CPU rasteriser. Slower than a GPU, identical output rules.
LIBGL_ALWAYS_SOFTWARE=1
GALLIUM_DRIVER=llvmpipe
export LIBGL_ALWAYS_SOFTWARE GALLIUM_DRIVER

echo "[play] renderer=$RENDERER screen=${W}x${H} door=127.0.0.1:$PORT" >&2
echo "[play] see: curl -s -X POST http://127.0.0.1:$PORT/see" >&2

cd "$REPO_ROOT"
if command -v xvfb-run >/dev/null 2>&1; then
	exec env SYN_AGENT=1 SYN_AGENT_DOOR_PORT="$PORT" \
		xvfb-run -a -s "-screen 0 ${W}x${H}x24" \
		"$GODOT_BIN" --path game/ --rendering-driver "$RENDERER" \
		--resolution "${W}x${H}"
fi

# A host with Xvfb but no xvfb-run wrapper (the sandbox's rootless stage):
# start the server ourselves and keep it alive for the game's lifetime.
XVFB_BIN=${XVFB_BIN:-Xvfb}
XVFB_DISPLAY=${XVFB_DISPLAY:-99}
"$XVFB_BIN" ":$XVFB_DISPLAY" -screen 0 "${W}x${H}x24" -nolisten tcp \
	>/tmp/play-xvfb.log 2>&1 &
XVFB_PID=$!
trap 'kill "$XVFB_PID" 2>/dev/null' EXIT INT TERM
DISPLAY=":$XVFB_DISPLAY" env SYN_AGENT=1 SYN_AGENT_DOOR_PORT="$PORT" \
	"$GODOT_BIN" --path game/ --rendering-driver "$RENDERER" \
	--resolution "${W}x${H}"
