## test_dungeon_seat -- a dungeon's contents stand on the dungeon's OWN floor.
##
## A dungeon is an INSTANCE, and an instance is PLANAR by contract
## (`InstanceContract.gravity_contract()`: shape "planar", up +Y, gravity 20).
## A dungeon zone is a floating-origin room frame, not a patch of the planet: no
## landmark authors a globe anchor for either dungeon, so `RegionPins` answers
## null and a dungeon point is ROOM METRES (x east, z north, y 0 = the floor).
## This gate measures that, and it stages each body in the room frame it really
## stands in -- never on a globe radial, which would be a frame nobody gave it.
##
## Round 121 proved the planet frame has ONE owner (SeatLaw). The dungeon half of
## that question is the OPPOSITE answer and must be measured, not assumed: a room
## body has NO planet frame, so its up is world +Y, and the one law must say so
## instead of inventing a radial from a centre it does not own.
##
## Legs:
##   D0  the services and the seat law are up
##   D1  each dungeon zone record resolves, is instanced, and authors a floor
##       point that is inside the room and on the floor (numbers printed)
##   D2  the instance contract is PLANAR with up +Y (the frame a room obeys)
##   D3  neither dungeon has a globe anchor, so a dungeon point is room metres
##       (a body there is NOT on a radial, and this gate stages it that way)
##   D4  each dungeon opens a real room through the ZoneManager door
##   D5  the boss stands through the real spawn door (spec, body, floor point)
##   D6  the shelf's enemies spawn through the real direct door at room seats
##   D7  every dungeon body stands level: up +Y, worst body named in degrees
##   D8  every mounted model stands on the same +Y (boss included)
##   D9  the body's own up is the ONE seat law (no second copy), and it is +Y
##   D10 containment: every body lies inside the room, on its floor, off the
##       floating origin (a body at the origin or at 2x radius is a bug)
##   D11 negative control: a body tilted 90 deg measures 90 deg off the floor
##   D12 a dungeon body parented into the GLOBE scene stands on its room floor
##       (the room declares its planar frame; SeatLaw stops there), and the
##       same body without that declaration measures ~90 deg (fails-first).
##
## Run: godot --headless --path game --script res://tests/test_dungeon_seat.gd
extends SceneTree

const SEAT_LAW_SCRIPT := "res://core/world/seat_law.gd"
const ENEMY_SCRIPT := "res://entities/enemy.gd"
const CONTRACT := preload("res://core/schemas/instance_contract.gd")
const REGION_PINS := preload("res://core/world/region_pins.gd")

const DUNGEONS := ["zone_dungeon_forest_depths", "zone_dungeon_sunken_vault"]
## Both dungeon records declare capacity 5 (data/zones/). A rename is loud.
const EXPECTED_CAPACITY := 5
## A room body's up matches world +Y. A body on a planet radial measures ~90.
const BODY_TOL_DEG := 3.0
const MODEL_TOL_DEG := 2.0
## A body may stand a little proud of the room's own floor line, never under.
const FLOOR_TOL_M := 2.0
## A room's own space is a stated depth under the floor it derived from, so a
## seat that is only a few metres lower is still on the world's ground.
const ROOM_DEPTH_MIN_M := 100.0
## The landing step is the SERVICE's own answer (`room_landing_clear`): the
## room boss's reach plus a margin. A copy of the number here measured 3.0 m,
## which was exactly the Clockwork Saint's reach, so the gate agreed with a
## landing that stood inside the boss's blow.
## Feet, boss and room floor share ONE line. A metre of error is the defect
## this pins (a boss sunk into the slab), so the tolerance is tight.
const FLOOR_LINE_TOL_M := 0.10
## A body exactly on the floating origin has no seat: the old defect.
const ORIGIN_CLEAR_M := 1.0
## The model lane lands asynchronously (the content boot is slow on this host).
const SETTLE_FRAMES := 40
## Two seconds of room gravity (~120 physics frames at 60 Hz).
const LANDING_FRAMES := 120
const MOUNT_WAIT_FRAMES := 180
## The live world radius the note boots at (the shipped globe).
const OPEN_WORLD_M := 20000.0

var _pass: int = 0
var _fail: int = 0
## How many dungeon bodies were measured. A gate that measures nothing is a lie,
## so the report line asserts this is not zero.
var _measured: int = 0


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
	# This gate stages rooms and measures the seat law, not a horde fight.
	# Entering a dungeon room auto-starts its portal horde, and the wave mobs
	# walk into the standing hero and lift it off the floor line (measured:
	# the hero rode a Salt Wretch's hitbox to +0.57 m). Stage quiet rooms:
	# switch the automatic trigger off for the gate and restore it on exit.
	var horde = root.get_node_or_null("HordeEventService")
	var horde_auto: bool = bool(horde.get("auto_trigger_enabled")) if horde != null else false
	if horde != null:
		horde.set("auto_trigger_enabled", false)
	await _leg_dungeons()
	await _leg_player_seated()
	if horde != null:
		horde.set("auto_trigger_enabled", horde_auto)
	_check("D13 the gate measured dungeon bodies (no silently empty run)", _measured > 0,
		"%d bodies measured" % _measured)
	print("DUNGEON SEAT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## How far the door lands a body clear of the room seat. The SERVICE owns this
## number (its boss's reach plus a margin), so the gate reads it instead of
## holding a second copy.
func _landing_clear(instance_id: String) -> float:
	var ins = root.get_node_or_null("InstanceService")
	if ins == null or not ins.has_method("room_landing_clear"):
		return 0.0
	return float(ins.room_landing_clear(instance_id))


func _leg_dungeons() -> void:
	var svc = root.get_node_or_null("SpawnService")
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var law: GDScript = load(SEAT_LAW_SCRIPT)
	var EnemyScript: GDScript = load(ENEMY_SCRIPT)
	_check("D0 SpawnService + ZoneManager + DataService + the seat law are up",
		svc != null and zm != null and ds != null and law != null and EnemyScript != null,
		"spawn=%s zones=%s data=%s law=%s" % [str(svc != null), str(zm != null),
			str(ds != null), str(law != null)])
	if svc == null or zm == null or ds == null or law == null or EnemyScript == null:
		return
	if zm._zones.is_empty() and zm.has_method("load_zones"):
		zm.load_zones()

	# -- the contract: an instance is a PLANAR room ------------------------
	var contract: Dictionary = CONTRACT.gravity_contract()
	var up: Vector3 = contract.get("up_direction", Vector3.ZERO)
	_check("D2 the instance contract is PLANAR with up +Y (the frame a room obeys)",
		str(contract.get("shape", "")) == "planar" and up.dot(Vector3.UP) > 0.999,
		"shape '%s', up %s, gravity %.1f" % [str(contract.get("shape", "")), str(up),
			float(contract.get("gravity_force", 0.0))])

	var rooms: Array = []
	var bodies: Array = []
	for zone_id in DUNGEONS:
		var zone = ds.get_zone(zone_id)
		_check("D1a %s resolves from the catalog" % zone_id, zone != null)
		if zone == null:
			continue
		zm.register_zone(zone)
		var radius: float = float(zone.zone_radius)
		var capacity: int = int(zone.instance_capacity)
		_check("D1b %s declares itself an instance (capacity %d, radius %.0f m)" % [
				zone_id, capacity, radius],
			bool(zone.is_instanced) and capacity == EXPECTED_CAPACITY and radius > 0.0 and
				float(zone.instance_time_limit) > 0.0,
			"instanced=%s capacity=%d (want %d) radius=%.1f limit=%.0f s" % [
				str(zone.is_instanced), capacity, EXPECTED_CAPACITY, radius,
				float(zone.instance_time_limit)])

		# -- the floor: one law, two sources in order ----------------------
		var placed: Dictionary = svc.instance_boss_position(zone)
		var refusal: String = str(placed.get("refusal", ""))
		var floor_pt: Vector3 = placed.get("position", Vector3.ZERO)
		var seats: Array = zone.spawn_points if "spawn_points" in zone else []
		var authored: Vector3 = seats[0] if seats.size() > 0 else Vector3.ZERO
		var authored_wins: bool = not authored.is_zero_approx()
		_check("D1c %s resolves a floor point inside the room, on its own floor" % zone_id,
			refusal == "" and not floor_pt.is_zero_approx() and floor_pt.length() <= radius
				and absf(floor_pt.y) < 0.001,
			"floor %s (%s, %.2f m from the room origin, y %.3f; radius %.1f)" % [
				str(floor_pt), "authored spawn point" if authored_wins else "shelf centroid",
				floor_pt.length(), floor_pt.y, radius])

		# -- the frame: a dungeon is room-local, not a patch of the planet --
		var anchor: Variant = REGION_PINS.zone_globe_position(zone_id)
		_check("D3 %s is room-local: no landmark places it on the globe" % zone_id,
			anchor == null,
			"zone_globe_position -> %s (so its metres are ROOM metres, never a globe radial)" % str(anchor))

		# -- a real room, through the real door ----------------------------
		var instance_id: String = str(zm.create_instance(zone_id))
		_check("D4 %s opens a real room ('%s')" % [zone_id, instance_id], instance_id != "",
			"create_instance -> '%s' (rooms live: %d)" % [instance_id, zm._instances.size()])
		if instance_id == "":
			continue
		rooms.append(instance_id)

		# -- the room's OWN space: under the ground it opens from --------
		# The slab used to land on the world floor line under the village meadow,
		# so the physics pushed a seated body out of the hall onto the grass.
		var room_frame: Dictionary = zm.resolve_zone_or_room(instance_id)
		var room_seat: Vector3 = room_frame.get("seat", Vector3.ZERO)
		_check("D4b %s's room stands in its own space, clear of the world floor" % zone_id,
			room_seat.y <= floor_pt.y - ROOM_DEPTH_MIN_M
				and absf(room_seat.x - floor_pt.x) < 0.01
				and absf(room_seat.z - floor_pt.z) < 0.01,
			"zone floor %s -> room floor %s (%.1f m below, x/z kept)" % [
				str(floor_pt), str(room_seat), floor_pt.y - room_seat.y])

		# -- the boss, through the real spawn door -------------------------
		var spec: Dictionary = svc.world_boss_spec_for_zone(zone_id)
		var boss = svc.spawn_instance_boss(instance_id, zone, spec)
		var boss_ok: bool = boss != null and is_instance_valid(boss)
		if boss_ok:
			# A name of its own: a fail line must say WHICH body is off, and an
			# unnamed Node3D reports an engine handle nobody can trace.
			boss.name = "DungeonBoss_%s" % zone_id
		var boss_name: String = str(boss.name) if boss_ok else "none"
		var boss_pos: Vector3 = boss.global_position if boss_ok else Vector3.ZERO
		_check("D5 %s arms its boss through the real door (spec '%s')" % [
				zone_id, str(spec.get("spec_id", ""))],
			not spec.is_empty() and boss_ok and boss_pos.distance_to(room_seat) < 0.5,
			"boss '%s' at %s (room floor %s, %.3f m away, spec '%s')" % [boss_name, str(boss_pos),
				str(room_seat), boss_pos.distance_to(room_seat), str(spec.get("spec_id", ""))])
		if boss_ok:
			bodies.append({"body": boss, "zone": zone_id, "instance": instance_id,
				"radius": radius, "floor_y": room_seat.y})

		# -- the shelf's enemies, through the real direct door -------------
		var table = _table_for(ds, zone_id)
		var rows: Array = table.entries if table != null else []
		var spawned: int = 0
		if table != null:
			for i in range(rows.size()):
				if not (rows[i] is Dictionary):
					continue
				var row: Dictionary = rows[i]
				var tid: String = str(row.get("template_id", ""))
				if tid == "":
					continue
				# A room seat: the room's own floor point plus a small ring, so
				# two authored rows never stack on one point. A seat's DERIVATION
				# is the shelf law's (already measured at D1c); this gate measures
				# the body that stands on it.
				var ang: float = TAU * float(i) / float(maxi(rows.size(), 1))
				var seat: Vector3 = room_seat + Vector3(cos(ang) * 3.0, 0.0, sin(ang) * 3.0)
				var body = svc.spawn_enemy_direct(tid, seat, instance_id,
					int(row.get("level", 0)), -1, false)
				if body != null and is_instance_valid(body):
					body.name = "DungeonShelf_%s_%d" % [zone_id, i]
					bodies.append({"body": body, "zone": zone_id, "instance": instance_id,
						"radius": radius, "floor_y": room_seat.y})
					spawned += 1
		_check("D6 %s seats the shelf's enemies through the direct spawn door" % zone_id,
			spawned >= 3,
			"%d bodies from %d authored rows (table '%s')" % [spawned, rows.size(),
				str(table.id) if table != null else "MISSING"])

	for _i in range(SETTLE_FRAMES):
		await physics_frame
	_measured = bodies.size()

	# -- every dungeon body stands level on the room floor ----------------
	var offenders: Array = []
	var worst_name: String = "?"
	var worst_deg: float = -1.0
	for rec in bodies:
		var body: Node3D = rec["body"] as Node3D
		var body_up: Vector3 = body.global_transform.basis.y.normalized()
		var deg: float = rad_to_deg(body_up.angle_to(Vector3.UP))
		if deg > worst_deg:
			worst_deg = deg
			worst_name = "%s (%s)" % [str(body.name), str(rec["zone"])]
		if deg > BODY_TOL_DEG:
			offenders.append("%s %.1f deg" % [str(body.name), deg])
	_check("D7 every dungeon body stands level on the room floor (up +Y)",
		not bodies.is_empty() and offenders.is_empty(),
		"%d bodies, worst %s %.2f deg off +Y%s" % [bodies.size(), worst_name, worst_deg,
			("; OFF: " + str(offenders)) if not offenders.is_empty() else ""])

	# -- the ONE law answers +Y in a room, and nothing answers it twice ----
	var copy_offenders: Array = []
	for rec in bodies:
		var body: Node3D = rec["body"] as Node3D
		var own: Vector3 = body.call("_surface_up") if body.has_method("_surface_up") else Vector3.ZERO
		var law_up: Vector3 = law.planet_up(body)
		if own.distance_to(law_up) > 0.001 or law_up.dot(Vector3.UP) < 0.9999:
			copy_offenders.append("%s own %s vs law %s" % [str(body.name), str(own), str(law_up)])
	var frame_owners: Array = []
	for rec in bodies:
		# A room body has NO planet frame. A frame here would be one the room
		# never owned (the second-source defect, in the other direction).
		if bool(law.has_planet_frame(rec["body"])):
			frame_owners.append(str((rec["body"] as Node).name))
	_check("D9 the body's up is the ONE seat law, and a room body owns no planet frame",
		not bodies.is_empty() and copy_offenders.is_empty() and frame_owners.is_empty(),
		"%d bodies agree with SeatLaw and stand on +Y; frames invented: %s" % [
			bodies.size(), str(frame_owners) if not frame_owners.is_empty() else "none"])

	# -- containment: inside the room, on the floor, off the origin --------
	var contained_offenders: Array = []
	var farthest_m: float = 0.0
	var farthest_name: String = "?"
	for rec in bodies:
		var body: Node3D = rec["body"] as Node3D
		var radius: float = float(rec["radius"])
		var pos: Vector3 = body.global_position
		var flat_m: float = Vector2(pos.x, pos.z).length()
		var dist: float = pos.length()
		var floor_y: float = float(rec.get("floor_y", 0.0))
		if dist > farthest_m:
			farthest_m = dist
			farthest_name = str(body.name)
		if dist > radius or absf(pos.y - floor_y) > FLOOR_TOL_M or flat_m < ORIGIN_CLEAR_M:
			contained_offenders.append("%s at %s (%.1f m out, y %.2f)" % [
				str(body.name), str(pos), dist, pos.y])
	_check("D10 every dungeon body is inside its room, on the floor, off the origin",
		not bodies.is_empty() and contained_offenders.is_empty(),
		"%d bodies, farthest %s %.1f m from its room origin (floor tolerance %.1f m, origin clear %.1f m)%s" % [
			bodies.size(), farthest_name, farthest_m, FLOOR_TOL_M, ORIGIN_CLEAR_M,
			("; OUT: " + str(contained_offenders)) if not contained_offenders.is_empty() else ""])

	# -- the measure can say NO -------------------------------------------
	var tilted := Node3D.new()
	tilted.name = "DungeonNegativeControl"
	tilted.basis = Basis(Vector3.RIGHT, deg_to_rad(90.0))
	root.add_child(tilted)
	tilted.global_position = Vector3(4.0, 0.0, 0.0)
	var control: float = float(law.tilt_deg(tilted, Vector3.UP))
	_check("D11 negative control: a body tilted 90 deg measures 90 deg off the floor",
		control > 85.0 and control < 95.0, "%.1f deg off +Y" % control)
	tilted.free()

	# -- the mounted models stand on the same floor -----------------------
	var declared: int = 0
	for rec in bodies:
		if "planar_seat" in rec["body"] and bool((rec["body"] as Node).get("planar_seat")):
			declared += 1
	_check("D9b every dungeon body spawned by a real door declares its room frame",
		not bodies.is_empty() and declared == bodies.size(),
		"%d of %d bodies carry planar_seat (spawned with a room id through the real doors)" % [
			declared, bodies.size()])

	var mounted: int = 0
	for _i in range(MOUNT_WAIT_FRAMES):
		mounted = 0
		for rec in bodies:
			if (rec["body"] as Node3D).get_node_or_null("ModelRoot") != null:
				mounted += 1
		if mounted == bodies.size():
			break
		await process_frame
	var model_offenders: Array = []
	var worst_model_deg: float = -1.0
	var worst_model_name: String = "?"
	for rec in bodies:
		var body: Node3D = rec["body"] as Node3D
		var model: Node3D = body.get_node_or_null("ModelRoot") as Node3D
		if model == null:
			continue
		var deg: float = rad_to_deg(model.global_transform.basis.y.normalized().angle_to(Vector3.UP))
		if deg > worst_model_deg:
			worst_model_deg = deg
			worst_model_name = str(body.name)
		if deg > MODEL_TOL_DEG:
			model_offenders.append("%s %.1f deg" % [str(body.name), deg])
	_check("D8 every mounted dungeon model stands on the same floor (+Y)",
		mounted > 0 and model_offenders.is_empty(),
		"%d of %d models mounted, worst %s %.2f deg%s" % [mounted, bodies.size(),
			worst_model_name, worst_model_deg,
			("; OFF: " + str(model_offenders)) if not model_offenders.is_empty() else ""])

	# -- the live-door frame: a room body inside the GLOBE scene ----------
	await _leg_globe_hosted(law, EnemyScript, ds, svc, rooms)

	for instance_id in rooms:
		zm.destroy_instance(str(instance_id))


## The routing leg: the spawn doors parent under `current_scene`, so a dungeon
## room hosted in the globe scene used to hand every dungeon body the PLANET
## frame -- a body standing 90 deg off its own room floor. The door now declares
## the room frame (`planar_seat`, SpawnService._declare_room_frame) and the ONE
## law stops there. The second half stages the same body WITHOUT that
## declaration, so the leg cannot pass by measuring nothing.
func _leg_globe_hosted(law: GDScript, EnemyScript: GDScript, ds, svc, rooms: Array) -> void:
	if rooms.is_empty():
		_check("D12 a dungeon body inside the globe scene stands on its room floor", false,
			"no room was opened, so the hosted frame was NOT measured")
		return
	var boot = load("res://tests/support/globe_boot.gd")
	if boot == null:
		_check("D12 a dungeon body inside the globe scene stands on its room floor", false,
			"the globe boot helper is missing, so nothing was measured")
		return
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	if globe == null:
		_check("D12 a dungeon body inside the globe scene stands on its room floor", false,
			"the globe refused to boot, so nothing was measured")
		return
	var world_root: Node3D = boot.world_root(globe) as Node3D
	var zm = root.get_node_or_null("ZoneManager")
	var frame: Dictionary = zm.resolve_zone_or_room(str(rooms[0])) if zm != null else {}
	var floor_pt: Vector3 = frame.get("seat", Vector3.ZERO)
	var spec: Dictionary = svc.world_boss_spec_for_zone(DUNGEONS[0])
	var template = ds.get_enemy(str(spec.get("boss_template_id", "")))
	if world_root == null or template == null:
		_check("D12 a dungeon body inside the globe scene stands on its room floor", false,
			"no world root or boss template (root=%s template=%s)" % [str(world_root != null), str(template != null)])
		await boot.teardown(globe, self)
		return
	var seated: Node3D = EnemyScript.new()
	seated.enemy_data = template
	seated.name = "DungeonBodyInGlobeScene"
	# What the spawn door sets for a room body (SpawnService._declare_room_frame).
	seated.planar_seat = true
	world_root.add_child(seated)
	seated.global_position = floor_pt
	var control: Node3D = EnemyScript.new()
	control.enemy_data = template
	control.name = "NoRoomFrameControl"
	world_root.add_child(control)
	control.global_position = floor_pt + Vector3(2.0, 0.0, 2.0)
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var seated_up: float = rad_to_deg(seated.global_transform.basis.y.normalized().angle_to(Vector3.UP))
	var owner: Node = law.planet_owner(seated)
	_check("D12 a dungeon body inside the globe scene stands on its room floor",
		owner == null and seated_up < BODY_TOL_DEG,
		"%s: frame owner %s, up %.2f deg off the room floor (+Y)" % [str(seated.name),
			str(owner.name) if owner != null else "none", seated_up])
	var control_up: float = rad_to_deg(control.global_transform.basis.y.normalized().angle_to(Vector3.UP))
	var control_owner: Node = law.planet_owner(control)
	_check("D12b fails-first: the same body with no room declaration gets the planet frame",
		control_owner != null and control_up > 60.0,
		"%s: owner '%s', up %.1f deg off the room floor" % [str(control.name),
			str(control_owner.name) if control_owner != null else "none", control_up])
	seated.queue_free()
	control.queue_free()
	await boot.teardown(globe, self)


## P legs: the PLAYER body, seated inside a real dungeon room.
##
## A joined hero is NOT reparented into a room node -- a dungeon has none (its
## room is a zone record, a boss and a floor point), so the hero keeps the
## parent the live session gives it: the GLOBE scene, whose `planet_center` the
## floating origin keeps in sync. Nothing above the body says "room", so the
## declaration has to be made ON the body by the door that MOVES it
## (`ZoneManager.seat_in_instance` -- the door `InstanceService.join_dungeon`
## now calls, so the live dungeon entry seats a real player).
##
## Measured on ONE real player body in a real globe scene, before and after
## the join (the same body, so nothing else can explain the difference):
##   P1 before seating, the hero stands on the globe's radial, ~90 deg off the
##      room floor (the defect shape, measured rather than assumed)
##   P2 the room opens, and a JOIN alone declares NO room frame: bookkeeping
##      must not claim a place the body is not in (measured live: a hero that
##      only joined stood on +Y over the globe and fell out of the world)
##   P3 the seating door puts the hero on the room floor and declares the frame
##   P4 after the join the hero stands on the room floor (up is world +Y)
##   P5 the seat law answers NO planet frame for the hero (the room owns it)
##   P6 the hero's movement law took the room branch (up_direction +Y), so the
##      surface snap no longer pulls it back out to the globe
##   P8 the hero LANDS: after two seconds of room gravity it is still on the
##      floor (the round-123 gravity bug launched a moved-in hero to y 64.9)
##   P7 leaving the room drops the declaration: the globe's radial returns
##
## The shell is UNSAFE TO SKIP: when the globe or the body refuses to build,
## the legs FAIL by name instead of passing on an empty stage.
func _leg_player_seated() -> void:
	var es = root.get_node_or_null("EntityService")
	var svc = root.get_node_or_null("SpawnService")
	var zm = root.get_node_or_null("ZoneManager")
	var boot = load("res://tests/support/globe_boot.gd")
	var law: GDScript = load(SEAT_LAW_SCRIPT)
	var GP: GDScript = load("res://entities/globe_player.gd")
	if es == null or svc == null or zm == null or boot == null \
			or law == null or GP == null:
		_check("P0 the zone door, the registry, the globe boot and the player body load",
			false, "entities=%s spawn=%s zones=%s boot=%s law=%s player=%s" % [
				str(es != null), str(svc != null), str(zm != null),
				str(boot != null), str(law != null), str(GP != null)])
		return
	var ds = root.get_node_or_null("DataService")
	var zone = ds.get_zone(DUNGEONS[1]) if ds != null else null
	if zone == null:
		_check("P0 the second dungeon record resolves", false, DUNGEONS[1])
		return
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	if globe == null:
		_check("P0 the globe boots (the player frame was NOT measured)", false,
			"res://scenes/worlds/globe_world.tscn at %.0f m" % OPEN_WORLD_M)
		return

	var hero: Node3D = _player_body(GP, "DungeonPlayerHero", 60)
	globe.add_child(hero)
	await process_frame
	es.register_entity(hero, null, str(hero.entity_id))
	var placed: Dictionary = svc.instance_boss_position(zone)
	var floor_pt: Vector3 = placed.get("position", Vector3.ZERO)
	hero.global_position = floor_pt
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var before: float = rad_to_deg(
		hero.global_transform.basis.y.normalized().angle_to(Vector3.UP))
	_check("P1 before the join the hero stands on the globe's radial, not the room floor",
		before > 60.0, "%.1f deg off world +Y on a %.0f m globe" % [before, OPEN_WORLD_M])

	var room: String = str(zm.create_instance(DUNGEONS[1]))
	_check("P2a the room opens from its own dungeon record", room != "",
		"create_instance(%s) -> '%s'" % [DUNGEONS[1], room])
	if room == "":
		await boot.teardown(globe, self)
		return
	# -- P2h/P2i the room's own space, and the slab ON its floor line ------
	# The room used to be drawn in the space the village occupies: the slab sat
	# on the world floor line 5 m under the meadow, so the physics pushed the
	# seated hero out onto grass. A room now stands its record's own depth under
	# its ground (`instance_room_depth`), not a storey counted at runtime.
	var room_frame: Dictionary = zm.resolve_zone_or_room(room)
	var room_seat: Vector3 = room_frame.get("seat", Vector3.ZERO)
	_check("P2h the room stands in its OWN space, under the ground it opens from",
		room_seat.y <= floor_pt.y - ROOM_DEPTH_MIN_M
			and absf(room_seat.x - floor_pt.x) < 0.01
			and absf(room_seat.z - floor_pt.z) < 0.01,
		"meadow floor %s -> room floor %s (%.1f m below, x/z kept)" % [
			str(floor_pt), str(room_seat), floor_pt.y - room_seat.y])
	var room_slab = zm._room_floors.get(room)
	_check("P2i the slab lies ON the room's own floor line (feet and slab agree)",
		room_slab != null and is_instance_valid(room_slab) \
			and absf((room_slab as Node3D).global_position.y - room_seat.y) < 0.01,
		"slab %s vs room floor %s" % [
			str((room_slab as Node3D).global_position) if room_slab != null \
				and is_instance_valid(room_slab) else "none",
			str(room_seat)])
	# A dungeon has no scene, so the ROOM must stand its own floor under the
	# bodies it seats. A bout room has a scene with a floor of its own, and the
	# first cut of this law built a slab for it too: a 240 m plate lying
	# invisibly 2 m over the spawn village (a pixel round caught it).
	_check("P2c the dungeon room brings its own floor", zm._room_floors.has(room),
		"floor slab for '%s': %s" % [room, str(zm._room_floors.has(room))])
	var bout: String = str(zm.create_instance("zone_arena_coliseum"))
	_check("P2d an arena room gets no slab (its own scene owns the floor)",
		bout != "" and not zm._room_floors.has(bout),
		"arena room '%s' slab=%s" % [bout, str(zm._room_floors.has(bout))])
	# A FLOOR ALONE IS NOT A ROOM: a plate in open space reads as empty ground.
	# The room stands four walls on the slab's edge (collision included, so a
	# body cannot walk off) and one lid over the top.
	var shell = zm._room_shells.get(room)
	var walls: int = 0
	var lid: bool = false
	if shell != null and is_instance_valid(shell):
		for child in shell.get_children():
			var child_name: String = str(child.name)
			if child_name.begins_with("Wall"):
				walls += 1
			elif child_name == "Ceiling":
				lid = true
	_check("P2e the dungeon room stands four walls and a lid (a plate is not a room)",
		walls == 4 and lid,
		"'%s': %d wall(s), lid=%s, at %s" % [room, walls, str(lid),
			str(shell.global_position) if shell != null and is_instance_valid(shell) else "none"])
	_check("P2f an arena room gets no shell either (its scene owns the geometry)",
		bout != "" and not zm._room_shells.has(bout),
		"arena room '%s' shell=%s" % [bout, str(zm._room_shells.has(bout))])
	if bout != "":
		zm.destroy_instance(bout)
	# A JOIN is bookkeeping, not a seat: a body that only joins stays where it
	# stands, so the door must NOT claim a room frame for it. (Measured live:
	# the Rooms board's join laid a hero that was over the globe on +Y, and it
	# fell out of the world.)
	var book: Node3D = _player_body(GP, "DungeonJoinOnlyControl", 60)
	globe.add_child(book)
	await process_frame
	es.register_entity(book, null, str(book.entity_id))
	book.global_position = floor_pt + Vector3(4.0, 0.0, 0.0)
	var joined: bool = zm.add_to_instance(book, room)
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var book_deg: float = rad_to_deg(
		book.global_transform.basis.y.normalized().angle_to(Vector3.UP))
	_check("P2b a JOIN alone declares no room frame (the body keeps the globe's radial)",
		joined and not bool(book.get("planar_seat")) and book_deg > 60.0,
		"joined=%s planar_seat=%s, up %.1f deg off world +Y" % [str(joined),
			str(book.get("planar_seat")), book_deg])

	# Clear of the room's boss, which stands ON the seat.
	var hero_point: Vector3 = room_seat + Vector3(_landing_clear(room), 0.0, 0.0)
	var seated: bool = zm.seat_in_instance(hero, room, hero_point)
	_check("P3 the seating door puts the hero on the room floor and declares the frame",
		seated and bool(hero.get("planar_seat")),
		"seat_in_instance -> %s, planar_seat=%s, at %s" % [str(seated),
			str(hero.get("planar_seat")), str(hero.global_position)])
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var after: float = rad_to_deg(
		hero.global_transform.basis.y.normalized().angle_to(Vector3.UP))
	_check("P4 after the seat the hero stands on the room floor", after < BODY_TOL_DEG,
		"%.2f deg off world +Y (was %.1f deg before the seat)" % [after, before])
	var owner: Node = law.planet_owner(hero)
	_check("P5 the seat law answers no planet frame for the hero in the room", owner == null,
		"planet_owner -> %s" % (str(owner.name) if owner != null else "none"))
	var up_dir: Vector3 = hero.get("up_direction")
	_check("P6 the hero's movement law took the room branch (up_direction +Y)",
		up_dir.dot(Vector3.UP) > 0.99,
		"up_direction %s (the radial branch would answer the globe's up)" % str(up_dir))

	# -- P6b the ENTRY SHIELD: the boss stands on the landing point --------
	# Measured live (a level-10 hero pressed Join on Gloamwood Depths): it died to
	# The Clockwork Saint in ONE 395-damage hit about a second in, so no frame of
	# a seated player could be taken. The seat door grants the game's own shield
	# (DeathFeatures, the law a respawn uses); a body it did NOT seat carries none.
	var df = root.get_node_or_null("DeathFeatures")
	var hero_id: String = str(hero.get("entity_id"))
	_check("P6b seating a body grants the entry shield (its boss stands on the seat)",
		df != null and df.is_invincible(hero_id) \
			# The settle frames before this leg already spent about a second of it.
			and df.get_invincibility_remaining(hero_id) > 3.0,
		"invincible=%s remaining=%.2fs" % [str(df != null and df.is_invincible(hero_id)),
			(float(df.get_invincibility_remaining(hero_id)) if df != null else -1.0)])
	_check("P6b-2 the entry shield BLOCKS a hit (a shield that names no reason blocks nothing)",
		df != null and df.should_block_damage(hero_id),
		"should_block_damage -> %s" % str(df != null and df.should_block_damage(hero_id)))
	# END TO END: the shield must stop a REAL hit at the body's own damage door,
	# not merely answer a service predicate (the wire was missing: the predicate
	# had no caller, so a granted shield blocked nothing at all).
	var hp_before: int = int(hero.current_health)
	var taken: int = hero.take_damage(500, null, "physical")
	_check("P6b-3 the entry shield stops a real 500-damage hit (the service shield has a caller)",
		taken == 0 and int(hero.current_health) == hp_before,
		"take_damage -> %d, health %d -> %d" % [taken, hp_before, int(hero.current_health)])
	_check("P6c fails-first: a body the door did not seat carries no entry shield",
		df != null and not df.is_invincible(str(book.get("entity_id"))),
		"join-only body invincible=%s" % str(df != null and df.is_invincible(str(book.get("entity_id")))))

	# -- P8 the seat LANDS, it does not launch ----------------------------
	# The room gravity bug (fixed this round) pulled along +Y, so a body moved
	# into a room climbed from y 2 to y 64.9 and never landed. Standing at the
	# right ANGLE is not the same claim as standing on the floor, so measure the
	# height over two seconds of the room's own gravity.
	var start_y: float = hero.global_position.y
	for _i in range(LANDING_FRAMES):
		await physics_frame
	var end_y: float = hero.global_position.y
	var on_floor: bool = hero.is_on_floor()
	_check("P8 the hero lands and STAYS on the room floor (room gravity pulls down)",
		on_floor and end_y <= start_y + 0.5 and absf(end_y - room_seat.y) <= FLOOR_TOL_M,
		"y %.2f -> %.2f (room floor %.2f) over %d frames, is_on_floor=%s" % [start_y, end_y,
			room_seat.y, LANDING_FRAMES, str(on_floor)])

	# -- P8b the hero, the boss and a party member share the room's floor --
	# A room the bodies do not share is not a room: the hero, a second body the
	# same door seats, and the boss the room's own spawn door armed must all
	# stand on the ONE floor line the room answers.
	var party: Node3D = _player_body(GP, "DungeonPartyHero", 60)
	globe.add_child(party)
	await process_frame
	es.register_entity(party, null, str(party.entity_id))
	var party_point: Vector3 = room_seat + Vector3(0.0, 0.0, _landing_clear(room))
	var party_seated: bool = zm.seat_in_instance(party, room, party_point)
	var boss = svc.get_instance_boss(room)
	if boss == null:
		var room_zone = ds.get_zone(DUNGEONS[1])
		boss = svc.spawn_instance_boss(room, room_zone,
			svc.world_boss_spec_for_zone(DUNGEONS[1]))
	for _i in range(LANDING_FRAMES):
		await physics_frame
	var hero_gap: float = absf(hero.global_position.y - room_seat.y)
	var party_gap: float = absf(party.global_position.y - room_seat.y)
	var boss_ok: bool = boss != null and is_instance_valid(boss)
	var boss_gap: float = absf((boss as Node3D).global_position.y - room_seat.y) \
		if boss_ok else -1.0
	_check("P8b the hero, the boss and a party member all stand on the room's own floor",
		party_seated and hero_gap <= FLOOR_TOL_M and hero.is_on_floor()
			and party_gap <= FLOOR_TOL_M and party.is_on_floor()
			and boss_ok and boss_gap <= FLOOR_TOL_M,
		"floor y %.2f; hero y %.2f (gap %.2f, floor=%s), party y %.2f (gap %.2f, floor=%s), boss y %s (gap %.2f)" % [
			room_seat.y, hero.global_position.y, hero_gap, str(hero.is_on_floor()),
			party.global_position.y, party_gap, str(party.is_on_floor()),
			("%.2f" % (boss as Node3D).global_position.y) if boss_ok else "none", boss_gap])

	# -- P8c a death in the room respawns on the room floor -----------------
	# A dungeon hero keeps the globe player script, so the respawn law's globe
	# branch answered the shell: a body that died in the room came back on the
	# meadow ABOVE it. The room's own landing mark is the answer now, the same
	# one the join door uses, so the two doors cannot disagree.
	var rs = root.get_node_or_null("RespawnService")
	var ins = root.get_node_or_null("InstanceService")
	var respawn_point: Vector3 = rs.call("_get_default_respawn_position", hero) \
		if rs != null else Vector3.ZERO
	var landed: Vector3 = ins.call("dungeon_landing_point", room) \
		if ins != null and ins.has_method("dungeon_landing_point") else Vector3.ZERO
	_check("P8c a death in the room respawns on the room's own landing floor",
		rs != null and ins != null and not landed.is_zero_approx() \
			and respawn_point.is_equal_approx(landed) \
			and absf(respawn_point.y - room_seat.y) <= FLOOR_TOL_M,
		"respawn %s, join landing %s, room floor %s" % [
			str(respawn_point), str(landed), str(room_seat)])

	# -- P8d the landing is OUTSIDE the room's reach, on ONE floor line ------
	# Two measured defects in one place. The landing step was a flat 3.0 m and
	# the Clockwork Saint authors exactly 3.0 m of `attack_range`, so a join
	# landed inside the boss's reach (2.97 m live) and took a 689-damage hit
	# before it could read the room. And a room whose boss stands a metre under
	# the hero's floor is a room whose boss is inside the slab. The door now
	# steps the room's OWN reach plus a margin, and both bodies' feet sit on the
	# one floor line the room answers.
	var boss_body: Node3D = boss if boss_ok else null
	var reach: float = float(boss_body.enemy_data.attack_range) if boss_body != null else -1.0
	var seat_gap: float = Vector2(landed.x - room_seat.x, landed.z - room_seat.z).length()
	var boss_feet: float = boss_body.global_position.y if boss_body != null else 0.0
	var hero_feet: float = hero.global_position.y
	_check("P8d a join lands OUTSIDE the boss's reach, and both bodies stand on ONE floor line",
		boss_body != null and reach > 0.0 and seat_gap >= reach + 1.0
			and absf(hero_feet - room_seat.y) <= FLOOR_LINE_TOL_M
			and absf(boss_feet - room_seat.y) <= FLOOR_LINE_TOL_M,
		"reach %.2f m, landing %.2f m from the seat; feet hero %.3f, boss %.3f, room floor %.3f" % [
			reach, seat_gap, hero_feet, boss_feet, room_seat.y])

	# -- P8e a death IN the room takes the room's floor, not an ankh --------
	# Measured live (round 134): a level-10 hero died to The Clockwork Saint in
	# Gloamwood Depths and came back at y -337.98 over the village, falling,
	# 318 m from the room. The cause: the death cycle preferred the ANKH mode,
	# and an ankh is a place on the globe -- the body was moved off the room's
	# plane while its room frame was still on. This leg drives the REAL cycle:
	# lethal damage, the service's own mode pick, the clock's own return, then
	# the body's seat.
	var clock = root.get_node_or_null("RespawnClock")
	if clock != null and clock.has_method("take_control"):
		clock.take_control()
	if df != null:
		df.remove_invincibility(hero_id, "test_death")
	var modes: Array = []
	if rs != null and rs.has_method("get_available_respawn_modes"):
		modes = rs.get_available_respawn_modes(hero, room)
	var ankh_offered: bool = false
	if rs != null:
		ankh_offered = modes.has(rs.RespawnMode.ANKH)
	var lethal: int = int(hero.take_damage(99999, boss_body, "physical"))
	var hc_hero = hero.get("health_component")
	var dead_now: bool = hc_hero != null and hc_hero.is_dead()
	var pending_raw = hero.get("_pending_respawn_mode_int")
	var mode_pending: int = int(pending_raw) if pending_raw != null else -1
	var pending_pos = hero.get("_pending_respawn_position")
	var pending_ok: bool = pending_pos is Vector3 \
		and (pending_pos as Vector3).distance_to(landed) <= 0.01
	_check("P8e a death in the room offers NO ankh and picks the room's own landing (TIMED)",
		rs != null and not ankh_offered and rs.call("_room_of", hero) == room
			and lethal > 0 and dead_now and mode_pending == int(rs.RespawnMode.TIMED)
			and pending_ok,
		"modes %s, pending mode %d, pending pos %s, landing %s, lethal %d, dead %s" % [
			str(modes), mode_pending, str(pending_pos), str(landed), lethal, str(dead_now)])
	var fired: int = int(clock.advance(300.0)) if clock != null and clock.has_method("advance") else 0
	for _i in range(LANDING_FRAMES):
		await physics_frame
	var alive: bool = hc_hero != null and not hc_hero.is_dead()
	var back_gap: float = Vector2(hero.global_position.x - landed.x,
		hero.global_position.z - landed.z).length()
	var grace: String = str(df.invincibility_reason(hero_id)) if df != null \
		and df.has_method("invincibility_reason") else ""
	_check("P8e-2 the room's return puts the body ON its landing and still in the room",
		alive and fired >= 1 and back_gap <= 0.5
			and absf(hero.global_position.y - room_seat.y) <= FLOOR_LINE_TOL_M
			and hero.is_on_floor() and str(zm.get_entity_zone_id(hero)) == room
			and grace == str(zm.ROOM_ENTRY_REASON),
		"fired %d, alive %s, at %s, landing %s (%.2f m flat), floor %.3f, on_floor %s, zone '%s', shield '%s'" % [
			fired, str(alive), str(hero.global_position), str(landed), back_gap,
			room_seat.y, str(hero.is_on_floor()), str(zm.get_entity_zone_id(hero)), grace])

	# -- P8f the AFK return puts the hero back on the WORLD ------------------
	# Measured live (round 135): the AFK backstop returned a dungeon hero to the
	# zone's authored `bind_point` -- a point of the ROOM's own plane, 120 m
	# under the world -- and the body appeared out of the sky, tens of km off
	# the globe's shell. The door that moves a body into a room remembers where
	# it stood now, and the return door puts it back there. FAILS-FIRST: the old
	# law left the body ON that bind, so the distance check below is zero.
	var afk: Node3D = _player_body(GP, "DungeonAfkHero", 60)
	globe.add_child(afk)
	await process_frame
	es.register_entity(afk, null, str(afk.entity_id))
	var home_zone = ds.get_zone("zone_starter_plains")
	afk.global_position = floor_pt + Vector3(30.0, 0.0, 30.0)
	if home_zone != null:
		zm.entity_enter_zone(afk, home_zone)
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var stood_at: Vector3 = afk.global_position
	var joined_ok: bool = false
	var joined_room: String = ""
	if ins != null and ins.has_method("join_dungeon"):
		var afk_join: Dictionary = ins.call("join_dungeon", afk, DUNGEONS[1])
		joined_ok = bool(afk_join.get("capacity_ok"))
		joined_room = str(afk_join.get("instance_id", ""))
	# The control the return leg would pass without: the body really was IN the
	# room (tracked there, carrying the room frame) when the sweep reached it.
	var in_room: bool = joined_room != "" \
		and str(zm.get_entity_zone_id(afk)) == joined_room \
		and bool(afk.get("planar_seat"))
	if joined_room != "":
		ins.call("_age_dungeon_session", joined_room, 0.0, 200.0)
		ins.call("_sweep_dungeon_sessions")
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var back: Vector3 = afk.global_position
	var back_zone: String = str(zm.get_entity_zone_id(afk))
	var bind_point: Vector3 = zone.bind_point
	_check("P8f the AFK return puts the hero back where it stood, not on the room's planar bind",
		joined_ok and in_room and back.distance_to(stood_at) <= 0.5
			and back.distance_to(bind_point) > 10.0
			and not bool(afk.get("planar_seat")) and back_zone != ""
			and not zm.is_room_id(back_zone)
			and not ins._dungeon_sessions.has(joined_room),
		"joined=%s room '%s' (in room %s), stood at %s (%.0f m from the bind %s); back at %s in zone '%s', planar_seat=%s" % [
			str(joined_ok), joined_room, str(in_room), str(stood_at),
			stood_at.distance_to(bind_point), str(bind_point), str(back),
			back_zone, str(afk.get("planar_seat"))])
	# THE RETURN CLOSES THE ROOM IT EMPTIED (the new law): if this leg was
	# routed into the P leg's own instance, that room is gone now. P9 opens its
	# own first room below, so it never depends on the shared room surviving.
	if joined_room != "" and joined_room != room and zm.is_room_id(joined_room):
		zm.entity_exit_zone(afk)
		zm.destroy_instance(joined_room)
	es.unregister_entity(afk)
	afk.queue_free()

	# -- P9 ONE body, ONE room -------------------------------------------
	# A hop from room A to room B used to leave the body on A's roster as well,
	# so one body burned a seat in both rooms. The body that hops here is the
	# join-only control, so the hero's own seat stays untouched for P7. The AFK
	# return above may have closed the shared room, so the hop opens its OWN
	# first room when that room is gone (a live return closes what it empties).
	var first: String = room if zm.is_room_id(room) else str(zm.create_instance(DUNGEONS[0]))
	var second: String = str(zm.create_instance(DUNGEONS[0]))
	if first == "" or second == "":
		_check("P9 two rooms open for the hop test", false,
			"first='%s' second='%s'" % [first, second])
	else:
		var first_frame: Dictionary = zm.resolve_zone_or_room(first)
		var first_seat: Vector3 = first_frame.get("seat", Vector3.ZERO)
		var seated_book: bool = zm.seat_in_instance(book, first,
			first_seat + Vector3(_landing_clear(first), 0.0, _landing_clear(first)))
		var hopped: bool = zm.seat_in_instance(book, second, Vector3.ZERO)
		var first_rows: Array = zm.get_instance(first).get("players", [])
		var second_rows: Array = zm.get_instance(second).get("players", [])
		_check("P9 a body that hops rooms holds ONE seat, not two",
			seated_book and hopped and not first_rows.has(book) and second_rows.has(book),
			"seat->%s hop->%s; first room '%s' rows %d, second room '%s' rows %d" % [str(seated_book),
				str(hopped), first, first_rows.size(), second, second_rows.size()])
		zm.entity_exit_zone(book)
		zm.destroy_instance(second)
		if first != room:
			zm.destroy_instance(first)

	# -- P10 the door refuses by name, never by crash ---------------------
	var prop := Node3D.new()
	prop.name = "NoIdProp"
	globe.add_child(prop)
	var prop_refused: bool = not zm.seat_in_instance(prop, room, room_seat)
	prop.queue_free()
	_check("P10 a body with no id is refused, not crashed", prop_refused)
	var ZoneDataScript: GDScript = load("res://core/schemas/zone_data.gd")
	var bare = ZoneDataScript.new()
	bare.id = "zone_seatless_probe"
	bare.zone_radius = 50.0
	zm.register_zone(bare)
	var seatless: String = str(zm.create_instance("zone_seatless_probe"))
	var seatless_refused: bool = seatless != "" and not zm.seat_in_instance(hero, seatless, Vector3.ZERO)
	_check("P10b a room with no honest seat refuses the seat (no frame over no floor)",
		seatless_refused, "seatless room '%s', hero frame still %s" % [seatless,
			str(hero.get("planar_seat"))])
	if seatless != "":
		zm.destroy_instance(seatless)

	# -- P7 the declaration is NOT sticky -------------------------------
	# The leave half of the same door: a hero that walks out of a dungeon must
	# get the globe's radial back, or it stands on +Y for the rest of the
	# session. Leaving is also the honest teardown of a joined room.
	zm.entity_exit_zone(hero)
	zm.entity_exit_zone(book)
	zm.destroy_instance(room)
	for _i in range(maxi(SETTLE_FRAMES / 4, 1)):
		await physics_frame
	# The room's geometry goes WITH the room: a shell left in the tree would be
	# walls standing over a place nobody is in (the defect the arena slab had).
	_check("P2g the floor and the shell are freed with the room (no orphan geometry)",
		not zm._room_floors.has(room) and not zm._room_shells.has(room) \
			and (shell == null or not is_instance_valid(shell)),
		"floor=%s shell_dict=%s shell_node=%s" % [str(zm._room_floors.has(room)),
			str(zm._room_shells.has(room)),
			str(shell != null and is_instance_valid(shell))])
	var left: float = rad_to_deg(
		hero.global_transform.basis.y.normalized().angle_to(Vector3.UP))
	_check("P7 leaving the room gives the body the globe's radial back",
		not bool(hero.get("planar_seat")) and left > 60.0,
		"planar_seat=%s, up %.1f deg off world +Y after the exit" % [
			str(hero.get("planar_seat")), left])

	es.unregister_entity(hero)
	es.unregister_entity(book)
	es.unregister_entity(party)
	hero.queue_free()
	book.queue_free()
	party.queue_free()
	await boot.teardown(globe, self)


## One real player body, built the way a session builds it: the shipped player
## script, an id, a display name and a level (the zone's entry law reads the
## level). Not the local player: no input is polled on this stage.
func _player_body(GP: GDScript, body_name: String, level: int) -> Node3D:
	var body: Node3D = GP.new()
	body.name = body_name
	body.entity_id = body_name.to_lower()
	body.display_name = body_name
	body.level = level
	return body


## The spawn table authored FOR this zone (the same door the floor law reads).
func _table_for(ds, zone_id: String):
	for table in ds.get_all_spawn_tables():
		if table != null and ("zone_id" in table) and str(table.zone_id).strip_edges() == zone_id:
			return table
	return null
