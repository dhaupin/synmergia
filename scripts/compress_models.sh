#!/bin/sh
# compress_models.sh - meshopt-compress the shipped GLBs (LOSSLESS).
#
# The glTF meshes ride in the pck, and the web asset bill (#336) is the pck +
# wasm. Godot 4.7.2 REFUSES EXT_meshopt_compression and KHR_mesh_quantization
# ("required extension ... is not supported"), so the lane is:
#   --compress false            lossless weld/prune/dedup (no required ext)
#   --texture-compress webp     EXT_texture_webp (Godot imports it: .ctex
#                               from a .webp source, measured on a real GLB)
#   --palette false             keep the authored material names. The default
#                               palette pass merges materials into a
#                               PaletteMaterialNNN atlas and bakes vertex
#                               colours into a texture; the game reads the
#                               authored names (BodyFinish.is_dress_cloth,
#                               the model probes), so it broke NPC dress and
#                               every *_model probe. On the elder it was also
#                               larger (81.0 KB vs 75.5 KB).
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
	# optimize() writes ONE self-contained GLB: buffer AND textures embedded.
	# No gltf-pipeline pass: re-embedding a self-contained GLB is what produced
	# valid=false in Godot's import.
	#
	# SIZE GUARD: --texture-compress webp only helps a texture-heavy model; on
	# the gear props (small, already-optimized textures) it RE-ENCODES them
	# larger, so a blind --all run grew the pack 5.7 MB -> 7.3 MB. Run a
	# lossless pass and a lossless+webp pass, keep whichever is smallest, and
	# never replace the original when neither wins.
	before=$(wc -c < "$file")
	best="$file"
	best_size="$before"
	base="${file%.glb}"
	lossless="${base}.lossless.glb"
	webp="${base}.webp.glb"
	$CLI optimize "$file" "$lossless" --compress false --palette false >/dev/null 2>&1 || true
	if [ -f "$lossless" ]; then
		s=$(wc -c < "$lossless")
		if [ "$s" -lt "$best_size" ]; then best="$lossless"; best_size="$s"; fi
	fi
	$CLI optimize "$file" "$webp" --compress false --texture-compress webp --palette false >/dev/null 2>&1 || true
	if [ -f "$webp" ]; then
		s=$(wc -c < "$webp")
		if [ "$s" -lt "$best_size" ]; then best="$webp"; best_size="$s"; fi
	fi
	if [ "$best" != "$file" ]; then
		mv "$best" "$file"
		printf '%s: %s -> %s bytes\n' "$file" "$before" "$best_size"
	else
		echo "keep (no pass beat it): $file ($before bytes)"
	fi
	rm -f "$lossless" "$webp" "${base}.opt.bin" "$file.meshopt.bin"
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
