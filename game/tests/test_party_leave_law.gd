## test_party_leave_law - leaving a party, and the ONE state that refuses it.
##
## Any member may leave; the last member leaving disbands the party; the leader
## leaving hands leadership on. Those three were already true. What was not: a
## member standing INSIDE A LIVE ROOM could leave, which left the leaver in a run
## whose party they no longer belonged to and the rest fighting on with a roster
## the room was opened for -- a dead party on both sides. The refusal now names
## the door out (the Rooms board's Leave Room) instead of doing nothing.
##
## This gate builds real bodies, a real room and the real pane and asserts:
##
##   L1. A member who is not the leader leaves and the party lives on.
##   L2. The leader leaving hands leadership to a remaining member.
##   L3. The last member leaving DISBANDS the party.
##   L4. A body inside a live room is REFUSED with the reason, and its
##       membership is untouched (the pane states the same sentence).
##   L5. Once the body leaves the room, the party door opens.
##   L6. The agent door answers the same reason (one owner, two doors).
##
## Each leg uses FRESH body ids: the game's own party rate gate allows one action
## per three seconds per subject, and these legs are about leaving, not the gate.
##
## Run: bash scripts/godot_test_runner.sh test_party_leave_law
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
## Instance creation is rate limited per owner (one token per 20 s), so the room
## here uses its own owner id.
const OWNER: String = "pleave_owner"

var _pass: int = 0
var _fail: int = 0
var _ps: Node = null
var _zm: Node = null
var _bodies: Dictionary = {}
var _room: String = ""


func _initialize() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label, "  ", detail)


func _hero(pid: String) -> Node:
	var gate := root.get_node_or_null("GateService")
	if gate != null and gate.has_method("reset"):
		gate.reset(pid)
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = 60
	root.add_child(body)
	await process_frame
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(body, null, pid)
	_bodies[pid] = body
	return body


func _party_of(pid: String) -> String:
	return str(_ps.get_player_party(pid).get("id", ""))


func _run() -> void:
	await process_frame
	_ps = root.get_node_or_null("PartyService")
	_zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	_check("PartyService + ZoneManager + DataService are up", _ps != null and _zm != null and ds != null)
	if _ps == null or _zm == null or ds == null:
		_finish()
		return
	# A --script boot has no persisted zone store: register the authored record
	# the same way the other instance gates do.
	_zm.register_zone(load("res://data/zones/%s.tres" % ZONE))

	await _leg_a_member_leaves()
	await _leg_the_leader_hands_leadership_on()
	await _leg_the_last_member_disbands()
	await _leg_a_room_refuses_the_leave()
	await _leg_the_room_exit_opens_the_door()
	await _leg_the_agent_door_agrees()

	_finish()


func _leg_a_member_leaves() -> void:
	await _hero("pleave_a1")
	await _hero("pleave_b1")
	var pid: String = str(_ps.create_party("pleave_a1"))
	_check("L1: the leader starts a party", pid != "", pid)
	_ps.add_member(pid, "pleave_b1", "pleave_a1")
	_check("L1: the mate leaves", bool(_ps.leave_party("pleave_b1")))
	_check("L1: the mate is out", not bool(_ps.is_in_party("pleave_b1")))
	_check("L1: the party lives on", _party_of("pleave_a1") == pid, _party_of("pleave_a1"))


func _leg_the_leader_hands_leadership_on() -> void:
	await _hero("pleave_a2")
	await _hero("pleave_b2")
	var pid: String = str(_ps.create_party("pleave_a2"))
	_check("L2: a party opens", pid != "", pid)
	_ps.add_member(pid, "pleave_b2", "pleave_a2")
	_check("L2: the leader leaves", bool(_ps.leave_party("pleave_a2")))
	_check("L2: the leader is out", not bool(_ps.is_in_party("pleave_a2")))
	_check("L2: leadership moved to the member who stayed",
			str(_ps.get_player_party("pleave_b2").get("leader_id", "")) == "pleave_b2",
			str(_ps.get_player_party("pleave_b2")))


func _leg_the_last_member_disbands() -> void:
	await _hero("pleave_a3")
	var pid: String = str(_ps.create_party("pleave_a3"))
	_check("L3: a solo party opens", pid != "", pid)
	_check("L3: the last member leaves", bool(_ps.leave_party("pleave_a3")))
	_check("L3: the party is gone", (_ps.get_party(pid) as Dictionary).is_empty())
	_check("L3: and nobody is tracked in it", not bool(_ps.is_in_party("pleave_a3")))


## A live room, with both party members standing in it.
func _leg_a_room_refuses_the_leave() -> void:
	await _hero("pleave_a4")
	await _hero("pleave_b4")
	var pid: String = str(_ps.create_party("pleave_a4"))
	_check("L4: the party opens", pid != "", pid)
	_ps.add_member(pid, "pleave_b4", "pleave_a4")
	_room = str(_zm.create_instance(ZONE, OWNER))
	_check("L4: a room opens", _room != "", _room)
	var room_zone = _zm.get_zone(_room)
	_check("L4: the room is a zone bodies can stand in", room_zone != null)
	if room_zone == null:
		return
	_check("L4: both members stand in it",
			bool(_zm.entity_enter_zone(_bodies["pleave_a4"], room_zone))
			and bool(_zm.entity_enter_zone(_bodies["pleave_b4"], room_zone)))
	_check("L4: the room law sees the mate inside", bool(_zm.is_body_in_room(_bodies["pleave_b4"])))

	var why: String = str(_ps.leave_refusal("pleave_b4"))
	_check("L4: the leave is refused BY NAME", why == str(_ps.REFUSAL["in_room"]), why)
	_check("L4: the service's own door agrees", not bool(_ps.leave_party("pleave_b4")))
	_check("L4: the mate is still in the party", _party_of("pleave_b4") == pid, _party_of("pleave_b4"))

	# The pane states the same sentence -- a reason you cannot read is not one.
	var script: Script = load("res://ui/social/party_ui.gd")
	var ui = script.new()
	root.add_child(ui)
	await process_frame
	ui.open("pleave_b4")
	await process_frame
	await process_frame
	ui.call("_on_leave")
	await process_frame
	_check("L4: the pane states the refusal", ui._status_label.text == why, ui._status_label.text)
	_check("L4: and the mate is still in the party after the press", _party_of("pleave_b4") == pid)
	ui.queue_free()
	await process_frame


func _leg_the_room_exit_opens_the_door() -> void:
	# The Rooms board's Leave Room door, through the world's own call.
	_zm.entity_exit_zone(_bodies["pleave_b4"])
	_check("L5: the mate is out of the room", not bool(_zm.is_body_in_room(_bodies["pleave_b4"])))
	_check("L5: the refusal is gone", str(_ps.leave_refusal("pleave_b4")) == "")
	_check("L5: and the party door opens", bool(_ps.leave_party("pleave_b4")))


func _leg_the_agent_door_agrees() -> void:
	# One owner, two doors: the agent verb reads the SAME refusal the pane does.
	var pid: String = _party_of("pleave_a4")
	_ps.add_member(pid, "pleave_b4", "pleave_a4")
	var room_zone = _zm.get_zone(_room)
	_zm.entity_enter_zone(_bodies["pleave_b4"], room_zone)
	var drv = root.get_node_or_null("AgentDriver")
	_check("L6: the agent driver is up", drv != null)
	if drv == null:
		return
	var answered: Dictionary = drv._verb_party_leave(_bodies["pleave_b4"])
	_check("L6: the agent door reports the reason",
			not bool(answered.get("ok", true))
			and str(answered.get("reason", "")) == str(_ps.REFUSAL["in_room"]), str(answered))
	_zm.entity_exit_zone(_bodies["pleave_b4"])
	_check("L6: and opens once the body leaves the room",
			bool(drv._verb_party_leave(_bodies["pleave_b4"]).get("ok", false)))


func _finish() -> void:
	for pid in _bodies.keys():
		var body = _bodies[pid]
		if is_instance_valid(body):
			if _zm != null and bool(_zm.is_body_in_room(body)):
				_zm.entity_exit_zone(body)
			body.queue_free()
	if _pass + _fail == 0:
		printerr("test_party_leave_law: NO CHECKS RAN")
		quit(2)
		return
	print("PARTY_LEAVE_LAW: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
