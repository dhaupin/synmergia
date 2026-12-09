## test_village_look -- the village's OWN fill light, and the palette that
## decides what a wall reads as.
##
## Why this gate exists (round 39). Real 800x450 frames at day showed the
## VillageHall and ForgeStall as near-black cutouts while the grass, the roofs'
## sun-facing slopes and the window strips were lit: a VERTICAL wall that faced
## away from the sun received almost nothing from the world's sky ambient.
## `starter_village.gd` now owns one soft, shadowless omni over the plaza's own
## seat (`VillageFill`), sized by the frame's widest row, with every number in
## one `fill_spec()`. A village that built nothing gets no light, because a lamp
## over an empty ring would hide `build_line()`'s refusal.
##
## Legs:
##   1 ONE FILL   the built village owns exactly one OmniLight3D, named
##                VillageFill, and its energy/range/attenuation/colour are the
##                module's own numbers (no second copy at the node).
##   2 SEAT       it hangs FILL_HEIGHT_M above the spawn seat and casts no
##                shadow (a fill is not a shadow pass).
##   3 REACH      its range covers every structure the frame built (measured
##                centre to centre), with the 60 m store row inside it.
##   4 PALETTE    every material the built structures actually carry has a
##                positive albedo (no near-black wall) and the authored
##                roughness; the hall's wall is the authored stucco colour.
##   5 REFUSAL    with no record installed the frame builds NOTHING, no fill is
##                added, and the report names the missing record.
##   6 CONTROL    freeing the fill leaves none in the tree (the leg above can
##                fail), and a rebuild restores exactly one.
##
## Run headless:
##
##   sh ./scripts/godot_test_runner.sh test_village_look -j 1
##
## Exit 0 = every leg holds.
extends SceneTree

const RECORD_PATH := "res://data/balance/village_frames.tres"
const SCHEMA_PATH := "res://core/schemas/village_frame_data.gd"
const BUILDER_PATH := "res://entities/starter_village.gd"
const TILE_LIFT_M := 0.52
const RADIUS_M := 20000.0
## The palette's floor: a village material below this luminance is a black
## shape under any light that does not hit it head on.
const MIN_ALBEDO_LUMA := 0.05
const SEAT_TOL_M := 0.01

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	_run()
	print("[test_village_look] %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("  PASS %s" % label)
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _flat(_dir: Vector3) -> float:
	return 0.0


func _built_names(village: Node3D) -> Array:
	var meta: Dictionary = village.get_meta("village_frames", {})
	return meta.get("built", [])


func _run() -> void:
	var schema = load(SCHEMA_PATH)
	var builder = load(BUILDER_PATH)
	var record = load(RECORD_PATH)
	if schema == null or builder == null or record == null:
		_check(false, "the schema, builder and record all load")
		return
	_check(schema.install(record), "the shipped frame record installs")
	var parent := Node3D.new()
	root.add_child(parent)
	var village: Node3D = builder.build(parent, RADIUS_M, TILE_LIFT_M, Callable(self, "_flat"))
	var built: Array = _built_names(village)
	_check(built.size() == 4, "all four plaza structures built (%d)" % built.size())

	# 1 ONE FILL
	var lights: Array = []
	for child in village.get_children():
		if child is OmniLight3D:
			lights.append(child)
	_check(lights.size() == 1, "the village owns exactly one omni fill (%d)" % lights.size())
	var fill: OmniLight3D = lights[0] if not lights.is_empty() else null
	var spec: Dictionary = builder.fill_spec()
	_check(fill != null and fill.name == String(spec["name"]),
		"the fill is named %s" % str(spec["name"]))
	_check(fill != null and absf(fill.light_energy - float(spec["energy"])) < 0.0001,
		"the fill's energy is the module's (%.2f)" % (fill.light_energy if fill else -1.0))
	_check(fill != null and absf(fill.omni_range - float(spec["range_m"])) < 0.0001,
		"the fill's range is the module's (%.1f m)" % (fill.omni_range if fill else -1.0))
	_check(fill != null and absf(fill.omni_attenuation - float(spec["attenuation"])) < 0.0001,
		"the fill's attenuation is the module's (%.2f)" % (fill.omni_attenuation if fill else -1.0))
	_check(fill != null and fill.light_color.is_equal_approx(spec["color"]),
		"the fill's colour is the module's")

	# 2 SEAT
	var spawn: Vector3 = load("res://scenes/worlds/terrain_gen.gd").SPAWN_CENTER
	var seat: Vector3 = spawn * (RADIUS_M + TILE_LIFT_M) + spawn * float(spec["height_m"])
	_check(fill != null and fill.position.distance_to(seat) < SEAT_TOL_M,
		"the fill hangs %.1f m above the plaza seat (off by %.3f m)" % [
			float(spec["height_m"]), fill.position.distance_to(seat) if fill else -1.0])
	_check(fill != null and not fill.shadow_enabled, "the fill casts no shadow")

	# 3 REACH
	var worst: float = 0.0
	for prop_name in built:
		var node: Node3D = village.get_node_or_null(String(prop_name)) as Node3D
		if node != null and fill != null:
			worst = maxf(worst, fill.position.distance_to(node.position))
	_check(fill != null and worst <= float(spec["range_m"]),
		"the fill's %.1f m range covers the widest built row (%.1f m)" % [
			float(spec["range_m"]), worst])
	_check(worst > 40.0, "the reach leg measured a far row, so the range matters (%.1f m)" % worst)

	# 4 PALETTE
	var seen: Dictionary = {}
	for prop_name in built:
		var node: Node3D = village.get_node_or_null(String(prop_name)) as Node3D
		if node == null:
			continue
		for mi in node.find_children("*", "MeshInstance3D", true, false):
			var mat = (mi as MeshInstance3D).material_override
			if mat is StandardMaterial3D:
				seen[mat] = true
	_check(seen.size() >= 4, "the built structures carry the palette (%d materials)" % seen.size())
	var dark: Array = []
	for mat in seen.keys():
		var luma: float = float(mat.albedo_color.r) * 0.2126 \
			+ float(mat.albedo_color.g) * 0.7152 + float(mat.albedo_color.b) * 0.0722
		if luma < MIN_ALBEDO_LUMA:
			dark.append("%s luma %.3f" % [mat, luma])
	_check(dark.is_empty(), "no village material is near-black (%s)" % ", ".join(PackedStringArray(dark)))
	var hall: Node3D = village.get_node_or_null("VillageHall") as Node3D
	var wall_mat: StandardMaterial3D = null
	if hall != null:
		for mi in hall.find_children("*", "MeshInstance3D", true, false):
			var m = (mi as MeshInstance3D).material_override
			if m is StandardMaterial3D and (m as StandardMaterial3D).albedo_color.is_equal_approx(Color(0.78, 0.73, 0.62)):
				wall_mat = m
				break
	_check(wall_mat != null, "the hall's wall is the authored stucco colour")
	_check(wall_mat != null and absf(float(wall_mat.roughness) - 0.9) < 0.0001,
		"the authored roughness is the one applied (%.2f)" % (wall_mat.roughness if wall_mat else -1.0))

	# 5 REFUSAL
	schema.uninstall()
	var parent2 := Node3D.new()
	root.add_child(parent2)
	var bare: Node3D = builder.build(parent2, RADIUS_M, TILE_LIFT_M, Callable(self, "_flat"))
	var refused: Array = (bare.get_meta("village_frames", {}) as Dictionary).get("refused", [])
	_check(_built_names(bare).is_empty(), "with no record the frame builds nothing")
	_check(bare.get_node_or_null("VillageFill") == null,
		"a frame that built nothing gets no fill (the refusal stays visible)")
	_check(not refused.is_empty() and str(refused[0]).contains("record"),
		"the refusal names the missing record (%s)" % str(refused[0] if not refused.is_empty() else "none"))
	_check(schema.install(record), "the record reinstalls after the refusal")

	# 6 CONTROL
	# Free it NOW, not next frame: queue_free() leaves the node findable and
	# the control would pass for the wrong reason.
	village.remove_child(fill)
	fill.free()
	_check(village.get_node_or_null("VillageFill") == null,
		"control -- freeing the fill leaves none (the one-fill leg can fail)")
	village.queue_free()
	parent.queue_free()
	parent2.queue_free()
	var parent3 := Node3D.new()
	root.add_child(parent3)
	var rebuilt: Node3D = builder.build(parent3, RADIUS_M, TILE_LIFT_M, Callable(self, "_flat"))
	var again: Array = []
	for child in rebuilt.get_children():
		if child is OmniLight3D:
			again.append(child)
	_check(again.size() == 1, "a rebuild restores exactly one fill (%d)" % again.size())
