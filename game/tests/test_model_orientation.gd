extends SceneTree

## test_model_orientation -- every model is authored on its feet, and every
## mount only TURNS a body, never tips it.
##
## WHY (round 118). A player reported the training dummy "flipped sideways and
## stacked", and said other bodies looked wrong too. Two different defects look
## identical on screen: a .glb authored with another up axis, and a mount that
## adds a tilt. This gate separates them by measurement:
##
##   O1  every ModelData record resolves, its asset loads, and its union box has
##       a real extent on all three axes.
##   O2  every ACTOR body is authored on its own feet: the union box's lowest
##       point is within FEET_TOL_M of the body origin, or the record is NAMED in
##       ALLOWED with the reason it is not. The tolerance is the one
##       `test_enemy_body_mount` already applies to a seated body (0.15 m), so
##       the two gates cannot disagree about what "on its feet" means.
##   O3  the three actor mounts add a YAW and nothing else. The mount functions
##       are read as TEXT and fail on any rotation about X or Z, so a tilt can
##       never arrive through the code that seats a body.
##   O4  in the REAL globe world every starter body's up is the local radial
##       within 15 deg, and the training dummy specifically draws a mesh.
##
## The tall-axis rule is deliberately NOT used: a wolf (1.03 m tall, 1.06 m
## long), a boar (0.99 m tall, 1.55 m long) and a bird (wider than tall) are
## correct bodies that a "Y must dominate" test would fail. Feet height and the
## mount's rotation are the two things that can actually be wrong.
##
## Run: godot --headless --path game --script res://tests/test_model_orientation.gd
## Exit 0 = every leg passed. Exit 2 = no check ran.

const MODEL_ROOT := "res://data/models"
const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const RADIUS := 20000.0
## The tolerance `test_enemy_body_mount` uses for a body seated on its feet.
## The biped plans author their shins to END exactly at 0.15 m (HUMAN_PARTS and
## TROLL_PARTS both), so this is the family's authored foot gap, not a slack
## number -- and MEASURE_EPS_M absorbs the last-bit noise of a box measured
## through six node transforms, which read the troll plan as 0.15000001 and
## failed it while its five humanoid siblings read 0.14999 and passed.
const FEET_TOL_M := 0.15
const MEASURE_EPS_M := 0.001
## A standing body's up is the local radial. 15 deg allows the seat's own
## tangent noise; lying on a side measures 89-90 deg.
const UP_TOL_DEG := 15.0
## The bodies a starter-zone player meets (test_enemy_body_mount's list).
const STARTER: Array[String] = ["wolf", "thistle_boar", "training_dummy", "slime", "bandit"]

## Mount functions: (script path, function name). One row per actor class.
const MOUNTS: Array[Array] = [
	["res://core/entities/npc_entity.gd", "_mount_model"],
	["res://entities/enemy.gd", "_mount_base_model"],
	["res://core/entities/player_body_model.gd", "mount_record"],
]

## ACTOR records whose union box does NOT start at the body origin, each with
## the reason the origin is not its feet. This is a NAMED allowance, not a
## prefix skip: a new record with a gap FAILS O2 until someone explains it here.
const ALLOWED := {
	"enemy_coast_pecker": "winged plan: the body hangs from a 0.70 m body bone (talons at 0.56 m), so the box starts 0.50 m up by authoring, not by a mount offset",
	"enemy_gloam_whisp_moth": "winged plan: the moth's body hangs from its body bone, 0.50 m up by authoring",
	"enemy_gull_nestmaw": "winged plan: the gull's body hangs from its body bone, 0.50 m up by authoring",
	"enemy_shrike_owl": "winged plan: the owl's body hangs from its body bone, 0.50 m up by authoring",
	"npc_ferryman_sundered": "his oar blade reaches below his boots (the pole is planted in the water), so the lowest point of the box is 0.19 m under his feet",
	"player_akkan_female": "the player rig's bind pose starts the boot soles 0.22 m above the armature origin; the hero is seated by its collision capsule, which test_hero_body_mount owns -- this gate cannot judge the hero's feet from the asset alone",
	"player_akkan_male": "the player rig's bind pose starts the boot soles 0.23 m above the armature origin; the hero is seated by its collision capsule, which test_hero_body_mount owns",
	"player_human_female": "the player rig's bind pose starts the boot soles 0.20 m above the armature origin; the hero is seated by its collision capsule, which test_hero_body_mount owns",
	"player_human_male": "the player rig's bind pose starts the boot soles 0.21 m above the armature origin; the hero is seated by its collision capsule, which test_hero_body_mount owns",
	"player_synthetic_female": "the player rig's bind pose starts the boot soles 0.22 m above the armature origin; the hero is seated by its collision capsule, which test_hero_body_mount owns",
	"player_synthetic_male": "the player rig's bind pose starts the boot soles 0.22 m above the armature origin; the hero is seated by its collision capsule, which test_hero_body_mount owns",
}

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _run() -> void:
	_leg_records_resolve()
	_leg_feet_on_origin()
	_leg_mount_is_yaw_only()
	await _leg_world_stand()
	print("MODEL ORIENTATION: %d passed, %d failed" % [_pass, _fail])
	if _pass + _fail == 0:
		print("FAIL: the gate ran no checks")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


# --- O1: every record resolves and its asset has real extent ---------------

func _leg_records_resolve() -> void:
	var records := _records(MODEL_ROOT, [])
	_check("O1 every ModelData record is found", records.size() >= 70,
		"%d records under %s" % [records.size(), MODEL_ROOT])
	var bad_path: Array[String] = []
	var unloadable: Array[String] = []
	var flat: Array[String] = []
	for rec in records:
		var id := str(rec.get("id"))
		var asset := str(rec.get("asset_path"))
		if not asset.begins_with("res://data/models/"):
			bad_path.append("%s -> %s" % [id, asset])
		var packed: PackedScene = null
		if ResourceLoader.exists(asset):
			packed = load(asset) as PackedScene
		if packed == null:
			unloadable.append("%s -> %s" % [id, asset])
			continue
		var inst := packed.instantiate()
		var box := _box(inst, Transform3D.IDENTITY)
		inst.free()
		if box.size.x <= 0.01 or box.size.y <= 0.01 or box.size.z <= 0.01:
			flat.append("%s (%.3f, %.3f, %.3f)" % [id, box.size.x, box.size.y, box.size.z])
	_check("O1 every record's asset lives under res://data/models/", bad_path.is_empty(), str(bad_path))
	_check("O1 every record's asset loads as a PackedScene", unloadable.is_empty(), str(unloadable))
	_check("O1 every record's asset has a real extent on all three axes", flat.is_empty(), str(flat))


# --- O2: an actor body is authored on its own feet -------------------------

func _leg_feet_on_origin() -> void:
	var records := _records(MODEL_ROOT, [])
	records.sort_custom(func(a, b): return str(a.get("id")) < str(b.get("id")))
	var off: Array[String] = []
	var allowed_used: Array[String] = []
	var actors := 0
	for rec in records:
		# ACTOR is enum 0 in model_data.gd; a prop or a block is free to sit
		# anywhere in its own space (a wall, a floor plate, a marker).
		if int(rec.get("kind")) != 0:
			continue
		var id := str(rec.get("id"))
		var asset := str(rec.get("asset_path"))
		var packed := load(asset) as PackedScene if ResourceLoader.exists(asset) else null
		if packed == null:
			off.append("%s (asset would not load)" % id)
			continue
		var inst := packed.instantiate()
		var box := _box(inst, Transform3D.IDENTITY)
		inst.free()
		actors += 1
		var bottom := box.position.y
		if absf(bottom) <= FEET_TOL_M + MEASURE_EPS_M:
			print("FEET  %-30s bottom=%+.3f m  on its origin" % [id, bottom])
			continue
		if ALLOWED.has(id):
			allowed_used.append(id)
			print("FEET  %-30s bottom=%+.3f m  ALLOWED: %s" % [id, bottom, str(ALLOWED[id])])
			continue
		off.append("%s %+.3f m" % [id, bottom])
	_check("O2 every actor body is authored on its own feet (|bottom| <= %.2f m or named)" % FEET_TOL_M,
		off.is_empty() and actors > 0,
		"%d actor records measured, off: %s" % [actors, str(off)])
	# An allowance that no record needs any more is a lie about the tree: the
	# table shrinks only when a record is fixed.
	var stale: Array[String] = []
	for id in ALLOWED.keys():
		if not allowed_used.has(str(id)):
			stale.append(str(id))
	_check("O2 every allowance in the table is still needed", stale.is_empty(),
		"stale entries: %s" % str(stale))


# --- O3: a mount turns a body, it never tips it ----------------------------

func _leg_mount_is_yaw_only() -> void:
	for row in MOUNTS:
		var path: String = str(row[0])
		var func_name: String = str(row[1])
		var src := _read(path)
		var body := _function_body(src, func_name)
		var base := path.get_file()
		_check("O3 %s::%s is found and reads as text" % [base, func_name], not body.is_empty(),
			"%d characters" % body.length())
		if body.is_empty():
			continue
		var tilts: Array[String] = []
		for needle in ["rotation.x", "rotation.z", "rotation_degrees", "rotate_x(", "rotate_y(", "rotate_z(", "basis ="]:
			if body.contains(needle):
				tilts.append(needle)
		_check("O3 %s::%s adds no tilt (a yaw only)" % [base, func_name], tilts.is_empty(),
			"found: %s" % str(tilts))
		_check("O3 %s::%s states its yaw" % [base, func_name], body.contains("rotation.y"),
			"the body faces -Z through a yaw")


# --- O4: a body in the real world stands on the local radial --------------

func _leg_world_stand() -> void:
	ProjectSettings.set_setting(RADIUS_SETTING, RADIUS)
	var packed: PackedScene = load(GLOBE_SCENE)
	_check("O4 the globe scene loads", packed != null)
	if packed == null:
		return
	var globe: Node3D = packed.instantiate()
	root.add_child(globe)
	for _i in range(8):
		await process_frame
	# The stand-at-rest law runs on the first physics frame in the tree.
	for _i in range(120):
		await root.get_tree().physics_frame
	var center: Vector3 = globe.get("planet_center")
	var world_root: Node = globe.get_node_or_null("WorldRoot")
	if world_root == null:
		world_root = globe
	var bodies: Array = []
	for n in _enemies(world_root):
		var data = n.get("enemy_data")
		if data == null:
			continue
		if STARTER.has(str(data.get("id"))):
			bodies.append(n)
	_check("O4 the starter plaza carries bodies to judge", bodies.size() >= 3,
		"%d bodies, planet centre %s" % [bodies.size(), str(center)])
	var tilted: Array[String] = []
	var dummy_seen := false
	var dummy_meshes := 0
	for body in bodies:
		var data = body.get("enemy_data")
		var id := str(data.get("id"))
		var rel: Vector3 = (body as Node3D).global_position - center
		var up: Vector3 = rel.normalized()
		var body_up: Vector3 = (body as Node3D).global_transform.basis.y.normalized()
		var tilt: float = rad_to_deg(body_up.angle_to(up))
		var visible := 0
		var model_root: Node3D = body.get_node_or_null("ModelRoot")
		if model_root != null:
			var meshes: Array = []
			_collect_meshes(model_root, meshes)
			for m in meshes:
				if (m as MeshInstance3D).is_visible_in_tree():
					visible += 1
		if id == "training_dummy":
			dummy_seen = true
			dummy_meshes = visible
		print("WORLD %-16s up=%.1f deg off the radial  drawn_meshes=%d" % [id, tilt, visible])
		if tilt > UP_TOL_DEG:
			tilted.append("%s %.1f deg" % [id, tilt])
	_check("O4 every starter body stands up (up within %.0f deg of the radial)" % UP_TOL_DEG,
		tilted.is_empty() and bodies.size() > 0, str(tilted))
	_check("O4 the training dummy is in the world and its body draws",
		dummy_seen and dummy_meshes > 0, "seen=%s meshes=%d" % [str(dummy_seen), dummy_meshes])
	globe.queue_free()


# --- helpers --------------------------------------------------------------

func _records(dir_path: String, out: Array) -> Array:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for name in dir.get_files():
		if not name.ends_with(".tres"):
			continue
		var rec = load(dir_path.path_join(name))
		if rec != null and rec.get_script() != null \
				and str(rec.get_script().resource_path).ends_with("model_data.gd"):
			out.append(rec)
	for sub in dir.get_directories():
		_records(dir_path.path_join(sub), out)
	return out


## The union box of every mesh under `n`, in the space of `to_root`.
func _box(n: Node, to_root: Transform3D) -> AABB:
	var out := AABB()
	var have := false
	var here := to_root
	if n is Node3D:
		here = to_root * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var local: AABB = (n as MeshInstance3D).get_aabb()
		var transformed: AABB = _transform_box(here, local)
		out = transformed if not have else out.merge(transformed)
		have = true
	for c in n.get_children():
		var child := _box(c, here)
		if child.size != Vector3.ZERO:
			out = child if not have else out.merge(child)
			have = true
	return out


func _transform_box(xform: Transform3D, box: AABB) -> AABB:
	var out := AABB(xform * box.position, Vector3.ZERO)
	for i in 8:
		var corner := box.position + Vector3(
			box.size.x if (i & 1) != 0 else 0.0,
			box.size.y if (i & 2) != 0 else 0.0,
			box.size.z if (i & 4) != 0 else 0.0)
		out = out.expand(xform * corner)
	return out


## The text of one function, from its `func` line to the next top-level `func`.
func _function_body(src: String, func_name: String) -> String:
	var start := src.find("func %s(" % func_name)
	if start < 0:
		return ""
	var next := src.find("\nfunc ", start + 1)
	if next < 0:
		return src.substr(start)
	return src.substr(start, next - start)


func _enemies(n: Node) -> Array:
	var out: Array = []
	var script = n.get_script()
	if script != null and str(script.resource_path).ends_with("entities/enemy.gd"):
		out.append(n)
	for c in n.get_children():
		out.append_array(_enemies(c))
	return out


func _collect_meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""
