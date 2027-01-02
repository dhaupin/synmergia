## test_instance_seat -- every planar instanced room stands up, and so does
## everything inside it.
##
## Instances are PLANAR by contract (core/schemas/instance_contract.gd, locked
## decision 3): gravity pulls straight down, UP is world +Y, and radial gravity
## never reaches a room. That promise is what makes the arena family a
## DIFFERENT orientation law from the globe family, so it needs its own gate:
## a room that inherited a globe seat's tilt, or a body that was rotated where
## it was placed, would look wrong and nothing else would measure it.
##
## The globe gates (`test_world_orientation`, `test_moon_seat`,
## `test_underworld_seat`) judge a body against the radial of its own planet
## frame. Here the seat is the room's floor, so every leg asks the simpler and
## stricter question: is this body's up world +Y?
##
## Rooms swept, each built from its OWN authored zone record (never a literal):
##   zone_arena_coliseum  ELIMINATION, half 60 m, perimeter pillars
##   zone_arena_sandpit   TEAM_DEATHMATCH, half 110 m, midfield slabs
##   zone_royale_valley   ROYALE, half 200 m, no cover by design
##
## Legs, per room (each names the room and prints the measured degrees):
##   S1  the room root is level (the controller is not tilted)
##   S2  the floor slab is level, mesh and collision box
##   S3  the four perimeter walls are plumb
##   S4  every cover rock's up is world +Y (authored rows only; ROYALE says
##       plainly that it draws no cover)
##   S5  every decoration prop group stands up (a prop is placed at a yaw
##       only; the leaning blades inside a tuft are authored lean, not a seat)
##   S6  every fighter lands, and its body and its drawn mesh stand up
##   S7  fighters honour the contract: up_direction +Y, contract gravity
##   S8  negative control: a body a quarter turn off +Y measures ~90 deg
##   S9  ROYALE only: the sky drop throws bodies up and they stay upright;
##       a short glider landing still ends standing (bounded, named)
##   S10 the PLAYER body, first under the globe (it stands on the globe's
##       radial, ~90 deg off the room floor), then moved into the room by the
##       bout door: it stands on the room floor, no planet frame owns it, and
##       it really lands on the room's floor slab.
##
## Run: godot --headless --path game --script res://tests/test_instance_seat.gd
extends SceneTree

const Contract = preload("res://core/schemas/instance_contract.gd")

const ARENA_SCRIPT: String = "res://scenes/instances/arena_instance.gd"
const ZONE_DIR: String = "res://data/zones/"
## A body whose up matches world +Y within this is upright. The defect this
## gate exists to catch is a seat tilt (tens of degrees), not render noise.
const TOL_DEG: float = 2.0
## Planar free fall from a 1 m spawn seat at 20 m/s2 lands in about 0.3 s;
## this leaves room for a slow host.
const SETTLE_FRAMES: int = 150
## The ROYALE glider opens at its 6 m gate and sinks gently; the short landing
## leg is staged low so the wait is seconds, never the 160 m drop's ~35 s.
const GLIDE_STAGE_M: float = 5.0
const GLIDE_FRAMES: int = 420
## One real globe scene for the player leg (S10), at the shipped radius.
const OPEN_WORLD_M: float = 20000.0
const PLAYER_SCRIPT: String = "res://entities/globe_player.gd"
const SEAT_LAW_SCRIPT: String = "res://core/world/seat_law.gd"
## A player body falls 2 m onto the room floor in about 0.45 s at 20 m/s2.
const PLAYER_SETTLE_FRAMES: int = 150

## The arena rooms to sweep, keyed by their authored zone records.
const ROOMS: Array = [
	{"zone": "zone_arena_coliseum", "mode": "ELIMINATION", "half": 60.0},
	{"zone": "zone_arena_sandpit", "mode": "TEAM_DEATHMATCH", "half": 110.0},
	{"zone": "zone_royale_valley", "mode": "ROYALE", "half": 200.0},
]

var _pass: int = 0
var _fail: int = 0
var _room_id: String = "?"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var boot = load("res://tests/support/globe_boot.gd")
	var globe: Node = null
	if boot != null:
		globe = await boot.boot(self, OPEN_WORLD_M, "")
	for desc in ROOMS:
		await _leg_room(desc, globe, boot)
	if globe != null and boot != null:
		await boot.teardown(globe, self)
	print("INSTANCE SEAT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: [%s] %s%s" % [_room_id, label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: [%s] %s%s" % [_room_id, label, (" -- " + detail) if detail != "" else ""])


## The up of a node's own frame against world +Y, in degrees. -1 = unreadable.
func _up_deg(node: Node3D) -> float:
	if node == null or not is_instance_valid(node):
		return -1.0
	var up: Vector3 = node.global_transform.basis.y
	if up.length_squared() < 0.000001:
		return -1.0
	return rad_to_deg(up.normalized().angle_to(Vector3.UP))


## Worst node in a set, measured against world +Y, with the offenders named.
func _measure_up(label: String, nodes: Array, tol: float) -> void:
	if nodes.is_empty():
		_check(label, false, "no node in the set: nothing was measured")
		return
	var worst: Node3D = null
	var worst_deg: float = -1.0
	var offenders: Array = []
	for n in nodes:
		var node: Node3D = n as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var deg: float = _up_deg(node)
		if deg > worst_deg:
			worst_deg = deg
			worst = node
		if deg < 0.0 or deg > tol:
			offenders.append("%s %.2f deg" % [str(node.name), deg])
	_check(label, offenders.is_empty() and worst_deg >= 0.0,
		"%d nodes, worst %s %.2f deg off world +Y%s" % [
			nodes.size(),
			str(worst.name) if worst != null else "?",
			worst_deg,
			("; OFF: " + str(offenders)) if not offenders.is_empty() else ""])


func _leg_room(desc: Dictionary, globe: Node = null, boot = null) -> void:
	_room_id = str(desc["zone"])
	var zone = load(ZONE_DIR + _room_id + ".tres")
	if zone == null:
		_check("the authored zone record loads", false, ZONE_DIR + _room_id + ".tres")
		return
	var arena: GDScript = load(ARENA_SCRIPT)
	if arena == null:
		_check("the room controller loads", false, ARENA_SCRIPT)
		return
	var room: Node3D = arena.new()
	# The record lands BEFORE the tree: _ready builds the room from it.
	room.set("zone_data", zone)
	room.name = "SeatRoom_" + _room_id
	root.add_child(room)
	# _ready built the room synchronously; one frame lets the nodes enter.
	await process_frame
	await physics_frame

	var mode_wanted: int = int(Contract.InstanceMode[str(desc["mode"])])
	_check("S0 the room runs the mode its zone declares",
		int(room.call("bout_rules").get("mode")) == mode_wanted,
		"%s (zone radius %.0f m, half %.0f m)" % [
			str(desc["mode"]), float(zone.zone_radius), float(zone.zone_radius) * 0.5])

	# -- S1 the room root ------------------------------------------------
	_check("S1 the room root is level", _up_deg(room) < TOL_DEG,
		"room up %.3f deg off world +Y" % _up_deg(room))

	# -- S2 the floor ----------------------------------------------------
	var floor_body: Node3D = room.get("_floor")
	_check("S2a the room built a floor", floor_body != null)
	if floor_body != null:
		var floor_parts: Array = [floor_body]
		for c in floor_body.get_children():
			if c is Node3D:
				floor_parts.append(c)
		_measure_up("S2 the floor slab is level (collision box + drawn plane)", floor_parts, TOL_DEG)

	# -- S3 the perimeter walls -----------------------------------------
	var walls: Array = []
	for c in room.get_children():
		if c is StaticBody3D and c != floor_body and not str(c.name).begins_with("CoverRock_"):
			walls.append(c)
	_check("S3a the room is sealed by four perimeter walls", walls.size() == 4,
		"%d wall bodies" % walls.size())
	_measure_up("S3 every perimeter wall is plumb", walls, TOL_DEG)

	# -- S4 the cover ----------------------------------------------------
	var rocks: Array = []
	for c in room.get_children():
		if str(c.name).begins_with("CoverRock_"):
			rocks.append(c)
	var refusal: String = str(room.get("cover_refusal"))
	if mode_wanted == int(Contract.InstanceMode.ROYALE):
		# ROYALE draws no cover by design (terrain cover is the valley's).
		_check("S4 the ROYALE room draws no cover, as its record says",
			rocks.is_empty(), "%d rocks, cover_refusal '%s'" % [rocks.size(), refusal])
	else:
		_check("S4a the room resolved its authored cover", rocks.size() > 0 and refusal == "",
			"%d rocks, cover_refusal '%s'" % [rocks.size(), refusal])
		_measure_up("S4 every cover rock stands up", rocks, TOL_DEG)

	# -- S5 the decoration ----------------------------------------------
	var props: Array = []
	var prop_meshes: int = 0
	for c in room.get_children():
		if not str(c.name).begins_with("RoomProp"):
			continue
		props.append(c)
		for sub in c.get_children():
			if sub is MeshInstance3D:
				prop_meshes += 1
	_check("S5a the room decorated itself", props.size() >= 3,
		"%d prop groups, %d meshes" % [props.size(), prop_meshes])
	# A prop group is the SEAT (a yaw only). The meshes inside a tuft lean by
	# design, so the lean is authored shape, not a broken seat.
	_measure_up("S5 every decoration prop stands on the floor", props, TOL_DEG)

	# -- S6/S7 the fighters ----------------------------------------------
	var fighters: Array = []
	for team in range(2):
		var f = room.call("spawn_fighter", "%s_t%d" % [_room_id, team], team)
		if f != null:
			# A name is a receipt: an unnamed body prints as @CharacterBody3D@N
			# and a failure could not say WHICH body was off the floor.
			f.name = "SeatFighter_%s_t%d" % [_room_id, team]
			fighters.append(f)
	_check("S6a both teams got a fighter", fighters.size() == 2,
		"%d bodies" % fighters.size())
	if fighters.size() == 2:
		var landed: bool = false
		for _i in range(SETTLE_FRAMES):
			await physics_frame
			landed = true
			for f in fighters:
				if not bool(f.call("is_on_floor")):
					landed = false
					break
			if landed:
				break
		_check("S6b every fighter reached the floor", landed,
			"%s at y %.2f" % [str(fighters[0].name), (fighters[0] as Node3D).global_position.y])
		_measure_up("S6 fighters stand on the floor", fighters, TOL_DEG)
		var meshes: Array = []
		for f in fighters:
			for c in (f as Node).get_children():
				if c is MeshInstance3D:
					c.name = "SeatFighterMesh_%s" % str(f.name)
					meshes.append(c)
		_measure_up("S6b each fighter's drawn body stands up", meshes, TOL_DEG)
		var bad_contract: Array = []
		for f in fighters:
			var up: Vector3 = f.get("up_direction")
			var g: float = float(f.get("gravity_force"))
			if up.distance_to(Contract.UP_DIRECTION) > 0.0001 \
					or absf(g - Contract.GRAVITY_FORCE) > 0.0001:
				bad_contract.append("%s up=%s g=%.2f" % [str(f.name), str(up), g])
		_check("S7 fighters honour the planar contract (up +Y, contract gravity)",
			bad_contract.is_empty(), "OFF: " + str(bad_contract) if not bad_contract.is_empty()
			else "up %s, g %.1f" % [str(Contract.UP_DIRECTION), Contract.GRAVITY_FORCE])

	# -- S8 the measurement can say NO -----------------------------------
	var control := Node3D.new()
	control.name = "SeatControl"
	root.add_child(control)
	control.global_transform.basis = Basis(Vector3.RIGHT, deg_to_rad(90.0))
	var control_deg: float = _up_deg(control)
	_check("S8 negative control: a body a quarter turn off +Y measures as sideways",
		control_deg > 60.0, "%.1f deg off world +Y" % control_deg)
	control.free()

	# -- S9 the ROYALE drop and the glider landing ------------------------
	if mode_wanted == int(Contract.InstanceMode.ROYALE):
		await _leg_royale_drop(room, fighters)

	# -- S10 the player body in the room ----------------------------------
	await _leg_player(room, globe, boot)

	room.queue_free()
	await process_frame
	await process_frame


## ROYALE: the bout throws every fighter into the sky over the room centre and
## arms the wing. The drop is 0.8 x half (160 m over this valley), so this leg
## grades the drop's ORIENTATION and then lands one body from a staged 5 m
## seat -- waiting out the real drop's ~35 s glide would be a clock, not a law.
func _leg_royale_drop(room: Node3D, fighters: Array) -> void:
	if fighters.is_empty():
		_check("S9a a fighter is staged for the drop", false)
		return
	var pre_y: float = (fighters[0] as Node3D).global_position.y
	room.call("start_bout")
	# The drop is emitted deferred from start_bout.
	await process_frame
	await physics_frame
	var high: float = (fighters[0] as Node3D).global_position.y
	_check("S9a the bout throws fighters into the sky",
		high > pre_y + 50.0, "y %.1f m (was %.1f m)" % [high, pre_y])
	var wings: int = 0
	for f in fighters:
		if f.get("glider") != null:
			wings += 1
	_check("S9b the drop arms the glider on every fighter", wings == fighters.size(),
		"%d of %d armed" % [wings, fighters.size()])
	_measure_up("S9c a body in the drop still stands up", fighters, TOL_DEG)

	# The short landing: one body from a staged seat inside the wing's gate.
	var f = fighters[0]
	var gprof = load("res://data/movement_profiles/movement_glider.tres")
	_check("S9d the glider profile resolves", gprof != null,
		"res://data/movement_profiles/movement_glider.tres")
	if gprof == null:
		return
	if f.get("glider") == null:
		f.call("arm_glider", gprof)
	f.set("drop_height_m", GLIDE_STAGE_M - 1.0)
	(f as Node3D).global_position = Vector3(0.0, GLIDE_STAGE_M, 0.0)
	f.set("velocity", Vector3.ZERO)
	var landed: bool = false
	var frames: int = 0
	for _i in range(GLIDE_FRAMES):
		await physics_frame
		frames += 1
		if bool(f.call("is_on_floor")):
			landed = true
			break
	_check("S9e the glider landing ends on the floor", landed,
		"%d physics frames (%.2f s) from %.1f m" % [frames, float(frames) / 60.0, GLIDE_STAGE_M])
	var landing_deg: float = _up_deg(f)
	_check("S9f a landed glider body stands up", landing_deg >= 0.0 and landing_deg < TOL_DEG,
		"%.2f deg off world +Y, wing %s" % [
			landing_deg, "spent" if f.get("glider") == null else "still armed"])


## S10: the PLAYER body -- the one body the room never spawned -- measured in
## ONE real globe scene, before and after the bout door moves it.
##
## The bout door (`ScopeService.enter_room_scope`) reparents the hero under the
## room ROOT, and the room root carries the planar declaration, so the room's
## own node is what stands the hero. Before the door the hero is a child of the
## GLOBE, so the globe's radial is all it has: it stands ~90 deg off the room
## floor. That is the defect shape, measured rather than assumed, on the same
## body -- nothing but the declaration can explain the difference.
func _leg_player(room: Node3D, globe: Node, boot) -> void:
	var scope = root.get_node_or_null("ScopeService")
	var es = root.get_node_or_null("EntityService")
	var law: GDScript = load(SEAT_LAW_SCRIPT)
	var GP: GDScript = load(PLAYER_SCRIPT)
	var ready_ok: bool = scope != null and es != null and law != null and GP != null \
		and globe != null and is_instance_valid(globe)
	_check("S10a the room scope door, the registry, the seat law and a real globe scene are up",
		ready_ok, "scope=%s entities=%s law=%s player=%s globe=%s" % [
			str(scope != null), str(es != null), str(law != null), str(GP != null),
			str(globe != null and is_instance_valid(globe))])
	if not ready_ok:
		return
	var hero: Node3D = GP.new()
	hero.name = "SeatPlayerHero_%s" % _room_id
	hero.entity_id = "seat_hero_%s" % _room_id
	hero.display_name = "SeatPlayerHero"
	hero.level = 60
	globe.add_child(hero)
	await process_frame
	es.register_entity(hero, null, str(hero.entity_id))
	# A seat inside the floor slab of every room (the smallest half is 60 m).
	var seat := Vector3(4.0, 2.0, 4.0)
	hero.global_position = seat
	for _i in range(PLAYER_SETTLE_FRAMES):
		await physics_frame
	var before: float = _up_deg(hero)
	_check("S10b under the globe the hero stands on the globe's radial, not the room floor",
		before > 60.0, "%.1f deg off world +Y (the room floor)" % before)

	var pid: String = str(hero.entity_id)
	var entered: bool = scope.enter_room_scope(pid, room)
	_check("S10c the bout door moves the hero into the room", entered,
		"enter_room_scope('%s') -> %s" % [pid, str(entered)])
	hero.global_position = seat
	for _i in range(PLAYER_SETTLE_FRAMES):
		await physics_frame
	var after: float = _up_deg(hero)
	_check("S10d the hero stands on the room floor", after >= 0.0 and after < TOL_DEG,
		"%.2f deg off world +Y (was %.1f deg under the globe)" % [after, before])
	var owner: Node = law.planet_owner(hero)
	_check("S10e the seat law answers no planet frame for a body in the room", owner == null,
		"planet_owner -> %s" % (str(owner.name) if owner != null else "none"))
	var landed: bool = bool(hero.call("is_on_floor"))
	_check("S10f the hero landed on the room's floor slab", landed,
		"is_on_floor=%s at y %.2f" % [str(landed), hero.global_position.y])

	scope.exit_to_globe(pid, globe as Node3D)
	es.unregister_entity(hero)
	hero.queue_free()
	await process_frame
