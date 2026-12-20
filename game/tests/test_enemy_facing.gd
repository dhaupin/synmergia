## test_enemy_facing -- walkers face the way they travel, and rest keeps heading.
##
## The defect (reported from live frames): guards walked backwards. Enemy
## models are authored facing +Z and mounted under a ModelRoot yawed by PI, so
## the visual forward is the body's -Z. SeatLaw.face(node, face_dir, up) puts
## the node's -Z on face_dir. Enemy._face_travel passed -fwd, so every walker's
## visual forward pointed opposite its travel; Enemy._stand_at_rest passed
## basis.z, so every body that never steered was flipped 180 degrees once.
##
## Legs:
##   F1  a walking body's visual face (-Z) points along its travel heading
##   F2  a second heading works too (not a lucky axis)
##   F3  standing at rest keeps the heading (no 180 degree flip) and the up
##   F4  a mounted guard's ModelRoot visual forward (+Z authored) follows travel
##
## Run: godot --headless --path . --script res://tests/test_enemy_facing.gd
extends SceneTree


class FrameNode extends Node3D:
	var planet_center: Vector3 = Vector3.ZERO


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
	var frame := FrameNode.new()
	frame.planet_center = Vector3.ZERO
	root.add_child(frame)
	var up := Vector3(1, 0, 0)
	var enemy = load("res://entities/enemy.gd").new()
	frame.add_child(enemy)
	enemy.global_position = Vector3(100, 0, 0)

	# F1: travel along +Z on a seat whose up is +X.
	var heading_a := Vector3(0, 0, 1)
	enemy.call("_face_travel", heading_a)
	var face_a: Vector3 = (-enemy.global_transform.basis.z).normalized()
	var tilt_a: float = rad_to_deg(enemy.global_transform.basis.y.normalized().angle_to(up))
	_check("F1 a walker's visual face (-Z) points along travel",
		face_a.dot(heading_a) > 0.999 and tilt_a < 0.1,
		"face.travel=%.3f tilt=%.3f deg" % [face_a.dot(heading_a), tilt_a])

	# F2: a second heading (different tangent) agrees too.
	var heading_b := Vector3(0, 1, 0)
	enemy.call("_face_travel", heading_b)
	var face_b: Vector3 = (-enemy.global_transform.basis.z).normalized()
	_check("F2 another travel heading is followed the same way",
		face_b.dot(heading_b) > 0.999, "face.travel=%.3f" % face_b.dot(heading_b))

	# F3: at rest, a body rolled off its up keeps its heading (no 180 flip).
	var start := Basis.looking_at(heading_a, up) * Basis(Vector3(0, 0, 1), 0.35)
	enemy.global_transform = Transform3D(start, Vector3(100, 0, 0))
	enemy.call("_stand_at_rest")
	var face_r: Vector3 = (-enemy.global_transform.basis.z).normalized()
	var tilt_r: float = rad_to_deg(enemy.global_transform.basis.y.normalized().angle_to(up))
	_check("F3 stand-at-rest keeps the heading and stands on the up",
		face_r.dot(heading_a) > 0.999 and tilt_r < 0.1,
		"face.heading=%.3f tilt=%.3f deg" % [face_r.dot(heading_a), tilt_r])
	enemy.queue_free()

	# F4: the mounted guard model's authored +Z (visual forward) follows travel.
	var guard = load("res://entities/guard.gd").new()
	guard.guard_data = load("res://data/guards/guard_town.tres")
	guard.display_name = "Town Guard"
	guard.entity_id = "test_guard_facing"
	frame.add_child(guard)
	guard.global_position = Vector3(100, 5, 0)
	await process_frame
	var model_root: Node3D = guard.get_node_or_null("ModelRoot") as Node3D
	if model_root == null:
		_check("F4 a mounted guard model is present", false, "no ModelRoot")
	else:
		var travel := Vector3(0, 0, 1)
		guard.call("_face_travel", travel)
		var visual_fwd: Vector3 = model_root.global_transform.basis.z.normalized()
		_check("F4 a mounted guard's visual forward (+Z model) follows travel",
			visual_fwd.dot(travel) > 0.999,
			"visual_fwd.travel=%.3f" % visual_fwd.dot(travel))
		guard.queue_free()
	frame.queue_free()
	await process_frame
	print("ENEMY FACING: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
