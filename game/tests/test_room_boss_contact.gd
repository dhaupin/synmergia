## test_room_boss_contact -- a room boss is an obstacle a player is pushed
## around, never a step, and a room body walks where it looks.
##
## Measured defects (rounds 133-135, live):
##   * "The hero could not move in the room": `globe_player`'s planar branch read
##     `Input.get_vector` directly and the body's own `-Z` as the camera, so the
##     agent's virtual stick was never read and the body walked one fixed world
##     direction whatever way it looked. `walk_to` at a room boss closed 0.0 m of
##     7.47 m and timed out.
##   * "The hero climbs the boss": a body dropped on the Clockwork Saint's
##     capsule (r 0.99, h 3.96) came to rest ON it -- `on_floor` true at
##     y -118.56, 1.44 m above the room floor (-120.00) -- because
##     `move_and_slide` calls any up-facing contact a floor and a capsule's
##     shoulder tilts up inside the 45 deg floor cone.
##
## Legs, on a real hero body and a real room boss in a real globe scene:
##   C0  the boss's solid hitbox is a capsule that STANDS on the room floor
##       (upright: its basis up is world +Y; the old tilted seat fails here)
##   C1  the room body walks toward what it looks at, is BLOCKED by the boss
##       (never through it), and gains no height: both on the floor line
##   C2  the ground is still ground: a hero standing on the room's slab is
##       grounded, and a hero dropped onto the boss's capsule does NOT rest on
##       it -- it comes down to the floor line (the old law left it 1.44 m up)
##   C3  the boss body walking into a standing hero pushes it and never lifts
##       it (no y climb at any frame)
##
## Run: godot --headless --path game --script res://tests/test_room_boss_contact.gd
extends SceneTree

const OPEN_WORLD_M := 20000.0
## Gloamwood Depths: its room boss is The Clockwork Saint, the live capsule
## (hitbox_humanoid at scale 2.2: r 0.99, h 3.96).
const DUNGEON := "zone_dungeon_forest_depths"
## Two seconds of the room's own gravity before anything is measured.
const SETTLE_FRAMES := 120
## A body's feet on the room's floor line, to the centimetre that matters.
const FLOOR_TOL_M := 0.10
## No height gain at all beyond float noise: a metre is the defect.
const LIFT_TOL_M := 0.05
## The capsule stands within this of world +Y (the seat law is exact; this is
## the float tolerance, not a slope allowance).
const UPRIGHT_TOL := 0.01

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
	var boot = load("res://tests/support/globe_boot.gd")
	var es = root.get_node_or_null("EntityService")
	var zm = root.get_node_or_null("ZoneManager")
	var svc = root.get_node_or_null("SpawnService")
	var ds = root.get_node_or_null("DataService")
	var ins = root.get_node_or_null("InstanceService")
	var GP: GDScript = load("res://entities/globe_player.gd")
	var ready_ok: bool = boot != null and es != null and zm != null and svc != null \
		and ds != null and ins != null and GP != null
	_check("B0 the globe boot, the room, the boss door and the player body load", ready_ok,
		"boot=%s entities=%s zones=%s spawn=%s data=%s instances=%s player=%s" % [
			str(boot != null), str(es != null), str(zm != null), str(svc != null),
			str(ds != null), str(ins != null), str(GP != null)])
	if not ready_ok:
		_finish()
		return
	var zone = ds.get_zone(DUNGEON)
	if zone == null:
		_check("B0b the dungeon record resolves", false, DUNGEON)
		_finish()
		return
	if zm._zones.is_empty() and zm.has_method("load_zones"):
		zm.load_zones()
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	if globe == null:
		_check("B0c the globe boots (the bodies were NOT measured)", false,
			"res://scenes/worlds/globe_world.tscn at %.0f m" % OPEN_WORLD_M)
		_finish()
		return

	# ONE real hero body, built the way a session builds it, with the camera
	# pivot the world scene gives the player (the room's look frame reads it).
	var hero: Node3D = GP.new()
	hero.name = "ContactHero"
	hero.entity_id = "contact_hero"
	hero.display_name = "ContactHero"
	hero.level = 60
	globe.add_child(hero)
	var pivot: Node3D = Node3D.new()
	pivot.name = "CameraPivot"
	hero.add_child(pivot)
	var cam: Camera3D = Camera3D.new()
	cam.name = "Camera3D"
	cam.position = Vector3(0.0, 2.2, 4.5)
	pivot.add_child(cam)
	await process_frame
	es.register_entity(hero, null, str(hero.entity_id))

	var room: String = str(zm.create_instance(DUNGEON))
	var room_frame: Dictionary = zm.resolve_zone_or_room(room)
	var seat: Vector3 = room_frame.get("seat", Vector3.ZERO)
	var boss_seat: Vector3 = room_frame.get("boss_seat", seat)
	var landing: Vector3 = ins.dungeon_landing_point(room)
	var boss = svc.get_instance_boss(room)
	if boss == null:
		boss = svc.spawn_instance_boss(room, zone, svc.world_boss_spec_for_zone(DUNGEON))
	var seated: bool = zm.seat_in_instance(hero, room, landing)
	if room == "" or boss == null or not seated:
		_check("B1 a room, its boss and a seated hero are up", false,
			"room='%s' boss=%s seated=%s" % [room, str(boss != null), str(seated)])
		await boot.teardown(globe, self)
		_finish()
		return
	for _i in range(SETTLE_FRAMES):
		await physics_frame

	# -- C0 the boss's solid hitbox STANDS on the room floor ----------------
	# The capsule is a child of the enemy, so it carries the enemy's frame. A
	# boss on a tilted frame is a lying capsule (a ramp); the room seat law
	# stands it on world +Y. The old tilted seat fails here.
	var boss_n: Node3D = boss as Node3D
	var boss_up: float = boss_n.global_transform.basis.y.normalized().dot(Vector3.UP)
	var capsule: Node3D = _hitbox_body(boss)
	var dims: Dictionary = _hitbox_dims(boss)
	var boss_r: float = float(dims.get("radius", 0.0))
	var boss_top: float = float(dims.get("top", 0.0))
	var hero_r: float = _hero_radius(hero)
	_check("C0 the boss's solid hitbox is an upright capsule on the room floor",
		capsule != null and boss_r > 0.0 and boss_up > 1.0 - UPRIGHT_TOL
			and absf(boss_n.global_position.y - seat.y) <= FLOOR_TOL_M,
		"hitbox=%s shape %s r=%.2f, top y %.3f, up %.3f of world +Y, boss y %.3f vs floor %.3f" % [
			("StaticBody3D" if capsule != null else "none"), str(dims.get("shape", "none")),
			boss_r, boss_top, boss_up, boss_n.global_position.y, seat.y])
	if capsule == null or boss_r <= 0.0:
		await boot.teardown(globe, self)
		_finish()
		return
	var min_gap: float = maxf(boss_r + hero_r, 0.1)

	# THE BRAIN IS NOT THIS GATE'S SUBJECT. Left running, the level-55 boss
	# kills the level-60 hero during C1/C2, and a dead hero moves 0.00 m in C3
	# (measured: `pushed 0.00 m, boss moved 0.00 m, hero dead true`): the
	# contact law was never asked. `test_room_boss_aggression` owns the brain;
	# here the boss is a solid body that stands still until a leg moves it, or
	# the hero walks into it.
	var boss_brain = boss_n.get("_ai")
	if boss_brain != null and boss_brain is Node:
		(boss_brain as Node).set_physics_process(false)

	# -- C1 the room body walks where it LOOKS, and the boss BLOCKS it ------
	# The body's stick is camera-relative in a room (the pivot is the look
	# frame) and the virtual stick is read by the planar branch. Old laws:
	# the stick was ignored (closed 0.0 m) and the aim was ignored (the body
	# walked its own -Z, 90 deg off the look). Measured here: the hero closes
	# ground on the boss, stops at its capsule, is never inside it, and its
	# feet never leave the floor line.
	var start_gap: float = _flat_gap(hero, boss_n)
	var y0: float = hero.global_position.y
	var max_y: float = y0
	var closest: float = start_gap
	hero.set("look_yaw", float(hero.facing_yaw(Vector3.UP, boss_n.global_position - hero.global_position)))
	for _i in range(300):
		hero.set_virtual_input(Vector2(0.0, 1.0), false)
		await physics_frame
		max_y = maxf(max_y, hero.global_position.y)
		closest = minf(closest, _flat_gap(hero, boss_n))
	hero.set_virtual_input(Vector2.ZERO, false)
	var closed: float = start_gap - _flat_gap(hero, boss_n)
	_check("C1 the room body walks toward what it looks at and the boss blocks it on the floor",
		closed > 0.5 and closest >= min_gap - 0.15
			and max_y - y0 <= LIFT_TOL_M
			and absf(hero.global_position.y - seat.y) <= FLOOR_TOL_M
			and hero.is_on_floor(),
		"closed %.2f m of %.2f m, closest %.2f m (capsule %.2f + hero %.2f), max lift %+.3f m, feet y %.3f vs floor %.3f, on_floor=%s" % [
			closed, start_gap, closest, boss_r, hero_r, max_y - y0,
			hero.global_position.y, seat.y, str(hero.is_on_floor())])

	# -- C2 the ground is ground, and a BODY IS NOT -------------------------
	# Control first: the hero on the room's slab is grounded at the floor line
	# (the law refuses a body's hitbox, not the floor under it).
	var ground_ok: bool = hero.is_on_floor() and absf(hero.global_position.y - seat.y) <= FLOOR_TOL_M
	# Then the round-134 end state: the hero ON the boss's capsule. Old law:
	# it rested there, on_floor, 1.44 m above the room floor. Now it must
	# come down to the floor line and stand beside the boss, not on it.
	boss_n.global_position = boss_seat
	hero.global_position = Vector3(boss_seat.x + boss_r * 0.35, boss_top + 0.05, boss_seat.z)
	hero.velocity = Vector3.ZERO
	await physics_frame
	for _i in range(240):
		await physics_frame
	var down_gap: float = _flat_gap(hero, boss_n)
	_check("C2 a hero on the boss's capsule comes down to the floor (the ground still holds it)",
		ground_ok and hero.is_on_floor()
			and absf(hero.global_position.y - seat.y) <= FLOOR_TOL_M
			and down_gap >= min_gap - 0.15,
		"ground control %s at y %.3f; after 4 s on the boss: y %.3f (floor %.3f, %+.3f m), on_floor=%s, gap %.2f m of %.2f m" % [
			str(ground_ok), seat.y, hero.global_position.y, seat.y,
			hero.global_position.y - seat.y, str(hero.is_on_floor()), down_gap, min_gap])

	# -- C3 the boss body walking INTO a standing hero ----------------------
	# The enemy AI moves the boss Node3D, so its hitbox capsule advances in
	# steps. A standing hero is pushed along the floor and is never lifted by
	# the boss's body arriving.
	var pushed_from: Vector3 = hero.global_position
	var boss_from: Vector3 = boss_n.global_position
	var lift_max: float = hero.global_position.y
	for _i in range(90):
		var bp: Vector3 = boss_n.global_position
		var d: Vector3 = Vector3(hero.global_position.x - bp.x, 0.0, hero.global_position.z - bp.z)
		if d.length() > 0.6:
			boss_n.global_position = bp + d.normalized() * 0.05
		await physics_frame
		lift_max = maxf(lift_max, hero.global_position.y)
	var boss_ai = boss_n.get("_ai")
	var hero_dead: bool = bool(hero.get("health_component").is_dead()) \
		if "health_component" in hero and hero.health_component != null else false
	var boss_moved: float = Vector2(boss_n.global_position.x - boss_from.x,
		boss_n.global_position.z - boss_from.z).length()
	_check("C3 the boss walking into a standing hero pushes it and never lifts it",
		not hero_dead and pushed_from.distance_to(hero.global_position) > 0.2
			and lift_max - seat.y <= LIFT_TOL_M
			and absf(hero.global_position.y - seat.y) <= FLOOR_TOL_M,
		"pushed %.2f m, max y %.3f (floor %.3f, lift %+.3f m), boss moved %.2f m of %.2f m gap (ai state %s), hero dead %s, final gap %.2f m" % [
			pushed_from.distance_to(hero.global_position), lift_max, seat.y,
			lift_max - seat.y, boss_moved, _flat_gap(hero, boss_n),
			str(boss_ai.state) if boss_ai != null and "state" in boss_ai else "none",
			str(hero_dead), _flat_gap(hero, boss_n)])

	zm.entity_exit_zone(hero)
	zm.destroy_instance(room)
	es.unregister_entity(hero)
	hero.queue_free()
	await boot.teardown(globe, self)
	_finish()


func _finish() -> void:
	print("ROOM BOSS CONTACT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## The solid StaticBody3D a creature carries (enemy.gd `_apply_hitbox_profile`),
## or null when the body has none.
func _hitbox_body(boss) -> Node3D:
	if boss == null or not is_instance_valid(boss):
		return null
	for c in (boss as Node).get_children():
		if c is StaticBody3D:
			return c as Node3D
	return null


## The boss's own solid hitbox, read from the shape it really carries: the flat
## radius (capsule radius, or a box's half width) and the world-space top it
## stands to. Never a constant: the shape is data.
func _hitbox_dims(boss) -> Dictionary:
	var body: Node3D = _hitbox_body(boss)
	if body == null:
		return {}
	var base: float = (boss as Node3D).global_position.y
	for c in body.get_children():
		if not (c is CollisionShape3D):
			continue
		var col: CollisionShape3D = c as CollisionShape3D
		if col.shape is CapsuleShape3D:
			var cap: CapsuleShape3D = col.shape as CapsuleShape3D
			return {"shape": "capsule", "radius": cap.radius,
				"top": base + col.position.y + cap.height * 0.5}
		if col.shape is BoxShape3D:
			var box: BoxShape3D = col.shape as BoxShape3D
			return {"shape": "box", "radius": maxf(box.size.x, box.size.z) * 0.5,
				"top": base + col.position.y + box.size.y * 0.5}
	return {}


## The player body's own capsule radius (hitbox_player), read from its shape.
func _hero_radius(hero) -> float:
	var col = (hero as Node).get_node_or_null("CollisionShape3D")
	if col is CollisionShape3D and (col as CollisionShape3D).shape is CapsuleShape3D:
		return float(((col as CollisionShape3D).shape as CapsuleShape3D).radius)
	return 0.4


## Flat (x/z) gap between the hero's origin and the boss's origin.
func _flat_gap(hero, boss: Node3D) -> float:
	var a: Vector3 = (hero as Node3D).global_position
	var b: Vector3 = boss.global_position
	return Vector2(a.x - b.x, a.z - b.z).length()
