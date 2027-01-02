## test_handoff_cap.gd - THE ROSTER REFUSES WHAT THE SOCKET REFUSES (T0G33P-SYN-8ZKNJ).
##
## ShardManager.player_connected() turns a body away at the cap a shard
## advertised, but a HANDOFF that only the roster accepted moved OWNERSHIP onto
## a shard that then refused the SEAT: the player was booked on a shard with no
## room for the client, and neither door had said no. `_handoff_move` bumped
## `player_count` with no cap check, so the roster could overfill a shard and
## the refusal only ever surfaced at the socket.
##
## The legs pin the law on the REAL coordinator:
##   C1 a full target refuses by name ("target_full") and changes NOTHING --
##      owner, presence and both counts stay exactly as they were;
##   C2 the refusal is COUNTED (get_handoff_stats().refusals.target_full);
##   C3 the control: the same handoff with one seat free LANDS, and the counts
##      move by exactly one each way -- so the refusal is about the cap, not
##      about the handoff being impossible;
##   C4 the number is the SOCKET's number: a shard registered without
##      max_players is capped at GameConfig.Network.MAX_PLAYERS (the constant
##      NetworkManager enforces), and a shard registered with its own smaller
##      cap refuses at THAT number;
##   C5 the boundary is exact: cap-1 players lands, cap players refuses.
##
## Run: cd game && godot --headless --path . --script res://tests/test_handoff_cap.gd
extends SceneTree

var _coord: Node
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
	print("--- HANDOFF CAP ---")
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


func _refusals() -> Dictionary:
	return _coord.get_handoff_stats().get("refusals", {})


## Fill a shard to `n` players with fresh ids (a first assignment adds one).
func _fill(shard_id: String, n: int, tag: String) -> void:
	for i in range(n):
		_coord.assign_player_to_shard("%s_fill_%d" % [tag, i], shard_id)


func _run() -> void:
	# Two online shards; shard_b advertises a small cap so the leg is cheap.
	_coord.register_shard("shard_a", {"name": "shard_a", "is_primary": true})
	_coord.register_shard("shard_b", {"name": "shard_b", "max_players": 2})
	_coord.update_shard_info("shard_a", 0, "online")
	_coord.update_shard_info("shard_b", 0, "online")
	_ok(_coord.is_shard_online("shard_a") and _coord.is_shard_online("shard_b"),
		"C0 both shards are registered online")

	# --- C1/C2: a FULL target refuses by name and changes nothing ------------
	_fill("shard_b", 2, "b")
	var pid := "char_cap"
	_coord.assign_player_to_shard(pid, "shard_a")
	var before_a: int = _count("shard_a")
	var before_b: int = _count("shard_b")
	_ok(before_b == 2, "C1 setup: shard_b is at its cap (2/2)")

	var refused: Array = []
	_coord.player_handoff.connect(func(p, f, t, r): refused.append([p, f, t, r]))
	var res: Dictionary = _coord.handoff_player(pid, "shard_a", "shard_b", "cap_probe")
	_ok(not bool(res.get("ok", true)), "C1 a handoff into a full shard is REFUSED")
	_ok(str(res.get("refused", "")) == "target_full",
		"C1 the refusal is by name: target_full (got '%s')" % str(res.get("refused", "")))
	_ok(_coord.get_shard_for_player(pid) == "shard_a", "C1 the player is still owned by shard_a")
	_ok(_count("shard_a") == before_a and _count("shard_b") == before_b,
		"C1 neither count moved (a refused handoff changes NOTHING)")
	_ok(refused.is_empty(), "C1 no handoff signal fired for a refused move")
	_ok(int(_refusals().get("target_full", 0)) == 1,
		"C2 the refusal is counted (refusals.target_full == 1)")

	# --- C3: the control -- one seat free, the same move LANDS ---------------
	_coord.remove_player_from_shard("b_fill_0")
	_ok(_count("shard_b") == 1, "C3 setup: shard_b has one seat free (1/2)")
	var landed: Dictionary = _coord.handoff_player(pid, "shard_a", "shard_b", "cap_probe")
	_ok(bool(landed.get("ok", false)), "C3 the same handoff LANDS with a seat free")
	_ok(_coord.get_shard_for_player(pid) == "shard_b", "C3 ownership moved to shard_b")
	_ok(_count("shard_b") == 2 and _count("shard_a") == before_a - 1,
		"C3 both counts moved by exactly one")
	_ok(refused.size() == 1, "C3 exactly one handoff signal fired (the landed one)")

	# --- C4: the cap IS the socket's number ----------------------------------
	# A shard that registers no max_players takes the default, and that default
	# is the constant NetworkManager enforces -- not a second number.
	var cfg = root.get_node_or_null("GameConfig")
	var socket_cap: int = 0
	var nm = root.get_node_or_null("NetworkManager")
	if nm != null:
		socket_cap = int(nm.MAX_PLAYERS)
	if cfg != null:
		_ok(int(_coord._DEFAULT_MAX_PLAYERS_PER_SHARD) == int(cfg.Network.MAX_PLAYERS),
			"C4 the default roster cap IS GameConfig.Network.MAX_PLAYERS")
	_ok(int(_coord._DEFAULT_MAX_PLAYERS_PER_SHARD) == socket_cap,
		"C4 the default roster cap IS the socket's MAX_PLAYERS (%d)" % socket_cap)

	_coord.register_shard("shard_c", {"name": "shard_c"})
	_coord.update_shard_info("shard_c", 0, "online")
	_coord.assign_player_to_shard("c_one", "shard_c")
	_ok(not _coord._shard_at_capacity("shard_c"),
		"C4 a default-cap shard is not full at one player")
	_coord.remove_player_from_shard("c_one")

	# --- C5: the boundary is exact ------------------------------------------
	# The landed move in C3 left shard_b at 2/2, so the refusal fires again at
	# exactly the cap; a same-shard move is still refused by its OWN name first.
	_ok(_count("shard_b") == 2, "C5 setup: shard_b is full again (2/2)")
	var again: Dictionary = _coord.handoff_player(pid, "shard_b", "shard_b", "same")
	_ok(str(again.get("refused", "")) == "same_shard",
		"C5 a same-shard handoff is still refused by its OWN name first")
	_coord.assign_player_to_shard("a_probe", "shard_a")
	var edge: Dictionary = _coord.handoff_player("a_probe", "shard_a", "shard_b", "cap_edge")
	_ok(str(edge.get("refused", "")) == "target_full",
		"C5 at exactly the cap the refusal fires (2/2 refuses)")
	_ok(int(_refusals().get("target_full", 0)) == 2, "C5 the second refusal is counted too")
