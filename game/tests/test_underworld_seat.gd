## test_underworld_seat -- the Deep Root globe stands its bodies on the radial.
##
## The underworld is the third globe (globe_underworld.tscn, radius 2000 m from
## world_underworld.tres) and it carries REAL content: a camp, a cistern, the
## Deep Wilds, two gates and the Deep Warden. Round 121 proved the frame law on
## the zero-centre moon and folded the last two second copies of the frame into
## SeatLaw. This gate asks the same question of the Deep Root, and it does not
## trust the camp to answer it.
##
## THE STAGING LESSON: CAMP_HEAD_POS is (0, 2000, 0) -- the underworld's NORTH
## POLE. The radial there IS world +Y, so a body stood on world +Y measures
## 0 deg and a broken stand law looks perfect. The gate therefore seats its own
## wildlife OFF the pole (an equatorial seat and a 45 deg seat) and keeps ONE
## body at the camp as a control: both seats must measure 0 deg, and the gate
## says out loud which seat could never tell the two laws apart.
##
## Legs:
##   U1  the globe boots at its authored radius with its centre at the origin
##   U2  the frame is owned by the WORLD node, not by a body's own copy
##   U3  every staged wildlife body stands on its own radial (worst named)
##   U3b the same law at the camp seat (the pole) measures 0 deg too -- the
##       seat where world +Y and the radial are the same answer
##   U4  the off-pole seats are far off world +Y, so world-up is measurably
##       wrong there (the measure can say NO)
##   U5  every wildlife face is on the horizon (stood up, not nose-down)
##   U6  negative control: a world-up body at the off-pole seat is sideways
##   U7  the Deep Wilds' own drawn stone grows along its own radial
##   U7b the wilds sit in a small patch at the pole, so U7 records the place:
##       the leg states how little it could have caught
##   U8  the resident Deep Warden reads the ONE law (no second copy)
##   U9  every mounted wildlife model stands on the same radial
##
## Run: godot --headless --path game --script res://tests/test_underworld_seat.gd
extends SceneTree

const UNDER_SCENE := "res://scenes/worlds/globe_underworld.tscn"
const SEAT_LAW_SCRIPT := "res://core/world/seat_law.gd"
const NPC_SCRIPT_TAIL := "core/entities/npc_entity.gd"
const ENEMY_SCRIPT := "res://entities/enemy.gd"
const WILDLIFE := [
	"res://data/enemies/enemy_wolf.tres",
	"res://data/enemies/enemy_thistle_boar.tres",
	"res://data/enemies/enemy_field_hopper.tres",
]
## A standing body's up matches its own radial. Lying down measures ~90.
const BODY_TOL_DEG := 3.0
const LEVEL_TOL_DEG := 2.0
const FACE_TOL_DOT := 0.05
## A drawn stone grows along the radial at its own seat. The wilds are placed
## in world_root LOCAL coords, so this is the leg that would catch a prop left
## on world +Y far from the pole. 15 deg is the same bound the open-world gate
## uses.
const PROP_TOL_DEG := 15.0
## The underworld's authored radius, read from its own world record.
const UNDER_M := 2000.0
## The Deep Root draws its geometry on the BASE shell (no draw lift).
const TILE_LIFT := 0.0
const SETTLE_FRAMES := 90
const MOUNT_WAIT_FRAMES := 120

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
	await _leg_underworld()
	print("UNDERWORLD SEAT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _leg_underworld() -> void:
	var law: GDScript = load(SEAT_LAW_SCRIPT)
	var packed: PackedScene = load(UNDER_SCENE)
	_check("U1a the Deep Root scene loads", packed != null and law != null)
	if packed == null or law == null:
		return
	var globe: Node3D = packed.instantiate()
	root.add_child(globe)
	for _i in range(SETTLE_FRAMES):
		await physics_frame

	var radius: float = float(globe.get("planet_radius"))
	var center: Vector3 = globe.get("planet_center")
	_check("U1 the Deep Root boots at its authored radius, centred on the origin",
		is_equal_approx(radius, UNDER_M) and center.length() < 0.001,
		"radius %.0f m, centre %s" % [radius, str(center)])

	var world_root: Node3D = globe.get("world_root") as Node3D
	var provider = globe.get("_provider")
	_check("U1b the globe has a world root and a ground law",
		world_root != null and provider != null
			and world_root.is_in_group("world_root_underworld"))
	if world_root == null or provider == null:
		globe.queue_free()
		return

	# -- stage wildlife on the Deep Root's own surface ---------------------
	# Three bodies off the pole (an equatorial seat at two longitudes, and a
	# 45 deg seat) plus one at the camp (the pole) as the staging control.
	# A body is parented under the world root BEFORE its position is set,
	# because the stand law runs on the first physics frame in the tree.
	var seats: Array = [
		Vector3(1, 0, 0).normalized(),
		Vector3(1, 0, 1).normalized(),
		Vector3(1, 1, 0).normalized(),
		Vector3(0, 1, 0),
	]
	var EnemyScript = load(ENEMY_SCRIPT)
	var bodies: Array = []
	for i in range(seats.size()):
		var data = load(str(WILDLIFE[i % WILDLIFE.size()]))
		if data == null:
			continue
		var body: Node3D = EnemyScript.new()
		body.enemy_data = data
		# A name of its own: the fail line must say WHICH body is off, and an
		# unnamed Node3D reports an engine handle nobody can trace.
		body.name = "UnderWildlife%d" % i
		world_root.add_child(body)
		var dir: Vector3 = seats[i]
		var h: float = float(provider.walk_height(dir))
		body.global_position = world_root.global_position + dir * (radius + TILE_LIFT + h + 1.0)
		bodies.append(body)
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	_check("U1c the Deep Root seats wildlife bodies to judge", bodies.size() == seats.size(),
		"%d of %d wildlife bodies on the underworld" % [bodies.size(), seats.size()])
	if bodies.is_empty():
		globe.queue_free()
		return

	# -- the frame is owned by the WORLD, not by a body's copy -------------
	var probe: Node3D = bodies[0]
	var up: Vector3 = law.planet_up(probe)
	var radial: Vector3 = (probe.global_position - center).normalized()
	var owner: Node = law.planet_owner(probe)
	_check("U2 the world node owns the planet frame (not a body's own copy)",
		owner != null and owner == globe and bool(law.has_planet_frame(probe))
			and up.dot(radial) > 0.999 and up.angle_to(Vector3.UP) > 0.2,
		"frame owned by %s, up %s vs radial %s (%.1f deg off world +Y)" % [
			str(owner.name) if owner != null else "<none>", str(up), str(radial),
			rad_to_deg(up.angle_to(Vector3.UP))])

	# -- every staged body stands on its own radial ------------------------
	var offenders: Array = []
	var worst_name: String = "?"
	var worst_deg: float = -1.0
	var worst_face: float = -1.0
	for b in bodies:
		var body: Node3D = b as Node3D
		var seat: Vector3 = (body.global_position - center).normalized()
		var body_up: Vector3 = body.global_transform.basis.y.normalized()
		var deg: float = rad_to_deg(body_up.angle_to(seat))
		var face_dot: float = absf((-body.global_transform.basis.z).normalized().dot(seat))
		if deg > worst_deg:
			worst_deg = deg
			worst_name = str(body.name)
			worst_face = face_dot
		if deg > BODY_TOL_DEG:
			offenders.append("%s %.1f deg" % [str(body.name), deg])
	_check("U3 every underworld wildlife body stands on its own radial", offenders.is_empty(),
		"%d bodies, worst %s %.2f deg%s" % [bodies.size(), worst_name, worst_deg,
			("; OFF: " + str(offenders)) if not offenders.is_empty() else ""])

	# -- the pole seat cannot tell the two laws apart ----------------------
	var camp_body: Node3D = bodies[bodies.size() - 1] as Node3D
	var camp_radial: Vector3 = (camp_body.global_position - center).normalized()
	var camp_deg: float = rad_to_deg(camp_body.global_transform.basis.y.normalized().angle_to(camp_radial))
	var camp_world_deg: float = rad_to_deg(camp_radial.angle_to(Vector3.UP))
	_check("U3b the camp seat also measures 0 deg -- but it is the pole, where world +Y IS the radial",
		camp_deg < BODY_TOL_DEG,
		"%s %.2f deg off its radial, and its radial is %.2f deg off world +Y (this seat proves nothing on its own)" % [
			str(camp_body.name), camp_deg, camp_world_deg])

	# -- the off-pole seats are where world-up is WRONG --------------------
	var worst_world_deg: float = -1.0
	for b in bodies:
		var body: Node3D = b as Node3D
		var seat: Vector3 = (body.global_position - center).normalized()
		worst_world_deg = maxf(worst_world_deg, rad_to_deg(seat.angle_to(Vector3.UP)))
	_check("U4 an off-pole seat stands far off world +Y, so world-up would tilt a body",
		worst_world_deg > 40.0,
		"worst seat is %.1f deg off world +Y (the retired law would lie it over by that much)" % worst_world_deg)

	_check("U5 every wildlife face is on the horizon (not nose-down)",
		worst_face < FACE_TOL_DOT,
		"worst |face . radial| = %.3f (%s)" % [worst_face, worst_name])

	# -- the measure can say NO --------------------------------------------
	var flat := Node3D.new()
	flat.name = "UnderNegativeControl"
	root.add_child(flat)
	flat.global_position = probe.global_position
	var control: float = float(law.tilt_deg(flat, radial))
	_check("U6 negative control: a world-up body at this seat measures as sideways",
		control > 60.0, "%.1f deg off this seat's radial" % control)
	flat.free()

	# -- the world's OWN drawn stone grows along its radial ----------------
	# The wilds are authored in world_root LOCAL coords around the pole, so
	# each prop's +Y is world +Y. A crag or a trunk that is on the radial
	# confirms the builder's tangent frame; U7b says how little this seat
	# could have caught. A stalagmite rides PI on X on purpose (its mesh point
	# becomes the BASE), so its growth axis is its own -Y -- that flip is a
	# documented part of the builder, and the leg measures it as -Y.
	var wilds: Node = _find_named(world_root, "DeepWilds")
	_check("U7a the Deep Wilds are built (they are the world's own props)", wilds != null)
	var stone: Array = []
	var spikes: Array = []
	if wilds != null:
		_collect_stone(wilds, stone, spikes)
	var prop_report: Dictionary = _measure_props(stone, center, 1.0)
	_check("U7 every drawn crag and trunk grows along its own radial",
		int(prop_report["count"]) >= 3 and (prop_report["offenders"] as Array).is_empty(),
		"%d stones, worst %s %.2f deg%s" % [
			int(prop_report["count"]), str(prop_report["worst_name"]), float(prop_report["worst_deg"]),
			("; OFF: " + str(prop_report["offenders"])) if not (prop_report["offenders"] as Array).is_empty() else ""])
	var spike_report: Dictionary = _measure_props(spikes, center, -1.0)
	_check("U7c every stalagmite grows along its own -Y (the authored point-to-base flip)",
		int(spike_report["count"]) >= 3 and (spike_report["offenders"] as Array).is_empty(),
		"%d spikes, worst %s %.2f deg%s" % [
			int(spike_report["count"]), str(spike_report["worst_name"]), float(spike_report["worst_deg"]),
			("; OFF: " + str(spike_report["offenders"])) if not (spike_report["offenders"] as Array).is_empty() else ""])
	_check("U7b the wilds sit in a small patch at the pole, so U7 records the place",
		float(prop_report["worst_seat_world_deg"]) < 5.0,
		"furthest stone seat is %.2f deg off world +Y -- a world-up prop would measure that, not 90" % [
			float(prop_report["worst_seat_world_deg"])])

	# -- the resident body reads the ONE law, not a second copy ------------
	var npcs: Array = []
	_collect_script(root, NPC_SCRIPT_TAIL, npcs)
	_check("U8a the Deep Warden stands at his camp", not npcs.is_empty(),
		"%d NPC bodies in the world" % npcs.size())
	if not npcs.is_empty():
		var npc: Node3D = npcs[0] as Node3D
		var npc_law: Vector3 = law.planet_up(npc)
		var npc_seat: Vector3 = (npc.global_position - center).normalized()
		var npc_tilt: float = rad_to_deg(npc.global_transform.basis.y.normalized().angle_to(npc_seat))
		var npc_copy: Vector3 = npc.call("surface_up") if npc.has_method("surface_up") else npc_law
		_check("U8 the resident NPC's up is the ONE law (no second copy of the frame)",
			npc_copy.dot(npc_law) > 0.9999 and npc_tilt < BODY_TOL_DEG,
			"%s copy %s vs law %s, body %.2f deg off its radial (seat %.1f deg off world +Y)" % [
				str(npc.name), str(npc_copy), str(npc_law), npc_tilt,
				rad_to_deg(npc_seat.angle_to(Vector3.UP))])

	# -- the wildlife MODELS stand on the same radial ----------------------
	var mounted: int = 0
	var model_offenders: Array = []
	var worst_model_deg: float = -1.0
	var worst_model_name: String = "?"
	for _i in range(MOUNT_WAIT_FRAMES):
		mounted = 0
		for b in bodies:
			if (b as Node3D).get_node_or_null("ModelRoot") != null:
				mounted += 1
		if mounted > 0:
			break
		await process_frame
	for b in bodies:
		var body: Node3D = b as Node3D
		var model: Node3D = body.get_node_or_null("ModelRoot") as Node3D
		if model == null:
			continue
		var seat: Vector3 = (body.global_position - center).normalized()
		var deg: float = rad_to_deg(model.global_transform.basis.y.normalized().angle_to(seat))
		if deg > worst_model_deg:
			worst_model_deg = deg
			worst_model_name = str(body.name)
		if deg > LEVEL_TOL_DEG:
			model_offenders.append("%s %.1f deg" % [str(body.name), deg])
	_check("U9 every mounted wildlife model stands on the same radial",
		mounted > 0 and model_offenders.is_empty(),
		"%d of %d models mounted, worst %s %.2f deg%s" % [
			mounted, bodies.size(), worst_model_name, worst_model_deg,
			("; OFF: " + str(model_offenders)) if not model_offenders.is_empty() else ""])

	# -- U10 the VISITOR rides the drawn terrain off the camp flat -----------
	# The camp apron is flat (relief fades to zero at the pole), so a visitor
	# without the underworld ground law looks seated at camp and sinks into
	# the heightfield everywhere else. receive_visitor now installs the same
	# ground law as the moon (VisitorGroundLaw: ground_offset = TILE_LIFT plus
	# a snap provider over the underworld heightfield) and release_visitor
	# restores the body's previous law.
	var VisitorScript = load("res://entities/globe_player.gd")
	if VisitorScript != null:
		var vdir: Vector3 = Vector3.ZERO
		var vh: float = 0.0
		for ai in range(8):
			var az: float = TAU * float(ai) / 8.0
			for k in range(1, 15):
				var ang: float = 0.02 * float(k)
				var cand: Vector3 = Vector3(sin(ang) * cos(az), cos(ang), sin(ang) * sin(az)).normalized()
				var ch: float = float(provider.walk_height(cand))
				if absf(ch) > 0.3:
					vdir = cand
					vh = ch
					break
			if vdir != Vector3.ZERO:
				break
		_check("U10a an off-camp seat exists where the drawn terrain is non-flat",
			vdir != Vector3.ZERO, "seat %.1f deg off the pole, height %+.3f m" % [
				rad_to_deg(vdir.angle_to(Vector3.UP)) if vdir != Vector3.ZERO else 0.0, vh])
		if vdir == Vector3.ZERO:
			vdir = Vector3(sin(0.12), cos(0.12), 0.0).normalized()
			vh = float(provider.walk_height(vdir))
		var visitor: CharacterBody3D = VisitorScript.new()
		visitor.name = "UnderSeatVisitor"
		visitor.entity_id = "under_seat_visitor"
		var vcol := CollisionShape3D.new()
		vcol.name = "CollisionShape3D"
		var vshape := SphereShape3D.new()
		vshape.radius = 1.0
		vcol.shape = vshape
		visitor.add_child(vcol)
		world_root.add_child(visitor)
		globe.receive_visitor(visitor)
		var skin: float = float(visitor.get("SKIN"))
		var camp_r: float = radius + TILE_LIFT + float(provider.walk_height(Vector3(0, 1, 0))) + skin
		var spawn_r: float = (visitor.global_position - center).length()
		_check("U10b the visitor spawns SKIN above the drawn camp surface",
			absf(spawn_r - camp_r) < 0.05, "spawn %.4f vs drawn+skin %.4f (%+.4f m)" % [
				spawn_r, camp_r, spawn_r - camp_r])
		visitor.global_position = center + vdir * (radius + TILE_LIFT + vh + skin)
		if "velocity" in visitor:
			visitor.set("velocity", Vector3.ZERO)
		for _i in range(SETTLE_FRAMES):
			await physics_frame
		var sd: Vector3 = (visitor.global_position - center).normalized()
		var sdh: float = float(provider.walk_height(sd))
		var drawn: float = radius + TILE_LIFT + sdh
		var settled: float = (visitor.global_position - center).length()
		var raw_prov = visitor.get("snap_height_provider")
		var prov: Callable = raw_prov if raw_prov is Callable else Callable()
		_check("U10c the visitor carries the underworld ground law while visiting",
			absf(float(visitor.get("ground_offset")) - TILE_LIFT) < 0.001 and prov.is_valid(),
			"ground_offset=%.2f snap_provider_valid=%s" % [float(visitor.get("ground_offset")), str(prov.is_valid())])
		_check("U10d off the camp flat the visitor settles on the drawn terrain, not the shell",
			absf(settled - (drawn + skin)) < 0.03,
			"settled %+.4f m above drawn ground (terrain %+.3f m); the bare shell would leave it %+.3f m off" % [
				settled - drawn - skin, sdh, -(TILE_LIFT + sdh)])
		world_root.remove_child(visitor)
		root.add_child(visitor)
		var raw_after = visitor.get("snap_height_provider")
		var after_prov: Callable = raw_after if raw_after is Callable else Callable()
		_check("U10e leaving the Deep Root restores the body's own ground law",
			absf(float(visitor.get("ground_offset"))) < 0.001 and not after_prov.is_valid(),
			"ground_offset=%.2f snap_provider_valid=%s" % [float(visitor.get("ground_offset")), str(after_prov.is_valid())])
		visitor.queue_free()

	# -- U11 molten shader, basalt banks, lake glow and real rock meshes (T073) --
	# T077-SYN-R7BHC (top-10 win 10): the wilds' crags and stalagmites were flat
	# PrismMesh cones and the Underglow Lake was a flat orange StandardMaterial
	# disc ringed by bare boxes. Now the melt is a flowing molten shader with a
	# rim glow, the banks are dark basalt (shader + a LakeBanks rock batch + the
	# LakeGlow light) and the wilds' stone are real lumpy ArrayMesh rocks.
	var lava_m: ShaderMaterial = globe.get("_lava_mat") as ShaderMaterial
	var lava_code: String = lava_m.shader.code if lava_m != null and lava_m.shader != null else ""
	var lake: Node = _find_named(world_root, "UnderglowLake")
	var melt: Node = _find_named(world_root, "LakeMelt") if lake != null else null
	var banks: Node = _find_named(world_root, "LakeBanks") if lake != null else null
	var glow: Node = _find_named(world_root, "LakeGlow") if lake != null else null
	var melt_ok: bool = melt is MeshInstance3D and (melt as MeshInstance3D).material_override == lava_m
	_check("U11a the Underglow Lake's melt is a flowing molten ShaderMaterial with rim glow",
		lava_m != null and lava_code.contains("shader_type spatial") and lava_code.contains("u_rim_width")
			and lava_code.contains("TIME") and lava_code.contains("u_tide") and melt_ok,
		"shader=%s override=%s" % [str(lava_m != null), str(melt_ok)])
	var bank_m: ShaderMaterial = globe.get("_bank_mat") as ShaderMaterial
	var bank_code: String = bank_m.shader.code if bank_m != null and bank_m.shader != null else ""
	var bank_n: int = (banks as MultiMeshInstance3D).multimesh.instance_count \
		if banks is MultiMeshInstance3D and (banks as MultiMeshInstance3D).multimesh != null else 0
	_check("U11b dark basalt banks: shared basalt shader, a LakeBanks rock batch and the lake glow light",
		bank_m != null and bank_code.contains("u_ash_color") and bank_code.contains("u_lake_pos")
			and bank_n >= 24 and glow is OmniLight3D and (glow as OmniLight3D).light_color.r > 0.9,
		"banks=%d instances, glow=%s" % [bank_n, str(glow is OmniLight3D)])
	var crag_node: MeshInstance3D = null
	for sn in stone:
		if sn is MeshInstance3D and str((sn as Node).name).begins_with("DeepCrag_"):
			crag_node = sn as MeshInstance3D
			break
	var spike_node: MeshInstance3D = null
	for sp in spikes:
		if sp is MeshInstance3D:
			spike_node = sp as MeshInstance3D
			break
	var crag_mesh_ok: bool = crag_node != null and crag_node.mesh is ArrayMesh and crag_node.material_override is ShaderMaterial
	var spike_mesh_ok: bool = spike_node != null and spike_node.mesh is ArrayMesh and spike_node.material_override is ShaderMaterial
	_check("U11c the wilds' crags and stalagmites are real rock meshes (ArrayMesh) with the basalt shader, not flat prisms",
		crag_mesh_ok and spike_mesh_ok,
		"crag ArrayMesh=%s, stalagmite ArrayMesh=%s" % [str(crag_mesh_ok), str(spike_mesh_ok)])

	globe.queue_free()
	await process_frame


## The wilds' stone, split by which way the builder points its +Y.
func _collect_stone(n: Node, stone: Array, spikes: Array) -> void:
	if n is MeshInstance3D:
		var name_s: String = str(n.name)
		if name_s.begins_with("DeepCrag_") or name_s.begins_with("DeadTrunk_"):
			stone.append(n)
		elif name_s.begins_with("Stalagmite_"):
			spikes.append(n)
	for c in n.get_children():
		_collect_stone(c, stone, spikes)


## Measure a prop set's growth axis (its own +Y, or -Y when `sign_y` is -1)
## against the radial at its own seat. Names the worst and lists every offender.
func _measure_props(items: Array, center: Vector3, sign_y: float) -> Dictionary:
	var offenders: Array = []
	var worst_name: String = "?"
	var worst_deg: float = -1.0
	var worst_seat_world_deg: float = -1.0
	for n in items:
		var node: Node3D = n as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var rel: Vector3 = node.global_position - center
		var seat: Vector3 = rel.normalized() if rel.length() > 0.001 else Vector3.UP
		var axis: Vector3 = (node.global_transform.basis.y * sign_y).normalized()
		var deg: float = rad_to_deg(axis.angle_to(seat))
		worst_seat_world_deg = maxf(worst_seat_world_deg, rad_to_deg(seat.angle_to(Vector3.UP)))
		if deg > worst_deg:
			worst_deg = deg
			worst_name = str(node.name)
		if deg > PROP_TOL_DEG:
			offenders.append("%s %.1f deg" % [str(node.name), deg])
	return {
		"count": items.size(),
		"worst_name": worst_name,
		"worst_deg": worst_deg,
		"worst_seat_world_deg": maxf(worst_seat_world_deg, 0.0),
		"offenders": offenders,
	}


## Bodies are found by the script that owns them, never by node name: a name is
## authored per scene, the script is the law.
func _collect_script(n: Node, script_tail: String, out: Array) -> void:
	var script = n.get_script()
	if script != null and str(script.resource_path).ends_with(script_tail):
		out.append(n)
	for c in n.get_children():
		_collect_script(c, script_tail, out)


func _find_named(n: Node, name_wanted: String) -> Node:
	if str(n.name) == name_wanted:
		return n
	for c in n.get_children():
		var hit: Node = _find_named(c, name_wanted)
		if hit != null:
			return hit
	return null
