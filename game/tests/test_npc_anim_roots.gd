extends SceneTree

## test_npc_anim_roots - an NPC's model animations survive being re-parented.
##
## The idle path used to repoint AnimationPlayer.root_node with get_path(),
## which is ABSOLUTE. The village is built as a child of the world and then
## moved under WorldRoot/StarterVillage, so that path died and the engine
## warned "invalid root_node path" -- the blacksmith's clips never resolved.
## The root must stay relative to the imported model root, and the clip must
## still drive the skeleton after the move.
##
## Run: godot --headless --path . --script res://tests/test_npc_anim_roots.gd

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("npc_anim_roots: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] " + what)
	else:
		_fail += 1
		print("  [FAIL] " + what)


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		_check(false, "DataService present")
		return
	if not ds._loaded:
		ds.load_all_data()
	var npc_data = load("res://data/npc/npc_blacksmith_village.tres")
	_check(npc_data != null, "the blacksmith NPCData loads")
	if npc_data == null:
		return
	var scene: PackedScene = load("res://scenes/npcs/blacksmith_village.tscn")
	_check(scene != null, "the blacksmith scene loads")
	if scene == null:
		return

	# The world's shape: the village is built under the scene root, then moved
	# under a village root -- the move that used to kill an absolute root_node.
	var globe := Node3D.new()
	globe.name = "GlobeWorld"
	root.add_child(globe)
	var npc = scene.instantiate()
	npc.npc_data = npc_data
	globe.add_child(npc)
	await process_frame
	await process_frame

	var ap := _find_ap(npc)
	_check(ap != null, "the mounted model carries an AnimationPlayer")
	if ap == null:
		globe.free()
		return
	var root_path := String(ap.root_node)
	_check(not root_path.begins_with("/"), "root_node is relative, never an absolute path (got '%s')" % root_path)
	var resolved := ap.get_node_or_null(ap.root_node)
	_check(resolved != null, "root_node resolves before the move")
	_check(resolved != null and npc.is_ancestor_of(resolved), "root_node resolves inside the NPC")

	var village := Node3D.new()
	village.name = "StarterVillage"
	globe.add_child(village)
	npc.reparent(village)
	await process_frame
	_check(String(ap.root_node) == root_path, "the move leaves root_node untouched")
	var after := ap.get_node_or_null(ap.root_node)
	_check(after != null, "root_node still resolves after the move")
	_check(after != null and npc.is_ancestor_of(after), "root_node still resolves inside the NPC after the move")

	# The clip's tracks start at that root; the first segment must exist there.
	if after != null:
		var anim := ap.get_animation("idle")
		_check(anim != null and anim.get_track_count() > 0, "the idle clip has tracks")
		if anim != null and anim.get_track_count() > 0:
			var first := String(anim.track_get_path(0))
			var head := first.split(":")[0]
			_check(after.get_node_or_null(NodePath(head)) != null,
				"the clip's first track ('%s') resolves under root_node" % first)

	# And it visibly drives the skeleton through the production path.
	npc._play_model_idle()
	await process_frame
	await process_frame
	_check(ap.is_playing() and ap.current_animation == "idle", "idle plays after the move")
	var skel := _find_skel(npc)
	_check(skel != null, "the model carries a Skeleton3D")
	if skel != null:
		var bone := skel.find_bone("arm_r")
		var q0: Quaternion = skel.get_bone_pose(bone).basis.get_rotation_quaternion()
		await create_timer(0.5).timeout
		var q1: Quaternion = skel.get_bone_pose(bone).basis.get_rotation_quaternion()
		var delta: float = q0.angle_to(q1)
		_check(delta > 0.0, "the idle clip drives arm_r after the move (%.4f rad)" % delta)

	globe.free()

	# --- EVERY HUMANOID NPC WEARS A BODY -----------------------------------
	# Only one NPC record authored a model_id, so every other villager drew the
	# scene's bare cylinder: one robe repeated across the plaza. The sweep
	# refuses BY NAME, so a new NPC record cannot ship bodiless and an id that
	# resolves nothing is a data error, never a silent placeholder.
	var plaza := Node3D.new()
	plaza.name = "NpcPlaza"
	root.add_child(plaza)
	var npc_dir := DirAccess.open("res://data/npc")
	var bodiless: Array = []
	var unresolved: Array = []
	var by_zone: Dictionary = {}
	var record_count := 0
	if npc_dir != null:
		for f in npc_dir.get_files():
			if not f.ends_with(".tres"):
				continue
			var rec = load("res://data/npc/%s" % f)
			if rec == null:
				bodiless.append("%s (unreadable)" % f)
				continue
			record_count += 1
			var mid := str(rec.model_id)
			if mid.is_empty():
				bodiless.append(str(rec.id))
			elif ds.get_model(mid) == null:
				unresolved.append("%s -> %s" % [str(rec.id), mid])
			else:
				var zone := str(rec.zone_id)
				if not by_zone.has(zone):
					by_zone[zone] = {}
					by_zone[zone][mid] = true
				else:
					by_zone[zone][mid] = true
	_check(record_count == 20, "the NPC registry is the authored 20 (found %d)" % record_count)
	_check(bodiless.is_empty(), "every NPC record authors a model_id (no body: %s)" % ", ".join(bodiless))
	_check(unresolved.is_empty(),
		"every NPC model_id resolves to a ModelData (misses: %s)" % ", ".join(unresolved))
	var village_bodies: Dictionary = by_zone.get("zone_village_center", {})
	# Five is the honest floor this registry can reach without new art: the
	# smithy model plus the human and synthetic bodies. Eight village NPCs
	# share those five, so three roles repeat a body until art lands.
	_check(village_bodies.size() >= 5,
		"the village authors at least 5 distinct bodies (found %d: %s)" % [
			village_bodies.size(), ", ".join(village_bodies.keys())])

	# The elder's scene ships a BodyMesh cylinder. Mounting its record's body
	# must hide it, or the cylinder draws through the person.
	var elder_data = load("res://data/npc/npc_village_elder.tres")
	var elder_scene: PackedScene = load("res://scenes/npcs/village_elder.tscn")
	_check(elder_data != null and elder_scene != null, "the elder record and its scene load")
	if elder_data != null and elder_scene != null:
		var elder = elder_scene.instantiate()
		elder.npc_data = elder_data
		plaza.add_child(elder)
		await process_frame
		await process_frame
		var elder_root := elder.get_node_or_null("ModelRoot")
		_check(elder_root != null and elder_root.get_child_count() == 1,
			"the elder mounts one ModelRoot")
		_check(elder.get_node_or_null("ModelRoot/%s" % str(elder_data.model_id)) != null,
			"the mounted body is the record's own model (%s)" % str(elder_data.model_id))
		# The GLBs face +Z; every actor mount turns the root to face -Z
		# (Enemy._mount_base_model, PlayerBodyModel). An NPC that skipped the
		# turn stood with its back to the player.
		_check(elder_root != null and is_equal_approx(elder_root.rotation.y, PI),
			"the mounted body faces -Z like the hero and the enemies (yaw %.3f)" % (
				elder_root.rotation.y if elder_root != null else 0.0))
		var placeholder := elder.get_node_or_null("BodyMesh") as MeshInstance3D
		_check(placeholder != null and not placeholder.visible,
			"the scene's placeholder cylinder is hidden once the body mounts")
		var elder_ap := _find_ap(elder)
		_check(elder_ap != null and elder_ap.is_playing(), "the elder's body plays a clip")
	plaza.free()


func _find_ap(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var found := _find_ap(c)
		if found != null:
			return found
	return null


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skel(c)
		if s != null:
			return s
	return null
