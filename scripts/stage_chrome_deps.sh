#!/bin/sh
# stage_chrome_deps.sh -- make a downloaded chromium runnable on a box with
# NO SUDO.
#
# Why this exists: playwright-core can fetch chromium into ~/.cache, but the
# sandbox has no root and no X/sound/DBus libraries, so the binary dies on
# "error while loading shared libraries: libglib-2.0.so.0" before it can draw
# a frame. `scripts/stage_blender_deps.sh` solved the same problem for Blender;
# this is the chromium set (window system, accessibility bridge, NSS, ALSA).
#
# No install, no root, nothing touched outside $CHROME_DEPS: apt downloads into
# a directory you own and `dpkg-deb -x` unpacks it there.
#
# Usage:
#   sh scripts/stage_chrome_deps.sh
#   CHROME_DEPS=/some/prefix sh scripts/stage_chrome_deps.sh
#   LD_LIBRARY_PATH="$CHROME_DEPS/usr/lib/x86_64-linux-gnu" \
#     node scripts/agent_play/play.mjs start
#
# Idempotent: if libnss3 and libglib are already staged it exits 0 without
# touching the network. Refuses by name when it cannot do the job.
#
# Env:
#   CHROME_DEPS  where the libraries go (default: ~/.cache/synmergia/chrome-deps)
#   APT_SUITE    ubuntu suite to pull from (default: noble)
#
# Exit: 0 staged (or already present), 1 refused, 2 usage.
set -eu

DEPS="${CHROME_DEPS:-$HOME/.cache/synmergia/chrome-deps}"
APT_SUITE="${APT_SUITE:-noble}"
LIBDIR="$DEPS/usr/lib/x86_64-linux-gnu"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
	awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "$0"
	exit 0
fi

if [ -e "$DEPS" ] && [ ! -d "$DEPS" ]; then
	echo "[chrome-deps] REFUSED: CHROME_DEPS points at a file, not a directory: $DEPS" >&2
	exit 1
fi

if [ -e "$LIBDIR/libnss3.so" ] && [ -e "$LIBDIR/libglib-2.0.so.0" ] \
	&& [ -e "$DEPS/etc/fonts/synmergia-fonts.conf" ]; then
	echo "[chrome-deps] already staged in $DEPS"
	echo "[chrome-deps] export LD_LIBRARY_PATH=$LIBDIR"
	echo "[chrome-deps] export FONTCONFIG_FILE=$DEPS/etc/fonts/synmergia-fonts.conf"
	exit 0
fi

for tool in apt-get dpkg-deb curl; do
	command -v "$tool" >/dev/null 2>&1 || {
		echo "[chrome-deps] REFUSED: $tool not found -- this stager speaks Debian/Ubuntu" >&2
		exit 1
	}
done

# Everything apt writes stays inside $DEPS.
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

run_apt() {
	log="$APT_ROOT/apt.log"
	if ! apt-get $APT_OPTS "$@" >>"$log" 2>&1; then
		grep -v "cannot remove '/var/cache/apt/archives" "$log" | tail -20 >&2
		return 1
	fi
	grep -v "cannot remove '/var/cache/apt/archives" "$log" || true
}

echo "[chrome-deps] staging chromium's system libraries into $DEPS"
# shellcheck disable=SC2086
run_apt update >/dev/null || {
	echo "[chrome-deps] REFUSED: apt index update failed (no network, or $APT_SUITE is not a suite this archive serves)" >&2
	exit 1
}

(
	cd "$APT_ROOT/debs"
	# ldd on chrome-headless-shell names exactly these families: glib/gio,
	# NSS/PR, DBus, ATK/AT-SPI, the X11 set, GBM/DRM, ALSA, xkbcommon.
	# shellcheck disable=SC2086
	run_apt download \
		libglib2.0-0t64 libnss3 libnspr4 libdbus-1-3 \
		libatk1.0-0t64 libatk-bridge2.0-0t64 libatspi2.0-0t64 \
		libx11-6 libxext6 libxcomposite1 libxdamage1 libxfixes3 \
		libxrandr2 libxrender1 libxau6 libxdmcp6 libxi6 libxcb1 \
		libxkbcommon0 libgbm1 libdrm2 libasound2t64 \
		libfontconfig1 libfreetype6 fontconfig-config fonts-dejavu-core >/dev/null || {
		echo "[chrome-deps] REFUSED: apt could not download the library set" >&2
		exit 1
	}
	count=0
	for deb in ./*.deb; do
		[ -e "$deb" ] || continue
		dpkg-deb -x "$deb" "$DEPS"
		count=$((count + 1))
	done
	rm -f ./*.deb
	echo "[chrome-deps] unpacked $count package(s)"
)

[ -e "$LIBDIR/libnss3.so" ] && [ -e "$LIBDIR/libglib-2.0.so.0" ] || {
	echo "[chrome-deps] REFUSED: staging finished but libnss3/libglib are not in $LIBDIR" >&2
	exit 1
}

# Chromium FATALs on "SkFontMgr_FontConfigInterface ... Not implemented" when
# fontconfig has no config file, and this box has no /etc/fonts at all. Point
# fontconfig at the staged tree (and the staged DejaVu fonts) by name.
FONTCONF="$DEPS/etc/fonts/synmergia-fonts.conf"
mkdir -p "$DEPS/etc/fonts" "$DEPS/.fontcache"
cat >"$FONTCONF" <<EOF
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
	<dir>$DEPS/usr/share/fonts</dir>
	<cachedir>$DEPS/.fontcache</cachedir>
</fontconfig>
EOF
[ -n "$(ls "$DEPS/usr/share/fonts/truetype" 2>/dev/null)" ] || {
	echo "[chrome-deps] REFUSED: no fonts landed under $DEPS/usr/share/fonts/truetype -- chromium cannot start without one" >&2
	exit 1
}
echo "[chrome-deps] staged $(ls "$LIBDIR" | wc -l) libraries and $(find "$DEPS/usr/share/fonts" -name '*.ttf' | wc -l) fonts"
echo "[chrome-deps] export LD_LIBRARY_PATH=$LIBDIR"
echo "[chrome-deps] export FONTCONFIG_FILE=$FONTCONF"
