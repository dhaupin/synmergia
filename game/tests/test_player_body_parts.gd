## test_player_body_parts -- a body assembles: its parts CONNECT.
##
## Round 59 watched the playable human draw as ~8 disconnected cuboids while
## an NPC beside it stood whole. The cause was the generator, not the mount:
## `scripts/gen_player_models.py` added a 1 m cube and then scaled it by
## size/2 (the default cube's factor), so every part shipped at HALF its
## authored metres and each box shrank away from its neighbour while the bones
## kept the authored spacing. The gear generator had the same bug and it was
## fixed the same way (`test_gear_models` measures every piece).
##
## This gate measures the ASSET, so the cause cannot come back quietly:
##   1. every part of every one of the six player bodies intersects at least
##      one other part (a 2 cm tolerance for a seam that touches)
##   2. the mounted body's height is the height its profile RECORD claims
##
## A CPU skin is used (weight * bone_global_rest * inverse_bind) because a
## mount is a node tree, not a render: the numbers here are geometry, and no
## pixel is claimed. Named skins answer -1 from get_bind_bone -- the bind's
## name is what resolves the bone.
extends SceneTree

## Points closer than this count as touching. A cube seam is exact; a 2 cm
## slack absorbs float error, not a missing box.
const TOUCH_M: float = 0.02
## The mounted body is compared with its profile record; the same 3% the
## presentation gate allows (a height is a claim, measured on the mesh).
const HEIGHT_TOLERANCE: float = 0.03

var _passed := 0
var _failed := 0


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _initialize() -> void:
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		push_error("FAIL: no DataService autoload")
		quit(1)
		return
	if not ds._loaded:
		ds.load_all_data()
	var profiles: Dictionary = BodyProfile.all()
	_check(profiles.size() == 6, "six body profiles authored (got %d)" % profiles.size())
	for sid in ["human", "akkan", "synthetic"]:
		for ptype in ["male", "female"]:
			_body(ds, sid, ptype)
	print("test_player_body_parts: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _body(ds, sid: String, ptype: String) -> void:
	var label := "%s/%s" % [sid, ptype]
	var profile: BodyProfile = BodyProfile.for_body(sid, ptype)
	var rec: ModelData = ds.get_model(BodyProfile.model_id_for(sid, ptype))
	if profile == null or rec == null:
		_fail("%s: profile + record resolve" % label)
		return
	var host := Node3D.new()
	root.add_child(host)
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	var body_root = mounted.get("root", null)
	if body_root == null:
		_fail("%s: the body mounts (%s)" % [label, _last_refusal()])
		host.queue_free()
		return
	var skel := _find_skeleton(body_root)
	if skel == null:
		_fail("%s: the mounted body carries a Skeleton3D" % label)
		host.queue_free()
		return
	var boxes: Array = []
	for mi in _find_meshes(body_root):
		boxes.append(_rest_aabb(mi, skel, body_root))
	_check(boxes.size() >= 20, "%s: the body is built from its parts (%d)" % [label, boxes.size()])
	var stranded: Array = []
	for i in range(boxes.size()):
		var touches := false
		for j in range(boxes.size()):
			if i == j:
				continue
			if _touches(boxes[i], boxes[j]):
				touches = true
				break
		if not touches:
			stranded.append(String(_find_meshes(body_root)[i].name))
	_check(stranded.is_empty(),
		"%s: every part connects to the body (%s)" % [label, "all %d" % boxes.size() if stranded.is_empty() else "stranded: " + ", ".join(stranded)])
	var union: AABB = boxes[0]
	for b in boxes:
		union = union.merge(b)
	var height: float = union.size.y
	_check(absf(height - float(profile.height_m)) / float(profile.height_m) < HEIGHT_TOLERANCE,
		"%s: the mesh is the recorded height (%.3f vs %.3f m)" % [label, height, float(profile.height_m)])
	host.queue_free()


func _last_refusal() -> String:
	var gl = root.get_node_or_null("GameLog")
	return "see the PlayerBodyModel refusal in the log" if gl != null else "no log"


## Two AABBs touch when their expanded boxes overlap on every axis.
func _touches(a: AABB, b: AABB) -> bool:
	var ea := a.grow(TOUCH_M)
	return ea.intersects(b)


func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skeleton(c)
		if s != null:
			return s
	return null


func _find_meshes(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_find_meshes(c))
	return out


## The transform from `node` up to the scene root: this runs before the node
## entered a tree, where global_transform is refused.
func _xform_to(scene_root: Node, node: Node3D) -> Transform3D:
	var x := node.transform
	var p: Node = node.get_parent()
	while p != null and p != scene_root:
		if p is Node3D:
			x = (p as Node3D).transform * x
		p = p.get_parent()
	return x


## CPU-skin every vertex of a part at the skeleton's REST pose.
func _rest_aabb(mi: MeshInstance3D, skel: Skeleton3D, scene_root: Node) -> AABB:
	var skin: Skin = mi.skin
	var mesh: Mesh = mi.mesh
	var part_xform: Transform3D = _xform_to(scene_root, mi)
	var skel_xform: Transform3D = _xform_to(scene_root, skel)
	if skin == null or mesh == null:
		return AABB(part_xform.origin, Vector3.ZERO)
	var lo := Vector3.ZERO
	var hi := Vector3.ZERO
	var first := true
	for s in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		if bones.size() == 0 or weights.size() == 0:
			for v in verts:
				var p: Vector3 = part_xform * v
				if first:
					lo = p
					hi = p
				else:
					lo = lo.min(p)
					hi = hi.max(p)
				first = false
			continue
		for i in range(verts.size()):
			var acc := Vector3.ZERO
			for k in range(4):
				var bi: int = bones[i * 4 + k]
				var w: float = weights[i * 4 + k]
				if w <= 0.0 or bi < 0 or bi >= skin.get_bind_count():
					continue
				# Named skins answer -1 from get_bind_bone; the bind's NAME
				# resolves the bone (asking only for the index skinned nothing).
				var bone: int = skin.get_bind_bone(bi)
				if bone < 0:
					bone = skel.find_bone(skin.get_bind_name(bi))
				if bone < 0 or bone >= skel.get_bone_count():
					continue
				var xform: Transform3D = skel.get_bone_global_rest(bone) * skin.get_bind_pose(bi)
				acc += (xform * verts[i]) * w
			var world: Vector3 = skel_xform * acc
			if first:
				lo = world
				hi = world
			else:
				lo = lo.min(world)
				hi = hi.max(world)
			first = false
	if first:
		return AABB(part_xform.origin, Vector3.ZERO)
	return AABB(lo, hi - lo)
