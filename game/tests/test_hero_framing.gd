## test_hero_framing - the hero is IN the frame, not behind the action bar.
##
## The defect (round 141, real 800x450 frame): the globe camera sat at
## CAMERA_SEAT (0, 2.2, 4.5) with no pitch and looked horizontally, so a
## 1.675 m body 1 m below the camera origin projected into the bottom ~25% of
## the screen -- exactly the band the skill bar owns. Only the top of the head
## showed above the bar; the rest of the hero was behind it.
##
## Legs:
##   1. the authored pitch is a sane downward angle and the seat is the pinned
##      (0, 2.2, 4.5)
##   2. the globe scene WIRES both from the body's constants -- the seat is not
##      re-inlined as a literal
##   3. a real mounted hero, projected through the authored camera, puts its
##      head in the upper 65% and its feet inside the frame, with the body at
##      least 15% of the viewport tall
##   4. the negative control: the SAME camera with pitch 0 drops the head by at
##      least 15% of the viewport -- the pitch is what frames the body
##   5. the authored camera really looks down along the body's up
extends SceneTree

const HERO_BODY := "res://entities/globe_player.gd"
const SCENE_SRC := "res://scenes/worlds/globe_world.gd"
const CHARACTER := "res://core/schemas/character_data.gd"
const HEAD_MAX_FRACTION := 0.65
const FEET_MAX_FRACTION := 0.95
const MIN_BODY_FRACTION := 0.15
const CONTROL_DROP_FRACTION := 0.15

var _passed := 0
var _failed := 0


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _initialize() -> void:
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		push_error("FAIL: no DataService autoload")
		quit(1)
		return
	if not ds._loaded:
		ds.load_all_data()

	var gm = root.get_node_or_null("GameManager")
	var body := _hero("human", "male", gm)
	await process_frame
	await process_frame
	await process_frame
	await process_frame
	if body == null:
		_fail("the globe body could not be built under root")
		_finish()
		return

	var pitch: float = float(body.CAMERA_PITCH_DEG)
	_check(pitch < 0.0 and pitch >= -35.0 and pitch <= -5.0,
			"the authored camera pitch looks down (%.1f deg)" % pitch)
	_check(body.CAMERA_SEAT == Vector3(0, 2.2, 4.5),
			"the walk camera seat is the pinned (0, 2.2, 4.5)")

	var scene_src := FileAccess.get_file_as_string(SCENE_SRC)
	_check(scene_src.contains("cam.position = player.CAMERA_SEAT"),
			"the globe scene reads the seat from the body constant")
	_check(scene_src.contains("cam.rotation.x = deg_to_rad(player.CAMERA_PITCH_DEG)"),
			"the globe scene applies the body's framing pitch")
	_check(not scene_src.contains("Vector3(0, 2.2, 4.5)"),
			"the seat is not re-inlined as a literal in the globe scene")

	var model: Node3D = body.get_node_or_null("ModelRoot")
	_check(model != null, "the hero mounted a species body")
	if model == null:
		_finish()
		return
	# Framing is geometry, not gravity: pin the body to a level frame so the
	# test measures the camera, not a free-fall through empty space.
	body.set_physics_process(false)
	body.global_transform = Transform3D(Basis.IDENTITY, Vector3.ZERO)
	await process_frame
	var bounds := _world_bounds(model)
	_check(bounds.size.y > 1.4 and bounds.size.y < 2.0,
			"the mounted body is a real figure (%.3f m tall)" % bounds.size.y)
	var cam := _camera(body, pitch)
	await process_frame
	var view: Vector2 = root.get_visible_rect().size
	var centre := Vector2(bounds.get_center().x, bounds.get_center().z)
	var head: Vector2 = cam.unproject_position(Vector3(centre.x, bounds.end.y, centre.y))
	var feet: Vector2 = cam.unproject_position(Vector3(centre.x, bounds.position.y, centre.y))
	var head_f := head.y / view.y
	var feet_f := feet.y / view.y
	var body_f := (feet.y - head.y) / view.y
	_check(head_f < HEAD_MAX_FRACTION,
			"the head projects in the upper %.0f%% (%.3f)" % [HEAD_MAX_FRACTION * 100.0, head_f])
	_check(feet_f <= FEET_MAX_FRACTION,
			"the feet stay inside the frame (%.3f)" % feet_f)
	_check(body_f >= MIN_BODY_FRACTION,
			"the body fills at least %.0f%% of the viewport (%.3f)" % [MIN_BODY_FRACTION * 100.0, body_f])

	var fwd: Vector3 = -cam.global_transform.basis.z
	var up: Vector3 = body.global_transform.basis.y.normalized()
	_check(fwd.dot(up) < -0.15,
			"the camera looks down along the body's up (%.3f)" % fwd.dot(up))

	var flat := _camera(body, 0.0)
	var flat_head: Vector2 = flat.unproject_position(Vector3(centre.x, bounds.end.y, centre.y))
	var drop := (flat_head.y - head.y) / view.y
	_check(drop >= CONTROL_DROP_FRACTION,
			"pitch 0 drops the head by %.0f%% of the viewport (%.3f)" % [CONTROL_DROP_FRACTION * 100.0, drop])
	_leg_camera_state(body)
	_finish()


## The seat is a property of the STATE, and the walk seat is what a walking
## hero gets. A wing 6.2-7.0 m wide at the walk seat filled the whole frame
## (the T0G0BK glide receipt), so a glide pulls the rig up and back -- and only
## while gliding. The mount branch used to move the seat one way and never put
## it back, so this leg walks the mount round trip too.
func _leg_camera_state(body: Node) -> void:
	var pivot: Node3D = body.get_node_or_null("CameraPivot")
	var seat: Camera3D = pivot.get_node_or_null("Camera3D") if pivot != null else null
	_check(seat != null, "the hero carries the rig's own camera")
	if seat == null:
		return
	var up: Vector3 = body.global_transform.basis.y.normalized()
	var north: Vector3 = -body.global_transform.basis.z
	var east: Vector3 = body.global_transform.basis.x
	body._place_camera_pivot(up, north, east)
	_check(seat.position == body.CAMERA_SEAT,
			"a walking hero keeps the walk seat (%.2f, %.2f, %.2f)"
			% [seat.position.x, seat.position.y, seat.position.z])

	var glide: Vector3 = body.GLIDE_CAMERA_SEAT
	_check(glide.y > body.CAMERA_SEAT.y and glide.z > body.CAMERA_SEAT.z,
			"the glide seat is higher and further back (%.2f m up, %.2f m back)"
			% [glide.y, glide.z])

	body.glider = load("res://core/frame/srv/glider_state.gd").new()
	body.glider.state = body.glider.State.GLIDING
	_check(body.is_gliding(), "the machine reports the wing open")
	body._place_camera_pivot(up, north, east)
	_check(seat.position == glide,
			"an open wing gets the glide seat (%.2f, %.2f, %.2f)"
			% [seat.position.x, seat.position.y, seat.position.z])

	# The seat has to look DOWN over the wing, not through it: the worn
	# visual's own top, in the body's frame, is the bar to clear.
	var wing_top := _worn_wing_top(body)
	_check(wing_top > 0.0, "the worn wing has a measurable top (%.2f m)" % wing_top)
	_check(glide.y > wing_top + 0.3,
			"the glide seat clears the wing it frames (%.2f m vs %.2f m)"
			% [glide.y, wing_top])

	body.glider.state = body.glider.State.GROUNDED
	body._place_camera_pivot(up, north, east)
	_check(seat.position == body.CAMERA_SEAT,
			"stowing the wing puts the walk seat back (%.2f, %.2f, %.2f)"
			% [seat.position.x, seat.position.y, seat.position.z])

	# The mount round trip: the seat must come BACK, which the one-way branch
	# never did.
	body.mounted_mount_id = "mount_plains_runner"
	body._mount_profile = {"id": "mount_plains_runner"}
	body._place_camera_pivot(up, north, east)
	_check(seat.position == body.MOUNT_CAMERA_SEAT, "a mount pulls the rig back")
	body.mounted_mount_id = ""
	body._mount_profile = null
	body._place_camera_pivot(up, north, east)
	_check(seat.position == body.CAMERA_SEAT,
			"dismounting puts the walk seat back (%.2f, %.2f, %.2f)"
			% [seat.position.x, seat.position.y, seat.position.z])


## The worn wing's highest point in the BODY's frame: the glide seat has to sit
## above it or the wing crosses the camera's eye line.
func _worn_wing_top(body: Node) -> float:
	var ds = root.get_node_or_null("DataService")
	var record = ds.get_mount("glider_drift_kite") if ds != null else null
	if record == null:
		return 0.0
	var worn := GliderVisual.new()
	if not worn.wear(record, ds):
		worn.free()
		return 0.0
	body.add_child(worn)
	worn.seat_on_body(body)
	var top := 0.0
	var stack: Array = [worn]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var xf := Transform3D.IDENTITY
			var cur: Node = mi
			while cur != null and cur != worn:
				if cur is Node3D:
					xf = (cur as Node3D).transform * xf
				cur = cur.get_parent()
			top = maxf(top, (xf * mi.get_aabb()).end.y)
	var height: float = worn.position.y + top
	worn.free()
	return height


func _hero(species_id: String, body_type: String, gm) -> Node:
	var script: GDScript = load(HERO_BODY)
	if script == null:
		return null
	var body: CharacterBody3D = CharacterBody3D.new()
	body.set_script(script)
	body.name = "HeroFramingProbe"
	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.0
	col.shape = sphere
	col.name = "CollisionShape3D"
	body.add_child(col)
	var placeholder := MeshInstance3D.new()
	placeholder.name = "BodyPlaceholder"
	var mesh := SphereMesh.new()
	mesh.radius = 0.6
	mesh.height = 1.2
	placeholder.mesh = mesh
	body.add_child(placeholder)
	if gm != null:
		var cd = load(CHARACTER).new()
		cd.species_id = species_id
		cd.body_type = body_type
		gm.selected_character_data = cd
	root.add_child(body)
	return body


## The authored camera: the same seat and pitch the globe scene wires.
func _camera(body: Node3D, pitch_deg: float) -> Camera3D:
	var pivot := Node3D.new()
	pivot.name = "CameraPivot"
	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.position = body.CAMERA_SEAT
	cam.rotation.x = deg_to_rad(pitch_deg)
	cam.fov = 70.0
	pivot.add_child(cam)
	body.add_child(pivot)
	cam.current = true
	return cam


## The mounted model's visual bounds in world space (skinned mesh AABBs).
func _world_bounds(model: Node3D) -> AABB:
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	var stack: Array = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and (n as MeshInstance3D).is_visible_in_tree():
			var mi := n as MeshInstance3D
			var ab: AABB = mi.get_aabb()
			var xf: Transform3D = mi.global_transform
			for xi in [ab.position.x, ab.end.x]:
				for yi in [ab.position.y, ab.end.y]:
					for zi in [ab.position.z, ab.end.z]:
						var p: Vector3 = xf * Vector3(xi, yi, zi)
						lo = Vector3(minf(lo.x, p.x), minf(lo.y, p.y), minf(lo.z, p.z))
						hi = Vector3(maxf(hi.x, p.x), maxf(hi.y, p.y), maxf(hi.z, p.z))
	if lo.x == INF:
		return AABB()
	return AABB(lo, hi - lo)


func _finish() -> void:
	print("   %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
