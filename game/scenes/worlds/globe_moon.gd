## GlobeMoon -- the S16.6 dev-target moon (labs/prd-multiworld.md
## sec 4, sec 7). CONJURED ON DEMAND: the moon exists because someone
## chose to go -- the Moon Gate conjures this globe as the
## destination root at transit time, and it tears down when the last
## visitor leaves. Nothing runs on the main world for the moon's
## sake; the world stays clean (the owner's flip order: "get all our
## stuff on the moon lol, so the world is clean").
##
## The globe is the sphere pattern at lunar scale (radius 1.2 km from
## world_moon.tres (a small terrain globe; the planar prototype is gone)
## collider IS the physics truth -- no surface pad needed). The
## visitor's body is a globe_player bound to "moon": the 6 m/s^2 law
## adopts from WorldData (S16.4), the wing stays stowed (no
## atmosphere), and ParentSky hangs Earth over the locked meridian.
## A return Moon Gate stands at the landing site.
##
## The registrar marks the group "world_root_moon" (the gate's
## _destination_root resolves it) and remembers its own id so
## ScopeService bookkeeping can find it. Regolith-grey, quiet, and
## honest: terrain is the plain shell -- no content yet, by design
## (the moon is pristine mystery; prd open question 2 stays open).
##
## Tabs, no class_name, ASCII only; autoloads resolved lazily.
extends Node3D

const WORLD_ID: String = "moon"
const PLAYER_SKIN: float = 1.0

const WorldRegistryScript = preload("res://core/frame/srv/world_registry.gd")
const ClipmapScript = preload("res://scenes/worlds/globe_clipmap.gd")
const MoonProviderScript = preload("res://scenes/worlds/moon_provider.gd")
const SurfacePadScript = preload("res://core/world/surface_pad.gd")
const VisitorGroundLaw = preload("res://core/world/visitor_ground_law.gd")

## The draw lift (mirrors globe_clipmap.TILE_LIFT): the clipmap sits this
## far above the base radius, so the pad origin rides radius + lift + terrain.
const TILE_LIFT: float = 0.52

var world_root: Node3D
var planet_center: Vector3 = Vector3.ZERO
var planet_radius: float = 1200.0
var player  # globe_player body; untyped (set_script pattern)

var _provider = null            # MoonProvider: the ground law
var _clipmap = null             # GlobeClipmap: the drawn terrain
var _pad = null                 # SurfacePad: the terrain-conforming collider
var _return_gate: Node3D = null
var _parent_sky: Node3D = null
var _visitors: Dictionary = {}

## AIRLESS SKY, SUN AND EARTHRISE (T077-SYN-R7BHC, top-10 win 10): the moon
## has no atmosphere, so it carries its own black star-filled sky, a thin cool
## ambient fill and one harsh white sun -- and Earth rises over the crater rim
## from the landing flat (ParentSky's locked-meridian vector hangs below the
## landing horizon, so the sky frame is turned to bring it up).
const STARFIELD_SHADER: String = "res://data/shaders/starfield_sky.gdshader"
## How high Earth hangs over the landing horizon (deg), toward the crater rim.
const EARTH_ELEV_DEG: float = 31.0
## Earth disc distance from the moon's centre (m). ParentSky's 8000 m default
## sits beyond the 4000 m third-person camera far plane, so the disc never
## rendered live; 4200 m keeps the whole limb (~3000 m from the landing eye)
## in front of the far plane at the authored angular size.
const EARTH_SKY_DISTANCE: float = 4200.0
var _moon_env: Environment = null
var _moon_sun: DirectionalLight3D = null
var _earth_dir: Vector3 = Vector3.ZERO
var _earth_mat: ShaderMaterial = null


func _ready() -> void:
	# The moon's own declaration is the law; never a hard-coded scale.
	var reg = WorldRegistryScript.new()
	reg.load_worlds()
	var w = reg.get_world(WORLD_ID)
	if w != null:
		planet_radius = float(w.radius_m)
	world_root = Node3D.new()
	world_root.name = "WorldRoot"
	world_root.add_to_group("world_root_" + WORLD_ID)
	add_child(world_root)
	add_to_group("globe_moons")
	planet_center = world_root.position
	_build_regolith()
	_build_moon_sky()
	_build_terrain()
	_build_moon_sun()
	_build_crater_landmark()
	_build_landing_gate()
	_build_earthrise()
	GameLog.info("GlobeMoon: conjured (dev target; radius %.0f m, the earthrise meridian waits)" % planet_radius)


## Bring a visitor across. Called by the Moon Gate AFTER ScopeService
## accepted the swap; adopts the body into lunar physics and places
## it on the surface at the landing site. Idempotent per body.
## Bodies from the planar main world (the player body) get the
## world_id (the gravity/vacuum laws read it) and a radial-landing
## transform; globe bodies additionally get the planet references.
func receive_visitor(body: Node) -> void:
	if body == null or not is_instance_valid(body):
		return
	var pid: String = str(body.get("entity_id"))
	if pid != "" and not _visitors.has(pid):
		_visitors[pid] = true
		_track_visitor(body)
	if body.has_method("bind_to_world"):
		body.bind_to_world(WORLD_ID)
	if "world_id" in body:
		body.set("world_id", WORLD_ID)
	if "planet_center" in body:
		body.set("planet_center", planet_center)
	if "planet_radius" in body:
		body.set("planet_radius", planet_radius)
	VisitorGroundLaw.install(body, world_root, _provider, TILE_LIFT)
	# Land at the site: one radius up from the center, tilted toward
	# the meridian the locked sky promises (home frames the view).
	var dir: Vector3 = _provider.landing_dir() if _provider != null else Vector3(0, 1, 0)
	var land_h: float = float(_provider.walk_height(dir)) if _provider != null else 0.0
	body.global_position = world_root.global_position + dir * (planet_radius + TILE_LIFT + land_h + PLAYER_SKIN)
	if "velocity" in body:
		body.set("velocity", Vector3.ZERO)


## The last visitor leaving tears the globe down: the moon exists
## while it is watched (and re-derives identically on the next
## transit -- the seed never forgot).
func release_visitor(body: Node) -> void:
	if body == null or not is_instance_valid(body):
		return
	VisitorGroundLaw.restore(body)
	var pid: String = str(body.get("entity_id"))
	if pid != "":
		_visitors.erase(pid)
	if _visitors.is_empty():
		GameLog.info("GlobeMoon: last visitor gone -- the pale stone folds back into derivation")
		if _clipmap != null and _clipmap.has_method("async_shutdown"):
			_clipmap.async_shutdown()
		queue_free()


func _track_visitor(body: Node) -> void:
	if not body.has_signal("tree_exiting"):
		return
	if body.is_connected("tree_exiting", _on_visitor_leaving):
		return
	body.tree_exiting.connect(_on_visitor_leaving.bind(body))


func _on_visitor_leaving(body: Node) -> void:
	release_visitor(body)


## The regolith shell: grey, friction-true, collider ON (1.2 km sits
## far below the planar-shell stall threshold).
func _build_regolith() -> void:
	var shell := StaticBody3D.new()
	shell.name = "MoonShell"
	shell.physics_material_override = PhysicsMaterial.new()
	shell.physics_material_override.friction = 1.0
	shell.physics_material_override.bounce = 0.0
	# The drawn terrain is the clipmap now, so the base sphere is a hidden
	# backstop only (the terrain-conforming pad is the physics truth, the
	# globe_world law). The visible shell would read as a second ground.
	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = planet_radius
	col.shape = sphere
	col.disabled = true
	shell.add_child(col)
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = planet_radius + 0.5
	mesh.height = (planet_radius + 0.5) * 2.0
	mesh.radial_segments = 96
	mesh.rings = 48
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.62, 0.62, 0.64)
	mat.roughness = 1.0
	mesh.material = mat
	mi.mesh = mesh
	mi.name = "ShellVisual"
	mi.visible = false
	shell.add_child(mi)
	world_root.add_child(shell)


## AIRLESS SKY (top-10 win 10): the moon's own WorldEnvironment. It used to
## inherit whatever night sky the main world left behind (a green horizon
## band), because the scene authored no environment at all. Now: black vacuum
## with hard stars (starfield_sky.gdshader on the sky), a thin cool ambient
## fill (regolith bounce), no fog, no scattering, and a modest bloom so the
## sun disc and lit rims read as light.
func _build_moon_sky() -> void:
	var wenv := WorldEnvironment.new()
	wenv.name = "MoonEnvironment"
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = _build_star_sky()
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.42, 0.46, 0.58)
	e.ambient_light_energy = 0.24
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_white = 6.0
	e.tonemap_exposure = 1.0
	e.fog_enabled = false
	e.glow_enabled = true
	e.glow_intensity = 0.30
	e.glow_bloom = 0.03
	e.glow_hdr_threshold = 1.0
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	wenv.environment = e
	add_child(wenv)
	_moon_env = e
	# THE ENVIRONMENT SLOT (T074 live frame): GlobeWorld's own WorldEnvironment
	# is already registered when the moon is conjured, and a WorldEnvironment
	# that enters later does NOT take the World3D's slot -- the live moon kept
	# the main world's dusk sky and sun (blue gradient, no stars) even though
	# this one was in the tree. Push it onto the World3D explicitly; the
	# WorldEnvironment's own exit restores the main environment when the moon
	# folds back into derivation.
	var w3: World3D = get_world_3d()
	if w3 != null and w3.environment != e:
		w3.environment = e
	GameLog.info("GlobeMoon: airless sky pushed onto the World3D (was %s)" % str(w3 != null and w3.environment == e))


## The moon's star sky: the airless starfield shader on a cached Sky resource
## (QUALITY mode: the vacuum is still, so it is drawn once, not per frame).
func _build_star_sky() -> Sky:
	var sky := Sky.new()
	var sh: Shader = load(STARFIELD_SHADER)
	if sh != null:
		var mat := ShaderMaterial.new()
		mat.shader = sh
		sky.sky_material = mat
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	return sky


## THE LUNAR SUN (top-10 win 10): one harsh white key light with shadows.
## The moon scene authored no light at all, so the regolith was lit only by
## whatever environment the main world left behind. The sun sits high over
## the landing site from the side Earth hangs on, so the crater rim lip, the
## return gate and the Earth disc all read in one daylight.
func _build_moon_sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "MoonSun"
	var ldir: Vector3 = _provider.landing_dir().normalized() if _provider != null else Vector3(0, 1, 0)
	var side: Vector3 = _landing_side(ldir)
	var fwd: Vector3 = ldir.cross(side).normalized()
	var from_dir: Vector3 = (ldir * 0.70 + side * 0.48 + fwd * 0.52).normalized()
	sun.light_color = Color(1.0, 0.98, 0.94)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 180.0
	sun.directional_shadow_fade_start = 0.85
	add_child(sun)
	var up: Vector3 = Vector3.UP if absf(from_dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	sun.look_at_from_position(Vector3.ZERO, -from_dir, up)
	_moon_sun = sun


## The tangent perpendicular to the landing meridian (the "side" axis of the
## landing frame). Pure helper for the sun and the Earth orientation.
func _landing_side(ldir: Vector3) -> Vector3:
	var s: Vector3 = ldir.cross(Vector3(0, 0, 1))
	if s.length_squared() < 0.0001:
		s = ldir.cross(Vector3.RIGHT)
	return s.normalized()


## THE TERRAIN (labs/prd-clipmap.md 10): the SAME clipmap renderer that
## draws the main world now draws the moon, backed by MoonProvider. Real
## heightfield + props, and a terrain-conforming collider under the body.
func _build_terrain() -> void:
	_provider = MoonProviderScript.new()
	_clipmap = ClipmapScript.new()
	_clipmap.configure(planet_radius, 7.0, world_root, _provider)
	_clipmap.set_planet_center(planet_center)
	var os = get_node_or_null("/root/OceanService")
	if os != null and os.has_method("set_planet_center"):
		os.set_planet_center(planet_center)
	_clipmap.terrain_on = true
	_clipmap.build_all()
	_pad = SurfacePadScript.new()
	_pad.build(world_root, _provider, planet_radius, TILE_LIFT)


## Terrain-only read at a world position (the player's mobility law
## samples this seam so its perch check compares the walk surface with
## THIS world's drawn terrain, never the main world's TerrainGen).
func terrain_h_at(wpos: Vector3) -> float:
	if _clipmap == null:
		return 0.0
	return _clipmap.terrain_h((wpos - planet_center).normalized())


## THE BUILDER'S POOL (S16.6): the crater the moon DECLARES
## (data/oceans/ocean_lunar_crater.tres) is a gigantic inland sea whose
## water is drawn by the SHARED clipmap standing-water sheet -- the sheet
## follows `provider.water_surface(dir)` over the sphere, so a 380 m cap at
## radius 1188 is drawn as a real curved sea, no bespoke disc (the render
## twin of the swim law; the same sheet draws the main world's rivers). The
## marker node keeps the pool legible as a named landmark (probes, minimap,
## future content); the SHAPE is the declaration's, the PAINT is the
## clipmap's, the PHYSICS is OceanService's.
func _build_crater_landmark() -> void:
	if _provider == null:
		return
	var jug := Node3D.new()
	jug.name = "BuilderPool"
	# The crater's own direction, at the waterline radius (the pool's heart).
	jug.position = _provider.crater_dir() * _provider.crater_water_radius()
	world_root.add_child(jug)
	GameLog.info("GlobeMoon: the Builder's Pool is declared (%.0f m sea, waterline r=%.0f m)" % \
			[_provider.crater_pool_ang() * planet_radius, _provider.crater_water_radius()])


## The ride home: a return Moon Gate at the landing site naming main.
## It stands UNDER the world root so it frees with the globe.
func _build_landing_gate() -> void:
	var gate_script: GDScript = load("res://entities/moon_gate.gd")
	if gate_script == null:
		return
	_return_gate = gate_script.new()
	_return_gate.name = "ReturnGate"
	_return_gate.set("target_world", "main")
	_return_gate.set("display_name", "Earthward Gate")
	# The ride home obeys the same sky law (a window opens both ways
	# -- phase alignment is symmetric in the relation). The return
	# gate carries the hatch too: the dev crew never gets stranded
	# behind an unfavorable sky on the moon the dev work lives on.
	_return_gate.set("window_law", true)
	_return_gate.set("dev_hatch", true)
	# Stand the gate UPRIGHT on the moon's own radial, flush on the drawn
	# ground, and a few metres off the arrival point. A default Node3D basis
	# is world +Y, and the landing site is ~22.5 deg off +Y, so the gate
	# leaned 22.5 deg off the ground normal; it also sat +0.2 m above the
	# drawn surface and on the arrival point (inside the visitor).
	var ldir: Vector3 = _provider.landing_dir() if _provider != null else Vector3(0, 1, 0)
	ldir = ldir.normalized()
	var lh: float = float(_provider.walk_height(ldir)) if _provider != null else 0.0
	var ground: Vector3 = ldir * (planet_radius + TILE_LIFT + lh)
	var side: Vector3 = ldir.cross(Vector3(0, 0, 1))
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var gate_pos: Vector3 = ground + side * 2.6
	var gdir: Vector3 = gate_pos.normalized()
	var gh: float = float(_provider.walk_height(gdir)) if _provider != null else 0.0
	gate_pos = gdir * (planet_radius + TILE_LIFT + gh)
	_return_gate.position = gate_pos
	world_root.add_child(_return_gate)
	SeatLaw.face(_return_gate, ground - gate_pos, gdir)
	# No main-world marker here: the main world's own world_root registers
	# in "world_root_main" at boot (GlobeWorld._ready), so the Earthward
	# Gate's _destination_root resolves the REAL home root and its
	# receive_visitor runs. A marker under this globe's world_root used to
	# win that lookup and kept the returning visitor inside the moon's
	# frame (the hero came home floating 1000 m over the sea).


## Earthrise: home hangs over the locked meridian (S16.4 entity).
## T077-SYN-R7BHC: the registry's locked-moon vector is (-1, 0, 0) on the
## equator plane, and the landing sits 22.5 deg off the pole -- so the disc hung
## BELOW the landing horizon and no visitor ever saw Earth. The sky frame is
## turned so Earth rises over the crater rim (EARTH_ELEV_DEG above the local
## horizon), and the disc's own tick runs from _drive_earthrise so its
## terminator always faces the visitor (a gibbous Earth, never a new moon).
func _build_earthrise() -> void:
	var sky_script: GDScript = load("res://entities/parent_sky.gd")
	if sky_script == null:
		return
	_parent_sky = sky_script.new()
	_parent_sky.set("world_id", WORLD_ID)
	# THE THIRD-PERSON CAMERA'S FAR PLANE IS 4000 m (globe_world camera rig),
	# so ParentSky's default 8000 m disc was clipped in every live frame. Seat
	# it at EARTH_SKY_DISTANCE: the 26-36 deg disc stays inside the far plane
	# (its limb reads ~3000 m from the landing eye) and its angular size from
	# the landing flat is set by the same formula (radius = dist * tan(ang)).
	_parent_sky.set("sky_distance", EARTH_SKY_DISTANCE)
	add_child(_parent_sky)
	_orient_earthrise()


## Where Earth hangs in the moon sky: EARTH_ELEV_DEG above the landing horizon,
## in the tangent direction of the crater (so it stands over the Builder's Pool).
func _earth_rise_dir() -> Vector3:
	var ldir: Vector3 = _provider.landing_dir().normalized() if _provider != null else Vector3(0, 1, 0)
	var cdir: Vector3 = _provider.crater_dir().normalized() if _provider != null else Vector3(0, 1, 0)
	var tangent: Vector3 = cdir - ldir * cdir.dot(ldir)
	if tangent.length_squared() < 0.0001:
		tangent = ldir.cross(Vector3.RIGHT)
	tangent = tangent.normalized()
	var el: float = deg_to_rad(EARTH_ELEV_DEG)
	return (ldir * cos(el) + tangent * sin(el)).normalized()


## Take over the ParentSky tick and compute where Earth hangs (_earth_dir).
## ParentSky places the disc with look_at_from_position(local_pos, ...), so a
## rotated sky frame would not move it; _drive_earthrise seats the disc on the
## earthrise vector itself every tick instead.
func _orient_earthrise() -> void:
	if _parent_sky == null:
		return
	_earth_dir = _earth_rise_dir()
	_parent_sky.set_process(false)
	_drive_earthrise(0.0)


## Drive ParentSky's disc by hand: seat it on the earthrise vector (above the
## landing horizon, over the crater), then pin its sun so the hemisphere
## facing the moon is lit (a slightly gibbous Earth: the terminator shows on
## one edge, never a new-moon silhouette).
func _drive_earthrise(delta: float) -> void:
	if _parent_sky == null or not is_instance_valid(_parent_sky):
		return
	if _parent_sky.has_method("_process"):
		_parent_sky.call("_process", delta)
	var disc: MeshInstance3D = _parent_sky.get_node_or_null("ParentDisc") as MeshInstance3D
	if disc == null:
		return
	var hub: Vector3 = _parent_sky.global_position
	if _earth_dir != Vector3.ZERO and disc.visible:
		disc.global_position = hub + _earth_dir * float(_parent_sky.get("sky_distance"))
		disc.look_at(hub, Vector3.UP)
	if _earth_mat == null and disc.mesh != null and disc.mesh.material is ShaderMaterial:
		_earth_mat = disc.mesh.material as ShaderMaterial
	if _earth_mat != null and _earth_dir != Vector3.ZERO:
		var side: Vector3 = _earth_dir.cross(Vector3.UP)
		if side.length_squared() < 0.0001:
			side = _earth_dir.cross(Vector3.RIGHT)
		_earth_mat.set_shader_parameter("sun_dir", (-_earth_dir * 0.88 + side.normalized() * 0.42).normalized())


func _process(delta: float) -> void:
	_drive_earthrise(delta)
	if _visitors.is_empty():
		return
	var body = _visitors.values()[0]
	if body == null or not is_instance_valid(body):
		return
	# THE SHARED SWIM LAW (S14/S16.6): every body on the pale stone rides the
	# ONE sampler -- declare an OceanVolume and the body ticks through
	# OceanService; the moon supplies the world-local frame (the crater is
	# radial about world_root, the same frame the pool declares). This is the
	# "just a call" seam: the moon adds NO swim code, it feeds positions.
	_deliver_swim(body, delta)
	if _clipmap != null:
		_clipmap.update(body.global_position - world_root.global_position)
	if _pad != null:
		_pad.update(body.global_position, world_root.global_position)


## Feed one body through the shared ocean sampler (the swim law's one reader
## on the moon). World-local position (world_root-local planet coords) is the
## frame the crater volume declares in; a body with no entity id is skipped.
func _deliver_swim(body: Node, delta: float) -> void:
	var svc = get_node_or_null("/root/OceanService")
	if svc == null or not svc.has_method("tick_swimmer"):
		return
	var pid: String = ""
	if "entity_id" in body:
		pid = str(body.entity_id)
	elif "player_id" in body:
		pid = str(body.player_id)
	if pid == "":
		return
	var local: Vector3 = body.global_position - world_root.global_position
	svc.tick_swimmer(pid, local, delta)


## The moon band the visitor stands in (T126): the provider's biome law names
## the BiomeBand place id, so the arrival readout and ledger see the same
## three bands the surface table paints. Empty before the provider exists.
func band_id_at(global_pos: Vector3) -> String:
	if _provider == null:
		return ""
	var d: Vector3 = global_pos - world_root.global_position
	if d.length() < 1.0:
		return ""
	return str(_provider.band_id(d))


func _moon_data():
	var scope = get_node_or_null("/root/ScopeService")
	if scope != null and scope.has_method("world_data"):
		return scope.world_data(WORLD_ID)
	var reg = WorldRegistryScript.new()
	reg.load_worlds()
	return reg.get_world(WORLD_ID)


func _epoch_days() -> float:
	var svc = get_node_or_null("/root/SignService")
	if svc != null and svc.has_method("sky_epoch_days"):
		return svc.sky_epoch_days()
	return float(Time.get_unix_time_from_system()) / 86400.0
