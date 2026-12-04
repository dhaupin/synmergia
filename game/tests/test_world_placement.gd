## test_world_placement.gd - the world's authored placement record (#192, slice 1).
##
## The globe's near-village roster used to be `GLOBE_ENEMY_BATCH`, a literal
## Array in `scenes/worlds/globe_world.gd`. This gates the replacement:
##
##   1. the record loads through `DataService.get_world_content(world_id)` and
##      validates;
##   2. the record's id IS the world's own `WorldData.id` (a mismatched id is a
##      world that boots with no wildlife and no error);
##   3. the roster's count, order, template ids, bearings and reaches are the
##      authored ones, and every template resolves to a real EnemyData;
##   4. the plan is a COPY (a caller cannot edit the record by mutating it);
##   5. a world with NO record gets null -- the refusal path the scene logs, so
##      an empty world can never come from a hardcoded fallback;
##   6. the named refusals fire on values a designer can actually type;
##   7. the literal roster is gone from the scene, which reads the record;
##   8. exactly one authored record claims `world_main`.
##
## Run headless (the runner takes the name without `.gd`):
##
##   sh ./scripts/godot_test_runner.sh test_world_placement -j 1
##
## Exit 0 = every leg holds.
extends SceneTree

const RECORD_PATH := "res://data/world_content/world_content_main.tres"
const SCENE_PATH := "res://scenes/worlds/globe_world.gd"
const WORLD_PATH := "res://data/worlds/world_main.tres"
const ROSTER_DIR := "res://data/world_content"

## The roster the scene placed before #192, kept here as the EXPECTED plan so a
## silent reorder or a dropped row fails: (template_id, bearing_deg, reach_rad).
const EXPECTED := [
	["wolf", 250.0, 0.018],
	["wolf", 285.0, 0.022],
	["thistle_boar", 70.0, 0.020],
	["training_dummy", 320.0, 0.010],
]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	_run()
	print("")
	print("WorldPlacement: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	_assert(ds != null, "DataService is present (the record resolves through it)")
	if ds == null:
		return

	# --- 1. the record loads through the service ------------------------------
	## The key is the world's own WorldData.id: the file keeps the `world_`
	## prefix, the id does not (`world_main.tres` declares `id = "main"`).
	var world = load(WORLD_PATH)
	var wid: String = str(world.id) if world != null else ""
	_assert(wid != "", "the world record loads and declares an id (%s)" % WORLD_PATH)
	var content = ds.get_world_content(wid)
	_assert(content != null, "get_world_content('%s') resolves the authored record" % wid)
	if content == null:
		return
	_assert(content.is_valid(), "the authored record validates: '%s'" % content.refusal())
	_assert(content.batch_count() == EXPECTED.size(),
		"roster has %d batches (authored %d)" % [content.batch_count(), EXPECTED.size()])

	# --- 2. the id IS the world's id -----------------------------------------
	_assert(world != null, "the world record loads (%s)" % WORLD_PATH)
	_assert(str(content.id) == wid,
		"content id '%s' is the world's own id '%s'" % [content.id, wid])

	# --- 3. count, order, ids, bearings, reaches -----------------------------
	var plan: Array = content.batch_plan()
	_assert(plan.size() == EXPECTED.size(), "batch_plan has one row per authored batch")
	var order_ok := true
	for i in mini(plan.size(), EXPECTED.size()):
		var row: Dictionary = plan[i]
		var want: Array = EXPECTED[i]
		if str(row["template_id"]) != str(want[0]) \
				or absf(float(row["bearing_deg"]) - float(want[1])) > 0.001 \
				or absf(float(row["reach_rad"]) - float(want[2])) > 0.000001:
			order_ok = false
			print("    batch %d is %s, authored %s" % [i, str(row), str(want)])
	_assert(order_ok, "the plan is the authored roster, in order, to the value")
	var ids: Array = content.template_ids()
	_assert(ids.size() == EXPECTED.size(), "template_ids covers every batch")
	var all_resolve := true
	for tid in ids:
		var template = ds.get_enemy(str(tid))
		if template == null or str(template.display_name).strip_edges() == "":
			all_resolve = false
			print("    template '%s' does not resolve to EnemyData" % str(tid))
	_assert(all_resolve, "every batch template resolves to a real EnemyData")

	# --- 4. the plan is a copy ------------------------------------------------
	var copy: Array = content.batch_plan()
	var first: Dictionary = copy[0]
	first["template_id"] = "not_a_real_enemy"
	first["bearing_deg"] = 1.0
	_assert(str(content.batch_plan()[0]["template_id"]) == str(EXPECTED[0][0]),
		"mutating the returned plan does not edit the record (a copy)")

	# --- 5. a world with no record refuses -----------------------------------
	_assert(ds.get_world_content("world_moon") == null,
		"a world with no record yields null (the refusal, not an empty roster)")
	_assert(ds.get_world_content("not_a_world") == null,
		"an unknown world id yields null")

	# --- 6. the named refusals ------------------------------------------------
	_assert(_refusal_for("", [{"template_id": "wolf", "bearing_deg": 0.0, "reach_rad": 0.01}]) != "",
		"an empty id is refused")
	_assert(_refusal_for("main", []).contains("no enemy batches"),
		"an empty roster is refused by name")
	_assert(_refusal_for("main", ["wolf"]).contains("not a dictionary"),
		"a non-dictionary batch is refused")
	_assert(_refusal_for("main", [{"bearing_deg": 10.0, "reach_rad": 0.01}]).contains("no template_id"),
		"a batch with no template_id is refused")
	_assert(_refusal_for("main", [{"template_id": "wolf"}]).contains("bearing_deg"),
		"a batch missing its placement is refused")
	_assert(_refusal_for("main", [{"template_id": "wolf", "bearing_deg": 360.0, "reach_rad": 0.01}]).contains("outside one turn"),
		"a bearing of one full turn is refused")
	_assert(_refusal_for("main", [{"template_id": "wolf", "bearing_deg": 10.0, "reach_rad": 0.0}]).contains("reach"),
		"a zero reach is refused")
	var dup := {"template_id": "wolf", "bearing_deg": 10.0, "reach_rad": 0.01}
	_assert(_refusal_for("main", [dup, dup]).contains("duplicates"),
		"the same template at the same place twice is refused")

	# --- 7. the literal roster is gone from the scene -------------------------
	var src := FileAccess.get_file_as_string(SCENE_PATH)
	_assert(not src.is_empty(), "the scene source is readable")
	_assert(not src.contains("GLOBE_ENEMY_BATCH"),
		"the literal batch table is gone from the scene (no second roster)")
	_assert(src.contains("get_world_content("),
		"the scene resolves its roster through DataService")
	_assert(src.contains("batch_plan()"),
		"the scene places the record's plan")
	for want in EXPECTED:
		_assert(not src.contains("\"%s\", %.1f" % [str(want[0]), float(want[1])]),
			"the scene carries no literal row for '%s'" % str(want[0]))

	# --- 8. exactly one authored record claims world_main --------------------
	var claimants: Array = []
	var dir := DirAccess.open(ROSTER_DIR)
	if dir != null:
		for f in dir.get_files():
			if not f.ends_with(".tres"):
				continue
			var res = load(ROSTER_DIR + "/" + f)
			if res is WorldContentData and str(res.id) == wid:
				claimants.append(f)
	_assert(claimants.size() == 1,
		"exactly one authored record claims world '%s' (%s)" % [wid, str(claimants)])


## Build a throwaway record with the given roster and return its refusal.
func _refusal_for(id: String, rows: Array) -> String:
	var rec := WorldContentData.new()
	rec.id = id
	rec.enemy_batches = rows
	return rec.refusal()
