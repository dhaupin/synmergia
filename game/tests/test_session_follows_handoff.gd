## test_session_follows_handoff.gd - THE SESSION-FOLLOW RECEIPT
## (T0G2MM-SYN-TVBTF).
##
## A handoff moved ROSTER ownership and nothing else. The question this receipt
## answers with a measurement, not an opinion: should the session row's `shard`
## move with the owner? The order probe said NO -- moving it put the client's
## stream on the new owner's topic, where no socket exists, and 20 of 160 events
## left the client's shard at the seams. So `shard` stays the SOCKET shard, the
## row gains `owner`, delivery follows the socket, and game logic follows the
## owner.
##
## The legs pin that law on the REAL coordinator + the REAL session registry:
##   S1 a live session row names shard_a before the move (the precondition);
##   S2 the handoff LANDS and the row records the new OWNER while its `shard`
##      (the socket) stays shard_a; the token, character, zone and account
##      survive, so the client keeps its session identity;
##   S3 THE STREAM: a routed event for the player still lands on the SOCKET
##      shard after the handoff, while the roster says it is owned elsewhere;
##   S4 the CONTROL: a player never handed off keeps no owner and delivers to
##      its own shard -- so S3 is caused by the handoff, not by the harness;
##   S5 a REFUSED handoff stamps nothing and moves nothing;
##   S6 a player with NO session row delivers to its ROSTER OWNER (a headless
##      or not-yet-joined player still gets its events where it is owned);
##   S7 replaying a handoff cannot stamp the row twice.
##
## Run: cd game && godot --headless --path . --script res://tests/test_session_follows_handoff.gd
extends SceneTree

const MSG_SHARD_ROUTE: String = "shard_route"
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const MemoryShardBusScript := preload("res://core/mesh/memory_shard_bus.gd")

var _coord: Node
var _login: Node
var _store: DictStore
var _peers: Dictionary = {}
var _passes: int = 0
var _fails: int = 0


func _initialize() -> void:
	await process_frame
	_coord = root.get_node_or_null("CoordinatorService")
	_login = root.get_node_or_null("LoginService")
	if _coord == null or _login == null:
		push_error("FAIL: CoordinatorService/LoginService autoload missing")
		quit(1)
		return
	if not _login.has_method("note_handoff") or not _login.has_method("delivery_shard"):
		push_error("FAIL: LoginService has no note_handoff/delivery_shard")
		quit(1)
		return
	_store = DictStore.new(str(_login.STORE_NAME))
	print("--- THE SESSION RECORDS THE OWNER, THE SOCKET KEEPS THE STREAM ---")
	_run()
	print("--- RESULT: %d passed, %d failed ---" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)


func _ok(cond: bool, label: String) -> void:
	if cond:
		_passes += 1
		print("PASS: ", label)
	else:
		_fails += 1
		push_error("FAIL: %s" % label)


func _row(token: String) -> Dictionary:
	var row = _store.get_value("session:" + token)
	return row if row is Dictionary else {}


## A row shaped exactly as `_mint_session_row` writes it, so the doors read a
## real row rather than a test-only stub.
func _seed(token: String, character: String, shard_id: String, zone_id: String) -> void:
	var now := int(Time.get_unix_time_from_system())
	_store.set_value("session:" + token, {
		"token": token, "account": "acct_" + character, "character": character,
		"shard": shard_id, "zone": zone_id, "minted_at": now, "last_seen": now,
		"epoch": int(_row(token).get("epoch", 0)),
	})


## One in-process stand-in for a shard process: the memory bus's documented
## shape (two instances in ONE process over a shared store), under its own
## identity, subscribed to its own routed topic.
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


## Feed one route request through the coordinator's own ingest seam, tick it
## once, and return the envelopes that reached each shard's routed topic.
func _route_once(target_player: String, source_shard: String) -> Dictionary:
	_drain("shard_a")
	_drain("shard_b")
	_coord._append_route_batch([{
		"event_type": MSG_SHARD_ROUTE,
		"source_shard": source_shard,
		"source_entity_id": "probe",
		"hlc_timestamp": Time.get_ticks_usec(),
		"payload": {"kind": "event", "target_player": target_player},
	}])
	_coord.coordinator_tick()
	return {"shard_a": _drain("shard_a"), "shard_b": _drain("shard_b")}


func _run() -> void:
	_coord.register_shard("shard_a", {"name": "shard_a", "is_primary": true})
	_coord.register_shard("shard_b", {"name": "shard_b"})
	_coord.update_shard_info("shard_a", 0, "online")
	_coord.update_shard_info("shard_b", 0, "online")

	var hero := "char_session_hero"
	var other := "char_session_other"
	_seed("tok_hero", hero, "shard_a", "zone_starter_plains")
	_seed("tok_other", other, "shard_a", "zone_starter_plains")
	_coord.assign_player_to_shard(hero, "shard_a")
	_coord.assign_player_to_shard(other, "shard_a")

	# --- S1: the precondition ---------------------------------------------
	var before := _row("tok_hero")
	_ok(str(before.get("shard", "")) == "shard_a" and str(before.get("character", "")) == hero,
		"S1 a live session row names shard_a for the hero before the move")
	_ok(_coord.delivery_shard_for(hero) == "shard_a",
		"S1 before any handoff, delivery resolves to the shard the client joined")
	var notes_before: int = int(_login.handoff_note_count())
	var seen_before: int = int(before.get("last_seen", 0))

	# --- S2: the handoff lands; the row records the OWNER only -------------
	var res: Dictionary = _coord.handoff_player(hero, "shard_a", "shard_b", "rebalance")
	_ok(bool(res.get("ok", false)), "S2 the handoff to the online shard_b lands")
	var after := _row("tok_hero")
	_ok(str(after.get("owner", "")) == "shard_b",
		"S2 the session row records the new OWNER (shard_b)")
	_ok(str(after.get("handed_from", "")) == "shard_a",
		"S2 the row remembers the shard it was handed from")
	_ok(str(after.get("shard", "")) == "shard_a",
		"S2 the row's `shard` STAYS the socket shard (moving it stranded the stream)")
	_ok(str(after.get("token", "")) == "tok_hero",
		"S2 the token is unchanged, so the client keeps its session identity")
	_ok(str(after.get("character", "")) == hero and str(after.get("zone", "")) == "zone_starter_plains",
		"S2 the row's state (character, zone) survives the move")
	_ok(int(after.get("last_seen", 0)) >= seen_before,
		"S2 the note is a heartbeat: last_seen is not older than it was")
	_ok(str(_login.validate_session("tok_hero")) == "acct_" + hero,
		"S2 validate_session still resolves the account after the move")
	_ok(int(_login.handoff_note_count()) == notes_before + 1,
		"S2 the registry stamped exactly one row")
	_ok(int(_coord.get_handoff_stats().get("handoff_notes", -1)) == 1,
		"S2 the coordinator reports the note in its own ledger")

	# --- S3: the stream stays on the socket shard -------------------------
	_ok(_coord.get_shard_for_player(hero) == "shard_b",
		"S3 the roster owns the hero on shard_b (the move really happened)")
	_ok(_coord.delivery_shard_for(hero) == "shard_a",
		"S3 delivery still resolves to the SOCKET shard (shard_a), not the owner")
	var routed: Dictionary = _route_once(hero, "shard_b")
	_ok((routed["shard_a"] as Array).size() == 1 and (routed["shard_b"] as Array).is_empty(),
		"S3 a routed event for the handed-off player LANDS on shard_a (its client)")

	# --- S4: the control ---------------------------------------------------
	var other_row := _row("tok_other")
	_ok(str(other_row.get("owner", "")) == "",
		"S4 control: a player never handed off records no owner")
	_ok(_coord.delivery_shard_for(other) == "shard_a",
		"S4 control: an un-handed player delivers to its own shard")
	_ok(int(_login.handoff_note_count()) == notes_before + 1,
		"S4 control: no extra row was stamped, so S3 is caused by the handoff")

	# --- S5: a refused handoff stamps nothing -----------------------------
	_coord.update_shard_info("shard_b", 0, "offline")
	var refused: Dictionary = _coord.handoff_player(other, "shard_a", "shard_b", "rebalance")
	_ok(str(refused.get("refused", "")) == "target_offline",
		"S5 a handoff into an offline shard is refused by name")
	_ok(str(_row("tok_other").get("owner", "")) == "" and int(_login.handoff_note_count()) == notes_before + 1,
		"S5 a REFUSED handoff stamps no session row")
	_coord.update_shard_info("shard_b", 0, "online")

	# --- S6: no session row -> delivery follows the roster owner ----------
	_coord.assign_player_to_shard("char_no_session", "shard_a")
	_ok(_coord.delivery_shard_for("char_no_session") == "shard_a",
		"S6 a player with no session row delivers to its roster owner")
	_coord.handoff_player("char_no_session", "shard_a", "shard_b", "rebalance")
	_ok(_coord.delivery_shard_for("char_no_session") == "shard_b",
		"S6 with no socket to protect, delivery follows the owner after a handoff")
	_ok(int(_login.handoff_note_count()) == notes_before + 1,
		"S6 a handoff for a player with NO session row stamps nothing")

	# --- S7: the note cannot be applied twice -----------------------------
	var again: Dictionary = _coord.handoff_player(hero, "shard_a", "shard_b", "rebalance")
	_ok(str(again.get("refused", "")) == "source_mismatch",
		"S7 replaying the old source is refused (the player is shard_b's now)")
	var same: Dictionary = _coord.handoff_player(hero, "shard_b", "shard_b", "rebalance")
	_ok(str(same.get("refused", "")) == "same_shard",
		"S7 a handoff onto the owning shard is refused")
	_ok(str(_row("tok_hero").get("owner", "")) == "shard_b" and int(_login.handoff_note_count()) == notes_before + 1,
		"S7 neither refusal stamped the row again")
