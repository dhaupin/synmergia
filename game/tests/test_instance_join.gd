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
## The bout half of this gate: the arena a board Join can press.
const ARENA: String = "zone_arena_coliseum"
const ARENA_HERO: String = "arena_join_hero"
## The world zone the hero stands in before it enters the bout.
const HOME_ZONE: String = "zone_starter_plains"
## The live world radius the shipped globe boots at.
const OPEN_WORLD_M: float = 20000.0
## A body's up matches world +Y within this on a room floor. A body on the
## globe's radial measures ~90 deg away.
const ROOM_TOL_DEG: float = 3.0
## Two and a half seconds of the room's own gravity.
const SETTLE_FRAMES: int = 150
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


## The up of a body's own frame against world +Y, in degrees. -1 = unreadable.
func _up_deg(node: Node3D) -> float:
	if node == null or not is_instance_valid(node):
		return -1.0
	var up: Vector3 = node.global_transform.basis.y
	if up.length_squared() < 0.000001:
		return -1.0
	return rad_to_deg(up.normalized().angle_to(Vector3.UP))


## The row's own press button, found the way a hand finds it (the room board's
## node path, same as test_room_board reads).
func _row_button(panel, zone_id: String) -> Button:
	if panel == null:
		return null
	var box: Node = panel.get_node_or_null("Panel/Main/RoomScroll/RoomList/RoomRow_%s" % zone_id)
	if box == null:
		return null
	for child in box.get_children():
		if child is HBoxContainer:
			for sub in child.get_children():
				if sub is Button:
					return sub
	return null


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

	# --- 7. the ARENA join moves the fighter -----------------------------
	await _leg_bout_join(zm, svc, ds, board, pm)

	# --- 8. the entry shield belongs to a DUNGEON ------------------------
	await _leg_entry_shield(zm, svc, ds)

	_finish()


## Label-first spelling for the legs below (this file's `_check` takes the
## verdict first; a label-first gate reads better in a long leg).
func _gate(label: String, ok: bool, detail: String = "") -> void:
	_check(ok, label, detail)


## A BOUT IS A SCENE, and a booking never put a body inside one: pressing the
## board's Join on the Coliseum booked a roster row, the row read "in this
## room", and the hero still stood on the globe. These legs press the board's
## own button and measure the body: it moves to the arena's authored seat, it
## stands on the room floor (0 deg off +Y, not the globe's radial), it lands,
## and leaving drops the frame and puts it back in its own zone.
##
## The control is the SAME body before the join (a real globe_player under the
## globe scene): it stands ~90 deg off the room floor, so the after-leg cannot
## pass by measuring nothing.
func _leg_bout_join(zm, svc, ds, board, pm) -> void:
	var es = root.get_node_or_null("EntityService")
	var boot = load("res://tests/support/globe_boot.gd")
	var GP: GDScript = load("res://entities/globe_player.gd")
	var zone = ds.get_zone(ARENA) if ds != null else null
	var ready_ok: bool = boot != null and GP != null and es != null and zone != null \
		and board != null and pm != null
	_gate("A0 the globe boot, a player body, the arena record and the board are up", ready_ok,
		"boot=%s player=%s entities=%s arena=%s board=%s" % [str(boot != null),
			str(GP != null), str(es != null), str(zone != null), str(board != null)])
	if not ready_ok:
		return
	zm.register_zone(load("res://data/zones/%s.tres" % ARENA))
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	if globe == null:
		_gate("A0b the globe boots (the bout body was NOT measured)", false,
			"res://scenes/worlds/globe_world.tscn at %.0f m" % OPEN_WORLD_M)
		return
	var hero: Node3D = GP.new()
	hero.name = "ArenaJoinHero"
	hero.entity_id = ARENA_HERO
	hero.display_name = "ArenaJoinHero"
	hero.level = 60
	globe.add_child(hero)
	await process_frame
	es.register_entity(hero, null, ARENA_HERO)
	var home_zone = zm.get_zone(HOME_ZONE)
	if home_zone != null:
		zm.entity_enter_zone(hero, home_zone)
	var spawns: Array = zone.spawn_points
	var seat: Vector3 = spawns[0] if not spawns.is_empty() else zone.bind_point
	hero.global_position = seat + Vector3(18.0, 0.0, 18.0)
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var before_deg: float = _up_deg(hero)
	var before_pos: Vector3 = hero.global_position
	var before_zone: String = str(zm.get_entity_zone_id(hero))
	_gate("A1 fails-first: under the globe the hero stands on the globe's radial, not the room floor",
		before_deg > 60.0, "%.1f deg off world +Y at %s" % [before_deg, str(before_pos)])

	pm.set_local_player(hero)
	board.open_board(ARENA_HERO)
	await process_frame
	var btn: Button = _row_button(board, ARENA)
	_gate("A2 the board lists the arena with a button to press",
		btn != null and not btn.disabled, "status='%s'" % board.status_line())
	if btn == null:
		es.unregister_entity(hero)
		hero.queue_free()
		await boot.teardown(globe, self)
		return
	btn.pressed.emit()
	await process_frame
	await process_frame
	var room_id: String = str(zm.get_entity_zone_id(hero))
	_gate("A3 pressing Join puts the body in a real room of the arena",
		room_id != "" and zm.is_room_id(room_id)
			and str(zm.get_instance(room_id).get("base_zone_id", "")) == ARENA,
		"zone=%s status='%s'" % [room_id, board.status_line()])
	var ars = root.get_node_or_null("ArenaRoomService")
	var room = ars.room_by_id(room_id) if ars != null and room_id != "" else null
	_gate("A4 the room is a HOSTED scene (a floor to stand on, not only a book)",
		room != null and is_instance_valid(room), "room node=%s" % str(room))
	var moved: float = hero.global_position.distance_to(seat)
	_gate("A5 the body MOVED to the arena's own seat, not the spot it stood on",
		moved > 0.5 and moved < 5.0 and before_pos.distance_to(seat) > 5.0,
		"at %s, seat %s, gap %.2f m (was %s), parent '%s'" % [str(hero.global_position),
			str(seat), moved, str(before_pos), str(hero.get_parent().name)])
	_gate("A6 the body carries the room frame", bool(hero.get("planar_seat")),
		"planar_seat=%s" % str(hero.get("planar_seat")))
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var after_deg: float = _up_deg(hero)
	_gate("A7 after the join the hero stands on the room floor",
		after_deg >= 0.0 and after_deg < ROOM_TOL_DEG,
		"%.2f deg off world +Y (was %.1f deg before the join)" % [after_deg, before_deg])
	_gate("A8 the hero LANDED on the room's floor slab",
		hero.is_on_floor() and absf(hero.global_position.y) < 2.0,
		"is_on_floor=%s at y %.2f" % [str(hero.is_on_floor()), hero.global_position.y])

	# -- the exit door ----------------------------------------------------
	svc.leave_room(ARENA_HERO)
	for _i in range(maxi(SETTLE_FRAMES / 4, 1)):
		await physics_frame
	var left_deg: float = _up_deg(hero)
	_gate("A9 leaving drops the room frame (the globe's radial returns)",
		not bool(hero.get("planar_seat")) and left_deg > 60.0,
		"planar_seat=%s, %.1f deg off world +Y" % [str(hero.get("planar_seat")), left_deg])
	# The zone NAME may be re-derived by the world's own zone scan for the
	# restored seat (the boot village re-claims a body standing in it); what the
	# door owes is that the body is out of the room and in a real world zone.
	var left_zone: String = str(zm.get_entity_zone_id(hero))
	_gate("A10 and puts the body back in a world zone (the room no longer owns it)",
		left_zone != "" and not zm.is_room_id(left_zone),
		"zone=%s (the zone it stood in before the join: %s)" % [left_zone, before_zone])
	_gate("A11 the empty bout room is closed (no orphan scene left behind)",
		not zm.is_room_id(room_id) and (room == null or not is_instance_valid(room)),
		"room %s alive=%s" % [room_id, str(room != null and is_instance_valid(room))])
	es.unregister_entity(hero)
	hero.queue_free()
	await boot.teardown(globe, self)


## THE ENTRY SHIELD IS A DUNGEON'S, AND THE REVIEW THE USER ASKED FOR.
##
## The shield exists because a dungeon's boss stands on the landing point and
## hit a hero about a second after a live join. Two things a grant can get
## wrong, and both are measured here on real bodies through the real doors:
##
##   E1 a dungeon join leaves the shield UP (it blocks a PvE hit)
##   E2 the body lands CLEAR of the room seat, so it is not inside the boss
##   E3 leaving the room drops the room's own shield
##   E4 the exit does NOT touch a shield it does not own: a respawn shield
##      survives the exit, and it still blocks only what a respawn blocks
##      (PvP yes, PvE no -- the room's shield blocks both, which is the point)
##   E5 a BOUT gets no entry shield at all: an arena is PvP and has its own
##      countdown, so a ten-second shield there would swallow the first blows
##
## E5 is the fails-first leg for the scope: pass no id to the grant and the
## arena body comes up invincible.
func _leg_entry_shield(zm, svc, ds) -> void:
	var df = root.get_node_or_null("DeathFeatures")
	_gate("E0 DeathFeatures is up (the entry shield was NOT measured)", df != null,
		"DeathFeatures=%s" % str(df != null))
	if df == null or zm == null or svc == null or ds == null:
		return
	var e = await _hero("join_shield_e", 60)
	var f = await _hero("join_shield_f", 60)
	var g = await _hero("join_shield_g", 60)
	var home = zm.get_zone("zone_starter_plains")
	for body in [e, f, g]:
		body.global_position = Vector3(400, 0, 400)
		if home != null:
			zm.entity_enter_zone(body, home)
	await process_frame

	var room: String = str(zm.create_instance(ZONE, "join_shield_owner"))
	_gate("E1a a third dungeon room opens for the shield legs", room != "",
		"create_instance(%s) -> '%s'" % [ZONE, room])
	if room == "":
		return
	svc._force_instance(ZONE, room)
	var joined: Dictionary = svc.join_dungeon(e, ZONE)
	var eid: String = str(e.entity_id)
	var room_frame: Dictionary = zm.resolve_zone_or_room(room)
	var seat: Vector3 = room_frame.get("seat", Vector3.ZERO)
	_gate("E1 a dungeon join leaves the body with the entry shield up",
		bool(joined.get("capacity_ok")) and df.is_invincible(eid)
			and df.get_invincibility_remaining(eid) > 5.0
			and df.should_block_damage(eid, null, false),
		"joined=%s invincible=%s remaining=%.2fs blocks a PvE hit=%s" % [
			str(bool(joined.get("capacity_ok"))), str(df.is_invincible(eid)),
			df.get_invincibility_remaining(eid), str(df.should_block_damage(eid, null, false))])
	# THE LANDING IS CLEAR OF THE BOSS'S REACH, measured against the slot the
	# room's boss stands on. A flat 3.0 m step was exactly the Clockwork Saint's
	# `attack_range`, so a join stood inside the boss's blow (2.97 m live). The
	# step is the door's own answer now, so this leg asks the door.
	var boss_seat: Vector3 = room_frame.get("boss_seat", seat)
	var ins = root.get_node_or_null("InstanceService")
	var clear: float = float(ins.room_landing_clear(room)) \
		if ins != null and ins.has_method("room_landing_clear") else 0.0
	var reach: float = 0.0
	var spec: Dictionary = svc.world_boss_spec_for_zone(ZONE)
	var template: String = str(spec.get("boss_template_id", ""))
	var data = ds.get_enemy(template) if template != "" else null
	if data != null and "attack_range" in data:
		reach = float(data.attack_range)
	var gap: float = Vector2(e.global_position.x - boss_seat.x,
		e.global_position.z - boss_seat.z).length()
	_gate("E2 a solo dungeon body lands OUTSIDE the boss's reach, on the room floor",
		clear > 0.0 and reach > 0.0 and gap > reach and gap >= clear - 0.1
			and absf(e.global_position.y - boss_seat.y) <= 0.10,
		"landed %s, boss slot %s, gap %.2f m (door clear %.2f m, boss reach %.2f m), height over the floor %.2f m" % [
			str(e.global_position), str(boss_seat), gap, clear, reach,
			e.global_position.y - boss_seat.y])

	var remaining_before: float = df.get_invincibility_remaining(eid)
	svc.leave_room(eid)
	_gate("E3 leaving the dungeon drops the room's own shield",
		not df.is_invincible(eid),
		"remaining before %.2fs, after %.2fs, still tracked in the room: %s" % [
			remaining_before, df.get_invincibility_remaining(eid),
			str(str(zm.get_entity_zone_id(e)) == room)])

	# The control the user asked for: a shield the room does NOT own.
	var fid: String = str(f.entity_id)
	var booked: bool = zm.add_to_instance(f, room)
	df.grant_invincibility(fid, 5.0, "respawn")
	var respawn_before: float = df.get_invincibility_remaining(fid)
	svc.leave_room(fid)
	_gate("E4 the room exit does not touch a shield it does not own (respawn survives)",
		booked and df.is_invincible(fid)
			and not df.should_block_damage(fid, null, false)
			and df.should_block_damage(fid, null, true)
			and df.get_invincibility_remaining(fid) > 0.0,
		"respawn %.2fs -> %.2fs; blocks PvE=%s, blocks PvP=%s" % [respawn_before,
			df.get_invincibility_remaining(fid), str(df.should_block_damage(fid, null, false)),
			str(df.should_block_damage(fid, null, true))])

	# A bout is PvP: the seat door must grant nothing there.
	var bout_room: String = str(zm.create_instance(ARENA, "join_shield_bout_owner"))
	var arena_zone = ds.get_zone(ARENA)
	var bout_seat := Vector3.ZERO
	if arena_zone != null and "spawn_points" in arena_zone and arena_zone.spawn_points.size() > 0:
		bout_seat = arena_zone.spawn_points[0]
	var bout_ok: bool = bout_room != "" and zm.seat_in_instance(g, bout_room, bout_seat)
	var gid: String = str(g.entity_id)
	_gate("E5 a bout join grants NO entry shield (the arena keeps its own grace rule)",
		bout_ok and not df.is_invincible(gid),
		"seated=%s invincible=%s blocks a PvE hit=%s at %s" % [str(bout_ok),
			str(df.is_invincible(gid)), str(df.should_block_damage(gid, null, false)),
			str(g.global_position)])
	if bout_room != "":
		zm.destroy_instance(bout_room)
	zm.destroy_instance(room)


func _finish() -> void:
	var pm = root.get_node_or_null("PlayerManager")
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(null)
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	print("INSTANCE JOIN: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
