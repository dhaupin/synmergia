## test_terrain_shape_t149 -- round 20 look work: terrain shape detail.
##
##   S  shape weights: gully / ridge / outcrop fields in range, both signs of
##      ridge erosion, determinism
##   G  the spawn gate: zero delta on the shore apron (spawn, lake, hill
##      anchors), on the sea floor and on the island; nonzero past it
##   U  gully cut: flat floor along the channel axis, rising banks across it,
##      the floor carries the deepest cut
##   R  ridge erosion weights at ring scale (crest lift and eroded face)
##   O  rock outcrop patches: bare rock on the outcrop patch (steep and on
##      the ridge top), less rock on the same ground outside the patch
##   B  sandy beach strip: sand weight in the 0..1.4 m band above the sea on a
##      low-slope shore, suppressed on steep ground and above the band
##   V  stone slope in one river valley: the major-drop valley exists, its
##      banks read as stone / scree, the mask is zero far from the valley
##   W  waterfall: cliff_fall_site finds the cliff face at the valley, the
##      ribbon arrays are well formed and sit on the wall, the site is
##      memoized, no fall at the flat spawn / hill anchors; the clipmap
##      exposes waterfall_info() and the ribbon node name
##   H  shaders: waterfall.gdshader / terrain_splat / rock_detail /
##      still_water load, WebGL2-safe (still_water carries the generated weed
##      3 on terrain_splat), carry the new detail tokens
## Run: godot --headless --path . --script res://tests/test_terrain_shape_t149.gd
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const GlobeClipmap = preload("res://scenes/worlds/globe_clipmap.gd")
const SectorCache = preload("res://core/frame/kv/sector_cache.gd")

const RADIUS: float = 20000.0
const SPAWN_OFF := Vector3.ZERO
const LAKE_OFF := Vector3(-29.07, 1077.93, 0.0)
const HILL_OFF := Vector3(44.4, 9.0, 709.2)
const GULLY_OFF := Vector3(-1225.8, 4540.0, -5097.2)
const GULLY_AXIS := Vector3(0.0, 0.97, 0.06)
const GULLY_BANK := Vector3(0.0, 0.0, -0.97)
const OUTCROP_OFF := Vector3(-1236.8, 4540.0, -5101.2)
const CLIFF_OFF := Vector3(-2745.0, -6605.0, 7650.0)
const BEACH_OFF := Vector3(0.0, -4512.2, -7815.3)
const SPLAT_PATH := "res://data/shaders/terrain_splat.gdshader"
const WATER_PATH := "res://data/shaders/still_water.gdshader"
const ROCK_PATH := "res://data/shaders/rock_detail.gdshader"
const FALL_PATH := "res://data/shaders/waterfall.gdshader"

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS %s" % label)
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _dir(off: Vector3) -> Vector3:
	return (TerrainGen.SPAWN_CENTER * RADIUS + off).normalized()


func _shader_sampler_uniforms(sh: Shader) -> int:
	var n: int = 0
	for u in sh.get_shader_uniform_list():
		var h: int = int(u.get("hint", 0))
		if h == PROPERTY_HINT_RESOURCE_TYPE:
			n += 1
	return n


func _shader_text(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func _run() -> void:
	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	var sea: float = TerrainGen.sea_level(seed_b)
	print("T149 seed bytes=%d sea=%.2f" % [seed_b.size(), sea])

	# ---- S: shape weights --------------------------------------------------------
	print("[S] shape weights")
	var gmax: float = 0.0
	var omax: float = 0.0
	var r_hi: float = -9.0
	var r_lo: float = 9.0
	var n_hi: int = 0
	var n_lo: int = 0
	for ai in range(48):
		for ring in [2600.0, 4200.0, 6400.0]:
			var az: float = TAU * float(ai) / 48.0
			var d: Vector3 = _dir(Vector3(0.0, cos(az), sin(az)) * ring)
			var w: Vector3 = TerrainGen.shape_weights(d, seed_b)
			gmax = maxf(gmax, w.x)
			omax = maxf(omax, w.z)
			r_hi = maxf(r_hi, w.y)
			r_lo = minf(r_lo, w.y)
			if w.y > 0.25:
				n_hi += 1
			if w.y < -0.25:
				n_lo += 1
	_check("gully mask peaks > 0.9 (got %.2f)" % gmax, gmax > 0.9)
	_check("outcrop mask peaks > 0.9 (got %.2f)" % omax, omax > 0.9)
	_check("ridge weight crests > 0.25 (%d samples) and eroded faces < -0.25 (%d samples)" % [n_hi, n_lo], n_hi >= 4 and n_lo >= 4)
	_check("ridge weight stays in [-1.2, 1.2] (%.2f .. %.2f)" % [r_lo, r_hi], r_hi <= 1.2 and r_lo >= -1.2)
	var d_g: Vector3 = _dir(GULLY_OFF)
	var w1: Vector3 = TerrainGen.shape_weights(d_g, seed_b)
	var w2: Vector3 = TerrainGen.shape_weights(d_g, seed_b)
	_check("shape weights deterministic", w1 == w2)

	# ---- G: spawn gate -----------------------------------------------------------
	print("[G] spawn gate")
	var observed_gate: float = 0.0
	for off in [SPAWN_OFF, LAKE_OFF, HILL_OFF]:
		var dd: Vector3 = _dir(off)
		var hh: float = TerrainGen.terrain_height_carved(dd, seed_b)
		observed_gate = maxf(observed_gate, absf(TerrainGen.shape_delta(dd, seed_b, hh, sea)))
	_check("shape delta is zero on the spawn apron anchors (spawn, lake, hill): max %.4f m" % observed_gate, observed_gate == 0.0)
	var sea_d: Vector3 = _dir(Vector3(0.0, 0.0, 12000.0))
	var sea_h: float = TerrainGen.terrain_height_carved(sea_d, seed_b)
	_check("shape delta is zero on the sea floor (h=%.1f, sea=%.1f)" % [sea_h, sea], sea_h < sea - 0.3 and TerrainGen.shape_delta(sea_d, seed_b, sea_h, sea) == 0.0)
	var ring_delta: Array = []
	for ai in range(24):
		var az2: float = TAU * float(ai) / 24.0
		var d2: Vector3 = _dir(Vector3(0.0, cos(az2), sin(az2)) * 3000.0)
		var h2: float = TerrainGen.terrain_height_carved(d2, seed_b)
		var raw2: float = h2 - TerrainGen.shape_delta(d2, seed_b, h2, sea)
		ring_delta.append(TerrainGen.shape_delta(d2, seed_b, raw2, sea))
	var nz: int = 0
	var dmax: float = 0.0
	for v in ring_delta:
		if absf(float(v)) > 0.05:
			nz += 1
		dmax = maxf(dmax, absf(float(v)))
	_check("shape delta is active past the gate (3 km ring: %d/24 nonzero, max %.2f m)" % [nz, dmax], nz >= 12 and dmax > 0.8)

	# ---- U: gully cut ------------------------------------------------------------
	print("[U] gully cut")
	var fh: float = TerrainGen.terrain_height_carved(d_g, seed_b)
	var f_raw: float = fh - TerrainGen.shape_delta(d_g, seed_b, fh, sea)
	var floor_delta: float = TerrainGen.shape_delta(d_g, seed_b, f_raw, sea)
	_check("gully floor carries a strong cut (delta %.2f m, gully mask %.2f)" % [floor_delta, w1.x], floor_delta < -0.8 and w1.x > 0.95)
	var axis_h: Array = []
	for s in [-14.0, 14.0]:
		var ad: Vector3 = _dir(GULLY_OFF + GULLY_AXIS * s)
		axis_h.append(TerrainGen.terrain_height_carved(ad, seed_b) - fh)
	_check("gully floor runs level along its axis (dh %.2f / %.2f m over 14 m)" % [float(axis_h[0]), float(axis_h[1])], absf(float(axis_h[0])) < 1.2 and absf(float(axis_h[1])) < 1.2)
	var bank_d: Vector3 = _dir(GULLY_OFF + GULLY_BANK * 14.0)
	var bank_rise: float = TerrainGen.terrain_height_carved(bank_d, seed_b) - fh
	var bank_w: Vector3 = TerrainGen.shape_weights(bank_d, seed_b)
	_check("gully bank rises above the floor (+%.2f m at 14 m) and thins the gully mask (%.2f -> %.2f)" % [bank_rise, w1.x, bank_w.x], bank_rise > 2.0 and bank_w.x < 0.95 and bank_w.x < w1.x - 0.1)

	# ---- R: ridge erosion on high ground ------------------------------------------
	print("[R] ridge erosion")
	# On high ground with neither gully cut nor outcrop bench, the delta is the
	# ridge term: the strongest crest weights lift, the eroded faces cut.
	var hi_best: float = -9.0
	var hi_delta: float = 0.0
	var lo_best: float = 9.0
	var lo_delta: float = 0.0
	var n_clean: int = 0
	for ai in range(48):
		for ring in [3600.0, 5200.0, 7200.0]:
			var az3: float = TAU * float(ai) / 48.0
			var d3: Vector3 = _dir(Vector3(0.0, cos(az3), sin(az3)) * ring)
			var w3: Vector3 = TerrainGen.shape_weights(d3, seed_b)
			if w3.z > 0.02 or w3.x > 0.25:
				continue
			n_clean += 1
			var dd3: float = TerrainGen.shape_delta(d3, seed_b, sea + 120.0, sea)
			if w3.y > hi_best:
				hi_best = w3.y
				hi_delta = dd3
			if w3.y < lo_best:
				lo_best = w3.y
				lo_delta = dd3
	_check("high ground (no gully, no outcrop: %d dirs) lifts crests (w=%.2f -> %.2f m) and cuts eroded faces (w=%.2f -> %.2f m)" % [n_clean, hi_best, hi_delta, lo_best, lo_delta], n_clean >= 8 and hi_best > 0.25 and hi_delta > 0.3 and lo_best < -0.15 and lo_delta < -0.3)

	# ---- O: rock outcrop patches -------------------------------------------------
	print("[O] rock outcrops")
	var od: Vector3 = _dir(OUTCROP_OFF)
	var ow: Vector3 = TerrainGen.shape_weights(od, seed_b)
	var oh: float = TerrainGen.terrain_height_carved(od, seed_b)
	var sk_steep: Dictionary = TerrainGen.splat_skin(od, seed_b, oh, 0.7)
	var sk_flat: Dictionary = TerrainGen.splat_skin(od, seed_b, oh, 0.0)
	var rock_steep: float = (sk_steep.splat as Color).b
	var rock_top: float = (sk_flat.splat as Color).b
	_check("outcrop patch is active at the outcrop site (mask %.2f, alt %.1f m)" % [ow.z, oh - sea], ow.z > 0.8)
	_check("outcrop breaks bare rock on the steep face (rock %.2f) and on the ridge top (rock %.2f)" % [rock_steep, rock_top], rock_steep > 0.6 and rock_top > 0.5)
	# the same steep ground outside any outcrop patch carries much less rock
	var plain_dir: Vector3 = Vector3.ZERO
	var plain_rock: float = 9.0
	for ai in range(24):
		for ring in [700.0, 1100.0, 2200.0, 3000.0]:
			var az4: float = TAU * float(ai) / 24.0
			var d4: Vector3 = _dir(Vector3(0.0, cos(az4), sin(az4)) * ring)
			if TerrainGen.shape_weights(d4, seed_b).z > 0.0:
				continue
			if d4.angle_to(od) * RADIUS < 600.0:
				continue
			var h4: float = TerrainGen.terrain_height_carved(d4, seed_b)
			if h4 - sea < 20.0 or h4 - sea > 120.0:
				continue
			var rk: float = (TerrainGen.splat_skin(d4, seed_b, h4, 0.7).splat as Color).b
			if rk < plain_rock:
				plain_rock = rk
				plain_dir = d4
	_check("steep ground outside an outcrop patch reads far less rock (%.2f vs %.2f)" % [plain_rock, rock_steep], plain_rock < 0.6 and plain_rock < rock_steep - 0.15)

	# ---- B: sandy beach strip ----------------------------------------------------
	print("[B] beach strip")
	var bd: Vector3 = _dir(BEACH_OFF)
	var bh: float = TerrainGen.terrain_height_carved(bd, seed_b)
	var b_above: float = bh - sea
	var coast_sand: float = (TerrainGen.splat_skin(bd, seed_b, bh, 0.04).splat as Color).a
	# The law itself: force a non-sand biome skin on the same shore sample so
	# only the T149 beach strip can put sand in the 0..1.4 m band.
	var gs_b = TerrainGen.ground_sample(bd, seed_b)
	gs_b.skin = Color(0.85, 0.15, 0.0, 0.0)
	var sk_b: Dictionary = TerrainGen.splat_skin_from(gs_b, seed_b, bh, 0.04)
	var sk_b_hi: Dictionary = TerrainGen.splat_skin_from(gs_b, seed_b, bh + 6.0, 0.04)
	var sk_b_steep: Dictionary = TerrainGen.splat_skin_from(gs_b, seed_b, bh, 0.6)
	var sand_lo: float = (sk_b.splat as Color).a
	var sand_hi: float = (sk_b_hi.splat as Color).a
	var sand_st: float = (sk_b_steep.splat as Color).a
	_check("beach site sits in the 0..%.1f m band above the sea (%.2f m) and the real coast reads sand (%.2f)" % [TerrainGen.BEACH_STRIP_M, b_above, coast_sand], b_above > -0.35 and b_above < TerrainGen.BEACH_STRIP_M and coast_sand > 0.85)
	_check("beach strip paints sand on low-slope ground in the band (%.2f) vs above the band (%.2f) and on steep ground (%.2f)" % [sand_lo, sand_hi, sand_st], sand_lo > 0.45 and sand_lo > sand_hi + 0.4 and sand_lo > sand_st + 0.3)

	# ---- V: stone slope in one river valley --------------------------------------
	print("[V] stone valley")
	var pick: Dictionary = TerrainGen.major_river_spec(seed_b)
	_check("a major-drop river valley exists (drop %.1f m, seg %d)" % [float(pick.get("drop", 0.0)), int(pick.get("seg", -1))], (not pick.is_empty()) and float(pick.get("drop", 0.0)) > 50.0)
	var vdir: Vector3 = Vector3.ZERO
	if not pick.is_empty():
		var path: PackedVector3Array = pick["spec"].path
		vdir = path[clampi(int(pick["seg"]), 0, path.size() - 1)]
	var sv_here: float = TerrainGen.river_stone_valley(vdir, seed_b) if vdir != Vector3.ZERO else 0.0
	_check("stone-valley mask is full at the major drop (%.2f)" % sv_here, sv_here > 0.95)
	var sv_far: float = 0.0
	var far_d: Vector3 = Vector3.ZERO
	for ai in range(16):
		var az5: float = TAU * float(ai) / 16.0
		var d5: Vector3 = _dir(Vector3(0.0, cos(az5), sin(az5)) * 7500.0)
		if TerrainGen.river_stone_valley(d5, seed_b) <= 0.0 and d5.angle_to(vdir) * RADIUS > 4000.0:
			far_d = d5
			break
		sv_far = maxf(sv_far, TerrainGen.river_stone_valley(d5, seed_b))
	_check("stone-valley mask is zero far from the valley (found far dir=%s)" % str(far_d != Vector3.ZERO), far_d != Vector3.ZERO)
	if vdir != Vector3.ZERO:
		var vh: float = TerrainGen.terrain_height_carved(vdir, seed_b)
		var sk_v: Dictionary = TerrainGen.splat_skin(vdir, seed_b, vh, 0.5)
		var rock_v: float = (sk_v.splat as Color).b
		var scree_v: float = (sk_v.splat2 as Vector2).y
		var sk_f: Dictionary = TerrainGen.splat_skin(far_d, seed_b, TerrainGen.terrain_height_carved(far_d, seed_b), 0.5) if far_d != Vector3.ZERO else sk_v
		var scree_f: float = (sk_f.splat2 as Vector2).y
		_check("valley banks read stone + scree (rock %.2f, scree %.2f vs %.2f far away)" % [rock_v, scree_v, scree_f], rock_v > 0.45 and scree_v > scree_f)

	# ---- W: waterfall site + ribbon ----------------------------------------------
	print("[W] waterfall")
	var cd: Vector3 = _dir(CLIFF_OFF)
	var t0: int = Time.get_ticks_msec()
	var site: Dictionary = TerrainGen.cliff_fall_site(cd, seed_b)
	var find_ms: int = Time.get_ticks_msec() - t0
	var site2: Dictionary = TerrainGen.cliff_fall_site(cd, seed_b)
	var find_ms2: int = Time.get_ticks_msec() - t0 - find_ms
	_check("cliff_fall_site finds the valley cliff face (drop %.2f m, %d points, top %.1f -> bottom %.1f m, %d ms)" % [float(site.get("drop", 0.0)), (site.get("points", []) as Array).size(), float(site.get("top_h", 0.0)), float(site.get("bottom_h", 0.0)), find_ms],
		(not site.is_empty()) and float(site.get("drop", 0.0)) >= TerrainGen.CLIFF_FALL_MIN_DROP and (site.get("points", []) as Array).size() >= 4 and float(site.get("top_h", 0.0)) > float(site.get("bottom_h", 0.0)) + 4.0)
	_check("fall site is memoized (second call %d ms) and equal" % find_ms2, find_ms2 < 60 and site2.get("drop", -1.0) == site.get("drop", -2.0))
	var arr: Array = TerrainGen.waterfall_ribbon_arrays(site, RADIUS) if not site.is_empty() else []
	if not arr.is_empty():
		var verts: PackedVector3Array = arr[0]
		var uvs: PackedVector2Array = arr[1]
		var norms: PackedVector3Array = arr[2]
		var idx: PackedInt32Array = arr[3]
		var np: int = (site.get("points", []) as Array).size()
		_check("ribbon arrays match the fall line (%d verts, %d uvs, %d norms, %d indices for %d points)" % [verts.size(), uvs.size(), norms.size(), idx.size(), np],
			verts.size() == np * 2 and uvs.size() == np * 2 and norms.size() == np * 2 and idx.size() == (np - 1) * 6)
		var rad_ok: bool = true
		var vmin: float = 1.0e9
		var vmax: float = -1.0e9
		for i in range(np):
			var v: Vector3 = verts[i * 2]
			var rlen: float = v.length() - float(site["points"][i]["h"])
			vmin = minf(vmin, rlen)
			vmax = maxf(vmax, rlen)
		rad_ok = vmin > RADIUS - 0.5 and vmax < RADIUS + 2.0
		_check("ribbon vertices ride above the wall (radius offset %.2f .. %.2f m over RADIUS)" % [vmin - RADIUS, vmax - RADIUS], rad_ok)
	else:
		_check("ribbon arrays non-empty", false)
	var none_spawn: Dictionary = TerrainGen.cliff_fall_site(_dir(SPAWN_OFF), seed_b)
	var none_hill: Dictionary = TerrainGen.cliff_fall_site(_dir(HILL_OFF), seed_b)
	_check("no fall at the flat spawn and hill anchors", none_spawn.is_empty() and none_hill.is_empty())
	var gc = GlobeClipmap.new()
	var info: Dictionary = gc.waterfall_info()
	_check("clipmap waterfall_info() is quiet before any recenter (keys=%d, has_node=%s)" % [info.size(), str(info.get("has_node", true))], info.has("site") and info.has("has_node") and info.has("tris") and not bool(info.get("has_node", true)))
	var gc_src: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_clipmap.gd")
	_check("clipmap wires the waterfall ribbon (shader preload, keep radius, ribbon node name, update hook)",
		gc_src.contains("WATERFALL_SHADER") and gc_src.contains("WATERFALL_KEEP_M") and gc_src.contains("WaterfallRibbon") and gc_src.contains("_maybe_update_waterfall()") and gc_src.contains("waterfall_info()"))

	# ---- H: shaders --------------------------------------------------------------
	print("[H] shaders")
	var sh_splat: Shader = load(SPLAT_PATH) as Shader
	var sh_water: Shader = load(WATER_PATH) as Shader
	var sh_rock: Shader = load(ROCK_PATH) as Shader
	var sh_fall: Shader = load(FALL_PATH) as Shader
	_check("all four shaders load (splat=%s water=%s rock=%s waterfall=%s)" % [str(sh_splat != null), str(sh_water != null), str(sh_rock != null), str(sh_fall != null)], sh_splat != null and sh_water != null and sh_rock != null and sh_fall != null)
	var sam_splat: int = _shader_sampler_uniforms(sh_splat) if sh_splat != null else -1
	var sam_water: int = _shader_sampler_uniforms(sh_water) if sh_water != null else -1
	var sam_rock: int = _shader_sampler_uniforms(sh_rock) if sh_rock != null else -1
	var sam_fall: int = _shader_sampler_uniforms(sh_fall) if sh_fall != null else -1
	_check("shaders stay WebGL2-safe (sampler uniforms: splat=%d water=%d [the weed bed] rock=%d waterfall=%d)" % [sam_splat, sam_water, sam_rock, sam_fall], sam_splat == 3 and sam_water == 1 and sam_rock == 0 and sam_fall == 0)
	var txt_splat: String = _shader_text(SPLAT_PATH)
	_check("terrain_splat carries the cliff strata + cracks, outcrop seam and beach strip",
		txt_splat.contains("u_cliff_cracks") and txt_splat.contains("bed_seam") and txt_splat.contains("crack_n") and txt_splat.contains("u_beach_strip") and txt_splat.contains("u_beach_strip_m"))
	var txt_rock: String = _shader_text(ROCK_PATH)
	_check("rock_detail carries grain, lichen spots and the wet dark base",
		txt_rock.contains("u_lichen_amount") and txt_rock.contains("u_local_wet_band") and txt_rock.contains("u_wet_darken") and txt_rock.contains("grain") and txt_rock.contains("u_grain_strength"))
	var txt_water: String = _shader_text(WATER_PATH)
	_check("still_water carries the deep falloff and light shafts",
		txt_water.contains("u_light_shafts") and txt_water.contains("u_shaft_color") and txt_water.contains("deep_col"))
	var txt_fall: String = _shader_text(FALL_PATH)
	_check("waterfall shader declares its own uniform block and no sampler text",
		txt_fall.contains("uniform ") and txt_fall.contains("u_fall_speed") and txt_fall.contains("u_foam_color") and not txt_fall.contains("sampler2D"))

	print("T149 RESULT pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
