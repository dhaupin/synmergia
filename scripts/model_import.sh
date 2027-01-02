#!/bin/sh
# model_import.sh -- the ONE door a new model goes through (#195).
#
# The pipeline was proven but manual: generate, export, import, then write a
# ModelData record by hand -- and the record (or the import settings) is
# what a next agent forgets. This script makes the whole step one command
# and REFUSES rather than guessing when the id does not match the filename,
# because "the filename IS the registry id" is the rule the record exists to
# enforce (labs/prd-models.md).
#
# Usage:
#   sh scripts/model_import.sh <asset.glb|asset.blend> <id> <family> [--clips idle,walk] [--scale N]
#                               [--kind N] [--source PATH] [--generator STR] [--display NAME] [--check]
#
#   <family>  a directory under game/data/models/ (enemies, npcs, players, gear, ...)
#   --kind    ModelData.Kind: 0 ACTOR (default), 1 PROP, 2 BLOCK. GEAR IS PROP
#             (kind 1) -- editing kind by hand after the door is exactly the
#             drift this option removes.
#   --source  the authored source beside the art tree (`game/data/art/src/<id>/
#             <id>.sculta`); the art families assert it, so it is recorded
#   --generator  the tool that made the mesh (`sculta 0.6.0 (...)`); default is
#             this script. The gear probe refuses a sculta model whose
#             provenance does not name its generator.
#   --display the player-facing name; default is the id
#   --clips   comma-separated clip names; each maps to itself in the record
#   --scale   the body scale the record carries (default 1.0). This is the ONE
#             place a resolved model's size lives: enemy.gd::_body_scale()
#             returns model.scale and DROPS the enemy's authored scale once a
#             record resolves, so an enemy authored at 2.2 must be imported
#             with --scale 2.2 or its boss body renders at 1.0.
#   --check   validate the existing record only; change nothing
#
# Env:
#   BLENDER   path to the blender binary (needed only for a .blend source)
#
# Exit: 0 landed/valid, 1 validation FAILED, 2 refused (bad invocation).
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
MODELS_DIR="$ROOT_DIR/game/data/models"

usage() {
	        echo "usage: sh scripts/model_import.sh <asset.glb|asset.blend> <id> <family> [--clips a,b] [--scale N] [--kind N] [--source PATH] [--generator STR] [--display NAME] [--check]" >&2
	exit 2
}

SRC=""
ID=""
FAMILY=""
CLIPS=""
SCALE="1.0"
KIND=""
SOURCE=""
GENERATOR=""
DISPLAY=""
CHECK="0"
SKIP="0"
for arg in "$@"; do
	# The documented space forms (`--clips idle,walk`, `--scale 1.7`) carry a
	# VALUE. Without this skip the value fell through to the positional
	# branch and every such call refused as "unexpected extra argument".
	if [ "$SKIP" = "1" ]; then SKIP="0"; continue; fi
	case "$arg" in
		--check) CHECK="1" ;;
		--clips|--scale|--kind|--source|--generator|--display) SKIP="1" ;;
		--clips=*) CLIPS="${arg#--clips=}" ;;
		--scale=*) SCALE="${arg#--scale=}" ;;
		--kind=*) KIND="${arg#--kind=}" ;;
		--source=*) SOURCE="${arg#--source=}" ;;
		--generator=*) GENERATOR="${arg#--generator=}" ;;
		--display=*) DISPLAY="${arg#--display=}" ;;
		-*) echo "[import] REFUSED: unknown option '$arg'" >&2; usage ;;
		*)
			if [ -z "$SRC" ]; then SRC="$arg"
			elif [ -z "$ID" ]; then ID="$arg"
			elif [ -z "$FAMILY" ]; then FAMILY="$arg"
			else echo "[import] REFUSED: unexpected extra argument '$arg'" >&2; usage
			fi
			;;
	esac
done
# support the space forms (`--clips idle,walk`, `--scale 1.7`, ...)
prev=""
for arg in "$@"; do
	if [ "$prev" = "--clips" ]; then CLIPS="$arg"; fi
	if [ "$prev" = "--scale" ]; then SCALE="$arg"; fi
	if [ "$prev" = "--kind" ]; then KIND="$arg"; fi
	if [ "$prev" = "--source" ]; then SOURCE="$arg"; fi
	if [ "$prev" = "--generator" ]; then GENERATOR="$arg"; fi
	if [ "$prev" = "--display" ]; then DISPLAY="$arg"; fi
	prev="$arg"
done
[ -n "$SRC" ] && [ -n "$ID" ] && [ -n "$FAMILY" ] || usage
[ -f "$SRC" ] || { echo "[import] REFUSED: no such asset: $SRC" >&2; exit 2; }
# A scale of 0 or a word is refused here, not written into a record: the
# runtime reads it as the body size and a bad one is a silent giant or a
# body that vanishes.
case "$SCALE" in
	''|*[!0-9.]*|0|0.0|.) echo "[import] REFUSED: --scale must be a positive number (got '$SCALE')" >&2; exit 2 ;;
esac
# kind is a closed enum (ModelData.Kind): a wrong one is a record the runtime
# reads as an actor and a gun-sized prop drawn at body scale.
case "$KIND" in
	'') ;;
	0|1|2) ;;
	*) echo "[import] REFUSED: --kind must be 0 (ACTOR), 1 (PROP) or 2 (BLOCK), got '$KIND'" >&2; exit 2 ;;
esac
# A named source must EXIST: the record promises the authored file sits beside
# the art tree, and the art families read that promise back.
if [ -n "$SOURCE" ] && [ ! -f "$ROOT_DIR/$SOURCE" ]; then
	echo "[import] REFUSED: --source '$SOURCE' does not exist (path is repo-relative)" >&2
	exit 2
fi

# THE ID RULE: the asset's basename (without extension) IS the record id.
BASE="$(basename -- "$SRC")"
STEM="${BASE%.*}"
EXT="${BASE##*.}"
if [ "$STEM" != "$ID" ]; then
	echo "[import] REFUSED: id '$ID' does not match the filename '$BASE'" >&2
	echo "[import] the filename IS the registry id -- rename the asset or fix the id (prd-models sec 2)" >&2
	exit 2
fi
case "$EXT" in
	glb|blend) ;;
	*) echo "[import] REFUSED: '$BASE' is not a .glb or .blend" >&2; exit 2 ;;
esac

DEST_DIR="$MODELS_DIR/$FAMILY"
DEST_GLB="$DEST_DIR/$ID.glb"
RECORD="$DEST_DIR/$ID.tres"
ASSET_PATH="res://data/models/$FAMILY/$ID.glb"

# 1) the asset
if [ "$CHECK" = "1" ]; then
	[ -f "$DEST_GLB" ] || { echo "[import] FAIL: no asset at $DEST_GLB" >&2; exit 1; }
	echo "[import] asset present: ${DEST_GLB#$ROOT_DIR/}"
elif [ "$EXT" = "glb" ]; then
	mkdir -p "$DEST_DIR"
	if [ "$SRC" -ef "$DEST_GLB" ]; then
		# Re-running the door on an asset that is already landed: cp refuses a
		# self-copy, so the idempotent path has to say so instead of failing.
		echo "[import] asset already landed: ${DEST_GLB#$ROOT_DIR/}"
	else
		cp "$SRC" "$DEST_GLB"
		echo "[import] copied $(basename "$SRC") -> ${DEST_GLB#$ROOT_DIR/}"
	fi
else
	# .blend: one export, no scene edits, through the installed Blender.
	BLENDER="${BLENDER:-}"
	if [ -z "$BLENDER" ]; then
		BLENDER="$(command -v blender || true)"
	fi
	if [ -z "$BLENDER" ]; then
		echo "[import] REFUSED: a .blend source needs BLENDER (or blender on PATH)" >&2
		exit 2
	fi
	mkdir -p "$DEST_DIR"
	"$BLENDER" --background --factory-startup "$SRC" \
		--python-expr "import bpy; bpy.ops.export_scene.gltf(filepath=r'$DEST_GLB', export_format='GLB')" \
		>/tmp/model_import_blender.log 2>&1 \
		|| { echo "[import] FAIL: blender export failed (see /tmp/model_import_blender.log)" >&2; exit 1; }
	echo "[import] exported $(basename "$SRC") -> ${DEST_GLB#$ROOT_DIR/}"
fi

# 2) the record (one writer; a mismatch is reported, never silently rewritten)
want_clips() {
	if [ -n "$CLIPS" ]; then
		out=""
		old_ifs="$IFS"; IFS=','
		for c in $CLIPS; do
			[ -n "$out" ] && out="$out, "
			out="$out\"$c\": \"$c\""
		done
		IFS="$old_ifs"
		printf '%s' "$out"
	fi
}

if [ "$CHECK" = "1" ]; then
	[ -f "$RECORD" ] || { echo "[import] FAIL: no record at ${RECORD#$ROOT_DIR/}" >&2; exit 1; }
	bad=0
	grep -q "^id = \"$ID\"$" "$RECORD" || { echo "[import] DIFF: id is not '$ID'"; bad=1; }
	grep -q "^asset_path = \"$ASSET_PATH\"$" "$RECORD" || { echo "[import] DIFF: asset_path is not '$ASSET_PATH'"; bad=1; }
	grep -q '^license = ' "$RECORD" || { echo "[import] DIFF: provenance (license) is missing"; bad=1; }
	if [ -n "$CLIPS" ]; then
		want="$(want_clips)"
		grep -q "^animation_clips = {$want}$" "$RECORD" || { echo "[import] DIFF: animation_clips is not {$want}"; bad=1; }
	fi
	grep -q "^scale = $SCALE$" "$RECORD" || { echo "[import] DIFF: scale is not $SCALE"; bad=1; }
	if [ -n "$KIND" ]; then
		grep -q "^kind = $KIND$" "$RECORD" || { echo "[import] DIFF: kind is not $KIND"; bad=1; }
	fi
	if [ -n "$SOURCE" ]; then
		grep -q "^source_path = \"$SOURCE\"$" "$RECORD" || { echo "[import] DIFF: source_path is not '$SOURCE'"; bad=1; }
	fi
	if [ -n "$GENERATOR" ]; then
		grep -q "^generator = \"$GENERATOR\"$" "$RECORD" || { echo "[import] DIFF: generator is not '$GENERATOR'"; bad=1; }
	fi
	if [ -n "$DISPLAY" ]; then
		grep -q "^display_name = \"$DISPLAY\"$" "$RECORD" || { echo "[import] DIFF: display_name is not '$DISPLAY'"; bad=1; }
	fi
	if [ "$bad" = "0" ]; then
		echo "[import] OK: record matches (${RECORD#$ROOT_DIR/})"
		exit 0
	fi
	exit 1
fi

	if [ -f "$RECORD" ]; then
	echo "[import] record exists; validating instead of rewriting (${RECORD#$ROOT_DIR/})"
	exec sh "$0" "$SRC" "$ID" "$FAMILY" --check ${CLIPS:+--clips "$CLIPS"} --scale "$SCALE" \
		${KIND:+--kind "$KIND"} ${SOURCE:+--source "$SOURCE"} \
		${GENERATOR:+--generator "$GENERATOR"} ${DISPLAY:+--display "$DISPLAY"}
fi

mkdir -p "$DEST_DIR"
{
	echo '[gd_resource type="Resource" script_class="ModelData" load_steps=2 format=3]'
	echo ''
	echo '[ext_resource type="Script" path="res://core/schemas/model_data.gd" id="1"]'
	echo ''
	echo '[resource]'
	echo 'script = ExtResource("1")'
	echo "id = \"$ID\""
	echo "display_name = \"${DISPLAY:-$ID}\""
	echo "kind = ${KIND:-0}"
	echo "asset_path = \"$ASSET_PATH\""
	echo "scale = $SCALE"
	if [ -n "$CLIPS" ]; then echo "animation_clips = {$(want_clips)}"; fi
	if [ -n "$SOURCE" ]; then echo "source_path = \"$SOURCE\""; fi
	echo "generator = \"${GENERATOR:-scripts/model_import.sh}\""
	echo 'license = "MIT"'
} >"$RECORD"
echo "[import] wrote ${RECORD#$ROOT_DIR/}"
echo "[import] next: godot --headless --path game --import   (refresh the import cache)"
echo "[import] then: test_data_naming_lint and the family's model probe"
