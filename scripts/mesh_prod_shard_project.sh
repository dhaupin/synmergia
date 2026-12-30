#!/bin/sh
# mesh_prod_shard_project.sh -- stage a production game/ mesh-shard project
# (T151-SYN-16B6T round 10).
#
# The full production project boots 114 autoloads and ~902 resources (~287 MB
# RSS local), but the mesh shard transport path only uses GameLog,
# CoordinatorService, GameConfig, AppFirewall and NetworkManager. This script
# stages a project rooted at the real game/ tree (symlinks to every entry,
# copied project.godot, symlinked .godot cache) with an override.cfg that
# keeps those five production autoloads real and replaces the other autoloads
# with inert stubs. The real production NetworkManager, CoordinatorService,
# TcpShardBus, GameConfig, GameLog and AppFirewall all load from game/core/.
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

# Build override.cfg: keep the five real production transport autoloads,
# map the client-only hooks NetworkManager names to the existing minimal
# stubs, and replace every other game autoload with stub_noop.gd.
COUNTS=$(python3 - "$PROJECT_FILE" "$OUT_DIR/override.cfg" "$KEEP_TICK" <<'PY'
import re
import sys

project_path, override_path, keep_tick = sys.argv[1:4]
text = open(project_path, "r", encoding="utf-8").read()
m = re.search(r"(?ms)^\[autoload\]\n(.*?)(?=^\[|\Z)", text)
if not m:
    raise SystemExit("REFUSED: no [autoload] section in %s" % project_path)
rows = []
for raw in m.group(1).splitlines():
    line = raw.strip()
    if not line or line.startswith(";") or "=" not in line:
        continue
    name, value = line.split("=", 1)
    name = name.strip()
    value = value.strip()
    if name:
        rows.append((name, value))
real = {"GameLog", "CoordinatorService", "GameConfig", "AppFirewall", "NetworkManager"}
if keep_tick == "1":
    real.add("TickService")
hooks = {
    "ChatService": "stub_chat_service.gd",
    "InputManager": "stub_input_manager.gd",
    "InteractionLayer": "stub_interaction_layer.gd",
    "LoginService": "stub_login_service.gd",
    "TickService": "stub_tick_service.gd",
}
seen = {name for name, _value in rows}
missing = sorted({"GameLog", "CoordinatorService", "GameConfig", "AppFirewall", "NetworkManager"} - seen)
if missing:
    raise SystemExit("REFUSED: production project missing required autoloads: %s" % ",".join(missing))
out = ["[autoload]"]
stubbed = 0
for name, value in rows:
    if name in real:
        out.append('%s=%s' % (name, value))
    elif name in hooks:
        out.append('%s="*res://srv/scale_shard/%s"' % (name, hooks[name]))
        stubbed += 1
    else:
        out.append('%s="*res://srv/scale_shard/stub_noop.gd"' % name)
        stubbed += 1
with open(override_path, "w", encoding="utf-8") as handle:
    handle.write("\n".join(out) + "\n")
print("%d %d %d" % (len(rows), len(rows) - stubbed, stubbed))
PY
) || exit 1
set -- $COUNTS
TOTAL_AUTOLOADS=$1
REAL_AUTOLOADS=$2
STUB_AUTOLOADS=$3
echo "[mesh-prod-shard] source=$PROJECT_FILE out=$OUT_DIR autoloads=$TOTAL_AUTOLOADS real=$REAL_AUTOLOADS stubbed=$STUB_AUTOLOADS keep_tick=$KEEP_TICK"
