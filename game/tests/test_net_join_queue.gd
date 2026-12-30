## test_net_join_queue.gd - the bounded join queue / seat reservation at the
## hard cap, pinned on real ENet sockets.
##
## Scale round 4 item 2 (T143-SYN-JJCNW): a guest that arrives while the
## session is at MAX_PLAYERS waits in a bounded FIFO queue; the oldest waiter
## is promoted as soon as a seat frees (seat reservation), or gets the same
## named refusal "server full (N players)" when the queue times out. A guest
## that arrives with the queue already full gets that refusal at once.
##
## What this holds (cap lowered to 2 for the probe; restored afterwards):
##   - two peers admitted at the cap; a 3rd connects and is queued, not
##     admitted (no peer_connected, not in connected_peers, position 1);
##   - a 4th peer with the queue full is refused at once with the exact reason
##     and timed_out=false, and its socket is disconnected after the 0.2 s
##     refusal timer; the refused peer leaves SceneMultiplayer's peer set (no
##     ghost target for later polls);
##   - closing one admitted peer promotes the queued 3rd peer into the freed
##     seat through the same admission door (peer_connected once,
##     peer_queue_promoted once, queue empty, live count back at the cap);
##   - a queued peer whose deadline passes gets the named refusal with
##     timed_out=true after about join_queue_timeout_ms, is never admitted,
##     never emits peer_connected/peer_disconnected, its socket closes, and it
##     leaves SceneMultiplayer's peer set (no ghost target for later polls);
##   - a queued peer that closes its own socket leaves the queue quietly;
##   - scale round 5 (T146-SYN-EZ9TX): a harness-style GRACEFUL close
##     (peer_disconnect() + keep polling until DISCONNECTED) frees the seat
##     and promotes a queued waiter well inside the queue timeout, with no
##     refusal; closing and immediately reconnecting hands the seat to the
##     new peer the same way;
##   - stop_server clears the queue.
##
## Run: sh ./scripts/godot_test_runner.sh test_net_join_queue -j 1
extends SceneTree

const PORT: int = 18157
const CAP: int = 2
const FLOW_TIMEOUT_MS: int = 1500
const QUEUE_TIMEOUT_MS: int = 400
const FULL_REASON: String = "server full (2 players)"

var _pass: int = 0
var _fail: int = 0
var _nm
var _fw
var _peers: Array = []
var _ev: Dictionary = {
	"connected": [],
	"disconnected": [],
	"queued": [],
	"promoted": [],
	"refused": [],
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== NET JOIN QUEUE ===")
	_nm = root.get_node_or_null("NetworkManager")
	_assert(_nm != null, "NetworkManager autoload present")
	if _nm == null:
		_finish()
		return
	_fw = root.get_node_or_null("AppFirewall")
	var prior_cap: int = int(_fw._max_connections_per_ip) if _fw != null else -1
	if _fw != null:
		_fw.configure(-1, -1, 20)
	var old_max: int = int(_nm.MAX_PLAYERS)
	var old_timeout: int = int(_nm.join_queue_timeout_ms)
	var old_qmax: int = int(_nm.max_join_queue)
	_nm.MAX_PLAYERS = CAP
	_nm.join_queue_timeout_ms = FLOW_TIMEOUT_MS
	_nm.max_join_queue = 1
	_nm.peer_connected.connect(_on_connected)
	_nm.peer_disconnected.connect(_on_disconnected)
	_nm.peer_queued.connect(_on_queued)
	_nm.peer_queue_promoted.connect(_on_promoted)
	_nm.peer_queue_refused.connect(_on_refused)
	_assert(_nm._server_full_reason() == FULL_REASON,
		"the named full refusal names the lowered cap ('%s')" % _nm._server_full_reason())

	if _nm.start_server(PORT):
		await _run_legs()
		for p in _peers:
			if p != null and (p as ENetMultiplayerPeer).get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
				(p as ENetMultiplayerPeer).close()
		for i in range(60):
			await process_frame
		_nm.stop_server()
	else:
		_assert(false, "NetworkManager.start_server(%d) for the join queue probe" % PORT)

	_nm.MAX_PLAYERS = old_max
	_nm.join_queue_timeout_ms = old_timeout
	_nm.max_join_queue = old_qmax
	if _fw != null and prior_cap > 0:
		_fw.configure(-1, -1, prior_cap)
	_finish()


func _run_legs() -> void:
	# ---- leg 1: fill the cap; the next guest queues -------------------------
	var p1: ENetMultiplayerPeer = _connect()
	var p2: ENetMultiplayerPeer = _connect()
	var full: bool = await _until(func(): return _nm.connected_peers.size() == CAP, 3000)
	_assert(full and p1 != null and p2 != null,
		"two probe clients are admitted at the lowered cap (%d)" % _nm.connected_peers.size())
	if not full:
		return
	var admitted: Array = _nm.connected_peers.keys()
	admitted.sort()
	_clear_events()

	var p3: ENetMultiplayerPeer = _connect()
	var queued3: bool = await _until(func(): return _nm.get_join_queue_size() == 1, 3000)
	_assert(queued3, "the 3rd peer that arrives at the cap is queued (size %d)" % _nm.get_join_queue_size())
	if not queued3:
		return
	var third_id: int = int(_nm._join_queue[0])
	_assert(not _nm.connected_peers.has(third_id),
		"the queued peer is not in connected_peers (id %d)" % third_id)
	_assert(_nm.get_join_queue_position(third_id) == 1,
		"the queued peer is at queue position 1 (%d)" % _nm.get_join_queue_position(third_id))
	_assert(_nm.get_join_queue_position(999999) == -1,
		"a peer that is not queued has position -1 (%d)" % _nm.get_join_queue_position(999999))
	_assert(_ev["queued"].has(third_id), "peer_queued fired for the queued peer")
	_assert(not _ev["connected"].has(third_id), "peer_connected did NOT fire for the queued peer")
	_assert(int(_nm.get_connection_info().get("join_queue", -1)) == 1,
		"get_connection_info reports join_queue = 1")

	# ---- leg 2: queue full refuses at once with the named reason ------------
	_clear_events()
	var p4: ENetMultiplayerPeer = _connect()
	var refused4: bool = await _until(func(): return _ev["refused"].size() >= 1, 2000)
	_assert(refused4 and _ev["refused"].size() == 1,
		"the 4th peer (queue full) is refused immediately (%d refusals)" % _ev["refused"].size())
	var r4: Array = _ev["refused"][0] if _ev["refused"].size() > 0 else [0, "", false]
	_assert(int(r4[0]) != third_id, "the queue-full refusal is for the 4th peer, not the queued one")
	_assert(str(r4[1]) == FULL_REASON and bool(r4[2]) == false,
		"queue-full refusal names '%s' with timed_out=false (got '%s', %s)" % [FULL_REASON, str(r4[1]), str(r4[2])])
	_assert(_nm.get_join_queue_size() == 1, "the queue still holds only the 3rd peer (%d)" % _nm.get_join_queue_size())
	_assert(not _nm.connected_peers.has(int(r4[0])), "the queue-full refused peer is never admitted")
	var gone4: bool = await _until(
		func(): return p4.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, 2000)
	_assert(gone4, "the queue-full refused socket is disconnected after the 0.2 s timer")
	for i in range(10):
		await process_frame
	_assert(not _ev["disconnected"].has(int(r4[0])),
		"the never-admitted refused peer does NOT emit peer_disconnected")
	_assert(not _nm.multiplayer.get_peers().has(int(r4[0])),
		"the queue-full refused peer left SceneMultiplayer's peer set (no ghost target)")

	# ---- leg 3: seat reservation promotes the oldest waiter ------------------
	_clear_events()
	_close_peer(p1)
	var promoted: bool = await _until(
		func(): return _nm.get_join_queue_size() == 0 and _nm.connected_peers.size() == CAP and _nm.connected_peers.has(third_id), 3000)
	_assert(promoted, "closing an admitted peer promotes the queued 3rd peer into the freed seat")
	_assert(_nm.get_join_queue_size() == 0, "the queue is empty after promotion (%d)" % _nm.get_join_queue_size())
	_assert(_nm.connected_peers.has(third_id), "the promoted peer is in connected_peers")
	_assert(_ev["promoted"].filter(func(pid): return int(pid) == third_id).size() == 1,
		"peer_queue_promoted fired once for the promoted peer")
	_assert(_ev["connected"].filter(func(pid): return int(pid) == third_id).size() == 1,
		"peer_connected fired once for the promoted peer")
	var left3: Array = admitted.filter(func(pid): return not _nm.connected_peers.has(int(pid)))
	var closed_p1_id: int = int(left3[0]) if not left3.is_empty() else -1
	var p2_id: int = int(admitted[0]) if int(admitted[1]) == closed_p1_id else int(admitted[1])
	_assert(_ev["disconnected"].size() == 1
			and _ev["disconnected"].has(closed_p1_id) and closed_p1_id != third_id,
		"peer_disconnected fired for the closed admitted peer only (%s)" % str(_ev["disconnected"]))
	_assert(_nm.connected_peers.size() == CAP, "live count is back at the cap (%d)" % _nm.connected_peers.size())
	_assert(p3.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED,
		"the promoted peer's socket stays connected")

	# ---- leg 4: queue timeout sends the named refusal ------------------------
	_clear_events()
	_nm.join_queue_timeout_ms = QUEUE_TIMEOUT_MS
	var p5: ENetMultiplayerPeer = _connect()
	var queued5: bool = await _until(func(): return _nm.get_join_queue_size() == 1, 3000)
	_assert(queued5, "a 5th peer that arrives with the session full is queued")
	if not queued5:
		return
	var fifth_id: int = int(_nm._join_queue[0])
	var t0: int = Time.get_ticks_msec()
	var refused5: bool = await _until(func(): return _ev["refused"].size() >= 1, 4000)
	var elapsed: int = Time.get_ticks_msec() - t0
	_assert(refused5 and _ev["refused"].size() == 1,
		"the queued 5th peer is refused when its deadline passes (%d refusals)" % _ev["refused"].size())
	var r5: Array = _ev["refused"][0] if _ev["refused"].size() > 0 else [0, "", false]
	_assert(int(r5[0]) == fifth_id and str(r5[1]) == FULL_REASON and bool(r5[2]) == true,
		"timeout refusal names '%s' with timed_out=true (got '%s', %s)" % [FULL_REASON, str(r5[1]), str(r5[2])])
	_assert(elapsed >= int(QUEUE_TIMEOUT_MS * 0.7) and elapsed < QUEUE_TIMEOUT_MS * 4 + 800,
		"the bounded wait lasted about the timeout (elapsed %d ms, timeout %d ms)" % [elapsed, QUEUE_TIMEOUT_MS])
	_assert(_nm.get_join_queue_size() == 0, "the timed-out peer left the queue (%d)" % _nm.get_join_queue_size())
	_assert(not _nm.connected_peers.has(fifth_id), "the timed-out peer is never admitted")
	_assert(not _ev["connected"].has(fifth_id), "peer_connected did NOT fire for the timed-out peer")
	_assert(not _ev["disconnected"].has(fifth_id), "peer_disconnected did NOT fire for the timed-out peer")
	_assert(not _ev["promoted"].has(fifth_id), "peer_queue_promoted did NOT fire for the timed-out peer")
	var gone5: bool = await _until(
		func(): return p5.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, 2000)
	_assert(gone5, "the timed-out peer's socket is disconnected after the 0.2 s refusal timer")
	for i in range(10):
		await process_frame
	_assert(not _ev["disconnected"].has(fifth_id),
		"after its disconnect the timed-out peer still never emits peer_disconnected")
	_assert(not _nm.multiplayer.get_peers().has(fifth_id),
		"the timed-out refused peer left SceneMultiplayer's peer set (no ghost target)")
	_nm.join_queue_timeout_ms = FLOW_TIMEOUT_MS

	# ---- leg 5: a waiter that closes its own socket leaves quietly ----------
	_clear_events()
	var p6: ENetMultiplayerPeer = _connect()
	var queued6: bool = await _until(func(): return _nm.get_join_queue_size() == 1, 3000)
	_assert(queued6, "a 6th peer is queued before closing its own socket")
	var sixth_id: int = int(_nm._join_queue[0]) if queued6 else -1
	_close_peer(p6)
	var queue_drained: bool = await _until(func(): return _nm.get_join_queue_size() == 0, 2000)
	_assert(queue_drained, "the queued peer that closed its socket leaves the queue (size %d)" % _nm.get_join_queue_size())
	for i in range(10):
		await process_frame
	_assert(not _ev["connected"].has(sixth_id) and not _ev["disconnected"].has(sixth_id),
		"a waiter that leaves before admission emits neither peer_connected nor peer_disconnected")
	_assert(_ev["refused"].is_empty(), "a waiter that leaves before the deadline is not refused")

	# ---- leg 5b: graceful close (harness churn path) promotes the waiter ----
	_clear_events()
	var p8: ENetMultiplayerPeer = _connect()
	var queued8: bool = await _until(func(): return _nm.get_join_queue_size() == 1, 3000)
	_assert(queued8, "an 8th peer is queued before the graceful-close handoff")
	var eighth_id: int = int(_nm._join_queue[0]) if queued8 else -1
	var handoff0: int = Time.get_ticks_msec()
	_graceful_close_peer(p3)
	var handoff_ok: bool = await _until(
		func(): return _nm.get_join_queue_size() == 0 and _nm.connected_peers.size() == CAP \
			and _nm.connected_peers.has(eighth_id) and not _nm.connected_peers.has(third_id), 1500)
	var handoff_ms: int = Time.get_ticks_msec() - handoff0
	_assert(handoff_ok, "a graceful close frees the seat and promotes the queued waiter (handoff %d ms)" % handoff_ms)
	_assert(handoff_ms < 1000,
		"the graceful-close handoff finished well before the %d ms queue timeout (took %d ms)" % [FLOW_TIMEOUT_MS, handoff_ms])
	_assert(_ev["refused"].is_empty(),
		"the graceful-close handoff refused nobody (%d refusals)" % _ev["refused"].size())
	_assert(_ev["promoted"].has(eighth_id), "peer_queue_promoted fired for the waiter admitted by the graceful close")
	_assert(_ev["disconnected"].has(third_id), "peer_disconnected fired for the gracefully closed peer")
	var p3_gone: bool = await _until(
		func(): return p3.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, 1000)
	_assert(p3_gone, "the gracefully closed socket reached DISCONNECTED (status %d)" % p3.get_connection_status())

	# ---- leg 5c: close and immediately reconnect hands the seat over --------
	_clear_events()
	var reconnect0: int = Time.get_ticks_msec()
	_graceful_close_peer(p2)
	var p9: ENetMultiplayerPeer = _connect()
	var handover_ok: bool = await _until(
		func(): return _nm.get_join_queue_size() == 0 and _nm.connected_peers.size() == CAP \
			and not _nm.connected_peers.has(p2_id) and p9 != null \
			and p9.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED, 1500)
	var reconnect_ms: int = Time.get_ticks_msec() - reconnect0
	var after_ids: Array = _nm.connected_peers.keys()
	after_ids.sort()
	var new_id: int = -1
	for raw_id in after_ids:
		if int(raw_id) != eighth_id:
			new_id = int(raw_id)
	_assert(handover_ok and new_id >= 0,
		"closing a peer and reconnecting right away hands the seat to the new peer (%d ms)" % reconnect_ms)
	_assert(reconnect_ms < 1000,
		"the close+reconnect handoff finished well before the %d ms queue timeout (took %d ms)" % [FLOW_TIMEOUT_MS, reconnect_ms])
	_assert(_ev["refused"].is_empty(),
		"the close+reconnect handoff refused nobody (%d refusals)" % _ev["refused"].size())
	_assert(new_id >= 0 and _ev["connected"].has(new_id),
		"peer_connected fired for the new peer that took the freed seat")
	var p2_gone: bool = await _until(
		func(): return p2.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, 1000)
	_assert(p2_gone, "the old peer's socket reached DISCONNECTED after the handoff (status %d)" % p2.get_connection_status())

	# ---- leg 6: stop_server clears the waiting queue -------------------------
	_clear_events()
	var p7: ENetMultiplayerPeer = _connect()
	var queued7: bool = await _until(func(): return _nm.get_join_queue_size() == 1, 3000)
	_assert(queued7, "a 7th peer is queued before stop_server")
	var seventh_id: int = int(_nm._join_queue[0]) if queued7 else -1
	_nm.stop_server()
	_assert(_nm.get_join_queue_size() == 0 and _nm._waiting_peers.is_empty(),
		"stop_server clears the join queue and waiting map (%d / %d)" % [
			_nm.get_join_queue_size(), _nm._waiting_peers.size()])
	_assert(not _nm.connected_peers.has(seventh_id) and not _ev["connected"].has(seventh_id),
		"the queued peer is not admitted by stop_server")


func _connect() -> ENetMultiplayerPeer:
	var p := ENetMultiplayerPeer.new()
	if p.create_client("127.0.0.1", PORT) == OK:
		_peers.append(p)
		return p
	return null


## Close a client socket and stop polling it (a closed ENetMultiplayerPeer
## prints an engine error if polled again).
func _close_peer(p: ENetMultiplayerPeer) -> void:
	p.close()
	var index: int = _peers.find(p)
	if index >= 0:
		_peers[index] = null


## Harness-style graceful close (nm_scale_client.gd): request an ENet
## disconnect and keep the peer in _peers so _until keeps polling it until
## the server acknowledges DISCONNECT (status becomes DISCONNECTED).
func _graceful_close_peer(p: ENetMultiplayerPeer) -> void:
	if p == null:
		return
	if p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and p.get_peer(1) != null:
		var ep: ENetPacketPeer = p.get_peer(1)
		ep.peer_disconnect()
	else:
		_close_peer(p)


func _until(cond: Callable, max_ms: int) -> bool:
	var deadline: int = Time.get_ticks_msec() + max_ms
	for _frame in range(200000):
		if cond.call():
			return true
		if Time.get_ticks_msec() >= deadline:
			return cond.call()
		await process_frame
		for p in _peers:
			if p != null and (p as ENetMultiplayerPeer).get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
				(p as ENetMultiplayerPeer).poll()
	return cond.call()


func _clear_events() -> void:
	for key in _ev.keys():
		(_ev[key] as Array).clear()


func _on_connected(pid: int) -> void:
	_ev["connected"].append(pid)


func _on_disconnected(pid: int) -> void:
	_ev["disconnected"].append(pid)


func _on_queued(pid: int) -> void:
	_ev["queued"].append(pid)


func _on_promoted(pid: int) -> void:
	_ev["promoted"].append(pid)


func _on_refused(pid: int, reason: String, timed_out: bool) -> void:
	_ev["refused"].append([pid, reason, timed_out])


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	print("=== NET JOIN QUEUE: %d passed / %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
