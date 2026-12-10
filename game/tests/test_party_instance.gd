## test_party_instance.gd - two heroes in one room, and the room knows.
##
## Party seating had never been driven with real bodies. Three things were
## wrong and all three are about TRUSTING THE CALLER:
##   * `join_party_instance(entity, zone, ids)` seated any id it was handed --
##     no membership check at all, so a player could bring a stranger into a
##     room by naming them;
##   * the owner of record was `party_ids[0]`, i.e. whoever the caller put
##     first, instead of the party's authored leader;
##   * `add_to_instance` appended the body BEFORE `entity_enter_zone`, so a
##     body the zone refused (level gate) still sat on the room's roster
##     forever without ever being in the room.
##
## This gate drives the real doors: PartyService invite/accept, then
## InstanceService.join_party_instance, then the room's own boss and the
## completion law. A room is one room; one boss; one clear by one hand; the
## other member sees the same cleared state; a non-member is refused by name
## and no room is minted for the attempt.
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const A: String = "party_instance_a"
const B: String = "party_instance_b"
const C: String = "party_instance_c"
const D: String = "party_instance_d"

var _pass: int = 0
var _fail: int = 0
var _cleared: Array = []
var _room: String = ""
var _party_id: String = ""
var _bodies: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


## A member method, never a lambda: `instance_cleared` lives on an autoload
## that outlives this SceneTree.
func _on_cleared(instance_id: String, _data: Dictionary) -> void:
	_cleared.append(instance_id)


## One hero body, registered, standing in the base zone. `level` is authored
## because the zone's own entry law is a real gate this gate must respect.
func _hero(pid: String, level: int) -> Node:
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = level
	root.add_child(body)
	await process_frame
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(body, null, pid)
	_bodies.append(body)
	return body


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("SpawnService")
	var inst = root.get_node_or_null("InstanceService")
	var ps = root.get_node_or_null("PartyService")
	var pm = root.get_node_or_null("PlayerManager")
	_check(zm != null and ds != null and svc != null and inst != null and ps != null,
		"ZoneManager + DataService + SpawnService + InstanceService + PartyService are up")
	if zm == null or ds == null or svc == null or inst == null or ps == null:
		_finish()
		return
	var zone = ds.get_zone(ZONE)
	_check(zone != null and bool(zone.is_instanced),
		"the depths zone is authored and declares itself instanced")
	# A --script boot has no persisted zone store; register the authored record
	# the same way the other instance gates do, or create_instance refuses for
	# the wrong reason.
	zm.register_zone(load("res://data/zones/%s.tres" % ZONE))
	if not zm.instance_cleared.is_connected(_on_cleared):
		zm.instance_cleared.connect(_on_cleared)

	var a = await _hero(A, 60)
	var b = await _hero(B, 60)
	var c = await _hero(C, 60)
	var d = await _hero(D, 1)
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(a)
	for body in [a, b, c, d]:
		body.global_position = Vector3(400, 0, 400)
	var home = zm.get_zone("zone_starter_plains")
	if home != null:
		for body in [a, b, c]:
			zm.entity_enter_zone(body, home)
	await process_frame

	# --- 1. a party of two, through invite and accept ------------------------
	_party_id = ps.create_party(A)
	_check(_party_id != "", "the leader's party is created (%s)" % _party_id)
	var invited: bool = ps.invite_player(A, B)
	_check(invited, "the leader invites '%s' through the real door" % B)
	var accepted: bool = ps.accept_invite(B)
	_check(accepted and ps.is_in_party(B) and ps.get_party_size(_party_id) == 2,
		"'%s' accepts and the roster holds 2" % B)
	_check(not ps.is_in_party(C), "'%s' is in no party (the stranger)" % C)

	# --- 2. a stranger cannot be smuggled in by id ---------------------------
	var before_rooms: int = zm._instances.size()
	var stranger_ids: Array[String] = [C]
	var sneaked: Dictionary = inst.join_party_instance(a, ZONE, stranger_ids)
	var sneaked_reason: String = str(sneaked.get("reason", ""))
	_check(str(sneaked.get("instance_id", "")) == "" and sneaked_reason.contains(C),
		"a non-member id is refused BY NAME and opens no room: '%s'" % sneaked_reason)
	_check(zm._instances.size() == before_rooms,
		"the refused join minted no room (rooms %d -> %d)" % [before_rooms, zm._instances.size()])
	var self_ids: Array[String] = [A]
	var self_list: Dictionary = inst.join_party_instance(a, ZONE, self_ids)
	_check(str(self_list.get("reason", "")).contains("own party member"),
		"a body cannot list itself as its own companion: '%s'" % str(self_list.get("reason", "")))

	# --- 3. the party enters ONE room, both bodies in it --------------------
	var party_ids: Array[String] = [B]
	var joined: Dictionary = inst.join_party_instance(a, ZONE, party_ids)
	_room = str(joined.get("instance_id", ""))
	var data: Dictionary = zm.get_instance(_room) if _room != "" else {}
	var players: Array = data.get("players", [])
	_check(_room != "" and bool(joined.get("capacity_ok", false)),
		"the party is seated (%s)" % _room)
	_check(players.has(a) and players.has(b) and players.size() == 2,
		"the room's roster holds BOTH heroes exactly once (%d)" % players.size())
	_check(zm.get_entity_zone_id(a) == zm.get_entity_zone_id(b),
		"both heroes stand in the same zone ('%s')" % str(zm.get_entity_zone_id(a)))
	var rooms_here: int = 0
	for iid in zm._instances:
		if str(zm._instances[iid].get("base_zone_id", "")) == ZONE:
			rooms_here += 1
	_check(rooms_here == 1, "the dungeon holds exactly one room for the party (%d)" % rooms_here)
	_check(str(data.get("owner_id", "")) == A,
		"the owner of record is the party's LEADER, not index 0 of a list ('%s')" % str(data.get("owner_id", "")))

	# --- 4. one boss, one clear, one hand -----------------------------------
	await process_frame
	await process_frame
	var boss = svc.get_instance_boss(_room)
	_check(boss != null and is_instance_valid(boss), "the room arms exactly one boss")
	var xp_before: int = int(a.experience)
	if boss != null and is_instance_valid(boss):
		boss.take_damage(999999999, a)
		await process_frame
		await process_frame
	_check(bool(data.get("cleared", false)), "the room records its clear")
	_check(str(data.get("cleared_by", "")) == A,
		"the clear names the hand that landed it ('%s')" % str(data.get("cleared_by", "")))
	_check(_cleared.size() == 1 and str(_cleared[0]) == _room,
		"instance_cleared fired once, for this room (%d, %s)" % [_cleared.size(), str(_cleared)])
	_check(int(a.experience) > xp_before,
		"the leader was paid once (xp %d -> %d)" % [xp_before, int(a.experience)])
	var b_sees: bool = zm.is_instance_cleared(_room)
	_check(b_sees, "the OTHER member sees the same cleared state (no second room to clear)")
	var rearm: String = str(svc.instance_boss_refusal(_room))
	_check(rearm.contains("cleared") and rearm.contains(A),
		"the room will not re-arm and names the hand: '%s'" % rearm)

	# --- 5. a body the zone refuses is not on the roster --------------------
	var d_enter: bool = zm.add_to_instance(d, _room)
	_check(not d_enter and not zm.get_instance(_room).get("players", []).has(d),
		"a level-gated body is refused entry and never joins the roster")
	var remaining: Array = zm.get_instance(_room).get("players", [])
	_check(remaining.size() == 2,
		"the roster still holds exactly the two party members (%d)" % remaining.size())

	# --- teardown -----------------------------------------------------------
	_check(zm.destroy_instance(_room), "the room tears down")
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	if _party_id != "":
		ps.disband_party(_party_id)
	if zm.instance_cleared.is_connected(_on_cleared):
		zm.instance_cleared.disconnect(_on_cleared)
	_finish()


func _finish() -> void:
	print("")
	if _fail == 0:
		print("=== PARTY INSTANCE: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== PARTY INSTANCE: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
