## test_ride_seat.gd -- the mounted seat law, headless.
##
## A rider does not stand on a mount: it SITS at the saddle's own seat, driven
## by the `ride_sit` hold clip's `mount_seat` record. This test pins the four
## things that make that true, on a REAL built body:
##
##   S1 the contract: clips.json carries ride_sit as a hold, and its seat names
##      an anchor bone the canon skeleton actually has.
##   S2 the seat: PlayerBodyModel.seat_root_y puts the anchor `clearance_m`
##      above the pad (the record's own numbers, not a guessed constant).
##   S3 the pose is ASTRIDE: both feet hang below and FORWARD of the pelvis.
##      This is the leg that fails if the pose is re-authored with the sign
##      flipped (+x swings a limb backward), which is what put both legs behind
##      the saddle on the first cut.
##   S4 the fallbacks: no seat record answers NAN (never a silent 0), and an
##      anchor bone that does not exist answers NAN.
##
## Run: godot --headless --path game --script res://tests/test_ride_seat.gd
extends SceneTree

const PlayerBodyModel = preload("res://core/entities/player_body_model.gd")

var _fails: int = 0
var _ds = null


func _init() -> void:
	await process_frame
	await process_frame
	_ds = root.get_node_or_null("DataService")
	if _ds == null:
		print("FAIL no DataService autoload")
		quit(1)
		return
	if not _ds._loaded:
		_ds.load_all_data()
	_contract()
	await _seat_and_pose()
	_fallbacks()
	print("RIDE SEAT: %d failed" % _fails)
	quit(1 if _fails > 0 else 0)


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("PASS %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fails += 1
		print("FAIL %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _contract() -> void:
	var rig := RigStruct.get_instance()
	var seat: Dictionary = rig.mount_seat("ride_sit")
	_ok("S1 the ride_sit clip names a seat", not seat.is_empty(), str(seat.keys()))
	_ok("S1 ride_sit is the seat clip", rig.seat_clip() == "ride_sit", rig.seat_clip())
	_ok("S1 the seat names an anchor bone", str(seat.get("anchor_bone", "")) == "hips",
			str(seat.get("anchor_bone", "")))
	_ok("S1 the seat authors a non-negative clearance",
			float(seat.get("clearance_m", -1.0)) >= 0.0, str(seat.get("clearance_m", -1.0)))
	var hold: Dictionary = rig.hold("ride_sit")
	_ok("S1 the animator resolves ride_sit as a hold", bool(hold.get("ok", false)), str(hold))
	_ok("S1 a mounted pose survives movement (ends_on_move is false)",
			hold.get("ends_on_move", true) == false, str(hold.get("ends_on_move", null)))


func _seat_and_pose() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
	if rec == null:
		_ok("S2 a human male model record resolves", false)
		return
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	var body := mounted.get("root", null) as Node3D
	var anim: AnimationPlayer = mounted.get("anim", null)
	_ok("S2 the body model mounts", body != null and anim != null)
	if body == null or anim == null:
		return
	var skel := PlayerBodyModel.find_skeleton(body)
	_ok("S2 the body has a skeleton", skel != null)
	if skel == null:
		return

	var rig := RigStruct.get_instance()
	var seat: Dictionary = rig.mount_seat("ride_sit")
	var clearance := float(seat.get("clearance_m", 0.0))
	var pad := -1.0
	var y: float = PlayerBodyModel.seat_root_y(body, seat, pad)
	_ok("S2 the seat law answers a finite root", not is_nan(y), str(y))
	body.position.y = y
	var anchor_y: float = PlayerBodyModel.bone_origin_y(body, str(seat.get("anchor_bone", "hips")))
	var pelvis: float = body.position.y + anchor_y
	_ok("S2 the anchor sits clearance_m above the pad",
			absf(pelvis - (pad + clearance)) <= 0.001,
			"%.3f m vs %.3f m" % [pelvis, pad + clearance])

	if not anim.has_animation("ride_sit"):
		_ok("S3 the body plays ride_sit", false, "the asset has no ride_sit clip")
		return
	anim.play("ride_sit")
	anim.seek(1.0, true)
	await process_frame
	await process_frame

	var hips: Vector3 = _bone_local(body, skel, "hips")
	var foot_l: Vector3 = _bone_local(body, skel, "foot_l")
	var foot_r: Vector3 = _bone_local(body, skel, "foot_r")
	var knee_l: Vector3 = _bone_local(body, skel, "shin_l")
	var knee_r: Vector3 = _bone_local(body, skel, "shin_r")
	# The rider faces the mount's forward, which is -Z of the entity frame.
	var fwd := 1.0
	_ok("S3 both feet hang below the pelvis",
			(hips.y - foot_l.y) >= 0.20 and (hips.y - foot_r.y) >= 0.20,
			"left %.3f m, right %.3f m below" % [hips.y - foot_l.y, hips.y - foot_r.y])
	_ok("S3 both feet are FORWARD of the pelvis (astride, not folded behind)",
			fwd * (foot_l.z - hips.z) >= 0.15 and fwd * (foot_r.z - hips.z) >= 0.15,
			"left %.3f m, right %.3f m forward" % [fwd * (foot_l.z - hips.z), fwd * (foot_r.z - hips.z)])
	_ok("S3 both knees are forward of the pelvis",
			fwd * (knee_l.z - hips.z) >= 0.10 and fwd * (knee_r.z - hips.z) >= 0.10,
			"left %.3f m, right %.3f m forward" % [fwd * (knee_l.z - hips.z), fwd * (knee_r.z - hips.z)])
	_ok("S3 the legs splay to their own sides (the knees do not cross)",
			knee_l.x > hips.x and knee_r.x < hips.x,
			"knee_l.x %.3f, hips.x %.3f, knee_r.x %.3f" % [knee_l.x, hips.x, knee_r.x])
	_ok("S3 both feet clear the mount's midline (they ride the flanks, not the spine)",
			absf(foot_l.x - hips.x) >= 0.15 and absf(foot_r.x - hips.x) >= 0.15,
			"left %.3f m, right %.3f m off the midline" % [absf(foot_l.x - hips.x), absf(foot_r.x - hips.x)])
	anim.stop()
	host.queue_free()
	await process_frame


func _bone_local(body: Node3D, skel: Skeleton3D, bone: String) -> Vector3:
	var idx := skel.find_bone(bone)
	if idx < 0:
		return Vector3.ZERO
	var world: Vector3 = skel.global_transform * skel.get_bone_global_pose(idx).origin
	return body.global_transform.affine_inverse() * world


func _fallbacks() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	var body := mounted.get("root", null) as Node3D
	if body == null:
		_ok("S4 a body exists for the fallback legs", false)
		return
	_ok("S4 no seat record answers NAN, never a silent 0",
			is_nan(PlayerBodyModel.seat_root_y(body, {}, -1.0)))
	_ok("S4 an anchor bone the rig does not have answers NAN",
			is_nan(PlayerBodyModel.seat_root_y(body, {"anchor_bone": "no_such_bone", "clearance_m": 0.1}, -1.0)))
	host.queue_free()
	await process_frame
