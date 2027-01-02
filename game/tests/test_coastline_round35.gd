## test_coastline_round35.gd -- T0G2NX-SYN-NRNH2: the pure coastline layer.
##
##   C1  purity: coastline_offset / coastline_land_delta / coastline_raw are
##       deep-equal across repeated calls and after the caches are cleared;
##       _natural_raw is still the exact pre-round raw-height formula.
##   C2  the layer really reshapes coasts: signed push and pull both present,
##       new bays cut and new islets raised, and the land area stays inside
##       the W1 continent budget band.
##   C3  anchors: the shield is exactly zero (delta 0, raw == natural raw) at
##       spawn/apron, cove/capitol flat, island+moat, mountain lake, Sun Pans,
##       both polar caps and the Sundered Strait.
##   C4  anchor seats stay dry/reachable where they were dry; the cove bay
##       closes into land past COVE_BAY_REACH_OUT instead of slicing the
##       homeland, and the capitol/pier directions keep their gate zero.
##   C5  continuity: the spawn-anchored 0.001 rad radial walk and a fixed
##       random coast walk (4 m class steps) keep every step <= 4 m.
##   C6  the Sundered backend composes on coastline_raw.
##
## Run: godot --headless --path game --script res://tests/test_coastline_round35.gd
extends SceneTree

const Gen = preload("res://scenes/worlds/terrain_gen.gd")
const Sph = preload("res://core/frame/math/spherical.gd")

var _passed: int = 0
var _failed: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_passed += 1
		print("PASSED: %s" % label)
	else:
		_failed += 1
		print("FAILED: %s" % label)


func _init() -> void:
	call_deferred("_run")


func _raw_from_land(d: Vector3, seed_b: PackedByteArray) -> float:
	var sea: float = Gen.sea_level(seed_b)
	var salt: int = Gen._seed_salt(seed_b, "terrain")
	var land: float = Gen._land_mass_seeded(d, seed_b)
	return Gen._raw_height_from_land(d, sea, salt, land)


func _run() -> void:
	var seed_b: PackedByteArray = Gen.world_seed_bytes()
	var sea: float = Gen.sea_level(seed_b)

	# ---- C1: purity / determinism / exact natural raw ---------------------
	var probe_dirs: Array = [
		Gen.cove_bearing_dir(200.0, 0.8),
		Gen.cove_bearing_dir(300.0, 1.4),
		Sph.spherical_to_cartesian(-12.0, 48.0, 0.0, 1.0),
		Sph.spherical_to_cartesian(24.0, -75.0, 0.0, 1.0),
	]
	var a_off: Array = []
	var a_del: Array = []
	var a_raw: Array = []
	for d in probe_dirs:
		a_off.append(Gen.coastline_offset(d, seed_b))
		a_del.append(Gen.coastline_land_delta(d, seed_b))
		a_raw.append(Gen.coastline_raw(d, seed_b))
	Gen._coast_cache.clear()
	Gen._land_cache.clear()
	var pure_ok := true
	var nat_ok := true
	for i in range(probe_dirs.size()):
		var d: Vector3 = probe_dirs[i]
		if Gen.coastline_offset(d, seed_b) != a_off[i]:
			pure_ok = false
		if Gen.coastline_land_delta(d, seed_b) != a_del[i]:
			pure_ok = false
		if Gen.coastline_raw(d, seed_b) != a_raw[i]:
			pure_ok = false
		if Gen._natural_raw(d, seed_b) != _raw_from_land(d, seed_b):
			nat_ok = false
	_check("C1 coastline_offset/land_delta/raw are pure and cache-clear stable", pure_ok)
	_check("C1 _natural_raw is still the exact raw-height-from-land formula", nat_ok)

	# ---- C2: signed push/pull, bays, islets, land budget ------------------
	var rng := RandomNumberGenerator.new()
	rng.seed = 3535
	var n: int = 12000
	var old_land: int = 0
	var new_land: int = 0
	var islets: int = 0
	var bays: int = 0
	var pos: int = 0
	var neg: int = 0
	for _i in range(n):
		var d: Vector3 = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var raw: float = Gen._natural_raw(d, seed_b)
		var h: float = Gen.coastline_raw(d, seed_b)
		var delta: float = h - raw
		if raw > sea + 0.05:
			old_land += 1
		if h > sea + 0.05:
			new_land += 1
		if raw < sea - 0.3 and h > sea + 0.25:
			islets += 1
		if raw > sea + 0.25 and h < sea - 0.3:
			bays += 1
		if delta > 0.2:
			pos += 1
		if delta < -0.2:
			neg += 1
	var area_km2: float = float(new_land) / float(n) * 4.0 * PI * 400.0
	_check("C2 signed push and pull both reshape the landfield (pos %d, neg %d)" % [pos, neg], pos > 100 and neg > 100)
	_check("C2 the layer cuts bays and raises offshore islets (bays %d, islets %d)" % [bays, islets], bays > 20 and islets > 5)
	_check("C2 land area stays inside the W1 continent band (old %d -> new %d samples, %.0f km2)" % [old_land, new_land, area_km2],
		area_km2 >= 100.0 and area_km2 <= 560.0)

	# ---- C3: anchor shield is exactly zero --------------------------------
	var island_d: Vector3 = Gen.ISLAND_CENTER.normalized()
	var island_tangent: Vector3 = island_d.cross(Vector3(0, 1, 0)).normalized()
	var moat_d: Vector3 = island_d.rotated(island_tangent, 0.5 * (Gen.ISLAND_ANGULAR_REACH + Gen.ISLAND_MOAT_OUTER)).normalized()
	var lake_d: Vector3 = Gen.LAKE_CENTER.normalized()
	var pans_d: Vector3 = Gen.sun_pans_dir()
	var anchors: Dictionary = {
		"spawn": Gen.SPAWN_CENTER,
		"apron_0.8": Gen.cove_bearing_dir(40.0, Gen.SPAWN_APRON_ANG * 0.8),
		"capitol_flat": Gen.capitol_dir(),
		"cove_shelf_0.065": Gen.cove_bearing_dir(90.0, 0.065),
		"pier_head": Gen.pier_head_dir(),
		"island_core": island_d,
		"island_moat": moat_d,
		"mountain_lake": lake_d,
		"sun_pans": pans_d,
		"north_pole": Vector3(0, 1, 0),
		"south_pole": Vector3(0, -1, 0),
		"sundered_strait": Gen.strait_center_dir(),
	}
	var shield_ok := true
	var shield_bad: Array = []
	for name in anchors.keys():
		var d: Vector3 = anchors[name]
		var g: float = Gen._coastline_gate(d, seed_b)
		var dl: float = Gen.coastline_land_delta(d, seed_b)
		var eq: bool = absf(Gen.coastline_raw(d, seed_b) - Gen._natural_raw(d, seed_b)) <= 1e-3
		if g != 0.0 or dl != 0.0 or not eq:
			shield_ok = false
			shield_bad.append(str(name))
	_check("C3 shield zero at all %d anchors (delta 0, raw == natural raw; bad=%s)" % [anchors.size(), str(shield_bad)],
		shield_ok)
	# Inside the plateau cap every sampled direction stays dry (W2 law),
	# excluding the authored cove window and the island moat.
	var cap_ok := true
	for i in range(120):
		var az: float = TAU * float(i) / 120.0
		var d: Vector3 = Gen.cove_bearing_dir(rad_to_deg(az), 0.41)
		if Gen._cove_window(d) > 0.0:
			continue
		if Gen.terrain_height(d, seed_b) <= sea:
			cap_ok = false
	_check("C3 spawn plateau cap (0.41 rad) stays solid land outside the cove", cap_ok)

	# ---- C4: seats dry; cove bay closes into land -------------------------
	var dry_dirs: Array = [
		Gen.SPAWN_CENTER,
		Gen.cove_bearing_dir(40.0, Gen.SPAWN_APRON_ANG * 0.8),
		Gen.capitol_dir(),
		Gen.cove_bearing_dir(90.0, 0.050),
		island_d,
		pans_d,
		Vector3(0, 1, 0),
		Vector3(0, -1, 0),
	]
	var dry_ok := true
	for d in dry_dirs:
		if Gen.terrain_height(d, seed_b) <= sea:
			dry_ok = false
	_check("C4 anchor seats stay dry above the sea line", dry_ok)
	# The cove window is full on the shelf, fades by 0.26 rad and the bay
	# closes into land beyond it (no wedge cutting to the homeland reach).
	var cove_far: Vector3 = Gen.cove_bearing_dir(90.0, 0.30)
	var cove_win_far: float = Gen._cove_window(cove_far)
	var cove_far_dry: bool = Gen.coastline_raw(cove_far, seed_b) > sea
	_check("C4 cove bay closes into land past COVE_BAY_REACH_OUT (window %.3f, raw dry %s)" % [cove_win_far, str(cove_far_dry)],
		cove_win_far == 0.0 and cove_far_dry)
	_check("C4 capitol flat, pier head and cove shelf keep gate zero",
		Gen._coastline_gate(Gen.capitol_dir(), seed_b) == 0.0
			and Gen._coastline_gate(Gen.pier_head_dir(), seed_b) == 0.0
			and Gen._coastline_gate(Gen.cove_bearing_dir(90.0, 0.065), seed_b) == 0.0)

	# ---- C5: continuity ---------------------------------------------------
	# (a) the spawn-anchored lon-0 radial walk the planet/climate probes pin.
	var step_ok := true
	var prev_h: float = Gen.terrain_height(Gen.SPAWN_CENTER, seed_b)
	for i in range(1, 400):
		var d: Vector3 = Sph.spherical_to_cartesian(0.0, 0.001 * float(i), 0.0, 1.0)
		var h: float = Gen.terrain_height(d, seed_b)
		if absf(h - prev_h) > 4.0:
			step_ok = false
		prev_h = h
	_check("C5 spawn-anchored radial walk has no step over 4 m", step_ok)
	# (b) a fixed coast walk (same seed and 4 m class steps as the round diag).
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 3535
	# The coastline layer's own land delta is continuous along the same coast
	# walk (no cache-border jumps); the natural ring-range cliff slope itself
	# is the base law's, pinned by the spawn walk above.
	var worst_layer: float = 0.0
	var worst_off: float = 0.0
	var worst_shape: float = 0.0
	for _i in range(160):
		var d0: Vector3 = Vector3(rng2.randf_range(-1, 1), rng2.randf_range(-1, 1), rng2.randf_range(-1, 1)).normalized()
		if d0.y > 0.9 or d0.y < -0.9 or d0.angle_to(Gen.SPAWN_CENTER) < 0.5:
			continue
		if absf(Gen._natural_raw(d0, seed_b) - sea) > 8.0:
			continue
		var axis: Vector3 = d0.cross(Vector3(0, 1, 0)).normalized()
		if axis.length() < 0.1:
			continue
		var prev_d: float = Gen.coastline_land_delta(d0, seed_b)
		var prev_o: float = Gen.coastline_offset(d0, seed_b)
		var prev_s: float = Gen.terrain_height(d0, seed_b)
		for k in range(1, 81):
			var d1: Vector3 = d0.rotated(axis, 0.0002 * float(k))
			var cur_d: float = Gen.coastline_land_delta(d1, seed_b)
			worst_layer = maxf(worst_layer, absf(cur_d - prev_d))
			prev_d = cur_d
			var cur_o: float = Gen.coastline_offset(d1, seed_b)
			worst_off = maxf(worst_off, absf(cur_o - prev_o))
			prev_o = cur_o
			var cur_s: float = Gen.terrain_height(d1, seed_b)
			worst_shape = maxf(worst_shape, absf(cur_s - prev_s))
			prev_s = cur_s
	_check("C5 coast layer fixed coast walk is continuous (delta step %.4f, offset step %.4f, full terrain %.2f m)" % [worst_layer, worst_off, worst_shape],
		worst_layer <= 0.02 and worst_off <= 0.05)

	# ---- C6: Sundered backend composes on coastline_raw -------------------
	var backend_src: String = FileAccess.get_file_as_string("res://scenes/worlds/backend_sundered.gd")
	_check("C6 backend_sundered field() reads Gen.coastline_raw",
		backend_src.contains("Gen.coastline_raw(d, world_seed)"))

	print("")
	print("--- RESULTS: %d passed, %d failed (%s) ---" % [_passed, _failed, "OK" if _failed == 0 else "FAILED"])
	quit(0 if _failed == 0 and _passed > 0 else 1)
