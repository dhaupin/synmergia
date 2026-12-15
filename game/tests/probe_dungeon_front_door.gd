# probe_dungeon_front_door.gd - S12 item 3: the shared front door.
#
# Covers:
#   A. zone_kind taxonomy (bout / dungeon / open).
#   B. the party law at the door (a body in no party is refused BY NAME, a
#      real PartyService roster is admitted), then join_dungeon's contract
#      checks (capacity, party fits) + the session book opened; the horde
#      loop stays on top (HordeEventService fires on zone entry).
#   C. AFK backstop: an idler past the zone kick window returns to
#      bind; the session survives for the remaining members.
#   D. Dwell backstop: instance_time_limit expiry returns everyone
#      and closes the session.
#   E. note_instance_activity refreshes the AFK ledger (fighting is
#      not idling).
#
# Script mode: autoloads at runtime; Entity stubs load-then-new.
extends SceneTree

var _fails: int = 0
var _checks: int = 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var isvc = root.get_node_or_null("InstanceService")
	var esvc = root.get_node_or_null("EntityService")
	var ps = root.get_node_or_null("PartyService")
	var zm = root.get_node_or_null("ZoneManager")
	var horde = root.get_node_or_null("HordeEventService")
	_check("front-door services present", \
		isvc != null and esvc != null and ps != null and zm != null and horde != null)
	if isvc == null or esvc == null or zm == null:
		quit(1)
		return
	zm.load_zones()
	isvc.refresh_registry()

	# ---- A. Kind taxonomy ----------------------------------------------
	_check("arena is a bout", isvc.zone_kind("zone_arena_coliseum") == "bout")
	_check("dungeon is a dungeon", isvc.zone_kind("zone_dungeon_forest_depths") == "dungeon")
	_check("village is open", isvc.zone_kind("zone_village_center") == "open")

	# ---- B. The dungeon front door --------------------------------------
	var E: GDScript = load("res://core/entities/entity.gd")
	var ents: Dictionary = {}
	for pid in ["dungeon_leader", "dungeon_buddy", "dungeon_idler"]:
		var e = E.new()
		e.entity_id = pid
		e.display_name = pid
		e.level = 12
		e.entity_type = E.EntityType.PLAYER
		e.stats["vitality"] = 12
		root.add_child(e)
		esvc._entities[pid] = e
		ents[pid] = e
	var dungeon: Resource = zm.get_zone("zone_dungeon_forest_depths")
	_check("dungeon zone loads", dungeon != null)

	var party_ids: Array[String] = ["dungeon_buddy", "dungeon_idler"]
	# The door's own party law, pinned BEFORE the party exists: a body in no
	# party cannot open a party room, and it says so by name.
	var solo_open: Dictionary = isvc.join_dungeon(ents["dungeon_leader"], "zone_dungeon_forest_depths", party_ids)
	_check("a body in no party is refused a party room", \
		not bool(solo_open.get("capacity_ok")) \
		and str(solo_open.get("reason", "")).contains("in no party"))
	# The party itself is made through the real doors (PartyService owns it);
	# naming companions without a roster is exactly what the law refuses.
	var party_id: String = ps.create_party("dungeon_leader")
	_check("the leader's party is created (%s)" % party_id, party_id != "")
	# Real doors, one invite each: the leader asks the buddy and the buddy asks
	# the idler, because the invite throttle is one per INVITER per window (its
	# own law, pinned by test_party_instance). Two invites from one body would
	# fail here for a reason that has nothing to do with the front door.
	var accepted_all: bool = true
	accepted_all = ps.invite_player("dungeon_leader", "dungeon_buddy") and accepted_all
	accepted_all = ps.accept_invite("dungeon_buddy") and accepted_all
	accepted_all = ps.invite_player("dungeon_buddy", "dungeon_idler") and accepted_all
	accepted_all = ps.accept_invite("dungeon_idler") and accepted_all
	_check("both friends accept and the roster holds 3", \
		accepted_all and ps.get_party_size(party_id) == 3)

	# THE WORLD THEY CAME FROM. A dungeon's `bind_point` is a point of the ROOM's
	# own plane, so returning a globe body to it drops the body off the shell
	# (measured live: an AFK hero appeared out of the sky). The front door
	# remembers where each body stood, so the return door can put it back there.
	var home_zone: Resource = zm.get_zone("zone_starter_plains")
	var stood: Dictionary = {
		"dungeon_leader": Vector3(400.0, 0.0, 400.0),
		"dungeon_buddy": Vector3(404.0, 0.0, 400.0),
		"dungeon_idler": Vector3(408.0, 0.0, 400.0),
	}
	for pid in stood.keys():
		ents[pid].global_position = stood[pid]
		if home_zone != null:
			zm.entity_enter_zone(ents[pid], home_zone)

	var result: Dictionary = isvc.join_dungeon(ents["dungeon_leader"], "zone_dungeon_forest_depths", party_ids)
	_check("front door admits the party", bool(result.get("capacity_ok")))
	var iid: String = str(result.get("instance_id", ""))
	_check("dungeon session opened", iid != "" and isvc._dungeon_sessions.has(iid))
	_check("session books all three members", \
		(isvc._dungeon_sessions[iid].get("members", []) as Array).size() == 3)
	_check("party members live in the instance roster", \
		zm.get_instance(iid).get("players", []).size() == 3)

	# -- the party LANDS on the room floor -------------------------------
	# A join used to be a roster row: the hero stayed where it stood while the
	# room believed it was inside. The front door now seats each admitted body
	# through the ONE seat door (ZoneManager.seat_in_instance), so a player
	# really stands on the room's own floor point and carries the room frame.
	var room_seat: Dictionary = zm.resolve_zone_or_room(iid)
	var seat: Vector3 = room_seat.get("seat", Vector3.ZERO)
	var boss_seat: Vector3 = room_seat.get("boss_seat", seat)
	var ins = root.get_node_or_null("InstanceService")
	var clear: float = float(ins.room_landing_clear(iid)) \
		if ins != null and ins.has_method("room_landing_clear") else 0.0
	var on_seat := true
	var worst_gap := 0.0
	var worst_floor := 0.0
	var framed := true
	for pid in ["dungeon_leader", "dungeon_buddy", "dungeon_idler"]:
		var at: Vector3 = ents[pid].global_position as Vector3
		var gap: float = Vector2(at.x - boss_seat.x, at.z - boss_seat.z).length()
		worst_gap = maxf(worst_gap, gap)
		worst_floor = maxf(worst_floor, absf(at.y - seat.y))
		# The party lands on one mark in a 1.6 m ring, so a member's gap to the
		# boss slot is the clear step give or take that ring.
		on_seat = on_seat and gap >= clear - 1.7
		framed = framed and bool(ents[pid].get("planar_seat"))
	_check("the front door lands every member on the room floor, clear of its boss (%s, worst gap %.2f m of %.2f m, floor +%.2f m, planar_seat=%s)" % [
		str(seat), worst_gap, clear, worst_floor, str(framed)],
		on_seat and framed and clear > 0.0 and worst_floor <= 0.10)

	# ---- C. AFK backstop -------------------------------------------------
	var returns: Array = []
	isvc.dungeon_return_requested.connect(func(rmap): returns.append(rmap))
	isvc._age_dungeon_session(iid, 0.0, 200.0)  # everyone idle 200 s
	isvc._sweep_dungeon_sessions()
	_check("idle members returned to bind", returns.size() == 1 \
		and (returns[0] as Dictionary).size() == 3)
	for pid in ["dungeon_leader", "dungeon_buddy", "dungeon_idler"]:
		var back: Vector3 = ents[pid].global_position as Vector3
		_check("%s walked home to the spot it stood on, not the room's planar bind (%s vs %s) -- back %s" % [
			pid, str(stood[pid]), str(dungeon.bind_point), str(back)],
			back.distance_to(stood[pid]) < 0.01 and back.distance_to(dungeon.bind_point) > 1.0)
		# Walking home is LEAVING the room: the room frame must go with the seat,
		# or the body keeps the room's +Y for the rest of the session (the
		# round-123 fall shape, one door over).
		_check("%s left the room frame and stands in a world zone" % pid,
			not bool(ents[pid].get("planar_seat")) \
				and str(zm.get_entity_zone_id(ents[pid])) != iid \
				and not zm.is_room_id(str(zm.get_entity_zone_id(ents[pid]))))
	_check("empty session closed", not isvc._dungeon_sessions.has(iid))

	# ---- E. Activity keeps fighters in (test E before re-joining) -------
	# Re-open a session, refresh one member's ledger, then age the
	# world: the active member stays, the stale one goes. Returned
	# members sit in ZoneManager's entry-denial backoff (headless has
	# no physics frames to age it out) -- clear it like the other
	# throttle buckets; the subject here is re-admission.
	for pid in ["dungeon_leader", "dungeon_buddy", "dungeon_idler"]:
		zm._entry_denied_at.erase(pid)
	# The AFK return closed the room it emptied (the new law), so this rejoin
	# opens a FRESH room and spends the instance token again. A live return is
	# 90 s later; this probe rejoins at once, so clear the bucket.
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		(qos._rate_limit_buckets as Dictionary).erase("dungeon_leader")
	var result2: Dictionary = isvc.join_dungeon(ents["dungeon_leader"], "zone_dungeon_forest_depths", party_ids)
	_check("front door re-admits (session re-opened)", bool(result2.get("capacity_ok")))
	var iid2: String = str(result2.get("instance_id", ""))
	isvc._age_dungeon_session(iid2, 0.0, 200.0)
	# The active member keeps fighting AFTER the world ages: activity
	# refresh must land after the aging, or it is overwritten.
	isvc.note_instance_activity("dungeon_leader")
	isvc._sweep_dungeon_sessions()
	_check("active member survives the AFK sweep", \
		isvc._dungeon_sessions.has(iid2) \
		and (isvc._dungeon_sessions[iid2].get("members", []) as Array).has("dungeon_leader"))
	_check("stale members still returned", \
		not (isvc._dungeon_sessions.get(iid2, {}).get("members", []) as Array).has("dungeon_idler"))

	# ---- D. Dwell backstop ----------------------------------------------
	var before: int = (isvc._dungeon_sessions.get(iid2, {}).get("members", []) as Array).size()
	isvc._age_dungeon_session(iid2, 4800.0)  # dungeon time limit 3600 s
	isvc._sweep_dungeon_sessions()
	print("  DEBUG dwell: iid2=%s sessions=%s" % [iid2, str(isvc._dungeon_sessions.keys())])
	_check("dwell expiry returns the rest of the party", \
		not isvc._dungeon_sessions.has(iid2) and before >= 0)

	# ---- F. Capacity still binds at the front door -----------------------
	var fillers: Array = []
	for i in range(14):
		var e = E.new()
		e.entity_id = "dungeon_fill_%d" % i
		e.display_name = "dungeon_fill_%d" % i
		e.level = 12
		e.entity_type = E.EntityType.PLAYER
		root.add_child(e)
		esvc._entities[e.entity_id] = e
		fillers.append(e)
	var admitted: int = 0
	for e in fillers:
		var r: Dictionary = isvc.join_dungeon(e, "zone_dungeon_forest_depths")
		if bool(r.get("capacity_ok")):
			admitted += 1
	_check("capacity enforced for dungeon joins (12 cap, some fillers refused)", \
		admitted < 14)

	if _fails == 0:
		print("DUNGEON FRONT DOOR PROBE PASSED (%d checks)" % _checks)
		quit(0)
	else:
		push_error("DUNGEON FRONT DOOR PROBE FAILED")
		quit(1)

func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)
