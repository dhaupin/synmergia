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
##   S5 the WIDTH contract: every mount record that HAS a model authors a saddle
##      width measured off that model's mesh, and the reader never answers 0.
##      A GLIDER is skipped by name: a wing has no saddle to straddle, so it
##      authors no width and the law must not grade it (`MountData.is_glider`).
##   S6 the width LAW, on a real body: `SeatSplay` puts each knee half the
##      authored width off the midline, the feet ride wider than the knees, and
##      a wider mount opens the stance while a narrower one closes it.
##   S7 the pad tolerance, per mount: a rider seated at each mount's own seat
##      height keeps its pelvis on the pad (the width law must not move it).
##   S8 the width fallbacks: width 0 is the BAKED pose exactly (a negative
##      control -- the splay is not silently applied), and a rig with no legs
##      refuses by name instead of answering 0.
##
## Run: godot --headless --path game --script res://tests/test_ride_seat.gd
extends SceneTree

const PlayerBodyModel = preload("res://core/entities/player_body_model.gd")
const MountVisual = preload("res://entities/mount_visual.gd")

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
	_width_contract()
	await _width_law()
	await _pad_tolerance()
	await _width_fallbacks()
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
	var clip: Dictionary = rig.clip("ride_sit")
	_ok("S1 the catalog marks ride_sit as a hold", rig.is_hold("ride_sit"), str(clip.get("kind", "")))
	_ok("S1 a mounted pose survives movement (ends_on_move is false)",
			clip.get("ends_on_move", true) == false, str(clip.get("ends_on_move", null)))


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



## S5 -- the data side: a mount whose model resolves authors the width that model
## was measured at, inside the band a saddle can be, and the reader answers the
## DEFAULT (never 0) for a record that authors none.
func _width_contract() -> void:
	var mounts: Dictionary = _ds.get_all_mounts()
	var with_model := 0
	var missing: Array = []
	for key in mounts.keys():
		var mount = mounts[key]
		if mount.is_glider():
			continue
		var rec = MountVisual.model_for(mount, _ds)
		if rec == null:
			continue
		with_model += 1
		var w: float = MountVisual.seat_width_of(rec)
		if float(rec.get("seat_width_m")) <= 0.0:
			missing.append(str(rec.get("id")))
		if w < 0.20 or w > 1.20:
			missing.append("%s out of band (%.2f)" % [str(rec.get("id")), w])
	_ok("S5 the catalog carries modelled mounts to measure", with_model >= 11, "%d mounts" % with_model)
	_ok("S5 every modelled mount authors a saddle width", missing.is_empty(), str(missing))
	var bare := ModelData.new()
	bare.id = "no_width"
	_ok("S5 a record with no width answers the default, never 0",
			absf(MountVisual.seat_width_of(bare) - MountVisual.DEFAULT_SEAT_WIDTH_M) <= 0.0001,
			str(MountVisual.seat_width_of(bare)))
	var widths := {}
	for key in mounts.keys():
		if mounts[key].is_glider():
			continue
		var rec2 = MountVisual.model_for(mounts[key], _ds)
		if rec2 == null:
			continue
		widths[snappedf(MountVisual.seat_width_of(rec2), 0.01)] = true
	var spans: Array = widths.keys()
	spans.sort()
	_ok("S5 the saddles really differ (a constant would pass nothing)", spans.size() >= 3
			and float(spans[spans.size() - 1]) - float(spans[0]) >= 0.10,
			"%d widths, %.2f .. %.2f m" % [spans.size(), float(spans[0]), float(spans[spans.size() - 1])])
	var rig := RigStruct.get_instance()
	var base: float = rig.seat_base_width()
	_ok("S5 the seat pose authors the width it was built for", base > 0.0, str(base))
	_ok("S5 the authored base matches the baked knee span (0.44 m)",
			absf(base - 0.44) <= 0.02, str(base))


## S6 -- the law. One body, one held pose, three mounts' widths: the knees must
## land half the authored width off the midline (that IS the law), the feet must
## ride wider than the knees (a rider is astride, not knock-kneed), and the
## stance must open with the width and close with it.
func _width_law() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
	if rec == null:
		_ok("S6 a human male model record resolves", false)
		return
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	var body := mounted.get("root", null) as Node3D
	var anim: AnimationPlayer = mounted.get("anim", null)
	if body == null or anim == null or not anim.has_animation("ride_sit"):
		_ok("S6 the body plays ride_sit", false)
		return
	var skel := PlayerBodyModel.find_skeleton(body)
	if skel == null:
		_ok("S6 the body has a skeleton", false)
		return
	var rig := RigStruct.get_instance()
	var base: float = rig.seat_base_width()
	var splay := SeatSplay.new()
	splay.name = "SeatSplay"
	skel.add_child(splay)
	anim.play("ride_sit")
	anim.seek(1.0, true)
	await process_frame
	await process_frame

	var spans := {}
	for w in [base, 0.66, 0.90]:
		splay.set_width(w, base)
		await process_frame
		await process_frame
		spans[w] = _stance(body, skel)
	var baked: Dictionary = spans[base]
	var runner: Dictionary = spans[0.66]
	var wide: Dictionary = spans[0.90]
	_ok("S6 the knees straddle the authored width (half each side)",
			absf(float(runner.get("knee", 0.0)) - 0.66) <= 0.02,
			"knee span %.3f m vs 0.66 m" % float(runner.get("knee", 0.0)))
	_ok("S6 a wider mount opens the stance",
			float(wide.get("knee", 0.0)) > float(runner.get("knee", 0.0)) + 0.10,
			"%.3f m -> %.3f m" % [float(runner.get("knee", 0.0)), float(wide.get("knee", 0.0))])
	_ok("S6 a narrower mount closes it",
			float(runner.get("knee", 0.0)) > float(baked.get("knee", 0.0)) + 0.05,
			"%.3f m -> %.3f m" % [float(baked.get("knee", 0.0)), float(runner.get("knee", 0.0))])
	_ok("S6 the feet ride WIDER than the knees (astride, not knock-kneed)",
			float(runner.get("foot", 0.0)) > float(runner.get("knee", 0.0)) + 0.05,
			"feet %.3f m, knees %.3f m" % [float(runner.get("foot", 0.0)), float(runner.get("knee", 0.0))])
	_ok("S6 both legs splay outward (neither crosses the midline)",
			bool(runner.get("apart", false)),
			"knee_l %.3f, hips %.3f, knee_r %.3f" % [float(runner.get("knee_l_x", 0.0)), float(runner.get("hips_x", 0.0)), float(runner.get("knee_r_x", 0.0))])
	_ok("S6 the feet still hang below the pelvis while splayed",
			float(runner.get("drop", 0.0)) >= 0.20, "%.3f m below" % float(runner.get("drop", 0.0)))
	splay.set_width(0.0, base)
	anim.stop()
	host.queue_free()
	await process_frame


## S7 -- the pad tolerance, on every mount that has a model: seating the RIDER
## at that mount's own seat height leaves the pelvis ON the pad. The width law
## moves the legs, never the seat.
func _pad_tolerance() -> void:
	var mounts: Dictionary = _ds.get_all_mounts()
	var host := Node3D.new()
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
	if rec == null:
		_ok("S7 a human male model record resolves", false)
		return
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	var body := mounted.get("root", null) as Node3D
	await process_frame
	if body == null or PlayerBodyModel.find_skeleton(body) == null:
		_ok("S7 the rider body mounts", false)
		return
	var rig := RigStruct.get_instance()
	var seat: Dictionary = rig.mount_seat("ride_sit")
	var clearance := float(seat.get("clearance_m", 0.0))
	var worst := 0.0
	var worst_id := ""
	var checked := 0
	for key in mounts.keys():
		var mount = mounts[key]
		var mount_rec = MountVisual.model_for(mount, _ds)
		if mount_rec == null:
			continue
		checked += 1
		var pad := MountVisual.seat_height_of(mount_rec)
		var y: float = PlayerBodyModel.seat_root_y(body, seat, pad)
		var off := INF
		if not is_nan(y):
			body.position.y = y
			var anchor_y: float = PlayerBodyModel.bone_origin_y(body, str(seat.get("anchor_bone", "hips")))
			off = absf((body.position.y + anchor_y) - (pad + clearance))
		if worst_id.is_empty() or off > worst:
			worst = off
			worst_id = str(mount.get("id"))
	_ok("S7 every modelled mount was seated", checked >= 11, "%d mounts" % checked)
	_ok("S7 every rider keeps its pelvis on the pad", worst <= 0.001,
			"worst %.4f m (%s)" % [worst, worst_id])
	host.queue_free()
	await process_frame


## S8 -- the fallbacks. Width 0 must be the BAKED pose to the millimetre (a
## negative control: if the splay leaked, the two spans would differ), and a rig
## with no legs must refuse by name rather than answer 0 and pretend.
func _width_fallbacks() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	var body := mounted.get("root", null) as Node3D
	var anim: AnimationPlayer = mounted.get("anim", null)
	if body == null or anim == null:
		_ok("S8 a body exists for the fallback legs", false)
		return
	var skel := PlayerBodyModel.find_skeleton(body)
	var splay := SeatSplay.new()
	skel.add_child(splay)
	anim.play("ride_sit")
	anim.seek(1.0, true)
	await process_frame
	await process_frame
	var baked := _stance(body, skel)
	splay.set_width(0.0, RigStruct.get_instance().seat_base_width())
	await process_frame
	await process_frame
	var after := _stance(body, skel)
	_ok("S8 width 0 leaves the baked pose exactly",
			absf(float(after.get("knee", 0.0)) - float(baked.get("knee", 0.0))) <= 0.005,
			"%.4f m vs %.4f m" % [float(baked.get("knee", 0.0)), float(after.get("knee", 0.0))])
	var legless := Skeleton3D.new()
	root.add_child(legless)
	legless.add_bone("hips")
	var orphan := SeatSplay.new()
	legless.add_child(orphan)
	orphan.set_width(0.66, 0.44)
	orphan._process_modification()
	_ok("S8 a rig with no legs refuses by name, never splays silently",
			not orphan.last_refusal.is_empty(), orphan.last_refusal)
	anim.stop()
	host.queue_free()
	legless.queue_free()
	await process_frame


## The FINAL pose's stance, in body-local metres. A `SkeletonModifier3D` writes
## the pose skinning uses, which `get_bone_global_pose_no_override()` reads --
## `get_bone_global_pose()` answers the pose BEFORE the modifier, so measuring
## with it would report every splay as no change at all.
func _stance(body: Node3D, skel: Skeleton3D) -> Dictionary:
	var hips: Vector3 = _bone_final(body, skel, "hips")
	var knee_l: Vector3 = _bone_final(body, skel, "shin_l")
	var knee_r: Vector3 = _bone_final(body, skel, "shin_r")
	var foot_l: Vector3 = _bone_final(body, skel, "foot_l")
	var foot_r: Vector3 = _bone_final(body, skel, "foot_r")
	return {
		"knee": absf(knee_l.x - hips.x) + absf(knee_r.x - hips.x),
		"foot": absf(foot_l.x - hips.x) + absf(foot_r.x - hips.x),
		"drop": hips.y - maxf(foot_l.y, foot_r.y),
		"apart": knee_l.x > hips.x and knee_r.x < hips.x,
		"knee_l_x": knee_l.x,
		"knee_r_x": knee_r.x,
		"hips_x": hips.x,
	}


func _bone_final(body: Node3D, skel: Skeleton3D, bone: String) -> Vector3:
	var idx := skel.find_bone(bone)
	if idx < 0:
		return Vector3.ZERO
	var world: Vector3 = skel.global_transform * skel.get_bone_global_pose_no_override(idx).origin
	return body.global_transform.affine_inverse() * world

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
