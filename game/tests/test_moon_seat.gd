## test_moon_seat -- the zero-centre globe stands its wildlife on the radial.
##
## Round 120 found WHERE a planet frame comes from: presence, never value. The
## older laws asked `planet_center == Vector3.ZERO` and called that "no planet
## frame", so on a globe whose centre IS the world origin -- the 1200 m moon,
## the 100 m bench -- every wildlife body stood on world +Y and lay down. This
## gate proves the fix on the globe that had the bug, at the moon's authored
## radius, with real wildlife bodies (wolf, boar, hopper) seated on its surface.
##
## The moon is booted from its own scene (`globe_moon.tscn`), so its radius, its
## provider and its centre are the shipped ones. The centre of that world really
## is (0,0,0): that is the whole point, and M1 asserts it so this gate can never
## quietly test a globe that moved.
##
## Legs:
##   M1  the moon boots at its authored radius (1200 m) with its centre at the
##       world origin -- the precondition of the bug
##   M2  the frame is answered by PRESENCE at that zero centre (a body has a
##       planet frame, and its up is not world +Y)
##   M3  every wildlife body stands on its own radial (worst body named)
##   M4  the seat is ~90 deg off world +Y, so the retired world-up law is
##       measurably wrong here (the measure can say NO)
##   M5  negative control: a body left at world +Y at a wildlife seat measures
##       as sideways
##   M6  the resident NPC's up is the SAME law (no second copy of the frame)
##   M7  every wildlife face is on the horizon (a body stood up, not nose-down)
##   M8  every mounted wildlife model stands on the same radial
##
## Run: godot --headless --path game --script res://tests/test_moon_seat.gd
extends SceneTree

const MOON_SCENE := "res://scenes/worlds/globe_moon.tscn"
const SEAT_LAW_SCRIPT := "res://core/world/seat_law.gd"
const NPC_SCRIPT := "res://core/entities/npc_entity.gd"
const ENEMY_SCRIPT := "res://entities/enemy.gd"
const WILDLIFE := [
	"res://data/enemies/enemy_wolf.tres",
	"res://data/enemies/enemy_thistle_boar.tres",
	"res://data/enemies/enemy_field_hopper.tres",
]
## A standing body's up matches its own radial. Lying down measures ~90.
const BODY_TOL_DEG := 3.0
const LEVEL_TOL_DEG := 2.0
const FACE_TOL_DOT := 0.05
## The moon's authored radius, read from its own world record.
const MOON_M := 1200.0
## The clipmap's draw lift on the moon (mirrors globe_moon.TILE_LIFT).
const TILE_LIFT := 0.52
const SETTLE_FRAMES := 90
const MOUNT_WAIT_FRAMES := 120


var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _run() -> void:
	await process_frame
	await _leg_moon()
	print("MOON SEAT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _leg_moon() -> void:
	var law: GDScript = load(SEAT_LAW_SCRIPT)
	var packed: PackedScene = load(MOON_SCENE)
	_check("M1a the moon scene loads", packed != null and law != null)
	if packed == null or law == null:
		return
	var moon: Node3D = packed.instantiate()
	root.add_child(moon)
	for _i in range(SETTLE_FRAMES):
		await physics_frame

	var radius: float = float(moon.get("planet_radius"))
	var center: Vector3 = moon.get("planet_center")
	_check("M1 the moon boots at 1200 m with its centre at the world origin",
		is_equal_approx(radius, MOON_M) and center.length() < 0.001,
		"radius %.0f m, centre %s (the zero-centre globe the bug lived on)" % [radius, str(center)])

	var world_root: Node3D = moon.get("world_root") as Node3D
	var provider = moon.get("_provider")
	_check("M1b the moon has a world root and a ground law", world_root != null and provider != null)
	if world_root == null or provider == null:
		moon.queue_free()
		return

	# -- stage the wildlife on the moon's own surface ----------------------
	# One body per authored template, each on its own radial. The seats are on
	# the moon's EQUATOR, not at its landing site: the landing site stands only
	# 27.6 deg off world +Y (measured), where the retired world-up law is nearly
	# right and could not be told apart from the fix. An equatorial seat is ~90
	# deg off world +Y, so a body that forgot its frame lies down visibly.
	# A body is parented under the world root before its position is set,
	# because the spawn door sets global_position AFTER add_child and the stand
	# law runs on the first physics frame in the tree.
	var EnemyScript = load(ENEMY_SCRIPT)
	var seats: Array = []
	var base: Vector3 = provider.landing_dir().normalized()
	var equator: Vector3 = base - Vector3.UP * base.dot(Vector3.UP)
	if equator.length_squared() < 0.001:
		equator = Vector3.RIGHT
	equator = equator.normalized()
	for i in range(WILDLIFE.size()):
		seats.append(equator.rotated(Vector3.UP, deg_to_rad(25.0 * float(i))).normalized())
	var bodies: Array = []
	for i in range(WILDLIFE.size()):
		var data = load(str(WILDLIFE[i]))
		if data == null:
			continue
		var body: Node3D = EnemyScript.new()
		body.enemy_data = data
		# A name of its own: the fail line must say WHICH body is off, and an
		# unnamed Node3D reports an engine handle nobody can trace.
		body.name = "MoonWildlife%d" % i
		world_root.add_child(body)
		var dir: Vector3 = seats[i]
		var h: float = float(provider.walk_height(dir))
		body.global_position = world_root.global_position + dir * (radius + TILE_LIFT + h + 1.0)
		bodies.append(body)
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	_check("M1c the moon seats wildlife bodies to judge", bodies.size() == WILDLIFE.size(),
		"%d of %d wildlife bodies on the moon" % [bodies.size(), WILDLIFE.size()])
	if bodies.is_empty():
		moon.queue_free()
		return

	# -- PRESENCE answers the frame, even at a zero centre -----------------
	var probe: Node3D = bodies[0]
	var up: Vector3 = law.planet_up(probe)
	var radial: Vector3 = (probe.global_position - center).normalized()
	_check("M2 a zero centre still answers the planet frame (presence, not value)",
		bool(law.has_planet_frame(probe)) and up.dot(radial) > 0.999
			and up.angle_to(Vector3.UP) > 0.2,
		"frame owned by %s, up %s vs radial %s (%.1f deg off world +Y)" % [
			str(law.planet_owner(probe).name), str(up), str(radial),
			rad_to_deg(up.angle_to(Vector3.UP))])

	# -- every wildlife body stands on its own radial ----------------------
	var offenders: Array = []
	var worst_name: String = "?"
	var worst_deg: float = -1.0
	var worst_world_up: float = -1.0
	var worst_face: float = -1.0
	for b in bodies:
		var body: Node3D = b as Node3D
		var seat: Vector3 = (body.global_position - center).normalized()
		var body_up: Vector3 = body.global_transform.basis.y.normalized()
		var deg: float = rad_to_deg(body_up.angle_to(seat))
		var world_deg: float = rad_to_deg(seat.angle_to(Vector3.UP))
		var face_dot: float = absf((-body.global_transform.basis.z).normalized().dot(seat))
		if deg > worst_deg:
			worst_deg = deg
			worst_name = str(body.name)
			worst_world_up = world_deg
			worst_face = face_dot
		if deg > BODY_TOL_DEG:
			offenders.append("%s %.1f deg" % [str(body.name), deg])
	_check("M3 every moon wildlife body stands on its own radial", offenders.is_empty(),
		"%d bodies, worst %s %.2f deg%s" % [bodies.size(), worst_name, worst_deg,
			("; OFF: " + str(offenders)) if not offenders.is_empty() else ""])
	_check("M4 the seat is far off world +Y, so world-up would be measurably wrong",
		worst_world_up > 30.0,
		"worst seat stands %.1f deg off world +Y (the retired law would tilt it that far)" % worst_world_up)
	_check("M7 every wildlife face is on the horizon (not nose-down)",
		worst_face < FACE_TOL_DOT,
		"worst |face . radial| = %.3f (%s)" % [worst_face, worst_name])

	# -- the measure can say NO --------------------------------------------
	var flat := Node3D.new()
	flat.name = "MoonNegativeControl"
	root.add_child(flat)
	flat.global_position = probe.global_position
	var control: float = float(law.tilt_deg(flat, radial))
	_check("M5 negative control: a world-up body at this seat measures as sideways",
		control > 60.0, "%.1f deg off this seat's radial" % control)
	flat.free()

	# -- the resident body reads the ONE law, not a second copy ------------
	# The NPC stand law used to resolve the planet frame itself, through the
	# local player, and it read a centre of (0,0,0) as "no frame". Ask the old
	# copy's own door: it must now answer exactly what the one law answers.
	var NpcScript = load(NPC_SCRIPT)
	if NpcScript != null:
		var npc: Node3D = NpcScript.new()
		world_root.add_child(npc)
		var ndir: Vector3 = seats[1]
		npc.global_position = world_root.global_position + ndir * (radius + TILE_LIFT
			+ float(provider.walk_height(ndir)) + 1.0)
		for _i in range(SETTLE_FRAMES):
			await physics_frame
		var npc_copy: Vector3 = npc.call("surface_up")
		var npc_law: Vector3 = law.planet_up(npc)
		var npc_tilt: float = rad_to_deg(npc.global_transform.basis.y.normalized().angle_to(
			(npc.global_position - center).normalized()))
		_check("M6 the resident NPC's up is the ONE law (no second copy of the frame)",
			npc_copy.dot(npc_law) > 0.9999 and npc_tilt < BODY_TOL_DEG,
			"copy %s vs law %s, body %.2f deg off its radial" % [
				str(npc_copy), str(npc_law), npc_tilt])
		npc.queue_free()

	# -- the wildlife MODELS stand on the same radial ----------------------
	var mounted: int = 0
	var model_offenders: Array = []
	var worst_model_deg: float = -1.0
	var worst_model_name: String = "?"
	for _i in range(MOUNT_WAIT_FRAMES):
		mounted = 0
		for b in bodies:
			if (b as Node3D).get_node_or_null("ModelRoot") != null:
				mounted += 1
		if mounted > 0:
			break
		await process_frame
	for b in bodies:
		var body: Node3D = b as Node3D
		var model: Node3D = body.get_node_or_null("ModelRoot") as Node3D
		if model == null:
			continue
		var seat: Vector3 = (body.global_position - center).normalized()
		var deg: float = rad_to_deg(model.global_transform.basis.y.normalized().angle_to(seat))
		if deg > worst_model_deg:
			worst_model_deg = deg
			worst_model_name = str(body.name)
		if deg > LEVEL_TOL_DEG:
			model_offenders.append("%s %.1f deg" % [str(body.name), deg])
	_check("M8 every mounted wildlife model stands on the same radial",
		mounted > 0 and model_offenders.is_empty(),
		"%d of %d models mounted, worst %s %.2f deg%s" % [
			mounted, bodies.size(), worst_model_name, worst_model_deg,
			("; OFF: " + str(model_offenders)) if not model_offenders.is_empty() else ""])

	# -- M10 the RETURN GATE stands upright on the radial and flush ----------
	# A default Node3D basis is world +Y; the landing site is ~22.5 deg off
	# +Y, so the return gate leaned 22.5 deg off the ground normal. It also
	# sat +0.2 m above the drawn surface and on the arrival point.
	var gate: Node3D = moon.get("_return_gate") as Node3D
	if gate != null:
		var gdir: Vector3 = (gate.global_position - center).normalized()
		var gdeg: float = rad_to_deg(gate.global_transform.basis.y.normalized().angle_to(gdir))
		var gdrawn: float = radius + TILE_LIFT + float(provider.walk_height(gdir))
		var goff: float = (gate.global_position - center).length() - gdrawn
		_check("M10a the return gate stands upright on the moon's radial",
			gdeg < 1.0, "%.2f deg off its radial (a world +Y gate would lean 22.5 deg)" % gdeg)
		_check("M10b the return gate base sits on the drawn ground",
			absf(goff) < 0.02, "base %+.4f m above drawn ground" % goff)
		var ldir_g: Vector3 = provider.landing_dir().normalized()
		var arrive: Vector3 = center + ldir_g * (radius + TILE_LIFT + float(provider.walk_height(ldir_g)))
		var apart: float = gate.global_position.distance_to(arrive)
		_check("M10c the return gate does not stand on the visitor arrival point",
			apart > 1.5, "%.2f m from the arrival point" % apart)

	# -- M9 the VISITOR rides the DRAWN regolith, not the bare shell --------
	# receive_visitor used to leave ground_offset at 0 and no snap provider,
	# so the snap target was radius + SKIN while the clipmap draws at radius +
	# TILE_LIFT + ground_height. After physics settled, the feet hung above
	# the regolith (measured +6.8 cm at the landing flat in the live probe).
	var VisitorScript = load("res://entities/globe_player.gd")
	if VisitorScript != null:
		var visitor: CharacterBody3D = VisitorScript.new()
		visitor.name = "MoonSeatVisitor"
		visitor.entity_id = "moon_seat_visitor"
		var vcol := CollisionShape3D.new()
		vcol.name = "CollisionShape3D"
		var vshape := SphereShape3D.new()
		vshape.radius = 1.0
		vcol.shape = vshape
		visitor.add_child(vcol)
		world_root.add_child(visitor)
		moon.receive_visitor(visitor)
		var vdir_want: Vector3 = provider.landing_dir().normalized()
		var skin: float = float(visitor.get("SKIN"))
		var want_r: float = radius + TILE_LIFT + float(provider.walk_height(vdir_want)) + skin
		var spawn_r: float = (visitor.global_position - center).length()
		_check("M9a the visitor spawns SKIN above the DRAWN moon surface",
			absf(spawn_r - want_r) < 0.05, "spawn %.4f vs drawn+skin %.4f (%+.4f m)" % [
				spawn_r, want_r, spawn_r - want_r])
		for _i in range(SETTLE_FRAMES):
			await physics_frame
		var vdir: Vector3 = (visitor.global_position - center).normalized()
		var drawn_r: float = radius + TILE_LIFT + float(provider.walk_height(vdir))
		var settled_r: float = (visitor.global_position - center).length()
		var prov_raw = visitor.get("snap_height_provider")
		var prov: Callable = prov_raw if prov_raw is Callable else Callable()
		_check("M9b the visitor carries the moon ground law while visiting",
			absf(float(visitor.get("ground_offset")) - TILE_LIFT) < 0.001 and prov.is_valid(),
			"ground_offset=%.2f snap_provider_valid=%s" % [float(visitor.get("ground_offset")), str(prov.is_valid())])
		_check("M9c after physics settles the visitor still rides the drawn surface",
			absf(settled_r - (drawn_r + skin)) < 0.02,
			"settled offset %+.4f m above drawn (want %+.1f = SKIN)" % [settled_r - drawn_r, skin])
		world_root.remove_child(visitor)
		root.add_child(visitor)
		var after_raw = visitor.get("snap_height_provider")
		var after_prov: Callable = after_raw if after_raw is Callable else Callable()
		_check("M9d leaving the moon restores the body's own ground law",
			absf(float(visitor.get("ground_offset"))) < 0.001 and not after_prov.is_valid(),
			"ground_offset=%.2f snap_provider_valid=%s" % [float(visitor.get("ground_offset")), str(after_prov.is_valid())])
		visitor.queue_free()

	# -- M11 airless sky, luminous sun, Earth disc, crater-rim + regolith rocks ----
	# T073-SYN-CPQYS (top-10 win 10): the moon used to inherit the main world's
	# night sky (a green horizon band, no Earth in view) and authored no light.
	# It now carries its own black star-filled sky, a harsh white sun, an Earth
	# disc hanging above the landing horizon over the crater, and rock/boulder
	# specs for the crater rim, five secondary crater rims and the regolith.
	var env: Environment = moon.get("_moon_env") as Environment
	var star_code: String = ""
	if env != null and env.sky != null and env.sky.sky_material is ShaderMaterial:
		var smat: ShaderMaterial = env.sky.sky_material as ShaderMaterial
		if smat.shader != null:
			star_code = smat.shader.code
	_check("M11a the moon carries its own airless sky (black, hard stars, no fog, thin ambient)",
		env != null and env.background_mode == Environment.BG_SKY and not env.fog_enabled
			and env.ambient_light_energy < 0.4 and star_code.contains("shader_type sky")
			and star_code.contains("_star_layer") and star_code.contains("EYEDIR")
			and not star_code.contains("u_clouds"),
		"BG_SKY=%s fog=%s ambient=%.2f starfield=%s" % [
			str(env != null and env.background_mode == Environment.BG_SKY),
			str(env != null and env.fog_enabled),
			float(env.ambient_light_energy) if env != null else -1.0,
			str(star_code.contains("_star_layer"))])
	var msun: DirectionalLight3D = moon.get("_moon_sun") as DirectionalLight3D
	_check("M11b the moon has its own harsh white sun",
		msun != null and msun.light_energy > 1.0 and msun.light_color.r > 0.9,
		"sun=%s energy=%.2f" % [str(msun != null), msun.light_energy if msun != null else 0.0])
	var psky: Node3D = moon.get("_parent_sky") as Node3D
	var edisc: MeshInstance3D = psky.get_node_or_null("ParentDisc") as MeshInstance3D if psky != null else null
	var edir: Vector3 = (edisc.global_position - center).normalized() if edisc != null else Vector3.ZERO
	var ldir_m: Vector3 = provider.landing_dir().normalized()
	var e_elev: float = rad_to_deg(acos(clampf(edir.dot(ldir_m), -1.0, 1.0)))
	var emat: ShaderMaterial = edisc.mesh.material as ShaderMaterial if edisc != null and edisc.mesh != null else null
	var esun: Variant = emat.get_shader_parameter("sun_dir") if emat != null else null
	# The disc must sit INSIDE the third-person camera's 4000 m far plane at its
	# limb, or it clips away in every live frame (T074: 8000 m never rendered).
	var disc_r: float = float((edisc.mesh as SphereMesh).radius) if edisc != null and edisc.mesh != null else 0.0
	var eye: Vector3 = ldir_m * (float(moon.get("planet_radius")) + 3.0) + center
	var eye_d: float = eye.distance_to(edisc.global_position) if edisc != null else 0.0
	var limb_d: float = sqrt(maxf(eye_d * eye_d - disc_r * disc_r, 0.0))
	_check("M11c Earth disc hangs visible above the landing horizon (toward the crater), day side lit",
		edisc != null and edisc.visible and e_elev > 20.0 and e_elev < 45.0
			and absf((edisc.global_position - center).length() - 4200.0) < 2.0
			and limb_d < 4000.0
			and esun is Vector3 and (esun as Vector3).dot(-edir) > 0.2,
		"elevation %.1f deg over the landing horizon, radius %.0f m, limb %.0f m, sun dot %.2f" % [
			e_elev, (edisc.global_position - center).length() if edisc != null else 0.0,
			limb_d, (esun as Vector3).dot(-edir) if esun is Vector3 else -1.0])
	var w3m: World3D = moon.get_world_3d() if moon.is_inside_tree() else null
	_check("M11e the moon's airless environment owns the World3D slot (not the main world's sky)",
		w3m != null and w3m.environment == env,
		"world3d env is the moon's=%s" % str(w3m != null and w3m.environment == env))
	var rock_total: int = 0
	var boulder_total: int = 0
	var rim_total: int = 0
	var wet_total: int = 0
	var crater_ang: float = float(provider.crater_angular_radius())
	var pool_ang: float = float(provider.crater_pool_ang())
	for fi in range(20):
		for rs in provider.rock_specs(fi):
			rock_total += 1
			var ra: float = (rs.dir as Vector3).angle_to(provider.crater_dir())
			if ra > crater_ang and ra < crater_ang * 1.20:
				rim_total += 1
			if ra < pool_ang:
				wet_total += 1
		for bs in provider.boulder_specs(fi):
			boulder_total += 1
			var ba: float = (bs.dir as Vector3).angle_to(provider.crater_dir())
			if ba > crater_ang and ba < crater_ang * 1.20:
				rim_total += 1
			if ba < pool_ang:
				wet_total += 1
	_check("M11d the moon has crater-rim and regolith rock + boulder specs (none inside the pool)",
		rock_total >= 80 and boulder_total >= 40 and rim_total >= 50 and wet_total == 0,
		"%d rocks, %d boulders, %d on the rim ring, %d inside the pool" % [rock_total, boulder_total, rim_total, wet_total])

	moon.queue_free()
	await process_frame
