## probe_ferryman_model.gd - the Sundered ferryman's body is REAL, not a borrowed species body.
##
## Run: sh scripts/godot_test_runner.sh probe_ferryman_model -j 1
##
## The generator (scripts/gen_ferryman_model.py) is deterministic and headless, so this
## probe is the receipt that the artifact it wrote is a body: mesh parts,
## materials, the shared 14-bone biped chain, and both clips. It also names
## the parts that make the silhouette its own (HIS: the oar, the low brim, the tarred coat to the knee),
## because a body that merely has lots of boxes is not the body authored.
##
## Exit 0 = every check observed.
extends SceneTree

const GLB: String = "res://data/models/npcs/npc_ferryman_sundered.glb"
const RECORD: String = "npc_ferryman_sundered"
const LABEL: String = "FERRYMAN MODEL PROBE"
const MIN_MESHES: int = 30
const MIN_MATS: int = 6
## The parts that make this body his, by name.
const SIGNATURE_PARTS: Array = ["oar_blade", "hat_brim", "coat_hem"]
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

	# Round 88: the DRAWN silhouette split into THREE ink islands -- the body,
	# the head and the left shoulder (scripts/check_glb_render_frame.py, on the
	# previous build). The head stood 132 mm above the coat collar and each
	# shoulder 175 mm off the torso, because the library's shared fillers sit
	# at the shared rig's heights, not his. Two laws here: no part floats, and
	# each bridge really spans the two boxes it joins (a filler that merely
	# sits near a seam is the defect this leg exists for).
	var air := _worst_air(inst)
	_ok("no part floats off the body", air["gap"] <= 0.005,
		"(worst air %.3f m at %s)" % [air["gap"], air["part"]])
	_ok("the neck column spans the collar and the skull",
		_bridge_ok(inst, "neck_seal", "coat_collar", "skull"))
	_ok("each shoulder bridge spans the torso and the shoulder",
		_bridge_ok(inst, "arm_seal_l", "torso", "shoulder_l")
			and _bridge_ok(inst, "arm_seal_r", "torso", "shoulder_r"))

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


## Every part's box, in body space. The exported bodies bake their transforms
## (check_glb_render_frame refuses a mesh node that carries one), so a part's
## mesh AABB is the box the file stores.
func _boxes(inst: Node) -> Dictionary:
	var out := {}
	for node in _all(inst, "MeshInstance3D"):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var aabb: AABB = mi.get_aabb()
		var t: Transform3D = mi.global_transform
		var p0: Vector3 = t * aabb.position
		var p1: Vector3 = t * (aabb.position + aabb.size)
		out[mi.name] = [
			Vector3(minf(p0.x, p1.x), minf(p0.y, p1.y), minf(p0.z, p1.z)),
			Vector3(maxf(p0.x, p1.x), maxf(p0.y, p1.y), maxf(p0.z, p1.z))]
	return out


## The largest distance from any part's box to its nearest neighbour's box, in
## metres. A part that floats -- a boot under a hem, an oar beside a hand -- is
## air here even when the silhouette still reads as one piece.
func _worst_air(inst: Node) -> Dictionary:
	var boxes := _boxes(inst)
	var names: Array = boxes.keys()
	var worst := 0.0
	var worst_name := "none"
	for i in names.size():
		var best := INF
		for j in names.size():
			if i == j:
				continue
			best = minf(best, _box_gap(boxes[names[i]], boxes[names[j]]))
		if best > worst:
			worst = best
			worst_name = str(names[i])
	return {"gap": worst, "part": worst_name}


func _box_gap(a: Array, b: Array) -> float:
	var total := 0.0
	for i in 3:
		var d: float = maxf(a[0][i] - b[1][i], b[0][i] - a[1][i])
		if d > 0.0:
			total += d * d
	return sqrt(total)


## A bridge is real when its own box overlaps BOTH boxes it joins.
func _bridge_ok(inst: Node, bridge: String, a: String, b: String) -> bool:
	var boxes := _boxes(inst)
	if not boxes.has(bridge) or not boxes.has(a) or not boxes.has(b):
		return false
	return _box_gap(boxes[bridge], boxes[a]) <= 0.0 \
		and _box_gap(boxes[bridge], boxes[b]) <= 0.0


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
