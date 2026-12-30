#!/bin/sh
# mesh_prod_shard_project.sh -- stage a production game/ mesh-shard project
# (T151-SYN-16B6T round 10).
#
# The full production project boots 114 autoloads and ~902 resources (~287 MB
# RSS local), but the mesh shard transport path only uses GameLog,
# CoordinatorService, GameConfig, AppFirewall and NetworkManager. This script
# stages a project rooted at the real game/ tree (symlinks to every entry,
# copied project.godot, symlinked .godot cache) with an override.cfg that
# keeps those five production autoloads real, maps the client hooks the kept
# real scripts name (ChatService, InputManager, InteractionLayer,
# LoginService, NotificationService, TickService) to minimal stubs, and
# replaces every other autoload in project.godot with stub_noop.gd. The
# autoload rows always come from the real game/project.godot, so the profile
# stays in step when the project adds or renames autoloads.
#
# The policy and drift check live in scripts/check_mesh_prod_profile.py; run
#   python3 scripts/check_mesh_prod_profile.py
# after any autoload or real transport script change to verify the staged
# project against the real project and boot it headlessly.
#
# Usage:
#   sh scripts/mesh_prod_shard_project.sh <outdir>
#
# Environment:
#   MESH_PROD_KEEP_TICK=1  keep the real TickService instead of its stub
#                          (diagnostic override; default trims it).
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GAME_DIR="$ROOT_DIR/game"
PROJECT_FILE="$GAME_DIR/project.godot"
KEEP_TICK=${MESH_PROD_KEEP_TICK:-0}

if [ "$#" -ne 1 ]; then
	echo "usage: sh scripts/mesh_prod_shard_project.sh <outdir>" >&2
	exit 2
fi
OUT_DIR=$1
case "$OUT_DIR" in
	""|"/"|"."|"..")
		echo "REFUSED: bad output directory '$OUT_DIR'" >&2
		exit 2
		;;
esac
if [ ! -f "$PROJECT_FILE" ]; then
	echo "REFUSED: missing $PROJECT_FILE" >&2
	exit 1
fi
if [ ! -d "$GAME_DIR/.godot" ]; then
	echo "REFUSED: missing $GAME_DIR/.godot; run godot --headless --path game --import once" >&2
	exit 1
fi
if [ "$KEEP_TICK" != "0" ] && [ "$KEEP_TICK" != "1" ]; then
	echo "REFUSED: MESH_PROD_KEEP_TICK must be 0 or 1 (got '$KEEP_TICK')" >&2
	exit 2
fi

# Fresh staging directory (safe: validated non-root non-empty path above).
rm -rf -- "$OUT_DIR"
mkdir -p -- "$OUT_DIR"

# Symlink every top-level game/ entry except project.godot and .godot.
for entry in "$GAME_DIR"/* "$GAME_DIR"/.[!.]* "$GAME_DIR"/..?*; do
	[ -e "$entry" ] || [ -L "$entry" ] || continue
	base=$(basename -- "$entry")
	case "$base" in
		project.godot|.godot) continue ;;
	esac
	ln -s -- "$entry" "$OUT_DIR/$base"
done

# Copy the production project settings and share the import/class cache.
cp -- "$PROJECT_FILE" "$OUT_DIR/project.godot"
ln -s -- "$GAME_DIR/.godot" "$OUT_DIR/.godot"
ln -s -- "$ROOT_DIR/srv" "$OUT_DIR/srv"

# Build override.cfg through the shared policy in check_mesh_prod_profile.py:
# keep the five real transport autoloads, map the client hooks to minimal
# stubs, and replace every other project autoload with stub_noop.gd.
COUNTS=$(python3 "$ROOT_DIR/scripts/check_mesh_prod_profile.py" stage \
	"$PROJECT_FILE" "$OUT_DIR/override.cfg" "$KEEP_TICK" \
	"$ROOT_DIR/srv/scale_shard" "$GAME_DIR") || exit 1
set -- $COUNTS
TOTAL_AUTOLOADS=$1
REAL_AUTOLOADS=$2
STUB_AUTOLOADS=$3
echo "[mesh-prod-shard] source=$PROJECT_FILE out=$OUT_DIR autoloads=$TOTAL_AUTOLOADS real=$REAL_AUTOLOADS stubbed=$STUB_AUTOLOADS keep_tick=$KEEP_TICK"
