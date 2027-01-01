## test_meadow_rocks_t146 -- round 19 look work: rocks, water and per-biome ground.
##
##   R  rock scatter law (density, biome/slope size, clusters, shallow-water
##      stones, determinism) and rock paint / wet base / lichen shader
##   W  water clarity law mirrored by still_water.gdshader, the 0.10 m sheet
##      line = the wading reed line, foam line, kelp band law, reed ripple
##      shader, and the real-provider lake chunk (kelp + ripples)
##   G  per-biome ground palette and the all-layer far blend in
##      terrain_splat.gdshader (no new sampler)
##   T  tier budgets (MEDIUM / HIGH raised toward the control count)
## Run: godot --headless --path . --script res://tests/test_meadow_rocks_t146.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const GrassCarpet = preload("res://core/world/grass_carpet.gd")
const QualityTier = preload("res://core/world/quality_tier.gd")
const WaterClarity = preload("res://core/world/water_clarity.gd")
const TerrainProvider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const GlobeClipmap = preload("res://scenes/worlds/globe_clipmap.gd")

const RADIUS: float = 20000.0
const LAKE_SHORE_WORLD := Vector3(-29.07, 1077.93, 0.0)
const SPLAT_PATH := "res://data/shaders/terrain_splat.gdshader"
const WATER_PATH := "res://data/shaders/still_water.gdshader"
const RIPPLE_PATH := "res://data/shaders/reed_ripple.gdshader"
const ROCK_SHADER_PATH := "res://data/shaders/rock_detail.gdshader"

var _pass: int = 0
var _fail: int = 0


class ProbeLayer extends PropLayer:
	var by_key: Dictionary = {}

	func _build_grass_batch(blades: Array, node: Node3D, key: int = -1) -> Node3D:
		if key >= 0:
			by_key[key] = blades.duplicate(true)
		return super._build_grass_batch(blades, node, key)


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS %s" % label)
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _make_layer(provider) -> ProbeLayer:
	var layer := ProbeLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(provider, RADIUS, parent, 6)
	# Pin the daily decorative salt (T0G2FQ-SYN-ZBSQH): the spawn-lake kelp
	# roll must not flip green/red at the UTC day boundary.
	layer._decor_salt = 0
	return layer


func _drain(layer, key: int, budget: float, guard_max: int = 8000) -> void:
	var guard: int = 0
	while layer._grass_jobs.has(key) and guard < guard_max:
		layer._grass_advance(budget)
		guard += 1


func _run() -> void:
	QualityTier.install(QualityTier.MEDIUM, {"grass": 0.7})
	_test_rock_law()
	_test_rock_paint()
	_test_water_law()
	_test_ground_mix()
	_test_tiers()
	await _test_lake_stream()
	_test_near_sheet()
	print("--- MEADOW ROCKS T146: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


# ---- R: rock scatter law ----------------------------------------------------


func _test_rock_law() -> void:
	var dens: Dictionary = TerrainGen.ROCK_FIELD_DENSITY_KM2
	_check("R1 density table raised: alpine %.0f, badlands %.0f, grassland %.0f, swamp %.0f /km2 (alpine > grassland > swamp, every row >= 25)" % [
		float(dens[TerrainGen.BiomeId.ALPINE]), float(dens[TerrainGen.BiomeId.BADLANDS]),
		float(dens[TerrainGen.BiomeId.GRASSLAND]), float(dens[TerrainGen.BiomeId.SWAMP])],
		float(dens[TerrainGen.BiomeId.ALPINE]) >= 150.0 and float(dens[TerrainGen.BiomeId.GRASSLAND]) >= 50.0
		and float(dens[TerrainGen.BiomeId.ALPINE]) > float(dens[TerrainGen.BiomeId.GRASSLAND])
		and float(dens[TerrainGen.BiomeId.GRASSLAND]) > float(dens[TerrainGen.BiomeId.SWAMP])
		and float(dens[TerrainGen.BiomeId.SWAMP]) >= 25.0 and dens.size() == 13)
	var sc: Dictionary = TerrainGen.ROCK_FIELD_BIOME_SCALE
	var sc_ok: bool = sc.size() == dens.size()
	var sc_min: float = 99.0
	var sc_max: float = 0.0
	for bid in dens.keys():
		if not sc.has(bid):
			sc_ok = false
			continue
		sc_min = minf(sc_min, float(sc[bid]))
		sc_max = maxf(sc_max, float(sc[bid]))
	_check("R2 every density biome has a size factor (%.2f .. %.2f); max reach %.2f covers the ceiling %.2f" % [
		sc_min, sc_max, TerrainGen.ROCK_FIELD_SCALE_MAX * sc_max * (1.0 + TerrainGen.ROCK_FIELD_SLOPE_SCALE), TerrainGen.ROCK_FIELD_SCALE_CEIL],
		sc_ok and sc_min >= 1.0 and sc_max >= 1.4
		and TerrainGen.ROCK_FIELD_SCALE_MAX * sc_max * (1.0 + TerrainGen.ROCK_FIELD_SLOPE_SCALE) <= TerrainGen.ROCK_FIELD_SCALE_CEIL + 0.001)
	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	var sea: float = TerrainGen.sea_level(seed_b)
	# Golden-spiral sweep: count stones, clusters (a stone with a neighbour
	# within the cluster radius), shallow-water stones and deeper-water leaks.
	var golden: float = 2.399963229728653
	var keys: Dictionary = {}
	for i in range(900):
		var y: float = 1.0 - 2.0 * (float(i) + 0.5) / 900.0
		var rad: float = sqrt(maxf(1.0 - y * y, 0.0))
		var th: float = golden * float(i)
		keys[PropChunk.chunk_for_dir(Vector3(cos(th) * rad, y, sin(th) * rad).normalized(), TerrainGen.ROCK_FIELD_DEPTH)] = true
	var stones: int = 0
	var chunks: int = 0
	var cluster_chunks: int = 0
	var shallow: int = 0
	var deep_leak: int = 0
	var scale_lo: float = 99.0
	var scale_hi: float = 0.0
	var cluster_rad: float = TerrainGen.ROCK_CLUSTER_RADIUS_M * 1.25
	for k in keys.keys():
		var specs: Array = TerrainGen.rock_field_specs(seed_b, k)
		if specs.is_empty():
			continue
		chunks += 1
		stones += specs.size()
		var has_cluster: bool = false
		for i in range(specs.size()):
			var s = specs[i]
			scale_lo = minf(scale_lo, float(s.scale))
			scale_hi = maxf(scale_hi, float(s.scale))
			var h: float = TerrainGen.terrain_height(s.dir, seed_b)
			var ws: float = TerrainGen.hydro_water_surface(s.dir, seed_b)
			if ws > -1.0e8 and ws > h:
				var d: float = ws - h
				if d > TerrainGen.ROCK_WATER_MAX_M + 0.001:
					deep_leak += 1
				else:
					shallow += 1
			if not has_cluster:
				for j in range(i + 1, specs.size()):
					if (specs[j].dir as Vector3).angle_to(s.dir) * TerrainGen.ROCK_FIELD_RADIUS <= cluster_rad:
						has_cluster = true
						break
		if has_cluster:
			cluster_chunks += 1
	_check("R3 sweep: %d stones in %d chunks (%.1f/chunk), %d chunks hold a cluster, scales %.2f..%.2f m radius" % [
		stones, chunks, float(stones) / maxf(float(chunks), 1.0), cluster_chunks,
		TerrainGen.ROCK_RADIUS * scale_lo, TerrainGen.ROCK_RADIUS * scale_hi],
		chunks > 50 and stones > chunks * 4 and cluster_chunks > 0 and cluster_chunks < chunks
		and scale_lo >= 0.35 and scale_hi > 2.2 and scale_hi <= TerrainGen.ROCK_FIELD_SCALE_CEIL + 0.01)
	_check("R4 shallow-water stones exist (%d in the sweep, no deeper than %.2f m), none leak into deeper water (%d)" % [
		shallow, TerrainGen.ROCK_WATER_MAX_M, deep_leak],
		shallow > 0 and deep_leak == 0)
	var a: Array = TerrainGen.rock_field_specs(seed_b, int(keys.keys()[0]))
	var b: Array = TerrainGen.rock_field_specs(seed_b, int(keys.keys()[0]))
	var same: bool = a.size() == b.size()
	for i in range(mini(a.size(), b.size())):
		if a[i].dir != b[i].dir or a[i].scale != b[i].scale:
			same = false
	_check("R5 clustered field is deterministic (%d specs on one chunk)" % a.size(), same and a.size() > 0)


# ---- R: rock paint, wet base, lichen shader ---------------------------------


func _test_rock_paint() -> void:
	var prov := TerrainProvider.new()
	var layer := _make_layer(prov)
	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	# Find a dry grassland stone, a dry alpine stone and a wet shore stone.
	var dry_g := Vector3.ZERO
	var dry_a := Vector3.ZERO
	for i in range(4000):
		var y: float = 1.0 - 2.0 * (float(i) + 0.5) / 4000.0
		var rad: float = sqrt(maxf(1.0 - y * y, 0.0))
		var th: float = 2.399963229728653 * float(i)
		var d := Vector3(cos(th) * rad, y, sin(th) * rad).normalized()
		var bid: int = prov.biome_id(d)
		if dry_g == Vector3.ZERO and bid == TerrainGen.BiomeId.GRASSLAND:
			dry_g = d
		if dry_a == Vector3.ZERO and bid == TerrainGen.BiomeId.ALPINE:
			dry_a = d
		if dry_g != Vector3.ZERO and dry_a != Vector3.ZERO:
			break
	var cg_dry: Color = layer._rock_color(dry_g, 9.0)
	var cg_wet: Color = layer._rock_color(dry_g, -0.20)
	var ca_dry: Color = layer._rock_color(dry_a, 9.0)
	var lum := func(c: Color) -> float: return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
	_check("R6 per-biome rock colour: dry grassland gold-grey (%.2f,%.2f,%.2f) warmer than alpine grey (%.2f,%.2f,%.2f); near water the stone darkens and turns mossier (lum %.3f -> %.3f, g/r %.2f -> %.2f)" % [
		cg_dry.r, cg_dry.g, cg_dry.b, ca_dry.r, ca_dry.g, ca_dry.b,
		float(lum.call(cg_dry)), float(lum.call(cg_wet)), cg_dry.g / maxf(cg_dry.r, 0.01), cg_wet.g / maxf(cg_wet.r, 0.01)],
		cg_dry.r > cg_dry.b + 0.04 and cg_dry.r > cg_wet.r and cg_dry.g > cg_wet.g
		and float(lum.call(cg_wet)) < float(lum.call(cg_dry)) - 0.04
		and cg_wet.g / maxf(cg_wet.r, 0.01) > cg_dry.g / maxf(cg_dry.r, 0.01) + 0.05
		and ca_dry.b > ca_dry.r and cg_dry.r > cg_dry.b)
	# Builder: custom data carries the local waterline and the wet flag.
	var node := Node3D.new()
	get_root().add_child(node)
	var rocks: Array = [
		{"dir": dry_g, "h": 5.0, "scale": 1.0, "yaw": 0.0, "face": 0, "water": 0.30, "shore_gap": -0.30},
		{"dir": dry_a, "h": 5.0, "scale": 1.0, "yaw": 0.0, "face": 0, "water": 0.0, "shore_gap": 9.0},
	]
	layer._build_rock_batch(rocks, node)
	var mmi: MultiMeshInstance3D = null
	for ch in node.get_children():
		if ch is MultiMeshInstance3D:
			mmi = ch
			break
	# (Headless Godot's dummy rendering server does not keep MultiMesh instance
	# buffers, so instance values cannot be read back here; the flags + meta +
	# the builder source tokens are checked instead.)
	var builder_src: String = FileAccess.get_file_as_string("res://core/world/prop_builders.gd")
	var ok_b: bool = mmi != null and mmi.multimesh != null and mmi.multimesh.use_custom_data \
		and int(mmi.get_meta("rock_count", 0)) == 2 and mmi.multimesh.mesh != null \
		and builder_src.contains("mm.set_instance_custom_data(i, Color(water - TerrainGen.ROCK_EMBED, 1.0 if water > 0.0 else 0.0, 0.0, 0.0))")
	_check("R7 rock batch: MultiMesh uses custom data, 2 rocks batched, wet stone writes waterline x = water - ROCK_EMBED and the wet flag", ok_b)
	var rsrc: String = FileAccess.get_file_as_string(ROCK_SHADER_PATH)
	var rsamplers: int = 0
	for line in rsrc.split("\n"):
		if line.strip_edges().begins_with("uniform sampler"):
			rsamplers += 1
	_check("R8 rock_detail.gdshader: local waterline wet base + lichen speckle, zero samplers (%d, procedural grain only)" % rsamplers,
		rsamplers == 0 and rsrc.contains("INSTANCE_CUSTOM") and rsrc.contains("u_local_wet_band")
		and rsrc.contains("u_lichen_amount") and rsrc.contains("lich_col") and not rsrc.contains("moss * 0.0"))


# ---- W: water clarity, kelp, ripples ----------------------------------------


func _test_water_law() -> void:
	_check("W1 sheet law: 0.05 m refused, 0.12 m draws, alpha rises from clear %.2f to deep %.2f, colour falls to teal/deep" % [
		WaterClarity.CLEAR_ALPHA, WaterClarity.DEEP_ALPHA],
		not WaterClarity.sheet_draws(0.05) and WaterClarity.sheet_draws(0.12)
		and WaterClarity.sheet_alpha(0.10) == 0.0
		and WaterClarity.sheet_alpha(0.12) < 0.25 and WaterClarity.sheet_alpha(0.90) < WaterClarity.sheet_alpha(1.8)
		and WaterClarity.sheet_alpha(4.0) > WaterClarity.sheet_alpha(2.0)
		and WaterClarity.sheet_color(Color(0.72, 0.82, 0.86), 0.15).b > WaterClarity.sheet_color(Color(0.72, 0.82, 0.86), 3.0).b
		and WaterClarity.sheet_alpha(0.30) <= 0.30)
	_check("W2 foam line: full at the waterline, zero past %.2f m, broken by the field" % (WaterClarity.FOAM_DEPTH_M * 1.30),
		WaterClarity.foam_band(0.0, 0.5) > 0.99 and WaterClarity.foam_band(0.35, 1.0) == 0.0
		and WaterClarity.foam_amount(0.02, 0.5, 0.8) > 0.2 and WaterClarity.foam_amount(0.02, 0.5, 0.1) == 0.0)
	_check("W3 kelp law: 0.6/1.0 m refused, 1.5 m in the bed (peak weight %.2f), 2.2 m thinning, 3.0 m refused" % WaterClarity.KELP_WEIGHT_PEAK,
		not WaterClarity.kelp_depth_ok(0.6) and not WaterClarity.kelp_depth_ok(1.0) and WaterClarity.kelp_depth_ok(1.5)
		and WaterClarity.kelp_depth_ok(2.2) and not WaterClarity.kelp_depth_ok(3.0)
		and WaterClarity.kelp_weight(1.5) > WaterClarity.kelp_weight(1.05)
		and WaterClarity.kelp_weight(1.5) > WaterClarity.kelp_weight(2.5) and WaterClarity.kelp_weight(1.5) >= 0.6)
	# Shader mirrors: parse + tokens.
	var wsh: Shader = load(WATER_PATH) as Shader
	var wnames: Array = []
	if wsh != null:
		for u in wsh.get_shader_uniform_list():
			wnames.append(str(u["name"]))
	var wsrc: String = FileAccess.get_file_as_string(WATER_PATH)
	var wsamp: int = 0
	for line in wsrc.split("\n"):
		if line.strip_edges().begins_with("uniform sampler"):
			wsamp += 1
	_check("W4 still_water.gdshader parses, one sampler (%d, the generated weed bed), mirrors the law uniforms and carries foam, ripple, sparkle, the underwater branch, refraction, caustics and the weed texture" % wsamp,
		wsh != null and wsamp == 1 and wnames.has("u_min_depth") and wnames.has("u_clear_depth") and wnames.has("u_deep_depth")
		and wnames.has("u_clear_alpha") and wnames.has("u_deep_alpha") and wnames.has("u_foam_depth_m")
		and wsrc.contains("uniform float u_min_depth : hint_range(0.02, 1.0) = 0.10;")
		and wsrc.contains("UV.x") and wsrc.contains("FRONT_FACING") and wsrc.contains("u_sparkle") and wsrc.contains("foam")
		and str(wsh.code).contains("v_depth = UV.x") and wnames.has("u_weed_uv") and wnames.has("u_weed_mix") and wnames.has("u_refract") and wnames.has("u_caustics") and wnames.has("u_caustic_tint") and wsrc.contains("weed_tex") and wsrc.contains("u_caustic_tint")
		and wnames.has("u_shallow_darken") and wnames.has("u_mud_tint") and wnames.has("u_mud_mix") and wnames.has("u_far_roughness") and wnames.has("u_far_specular") and wsrc.contains("v_cam_dist")
		and wnames.has("u_clean_shallow_darken") and wnames.has("u_clean_mud_mix") and wsrc.contains("v_murk = UV.y") and wsrc.contains("mud_mix = mix(u_clean_mud_mix, u_mud_mix, murk)")
		and wnames.has("u_clean_teal_tint") and wnames.has("u_clean_deep_tint") and wnames.has("u_clean_teal_mix") and wnames.has("u_clean_deep_mix") and wnames.has("u_clean_saturation") and wnames.has("u_clean_alpha_lift") and wsrc.contains("float bog = smoothstep(0.35, 0.95, murk)") and wsrc.contains("teal_lo = mix(0.06, u_clear_depth * 0.35, bog)") and wsrc.contains("u_clean_alpha_lift"))
	var rsh: Shader = load(RIPPLE_PATH) as Shader
	_check("W5 reed_ripple.gdshader parses (unshaded ring quad, zero samplers)", rsh != null and rsh.code.contains("shader_type spatial") and rsh.code.contains("unshaded") and rsh.code.contains("blend_mix"))
	# Clipmap: the sheet material is the shader and the 0.10 line = the reed line.
	var prov := TerrainProvider.new()
	var cm = GlobeClipmap.new()
	cm.radius = RADIUS
	cm.provider = prov
	var wmat: Material = cm._water_material()
	var is_sh: bool = wmat is ShaderMaterial and (wmat as ShaderMaterial).shader == wsh
	_check("W6 clipmap standing-water material is still_water.gdshader (u_min_depth %.2f = reed wade line %.2f = WATER_BEACH_MIN %.2f)" % [
		float((wmat as ShaderMaterial).get_shader_parameter("u_min_depth")) if is_sh else -1.0,
		GrassCarpet.REED_WADE_MIN_M, GlobeClipmap.WATER_BEACH_MIN],
		is_sh and is_equal_approx(float((wmat as ShaderMaterial).get_shader_parameter("u_min_depth")), GrassCarpet.REED_WADE_MIN_M)
		and is_equal_approx(GlobeClipmap.WATER_BEACH_MIN, WaterClarity.SHEET_MIN_DEPTH))
	# Kelp species law.
	_check("W7 kelp species law: 1.5 m standing water is kelp (weight %.2f), 0.5 m and 3.0 m and the sea refuse" % GrassCarpet.kelp_weight({"water_gap": -1.5, "sea_gap": 30.0}),
		GrassCarpet.kelp_ok({"water_gap": -1.5, "sea_gap": 30.0}) and not GrassCarpet.kelp_ok({"water_gap": -0.5, "sea_gap": 30.0})
		and not GrassCarpet.kelp_ok({"water_gap": -3.0, "sea_gap": 30.0}) and not GrassCarpet.kelp_ok({"water_gap": -1.5, "sea_gap": 0.0})
		and GrassCarpet.species_for({"water_gap": -1.5, "sea_gap": 30.0, "grass": 1.0}, 0.0) == GrassCarpet.SPECIES_KELP
		and GrassCarpet.CHILD_NAMES.has("GrassKelp") and GrassCarpet.CHILD_NAMES.has("GrassRipples"))

	# T0G06T-SYN-BGNAZ: the generated weed texture ships at 256 px and the
	# clipmap binds it into the water material.
	var murk_bog: float = prov.water_murk(TerrainGen.SWAMP_SITE_DIR)
	var murk_lake: float = prov.water_murk(Vector3(0.838169, 0.265135, 0.476630).normalized())
	_check("W6b water murk separates bog from clear lakes (bog %.2f, lake %.2f)" % [murk_bog, murk_lake],
		murk_bog >= 0.95 and murk_lake < 0.60 and murk_lake > 0.05)
	var weed: Texture2D = load("res://data/textures/kelp/weed.png") as Texture2D
	var weed_sz: Vector2 = weed.get_size() if weed != null else Vector2.ZERO
	var bound: bool = is_sh and (wmat as ShaderMaterial).get_shader_parameter("weed_tex") != null
	_check("W8 weed bed texture loads at %s and the clipmap binds it into the water material" % str(weed_sz),
		weed != null and weed_sz == Vector2(256, 256) and bound)


# ---- G: per-biome ground mix + all-layer far blend --------------------------


func _test_ground_mix() -> void:
	var src: String = FileAccess.get_file_as_string(SPLAT_PATH)
	var samplers: int = 0
	for line in src.split("\n"):
		if line.strip_edges().begins_with("uniform sampler"):
			samplers += 1
	_check("G1 terrain_splat.gdshader still has 3 samplers and exposes u_ground_mix", samplers == 3 and src.contains("uniform float u_ground_mix"))
	_check("G2 biome palette: dry savanna gold/olive lean, lush green near water, cold grey-green high ground (u_sea_radius altitude), warm gravel strip",
		src.contains("vec3 col_dry = albedo.rgb * vec3(1.12, 1.02, 0.74)") and src.contains("vec3 col_lush = albedo.rgb * vec3(0.84, 1.07, 0.82);")
		and src.contains("vec3 col_high = mix(vec3(dot(albedo.rgb") and src.contains("bm_high = smoothstep(75.0, 230.0, length(ppos) - u_sea_radius);")
		and src.contains("vec3 col_gravel = mix(vec3(dot(albedo.rgb") and src.contains("smoothstep(0.28, 0.70, bm_gr_dom)"))
	_check("G3 far blend covers non-grass layers (gravel + stone + earth weighted) and breaks its hand-over along the field (no band edge)",
		src.contains("float far_break = (_macro_tone(field_p / (u_tile_meters * 3.3) + vec2(13.7, 4.9)) - 0.5)")
		and src.contains("float w_gravel = w.a + w2.x;") and src.contains("float w_stone = w.b + w2.y;") and src.contains("float w_earth = w.g;")
		and src.contains("vec3 m_far = (m_grass * w_grass + m_gravel * w_gravel + m_stone * w_stone + m_earth * w_earth) / w_sum;")
		and src.contains("albedo.rgb = mix(albedo.rgb, m_far, far_k);")
		and not src.contains("float meadow_w = w.r * far_w"))
	var sh: Shader = load(SPLAT_PATH) as Shader
	_check("G4 terrain_splat.gdshader parses with the new palette block", sh != null)


# ---- T: tier budgets ---------------------------------------------------------


func _test_tiers() -> void:
	var med: Dictionary = GrassCarpet.tier_profile("medium")
	var high: Dictionary = GrassCarpet.tier_profile("high")
	var med_eff: float = float(med["sites_km2"]) * float(med["mult"])
	var high_eff: float = float(high["sites_km2"])
	_check("T1 tiers raised: MEDIUM %d sites/km2 x %.1f = %.0f (was 518k), cap %d (was 60k); HIGH %.0f (was 760k), cap %d (was 62k); per-chunk cap %d" % [
		int(med["sites_km2"]), float(med["mult"]), med_eff, int(med["cap"]), high_eff, int(high["cap"]), PropLayer.GRASS_PER_CHUNK_CAP],
		med_eff >= 750000.0 and med_eff <= 800000.0 and int(med["cap"]) >= 80000
		and high_eff >= 1100000.0 and high_eff <= 1200000.0 and int(high["cap"]) >= 86000
		and PropLayer.GRASS_PER_CHUNK_CAP >= int(high["cap"]) and PropLayer.GRASS_BUDGET_MS == 3.0)


# ---- W/T: real-provider lake chunk: kelp bed + reed ripples -----------------


func _test_lake_stream() -> void:
	var prov := TerrainProvider.new()
	if prov.grass_density(TerrainGen.BiomeId.GRASSLAND) <= 0.0:
		_check("lake streaming legs skipped: no world content in this mode (informational)", true)
		return
	var layer := _make_layer(prov)
	var dir: Vector3 = TerrainGen.SPAWN_CENTER
	var lake_dir: Vector3 = (TerrainGen.SPAWN_CENTER * RADIUS + LAKE_SHORE_WORLD).normalized()
	var lake_key: int = PropChunk.chunk_for_dir(lake_dir, 6)
	layer._grass_viewer = lake_dir
	var lake_node := Node3D.new()
	get_root().add_child(lake_node)
	layer._grass_enqueue(lake_key, lake_node)
	_drain(layer, lake_key, 50.0)
	var blades: Array = layer.by_key.get(lake_key, [])
	var reeds: Array = []
	var kelp: Array = []
	var ripples: int = 0
	var wade: int = 0
	var fringe: int = 0
	for b in blades:
		var spn: int = int(b.get("species", -1))
		if spn == GrassCarpet.SPECIES_REED:
			reeds.append(b)
		elif spn == GrassCarpet.SPECIES_KELP:
			kelp.append(b)
		if bool(b.get("ripple", false)):
			ripples += 1
			var g: Dictionary = prov.grass_ground(b["dir"])
			if GrassCarpet.wade_ok(g):
				wade += 1
				var dep: float = GrassCarpet.wade_depth(g)
				if dep <= 0.35:
					fringe += 1
	_check("T2 lake chunk: %d reeds, %d kelp clumps, %d ripple rings (%d on wading reeds, %d of them in the 0.10-0.35 m fringe that is now drawn water)" % [
		reeds.size(), kelp.size(), ripples, wade, fringe],
		kelp.size() >= 1 and ripples == wade and wade >= reeds.size() / 2 and fringe > 0)
	var kelp_ok: bool = true
	for b in kelp:
		var g: Dictionary = prov.grass_ground(b["dir"])
		var d: float = GrassCarpet.kelp_depth(g)
		if d <= 0.0 or float(g.get("sea_gap", 0.0)) <= 0.0:
			kelp_ok = false
			break
	_check("T3 every kelp clump stands in standing water deeper than the wade line (1.0-2.8 m)", kelp_ok)
	var nodes: Dictionary = layer._chunk_nodes.get(lake_key, {})
	var ok_nodes: bool = nodes.has("GrassKelp") and nodes.has("GrassRipples") and nodes.has("GrassReeds")
	if ok_nodes:
		ok_nodes = (nodes["GrassKelp"] as MultiMeshInstance3D).multimesh.instance_count == kelp.size() \
			and (nodes["GrassRipples"] as MultiMeshInstance3D).multimesh.instance_count == wade \
			and (nodes["GrassReeds"] as MultiMeshInstance3D).multimesh.instance_count == reeds.size() \
			and nodes["GrassRipples"].material_override != null \
			and (nodes["GrassRipples"] as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_check("T4 lake chunk builds GrassKelp (%d), GrassRipples (%d, shader material, no shadow) and GrassReeds (%d)" % [
		kelp.size(), wade, reeds.size()], ok_nodes)
	# Deep lake rim chunk (the spawn lake is a shallow pond, max 0.9 m deep; the
	# planet's deeper lakes carry the kelp bed on their 1.0-2.8 m rim).
	var rim_dir: Vector3 = (TerrainGen.SPAWN_CENTER * RADIUS + Vector3(-1288.2, -6941.5, 1297.9)).normalized()
	var rim_key: int = PropChunk.chunk_for_dir(rim_dir, 6)
	layer._grass_viewer = rim_dir
	var rim_node := Node3D.new()
	get_root().add_child(rim_node)
	layer._grass_enqueue(rim_key, rim_node)
	_drain(layer, rim_key, 50.0, 120)
	var rim_blades: Array = layer.by_key.get(rim_key, [])
	var rim_kelp: int = 0
	var rim_reeds: int = 0
	var rim_kelp_bad: int = 0
	var rim_d_lo: float = 99.0
	var rim_d_hi: float = 0.0
	for b in rim_blades:
		var spn: int = int(b.get("species", -1))
		if spn == GrassCarpet.SPECIES_KELP:
			var g: Dictionary = prov.grass_ground(b["dir"])
			var d: float = GrassCarpet.kelp_depth(g)
			if d <= 0.0:
				rim_kelp_bad += 1
			else:
				rim_kelp += 1
				rim_d_lo = minf(rim_d_lo, d)
				rim_d_hi = maxf(rim_d_hi, d)
		elif spn == GrassCarpet.SPECIES_REED:
			rim_reeds += 1
	var rim_nodes: Dictionary = layer._chunk_nodes.get(rim_key, {})
	_check("T5 deep lake rim chunk %d: %d kelp clumps (depth %.2f-%.2f m, %d bad), %d reeds, GrassKelp node %s" % [
		rim_key, rim_kelp, rim_d_lo if rim_kelp > 0 else 0.0, rim_d_hi, rim_kelp_bad, rim_reeds, str(rim_nodes.has("GrassKelp"))],
		rim_kelp >= 60 and rim_kelp_bad == 0 and rim_d_lo >= WaterClarity.KELP_MIN_DEPTH - 0.001
		and rim_d_hi <= WaterClarity.KELP_MAX_DEPTH + 0.001 and rim_nodes.has("GrassKelp"))


# ---- N: the near-field detail patch draws the standing-water sheet ----------


func _test_near_sheet() -> void:
	var prov := TerrainProvider.new()
	if prov.grass_density(TerrainGen.BiomeId.GRASSLAND) <= 0.0:
		_check("near-field sheet legs skipped: no world content in this mode (informational)", true)
		return
	var holder := Node3D.new()
	holder.name = "NearSheetHolder"
	get_root().add_child(holder)
	var cm = GlobeClipmap.new()
	cm.configure(RADIUS, 7.0, holder, prov, 0.52)
	cm.terrain_on = true
	var lake_dir: Vector3 = (TerrainGen.SPAWN_CENTER * RADIUS + LAKE_SHORE_WORLD).normalized()
	cm._last_player_dir = lake_dir
	cm.update(lake_dir * RADIUS)
	cm.build_all()
	var ai: int = cm._near_index if cm._near_index >= 0 else 0
	var pair: Array = cm._derive_detail_arrays(ai)
	var sheet: Array = pair[2] if pair.size() > 2 else []
	var sv = sheet[Mesh.ARRAY_VERTEX] if sheet.size() > Mesh.ARRAY_VERTEX else null
	var sverts: int = sv.size() if sv != null else 0
	_check("N1 the near detail patch around the lake derives a standing-water sheet (%d verts, %d tris)" % [sverts, sverts / 3],
		sverts >= 3)
	var uvs = sheet[Mesh.ARRAY_TEX_UV] if sheet.size() > Mesh.ARRAY_TEX_UV else null
	var cols = sheet[Mesh.ARRAY_COLOR] if sheet.size() > Mesh.ARRAY_COLOR else null
	var dmax: float = 0.0
	if uvs != null:
		for u in uvs:
			dmax = maxf(dmax, float(u.x))
	_check("N2 near-field sheet vertices carry the depth channel (UV.x max %.2f m) and the tint colour" % dmax,
		uvs != null and cols != null and dmax > 0.3)
	var sea_v = pair[1][Mesh.ARRAY_VERTEX] if pair.size() > 1 and pair[1].size() > Mesh.ARRAY_VERTEX else null
	var sea_tris: int = (sea_v.size() / 3) if sea_v != null else 0
	cm._install_mesh_sheet("detail", ai, pair[0], pair[1], sheet)
	var dmi: MeshInstance3D = cm._detail_meshes[ai]
	var mesh: ArrayMesh = dmi.mesh
	var want_surfaces: int = 1 + (1 if sea_tris > 0 else 0) + 1
	var s_idx: int = int(cm._detail_sheet_surface.get(ai, -1))
	var smat: Material = dmi.get_surface_override_material(s_idx) if s_idx >= 0 else null
	_check("N3 the installed detail mesh carries the sheet on surface %d (%d surfaces) with the still_water material" % [
		s_idx, mesh.get_surface_count() if mesh != null else 0],
		mesh != null and mesh.get_surface_count() == want_surfaces and s_idx == want_surfaces - 1
			and smat is ShaderMaterial and smat.has_meta("still_water"))
	cm._install_mesh_sheet("detail", ai, pair[0], pair[1], [])
	var mesh2: ArrayMesh = (cm._detail_meshes[ai] as MeshInstance3D).mesh
	_check("N4 installing the same detail patch without a sheet adds no sheet surface and clears the sheet index",
		mesh2.get_surface_count() == want_surfaces - 1 and int(cm._detail_sheet_surface.get(ai, -1)) == -1)
	holder.queue_free()
