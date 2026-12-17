## Terrain skin spike receipt (the texture round, Buffy)
## THE SPIKE ROUND's pins: five tileable procedural skins + the splat
## shader + the splat_skin law exports. The HONEST LEDGER is the law's
## own header: the color law is byte-untouched; the micro-tones (tuft
## sparkle, macro polish, tint wobble, crag strata/fracture dimming)
## stay COLOR-lane only -- the skins carry their own grain. Quixel
## scans slot into the same five texture slots when claimed.
extends SceneTree

var _ok := true
var _pass_count := 0


func _init() -> void:
	# THE LAW TOGGLE
	_ok = _check("gen law: SPLAT_SKIN toggle is law", _gen().SPLAT_SKIN)
	# THE SPLAT EXPORT (probed 2026-11-05: spawn reads GRASSLAND flat,
	# the spawn apron stays dry-green-pured, its steep faces rock).
	var spawn: Vector3 = _gen().SPAWN_CENTER.normalized()
	var seed_b: PackedByteArray = _gen().world_seed_bytes()
	var skin_d: Dictionary = _gen().splat_skin(spawn, seed_b, 10.0, 0.0)
	var splat: Color = skin_d["splat"]
	_ok = _check("splat_skin: spawn apron reads grass-dominant", splat.r > 0.6)
	_ok = _check("splat_skin: spawn apron snow-free (the dry boot law)", skin_d["aux"].x < 0.01)
	_ok = _check("splat_skin: full light (no dim leg at spawn)", skin_d["aux"].y > 0.99)
	_ok = _check("splat_skin: weights bounded in [0,1]",
		splat.r >= 0.0 and splat.r <= 1.0 and splat.g >= 0.0 and splat.g <= 1.0
		and splat.b >= 0.0 and splat.b <= 1.0 and splat.a >= 0.0 and splat.a <= 1.0)
	var skin_d2: Dictionary = _gen().splat_skin(spawn, seed_b, 10.0, 0.0)
	_ok = _check("splat_skin: deterministic (same input = same weights)",
		splat == skin_d2["splat"] and skin_d["aux"] == skin_d2["aux"])
	var steep_d: Dictionary = _gen().splat_skin(spawn, seed_b, 10.0, 0.9)
	_ok = _check("splat_skin: steep faces rock the weight", steep_d["splat"].b > 0.6)
	# The antipode of spawn is open ocean (probed 2026-11-05: its flat
	# reads pure sand): the bed sand skin + the dim wet law leg.
	var sea_d: Dictionary = _gen().splat_skin((-spawn).normalized(), seed_b, -40.0, 0.0)
	_ok = _check("splat_skin: the ocean bed reads sand", sea_d["splat"].a > 0.99)
	_ok = _check("splat_skin: under-shell faces dim (the wet law leg)", sea_d["aux"].y < 0.6)
	# THE CLIPMAP consults (text pins) -- the skin lane is the renderer's,
	# the splat derivation the provider's.
	var src := FileAccess.open("res://scenes/worlds/globe_clipmap.gd", FileAccess.READ).get_as_text()
	_ok = _check("clipmap: the skin lane reads the provider surface sample", src.contains("provider.surface_sample(dir)"))
	_ok = _check("clipmap: UV2 carries the aux channel", src.contains('st.set_uv2(v["aux"])'))
	_ok = _check("clipmap: the ring/cap mounts the splat shader material", src.contains("_skin_mat.shader = _skin_shader"))
	var prov_src := FileAccess.open("res://scenes/worlds/terrain_provider.gd", FileAccess.READ).get_as_text()
	_ok = _check("provider: the skin lane derives through TerrainGen.splat_skin_from", prov_src.contains("TerrainGen.splat_skin_from"))
	# THE FIVE SKINS exist and the shader samples all five.
	var tex_dir := "res://data/textures/terrain/"
	for t in ["grass", "dirt", "rock", "sand", "snow"]:
		var tex: Texture2D = load(tex_dir + t + ".png")
		_ok = _check("skin '%s' loads at 256px" % t, tex != null and tex.get_size() == Vector2(256, 256))
	var shader_src := FileAccess.open("res://data/shaders/terrain_splat.gdshader", FileAccess.READ).get_as_text()
	for t in ["tex_grass", "tex_dirt", "tex_rock", "tex_sand", "tex_snow"]:
		_ok = _check("shader samples '%s'" % t, shader_src.contains(t))
	_ok = _check("shader does not re-decide biomes (weights only from COLOR/UV2)",
		shader_src.contains("vec4 w = COLOR;") and shader_src.contains("UV2.x") and shader_src.contains("UV2.y"))
	_ok = _check("shader has no dead model-normal varying (slope is derived in the fragment)",
		not shader_src.contains("v_steep"))
	_ok = _check("shader projects PLANET-RELATIVE positions (u_planet_center: floating-origin safe)",
		shader_src.contains("uniform vec3 u_planet_center") and shader_src.contains("vec3 ppos = pos - u_planet_center")
		and shader_src.contains("vec3 wup = normalize(ppos)"))
	# PASS 3: that varying is latitude on the radial-normal clipmap, so the
	# shader derives the real slope from the view-space facet, and wall
	# projections ride the tangent frame instead of world-axis planes.
	_ok = _check("shader derives the real slope from the view-space facet (the vertex normal is radial)",
		shader_src.contains("cross(dFdx(vpos), dFdy(vpos))") \
			and shader_src.contains("float slope = clamp(1.0 - abs(dot(n_view, up_view))"))
	_ok = _check("shader wall projections ride the tangent frame (no degenerate world-axis side)",
		not shader_src.contains("pos.xy / u_tile_meters") and not shader_src.contains("pos.yz / u_tile_meters"))
	# THE DETAIL RELIEF (the world-reads-as-paper fix): the ground's normal
	# is bumped from the blended albedo's own gradient, so the pebbles and
	# tufts the skins DRAW finally catch light.
	_ok = _check("shader: detail relief is declared (u_detail_bump)",
		shader_src.contains("uniform float u_detail_bump"))
	_ok = _check("shader: relief is a screen-space bump of the blended albedo",
		shader_src.contains("dFdx(vpos)") and shader_src.contains("NORMAL = normalize(abs(det) * NORMAL"))
	_ok = _check("shader: relief fades with distance (no horizon noise)",
		shader_src.contains("u_detail_fade_m"))
	# The uniform list only exists if the shader PARSED: this is the cheapest
	# compile gate a headless host has (a syntax error empties the list).
	var shader_res: Shader = load("res://data/shaders/terrain_splat.gdshader")
	var uniform_names: Array = []
	if shader_res != null:
		for u in shader_res.get_shader_uniform_list():
			uniform_names.append(u["name"])
	_ok = _check("shader: parses and exposes u_detail_bump", uniform_names.has("u_detail_bump"))
	_ok = _check("clipmap: binds the relief strength from the quality tier",
		src.contains('set_shader_parameter("u_detail_bump"') and src.contains("QualityTierRef"))
	_ok = _check("clipmap: binds the planet centre for floating-origin shifts",
		src.contains('set_shader_parameter("u_planet_center"') and src.contains("func set_planet_center("))
	_ok = _check("clipmap: binds the mid/far detail uniforms from the quality tier",
		src.contains('set_shader_parameter("u_patch_tone"') and src.contains('set_shader_parameter("u_crag_strata"'))
	# LIVE: the skin material the clipmap builds binds the uniforms the shader reads.
	var CM = load("res://scenes/worlds/globe_clipmap.gd")
	var cm = CM.new()
	cm.radius = 20000.0
	cm.provider = load("res://scenes/worlds/terrain_provider.gd").new()
	var mat: ShaderMaterial = cm._skin_material()
	var pc_v = mat.get_shader_parameter("u_planet_center") if mat != null else null
	_ok = _check("clipmap skin material binds u_planet_center (default zero)",
		pc_v != null and (pc_v as Vector3).is_equal_approx(Vector3.ZERO))
	cm.set_planet_center(Vector3(1.0, 2.0, 3.0))
	pc_v = mat.get_shader_parameter("u_planet_center") if mat != null else null
	_ok = _check("clipmap set_planet_center rebinds the shader uniform",
		pc_v != null and (pc_v as Vector3).is_equal_approx(Vector3(1.0, 2.0, 3.0)))
	var pt_v = mat.get_shader_parameter("u_patch_tone") if mat != null else null
	var cs_v = mat.get_shader_parameter("u_crag_strata") if mat != null else null
	_ok = _check("clipmap skin material binds u_patch_tone and u_crag_strata (tier values, not null)",
		pt_v != null and cs_v != null and float(pt_v) >= 0.0 and float(cs_v) >= 0.0)

	print("")
	print("=== TERRAIN SKIN SPIKE: %d checks, %s ===" % [_pass_count, "ALL GREEN" if _ok else "FAILURES ABOVE"])
	quit(0 if _ok else 1)


func _check(what: String, cond: bool) -> bool:
	if cond:
		_pass_count += 1
		print("PASSED: %s" % what)
	else:
		_ok = false
		print("FAILED: %s" % what)
	return cond


func _gen() -> GDScript:
	return load("res://scenes/worlds/terrain_gen.gd")
