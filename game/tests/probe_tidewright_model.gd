## probe_tidewright_model.gd - the Haven tidewright's body is REAL, not a borrowed species body.
##
## Run: sh scripts/godot_test_runner.sh probe_tidewright_model -j 1
##
## The generator (scripts/gen_tidewright_model.py) is deterministic and headless, so this
## probe is the receipt that the artifact it wrote is a body: mesh parts,
## materials, the shared 14-bone biped chain, and both clips. It also names
## the parts that make the silhouette its own (HIS: the net over one shoulder, the sawn plank over the other, the knee boots),
## because a body that merely has lots of boxes is not the body authored.
##
## Exit 0 = every check observed.
extends SceneTree

const GLB: String = "res://data/models/npcs/npc_tidewright_fenwick.glb"
const RECORD: String = "npc_tidewright_fenwick"
const LABEL: String = "TIDEWRIGHT MODEL PROBE"
const MIN_MESHES: int = 30
const MIN_MATS: int = 6
## The parts that make this body his, by name.
const SIGNATURE_PARTS: Array = ["net_band", "plank", "boot_l"]
## The shared humanoid chain: every generated NPC rides this one skeleton.
const BONES: Array = ["root", "hips", "spine", "chest", "neck", "head",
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
	print("=== %s ===" % LABEL)
	var ds = root.get_node_or_null("DataService")
	_ok("DataService present", ds != null)

	var rec = ds.get_model(RECORD) if ds != null and ds.has_method("get_model") else null
	_ok("the registry resolves %s" % RECORD, rec != null)
	if rec != null:
		_ok("the record names this glb", str(rec.asset_path) == GLB,
			"(%s)" % str(rec.asset_path))
		_ok("the record validates", (rec.validate() as Array).is_empty(),
			"(%s)" % ", ".join(rec.validate()))
		_ok("idle and walk are authored", rec.animation_clips.has("idle")
			and rec.animation_clips.has("walk"), "(%s)" % str(rec.animation_clips))

	var scene: PackedScene = load(GLB)
	_ok("the glb loads", scene != null)
	if scene == null:
		_finish()
		return
	var inst := scene.instantiate()
	root.add_child(inst)
	await process_frame

	var scan := _scan(inst)
	var meshes: int = int(scan["meshes"])
	var mats: int = (scan["materials"] as Dictionary).size()
	var bones: int = int(scan["bones"])
	var anims: Array = scan["anims"]
	_ok("the body is many parts, not one block", meshes >= MIN_MESHES,
		"(%d meshes, floor %d)" % [meshes, MIN_MESHES])
	_ok("the palette is authored", mats >= MIN_MATS, "(%d materials: %s)" % [
		mats, ", ".join((scan["materials"] as Dictionary).keys())])
	_ok("a skeleton is present", bones > 0, "(%d bones)" % bones)
	var named := _named_bones(inst)
	_ok("the shared biped chain is complete", named == BONES.size(),
		"(%d of %d named bones)" % [named, BONES.size()])
	_ok("idle and walk both survive the merge", _has(anims, "idle") and _has(anims, "walk"),
		"(%s)" % ", ".join(anims))

	var missing := _missing_parts(inst)
	_ok("the authored silhouette parts are present", missing.is_empty(),
		"(missing: %s)" % ", ".join(missing))

	# The walk must MOVE more than the idle on the same bone: a clip that
	# exists but carries flat curves is the defect the clip merge paid for.
	var idle_span := _bone_span(inst, "idle", "thigh_l")
	var walk_span := _bone_span(inst, "walk", "thigh_l")
	_ok("the walk clip moves the leg", walk_span > idle_span + 0.05,
		"(thigh_l span walk %.3f vs idle %.3f rad)" % [walk_span, idle_span])
	_ok("the idle clip is a breath, not a step", idle_span < walk_span,
		"(idle %.3f rad)" % idle_span)

	inst.queue_free()
	_finish()


func _finish() -> void:
	print("--- %s: %d passed, %d failed ---" % [LABEL, _pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _has(arr: Array, name: String) -> bool:
	for a in arr:
		if str(a) == name:
			return true
	return false


func _missing_parts(inst: Node) -> Array:
	var found := {}
	for node in inst.find_children("*", "MeshInstance3D", true, false):
		found[str((node as Node).name)] = true
	var out: Array = []
	for p in SIGNATURE_PARTS:
		if not found.has(str(p)):
			out.append(str(p))
	return out


func _scan(node: Node) -> Dictionary:
	var out := {"meshes": 0, "bones": 0, "anims": [], "materials": {}}
	if node is MeshInstance3D and node.mesh != null:
		out["meshes"] = int(out["meshes"]) + 1
		for s in node.mesh.get_surface_count():
			var m = node.mesh.surface_get_material(s)
			if m != null:
				(out["materials"] as Dictionary)[m.resource_name] = true
	if node is Skeleton3D:
		out["bones"] = int(out["bones"]) + node.get_bone_count()
	if node is AnimationPlayer:
		out["anims"].append_array(node.get_animation_list())
	for c in node.get_children():
		var sub := _scan(c)
		out["meshes"] = int(out["meshes"]) + int(sub["meshes"])
		out["bones"] = int(out["bones"]) + int(sub["bones"])
		out["anims"].append_array(sub["anims"])
		for k in (sub["materials"] as Dictionary).keys():
			(out["materials"] as Dictionary)[k] = true
	return out


func _named_bones(inst: Node) -> int:
	var found := 0
	for sk in _all(inst, "Skeleton3D"):
		for b in BONES:
			if sk.find_bone(str(b)) >= 0:
				found += 1
	return found


func _all(node: Node, cls: String) -> Array:
	var out: Array = []
	if node.is_class(cls):
		out.append(node)
	for c in node.get_children():
		out.append_array(_all(c, cls))
	return out


## The largest rotation change a clip keys on one bone, in radians. Read from
## the Animation resource itself: no playback, no frame budget, and a flat
## curve cannot hide behind a clip that merely exists.
func _bone_span(inst: Node, clip: String, bone: String) -> float:
	for ap in _all(inst, "AnimationPlayer"):
		if not ap.has_animation(clip):
			continue
		var a: Animation = ap.get_animation(clip)
		for t in a.get_track_count():
			if a.track_get_type(t) != Animation.TYPE_ROTATION_3D:
				continue
			var path := str(a.track_get_path(t))
			if path.find(bone) < 0:
				continue
			var lo := INF
			var hi := -INF
			for k in a.track_get_key_count(t):
				var q: Quaternion = a.track_get_key_value(t, k)
				var ang: float = q.get_angle()
				lo = minf(lo, ang)
				hi = maxf(hi, ang)
			if hi > lo:
				return hi - lo
	return 0.0
