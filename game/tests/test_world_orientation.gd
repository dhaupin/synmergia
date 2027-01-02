## test_world_orientation -- the WHOLE view is level: camera, bodies, props.
##
## Round 119 fixed the hero body (it stood 88.2 deg off its radial). The frames
## that proved it were taken by a THROWAWAY probe camera, and those frames read
## as "the whole world is on its side": the camera in that staging had no level
## law, so a receipt nobody plays was used to judge orientation. A frame is only
## a receipt of the view it was taken from.
##
## This gate measures the view a PLAYER gets, in numbers, so no one has to trust
## a frame again. It boots the REAL globe radius, and that is honest here: this
## world's spawn seat is 90 deg off world +Y (lat 0), so a body that forgot its
## seat cannot hide at the pole. A 100 m boot was tried first and REFUSED: the
## content is authored in metres on the 20 km sphere, so the town roster lands
## ~600 m out -- off a 100 m globe -- and every body then measures as sideways
## against a radial it does not stand on. A gate must stage bodies where the
## world really seats them.
##
## Legs:
##   O1  the hero carries the live camera rig (CameraPivot + Camera3D)
##   O2  the camera is LEVEL at rest: its right vector is in the horizon
##   O3  a 90 deg yaw keeps it level (yaw never rolls)
##   O4  a look pitch keeps it level (pitch never rolls)
##   O5  the camera's up is the hero's own seat (not world +Y)
##   O6  the hero body stands on its radial
##   O7  the hero's face is on the horizon (not nose-down)
##   O8  the hero's mounted species model stands on the same radial
##   O9  every live NPC stands on its own radial (worst body named)
##   O10 every live enemy stands on its own radial (worst body named)
##   O11 every live prop (tree / batched instance) grows along its own radial
##       (worst named)
##   O12 negative control: a world-up body at this seat measures as sideways
##
## Run: godot --headless --path game --script res://tests/test_world_orientation.gd
extends SceneTree

const SEAT_LAW_SCRIPT := "res://core/world/seat_law.gd"
const NPC_SCRIPT_TAIL := "core/entities/npc_entity.gd"
const ENEMY_SCRIPT_TAIL := "entities/enemy.gd"
## A body or camera whose up matches the seat within this is level. The defect
## measured 87-88 deg; the noise a real seat carries is well under half a degree.
const LEVEL_TOL_DEG := 2.0
const BODY_TOL_DEG := 3.0
const FACE_TOL_DOT := 0.05
## A tree grows along the radial at its own seat. Lying props measured ~90.
const PROP_TOL_DEG := 15.0
## The radius the content is authored for (metres). The spawn seat is at lat 0,
## so its up is 90 deg off world +Y: the pole cannot excuse a body here.
const OPEN_WORLD_M := 20000.0
const SETTLE_FRAMES := 120
const MOUNT_WAIT_FRAMES := 120
## The camera roll a perfect pivot produces (Basis(east, up, -north)).
const ROLL_TOL_DEG := 1.15

var _pass: int = 0
var _fail: int = 0
## How many measured sets REACHED their report line. A measure that dies on a
## wrong type (a Node read as a Dictionary) returns silently and would leave a
## leg that never printed -- a passing gate with a dead leg is a lie.
var _sets_measured: int = 0
const EXPECTED_SETS := 3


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
	await _leg_world()
	print("WORLD ORIENTATION: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## The live world: one boot, every body and the camera the player really gets.
func _leg_world() -> void:
	var boot = load("res://tests/support/globe_boot.gd")
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	var hero: Node3D = boot.player(globe)
	_check("O1 the globe boots the hero with the live camera rig",
		globe != null and hero != null and hero.get_node_or_null("CameraPivot/Camera3D") != null,
		"globe=%s hero=%s" % [str(globe != null), str(hero != null)])
	if hero == null:
		return
	var pivot: Node3D = hero.get_node_or_null("CameraPivot")
	# The seat law, the stand law and the floating-origin rebase all run on
	# physics frames: settle before reading the planet frame.
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	# The scene owns planet_center; the body carries its own copy. Read the body
	# second, because the floating origin moves the scene's centre. A PROTOTYPE
	# boot that never rebased the world carries (0,0,0), which is a real centre,
	# so zero is never a refusal here -- an empty up is.
	var center: Vector3 = globe.get("planet_center") if globe != null else Vector3.ZERO
	if center == Vector3.ZERO and "planet_center" in hero:
		center = hero.get("planet_center")

	# -- the camera the player gets -------------------------------------
	var up: Vector3 = _seat_up(hero, center)
	if "up_direction" in hero and (hero.get("up_direction") as Vector3).length_squared() > 0.5:
		up = (hero.get("up_direction") as Vector3).normalized()
	_check("O1b the hero resolves a seat up that agrees with its own radial",
		pivot != null and up.length_squared() > 0.5 and up.angle_to(_seat_up(hero, center)) < 0.02,
		"seat up %s vs radial %s (planet centre %s)" % [str(up), str(_seat_up(hero, center)), str(center)])
	if pivot == null:
		await boot.teardown(globe, self)
		return

	_check("O5 the camera's seat is the hero's radial, not world +Y",
		up.angle_to(Vector3.UP) > 0.2,
		"seat up %s, %.1f deg off world +Y" % [str(up), rad_to_deg(up.angle_to(Vector3.UP))])
	var rest_roll: float = _roll_deg(pivot, up)
	_check("O2 the live camera is LEVEL at rest (yaw 0, pitch 0)",
		rest_roll < ROLL_TOL_DEG, "roll %.3f deg" % rest_roll)
	_check("O5b the camera's own up tracks the seat",
		pivot.global_transform.basis.y.normalized().dot(up) > 0.99,
		"cam up . seat up = %.4f" % pivot.global_transform.basis.y.normalized().dot(up))

	hero.set("look_yaw", 0.0)
	hero.set("look_pitch", 0.0)
	hero.orbit_camera(PI / 2.0, 0.0)
	await _physics(2)
	var yaw_roll: float = _roll_deg(pivot, up)
	_check("O3 a 90 deg yaw keeps the camera level", yaw_roll < ROLL_TOL_DEG,
		"roll %.3f deg (yaw %.1f deg)" % [yaw_roll, rad_to_deg(float(hero.get("look_yaw")))])

	hero.set("look_yaw", 0.0)
	hero.set("look_pitch", 0.0)
	hero.orbit_camera(0.0, 0.6)
	await _physics(2)
	var pitch_roll: float = _roll_deg(pivot, up)
	_check("O4 a look pitch keeps the camera level", pitch_roll < ROLL_TOL_DEG,
		"roll %.3f deg (pitch %.1f deg)" % [pitch_roll, rad_to_deg(float(hero.get("look_pitch")))])
	hero.set("look_pitch", 0.0)
	await _physics(2)

	# -- the hero ---------------------------------------------------------
	var hero_tilt: float = _tilt_deg(hero, up)
	_check("O6 the hero body stands on its radial",
		hero_tilt < LEVEL_TOL_DEG, "%.2f deg off the radial" % hero_tilt)
	var face_dot: float = (-(hero.global_transform.basis.z as Vector3)).normalized().dot(up)
	_check("O7 the hero's face is on the horizon (not nose-down)",
		absf(face_dot) < FACE_TOL_DOT, "-Z . up = %.3f" % face_dot)
	var model: Node3D = null
	for _i in range(MOUNT_WAIT_FRAMES):
		model = hero.get("body_model") if "body_model" in hero else null
		if model != null:
			break
		await process_frame
	_check("O8a the hero's species model is mounted", model != null)
	if model != null:
		var model_tilt: float = _tilt_deg(model, up)
		_check("O8 the hero's mounted model stands on the same radial",
			model_tilt < LEVEL_TOL_DEG, "%.2f deg off the radial" % model_tilt)

	# -- every live NPC ---------------------------------------------------
	var npcs: Array = []
	_collect(root, NPC_SCRIPT_TAIL, npcs)
	_check("O9a the world seats a town roster to judge", npcs.size() >= 8,
		"%d live NPC bodies" % npcs.size())
	_measure_set("O9 every live NPC stands on its own radial", npcs, center, BODY_TOL_DEG)

	# -- every live enemy -------------------------------------------------
	var enemies: Array = []
	_collect(root, ENEMY_SCRIPT_TAIL, enemies)
	_check("O10a the starter plaza seats wildlife to judge", enemies.size() >= 3,
		"%d live enemy bodies" % enemies.size())
	_measure_set("O10 every live enemy stands on its own radial", enemies, center, BODY_TOL_DEG)

	# -- every live prop --------------------------------------------------
	# Props are measured where they are DRAWN: a near tree is its own node, and a
	# far tree rides a MultiMesh instance. Both carry the tangent frame's up on
	# their own +Y, so one measure serves both. The origin of an instance IS its
	# seat (the layer places `dir * (radius + lift + h)`), so the radial is read
	# from the same transform that draws it.
	var props: Array = []
	var prop_root: Node = _find_named(root, "PropLayerRoot")
	if prop_root != null:
		_collect_named_prefix(prop_root, "Tree", props)
	var prop_count: int = props.size()
	if prop_count < 3:
		props.clear()
		_collect_multimeshes(prop_root, props, 24)
		prop_count = props.size()
	_check("O11a the prop lane drew props to judge", prop_count >= 3,
		"%d props (prop root %s)" % [prop_count, "found" if prop_root != null else "ABSENT in this boot"])
	_measure_transforms("O11 every drawn prop grows along its own radial", props, center, PROP_TOL_DEG)

	# -- the measurement can say NO ---------------------------------------
	var law: GDScript = load(SEAT_LAW_SCRIPT)
	var probe := Node3D.new()
	probe.name = "OrientationProbe"
	root.add_child(probe)
	# A body that never re-derived its up keeps world +Y. The seat is the hero's
	# own, so the control is judged exactly where the camera stands.
	probe.global_position = hero.global_position
	var control: float = float(law.tilt_deg(probe, up))
	_check("O12 negative control: a world-up body at this seat measures as sideways",
		control > 60.0, "%.1f deg off this seat's radial" % control)
	probe.free()

	# -- the planet frame is answered by PRESENCE, not by a zero centre ----
	# A small globe (the 1200 m moon, the 100 m bench) sits on the world ORIGIN,
	# so its centre is (0,0,0) -- a legal centre. The older laws read zero as "no
	# planet frame" and stood every body on world +Y, a lying body on those
	# globes. Force the live centre to the origin for one measurement window (no
	# await inside it) and ask the one law.
	if globe != null and "planet_center" in globe:
		var saved_globe: Vector3 = globe.get("planet_center")
		var saved_hero: Vector3 = hero.get("planet_center") if "planet_center" in hero else Vector3.ZERO
		globe.set("planet_center", Vector3.ZERO)
		if "planet_center" in hero:
			hero.set("planet_center", Vector3.ZERO)
		var zero_up: Vector3 = law.planet_up(hero)
		var zero_radial: Vector3 = hero.global_position.normalized()
		_check("O14 a centre at the world origin still seats the body (presence, not value)",
			law.has_planet_frame(hero) and zero_up.dot(zero_radial) > 0.999,
			"up %s vs radial from the origin %s (dot %.4f)" % [str(zero_up), str(zero_radial), zero_up.dot(zero_radial)])
		globe.set("planet_center", saved_globe)
		if "planet_center" in hero:
			hero.set("planet_center", saved_hero)

	# -- ONE owner for the stand law --------------------------------------
	if not enemies.is_empty():
		var e: Node3D = enemies[0] as Node3D
		var own: Vector3 = e.call("_surface_up") if e.has_method("_surface_up") else Vector3.ZERO
		var law_up: Vector3 = law.planet_up(e)
		_check("O15 an enemy's up is the ONE seat law (no second copy)",
			own.length_squared() > 0.5 and own.distance_to(law_up) < 0.001,
			"%s: enemy %s vs law %s" % [str(e.name), str(own), str(law_up)])

	_check("O13 every measured set reported (no silently dead leg)",
		_sets_measured == EXPECTED_SETS,
		"%d of %d sets reported" % [_sets_measured, EXPECTED_SETS])

	await boot.teardown(globe, self)


## The camera's roll: the angle between its right vector and the horizon. A level
## camera keeps its right vector IN the tangent plane (x . up == 0).
func _roll_deg(pivot: Node3D, up: Vector3) -> float:
	var right: Vector3 = pivot.global_transform.basis.x.normalized()
	return rad_to_deg(asin(clampf(absf(right.dot(up)), 0.0, 1.0)))


## A body's up against the seat it should stand on.
func _tilt_deg(node: Node3D, up: Vector3) -> float:
	var body_up: Vector3 = node.global_transform.basis.y.normalized()
	return rad_to_deg(body_up.angle_to(up.normalized()))


## The seat's own up for a body: the radial from the planet centre.
func _seat_up(body: Node3D, center: Vector3) -> Vector3:
	var rel: Vector3 = body.global_position - center
	if rel.length() < 0.001:
		return Vector3.UP
	return rel.normalized()


## Measure a whole set against EACH body's own radial, name the worst, and fail
## with the offenders listed (never a bare boolean).
func _measure_set(label: String, nodes: Array, center: Vector3, tol: float) -> void:
	if nodes.is_empty():
		_check(label, false, "no body in the set: nothing was measured")
		return
	var offenders: Array = []
	var worst: Node3D = null
	var worst_deg: float = -1.0
	for n in nodes:
		var body: Node3D = n as Node3D
		if body == null or not is_instance_valid(body):
			continue
		var deg: float = _tilt_deg(body, _seat_up(body, center))
		if deg > worst_deg:
			worst_deg = deg
			worst = body
		if deg > tol:
			offenders.append("%s %.1f deg" % [str(body.name), deg])
	_check(label, offenders.is_empty(), "%d bodies, worst %s %.2f deg%s" % [
		nodes.size(),
		worst.name if worst != null else "?",
		worst_deg,
		("; OFF: " + str(offenders)) if not offenders.is_empty() else ""])
	_sets_measured += 1


## Measure DRAW transforms: a prop's up is its own +Y, and its seat is the
## origin of the same transform the renderer draws.
func _measure_transforms(label: String, items: Array, center: Vector3, tol: float) -> void:
	if items.is_empty():
		_check(label, false, "no prop transform in the set: nothing was measured")
		return
	var offenders: Array = []
	var worst_name: String = "?"
	var worst_deg: float = -1.0
	for item in items:
		var xform: Transform3D = item["xform"]
		var seat: Vector3 = (xform.origin - center).normalized() if (xform.origin - center).length() > 0.001 else Vector3.UP
		var prop_up: Vector3 = xform.basis.y.normalized() if xform.basis.y.length_squared() > 0.000001 else Vector3.ZERO
		var deg: float = 180.0 if prop_up == Vector3.ZERO else rad_to_deg(prop_up.angle_to(seat))
		if deg > worst_deg:
			worst_deg = deg
			worst_name = str(item["name"])
		if deg > tol:
			offenders.append("%s %.1f deg" % [str(item["name"]), deg])
	_check(label, offenders.is_empty(), "%d props, worst %s %.2f deg%s" % [
		items.size(), worst_name, worst_deg,
		("; OFF: " + str(offenders)) if not offenders.is_empty() else ""])
	_sets_measured += 1


func _physics(frames: int) -> void:
	for _i in range(frames):
		await physics_frame


## Bodies are found by the script that owns them, never by node name: a name is
## authored per scene, the script is the law.
func _collect(n: Node, script_tail: String, out: Array) -> void:
	var script = n.get_script()
	if script != null and str(script.resource_path).ends_with(script_tail):
		out.append(n)
	for c in n.get_children():
		_collect(c, script_tail, out)


## Props are collected as {name, xform} either way (a node, or a batch
## instance), so one measure reads both and cannot half-run on a wrong type.
func _collect_named_prefix(n: Node, prefix: String, out: Array) -> void:
	if n is Node3D and str(n.name).begins_with(prefix):
		out.append({"name": str(n.name), "xform": (n as Node3D).global_transform})
	for c in n.get_children():
		_collect_named_prefix(c, prefix, out)


## Batched props (far trees, tufts, stones) have no node of their own: sample
## their instance transforms, which are the transforms really drawn.
func _collect_multimeshes(n: Node, out: Array, cap: int) -> void:
	if n == null:
		return
	if n is MultiMeshInstance3D:
		var mmi := n as MultiMeshInstance3D
		var mm: MultiMesh = mmi.multimesh
		if mm != null and mm.instance_count > 0:
			var step: int = maxi(1, mm.instance_count / 8)
			var i: int = 0
			while i < mm.instance_count and out.size() < cap:
				out.append({"name": "%s[%d]" % [str(mmi.name), i], "xform": mm.get_instance_transform(i)})
				i += step
	for c in n.get_children():
		_collect_multimeshes(c, out, cap)


func _find_named(n: Node, name_wanted: String) -> Node:
	if str(n.name) == name_wanted:
		return n
	for c in n.get_children():
		var hit: Node = _find_named(c, name_wanted)
		if hit != null:
			return hit
	return null
