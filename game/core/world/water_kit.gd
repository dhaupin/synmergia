## WaterKit -- the ONE localized-water builder (labs/prd-clipmap.md 11a:
## "props everywhere"; the render twin of OceanService).
##
## The swim PHYSICS is already one shared call: declare an `OceanVolume`
## (data/oceans/*.tres) and a body ticks through `OceanService.tick_swimmer`
## -- state, depth, band, current, breath, pressure, drowning, burn -- on any
## globe, in any instance. The RENDER was the part rebuilt by hand at every
## site: the underworld cistern disc, the lava lake melt, the moon crater
## shell. This kit is the render twin: given an `OceanVolume` and a seat, it
## builds the visible water body (a translucent / emissive disc at the
## declared surface) so a new pool, lake, or dish is a declaration + ONE call,
## never a bespoke mesh.
##
## Geometry class: RADIAL water (the moon crater's ocean cap, the main-world
## rivers) is the clipmap's own standing-water sheet -- a sphere-fitting surface
## clipped at the shore. This kit is for LOCALIZED discs: a dish of water at a
## point (the OceanVolume `floor_is_radial = false` local-pool model), where
## the clipmap's per-direction table cannot represent the body.
##
## Fairness law (mirrors InstancePropKit): the kit draws PAINT only -- never a
## collider. The swim law reads the OceanVolume; a second collision truth here
## would be a second law (the cistern/lake law: "no collider on the water").
##
## THE WORLD SEA (the whole-sphere body): a sea that wraps the entire globe is
## neither a local disc nor a per-direction sheet -- it is a SHELL at the
## waterline radius, far past the clipmap's drawn reach. `build_sea_shell` is
## that third builder, so every visible water body (local disc, per-direction
## sheet, global shell) reads the SAME `OceanVolume` declaration.
##
## Tabs, no class_name (instantiated by path, the InstancePropKit pattern).
extends RefCounted

## Build one localized water disc from a volume declaration. `water_center` is
## the disc's world-space center (the caller projects the declared
## `surface_height` into its own frame); `up` is the dish normal; `radius` the
## disc reach. `style` carries the look (see DEFAULT look keys). Returns the
## MeshInstance3D (its material cached for a caller's per-frame emission rider),
## or null when a radius/center is unusable.
##
## style keys (all optional):
##   name            String    node name (default "WaterDisc")
##   radius          float     top/bottom radius (default: given radius)
##   height          float     disc thickness (default 0.3)
##   y_offset        float     sink along `up` from water_center (default 0)
##   albedo          Color     base colour (default a cool sea blue)
##   roughness       float     (default 0.15)
##   metallic        float     (default 0.0)
##   alpha           float     < 1.0 turns on alpha transparency (default 1.0)
##   emission        Color     emission colour (default: none)
##   emission_energy float     emission multiplier (default 1.0)
##   cast_shadow     bool      (default false -- water casts no shadow here)
func build_pool(parent: Node3D, water_center: Vector3, up: Vector3,
		radius: float, style: Dictionary = {}) -> MeshInstance3D:
	if parent == null or radius <= 0.0:
		return null
	var u: Vector3 = up.normalized() if up.length_squared() > 0.000001 else Vector3.UP
	var r: float = float(style.get("radius", radius))
	var h: float = float(style.get("height", 0.3))
	var mi := MeshInstance3D.new()
	mi.name = str(style.get("name", "WaterDisc"))
	var cyl := CylinderMesh.new()
	cyl.top_radius = r
	cyl.bottom_radius = r
	cyl.height = h
	mi.mesh = cyl
	mi.position = water_center + u * float(style.get("y_offset", 0.0))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(style.get("cast_shadow", false)) \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	var alpha: float = float(style.get("alpha", 1.0))
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(style.get("albedo", Color(0.35, 0.40, 0.50)), alpha)
	else:
		mat.albedo_color = style.get("albedo", Color(0.35, 0.40, 0.50))
	mat.roughness = float(style.get("roughness", 0.15))
	mat.metallic = float(style.get("metallic", 0.0))
	if style.has("emission"):
		mat.emission_enabled = true
		mat.emission = style.get("emission")
		mat.emission_energy_multiplier = float(style.get("emission_energy", 1.0))
	cyl.material = mat
	# Lay the disc flat in the dish plane (its local +Y points along `up`).
	var hint := Vector3(0, 1, 0)
	if absf(u.dot(hint)) > 0.999:
		hint = Vector3(0, 0, -1)
	var east: Vector3 = (hint - u * hint.dot(u)).normalized()
	var north: Vector3 = east.cross(u)
	mi.basis = Basis(east, u, north)
	parent.add_child(mi)
	return mi


## Convenience: build the disc for an `OceanVolume` declaration, reading its
## reach (`floor_radius`) and surface. `center_xz` is the dish's horizontal
## seat; the water plane sits at the volume's declared `surface_height` (the
## local-pool model). `style` overrides the look (the kit defaults fill the
## rest). This is the "declare a volume -> one call" seam.
func build_from_volume(parent: Node3D, volume, center_xz: Vector3,
		style: Dictionary = {}) -> MeshInstance3D:
	if volume == null or not ("floor_radius" in volume):
		return null
	var radius: float = float(volume.floor_radius)
	var water_center := Vector3(center_xz.x, float(volume.surface_height), center_xz.z)
	return build_pool(parent, water_center, Vector3.UP, radius, style)

## Build a CORRIDOR's water: a ribbon along `corridor_path` whose every node
## sits at its own `corridor_surface` radius, so a river that FALLS draws as a
## falling ribbon rather than a flat disc. The lateral half width is the
## record's ANGULAR half width, converted to meters at each node's radius --
## the same band `FluidCorridor.claims` swims in, so the drawn river and the
## swimmable river are one record (the shell law, applied to a path).
func build_corridor(parent: Node3D, volume, style: Dictionary = {}) -> MeshInstance3D:
	if parent == null or volume == null or volume.corridor_path.size() < 2:
		return null
	var path: PackedVector3Array = volume.corridor_path
	var surf: PackedFloat32Array = volume.corridor_surface
	var half_ang: float = float(volume.corridor_half_width)
	if half_ang <= 0.0:
		return null
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var n: int = path.size()
	# THE FALL SEGMENTS the caller already resolved through `fall_segments`:
	# the ribbon is SPLIT over a drop, because a strip that spans a fall can
	# only draw a stretched slope. The falling face is `build_falls`.
	var skip_segments: PackedInt32Array = style.get("drop_segments", PackedInt32Array())
	# THE SURFACE FLOOR: a split that takes every segment leaves no quad to
	# draw, and the engine REFUSES an empty index array outright (`Invalid
	# array format for surface`, no surface added) -- measured, not theorised.
	# A river always draws water, so a split over the whole ribbon is refused
	# here and the ribbon is drawn whole: the fall faces then still mark the
	# drops. The shelf law upstream means the scene never asks for this.
	var covered: int = 0
	for ci in n - 1:
		if skip_segments.has(ci):
			covered += 1
	if n > 1 and covered >= n - 1:
		push_warning("WaterKit.build_corridor: a split over all %d segment(s) leaves no water surface -- drawing the ribbon whole" % (n - 1))
		skip_segments = PackedInt32Array()
	for i in n:
		var dir: Vector3 = path[i].normalized()
		var radius: float = surf[i] if surf.size() == n else float(volume.surface_radius)
		var ahead: Vector3 = path[mini(i + 1, n - 1)].normalized()
		var behind: Vector3 = path[maxi(i - 1, 0)].normalized()
		var tangent: Vector3 = (ahead - behind)
		tangent = tangent - dir * tangent.dot(dir)
		if tangent.length() < 1e-6:
			tangent = dir.cross(Vector3.UP)
			if tangent.length() < 1e-6:
				tangent = dir.cross(Vector3.RIGHT)
		tangent = tangent.normalized()
		var side: Vector3 = dir.cross(tangent).normalized()
		var half_m: float = radius * half_ang
		# MOUTH FLARE: a river spreads as it meets standing water. The fan is
		# `corridor_flare_k` -- ONE law, also called by the foam band's width,
		# so the delta cannot be drawn twice with two shapes.
		var flare: float = float(style.get("mouth_flare", 1.0))
		var flare_from: float = float(style.get("mouth_flare_from_t", 0.8))
		half_m *= corridor_flare_k(i, n, flare, flare_from)
		var center: Vector3 = dir * radius
		verts.append(center - side * half_m)
		verts.append(center + side * half_m)
		normals.append(dir)
		normals.append(dir)
		uvs.append(Vector2(0.0, float(i)))
		uvs.append(Vector2(1.0, float(i)))
		if i + 1 < n and not skip_segments.has(i):
			var a: int = i * 2
			idx.append_array(PackedInt32Array([a, a + 1, a + 2, a + 1, a + 3, a + 2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = str(style.get("name", "WaterCorridor"))
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if bool(style.get("shader", false)):
		var shader_style: Dictionary = style.duplicate()
		shader_style["node_count"] = n
		mi.material_override = _corridor_shader(shader_style)
		parent.add_child(mi)
		return mi
	var mat := StandardMaterial3D.new()
	var alpha: float = float(style.get("alpha", 0.75))
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(style.get("albedo", Color(0.30, 0.45, 0.60)), alpha)
	mat.roughness = float(style.get("roughness", 0.12))
	mat.metallic = float(style.get("metallic", 0.0))
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if style.has("emission"):
		mat.emission_enabled = true
		mat.emission = style.get("emission")
		mat.emission_energy_multiplier = float(style.get("emission_energy", 1.0))
	mi.material_override = mat
	parent.add_child(mi)
	return mi


## Build the WORLD SEA as a sphere SHELL at `sea_radius` (the waterline radius
## the caller resolved from the seed's sea), painting the declaration's own
## surface look (`surface_color` / `surface_roughness` / `surface_metallic`).
## This is the render twin of the radial-waterline swim law: the drawn sea and
## the swimmable sea read ONE `OceanVolume`, so the shell can never paint a
## different waterline than the physics measures. The shell wraps the whole
## globe (a far-field body past the clipmap's drawn reach), so it is a shell,
## never a per-direction sheet. `style` may override the look (unused keys fall
## back to the declaration). Returns the MeshInstance3D, or null when the volume
## or radius is unusable.
## THE SEA SHADER (labs/prd-terrain-aaa.md 3.7): ONE material builder for
## the global shell and the clipmap's local sea sheets, so both read the
## same uniform set. Returns null when the shader is missing (callers keep
## the StandardMaterial look). `style` keys: albedo (the volume look),
## deep_color, shallow_color, shoal_color, sky_color, foam_color, sun_color,
## sun_dir, alpha, u_wave_scale, u_wave_amp, u_wave_freq, u_wave_dir,
## u_foam_width, u_foam_pulse, u_wave_detail, u_shoal_mix, u_breaker_bands,
## u_breaker_gap, u_breaker_speed, u_whitecap, u_local_sheet.
const SEA_SHADER_PATH := "res://data/shaders/sea_water.gdshader"

## THE WATER LOOK (round 12): the default values for the sea shader's
## uniforms, in ONE table. The shell and the local sheets read the same
## table, so the coast read (shoal band, breaker rings, wind heading,
## whitecaps) cannot drift between the two water bodies.
const WATER_LOOK: Dictionary = {
	"shallow_color": Color(0.26, 0.56, 0.62),
	"deep_color": Color(0.05, 0.22, 0.39),
	"sky_color": Color(0.62, 0.76, 0.86),
	"foam_color": Color(0.92, 0.96, 0.98),
	"sun_color": Color(1.0, 0.94, 0.80),
	"sun_dir": Vector3(0.3, 0.8, 0.4),
	"u_alpha": 0.62,
	"u_wave_scale": 1.0,
	"u_wave_amp": 0.8,
	"u_wave_freq": 1.0,
	"u_wave_dir": Vector3(1.0, 0.0, 0.35),
	"u_foam_width": 0.18,
	"u_foam_pulse": 0.35,
	"u_wave_detail": 0.6,
	"u_shoal_mix": 0.6,
	"u_breaker_bands": 2.0,
	"u_breaker_gap": 0.14,
	"u_breaker_speed": 0.8,
	"u_whitecap": 0.35,
	"u_local_sheet": 0.0,
}

## Every uniform sea_shader_material binds on the sea shader: the original
## round-9 set plus the round-12 coast set (shoal band, breaker rings, wind
## heading, whitecaps). One list, so a new uniform cannot be added to the
## shader and forgotten on the shell or the sheets.
const SEA_LOOK_UNIFORMS: Array = ["shallow_color", "deep_color", "sky_color", "foam_color",
	"sun_color", "sun_dir", "u_alpha", "u_local_sheet", "u_wave_scale", "u_foam_width",
	"u_foam_pulse", "u_wave_detail", "shoal_color", "u_shoal_mix", "u_wave_dir",
	"u_wave_amp", "u_wave_freq", "u_breaker_bands", "u_breaker_gap", "u_breaker_speed",
	"u_whitecap"]

## The wave heading uniform normalised, with the WATER_LOOK fallback for a
## zero or unusable direction. Flat y = 0: the heading lives in the surface
## tangent plane, the shader projects it per pixel.
static func sea_wave_heading(dir: Vector3) -> Vector3:
	if dir.length_squared() < 0.000001:
		var fb: Vector3 = WATER_LOOK["u_wave_dir"]
		return Vector3(fb.x, 0.0, fb.z).normalized()
	var d: Vector3 = Vector3(dir.x, 0.0, dir.z)
	if d.length_squared() < 0.000001:
		var fb2: Vector3 = WATER_LOOK["u_wave_dir"]
		return Vector3(fb2.x, 0.0, fb2.z).normalized()
	return d.normalized()


## Clamp one sea tier scalar to its hint range, falling back to WATER_LOOK
## when the value is not a usable number.
static func _sea_tier(style: Dictionary, key: String, lo: float, hi: float) -> float:
	var raw: Variant = style.get(key, WATER_LOOK.get(key, lo))
	var v: float = float(raw) if (raw is float or raw is int) else float(WATER_LOOK.get(key, lo))
	if is_nan(v):
		v = float(WATER_LOOK.get(key, lo))
	return clampf(v, lo, hi)

static func sea_shader_material(style: Dictionary = {}) -> ShaderMaterial:
	if not ResourceLoader.exists(SEA_SHADER_PATH):
		return null
	var shader_res: Shader = load(SEA_SHADER_PATH)
	if shader_res == null:
		return null
	var col: Color = style.get("albedo", Color(0.12, 0.35, 0.5, 0.62))
	var deep: Color = style.get("deep_color", Color(col.r * 0.45, col.g * 0.62, col.b * 0.78, 1.0))
	var shallow: Color = style.get("shallow_color", Color(
		minf(1.0, col.r * 1.35 + 0.10), minf(1.0, col.g * 1.15 + 0.16), minf(1.0, col.b + 0.12), 1.0))
	var mat := ShaderMaterial.new()
	mat.shader = shader_res
	mat.set_shader_parameter("shallow_color", shallow)
	mat.set_shader_parameter("deep_color", deep)
	mat.set_shader_parameter("sky_color", style.get("sky_color", Color(0.62, 0.76, 0.86)))
	mat.set_shader_parameter("foam_color", style.get("foam_color", Color(0.92, 0.96, 0.98)))
	mat.set_shader_parameter("sun_color", style.get("sun_color", Color(1.0, 0.94, 0.80)))
	var sd: Vector3 = style.get("sun_dir", Vector3(0.3, 0.8, 0.4))
	mat.set_shader_parameter("sun_dir", sd.normalized() if sd.length_squared() > 0.000001 else Vector3(0.3, 0.8, 0.4).normalized())
	mat.set_shader_parameter("u_alpha", clampf(float(style.get("alpha", col.a)), 0.0, 1.0))
	mat.set_shader_parameter("u_local_sheet", clampf(float(style.get("u_local_sheet", 0.0)), 0.0, 1.0))
	mat.set_shader_parameter("u_wave_scale", float(style.get("u_wave_scale", 1.0)))
	mat.set_shader_parameter("u_foam_width", clampf(float(style.get("u_foam_width", 0.18)), 0.0, 1.0))
	mat.set_shader_parameter("u_foam_pulse", clampf(float(style.get("u_foam_pulse", 0.35)), 0.0, 1.0))
	mat.set_shader_parameter("u_wave_detail", clampf(float(style.get("u_wave_detail", 0.6)), 0.0, 1.5))
	# Round 12 coast set: shoal band, wind heading, swell tiers, breaker rings
	# and whitecaps. All bounded so the Compatibility/WebGL2 path stays cheap.
	var shoal: Color = style.get("shoal_color", Color(
		minf(1.0, shallow.r * 0.85 + 0.08), minf(1.0, shallow.g * 1.10 + 0.16),
		minf(1.0, shallow.b * 1.08 + 0.12), 1.0))
	mat.set_shader_parameter("shoal_color", shoal)
	mat.set_shader_parameter("u_shoal_mix", _sea_tier(style, "u_shoal_mix", 0.0, 1.0))
	mat.set_shader_parameter("u_wave_dir", sea_wave_heading(style.get("u_wave_dir", WATER_LOOK["u_wave_dir"])))
	mat.set_shader_parameter("u_wave_amp", _sea_tier(style, "u_wave_amp", 0.0, 1.5))
	mat.set_shader_parameter("u_wave_freq", _sea_tier(style, "u_wave_freq", 0.4, 2.0))
	mat.set_shader_parameter("u_breaker_bands", _sea_tier(style, "u_breaker_bands", 1.0, 3.0))
	mat.set_shader_parameter("u_breaker_gap", _sea_tier(style, "u_breaker_gap", 0.05, 0.40))
	mat.set_shader_parameter("u_breaker_speed", _sea_tier(style, "u_breaker_speed", 0.2, 2.0))
	mat.set_shader_parameter("u_whitecap", _sea_tier(style, "u_whitecap", 0.0, 1.0))
	return mat


## THE LIVE SEA SUN (labs/prd-terrain-aaa.md 3.7): the sun glint follows the
## day clock. The shell material and every local sea-sheet material read one
## `sun_dir`; these helpers are the ONE push law, shared by the world and the
## tests. The angle cache keeps a still sky from re-setting shader parameters
## every frame, and every push writes the EXISTING materials in place.
const SEA_SUN_EPS_RAD: float = 0.001


## True when `sun_dir` is a usable direction and moved from `last_dir` by at
## least SEA_SUN_EPS_RAD (a zero `last_dir` always counts as changed).
static func sea_sun_changed(sun_dir: Vector3, last_dir: Vector3) -> bool:
	if sun_dir.length_squared() < 0.000001:
		return false
	var dn: Vector3 = sun_dir.normalized()
	if last_dir.length_squared() < 0.000001:
		return true
	return last_dir.normalized().angle_to(dn) >= SEA_SUN_EPS_RAD


## Push `sun_dir` into ONE sea ShaderMaterial (shell or local sheet).
## Refuses a non-ShaderMaterial or a zero direction. Returns true when set.
static func set_sea_sun(mat: Material, sun_dir: Vector3) -> bool:
	if not (mat is ShaderMaterial) or sun_dir.length_squared() < 0.000001:
		return false
	var sm := mat as ShaderMaterial
	if sm.shader == null:
		return false
	sm.set_shader_parameter("sun_dir", sun_dir.normalized())
	return true


## Push `sun_dir` into every sea material in `mats` when it changed from
## `last_dir`. Returns the applied unit direction, or Vector3.ZERO when no
## push happened (absent sun, or the direction is unchanged).
static func push_sea_sun(mats: Array, sun_dir: Vector3, last_dir: Vector3) -> Vector3:
	if not sea_sun_changed(sun_dir, last_dir):
		return Vector3.ZERO
	var dn: Vector3 = sun_dir.normalized()
	var any: bool = false
	for m in mats:
		if set_sea_sun(m as Material, dn):
			any = true
	return dn if any else Vector3.ZERO


func build_sea_shell(parent: Node3D, sea_radius: float, volume,
		style: Dictionary = {}) -> MeshInstance3D:
	if parent == null or volume == null or sea_radius <= 0.0:
		return null
	var mi := MeshInstance3D.new()
	mi.name = str(style.get("name", "SeaShell"))
	var sph := SphereMesh.new()
	sph.radius = sea_radius
	sph.height = sea_radius * 2.0
	sph.radial_segments = int(style.get("radial_segments", 96))
	sph.rings = int(style.get("rings", 48))
	var col: Color = style.get("albedo", volume.surface_color)
	var mat: Material = null
	if bool(style.get("shader", false)):
		var sea_style: Dictionary = style.duplicate()
		sea_style["albedo"] = col
		sea_style["u_local_sheet"] = 0.0
		mat = sea_shader_material(sea_style)
	if mat == null:
		var std := StandardMaterial3D.new()
		if col.a < 1.0:
			std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		std.albedo_color = col
		std.roughness = float(style.get("roughness", volume.surface_roughness))
		std.metallic = float(style.get("metallic", volume.surface_metallic))
		mat = std
	sph.material = mat
	mi.mesh = sph
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## THE MOUTH FLARE as ONE law: a corridor's half-width multiplier at path node
## `i` of `n`. 1.0 until `from_t`, then a quadratic run to `flare` at the
## mouth. The geometry multiplies by it and the foam band derives its width
## from the same call, so "change the flare, the foam follows" is structural
## rather than two numbers kept in step by hand.
static func corridor_flare_k(i: int, n: int, flare: float, from_t: float = 0.8) -> float:
	if flare <= 1.0 or n <= 4:
		return 1.0
	var t: float = float(i) / float(n - 1)
	var start: float = clampf(from_t, 0.0, 0.999)
	if t <= start:
		return 1.0
	var k: float = (t - start) / maxf(1e-5, 1.0 - start)
	return 1.0 + (flare - 1.0) * k * k


## THE FOAM BAND's half width in meters at node `i` (#188): the EXTRA half
## width the flare added there, times the record's `foam_width_k`. Zero before
## the flare starts, widest at the mouth -- foam is a property of the delta, so
## it cannot be authored as a second width that disagrees with the fan.
static func corridor_foam_half_m(radius: float, half_ang: float, i: int, n: int,
		flare: float, from_t: float, width_k: float) -> float:
	var extra: float = radius * half_ang * (corridor_flare_k(i, n, flare, from_t) - 1.0)
	return maxf(0.0, extra * maxf(0.0, width_k))


## THE FOAM BAND as a fraction of the drawn half width, which is what the
## corridor shader can ask for (it shades UV.x 0..1 across the ribbon). The
## radius cancels, so one number serves every node: the foam is the outer
## `(flare - 1) * width_k / flare` of the ribbon.
static func corridor_foam_uv(flare: float, width_k: float) -> float:
	if flare <= 1.0 or width_k <= 0.0:
		return 0.0
	return clampf((flare - 1.0) * width_k / flare, 0.0, 0.5)


## The corridor's lateral `side` axis at node `i` (the direction the ribbon
## widens along). Extracted so the ribbon and a fall face build the SAME frame:
## a fall drawn on a second frame would not sit on the water it falls from.
static func corridor_side(path: PackedVector3Array, i: int) -> Vector3:
	var n: int = path.size()
	if n < 2:
		return Vector3.RIGHT
	var dir: Vector3 = path[clampi(i, 0, n - 1)].normalized()
	var ahead: Vector3 = path[mini(i + 1, n - 1)].normalized()
	var behind: Vector3 = path[maxi(i - 1, 0)].normalized()
	var tangent: Vector3 = ahead - behind
	tangent = tangent - dir * tangent.dot(dir)
	if tangent.length() < 1e-6:
		tangent = dir.cross(Vector3.UP)
		if tangent.length() < 1e-6:
			tangent = dir.cross(Vector3.RIGHT)
	tangent = tangent.normalized()
	return dir.cross(tangent).normalized()


## THE FALL SEGMENTS (#187): the ONE place the drop threshold is applied. A
## segment falls when the river law's own drop for it reaches `min_drop`
## (`TerrainGen.WATERFALL_MIN_DROP`, the constant the seam mask uses), so the
## drawn fall and the painted seam cannot disagree about which node drops.
static func fall_segments(drops: PackedFloat32Array, min_drop: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if min_drop <= 0.0:
		return out
	for i in drops.size():
		if drops[i] >= min_drop:
			out.append(i)
	return out


## THE SHELF LOOK LAW (#187): a fall is a SHELF, not merely a steep segment.
##
## `fall_segments` answers which nodes DROP (the paint law, one absolute
## constant). What a fall LOOKS like is a different question, and on the shipped
## seed the second question had a broken answer: the rivers descend ~22-48 m
## per path segment as their habit, so three of the ten cleared the 3 m seam
## constant on EVERY segment -- and a ribbon split over every segment has no
## water surface left to draw (measured: zero index count on `river_04`,
## `river_05`, `river_08`).
##
## A shelf is a segment that drops at least `shelf_k` times the river's OWN
## median descent -- "much harder than this river normally falls". Because the
## floor is above the median, at most half the segments can clear it, so a
## river always keeps at least half its water: the strict-subset property is
## structural, not a lucky number on one seed. `min_drop` stays in the
## expression as the paint law's floor, so a drawn fall is always a painted
## seam and never the reverse -- this law can only NARROW the set.
##
## `shelf_k <= 1.0` draws nothing: a value at or below 1.0 would call the
## river's ordinary descent a fall, and the record refuses it by name anyway.
## One segment has no habit to be steeper than, so it never falls.
static func shelf_segments(drops: PackedFloat32Array, min_drop: float,
		shelf_k: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if drops.size() < 2 or shelf_k <= 1.0:
		return out
	var sorted := Array(drops)
	sorted.sort()
	# The upper median: an even split takes the higher rung, which makes the
	# floor a touch more conservative (fewer, taller shelves) rather than less.
	var median: float = float(sorted[sorted.size() / 2])
	return fall_segments(drops, maxf(min_drop, median * shelf_k))


## Build a corridor's FALLS: for every falling segment, the vertical face the
## water plunges down (a radial sheet from the drop's top past its landing) and
## a spray card at the landing. The caller splits the ribbon over those same
## segments (`drop_segments`), so a fall reads as falling water rather than a
## stretched slope.
##
## `features` is the authored `WaterFeatureData`; a null record draws nothing
## (a data mistake costs paint, never law). Returns ONE MeshInstance3D carrying
## two surfaces (faces, spray) -- one node, two draws, never a mesh per fall --
## or null when nothing falls.
func build_falls(parent: Node3D, volume, features, min_drop: float,
		style: Dictionary = {}) -> MeshInstance3D:
	if parent == null or volume == null or features == null:
		return null
	var drops: PackedFloat32Array = volume.corridor_drops
	var path: PackedVector3Array = volume.corridor_path
	var surf: PackedFloat32Array = volume.corridor_surface
	var half_ang: float = float(volume.corridor_half_width)
	var n: int = path.size()
	if drops.size() < 1 or n < 2 or half_ang <= 0.0:
		return null
	# The SHELF law, not the raw seam set: the same law the scene uses to split
	# the ribbon, so the face and the split cannot disagree about a node.
	var segs: PackedInt32Array = shelf_segments(drops, min_drop,
		float(features.fall_shelf_k))
	if segs.is_empty():
		return null
	var flare: float = float(style.get("mouth_flare", 1.0))
	var flare_from: float = float(style.get("mouth_flare_from_t", 0.8))
	var face_v := PackedVector3Array()
	var face_nm := PackedVector3Array()
	var face_uv := PackedVector2Array()
	var face_ix := PackedInt32Array()
	var spray_v := PackedVector3Array()
	var spray_nm := PackedVector3Array()
	var spray_uv := PackedVector2Array()
	var spray_ix := PackedInt32Array()
	for si in segs:
		if si + 1 >= n:
			continue
		var drop: float = float(drops[si])
		var d0: Vector3 = path[si].normalized()
		var d1: Vector3 = path[si + 1].normalized()
		var r0: float = surf[si] if surf.size() == n else float(volume.surface_radius)
		var r1: float = surf[si + 1] if surf.size() == n else float(volume.surface_radius)
		var h0: float = r0 * half_ang * corridor_flare_k(si, n, flare, flare_from)
		var h1: float = r1 * half_ang * corridor_flare_k(si + 1, n, flare, flare_from)
		var side0: Vector3 = corridor_side(path, si)
		var side1: Vector3 = corridor_side(path, si + 1)
		# THE FACE: hanging radially inward from the drop's top edge. `maxf`
		# keeps a huge authored depth from reaching past its own landing by
		# more than half a drop -- a sheet, not a curtain to the core.
		var top_c: Vector3 = d0 * r0
		var bottom_r: float = maxf(r0 - drop * float(features.fall_face_depth_k),
				r1 - drop * 0.5)
		var base: int = face_v.size()
		face_v.append_array(PackedVector3Array([
			top_c - side0 * h0, top_c + side0 * h0,
			d0 * bottom_r - side0 * h0, d0 * bottom_r + side0 * h0,
		]))
		face_nm.append_array(PackedVector3Array([d0, d0, d0, d0]))
		face_uv.append_array(PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(1.0, 0.0),
			Vector2(0.0, 1.0), Vector2(1.0, 1.0),
		]))
		face_ix.append_array(PackedInt32Array([
			base, base + 1, base + 2, base + 1, base + 3, base + 2,
		]))
		# THE SPRAY at the landing: a card in the tangent plane, wider than
		# the river and sunk by a share of the drop (a tall fall throws far).
		var land_r: float = r1 - drop * float(features.fall_spray_depth_k)
		var land_c: Vector3 = d1 * land_r
		var sr: float = h1 * float(features.fall_spray_radius_k)
		var fwd: Vector3 = d1.cross(side1).normalized()
		var sb: int = spray_v.size()
		spray_v.append_array(PackedVector3Array([
			land_c - side1 * sr - fwd * sr, land_c + side1 * sr - fwd * sr,
			land_c - side1 * sr + fwd * sr, land_c + side1 * sr + fwd * sr,
		]))
		spray_nm.append_array(PackedVector3Array([d1, d1, d1, d1]))
		spray_uv.append_array(PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(1.0, 0.0),
			Vector2(0.0, 1.0), Vector2(1.0, 1.0),
		]))
		spray_ix.append_array(PackedInt32Array([
			sb, sb + 1, sb + 2, sb + 1, sb + 3, sb + 2,
		]))
	var face_arrays: Array = []
	face_arrays.resize(Mesh.ARRAY_MAX)
	face_arrays[Mesh.ARRAY_VERTEX] = face_v
	face_arrays[Mesh.ARRAY_NORMAL] = face_nm
	face_arrays[Mesh.ARRAY_TEX_UV] = face_uv
	face_arrays[Mesh.ARRAY_INDEX] = face_ix
	var spray_arrays: Array = []
	spray_arrays.resize(Mesh.ARRAY_MAX)
	spray_arrays[Mesh.ARRAY_VERTEX] = spray_v
	spray_arrays[Mesh.ARRAY_NORMAL] = spray_nm
	spray_arrays[Mesh.ARRAY_TEX_UV] = spray_uv
	spray_arrays[Mesh.ARRAY_INDEX] = spray_ix
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, face_arrays)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, spray_arrays)
	var mi := MeshInstance3D.new()
	mi.name = str(style.get("name", "WaterFalls"))
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var face_mat := _paint_material(features.fall_face_color, features.fall_face_alpha)
	var spray_mat := _paint_material(features.fall_spray_color, features.fall_spray_alpha)
	mi.set_surface_override_material(0, face_mat)
	mi.set_surface_override_material(1, spray_mat)
	parent.add_child(mi)
	return mi


## A falling-water material: translucent, unshaded-ish paint that reads as pale
## churn rather than polished glass. One factory for the face and the spray so
## the two can never drift apart.
func _paint_material(col: Color, alpha: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(col.r, col.g, col.b, clampf(alpha, 0.0, 1.0))
	mat.roughness = 0.9
	mat.metallic = 0.0
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 0.12
	return mat


## The corridor's water SHADER: a moving surface. A flat albedo band reads as
## paint however well it is lit; two out-of-phase sine trains across UV.y (the
## path direction) tilt the normal, so the band catches light unevenly and
## moves. Cheap on purpose -- no texture, no noise, works in the wasm build.
func _corridor_shader(style: Dictionary) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never;

uniform vec4 water_color : source_color = vec4(0.20, 0.46, 0.62, 0.86);
uniform float flow_speed = 1.6;
uniform float ripple = 0.35;
uniform vec4 foam_color : source_color = vec4(0.86, 0.92, 0.94, 0.55);
uniform float foam_uv = 0.0;
uniform float foam_from_node = 0.0;
uniform float foam_last_node = 0.0;

void fragment() {
	float a = sin(UV.y * 22.0 + TIME * flow_speed);
	float b = sin(UV.y * 37.0 - TIME * flow_speed * 0.6);
	float c = sin(UV.x * 9.0 + TIME * 0.4);
	vec3 tilt = vec3((a + c) * 0.06 * ripple, 0.0, (b + c) * 0.05 * ripple);
	// THE DELTA'S FOAM (#188): the outer edge of the fan, plus a short line
	// where the corridor meets standing water. `foam_uv` is the flare-derived
	// band width, so widening the fan carries the foam out with it -- no
	// second width to keep in step.
	float d = min(UV.x, 1.0 - UV.x);
	float in_flare = step(foam_from_node, UV.y);
	float band = (1.0 - smoothstep(max(foam_uv * 0.35, 0.0001), max(foam_uv, 0.0002), d)) * in_flare;
	float mouth = 1.0 - clamp(UV.y - (foam_last_node - 1.0), 0.0, 1.0);
	float churn = 0.65 + 0.35 * sin(UV.y * 41.0 + TIME * (flow_speed * 1.7));
	float foam = clamp(max(band, mouth) * churn * step(0.0001, foam_uv), 0.0, 1.0);
	ALBEDO = mix(water_color.rgb, foam_color.rgb, foam);
	ALPHA = mix(water_color.a, foam_color.a, foam);
	NORMAL = normalize(NORMAL + tilt);
	ROUGHNESS = mix(0.08, 0.55, foam);
	METALLIC = mix(0.15, 0.0, foam);
	EMISSION = water_color.rgb * (0.10 + 0.05 * a) * ripple;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	var col: Color = style.get("albedo", Color(0.20, 0.46, 0.62))
	m.set_shader_parameter("water_color", Color(col.r, col.g, col.b, float(style.get("alpha", 0.86))))
	m.set_shader_parameter("flow_speed", float(style.get("flow_speed", 1.6)))
	m.set_shader_parameter("ripple", float(style.get("ripple", 0.35)))
	# The foam band is DERIVED from the flare (`corridor_foam_uv`), and the
	# record's `foam_width_k` is the only knob: 0 draws no foam at all.
	var flare: float = float(style.get("mouth_flare", 1.0))
	var width_k: float = float(style.get("foam_width_k", 0.0))
	var from_t: float = float(style.get("mouth_flare_from_t", 0.8))
	var nodes: int = int(style.get("node_count", 0))
	var foam_col: Color = style.get("foam_color", Color(0.86, 0.92, 0.94))
	var foam_a: float = float(style.get("foam_alpha", 0.55))
	m.set_shader_parameter("foam_color", Color(foam_col.r, foam_col.g, foam_col.b, foam_a))
	m.set_shader_parameter("foam_uv", corridor_foam_uv(flare, width_k))
	m.set_shader_parameter("foam_from_node", float(maxi(nodes - 1, 0)) * from_t)
	m.set_shader_parameter("foam_last_node", float(maxi(nodes - 1, 0)))
	return m
