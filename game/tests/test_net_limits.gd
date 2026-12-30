## test_net_limits.gd - the three client limits and their guards, pinned.
##
## The honest story (labs/prd-shard-mesh.md section 13):
##   - NetSession.MAX_CLIENTS = 7 is the session room cap: one host + up to
##     seven joined guests. The host listens with REFUSAL_SLOTS on top so a
##     guest past the cap hears a NAMED refusal at its hello, never a silent
##     drop.
##   - GameConfig.Network.MAX_PLAYERS = NetworkManager.MAX_PLAYERS = 100 is the
##     per-process ENet transport ceiling; MAX_CONNECTIONS agrees with it.
##   - ShardManager.max_players_per_shard is bounded by that ceiling: one shard
##     process holds one transport. A cap above it is refused by name and a
##     player at the cap is refused instead of counted past it.
##
## Run: sh ./scripts/godot_test_runner.sh test_net_limits -j 1
extends SceneTree

const PORT: int = 18119
const SECRET: String = "lion"
const SHARD_MANAGER_PATH: String = "res://core/services/shard_manager.gd"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== NET LIMITS ===")
	_test_constants()
	_test_firewall_gate()
	await _test_join_pacing()
	_test_shard_config_refusal()
	_test_shard_player_cap()
	_test_session_room_cap()
	_finish()


func _test_constants() -> void:
	var gm = root.get_node_or_null("NetworkManager")
	var sm = root.get_node_or_null("ShardManager")
	var cfg_players: int = int(GameConfig.Network.MAX_PLAYERS)
	var cfg_conns: int = int(GameConfig.Network.MAX_CONNECTIONS)
	_assert(cfg_players == 100, "GameConfig.Network.MAX_PLAYERS is 100 (%d)" % cfg_players)
	_assert(cfg_conns == cfg_players,
		"MAX_CONNECTIONS (%d) agrees with MAX_PLAYERS (%d)" % [cfg_conns, cfg_players])
	_assert(gm != null and int(gm.MAX_PLAYERS) == cfg_players,
		"NetworkManager.MAX_PLAYERS (%s) equals GameConfig.Network.MAX_PLAYERS (%d)" % [
			str(gm.MAX_PLAYERS) if gm != null else "missing", cfg_players])
	_assert(NetSession.MAX_CLIENTS == 7, "NetSession.MAX_CLIENTS is 7 (%d)" % NetSession.MAX_CLIENTS)
	_assert(NetSession.MAX_CLIENTS < cfg_players,
		"the session room cap (%d) is below the per-process transport ceiling (%d)" % [
			NetSession.MAX_CLIENTS, cfg_players])
	_assert(NetSession.REFUSAL_SLOTS >= 1, "the session host listens with at least one refusal slot")
	var ceiling: int = int(sm.MAX_PLAYERS_PER_SHARD_CEILING) if sm != null else -1
	_assert(ceiling == cfg_players,
		"ShardManager ceiling (%d) equals the transport ceiling (%d)" % [ceiling, cfg_players])
	_assert(sm != null and int(sm.max_players_per_shard) == cfg_players,
		"the default shard cap is the transport ceiling, not 5000 (%s)" % [
			str(sm.max_players_per_shard) if sm != null else "missing"])
	var coord = root.get_node_or_null("CoordinatorService")
	if coord != null:
		coord.register_shard("shard_default_cap_probe", {"name": "Probe"})
		var info: Dictionary = coord.get_shard_info("shard_default_cap_probe")
		_assert(int(info.get("max_players", 0)) == cfg_players,
			"the coordinator's default shard max_players is the ceiling (%s)" % str(info.get("max_players")))


## T128-SYN-HYPCJ: the firewall must ADMIT the first connection from an IP.
## The `connection_limit_check` rule is the scope-override layer and defaults
## to allow; the per-IP cap is the explicit count check. When the rule defaulted
## to deny, NetworkManager refused every peer with "Too many connections from
## this IP" and the 100-slot server admitted 0 clients.
func _test_firewall_gate() -> void:
	var fw = root.get_node_or_null("AppFirewall")
	if fw == null:
		_assert(false, "AppFirewall autoload present")
		return
	var stamp: int = Time.get_ticks_msec()
	var fresh_ip: String = "probe_fresh_%d" % stamp
	var first: Dictionary = fw.can_connect(fresh_ip)
	_assert(bool(first.get("allowed", false)),
		"the firewall admits the first connection from a fresh IP ('%s')" % str(first.get("reason", "")))
	var max_conns: int = int(fw._max_connections_per_ip)
	var limit_ip: String = "probe_limit_%d" % stamp
	var ids: Array = []
	for i in range(max_conns):
		var pid: String = "probe_limit_%d_%d" % [stamp, i]
		ids.append(pid)
		fw.register_connection(pid, limit_ip)
	var at_cap: Dictionary = fw.can_connect(limit_ip)
	_assert(not bool(at_cap.get("allowed", true)),
		"the firewall refuses an IP at its per-IP limit (%d)" % max_conns)
	_assert(str(at_cap.get("reason", "")).contains("Too many connections"),
		"the refusal names the per-IP limit ('%s')" % str(at_cap.get("reason", "")))
	for pid in ids:
		fw.unregister_connection(pid)
	var after_leave: Dictionary = fw.can_connect(limit_ip)
	_assert(bool(after_leave.get("allowed", false)),
		"the firewall admits the IP again after its connections leave")


## T129-SYN-FYY5V: server join pacing. Godot's ENetMultiplayerPeer.poll()
## handles ONE ENet event per call and SceneTree polls it once per frame, so
## an unpaced 100-slot server admits about 60 joins per second (a 12-client
## burst spans >= 11 frames). NetworkManager._process drains up to
## SERVER_POLL_BURST extra polls per frame in server mode: the same burst must
## be admitted in a handful of frames, not one peer per frame.
func _test_join_pacing() -> void:
	var nm = root.get_node_or_null("NetworkManager")
	if nm == null:
		_assert(false, "NetworkManager autoload present")
		return
	var burst_polls: int = int(nm.SERVER_POLL_BURST)
	_assert(burst_polls >= 4,
		"the server drains extra transport polls per frame (SERVER_POLL_BURST=%d)" % burst_polls)
	var port: int = PORT + 2
	if not nm.start_server(port):
		_assert(false, "NetworkManager.start_server(%d) for the pacing probe" % port)
		return
	var burst: int = 12
	# T109-SYN-9QK4M: the server now reads the peer's real remote address, so
	# all burst probe sockets share 127.0.0.1 and hit the firewall's per-IP
	# cap (3). Lift the cap for the pacing probe only and restore it after;
	# this leg measures join pacing, not the per-IP connection limit.
	var fw = root.get_node_or_null("AppFirewall")
	var prior_cap: int = int(fw._max_connections_per_ip) if fw != null else -1
	if fw != null:
		fw.configure(-1, -1, burst + 1)
	var peers: Array = []
	for i in range(burst):
		var p := ENetMultiplayerPeer.new()
		if p.create_client("127.0.0.1", port) == OK:
			peers.append(p)
	_assert(peers.size() == burst, "all %d burst probe sockets opened (%d)" % [burst, peers.size()])
	var frame: int = 0
	var first_frame: int = -1
	var last_frame: int = -1
	var admitted: int = 0
	while frame < 900 and admitted < burst:
		await process_frame
		for p in peers:
			p.poll()
		frame += 1
		admitted = nm.connected_peers.size()
		if admitted > 0 and first_frame < 0:
			first_frame = frame
		if admitted >= burst:
			last_frame = frame
	var spread_frames: int = last_frame - first_frame if last_frame >= 0 else -1
	_assert(admitted == burst,
		"all %d burst clients admitted over real ENet (%d)" % [burst, admitted])
	_assert(spread_frames >= 0 and spread_frames <= 8,
		"the %d-client join burst drained in %d frames (unpaced would take >= %d)" % [
			burst, spread_frames, burst - 1])
	for p in peers:
		p.close()
	for i in range(120):
		await process_frame
		if nm.connected_peers.is_empty():
			break
	nm.stop_server()
	if fw != null and prior_cap > 0:
		fw.configure(-1, -1, prior_cap)


func _test_shard_config_refusal() -> void:
	# Runtime load, never preload: the autoload identifiers (GameLog) only
	# resolve once the tree is up.
	var script = load(SHARD_MANAGER_PATH)
	var sm: Node = script.new()
	# Do not add to the tree: _ready would register another shard; configure()
	# is the door under test and is pure on the instance.
	var before_cap: int = int(sm.max_players_per_shard)
	var refused: Dictionary = sm.configure({"shard_id": "shard_big", "max_players_per_shard": 5000})
	_assert(not bool(refused.get("ok", true)), "configure refuses cap 5000")
	_assert(str(refused.get("reason", "")).contains("outside 1..100"),
		"the refusal names the allowed range ('%s')" % str(refused.get("reason", "")))
	_assert(int(sm.max_players_per_shard) == before_cap,
		"a refused config leaves the cap unchanged (%d)" % int(sm.max_players_per_shard))
	_assert(str(sm.shard_id) == "shard_1", "a refused config applies nothing else (shard_id %s)" % str(sm.shard_id))
	var zero: Dictionary = sm.configure({"max_players_per_shard": 0})
	_assert(not bool(zero.get("ok", true)), "configure refuses cap 0")
	var ok: Dictionary = sm.configure({"shard_id": "shard_small", "max_players_per_shard": 50})
	_assert(bool(ok.get("ok", false)), "configure accepts cap 50")
	_assert(int(sm.max_players_per_shard) == 50 and str(sm.shard_id) == "shard_small",
		"the accepted config lands (cap %d, id %s)" % [int(sm.max_players_per_shard), str(sm.shard_id)])
	sm.free()


func _test_shard_player_cap() -> void:
	var script = load(SHARD_MANAGER_PATH)
	var sm: Node = script.new()
	var configured: Dictionary = sm.configure({"max_players_per_shard": 2})
	_assert(bool(configured.get("ok", false)), "shard configured with cap 2")
	_assert(bool(sm.player_connected()), "player 1 is accepted")
	_assert(bool(sm.player_connected()), "player 2 is accepted")
	_assert(sm.is_full(), "the shard reports full at cap 2")
	_assert(not bool(sm.player_connected()), "player 3 is REFUSED at the cap")
	_assert(int(sm.get_player_count()) == 2, "the refused player is not counted (%d)" % int(sm.get_player_count()))
	sm.player_disconnected()
	_assert(not sm.is_full() and int(sm.get_player_count()) == 1, "a leave frees a seat")
	_assert(bool(sm.player_connected()) and int(sm.get_player_count()) == 2, "a new player takes the free seat")
	sm.free()


func _test_session_room_cap() -> void:
	var host: NetSession = NetSession.new()
	host.agent_id = "host"
	var started: Dictionary = host.host(PORT, SECRET)
	_assert(bool(started.get("ok", false)), "a host binds %d (%s)" % [PORT, str(started.get("reason", ""))])
	if not bool(started.get("ok", false)):
		return
	var clients: Array = []
	for i in NetSession.MAX_CLIENTS:
		var c: NetSession = NetSession.new()
		c.agent_id = "guest%d" % i
		var r: Dictionary = c.join("127.0.0.1", PORT, SECRET)
		_assert(bool(r.get("ok", false)), "guest %d reaches the host" % i)
		clients.append(c)
	_drive_until(host, clients, func() -> bool:
		return _all_joined(clients), 6000)
	_assert(_all_joined(clients), "all %d guests complete the handshake (%d joined)" % [
		NetSession.MAX_CLIENTS, _joined_count(clients)])
	_assert(host.peer_ids().size() == NetSession.MAX_CLIENTS,
		"the host roster holds MAX_CLIENTS peers (%d)" % host.peer_ids().size())
	_assert(host.roster().size() == NetSession.MAX_CLIENTS + 1,
		"the roster is host + MAX_CLIENTS seats (%d)" % host.roster().size())
	var guest_roster: Array = (clients[0] as NetSession).roster()
	_assert(guest_roster.size() == NetSession.MAX_CLIENTS + 1,
		"a guest reads the same seat count off the wire (%d)" % guest_roster.size())

	# The over-cap guest: accepted at the socket through a refusal slot, then
	# refused BY NAME at its hello.
	var extra: NetSession = NetSession.new()
	extra.agent_id = "guest_overcap"
	var extra_join: Dictionary = extra.join("127.0.0.1", PORT, SECRET)
	_assert(bool(extra_join.get("ok", false)), "the over-cap guest reaches the socket (refusal slot)")
	clients.append(extra)
	_drive_until(host, clients, func() -> bool:
		return extra.last_error != "" or bool(extra.status().get("joined", false)), 4000)
	var why: String = str(extra.last_error)
	_assert(why.begins_with(NetSession.REFUSAL_PREFIX), "the over-cap guest hears a named refusal ('%s')" % why)
	_assert(why.contains("session full"), "the refusal says the session is full")
	_assert(why.contains("%d clients" % NetSession.MAX_CLIENTS), "the refusal names the cap (%d)" % NetSession.MAX_CLIENTS)
	_assert(extra.status().get("role", "") == "offline", "the refused guest is offline, not half-joined")
	_assert(host.peer_ids().size() == NetSession.MAX_CLIENTS,
		"the refused guest never enters the roster (%d)" % host.peer_ids().size())
	_assert(host.refusals_sent == 1, "the host counted the named refusal (%d)" % host.refusals_sent)
	_assert(host.last_error == why, "the host's last refusal is the same sentence the guest heard")

	for c in clients:
		(c as NetSession).close("test done")
	host.close("test done")


func _all_joined(clients: Array) -> bool:
	for c in clients:
		if not bool((c as NetSession).status().get("joined", false)):
			return false
	return true


func _joined_count(clients: Array) -> int:
	var n: int = 0
	for c in clients:
		if bool((c as NetSession).status().get("joined", false)):
			n += 1
	return n


func _drive_until(host: NetSession, clients: Array, cond: Callable, ms: int) -> void:
	var until: int = Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		host.poll(0.02)
		for c in clients:
			(c as NetSession).poll(0.02)
		if bool(cond.call()):
			return
		OS.delay_msec(1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	print("TestNetLimits: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
