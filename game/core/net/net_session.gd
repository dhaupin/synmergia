## net_session.gd -- THE one door onto the wire.
##
## A first step, named as one. What exists here:
##   - one transport: `ENetMultiplayerPeer` (what the engine ships; no
##     dependency, no websocket shim), polled directly on loopback;
##   - one session concept: OFFLINE, HOSTING or JOINED. Offline is the whole
##     single-player game, untouched -- nothing here runs unless a session is
##     opened;
##   - one handshake with a version and a shared secret. A mismatch is a NAMED
##     refusal over the wire ("net refused: protocol version 2 ..."), never a
##     silent drop;
##   - one published state: agent id -> {p: Vector3, y: yaw, t: tick}, sent by
##     the host at `TICK_HZ`. A client keeps the last snapshot it heard.
##
## What does NOT exist, and must not be claimed: combat or loot authority,
## prediction, rollback, reconciliation, a lobby that hosts, or two machines.
## The gate drives two sessions in ONE process on loopback, which is the
## honest headless way to prove a transport and a proxy body.
##
## Nothing in the local path calls this class yet; `test_net_two_clients` does.
extends RefCounted
class_name NetSession

## A message shape change bumps this. The handshake compares it exactly.
const PROTOCOL_VERSION: int = 1
## Transform publishes per host second. A client interpolates between them.
const TICK_HZ: float = 20.0
const MAX_CLIENTS: int = 7
const DEFAULT_PORT: int = 10555
## Refusals all start with this, so a caller can tell a wire refusal from a
## local error without matching on prose.
const REFUSAL_PREFIX: String = "net refused: "

const MSG_HELLO: String = "hello"
const MSG_WELCOME: String = "welcome"
const MSG_REFUSED: String = "refused"
const MSG_STATE: String = "state"

enum Role { OFFLINE, HOSTING, JOINED }

signal joined(peer_id: int)
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal agents_updated(agents: Dictionary, tick: int)
signal refused(reason: String)

## What THIS side speaks. A test (or a future client build) may set it lower
## or higher to prove the handshake refuses rather than guessing.
var protocol_version: int = PROTOCOL_VERSION
var role: Role = Role.OFFLINE
## The last named refusal, or "" when the session has not been refused.
var last_error: String = ""
## Why the session went offline ("" while it lives).
var close_reason: String = ""

var _peer: ENetMultiplayerPeer = null
var _secret: String = ""
var _tick: int = 0
var _accum: float = 0.0
var _agents: Dictionary = {}
var _peers: Dictionary = {}
var _joined_ok: bool = false
var _awaiting_welcome: bool = false
var _rtt_ms: int = -1
var _handshake_started_ms: int = 0


func is_live() -> bool:
	return role != Role.OFFLINE and _peer != null


## Host a session. Returns {ok: bool, reason: String}; the reason is named.
func host(port: int = DEFAULT_PORT, secret: String = "") -> Dictionary:
	if is_live():
		return {"ok": false, "reason": "net refused: this session is already live"}
	var peer := ENetMultiplayerPeer.new()
	var err: int = peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		return {"ok": false, "reason": "net refused: cannot bind port %d (%s)" % [port, error_string(err)]}
	_peer = peer
	_secret = secret
	role = Role.HOSTING
	_tick = 0
	_accum = 0.0
	_peers.clear()
	_agents.clear()
	last_error = ""
	close_reason = ""
	return {"ok": true, "reason": ""}


## Join a session. Returns {ok: bool, reason: String} for the LOCAL side; a
## refusal from the host arrives later through `refused` and `last_error`.
func join(address: String = "127.0.0.1", port: int = DEFAULT_PORT, secret: String = "") -> Dictionary:
	if is_live():
		return {"ok": false, "reason": "net refused: this session is already live"}
	if address.strip_edges() == "":
		return {"ok": false, "reason": "net refused: join needs an address"}
	var peer := ENetMultiplayerPeer.new()
	var err: int = peer.create_client(address, port)
	if err != OK:
		return {"ok": false, "reason": "net refused: cannot reach %s:%d (%s)" % [address, port, error_string(err)]}
	_peer = peer
	_secret = secret
	role = Role.JOINED
	_joined_ok = false
	_awaiting_welcome = false
	last_error = ""
	close_reason = ""
	_handshake_started_ms = Time.get_ticks_msec()
	return {"ok": true, "reason": ""}


## The host's snapshot, published at TICK_HZ. Shape:
##   {entity_id: {p: Vector3, y: float}}  (t is stamped here)
func publish_agents(agents: Dictionary) -> void:
	if role != Role.HOSTING:
		return
	_agents = agents.duplicate(true)


## Drive the wire. `delta` advances the host's publish clock; a caller that
## only wants to service sockets may pass 0.
func poll(delta: float = 0.0) -> void:
	if _peer == null:
		return
	_peer.poll()
	_drain()
	if role == Role.JOINED and not _joined_ok and not _awaiting_welcome:
		if _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_awaiting_welcome = true
			_handshake_started_ms = Time.get_ticks_msec()
			_send_to(1, {"type": MSG_HELLO, "version": protocol_version, "secret": _secret})
	if role == Role.HOSTING:
		_reap_peers()
		_accum += delta
		var step: float = 1.0 / TICK_HZ
		while _accum >= step:
			_accum -= step
			_tick += 1
			_broadcast_state()


func status() -> Dictionary:
	var state := "offline"
	if role == Role.HOSTING:
		state = "hosting"
	elif role == Role.JOINED:
		state = "joined" if _joined_ok else "joining"
	return {
		"role": state,
		"joined": _joined_ok,
		"peer_id": _peer.get_unique_id() if _peer != null and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED else 0,
		"players": _peers.size(),
		"tick": _tick,
		"agents": _agents.size(),
		"rtt_ms": _rtt_ms,
		"last_error": last_error,
		"close_reason": close_reason,
	}


## The host's roster (client ids), for a caller that needs the count or names.
func peer_ids() -> Array:
	var ids: Array = _peers.keys()
	ids.sort()
	return ids


## The last snapshot this side holds: the host's published one, or the
## client's last received one.
func agents() -> Dictionary:
	return _agents


func agent_position(entity_id: String) -> Vector3:
	var rec: Variant = _agents.get(entity_id)
	if rec is Dictionary:
		return rec.get("p", Vector3.ZERO)
	return Vector3.ZERO


func close(reason: String = "closed by caller") -> void:
	if _peer != null:
		_peer.close()
		_peer = null
	role = Role.OFFLINE
	_joined_ok = false
	_awaiting_welcome = false
	_peers.clear()
	close_reason = reason


# --- the wire ------------------------------------------------------------

func _send_to(peer_id: int, message: Dictionary) -> void:
	if _peer == null:
		return
	_peer.set_target_peer(peer_id)
	_peer.put_packet(var_to_bytes(message))


func _reap_peers() -> void:
	if _peer == null:
		return
	for id in _peers.keys():
		var p: ENetPacketPeer = _peer.get_peer(id)
		if p == null or p.get_state() != ENetPacketPeer.STATE_CONNECTED:
			_peers.erase(id)
			peer_left.emit(id)


func _broadcast_state() -> void:
	if _peer == null or _peers.is_empty():
		return
	var payload := {"type": MSG_STATE, "tick": _tick, "agents": _agents}
	# One packet per accepted peer. The engine's broadcast target is a
	# SceneMultiplayer convention; on a raw packet peer the id is explicit, and
	# naming each recipient also keeps a refused peer from ever hearing state.
	for id in _peers.keys():
		_send_to(int(id), payload)


func _drain() -> void:
	if _peer == null:
		return
	while _peer.get_available_packet_count() > 0:
		var from: int = _peer.get_packet_peer()
		var bytes: PackedByteArray = _peer.get_packet()
		if bytes.is_empty():
			continue
		var message: Variant = bytes_to_var(bytes)
		if not (message is Dictionary):
			# A packet this protocol does not speak. Named, not swallowed.
			if role == Role.HOSTING:
				_send_to(from, {"type": MSG_REFUSED,
					"reason": REFUSAL_PREFIX + "unreadable handshake from peer %d" % from})
			continue
		_handle_message(from, message)


func _handle_message(from: int, message: Dictionary) -> void:
	var kind: String = str(message.get("type", ""))
	if role == Role.HOSTING:
		_handle_host_message(from, kind, message)
	elif role == Role.JOINED:
		_handle_client_message(kind, message)
	else:
		return


func _handle_host_message(from: int, kind: String, message: Dictionary) -> void:
	if kind != MSG_HELLO:
		# Before a handshake nothing else is allowed through.
		if not _peers.has(from):
			_send_to(from, {"type": MSG_REFUSED,
				"reason": REFUSAL_PREFIX + "expected hello from peer %d, got '%s'" % [from, kind]})
		return
	var version: int = int(message.get("version", -1))
	if version != protocol_version:
		_refuse(from, "protocol version %d (this session speaks %d)" % [version, protocol_version])
		return
	var secret: String = str(message.get("secret", ""))
	if secret != _secret:
		_refuse(from, "wrong secret")
		return
	_peers[from] = true
	_send_to(from, {"type": MSG_WELCOME, "peer_id": from, "tick": _tick,
		"version": protocol_version})
	peer_joined.emit(from)


func _refuse(peer_id: int, why: String) -> void:
	var reason: String = REFUSAL_PREFIX + why
	_send_to(peer_id, {"type": MSG_REFUSED, "reason": reason})
	last_error = reason
	# The host keeps its own world; it only stops speaking to this peer.
	_peers.erase(peer_id)
	peer_left.emit(peer_id)


func _handle_client_message(kind: String, message: Dictionary) -> void:
	if kind == MSG_REFUSED:
		last_error = str(message.get("reason", REFUSAL_PREFIX + "refused without a reason"))
		role = Role.OFFLINE
		_joined_ok = false
		_awaiting_welcome = false
		if _peer != null:
			_peer.close()
			_peer = null
		refused.emit(last_error)
		return
	if kind == MSG_WELCOME:
		if int(message.get("version", -1)) != protocol_version:
			last_error = REFUSAL_PREFIX + "welcome carries protocol version %s" % str(message.get("version", "?"))
			return
		_joined_ok = true
		_awaiting_welcome = false
		_rtt_ms = Time.get_ticks_msec() - _handshake_started_ms
		_tick = int(message.get("tick", 0))
		joined.emit(_peer.get_unique_id() if _peer != null else 0)
		return
	if kind == MSG_STATE:
		_tick = int(message.get("tick", 0))
		var incoming: Variant = message.get("agents", {})
		_agents = incoming.duplicate(true) if incoming is Dictionary else {}
		agents_updated.emit(_agents, _tick)
