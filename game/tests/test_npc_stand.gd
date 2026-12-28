## test_npc_stand -- every NPC body stands on ITS OWN radial, and keeps its yaw.
##
## The defect (measured in the real world, 2026-12-14): all nine capitol NPCs
## stood 87.1-87.3 deg off their own radial -- on their side -- while the eight
## village NPCs measured 0.0 deg. `GlobeWorld._align_radial` writes a LOCAL
## basis (`node.basis = Basis(east, dir, ...)`) and the roster reparents a
## capitol body under `capitol_monolith`, whose own basis is a tangent frame,
## so the monolith's rotation composed with the alignment. A body that derives
## its up from its own seat cannot be wrong by parenting, which is why the law
## lives on `NPCEntity` (the same one-frame stand `Enemy._stand_at_rest` does).
##
## Legs:
##   U1  negative control: a body aligned the OLD way under a rotated parent
##       measures > 80 deg off its radial (the measurement can say NO)
##   U2  stand_on_radial(radial) puts the body's up on the radial (< 0.01 deg)
##   U3  the yaw is KEPT: the face the body had is the face it has after
##   U4  an empty up is refused and the basis is left alone
##   W1  the world carries a town roster to judge (>= 8 bodies)
##   W2  every live NPC's up is its own radial (< 2 deg)
##   W3  every mounted NPC model carries the half turn (face +Z -> body -Z)
##   W4  every live NPC draws at least one visible mesh (base or shown LOD root)
##   W5  every live NPC's FACE points at the plaza (the inward tangent), because
##       `_face_npc` used to compute a zero vector and never turned anybody
##
## Run: godot --headless --path game --script res://tests/test_npc_stand.gd

extends SceneTree

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const NPC_SCRIPT := "res://core/entities/npc_entity.gd"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const RADIUS := 20000.0
## A standing body's up matches its radial. 2 deg admits the seat's own noise;
## lying down measures ~87 (the defect) and upside down ~180.
const UP_TOL_DEG := 2.0
## The mount turns the model's +Z face onto the body's -Z forward.
const MOUNT_YAW := PI
const MOUNT_YAW_TOL := 0.01
## An NPC faces the plaza centre. The seat's own tangent noise allows a few
## degrees; a body that was never turned measured 89.9-90.9 deg off inward.
const FACE_TOL_DEG := 15.0

const TerrainGenRef := preload("res://scenes/worlds/terrain_gen.gd")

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
	await process_frame
	_leg_law()
	await _leg_world()
	print("NPC STAND: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## The law itself, on a body placed the way the world places a capitol NPC.
func _leg_law() -> void:
	var radial := Vector3(0.9988, 0.0504, 0.0).normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(radial).normalized()
	# The capitol monolith's own basis (globe_world's capitol_basis shape).
	var parent := Node3D.new()
	parent.name = "CapitolParent"
	parent.basis = Basis(east, radial, east.cross(radial).normalized())
	root.add_child(parent)
	var script: GDScript = load(NPC_SCRIPT)
	_check("the NPC script loads", script != null)
	if script == null:
		return
	var body: Node3D = script.new()
	body.name = "StandProbe"
	parent.add_child(body)
	# The OLD alignment: a LOCAL basis of the tangent frame at the seat.
	body.basis = Basis(east, radial, east.cross(radial).normalized())
	# This probe drives the law itself; the body's own first-frame stand would
	# otherwise re-run it against PlayerManager's frame between legs.
	body.set("_stood_once", true)

	var up_old: Vector3 = body.global_transform.basis.y.normalized()
	var tilt_old: float = rad_to_deg(up_old.angle_to(radial))
	_check("U1 negative control: a local-basis align under a rotated parent is sideways",
		tilt_old > 80.0, "%.1f deg off the radial (world up %s)" % [tilt_old, str(up_old)])

	var face_before: Vector3 = -body.global_transform.basis.z
	face_before = (face_before - radial * face_before.dot(radial)).normalized()
	body.stand_on_radial(radial)
	var up_new: Vector3 = body.global_transform.basis.y.normalized()
	var tilt_new: float = rad_to_deg(up_new.angle_to(radial))
	_check("U2 stand_on_radial puts the up on the radial",
		tilt_new < 0.01, "%.3f deg off the radial" % tilt_new)
	var face_after: Vector3 = -body.global_transform.basis.z
	face_after = (face_after - radial * face_after.dot(radial)).normalized()
	var kept: float = rad_to_deg(face_before.angle_to(face_after))
	_check("U3 the authored yaw survives the stand",
		kept < 0.01, "the face moved %.3f deg" % kept)

	var before_basis: Basis = body.global_transform.basis
	body.stand_on_radial(Vector3.ZERO)
	_check("U4 an empty up is refused (the basis is untouched)",
		body.global_transform.basis.is_equal_approx(before_basis),
		"basis %s" % str(body.global_transform.basis))
	body.queue_free()
	parent.queue_free()


## The live world: every NPC body, measured on its own seat.
func _leg_world() -> void:
	ProjectSettings.set_setting(RADIUS_SETTING, RADIUS)
	var packed: PackedScene = load(GLOBE_SCENE)
	_check("the globe scene loads", packed != null)
	if packed == null:
		return
	var globe: Node3D = packed.instantiate()
	root.add_child(globe)
	for _i in range(8):
		await process_frame
	# The seat law runs on physics frames; the stand law runs on the first one.
	for _i in range(120):
		await root.get_tree().physics_frame
	var center: Vector3 = globe.get("planet_center")
	_check("the world carries a planet frame", center != Vector3.ZERO, "center=%s" % str(center))
	if center == Vector3.ZERO:
		return
	var bodies: Array = []
	_collect_npcs(root, bodies)
	_check("W1 the world seats a town roster to judge", bodies.size() >= 8,
		"%d live NPC bodies" % bodies.size())
	if bodies.is_empty():
		return
	var tilted: Array = []
	var unyawed: Array = []
	var undrawn: Array = []
	var turned_away: Array = []
	# The roster authors TWO family frames: village rows ride SPAWN_CENTER and
	# capitol rows ride capitol_plaza_dir(), each facing its own plaza. A body's
	# frame is the nearer of the two, which is the same pair of centres the world
	# places from -- reading only one would call eight correct bodies wrong.
	var spawn_dir: Vector3 = (TerrainGenRef.SPAWN_CENTER as Vector3).normalized()
	var capitol_dir: Vector3 = (TerrainGenRef.capitol_plaza_dir() as Vector3).normalized()
	for body in bodies:
		var npc = body.get("npc_data")
		var id: String = str(npc.id) if npc != null else "?"
		var up: Vector3 = (body.global_position - center).normalized()
		var tilt: float = rad_to_deg((body.global_transform.basis.y as Vector3).normalized().angle_to(up))
		if tilt > UP_TOL_DEG:
			tilted.append("%s %.1f deg" % [id, tilt])
		var model: Node = body.get_node_or_null("ModelRoot")
		var yaw_err: float = 999.0
		var meshes: int = 0
		if model != null:
			yaw_err = absf(wrapf((model as Node3D).rotation.y - MOUNT_YAW, -PI, PI))
			meshes = _visible_meshes(model)
		# T097 actor LOD: a body past its record's LOD distance draws
		# ModelRootLOD<n> instead of ModelRoot (both are the body, one per
		# distance). Count the shown variant's visible meshes too, so W4
		# still asks "is the body drawn".
		if meshes == 0:
			for c in body.get_children():
				if str(c.name).begins_with("ModelRootLOD") and (c as Node3D).visible:
					meshes += _visible_meshes(c)
		if yaw_err > MOUNT_YAW_TOL:
			unyawed.append("%s yaw=%.3f" % [id, (model as Node3D).rotation.y if model != null else NAN])
		if meshes == 0:
			undrawn.append(id)
		# The face is the body's -Z (the model's +Z after the mount's half turn).
		var plaza: Vector3 = spawn_dir if up.angle_to(spawn_dir) < up.angle_to(capitol_dir) else capitol_dir
		var inward: Vector3 = plaza.slide(up)
		var face_off := 999.0
		if inward.length_squared() > 0.000000001:
			inward = inward.normalized()
			var face: Vector3 = -(body.global_transform.basis.z as Vector3)
			face = (face - up * face.dot(up)).normalized()
			face_off = rad_to_deg(face.angle_to(inward))
			if face_off > FACE_TOL_DEG:
				turned_away.append("%s %.1f deg off inward" % [id, face_off])
		print("STAND %-26s tilt=%5.2f deg mount_yaw=%.3f meshes=%d face_off_inward=%5.1f deg" % [
			id, tilt, MOUNT_YAW - yaw_err, meshes, face_off])
	_check("W2 every live NPC stands on its own radial", tilted.is_empty(), str(tilted))
	_check("W3 every mounted NPC model carries the half turn", unyawed.is_empty(), str(unyawed))
	_check("W4 every live NPC draws a visible mesh", undrawn.is_empty(), str(undrawn))
	_check("W5 every live NPC faces the plaza (the inward tangent)",
		turned_away.is_empty(), str(turned_away))


func _collect_npcs(n: Node, out: Array) -> void:
	var script = n.get_script()
	if script != null and str(script.resource_path).ends_with("core/entities/npc_entity.gd"):
		out.append(n)
	for c in n.get_children():
		_collect_npcs(c, out)


func _visible_meshes(n: Node) -> int:
	var total := 0
	if n is MeshInstance3D and (n as MeshInstance3D).is_visible_in_tree():
		total += 1
	for c in n.get_children():
		total += _visible_meshes(c)
	return total
