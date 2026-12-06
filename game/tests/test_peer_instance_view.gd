## test_peer_instance_view.gd - what a peer is allowed to SEE of the rooms.
##
## `list_rooms` is the server's board: every zone, its live room id, its
## state, its occupants. That is the right answer for a board an operator
## reads and the wrong answer to hand a peer, because two peers in two
## different instances would learn each other's room id and roster.
##
## The per-peer view is one read of the SAME truth (ZoneManager's instance
## table and its zone tracker -- there is no second room registry):
##   * the peer's own room, in full: room id, base zone, member ids, capacity,
##     lobby state, cleared flag;
##   * every other armed zone as a SUMMARY: occupant count, room count,
##     capacity, state -- never a room id and never a member id;
##   * a peer in no room reads a named LOBBY view, not an empty dictionary;
##   * an id with no body is refused BY NAME.
## A body that walks out of a room is not counted in it any more: members are
## the bodies the zone tracker says stand there, so a stale seat cannot leak.
##
## What is pinned:
##   1 OWN ROOM. Two peers, two rooms: each sees its own room id and roster.
##   2 NO LEAK. Peer A's view never contains peer B's id or peer B's room id.
##   3 SUMMARIES. The other zone appears as counts only, with no instance id.
##   4 MOVE. Seating B in A's room updates BOTH views in one read.
##   5 LEAVE. Freeing B's seat returns B to a named LOBBY view and drops it
##     from A's roster.
##   6 REFUSALS. A blank id and an id with no body are refused by name.
##   7 THE SERVER BOARD IS UNCHANGED. `list_rooms` still carries instance ids
##     for every room, and losing a room moves that peer to the lobby.
##
## Run:
##   godot --headless --path game --script res://tests/test_peer_instance_view.gd
##
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const DEPTHS: String = "zone_dungeon_forest_depths"
const VAULT: String = "zone_dungeon_sunken_vault"

var _pass: int = 0
var _fail: int = 0
var _bodies: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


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


## Every string a peer could read out of its view, for the leak legs.
func _strings_in(value) -> String:
	var out: String = ""
	match typeof(value):
		TYPE_DICTIONARY:
			for key in value.keys():
				out += str(key) + "=" + _strings_in(value[key]) + ";"
		TYPE_ARRAY:
			for item in value:
				out += _strings_in(item) + ","
		_:
			out = str(value)
	return out


func _summary_rows(view: Dictionary) -> Array:
	return view.get("rooms", []) if view.get("rooms", []) is Array else []


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("InstanceService")
	_check(zm != null and ds != null and svc != null,
		"ZoneManager + DataService + InstanceService are up")
	if zm == null or ds == null or svc == null:
		_finish()
		return
	# --- 0. the door exists at all ----------------------------------------
	_check(svc.has_method("view_for_peer"),
		"InstanceService answers a per-peer view")
	_check(svc.has_method("leave_room"),
		"and one door for leaving a room")
	if not svc.has_method("view_for_peer") or not svc.has_method("leave_room"):
		_finish()
		return

	# --- 1. two peers, two rooms ------------------------------------------
	zm.register_zone(load("res://data/zones/%s.tres" % DEPTHS))
	zm.register_zone(load("res://data/zones/%s.tres" % VAULT))
	var room_a: String = str(zm.create_instance(DEPTHS))
	var room_b: String = str(zm.create_instance(VAULT))
	_check(room_a != "" and room_b != "" and room_a != room_b,
		"two rooms are armed", "%s / %s" % [room_a, room_b])
	var peer_a = await _hero("peer_view_a", 60)
	var peer_b = await _hero("peer_view_b", 60)
	var joined_a: Dictionary = svc.join_instance(peer_a, DEPTHS)
	var joined_b: Dictionary = svc.join_instance(peer_b, VAULT)
	_check(bool(joined_a.get("capacity_ok", false)) and bool(joined_b.get("capacity_ok", false)),
		"both peers are seated", "%s / %s" % [str(joined_a.get("instance_id", "")), str(joined_b.get("instance_id", ""))])

	var view_a: Dictionary = svc.view_for_peer("peer_view_a")
	var view_b: Dictionary = svc.view_for_peer("peer_view_b")
	_check(str(view_a.get("refusal", "x")) == "" and str(view_b.get("refusal", "x")) == "",
		"a seated peer has a view with no refusal",
		"a=%s b=%s" % [str(view_a.get("refusal", "")), str(view_b.get("refusal", ""))])
	_check(str(view_a.get("room_id", "")) == room_a,
		"peer A's view names its OWN room", str(view_a.get("room_id", "")))
	_check(str(view_a.get("zone_id", "")) == DEPTHS,
		"and the base zone that room was opened from", str(view_a.get("zone_id", "")))
	_check(view_a.get("members", []) == ["peer_view_a"],
		"and its own roster is the peer alone", str(view_a.get("members", [])))
	_check(str(view_b.get("room_id", "")) == room_b
		and view_b.get("members", []) == ["peer_view_b"],
		"peer B's view names ITS own room and roster",
		"%s %s" % [str(view_b.get("room_id", "")), str(view_b.get("members", []))])

	# --- 2. no leak -------------------------------------------------------
	var text_a: String = _strings_in(view_a)
	_check(text_a.find("peer_view_b") < 0,
		"peer A's view never contains peer B's id")
	_check(text_a.find(room_b) < 0,
		"and never contains peer B's room id", room_b)
	var text_b: String = _strings_in(view_b)
	_check(text_b.find("peer_view_a") < 0 and text_b.find(room_a) < 0,
		"peer B's view never contains peer A's id or room id")

	# --- 3. summaries are counts, not rosters -----------------------------
	var rows_a: Array = _summary_rows(view_a)
	_check(rows_a.size() == 1 and str(rows_a[0].get("zone_id", "")) == VAULT,
		"the other armed zone is listed as one summary row",
		str(rows_a.size()))
	var vault_row: Dictionary = rows_a[0] if rows_a.size() > 0 else {}
	_check(int(vault_row.get("occupied", -1)) == 1,
		"the summary counts peer B as an occupant", str(vault_row.get("occupied", "")))
	_check(not vault_row.has("members") and not vault_row.has("instance_id"),
		"the summary carries neither members nor an instance id",
		str(vault_row.keys()))
	_check(int(vault_row.get("rooms", -1)) >= 1,
		"and it says how many rooms the zone has open", str(vault_row.get("rooms", "")))

	# --- 4. a move updates both views -------------------------------------
	zm.add_to_instance(peer_b, room_a)
	var moved_a: Dictionary = svc.view_for_peer("peer_view_a")
	var moved_b: Dictionary = svc.view_for_peer("peer_view_b")
	_check(str(moved_b.get("room_id", "")) == room_a,
		"moving B into A's room moves B's own view", str(moved_b.get("room_id", "")))
	_check(moved_a.get("members", []).has("peer_view_b"),
		"and A's roster now holds B", str(moved_a.get("members", [])))
	var moved_rows: Array = _summary_rows(moved_a)
	var depths_row: Dictionary = moved_rows[0] if moved_rows.size() > 0 else {}
	_check(moved_rows.size() == 1
		and str(depths_row.get("zone_id", "")) == VAULT
		and int(depths_row.get("occupied", -1)) == 0,
		"while the zone B left now counts nobody standing there",
		"%s occupied=%s" % [str(depths_row.get("zone_id", "")), str(depths_row.get("occupied", ""))])

	# --- 5. leaving is one door -------------------------------------------
	var left: Dictionary = svc.leave_room("peer_view_b")
	_check(str(left.get("room_id", "x")) == "",
		"leaving frees the room in the returned view", str(left.get("room_id", "")))
	_check(str(left.get("state", "")) == "LOBBY",
		"and names the state it returned to", str(left.get("state", "")))
	var after_a: Dictionary = svc.view_for_peer("peer_view_a")
	_check(not after_a.get("members", []).has("peer_view_b"),
		"the room A stands in no longer lists B", str(after_a.get("members", [])))

	# --- 6. refusals by name ----------------------------------------------
	var blank: Dictionary = svc.view_for_peer("")
	_check(str(blank.get("refusal", "")).find("peer id") >= 0,
		"a blank id is refused by name", str(blank.get("refusal", "")))
	var ghost: Dictionary = svc.view_for_peer("peer_ghost")
	_check(str(ghost.get("refusal", "")).find("peer_ghost") >= 0,
		"an id with no body is refused BY NAME", str(ghost.get("refusal", "")))
	var lobby = await _hero("peer_view_lobby", 60)
	var lobby_view: Dictionary = svc.view_for_peer("peer_view_lobby")
	_check(str(lobby_view.get("refusal", "x")) == ""
		and str(lobby_view.get("room_id", "x")) == ""
		and str(lobby_view.get("state", "")) == "LOBBY",
		"a body in no room reads a named lobby view, not a refusal",
		"state=%s room=%s" % [str(lobby_view.get("state", "")), str(lobby_view.get("room_id", ""))])
	_check(_strings_in(lobby_view).find(room_a) < 0,
		"and the lobby view still leaks no room id")

	# --- 7. the server board is unchanged ---------------------------------
	var board: Array = svc.list_rooms(peer_a)
	var board_zones: Array = []
	var board_rooms: Array = []
	for row in board:
		board_zones.append(str(row.get("zone_id", "")))
		board_rooms.append(str(row.get("instance_id", "")))
	_check(board_zones == [DEPTHS, VAULT],
		"list_rooms still lists every armed zone in level order", str(board_zones))
	_check(board_rooms.has(room_a),
		"and still carries the room id for the server board", str(board_rooms))

	# --- 8. a destroyed room moves its peer to the lobby -----------------
	zm.destroy_instance(room_b)
	var orphan: Dictionary = svc.view_for_peer("peer_view_b")
	_check(str(orphan.get("room_id", "x")) == ""
		and str(orphan.get("state", "")) == "LOBBY",
		"a peer whose room is gone reads the lobby view",
		"room=%s state=%s" % [str(orphan.get("room_id", "")), str(orphan.get("state", ""))])
	var direct = await _hero("peer_view_direct", 60)
	zm.add_to_instance(direct, room_a)
	var derived: Dictionary = svc.view_for_peer("peer_view_direct")
	_check(str(derived.get("room_id", "")) == room_a,
		"a seat opened in ZoneManager shows up with no bookkeeping call",
		str(derived.get("room_id", "")))

	_finish()


func _finish() -> void:
	print("")
	if _fail == 0:
		print("=== PEER INSTANCE VIEW: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== PEER INSTANCE VIEW: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
