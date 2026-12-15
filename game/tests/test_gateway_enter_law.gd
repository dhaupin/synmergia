extends SceneTree

## test_gateway_enter_law.gd -- "enter" on a gateway must ENTER something.
##
## The measured defect (round 64, reported by the stone lane): `_action_enter`
## in `core/targeting/targeting_manager.gd` was an echo stub --
##
##     return {"success": true, "message": "Entering...", "action": "enter_gateway"}
##
## Every portal the globe registers with schema `gateway` (globe_world.gd, the
## dungeon front doors, the sun pans doors) routes through it, and so does the
## player's own click (`globe_player._activate_gateway_target` ->
## `execute_action_on("enter", id)`). So the surface answered yes and moved
## nobody. This gate pins one law: the targetable owns the entry, and a gateway
## that names no entry refuses BY NAME.
##
## Covers:
##   1. A registered world door travels through WorldService: success AND a
##      changed zone (the observable), not a message.
##   2. A door that refuses (wrong source) answers success:false with a reason
##      and moves nobody -- a refusal is never folded into success.
##   3. A bout stone enters through its own queue surface (the shipped stone
##      script), and LobbyService holds the body afterwards.
##   4. A `gateway` targetable with no body and no world door REFUSES by name.
##      This is the leg the old echo stub failed: it answered success.
##   5. A made-up gateway id refuses by name.
##
## Run: godot --headless --path . --script res://tests/test_gateway_enter_law.gd
## Exit 0 = all pass.

const ZONE_A := "zone_enter_law_a"
const ZONE_B := "zone_enter_law_b"
const ZONE_C := "zone_enter_law_c"
const STONE_ZONE := "zone_arena_coliseum"
const BODY_ID := "enter_law_body"
const STONE_BODY_ID := "enter_law_stone_body"
## The ONE planar->surface law a globe landing must use (round 84).
const ZoneSpawner = preload("res://core/world/zone_spawner.gd")

class BodyStub extends Node3D:
	var entity_id: String = ""
	var level: int = 1
	var display_name: String = "Walker"
	# The door's requirement verdict reads `entity_type`; a stub without it
	# raises mid-verdict, which reads as a silent skip in the log.
	var entity_type: int = 1

var _pass := 0
var _fail := 0

var _world: Node3D = null
var _body: Node3D = null
var _stone_body: Node3D = null
var _stone: Area3D = null
var _tm: Node = null
var _ws: Node = null
var _zm: Node = null
var _pm: Node = null
var _lobby: Node = null


func _initialize() -> void:
	print("=== GATEWAY ENTER LAW: a gateway enters, or refuses by name ===")
	_build.call_deferred()


func _build() -> void:
	_world = Node3D.new()
	_world.name = "EnterLawWorld"
	root.add_child(_world)
	current_scene = _world
	_tm = root.get_node_or_null("TargetingManager")
	_ws = root.get_node_or_null("WorldService")
	_zm = root.get_node_or_null("ZoneManager")
	_pm = root.get_node_or_null("PlayerManager")
	_lobby = root.get_node_or_null("LobbyService")
	_check(_tm != null and _ws != null and _zm != null and _pm != null and _lobby != null,
		"the services the law drives are present")
	if _tm == null or _ws == null or _zm == null or _pm == null or _lobby == null:
		_finish()
		return

	# The shipped zone catalog first (the real doors stand in real zones), then
	# the harness zones this gate owns.
	if _zm.has_method("load_zones"):
		_zm.load_zones()
	var ZoneDataScript = load("res://core/schemas/zone_data.gd")
	for row in [[ZONE_A, Vector3(700, 0, 700)], [ZONE_B, Vector3(-700, 0, 700)],
			[ZONE_C, Vector3(700, 0, -700)], [STONE_ZONE, Vector3(0, 0, 900)]]:
		var z = ZoneDataScript.new()
		z.id = str(row[0])
		z.zone_center = row[1]
		z.zone_radius = 80.0
		_zm.register_zone(z)

	_body = BodyStub.new()
	_body.name = "Walker"
	_body.entity_id = BODY_ID
	_body.display_name = "Walker"
	# High enough that a level-gated door is refused for a REAL reason, not
	# because the harness body is a beginner.
	_body.level = 60
	_body.global_position = Vector3(700, 0, 700)
	_world.add_child(_body)
	_stone_body = BodyStub.new()
	_stone_body.name = "StoneWalker"
	_stone_body.entity_id = STONE_BODY_ID
	_stone_body.display_name = "StoneWalker"
	_stone_body.global_position = Vector3(0, 0, 900)
	_world.add_child(_stone_body)
	await process_frame
	# Each body registers with EntityService, so the enter law resolves the
	# walker by its principal id (the agent path) and not only the local seat.
	var es = root.get_node_or_null("EntityService")
	if es != null and es.has_method("register_entity"):
		es.register_entity(_body, null, BODY_ID)
		es.register_entity(_stone_body, null, STONE_BODY_ID)
	_pm.local_player = _body
	await process_frame
	_run()


func _run() -> void:
	# --- 1. A real world door travels ---------------------------------------
	var door: String = _ws.register_gateway({
		"display_name": "Enter Law Door",
		"position": Vector3(700, 0, 700),
		"from_zone": ZONE_A,
		"to_zone": ZONE_B,
		"to_position": Vector3(-700, 0, 700),
		"radius": 5.0,
		"activation_radius": 6.0,
	})
	_check(door != "", "a world door registers (%s)" % door)
	_zm.entity_enter_zone(_body, _zm.get_zone(ZONE_A))
	_body.global_position = Vector3(700, 0, 700)
	_tm.register_targetable(door, "gateway", null, "Enter Law Door",
		Vector3(700, 0, 700), 32)
	var walked: Dictionary = _tm.execute_action_on("enter", door, BODY_ID)
	print("  enter(%s) -> %s" % [door, str(walked)])
	_check(bool(walked.get("success", false)), "enter on a live world door answers success", str(walked))
	_check(String(walked.get("action", "")) == "enter_gateway",
		"the result carries the enter_gateway action", String(walked.get("action", "")))
	_check(str(_zm.get_entity_zone_id(_body)) == ZONE_B,
		"the body really travelled (the observable, not the message)",
		str(_zm.get_entity_zone_id(_body)))
	# The echo stub answered success and moved nobody: a success with the body
	# still in zone A is exactly what this gate must fail.
	_check(not _body.global_position.is_equal_approx(Vector3(700, 0, 700)),
		"the body left the door position", str(_body.global_position))

	# --- 2. A refused door refuses, and moves nobody ------------------------
	_zm.entity_enter_zone(_body, _zm.get_zone(ZONE_B))
	_body.global_position = Vector3(-700, 0, 700)
	var wrong: String = _ws.register_gateway({
		"display_name": "Other Side Door",
		"position": Vector3(700, 0, -700),
		"from_zone": ZONE_C,
		"to_zone": ZONE_A,
		"to_position": Vector3(700, 0, 700),
		"radius": 5.0,
		"activation_radius": 6.0,
	})
	_tm.register_targetable(wrong, "gateway", null, "Other Side Door",
		Vector3(700, 0, -700), 32)
	var refused: Dictionary = _tm.execute_action_on("enter", wrong, BODY_ID)
	print("  enter(%s) -> %s" % [wrong, str(refused)])
	_check(not bool(refused.get("success", true)),
		"a refused door does not answer success", str(refused))
	_check(str(refused.get("message", "")) != "" and String(refused.get("message", "")) != "Entering...",
		"the refusal says why", String(refused.get("message", "")))
	_check(str(_zm.get_entity_zone_id(_body)) == ZONE_B,
		"the refusal moved nobody", str(_zm.get_entity_zone_id(_body)))

	# --- 3. A bout stone enters through its own queue -----------------------
	var stone_script = load("res://scenes/worlds/arena_gateway.gd")
	_stone = stone_script.new()
	_stone.name = "EnterLawStone"
	_stone.zone_id = STONE_ZONE
	_stone.queue_mode = true
	_stone.global_position = Vector3(0, 0, 900)
	_world.add_child(_stone)
	_pm.local_player = _stone_body
	await process_frame
	await process_frame
	var stone_id := "arena_stone_" + STONE_ZONE
	_check(not _tm.get_targetable(stone_id).is_empty(),
		"the shipped stone registers as a targetable (%s)" % stone_id)
	# Round 68: a queue stone publishes the QUEUE, a gate publishes ENTER.
	# The label on its row is read off this list, so an `enter` here was a lie.
	var stone_schema := String(_tm.get_targetable(stone_id).get("schema_id", ""))
	_check(stone_schema == "bout_stone",
		"a queue stone registers with the bout_stone schema", stone_schema)
	var stone_acts: Array = _tm.get_available_actions_for(stone_id)
	_check(stone_acts.size() == 1 and String(stone_acts[0]) == "queue_bout",
		"the stone publishes the queue verb", str(stone_acts))
	var gate_acts: Array = _tm.get_available_actions_for(door)
	_check(gate_acts.has("enter") and not gate_acts.has("queue_bout"),
		"a real gate still publishes enter and not the queue", str(gate_acts))
	var entered: Dictionary = _tm.execute_action_on("enter", stone_id, STONE_BODY_ID)
	print("  enter(%s) -> %s" % [stone_id, str(entered)])
	_check(bool(entered.get("success", false)),
		"enter on a stone answers success", str(entered))
	_check(_lobby.queue_for(STONE_BODY_ID) == STONE_ZONE,
		"the stone's own queue holds the body (the observable)",
		String(_lobby.queue_for(STONE_BODY_ID)))
	_lobby.leave_queue(STONE_BODY_ID)

	# --- 4. A gateway with no entry refuses by name -------------------------
	var bare := "gateway_with_no_entry"
	_tm.register_targetable(bare, "gateway", null, "Bare Gateway", Vector3(0, 0, 0), 32)
	var ghost: Dictionary = _tm.execute_action_on("enter", bare, BODY_ID)
	print("  enter(%s) -> %s" % [bare, str(ghost)])
	_check(not bool(ghost.get("success", true)),
		"a gateway with no body and no world door refuses (not success)", str(ghost))
	_check(String(ghost.get("message", "")).contains(bare),
		"the refusal names the gateway", String(ghost.get("message", "")))

	# --- 5. A made-up id refuses by name ------------------------------------
	var dead: Dictionary = _tm.execute_action_on("enter", "gateway_that_never_was", BODY_ID)
	_check(not bool(dead.get("success", true)),
		"a made-up gateway id refuses", str(dead))
	_check(String(dead.get("message", "")).contains("gateway_that_never_was"),
		"the refusal names the made-up id", String(dead.get("message", "")))

	# --- The shipped catalog: every door target really travels ---------------
	# Each door is stood at its own source zone, then entered. A door must land
	# the body in the zone IT names; an anchor (a place-binder) must refuse the
	# walk-through. A success with the body still in the source zone is the echo
	# stub, and fails here.
	var doors := 0
	var travelled := 0
	for id in _all_world_doors():
		var name := str(id)
		var rec = _ws.call("get_gateway", name)
		if rec == null:
			continue
		var src := str(rec.from_zone_id)
		var dst := str(rec.to_zone_id)
		_tm.register_targetable(name, "gateway", null, name, Vector3.ZERO, 32)
		if src != "" and _zm.get_zone(src) != null:
			_zm.entity_enter_zone(_body, _zm.get_zone(src))
			_body.global_position = _zm.zone_seat(_zm.get_zone(src))
		var moved: Dictionary = _tm.execute_action_on("enter", name, BODY_ID)
		if bool(rec.is_anchor):
			_check(not bool(moved.get("success", true)),
				"anchor '%s' refuses a walk-through" % name, str(moved))
		elif bool(moved.get("success", false)):
			# A door that says yes MUST land the body where it says: in the
			# destination zone, or inside a live room of that zone when the
			# destination is instanced (the doorway opens the room).
			var arrived: String = str(_zm.get_entity_zone_id(_body))
			var arrived_room: String = str(moved.get("instance_id", ""))
			var in_dest: bool = arrived == dst
			if not in_dest and arrived_room != "" and arrived == arrived_room:
				var room_data: Dictionary = _zm.get_instance(arrived_room)
				in_dest = str(room_data.get("base_zone_id", "")) == dst
			_check(in_dest,
				"shipped door '%s' lands in %s" % [name, dst], str(moved))
			travelled += 1
		else:
			# A gated door refuses with a reason; that is honest too.
			_check(String(moved.get("message", "")) != "",
				"gated door '%s' refuses with a reason" % name, str(moved))
		doors += 1
	_check(doors >= 5, "the shipped gateway catalog is reachable (%d doors)" % doors)
	_check(travelled >= 2, "at least two shipped doors really carried the body (%d)" % travelled)

	# --- 6. A globe door lands INSIDE its destination disc -------------------
	# Round 84: `destination_position` is authored in metres of the destination
	# zone's own tangent plane, and this door used to assign them to
	# `global_position` as WORLD metres -- so a waypoint to the capitol landed at
	# (0,0,8), 31,415.9 m of arc away (pi x R, the antipode). A GLOBE zone (one
	# that authors `zone_seat_dir`) now converts through the same law every data
	# spawn uses; an INSTANCED destination opens its real room instance and
	# lands the body on that room's floor line.
	var globe_doors := 0
	var globe_landed := 0
	var planar_rooms := 0
	var arcs: Array = []
	for id in _all_world_doors():
		var name := str(id)
		var rec = _ws.call("get_gateway", name)
		if rec == null or bool(rec.is_anchor):
			continue
		var src := str(rec.from_zone_id)
		var dst := str(rec.to_zone_id)
		var dest_zone = _zm.get_zone(dst)
		if dest_zone == null:
			continue
		if src != "" and _zm.get_zone(src) != null:
			_zm.entity_enter_zone(_body, _zm.get_zone(src))
			_body.global_position = _zm.zone_seat(_zm.get_zone(src))
		var before: Vector3 = _body.global_position
		var answer: Dictionary = _ws.call("use_gateway", name, _body)
		if bool(answer.get("refused", false)):
			print("  NOTE: door '%s' refused by name: %s" % [name, str(answer.get("reason", ""))])
			continue
		var landed: Vector3 = _body.global_position
		var seat_dir: Vector3 = dest_zone.zone_seat_dir
		if seat_dir.length_squared() < 0.25:
			# An INSTANCED destination opens its real room: the body stands in
			# the room instance on the room's floor line, not at the bare zone's
			# planar bind point.
			planar_rooms += 1
			var room: String = str(answer.get("instance_id", ""))
			var room_zone: String = str(_zm.get_entity_zone_id(_body))
			var frame: Dictionary = _zm.resolve_zone_or_room(room) if room != "" else {}
			var floor_y: float = frame.get("seat", Vector3.ZERO).y
			_check(room != "" and room_zone == room
					and str(frame.get("base_zone_id", "")) == dst
					and absf(landed.y - floor_y) <= 0.05,
				"'%s' opens %s's room instance and lands on its floor" % [name, dst],
				"room '%s', zone '%s', landed %s, floor y %.2f" % [room, room_zone, str(landed), floor_y])
			continue
		globe_doors += 1
		var radius: float = ZoneSpawner.world_radius()
		var arc: float = landed.normalized().angle_to(seat_dir.normalized()) * radius
		arcs.append("%s=%.1f" % [name, arc])
		# The ARC is the measure, not `holds_position`: that door reads the shell
		# from the POSITION, and a body at the planet's core reads as a planar
		# body, so it answered true for a 31,415.9 m miss (measured this round).
		_check(arc <= float(dest_zone.zone_radius),
			"'%s' lands INSIDE '%s' (arc %.1f m of %.0f m)" % [name, dst, arc, float(dest_zone.zone_radius)],
			str(landed))
		_check(not landed.is_equal_approx(before), "'%s' really moved the body" % name, str(landed))
		globe_landed += 1
	_check(globe_doors >= 3, "the catalog carries globe doors to judge (%d)" % globe_doors, str(arcs))
	_check(globe_landed == globe_doors,
		"every globe door landed a body inside its disc (%d of %d)" % [globe_landed, globe_doors], str(arcs))
	if planar_rooms > 0:
		print("  NOTE: %d instanced room doors keep their planar landing" % planar_rooms)

	# --- 7. A door that names no zone refuses, and strands nobody ------------
	var nowhere_id: String = _ws.register_gateway({
		"display_name": "Door To Elsewhere",
		"position": Vector3(700, 0, 700),
		"from_zone": ZONE_A,
		"to_zone": "zone_that_never_was",
		"to_position": Vector3(0, 0, 0),
		"radius": 5.0,
		"activation_radius": 6.0,
	})
	_zm.entity_enter_zone(_body, _zm.get_zone(ZONE_A))
	_body.global_position = Vector3(700, 0, 700)
	var nowhere: Dictionary = _ws.call("use_gateway", nowhere_id, _body)
	_check(bool(nowhere.get("refused", false)) and str(nowhere.get("reason", "")).contains(nowhere_id),
		"a door that names no zone refuses by name", str(nowhere))
	_check(str(_zm.get_entity_zone_id(_body)) == ZONE_A
			and _body.global_position.is_equal_approx(Vector3(700, 0, 700)),
		"the unnamed-zone refusal moves nobody and strands nobody",
		"%s at %s" % [str(_zm.get_entity_zone_id(_body)), str(_body.global_position)])

	_finish()


## Every authored door WorldService actually holds (the catalog it registers
## at boot). A record that names no live door is skipped, not faked.
func _all_world_doors() -> Array:
	var out: Array = []
	var dir := DirAccess.open("res://data/gateways")
	if dir == null:
		return out
	for file in dir.get_files():
		if not str(file).ends_with(".tres"):
			continue
		var id := str(file).trim_suffix(".tres")
		if _ws.call("get_gateway", id) != null:
			out.append(id)
	return out


func _finish() -> void:
	if _world != null:
		_world.queue_free()
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _check(ok: bool, what: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("  [PASS] %s" % what)
		return
	_fail += 1
	print("  [FAIL] %s%s" % [what, "" if detail == "" else "  -- " + detail])
