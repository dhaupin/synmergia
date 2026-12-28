extends SceneTree

## test_enemy_body_mount -- a starter enemy's BODY is drawn, and it stands up.
##
## ROUND 86 ASK. A lane looked at seven live frames from five headings and
## reported that the training dummy's label floated over the grass with nothing
## under it, so the mount was assumed broken. MEASURED HERE, IN THE REAL WORLD:
## the mount is healthy -- the dummy resolves `enemy_training_dummy`, mounts one
## visible mesh 1.05 x 1.72 x 0.84 m, and sits on the walk surface. What was
## broken is that the body LAY ON ITS SIDE: at boot every wildlife body's up was
## **89-90 deg off the local radial**, because `Enemy._face_travel` is the only
## code that stands a body and it runs only while the body STEERS. A wolf stands
## up the first time it walks; the training dummy has no brain, so it never
## did, and a 1.72 m body lying flat is 0.5 m of straw in 0.3 m grass.
##
## Legs:
##   E1  every starter body mounts a ModelRoot with a visible mesh, and no
##       author placeholder still draws beside it
##   E2  every starter body's up is the local radial (within 15 deg)
##   E3  every starter body's origin rides the walk surface (walk + lift, no hover)
##   E4  the model is authored on its own feet (its local bottom is the origin)
##   E5  the training dummy is in the world and its mesh draws (the no-brain case)
##
## Run: godot --headless --path . --script res://tests/test_enemy_body_mount.gd

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const RADIUS := 20000.0
## globe_world.TILE_LIFT: the lift the clipmap DRAWS its mesh at.
const TILE_LIFT := 0.52
## Models are authored with their feet at local y = 0, so the seat adds no
## clearance above the drawn surface (guards already stand this way).
const SEAT_LIFT := 0.0
## The bodies a player meets on the starter plaza.
const STARTER: Array[String] = ["wolf", "thistle_boar", "training_dummy", "slime", "bandit"]
## A body that stands on the surface has its up along the radial. 15 deg allows
## the seat's own tangent noise; lying down measures 89-90.
const UP_TOL_DEG := 15.0
## The seat is authored; this is how far it may drift from the walk law.
const SEAT_TOL_M := 0.10
## The mesh is authored with its feet at its own origin.
const FEET_TOL_M := 0.15

const Receipts = preload("res://tests/support/test_receipts.gd")

var _pass: int = 0
var _fail: int = 0
var _globe: Node3D = null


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
	ProjectSettings.set_setting(RADIUS_SETTING, RADIUS)
	var packed: PackedScene = load(GLOBE_SCENE)
	_check("the globe scene loads", packed != null)
	if packed == null:
		Receipts.finish(_pass, _fail, "ENEMY BODY MOUNT")
		return
	_globe = packed.instantiate()
	root.add_child(_globe)
	for _i in range(8):
		await process_frame
	# The seat law runs on physics frames, and the stand-at-rest law runs on the
	# first one, so this wait is what the gate is actually about.
	for _i in range(120):
		await root.get_tree().physics_frame

	var center: Vector3 = _globe.get("planet_center")
	var radius: float = _globe.get("planet_radius")
	var clipmap = _globe.get("clipmap")
	_check("the world carries a planet frame and a clipmap",
		center != Vector3.ZERO and radius > 0.0 and clipmap != null,
		"center=%s radius=%.1f" % [str(center), radius])
	if clipmap == null:
		Receipts.finish(_pass, _fail, "ENEMY BODY MOUNT")
		return

	var world_root: Node = _globe.get_node_or_null("WorldRoot")
	if world_root == null:
		world_root = _globe
	var bodies: Array = []
	for n in _enemies(world_root):
		var data = n.get("enemy_data")
		if data == null:
			continue
		if STARTER.has(str(data.get("id"))):
			bodies.append(n)
	_check("the starter plaza carries wildlife to judge (%d bodies)" % bodies.size(),
		bodies.size() >= 3)

	var no_mount: Array = []
	var placeholder: Array = []
	var tilted: Array = []
	var mis_seated: Array = []
	var off_feet: Array = []
	var dummy_seen := false
	var dummy_meshes := 0
	for body in bodies:
		var data = body.get("enemy_data")
		var id := str(data.get("id"))
		var model_root: Node3D = body.get_node_or_null("ModelRoot")
		var meshes: Array = []
		if model_root != null:
			_collect_meshes(model_root, meshes)
		var visible := 0
		for m in meshes:
			if (m as MeshInstance3D).is_visible_in_tree():
				visible += 1
		# T097: a body past its record's LOD distance draws ModelRootLOD<n>
		# instead of ModelRoot (both are the body, one per distance). Count
		# the shown variant's visible meshes too, so E1 still asks "is the
		# body drawn".
		if visible == 0 and model_root != null:
			for c in body.get_children():
				if str(c.name).begins_with("ModelRootLOD") and (c as Node3D).visible:
					var lod_meshes: Array = []
					_collect_meshes(c, lod_meshes)
					for m in lod_meshes:
						if (m as MeshInstance3D).is_visible_in_tree():
							visible += 1
		if model_root == null or visible == 0:
			no_mount.append("%s (root=%s meshes=%d visible=%d)" % [id, str(model_root != null), meshes.size(), visible])
		if id == "training_dummy":
			dummy_seen = true
			dummy_meshes = visible
		# A model that mounted hides the author's placeholder. A placeholder
		# that still draws is two bodies in one place.
		for c in body.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).is_visible_in_tree():
				placeholder.append("%s: %s" % [id, str(c.name)])

		var rel: Vector3 = body.global_position - center
		var dir: Vector3 = rel.normalized()
		var body_up: Vector3 = body.global_transform.basis.y.normalized()
		var tilt: float = rad_to_deg(body_up.angle_to(dir))
		if tilt > UP_TOL_DEG:
			tilted.append("%s %.1f deg" % [id, tilt])

		var ground: float = float(clipmap.walk_surface_h(dir))
		var want: float = ground + TILE_LIFT + SEAT_LIFT
		var got: float = rel.length() - radius
		if absf(got - want) > SEAT_TOL_M:
			mis_seated.append("%s %.2f vs %.2f m" % [id, got, want])

		var bottom: float = _local_bottom(body, meshes)
		if absf(bottom) > FEET_TOL_M:
			off_feet.append("%s %.2f m" % [id, bottom])

		print("BODY %-16s meshes=%d visible=%d tilt=%.1f deg seat=%.2f/%.2f m local_bottom=%.2f m" % [
			id, meshes.size(), visible, tilt, got, want, bottom])

	_check("E1 every starter body mounts a visible mesh", no_mount.is_empty(), str(no_mount))
	_check("E1b no author placeholder draws beside a mounted model",
		placeholder.is_empty(), str(placeholder))
	_check("E2 every starter body STANDS on the surface (up == local radial)",
		tilted.is_empty(), str(tilted))
	_check("E3 every starter body rides the walk surface (walk + lift, no hover)",
		mis_seated.is_empty(), str(mis_seated))
	_check("E4 every model is authored on its own feet", off_feet.is_empty(), str(off_feet))
	_check("E5 the training dummy is in the world and its mesh draws",
		dummy_seen and dummy_meshes > 0, "seen=%s meshes=%d" % [str(dummy_seen), dummy_meshes])

	Receipts.finish(_pass, _fail, "ENEMY BODY MOUNT")


## Every enemy under the world root, by script path (the body is an Enemy, and
## a town guard is not).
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


## The lowest point of the mounted model measured in the BODY's own space, so a
## tilted body cannot fake a low or high number. Zero means the model's feet are
## the body's origin, which is the law.
func _local_bottom(body: Node3D, meshes: Array) -> float:
	var lowest := INF
	var to_body: Transform3D = body.global_transform.affine_inverse()
	for m in meshes:
		if not (m as MeshInstance3D).is_visible_in_tree():
			continue
		var mi := m as MeshInstance3D
		var ab: AABB = mi.get_aabb()
		var xform: Transform3D = to_body * mi.global_transform
		for corner in _corners(ab):
			var p: Vector3 = xform * corner
			lowest = minf(lowest, p.y)
	return lowest if lowest != INF else 0.0


func _corners(ab: AABB) -> Array:
	var out: Array = []
	for xi in [ab.position.x, ab.end.x]:
		for yi in [ab.position.y, ab.end.y]:
			for zi in [ab.position.z, ab.end.z]:
				out.append(Vector3(xi, yi, zi))
	return out
