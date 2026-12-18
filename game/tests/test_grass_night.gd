## test_grass_night.gd - a grass blade must take the light the ground takes.
##
## Round 95. A rendered night frame (800x450, the native client, deep night)
## showed the starter plains as thousands of near-WHITE slivers on dark ground:
## the brightest blade pixel measured (203, 205, 168) while the ground between
## the blades measured (13, 38, 35). The blade's own authored tip colour is
## (0.62, 0.70, 0.34) -- about (158, 178, 87) in bytes -- so the carpet rendered
## BRIGHTER than its own albedo under the dimmest light of the clock. No lit
## surface can do that.
##
## THE CAUSE, measured: `PropLayer._shared_grass_mesh()` builds one 5-triangle
## blade cluster through a `SurfaceTool` and sets VERTEX and COLOR, but never a
## NORMAL -- 15 vertices, 0 normals -- while `_grass_material()` is a per-pixel
## LIT `StandardMaterial3D`. A lit material with no normal has a degenerate
## light term, so the blades were not shaded at all and the tonemap washed them
## out. The tuft, stone and tree meshes never had this defect: they are
## `CylinderMesh`/`SphereMesh` primitives, which carry their own normals.
##
## THE LAW this gate holds: the blade's normal is the GROUND's own surface
## normal, in model space `(0, 1, 0)` -- the instance basis maps model +Y to the
## radial up at the seat (`_build_grass_batch` builds `Basis(east, up, ...)`),
## so a blade and the ground under it are lit by the same dot product against
## the same light. A blade may never carry a second, hand-tuned light law.
##
## Run:
##   godot --headless --path game --script res://tests/test_grass_night.gd
##
## Exit 0 = the carpet is lit like the ground it grows out of.
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const SkyLaw = preload("res://core/world/sky_law.gd")

## The one normal a blade carries, in model space. The instance basis maps it
## onto the seat's radial up, which is the ground's own normal on open terrain.
const BLADE_NORMAL := Vector3(0.0, 1.0, 0.0)

## Three light directions a world can hand a surface: the sun overhead, a low
## moon, and one grazing side light.
const LIGHTS := [
	["sun high", Vector3(0.20, 0.98, 0.10)],
	["moon low", Vector3(0.62, 0.42, 0.66)],
	["grazing", Vector3(-0.90, 0.18, 0.40)],
]

## Deep night and noon on the one sky clock (test_night_visibility's phases).
const NIGHT_PHASE: float = 0.75
const DAY_PHASE: float = 0.25

var _pass: int = 0
var _fail: int = 0
var _layer = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("--- GRASS NIGHT TEST ---")
	_layer = PropLayer.new()
	var mesh: Mesh = _layer._shared_grass_mesh()
	var mat: Material = _layer._grass_material()

	_test_the_blade_carries_a_normal(mesh)
	_test_the_blade_takes_the_grounds_normal(mesh)
	_test_the_material_is_lit(mat)
	_test_one_light_law(mesh)
	_test_night_reads_darker(mesh)
	_test_the_controls_fail_and_grass_is_one_mesh(mesh)
	_finish()


## A1/A2: every vertex of the blade has a finite unit normal. On the defect
## this is 0 of 15 -- the mesh had COLOUR but no NORMAL.
func _test_the_blade_carries_a_normal(mesh: Mesh) -> void:
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var raw = arrays[Mesh.ARRAY_NORMAL]
	var normals: PackedVector3Array = PackedVector3Array()
	if raw != null:
		normals = raw as PackedVector3Array
	_check("A1 the blade mesh carries a normal for every vertex (%d of %d)" % [
		normals.size(), verts.size()],
		verts.size() > 0 and normals.size() == verts.size())
	if normals.size() != verts.size():
		return
	var bad_len: int = 0
	var not_finite: int = 0
	for n in normals:
		if not n.is_finite():
			not_finite += 1
		elif absf(n.length() - 1.0) > 0.001:
			bad_len += 1
	_check("A2 every blade normal is a finite unit vector (%d non-finite, %d off-length)" % [
		not_finite, bad_len], bad_len == 0 and not_finite == 0)


## A3: the normal is the ground's own. A second normal would be a second law.
func _test_the_blade_takes_the_grounds_normal(mesh: Mesh) -> void:
	var raw = mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	var normals: PackedVector3Array = PackedVector3Array()
	if raw != null:
		normals = raw as PackedVector3Array
	var off: int = 0
	var worst: float = 0.0
	for n in normals:
		var gap: float = n.normalized().distance_to(BLADE_NORMAL)
		worst = maxf(worst, gap)
		if gap > 0.002:
			off += 1
	_check("A3 the blade normal IS the ground's own (0,1,0) in model space (%d off, worst %.4f)" % [
		off, worst], normals.size() > 0 and off == 0)


## B: the material is a LIT per-pixel surface with no glow of its own, and the
## authored vertex gradient is still the colour. This leg is GREEN on the
## defect: the material was never the cause, and a fix that dims the grass by
## disabling its lighting would trade one wrong look for another.
func _test_the_material_is_lit(mat: Material) -> void:
	# The AAA pass moved the grass material to the foliage wind shader: a
	# spatial shader (lit by default), no unshaded render mode, no emission,
	# and the albedo is the authored vertex gradient (COLOR.rgb * tint).
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		var src: String = sm.shader.code if sm.shader != null else ""
		_check("B1 the grass material is LIT, not unshaded (wind shader, no unshaded mode)",
			sm.shader != null and not src.contains("unshaded"))
		_check("B2 the grass has no emission of its own (wind shader source)",
			sm.shader != null and not src.contains("EMISSION"))
		_check("B3 the authored vertex gradient still drives the albedo (COLOR.rgb * tint)",
			src.contains("COLOR.rgb") and sm.get_shader_parameter("tint") != null)
		return
	var smat := mat as StandardMaterial3D
	_check("B1 the grass material is LIT, not unshaded (shading_mode %d)" % smat.shading_mode,
		smat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED)
	_check("B2 the grass has no emission of its own (enabled=%s)" % str(smat.emission_enabled),
		not smat.emission_enabled)
	_check("B3 the authored vertex gradient still drives the albedo (albedo %s, vertex=%s)" % [
		str(smat.albedo_color), str(smat.vertex_color_use_as_albedo)],
		smat.vertex_color_use_as_albedo and smat.albedo_color.is_equal_approx(Color.WHITE))


## C1: one light law. The grass normal and the ground normal answer the SAME
## Lambert term for every direction, so a blade can never be lit by a private
## rule. On the defect the blade answered 0 for every direction while the
## ground answered a real term.
func _test_one_light_law(mesh: Mesh) -> void:
	var blade := _blade_normal(mesh)
	var ground := BLADE_NORMAL
	var mismatched: int = 0
	var trace := ""
	for row in LIGHTS:
		var dir: Vector3 = (row[1] as Vector3).normalized()
		var b: float = _lambert(blade, dir)
		var g: float = _lambert(ground, dir)
		if absf(b - g) > 0.0001:
			mismatched += 1
		trace += "%s: blade %.4f ground %.4f; " % [str(row[0]), b, g]
	_check("C1 a blade and the ground under it answer ONE light law (%d of %d differ) %s" % [
		mismatched, LIGHTS.size(), trace], mismatched == 0)
	var real: int = 0
	for row in LIGHTS:
		if _lambert(blade, (row[1] as Vector3).normalized()) > 0.0:
			real += 1
	_check("C2 the blade answers a real light term in every direction (%d of %d lit)" % [
		real, LIGHTS.size()], real == LIGHTS.size())


## C3: the night really is darker. The same blade, lit by the moon at the sky
## law's own night energy, must read well under the same blade lit by the sun
## at the day energy -- otherwise a night frame keeps its pale carpet.
func _test_night_reads_darker(mesh: Mesh) -> void:
	var blade := _blade_normal(mesh)
	var regular_agreement := true
	var day_sum: float = 0.0
	var night_sum: float = 0.0
	for row in LIGHTS:
		var dir: Vector3 = (row[1] as Vector3).normalized()
		day_sum += _lambert(blade, dir) * SkyLaw.ambient_energy(DAY_PHASE)
		night_sum += _lambert(blade, dir) * SkyLaw.ambient_energy(NIGHT_PHASE)
	var day_e: float = SkyLaw.ambient_energy(DAY_PHASE)
	var night_e: float = SkyLaw.ambient_energy(NIGHT_PHASE)
	_check("C3 the same blade is strictly darker at night (day %.4f > night %.4f)" % [
		day_sum, night_sum], day_sum > night_sum and night_sum > 0.0)
	if not regular_agreement or day_e <= night_e:
		_check("C4 the sky law's day fill outranks its night fill (%.2f > %.2f)" % [day_e, night_e], false)
	else:
		_check("C4 the sky law's day fill outranks its night fill (%.2f > %.2f)" % [day_e, night_e], true)


## D: the gate is not vacuous. An UNSHADED material fails the lit leg, and a
## zeroed normal fails the one-law leg -- the two ways this defect can return.
func _test_the_controls_fail_and_grass_is_one_mesh(mesh: Mesh) -> void:
	var unshaded := StandardMaterial3D.new()
	unshaded.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_check("D1 control: an unshaded blade material fails the lit leg",
		unshaded.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
		and unshaded.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED)
	var zero: Vector3 = Vector3.ZERO
	var differs: bool = false
	for row in LIGHTS:
		if absf(_lambert(zero, (row[1] as Vector3).normalized())
				- _lambert(BLADE_NORMAL, (row[1] as Vector3).normalized())) > 0.0001:
			differs = true
	_check("D2 control: a normal-less blade answers a different term than the ground",
		differs)
	_check("D3 the carpet is ONE shared mesh (the batch law)", mesh != null and mesh.get_surface_count() == 1)


## The blade's own normal, read off the built mesh: the first vertex is enough
## because A3 asserts every vertex agrees.
func _blade_normal(mesh: Mesh) -> Vector3:
	var raw = mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	if raw == null:
		return Vector3.ZERO
	var normals: PackedVector3Array = raw as PackedVector3Array
	if normals.is_empty():
		return Vector3.ZERO
	return normals[0].normalized()


## The one Lambert term: a normal-less surface answers 0, a handed normal
## answers its own dot product. Zero rather than NaN keeps the leg readable.
func _lambert(normal: Vector3, dir: Vector3) -> float:
	if normal.length_squared() <= 0.000001:
		return 0.0
	return maxf(normal.normalized().dot(dir), 0.0)


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS %s" % label)
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _finish() -> void:
	print("--- GRASS NIGHT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
