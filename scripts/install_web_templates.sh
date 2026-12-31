#!/bin/sh
# install_web_templates.sh -- make the pinned Web export templates present.
#
# The templates are ~800 MB and cached by the workflow; this script is the ONE
# owner of the download + flatten, so web-ci.yml (path-gated export) and
# ci-nightly.yml (unconditional export) cannot drift apart.
#
# Idempotent: exits 0 at once when the Web template is already unpacked.
# Honours GODOT_VERSION (default 4.7.2, the pin in the Dockerfile).
set -eu

GODOT_VERSION="${GODOT_VERSION:-4.7.2}"
TEMPLATES_DIR="${TEMPLATES_DIR:-${GODOT_VERSION}.stable}"
DEST="${HOME}/.local/share/godot/export_templates/${TEMPLATES_DIR}"

if [ -f "${DEST}/web_release.zip" ]; then
	echo "[templates] web templates already present: ${DEST}"
	exit 0
fi

mkdir -p "${DEST}"
tmp="$(mktemp -d)"
echo "[templates] downloading Godot ${GODOT_VERSION} export templates (~800 MB)..."
curl -fsSL "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_export_templates.tpz" \
	-o "${tmp}/templates.tpz"
unzip -q "${tmp}/templates.tpz" -d "${tmp}/unpacked"
# The tpz nests a templates/ dir; flatten into the version dir the engine
# looks up by its own version string.
if [ -d "${tmp}/unpacked/templates" ]; then
	mv "${tmp}/unpacked/templates/"* "${DEST}/"
else
	mv "${tmp}/unpacked/"* "${DEST}/"
fi
rm -rf "${tmp}"
[ -f "${DEST}/web_release.zip" ] || {
	echo "[templates] ERROR: ${DEST}/web_release.zip missing after unpack" >&2
	exit 1
}
echo "[templates] web templates -> ${DEST}"
