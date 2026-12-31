## probe_kelp_bed_frames -- the rendered receipt AND the verdict for the
## T0G06T-SYN-BGNAZ kelp bed (caustics, ripple refraction, generated weed
## texture) on the still-water sheet. A self-contained stage (no world boot):
## a weed-textured bed, a few kelp ribbons, and the real still_water sheet,
## shot from above through the water. Two frames: off (caustics/refraction/
## weed mix zeroed) and on.
##
## The claim has two halves, so the probe does too:
##
##   STRUCTURAL -- always, headless included. The authored effect constants
##   are live, the shader DECLARES every uniform this probe binds (a renamed
##   uniform makes set_shader_parameter a silent no-op, and then the A/B pair
##   photographs nothing), and the generated weed texture loads.
##
##   PIXEL -- only when a renderer draws. The ON frame differs from the OFF
##   frame (the effect is real), the metric reads zero on an identical pair
##   (it measures difference, not noise), and the bed stays readable through
##   the sheet (the water tints it, it does not erase it).
##
## A --headless run states the structural verdict and SAYS it ran that half;
## it is not a pass for the pixels. The two PNGs stay the renderer-lane
## receipt a human reads. Pinned in [untriaged]: the pixel half needs a
## display, so it cannot be a set member.
##
## Run (the pixel half):
##   SYN_KELP_FRAMES_DIR=/tmp/kelp_frames \
##   xvfb-run -a godot --path game --rendering-driver vulkan \
##     --resolution 960x540 --script res://tests/probe_kelp_bed_frames.gd
extends SceneTree

const WATER_SHADER := "res://data/shaders/still_water.gdshader"
const WEED_TEX := "res://data/textures/kelp/weed.png"
const WC := preload("res://core/world/water_clarity.gd")

## The A/B metric samples every SAMPLE_STEP px over BED_BAND, in FRACTIONS
## of the frame, so the leg does not care what resolution the lane ran at.
const SAMPLE_STEP := 4
const BED_BAND := Rect2(0.25, 0.35, 0.50, 0.40)
## Measured on this host at 960x540, clock frozen, weed texture imported: 1.5%
## of samples differ, mean channel-sum delta 3.42, bed green lead 0.100. The
## floors sit under half the measurement, so a real effect passes and an
## ignored switch (0.0%, 0.00 once the clock is frozen) reds.
const AB_MIN_DIFF_FRACTION := 0.005
const AB_MIN_MEAN_DELTA := 1.0
const BED_MIN_GREEN_LEAD := 0.02

var _out: String = ""
var _sheet: MeshInstance3D = null
var _passed := 0
var _failed := 0


func _init() -> void:
	_out = OS.get_environment("SYN_KELP_FRAMES_DIR")
	if _out == "":
		_out = "/tmp/kelp_frames"
	DirAccess.make_dir_recursive_absolute(_out)
	_run()


func _run() -> void:
	_structural_checks()
	if not _has_renderer():
		_check("headless: the structural verdict only, the pixel half did not run", true,
			"DisplayServer is headless -- the two PNGs are the renderer-lane receipt")
		_finish()
		return
	var root3d := Node3D.new()
	get_root().add_child(root3d)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -38, 0)
	sun.light_energy = 1.25
	root3d.add_child(sun)
	var bed := MeshInstance3D.new()
	var bm := PlaneMesh.new()
	bm.size = Vector2(14, 14)
	bed.mesh = bm
	bed.position = Vector3(0, -1.6, 0)
	var bmat := StandardMaterial3D.new()
	# bed left plain so the water shader owns the weed texture + caustics (A/B isolates it)
	bmat.albedo_color = Color(0.30, 0.52, 0.28)
	bmat.uv1_scale = Vector3(4, 4, 1)
	bed.material_override = bmat
	root3d.add_child(bed)
	for i in range(7):
		var k := MeshInstance3D.new()
		var km := BoxMesh.new()
		km.size = Vector3(0.10, 1.3, 0.03)
		k.mesh = km
		k.position = Vector3(-1.8 + float(i) * 0.6, -0.95, 0.0)
		var kmat := StandardMaterial3D.new()
		kmat.albedo_color = Color(0.30, 0.56, 0.22)
		k.material_override = kmat
		root3d.add_child(k)
	_sheet = MeshInstance3D.new()
	_sheet.mesh = _sheet_mesh(14.0, 1.6)
	root3d.add_child(_sheet)
	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 0.62, 2.3)
	cam.look_at_from_position(cam.position, Vector3(0.0, -1.0, -0.3), Vector3.UP)
	cam.fov = 55.0
	root3d.add_child(cam)
	cam.current = true
	_go()


## The half that needs no renderer. Each leg is a criterion the A/B frames
## rest on, so a failure here means the frames below would prove nothing.
func _structural_checks() -> void:
	var dead: Array = []
	var live := [["WEED_MIX", float(WC.WEED_MIX)], ["REFRACT", float(WC.REFRACT)],
			["CAUSTICS", float(WC.CAUSTICS)], ["WEED_UV_SCALE", float(WC.WEED_UV_SCALE)]]
	for pair in live:
		if float(pair[1]) <= 0.0:
			dead.append(str(pair[0]))
	_check("the authored effect constants are live", dead.is_empty(),
		"weed_mix=%.2f refract=%.2f caustics=%.2f uv=%.2f dead=%s"
		% [float(WC.WEED_MIX), float(WC.REFRACT), float(WC.CAUSTICS),
		float(WC.WEED_UV_SCALE), str(dead)])

	var missing: Array = []
	var declared := _declared_uniforms()
	for uniform_name in _bound_names():
		if not declared.has(uniform_name):
			missing.append(uniform_name)
	_check("the water shader declares every uniform this probe binds",
		missing.is_empty(),
		"bound=%d missing=%s" % [_bound_names().size(), str(missing)])

	var tex := load(WEED_TEX) as Texture2D
	var tw := 0 if tex == null else tex.get_width()
	var th := 0 if tex == null else tex.get_height()
	_check("the generated weed texture loads", tex != null and tw >= 64,
		"weed.png %dx%d" % [tw, th])


func _go() -> void:
	# Freeze the sheet's own clock. The shader animates off TIME, so two grabs of
	# the SAME state still differ -- an A/B metric that ignores this measures the
	# ripple clock and passes even with every effect uniform pinned (measured:
	# 4.0% of samples, mean 3.93, with weed/refract/caustics all ignoring the
	# switch). Frozen, the only difference between the two states is the switch.
	Engine.time_scale = 0.0
	await process_frame
	await process_frame
	_sheet.material_override = _water_mat(1.0)
	var on: Image = await _grab()
	var on_again: Image = await _grab()
	_sheet.material_override = _water_mat(0.0)
	var off: Image = await _grab()
	if on == null or on_again == null or off == null:
		_check("the renderer drew no frame", false,
				"a display exists but get_image() returned nothing -- the pixel half is unproven")
		_finish()
		return
	on.save_png(_out.path_join("kelp_bed_on.png"))
	off.save_png(_out.path_join("kelp_bed_off.png"))
	print("[kelp_frames] wrote %s/kelp_bed_off.png and kelp_bed_on.png" % _out)

	var noise := _diff(on, on_again)
	_check("a frozen clock: two grabs of the SAME state differ by nothing",
			noise.fraction == 0.0 and noise.mean == 0.0,
			"same-state pair: %.1f%%, %.2f" % [noise.fraction * 100.0, noise.mean])

	var ab := _diff(off, on)
	_check("the ON frame differs from the OFF frame",
			ab.fraction >= AB_MIN_DIFF_FRACTION and ab.mean >= AB_MIN_MEAN_DELTA,
			"%.1f%% of samples differ, mean delta %.2f (floors %.1f%%, %.1f)"
			% [ab.fraction * 100.0, ab.mean, AB_MIN_DIFF_FRACTION * 100.0,
				AB_MIN_MEAN_DELTA])

	var lead := _green_lead(on)
	_check("the bed stays readable through the sheet", lead >= BED_MIN_GREEN_LEAD,
			"green lead %.3f (floor %.2f)" % [lead, BED_MIN_GREEN_LEAD])
	_finish()


func _finish() -> void:
	print("--- KELP BED FRAMES: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("[OK] %s%s" % [label, "" if detail == "" else " (%s)" % detail])
	else:
		_failed += 1
		print("[FAIL] %s%s" % [label, "" if detail == "" else " (%s)" % detail])


## Mean channel-sum delta and the fraction of samples above a visible step,
## over BED_BAND. Sampling is what makes this affordable on a software
## renderer.
func _diff(a: Image, b: Image) -> Dictionary:
	var w := mini(a.get_width(), b.get_width())
	var h := mini(a.get_height(), b.get_height())
	var x0 := int(BED_BAND.position.x * float(w))
	var y0 := int(BED_BAND.position.y * float(h))
	var x1 := mini(w, x0 + int(BED_BAND.size.x * float(w)))
	var y1 := mini(h, y0 + int(BED_BAND.size.y * float(h)))
	var total := 0
	var changed := 0
	var sum := 0.0
	var y := y0
	while y < y1:
		var x := x0
		while x < x1:
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			var d := absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			sum += d * 255.0
			total += 1
			if d * 255.0 > 12.0:
				changed += 1
			x += SAMPLE_STEP
		y += SAMPLE_STEP
	return {
		"fraction": 0.0 if total == 0 else float(changed) / float(total),
		"mean": 0.0 if total == 0 else sum / float(total),
		"samples": total,
	}


## How far green leads the other channels over BED_BAND, in 0..1. The bed is
## green; an opaque sheet would flatten it toward the water's own tint.
func _green_lead(img: Image) -> float:
	var w := img.get_width()
	var h := img.get_height()
	var x0 := int(BED_BAND.position.x * float(w))
	var y0 := int(BED_BAND.position.y * float(h))
	var x1 := mini(w, x0 + int(BED_BAND.size.x * float(w)))
	var y1 := mini(h, y0 + int(BED_BAND.size.y * float(h)))
	var r := 0.0
	var g := 0.0
	var b := 0.0
	var n := 0
	var y := y0
	while y < y1:
		var x := x0
		while x < x1:
			var c := img.get_pixel(x, y)
			r += c.r
			g += c.g
			b += c.b
			n += 1
			x += SAMPLE_STEP
		y += SAMPLE_STEP
	if n == 0:
		return 0.0
	r /= float(n)
	g /= float(n)
	b /= float(n)
	return g - maxf(r, b)


## The uniform names the shader DECLARES (a name the probe binds and the
## shader does not declare is a set_shader_parameter no-op).
func _declared_uniforms() -> Array:
	var out: Array = []
	var text := FileAccess.get_file_as_string(WATER_SHADER)
	var re := RegEx.new()
	re.compile("(?m)^\\s*uniform\\s+\\w+\\s+(\\w+)")
	for m in re.search_all(text):
		out.append(m.get_string(1))
	return out


## The names this probe binds: the parameter map (ONE source -- `_water_mat`
## iterates the same dictionary) plus the sampler.
func _bound_names() -> Array:
	var names: Array = _params(1.0).keys()
	names.append("weed_tex")
	return names


## A headless DisplayServer never emits frame_post_draw, so a grab there would
## hang the run instead of stating a verdict. The structural half is the whole
## answer in that lane.
func _has_renderer() -> bool:
	return DisplayServer.get_name() != "headless"


func _grab() -> Image:
	for i in range(4):
		await process_frame
	await RenderingServer.frame_post_draw
	var img := get_root().get_texture().get_image()
	if img == null or img.is_empty():
		return null
	return img


func _sheet_mesh(size: float, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = size * 0.5
	var corners := [Vector3(-h, 0, -h), Vector3(h, 0, -h), Vector3(h, 0, h), Vector3(-h, 0, h)]
	for tri in [[0, 1, 2], [0, 2, 3]]:
		for idx in tri:
			st.set_normal(Vector3.UP)
			st.set_color(WC.TEAL_TINT)
			st.set_uv(Vector2(depth, 0.0))
			st.add_vertex(corners[idx])
	return st.commit()


func _params(effect: float) -> Dictionary:
	return {
		"u_min_depth": float(WC.SHEET_MIN_DEPTH),
		"u_clear_depth": float(WC.CLEAR_DEPTH),
		"u_deep_depth": float(WC.DEEP_DEPTH),
		"u_clear_alpha": float(WC.CLEAR_ALPHA),
		"u_deep_alpha": float(WC.DEEP_ALPHA),
		"u_alpha_power": float(WC.ALPHA_POWER),
		"u_teal_tint": WC.TEAL_TINT,
		"u_deep_tint": WC.DEEP_TINT,
		"u_foam_depth_m": float(WC.FOAM_DEPTH_M),
		"u_under_alpha_add": float(WC.UNDER_ALPHA_ADD),
		"u_under_deep_mix": float(WC.UNDER_DEEP_MIX),
		"u_weed_uv": float(WC.WEED_UV_SCALE),
		"u_weed_mix": float(WC.WEED_MIX) * effect,
		"u_refract": float(WC.REFRACT) * effect,
		"u_caustics": float(WC.CAUSTICS) * effect,
		"u_caustic_tint": WC.CAUSTIC_TINT,
	}


func _water_mat(effect: float) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = load(WATER_SHADER) as Shader
	var params := _params(effect)
	for key in params:
		sm.set_shader_parameter(key, params[key])
	sm.set_shader_parameter("weed_tex", load(WEED_TEX) as Texture2D)
	return sm
