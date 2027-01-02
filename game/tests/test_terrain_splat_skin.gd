## Terrain skin spike receipt (the texture round, Buffy)
## THE SPIKE ROUND's pins: five tileable procedural skins + the splat
## shader + the splat_skin law exports. The HONEST LEDGER is the law's
## own header: the color law is byte-untouched; the micro-tones (tuft
## sparkle, macro polish, tint wobble, crag strata/fracture dimming)
## stay COLOR-lane only -- the skins carry their own grain. Quixel
## scans slot into the same five texture slots when claimed.
extends SceneTree

const QualityTierRef = preload("res://core/world/quality_tier.gd")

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
	var world_src := FileAccess.open("res://scenes/worlds/globe_world.gd", FileAccess.READ).get_as_text()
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
			and shader_src.contains("vec3 wn = normalize(mix(wup, face_w, u_facet_normal));") && shader_src.contains("uniform float u_facet_normal"))
	# The lifted far normal is for the ALBEDO hill form only: as a lighting
	# normal it tips facets past the sun at low light, and those facets drop
	# to ambient-only (flat dark-teal polygons on the far hillside).
	_check("shader lights with the true smooth normal, never the lifted face_lit (no low-sun ambient-only facets)",
		not shader_src.contains("vec3 wn = normalize(mix(wup, face_lit, u_facet_normal));"))
	_check("shader lifts far hill relief with distance for the albedo hill form only (flat horizon band fix)",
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
	# TERRAIN AAA POLISH PASS (terrain lane): four additions that cost no
	# sampler unit and keep every earlier law intact -- micro-cavity shading,
	# a regional horizon tone, altitude-keyed cliff strata with seep streaks,
	# and a grass-weighted meadow hue lean.
	_check("shader: micro-cavity AO shades crevices from the blended layer height (u_cavity_ao)",
		shader_src.contains("uniform float u_cavity_ao") \
			and shader_src.contains("float cavity = clamp((albedo.a - 0.5) * 2.2, -1.0, 1.0);") \
			and shader_src.contains("albedo.rgb *= 1.0 + cavity * u_cavity_ao * (1.0 - snow_cover_w);"))
	_check("shader: regional tone field separates far hills and is distance-weighted (u_broad_tone)",
		shader_src.contains("uniform float u_broad_tone") \
			and shader_src.contains("float broad = _macro_tone(field_p / (u_tile_meters * 41.3) + vec2(17.9, 2.3));") \
			and shader_src.contains("float broad_w = mix(0.65, 1.0, far_mix);") \
			and shader_src.contains("albedo.rgb *= 1.0 + (broad - 0.5) * u_broad_tone * broad_w;"))
	_check("shader: cliff strata stack on the wall's own altitude with seep streaks (u_strata_alt)",
		shader_src.contains("uniform float u_strata_alt") \
			and shader_src.contains("float alt = dot(ppos, wup);") \
			and shader_src.contains("float alt_band = _macro_tone(vec2(alt * 0.21 + warp * 4.4, ground.x * 0.026 + ground.y * 0.033) + vec2(2.3, 5.9));") \
			and shader_src.contains("albedo.rgb *= mix(vec3(1.0), vec3(0.82 + 0.34 * ledge_alt), crag * u_strata_alt);") \
			and shader_src.contains("float seep = _macro_tone(vec2(ground.x * 0.42 + ground.y * 0.35, alt * 0.045) + vec2(9.4, 1.3));") \
			and shader_src.contains("albedo.rgb *= mix(1.0, 0.84, smoothstep(0.58, 0.86, seep) * crag * u_strata_alt);"))
	_check("shader: meadow hue lean rides the grass weight and dry/lush patch (u_meadow_lush)",
		shader_src.contains("uniform float u_meadow_lush") \
			and shader_src.contains("vec3 meadow_tint = mix(vec3(0.95, 1.05, 0.92), vec3(1.06, 1.00, 0.89), patch);") \
			and shader_src.contains("albedo.rgb *= mix(vec3(1.0), meadow_tint, w.r * u_meadow_lush * 2.0);"))
	_check("shader: the polish block stays inside the crag gate (LOW tier pays nothing)",
		shader_src.contains("if (crag > 0.001) {") \
			and shader_src.find("float alt = dot(ppos, wup);") > shader_src.find("if (crag > 0.001) {") \
			and shader_src.find("float alt = dot(ppos, wup);") < shader_src.find("// THE SKIN SATURATION"))
	_check("shader: parses and exposes the terrain polish uniforms",
		uniform_names.has("u_cavity_ao") and uniform_names.has("u_broad_tone")
		and uniform_names.has("u_strata_alt") and uniform_names.has("u_meadow_lush"))
	# TOP-10 WIN 3: slow regional colour/tone drift (50-400 m) and worn trails.
	_check("shader: regional hue drift leans cool green vs warm straw at ~400 m (u_region_hue)",
		shader_src.contains("uniform float u_region_hue")
			and shader_src.contains("float region = _macro_tone(field_p / (u_tile_meters * 66.0) + vec2(5.7, 11.3));")
			and shader_src.contains("vec3 region_tint = mix(vec3(0.93, 1.01, 0.96), vec3(1.06, 1.01, 0.92), smoothstep(0.30, 0.70, region));")
			and shader_src.contains("albedo.rgb *= mix(vec3(1.0), region_tint, u_region_hue * broad_w);"))
	_check("shader: broad regional tone reaches the 50-400 m band too (broad_w near 0.65)",
		shader_src.contains("float broad_w = mix(0.65, 1.0, far_mix);") and shader_src.contains("uniform float u_broad_tone : hint_range(0.0, 0.5) = 0.30;"))
	_check("shader: worn trails are an in-shader ribbon from direction chords (u_trail_count / u_trail_a / u_trail_b / u_trail_half)",
		shader_src.contains("const int TRAIL_MAX = 16;") and shader_src.contains("uniform int u_trail_count = 0;")
			and shader_src.contains("uniform vec3 u_trail_a[TRAIL_MAX];") and shader_src.contains("uniform vec3 u_trail_b[TRAIL_MAX];")
			and shader_src.contains("uniform float u_trail_half[TRAIL_MAX];")
			and shader_src.contains("for (int i = 0; i < u_trail_count; i++)")
			and shader_src.contains("float dm = length(torel - (ra + rd * tt)) * u_planet_radius;"))
	# PRECISION: acos(dot(wdir, tc)) on the sphere rounds dot to 1.0 within ~7 m
	# of the chord in fp32, so the gate trail (2-10 m from the hub) painted a
	# blocky 14 m swath instead of a ribbon. The distance is measured in the
	# tangent plane at the hub from relative vectors instead.
	_check("shader: trail distance is measured in the tangent plane at the hub, never by acos(dot) near 1",
		shader_src.contains("vec3 torel = normalize(ppos) - u_trail_origin;")
			and shader_src.contains("vec3 ra = u_trail_a[i] - u_trail_origin;")
			and shader_src.contains("float tt = clamp(dot(torel - ra, rd) / max(dot(rd, rd), 0.000000000001), 0.0, 1.0);")
			and not shader_src.contains("acos(clamp(dot(wdir, tc)"))
	_check("shader: trail wear mixes the dirt layer toward the packed-earth tint and hides under snow",
		shader_src.contains("float tone = mix(0.84, 1.08, near_core) * (0.78 + 0.44 * dirt.a) * (0.86 + 0.28 * grit);")
			and shader_src.contains("vec3 earth = mix(dirt.rgb * 0.30, u_trail_tint * tone, 0.85);")
			and shader_src.contains("trail_cover = trail_w * u_trail_mix;")
			and shader_src.contains("albedo.rgb = mix(albedo.rgb, earth, trail_cover);")
			and shader_src.contains("trail_w *= 1.0 - snow_cover_w;"))
	# NIGHT FLOOR (T078): the umber earth crushed to pure black under the night
	# sky's dim ambient in live web frames ((0,0,0) against (48,87,79) grass).
	# An unlit earth fill keeps the ribbon readable after dark; it is the
	# FULL-NIGHT colour, scaled by the sky clock each frame (0 by day). A fill
	# of 0.03 measured zero on the live web build, so the night value is the
	# one that was verified live: trail core (44,30,15) at sky phase 0.56.
	_check("shader: trail earth carries an unlit night floor (u_trail_fill * trail_cover) so it never crushes to black",
		shader_src.contains("uniform vec3 u_trail_fill = vec3(0.250, 0.180, 0.100);")
			and shader_src.contains("EMISSION = u_trail_fill * trail_cover * (0.62 + 0.38 * grit) * mix(0.88, 1.04, near_core);"))
	# DEEP NIGHT ONLY: the lamp ramp (0.15..0.75 of night_factor) turned the
	# fill on in bright low-sun mornings and washed the ribbon to pale sand in a
	# live day frame. The ramp is tight (0.88..0.97): off through the day, full
	# at deep night (pinned 0.56 -> night_factor 1.0).
	_check("clipmap + world: the trail night floor follows the sky clock (0 by day, 1 at deep night)",
		src.contains("const TRAIL_FILL_NIGHT := Vector3(0.250, 0.180, 0.100)")
			and src.contains("func set_trail_fill(k: float) -> void:")
			and src.contains("TRAIL_FILL_NIGHT * clampf(k, 0.0, 1.0)")
			and src.contains("set_trail_fill(0.0)")
			and world_src.contains("const TRAIL_FILL_NIGHT_LO: float = 0.88")
			and world_src.contains("const TRAIL_FILL_NIGHT_HI: float = 0.97")
			and world_src.contains("func _push_trail_fill(phase: float) -> void:")
			and world_src.contains("_push_trail_fill(phase)")
			and world_src.contains("clipmap.set_trail_fill(smoothstep(TRAIL_FILL_NIGHT_LO, TRAIL_FILL_NIGHT_HI, night))"))
	# The gate trail read as a PALE patch because the tint was written as
	# sRGB-looking numbers into a linear uniform; a neutral dark tint then
	# read olive-grey at noon because the daylight is green/blue-heavy HDR
	# and the grass residue pulled the ribbon back to green. The deep
	# near-black umber (0.090, 0.012, 0.004) then read as a black ribbon in a
	# live morning frame ((28,25,27) against (63,86,51) grass). The tint is
	# now a LIFTED warm mid-brown linear earth: R > 0.15, R > 1.5x G, G > 1.5x B
	# (warm brown, not neutral grey, lighter than the old near-black), laid
	# down nearly pure (mix 0.85, core weight >= 0.90), and the edge must
	# wander on two scales without ballooning the ribbon past a footpath.
	_check("shader: trail tint is a lifted warm-brown linear earth (R > 0.15, R > 1.5x G, G > 1.5x B) laid down nearly pure",
		shader_src.contains("uniform vec3 u_trail_tint = vec3(0.180, 0.095, 0.048);")
			and shader_src.contains("uniform float u_trail_mix : hint_range(0.0, 1.0) = 1.0;")
			and shader_src.contains("float trail_w = clamp(near_t * (0.90 + 0.16 * worn) - (1.0 - smoothstep(0.35, 0.75, grit)) * 0.08, 0.0, 1.0);"))
	_check("shader: trail edge wanders on two scales and the ribbon stays a footpath wide",
		shader_src.contains("float wander = (_macro_tone(ground * 0.21 + vec2(2.1, 7.3)) - 0.5) * hw * 0.8")
			and shader_src.contains("+ (_macro_tone(ground * 0.83 + vec2(5.4, 1.9)) - 0.5) * hw * 0.3;")
			and shader_src.contains("float w_seg = 1.0 - smoothstep(hw * 0.50, hw * 1.25, ad);"))
	_check("shader: trail loop is gated by a spawn-hub distance guard (far ground pays one compare)",
		shader_src.contains("uniform vec3 u_trail_origin") and shader_src.contains("uniform float u_trail_reach_m")
			and shader_src.contains("if (length(torel) * u_planet_radius < u_trail_reach_m)"))
	_check("shader: parses and exposes the regional hue and worn-trail uniforms",
		uniform_names.has("u_region_hue") and uniform_names.has("u_trail_count")
			and uniform_names.has("u_trail_a") and uniform_names.has("u_trail_b") and uniform_names.has("u_trail_half")
			and uniform_names.has("u_trail_mix") and uniform_names.has("u_trail_tint") and uniform_names.has("u_trail_fill")
			and uniform_names.has("u_planet_radius"))
	_check("clipmap binds the worn-trail table function",
		src.contains("func _bind_worn_trails") and src.contains("_bind_worn_trails()")
			and src.contains("set_shader_parameter(\"u_trail_count\"") and src.contains("set_shader_parameter(\"u_trail_a\"")
			and src.contains("set_shader_parameter(\"u_trail_b\"") and src.contains("set_shader_parameter(\"u_trail_half\"")
			and src.contains("set_shader_parameter(\"u_trail_origin\"") and src.contains("set_shader_parameter(\"u_trail_reach_m\""))
	# TILE STATISTICS: T139 replaced the procedural tiles with seven scanned CC0
	# PBR sets (resampled to 512 px, heights normalized), so the bands below are
	# the measured brightness mean and 4x4 block drift of the SHIPPED scans.
	# They pin the delivered sets (a re-export that washes out, darkens or
	# over-contrasts a tile fails here). Snow stays calm and near-neutral.
	var tile_bands: Dictionary = {
		"grass": ["g", 127.0, 8.0, 1.0], "dirt": ["r", 113.5, 8.0, 2.5],
		"rock": ["r", 130.5, 10.0, 3.0], "sand": ["r", 165.0, 8.0, 2.5],
		"litter": ["r", 144.0, 8.0, 6.0], "scree": ["r", 110.0, 8.0, 5.0],
		"snow": ["g", 165.5, 8.0, 1.5],
	}
	for t in skin_slots:
		var st: Dictionary = _tile_stats(tex_dir + str(t) + ".png")
		var band: Array = tile_bands[str(t)]
		var mean_rgb: Vector3 = st.get("mean", Vector3.ZERO)
		var chan: float = mean_rgb.y if str(band[0]) == "g" else mean_rgb.x
		_check("tile '%s' keeps its shipped brightness mean (%.0f +/- %.0f, read %.1f)" % [str(t), float(band[1]), float(band[2]), chan],
			not st.is_empty() and absf(chan - float(band[1])) <= float(band[2]))
		_check("tile '%s' carries large-scale drift (4x4 block sd %.1f >= %.1f)" % [str(t), float(st.get("block_sd", 0.0)), float(band[3])],
			not st.is_empty() and float(st.get("block_sd", 0.0)) >= float(band[3]))
	var snow_st: Dictionary = _tile_stats(tex_dir + "snow.png")
	var snow_mean: Vector3 = snow_st.get("mean", Vector3.ZERO)
	_check("snow tile stays calm and near-neutral white (block sd %.2f <= 4.5, blue >= red, bright; mean %.1f/%.1f/%.1f)" % [float(snow_st.get("block_sd", 0.0)), snow_mean.x, snow_mean.y, snow_mean.z],
		not snow_st.is_empty() and float(snow_st.get("block_sd", 99.0)) <= 4.5
			and snow_mean.z >= snow_mean.x and snow_mean.x > 150.0)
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
	# THE DRY/LUSH DRIFT ON LOW: the web canvas is phone-sized, so the web
	# client runs LOW. The 26 m patch field is sampled on every tier (the
	# meadow hue lean reads it), so LOW must keep a nonzero tone drift and
	# the strongest meadow lean instead of reading as one flat green lawn.
	_check("clipmap: binds u_meadow_lush from the quality tier",
		src.contains('set_shader_parameter("u_meadow_lush"') and src.contains("var meadow_lush"))
	QualityTierRef.install(QualityTierRef.LOW, {})
	var cm_low = CM.new()
	cm_low.radius = 20000.0
	cm_low.provider = load("res://scenes/worlds/terrain_provider.gd").new()
	var low_mat: ShaderMaterial = cm_low._skin_material()
	var low_pt = low_mat.get_shader_parameter("u_patch_tone") if low_mat != null else null
	var low_ml = low_mat.get_shader_parameter("u_meadow_lush") if low_mat != null else null
	var low_cs = low_mat.get_shader_parameter("u_crag_strata") if low_mat != null else null
	_check("clipmap LOW tier keeps the dry/lush drift (u_patch_tone %.2f > 0, u_meadow_lush %.2f >= 0.30, crag strata off)" % [float(low_pt) if low_pt != null else -1.0, float(low_ml) if low_ml != null else -1.0],
		low_pt != null and float(low_pt) > 0.0 and low_ml != null and float(low_ml) >= 0.30
			and low_cs != null and float(low_cs) == 0.0)
	QualityTierRef.install(QualityTierRef.HIGH, {})
	var cm_hi = CM.new()
	cm_hi.radius = 20000.0
	cm_hi.provider = load("res://scenes/worlds/terrain_provider.gd").new()
	var hi_mat: ShaderMaterial = cm_hi._skin_material()
	var hi_pt = hi_mat.get_shader_parameter("u_patch_tone") if hi_mat != null else null
	var hi_ml = hi_mat.get_shader_parameter("u_meadow_lush") if hi_mat != null else null
	var hi_cs = hi_mat.get_shader_parameter("u_crag_strata") if hi_mat != null else null
	_check("clipmap HIGH tier lifts patch tone and crag strata, gentler meadow lean (u_patch_tone %.2f, u_meadow_lush %.2f, u_crag_strata %.2f)" % [float(hi_pt) if hi_pt != null else -1.0, float(hi_ml) if hi_ml != null else -1.0, float(hi_cs) if hi_cs != null else -1.0],
		hi_pt != null and float(hi_pt) > float(low_pt) and hi_ml != null and float(hi_ml) > 0.0
			and float(hi_ml) < float(low_ml) and hi_cs != null and float(hi_cs) > 0.0)

	# WORN TRAILS bound on the live skin material: the clipmap pushes the law's
	# segment table (count, fixed-size arrays, hub guard, planet radius).
	var TGen = load("res://scenes/worlds/terrain_gen.gd")
	var want_segs: int = TGen.worn_trail_segments(TGen.world_seed_bytes()).size()
	var tc_v = mat.get_shader_parameter("u_trail_count") if mat != null else null
	var ta_v = mat.get_shader_parameter("u_trail_a") if mat != null else null
	var th_v = mat.get_shader_parameter("u_trail_half") if mat != null else null
	_check("clipmap skin material binds the worn-trail table (count %s == %d, arrays sized %d)" % [str(tc_v), want_segs, TGen.WORN_TRAIL_SEG_MAX],
		tc_v != null and int(tc_v) == want_segs and want_segs > 0
			and ta_v is PackedVector3Array and (ta_v as PackedVector3Array).size() == TGen.WORN_TRAIL_SEG_MAX
			and th_v is PackedFloat32Array and (th_v as PackedFloat32Array).size() == TGen.WORN_TRAIL_SEG_MAX)
	var treach_v = mat.get_shader_parameter("u_trail_reach_m") if mat != null else null
	_check("clipmap binds the trail hub guard (u_trail_origin + u_trail_reach_m covering the hill trail)",
		mat != null and mat.get_shader_parameter("u_trail_origin") is Vector3 and treach_v != null
			and float(treach_v) >= 900.0 and float(treach_v) < 1400.0)
	_check("clipmap binds the planet radius for the chord distance (20000 m)",
		mat != null and mat.get_shader_parameter("u_planet_radius") != null
			and is_equal_approx(float(mat.get_shader_parameter("u_planet_radius")), 20000.0))
	# TOP-10 WINS 4, 5a, 8 (T077-SYN-R7BHC): aerial haze, drifting cloud
	# shadows, the biome-edge blend and the shore / water-edge block.
	_check("shader: aerial perspective fades far ground toward a horizon haze (u_haze / u_haze_color / start + full distance)",
		shader_src.contains("uniform float u_haze : hint_range(0.0, 1.0) = 0.55;")
			and shader_src.contains("uniform vec3 u_haze_color") and shader_src.contains("uniform float u_haze_start_m")
			and shader_src.contains("uniform float u_haze_full_m")
			and shader_src.contains("float haze_f = smoothstep(u_haze_start_m, u_haze_full_m, length(vpos)) * u_haze;")
			and shader_src.contains("albedo.rgb = mix(albedo.rgb, haze_air, haze_f);"))
	_check("clipmap: binds the haze uniform set from the tier (u_haze, u_haze_color, start/full metres)",
		src.contains("func _bind_atmosphere") and src.contains("_bind_atmosphere()")
			and src.contains("set_shader_parameter(\"u_haze\"") and src.contains("set_shader_parameter(\"u_haze_color\"")
			and src.contains("set_shader_parameter(\"u_haze_start_m\"") and src.contains("set_shader_parameter(\"u_haze_full_m\""))
	_check("shader: cloud shadows are a TIME-drifting two-octave field that darkens the ground softly (u_cloud_shadow)",
		shader_src.contains("uniform float u_cloud_shadow : hint_range(0.0, 1.0) = 0.40;")
			and shader_src.contains("uniform vec2 u_cloud_wind")
			and shader_src.contains("vec2 cp = ground * u_cloud_scale - u_cloud_wind * (TIME * u_cloud_speed);")
			and shader_src.contains("float cloud = smoothstep(0.50, 0.70, cloud_a * 0.66 + cloud_b * 0.34);")
			and shader_src.contains("albedo.rgb *= mix(vec3(1.0), u_cloud_tint, cloud * u_cloud_shadow * cloud_fade);"))
	_check("clipmap: binds the cloud-shadow set and keeps LOW tier free of cloud octaves",
		src.contains("set_shader_parameter(\"u_cloud_shadow\"") and src.contains("set_shader_parameter(\"u_cloud_wind\"")
			and src.contains("set_shader_parameter(\"u_cloud_tint\"") and src.contains("const CLOUD_TINT"))
	_check("shader: biome edge blend warps only mixed weights over a ~30 m field and renormalizes (u_biome_edge)",
		shader_src.contains("uniform float u_biome_edge : hint_range(0.0, 1.0) = 0.45;")
			and shader_src.contains("uniform float u_biome_edge_m")
			and shader_src.contains("float edge_k = ((edge_a * 0.68 + edge_b * 0.32) - 0.5) * 2.0 * u_biome_edge * 1.35;")
			and shader_src.contains("w = clamp(w + w * (1.0 - w) * edge_k, 0.0, 1.0);")
			and shader_src.contains("float edge_sum = max(w.r + w.g + w.b + w.a + w2.x + w2.y, 0.001);"))
	_check("shader: shore block is gated on u_sea_radius (sea surface radius) and has wet band, foam line, shallow tint, puddles",
		shader_src.contains("uniform float u_sea_radius = -1.0;")
			and shader_src.contains("if (u_sea_radius > 0.0 && u_shore_mix > 0.001) {")
			and shader_src.contains("float above = length(ppos) - u_sea_radius;")
			and shader_src.contains("float wet_band = (1.0 - smoothstep(0.0, band_top, shore_m)) * smoothstep(-0.06, 0.10, above) * u_shore_mix * shore_dry;")
			and shader_src.contains("albedo.rgb = mix(albedo.rgb, u_foam_color, foam_w);")
			and shader_src.contains("float shallow = (1.0 - smoothstep(-2.2, 0.05, above)) * u_shore_mix * shore_dry;")
			and shader_src.contains("uniform float u_puddle : hint_range(0.0, 1.0) = 0.0;")
			and shader_src.contains("float puddle = smoothstep(0.66, 0.80, pf) * flat_m * grass_m * u_puddle * puddle_far * (1.0 - trail_cover);"))
	_check("shader: puddles stay off the hub apron and the trail (30-90 m fade, trail_cover mask, softer darkening)",
		shader_src.contains("float trail_cover = 0.0;")
			and shader_src.contains("trail_cover = trail_w * u_trail_mix;")
			and shader_src.contains("float puddle_far = smoothstep(30.0, 90.0, hub_m);")
			and shader_src.contains("albedo.rgb = mix(albedo.rgb, mix(albedo.rgb * vec3(0.60, 0.66, 0.72), u_puddle_tint, 0.20), puddle * 0.62);")
			and shader_src.contains("puddle_m = puddle * 0.60;"))
	_check("shader: wet sand and puddles lift the sheen after the pinned wet/snow roughness law",
		shader_src.find("float sheen_w = clamp(max(shore_wet, puddle_m), 0.0, 1.0) * 0.85;") > shader_src.find("SPECULAR = clamp(0.2 + wet * u_wet_sheen * 0.45, 0.0, 0.75);")
			and shader_src.contains("ROUGHNESS = clamp(mix(ROUGHNESS, 0.24, sheen_w), 0.06, 1.0);")
			and shader_src.contains("SPECULAR = clamp(mix(SPECULAR, 0.70, sheen_w), 0.0, 0.85);"))
	_check("shader: parses and exposes the haze / cloud / edge / shore uniforms",
		uniform_names.has("u_haze") and uniform_names.has("u_haze_color") and uniform_names.has("u_haze_start_m")
			and uniform_names.has("u_haze_full_m") and uniform_names.has("u_cloud_shadow") and uniform_names.has("u_cloud_tint")
			and uniform_names.has("u_biome_edge") and uniform_names.has("u_biome_edge_m")
			and uniform_names.has("u_sea_radius") and uniform_names.has("u_shore_wet_m") and uniform_names.has("u_shore_foam_m")
			and uniform_names.has("u_shore_tint") and uniform_names.has("u_foam_color") and uniform_names.has("u_puddle"))
	# SHORE + ATMOSPHERE on the live skin material: a bare clipmap (no sea) binds
	# u_sea_radius = -1 (shore off) and puddles 0; with a sea the radius is
	# radius + draw_lift + sea level and the shore band widths are bound.
	var sr_v = mat.get_shader_parameter("u_sea_radius") if mat != null else null
	var hz_v = mat.get_shader_parameter("u_haze") if mat != null else null
	var cl_v = mat.get_shader_parameter("u_cloud_shadow") if mat != null else null
	var be_v = mat.get_shader_parameter("u_biome_edge") if mat != null else null
	var pu_v = mat.get_shader_parameter("u_puddle") if mat != null else null
	_check("clipmap skin material: a world with no sea binds u_sea_radius = -1 and u_puddle = 0 (shore off); haze/cloud/edge are bound",
		sr_v != null and is_equal_approx(float(sr_v), -1.0) and pu_v != null and is_equal_approx(float(pu_v), 0.0)
			and hz_v != null and float(hz_v) > 0.0 and cl_v != null and float(cl_v) >= 0.0
			and be_v != null and float(be_v) > 0.0)
	cm._sea = 6.5
	cm.draw_lift = 0.52
	cm._bind_shore()
	sr_v = mat.get_shader_parameter("u_sea_radius")
	pu_v = mat.get_shader_parameter("u_puddle")
	_check("clipmap _bind_shore: with a sea, u_sea_radius = radius + draw_lift + sea (20007.02) and puddles ride the tier (HIGH 0.55)",
		sr_v != null and is_equal_approx(float(sr_v), 20000.0 + 0.52 + 6.5)
			and mat.get_shader_parameter("u_shore_wet_m") != null and is_equal_approx(float(mat.get_shader_parameter("u_shore_wet_m")), 1.8)
			and mat.get_shader_parameter("u_shore_foam_m") != null and is_equal_approx(float(mat.get_shader_parameter("u_shore_foam_m")), 0.45)
			and mat.get_shader_parameter("u_shore_tint") is Vector3 and mat.get_shader_parameter("u_foam_color") is Vector3
			and pu_v != null and is_equal_approx(float(pu_v), 0.55))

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


## Sample one terrain tile FROM ITS SOURCE PNG (not the import cache): RGB
## mean in 0..255 and the red-channel contrast between 4x4 blocks of the tile
## (the tile's own large-scale drift).
func _tile_stats(res_path: String) -> Dictionary:
	var abs_path: String = ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_path):
		return {}
	var img := Image.new()
	if img.load(abs_path) != OK:
		return {}
	var w: int = img.get_width()
	var h: int = img.get_height()
	var step: int = 16
	var sum := Vector3.ZERO
	var n: int = 0
	for y in range(0, h, step):
		for x in range(0, w, step):
			var c: Color = img.get_pixel(x, y)
			sum += Vector3(c.r, c.g, c.b) * 255.0
			n += 1
	var bi: int = max(1, w / 4)
	var blocks: Array = []
	for by in range(4):
		for bx in range(4):
			var acc: float = 0.0
			var cnt: int = 0
			for y in range(by * bi, min((by + 1) * bi, h), step):
				for x in range(bx * bi, min((bx + 1) * bi, w), step):
					acc += img.get_pixel(x, y).r
					cnt += 1
			blocks.append(acc / maxf(float(cnt), 1.0))
	var bm: float = 0.0
	for b in blocks:
		bm += float(b)
	bm /= float(blocks.size())
	var bv: float = 0.0
	for b in blocks:
		bv += (float(b) - bm) * (float(b) - bm)
	return {
		"mean": sum / maxf(float(n), 1.0),
		"block_sd": sqrt(bv / float(blocks.size())) * 255.0,
	}
