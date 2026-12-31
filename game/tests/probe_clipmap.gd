## Probe: the CLIPMAP renderer (labs/prd-clipmap.md acceptance gates).
## Boots the globe with terrain_render=clipmap and asserts:
##   G1 drawn-vs-law delta at the player AND at every boot structure < 1 m
##      (the clipmap's whole point: the drawn ground meets the analytic law
##      underfoot, so structures seated on the law sit flush);
##   G2 triangle count is CONSTANT across a 3 km walk (geometric rings);
##   G3 ring stitching holds (adjacent annuli share boundary directions);
##   G4 the walk law is untouched (walk_surface_h still reads the law);
##   G5a the clipmap tick stays under 40 ms (flora detached);
##   G5b a flora chunk install stays under 120 ms;
##   G5c the full-tick budget, PINED to #516 (kept pinned by the owner);
##   G5d a tick installs at most ONE chunk (the #516 fix's own count).
##   G9 the authored cove detail patch draws the shelf (drawn-vs-law < 1 m).
##   G10 the near-field detail patch (auto anchor at the snap centre) draws
##       the EXACT law (< 0.1 m) while the quantized base sample differs
##       (non-vacuous: 10 m sector quantization is really gone); its sea
##       sheet carries the depth channel (alpha 0 shallow .. 1 deep).
##   G11 after a re-centre the near patch tracks the new snap centre.
##   G12 SectorCache bypass nests, keeps a fine per-thread sampler memo (not
##       the coarse LRU), keys by cache instance and seed, and restores after pop.
##   G13 the near patch scales by QualityTier: MEDIUM is the shipped 3 m /
##       60 m / 12 m law, HIGH is finer and wider, LOW is cheaper, and the
##       near anchor built for each installed tier matches its table.
## Headless: godot --headless --path game --script res://tests/probe_clipmap.gd
extends SceneTree

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const Faces = preload("res://core/frame/math/icosahedral_faces.gd")
const SectorCache = preload("res://core/frame/kv/sector_cache.gd")
const QualityTierRef = preload("res://core/world/quality_tier.gd")

## G5's law (issue #516). The tick has TWO costs and one bound over both hid
## which one moved. G5a grades the clipmap's own budget; G5b grades the flora's
## atomic chunk install against a ceiling; G5c -- the full-tick budget -- is
## stays PINED to #516 (the owner's call: the pin keeps printing the reading);
## G5d grades the fix itself, and it is a COUNT: a tick installs at most ONE
## chunk. #516's defect was that `_advance_build` checked its 4 ms slice BEFORE
## an atomic install, so 1-3 installs landed in one tick. The build now STOPS
## after an install (`_advance_build` returns), so the count is the law.
const G5_BUDGET_MS: int = 40
const G5_INSTALL_CEIL_MS: int = 120

var _okay := true
var _pinned: int = 0
var _globe: Node = null

func _tier_snapshot() -> Dictionary:
	return {"id": QualityTierRef._id, "mult": QualityTierRef._mult.duplicate(), "reason": QualityTierRef._reason}

func _tier_restore(s: Dictionary) -> void:
	var m: Variant = s.get("mult", {})
	QualityTierRef.install(str(s.get("id", QualityTierRef.HIGH)), m if m is Dictionary else {}, str(s.get("reason", "restored")))

func _check(label: String, cond: bool) -> void:
	if cond:
		print("PASS: " + label)
	else:
		_okay = false
		print("FAIL: " + label)

## A leg whose reading is TRUE but known-red, pinned to a tracked issue: it
## prints the reading and the reason and does NOT fail the probe, because a red
## nobody acts on is noise while a silent pass is a lie. Un-pin by fixing the
## issue and turning the leg back into _check.
func _check_pined(label: String, cond: bool, issue: String, reason: String) -> void:
	if cond:
		print("PASS (pinned): " + label)
		return
	_pinned += 1
	print("PINED %s: %s -- %s" % [issue, label, reason])


func _quit() -> void:
	var pin: String = "" if _pinned == 0 else " (%d pinned)" % _pinned
	print("probe_clipmap: %s%s" % ["ALL PASS" if _okay else "FAILS", pin])
	quit(0 if _okay else 1)

## The drawn radial height under `dir`, read from the clipmap mesh: find the
## nearest vertex across the live ring meshes and report its radial lift.
## (The clipmap's vertices ARE the law, so this is a direct check that the
## drawn mesh samples the law.)
func _drawn_at(st, pc: Vector3, R: float, dir: Vector3) -> float:
	var best_ang: float = INF
	var best_lift: float = NAN
	for lvl in range(st._ring_meshes.size()):
		var mi: MeshInstance3D = st._ring_meshes[lvl]
		if mi == null or mi.mesh == null:
			continue
		var xf: Transform3D = mi.global_transform
		var arrays: Array = (mi.mesh as ArrayMesh).surface_get_arrays(0)
		var vr: Variant = arrays[Mesh.ARRAY_VERTEX]
		if vr == null:
			continue
		var verts: PackedVector3Array = vr
		for vi in range(verts.size()):
			var wv: Vector3 = xf * verts[vi]
			var d: Vector3 = (wv - pc).normalized()
			var ang: float = d.angle_to(dir)
			if ang < best_ang:
				best_ang = ang
				best_lift = wv.distance_to(pc) - R
	return best_lift

## The drawn radial height of the DETAIL PATCH nearest `dir` (the fine mesh
## over the cove shelf). NAN when no detail mesh exists.
func _drawn_detail_at(st, pc: Vector3, R: float, dir: Vector3) -> float:
	var best_ang: float = INF
	var best_lift: float = NAN
	for mi in st._detail_meshes:
		if mi == null or mi.mesh == null:
			continue
		var xf: Transform3D = (mi as MeshInstance3D).global_transform
		var arrays: Array = (mi.mesh as ArrayMesh).surface_get_arrays(0)
		var vr: Variant = arrays[Mesh.ARRAY_VERTEX]
		if vr == null:
			continue
		var verts: PackedVector3Array = vr
		for vi in range(verts.size()):
			var wv: Vector3 = xf * verts[vi]
			var d: Vector3 = (wv - pc).normalized()
			var ang: float = d.angle_to(dir)
			if ang < best_ang:
				best_ang = ang
				best_lift = wv.distance_to(pc) - R
	return best_lift


## The drawn radial height of the nearest vertex INSIDE ONE mesh (the near
## patch's own mesh) at `dir`.
func _drawn_in_mesh_at(mi: MeshInstance3D, pc: Vector3, R: float, dir: Vector3) -> float:
	if mi == null or mi.mesh == null:
		return NAN
	var best_ang: float = INF
	var best_lift: float = NAN
	var xf: Transform3D = mi.global_transform
	var vr: Variant = (mi.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if vr == null:
		return NAN
	var verts: PackedVector3Array = vr
	for vi in range(verts.size()):
		var wv: Vector3 = xf * verts[vi]
		var d: Vector3 = (wv - pc).normalized()
		var ang: float = d.angle_to(dir)
		if ang < best_ang:
			best_ang = ang
			best_lift = wv.distance_to(pc) - R
	return best_lift


## The EXACT analytic law height at `dir`: SectorCache bypass makes every
## memoized sub-law recompute at the exact direction (no 10 m sector).
func _exact_height(Gen, dir: Vector3, seed_b: PackedByteArray) -> float:
	SectorCache.push_bypass()
	var h: float = Gen.terrain_height(dir, seed_b)
	SectorCache.pop_bypass()
	return h


## One G5 window: worst-of-20 ticks of the northward walk, starting
## `step_offset` ticks in, plus every tick in the window that INSTALLED flora
## chunks, as `{delta, ms}`. The three windows of a leg are one CONTINUOUS walk
## (resetting to spawn between them is a 2.4 km jump, which is a teleport by
## TELEPORT_BUILD_M), and the walk is padded to tick 180 afterwards so the legs
## below grade the same world state they always have.
func _g5_window(st, Gen, R: float, step_offset: int, flora) -> Dictionary:
	var worst_ms: int = 0
	var installs: Array = []
	for i in range(20):
		var step: int = step_offset + i
		var before: int = flora._built.size() if flora != null else 0
		var t0: int = Time.get_ticks_msec()
		st.update(((Gen.SPAWN_CENTER * R) + Vector3(0, 0, 1) * float(step) * 40.0).normalized() * R)
		var dt: int = Time.get_ticks_msec() - t0
		worst_ms = maxi(worst_ms, dt)
		if flora != null and flora._built.size() > before:
			installs.append({"delta": flora._built.size() - before, "ms": dt})
		await process_frame
	return {"worst": worst_ms, "installs": installs}


func _initialize() -> void:
	await process_frame
	ProjectSettings.set_setting("synmergia/world/terrain_render", "clipmap")
	var packed: PackedScene = load(GLOBE_SCENE)
	_globe = packed.instantiate()
	root.add_child(_globe)
	for i in range(8):
		await process_frame
	var st = _globe.get("clipmap")
	if st == null:
		_check("clipmap/clipmap present", false)
		await _quit()
		return
	var Gen = preload("res://scenes/worlds/terrain_gen.gd")
	var Sph = load("res://core/frame/math/spherical.gd")
	var pc: Vector3 = _globe.get("planet_center")
	var R: float = float(_globe.get("planet_radius"))
	var seed_b: PackedByteArray = st.world_seed

	# G1: drawn-vs-law WITHIN the fine rings (ring 0 reach ~156 m) -- the
	# region where the clipmap's whole point applies: the drawn ground under
	# the player and the boot structures meets the analytic law. Beyond the
	# fine rings the ground is coarser by design (checked loosely in G1b).
	var dirs: Array = []
	dirs.append({"tag": "player", "dir": Vector3(1, 0, 0).normalized()})
	dirs.append({"tag": "hall", "dir": Gen.SPAWN_CENTER})
	var plaza_east: Vector3 = Vector3(0, 1, 0).cross(Gen.SPAWN_CENTER).normalized()
	dirs.append({"tag": "plaza+80m", "dir": (Gen.SPAWN_CENTER + plaza_east * (80.0 / R)).normalized()})
	dirs.append({"tag": "plaza+140m", "dir": (Gen.SPAWN_CENTER + plaza_east * (140.0 / R)).normalized()})
	var worst: float = 0.0
	for entry in dirs:
		var d: Vector3 = entry["dir"]
		var law: float = Gen.terrain_height(d, seed_b)
		var drawn: float = _drawn_at(st, pc, R, d)
		var delta: float = absf(drawn - law)
		worst = maxf(worst, delta)
		print("  G1 %s: law %.1f drawn %.1f delta %.2f m" % [entry["tag"], law, drawn, delta])
	_check("G1 drawn-vs-law < 1 m in the fine rings (worst %.2f)" % worst, worst < 1.0)

	# G1b: beyond the fine rings the LOD is coarser; assert it stays within
	# the ~6 m bound the clipmap's own ground-law audit uses (no cliff).
	var far_delta: float = 0.0
	for reach in [400.0, 1000.0, 2500.0]:
		var df: Vector3 = (Gen.SPAWN_CENTER + plaza_east * (reach / R)).normalized()
		var lawf: float = Gen.terrain_height(df, seed_b)
		var drawnf: float = _drawn_at(st, pc, R, df)
		far_delta = maxf(far_delta, absf(drawnf - lawf))
	print("  G1b far-field worst delta %.2f m" % far_delta)
	_check("G1b far-field drawn-vs-law < 6 m (worst %.2f)" % far_delta, far_delta < 6.0)

	# G9: THE COVE SHELF DETAIL PATCH (the harbor waterline LOD pass): the
	# provider names its detail anchors, the clipmap draws a fine patch over
	# the shelf, and the DRAWN patch meets the analytic law at the waterline
	# (the coarse ring ladder used to draw it ~9-13 m high).
	_check("G9a the provider names its cove detail anchor", st.detail_anchor_count() >= 1)
	_check("G9b the clipmap draws the detail patch", st.detail_patch_count() >= 1 and st.detail_triangle_count() > 1000)
	var cove_worst: float = 0.0
	for r_ang in [0.0588, 0.0597, 0.0604, 0.0610]:
		var dc: Vector3 = Gen.cove_bearing_dir(Gen.COVE_BEARING_DEG, float(r_ang))
		var law_c: float = Gen.terrain_height(dc, seed_b)
		var drawn_c: float = _drawn_detail_at(st, pc, R, dc)
		cove_worst = maxf(cove_worst, absf(drawn_c - law_c))
		print("  G9 cove reach %.4f: law %.2f drawn %.2f delta %.2f m" % [float(r_ang), law_c, drawn_c, absf(drawn_c - law_c)])
	_check("G9c cove shelf drawn-vs-law < 1.0 m at the strand and waterline (worst %.2f)" % cove_worst, cove_worst < 1.0)

	# G12: THE SECTOR-CACHE BYPASS (labs/prd-terrain-aaa.md 3.5): nesting is
	# counted, the coarse quantized LRU is bypassed while a per-thread FINE
	# sampler memo serves exact repeats (keyed by cache instance + seed),
	# writes never reach the coarse LRU, and the original returns after pop.
	var sc := SectorCache.new()
	var sc2 := SectorCache.new()
	var seed_b2: PackedByteArray = seed_b.duplicate()
	seed_b2[0] = (int(seed_b2[0]) + 1) % 256
	var dtest: Vector3 = Vector3(0.31, 0.47, 0.83).normalized()
	sc.set_value(dtest, seed_b, 1.25)
	_check("G12a bypass off: cached value reads back", sc.get_value(dtest, seed_b) != null and absf(float(sc.get_value(dtest, seed_b)) - 1.25) < 0.0001)
	SectorCache.push_bypass()
	SectorCache.push_bypass()
	_check("G12b bypass active: nested push stays active", SectorCache.bypass_active())
	_check("G12c bypass active: the coarse LRU is not served", sc.get_value(dtest, seed_b) == null and not sc.has(dtest, seed_b))
	var wrote: bool = sc.set_value(dtest, seed_b, 9.5)
	_check("G12d bypass active: a write lands in the fine memo, not the LRU", wrote and sc.get_value(dtest, seed_b) != null and absf(float(sc.get_value(dtest, seed_b)) - 9.5) < 0.0001)
	var dnext: Vector3 = Vector3(0.311, 0.471, 0.831).normalized()
	_check("G12e fine memo keys on the exact fine direction (a different direction misses)", sc.get_value(dnext, seed_b) == null)
	_check("G12f fine memo is keyed by cache instance (a sibling cache does not see it)", sc2.get_value(dtest, seed_b) == null)
	_check("G12g fine memo is keyed by seed (a new seed starts an empty map)", sc.get_value(dtest, seed_b2) == null)
	_check("G12h seed switch dropped the old fine map", sc.get_value(dtest, seed_b) == null)
	sc.set_value(dtest, seed_b2, 7.0)
	_check("G12i the new seed's fine memo serves its own write", sc.get_value(dtest, seed_b2) != null and absf(float(sc.get_value(dtest, seed_b2)) - 7.0) < 0.0001)
	SectorCache.pop_bypass()
	_check("G12j bypass: one pop keeps the nested counter active", SectorCache.bypass_active())
	SectorCache.pop_bypass()
	_check("G12k bypass off after pop: the coarse LRU is back and the bypass write never reached it", not SectorCache.bypass_active() and absf(float(sc.get_value(dtest, seed_b)) - 1.25) < 0.0001)
	SectorCache.push_bypass()
	_check("G12l pop drops the fine memo (a fresh bypass window starts empty)", sc.get_value(dtest, seed_b2) == null)
	SectorCache.pop_bypass()

	# G10: THE NEAR-FIELD DETAIL PATCH (auto anchor at the snap centre, exact
	# sampling). Move the lattice onto the cove strand (real relief: the base
	# ring lattice there is 78 m cells and the sector cache quantizes heights
	# to ~10 m), drain the budgeted build, then compare the near mesh's own
	# vertices against the EXACT law and against the cached (quantized) sample.
	# G10/G11 PIN THE SHIPPED MEDIUM LAW: the near patch now scales by
	# QualityTier (G13) and this probe boots on the headless HIGH tier, so the
	# shipped 3 m / 60 m / 12 m grid is installed for the build and its checks
	# and the previous tier state is restored after G11. G13 then exercises
	# the table and the anchor for all three tiers.
	var tier_saved: Dictionary = _tier_snapshot()
	QualityTierRef.install(QualityTierRef.MEDIUM, {}, "probe_clipmap G10")
	var probe_dir: Vector3 = Gen.cove_bearing_dir(Gen.COVE_BEARING_DEG, 0.0592)
	var probe_pos: Vector3 = probe_dir * R
	st.update(probe_pos)
	var drain_guard: int = 0
	while st.pending_jobs() > 0 and drain_guard < 9000:
		st.update(probe_pos)
		drain_guard += 1
	_check("G10a the near detail anchor exists at the snap centre", st._near_index >= 0 and st._detail_meshes[st._near_index] != null)
	var near_a: Dictionary = st._detail[st._near_index] if st._near_index >= 0 else {}
	_check("G10b near anchor grid: 3 m cell, 60 m half, 12 m margin, exact",
		not near_a.is_empty() and is_equal_approx(float(near_a["cell"]), 3.0)
		and is_equal_approx(float(near_a["half_x"]), 60.0)
		and is_equal_approx(float(near_a["margin"]), 12.0)
		and bool(near_a["exact"])
		and int(near_a["cols"]) == 49 and int(near_a["rows"]) == 49)
	var near_mesh: MeshInstance3D = st._detail_meshes[st._near_index] if st._near_index >= 0 else null
	var worst_exact: float = 0.0
	var worst_quant: float = 0.0
	var sampled: int = 0
	if near_mesh != null and near_mesh.mesh != null:
		var nxf: Transform3D = near_mesh.global_transform
		var nv: PackedVector3Array = (near_mesh.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var lift: float = float(st.draw_lift)
		var a_dir: Vector3 = near_a["dir"]
		var a_east: Vector3 = near_a["east"]
		var a_north: Vector3 = near_a["north"]
		var stride: int = 29
		for vi in range(0, nv.size(), stride):
			var wv: Vector3 = nxf * nv[vi]
			var dv: Vector3 = (wv - pc).normalized()
			var off: Vector3 = (dv - a_dir) * R
			if absf(off.dot(a_east)) > 60.0 - 0.01 or absf(off.dot(a_north)) > 60.0 - 0.01:
				continue
			var drawn_gh: float = wv.distance_to(pc) - R - lift
			var exact_gh: float = _exact_height(Gen, dv, seed_b)
			worst_exact = maxf(worst_exact, absf(drawn_gh - exact_gh))
			var quant_gh: float = Gen.ground_sample(dv, seed_b).height
			worst_quant = maxf(worst_quant, absf(exact_gh - quant_gh))
			sampled += 1
	print("  G10 near patch: %d verts sampled, exact delta %.3f m, quantized-base delta %.3f m" % [sampled, worst_exact, worst_quant])
	_check("G10c near patch draws the EXACT law (< 0.1 m, worst %.3f over %d core verts)" % [worst_exact, sampled], sampled >= 100 and worst_exact < 0.1)
	_check("G10d non-vacuous: the quantized base sample differs there (worst %.3f m > 0.1)" % worst_quant, worst_quant > 0.1)
	# G10e: the near patch's local sea sheet carries the depth channel in
	# vertex alpha (0 at the shore .. 1 at 2 m depth and deeper).
	var sheet_ok: bool = false
	var sheet_min: float = 1.0
	var sheet_max: float = 0.0
	if near_mesh != null and near_mesh.mesh != null and near_mesh.mesh.get_surface_count() > 1:
		var sa: Array = (near_mesh.mesh as ArrayMesh).surface_get_arrays(1)
		var svr: Variant = sa[Mesh.ARRAY_VERTEX]
		var scr: Variant = sa[Mesh.ARRAY_COLOR]
		if svr != null and scr != null and svr.size() > 0 and scr.size() == svr.size():
			var scols: PackedColorArray = scr
			var in_range: bool = true
			for c in scols:
				if c.a < -0.0001 or c.a > 1.0001:
					in_range = false
				sheet_min = minf(sheet_min, c.a)
				sheet_max = maxf(sheet_max, c.a)
			sheet_ok = in_range and scr.size() > 500
			print("  G10 sheet: %d verts, depth alpha %.2f..%.2f" % [scr.size(), sheet_min, sheet_max])
	_check("G10e near sea sheet depth channel in [0,1] and shallow-to-deep", sheet_ok and sheet_min < 0.25 and sheet_max > 0.5)
	var sheet_mat: Material = near_mesh.get_surface_override_material(1) if near_mesh != null else null
	if sheet_mat is ShaderMaterial:
		var lv: Variant = (sheet_mat as ShaderMaterial).get_shader_parameter("u_local_sheet")
		_check("G10f near sea sheet uses the sea shader with u_local_sheet = 1", lv != null and absf(float(lv) - 1.0) < 0.0001)
	else:
		_check("G10f near sea sheet has a material override (fallback look until the sea shader is bound)", sheet_mat != null)

	# G8: TRIANGLE WINDING. Every DRAWN triangle must be a FRONT face under
	# Godot's clockwise convention, i.e. its right-hand normal (b-a)x(c-a)
	# points INTO the body. The rule lives in IcosahedralFaces (front_facing),
	# anchored on the engine's own SphereMesh (1024/1024 inward, pinned by
	# test_icosahedral_faces) -- a gate that encodes its own private idea of
	# "front" is how the terrain, the cap fan and the deck ended up three
	# different ways round. Covers EVERY surface the clipmap draws: ground
	# (surface 0), standing water (surface 1) and the cap fan; the road deck
	# is surface 3 of its own mesh and G7b covers it. A back-facing triangle
	# is invisible with cull_back and no vertex-level gate above can see it.
	var wind_front: int = 0
	var wind_back: int = 0
	for mi in st.ground_meshes():
		if mi == null or mi.mesh == null:
			continue
		var xf: Transform3D = mi.global_transform
		for surf in range(mi.mesh.get_surface_count()):
			var arrays: Array = (mi.mesh as ArrayMesh).surface_get_arrays(surf)
			var vr: Variant = arrays[Mesh.ARRAY_VERTEX]
			if vr == null:
				continue
			var verts: PackedVector3Array = vr
			var ir: Variant = arrays[Mesh.ARRAY_INDEX]
			var tris: PackedInt32Array = PackedInt32Array(ir) if ir != null and PackedInt32Array(ir).size() > 0 else PackedInt32Array(range(verts.size()))
			var i: int = 0
			while i + 2 < tris.size():
				var a: Vector3 = xf * verts[tris[i]]
				var b: Vector3 = xf * verts[tris[i + 1]]
				var c: Vector3 = xf * verts[tris[i + 2]]
				if Faces.has_area(a, b, c):
					if Faces.front_facing(a, b, c, ((a + b + c) / 3.0 - pc).normalized()):
						wind_front += 1
					else:
						wind_back += 1
				i += 3
	print("  G8 winding: %d front tris, %d back-facing" % [wind_front, wind_back])
	_check("G8 every drawn triangle is a front face (%d front, %d back)" % [wind_front, wind_back], wind_front > 1000 and wind_back == 0)

	# G2: constant triangle count across a walk. Each step moves well past
	# the re-centre hysteresis, so a rebuild is queued; drain it (the tick
	# is time-budgeted) then read the count.
	var tri0: int = st.triangle_count()
	var tri_samples: Array = []
	for step in range(6):
		var moved: Vector3 = (Gen.SPAWN_CENTER * R + Vector3(0, 0, 1) * float(step) * 500.0).normalized()
		st.update(moved * R)
		var guard: int = 0
		while st.pending_jobs() > 0 and guard < 4000:
			st.update(moved * R)
			guard += 1
		tri_samples.append(st.triangle_count())
	var tri_max: int = 0
	var tri_min: int = 999999999
	for t in tri_samples:
		tri_max = maxi(tri_max, int(t))
		tri_min = mini(tri_min, int(t))
	_check("G2 triangle count constant across walk (%d..%d, first %d)" % [tri_min, tri_max, tri0], tri_max == tri_min and tri_min > 0)

	# G11: the near patch tracks the snapped centre after the walk's last
	# re-centre (same slot, rebuilt mesh, grid origin on the new centre).
	var track_ok: bool = st._near_index >= 0 and st._detail_meshes[st._near_index] != null
	var track_arc: float = 0.0
	if track_ok:
		var na: Dictionary = st._detail[st._near_index]
		var nd: Vector3 = na["dir"]
		track_ok = nd.angle_to(st._center_dir) < 0.0000001
		var nmsh: MeshInstance3D = st._detail_meshes[st._near_index]
		var txf: Transform3D = nmsh.global_transform
		var tv: PackedVector3Array = (nmsh.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var cen: Vector3 = Vector3.ZERO
		for p in tv:
			cen += txf * p
		cen = ((cen / float(maxi(1, tv.size()))) - pc).normalized()
		track_arc = cen.angle_to(st._center_dir) * R
	_check("G11 near patch tracks the new snap centre after re-centre (mesh centroid %.1f m of centre)" % track_arc, track_ok and track_arc < 10.0)

	# G13: THE NEAR PATCH SCALES BY QUALITY TIER (one table in globe_clipmap).
	# MEDIUM stays the shipped 3 m / 60 m / 12 m law; HIGH is finer and wider;
	# LOW is coarser and cheaper. The anchor built for each installed tier
	# matches its table row (cell, half, margin cells, exact flag, grid size).
	var cfg_m: Dictionary = st.near_lod_config(QualityTierRef.MEDIUM)
	var cfg_h: Dictionary = st.near_lod_config(QualityTierRef.HIGH)
	var cfg_l: Dictionary = st.near_lod_config(QualityTierRef.LOW)
	_check("G13a table: MEDIUM is the shipped 3 m / 60 m / 12 m law",
		is_equal_approx(float(cfg_m.get("cell_m", -1.0)), 3.0)
		and is_equal_approx(float(cfg_m.get("half_m", -1.0)), 60.0)
		and is_equal_approx(float(cfg_m.get("margin_m", -1.0)), 12.0))
	_check("G13b HIGH is finer and wider than MEDIUM (cell %.2f m, half %.0f m)" % [float(cfg_h.get("cell_m", 99.0)), float(cfg_h.get("half_m", 0.0))],
		float(cfg_h.get("cell_m", 99.0)) <= 2.5
		and float(cfg_h.get("half_m", 0.0)) >= 60.0
		and float(cfg_h.get("margin_m", 0.0)) > 0.0)
	_check("G13c LOW is coarser and cheaper than MEDIUM (cell %.2f m, half %.0f m)" % [float(cfg_l.get("cell_m", 0.0)), float(cfg_l.get("half_m", 99.0))],
		float(cfg_l.get("cell_m", 0.0)) > 3.0
		and float(cfg_l.get("half_m", 99.0)) <= 60.0
		and float(cfg_l.get("half_m", 0.0)) > 0.0
		and float(cfg_l.get("margin_m", 0.0)) > 0.0)
	var tier_anchor_ok: bool = true
	for tier_id in [QualityTierRef.HIGH, QualityTierRef.MEDIUM, QualityTierRef.LOW]:
		QualityTierRef.install(str(tier_id), {}, "probe_clipmap G13")
		st._refresh_near_anchor()
		var cfg: Dictionary = st.near_lod_config(str(tier_id))
		var na: Dictionary = st._detail[st._near_index] if st._near_index >= 0 else {}
		var cell: float = float(cfg["cell_m"])
		var mc: int = int(ceil(float(cfg["margin_m"]) / cell))
		var nx: int = int(round(2.0 * float(cfg["half_m"]) / cell))
		var expect_cols: int = nx + 1 + 2 * mc
		var ok: bool = not na.is_empty() \
			and is_equal_approx(float(na["cell"]), cell) \
			and is_equal_approx(float(na["half_x"]), float(cfg["half_m"])) \
			and int(na["m"]) == mc \
			and is_equal_approx(float(na["margin"]), float(mc) * cell) \
			and bool(na["exact"]) \
			and int(na["cols"]) == expect_cols and int(na["rows"]) == expect_cols
		print("  G13 tier=%s cell=%.2f half=%.0f margin=%.0f grid=%dx%d exact=%s" % [
			str(tier_id), cell, float(cfg["half_m"]), float(cfg["margin_m"]),
			int(na.get("cols", 0)), int(na.get("rows", 0)), str(na.get("exact", false))])
		if not ok:
			tier_anchor_ok = false
	_check("G13d the near anchor built for each installed tier matches its table (exact, margin, grid)", tier_anchor_ok)
	_tier_restore(tier_saved)
	st._refresh_near_anchor()

	# G3: ring stitching -- level L's outermost ring and level L+1's innermost
	# ring share the SAME angular directions (both use SEG cells and the
	# shared boundary radius r_out(L) == r_in(L+1)), so the annuli meet with
	# no gap and no T-junction. Dedup each ring's mesh vertex DIRECTIONS and
	# confirm the shared boundary set has SEG entries.
	var stitch_ok := true
	for lvl in range(st.N_LEVELS - 1):
		var mi: MeshInstance3D = st._ring_meshes[lvl]
		var mi2: MeshInstance3D = st._ring_meshes[lvl + 1]
		if mi == null or mi2 == null:
			stitch_ok = false
			continue
		var a1: Array = (mi.mesh as ArrayMesh).surface_get_arrays(0)
		var a2: Array = (mi2.mesh as ArrayMesh).surface_get_arrays(0)
		if a1.size() == 0 or a2.size() == 0 or a1[Mesh.ARRAY_VERTEX] == null or a2[Mesh.ARRAY_VERTEX] == null:
			stitch_ok = false
			continue
		var v1: PackedVector3Array = a1[Mesh.ARRAY_VERTEX]
		var v2: PackedVector3Array = a2[Mesh.ARRAY_VERTEX]
		var set1: Dictionary = {}
		for v in v1:
			set1[v.normalized().snapped(Vector3(0.0005, 0.0005, 0.0005))] = true
		var set2: Dictionary = {}
		for v in v2:
			set2[v.normalized().snapped(Vector3(0.0005, 0.0005, 0.0005))] = true
		var shared: int = 0
		for k in set1.keys():
			if set2.has(k):
				shared += 1
		if shared < int(st.SEG):
			stitch_ok = false
			print("  G3 level %d/%d: shared dirs %d (need %d)" % [lvl, lvl + 1, shared, int(st.SEG)])
	_check("G3 ring boundaries share SEG vertex directions", stitch_ok)

	# G4: walk law untouched.
	var wdir: Vector3 = Gen.SPAWN_CENTER
	var walk: float = st.walk_surface_h(wdir)
	var law: float = Gen.terrain_height(wdir, seed_b)
	_check("G4 walk law = terrain law at spawn (walk %.2f law %.2f)" % [walk, law], absf(walk - law) < 6.0)

	# G5: no per-tick hitch after warm -- SPLIT into the two costs the tick really
	# has, because one bound over both hid which one moved (issue #516).
	#
	# MEASURED, NOT ASSUMED: worst-of-N is a WALL-CLOCK read, and this probe is
	# NOT in the runner's SERIAL_SET -- so on a loaded box the sample absorbs
	# scheduler stalls the renderer cannot cause. Measured here, same code: quiet
	# [19, 21, 17] ms, beside three heavy boots [47, 20, 20] ms. The property we
	# own is the FLOOR: a real per-tick regression is slower even in its fastest
	# window; contention only lifts the upper tail. So each leg runs three
	# independent windows and grades the best, printing every window.
	#
	# G5a grades the CLIPMAP's own tick with the flora layer detached -- the
	# renderer this probe names -- against its 40 ms budget.
	#
	# G5b grades the FLORA's contribution, which is the whole overage (2026-12-31:
	# clipmap floor 8-22 ms, full floor 31-78 ms). A chunk install is atomic -- the
	# 4 ms drift slice cannot split it -- so the install itself carries a ceiling,
	# and that ceiling is graded rather than the tick that pays it.
	#
	# G5c is the full-tick budget and it is PINED to #516: PropStream._advance_build
	# checks its slice BEFORE each install, so one overrunning install lets the next
	# loop install again -- measured 1-3 installs per tick at 12-23 ms each, i.e. a
	# 22-70 ms tick against a 4 ms slice. Slicing the install is the fix; raising
	# this number would hide the next chunk that grows.
	#
	# ONE DRIVER, ONE WALK: the live world's own _physics_process also drives the
	# clipmap, from the player standing at spawn. G5's synthetic viewer walks
	# north, so the two callers disagree by more than TELEPORT_BUILD_M (600 m) and
	# the teleport cold build fires on every tick (measured ~1.8 s per tick, all
	# trials). The trial's viewer IS the probe, so the world driver is paused.
	var world_phys: bool = _globe.is_physics_processing()
	_globe.set_physics_process(false)
	# Untimed setup: put the lattice on the walk's first position (no teleport
	# inside a timed window even if the boot centre drifted).
	st.update(((Gen.SPAWN_CENTER * R)).normalized() * R)
	# Untimed warm: the boot seat is itself a re-centre, so let the lattice AND
	# the flora settle on the walk's start before anything is graded.
	for i in range(12):
		st.update(((Gen.SPAWN_CENTER * R) + Vector3(0, 0, 1) * float(i) * 40.0).normalized() * R)
		await process_frame
	var flora = st._prop_layer

	# G5a: the clipmap alone.
	st._prop_layer = null
	var clip_trials: Array[int] = []
	for trial in range(3):
		var wa: Dictionary = await _g5_window(st, Gen, R, 12 + trial * 20, null)
		clip_trials.append(int(wa["worst"]))
	st._prop_layer = flora
	# Untimed: the flora's own viewer is 60 ticks behind after G5a -- bring it
	# onto the walk's current position so G5b grades steady state, not a catch-up.
	if flora != null:
		flora.update(((Gen.SPAWN_CENTER * R) + Vector3(0, 0, 1) * 72.0).normalized() * R)

	# G5b: the full tick, flora attached -- installs counted and timed in it.
	var full_trials: Array[int] = []
	var install_deltas: Array[int] = []
	var install_ms: Array[int] = []
	for trial in range(3):
		var wb: Dictionary = await _g5_window(st, Gen, R, 72 + trial * 20, flora)
		full_trials.append(int(wb["worst"]))
		for rec in wb["installs"]:
			install_deltas.append(int(rec["delta"]))
			install_ms.append(int(rec["ms"]))

	# Untimed pad to tick 180: the legs below grade the world where the walk has
	# always ended, so this split cannot move what they see (a null at one camera
	# state is a receipt of that state, not of the renderer).
	for i in range(132, 180):
		st.update(((Gen.SPAWN_CENTER * R) + Vector3(0, 0, 1) * float(i) * 40.0).normalized() * R)
		await process_frame
	_globe.set_physics_process(world_phys)

	var best_clip: int = clip_trials.min()
	var best_full: int = full_trials.min()
	var most_per_tick: int = install_deltas.max() if not install_deltas.is_empty() else 0
	var worst_install: int = install_ms.max() if not install_ms.is_empty() else 0
	_check("G5a clipmap tick < %d ms with the flora detached (trials %s ms)" % [G5_BUDGET_MS, str(clip_trials)], best_clip < G5_BUDGET_MS)
	_check("G5b a flora install stays under %d ms (installing ticks %s ms)" % [G5_INSTALL_CEIL_MS, str(install_ms)], worst_install > 0 and worst_install < G5_INSTALL_CEIL_MS)
	# G5c stays PINED to #516 by the owner's call: a chunk install is still ONE
	# atomic call (12-25 ms), so the floor is the clipmap tick plus one install.
	# G5d grades the count #516 was about; the step-sliced install is the
	# follow-up that would let this leg meet its bound.
	_check_pined("G5c full tick floor <= %d ms (floor %d ms = clipmap %d ms + %d install(s) of %d ms)" % [G5_BUDGET_MS, best_full, best_clip, most_per_tick, worst_install], best_full <= G5_BUDGET_MS, "#516", "the flora pays up to %d atomic chunk installs per tick against a 4 ms slice; slicing the install is the fix" % most_per_tick)
	# G5d is the fix's own receipt, and it is a COUNT, not a timing: one tick ran
	# 1-3 atomic installs because the slice was checked before the install. The
	# build now stops after ONE install, so the count is the law. A chunk that
	# grows keeps its ceiling in G5b; a tick that installs two is the regression
	# this leg exists to catch.
	_check("G5d a tick installs at most one chunk (measured %d per tick)" % most_per_tick, most_per_tick <= 1)

	# G6: the standing-water sheet law (the clipmap's surface 2) is owned
	# by the clipmap now. Assert a KNOWN-wet tile produces a non-null water
	# surface (the pure helper -- no second concurrent cold build, which
	# contends the terrain-law worker mutexes).
	var wet_dir: Vector3 = Vector3.ZERO
	var sea: float = Gen.sea_level(seed_b)
	for i in range(400):
		var th: float = TAU * float(i) / 400.0
		var ph: float = PI * (float(i % 50) / 50.0 - 0.5)
		var dd: Vector3 = Vector3(cos(ph) * cos(th), sin(ph), cos(ph) * sin(th)).normalized()
		var h: float = Gen.terrain_height(dd, seed_b)
		var ws: float = Gen.hydro_water_surface(dd, seed_b)
		if ws > -1.0e8 and ws > h + 0.6 and ws > sea:
			wet_dir = dd
			break
	if wet_dir == Vector3.ZERO:
		_check("G6 found a wet above-sea direction to test", false)
	else:
		var hh: float = Gen.terrain_height(wet_dir, seed_b)
		var res: Array = st._water_arrays_for([wet_dir, wet_dir, wet_dir], [hh, hh, hh])
		_check("G6 standing-water sheet builds over wet ground", res[0] != null)
		var dry_dir: Vector3 = Gen.SPAWN_CENTER
		var hd: float = Gen.terrain_height(dry_dir, seed_b)
		var res2: Array = st._water_arrays_for([dry_dir, dry_dir, dry_dir], [hd, hd, hd])
		_check("G6 dry ground yields NO water sheet", res2[0] == null)

	# G7: the raised road deck (the clipmap's surface 3) draws on the
	# clipmap at spawn (the main world authors a cartway through the plaza).
	var dq: int = st.deck_quad_count()
	_check("G7 raised road deck draws (quads %d > 0)" % dq, dq > 0)
	# G7b: the deck's OWN winding (the long-open item: never re-verified with
	# culling on). Same convention owner as G8; a ribbon emitted in the wrong
	# order is a road you can see straight through.
	var deck_front: int = 0
	var deck_back: int = 0
	if st._deck_mesh != null and is_instance_valid(st._deck_mesh) and st._deck_mesh.mesh != null:
		var dmi: MeshInstance3D = st._deck_mesh
		var dxf: Transform3D = dmi.global_transform
		var darr: Array = (dmi.mesh as ArrayMesh).surface_get_arrays(0)
		var dv: PackedVector3Array = darr[Mesh.ARRAY_VERTEX]
		var di: int = 0
		while di + 2 < dv.size():
			var da: Vector3 = dxf * dv[di]
			var db: Vector3 = dxf * dv[di + 1]
			var dc: Vector3 = dxf * dv[di + 2]
			if Faces.has_area(da, db, dc):
				if Faces.front_facing(da, db, dc, ((da + db + dc) / 3.0 - pc).normalized()):
					deck_front += 1
				else:
					deck_back += 1
			di += 3
	_check("G7b road deck is a front face (deck %d front / %d back)" % [deck_front, deck_back], deck_front > 0 and deck_back == 0)

	await _quit()
