## probe_trainer_model.gd - the academy trainer's generated body is real.
##
## Run: godot --headless --path game --script res://tests/probe_trainer_model.gd
## (or: sh scripts/godot_test_runner.sh probe_trainer_model -j 1)
##
## The blacksmith probe only asked "does the glb load with two clips". This
## receipt asks the questions a body has to answer before an NPC can wear it:
##   1. The record resolves through DataService and validates (a GLB with no
##      record, or a record with a phantom asset, is a registry miss).
##   2. The asset path is the registry path and the id matches the filename.
##   3. The mesh is a body, not one box: 30+ parts over 6+ materials.
##   4. The shared biped rig is intact: 14 bones, the names the clip catalog
##      and the animator resolve.
##   5. Both clips exist, and the WALK clip actually moves a bone MORE than
##      idle does (a clip that plays nothing is the defect this catches).
##
## Seeks land INSIDE each clip's NLA slot (idle 0.0 s, walk 1.6 s -- see
## model_export_lib / fix_clip_ranges), never at t=0.
##
## Exit 0 = every check observed. A zero-check run fails by construction.
extends SceneTree

const MODEL_ID := "npc_academy_trainer"
const GLB_PATH := "res://data/models/npcs/npc_academy_trainer.glb"
const BONES := ["root", "hips", "spine", "chest", "neck", "head",
	"arm_l", "forearm_l", "arm_r", "forearm_r",
	"thigh_l", "shin_l", "thigh_r", "shin_r"]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])


func _run() -> void:
	await process_frame
	print("=== TRAINER MODEL PROBE ===")

	# --- 1-2. the record is the registry ------------------------------------
	var ds = root.get_node_or_null("DataService")
	_ok("DataService present", ds != null)
	var rec = ds.get_model(MODEL_ID) if ds != null else null
	_ok("the record resolves through DataService", rec != null)
	if rec != null:
		var errs: PackedStringArray = rec.validate()
		_ok("the record validates", errs.is_empty(), "(%s)" % ", ".join(errs))
		_ok("the id IS the filename", str(rec.id) == MODEL_ID, "(%s)" % str(rec.id))
		_ok("the asset path is the registry path", str(rec.asset_path) == GLB_PATH,
			"(%s)" % str(rec.asset_path))
		var clips: Dictionary = rec.animation_clips
		_ok("the record maps idle and walk", clips.has("idle") and clips.has("walk"),
			"(%s)" % str(clips.keys()))

	# --- 3-5. the body itself ----------------------------------------------
	var scene: PackedScene = load(GLB_PATH)
	_ok("the glb loads", scene != null)
	if scene == null:
		_finish()
		return
	var inst: Node = scene.instantiate()
	root.add_child(inst)
	await process_frame
	var found := _scan(inst)
	_ok("the body is 30+ mesh parts", int(found["meshes"]) >= 30,
		"(%d parts)" % int(found["meshes"]))
	var mats: Dictionary = found["materials"]
	_ok("the body uses 6+ materials", mats.size() >= 6,
		"(%d materials)" % mats.size())
	# The body must be ASSEMBLED, not a pile of parts: measure the world AABB
	# of every mesh. An exploded rig (a mesh parented twice, or weights bound
	# to a moved rest pose) passes a part count and fails this.
	var box := _aabb(inst)
	var height: float = box.size.y
	var width: float = maxf(box.size.x, box.size.z)
	_ok("the body stands 1.6-2.1 m tall", height >= 1.6 and height <= 2.1,
		"(%.2f m)" % height)
	_ok("the body is no wider than 1.2 m", width <= 1.2, "(%.2f m)" % width)
	var skel: Skeleton3D = found["skeleton"]
	_ok("a Skeleton3D is present", skel != null)
	if skel != null:
		_ok("the shared biped rig has 14 bones", skel.get_bone_count() == 14,
			"(%d bones)" % skel.get_bone_count())
		var missing: Array = []
		for b in BONES:
			if skel.find_bone(b) < 0:
				missing.append(b)
		_ok("every shared bone name resolves", missing.is_empty(),
			"(missing: %s)" % ", ".join(missing))
	var anim: AnimationPlayer = found["anim"]
	_ok("an AnimationPlayer is present", anim != null)
	if anim != null:
		var list: Array = found["anims"]
		_ok("the idle clip ships", "idle" in list, "(%s)" % ", ".join(list))
		_ok("the walk clip ships", "walk" in list, "(%s)" % ", ".join(list))
		if skel != null and "idle" in list and "walk" in list:
			var walk_moved := _clip_moves(anim, skel, "walk", 1.70, 2.00)
			var idle_moved := _clip_moves(anim, skel, "idle", 0.10, 0.40)
			_ok("the walk clip moves the body", walk_moved > 0.10,
				"(max bone delta %.3f rad)" % walk_moved)
			_ok("idle moves less than walk", idle_moved < walk_moved,
				"(%.3f < %.3f)" % [idle_moved, walk_moved])
	inst.queue_free()
	_finish()


func _finish() -> void:
	print("Trainer model: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## World-space AABB of every mesh under the body. Skinned parts report their
## own bind bounds, so this is the assembled silhouette.
func _aabb(node: Node) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var local: AABB = (n as MeshInstance3D).mesh.get_aabb()
			var world: AABB = (n as MeshInstance3D).global_transform * local
			if first:
				out = world
				first = false
			else:
				out = out.merge(world)
		for c in n.get_children():
			stack.append(c)
	return out


func _scan(node: Node) -> Dictionary:
	var out := {"meshes": 0, "skeleton": null, "anim": null,
		"anims": [], "materials": {}}
	if node is MeshInstance3D:
		out["meshes"] = int(out["meshes"]) + 1
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var m = mi.mesh.surface_get_material(i)
				if m != null:
					out["materials"][m.resource_path if m.resource_path != "" else m.get_instance_id()] = true
	if node is Skeleton3D and out["skeleton"] == null:
		out["skeleton"] = node
	if node is AnimationPlayer and out["anim"] == null:
		out["anim"] = node
		out["anims"] = (node as AnimationPlayer).get_animation_list()
	for c in node.get_children():
		var sub := _scan(c)
		out["meshes"] = int(out["meshes"]) + int(sub["meshes"])
		if out["skeleton"] == null:
			out["skeleton"] = sub["skeleton"]
		if out["anim"] == null:
			out["anim"] = sub["anim"]
			out["anims"] = sub["anims"]
		for k in (sub["materials"] as Dictionary).keys():
			out["materials"][k] = true
	return out


## The greatest bone-rotation change between two times inside one clip. A clip
## that plays nothing returns ~0, which is the failure this leg exists for.
func _clip_moves(anim: AnimationPlayer, skel: Skeleton3D, clip: String,
		t0: float, t1: float) -> float:
	if not anim.has_animation(clip):
		return 0.0
	anim.play(clip)
	anim.seek(t0, true)
	var before := {}
	for b in skel.get_bone_count():
		before[b] = skel.get_bone_pose(b).basis.get_rotation_quaternion()
	anim.seek(t1, true)
	var worst := 0.0
	for b in skel.get_bone_count():
		var q: Quaternion = before[b]
		var now: Quaternion = skel.get_bone_pose(b).basis.get_rotation_quaternion()
		worst = maxf(worst, q.angle_to(now))
	return worst
