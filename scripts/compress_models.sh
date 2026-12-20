#!/bin/sh
# compress_models.sh - meshopt-compress the shipped GLBs (LOSSLESS).
#
# The glTF meshes ride in the pck, and the web asset bill (#336) is the pck +
# wasm. Godot 4.7.2 REFUSES EXT_meshopt_compression and KHR_mesh_quantization
# ("required extension ... is not supported"), so the lane is:
#   --compress false            lossless weld/prune/dedup (no required ext)
#   --texture-compress webp     EXT_texture_webp (Godot imports it: .ctex
#                               from a .webp source, measured on a real GLB)
# Measured: player 797.96 -> 161.03 KB (5.0x); blacksmith 264.42 -> 65.04 KB.
#
# Usage:
#   sh scripts/compress_models.sh game/data/models/players/player_human_male.glb
#   sh scripts/compress_models.sh --all
#
# A compressed file is skipped on a re-run (the meshopt marker in the GLB
# means the tool would grow it, not shrink it).
set -eu
cd "$(dirname "$0")/.."

CLI="npx --yes @gltf-transform/cli"

compress_one() {
	file="$1"
	if grep -q 'EXT_meshopt_compression' "$file" 2>/dev/null; then
		echo "skip (already meshopt): $file"
		return 0
	fi
	# The sidecar is named from the input's stem, so the intermediate MUST be
	# <stem>.opt.glb: gltf-pipeline then finds <stem>.opt.bin next to it.
	tmp="${file%.glb}.opt.glb"
	before=$(wc -c < "$file")
	# Step 1: lossless weld/prune/dedup + WebP textures (Godot imports both).
	$CLI optimize "$file" "$tmp" --compress false --texture-compress webp >/dev/null
	# Step 2: re-pack as ONE self-contained GLB. optimize() leaves the binary
	# as an external .bin sidecar, and Godot answers "Binary file not found"
	# for a GLB whose sidecar is missing; gltf-pipeline embeds it.
	npx --yes gltf-pipeline -i "$tmp" -o "$file" >/dev/null 2>&1
	after=$(wc -c < "$file")
	rm -f "$tmp" "${tmp%.glb}.bin" "$file.meshopt.bin"
	printf '%s: %s -> %s bytes\n' "$file" "$before" "$after"
}

if [ "${1:-}" = "--all" ]; then
	find game/data/models -name '*.glb' | while read -r f; do compress_one "$f"; done
else
	if [ -z "${1:-}" ]; then
		echo "usage: $0 <file.glb> | --all" >&2
		exit 2
	fi
	compress_one "$1"
fi
