## probe_mount_frames.gd -- rendered look receipt for the mount models and the
## SEATED rider.
##
## Puts each mount's authored model through MountVisual under a real human male
## body, seated by the ONE law GlobeWorldPlayer uses (`-(SKIN + seat)` for the
## model, the seat pose's anchor on the pad), on a daylight stage, and saves
## frames. Every frame is an A/B pair: the mount is hidden for the baseline
## capture and shown for the second, so the ink delta proves the model is really
## DRAWN and not just resolved.
##
## The seated legs shoot THREE mounts of different shapes (a runner, a wyrm, a
## moth) from the SIDE and from BEHIND, and then release the pose and shoot the
## dismount, so a stand after the saddle can be seen and not just asserted.
##
## Needs a real renderer; --headless draws nothing, so this file is a receipt,
## not a build gate.
##
## Run:
##   SYN_MOUNT_FRAMES_DIR=/tmp/mount_frames \
##   xvfb-run -a godot --path game --rendering-driver vulkan \
##     --resolution 1280x720 --script res://tests/probe_mount_frames.gd
## Optional: SYN_MOUNT_FRAMES_ONLY=mount_gullwing,mount_pearl_ray
##           SYN_MOUNT_FRAMES_SEATED=mount_plains_runner,mount_trench_wyrm
## Pinned in [untriaged] in scripts/testsets.conf (needs a renderer).
extends SceneTree

const MountVisualScript = preload("res://entities/mount_visual.gd")
const PlayerBodyModel = preload("res://core/entities/player_body_model.gd")

const SKIN: float = 1.0          # GlobeWorldPlayer.SKIN (the body's origin above its soles)
const MOUNTS := [
	"mount_plains_runner",
	"mount_meadow_pacer",
	"mount_storm_lancer",
	"mount_gm_skywarden",
	"mount_gullwing",
	"mount_moonwing_moth",
	"mount_skyreef_soarer",
	"mount_vesper_whale",
	"mount_trench_wyrm",
	"mount_pearl_ray",
	"mount_reef_glider",
]
## The three shapes the seated receipt judges: a four-legged runner, a
## serpentine wyrm and a winged moth -- if the seat law only worked on one
## barrel shape, these three would show it.
const SEATED := ["mount_plains_runner", "mount_trench_wyrm", "mount_moonwing_moth"]
const FOV_BODY: float = 44.0
const FOV_SEAT: float = 42.0
const FOV_LINEUP: float = 50.0
const INK_THRESHOLD: float = 0.06
const STRIDE: int = 4
const MIN_INK: float = 0.02
## The legs are a small, partly mount-occluded part of a full frame, so a
## stance change is a few tenths of a percent of the image -- measured 0.86%
## for a 0.22 m knee shift. This is the bar for THAT comparison only.
const WIDTH_INK_MIN: float = 0.004
## The pelvis meets the pad; a couple of centimetres of flesh is allowed.
const SEAT_TOL_M: float = 0.06

var _ds = null
var _cam: Camera3D = null
var _out_dir: String = ""
var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	_out_dir = OS.get_environment("SYN_MOUNT_FRAMES_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/mount_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await process_frame
	await process_frame
	_ds = root.get_node_or_null("DataService")
	_assert(_ds != null, "DataService autoload present")
	if _ds == null:
		_finish()
		return
	if not _ds._loaded:
		_ds.load_all_data()

	_stage()

	var only: String = OS.get_environment("SYN_MOUNT_FRAMES_ONLY")
	var wanted: PackedStringArray = only.split(",", false) if not only.is_empty() else PackedStringArray()
	for mount_id in MOUNTS:
		if not wanted.is_empty() and not wanted.has(str(mount_id)):
			continue
		await _shoot_mount(str(mount_id))
	if wanted.is_empty() or wanted.has("lineup"):
		await _shoot_lineup()
	var seated_only: String = OS.get_environment("SYN_MOUNT_FRAMES_SEATED")
	var seated: PackedStringArray = seated_only.split(",", false) if not seated_only.is_empty() else PackedStringArray()
	for mount_id in SEATED:
		if not seated.is_empty() and not seated.has(str(mount_id)):
			continue
		await _shoot_seated(str(mount_id))
	_finish()


func _stage() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.42, 0.56, 0.72)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.66, 0.76)
	env.ambient_light_energy = 0.55
	world_env.environment = env
	root.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, 20.0, 0.0)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	sun.light_cull_mask = 0xFFFFF
	root.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, -35.0, 0.0)
	fill.light_energy = 0.45
	fill.shadow_enabled = false
	fill.light_cull_mask = 0xFFFFF
	root.add_child(fill)

	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(160.0, 160.0)
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.30, 0.36, 0.26)
	ground_mat.roughness = 1.0
	ground_mesh.material = ground_mat
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = ground_mesh
	root.add_child(ground)

	_cam = Camera3D.new()
	_cam.name = "MountFrameCamera"
	_cam.current = true
	root.add_child(_cam)


## One mount, one standing body: the model at the body's ground point, the
## body's soles on the pad top. This is the A/B ink receipt for the MODEL.
func _shoot_mount(mount_id: String) -> void:
	var rig := await _stage_mount(mount_id, false)
	if rig.is_empty():
		return
	var host: Node3D = rig["host"]
	var visual = rig["visual"]
	var body: Node3D = rig["body"]

	_cam.fov = FOV_BODY
	_cam.global_position = Vector3(3.2, 2.7, -4.8)
	_cam.look_at(Vector3(0.0, 1.5, 0.0), Vector3.UP)

	visual.visible = false
	await process_frame
	await process_frame
	var before: Image = await _grab()
	visual.visible = true
	await process_frame
	await process_frame
	var after: Image = await _grab()
	var pct: float = _ink_delta(before, after)
	_assert(pct >= MIN_INK, "%s: the model draws real ink (%.2f%% changed)" % [mount_id, pct * 100.0])
	var shot: String = _out_dir.path_join("mount_%s.png" % mount_id.trim_prefix("mount_"))
	_assert(after.save_png(shot) == OK, "%s: saved %s" % [mount_id, shot.get_file()])
	var bare: String = _out_dir.path_join("mount_%s_bare.png" % mount_id.trim_prefix("mount_"))
	before.save_png(bare)
	print("    %s: seat %.2f m, %.2f%% changed -> %s" % [mount_id, float(rig["seat"]), pct * 100.0, shot.get_file()])

	if body != null:
		body.queue_free()
	host.queue_free()
	await process_frame
	await process_frame


## The SEATED receipt: the rider holds the catalog's seat pose, sits on the pad
## by the seat law, and is shot from the side and from behind. Then the pose is
## released and the dismount is shot -- the same body, standing on the ground.
func _shoot_seated(mount_id: String) -> void:
	var rig := await _stage_mount(mount_id, true)
	if rig.is_empty():
		return
	var host: Node3D = rig["host"]
	var visual = rig["visual"]
	var body: Node3D = rig["body"]
	var animator = rig["animator"]
	var anim: AnimationPlayer = rig["anim"]
	var seat: float = float(rig["seat"])

	_assert(animator != null and animator.is_holding(), "%s: the animator holds the seat pose" % mount_id)
	_assert(anim != null and anim.current_animation == "ride_sit",
			"%s: the body plays ride_sit (got '%s')" % [mount_id, "" if anim == null else anim.current_animation])

	# The pelvis on the pad: the anchor bone, raised by the pose's clearance,
	# must land on the pad top the record authors.
	var seat_rec: Dictionary = RigStruct.get_instance().mount_seat("ride_sit")
	var anchor_y: float = PlayerBodyModel.bone_origin_y(body, str(seat_rec.get("anchor_bone", "hips")))
	var pelvis_local: float = body.position.y + anchor_y - float(seat_rec.get("clearance_m", 0.0))
	var pelvis_world: float = host.position.y + pelvis_local
	var pad_world: float = host.position.y - SKIN
	_assert(absf(pelvis_world - pad_world) <= SEAT_TOL_M,
			"%s: the pelvis sits on the pad (%.3f m vs %.3f m, %.3f m gap)" % [
				mount_id, pelvis_world, pad_world, pelvis_world - pad_world])

	var lowest: float = host.position.y + body.position.y + PlayerBodyModel.lowest_y(body)
	_assert(lowest > 0.05, "%s: the seated rider never reaches the ground (lowest %.3f m)" % [mount_id, lowest])

	# -- the saddle WIDTH: the mount's own number drives the stance -----
	# The seat pose bakes ONE stance; SeatSplay moves each thigh joint by
	# half the authored width difference, so the knees straddle the flank
	# the record was measured at. The pelvis must not move: a wider mount
	# opens the legs, it never lifts the seat.
	var mount_rec = _ds.get_model(mount_id)
	var width: float = MountVisualScript.seat_width_of(mount_rec)
	var base_width: float = RigStruct.get_instance().seat_base_width()
	var skel := PlayerBodyModel.find_skeleton(body)
	_assert(skel != null, "%s: the rider has a skeleton to splay" % mount_id)
	var splay: SeatSplay = null
	if skel != null:
		splay = SeatSplay.new()
		splay.name = "SeatSplay"
		skel.add_child(splay)
		splay.set_width(width, base_width)
		await process_frame
		await process_frame
		var knee_span: float = _knee_span(body, skel)
		_assert(absf(knee_span - width) <= 0.03,
				"%s: the knees straddle the authored width (%.3f m of %.3f m)" % [mount_id, knee_span, width])
		var pelvis_after: float = host.position.y + body.position.y \
				+ PlayerBodyModel.bone_origin_y(body, str(seat_rec.get("anchor_bone", "hips"))) \
				- float(seat_rec.get("clearance_m", 0.0))
		_assert(absf(pelvis_after - pad_world) <= SEAT_TOL_M,
				"%s: the splay leaves the pelvis on the pad (%.3f m vs %.3f m)" % [mount_id, pelvis_after, pad_world])

	# -- side, BAKED first: the same camera, the shipped stance ---------
	_cam.fov = FOV_SEAT
	_cam.global_position = Vector3(5.0, 2.3, -0.6)
	_cam.look_at(Vector3(0.0, 1.45, 0.0), Vector3.UP)
	if splay != null:
		splay.set_width(0.0, base_width)
	await process_frame
	await process_frame
	var baked: Image = await _grab()
	var baked_path: String = _out_dir.path_join("seated_%s_side_baked.png" % mount_id.trim_prefix("mount_"))
	_assert(baked.save_png(baked_path) == OK, "%s: saved %s" % [mount_id, baked_path.get_file()])

	# -- side, at the authored width ------------------------------------
	if splay != null:
		splay.set_width(width, base_width)
	await process_frame
	await process_frame
	var side: Image = await _grab()
	var side_path: String = _out_dir.path_join("seated_%s_side.png" % mount_id.trim_prefix("mount_"))
	_assert(side.save_png(side_path) == OK, "%s: saved %s" % [mount_id, side_path.get_file()])

	# -- behind, high and off the shoulder: a dead-level rear view puts the
	#    whole barrel between the camera and the legs, so the stance cannot
	#    read. A rear 3/4 from above shows the knees against both flanks.
	_cam.global_position = Vector3(1.9, 3.7, 4.2)
	_cam.look_at(Vector3(0.0, 1.35, 0.0), Vector3.UP)
	await process_frame
	await process_frame
	var behind: Image = await _grab()
	var behind_path: String = _out_dir.path_join("seated_%s_behind.png" % mount_id.trim_prefix("mount_"))
	_assert(behind.save_png(behind_path) == OK, "%s: saved %s" % [mount_id, behind_path.get_file()])
	_assert(_ink_delta(side, behind) >= MIN_INK,
			"%s: the two views really differ (%.2f%%)" % [mount_id, _ink_delta(side, behind) * 100.0])
	# The width is a STANCE, so it has to move pixels: compare the shipped
	# pose with the authored one on the same camera. Only mounts whose
	# saddle differs from the pose's own width can show a delta (the pose is
	# authored at %.2f m), so the pair is saved for every mount and the ink
	# is only asserted where there is a real shift to see.
	var shift_m: float = absf(width - base_width)
	var width_ink: float = _ink_delta(baked, side)
	if shift_m >= 0.10:
		_assert(width_ink >= WIDTH_INK_MIN,
				"%s: the authored width really moves the stance (%.2f m shift, %.2f%% ink)" % [mount_id, shift_m, width_ink * 100.0])
	print("    %s: saddle %.2f m (pose %.2f m), knees %.3f m, baked-vs-authored ink %.2f%%" % [
			mount_id, width, base_width, _knee_span(body, skel), width_ink * 100.0])

	# -- dismount: release the pose, stand on the ground --------------
	visual.clear()
	animator.release_hold(0.0)
	host.position.y = SKIN
	await process_frame
	await process_frame
	_assert(not animator.is_holding(), "%s: the dismount clears the held pose" % mount_id)
	_assert(anim.current_animation == "idle",
			"%s: the body stands in idle after the saddle (got '%s')" % [mount_id, anim.current_animation])
	_stand_body(body)
	await process_frame
	await process_frame
	var stand_low: float = host.position.y + body.position.y + PlayerBodyModel.lowest_y(body)
	_assert(absf(stand_low) <= 0.05, "%s: the standing soles are on the ground (%.3f m)" % [mount_id, stand_low])
	_cam.global_position = Vector3(5.0, 2.3, -0.6)
	_cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	await process_frame
	await process_frame
	var stand: Image = await _grab()
	var stand_path: String = _out_dir.path_join("dismount_%s_side.png" % mount_id.trim_prefix("mount_"))
	_assert(stand.save_png(stand_path) == OK, "%s: saved %s" % [mount_id, stand_path.get_file()])
	_assert(_ink_delta(side, stand) >= MIN_INK,
			"%s: the seated and dismount frames differ (%.2f%%)" % [mount_id, _ink_delta(side, stand) * 100.0])
	print("    %s: seated side/behind + dismount -> seated_%s_{side,behind}.png, dismount_%s_side.png" % [
		mount_id, mount_id.trim_prefix("mount_"), mount_id.trim_prefix("mount_")])

	body.queue_free()
	host.queue_free()
	await process_frame
	await process_frame


## Stage one mount under a rider. `seated` holds the catalog's seat pose and
## seats the body by the seat law; otherwise the body stands on the pad.
## Answers {"host","visual","body","animator","anim","seat"} or {} on a refusal.
func _stage_mount(mount_id: String, seated: bool) -> Dictionary:
	var mount = _ds.get_mount(mount_id)
	_assert(mount != null, "%s: the mount record resolves" % mount_id)
	if mount == null:
		return {}
	var record = _ds.get_model(mount_id)
	_assert(record != null, "%s: its ModelData record resolves" % mount_id)
	if record == null:
		return {}
	var seat: float = MountVisualScript.seat_height_of(record)
	_assert(seat > 0.0, "%s: authors a seat (%.3f m)" % [mount_id, seat])

	var host := Node3D.new()
	host.name = "MountHost"
	host.position.y = SKIN + seat   # the body origin's height over the ground
	root.add_child(host)

	var visual = MountVisualScript.new()
	visual.name = "MountVisual"
	host.add_child(visual)
	var worn: bool = visual.wear(mount)
	_assert(worn, "%s: MountVisual wears the model" % mount_id)
	if not worn:
		host.queue_free()
		return {}
	visual.position = Vector3(0.0, -(SKIN + seat), 0.0)

	var rider := await _body_at(seat)
	var body: Node3D = rider["root"]
	var animator = null
	var anim: AnimationPlayer = rider["anim"]
	if seated and anim != null and is_instance_valid(anim):
		animator = RigAnimator.new(body, anim, rider["model"])
		var held: Dictionary = animator.hold(RigStruct.get_instance().seat_clip())
		if not bool(held.get("ok", false)):
			_assert(false, "%s: the seat pose holds (%s)" % [mount_id, str(held.get("reason", ""))])
		_seat_body(body)
	return {
		"host": host,
		"visual": visual,
		"body": body,
		"animator": animator,
		"anim": anim,
		"seat": seat,
	}


## The seat law, from the ONE place that owns it: the pose's anchor bone on the
## pad (body-local -SKIN), raised by the pose's authored clearance.
func _seat_body(body: Node3D) -> void:
	var rig := RigStruct.get_instance()
	var seat_rec: Dictionary = rig.mount_seat(rig.seat_clip())
	var y: float = PlayerBodyModel.seat_root_y(body, seat_rec, -SKIN)
	if not is_nan(y):
		body.position.y = y


## The rider's knee span in metres, off the pose skinning uses. A
## SkeletonModifier3D writes that pose, which is what
## `get_bone_global_pose_no_override()` reads -- `get_bone_global_pose()`
## answers the pose BEFORE the modifier, so measuring with it would report
## every splay as no change at all.
func _knee_span(body: Node3D, skel: Skeleton3D) -> float:
	if skel == null:
		return 0.0
	var hips := _bone_x(body, skel, "hips")
	var left := _bone_x(body, skel, "shin_l")
	var right := _bone_x(body, skel, "shin_r")
	return absf(left - hips) + absf(right - hips)


func _bone_x(body: Node3D, skel: Skeleton3D, bone: String) -> float:
	var idx := skel.find_bone(bone)
	if idx < 0:
		return 0.0
	var world: Vector3 = skel.global_transform * skel.get_bone_global_pose_no_override(idx).origin
	return (body.global_transform.affine_inverse() * world).x


## The standing law (GlobeWorldPlayer._seat_species_model): the model's lowest
## drawn point at body-local -SKIN.
func _stand_body(body: Node3D) -> void:
	body.position.y = 0.0
	var lowest: float = PlayerBodyModel.lowest_y(body)
	if lowest != INF:
		body.position.y = -SKIN - lowest


## The human male body on its host, with the record that animates it.
func _body_at(seat: float) -> Dictionary:
	var host := Node3D.new()
	host.name = "RiderBody"
	host.position.y = SKIN + seat
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
	if rec == null:
		_assert(false, "the human male body record resolves")
		return {"root": host, "anim": null, "model": null}
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	var body := mounted.get("root", null) as Node3D
	_assert(body != null, "the human male body mounts")
	if body == null:
		return {"root": host, "anim": null, "model": rec}
	_stand_body(body)
	return {"root": body, "anim": mounted.get("anim", null), "model": rec}


func _shoot_lineup() -> void:
	var group := Node3D.new()
	group.name = "MountLineup"
	root.add_child(group)
	var shown := 0
	for i in MOUNTS.size():
		var model: ModelData = _ds.get_model(str(MOUNTS[i]))
		if model == null or not ResourceLoader.exists(model.asset_path):
			_assert(false, "lineup: %s resolves its GLB" % str(MOUNTS[i]))
			continue
		var packed := load(model.asset_path) as PackedScene
		if packed == null:
			continue
		var inst := packed.instantiate() as Node3D
		inst.position = Vector3((float(i) - 5.0) * 1.55, 0.0, 0.0)
		inst.rotation.y = deg_to_rad(-24.0)
		group.add_child(inst)
		shown += 1
	await process_frame
	await process_frame
	_assert(shown == MOUNTS.size(), "lineup: %d of %d mount models instantiate" % [shown, MOUNTS.size()])
	_cam.fov = FOV_LINEUP
	_cam.global_position = Vector3(0.0, 3.4, 13.5)
	_cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	group.visible = false
	await process_frame
	await process_frame
	var before: Image = await _grab()
	group.visible = true
	await process_frame
	await process_frame
	var after: Image = await _grab()
	var pct: float = _ink_delta(before, after)
	_assert(pct >= MIN_INK, "lineup: the mounts draw real ink (%.2f%% changed)" % (pct * 100.0))
	var shot: String = _out_dir.path_join("mount_lineup.png")
	_assert(after.save_png(shot) == OK, "lineup: saved %s" % shot.get_file())
	print("    lineup: %.2f%% changed, %d models -> %s" % [pct * 100.0, shown, shot.get_file()])
	group.queue_free()
	await process_frame
	await process_frame


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _ink_delta(a: Image, b: Image) -> float:
	var w: int = mini(a.get_width(), b.get_width())
	var h: int = mini(a.get_height(), b.get_height())
	var changed: int = 0
	var total: int = 0
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			var d: float = absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			if d > INK_THRESHOLD:
				changed += 1
			total += 1
			x += STRIDE
		y += STRIDE
	return float(changed) / float(maxi(total, 1))


func _assert(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
		print("  PASS %s" % label)
	else:
		_failed += 1
		print("  FAIL %s" % label)


func _finish() -> void:
	print("MOUNT FRAMES: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
