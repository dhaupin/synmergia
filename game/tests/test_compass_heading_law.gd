## test_compass_heading_law.gd - receipt: the heading tape reads the body's
## LOOK VECTOR in the local (body-up) east/north frame, at any latitude, and
## that frame is deterministic on the pole.
##
## THE DEFECT THIS PINS: hud_integrator stored atan2(look.x, look.z) and both
## surfaces rebuilt a plane-only (sin, 0, cos) from that scalar. On a globe the
## rebuilt vector is not the body's facing -- at the equator, facing due north
## read 90 deg east; at lat 45, a north-east look read 63.4.
##
##   H1. lat 0: the frame's north is +Y (the frame is not a plane guess)
##   H2. facing N / E / S / W on the equator reads 0 / 90 / 180 / -90
##   H3. the retired scalar law reads 90 on H2's first case (negative control)
##   H4. lat 45: a north-east look reads 45 (the old law read 63.4)
##   H5. a look tilted up still reads its compass direction (pitch is dropped)
##   H6. the tape centres the N label and hides S outside the +-64 deg window
##   H7. the pole frame is the lon-0 limit and is stable under axis jitter
##   H8. 10 m off the pole still reads its OWN meridian
##   H9. walking up the prime meridian lands on the pole frame with no jump
##
## Run: godot --headless --path game --script res://tests/test_compass_heading_law.gd
extends SceneTree

var _fails: int = 0
var _checks: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	var Sph = load("res://core/frame/math/spherical.gd")
	var cs = load("res://ui/components/compass.gd")
	var compass = cs.new()
	compass.size = Vector2(1280.0, 40.0)
	root.add_child(compass)
	await process_frame

	# ---- H1/H2/H3: the equator -------------------------------------------
	var eq: Vector3 = Sph.spherical_to_cartesian(0.0, 0.0)
	compass.set_player_position(eq)
	var up: Vector3 = eq.normalized()
	var basis: Array[Vector3] = Sph.tangent_east_north(up)
	var east: Vector3 = basis[0]
	var north: Vector3 = basis[1]
	_check("at lat 0 the frame's north is +Y", north.distance_to(Vector3.UP) < 0.001)
	_check("at lat 0 the frame's east is +Z", east.distance_to(Vector3(0, 0, 1)) < 0.001)

	compass.set_player_look(north)
	_check("facing north at the equator reads bearing 0",
		absf(rad_to_deg(compass.call("_facing_bearing"))) < 0.01)
	# NEGATIVE CONTROL: the retired law rebuilt (sin, 0, cos) from
	# atan2(look.x, look.z). On a north-east look at the equator it collapsed
	# to due east: the 45 deg the tape lost. (A due-north look is a degenerate
	# sample for the OLD law -- both its x and z are zero -- so the control
	# uses a look with two real horizontal components.)
	var ne_eq: Vector3 = (north + east).normalized()
	compass.set_player_look(ne_eq)
	_check("a north-east look at the equator reads 45",
		absf(rad_to_deg(compass.call("_facing_bearing")) - 45.0) < 0.01)
	var old_yaw: float = atan2(ne_eq.x, ne_eq.z)
	var old_look := Vector3(sin(old_yaw), 0.0, cos(old_yaw))
	var old_bearing: float = atan2(old_look.dot(east), old_look.dot(north))
	_check("negative control: the retired scalar law read %.1f on that same look"
		% rad_to_deg(old_bearing), absf(rad_to_deg(old_bearing) - 45.0) > 1.0)

	compass.set_player_look(east)
	_check("facing east at the equator reads bearing 90",
		absf(rad_to_deg(compass.call("_facing_bearing")) - 90.0) < 0.01)
	compass.set_player_look(-north)
	_check("facing south at the equator reads bearing 180",
		absf(absf(rad_to_deg(compass.call("_facing_bearing"))) - 180.0) < 0.01)
	compass.set_player_look(-east)
	_check("facing west at the equator reads bearing -90",
		absf(rad_to_deg(compass.call("_facing_bearing")) + 90.0) < 0.01)

	# ---- H4/H5: a mid latitude, where the look is not horizontal ---------
	var p45: Vector3 = Sph.spherical_to_cartesian(45.0, 30.0)
	compass.set_player_position(p45)
	var up45: Vector3 = p45.normalized()
	var b45: Array[Vector3] = Sph.tangent_east_north(up45)
	compass.set_player_look((b45[1] + b45[0]).normalized())
	var ne: float = rad_to_deg(compass.call("_facing_bearing"))
	_check("a north-east look at lat 45 reads 45 (%.2f; the old law read 63.4)" % ne,
		absf(ne - 45.0) < 0.01)
	# A look that also points up (pitch) keeps its compass direction: the
	# tape answers \"which way am I facing\", not \"where is my nose\".
	compass.set_player_look((b45[0] + up45).normalized())
	var east_up: float = rad_to_deg(compass.call("_facing_bearing"))
	_check("a look tilted 45 deg up while facing east still reads 90 (%.2f)" % east_up,
		absf(east_up - 90.0) < 0.01)

	# ---- H6: the tape itself (labels, not just the helper) ---------------
	compass.set_player_position(eq)
	compass.set_player_look(north)
	await process_frame
	compass.call("_update_tape")
	var labels: Control = compass.get_node_or_null("DirectionLabels")
	_check("the tape built its eight bearing labels",
		labels != null and labels.get_child_count() == 8)
	if labels != null and labels.get_child_count() == 8:
		var n_label: Label = labels.get_child(0)
		var s_label: Label = labels.get_child(4)
		var n_centre: float = n_label.position.x + n_label.get_combined_minimum_size().x * 0.5
		_check("facing north puts the N label at the tape's centre (%.1f of %.1f)"
			% [n_centre, labels.size.x * 0.5],
			n_label.visible and absf(n_centre - labels.size.x * 0.5) < 1.0)
		_check("S is hidden: 180 deg away is outside the 64 deg window", not s_label.visible)

	# ---- H7/H8/H9: the pole law ------------------------------------------
	var pole: Array[Vector3] = Sph.tangent_east_north(Vector3.UP)
	_check("the pole frame is the lon-0 limit (east=+Z, north=-X)",
		pole[0].distance_to(Vector3(0, 0, 1)) < 0.001
		and pole[1].distance_to(Vector3(-1, 0, 0)) < 0.001)
	var jitter: Array[Vector3] = Sph.tangent_east_north(Vector3(0.0000003, 1.0, 0.0000007))
	_check("sub-millimetre jitter on the axis does not spin the frame",
		jitter[0].distance_to(pole[0]) < 0.001)
	var near: Array[Vector3] = Sph.tangent_east_north(
		Sph.spherical_to_cartesian(89.97, 137.0).normalized())
	_check("10 m off the pole still reads its own meridian (east turns away from +Z)",
		near[0].distance_to(Vector3(0, 0, 1)) > 0.1)
	var worst_step_deg: float = 0.0
	var prev_east: Vector3 = Vector3.ZERO
	for i in range(181):
		var lat: float = 89.0 + float(i) / 180.0
		var b: Array[Vector3] = Sph.tangent_east_north(
			Sph.spherical_to_cartesian(lat, 0.0).normalized())
		if i > 0:
			worst_step_deg = maxf(worst_step_deg, rad_to_deg(prev_east.angle_to(b[0])))
		prev_east = b[0]
	_check("walking the prime meridian to the pole has no seam (worst step %.3f deg)"
		% worst_step_deg, worst_step_deg < 1.0)

	compass.queue_free()
	print("--- COMPASS HEADING LAW: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
