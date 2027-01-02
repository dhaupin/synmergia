## test_body_seat_law -- EVERY body stands on its own seat, the hero included.
##
## The defect (measured 2026-12-14, in frames AND in numbers): the HERO body kept
## world +Y up while it walks the globe's radial. At a boot seat its body and its
## mounted model both stood **88.2 deg** off their own radial -- a body lying on
## its side under the camera, which reads as "an NPC lying on the ground" in every
## frame. The NPC bodies got a seat law in round 118 and the enemies had one
## already; the player body was the remaining body with no up of its own.
##
## The law lives in `core/world/seat_law.gd` (one owner for the basis math) and
## the hero calls it in its physics frame, the same way `NPCEntity` does.
##
## Legs:
##   S1  the law loads
##   S2  negative control: a body left at world +Y at the SAME seat measures
##       > 80 deg off the radial (the measurement can say NO)
##   S3  SeatLaw.stand puts the up on the radial (< 0.01 deg)
##   S4  the face the body had is the face it keeps
##   S5  an empty up is refused and the basis is untouched
##   W1  the live globe boots a hero body to judge
##   W2  the hero body's up is its own radial (< 2 deg)
##   W3  the hero's MOUNTED MODEL up is its own radial (< 2 deg)
##   W4  the hero's model really draws (>= 1 visible mesh)
##   W5  the hero's face is on the horizon (-Z . up < 0.05): not nose-down
##
## The globe is booted at radius 100 m on purpose: on a small globe a seat's up
## is far from world +Y, so a body that forgot its seat is measured, not excused
## by standing at the pole.
##
## Run: godot --headless --path game --script res://tests/test_body_seat_law.gd
extends SceneTree

## A standing body's up matches its radial. 2 deg admits the seat's own noise;
## lying down measures ~88 (the defect) and upside down ~180.
const UP_TOL_DEG := 2.0
const LAW_TOL_DEG := 0.01
const SMALL_GLOBE_M := 100.0
const MOUNT_WAIT_FRAMES := 120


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
	print("BODY SEAT LAW: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## The law itself, on a body seated where the globe seats one.
func _leg_law() -> void:
	var law: GDScript = load("res://core/world/seat_law.gd")
	_check("S1 the seat law loads", law != null)
	if law == null:
		return
	var radial: Vector3 = Vector3(0.9837, 0.0311, -0.1769).normalized()
	var body := Node3D.new()
	body.name = "SeatProbe"
	root.add_child(body)
	# The defect: a body that never re-derived its up keeps world +Y.
	var tilt_before: float = float(law.tilt_deg(body, radial))
	_check("S2 negative control: a world-+Y body at this seat is on its side",
		tilt_before > 80.0, "%.1f deg off the radial" % tilt_before)

	var face_before: Vector3 = -body.global_transform.basis.z
	face_before = (face_before - radial * face_before.dot(radial)).normalized()
	var stood: bool = bool(law.stand(body, radial))
	var tilt_after: float = float(law.tilt_deg(body, radial))
	_check("S3 stand puts the body's up on the radial",
		stood and tilt_after < LAW_TOL_DEG, "%.3f deg off the radial" % tilt_after)
	var face_after: Vector3 = -body.global_transform.basis.z
	face_after = (face_after - radial * face_after.dot(radial)).normalized()
	_check("S4 the face survives the stand",
		rad_to_deg(face_before.angle_to(face_after)) < LAW_TOL_DEG,
		"the face moved %.3f deg" % rad_to_deg(face_before.angle_to(face_after)))

	var before_basis: Basis = body.global_transform.basis
	var refused: bool = not bool(law.stand(body, Vector3.ZERO))
	_check("S5 an empty up is refused (the basis is untouched)",
		refused and body.global_transform.basis.is_equal_approx(before_basis))
	body.queue_free()


## The live world: the HERO body, measured on its own seat.
func _leg_world() -> void:
	var boot = load("res://tests/support/globe_boot.gd")
	var globe: Node = await boot.boot(self, SMALL_GLOBE_M, "")
	_check("W1 the globe boots with a hero body", globe != null and boot.player(globe) != null,
		"globe=%s" % str(globe))
	if globe == null:
		return
	var hero: Node3D = boot.player(globe)
	if hero == null:
		return
	# The seat's own up: the body resolves it itself every physics frame.
	var up: Vector3 = hero.up_direction if "up_direction" in hero else Vector3.UP
	_check("W1b the seat's up is the radial (not world +Y)",
		up.angle_to(Vector3.UP) > 0.2, "seat up %s, %.1f deg off world +Y" % [
			str(up), rad_to_deg(up.angle_to(Vector3.UP))])
	var tilt: float = rad_to_deg(hero.global_transform.basis.y.normalized().angle_to(up.normalized()))
	_check("W2 the hero body's up is its own radial",
		tilt < UP_TOL_DEG, "%.2f deg off the radial, at %s" % [tilt, str(hero.global_position)])

	# The model arrives through DataService (a slow lane on a cold boot), so wait
	# for the mount rather than measuring an empty body.
	var model: Node3D = null
	for _i in range(MOUNT_WAIT_FRAMES):
		model = hero.get("body_model") if "body_model" in hero else null
		if model != null:
			break
		await process_frame
	_check("W4 the hero's species model is mounted", model != null)
	if model == null:
		return
	var model_tilt: float = rad_to_deg(
		model.global_transform.basis.y.normalized().angle_to(up.normalized()))
	_check("W3 the mounted model's up is the same radial",
		model_tilt < UP_TOL_DEG, "%.2f deg off the radial" % model_tilt)
	var meshes: int = 0
	var stack: Array = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and (n as MeshInstance3D).is_visible_in_tree():
			meshes += 1
	_check("W4b the model really draws", meshes > 0, "%d visible meshes" % meshes)
	var face_dot: float = (-hero.global_transform.basis.z).normalized().dot(up.normalized())
	_check("W5 the hero's face is on the horizon (not nose-down)",
		absf(face_dot) < 0.05, "-Z . up = %.3f" % face_dot)
	await boot.teardown(globe, self)
