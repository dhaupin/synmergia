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
	_check("gen law: SPLAT_SKIN toggle is law", _gen().SPLAT_SKIN)
	# THE SPLAT EXPORT (probed 2026-11-05: spawn reads GRASSLAND flat,
	# the spawn apron stays dry-green-pured, its steep faces rock).
	var spawn: Vector3 = _gen().SPAWN_CENTER.normalized()
	var seed_b: PackedByteArray = _gen().world_seed_bytes()
	var skin_d: Dictionary = _gen().splat_skin(spawn, seed_b, 10.0, 0.0)
	var splat: Color = skin_d["splat"]
	_check("splat_skin: spawn apron reads grass-dominant", splat.r > 0.6)
	_check("splat_skin: spawn apron snow-free (the dry boot law)", skin_d["aux"].x < 0.01)
	_check("splat_skin: full light (no dim leg at spawn)", skin_d["aux"].y > 0.99)
	_check("splat_skin: weights bounded in [0,1]",
		splat.r >= 0.0 and splat.r <= 1.0 and splat.g >= 0.0 and splat.g <= 1.0
		and splat.b >= 0.0 and splat.b <= 1.0 and splat.a >= 0.0 and splat.a <= 1.0)
	var skin_d2: Dictionary = _gen().splat_skin(spawn, seed_b, 10.0, 0.0)
	_check("splat_skin: deterministic (same input = same weights)",
		splat == skin_d2["splat"] and skin_d["aux"] == skin_d2["aux"])
	var steep_d: Dictionary = _gen().splat_skin(spawn, seed_b, 10.0, 0.9)
	_check("splat_skin: steep faces rock the weight", steep_d["splat"].b > 0.6)
	# The antipode of spawn is open ocean (probed 2026-11-05: its flat
	# reads pure sand): the bed sand skin + the dim wet law leg.
	var sea_d: Dictionary = _gen().splat_skin((-spawn).normalized(), seed_b, -40.0, 0.0)
	_check("splat_skin: the ocean bed reads sand", sea_d["splat"].a > 0.99)
	_check("splat_skin: under-shell faces dim (the wet law leg)", sea_d["aux"].y < 0.6)
	# THE CLIPMAP consults (text pins) -- the skin lane is the renderer's,
	# the splat derivation the provider's.
	var src := FileAccess.open("res://scenes/worlds/globe_clipmap.gd", FileAccess.READ).get_as_text()
	_check("clipmap: the skin lane reads the provider surface sample", src.contains("provider.surface_sample(dir)"))
	_check("clipmap: UV2 carries the aux channel", src.contains('st.set_uv2(v["aux"])'))
	_check("clipmap: the ring/cap mounts the splat shader material", src.contains("_skin_mat.shader = _skin_shader"))
	var prov_src := FileAccess.open("res://scenes/worlds/terrain_provider.gd", FileAccess.READ).get_as_text()
	_check("provider: the skin lane derives through TerrainGen.splat_skin_from", prov_src.contains("TerrainGen.splat_skin_from"))
	# THE SEVEN SKINS exist with normal maps and the shader samples all seven.
	var tex_dir := "res://data/textures/terrain/"
	var skin_slots: Array = ["grass", "dirt", "rock", "sand", "litter", "scree", "snow"]
	for t in skin_slots:
		var tex: Texture2D = load(tex_dir + t + ".png")
		_check("skin '%s' loads at 512px" % t, tex != null and tex.get_size() == Vector2(512, 512))
		var nrm: Texture2D = load(tex_dir + t + "_n.png")
		_check("skin '%s_n' normal map loads at 512px" % t, nrm != null and nrm.get_size() == Vector2(512, 512))
	var shader_src := FileAccess.open("res://data/shaders/terrain_splat.gdshader", FileAccess.READ).get_as_text()
	# WEBGL2 / GLES3 TEXTURE-UNIT LAW: Compatibility reserves 9 of WebGL2's 16
	# texture units for the scene, leaving 7 custom units. The seven albedo
	# layers and seven layer normals ride two Texture2DArrays, so the shader
	# spends 3 sampler units total (2 arrays + detail normal). A regression to
	# 15 separate sampler2D uniforms links on desktop Vulkan and draws the web
	# ground as a flat white fallback, so the unit budget is pinned here.
	_check("shader packs albedo layers into one Texture2DArray",
		shader_src.contains("uniform sampler2DArray tex_layers"))
	_check("shader packs layer normals into one Texture2DArray",
		shader_src.contains("uniform sampler2DArray tex_layers_n"))
	var layer_consts: Array = [["grass", "L_GRASS"], ["dirt", "L_DIRT"], ["rock", "L_ROCK"],
		["sand", "L_SAND"], ["litter", "L_LITTER"], ["scree", "L_SCREE"], ["snow", "L_SNOW"]]
	for pair in layer_consts:
		var slot_name: String = str(pair[0])
		var const_name: String = str(pair[1])
		_check("shader declares layer '%s' as %s" % [slot_name, const_name],
			shader_src.contains("const float %s" % const_name))
		_check("shader samples layer '%s' from tex_layers / tex_layers_n" % slot_name,
			shader_src.contains("tex_layers, %s" % const_name)
			and (shader_src.contains("vec3(luv, %s)" % const_name)
				or shader_src.contains("vec3(luv * 0.5, %s)" % const_name)))
	var sampler_decls: int = 0
	for line in shader_src.split("\n"):
		if line.strip_edges().begins_with("uniform sampler"):
			sampler_decls += 1
	_check("shader sampler units <= 7 (WebGL2 Compatibility budget), declared %d" % sampler_decls,
		sampler_decls <= 7)
	_check("clipmap builds the layer arrays (tex_layers, tex_layers_n) from the seven tiles",
		src.contains("_bind_skin_array(\"tex_layers\"") and src.contains("_bind_skin_array(\"tex_layers_n\""))
	_check("shader does not re-decide biomes (weights only from COLOR/UV/UV2/CUSTOM0)",
		shader_src.contains("vec4 w = COLOR;") and shader_src.contains("UV2.x") and shader_src.contains("UV2.y")
		and shader_src.contains("vec2 w2 = clamp(UV, 0.0, 1.0);") and shader_src.contains("v_tint = CUSTOM0;"))
	_check("shader: height-aware layer blend (albedo alpha height, u_height_blend)",
		shader_src.contains("uniform float u_height_blend") and shader_src.contains("float _hw(float weight, vec4 sample)")
		and shader_src.contains("_hw(w.r, grass)"))
	_check("shader: biome tint and wetness from CUSTOM0",
		shader_src.contains("uniform float u_biome_tint") and shader_src.contains("uniform float u_wet_darken")
		and shader_src.contains("albedo.rgb *= mix(vec3(1.0), tint_rgb, u_biome_tint);")
		and shader_src.contains("albedo.rgb *= 1.0 - u_wet_darken * wet;"))
	_check("shader: crag strata adds warm/cool mineral banding (u_strata_tint)",
		shader_src.contains("uniform float u_strata_tint") and shader_src.contains("vec3 strata_tone = mix(vec3(0.93, 0.98, 1.07), vec3(1.09, 1.01, 0.91), band);")
		and shader_src.contains("albedo.rgb *= mix(vec3(1.0), strata_tone, crag * u_strata_tint);"))
	_check("shader: snow sparkle is noise-based and distance-faded (u_snow_sparkle)",
		shader_src.contains("uniform float u_snow_sparkle") and shader_src.contains("float sparkle = smoothstep(0.78, 0.97, sparkle_a * 0.6 + sparkle_b * 0.4);")
		and shader_src.contains("albedo.rgb *= 1.0 + sparkle * snow_amt * u_snow_sparkle * snow_fade * 0.18;"))
	_check("shader: snow cover varies roughness and wetness lifts a soft sheen",
		shader_src.contains("uniform float u_wet_sheen") and shader_src.contains("float snow_rough = mix(0.88, 0.72, snow_amt)")
		and shader_src.contains("SPECULAR = clamp(0.2 + wet * u_wet_sheen * 0.45, 0.0, 0.75);"))
	_check("shader: layer normals are gated by u_layer_normals (HIGH tier only)",
		shader_src.contains("uniform float u_layer_normals") and shader_src.contains("if (u_layer_normals > 0.001"))
	_check("shader: WebGL2 safe (no depth/screen textures, no sampler arrays)",
		not shader_src.contains("DEPTH_TEXTURE") and not shader_src.contains("SCREEN_TEXTURE")
		and not shader_src.contains("hint_depth_texture") and not shader_src.contains("hint_screen_texture")
		and not shader_src.contains("sampler2D tex_grass["))
	_check("shader has no dead model-normal varying (slope is derived in the fragment)",
		not shader_src.contains("v_steep"))
	_check("shader projects PLANET-RELATIVE positions (u_planet_center: floating-origin safe)",
		shader_src.contains("uniform vec3 u_planet_center") and shader_src.contains("vec3 ppos = pos - u_planet_center")
		and shader_src.contains("vec3 wup = normalize(ppos)"))
	# PASS 3: that varying is latitude on the radial-normal clipmap, so the
	# shader derives the real slope from the view-space facet, and wall
	# projections ride the tangent frame instead of world-axis planes.
	_check("shader derives the real slope from the smooth vertex normal (no derivative noise)",
		shader_src.contains("varying vec3 v_world_normal;") \
			and shader_src.contains("v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);") \
			and shader_src.contains("vec3 n_view = normalize((VIEW_MATRIX * vec4(face_w, 0.0)).xyz);") \
			and not shader_src.contains("cross(dFdx(vpos), dFdy(vpos))"))
	_check("shader lights hills with the smooth slope normal instead of the radial up",
		shader_src.contains("vec3 face_w = normalize(v_world_normal);")
			and shader_src.contains("if (dot(face_w, wup) < 0.0)")
			and shader_src.contains("vec3 wn = normalize(mix(wup, face_lit, u_facet_normal));") && shader_src.contains("uniform float u_facet_normal"))
	_check("shader lifts far hill relief with distance for lighting (flat horizon band fix)",
		shader_src.contains("uniform float u_far_relief") \
			and shader_src.contains("float far_mix = smoothstep(u_detail_fade_m * 0.5, u_detail_fade_m * 4.0, length(vpos));") \
			and shader_src.contains("float far_lift = mix(1.0, u_far_relief, far_mix);") \
			and shader_src.contains("vec3 face_lit = normalize(wup * dot(face_w, wup) + (face_w - wup * dot(face_w, wup)) * far_lift);"))
	_check("shader self-shades far hill faces so ridges read through haze",
		shader_src.contains("float hill_form = clamp((1.0 - dot(face_lit, wup)) * 4.5, 0.0, 1.0);") \
			and shader_src.contains("albedo.rgb *= mix(1.0, 1.0 - 0.42 * hill_form, far_mix);"))
	_check("shader builds the view position camera-relative (no 20 km derivative stipple)",
		shader_src.contains("varying vec3 v_view_pos;") \
			and shader_src.contains("v_view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;") \
			and shader_src.contains("vec3 vpos = v_view_pos;") \
			and not shader_src.contains("vec3 vpos = (VIEW_MATRIX * vec4(pos, 1.0)).xyz;"))
	_check("clipmap bakes smooth area-weighted terrain normals in _install_mesh",
		src.contains("func _smooth_terrain_normals") and src.contains("var ga: Array = _smooth_terrain_normals(arrays)"))
	_check("shader wall projections ride the tangent frame (no degenerate world-axis side)",
		not shader_src.contains("pos.xy / u_tile_meters") and not shader_src.contains("pos.yz / u_tile_meters"))
	# THE DETAIL RELIEF (the world-reads-as-paper fix): the ground's normal
	# is bumped from the blended albedo's own gradient, so the pebbles and
	# tufts the skins DRAW finally catch light.
	_check("shader: detail relief is declared (u_detail_bump)",
		shader_src.contains("uniform float u_detail_bump"))
	_check("shader: relief is a screen-space bump of the blended albedo",
		shader_src.contains("dFdx(vpos)") and shader_src.contains("NORMAL = normalize(abs(det) * NORMAL"))
	_check("shader: relief fades with distance (no horizon noise)",
		shader_src.contains("u_detail_fade_m"))
	# The uniform list only exists if the shader PARSED: this is the cheapest
	# compile gate a headless host has (a syntax error empties the list).
	var shader_res: Shader = load("res://data/shaders/terrain_splat.gdshader")
	var uniform_names: Array = []
	if shader_res != null:
		for u in shader_res.get_shader_uniform_list():
			uniform_names.append(u["name"])
	_check("shader: parses and exposes u_detail_bump", uniform_names.has("u_detail_bump"))
	_check("clipmap: binds the relief strength from the quality tier",
		src.contains('set_shader_parameter("u_detail_bump"') and src.contains("QualityTierRef"))
	_check("clipmap: binds the planet centre for floating-origin shifts",
		src.contains('set_shader_parameter("u_planet_center"') and src.contains("func set_planet_center("))
	_check("clipmap: binds the mid/far detail uniforms from the quality tier",
		src.contains('set_shader_parameter("u_patch_tone"') and src.contains('set_shader_parameter("u_crag_strata"'))
	# THE AAA SKIN CONTRACT (labs/prd-terrain-aaa.md 3.1/3.4): the clipmap
	# binds the new layer textures, the skin tier uniforms, and writes the
	# litter/scree weights (UV) and the biome tint (CUSTOM0).
	_check("shader: parses and exposes the strata/snow/wet polish uniforms",
		uniform_names.has("u_strata_tint") and uniform_names.has("u_snow_sparkle") and uniform_names.has("u_wet_sheen"))
	_check("shader: parses and exposes the AAA skin uniforms",
		uniform_names.has("u_layer_normals") and uniform_names.has("u_biome_tint")
		and uniform_names.has("u_wet_darken") and uniform_names.has("u_height_blend")
		and uniform_names.has("tex_layers") and uniform_names.has("tex_layers_n"))
	_check("clipmap: binds the AAA layer textures (litter, scree, layer normals)",
		src.contains('"litter"') and src.contains('"scree"') and src.contains('"_n"'))
	_check("clipmap: binds the skin tier uniforms (u_layer_normals, u_biome_tint)",
		src.contains('set_shader_parameter("u_layer_normals"') and src.contains('set_shader_parameter("u_biome_tint"'))
	# ANTI-TILING (the mid-distance mottling fix): a 90-degree rotation is
	# lattice-preserving, so every layer now breaks its tile with a rotation
	# off the lattice axes, its own offset and scale multiple, rock walls ride
	# the same break (no raw single-phase wall fetch), and the slow colour
	# fields ride a rotated non-integer tile multiple. No new sampler slots.
	_check("shader: anti-tiling second sample is rotated off the lattice (no 90-degree-only break)",
		not shader_src.contains("texture(tex, vec2(-uv.y, uv.x) / u_macro_scale")
		and shader_src.contains("const mat2 ROT_GRASS") and shader_src.contains("const mat2 ROT_ROCK")
		and shader_src.contains("vec2 wuv = rot * uv / (u_macro_scale * scale_mul) + off;"))
	_check("shader: every layer uses its own anti-tiling frame (distinct rotations and offsets)",
		shader_src.contains("ROT_GRASS, vec2(") and shader_src.contains("ROT_DIRT, vec2(")
		and shader_src.contains("ROT_SAND, vec2(") and shader_src.contains("ROT_LITTER, vec2(")
		and shader_src.contains("ROT_SCREE, vec2(") and shader_src.contains("ROT_SNOW, vec2(")
		and shader_src.contains("ROT_ROCK, vec2("))
	_check("shader: rock walls ride the anti-tiling break too (no raw wall sample)",
		not shader_src.contains("mix(texture(tex, wall_a / u_tile_meters), texture(tex, wall_b / u_tile_meters)")
		and shader_src.contains("vec4 _tri(sampler2DArray tex, float layer, vec2 ground, vec2 wall_a, vec2 wall_b, float wall_mix, float oxy, mat2 rot, vec2 off, float scale_mul, float wphase)"))
	_check("shader: macro weight is a near-constant weight, not a noisy base/wide switch",
		shader_src.contains("float wmix = clamp(u_macro_mix * (0.82 + 0.2 * wphase), 0.0, 0.85);")
		and not shader_src.contains("_layer_phase"))
	_check("shader: slow colour fields ride a rotated frame and non-integer tile multiples",
		shader_src.contains("const mat2 ROT_FIELD") and shader_src.contains("vec2 field_p = ROT_FIELD * ground;")
		and shader_src.contains("u_tile_meters * 13.7") and shader_src.contains("u_tile_meters * 4.3")
		and not shader_src.contains("u_tile_meters * 15.0") and not shader_src.contains("u_tile_meters * 5.5"))
	_check("shader: anti-tiling uniforms stay live (u_macro_mix, u_macro_scale, u_macro_tone, u_patch_tone)",
		uniform_names.has("u_macro_mix") and uniform_names.has("u_macro_scale")
		and uniform_names.has("u_macro_tone") and uniform_names.has("u_patch_tone"))
	_check("shader: anti-tiling adds no sampler slots (WebGL2 bounded)",
		not shader_src.contains("sampler2D tex_grass[") and not shader_src.contains("sampler2D tex_wide"))
	_check("clipmap: writes litter/scree weights in UV and the biome tint in CUSTOM0",
		src.contains("set_uv(Vector2(") and src.contains("set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)")
		and src.contains("set_custom(0, "))
	# LIVE: the skin material the clipmap builds binds the uniforms the shader reads.
	var CM = load("res://scenes/worlds/globe_clipmap.gd")
	var cm = CM.new()
	cm.radius = 20000.0
	cm.provider = load("res://scenes/worlds/terrain_provider.gd").new()
	var mat: ShaderMaterial = cm._skin_material()
	var pc_v = mat.get_shader_parameter("u_planet_center") if mat != null else null
	_check("clipmap skin material binds u_planet_center (default zero)",
		pc_v != null and (pc_v as Vector3).is_equal_approx(Vector3.ZERO))
	cm.set_planet_center(Vector3(1.0, 2.0, 3.0))
	pc_v = mat.get_shader_parameter("u_planet_center") if mat != null else null
	_check("clipmap set_planet_center rebinds the shader uniform",
		pc_v != null and (pc_v as Vector3).is_equal_approx(Vector3(1.0, 2.0, 3.0)))
	var pt_v = mat.get_shader_parameter("u_patch_tone") if mat != null else null
	var cs_v = mat.get_shader_parameter("u_crag_strata") if mat != null else null
	_check("clipmap skin material binds u_patch_tone and u_crag_strata (tier values, not null)",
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
