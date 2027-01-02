## test_shard_handoff.gd - THE CROSS-SHARD HANDOFF RECEIPT (T0G08A-SYN-P142B).
##
## A handoff is the one law that moves a player's ownership between shards.
## Before this receipt the only door was assign_player_to_shard, which moved
## the roster counts for ANY caller, never asked whether the target shard was
## online, and had no record of the move -- so a stale caller could move a
## player another shard owned, and a move into a dead shard stranded them.
##
## The legs pin the law and its negative controls on the REAL coordinator:
##   H1 a handoff lands: owner, presence, both counts, both signals, the
##      HLC-stamped player_migration event, and one ledger row;
##   H2 a route for that player resolves to the NEW owner after the handoff
##      (and to the old one before it -- the control that makes H2 mean
##      something);
##   H3 every refusal is by name and changes NOTHING: empty_ids, no_player,
##      source_mismatch, same_shard, target_offline;
##   H4 a stale handoff replayed with the old source is refused, so the move
##      can never be applied twice;
##   H5 the ledger counts what it says: landed, refused, and a monotonic id.
##
## Run: cd game && godot --headless --path . --script res://tests/test_shard_handoff.gd
extends SceneTree

const MSG_SHARD_ROUTE: String = "shard_route"
const MemoryShardBusScript := preload("res://core/mesh/memory_shard_bus.gd")

var _coord: Node
var _bus
var _peers: Dictionary = {}
var _passes: int = 0
var _fails: int = 0


func _initialize() -> void:
	await process_frame
	_coord = root.get_node_or_null("CoordinatorService")
	if _coord == null:
		push_error("FAIL: CoordinatorService autoload missing")
		quit(1)
		return
	if not _coord.has_method("handoff_player"):
		push_error("FAIL: CoordinatorService has no handoff_player")
		quit(1)
		return
	_bus = _coord.bus()
	if _bus == null:
		push_error("FAIL: CoordinatorService has no bus")
		quit(1)
		return
	print("--- CROSS-SHARD HANDOFF ---")
	await _run()
	print("--- RESULT: %d passed, %d failed ---" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)


func _ok(cond: bool, label: String) -> void:
	if cond:
		_passes += 1
		print("PASS: ", label)
	else:
		_fails += 1
		push_error("FAIL: %s" % label)


func _count(shard_id: String) -> int:
	return int(_coord.get_shard_info(shard_id).get("player_count", -1))


func _stats() -> Dictionary:
	return _coord.get_handoff_stats()


## One in-process stand-in for a shard process: the SAME memory store the
## coordinator uses, under its own bus identity, subscribed to its own routed
## topic. This is the memory bus's documented shape ("two ShardBus instances
## inside ONE process exchange events through a shared store"), and it is what
## makes "the route landed on shard_b" a real delivery rather than a counter.
func _peer(shard_id: String):
	if not _peers.has(shard_id):
		var b = MemoryShardBusScript.new()
		b.open({})
		b.set_self_id(shard_id)
		b.subscribe(_coord.shard_topic(shard_id))
		_peers[shard_id] = b
	return _peers[shard_id]


func _drain(shard_id: String) -> Array:
	return _peer(shard_id).poll(_coord.shard_topic(shard_id))


## Feed one route request to the coordinator's own ingest seam, tick it once,
## and return the envelopes that reached each shard's routed topic.
func _route_once(target_player: String, source_shard: String) -> Dictionary:
	# Drain anything already queued so the leg reads its own tick only.
	_drain("shard_a")
	_drain("shard_b")
	# Feed the coordinator's own route-ingest seam (the array its mailbox
	# poll hands to _route_pending_under), then run a real tick.
	_coord._append_route_batch([{
		"event_type": MSG_SHARD_ROUTE,
		"source_shard": source_shard,
		"source_entity_id": "probe",
		"hlc_timestamp": Time.get_ticks_usec(),
		"payload": {"kind": "event", "target_player": target_player},
	}])
	_coord.coordinator_tick()
	return {
		"shard_a": _drain("shard_a"),
		"shard_b": _drain("shard_b"),
	}


func _run() -> void:
	# Two online shards, one player on shard_a.
	_coord.register_shard("shard_a", {"name": "shard_a", "is_primary": true})
	_coord.register_shard("shard_b", {"name": "shard_b"})
	_coord.update_shard_info("shard_a", 0, "online")
	_coord.update_shard_info("shard_b", 0, "online")
	_ok(_coord.is_shard_online("shard_a") and _coord.is_shard_online("shard_b"),
		"both shards are registered online")

	var pid := "char_handoff"
	_coord.assign_player_to_shard(pid, "shard_a")
	_ok(_coord.get_shard_for_player(pid) == "shard_a",
		"the player starts owned by shard_a")
	var base1: int = _count("shard_a")
	var base2: int = _count("shard_b")

	# H2 control: BEFORE the handoff the route lands on shard_a.
	var before: Dictionary = _route_once(pid, "shard_a")
	_ok(before["shard_a"].size() == 1 and before["shard_b"].is_empty(),
		"control: a route for the player lands on shard_a before any handoff")

	# --- H1: the handoff lands, exactly once ---------------------------
	var changed: Array = []
	var handed: Array = []
	_coord.player_shard_changed.connect(func(p, f, t): changed.append([p, f, t]))
	_coord.player_handoff.connect(func(p, f, t, r): handed.append([p, f, t, r]))
	var count_before: int = int(_stats().get("count", 0))
	var res: Dictionary = _coord.handoff_player(pid, "shard_a", "shard_b", "rebalance")
	_ok(bool(res.get("ok", false)) and str(res.get("refused", "")) == "",
		"handoff_player accepts an online target and reports ok")
	_ok(_coord.get_shard_for_player(pid) == "shard_b",
		"the handoff moves the player->shard owner to shard_b")
	var pres: Dictionary = _coord.get_player_presence(pid)
	_ok(str(pres.get("shard_id", "")) == "shard_b" and str(pres.get("handed_off_from", "")) == "shard_a",
		"presence records the new shard and the shard it was handed from")
	_ok(_count("shard_a") == base1 - 1 and _count("shard_b") == base2 + 1,
		"the handoff decrements the source and increments the target (one each)")
	_ok(changed.size() == 1 and changed[0][2] == "shard_b",
		"player_shard_changed fired once with the new shard")
	_ok(handed.size() == 1 and handed[0][3] == "rebalance",
		"player_handoff fired once carrying the reason")
	var migration_seen := false
	for ev in _coord.get_pending_events():
		if ev is Dictionary and str(ev.get("event_type", "")) == "player_migration":
			if str(ev.get("payload", {}).get("target_shard", "")) == "shard_b":
				migration_seen = true
	_ok(migration_seen, "the handoff emitted an HLC-stamped player_migration event")
	_ok(int(_stats().get("count", 0)) == count_before + 1,
		"the ledger counts the handoff that landed")

	# --- H2: the route follows the NEW owner ---------------------------
	var after: Dictionary = _route_once(pid, "shard_a")
	_ok(after["shard_b"].size() == 1 and after["shard_a"].is_empty(),
		"after the handoff the same route lands on shard_b and NOT on shard_a")
	var routed_by := ""
	if after["shard_b"].size() == 1:
		# The publish groups the tick's events into one batch per shard, so the
		# envelope is the batch's first element.
		var batch: Variant = after["shard_b"][0]
		if batch is Array and not (batch as Array).is_empty():
			var first: Variant = (batch as Array)[0]
			if first is Dictionary:
				routed_by = str((first as Dictionary).get("routed_by", ""))
		elif batch is Dictionary:
			routed_by = str((batch as Dictionary).get("routed_by", ""))
	_ok(routed_by == "player",
		"the route was resolved by the PLAYER roster, not an explicit shard")

	# --- H3: every refusal is by name and changes nothing --------------
	var owner_before: String = _coord.get_shard_for_player(pid)
	var c1: int = _count("shard_a")
	var c2: int = _count("shard_b")
	var n_before: int = int(_stats().get("count", 0))
	var refusals: Dictionary = _stats().get("refusals", {})
	var r_empty: Dictionary = _coord.handoff_player("", "shard_a", "shard_b", "probe")
	var r_unknown: Dictionary = _coord.handoff_player("char_absent", "shard_a", "shard_b", "probe")
	var r_wrong_src: Dictionary = _coord.handoff_player(pid, "shard_a", "shard_a", "probe")
	var r_same: Dictionary = _coord.handoff_player(pid, "shard_b", "shard_b", "probe")
	var r_offline: Dictionary = _coord.handoff_player(pid, "shard_b", "shard_9", "probe")
	_ok(str(r_empty.get("refused", "")) == "empty_ids", "a blank player id is refused as empty_ids")
	_ok(str(r_unknown.get("refused", "")) == "no_player", "an unassigned player is refused as no_player")
	_ok(str(r_wrong_src.get("refused", "")) == "source_mismatch",
		"a handoff naming the wrong source shard is refused as source_mismatch")
	_ok(str(r_same.get("refused", "")) == "same_shard",
		"a handoff to the shard that already holds the player is refused as same_shard")
	_ok(str(r_offline.get("refused", "")) == "target_offline",
		"a handoff to an unregistered shard is refused as target_offline")
	_ok(_coord.get_shard_for_player(pid) == owner_before
			and _count("shard_a") == c1 and _count("shard_b") == c2
			and int(_stats().get("count", 0)) == n_before,
		"no refusal moved the owner, the counts or the landed ledger")
	_ok(int(_stats().get("refused_total", 0)) >= 5,
		"every refusal was counted in the ledger (%d)" % int(_stats().get("refused_total", 0)))
	_ok(refusals.has("source_mismatch") or _stats().get("refusals", {}).has("source_mismatch"),
		"the refusal table names the reason it refused")

	# --- H4: a replayed (stale) handoff cannot apply twice -------------
	var replay: Dictionary = _coord.handoff_player(pid, "shard_a", "shard_b", "replay")
	_ok(str(replay.get("refused", "")) == "source_mismatch",
		"a stale handoff replayed with the OLD source is refused, so the move cannot apply twice")
	_ok(_count("shard_b") == c2, "the replayed handoff did not move the target count again")

	# --- H5: the ledger is monotonic and self-consistent ----------------
	var id1: int = int(_coord.handoff_player(pid, "shard_b", "shard_a", "back").get("handoff_id", 0))
	var id2: int = int(_coord.handoff_player(pid, "shard_a", "shard_b", "forward").get("handoff_id", 0))
	_ok(id2 == id1 + 1 and id1 > 0, "handoff ids are monotonic (%d then %d)" % [id1, id2])
	var last: Dictionary = _stats().get("last", {})
	_ok(str(last.get("player_id", "")) == pid and str(last.get("to", "")) == "shard_b",
		"the ledger's last row names the player and the shard they landed on")
	_ok(_count("shard_a") == c1 and _count("shard_b") == c2,
		"a round trip leaves both counts exactly where they started")

	# --- assign_player_to_shard is the SAME law ------------------------
	var assign_count: int = int(_stats().get("count", 0))
	_coord.assign_player_to_shard(pid, "shard_a")
	_ok(int(_stats().get("count", 0)) == assign_count + 1
			and _coord.get_shard_for_player(pid) == "shard_a",
		"an assignment that MOVES a player routes through the handoff law (one counter, one move)")
	var repeat_count: int = int(_stats().get("count", 0))
	_coord.assign_player_to_shard(pid, "shard_a")
	_ok(int(_stats().get("count", 0)) == repeat_count,
		"a repeat assignment to the SAME shard is not a handoff (no counter, no double count)")
