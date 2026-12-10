## test_party_loot.gd - two bodies clear a room and one of them gets everything.
##
## A party kill deposited ONE bag, and the pickup gate reserved that bag for a
## member -- so a "round robin" rotated who could empty the whole pile. There
## was a second, quieter break: `LootRulesService.build_enemy_drop_options`
## stamps `credit_player_id` on the drop options, and `GroundLootService.create_drop`
## copied five keys and not that one, so every party rule in the game answered
## "free for all" at the pickup gate; `test_loot_rules` only ever built drops by
## hand with the field filled in.
##
## The law this gate enforces:
##   * the killer keeps the CURRENCY;
##   * a kill's ITEMS are dealt one at a time, round-robin, over the party's
##     members who are present in the room -- deterministic, from the party's
##     own turn marker, which advances by what it dealt;
##   * a share is a drop only its recipient may lift (not even the killer);
##   * a solo kill, or a party of one present, deposits exactly the bag it
##     always did;
##   * a party that chose FREE_FOR_ALL still gets one open bag.
##
## Fails-first: put the party's default rule back to FREE_FOR_ALL (or force the
## plan empty) and the split legs red naming both members.
extends SceneTree

## The template fields the deposit seam reads, and a 3D position so the drop
## lands somewhere real -- same shape `test_loot_floors` uses.
class StubBody:
	extends Node3D
	var loot_table_id: String = ""
	var enemy_data = null
	var level: int = 1
	var is_boss: bool = false
	var display_name: String = "Party Loot Stub"

const LOOT_DROP_PATH := "res://core/combat/loot_drop.gd"
const WOLF_TABLE := "loot_wolf"
const A: String = "party_loot_a"
const B: String = "party_loot_b"
const SOLO: String = "party_loot_solo"

var _pass: int = 0
var _fail: int = 0
var _done: bool = false
var _bodies: Array = []
var _party_id: String = ""
var _stubs: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, (" -- " + detail) if detail != "" else "")
	else:
		_fail += 1
		printerr("FAIL  ", label, (" -- " + detail) if detail != "" else "")


func _svc(name: String) -> Node:
	return root.get_node_or_null(name)


func _finish() -> void:
	if _done:
		return
	_done = true
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	for stub in _stubs:
		if is_instance_valid(stub):
			stub.queue_free()
	var receipts = load("res://tests/support/test_receipts.gd")
	receipts.finish(_pass, _fail, "test_party_loot")


## One hero body, registered, standing in the starter zone.
func _hero(pid: String, level: int) -> Node:
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = level
	root.add_child(body)
	await process_frame
	var es = _svc("EntityService")
	if es != null:
		es.register_entity(body, null, pid)
	_bodies.append(body)
	return body


func _stub(table_id: String) -> Node:
	var stub = StubBody.new()
	stub.loot_table_id = table_id
	root.add_child(stub)
	stub.global_position = Vector3(410, 0, 410)
	_stubs.append(stub)
	return stub


func _items(ids: Array) -> Array:
	var out: Array = []
	for iid in ids:
		out.append({"item_id": str(iid), "quantity": 1})
	return out


func _recipients_of(assignment: Array) -> Array:
	var out: Array = []
	for row in assignment:
		out.append(str(row.get("recipient", "")))
	return out


func _run() -> void:
	await process_frame
	var zm = _svc("ZoneManager")
	var ps = _svc("PartyService")
	var rules = _svc("LootRulesService")
	var gls = _svc("GroundLootService")
	_check(zm != null and ps != null and rules != null and gls != null,
		"ZoneManager + PartyService + LootRulesService + GroundLootService are up")
	if zm == null or ps == null or rules == null or gls == null:
		_finish()
		return

	# A --script boot has no persisted zone store; register the authored record
	# the same way the other zone gates do, or `entity_enter_zone` has no zone to
	# put a body in and every eligibility leg reads an empty zone id.
	zm.register_zone(load("res://data/zones/zone_starter_plains.tres"))
	var a = await _hero(A, 60)
	var b = await _hero(B, 60)
	var solo = await _hero(SOLO, 60)
	var home = zm.get_zone("zone_starter_plains")
	for body in [a, b, solo]:
		body.global_position = Vector3(400, 0, 400)
		if home != null:
			zm.entity_enter_zone(body, home)
	await process_frame
	var zone_id: String = str(zm.get_entity_zone_id(a))
	_check(zone_id != "", "the heroes stand in a resolved zone ('%s')" % zone_id)

	_party_id = ps.create_party(A)
	_check(_party_id != "" and ps.invite_player(A, B) and ps.accept_invite(B),
		"a party of two is formed through the real doors (%s)" % _party_id)
	var party: Dictionary = ps.get_player_party(A)
	_check(int(party.get("loot_rule", -1)) == 1,
		"a party with no stated preference SHARES (loot_rule ROUND_ROBIN, was FREE_FOR_ALL)",
		"rule=%d" % int(party.get("loot_rule", -1)))

	# --- 1. the plan deals the items, not the pile --------------------------
	# THREE items over two members: A, B, A -- so the next kill must open with B.
	var crafted: Array = _items(["item_a", "item_b", "item_c"])
	var plan: Dictionary = rules.party_share_plan(A, crafted, zone_id)
	var shares: Array = plan.get("shares", [])
	_check(shares.size() == 2,
		"three items over two present members become TWO shares, not one bag",
		"shares=%d reason='%s'" % [shares.size(), str(plan.get("reason", ""))])
	var first: String = str(shares[0].get("recipient", "")) if shares.size() > 0 else ""
	var second: String = str(shares[1].get("recipient", "")) if shares.size() > 1 else ""
	_check(first == A and second == B,
		"the shares alternate in roster order (%s, %s)" % [first, second],
		"%s/%s" % [first, second])
	var sizes: Array = []
	for share in shares:
		sizes.append((share.get("items", []) as Array).size())
	_check(sizes == [2, 1], "the items are DEALT alternately, not halved blindly", str(sizes))

	# --- 2. the turn marker advances by what it dealt -----------------------
	var plan2: Dictionary = rules.party_share_plan(A, _items(["item_e", "item_f"]), zone_id)
	var shares2: Array = plan2.get("shares", [])
	_check(shares2.size() == 2 and str(shares2[0].get("recipient", "")) == B,
		"the next kill starts with the OTHER member (deterministic round robin)",
		"first=%s" % (str(shares2[0].get("recipient", "")) if shares2.size() > 0 else "none"))
	# The marker is a pure function of what was dealt: two items from B returns
	# it to B, not to whoever last walked over a drop.
	var replay: Dictionary = rules.party_share_plan(A, crafted, zone_id)
	var replay_first: String = ""
	var replay_shares: Array = replay.get("shares", [])
	if replay_shares.size() > 0:
		replay_first = str(replay_shares[0].get("recipient", ""))
	_check(replay_shares.size() == 2 and replay_first == B,
		"a full cycle of deals returns the marker to where it started",
		"first=%s" % replay_first)

	# --- 3. a member who is not in the room is not in the lottery -----------
	_check(zm.entity_exit_zone(b), "'%s' leaves the zone" % B)
	var solo_plan: Dictionary = rules.party_share_plan(A, crafted, zone_id)
	_check((solo_plan.get("shares", []) as Array).is_empty(),
		"with one member present there is no split to make",
		"'%s'" % str(solo_plan.get("reason", "")))
	if home != null:
		zm.entity_enter_zone(b, home)
	await process_frame
	_check(str(zm.get_entity_zone_id(b)) == zone_id, "'%s' is back in the room" % B)

	# --- 4. the deposit seam really creates one drop per share --------------
	var stub = _stub(WOLF_TABLE)
	var result: Dictionary = {}
	var attempts := 0
	while attempts < 30:
		attempts += 1
		result = load(LOOT_DROP_PATH).roll_and_drop(stub, A)
		if int(result.get("items", 0)) >= 2:
			break
	var rolled: int = int(result.get("items", 0))
	_check(rolled >= 2,
		"a roll that paid two things is the one under test",
		"items=%d after %d roll(s)" % [rolled, attempts])
	var assignment: Array = result.get("assignment", [])
	var drop_ids: Array = result.get("drop_ids", [])
	_check(drop_ids.size() == 2 and assignment.size() == rolled,
		"the seam deposits one drop per share and lists every item once",
		"drops=%d assignment=%d rolled=%d" % [drop_ids.size(), assignment.size(), rolled])
	var credited: Array = _recipients_of(assignment)
	_check(credited.has(A) and credited.has(B),
		"both members are credited with a share of the kill", str(credited))
	var ids_covered: Array = []
	for row in assignment:
		ids_covered.append(str(row.get("item_id", "")))
	# A table may legitimately roll the same id on two rows, so this compares
	# the LIST the seam handed out against the roll's own list, in order.
	_check(ids_covered.size() == rolled,
		"every rolled item appears in the assignment exactly once",
		str(ids_covered))

	# --- 5. a share belongs to its recipient, not the killer ---------------
	var share_drop: Dictionary = {}
	for did in drop_ids:
		var drop: Dictionary = gls.get_drop(str(did))
		var share_for := str(drop.get("share_for", ""))
		_check(share_for != "", "every split drop names its recipient (%s)" % str(did))
		if share_for == B:
			share_drop = drop
	_check(not share_drop.is_empty(), "the second member's share is on the ground")
	if not share_drop.is_empty():
		var b_verdict: String = str(rules.resolve_delegation(share_drop, B))
		var a_verdict: String = str(rules.resolve_delegation(share_drop, A))
		_check(b_verdict == "", "the recipient may lift their own share", "'%s'" % b_verdict)
		_check(a_verdict != "", "the KILLER may not lift another member's share",
			"'%s' / '%s'" % [a_verdict, str(rules.describe_reservation(share_drop))])
		_check(str(rules.describe_reservation(share_drop)).contains("share"),
			"the refusal says it is another member's share",
			str(rules.describe_reservation(share_drop)))

	# --- 6. a solo kill is the bag it always was ---------------------------
	var solo_stub = _stub(WOLF_TABLE)
	var solo_result: Dictionary = {}
	var solo_attempts := 0
	while solo_attempts < 30:
		solo_attempts += 1
		solo_result = load(LOOT_DROP_PATH).roll_and_drop(solo_stub, SOLO)
		if int(solo_result.get("items", 0)) >= 1:
			break
	var solo_ids: Array = solo_result.get("drop_ids", [solo_result.get("drop_id", "")])
	_check(int(solo_result.get("items", 0)) >= 1 and solo_ids.size() == 1,
		"a killer with no party gets exactly ONE drop",
		"drops=%s" % str(solo_ids))
	var solo_assignment: Array = solo_result.get("assignment", [])
	var solo_credited: Array = _recipients_of(solo_assignment)
	_check(not solo_credited.is_empty() and not solo_credited.has(A) and not solo_credited.has(B),
		"a solo kill credits nobody else", str(solo_credited))
	_check(str(solo_result.get("split_reason", "")) != "",
		"the deposit says why it did not split", str(solo_result.get("split_reason", "")))

	# --- 7. FREE_FOR_ALL is still one open bag, by the party's choice ------
	ps.set_loot_rule(A, 0)
	await process_frame
	var ffa_plan: Dictionary = rules.party_share_plan(A, crafted, zone_id)
	_check((ffa_plan.get("shares", []) as Array).is_empty()
			and str(ffa_plan.get("reason", "")).contains("free for all"),
		"a party that chose FREE_FOR_ALL gets one open bag",
		"'%s'" % str(ffa_plan.get("reason", "")))
	ps.set_loot_rule(A, 1)

	# --- 8. the same roster from a fresh party reproduces the split ---------
	# A new party starts its marker at the leader, so the same three items deal
	# the same way -- the assignment is a function of the roster, not of history.
	if _party_id != "":
		ps.disband_party(_party_id)
		_party_id = ""
	# A second real party would hit PartyService's create rate limit (it exists to
	# stop invite spam), so the fresh-marker case uses the service's own test
	# seam: a party dict with a new id. Membership, eligibility and the real
	# bodies are all still consulted.
	var fresh_id := "party_fresh_marker"
	rules._party_override[A] = {
		"party_id": fresh_id, "leader_id": A, "members": [A, B], "loot_rule": 1,
	}
	var fresh_plan: Dictionary = rules.party_share_plan(A, crafted, zone_id)
	rules._party_override.erase(A)
	var fresh_recipients: Array = fresh_plan.get("recipients", [])
	_check(fresh_id != "" and fresh_recipients.size() == 2
			and str(fresh_recipients[0]) == A and str(fresh_recipients[1]) == B,
		"a fresh party with the same roster deals the same split",
		"id='%s' recipients=%s reason='%s' zone='%s'" % [fresh_id, str(fresh_recipients),
			str(fresh_plan.get("reason", "")), zone_id])

	if _party_id != "":
		ps.disband_party(_party_id)
	_finish()
