## test_net_two_clients.gd - the wire, proven on loopback.
##
## Run: sh ./scripts/godot_test_runner.sh test_net_two_clients -j 1
##
## This is the FIRST STEP of networking, and the gate says so: two sessions in
## ONE process, real ENet sockets on 127.0.0.1, real packets. What it holds:
##   - one session concept (offline/hosting/joined) and a version+secret
##     handshake whose mismatches are NAMED refusals, never silent drops;
##   - a host publishes agent state at a stated tick and a client's proxy body
##     stands within a stated tolerance of the host's live position (measured,
##     and the proxy moved the 3 m the host's body moved);
##   - the proxy is NOT an entity: the registry holds nothing for it, it has no
##     AI and no damage door -- a remote body cannot be fought;
##   - a client that leaves drops out of the host's roster while the host's own
##     world and its published state stay exactly where they were.
##
## What it does NOT hold, and nobody may claim from it: combat or loot
## authority, prediction, reconciliation, two machines, or a lobby that hosts.
extends SceneTree

const PORT: int = 18112
const SECRET: String = "lion"
const HERO: String = "hero"
const TOLERANCE_M: float = 0.15

var _pass := 0
var _fail := 0
var _host: NetSession = null
var _client: NetSession = null
var _layer: NetProxyLayer = null
var _entity_count_before: int = 0
## Sessions the test is watching that are not the main pair (a refused
## client still needs its socket serviced to hear the answer).
var _extras: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== NET TWO CLIENTS ===")
	var es = root.get_node_or_null("EntityService")
	_entity_count_before = int(es.get_entity_count()) if es != null else -1

	# --- A. a host starts ---------------------------------------------------
	_host = NetSession.new()
	var h: Dictionary = _host.host(PORT, SECRET)
	_assert(bool(h.get("ok", false)), "a host binds %d (%s)" % [PORT, str(h.get("reason", ""))])
	_assert(_host.status().get("role", "") == "hosting", "the session reports hosting")
	_assert(_host.is_live(), "a hosting session is live")

	# --- B. a client joins ---------------------------------------------------
	_client = NetSession.new()
	var c: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(c.get("ok", false)), "a client reaches the host (%s)" % str(c.get("reason", "")))
	var joined := _drive(3000)
	_assert(joined, "the client's handshake completes")
	var cs: Dictionary = _client.status()
	_assert(int(cs.get("peer_id", 0)) != 0, "the client has a peer id (%d)" % int(cs.get("peer_id", 0)))
	_assert(int(cs.get("rtt_ms", -1)) >= 0,
		"the handshake round trip was measured (%d ms)" % int(cs.get("rtt_ms", -1)))
	_assert(_host.peer_ids().size() == 1, "the host's roster holds one peer (%d)" % _host.peer_ids().size())

	# --- C. the host moves, the client's proxy follows ------------------------
	_layer = NetProxyLayer.new()
	root.add_child(_layer)
	var start := Vector3(10.0, 0.0, 40.0)
	var moved := start + Vector3(3.0, 0.0, 0.0)
	_host.publish_agents({HERO: {"p": start, "y": 0.0}})
	# Settle: the publish is at 20 Hz, so a snapshot needs a few polls to land
	# and the proxy needs a few more to ease onto it.
	_accumulate(120, 0.02)
	_assert(_layer.proxy_for(HERO) != null, "the client presents a proxy body for the hero")
	if _layer.proxy_for(HERO) == null:
		_finish()
		return
	_assert(str(_layer.proxy_for(HERO).name) == "NetProxy_%s" % HERO,
		"the proxy body is named for its remote id (%s)" % str(_layer.proxy_for(HERO).name))
	var at_start: Vector3 = _layer.agent_position(HERO)
	_assert(at_start.distance_to(start) <= TOLERANCE_M,
		"the proxy stands where the host's body stood (%.3f m)" % at_start.distance_to(start))

	_host.publish_agents({HERO: {"p": moved, "y": 1.5}})
	_accumulate(160, 0.02)
	var at_moved: Vector3 = _layer.agent_position(HERO)
	var gap: float = at_moved.distance_to(moved)
	_assert(gap <= TOLERANCE_M,
		"after the host's body moves 3 m the proxy is within %.2f m (gap %.3f m)" % [TOLERANCE_M, gap])
	_assert(at_moved.distance_to(at_start) >= 2.8,
		"the proxy MOVED the 3 m the host moved (%.3f m)" % at_moved.distance_to(at_start))
	_assert(is_equal_approx(_layer.proxy_for(HERO).target_yaw, 1.5),
		"the proxy took the published facing (%.2f rad)" % _layer.proxy_for(HERO).target_yaw)

	# --- D. a proxy is not an entity -----------------------------------------
	var es_after = root.get_node_or_null("EntityService")
	if es_after != null:
		_assert(es_after.get_entity(HERO) == null, "the remote hero is NOT in the entity registry")
		_assert(int(es_after.get_entity_count()) == _entity_count_before,
			"presenting a proxy registers no entity (%d -> %d)" % [_entity_count_before,
				int(es_after.get_entity_count())])
	var proxy: NetProxy = _layer.proxy_for(HERO)
	_assert(not proxy.has_method("take_damage"), "a proxy has no damage door")
	_assert(proxy.get("_ai") == null, "a proxy has no AI brain")
	_assert(proxy.get_script() == preload("res://core/net/net_proxy.gd"), "a proxy runs the proxy script")

	# --- E. the tick is the stated rate --------------------------------------
	var tick_before: int = int(_host.status().get("tick", 0))
	_accumulate(40, 0.05)
	var ticks: int = int(_host.status().get("tick", 0)) - tick_before
	_assert(ticks >= 38 and ticks <= 42,
		"the host published at %.0f Hz (40 x 50 ms -> %d ticks)" % [NetSession.TICK_HZ, ticks])
	_assert(_client.status().get("agents", 0) == 1, "the client holds one published agent")

	# --- F. a wrong secret is refused by name --------------------------------
	var bad: NetSession = NetSession.new()
	_extras.append(bad)
	var b: Dictionary = bad.join("127.0.0.1", PORT, "tiger")
	_assert(bool(b.get("ok", false)), "a wrong-secret client still reaches the host")
	_drive_until(func() -> bool: return bad.last_error != "", 3000)
	_assert(str(bad.last_error).begins_with(NetSession.REFUSAL_PREFIX),
		"the wrong secret is a named refusal ('%s')" % str(bad.last_error))
	_assert(str(bad.last_error).contains("secret"), "the refusal says the secret was wrong")
	_assert(bad.status().get("role", "") == "offline", "a refused client is offline, not half-joined")
	_assert(_host.peer_ids().size() == 1, "a refused client never enters the roster (%d)" % _host.peer_ids().size())
	bad.close("test done")

	# --- G. a version mismatch is refused by name ----------------------------
	var old: NetSession = NetSession.new()
	_extras.append(old)
	old.protocol_version = NetSession.PROTOCOL_VERSION + 1
	var o: Dictionary = old.join("127.0.0.1", PORT, SECRET)
	_assert(bool(o.get("ok", false)), "a version-mismatched client still reaches the host")
	_drive_until(func() -> bool: return old.last_error != "", 3000)
	_assert(str(old.last_error).contains("protocol version"),
		"the version mismatch is named ('%s')" % str(old.last_error))
	old.close("test done")

	# --- H. leaving leaves the host's world alone ----------------------------
	var hero_before: Vector3 = _host.agent_position(HERO)
	_client.close("left the session")
	_assert(_client.status().get("role", "") == "offline", "the closed client reports offline")
	_assert(str(_client.close_reason) == "left the session", "the close carries its reason")
	_drive_until(func() -> bool: return _host.peer_ids().is_empty(), 3000)
	_assert(_host.peer_ids().is_empty(), "the host's roster emptied (%d)" % _host.peer_ids().size())
	_assert(_host.status().get("role", "") == "hosting", "the host is still hosting")
	_assert(_host.agent_position(HERO).is_equal_approx(hero_before),
		"the host's published state did not move when the client left")
	_host.publish_agents({HERO: {"p": hero_before + Vector3(0.0, 0.0, 1.0), "y": 0.0}})
	_accumulate(4, 0.05)
	_assert(_host.agent_position(HERO).z > hero_before.z,
		"the host's world keeps advancing with nobody connected")

	_host.close("test done")
	_layer.clear_all()
	_finish()


# --- driving helpers -------------------------------------------------------

func _accumulate(steps: int, delta: float) -> void:
	for i in steps:
		_host.poll(delta)
		if _client != null:
			_client.poll(delta)
		for extra in _extras:
			if extra != null:
				extra.poll(delta)
		if _layer != null and _client != null:
			_layer.sync(_client.agents(), int(_client.status().get("tick", 0)), delta)


func _drive(ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if _client != null and bool(_client.status().get("joined", false)):
			return true
	return _client != null and bool(_client.status().get("joined", false))


func _drive_until(cond: Callable, ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if cond.call():
			return


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	print("TestNetTwoClients: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
