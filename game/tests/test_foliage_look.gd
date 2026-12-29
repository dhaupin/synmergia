## test_foliage_look.gd -- the foliage wind law and the crossed-plane clumps.
##
## The terrain/biomes AAA pass (labs/prd-terrain-aaa.md sec 3.8) moves grass,
## tufts and tree canopies onto ONE wind shader (data/shaders/foliage_wind.
## gdshader) and gives the grass clump two crossed planes per blade with a
## root-to-tip colour gradient.
##
##   S1-S3  the shader file exists, parses, exposes the wind uniforms and is
##          a LIT spatial shader that paints ALBEDO from COLOR * tint
##   M1-M3  grass, tuft, far-canopy and near-canopy material builders return
##          one cached ShaderMaterial with the wind uniforms bound
##   G1-G5  the grass mesh has >= the old 27 vertices, crossed planes (7
##          blades x 2 planes = 14 triangles), the ground normal on every
##          vertex, a root-to-tip colour gradient, and it is deterministic
##   T1     the tuft mesh follows the same clump law
##   B1-B2  the MultiMesh grass and tuft batches still build a node
##   L1-L5  T009 polish look laws: the near shrub is a shaded lobe cluster
##          inside the old unit ball, its batch seats it per site through
##          detail_seat_radial, species bark carries a triplanar grain +
##          normal around the species colour, the rock field varies per
##          stone around its biome hue, and the rock mesh is faceted
##          inside a bounded envelope
##
## Run: godot --headless --path . --script res://tests/test_foliage_look.gd
## Exit 0 = every check passed.
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const SHADER_PATH := "res://data/shaders/foliage_wind.gdshader"
## The blade mesh before this pass: 9 blades x 3 vertices = 27 vertices.
const OLD_GRASS_VERTS: int = 27
## New clump: 7 blades x 2 crossed planes x 3 vertices = 42 vertices / 14 tris.
const NEW_GRASS_VERTS: int = 42
const MAX_GRASS_TRIS: int = 24
const WIND_UNIFORMS: Array = [
	"tint", "wind_strength", "root_y", "wind_height", "wind_speed",
	"wind_dir", "gust", "translucency", "roughness", "specular",
]

var _pass: int = 0
var _fail: int = 0


## A pinned-biome provider: `_rock_color` asks the provider which biome the
## stone stands in.
class PinBiome:
	var bi: int = 0
	func biome_id(_d: Vector3) -> int:
		return bi


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("--- FOLIAGE LOOK TEST ---")
	_test_shader()
	var layer = PropLayer.new()
	_test_materials(layer)
	_test_grass_mesh(layer)
	_test_tuft_mesh(layer)
	await _test_batches(layer)
	await _test_polish_laws(layer)
	_finish()


func _test_shader() -> void:
	_check("S1 the foliage wind shader file exists", FileAccess.file_exists(SHADER_PATH))
	var sh: Shader = load(SHADER_PATH) as Shader
	_check("S2 the shader loads and parses by path", sh != null)
	if sh == null:
		return
	var names: Array = []
	for u in sh.get_shader_uniform_list():
		names.append(str(u["name"]))
	var missing: Array = []
	for want in WIND_UNIFORMS:
		if not names.has(want):
			missing.append(want)
	_check("S2 the shader exposes every wind uniform (missing: %s)" % str(missing), missing.is_empty())
	var code: String = sh.code
	_check("S3 the shader sways with TIME and the world seat",
		code.contains("TIME") and code.contains("MODEL_MATRIX[3].xyz"))
	_check("S3 the shader is LIT (no unshaded) and paints ALBEDO from COLOR * tint",
		not code.contains("unshaded") and code.contains("COLOR.rgb") and code.contains("ALBEDO")
		and code.contains("tint.rgb"))
	_check("S3 the shader is WebGL2 safe (no screen or depth texture reads)",
		not code.contains("hint_screen_texture") and not code.contains("hint_depth_texture")
		and not code.contains("SCREEN_TEXTURE"))
	_check("S3 the shader renders two-sided (cull_disabled) for blades and tufts",
		code.contains("cull_disabled"))
	_check("S3 foliage tips catch gloss (tip roughness drop + specular lift)",
		code.contains("ROUGHNESS = mix(roughness, roughness * 0.84, tip)")
		and code.contains("SPECULAR = mix(specular, specular * 1.6, tip)"))


func _test_materials(layer) -> void:
	var sh: Shader = load(SHADER_PATH) as Shader
	var grass = layer._grass_material()
	var tuft = layer._tuft_material()
	var canopy = layer._canopy_material()
	var tint_mat = layer._canopy_tint_material(Color(0.22, 0.44, 0.16))
	_check("M1 the grass material is the wind ShaderMaterial",
		grass is ShaderMaterial and grass.shader == sh)
	_check("M1 the tuft material is the wind ShaderMaterial",
		tuft is ShaderMaterial and tuft.shader == sh)
	_check("M1 the far canopy material is the wind ShaderMaterial",
		canopy is ShaderMaterial and canopy.shader == sh)
	_check("M1 the near canopy tint material is the wind ShaderMaterial",
		tint_mat is ShaderMaterial and tint_mat.shader == sh)
	_check("M2 grass wind uniforms bound (strength, span, translucency)",
		float(grass.get_shader_parameter("wind_strength")) > 0.0
		and float(grass.get_shader_parameter("wind_height")) > 0.0
		and float(grass.get_shader_parameter("translucency")) >= 0.0
		and float(grass.get_shader_parameter("wind_speed")) > 0.0)
	_check("M2 tuft wind is gentler than the grass carpet",
		float(tuft.get_shader_parameter("wind_strength")) > 0.0
		and float(tuft.get_shader_parameter("wind_strength")) < float(grass.get_shader_parameter("wind_strength")))
	_check("M2 the canopy sway band spans the unit lobe (-1..1)",
		is_equal_approx(float(canopy.get_shader_parameter("root_y")), -1.0)
		and is_equal_approx(float(canopy.get_shader_parameter("wind_height")), 2.0))
	_check("M2 the near canopy carries the quantised tree tint",
		(tint_mat.get_shader_parameter("tint") as Color).is_equal_approx(Color(0.25, 0.4375, 0.1875)))
	_check("M3 material builders cache (one material per key)",
		layer._grass_material() == grass and layer._tuft_material() == tuft
		and layer._canopy_material() == canopy
		and layer._canopy_tint_material(Color(0.22, 0.44, 0.16)) == tint_mat)


func _test_grass_mesh(layer) -> void:
	var mesh: Mesh = layer._shared_grass_mesh()
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tris: int = verts.size() / 3
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	_check("G1 the grass clump has crossed planes (verts %d >= %d, tris %d <= %d)" % [
		verts.size(), OLD_GRASS_VERTS, tris, MAX_GRASS_TRIS],
		verts.size() >= OLD_GRASS_VERTS and verts.size() == NEW_GRASS_VERTS
		and tris <= MAX_GRASS_TRIS)
	_check("G1 the grass mesh carries a colour for every vertex (%d of %d)" % [
		cols.size(), verts.size()], cols.size() == verts.size() and cols.size() > 0)
	var off_n: int = 0
	for n in normals:
		if n.normalized().distance_to(Vector3.UP) > 0.002:
			off_n += 1
	_check("G2 every blade normal is the ground's own (0,1,0) (%d of %d off)" % [
		off_n, normals.size()], normals.size() == verts.size() and off_n == 0)
	var min_l: float = 9.0
	var max_l: float = -9.0
	var distinct: Dictionary = {}
	for c in cols:
		min_l = minf(min_l, c.get_luminance())
		max_l = maxf(max_l, c.get_luminance())
		distinct[str(c.r) + "/" + str(c.b)] = true
	_check("G3 root-to-tip colour gradient (min %.3f, max %.3f, gap >= 0.10)" % [
		min_l, max_l], max_l - min_l >= 0.10)
	_check("G4 per-blade hue variation (%d distinct colours) and a taller clump" % distinct.size(),
		distinct.size() >= 6 and _max_y(verts) >= 0.5 and _max_y(verts) <= 0.95)
	# Determinism: a fresh layer derives the same mesh bytes.
	var other = PropLayer.new()
	var mesh2: Mesh = other._shared_grass_mesh()
	var arrays2: Array = mesh2.surface_get_arrays(0)
	var same_v: bool = (arrays2[Mesh.ARRAY_VERTEX] as PackedVector3Array) == verts
	var same_c: bool = (arrays2[Mesh.ARRAY_COLOR] as PackedColorArray) == cols
	_check("G5 the grass mesh is deterministic across layers (same vertices and colours)",
		same_v and same_c)


func _test_tuft_mesh(layer) -> void:
	var mesh: Mesh = layer._shared_tuft_mesh()
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	_check("T1 the tuft clump follows the crossed-plane law (%d verts, %d tris)" % [
		verts.size(), verts.size() / 3], verts.size() == NEW_GRASS_VERTS and cols.size() == verts.size())
	var off_n: int = 0
	for n in normals:
		if n.normalized().distance_to(Vector3.UP) > 0.002:
			off_n += 1
	var lo: float = 9.0
	var hi: float = -9.0
	for c in cols:
		lo = minf(lo, c.get_luminance())
		hi = maxf(hi, c.get_luminance())
	_check("T1 the tuft carries the ground normal and a root-to-tip gradient (%d off, gap %.3f)" % [
		off_n, hi - lo], off_n == 0 and hi - lo >= 0.05)


func _test_batches(layer) -> void:
	var chunk := Node3D.new()
	get_root().add_child(chunk)
	var dir: Vector3 = TerrainGen.SPAWN_CENTER
	var blade := {"dir": dir, "h": 12.0, "scale": 1.0, "yaw": 0.3, "tone": 0.7}
	layer._build_grass_batch([blade, blade], chunk)
	var grass_node = chunk.get_node_or_null("Grass")
	_check("B1 the grass MultiMesh batch builds a node with the wind material",
		grass_node is MultiMeshInstance3D
		and grass_node.multimesh != null
		and grass_node.multimesh.instance_count == 2
		and grass_node.multimesh.mesh == layer._shared_grass_mesh()
		and grass_node.material_override == layer._grass_material())
	var tuft := {"dir": dir, "h": 12.0, "scale": 1.0, "yaw": 0.1}
	layer._build_tuft_batch([tuft], chunk)
	var tuft_node = chunk.get_node_or_null("Tufts")
	_check("B2 the tuft MultiMesh batch builds a node with the wind material",
		tuft_node is MultiMeshInstance3D
		and tuft_node.multimesh != null
		and tuft_node.multimesh.instance_count == 1
		and tuft_node.multimesh.mesh == layer._shared_tuft_mesh()
		and tuft_node.material_override == layer._tuft_material())
	chunk.queue_free()
	await process_frame


## T009 polish: near-prop look laws -- the shrub is a shaded lobe cluster
## inside the old unit-ball envelope, the bark carries a triplanar grain,
## the rock field varies per stone and the stone mesh is faceted.
func _test_polish_laws(layer) -> void:
	# --- L1: the near shrub is a multi-lobe cluster in the old ball envelope
	var bush: Mesh = layer._shared_bush_mesh()
	var barr: Array = bush.surface_get_arrays(0)
	var bverts: PackedVector3Array = barr[Mesh.ARRAY_VERTEX]
	var bcols: PackedColorArray = barr[Mesh.ARRAY_COLOR]
	var bnorm: PackedVector3Array = barr[Mesh.ARRAY_NORMAL]
	var max_xz: float = 0.0
	var lo_y: float = 9.0
	var hi_y: float = -9.0
	for v in bverts:
		max_xz = maxf(max_xz, maxf(absf(v.x), absf(v.z)))
		lo_y = minf(lo_y, v.y)
		hi_y = maxf(hi_y, v.y)
	_check("L1 the near shrub is a lobe cluster inside the old unit ball (verts %d, xz %.2f, y %.2f..%.2f, colours %d/%d, normals %d/%d)" % [
		bverts.size(), max_xz, lo_y, hi_y, bcols.size(), bverts.size(), bnorm.size(), bverts.size()],
		bverts.size() >= 480 and max_xz <= 1.02 and hi_y <= 1.0 and hi_y >= 0.6
		and lo_y <= -0.3 and lo_y >= -1.0
		and bcols.size() == bverts.size() and bnorm.size() == bverts.size())
	var top_l: float = 0.0
	var top_n: int = 0
	var bot_l: float = 0.0
	var bot_n: int = 0
	for i in range(bverts.size()):
		var y: float = bverts[i].y
		if y >= hi_y - 0.20:
			top_l += bcols[i].get_luminance()
			top_n += 1
		elif y <= lo_y + 0.20:
			bot_l += bcols[i].get_luminance()
			bot_n += 1
	var top_avg: float = top_l / float(maxi(top_n, 1))
	var bot_avg: float = bot_l / float(maxi(bot_n, 1))
	_check("L1 the shrub's lobes carry a baked top-lit volume shade (crown %.3f vs skirt %.3f)" % [top_avg, bot_avg],
		top_n > 0 and bot_n > 0 and top_avg - bot_avg >= 0.08)
	var other = PropLayer.new()
	var bverts2: PackedVector3Array = (other._shared_bush_mesh() as Mesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_check("L1 the shrub mesh is deterministic across layers and cached",
		bverts2 == bverts and layer._shared_bush_mesh() == bush)

	# --- L2: the bush batch seats the cluster per site with its own green
	# (headless dummy renderer keeps no MultiMesh instance buffers, so the
	# seat + paint are pinned through the builder's own source, as B4c does.)
	var chunk := Node3D.new()
	get_root().add_child(chunk)
	var dir: Vector3 = TerrainGen.SPAWN_CENTER
	var rec := {"dir": dir, "h": 12.0, "r_b": 0.5, "asp": 1.12, "tint_r": 0.22, "tint_g": 0.42}
	layer._batch_bush_details([rec, rec], chunk)
	var node = chunk.get_node_or_null("Bush")
	var src: String = (FileAccess.get_file_as_string("res://core/world/prop_layer.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_stream.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_builders.gd"))
	var bsrc: String = src.substr(src.find("func _batch_bush_details(layer,"))
	bsrc = bsrc.substr(0, bsrc.find("func _batch_wrack_details("))
	var green: Color = layer._detail_bush_col(rec)
	var ok_b: bool = node is MultiMeshInstance3D and node.multimesh != null \
		and node.multimesh.instance_count == 2 and node.multimesh.mesh == bush \
		and node.material_override == layer._detail_plain_material() \
		and node.multimesh.use_colors
	_check("L2 the bush batch is one MultiMesh of the cluster mesh with per-site colours", ok_b)
	_check("L2 the bush batch seats through detail_seat_radial(r*0.25) and paints the site's green (%s)" % str(green),
		bsrc.contains("detail_seat_radial(float(d[\"h\"]), r * 0.25)")
		and bsrc.contains("_detail_bush_col(layer, d)") and bsrc.contains("_shared_bush_mesh(layer)")
		and green.g > green.r and green.b > 0.20)
	chunk.queue_free()
	await process_frame

	# --- L3: species bark carries a triplanar grain + normal around its colour
	var sp_keys: Array = PropLayer.TREE_SHAPE.keys()
	var bark_a: Dictionary = PropLayer.TREE_SHAPE[sp_keys[0]]
	var bark_b: Dictionary = {}
	for k in sp_keys:
		var sh2: Dictionary = PropLayer.TREE_SHAPE[k]
		if not (sh2["bark"] as Color).is_equal_approx(bark_a["bark"] as Color):
			bark_b = sh2
			break
	var bm: StandardMaterial3D = layer._bark_material_for(bark_a)
	var col_a: Color = bark_a["bark"]
	var off_a: float = maxf(absf(bm.albedo_color.r - col_a.r), maxf(absf(bm.albedo_color.g - col_a.g), absf(bm.albedo_color.b - col_a.b)))
	var albedo_noise = bm.albedo_texture
	var grain_ok: bool = albedo_noise is NoiseTexture2D and (albedo_noise as NoiseTexture2D).color_ramp != null
	if grain_ok:
		var ramp: Gradient = (albedo_noise as NoiseTexture2D).color_ramp
		grain_ok = ramp.sample(0.0).get_luminance() >= 0.60 and ramp.sample(1.0).get_luminance() >= 0.95
	_check("L3 species bark is a triplanar grain + normal material around the species colour (albedo off %.3f, noise %s, normal %s)" % [
		off_a, str(albedo_noise is NoiseTexture2D), str(bm.normal_texture != null)],
		bm.albedo_texture != null and bm.normal_enabled and bm.normal_texture != null
		and bm.normal_texture is NoiseTexture2D and bm.uv1_triplanar and bm.roughness == 1.0
		and off_a <= 0.07 and grain_ok)
	_check("L3 bark materials cache per colour and separate species",
		layer._bark_material_for(bark_a) == bm
		and (bark_b.is_empty() or layer._bark_material_for(bark_b) != bm))

	# --- L4: the rock field varies per stone around its biome hue
	var rl = PropLayer.new()
	var pin = PinBiome.new()
	pin.bi = TerrainGen.BiomeId.GRASSLAND
	rl.provider = pin
	var seen: Dictionary = {}
	var r_lo: float = 9.0
	var r_hi: float = -9.0
	var det_ok: bool = true
	for i in range(96):
		var d := Vector3(cos(float(i) * 0.71), sin(float(i) * 0.37 + 0.2), sin(float(i) * 0.53 + 0.7)).normalized()
		var rc: Color = rl._rock_color(d)
		if not rc.is_equal_approx(rl._rock_color(d)):
			det_ok = false
		seen[rc.to_html(false)] = true
		r_lo = minf(r_lo, rc.get_luminance())
		r_hi = maxf(r_hi, rc.get_luminance())
	_check("L4 the rock field varies per stone around the biome hue (%d colours over 96 stones, lum %.3f..%.3f)" % [
		seen.size(), r_lo, r_hi],
		seen.size() >= 24 and r_hi - r_lo >= 0.04 and r_hi <= 0.85 and r_lo >= 0.18 and det_ok)

	# --- L5: the rock mesh is faceted and lumpy inside a bounded envelope
	var rm: Mesh = layer._rock_mesh(1.0, 2.0, 3)
	var rv: PackedVector3Array = rm.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var rad_lo: float = 9.0
	var rad_hi: float = -9.0
	for v in rv:
		var rho: float = Vector3(v.x, v.y / 2.0, v.z).length()
		rad_lo = minf(rad_lo, rho)
		rad_hi = maxf(rad_hi, rho)
	_check("L5 the rock mesh is lumpy and faceted inside a bounded envelope (verts %d, rho %.2f..%.2f)" % [
		rv.size(), rad_lo, rad_hi],
		rv.size() >= 60 and rad_lo >= 0.45 and rad_hi <= 1.60 and rad_hi - rad_lo >= 0.45
		and layer._rock_mesh(1.0, 2.0, 3) == rm)


func _max_y(verts: PackedVector3Array) -> float:
	var m: float = -9.0
	for v in verts:
		m = maxf(m, v.y)
	return m


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS %s" % label)
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _finish() -> void:
	print("--- FOLIAGE LOOK: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
