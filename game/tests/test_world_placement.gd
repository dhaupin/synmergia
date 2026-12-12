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
##   7a. the town rosters are the record too: 17 seats, 8 plaza / 9 capitol,
##       every row authored with its FRAME (the frame used to be implied by
##       which constant a row sat in) and every seat resolving to NPCData;
##   7b. the town watch is the record, authored as an ANGLE, and each post's
##       angle still equals the metre row it replaced on this world's radius;
##   7c. the new categories refuse by name (unknown frame, unplaced row, no
##       id, the same guard twice, an empty or unknown category);
##   7d. SLICE 3: the structural rows (two transit gates, the dungeon portal,
##       the demo housing plot) are the record too, authored as ANGLES whose
##       angles still equal the metre rows they replaced, split by `kind`, with
##       every gate target a real WorldData and every portal ref a real
##       gateway; and every structural refusal fires by name;
##   8. the literal rosters AND the structural constants are gone from the
##       scene, which reads the record for both;
##   9. exactly one authored record claims `world_main`.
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
	["wolf", 250.0, 0.0055],
	["wolf", 285.0, 0.0065],
	["thistle_boar", 70.0, 0.020],
	["training_dummy", 260.0, 0.001],
]

## SLICE 2: the town rosters, in authored order -- (npc_id, bearing, reach,
## frame). These were VILLAGE_NPC_BATCH and CAPITOL_NPC_BATCH, where the frame
## was implied by which constant a row sat in.
const EXPECTED_NPCS := [
	["npc_village_elder", 200.0, 0.0012, "spawn"],
	["npc_blacksmith_village", 44.0, 0.0011, "spawn"],
	["npc_merchant_general", -14.0, 0.0026, "spawn"],
	["npc_herbalist_village", 20.0, 0.0022, "spawn"],
	["npc_banker_village", -60.0, 0.0028, "spawn"],
	["npc_skill_academy_village", 160.0, 0.0027, "spawn"],
	["npc_jeweler_haven", 110.0, 0.0024, "spawn"],
	["npc_tidewright_fenwick", 135.0, 0.0025, "spawn"],
	["npc_armory_capital", 60.0, 0.0017, "capitol"],
	["npc_skill_academy_capital", -120.0, 0.0017, "capitol"],
	["npc_black_market_fixer", -30.0, 0.0017, "capitol"],
	["npc_banker_capital", 0.0, 0.0017, "capitol"],
	["npc_blacksmith_capital", 95.0, 0.0017, "capitol"],
	["npc_merchant_capital", 25.0, 0.0017, "capitol"],
	["npc_herbalist_capital", -70.0, 0.0017, "capitol"],
	["npc_elder_capital", 150.0, 0.0017, "capitol"],
	["npc_concord_herald", -95.0, 0.0017, "capitol"],
]

## SLICE 2: the town watch -- (guard_id, bearing, reach_rad, the metres that
## row used to author). The metre column is what makes the conversion provable:
## 11 m and 15 m on Synmergia's radius must still be 11 m and 15 m.
const EXPECTED_GUARDS := [
	["guard_town", 15.0, 0.00055, 11.0],
	["guard_town", 345.0, 0.00055, 11.0],
	["guard_gate", 40.0, 0.00075, 15.0],
	["guard_gate", 50.0, 0.00075, 15.0],
]

## SLICE 3: the structural rows -- (node, label, target_world, bearing,
## reach_rad, kind, the metres the row used to author, the plot yard radius).
## The gates and the portal authored metres in the scene until #192
## (10 m, 10 m, 12 m); the plot's 10 m yard is a SIZE and stays in metres.
const EXPECTED_STRUCTURES := [
	["MoonGate", "Moon Gate", "moon", 92.0, 0.0005, "gate", 10.0, 0.0],
	["AscentGate", "The Ascent", "underworld", -92.0, 0.0005, "gate", 10.0, 0.0],
	["DungeonPortal", "", "", 175.0, 0.0006, "portal", 12.0, 0.0],
	["plot_haven_1", "", "", 60.0, 0.00045, "plot", 9.0, 10.0],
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

	# --- 7a. the town rosters are the record (slice 2) -----------------------
	_assert(content.town_npc_count() == EXPECTED_NPCS.size(),
		"town roster has %d seats (authored %d)" % [content.town_npc_count(), EXPECTED_NPCS.size()])
	var npc_plan: Array = content.town_npc_plan()
	var npcs_ok := npc_plan.size() == EXPECTED_NPCS.size()
	var spawn_seats := 0
	var capitol_seats := 0
	for i in mini(npc_plan.size(), EXPECTED_NPCS.size()):
		var row: Dictionary = npc_plan[i]
		var want: Array = EXPECTED_NPCS[i]
		var same: bool = str(row["npc_id"]) == str(want[0]) \
			and absf(float(row["bearing_deg"]) - float(want[1])) <= 0.001 \
			and absf(float(row["reach_rad"]) - float(want[2])) <= 0.000001 \
			and str(row["frame"]) == str(want[3])
		if not same:
			npcs_ok = false
			print("    seat %d is %s, authored %s" % [i, str(row), str(want)])
		if str(row["frame"]) == "spawn":
			spawn_seats += 1
		elif str(row["frame"]) == "capitol":
			capitol_seats += 1
	_assert(npcs_ok, "the town plan is the authored roster, in order, frame and all")
	_assert(spawn_seats == 8 and capitol_seats == 9,
		"the plan splits 8 plaza seats / 9 capitol seats (got %d / %d)" % [spawn_seats, capitol_seats])
	var npcs_resolve := true
	for row in npc_plan:
		var npc = ds.get_npc(str(row["npc_id"]))
		if npc == null or str(npc.display_name).strip_edges() == "":
			npcs_resolve = false
			print("    seat '%s' does not resolve to NPCData" % str(row["npc_id"]))
	_assert(npcs_resolve, "every town seat resolves to a real NPCData")
	_assert(content.category_refusal("town_npcs") == "",
		"the town category places rows (its refusal is empty)")

	# --- 7b. the town watch is the record, authored as an ANGLE -------------
	_assert(content.guard_count() == EXPECTED_GUARDS.size(),
		"the watch has %d posts (authored %d)" % [content.guard_count(), EXPECTED_GUARDS.size()])
	var guard_plan: Array = content.guard_plan()
	var guards_ok := guard_plan.size() == EXPECTED_GUARDS.size()
	for i in mini(guard_plan.size(), EXPECTED_GUARDS.size()):
		var row: Dictionary = guard_plan[i]
		var want: Array = EXPECTED_GUARDS[i]
		if str(row["guard_id"]) != str(want[0]) \
				or absf(float(row["bearing_deg"]) - float(want[1])) > 0.001 \
				or absf(float(row["reach_rad"]) - float(want[2])) > 0.000001:
			guards_ok = false
			print("    post %d is %s, authored %s" % [i, str(row), str(want)])
	_assert(guards_ok, "the watch plan is the authored roster, in order")
	# The conversion is the point: the angle must still be the metre row it
	# replaced, on THIS world's authored radius.
	var radius: float = float(world.radius_m) if world != null and "radius_m" in world else 0.0
	_assert(radius > 0.0, "the world declares a radius (radius_m)")
	var metres_ok := true
	for i in mini(guard_plan.size(), EXPECTED_GUARDS.size()):
		var as_metres: float = float(guard_plan[i]["reach_rad"]) * radius
		var want_m: float = float(EXPECTED_GUARDS[i][3])
		if absf(as_metres - want_m) > 0.05:
			metres_ok = false
			print("    post %d sits %.2f m out, authored %.2f m" % [i, as_metres, want_m])
	_assert(metres_ok, "every guard's angle is the metre row it replaced (11 m / 15 m)")
	var guards_resolve := true
	for row in guard_plan:
		if load("res://data/guards/%s.tres" % str(row["guard_id"])) == null:
			guards_resolve = false
			print("    guard '%s' has no GuardData record" % str(row["guard_id"]))
	_assert(guards_resolve, "every posted guard id resolves to a GuardData record")

	# --- 7c. the named refusals for the new categories ----------------------
	_assert(_refusal_rows("main", [{"npc_id": "npc_x", "bearing_deg": 10.0, "reach_rad": 0.01, "frame": "moon"}], []).contains("frame"),
		"a town row with an unknown frame is refused by name")
	_assert(_refusal_rows("main", [{"bearing_deg": 10.0, "reach_rad": 0.01, "frame": "spawn"}], []).contains("npc_id"),
		"a town row naming no npc_id is refused")
	_assert(_refusal_rows("main", [{"npc_id": "npc_x", "bearing_deg": 10.0, "frame": "spawn"}], []).contains("bearing_deg"),
		"a town row with no placement is refused")
	_assert(_refusal_rows("main", [], [{"bearing_deg": 10.0, "reach_rad": 0.01}]).contains("guard_id"),
		"a guard row naming no guard_id is refused")
	var same_guard := {"guard_id": "guard_town", "bearing_deg": 10.0, "reach_rad": 0.01}
	_assert(_refusal_rows("main", [], [same_guard, same_guard]).contains("duplicates"),
		"the same guard twice on one bearing is refused")
	var empty_cat := WorldContentData.new()
	empty_cat.id = "main"
	_assert(empty_cat.category_refusal("guards").contains("no guards rows"),
		"an empty category says so by name (a world may place none, not silently)")
	_assert(empty_cat.category_refusal("plots").contains("unknown category"),
		"an unknown category names the known ones")

	# --- 7d. the structural rows are the record (slice 3) -------------------
	_assert(content.structure_count() == EXPECTED_STRUCTURES.size(),
		"the record places %d structures (authored %d)" % [content.structure_count(), EXPECTED_STRUCTURES.size()])
	var struct_plan: Array = content.structure_plan()
	var structs_ok := struct_plan.size() == EXPECTED_STRUCTURES.size()
	for i in mini(struct_plan.size(), EXPECTED_STRUCTURES.size()):
		var srow: Dictionary = struct_plan[i]
		var swant: Array = EXPECTED_STRUCTURES[i]
		var ssame: bool = str(srow["node"]) == str(swant[0]) \
			and str(srow["label"]) == str(swant[1]) \
			and str(srow["target_world"]) == str(swant[2]) \
			and absf(float(srow["bearing_deg"]) - float(swant[3])) <= 0.001 \
			and absf(float(srow["reach_rad"]) - float(swant[4])) <= 0.000000001 \
			and str(srow["kind"]) == str(swant[5])
		if not ssame:
			structs_ok = false
			print("    structure %d is %s, authored %s" % [i, str(srow), str(swant)])
	_assert(structs_ok, "the structural plan is the authored rows, in order")
	var struct_metres_ok := true
	for i in mini(struct_plan.size(), EXPECTED_STRUCTURES.size()):
		var as_metres: float = float(struct_plan[i]["reach_rad"]) * radius
		var want_m: float = float(EXPECTED_STRUCTURES[i][6])
		if absf(as_metres - want_m) > 0.05:
			struct_metres_ok = false
			print("    structure %d sits %.2f m out, authored %.2f m" % [i, as_metres, want_m])
	_assert(struct_metres_ok, "every structure's angle is the metre row it replaced")
	_assert(content.structures_for("gate").size() == 2, "two rows ask for the gate builder")
	_assert(content.structures_for("portal").size() == 1, "one row asks for the portal builder")
	_assert(content.structures_for("plot").size() == 1, "one row asks for the housing builder")
	_assert(content.structures_for("waystone").is_empty(), "a kind nothing builds yields no rows")
	_assert(content.category_count("structures") == EXPECTED_STRUCTURES.size(),
		"category_count covers the structures category")
	_assert(content.category_refusal("structures") == "",
		"the structures category places rows (its refusal is empty)")
	var gates_resolve := true
	for srow in content.structures_for("gate"):
		var target: String = str(srow["target_world"])
		var tw = load("res://data/worlds/world_%s.tres" % target)
		if tw == null or str(tw.id) != target:
			gates_resolve = false
			print("    gate '%s' targets '%s' and no WorldData declares that id" % [str(srow["node"]), target])
	_assert(gates_resolve, "every gate targets a world that exists")
	var portals_resolve := true
	for srow in content.structures_for("portal"):
		var gw = load("res://data/gateways/%s.tres" % str(srow["ref_id"]))
		if gw == null or str(gw.destination_zone_id).strip_edges() == "":
			portals_resolve = false
			print("    portal '%s' refs gateway '%s' and it does not resolve" % [str(srow["node"]), str(srow["ref_id"])])
	_assert(portals_resolve, "every portal's ref_id resolves to a gateway with a destination")
	var plots_ok := true
	for srow in content.structures_for("plot"):
		# A plot's identity IS its node: housing plots are runtime state, so there
		# is no plot record to point at (only the tier catalog in data/houses/).
		if str(srow["node"]).strip_edges() == "" or float(srow["radius_m"]) <= 0.0:
			plots_ok = false
			print("    plot '%s' has no node or no yard" % str(srow["node"]))
	_assert(plots_ok, "every plot names its node and a positive yard radius")
	_assert(absf(float(content.structures_for("plot")[0]["radius_m"]) - 10.0) <= 0.001,
		"the plot's yard is the authored 10 m")
	var struct_copy: Array = content.structure_plan()
	struct_copy[0]["node"] = "NotAStructure"
	_assert(str(content.structure_plan()[0]["node"]) == str(EXPECTED_STRUCTURES[0][0]),
		"mutating the returned structural plan does not edit the record (a copy)")
	_assert(_refusal_structs([{"kind": "gate", "label": "X", "target_world": "moon", "bearing_deg": 10.0, "reach_rad": 0.001}]).contains("no node"),
		"a structure naming no node is refused")
	_assert(_refusal_structs([{"node": "A", "kind": "waystone", "bearing_deg": 10.0, "reach_rad": 0.001}]).contains("kind"),
		"an unknown structure kind is refused by name")
	_assert(_refusal_structs([{"node": "A", "kind": "gate", "bearing_deg": 10.0, "reach_rad": 0.001}]).contains("target_world"),
		"a gate with no target world is refused (no silent moon default)")
	_assert(_refusal_structs([{"node": "A", "kind": "portal", "bearing_deg": 10.0, "reach_rad": 0.001}]).contains("ref_id"),
		"a portal with no gateway record is refused")
	_assert(_refusal_structs([{"node": "A", "kind": "plot", "bearing_deg": 10.0, "reach_rad": 0.001, "ref_id": "plot_x"}]).contains("radius_m"),
		"a plot with no yard radius is refused")
	_assert(_refusal_structs([{"node": "A", "kind": "gate", "target_world": "moon", "bearing_deg": 10.0, "reach_rad": 0.001, "radius_m": 4.0}]).contains("only a plot has a yard"),
		"a yard authored on a gate is refused")
	_assert(_refusal_structs([{"node": "A", "kind": "gate", "target_world": "moon", "bearing_deg": 360.0, "reach_rad": 0.001}]).contains("outside one turn"),
		"a structure bearing outside one turn is refused")
	_assert(_refusal_structs([{"node": "A", "kind": "gate", "target_world": "moon", "bearing_deg": 10.0, "reach_rad": 0.0}]).contains("reach"),
		"a structure reach of zero is refused")
	var twice := {"node": "A", "kind": "gate", "target_world": "moon", "bearing_deg": 10.0, "reach_rad": 0.001}
	_assert(_refusal_structs([twice, twice]).contains("duplicates"),
		"one node claimed twice is refused")

	# --- 7. the literal roster is gone from the scene -------------------------
	var src := FileAccess.get_file_as_string(SCENE_PATH)
	_assert(not src.is_empty(), "the scene source is readable")
	_assert(not src.contains("GLOBE_ENEMY_BATCH"),
		"the literal batch table is gone from the scene (no second roster)")
	for gone in ["VILLAGE_NPC_BATCH", "CAPITOL_NPC_BATCH", "GLOBE_GUARD_BATCH"]:
		_assert(not src.contains(gone),
			"the literal '%s' is gone from the scene" % gone)
	for gone_struct in ["GLOBE_MOON_GATE", "GLOBE_ASCENT_GATE", "GLOBE_DUNGEON_PORTAL", "GLOBE_HOUSING_PLOT"]:
		_assert(not src.contains(gone_struct),
			"the structural constant '%s' is gone from the scene" % gone_struct)
	_assert(not src.contains("_globe_meter_surface"),
		"the metre-placement helper is gone (every structure authors an angle)")
	_assert(src.contains("_structure_rows(") and src.contains("structures_for("),
		"the scene places every structure kind from the record")
	_assert(src.contains("kind_refusal(") and src.contains("category_refusal(\"structures\")"),
		"the scene refuses a missing structure kind by name")
	_assert(src.contains("town_npc_plan()") and src.contains("guard_plan()"),
		"the scene places both rosters from the record")
	_assert(src.contains("_globe_angle_surface"),
		"the scene seats content by ANGLE (the record's own unit)")
	_assert(src.contains("get_world_content("),
		"the scene resolves its roster through DataService")
	_assert(src.contains("batch_plan()"),
		"the scene places the record's plan")
	for want in EXPECTED:
		_assert(not src.contains("\"%s\", %.1f" % [str(want[0]), float(want[1])]),
			"the scene carries no literal row for '%s'" % str(want[0]))

	# --- 9. exactly one authored record claims world_main --------------------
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


## A throwaway record carrying a valid enemy roster plus the given structural
## rows, so a refusal can only come from the structures under test.
func _refusal_structs(rows: Array) -> String:
	var rec := WorldContentData.new()
	rec.id = "main"
	rec.enemy_batches = [{"template_id": "wolf", "bearing_deg": 0.0, "reach_rad": 0.01}]
	rec.structures = rows
	return rec.refusal()


## A throwaway record carrying a valid enemy roster plus the given new-category
## rows, so a refusal can only come from the category under test.
func _refusal_rows(id: String, npcs: Array, guards: Array) -> String:
	var rec := WorldContentData.new()
	rec.id = id
	rec.enemy_batches = [{"template_id": "wolf", "bearing_deg": 0.0, "reach_rad": 0.01}]
	rec.town_npcs = npcs
	rec.guards = guards
	return rec.refusal()


## Build a throwaway record with the given roster and return its refusal.
func _refusal_for(id: String, rows: Array) -> String:
	var rec := WorldContentData.new()
	rec.id = id
	rec.enemy_batches = rows
	return rec.refusal()
