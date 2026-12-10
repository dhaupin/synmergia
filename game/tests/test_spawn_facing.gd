## test_spawn_facing.gd - a fresh hero faces the village it lands in.
##
## The defect (round 35, measured): the landing is correct (Village Smithy
## 19 m, Village Elder 27-28 m, all four structures built) but
## `globe_player.gd` started the body at `look_yaw = 0.0`, an arbitrary
## tangent, so a fresh hero's first frame looked away from the plaza and the
## world read as an empty field.
##
## The law under test is `GlobeWorldPlayer.facing_yaw(up, target_dir)`: the
## camera's forward is local north rotated by `look_yaw` around local up, so
## the yaw that faces a target is atan2(d.east, d.north). The gate asks the
## pure law, then the once-only seat, then the refusals. Numbers, not looks.
##
## Run: godot --headless --path game --script res://tests/test_spawn_facing.gd
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const PLAYER_SCRIPT := "res://entities/globe_player.gd"
const PLANET_RADIUS := 100.0

var _pass := 0
var _fail := 0
var _player_script: GDScript = null


## The world node the real scene is: it OWNS the built village as a property
## (`globe_world.starter_village`), and the village node itself hangs off the
## world root. The body finds it by walking up its parents.
class FakeWorld extends Node3D:
	var starter_village: Node3D = null


func _initialize() -> void:
	# The fixture roots are added to the tree, and global transforms only
	# resolve after the first frame (the same rule test_hud_layout follows).
	await process_frame
	_player_script = load(PLAYER_SCRIPT)
	_check(_player_script != null, "the globe player script loads")
	if _player_script == null:
		print("SPAWN_FACING: 0 passed, 1 failed")
		quit(1)
		return
	_leg_frame_law()
	_leg_applied_facing()
	_leg_once_only()
	_leg_refusals()
	_leg_nearest_structure()
	_leg_bounded_wait()
	print("SPAWN_FACING: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


## The tangent frame the body and the village both use: north = pole projected
## onto the tangent plane, east = north x up.
func _frame(up: Vector3) -> Dictionary:
	var pole: Vector3 = Vector3(0, 1, 0)
	if absf(up.dot(pole)) > 0.999:
		pole = Vector3(0, 0, -1)
	var north: Vector3 = (pole - up * pole.dot(up)).normalized()
	return {"north": north, "east": north.cross(up).normalized()}


## The camera forward a yaw produces, through the body's own basis law
## (`Basis(east, up, -north)` rotated by yaw around up; forward is -Z).
func _forward(up: Vector3, yaw: float) -> Vector3:
	var f: Dictionary = _frame(up)
	var basis: Basis = Basis(f["east"], up, -(f["north"] as Vector3))
	basis = basis.rotated(up, yaw)
	return -basis.z


func _bearing_dir(up: Vector3, bearing_deg: float) -> Vector3:
	var f: Dictionary = _frame(up)
	var rad: float = deg_to_rad(bearing_deg)
	return ((f["east"] as Vector3) * cos(rad) + (f["north"] as Vector3) * sin(rad)).normalized()


func _deg_between(a: Vector3, b: Vector3) -> float:
	return rad_to_deg(a.normalized().angle_to(b.normalized()))


func _leg_frame_law() -> void:
	var up: Vector3 = Vector3.UP
	var east: Vector3 = _bearing_dir(up, 0.0)
	var north: Vector3 = _bearing_dir(up, 90.0)
	var yaw_east: float = _player_script.facing_yaw(up, east)
	var yaw_north: float = _player_script.facing_yaw(up, north)
	# Forward(yaw) = north*cos(yaw) - east*sin(yaw), so east is yaw -90: the
	# planar sign convention (a positive yaw turns the view toward -east).
	_check(absf(rad_to_deg(yaw_east) + 90.0) < 0.01,
		"a target due east asks for -90 deg (%.3f)" % rad_to_deg(yaw_east))
	_check(absf(rad_to_deg(yaw_north)) < 0.01,
		"a target due north asks for 0 deg (%.3f)" % rad_to_deg(yaw_north))
	_check(_deg_between(_forward(up, yaw_east), east) < 0.01,
		"the body's own basis law puts the camera on the east target (%.4f deg)" % _deg_between(_forward(up, yaw_east), east))
	# A radial target has no tangent direction: the law refuses to invent one.
	_check(is_equal_approx(_player_script.facing_yaw(up, up), 0.0),
		"a purely radial target keeps yaw 0 (no invented turn)")


func _leg_applied_facing() -> void:
	var fixture: Dictionary = _world_with_village(200.0, 24.0)
	var body = fixture["body"]
	var target: Node3D = fixture["target"]
	var applied: bool = body.apply_spawn_facing()
	var up: Vector3 = (body.global_position - body.planet_center).normalized()
	var to_target: Vector3 = target.global_position - body.global_position
	var fwd: Vector3 = _forward(up, float(body.look_yaw))
	_check(applied, "a fresh body with a built village is turned once")
	_check(_deg_between(fwd, to_target) < 15.0,
		"the first frame faces the nearest structure (%.2f deg off, yaw %.3f rad)" % [
			_deg_between(fwd, to_target), float(body.look_yaw)])
	# Negative control: the old authored yaw is what the frame showed.
	_check(_deg_between(_forward(up, 0.0), to_target) > 15.0,
		"the old yaw 0.0 would face away (%.2f deg off)" % _deg_between(_forward(up, 0.0), to_target))
	_free_fixture(fixture)


func _leg_once_only() -> void:
	var fixture: Dictionary = _world_with_village(200.0, 24.0)
	var body = fixture["body"]
	body.apply_spawn_facing()
	var first: float = float(body.look_yaw)
	body.look_yaw = 0.7
	var again: bool = body.apply_spawn_facing()
	_check(not again, "a second call does not turn the body again")
	_check(is_equal_approx(float(body.look_yaw), 0.7),
		"the player's own look survives (%.3f rad)" % float(body.look_yaw))
	# A body that looked BEFORE the village landed is never turned either.
	var fixture2: Dictionary = _world_with_village(200.0, 24.0)
	var body2 = fixture2["body"]
	body2.look_yaw = 0.4
	_check(not body2.apply_spawn_facing() and is_equal_approx(float(body2.look_yaw), 0.4),
		"a body that already looked keeps its yaw (%.3f rad)" % float(body2.look_yaw))
	_free_fixture(fixture)
	_free_fixture(fixture2)


func _leg_refusals() -> void:
	var bare := Node3D.new()
	var body = _player_script.new()
	bare.add_child(body)
	body.planet_center = Vector3(0, -PLANET_RADIUS, 0)
	body.global_position = Vector3.ZERO
	var reason: String = _player_script.spawn_facing_refusal(body)
	_check(reason.contains("village"), "no village is refused by name (%s)" % reason)
	_check(not body.apply_spawn_facing() and is_equal_approx(float(body.look_yaw), 0.0),
		"a refused facing leaves the yaw alone")
	# A village node that has built nothing yet is the same refusal: the boot
	# waves build it after the player, so this is retried, not cached.
	var empty_village := Node3D.new()
	empty_village.name = "starter_village"
	bare.add_child(empty_village)
	_check(_player_script.village_of(body) == null,
		"a village with no built structure is not a seat")
	_check(_player_script.spawn_facing_refusal(body).contains("village"),
		"an unbuilt village is refused by name")
	_check(_player_script.spawn_facing_refusal(null).contains("body"),
		"no body is refused by name")
	bare.queue_free()


func _leg_nearest_structure() -> void:
	var fixture: Dictionary = _world_with_village(200.0, 24.0)
	var body = fixture["body"]
	var near: Node3D = fixture["target"]
	var far := Node3D.new()
	far.name = "FarHall"
	far.position = near.position * 3.0
	(fixture["village"] as Node3D).add_child(far)
	body.apply_spawn_facing()
	var up: Vector3 = (body.global_position - body.planet_center).normalized()
	var fwd: Vector3 = _forward(up, float(body.look_yaw))
	_check(_deg_between(fwd, near.global_position - body.global_position) < 15.0,
		"the nearest structure wins over a farther one (%.2f deg off)" % _deg_between(fwd, near.global_position - body.global_position))
	# A hidden structure is not a thing to face.
	var fixture2: Dictionary = _world_with_village(200.0, 24.0)
	var body2 = fixture2["body"]
	var hidden: Node3D = fixture2["target"]
	hidden.visible = false
	var visible_far := Node3D.new()
	visible_far.name = "VisibleHall"
	visible_far.position = hidden.position * 2.0
	(fixture2["village"] as Node3D).add_child(visible_far)
	body2.apply_spawn_facing()
	var up2: Vector3 = (body2.global_position - body2.planet_center).normalized()
	var fwd2: Vector3 = _forward(up2, float(body2.look_yaw))
	_check(_deg_between(fwd2, visible_far.global_position - body2.global_position) < 15.0,
		"a hidden structure is skipped (%.2f deg off the visible one)" % _deg_between(fwd2, visible_far.global_position - body2.global_position))
	_free_fixture(fixture)
	_free_fixture(fixture2)


func _leg_bounded_wait() -> void:
	var bare := Node3D.new()
	var body = _player_script.new()
	bare.add_child(body)
	body.planet_center = Vector3(0, -PLANET_RADIUS, 0)
	body.global_position = Vector3.ZERO
	_check(_player_script.SPAWN_FACING_WAIT_S > 0.0 and _player_script.SPAWN_FACING_WAIT_S <= 10.0,
		"the retry window is bounded (%.1f s)" % _player_script.SPAWN_FACING_WAIT_S)
	body._tick_spawn_facing(_player_script.SPAWN_FACING_WAIT_S + 0.1)
	_check(bool(body._spawn_facing_done), "the retry stops after the window")
	_check(str(body._spawn_facing_refusal).contains("village"),
		"the stop carries a named reason (%s)" % str(body._spawn_facing_refusal))
	bare.queue_free()


## A world root with a built village: one structure at `bearing_deg` and
## `metres` from the body's seat. The body sits at the plaza centre.
func _world_with_village(bearing_deg: float, metres: float) -> Dictionary:
	var root := FakeWorld.new()
	root.name = "GlobeWorld"
	var village := Node3D.new()
	village.name = "StarterVillage"
	root.add_child(village)
	root.starter_village = village
	var body = _player_script.new()
	root.add_child(body)
	# The body stands at the plaza centre; up is +Y because the planet centre
	# is one radius below it. The village is a tangent ring around that seat.
	body.planet_center = Vector3(0, -PLANET_RADIUS, 0)
	body.global_position = Vector3.ZERO
	var up: Vector3 = Vector3.UP
	var dir: Vector3 = _bearing_dir(up, bearing_deg)
	var target := Node3D.new()
	target.name = "VillageHall"
	target.position = dir * metres
	village.add_child(target)
	# Global transforms only resolve inside the tree, and the law reads them.
	get_root().add_child(root)
	return {"root": root, "village": village, "body": body, "target": target}


func _free_fixture(fixture: Dictionary) -> void:
	var root = fixture.get("root")
	if root != null and is_instance_valid(root):
		root.free()
