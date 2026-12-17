## probe_body_finish -- the character finish law (albedo lift, rim, body layer)
## and the sky law's body fill light.
## Run: godot --headless --path . --script res://tests/probe_body_finish.gd
##
## The third-person camera looks at the side of a body the sun does not reach,
## so the hero and every guard read as black boxes. The fix is two halves, one
## law: BodyFinish (material lift + rim + the body light layer) and SkyLaw's
## shadowless fill light that only lights that layer.
##
##   B1  the colour lift      saturation and value up, hue kept, grey stays grey
##   B2  the material finish  layer set, finished copy shared, source untouched
##   B3  the fill law         camera-frame basis tilted down, energy/colour by clock
##   B4  the fill light       body-layer only, shadowless, shines where the camera looks
##   B5  the hero asset       every mesh layered and rimmed
##   B6  the wiring           every mount finishes; the world builds and drives it
extends SceneTree

const BodyFinish = preload("res://core/world/body_finish.gd")
const SkyLaw = preload("res://core/world/sky_law.gd")

var _fails: int = 0


func _init() -> void:
	_run()


func _run() -> void:
	# B1: the colour lift.
	var cloth := Color(0.5271, 0.6012, 0.6944)
	var lifted: Color = BodyFinish.lift_albedo(cloth)
	_check("B1 cloth lifts in saturation (%.2f -> %.2f)" % [cloth.s, lifted.s], lifted.s > cloth.s + 0.08)
	_check("B1 cloth lifts in value (%.2f -> %.2f)" % [cloth.v, lifted.v], lifted.v > cloth.v + 0.03)
	_check("B1 hue is kept (%.3f vs %.3f)" % [cloth.h, lifted.h], absf(cloth.h - lifted.h) < 0.02)
	var grey := Color(0.5, 0.5, 0.5)
	var grey_l: Color = BodyFinish.lift_albedo(grey)
	_check("B1 a pure grey stays grey", absf(grey_l.r - grey_l.g) < 0.001 and absf(grey_l.g - grey_l.b) < 0.001)

	# B2: finish_mesh.
	var src := StandardMaterial3D.new()
	src.albedo_color = cloth
	src.resource_name = "probe_cloth"
	var mesh := BoxMesh.new()
	mesh.material = src
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var n: int = BodyFinish.finish(mi)
	var active: StandardMaterial3D = mi.get_active_material(0) as StandardMaterial3D
	_check("B2 finish_mesh reports the mesh", n == 1)
	_check("B2 the mesh rides the body layer (layers=%d)" % mi.layers, (mi.layers & BodyFinish.BODY_LAYER) != 0)
	_check("B2 the active material is the finished copy", active != null and active != src)
	_check("B2 the finished copy has rim on and lifted albedo",
		active != null and active.rim_enabled and active.albedo_color.is_equal_approx(lifted))
	_check("B2 the source material is untouched (no rim, original albedo)",
		not src.rim_enabled and src.albedo_color.is_equal_approx(cloth))
	var mi2 := MeshInstance3D.new()
	mi2.mesh = mesh
	BodyFinish.finish(mi2)
	_check("B2 two meshes on one source share one finished material",
		mi2.get_active_material(0) == active)
	mi.free()
	mi2.free()

	# B3: the fill law. The basis is the camera's own, tilted down: its local -Z
	# (the shine direction) is the camera's forward dipped BODY_FILL_PITCH_DEG.
	var cam_basis := Basis.from_euler(Vector3(deg_to_rad(-12.0), deg_to_rad(40.0), 0.0))
	var fb: Basis = SkyLaw.body_fill_basis(cam_basis)
	var fwd: Vector3 = -cam_basis.z
	var shine: Vector3 = -fb.z
	var dip: float = rad_to_deg(fwd.angle_to(shine))
	_check("B3 the fill basis is orthonormal", absf(fb.determinant() - 1.0) < 0.01 and absf(fb.x.length() - 1.0) < 0.01)
	_check("B3 the fill follows the camera's forward and dips %.0f deg below it (got %.2f)" % [
			SkyLaw.BODY_FILL_PITCH_DEG, dip],
		absf(dip - SkyLaw.BODY_FILL_PITCH_DEG) < 0.05 and fwd.dot(shine) > 0.9)
	var e_noon: float = SkyLaw.body_fill_energy(0.25)
	var e_dusk: float = SkyLaw.body_fill_energy(0.47)
	var e_night: float = SkyLaw.body_fill_energy(0.75)
	_check("B3 fill energy day > dusk > night (%.2f > %.2f > %.2f)" % [e_noon, e_dusk, e_night],
		e_noon > e_dusk and e_dusk > e_night and e_night > 0.0)
	var c_noon: Color = SkyLaw.body_fill_color(0.25)
	var c_dusk: Color = SkyLaw.body_fill_color(0.47)
	_check("B3 dusk fill is warmer than noon fill (r-b %.2f vs %.2f)" % [c_dusk.r - c_dusk.b, c_noon.r - c_noon.b],
		(c_dusk.r - c_dusk.b) > (c_noon.r - c_noon.b))

	# B4: configure + push.
	var light := DirectionalLight3D.new()
	SkyLaw.configure_body_fill(light)
	_check("B4 the fill light only lights the body layer (mask=%d)" % light.light_cull_mask,
		light.light_cull_mask == BodyFinish.BODY_LAYER)
	_check("B4 the fill light casts no shadows", not light.shadow_enabled)
	SkyLaw.push_body_fill(light, Basis(), 0.25)
	var l_shine: Vector3 = -light.basis.z
	var l_horiz := Vector3(l_shine.x, 0.0, l_shine.z).normalized()
	_check("B4 an identity camera still shines forward into the screen (dot %.2f)" % l_horiz.dot(Vector3(0, 0, -1)),
		l_horiz.dot(Vector3(0, 0, -1)) > 0.99)
	_check("B4 the fill comes from slightly above the camera (y %.2f < 0)" % l_shine.y, l_shine.y < -0.2)
	_check("B4 the fill energy follows the clock (%.2f)" % light.light_energy,
		absf(light.light_energy - e_noon) < 0.001)
	var sun_light := DirectionalLight3D.new()
	_check("B4 the sun still lights the body layer", (sun_light.light_cull_mask & BodyFinish.BODY_LAYER) != 0)
	sun_light.free()
	light.free()

	# B5: the real hero asset.
	var packed := load("res://data/models/players/player_human_male.glb") as PackedScene
	var inst: Node = packed.instantiate() if packed != null else null
	var meshes: int = BodyFinish.finish(inst) if inst != null else 0
	var all_layered: bool = true
	var all_rim: bool = true
	var count: int = 0
	if inst != null:
		for m in _meshes(inst):
			count += 1
			if (m.layers & BodyFinish.BODY_LAYER) == 0:
				all_layered = false
			var mat: StandardMaterial3D = m.get_active_material(0) as StandardMaterial3D
			if mat == null or not mat.rim_enabled:
				all_rim = false
		inst.free()
	_check("B5 the hero asset has meshes to finish (%d)" % meshes, meshes > 0 and count == meshes)
	_check("B5 every hero mesh rides the body layer", all_layered)
	_check("B5 every hero mesh wears a rimmed finished material", all_rim)

	# B6: the wiring.
	for row in [["res://core/entities/player_body_model.gd", "player"],
			["res://core/entities/npc_entity.gd", "npc"],
			["res://entities/enemy.gd", "enemy"],
			["res://core/equipment/gear_mount.gd", "gear"]]:
		_check("B6 %s mount calls BodyFinish.finish" % row[1], _read(row[0]).contains("BodyFinish.finish("))
	var world_src: String = _read("res://scenes/worlds/globe_world.gd")
	_check("B6 globe_world builds the body fill through SkyLaw", world_src.contains("SkyLaw.configure_body_fill("))
	_check("B6 globe_world drives the body fill through SkyLaw", world_src.contains("SkyLaw.push_body_fill("))

	if _fails > 0:
		push_error("[probe_body_finish] FAILURES (%d fails)" % _fails)
		quit(1)
		return
	print("[probe_body_finish] all checks passed")
	quit(0)


func _meshes(n: Node, out: Array = []) -> Array:
	if n is MeshInstance3D and n.mesh != null:
		out.append(n)
	for c in n.get_children():
		_meshes(c, out)
	return out


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _check(label: String, cond: bool) -> void:
	if cond:
		print("  [OK] %s" % label)
	else:
		_fails += 1
		push_error("  [FAIL] %s" % label)
