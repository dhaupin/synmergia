#!/bin/sh
# gl_stage.sh -- the ONE software-GPU + display staging for a native frame.
#
# SOURCE this (do not run it). It exports the environment a renderer needs on a
# machine with no GPU, and wraps a command in a throwaway X display. The two
# callers are scripts/play_native.sh (the live client + agent door) and
# scripts/shot_scene.sh (frames for a visual PR); a third copy of this staging
# would drift the way the terrain skins did.
#
#   . scripts/gl_stage.sh
#   gl_stage_env 1280 720          # stage what is missing, export the driver
#   gl_stage_run 1280 720 godot --path game/ ...
#
# Why Vulkan by default: a bare Xvfb (the usual CI/dev display) has NO GLX --
# it has no `-modulepath` flag and its module directory is a root path -- so
# `--rendering-driver opengl3` dies in EGL init. Mesa's software Vulkan driver
# (lavapipe) needs no X extension at all. RENDERER=opengl3 is for a host whose
# X server really has GLX.
#
# The host may have neither a GPU nor an X server nor root (this sandbox has
# none of the three): both halves are staged by apt-downloading the packages
# into $GL_PREFIX and extracting them, which needs no dpkg lock.

GL_STAGE_W=${GL_STAGE_W:-800}
GL_STAGE_H=${GL_STAGE_H:-450}
GL_PREFIX="${GL_PREFIX:-/tmp/play-gl/root}"
GL_LIBDIR="$GL_PREFIX/usr/lib/x86_64-linux-gnu"
GL_VULKAN_ICD="$GL_PREFIX/usr/share/vulkan/icd.d/lvp_icd.json"
GL_APT_OPTS="-o Dir::State=/tmp/apt/state -o Dir::Cache=/tmp/apt
-o Dir::Cache::archives=/tmp/apt/archives
-o Dir::Etc::sourcelist=/tmp/apt/etc/sources.list
-o Dir::Etc::sourceparts=/tmp/apt/etc/sources.list.d
-o Debug::NoLocking=1"

## The host's OWN sources, copied where apt may read them without root. Hardcoding
## an Ubuntu suite here was wrong twice over: this host is Debian trixie, and a
## suite that does not match the host links binaries against a glibc it has not
## got.
gl_stage_apt_init() {
mkdir -p /tmp/apt/lists /tmp/apt/archives/partial /tmp/apt/state/partial \
/tmp/apt/etc/sources.list.d "$GL_PREFIX"
: >/tmp/apt/etc/sources.list
cp /etc/apt/sources.list /tmp/apt/etc/sources.list 2>/dev/null || true
cp /etc/apt/sources.list.d/*.sources /etc/apt/sources.list.d/*.list \
/tmp/apt/etc/sources.list.d/ 2>/dev/null || true
# shellcheck disable=SC2086
apt-get $GL_APT_OPTS update >/dev/null
}

# gl_stage_debs <workdir> <package...> -- apt prints each package's URL and we
# fetch and extract it: no dpkg lock, no root, no install. One package per
# query, because a single unknown NAME (libllvm20 is trixie's libllvm19) makes
# apt resolve nothing at all for the whole call.
gl_stage_debs() {
_dir=$1
shift
mkdir -p "$_dir"
: >"$_dir/urls.txt"
for _pkg in "$@"; do
# shellcheck disable=SC2086
apt-get $GL_APT_OPTS install --print-uris -y --no-install-recommends \
"$_pkg" 2>/dev/null |
sed -n "s/^'\([^']*\)'.*/\1/p" >>"$_dir/urls.txt" ||
echo "[gl] no package named $_pkg here" >&2
done
sort -u -o "$_dir/urls.txt" "$_dir/urls.txt"
[ -s "$_dir/urls.txt" ] || { echo "[gl] apt resolved no package for: $*" >&2; return 1; }
while read -r _url; do
_name=${_url##*/}
curl -fsSL "$_url" -o "$_dir/$_name" || return 1
dpkg-deb -x "$_dir/$_name" "$GL_PREFIX" || return 1
done <"$_dir/urls.txt"
rm -f "$_dir"/*.deb "$_dir/urls.txt"
}

gl_stage_mesa() {
echo "[gl] no software Vulkan here; staging Mesa (lavapipe) into $GL_PREFIX" >&2
gl_stage_apt_init
# mesa-vulkan-drivers carries the lavapipe ICD (what a headless X display
# needs, no GLX); libvulkan1 is the loader; libgl1-mesa-dri is the GL half so
# RENDERER=opengl3 also works on a host that has GLX. Their own dependencies
# (libc, libdrm, libxcb) are the host's, which is why only these three are
# fetched -- and why a hand-written list of 25 sonames was the wrong shape.
gl_stage_debs /tmp/play-gl \
mesa-vulkan-drivers libvulkan1 libgl1-mesa-dri libglx-mesa0 libegl-mesa0
}

## gl_stage_env [W] [H] -- stage what is missing and export the driver choice.
gl_stage_env() {
	GL_STAGE_W=${1:-$GL_STAGE_W}
	GL_STAGE_H=${2:-$GL_STAGE_H}
	if [ ! -f "$GL_VULKAN_ICD" ]; then
		if [ -f /usr/share/vulkan/icd.d/lvp_icd.json ]; then
			echo "[gl] using the system Vulkan stack" >&2
			GL_LIBDIR=""
			GL_VULKAN_ICD="/usr/share/vulkan/icd.d/lvp_icd.json"
		else
			gl_stage_mesa
		fi
	fi
	if [ -n "$GL_LIBDIR" ]; then
		LD_LIBRARY_PATH="$GL_LIBDIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
		export LD_LIBRARY_PATH
	fi
	if [ -z "${RENDERER:-}" ]; then
		if [ -f "$GL_VULKAN_ICD" ]; then
			RENDERER=vulkan
		else
			RENDERER=opengl3
		fi
	fi
	export RENDERER
	if [ "$RENDERER" = vulkan ]; then
		VK_ICD_FILENAMES="$GL_VULKAN_ICD"
		VK_DRIVER_FILES="$GL_VULKAN_ICD"
		export VK_ICD_FILENAMES VK_DRIVER_FILES
	fi
	# llvmpipe: the CPU rasteriser. Slower than a GPU, identical output rules.
	LIBGL_ALWAYS_SOFTWARE=1
	GALLIUM_DRIVER=llvmpipe
	export LIBGL_ALWAYS_SOFTWARE GALLIUM_DRIVER
	echo "[gl] renderer=$RENDERER screen=${GL_STAGE_W}x${GL_STAGE_H}" >&2
}

## gl_stage_xvfb -- the X server itself, staged when the host has none.
## Sets GL_XVFB to the binary (empty when xvfb-run will supply one).
gl_stage_xvfb() {
	if command -v xvfb-run >/dev/null 2>&1; then
		GL_XVFB=""
	elif command -v Xvfb >/dev/null 2>&1; then
		GL_XVFB=$(command -v Xvfb)
	else
		if [ ! -x "$GL_PREFIX/usr/bin/Xvfb" ]; then
			echo "[gl] no Xvfb here; staging it into $GL_PREFIX" >&2
			gl_stage_apt_init
			gl_stage_debs /tmp/play-xvfb \
				xvfb xserver-common xkb-data x11-xkb-utils \
				libxfont2 libpixman-1-0 libfontenc1 libunwind8 \
				libbsd0 libmd0 libtirpc3 libtirpc-common libnsl2 \
				libnss-nis libnss-nisplus
		fi
		GL_XVFB="$GL_PREFIX/usr/bin/Xvfb"
	fi
	# The server runs `XKB_BIN_DIR + "xkbcomp"` as an ABSOLUTE path, and on a host
	# with no /usr/bin/xkbcomp (this sandbox) that keymap compile is a FATAL
	# startup error. The dir is a compile-time string in the binary, so the one
	# fix that needs no root is to repoint that string: /tmp/b is shorter than
	# /usr/bin, the tail is NUL padding, and the real binary is left alone.
	if [ ! -x /usr/bin/xkbcomp ] && [ -x "$GL_PREFIX/usr/bin/xkbcomp" ] &&
		[ -x "$GL_XVFB" ]; then
		if [ ! -x "$GL_PREFIX/usr/bin/Xvfb-xkb" ]; then
			mkdir -p /tmp/b
			ln -sf "$GL_PREFIX/usr/bin/xkbcomp" /tmp/b/xkbcomp
			python3 - "$GL_XVFB" "$GL_PREFIX/usr/bin/Xvfb-xkb" <<'PATCH'
import sys

src, dst = sys.argv[1], sys.argv[2]
blob = open(src, "rb").read()
old, new = b"/usr/bin\x00", b"/tmp/b\x00\x00\x00"
if old not in blob:
    raise SystemExit("[gl] the Xvfb binary carries no /usr/bin xkb dir to repoint")
open(dst, "wb").write(blob.replace(old, new, 1))
PATCH
			chmod +x "$GL_PREFIX/usr/bin/Xvfb-xkb"
			echo "[gl] Xvfb repointed at /tmp/b/xkbcomp (no /usr/bin/xkbcomp here)" >&2
		fi
		GL_XVFB="$GL_PREFIX/usr/bin/Xvfb-xkb"
	fi
	export GL_XVFB
}

## gl_stage_run W H <command...> -- run a command on a throwaway X display.
gl_stage_run() {
	_w=$1
	_h=$2
	shift 2
	if command -v xvfb-run >/dev/null 2>&1; then
		exec xvfb-run -a -s "-screen 0 ${_w}x${_h}x24" "$@"
	fi
	# A host with Xvfb but no xvfb-run wrapper (this sandbox's rootless stage):
	# start the server ourselves and keep it alive for the command's lifetime.
	gl_stage_xvfb
	XVFB_BIN=${XVFB_BIN:-$GL_XVFB}
	XVFB_DISPLAY=${XVFB_DISPLAY:-99}
	"$XVFB_BIN" ":$XVFB_DISPLAY" -screen 0 "${_w}x${_h}x24" -nolisten tcp \
		>/tmp/gl-xvfb.log 2>&1 &
	_xvfb_pid=$!
	trap 'kill "$_xvfb_pid" 2>/dev/null' EXIT INT TERM
	sleep 1
	DISPLAY=":$XVFB_DISPLAY" "$@"
}
