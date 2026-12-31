# probe_mount_models.gd - the ridden body a player actually sees (art/models
# round 1: mounts).
#
# The gate (test_mount_visual) proves the chain in isolation: record -> registry
# -> mesh -> seat -> body law. This probe proves it WHERE A PLAYER STANDS: the
# real globe, the hero's own spawn seat in Haven (zone_village_center), the real
# RideService whistle, and the mount's model measured against the surface law
# the body rides.
#
# Legs:
#   M1  the globe boots and the hero stands in Haven (zone_village_center)
#   M2  the whistle: RideService grants + summons the Plains Runner, the body
#       adopts the mount's laws AND wears its model
#   M3  the model's base sits on the ground the body rides (measured from the
#       mesh, in metres, against the surface law)
#   M4  the saddle pad is under the rider's soles (the seat law, measured on
#       the worn mesh -- not read back from the record)
#   M5  every catalog mount wears a mesh whose base is on the ground plane and
#       whose pad top is the seat its record authors
#   M6  the dismiss clears the model and hands back the humanoid lift
#
# A headless run has no pixels: these are NUMBERS, and the report says so. The
# pixel receipt is the native lane (scripts/play_native.sh + the agent door's
# /see), which is a look lane, not this probe.
#
# Run: godot --headless --path game --script res://tests/probe_mount_models.gd
extends SceneTree

const OPEN_WORLD_M := 20000.0
const SETTLE_FRAMES := 90
## The mount's base may float by the ground law's own tolerance (the snap band
## is 5 cm; a body on a slope sits a hair above the flat law).
const BASE_TOL_M := 0.15
## The pad under the soles: the rider's feet ARE the seat, so this is tight.
const SEAT_TOL_M := 0.05
const MOUNT_ID := "mount_plains_runner"

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _run() -> void:
	await process_frame
	var boot = load("res://tests/support/globe_boot.gd")
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "main")
	var hero: Node3D = boot.player(globe)
	if globe == null or hero == null:
		_check("M1 the globe boots with a hero", false, "globe=%s hero=%s" % [str(globe != null), str(hero != null)])
		quit(1)
		return
	for _i in range(SETTLE_FRAMES):
		await physics_frame

	# -- M1: where the player stands --------------------------------------
	var zones = root.get_node_or_null("ZoneManager")
	var zone_id := ""
	if zones != null and zones.has_method("get_entity_zone_id"):
		zone_id = str(zones.get_entity_zone_id(hero))
	_check("M1 the hero stands in Haven", zone_id == "zone_village_center", "zone '%s'" % zone_id)

	# -- M2: the whistle --------------------------------------------------
	var rides = root.get_node_or_null("RideService")
	var pid := str(hero.entity_id)
	_check("M2 RideService is live", rides != null, "pid '%s'" % pid)
	if rides == null:
		await boot.teardown(globe, self)
		quit(1)
		return
	_register_rider(pid, 60)
	var granted: bool = rides.grant_mount(pid, MOUNT_ID)
	var summoned: bool = rides.summon(pid, MOUNT_ID)
	await _frames(3)
	_check("M2 the whistle: granted + summoned", granted and summoned,
			"granted=%s summoned=%s" % [str(granted), str(summoned)])
	_check("M2 the body adopted the mount's laws", hero.is_mounted(), "mounted=%s" % str(hero.is_mounted()))
	var visual = hero.mount_visual
	_check("M2 the body WEARS the mount's model", visual != null and visual.is_wearing(),
			"visual=%s wearing=%s" % [str(visual != null), str(visual != null and visual.is_wearing())])
	if visual == null or not visual.is_wearing():
		await boot.teardown(globe, self)
		quit(1)
		return

	# -- M3/M4: measured against the ground the body rides ----------------
	# The body's OWN copy of the planet frame is the one its seat law uses (a
	# floating-origin rebase moves the scene's centre, never the body's).
	var center: Vector3 = hero.planet_center
	var up: Vector3 = (hero.global_position - center).normalized()
	var base_local := _local_lowest_y(visual)
	var base_world: Vector3 = visual.global_transform * Vector3(0.0, base_local, 0.0)
	var shell_r: float = float(hero.planet_radius) + float(hero.ground_offset)
	var shell_alt: float = (base_world - center).dot(up) - shell_r
	# The body's ride lift is the WALK surface (terrain displacement + caps) plus
	# the saddle; the mount's base must be that surface, so the two minus the
	# saddle must agree. At Haven the walk surface is tens of metres above the
	# bare shell, which is why the bare shell is not the baseline.
	var walk_lift: float = float(hero._ride_lift) - float(hero.saddle_lift())
	_check("M3 the mount's hooves stand on the ground the body rides",
			absf(shell_alt - walk_lift) <= BASE_TOL_M,
			"base %.3f m above the shell vs the walk surface %.3f m" % [shell_alt, walk_lift])
	var pad_local := _local_node_top_y(visual, "seat")
	var pad_world: Vector3 = visual.global_transform * Vector3(0.0, pad_local, 0.0)
	var soles: Vector3 = hero.global_position - up * float(hero.SKIN)
	var gap: float = (pad_world - soles).dot(up)
	_check("M4 the saddle pad is under the rider's soles",
			absf(gap) <= SEAT_TOL_M, "pad %.3f m vs soles %.3f m (%.3f m gap)" % [pad_world.dot(up), soles.dot(up), gap])
	_check("M4 the rider rides the record's seat",
			absf(hero.saddle_lift() - 1.35) < 0.001, "saddle lift %.3f m" % hero.saddle_lift())

	# -- M5: every catalog mount -----------------------------------------
	var ds = root.get_node_or_null("DataService")
	var bad_base := []
	var bad_seat := []
	var ids := []
	var no_model := []
	var glider_ids := []
	for id in ds.get_all_mounts().keys():
		var mount = ds.get_mount(str(id))
		if str(mount.model_path).is_empty():
			no_model.append(str(id))
			continue
		if mount.is_glider():
			glider_ids.append(str(id))
			continue
		ids.append(str(id))
	ids.sort()
	_check("M5 every catalog record authors a model, and the eleven MOUNTS carry a saddle",
			ids.size() == 11 and glider_ids.size() == 6 and no_model.is_empty(),
			"%d mounts + %d gliders modelled, unmodelled: %s" % [ids.size(), glider_ids.size(), str(no_model)])
	for id in ids:
		var mount = ds.get_mount(id)
		var one = MountVisual.new()
		if not one.wear(mount):
			bad_base.append("%s: no mesh" % id)
			one.free()
			continue
		var base := _local_lowest_y(one)
		if absf(base) > 0.02:
			bad_base.append("%s: base %.3f" % [id, base])
		var pad := _local_node_top_y(one, "seat")
		if absf(pad - one.seat_height()) > 0.02:
			bad_seat.append("%s: pad %.3f vs record %.3f" % [id, pad, one.seat_height()])
		one.free()
	_check("M5 every modelled mount wears a mesh whose base is on the ground", bad_base.is_empty(),
			"%d mounts, %s" % [ids.size(), str(bad_base)])
	_check("M5 every mount's pad top is its authored seat", bad_seat.is_empty(), str(bad_seat))

	# -- M6: the dismiss --------------------------------------------------
	rides.dismiss(pid)
	await _frames(3)
	_check("M6 the dismiss clears the model", not visual.is_wearing(), "wearing=%s" % str(visual.is_wearing()))
	_check("M6 the dismiss hands back the humanoid lift", absf(hero.saddle_lift()) < 0.001,
			"saddle lift %.3f m" % hero.saddle_lift())

	print("MOUNT MODELS: %d passed, %d failed" % [_pass, _fail])
	await boot.teardown(globe, self)
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _frames(n: int) -> void:
	for _i in range(n):
		await physics_frame


## Register a high-level character so the level gate knows this rider (the same
## world-entry hook probe_riding rides).
func _register_rider(pid: String, level: int) -> void:
	var gm = root.get_node_or_null("GameManager")
	if gm == null:
		return
	var cd = load("res://core/schemas/character_data.gd").new("human", "human_warrior", "Mount Rider")
	cd.level = level
	gm.notify_player_entered_world(pid, cd)


## Lowest mesh point under `root`, in root-local space (the mount's own frame,
## so the number is the model's base height and nothing else).
func _local_lowest_y(root: Node) -> float:
	var lowest := INF
	for mi in _meshes(root):
		var ab: AABB = (mi as MeshInstance3D).get_aabb()
		var xform: Transform3D = _rel_transform(root, mi)
		for xi in [ab.position.x, ab.end.x]:
			for yi in [ab.position.y, ab.end.y]:
				for zi in [ab.position.z, ab.end.z]:
					lowest = minf(lowest, (xform * Vector3(xi, yi, zi)).y)
	return lowest if lowest != INF else 0.0


## Highest mesh point of the node named `wanted` (the saddle pad), in
## root-local space.
func _local_node_top_y(root: Node, wanted: String) -> float:
	var pad = _find(root, wanted)
	if pad == null or not (pad is MeshInstance3D):
		return -INF
	var mi := pad as MeshInstance3D
	var ab: AABB = mi.get_aabb()
	var xform: Transform3D = _rel_transform(root, mi)
	var highest := -INF
	for xi in [ab.position.x, ab.end.x]:
		for yi in [ab.position.y, ab.end.y]:
			for zi in [ab.position.z, ab.end.z]:
				highest = maxf(highest, (xform * Vector3(xi, yi, zi)).y)
	return highest


## The transform from `ancestor` down to `node`, walked by hand: a visual that
## is not in the tree has no global transform yet.
func _rel_transform(ancestor: Node, node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != ancestor:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


func _meshes(node: Node) -> Array:
	var out := []
	var stack: Array = [node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			out.append(n)
		for c in n.get_children():
			stack.append(c)
	return out


func _find(node: Node, wanted: String) -> Node:
	var stack: Array = [node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if str(n.name).to_lower() == wanted:
			return n
		for c in n.get_children():
			stack.append(c)
	return null
