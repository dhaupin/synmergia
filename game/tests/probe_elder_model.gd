extends SceneTree

## Probe: the village elder's generated body resolves through the model
## registry and is a real skinned actor, not a placeholder.
##
## Why this file exists: until round 43 every humanoid NPC wore a PLAYER
## species body because no NPC art existed. The elder now has its own GLB
## (scripts/gen_elder_model.py), and this probe is the receipt:
##
##   1. the record resolves through DataService, its asset is under
##      res://data/models/ and exists on disk
##   2. the GLB carries a Skeleton3D with the shared biped bones, at least
##      twenty mesh parts and all of their materials (a body that lost its
##      robe parts would still pass every id check)
##   3. both authored clips are present AND the walk clip MOVES bones more
##      than idle does -- a clip that plays nothing is the failure this leg
##      exists for, and the NLA slots mean idle sits at 0.0 s and walk at 1.6 s
##   4. the built body is elder-sized and stands on the ground plane
##
## Exit 0 = every leg passed.
## _initialize(), not _init(): the record leg resolves the DataService
## autoload, which attaches after _init.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		push_error("FAIL: no DataService autoload")
		quit(1)
		return
	if not ds._loaded:
		ds.load_all_data()

	var rec: ModelData = ds.get_model("npc_village_elder")
	_check(rec != null, "the registry resolves npc_village_elder")
	if rec == null:
		_finish()
		return
	_check(rec.asset_path.begins_with("res://data/models/"),
		"record asset lives under res://data/models/ (%s)" % rec.asset_path)
	_check(ResourceLoader.exists(rec.asset_path),
		"record asset exists on disk (%s)" % rec.asset_path.get_file())
	_check(rec.animation_clips.get("idle", "") == "idle"
			and rec.animation_clips.get("walk", "") == "walk",
		"record maps the idle and walk states")
	_check(rec.generator.ends_with("gen_elder_model.py"),
		"record names its generator (%s)" % rec.generator)

	var packed := load(rec.asset_path) as PackedScene
	_check(packed != null, "asset loads as a PackedScene")
	if packed == null:
		_finish()
		return
	var inst := packed.instantiate()
	root.add_child(inst)
	var skel := _find_skel(inst)
	var anim := _find_anim(inst)
	_check(skel != null, "asset has a Skeleton3D")
	_check(anim != null, "asset has an AnimationPlayer")

	var meshes: Array = []
	_scan_meshes(inst, meshes)
	_check(meshes.size() >= 20,
		"the body carries at least twenty mesh parts (%d)" % meshes.size())
	var skins := {}
	for m in meshes:
		for i in (m as MeshInstance3D).mesh.get_surface_count():
			var mat = (m as MeshInstance3D).mesh.surface_get_material(i)
			if mat != null:
				skins[str(mat.resource_name)] = true
	_check(skins.has("m_teal"),
		"the one dormant-tech accent survives the export (%s)" % str(skins.keys()))
	_check(skins.has("m_robe") and skins.has("m_wood"),
		"the robe and staff materials survive the export")

	if skel != null and anim != null:
		# The shared biped rig is 14 bones: root, hips, spine, chest, neck,
		# head, arm/forearm x2, thigh/shin x2. Fewer means the export lost a
		# chain; more usually means the "Bone" that armature_add seeds leaked in.
		var bones := skel.get_bone_count()
		_check(bones == 14, "the shared biped rig is intact (%d bones)" % bones)
		var clips := anim.get_animation_list()
		_check(clips.has("idle") and clips.has("walk"),
			"both clips authored in the asset (%s)" % str(clips))
		# NLA slots: idle 0.0 s, walk 1.6 s. Seek INSIDE each slot.
		var moved := _clip_moves(anim, skel, "walk", 1.7, 2.0)
		_check(moved > 0.05,
			"walk clip moves the body (max bone delta %.3f rad)" % moved)
		var idle_moved := _clip_moves(anim, skel, "idle", 0.1, 0.6)
		_check(idle_moved < moved,
			"idle moves less than walk (%.3f < %.3f)" % [idle_moved, moved])

	var lo := INF
	var hi := -INF
	for m in meshes:
		var aabb: AABB = (m as MeshInstance3D).get_aabb()
		var p0: Vector3 = (m as MeshInstance3D).global_transform * aabb.position
		var p1: Vector3 = (m as MeshInstance3D).global_transform * (aabb.position + aabb.size)
		lo = minf(lo, minf(p0.y, p1.y))
		hi = maxf(hi, maxf(p0.y, p1.y))
	var height := hi - lo
	_check(height > 1.4 and height < 2.0,
		"the elder stands elder-sized (%.2f m)" % height)
	_check(absf(lo) < 0.05, "the body stands on the ground plane (lowest %.3f m)" % lo)

	# Round 88: this body's silhouette is ONE ink island already
	# (scripts/check_glb_render_frame.py: islands 1, biggest share 1.000), so
	# the island count cannot improve here -- the AIR between the parts is the
	# number that can. Measured on the previous build: boot_l stood 0.010 m
	# under the hem trim, because the library's shared ankle ring (z 0.09..0.18)
	# sits INSIDE this body's 0.10 m boot and its shoulder root 155 mm under
	# this body's shoulder. That is why lifting the eight shared fillers onto
	# the elder closed nothing. A per-body ankle collar closes the one gap.
	var air := _worst_air(meshes)
	_check(air["gap"] <= 0.005,
		"no part floats off the body (worst air %.3f m at %s)" % [air["gap"], air["part"]])
	_check(_bridge_ok(meshes, "ankle_seal_l", "boot_l", "robe_trim_hem"),
		"the ankle collar spans the boot and the hem trim")

	inst.queue_free()
	_finish()


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("   PASS  %s" % msg)
	else:
		_failed += 1
		print("   FAIL  %s" % msg)


func _finish() -> void:
	print("=== ELDER MODEL PROBE: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 and _passed > 0 else 1)


func _find_skel(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var s := _find_skel(c)
		if s != null:
			return s
	return null


func _find_anim(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for c in node.get_children():
		var a := _find_anim(c)
		if a != null:
			return a
	return null


func _scan_meshes(node: Node, out: Array) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append(node)
	for c in node.get_children():
		_scan_meshes(c, out)


## Every part's box, in body space. The exported bodies bake their transforms
## (check_glb_render_frame refuses a mesh node that carries one), so a part's
## mesh AABB is the box the file stores.
func _boxes(meshes: Array) -> Dictionary:
	var out := {}
	for m in meshes:
		var mi := m as MeshInstance3D
		var aabb: AABB = mi.get_aabb()
		var t: Transform3D = mi.global_transform
		var p0: Vector3 = t * aabb.position
		var p1: Vector3 = t * (aabb.position + aabb.size)
		out[mi.name] = [
			Vector3(minf(p0.x, p1.x), minf(p0.y, p1.y), minf(p0.z, p1.z)),
			Vector3(maxf(p0.x, p1.x), maxf(p0.y, p1.y), maxf(p0.z, p1.z))]
	return out


## The largest distance from any part's box to its nearest neighbour's box, in
## metres. A part that floats -- a boot under a hem, a staff beside a hand --
## is air here even when the silhouette still reads as one piece.
func _worst_air(meshes: Array) -> Dictionary:
	var boxes := _boxes(meshes)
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


## A bridge is real when its own box overlaps BOTH boxes it joins: a filler
## that merely sits near the seam is the defect this leg exists for.
func _bridge_ok(meshes: Array, bridge: String, a: String, b: String) -> bool:
	var boxes := _boxes(meshes)
	if not boxes.has(bridge) or not boxes.has(a) or not boxes.has(b):
		return false
	return _box_gap(boxes[bridge], boxes[a]) <= 0.0 \
		and _box_gap(boxes[bridge], boxes[b]) <= 0.0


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
