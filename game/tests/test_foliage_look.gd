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
