#!/bin/sh
# probe_hud_pixels.sh -- run the PIXELS receipt (real rendered frames).
#
# game/tests/probe_hud_pixels.gd needs a real GL stack. Headless has none, and
# a sandbox without mesa has no GLX either, so this shim does two things:
#
#   1. If the host already has libGL/libEGL, run as-is.
#   2. Otherwise stage Mesa (llvmpipe, the software rasterizer) into
#      $GL_PREFIX via rootless apt -- no root, no system install.
#
# Usage:  sh scripts/probe_hud_pixels.sh            # frames land in /tmp/px
#         GL_PREFIX=/tmp/gl/root sh scripts/probe_hud_pixels.sh
#
# Exit 0 = every captured frame drew something and the colour-blind legs held.
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GL_PREFIX="${GL_PREFIX:-/tmp/gl/root}"
LIBDIR="$GL_PREFIX/usr/lib/x86_64-linux-gnu"
APT_OPTS="-o Dir::State=/tmp/apt/state -o Dir::Cache=/tmp/apt \
-o Dir::Etc::sourcelist=/tmp/apt/etc/sources.list \
-o Dir::Etc::sourceparts=/dev/null -o Debug::NoLocking=1"

stage_mesa() {
	echo "[pixels] no GL on this host; staging Mesa (llvmpipe) into $GL_PREFIX"
	mkdir -p /tmp/apt/lists /tmp/apt/archives/partial /tmp/apt/state/partial \
		/tmp/apt/etc "$GL_PREFIX"
	printf 'deb http://archive.ubuntu.com/ubuntu noble main universe\n' \
		>/tmp/apt/etc/sources.list
	printf 'deb http://archive.ubuntu.com/ubuntu noble-updates main universe\n' \
		>>/tmp/apt/etc/sources.list
	# shellcheck disable=SC2086
	apt-get $APT_OPTS update >/dev/null
	(
		cd /tmp/gl
		# shellcheck disable=SC2086
		apt-get $APT_OPTS download \
			libgl1 libglx-mesa0 libglapi-mesa libgl1-mesa-dri mesa-libgallium \
			libegl1 libegl-mesa0 libgles2 libllvm20 libglvnd0 libglx0 \
			libgbm1 libsensors5 libpciaccess0 libdrm2 libdrm-amdgpu1 \
			libdrm-intel1 libxcb1 libxcb-glx0 libxcb-shm0 libxcb-sync1 \
			libxcb-present0 libxcb-xfixes0 libxcb-dri2-0 libxcb-dri3-0 \
			libxcb-randr0 libx11-6 libx11-xcb1 libxext6 libxxf86vm1 \
			libxau6 libxdmcp6 libxshmfence1 >/dev/null
		for deb in ./*.deb; do
			dpkg-deb -x "$deb" "$GL_PREFIX"
		done
	)
	rm -f /tmp/gl/*.deb
}

if ! ls "$LIBDIR"/libgallium*.so >/dev/null 2>&1; then
	if [ -e /usr/lib/x86_64-linux-gnu/libGL.so.1 ]; then
		echo "[pixels] using the system GL stack"
		LIBDIR=""
	else
		stage_mesa
	fi
fi

mkdir -p /tmp/px
if [ -n "$LIBDIR" ]; then
	LD_LIBRARY_PATH="$LIBDIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
	LIBGL_DRIVERS_PATH="$LIBDIR/dri"
	export LD_LIBRARY_PATH LIBGL_DRIVERS_PATH
fi
# llvmpipe: the CPU rasterizer. Slower than a GPU, identical output rules.
LIBGL_ALWAYS_SOFTWARE=1
GALLIUM_DRIVER=llvmpipe
export LIBGL_ALWAYS_SOFTWARE GALLIUM_DRIVER

# The frame size is an argument now: llvmpipe draws ~0.17 fps at 1280x720, so a
# look receipt at the game's own 800x450 glass costs a fifth of the time.
#   WIDTH=800 HEIGHT=450 sh scripts/probe_hud_pixels.sh
WIDTH="${WIDTH:-1280}"
HEIGHT="${HEIGHT:-720}"

cd "$REPO_ROOT"
exec xvfb-run -a -s "-screen 0 ${WIDTH}x${HEIGHT}x24 +extension GLX +render" \
	godot --path game --script res://tests/probe_hud_pixels.gd \
	--rendering-driver opengl3 --resolution "${WIDTH}x${HEIGHT}"
