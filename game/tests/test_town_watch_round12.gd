## test_town_watch_round12.gd -- the round-12 town-watch dress law.
##
## The shared village-watch body (npc_guard_village) carried bare iron plate,
## one olive tabard and a round shield on the back, so every watch looked the
## same. guard.gd now dresses it with its own gear under one WatchGear parent:
## pauldrons with rim trim, a layered tabard and cloak with the watch's
## faction stripe, a belt kit (buckle, pouch, lantern hook + lantern), a kite
## shield (rim, face, point, heraldic stripe, boss) and a seeded polearm
## (spear or halberd) with steel collar and ferrule.
##
##   W1  the part plan is pure and deterministic: unique names, bounded mesh
##       count, every part inside the body envelope, both polearms seeded;
##   W2  the palette: known watch groups keep fixed faction swatches, distinct
##       families get distinct stripes, an unknown group is deterministic;
##   W3  the built node: one WatchGear parent, the gear folded per colour by
##       DressMerge (MeshInstance3D children only, no collider, no light; the
##       fold WEIGHT equals the plan size and the node count is smaller), one
##       shared material per colour, deterministic fold names + vertex totals,
##       readable meta (seed/polearm/family/stripe);
##   W4  a real mounted guard wears its gear under ModelRoot: folded weight
##       and per-colour weights match its plan part-for-part, names unique
##       under every parent, body scale/facing untouched, proportions inside
##       bounds, and ensure_watch_gear() is idempotent;
##   W5  two guards with one identity build identical gear; attach_guard_ai
##       with a different watch group re-dyes and replaces the gear;
##   W6  a guard with no model record keeps its placeholder and still carries
##       its gear under itself.
## Run: godot --headless --path . --script res://tests/test_town_watch_round12.gd
extends SceneTree

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _init() -> void:
	call_deferred("_run")


func _meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_meshes(c, out)


## Vertex total of the dress: PrimitiveMesh leaves and the folded ArrayMesh
## outputs (the fold packs members into one surface; count every surface).
func _vertex_total(meshes: Array) -> int:
	var total: int = 0
	for m in meshes:
		var mi: MeshInstance3D = m
		if mi.mesh == null:
			continue
		if mi.mesh is ArrayMesh:
			var am: ArrayMesh = mi.mesh
			for s in range(am.get_surface_count()):
				var sa: Array = am.surface_get_arrays(s)
				if sa.size() > Mesh.ARRAY_VERTEX and sa[Mesh.ARRAY_VERTEX] != null:
					total += (sa[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			continue
		var pm: PrimitiveMesh = mi.mesh as PrimitiveMesh
		if pm == null:
			continue
		var arr: Array = pm.get_mesh_arrays()
		if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
			total += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return total


## DRESS WEIGHT, not node count: build_watch_gear folds the gear per colour
## (DressMerge) into MergedDressN nodes carrying `merged_from`. Count what the
## fold ate, or a law about the planned parts fails the very change it should
## welcome.
func _weight(meshes: Array) -> int:
	var n: int = 0
	for m in meshes:
		n += int((m as Node).get_meta("merged_from", 0)) if (m as Node).has_meta("merged_from") else 1
	return n


## Node names of a build ignoring auto-named leaves (@MeshInstance3D@N carries
## no authored meaning; MergedDressN outputs are deterministic).
func _names_sig(meshes: Array) -> Array:
	var out: Array = []
	for m in meshes:
		var nm: String = str((m as Node).name)
		if nm.begins_with("@"):
			nm = "<leaf>"
		out.append(nm)
	return out


## Dress weight per material colour of a built gear (weight-aware).
func _colour_weight(meshes: Array) -> Dictionary:
	var out: Dictionary = {}
	for m in meshes:
		var mi: MeshInstance3D = m
		var mat = mi.material_override
		if not (mat is StandardMaterial3D):
			continue
		var key: String = (mat as StandardMaterial3D).albedo_color.to_html(false)
		var w: int = int(mi.get_meta("merged_from", 0)) if mi.has_meta("merged_from") else 1
		out[key] = int(out.get(key, 0)) + w
	return out


## Part count per colour a pure plan asks for.
func _plan_colour_weight(plan: Array) -> Dictionary:
	var out: Dictionary = {}
	for p in plan:
		var key: String = (p["colour"] as Color).to_html(false)
		out[key] = int(out.get(key, 0)) + 1
	return out


func _plan_has(plan: Array, part_name: String) -> bool:
	for p in plan:
		if str(p["name"]) == part_name:
			return true
	return false


func _part_top_y(p: Dictionary) -> float:
	var pos: Vector3 = p["pos"]
	var shape: String = str(p["shape"])
	var s: Vector3 = p["size"]
	if shape == "box":
		return pos.y + maxf(s.y, maxf(s.x, s.z)) * 0.5
	if shape == "cyl":
		return pos.y + s.y * 0.5
	return pos.y + s.y * 0.5


func _part_bottom_y(p: Dictionary) -> float:
	var pos: Vector3 = p["pos"]
	var shape: String = str(p["shape"])
	var s: Vector3 = p["size"]
	if shape == "box":
		return pos.y - maxf(s.y, maxf(s.x, s.z)) * 0.5
	if shape == "cyl":
		return pos.y - s.y * 0.5
	return pos.y - s.y * 0.5


func _run() -> void:
	await process_frame
	var guard_script = load("res://entities/guard.gd")
	var probe_plan_v: Variant = null if guard_script == null else guard_script.watch_gear_plan(1, "watch_haven")
	_check("G0 guard.gd loads with the watch dress law",
		guard_script != null and probe_plan_v is Array and (probe_plan_v as Array).size() >= 24)

	# ---- W1: pure plan ------------------------------------------------
	var seeds: Array[int] = []
	for i in range(1, 41):
		seeds.append(int(guard_script.watch_seed("guard_watch_%d" % i, "Town Guard %d" % i, "watch_haven_plaza")))
	var polearms: Dictionary = {}
	var w1_ok: bool = true
	var w1_names_ok: bool = true
	var w1_count_ok: bool = true
	var w1_env_ok: bool = true
	var w1_det_ok: bool = true
	var w1_unique_seeds: Dictionary = {}
	for sd in seeds:
		w1_unique_seeds[sd] = true
		var plan: Array = guard_script.watch_gear_plan(sd, "watch_haven_plaza")
		var plan2: Array = guard_script.watch_gear_plan(sd, "watch_haven_plaza")
		if plan.size() < 24 or plan.size() > int(guard_script.WATCH_MAX_MESHES):
			w1_count_ok = false
		if plan != plan2:
			w1_det_ok = false
		var seen: Dictionary = {}
		var kind: String = str(guard_script.watch_polearm(sd))
		polearms[kind] = true
		var has_ferrule: bool = false
		for p in plan:
			var nm: String = str(p["name"])
			if seen.has(nm):
				w1_names_ok = false
			seen[nm] = true
			if nm.findn("ferrule") >= 0:
				has_ferrule = true
			var pos: Vector3 = p["pos"]
			if pos.x < -0.70 or pos.x > 0.70 or pos.y < 0.02 or pos.y > 2.30 \
					or pos.z < -0.35 or pos.z > 0.45:
				w1_env_ok = false
			if _part_top_y(p) > 2.34 or _part_bottom_y(p) < 0.0:
				w1_env_ok = false
		if kind == "halberd":
			w1_ok = w1_ok and seen.has("HalberdShaft") and seen.has("HalberdBlade") and not seen.has("SpearShaft")
		else:
			w1_ok = w1_ok and seen.has("SpearShaft") and seen.has("SpearHead") and not seen.has("HalberdShaft")
		if not has_ferrule:
			w1_ok = false
	_check("W1a both polearms are seeded (spear + halberd across 40 seeds)", polearms.size() == 2)
	_check("W1b the polearm parts match the seeded choice and carry a metal ferrule", w1_ok)
	_check("W1c part names are unique in every plan", w1_names_ok)
	_check("W1d the mesh count is bounded (24..%d)" % int(guard_script.WATCH_MAX_MESHES), w1_count_ok)
	_check("W1e every part sits inside the body envelope (x +-0.70, y 0..2.30, z -0.35..0.45)", w1_env_ok)
	_check("W1f the plan is pure: two calls deep-equal", w1_det_ok)
	_check("W1g seeds differ across identities (%d / 40 distinct)" % w1_unique_seeds.size(),
		w1_unique_seeds.size() >= 38)

	# ---- W2: palette --------------------------------------------------
	var pal_haven: Dictionary = guard_script.watch_palette("watch_haven_plaza", seeds[0])
	var pal_gate: Dictionary = guard_script.watch_palette("watch_haven_gate", seeds[0])
	var pal_cap: Dictionary = guard_script.watch_palette("watch_capitol_gate", seeds[0])
	var pal_house: Dictionary = guard_script.watch_palette("house_owner_1", seeds[0])
	var pal_arena: Dictionary = guard_script.watch_palette("arena_marshal", seeds[0])
	_check("W2a known watch groups map to their family",
		str(pal_haven["family"]) == "haven" and str(pal_gate["family"]) == "gate"
		and str(pal_cap["family"]) == "capitol" and str(pal_house["family"]) == "house"
		and str(pal_arena["family"]) == "arena")
	_check("W2b distinct families wear distinct faction stripes",
		pal_haven["stripe"] != pal_gate["stripe"] and pal_gate["stripe"] != pal_cap["stripe"]
		and pal_cap["stripe"] != pal_house["stripe"])
	var pal_haven2: Dictionary = guard_script.watch_palette("watch_haven_plaza", seeds[7])
	_check("W2c same watch group = same colours whatever the seed",
		pal_haven["stripe"] == pal_haven2["stripe"] and pal_haven["trim"] == pal_haven2["trim"])
	var cloth_v: float = (pal_haven["cloth"] as Color).v
	var stripe_v: float = (pal_haven["stripe"] as Color).v
	var dark_v: float = (pal_haven["cloth_dark"] as Color).v
	_check("W2d cloth is a deeper shade of the stripe hue (stripe %.2f > cloth %.2f > dark %.2f)" % [stripe_v, cloth_v, dark_v],
		cloth_v < stripe_v and dark_v < cloth_v
		and absf((pal_haven["cloth"] as Color).h - (pal_haven["stripe"] as Color).h) < 0.02)
	var pal_u1: Dictionary = guard_script.watch_palette("watch_unknown_clan", seeds[3])
	var pal_u2: Dictionary = guard_script.watch_palette("watch_unknown_clan", seeds[3])
	_check("W2e an unknown watch group is deterministic for its seed+group",
		pal_u1["stripe"] == pal_u2["stripe"] and str(pal_u1["family"]) == "")

	# ---- W3: built node -----------------------------------------------
	var seed_a: int = seeds[0]
	var gear_a = guard_script.build_watch_gear(seed_a, "watch_haven_plaza")
	var gear_b = guard_script.build_watch_gear(seed_a, "watch_haven_plaza")
	var ma: Array = []
	var mb: Array = []
	_meshes(gear_a, ma)
	_meshes(gear_b, mb)
	var plan_a: Array = guard_script.watch_gear_plan(seed_a, "watch_haven_plaza")
	var w_a: int = _weight(ma)
	_check("W3a one WatchGear parent holds the folded dress: weight %d == plan %d across %d mesh nodes" % [w_a, plan_a.size(), ma.size()],
		str(gear_a.name) == str(guard_script.WATCH_GEAR_NAME) and w_a == plan_a.size()
		and ma.size() == gear_a.get_child_count() and ma.size() < plan_a.size())
	var non_mesh: int = 0
	var bad_mats: int = 0
	var unshared: Dictionary = {}
	for c in gear_a.get_children():
		if not (c is MeshInstance3D) or c is CollisionShape3D or c is Light3D:
			non_mesh += 1
			continue
		var mi: MeshInstance3D = c
		var mat: StandardMaterial3D = mi.material_override as StandardMaterial3D
		if mat == null:
			bad_mats += 1
			continue
		unshared[mat.get_instance_id()] = true
	_check("W3b gear children are meshes only: no collider, no light", non_mesh == 0)
	_check("W3c every part wears a StandardMaterial3D override (%d bad)" % bad_mats, bad_mats == 0)
	_check("W3d materials are shared per colour (%d resources for %d plan parts, %d folded nodes)" % [unshared.size(), plan_a.size(), ma.size()],
		unshared.size() >= 8 and unshared.size() <= 12 and unshared.size() < plan_a.size())
	_check("W3e deterministic rebuild: identical fold names and vertex totals (%d verts)" % _vertex_total(ma),
		_names_sig(ma) == _names_sig(mb) and _vertex_total(ma) == _vertex_total(mb) and _vertex_total(ma) > 0)
	_check("W3f gear meta: seed, polearm choice and faction stripe",
		int(gear_a.get_meta("watch_seed")) == seed_a
		and str(gear_a.get_meta("watch_polearm")) == str(guard_script.watch_polearm(seed_a))
		and gear_a.get_meta("watch_stripe") == pal_haven["stripe"])
	_check("W3g body height constant unchanged (1.72 m)",
		is_equal_approx(float(guard_script.WATCH_BODY_HEIGHT_M), 1.72))
	gear_a.free()
	gear_b.free()

	# ---- W4: real mounted guard ---------------------------------------
	var record = load("res://data/guards/guard_town.tres")
	var guard = guard_script.new()
	guard.display_name = "Town Guard"
	guard.entity_id = "guard_watch_town"
	guard.guard_data = record
	root.add_child(guard)
	await process_frame
	var model_root: Node3D = guard.get_node_or_null("ModelRoot") as Node3D
	var gear: Node3D = guard.watch_gear()
	_check("W4a the mounted guard wears its gear under ModelRoot",
		model_root != null and gear != null and gear.get_parent() == model_root
		and model_root.get_node_or_null(str(guard_script.WATCH_GEAR_NAME)) == gear)
	var gm: Array = []
	if gear != null:
		_meshes(gear, gm)
	var gm_w: int = _weight(gm)
	_check("W4b the mounted gear carries its plan weight (%d across %d folded nodes, folded per colour)" % [gm_w, gm.size()],
		gm_w >= 24 and gm_w <= int(guard_script.WATCH_MAX_MESHES) and gm.size() < gm_w)
	# names unique under every parent (WatchGear + ModelRoot + the guard)
	var sibling_ok: bool = true
	for parent in [gear, model_root, guard]:
		if parent == null:
			continue
		var seen: Dictionary = {}
		for c in parent.get_children():
			var nm: String = str(c.name)
			if seen.has(nm):
				sibling_ok = false
			seen[nm] = true
	_check("W4c sibling names are unique under WatchGear, ModelRoot and the guard", sibling_ok)
	# required gear families all present: the folded gear's colour WEIGHT map
	# must equal the plan's part-for-part (pauldrons+trim, tabard+cloak+stripe,
	# belt kit, kite shield, polearm+ferrule all carry their colour's weight).
	var guard_group: String = str(record.watch_group)
	var guard_plan: Array = guard_script.watch_gear_plan(
		guard_script.watch_seed("guard_watch_town", "Town Guard", guard_group), guard_group)
	var built_cols: Dictionary = _colour_weight(gm)
	var plan_cols: Dictionary = _plan_colour_weight(guard_plan)
	var polearm_ok: bool = _plan_has(guard_plan, "SpearShaft") or _plan_has(guard_plan, "HalberdShaft")
	var ferrule_ok: bool = _plan_has(guard_plan, "SpearFerrule") or _plan_has(guard_plan, "HalberdFerrule")
	_check("W4d pauldrons+trim, tabard+cloak+stripe, belt kit, kite shield, polearm+ferrule all present by colour weight (plan %d parts, built weight %d)" % [guard_plan.size(), _weight(gm)],
		built_cols == plan_cols and _weight(gm) == guard_plan.size() and polearm_ok and ferrule_ok)
	_check("W4e body scale/facing untouched: ModelRoot scale 1 and yaw PI, guard scale 1",
		model_root != null and model_root.scale.is_equal_approx(Vector3.ONE)
		and absf(absf(model_root.rotation.y) - PI) < 0.001
		and guard.scale.is_equal_approx(Vector3.ONE))
	# proportions: gear spans from boots to above the helm, never below the soles
	var lo: float = 1e9
	var hi: float = -1e9
	var wide: float = 0.0
	for m in gm:
		var mi: MeshInstance3D = m
		var aabb: AABB = mi.get_aabb()
		var top: float = mi.position.y + aabb.position.y + aabb.size.y
		var bot: float = mi.position.y + aabb.position.y
		lo = minf(lo, bot)
		hi = maxf(hi, top)
		wide = maxf(wide, absf(mi.position.x) + maxf(aabb.size.x, aabb.size.z) * 0.5)
	_check("W4f gear stands from the soles (low %.3f >= 0) to above the helm (top %.3f in 1.8..2.4), width %.2f m" % [lo, hi, wide],
		lo >= 0.0 and hi > float(guard_script.WATCH_BODY_HEIGHT_M) and hi <= 2.45 and wide <= 0.72)
	var first_gear: Node3D = gear
	var again: Node3D = guard.ensure_watch_gear()
	var gm2: Array = []
	if gear != null:
		_meshes(gear, gm2)
	_check("W4g ensure_watch_gear() is idempotent (same node, same folded node count)",
		again == first_gear and gm2.size() == gm.size() and _weight(gm2) == _weight(gm)
		and model_root != null and model_root.get_node_or_null(str(guard_script.WATCH_GEAR_NAME)) == first_gear)

	# ---- W5: determinism across guards + re-dye on watch change -------
	var guard_b = guard_script.new()
	guard_b.display_name = "Town Guard"
	guard_b.entity_id = "guard_watch_town"
	guard_b.guard_data = record
	root.add_child(guard_b)
	await process_frame
	var gear_b2: Node3D = guard_b.watch_gear()
	var mb2: Array = []
	if gear_b2 != null:
		_meshes(gear_b2, mb2)
	_check("W5a two guards with one identity build identical gear (fold names, vertices, weight, polearm, stripe)",
		gear_b2 != null and _names_sig(gm) == _names_sig(mb2) and _vertex_total(gm) == _vertex_total(mb2)
		and _weight(gm) == _weight(mb2)
		and gear_b2.get_meta("watch_polearm") == first_gear.get_meta("watch_polearm")
		and gear_b2.get_meta("watch_stripe") == first_gear.get_meta("watch_stripe"))
	var gate_record = load("res://data/guards/guard_gate.tres")
	var expected_gate: Dictionary = guard_script.watch_palette(str(gate_record.watch_group), guard_script.watch_seed("guard_watch_town", "Town Guard", str(gate_record.watch_group)))
	guard.attach_guard_ai(gate_record)
	await process_frame
	var redyed: Node3D = guard.watch_gear()
	var gate_ok: bool = redyed != null and redyed != first_gear
	if gate_ok:
		gate_ok = str(redyed.get_meta("watch_family")) == "gate" and redyed.get_meta("watch_stripe") == expected_gate["stripe"]
	if gate_ok:
		gate_ok = model_root != null and model_root.get_node_or_null(str(guard_script.WATCH_GEAR_NAME)) == redyed
	_check("W5b attaching a gate watch record re-dyes the gear to the gate swatch", gate_ok)
	guard.free()
	guard_b.free()

	# ---- W6: placeholder guard (no model record) ----------------------
	var bare = guard_script.new()
	bare.display_name = "Bare Watch"
	bare.entity_id = "guard_bare_probe"
	root.add_child(bare)
	await process_frame
	var bare_gear: Node3D = bare.get_node_or_null(str(guard_script.WATCH_GEAR_NAME)) as Node3D
	var bm: Array = []
	if bare_gear != null:
		_meshes(bare_gear, bm)
	var bare_gear2: Node3D = bare.watch_gear()
	_check("W6 a guard without a model record keeps its gear under itself (%d weight across %d folded nodes)" % [_weight(bm), bm.size()],
		bare.get_node_or_null("ModelRoot") == null and bare_gear != null
		and bare_gear.get_parent() == bare and _weight(bm) >= 24
		and _weight(bm) <= int(guard_script.WATCH_MAX_MESHES) and bm.size() < _weight(bm)
		and bare_gear2 == bare_gear)
	bare.free()

	print("test_town_watch_round12: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
