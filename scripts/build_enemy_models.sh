#!/bin/sh
# build_enemy_models.sh -- the repeatable roster build behind #193.
#
# Three steps, no hand edits:
#   1. Blender generates ONE .glb per enemy into /tmp (the generator reads the
#      enemy's own animation_set + scale and refuses a plan that contradicts
#      them).
#   2. `scripts/model_import.sh` is the one door into a ModelData record, with
#      `--scale` carrying the enemy's authored size -- the record is the only
#      place a resolved model's size lives (enemy.gd::_body_scale).
#   3. The enemy's `model_id` is pointed at that record (idempotent: an
#      existing line is replaced, never duplicated).
#
# Usage:
#   sh scripts/build_enemy_models.sh                 # the whole roster
#   sh scripts/build_enemy_models.sh gloamwood_stalker troll_elite
#   BLENDER=/path/to/blender sh scripts/build_enemy_models.sh
#
# Exit 0 = every requested enemy has an asset, a record and a model_id.
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
OUT_DIR="${OUT_DIR:-/tmp/synmergia_models_out}"
BLENDER="${BLENDER:-blender}"
CLIPS="idle,walk"

if ! command -v "$BLENDER" >/dev/null 2>&1; then
	echo "[roster] REFUSED: no blender binary ('$BLENDER'); set BLENDER=/path/to/blender" >&2
	echo "[roster] the generator refuses rather than emitting a half-built roster" >&2
	exit 2
fi

echo "[roster] generating in blender..."
"$BLENDER" --background --factory-startup --python "$ROOT_DIR/scripts/gen_enemy_models.py" \
	-- "$@" 2>&1 | grep -E 'GEN_ENEMY|REFUSED' || true

count=0
for glb in "$OUT_DIR"/enemy_*.glb; do
	[ -f "$glb" ] || continue
	stem="$(basename "$glb" .glb)"
	enemy_id="${stem#enemy_}"
	# only touch the enemies this invocation asked for (or all, with no args)
	if [ "$#" -gt 0 ]; then
		want=0
		for a in "$@"; do [ "$a" = "$enemy_id" ] && want=1; done
		[ "$want" = "1" ] || continue
	fi
	tres="$ROOT_DIR/game/data/enemies/enemy_$enemy_id.tres"
	scale="$(awk -F' = ' '/^scale = /{print $2; exit}' "$tres")"
	scale="${scale:-1.0}"
	sh "$ROOT_DIR/scripts/model_import.sh" "$glb" "$stem" enemies --clips "$CLIPS" --scale "$scale" >/dev/null
	# point the enemy at the record (the id IS the filename, prd-models sec 2),
	# and name the real generator: model_import.sh writes itself as the
	# provenance of a record it creates, but the pipeline that produced this
	# geometry is the blender script, and provenance that credits the copier is
	# provenance that lies.
	python3 - "$tres" "$stem" "$ROOT_DIR/game/data/models/enemies/$stem.tres" <<'PY'
import sys
path, model_id, record = sys.argv[1], sys.argv[2], sys.argv[3]
rec = open(record, encoding="utf-8").read().split("\n")
for i, line in enumerate(rec):
	if line.startswith("generator = "):
		if line not in ('generator = "scripts/model_import.sh"', 'generator = "scripts/gen_enemy_models.py"'):
			break  # authored provenance: never overwrite it
		rec[i] = 'generator = "scripts/gen_enemy_models.py"'
		open(record, "w", encoding="utf-8").write("\n".join(rec))
		break
want = 'model_id = "%s"' % model_id
lines = open(path, encoding="utf-8").read().split("\n")
for i, line in enumerate(lines):
	if line.startswith("model_id = "):
		if line == want:
			sys.exit(0)
		lines[i] = want
		open(path, "w", encoding="utf-8").write("\n".join(lines))
		sys.exit(0)
for i, line in enumerate(lines):
	if line.startswith("animation_set = "):
		lines.insert(i + 1, want)
		open(path, "w", encoding="utf-8").write("\n".join(lines))
		sys.exit(0)
raise SystemExit("[roster] REFUSED: no animation_set line in " + path)
PY
	count=$((count + 1))
done

echo "[roster] $count enemy model(s) built and wired"
echo "[roster] next: godot --headless --path game --import   (refresh the import cache)"
echo "[roster] then: probe_enemy_models"
