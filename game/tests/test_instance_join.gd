## test_instance_join.gd - a party that enters a dungeon arrives TOGETHER, and
## the room states its loot rule before anyone lifts a bag.
##
## Two defects, one door.
##
##   * `join_dungeon` took the CALLER'S WORD for who was coming. The room
##     board presses Join with no ids (`ui/components/room_board_ui.gd:321`),
##     so a party of two entered as two separate solo joins -- each press
##     routing on its own, so the pair could land in different rooms, and the
##     party path (membership law, leader of record, whole-party capacity) never
##     ran. The roster is read from PartyService now, inside the one door, so
##     every caller gets the party law without having to know it.
##   * nothing settled the room's LOOT RULE. A group cleared a boss and the
##     first hand to a shared drop took it (`prd-social-instances.md` sec. 5
##     "Open: a dungeon/raid default loot policy"). A party of TWO OR MORE now
##     leaves the join with a stated rule on the PARTY's own surface -- where
##     LootRulesService's split already reads it -- recorded in the room's
##     session and told to every member in one sentence. A party that chose a
##     rule keeps it. A solo run sets nothing and says nothing.
##
## The split itself is not touched: this gate proves the rule the room stated
## is the rule the plan reads (the drop legs live in `test_party_loot`).
##
## Fails-first: delete the roster read (pass `party_ids` straight through) and
## the pair enters apart; delete `_state_dungeon_loot_rule` and the room has no
## rule and no sentence.
##
## Round 103 added the two legs this gate was missing:
##
##   * A JOIN VERDICT ASKED WITH NO BODY IN HAND used to be an ENGINE ERROR --
##     `ZoneData.entry_refusal(null)` ran `"level" in null`, which answered
##     `Invalid operands 'String' and 'Nil'` once per row of a board built
##     before a hero binds. The second half of that leg (a body that fits
##     answers "") is the negative control: the guard must name the absent
##     caller, not refuse every caller. The ENGINE half of the receipt is the
##     runner's own stderr: this file prints no `Invalid operands` line now, and
##     that string appeared on every run before the guard.
##   * THE BOARD DID NOT SHOW THE RULE it settled. The service could answer it
##     since round 102; the panel is what a player reads. The board's self-room
##     section now carries `Loot: <PartyService's own label>.`, and a solo room
##     carries no line at all (a "(none)" would read as a missing rule rather
##     than one that never needed to exist).
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const A: String = "join_party_a"
const B: String = "join_party_b"
const C: String = "join_choice_c"
const D: String = "join_choice_d"
const S: String = "join_solo_s"
const STRANGER: String = "join_stranger"
## PartyService.LootRule's own values, restated here so this file never
## depends on an enum read through an autoload instance (a `--script` boot
## resolves the autoload, not its script's constants) -- the leg below asserts
## the two agree, so a drifted value fails instead of hiding:
const RULE_FREE_FOR_ALL: int = 0
const RULE_ROUND_ROBIN: int = 1

var _pass: int = 0
var _fail: int = 0
var _bodies: Array = []
var _toasts: Array = []
var _rules: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, ("" if detail == "" else "  [%s]" % detail))
	else:
		_fail += 1
		printerr("FAIL  ", label, ("" if detail == "" else "  [%s]" % detail))


## Member methods, never lambdas: these autoloads outlive this SceneTree.
func _on_toast(entity_id: String, notification: Dictionary) -> void:
	_toasts.append({"to": entity_id, "message": str(notification.get("message", ""))})


func _on_rule(zone_id: String, instance_id: String, party_id: String,
		rule: int, source: String) -> void:
	_rules.append({"zone_id": zone_id, "instance_id": instance_id,
		"party_id": party_id, "rule": rule, "source": source})


func _toasts_for(pid: String) -> Array:
	var out: Array = []
	for row in _toasts:
		if str(row.get("to", "")) == pid:
			out.append(str(row.get("message", "")))
	return out


## Only the loot sentences: a zone hello or a kit notice is not this gate's
## subject, and counting every toast would make it flake on an unrelated one.
func _loot_toasts_for(pid: String) -> Array:
	var out: Array = []
	for message in _toasts_for(pid):
		if str(message).contains("Dungeon loot"):
			out.append(message)
	return out


## The body this id registered, from the one list this file keeps.
func _body_by_id(pid: String) -> Node:
	for body in _bodies:
		if body != null and is_instance_valid(body) and "entity_id" in body \
				and str(body.entity_id) == pid:
			return body
	return null


## One hero body, registered and standing in the home zone. The depth's own
## entry law is a real gate, so every body is authored at level 60.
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
	var svc = root.get_node_or_null("InstanceService")
	var ps = root.get_node_or_null("PartyService")
	var notif = root.get_node_or_null("NotificationService")
	var loot = root.get_node_or_null("LootRulesService")
	_check(zm != null and ds != null and svc != null and ps != null,
		"ZoneManager + DataService + InstanceService + PartyService are up")
	if zm == null or ds == null or svc == null or ps == null:
		_finish()
		return
	var zone = ds.get_zone(ZONE) if ds.has_method("get_zone") else null
	_check(zone != null and bool(zone.is_instanced),
		"the depths zone is authored and declares itself instanced")
	if zone == null:
		_finish()
		return
	zm.register_zone(load("res://data/zones/%s.tres" % ZONE))
	if notif != null and notif.has_signal("notification_sent"):
		notif.notification_sent.connect(_on_toast)
	if svc.has_signal("dungeon_loot_rule"):
		svc.dungeon_loot_rule.connect(_on_rule)

	var a = await _hero(A, 60)
	var b = await _hero(B, 60)
	var c = await _hero(C, 60)
	var d = await _hero(D, 60)
	var s = await _hero(S, 60)
	for body in _bodies:
		body.global_position = Vector3(400, 0, 400)
	var home = zm.get_zone("zone_starter_plains")
	if home != null:
		for body in _bodies:
			zm.entity_enter_zone(body, home)
	await process_frame

	# --- B. a verdict asked with NO body in hand ----------------------------
	var no_body: String = svc.join_refusal_for(ZONE, null)
	_check(no_body != "" and no_body.contains("none was offered"),
		"a join verdict asked with no body answers a sentence, not an engine error",
		"refusal='%s'" % no_body)
	var with_body: String = svc.join_refusal_for(ZONE, a)
	_check(with_body == "",
		"and a body that fits still gets an empty verdict (the guard is not a blanket)",
		"refusal='%s'" % with_body)

	# --- 0. a party of two, through the real invite doors --------------------
	var party_ab: String = ps.create_party(A)
	var invited: bool = ps.invite_player(A, B)
	var accepted: bool = ps.accept_invite(B)
	_check(party_ab != "" and invited and accepted and ps.get_party_size(party_ab) == 2,
		"a party of two exists through invite and accept", "party=%s" % party_ab)

	# --- 1. the pair enters through ONE join, with NO ids named --------------
	var joins_before: int = int(svc.dungeon_joins)
	var first: Dictionary = svc.join_dungeon(a, ZONE)
	var room: String = str(first.get("instance_id", ""))
	_check(bool(first.get("capacity_ok")) and room != "",
		"a no-ids dungeon join is admitted", "room=%s reason='%s'" % [
			room, str(first.get("reason", ""))])
	_check(int(svc.dungeon_joins) == joins_before + 1,
		"the front door counted the join (the room board presses THIS door)",
		"%d -> %d" % [joins_before, int(svc.dungeon_joins)])
	var roster: Array = zm.get_instance(room).get("players", []) if room != "" else []
	_check(roster.size() == 2,
		"the caller's PARTY came with it (the roster holds two bodies, not one)",
		"players=%d" % roster.size())
	var session: Dictionary = svc._dungeon_sessions.get(room, {})
	var members: Array = session.get("members", [])
	_check(members.has(A) and members.has(B) and members.size() == 2,
		"the room's session book names both members", str(members))

	# --- 2. the rule is stated, on the party's own surface -------------------
	var rule_ab: int = int(ps.get_loot_rule(A))
	var party_rec: Dictionary = ps.get_player_party(A)
	# Runtime load, not a parse-time preload: the service names autoloads, which
	# a `--script` parse cannot resolve (test_loot_rules carries the same note).
	var party_script = load("res://core/services/party_service.gd")
	var enum_round: int = int(party_script.LootRule.ROUND_ROBIN) if party_script != null else -99
	var enum_ffa: int = int(party_script.LootRule.FREE_FOR_ALL) if party_script != null else -99
	_check(enum_round == RULE_ROUND_ROBIN and enum_ffa == RULE_FREE_FOR_ALL,
		"this gate's restated rule values still agree with PartyService.LootRule",
		"round=%d ffa=%d" % [enum_round, enum_ffa])
	_check(rule_ab == RULE_ROUND_ROBIN,
		"the party leaves the room with a STATED rule (round robin)",
		"rule=%d" % rule_ab)
	_check(str(party_rec.get("loot_rule_source", "")) == "dungeon_join"
			and str(party_rec.get("loot_rule_set_in", "")) == ZONE,
		"the rule says WHERE it came from and the room it came from",
		"source=%s zone=%s" % [str(party_rec.get("loot_rule_source", "")),
			str(party_rec.get("loot_rule_set_in", ""))])
	var settled: Dictionary = svc.dungeon_loot_rule_for(room)
	_check(int(settled.get("rule", -1)) == rule_ab
			and str(settled.get("source", "")) == "dungeon_join"
			and str(settled.get("party_id", "")) == party_ab,
		"the ROOM can answer what a shared drop will do",
		"rule=%d source=%s party=%s" % [int(settled.get("rule", -1)),
			str(settled.get("source", "")), str(settled.get("party_id", ""))])
	_check(_rules.size() == 1 and int(_rules[0].get("rule", -1)) == rule_ab
			and str(_rules[0].get("instance_id", "")) == room,
		"one typed signal carries the rule (a surface needs no polling)",
		"signals=%d" % _rules.size())
	var toasts_a: Array = _loot_toasts_for(A)
	var toasts_b: Array = _loot_toasts_for(B)
	_check(toasts_a.size() == 1 and toasts_b.size() == 1
			and str(toasts_a[0]).contains("round robin")
			and str(toasts_b[0]) == str(toasts_a[0])
			and str(toasts_a[0]).contains("/lootrule"),
		"EVERY member is told the rule, in the same sentence",
		"a='%s' b='%s'" % [str(toasts_a[0]) if toasts_a.size() > 0 else "",
			str(toasts_b[0]) if toasts_b.size() > 0 else ""])

	# --- 3. the split reads the same rule ------------------------------------
	if loot != null and loot.has_method("party_share_plan"):
		# No room context: the plan trusts the roster (the room-scoped leg
		# lives in test_party_loot, which seats real bodies in the zone).
		var plan: Dictionary = loot.party_share_plan(A, ["item_one", "item_two"], "")
		var recipients: Array = plan.get("recipients", [])
		_check(int(plan.get("rule", -1)) == rule_ab and recipients.size() == 2
				and recipients.has(A) and recipients.has(B),
			"the drop plan splits on the rule the room stated",
			"rule=%d recipients=%s" % [int(plan.get("rule", -1)), str(recipients)])
	else:
		_check(false, "the drop plan splits on the rule the room stated",
			"no LootRulesService.party_share_plan")

	# --- 4. a party that CHOSE a rule keeps it -------------------------------
	var party_cd: String = ps.create_party(C)
	var invited_cd: bool = ps.invite_player(C, D)
	var accepted_cd: bool = ps.accept_invite(D)
	var chose: bool = ps.set_loot_rule(C, RULE_FREE_FOR_ALL)
	_check(party_cd != "" and invited_cd and accepted_cd and chose,
		"a second party chose FREE FOR ALL through the real door",
		"party=%s" % party_cd)
	# A fresh room, so the first party's session cannot answer for this one.
	var other_room: String = str(zm.create_instance(ZONE, "join_choice_owner"))
	svc._force_instance(ZONE, other_room)
	var second: Dictionary = svc.join_dungeon(c, ZONE)
	var rule_cd: Dictionary = ps.get_player_party(C)
	_check(bool(second.get("capacity_ok"))
			and int(rule_cd.get("loot_rule", -1)) == RULE_FREE_FOR_ALL
			and str(rule_cd.get("loot_rule_source", "")) == "party",
		"the room does NOT overwrite a rule the party chose",
		"ok=%s rule=%d source=%s" % [str(bool(second.get("capacity_ok"))),
			int(rule_cd.get("loot_rule", -1)), str(rule_cd.get("loot_rule_source", ""))])
	var settled_cd: Dictionary = svc.dungeon_loot_rule_for(str(second.get("instance_id", "")))
	_check(int(settled_cd.get("rule", -1)) == RULE_FREE_FOR_ALL
			and str(settled_cd.get("source", "")) == "party",
		"and the room states the party's own choice", str(settled_cd))

	# --- 4b. the BOARD shows the rule the room settled ----------------------
	# The service could answer it since round 102; a player reads the panel.
	var BoardScript = load("res://ui/components/room_board_ui.gd")
	var board = BoardScript.new() if BoardScript != null else null
	var pm = root.get_node_or_null("PlayerManager")
	_check(board != null, "the room board script loads", "board=%s" % str(board))
	if board != null:
		root.add_child(board)
		await process_frame
		if pm != null and pm.has_method("set_local_player"):
			pm.set_local_player(a)
		board.open_board(A)
		await process_frame
		await process_frame
		var room_name: String = str(svc.view_for_peer(A).get("zone_name", ""))
		_check(board.room_line().contains(room_name),
			"the board opens on the room the party stands in",
			"line='%s' room='%s'" % [board.room_line(), room_name])
		var expected_rule: String = "Loot: %s." % str(ps.loot_rule_label(rule_ab))
		_check(board.loot_line() == expected_rule,
			"the board states the room's rule in PartyService's own words",
			"line='%s' expected='%s'" % [board.loot_line(), expected_rule])

	# --- 5. a solo run sets nothing and says nothing -------------------------
	var solo_room: String = str(zm.create_instance(ZONE, "join_solo_owner"))
	svc._force_instance(ZONE, solo_room)
	var solo_join: Dictionary = svc.join_dungeon(s, ZONE)
	var solo_settled: Dictionary = svc.dungeon_loot_rule_for(solo_room)
	_check(bool(solo_join.get("capacity_ok"))
			and int(solo_settled.get("rule", -1)) == -1
			and str(solo_settled.get("source", "")) == "solo",
		"a solo join settles no rule (one hand has nothing to split)",
		str(solo_settled))
	_check(_loot_toasts_for(S).is_empty(),
		"and a solo player is told nothing about loot",
		"toasts=%d" % _loot_toasts_for(S).size())
	_check(int(ps.get_loot_rule(S)) == -1,
		"a solo body gains no party rule")
	if board != null and pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(s)
		board.open_board(S)
		await process_frame
		await process_frame
		_check(board.loot_line() == "",
			"and a solo room's board carries no loot line at all",
			"line='%s'" % board.loot_line())

	# --- 6. the front door's party law still holds ---------------------------
	var stranger_room_before: int = zm._instances.size()
	var smuggled: Array[String] = [STRANGER]
	var refused: Dictionary = svc.join_dungeon(a, ZONE, smuggled)
	_check(not bool(refused.get("capacity_ok"))
			and str(refused.get("reason", "")).contains("is not in"),
		"a body named by id who is not on the roster is still refused by name",
		"reason='%s'" % str(refused.get("reason", "")))
	_check(zm._instances.size() == stranger_room_before,
		"and the refused attempt minted no room")

	_finish()


func _finish() -> void:
	var pm = root.get_node_or_null("PlayerManager")
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(null)
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	print("INSTANCE JOIN: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
