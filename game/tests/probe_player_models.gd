extends SceneTree

## Probe: the three playable species bodies (#194) resolve through the SAME
## registry path an enemy uses, and their records really describe the assets.
##
## Legs:
##   1. every species record names a model_id, and DataService resolves it to
##      a ModelData whose asset exists under res://data/models/
##   2. each GLB loads with a Skeleton3D + AnimationPlayer and both authored
##      clips; the walk clip MOVES bones (a clip that plays nothing is the
##      failure this leg exists for)
##   3. two different species mount, and the mounted meshes differ -- one
##      model per species, and a species that silently shared another's body
##      would pass every id check but fail this one
##   4. the refusals are NAMED: a record with no asset, and a record whose
##      asset_path is outside res://data/models/, both refuse without
##      mounting anything (a refusal keeps the placeholder body on purpose)
##   5. the body is not a special case in code: no .glb literal in the player
##      scripts, and the player calls the shared mount + animate doors
##
## Exit 0 = every leg passed.
## _initialize(), not _init(): the data-wiring legs resolve autoloads, which
## attach after _init.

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
	# Script-mode probes boot before the service's own _ready ordering in
	# some harnesses; the wolf probe's documented pattern is to load it.
	if not ds._loaded:
		ds.load_all_data()

	var species_ids := ["akkan", "human", "synthetic"]
	var models := {}

	# --- 1. resolution: species -> model_id -> record -> asset ---
	for sid in species_ids:
		var sp = ds.get_species(sid)
		if sp == null:
			_fail("species '%s' is authored" % sid)
			continue
		_ok("species '%s' is authored" % sid)
		_check(not str(sp.model_id).is_empty(),
			"species '%s' names a model_id ('%s')" % [sid, str(sp.model_id)])
		var rec: ModelData = ds.get_model(str(sp.model_id))
		_check(rec != null, "species '%s' model_id resolves to a ModelData" % sid)
		if rec == null:
			continue
		models[sid] = rec
		_check(rec.id == str(sp.model_id), "record id matches the species' model_id (%s)" % sid)
		_check(rec.asset_path.begins_with("res://data/models/"),
			"record asset lives under res://data/models/ (%s)" % rec.asset_path)
		_check(ResourceLoader.exists(rec.asset_path),
			"record asset exists on disk (%s)" % rec.asset_path.get_file())

	# --- 2. each asset carries the authored clips, and they move ---
	for sid in models.keys():
		var rec: ModelData = models[sid]
		var packed := load(rec.asset_path) as PackedScene
		_check(packed != null, "%s: asset loads as a PackedScene" % sid)
		if packed == null:
			continue
		var inst := packed.instantiate()
		root.add_child(inst)
		var skel := _find_skel(inst)
		var anim := _find_anim(inst)
		_check(skel != null, "%s: asset has a Skeleton3D" % sid)
		_check(anim != null, "%s: asset has an AnimationPlayer" % sid)
		if skel != null and anim != null:
			var clips := anim.get_animation_list()
			_check(clips.has("idle") and clips.has("walk"),
				"%s: clips authored in the asset (%s)" % [sid, str(clips)])
			# The export pipeline lays clips out in NLA slots (idle 0.0,
			# walk 1.6 s -- see model_export_lib / fix_clip_ranges), so a
			# seek lands inside the clip's own slot, not at t=0.
			var moved := _clip_moves(anim, skel, "walk", 1.7, 2.0)
			_check(moved > 0.05,
				"%s: walk clip moves the body (max bone delta %.3f rad)" % [sid, moved])
			var idle_moved := _clip_moves(anim, skel, "idle", 0.1, 0.6)
			_check(idle_moved < moved,
				"%s: idle moves less than walk (%.3f < %.3f)" % [sid, idle_moved, moved])
		# the record's clip list is what a body reads -- never a clip name
		_check(PlayerBodyModel.clip_for(rec, "walk") == "walk",
			"%s: record maps the walk state to the walk clip" % sid)
		inst.queue_free()

	# --- 3. two species really are two bodies ---
	if models.has("akkan") and models.has("human"):
		var host_a := Node3D.new()
		root.add_child(host_a)
		var a: Dictionary = PlayerBodyModel.mount_record(host_a, models["akkan"])
		var host_h := Node3D.new()
		root.add_child(host_h)
		var h: Dictionary = PlayerBodyModel.mount_record(host_h, models["human"])
		var height_a := _mounted_height(a.get("root", null))
		var height_h := _mounted_height(h.get("root", null))
		_check(height_a > 0.0 and height_h > 0.0,
			"both species bodies mounted (akkan %.2f m, human %.2f m)" % [height_a, height_h])
		_check(absf(height_a - height_h) > 0.05,
			"the two mounted bodies differ in size (%.2f vs %.2f m)" % [height_a, height_h])
		host_a.queue_free()
		host_h.queue_free()

	# --- 4. named refusals, and they mount nothing ---
	var empty := ModelData.new()
	empty.id = "player_missing_asset"
	empty.asset_path = ""
	empty.license = "MIT"
	var host_e := Node3D.new()
	root.add_child(host_e)
	var ref_empty: Dictionary = PlayerBodyModel.mount_record(host_e, empty)
	_check(ref_empty.get("root", null) == null, "a record with no asset refuses to mount")
	_check(host_e.get_child_count() == 0, "the refusal mounted nothing (no empty ModelRoot)")
	host_e.queue_free()

	var outside := ModelData.new()
	outside.id = "player_stray_path"
	outside.asset_path = "res://somewhere/else/player.glb"
	outside.license = "MIT"
	var host_o := Node3D.new()
	root.add_child(host_o)
	var ref_out: Dictionary = PlayerBodyModel.mount_record(host_o, outside)
	_check(ref_out.get("root", null) == null, "an asset_path outside res://data/models/ refuses")
	host_o.queue_free()

	var ghost := ModelData.new()
	ghost.id = "player_ghost"
	ghost.asset_path = "res://data/models/players/player_ghost.glb"
	ghost.license = "MIT"
	var host_g := Node3D.new()
	root.add_child(host_g)
	var ref_ghost: Dictionary = PlayerBodyModel.mount_record(host_g, ghost)
	_check(ref_ghost.get("root", null) == null, "a phantom asset refuses by name")
	host_g.queue_free()

	# --- 4b. the PLAYER really mounts it (not just the helper) ---
	# A bare PlayerBase carries the same _apply_species_model the globe body
	# inherits, and with no GameManager it resolves the default species. This
	# is the leg that proves the body path, not just PlayerBodyModel.
	var base_script = load("res://entities/player/player_base.gd")
	if base_script != null:
		var pb = base_script.new()
		root.add_child(pb)
		pb._apply_species_model()
		_check(pb.body_model != null, "the player body mounts its species model")
		_check(pb.body_model_anim != null, "the player body holds the model's AnimationPlayer")
		_check(PlayerBodyModel.clip_for(pb._body_model, "walk") == "walk",
			"the player's mounted record maps the walk state")
		var h := _mounted_height(pb.body_model)
		_check(h > 1.0 and h < 2.2, "the mounted player body is human sized (%.2f m)" % h)
		pb.queue_free()
	else:
		_fail("player_base.gd loads")

	# --- 5. the player reads the registry, it does not name a file ---
	for path in ["res://entities/player/player_base.gd", "res://entities/globe_player.gd"]:
		var src := _read(path)
		_check(not src.contains(".glb"),
			"%s names no .glb (the record is the only place an asset path lives)" % path)
	var base_src := _read("res://entities/player/player_base.gd")
	_check(base_src.contains("PlayerBodyModel.mount_body("), "the player mounts through PlayerBodyModel")
	_check(base_src.contains("_update_body_model_anim("), "the player swaps clips from the record")
	_check(base_src.contains("resolve_species_id()"),
		"species resolution has one home (resolve_species_id)")

	print("=== PLAYER MODEL RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("PLAYER MODEL RECEIPT PASSED")
		quit(0)
	else:
		push_error("PLAYER MODEL RECEIPT FAILED")
		quit(1)


func _clip_moves(anim: AnimationPlayer, skel: Skeleton3D, clip: String, t0: float, t1: float) -> float:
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


func _mounted_height(root_node: Node) -> float:
	if root_node == null:
		return 0.0
	var lo := INF
	var hi := -INF
	var stack: Array = [root_node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and n.mesh != null:
			var aabb: AABB = n.get_aabb()
			var p0: Vector3 = n.global_transform * aabb.position
			var p1: Vector3 = n.global_transform * (aabb.position + Vector3(0, aabb.size.y, 0))
			lo = minf(lo, minf(p0.y, p1.y))
			hi = maxf(hi, maxf(p0.y, p1.y))
		for c in n.get_children():
			stack.append(c)
	return 0.0 if hi < lo else hi - lo


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var f := _find_skel(c)
		if f != null:
			return f
	return null


func _find_anim(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var f := _find_anim(c)
		if f != null:
			return f
	return null


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""
