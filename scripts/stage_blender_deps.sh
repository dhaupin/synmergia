#!/bin/sh
# stage_blender_deps.sh -- make a Blender tarball runnable on a box with no
# system GL and NO SUDO.
#
# Why this exists next to `scripts/setup-dev.sh --with-blender`:
#   setup-dev.sh is the normal path -- it downloads Blender to a tools prefix
#   and asks apt (via sudo) for the system packages. On a container or a
#   sandbox without root there is no sudo, so Blender refuses to start with
#   "error while loading shared libraries: libX11.so.6" even though the
#   tarball is fine. This script fetches ONLY the shared libraries Blender
#   links (windowing + Mesa llvmpipe) into a directory you own, using apt's
#   download mode and `dpkg-deb -x` -- no install, no root, nothing touched
#   outside $BLENDER_DEPS.
#
# Usage:
#   sh scripts/stage_blender_deps.sh
#   BLENDER_DEPS=/some/prefix sh scripts/stage_blender_deps.sh
#   LD_LIBRARY_PATH="$BLENDER_DEPS/usr/lib/x86_64-linux-gnu" blender --version
#
# The script is idempotent: if libX11 and libGL are already staged it exits 0
# without touching the network. It refuses by name when it cannot do the job
# (no apt, no dpkg-deb, an unsupported distro layout) rather than half-staging
# a prefix that will fail later with a confusing linker error.
#
# Env:
#   BLENDER_DEPS  where the libraries go (default: ~/.cache/synmergia/blender-deps)
#   APT_SUITE     ubuntu suite to pull from (default: noble)
#
# Exit: 0 staged (or already present), 1 refused, 2 usage.
set -eu

DEPS="${BLENDER_DEPS:-$HOME/.cache/synmergia/blender-deps}"
APT_SUITE="${APT_SUITE:-noble}"
LIBDIR="$DEPS/usr/lib/x86_64-linux-gnu"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
	awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "$0"
	exit 0
fi

if [ -e "$DEPS" ] && [ ! -d "$DEPS" ]; then
	echo "[deps] REFUSED: BLENDER_DEPS points at a file, not a directory: $DEPS" >&2
	exit 1
fi

if [ -e "$LIBDIR/libX11.so.6" ] && [ -e "$LIBDIR/libGL.so.1" ]; then
	echo "[deps] already staged in $DEPS"
	echo "[deps] export LD_LIBRARY_PATH=$LIBDIR"
	exit 0
fi

command -v apt-get >/dev/null 2>&1 || {
	echo "[deps] REFUSED: apt-get not found -- this stager speaks Debian/Ubuntu" >&2
	echo "[deps] install the X/GL dev packages with your distro's manager instead" >&2
	exit 1
}
command -v dpkg-deb >/dev/null 2>&1 || {
	echo "[deps] REFUSED: dpkg-deb not found, cannot unpack the downloaded .debs" >&2
	exit 1
}
command -v curl >/dev/null 2>&1 || {
	echo "[deps] REFUSED: curl not found (apt needs it to fetch indexes)" >&2
	exit 1
}

# Everything apt writes (lists, archives, state) stays inside $DEPS so the
# caller's system is untouched and a later rm -rf $DEPS removes all of it.
APT_ROOT="$DEPS/.apt"
mkdir -p "$APT_ROOT/lists/partial" "$APT_ROOT/archives/partial" \
	"$APT_ROOT/state/partial" "$APT_ROOT/etc" "$APT_ROOT/debs" "$DEPS"
printf 'deb http://archive.ubuntu.com/ubuntu %s main universe\n' "$APT_SUITE" >"$APT_ROOT/etc/sources.list"
printf 'deb http://archive.ubuntu.com/ubuntu %s-updates main universe\n' "$APT_SUITE" >>"$APT_ROOT/etc/sources.list"

APT_OPTS="-o Dir::State=$APT_ROOT/state -o Dir::Cache=$APT_ROOT \
-o Dir::Cache::archives=$APT_ROOT/archives \
-o Dir::Cache::pkgcache=$APT_ROOT/pkgcache.bin \
-o Dir::Cache::srcpkgcache=$APT_ROOT/srcpkgcache.bin \
-o APT::Get::List-Cleanup=0 \
-o Dir::Etc::sourcelist=$APT_ROOT/etc/sources.list \
-o Dir::Etc::sourceparts=/dev/null -o Debug::NoLocking=1"

# apt on a rootless box cannot tidy the HOST's /var/cache/apt/archives and says
# so every run. That one line is filtered (and only that line); a real failure
# still prints its log tail and returns non-zero.
run_apt() {
	log="$APT_ROOT/apt.log"
	if ! apt-get $APT_OPTS "$@" >>"$log" 2>&1; then
		grep -v "cannot remove '/var/cache/apt/archives" "$log" | tail -20 >&2
		return 1
	fi
	grep -v "cannot remove '/var/cache/apt/archives" "$log" || true
}

echo "[deps] staging Blender's X/GL libraries into $DEPS"
# shellcheck disable=SC2086
run_apt update >/dev/null || {
	echo "[deps] REFUSED: apt index update failed (no network, or $APT_SUITE is not a suite this archive serves)" >&2
	exit 1
}

(
	cd "$APT_ROOT/debs"
	# The windowing stack (+ Mesa's software rasterizer, because the pipeline
	# never has a GPU) and the Unicode/python bits Blender links against.
	# shellcheck disable=SC2086
	run_apt download \
		libx11-6 libx11-xcb1 libxext6 libxxf86vm1 libxi6 libxrandr2 \
		libxinerama1 libxcursor1 libxfixes3 libxrender1 libsm6 libice6 \
		libxkbcommon0 libxkbcommon-x11-0 libxau6 libxdmcp6 libxshmfence1 \
		libxcb1 libxcb-glx0 libxcb-shm0 libxcb-sync1 libxcb-present0 \
		libxcb-xfixes0 libxcb-dri2-0 libxcb-dri3-0 libxcb-randr0 libxcb-keysyms1 \
		libglvnd0 libglx0 libgl1 libglx-mesa0 libglapi-mesa libgl1-mesa-dri \
		mesa-libgallium libegl1 libegl-mesa0 libgles2 libllvm20 libgbm1 \
		libdrm2 libsensors5 libpciaccess0 libzstd1 >/dev/null || {
		echo "[deps] REFUSED: apt could not download the library set" >&2
		exit 1
	}
	count=0
	for deb in ./*.deb; do
		[ -e "$deb" ] || continue
		dpkg-deb -x "$deb" "$DEPS"
		count=$((count + 1))
	done
	rm -f ./*.deb
	echo "[deps] unpacked $count package(s)"
)

[ -e "$LIBDIR/libX11.so.6" ] && [ -e "$LIBDIR/libGL.so.1" ] || {
	echo "[deps] REFUSED: staging finished but libX11/libGL are not in $LIBDIR" >&2
	exit 1
}
echo "[deps] staged $(ls "$LIBDIR" | wc -l) libraries"
echo "[deps] export LD_LIBRARY_PATH=$LIBDIR"
