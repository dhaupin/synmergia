## test_globe_concord_loop - THE CONCORD LOOP LIVES ON THE GLOBE.
##
## planar-retirement Step 1 (the flagship port). Before this, only the
## planar world_playable created the Ancient Door + Concord Stone, so
## `ActsService` (which scans the "ancient_doors" group) never saw a door
## on the planet the player actually plays -- the whole
## watch-the-sky -> solve-the-day -> the-door-opens-at-dawn loop was dead.
## This receipt proves the loop is live on the globe:
##   1. LAW: VillageProps.build_concord places the Ancient Door, the
##      Concord Stone and the Haven Waystone in METER reach of the spawn
##      plaza, each in its group; the waystone's PropBody wraps its meshes.
##   2. SCENE: a real globe boot builds the props under world_root, the
##      SkySigns renderer is mounted, the local body carries the interact
##      resolution, and physics rays hit the waystone's solid PropBody.
##   3. FLAGSHIP: ActsService sees the globe door and a door_opened records
##      a chapter; the Concord Stone records a window insight through
##      SignService; the Waystone reads the tally (read-only) and its
##      globe-body leg answers within reach.
##
## Run: godot --headless --path game --script res://tests/test_globe_concord_loop.gd
extends SceneTree

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"

var _passed := 0
var _failed := 0


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_ok(msg)
	else:
		_fail(msg)
	return cond


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("--- GLOBE CONCORD LOOP RECEIPT ---")
	await process_frame

	await _leg_law_build_concord()
	await _leg_globe_scene()
	await _leg_flagship()

	print("=== GLOBE CONCORD LOOP RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("GLOBE CONCORD LOOP RECEIPT PASSED")
		quit(0)
	else:
		print("GLOBE CONCORD LOOP RECEIPT FAILED")
		quit(1)


## LEG 1 (LAW): VillageProps.build_concord places the two props near the
## spawn plaza and each joins its own group on _ready.
func _leg_law_build_concord() -> void:
	var VP: GDScript = load("res://entities/village_props.gd")
	var root_node := Node3D.new()
	root.add_child(root_node)
	var no_walk := func(_dir: Vector3) -> float: return 0.0
	VP.build_concord(root_node, 100.0, 0.52, no_walk)
	await process_frame
	var door := root_node.get_node_or_null("AncientDoor")
	var stone := root_node.get_node_or_null("ConcordStone")
	var waystone := root_node.get_node_or_null("HavenWaystone")
	_check(door != null, "build_concord places the Ancient Door")
	_check(stone != null, "build_concord places the Concord Stone")
	_check(waystone != null, "build_concord places the Haven Waystone")
	if waystone != null:
		var TGenW = load("res://scenes/worlds/terrain_gen.gd")
		var spawn_w: Vector3 = TGenW.SPAWN_CENTER
		var wd: float = spawn_w.angle_to(waystone.position.normalized()) * 100.0
		_check(wd < 15.0, "the waystone is a short walk from spawn (%.1f m arc)" % wd)
		var wmesh := _find_mesh(waystone)
		_check(wmesh != null, "the waystone mounts a real MeshInstance3D")
		_check(waystone.get_node_or_null("Model") != null,
			"the waystone mounts the ModelData asset (node 'Model')")
		var wnames: Array = []
		_collect_mesh_names(waystone, wnames)
		_check(wnames.size() == 7, "the waystone mounts 7 mesh parts (got %d)" % wnames.size())
		for part in ["plinth", "step", "shaft", "crown", "finial", "rune_ring", "rune_bar"]:
			_check(wnames.has(part), "waystone part present: %s" % part)
		_check(waystone.is_in_group("waystones"), "the Haven Waystone joins 'waystones'")
		_check(str(waystone.get("display_name")) == "Haven Waystone",
			"the waystone carries the authored display name")
		_check(str(waystone.get_interaction_prompt()).contains("Read"),
			"the waystone prompt asks to be read")
		var wbody := waystone.get_node_or_null("PropBody") as StaticBody3D
		_check(wbody != null, "the waystone carries a PropBody (PropCollider)")
		if wbody != null:
			var wshape := _first_shape(wbody)
			var wsize: Vector3 = wshape.shape.size if wshape != null and wshape.shape is BoxShape3D else Vector3.ZERO
			_check(absf(wsize.x - 0.98) < 0.05 and absf(wsize.y - 2.66) < 0.05 and absf(wsize.z - 0.98) < 0.05,
				"the waystone collider box wraps the obelisk (got %s)" % str(wsize))
			_check(wbody.collision_layer > 0 and wbody.collision_mask == 0 and wbody.is_in_group("climbable"),
				"the waystone PropBody rides the solid prop layer")
	if door != null:
		_check(door.is_in_group("ancient_doors"), "the globe Ancient Door joins 'ancient_doors'")
		_check(str(door.get("display_name")) == "The First Ancient", "the door carries the authored display name")
		# Meter reach: the door sits ~7 m of arc from spawn, not 240 m.
		var TGen = load("res://scenes/worlds/terrain_gen.gd")
		var spawn: Vector3 = TGen.SPAWN_CENTER
		var d: float = spawn.angle_to(door.position.normalized()) * 100.0
		_check(d < 15.0, "the door is a short walk from spawn (%.1f m arc)" % d)
	if stone != null:
		_check(stone.is_in_group("concord_stones"), "the globe Concord Stone joins 'concord_stones'")
		_check(str(stone.get("display_name")) == "The Haven Stone", "the stone carries the authored display name")
	root_node.queue_free()


## LEG 2 (SCENE): a real globe boot builds the Concord loop under
## world_root, mounts the sky signs, and gives the local body the interact
## resolution.
func _leg_globe_scene() -> void:
	ProjectSettings.set_setting(RADIUS_SETTING, 100.0)
	var packed: PackedScene = load(GLOBE_SCENE)
	if not _check(packed != null and packed.can_instantiate(), "globe scene loads"):
		return
	var globe = packed.instantiate()
	root.add_child(globe)
	# Wait for the boot waves (the Concord loop is one of them).
	var deadline: int = Time.get_ticks_msec() + 60000
	while not globe.has_meta("boot_waves_done_ms") and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(globe.has_meta("boot_waves_done_ms"), "the boot waves finish (the world dresses)")
	# Drain the async mesh lane before reads + quit (the probe law).
	var clipmap = globe.get("clipmap")
	var drain_deadline: int = Time.get_ticks_msec() + 60000
	while clipmap != null and clipmap.mesh_pending() > 0 and Time.get_ticks_msec() < drain_deadline:
		await process_frame
	await process_frame

	var world_root: Node = globe.get("world_root")
	var door: Node3D = world_root.get_node_or_null("AncientDoor")
	var stone: Node3D = world_root.get_node_or_null("ConcordStone")
	var waystone: Node3D = world_root.get_node_or_null("HavenWaystone")
	_check(door != null, "the globe builds the Ancient Door into the world")
	_check(stone != null, "the globe builds the Concord Stone into the world")
	_check(waystone != null, "the globe builds the Haven Waystone into the world")
	if door != null:
		_check(door.is_in_group("ancient_doors"), "the globe door is in the 'ancient_doors' group")
	if stone != null:
		_check(stone.is_in_group("concord_stones"), "the globe stone is in the 'concord_stones' group")
	var wbody: StaticBody3D = null
	if waystone != null:
		_check(waystone.is_in_group("waystones"), "the globe waystone is in the 'waystones' group")
		wbody = waystone.get_node_or_null("PropBody") as StaticBody3D
		_check(wbody != null, "the globe waystone carries a PropBody")

	# The SkySigns renderer rides the globe (adopted by the player).
	var player = globe.get("player")
	var sky_signs: Node = null
	if player != null:
		sky_signs = player.get_node_or_null("SkySigns")
	_check(sky_signs != null, "the SkySigns constellation renderer is mounted on the globe")
	if sky_signs != null:
		_check(sky_signs.is_in_group("sky_signs"), "the sky renderer is in the 'sky_signs' group")
		# T097 tiny draws: the 12 star quads pool into ONE MultiMesh draw.
		var sky_mm: MultiMesh = null
		if sky_signs.get_child_count() == 1 and sky_signs.get_child(0) is MultiMeshInstance3D:
			sky_mm = (sky_signs.get_child(0) as MultiMeshInstance3D).multimesh
		_check(sky_mm != null and sky_mm.instance_count == 12 and sky_mm.mesh != null \
				and sky_mm.mesh.get_surface_count() == 1,
			"the constellation is one MultiMesh draw (T097 tiny draws)")

	# The local body carries the interact resolution (the planar parity).
	if player != null:
		_check(player.has_method("_try_interact"), "the globe body has the interact dispatch")
		_check(player.has_method("_activate_nearby_ancient_door"), "the globe body resolves the Ancient Door")
		_check(player.has_method("_activate_nearby_concord_stone"), "the globe body resolves the Concord Stone")
		_check(player.has_method("_activate_nearby_waystone"), "the globe body resolves the Haven Waystone")

	# SOLIDITY: rays in the live physics space hit the globe waystone's own
	# PropBody at three heights, and one above the finial clears it.
	if waystone != null and wbody != null:
		await physics_frame
		await physics_frame
		var world_3d: World3D = root.world_3d
		var space: PhysicsDirectSpaceState3D = world_3d.direct_space_state if world_3d != null else null
		if _check(space != null, "the globe physics space is live for the solidity rays"):
			var xf: Transform3D = waystone.global_transform
			var up: Vector3 = xf.basis.y.normalized()
			var outv: Vector3 = xf.basis.z.normalized()
			var base: Vector3 = xf.origin
			for h in [0.25, 1.3, 2.4]:
				var hit: Dictionary = _ray(space, base + outv * 2.2 + up * h, base + up * h)
				var rel: Vector3 = (hit.get("position", base) - base) if not hit.is_empty() else Vector3.ZERO
				var off: Vector3 = rel - up * rel.dot(up)
				_check(not hit.is_empty() and hit.get("collider") == wbody and off.length() > 0.38 and off.length() < 0.60,
					"a ray at %.2f m hits the waystone's PropBody at its face (%.2f m off the axis)" % [h, off.length()])
			var over: Dictionary = _ray(space, base + outv * 2.2 + up * 3.2, base + up * 3.2)
			_check(over.is_empty() or over.get("collider") != wbody,
				"a ray above the finial does not hit the waystone body")


## LEG 3 (FLAGSHIP): ActsService sees the globe door; a door_opened
## records a chapter. The Concord Stone records a window insight.
func _leg_flagship() -> void:
	var acts = root.get_node_or_null("ActsService")
	var signs = root.get_node_or_null("SignService")
	if not _check(acts != null and signs != null, "ActsService + SignService are mounted"):
		return
	var globe = _find_globe()
	if globe == null:
		_fail("globe not found for the flagship leg")
		return
	var world_root: Node = globe.get("world_root")
	var door: Node3D = world_root.get_node_or_null("AncientDoor")
	if door == null:
		_fail("no globe door for the flagship leg")
		return

	# ActsService scans the "ancient_doors" group on a timer; run a scan now
	# (idempotent) so the assertion is deterministic.
	acts._scan_doors()
	_check(door.door_opened.is_connected(acts._on_door_opened),
		"ActsService wired the globe door's door_opened")

	# A door open records a chapter. Clear the ledger, unlock the day the
	# door tracks, then open it through its REAL interact path.
	acts._recorded.clear()
	acts._next_fill.clear()
	acts._rebuild_next_fill()
	var day: int = door._resolve_day()
	if day >= 0:
		signs._unlocked_days[day] = true
	var stub := {"entity_id": "concord_receipt_pilot"}
	var result: Dictionary = door.try_interact(stub)
	_check(bool(result.get("ok", false)), "the globe door opens on E (msg: %s)" % str(result.get("message", "")))
	await process_frame
	_check(not acts._recorded.is_empty(),
		"a door_opened on the globe records a Chronicle chapter")

	# The Concord Stone records a window insight through SignService.
	var stone: Node3D = world_root.get_node_or_null("ConcordStone")
	if stone == null:
		_fail("no globe stone for the insight leg")
		return
	var sresult: Dictionary = stone.try_interact(stub)
	_check(bool(sresult.get("ok", false)),
		"the globe Concord Stone records an insight on E (msg: %s)" % str(sresult.get("message", "")))

	# The Haven Waystone reads the tally through SignService (read-only).
	var waystone: Node3D = world_root.get_node_or_null("HavenWaystone")
	if waystone == null:
		_fail("no globe waystone for the tally leg")
	else:
		var wday: int = signs.current_day_index() + 1
		signs._unlocked_days[wday] = true
		var wres: Dictionary = waystone.try_interact(stub)
		_check(bool(wres.get("ok", false)) and str(wres.get("reason", "")) == "code_whole",
			"the waystone reads the whole code on E (msg: %s)" % str(wres.get("message", "")))
		var player = globe.get("player")
		if player != null and player.has_method("_activate_nearby_waystone"):
			var body_node: Node3D = player as Node3D
			var saved: Vector3 = body_node.global_position
			body_node.global_position = waystone.global_position + waystone.global_transform.basis.z * 2.0
			var prompt_in: String = str(player.call("nearest_interact_prompt"))
			_check(prompt_in == "[E] Read the waystone",
				"the HUD prompt helper names the waystone in reach (got '%s')" % prompt_in)
			var handled: bool = bool(player.call("_activate_nearby_waystone"))
			_check(handled, "the globe waystone leg answers within the 4 m reach")
			# The spawn seat can sit beside a hub notice board or lore prop; park
			# the body well clear of every readable (the check is distance-only) so
			# the cleared-prompt leg tests the prompt, not the seat.
			body_node.global_position = Vector3(0.0, 500.0, 0.0)
			var prompt_out: String = str(player.call("nearest_interact_prompt"))
			_check(prompt_out == "",
				"the prompt clears when no readable prop is in reach (got '%s')" % prompt_out)
			body_node.global_position = saved

	# The HUD shows the prop's own words: one InteractPrompt label, bottom
	# centre, fed by the globe body's nearest_interact_prompt().
	var hud_src := FileAccess.get_file_as_string("res://ui/hud/hud_layer.gd")
	_check(hud_src.find("INTERACT_PROMPT_NAME") >= 0 and hud_src.find("nearest_interact_prompt") >= 0,
		"the HUD mounts an InteractPrompt label fed by nearest_interact_prompt")

	# Cleanup: free the globe so the run exits clean.
	globe.queue_free()
	await process_frame


## First MeshInstance3D under a node (the waystone GLB is 7 named parts;
## the first in tree order is one of them).
func _first_shape(body: StaticBody3D) -> CollisionShape3D:
	for c in body.get_children():
		if c is CollisionShape3D:
			return c as CollisionShape3D
	return null


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	return space.intersect_ray(q)


func _find_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		return n as MeshInstance3D
	for c in n.get_children():
		var hit := _find_mesh(c)
		if hit != null:
			return hit
	return null


func _collect_mesh_names(n: Node, out: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append(str(n.name))
	for c in n.get_children():
		_collect_mesh_names(c, out)


func _find_globe() -> Node:
	for c in root.get_children():
		if c.get_script() != null and str(c.get_script().resource_path).ends_with("globe_world.gd"):
			return c
	return null
