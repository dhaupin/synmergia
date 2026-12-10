## probe_merchant_model.gd - the generated merchant body is real.
##
## Run: sh ./scripts/godot_test_runner.sh probe_merchant_model -j 1
##
## The generator (scripts/gen_merchant_model.py) can exit 0 and still ship a
## body that is a single box, a rig with no clips, or a model sunk through the
## floor. This probe is the receipt, and it reads the artifact rather than
## trusting the generator's own print:
##
##   1. REGISTRY: DataService resolves `npc_merchant_general`, its record
##      names the shipped asset, and the asset exists on disk.
##   2. BODY: the GLB instantiates into a body of at least 40 mesh parts, with
##      at least 8 distinct materials (a one-material body is a placeholder).
##   3. RIG: a Skeleton3D with the biped's 14 bones, and the named bones the
##      clips key (thigh_l, arm_l, head) are present.
##   4. CLIPS: idle and walk both exist, and the walk rotates a bone more
##      than the idle does -- measured from the clip data, so a flat curve
##      (the old "legs never moved" defect) FAILS instead of passing.
##   5. FOOTING: the body stands on its pivot (bounds start at y ~0) and is
##      human height (1.55..2.00 m including the hat).
##
## Exit 0 = every check observed.
extends SceneTree

const MODEL_ID := "npc_merchant_general"
const ASSET := "res://data/models/npcs/npc_merchant_general.glb"
const MIN_PARTS := 40
const MIN_MATERIALS := 8

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("Merchant model: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])


func _run() -> void:
	# --- 1. REGISTRY ------------------------------------------------------
	var ds := root.get_node_or_null("DataService")
	_ok("DataService present", ds != null)
	if ds == null:
		return
	var record = ds.get_model(MODEL_ID)
	_ok("the registry resolves %s" % MODEL_ID, record != null)
	if record == null:
		return
	_ok("the record names the shipped asset", str(record.asset_path) == ASSET,
		"(asset_path %s)" % str(record.asset_path))
	_ok("the asset exists on disk", ResourceLoader.exists(ASSET))
	_ok("the record declares both clips",
		record.animation_clips.has("idle") and record.animation_clips.has("walk"),
		"(%s)" % str(record.animation_clips))
	_ok("the record credits its generator",
		str(record.generator) == "scripts/gen_merchant_model.py",
		"(%s)" % str(record.generator))

	var scene: PackedScene = load(ASSET)
	_ok("the glb loads as a scene", scene != null)
	if scene == null:
		return
	var inst: Node3D = scene.instantiate()
	root.add_child(inst)
	await process_frame

	# --- 2. BODY ----------------------------------------------------------
	var meshes: Array = []
	var skeleton: Skeleton3D = null
	var player: AnimationPlayer = null
	_scan(inst, meshes, true)
	skeleton = _first_skeleton(inst)
	player = _first_player(inst)
	var mats := {}
	for mi in meshes:
		var m: Material = (mi as MeshInstance3D).get_active_material(0)
		if m != null:
			mats[m.resource_path if m.resource_path != "" else m.get_instance_id()] = true
	_ok("the body has at least %d mesh parts" % MIN_PARTS, meshes.size() >= MIN_PARTS,
		"(%d parts)" % meshes.size())
	_ok("the body wears at least %d materials" % MIN_MATERIALS, mats.size() >= MIN_MATERIALS,
		"(%d materials)" % mats.size())

	# --- 3. RIG -----------------------------------------------------------
	_ok("the body carries a Skeleton3D", skeleton != null)
	if skeleton != null:
		_ok("the skeleton is the biped's 14 bones", skeleton.get_bone_count() == 14,
			"(%d bones)" % skeleton.get_bone_count())
		for bone in ["root", "hips", "spine", "chest", "neck", "head",
				"arm_l", "forearm_l", "arm_r", "forearm_r",
				"thigh_l", "shin_l", "thigh_r", "shin_r"]:
			_ok("bone %s exists" % bone, skeleton.find_bone(bone) >= 0)
		_ok("no stray 'Bone' from the armature operator", skeleton.find_bone("Bone") == -1)

	# --- 4. CLIPS ---------------------------------------------------------
	_ok("the body carries an AnimationPlayer", player != null)
	if player != null:
		var clips := player.get_animation_list()
		_ok("idle and walk both survived the export",
			clips.has("idle") and clips.has("walk"), "(%s)" % str(clips))
		var idle_motion := _clip_motion(player, "idle")
		var walk_motion := _clip_motion(player, "walk")
		_ok("the idle clip animates a bone", idle_motion > 0.0,
			"(%.3f rad of peak rotation summed over tracks)" % idle_motion)
		_ok("the walk swings a bone more than the idle does",
			walk_motion > idle_motion * 2.0 and walk_motion > 0.3,
			"(walk %.3f rad vs idle %.3f rad)" % [walk_motion, idle_motion])

	# --- 5. FOOTING -------------------------------------------------------
	var bounds := _bounds(meshes)
	_ok("the body stands on its pivot", absf(bounds.position.y) <= 0.05,
		"(aabb min y %.3f)" % bounds.position.y)
	var height: float = bounds.size.y
	_ok("the body is human height", height >= 1.55 and height <= 2.0,
		"(%.2f m)" % height)
	var forward: float = bounds.size.z
	_ok("the body is not collapsed along z", forward > 0.2, "(%.2f m deep)" % forward)

	inst.queue_free()


func _scan(node: Node, meshes: Array, first: bool) -> void:
	if node is MeshInstance3D:
		meshes.append(node)
	for c in node.get_children():
		_scan(c, meshes, false)


func _first_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var found := _first_skeleton(c)
		if found != null:
			return found
	return null


func _first_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for c in node.get_children():
		var found := _first_player(c)
		if found != null:
			return found
	return null


## Peak rotation of every rotation track, summed. A flat curve measures 0.0,
## which is exactly the defect this leg exists to catch.
func _clip_motion(player: AnimationPlayer, clip: String) -> float:
	var anim := player.get_animation(clip)
	if anim == null:
		return -1.0
	var total := 0.0
	for t in anim.get_track_count():
		if anim.track_get_type(t) != Animation.TYPE_ROTATION_3D:
			continue
		var n := anim.track_get_key_count(t)
		if n < 2:
			continue
		var base: Quaternion = anim.track_get_key_value(t, 0)
		var peak := 0.0
		for k in n:
			var q: Quaternion = anim.track_get_key_value(t, k)
			peak = maxf(peak, absf(base.angle_to(q)))
		total += peak
	return total


func _bounds(meshes: Array) -> AABB:
	var out := AABB()
	var first := true
	for mi in meshes:
		var m := mi as MeshInstance3D
		var box: AABB = (m.global_transform * m.get_aabb())
		if first:
			out = box
			first = false
		else:
			out = out.merge(box)
	return out
