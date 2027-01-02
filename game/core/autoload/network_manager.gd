## NetworkManager - Handles multiplayer networking
## Manages client/server connections using ENet
extends Node
const CacheWrapper = preload("res://adapters/cache/cache_wrapper.gd")
const StateTreeScript = preload("res://core/frame/kv/state_tree.gd")

signal connected_to_server
signal connection_failed
signal peer_connected(peer_id: int)
signal peer_disconnected(peer_id: int)
signal server_started
signal server_stopped
signal world_state_received(tick: int, diff: Array)
signal full_state_sync_requested  # Client requested full resync due to hash divergence
signal full_state_sync_received(tick: int, scope_size: int)  # Client received full resync
## Join queue at the hard cap (scale round 4 item 2): a guest that arrives
## while the session is full waits in a bounded FIFO queue; the oldest waiter
## is promoted as soon as a seat frees, or refused by name on timeout.
signal peer_queued(peer_id: int)
signal peer_queue_promoted(peer_id: int)
signal peer_queue_refused(peer_id: int, reason: String, timed_out: bool)

# Firewall instance
var _firewall: AppFirewall

var DEFAULT_PORT: int = 10555
## THE PER-PROCESS ENet CEILING (mirrors GameConfig.Network.MAX_PLAYERS = 100).
## The server listens with REFUSAL_SLOTS on top so a peer past the cap is
## accepted at the socket, queued or refused by name in
## _on_server_peer_connected, never dropped silently by the engine.
var MAX_PLAYERS: int = 100
const REFUSAL_SLOTS: int = 8
## JOIN QUEUE AT THE CAP (scale round 4 item 2). A guest that arrives while
## connected_peers is at MAX_PLAYERS waits in a bounded FIFO queue
## (max_join_queue entries) until a seat frees (the oldest waiter is admitted
## through the same _admit_peer door), or until join_queue_timeout_ms passes
## and it gets the named refusal "server full (N players)". A guest that
## arrives with the queue already full gets the same named refusal at once.
const DEFAULT_JOIN_QUEUE_TIMEOUT_MS: int = 2000
var join_queue_timeout_ms: int = DEFAULT_JOIN_QUEUE_TIMEOUT_MS
var max_join_queue: int = REFUSAL_SLOTS
var _join_queue: Array = []  # waiting peer ids, oldest first
var _waiting_peers: Dictionary = {}  # peer_id -> {since, deadline, ip}
## Set while disconnect_all_peers is draining: no queue promotion may run
## between the maintenance RPC and the force-close timer.
var _close_all_pending: bool = false
## SERVER JOIN PACING. Godot's ENetMultiplayerPeer.poll() handles ONE ENet
## event per call and SceneTree polls it once per frame (~60/s at 60 fps), so
## a 100-seat join wave was handshaken at ~60 joins/s: the last guests waited
## 1.5-3.7 s for their first state packet even with the host tick at 5 ms.
## In server mode _process drains up to SERVER_POLL_BURST extra polls per
## frame (bounded: 9 events/frame = ~540 joins/s). That is the pacing: a
## burst is drained fast, but a single frame never handles more than
## 1 + SERVER_POLL_BURST transport events.
const SERVER_POLL_BURST: int = 8
const SERVER_IP: String = "127.0.0.1"

## Edge transport (shard mesh Phase 2). "enet" is the default UDP
## transport (byte-identical to before). "websocket" fronts the shard
## behind an L7 proxy (nginx) so browser clients and a sticky LB can
## reach it. Selected by EDGE_TRANSPORT (aliases: "ws", "wss").
const EDGE_TRANSPORT_ENET: String = "enet"
const EDGE_TRANSPORT_WEBSOCKET: String = "websocket"
var edge_transport: String = EDGE_TRANSPORT_ENET

## WASM-SAFE NETWORKING CONSTANTS
## Maximum packet size: 64KB (65536 bytes) to prevent heap spikes in browser WASM
const MAX_PACKET_SIZE: int = 65536
## Chunk header size overhead (type, chunk_id, total_chunks, sequence, flags)
const CHUNK_HEADER_SIZE: int = 32
## Maximum payload per chunk after header overhead
const MAX_CHUNK_PAYLOAD: int = MAX_PACKET_SIZE - CHUNK_HEADER_SIZE

## Chunked message types for reassembly
const CHUNK_TYPE_FULL_STATE = 0
const CHUNK_TYPE_DIFF = 1
const CHUNK_TYPE_CONTINUATION = 2
const CHUNK_TYPE_FINAL = 3

## Client-side reassembly buffer (pre-allocated to avoid unbounded growth)
const REASSEMBLY_BUFFER_SIZE: int = 1024 * 1024  # 1MB max per message

## Client-side outbound send buffer (pre-allocated ring buffer for WASM safety)
## Prevents unbounded queue growth when sending many messages (e.g., input updates)
const SEND_BUFFER_CAPACITY: int = 256  # Max queued messages
const SEND_BUFFER_MAX_BYTES: int = 1024 * 1024  # 1MB total buffer

enum ConnectionState {
	DISCONNECTED,
	CONNECTING,
	CONNECTED,
	SERVER
}

var connection_state: ConnectionState = ConnectionState.DISCONNECTED
var is_server: bool = false
var is_client: bool = false
var peer_id: int = 0
var connected_peers: Dictionary = {}
## Per-peer baseline for scoped broadcasts: peer_id -> {row path: row JSON
## string} of the last rows that peer was sent. Pruned on disconnect and on
## stop_server; empty while broadcast_world_state_scoped runs with delta=false.
var _aoi_baselines: Dictionary = {}

var _cache: CacheWrapper = CacheWrapper.new()
const _kv_prefix := "peer:"
const _kv_index := "peer:index"

# Client-side state tree for applying server diffs
var _client_state_tree: StateTreeScript = null
var _client_root_hash: PackedByteArray = PackedByteArray()

## Rows the client refused because their bytes would not decode (a corrupt or
## unknown wire form). A refused row is never applied: applying it would write a
## value the server never sent.
var _wire_rows_refused: int = 0

## CLIENT-SIDE REASSEMBLY STATE (WASM-safe: fixed-size, pre-allocated)
## Inbound chunk reassembly buffer - pre-allocated to prevent unbounded array growth
var _reassembly_buffer: Dictionary = {}
## Expected total chunks for current reassembly
var _reassembly_expected_chunks: int = 0
## Received chunk count
var _reassembly_received_count: int = 0
## Reassembly message ID (to handle out-of-order/overlapping messages)
var _reassembly_message_id: int = 0
## Accumulated payload bytes for reassembly
var _reassembly_accumulated: PackedByteArray = PackedByteArray()

## CLIENT-SIDE OUTBOUND SEND BUFFER (WASM-safe: fixed-size ring buffer)
## Pre-allocated array to prevent unbounded growth when queueing sends
var _send_buffer: Array = []
var _send_buffer_head: int = 0
var _send_buffer_tail: int = 0
var _send_buffer_size: int = 0
var _send_buffer_bytes: int = 0

func _log(level: String, message: String) -> void:
	var gl = get_node_or_null("/root/GameLog")
	if gl:
		gl.call(level, message)

func _ready() -> void:
	_log("info", "NetworkManager initialized")
	DEFAULT_PORT = GameConfig.Network.DEFAULT_PORT
	MAX_PLAYERS = GameConfig.Network.MAX_PLAYERS
	process_mode = Node.PROCESS_MODE_ALWAYS

	# Defer firewall initialization to avoid forward reference (AppFirewall is autoload #69, NetworkManager is #46)
	call_deferred("_init_firewall")

	_load_peer_mappings()

	# Initialize client-side state tree
	_client_state_tree = StateTreeScript.new()
	_client_root_hash = _client_state_tree.root_hash()

	# Edge transport (shard mesh Phase 2). Default enet keeps dev/CI
	# byte-identical; a mesh sets EDGE_TRANSPORT=websocket so an L7
	# proxy can front the shard.
	edge_transport = _resolve_edge_transport()

	# Auto-start server in headless/production mode
	var godot_port := int(OS.get_environment("GODOT_PORT")) if OS.has_environment("GODOT_PORT") else DEFAULT_PORT
	if OS.has_environment("START_MODE"):
		var mode := OS.get_environment("START_MODE")
		if mode in ["prod", "headless", "server"]:
			_auto_start_server(godot_port)


## Resolve EDGE_TRANSPORT from the env. Empty/unset -> enet (the
## single-node default). Unknown values fall back to enet with a warn
## rather than failing the boot.
func _resolve_edge_transport() -> String:
	if not OS.has_environment("EDGE_TRANSPORT"):
		return EDGE_TRANSPORT_ENET
	var raw := OS.get_environment("EDGE_TRANSPORT").strip_edges().to_lower()
	if raw == "" or raw == EDGE_TRANSPORT_ENET:
		return EDGE_TRANSPORT_ENET
	if raw == EDGE_TRANSPORT_WEBSOCKET or raw == "ws" or raw == "wss":
		return EDGE_TRANSPORT_WEBSOCKET
	_log("warn", "Unknown EDGE_TRANSPORT='%s'; falling back to enet" % raw)
	return EDGE_TRANSPORT_ENET


## Build the server-side MultiplayerPeer for the selected edge transport.
## Returns null on failure (the caller reports the honest error).
func _make_server_peer(port: int) -> MultiplayerPeer:
	if edge_transport == EDGE_TRANSPORT_WEBSOCKET:
		var ws := WebSocketMultiplayerPeer.new()
		if ws.create_server(port) != OK:
			return null
		return ws
	var enet := ENetMultiplayerPeer.new()
	if enet.create_server(port, MAX_PLAYERS + REFUSAL_SLOTS) != OK:
		return null
	return enet


func _init_firewall() -> void:
	# Late binding: resolve AppFirewall at runtime via scene tree
	var fw = get_node_or_null("/root/AppFirewall")
	if fw:
		# AppFirewall._init() takes no args; configure via its public API.
		if fw.has_method("configure"):
			fw.configure(
				GameConfig.Security.FIREWALL_BLOCK_DURATION,
				GameConfig.Security.FIREWALL_MAX_ATTEMPTS,
				GameConfig.Security.FIREWALL_MAX_CONNECTIONS_PER_IP
			)
		_firewall = fw
		_start_ban_sweep()
		_log("info", "NetworkManager: AppFirewall initialized via deferred call")
	else:
		_log("warn", "NetworkManager: AppFirewall not available (autoload order)")


func _auto_start_server(port: int) -> void:
	# Small delay to let other autoloads initialize
	await get_tree().create_timer(0.5).timeout
	if start_server(port):
		_log("info", "Auto-started server on port %d (START_MODE=%s)" % [port, OS.get_environment("START_MODE")])
		_boot_webhook_transport()
	else:
		_log("error", "Failed to auto-start server on port %d" % port)

## The payment webhook transport (game/core/economy/webhook_transport.gd)
## rides the server boot: it polls the webhook-bridge queue and feeds the
## premium provider board's door once per delivery. OFF unless the
## deployment env carries WEBHOOK_BRIDGE_URL -- clients and dev bots
## never poll.
func _boot_webhook_transport() -> void:
	var transport_script := load("res://core/economy/webhook_transport.gd")
	if transport_script == null or not transport_script.can_instantiate():
		_log("error", "Webhook transport could not load; the bridge queue runs unpolled until a reboot.")
		return
	if not OS.has_environment("WEBHOOK_BRIDGE_URL"):
		_log("info", "Webhook transport: no WEBHOOK_BRIDGE_URL in the env; OFF is the honest boot state (clients and dev bots never poll).")
		return
	var transport: Node = transport_script.new()
	transport.name = "WebhookTransport"
	add_child(transport)
	_log("info", "Webhook transport booted and polling WEBHOOK_BRIDGE_URL=%s" % OS.get_environment("WEBHOOK_BRIDGE_URL"))

func _process(_delta: float) -> void:
	match connection_state:
		ConnectionState.CONNECTED:
			_check_connection_health()
			_flush_send_buffer()
		ConnectionState.SERVER:
			# TickService drives the authoritative tick loop; NetworkManager
			# handles transport and drains extra transport polls (join pacing).
			_drain_server_polls()
			_expire_join_queue()
			_drain_join_queue()


## SERVER: drain up to SERVER_POLL_BURST extra transport polls per frame.
## SceneTree already polls once per frame; each ENetMultiplayerPeer.poll()
## handles one event, so without this a 100-client join wave (or churn
## reconnect cluster) is admitted at one peer per frame.
func _drain_server_polls() -> void:
	if not is_server or multiplayer.multiplayer_peer == null:
		return
	for i in range(SERVER_POLL_BURST):
		multiplayer.poll()


## ============================================================================
## WASM-SAFE CHUNKING & REASSEMBLY HELPERS
## ============================================================================

## ---------------------------------------------------------------------------
## WIRE BYTES. A tick row carries raw bytes: two 32-byte hashes and the value
## blob. JSON types a byte as a decimal NUMBER, so 32 bytes cost ~120 chars and
## the value blob ~3.5 chars per byte -- on 8 real state-tree rows (7803 B) the
## paths were 152 B, the hashes 2409 B and the values 5024 B. The wire form
## carries bytes as base64 (4 chars per 3 bytes) and the client decodes them
## back at the receive boundary, which is also where the rows become
## PackedByteArrays again: T3.apply_diff REFUSED the JSON number arrays, so a
## diff that crossed the wire never moved the client's tree. Paths stay
## verbatim -- interning them measured 2% of the payload, so a path table would
## be a second contract for a rounding error.
## ---------------------------------------------------------------------------

## One byte field -> its wire form: null stays null (a delete), empty bytes stay
## "" (which is not null), bytes become base64, anything else passes through.
static func bytes_to_wire(value: Variant) -> Variant:
	if value == null:
		return null
	if value is PackedByteArray:
		var bytes: PackedByteArray = value
		if bytes.is_empty():
			return ""
		return Marshalls.raw_to_base64(bytes)
	return value


## A wire byte field -> {ok, bytes}. `ok == false` means this client cannot
## decode the field, and the caller REFUSES the row instead of guessing.
static func wire_to_bytes(value: Variant) -> Dictionary:
	if value == null:
		return {"ok": true, "bytes": null}
	if value is PackedByteArray:
		return {"ok": true, "bytes": value}
	if value is Array:
		var packed := PackedByteArray()
		for item in value:
			packed.append(int(item))
		return {"ok": true, "bytes": packed}
	if value is String:
		var text: String = value
		if text == "":
			return {"ok": true, "bytes": PackedByteArray()}
		if text.begins_with("["):
			var legacy := PackedByteArray()
			var body: String = text.substr(1, text.length() - 2)
			for token in body.split(",", false):
				var piece: String = token.strip_edges()
				if piece.is_valid_int():
					legacy.append(int(piece))
			return {"ok": true, "bytes": legacy}
		var decoded: PackedByteArray = Marshalls.base64_to_raw(text)
		# A corrupt base64 string still decodes to something, so the round-trip
		# is the only honest check that the bytes are the bytes that were sent.
		if decoded.is_empty() or Marshalls.raw_to_base64(decoded) != text:
			return {"ok": false, "bytes": null}
		return {"ok": true, "bytes": decoded}
	return {"ok": false, "bytes": null}


## SERVER: put a world-state payload's byte fields in wire form. Rows that are
## not the four-slot T3 shape (the scoped broadcaster's {op, path, v} rows) pass
## through untouched.
static func encode_wire_payload(payload: Dictionary) -> Dictionary:
	var rows: Array = payload.get("diff", [])
	if rows.is_empty():
		return payload
	var encoded: Array = []
	encoded.resize(rows.size())
	for i in range(rows.size()):
		var row: Variant = rows[i]
		if not (row is Array) or (row as Array).size() < 4:
			encoded[i] = row
			continue
		var entry: Array = row
		encoded[i] = [entry[0], bytes_to_wire(entry[1]), bytes_to_wire(entry[2]), bytes_to_wire(entry[3])]
	var copy: Dictionary = payload.duplicate()
	copy["diff"] = encoded
	if payload.has("root_hash"):
		copy["root_hash"] = bytes_to_wire(payload["root_hash"])
	return copy


## CLIENT: the inverse. A row whose bytes will not decode is DROPPED and counted
## -- applying it would write a value the server never sent.
func decode_wire_payload(payload: Dictionary) -> Dictionary:
	var rows: Array = payload.get("diff", [])
	if rows.is_empty():
		return payload
	var decoded: Array = []
	var refused: int = 0
	for row in rows:
		if not (row is Array) or (row as Array).size() < 4:
			decoded.append(row)
			continue
		var entry: Array = row
		var old_b: Dictionary = wire_to_bytes(entry[1])
		var new_b: Dictionary = wire_to_bytes(entry[2])
		var val_b: Dictionary = wire_to_bytes(entry[3])
		if not (bool(old_b["ok"]) and bool(new_b["ok"]) and bool(val_b["ok"])):
			refused += 1
			continue
		decoded.append([str(entry[0]), old_b["bytes"], new_b["bytes"], val_b["bytes"]])
	if refused > 0:
		_wire_rows_refused += refused
		_log("warn", "Client refused %d wire row(s) whose bytes would not decode" % refused)
	var copy: Dictionary = payload.duplicate()
	copy["diff"] = decoded
	if payload.has("root_hash"):
		copy["root_hash"] = _root_hash_from_payload(payload["root_hash"])
	return copy


## Rows the client refused this session (a wire-form contract break).
func wire_rows_refused() -> int:
	return _wire_rows_refused


## Serializes a diff payload to bytes for size checking and chunking.
## Returns PackedByteArray of the serialized payload.
func _serialize_payload(payload: Dictionary) -> PackedByteArray:
	var bytes: PackedByteArray = JSON.stringify(payload).to_utf8_buffer()
	return bytes

## Estimates the network packet size for a payload (includes RPC overhead).
func _estimate_packet_size(payload: Dictionary) -> int:
	var serialized := _serialize_payload(payload)
	return serialized.size() + 64  # RPC framing overhead estimate

## Splits a large payload into chunks that fit within MAX_PACKET_SIZE.
## Returns an array of chunk payloads (each a Dictionary with chunk metadata).
## Serializes once; use `_chunk_serialized` directly to fan one serialization
## out to every peer of a broadcast.
func _chunk_payload(payload: Dictionary, chunk_type: int) -> Array:
	return _chunk_serialized(_serialize_payload(payload), chunk_type)

## Splits ALREADY-SERIALIZED payload bytes into chunks that fit in one packet.
## The single-packet chunk carries the serialized BYTES: the old form carried
## the Dictionary (after JSON-sizing it and throwing the bytes away), so the
## RPC layer re-encoded the whole Dictionary per peer on the wire.
func _chunk_serialized(serialized: PackedByteArray, chunk_type: int) -> Array:
	var total_size: int = serialized.size()

	if total_size <= MAX_CHUNK_PAYLOAD:
		# Fits in single packet - no chunking needed
		var single_chunk = {
			"type": chunk_type,
			"message_id": 0,
			"chunk_id": 0,
			"total_chunks": 1,
			"is_final": true,
			"payload_bytes": serialized
		}
		return [single_chunk]

	# Need to chunk
	var chunks: Array = []
	var message_id: int = _generate_message_id()
	var offset: int = 0
	var chunk_id: int = 0
	var total_chunks: int = ceil(total_size / MAX_CHUNK_PAYLOAD)

	while offset < total_size:
		var chunk_size: int = min(MAX_CHUNK_PAYLOAD, total_size - offset)
		var chunk_data: PackedByteArray = serialized.slice(offset, offset + chunk_size)

		var is_final: bool = (chunk_id == total_chunks - 1)
		var chunk_type_actual: int = CHUNK_TYPE_FULL_STATE if chunk_type == CHUNK_TYPE_FULL_STATE else CHUNK_TYPE_DIFF
		if chunk_id > 0:
			chunk_type_actual = CHUNK_TYPE_CONTINUATION
		if is_final:
			chunk_type_actual = CHUNK_TYPE_FINAL

		var chunk = {
			"type": chunk_type_actual,
			"message_id": message_id,
			"chunk_id": chunk_id,
			"total_chunks": total_chunks,
			"is_final": is_final,
			"payload_bytes": chunk_data
		}
		chunks.append(chunk)

		offset += chunk_size
		chunk_id += 1

	return chunks

## Generates a unique message ID for chunking tracking.
var _message_id_counter: int = 0
func _generate_message_id() -> int:
	_message_id_counter += 1
	if _message_id_counter > 2147483647:
		_message_id_counter = 1
	return _message_id_counter

## Reassembles chunks into the original payload.
## Returns the reassembled payload Dictionary or null if incomplete.
func _reassemble_chunks(chunk: Dictionary) -> Dictionary:
	var msg_id: int = chunk.get("message_id", 0)
	var chunk_id: int = chunk.get("chunk_id", 0)
	var total_chunks: int = chunk.get("total_chunks", 1)
	var is_final: bool = chunk.get("is_final", true)
	var payload_bytes: PackedByteArray = chunk.get("payload_bytes", PackedByteArray())

	# Handle single-chunk messages (no chunking)
	if total_chunks == 1:
		if payload_bytes.size() > 0:
			return _deserialize_payload(payload_bytes)
		return chunk.get("payload", {})

	# Multi-chunk reassembly
	if msg_id != _reassembly_message_id:
		# New message - reset reassembly state
		_reassembly_message_id = msg_id
		_reassembly_expected_chunks = total_chunks
		_reassembly_received_count = 0
		_reassembly_accumulated = PackedByteArray()
		_reassembly_buffer.clear()

	# Bounds check: prevent buffer overflow
	if _reassembly_accumulated.size() + payload_bytes.size() > REASSEMBLY_BUFFER_SIZE:
		_log("warn", "Reassembly buffer overflow, discarding message %d" % msg_id)
		_reassembly_buffer.clear()
		_reassembly_message_id = 0
		return {}

	# Store chunk
	_reassembly_buffer[chunk_id] = payload_bytes
	_reassembly_received_count += 1

	# Check if complete
	if _reassembly_received_count >= _reassembly_expected_chunks or is_final:
		# Reassemble in order
		var complete: PackedByteArray = PackedByteArray()
		for i in range(_reassembly_expected_chunks):
			if _reassembly_buffer.has(i):
				complete.append_array(_reassembly_buffer[i])
			else:
				_log("warn", "Missing chunk %d for message %d" % [i, msg_id])
				_reassembly_buffer.clear()
				_reassembly_message_id = 0
				return {}

		# Reset for next message
		_reassembly_buffer.clear()
		_reassembly_message_id = 0
		_reassembly_expected_chunks = 0
		_reassembly_received_count = 0
		_reassembly_accumulated = PackedByteArray()

		return _deserialize_payload(complete)

	return {}  # Still waiting for more chunks

## Deserializes payload bytes back to Dictionary.
func _deserialize_payload(bytes: PackedByteArray) -> Dictionary:
	var json_str: String = bytes.get_string_from_utf8()
	return JSON.parse_string(json_str)

## ============================================================================
## CLIENT-SIDE OUTBOUND SEND BUFFER HELPERS (WASM-safe)
## ============================================================================

## Initializes the send buffer (call on client connect).
func _init_send_buffer() -> void:
	_send_buffer = []
	_send_buffer.resize(SEND_BUFFER_CAPACITY)
	_send_buffer_head = 0
	_send_buffer_tail = 0
	_send_buffer_size = 0
	_send_buffer_bytes = 0

## Clears the send buffer (call on client disconnect).
func _clear_send_buffer() -> void:
	_send_buffer.clear()
	_send_buffer_head = 0
	_send_buffer_tail = 0
	_send_buffer_size = 0
	_send_buffer_bytes = 0

## Queues a message for sending (client-side).
## Returns true if queued, false if buffer full (backpressure).
func _queue_send(message: Dictionary) -> bool:
	if _send_buffer_size >= SEND_BUFFER_CAPACITY:
		_log("warn", "Send buffer full, dropping message (backpressure)")
		return false

	var msg_bytes: int = _estimate_packet_size(message)
	if _send_buffer_bytes + msg_bytes > SEND_BUFFER_MAX_BYTES:
		_log("warn", "Send buffer byte limit reached, dropping message")
		return false

	_send_buffer[_send_buffer_tail] = message
	_send_buffer_tail = (_send_buffer_tail + 1) % SEND_BUFFER_CAPACITY
	_send_buffer_size += 1
	_send_buffer_bytes += msg_bytes
	return true

## Flushes the send buffer by sending all queued messages.
## Call this periodically (e.g., in _process when connected).
func _flush_send_buffer() -> void:
	if not is_client or _send_buffer_size == 0:
		return

	while _send_buffer_size > 0:
		var message: Dictionary = _send_buffer[_send_buffer_head]
		_send_buffer[_send_buffer_head] = null
		_send_buffer_head = (_send_buffer_head + 1) % SEND_BUFFER_CAPACITY
		_send_buffer_size -= 1
		_send_buffer_bytes -= _estimate_packet_size(message)

		# Send via RPC to server (server is peer 1 in Godot multiplayer)
		if multiplayer.is_network_connected() and multiplayer.multiplayer_peer:
			# Use rpc for client->server messages
			rpc("_receive_client_message", message)

## Client-side RPC to send messages to server (input, actions, etc.)
## This is the client-facing API - queues message for batched sending.
func send_to_server(message: Dictionary) -> bool:
	if not is_client:
		return false
	return _queue_send(message)

## The peer that sent an any_peer RPC. Payload peer ids are data, never
## identity. get_remote_sender_id() is 0 on a local call_local invocation
## (the host calling its own handler), so that one case falls back to the
## payload id.
func _rpc_sender_peer_id(payload_peer_id: int = 1) -> int:
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id > 0:
		return sender_id
	return payload_peer_id

## Server-side RPC to receive client messages.
@rpc("any_peer", "call_local")
func _receive_client_message(message: Dictionary) -> void:
	if not is_server:
		return
	# Handle client message (input, actions, etc.)
	# Forward to appropriate service based on message type
	if message.has("type"):
		var msg_type: String = message["type"]
		var sender_peer: int = _rpc_sender_peer_id(int(message.get("peer_id", 1)))
		match msg_type:
			"input":
				# Input is simulated client-side; a server-side client-input
				# handler only exists if the manager grows one (issue #35: this
				# used to call a method that never existed and threw).
				if InputManager and InputManager.has_method("handle_client_input"):
					InputManager.handle_client_input(sender_peer, message.get("data", {}))
				else:
					_warn_unrouted("input")
			"action":
				if InteractionLayer and InteractionLayer.has_method("handle_client_action"):
					InteractionLayer.handle_client_action(sender_peer, message.get("data", {}))
				else:
					_warn_unrouted("action")
			"chat":
				_handle_client_chat(sender_peer, message.get("data", {}))
			"character_select":
				_handle_character_select(sender_peer, message.get("data", {}))
			_:
				_warn_unrouted(msg_type)


## Message types already warned about (one log line per type per process).
var _unrouted_warned: Dictionary = {}

## SERVER: a client message type with no live handler is warned once instead
## of called into the void (issue #35).
func _warn_unrouted(msg_type: String) -> void:
	if _unrouted_warned.has(msg_type):
		return
	_unrouted_warned[msg_type] = true
	_log("warn", "Client message type '%s' has no server handler (ignored)" % msg_type)


## SERVER: routes a client chat message into ChatService. The sender identity
## is DERIVED from the peer's associated character (the login mapping), never
## from the payload, so a client cannot speak as someone else. The channel
## resolves through ChatService.channel_by_name; an unknown channel falls
## back to SAY rather than inventing one.
func _handle_client_chat(peer_id: int, data: Dictionary) -> void:
	var sender_id := get_character_for_peer(peer_id)
	if sender_id == "":
		_log("warn", "Chat: peer %d has no associated character (message dropped)" % peer_id)
		return
	if not ChatService or not ChatService.has_method("send_message"):
		_warn_unrouted("chat")
		return
	var channel: int = 0
	if ChatService.has_method("channel_by_name"):
		var resolved := int(ChatService.channel_by_name(str(data.get("channel", "say"))))
		channel = resolved if resolved >= 0 else int(ChatService.channel_by_name("say"))
		if channel < 0:
			channel = 0
	ChatService.send_message(sender_id, channel, str(data.get("message", "")), str(data.get("target_id", "")))

## THE BAN DOOR. Every admission decision asks this function, so the ban
## ledger is consulted in ONE place. It returns "" for an admitted id and the
## reason to refuse otherwise, which means a caller cannot forget to check a
## boolean and cannot invent its own wording.
##
## A missing ledger REFUSES: a server that cannot read its ban book cannot
## judge a ban, and admitting on doubt is the whole defect this round closes.
func ban_refusal_for(id: String) -> String:
	if id == "":
		return "no character id"
	if _firewall == null:
		return "the ban ledger is unavailable"
	if not _firewall.is_banned(id):
		return ""
	var info: Dictionary = _firewall.get_ban_info(id)
	var why := str(info.get("reason", "")).strip_edges()
	return why if why != "" else "banned"

## Drop ONE peer with a named reason (the shared half of a kick and a ban).
func _drop_peer(peer_id: int, reason: String) -> void:
	_log("info", "Dropping peer %d: %s" % [peer_id, reason])
	if multiplayer.multiplayer_peer == null:
		return
	rpc_id(peer_id, "_receive_maintenance_disconnect", reason)
	var t := Timer.new()
	t.timeout.connect(func():
		if multiplayer.multiplayer_peer:
			multiplayer.multiplayer_peer.disconnect_peer(peer_id, true))
	t.one_shot = true
	t.wait_time = 0.2
	add_child(t)
	t.start()

## Drop every LIVE session that shares a ban with `id` -- the whole account,
## not just the character that earned it. Every peer of this process is in
## `connected_peers` (one table per shard), so this is the shard-wide half of
## a ban; a shard that boots later meets the same row at the door.
## Returns how many sessions were dropped.
func enforce_ban(id: String) -> int:
	if _firewall == null:
		return 0
	var key: String = _firewall.ban_key(id)
	var dropped := 0
	for peer_id in connected_peers.keys():
		var ch := get_character_for_peer(int(peer_id))
		if ch == "":
			continue
		if _firewall.ban_key(ch) != key:
			continue
		_drop_peer(int(peer_id), "You are banned: " + ban_refusal_for(ch))
		dropped += 1
	return dropped

## How often every shard re-reads the ledger for its LIVE sessions. A ban
## issued by ANOTHER process cannot reach this peer table directly, so this
## timer is the cross-process half of enforcement: within this many seconds a
## session banned elsewhere is dropped here too.
const BAN_SWEEP_SECONDS: float = 5.0

var _ban_sweep_timer: Timer

## Re-read the ledger for EVERY live session and drop the banned ones. Cheap:
## one in-memory lookup per connected peer. Returns how many were dropped.
func sweep_bans() -> int:
	if _firewall == null:
		return 0
	var dropped := 0
	for peer_id in connected_peers.keys():
		var ch := get_character_for_peer(int(peer_id))
		if ch == "":
			continue
		var why := ban_refusal_for(ch)
		if why == "":
			continue
		_drop_peer(int(peer_id), "You are banned: " + why)
		dropped += 1
	return dropped

func _start_ban_sweep() -> void:
	if _ban_sweep_timer != null:
		return
	_ban_sweep_timer = Timer.new()
	_ban_sweep_timer.wait_time = BAN_SWEEP_SECONDS
	_ban_sweep_timer.one_shot = false
	_ban_sweep_timer.timeout.connect(func() -> void: sweep_bans())
	add_child(_ban_sweep_timer)
	_ban_sweep_timer.start()

## Handles character selection from client.
## Kicks any existing session for the character (Edge Case B),
## builds seed receipt, and sends it to the client.
func _handle_character_select(peer_id: int, data: Dictionary) -> void:
	var character_id: String = data.get("character_id", "")
	if character_id == "":
		_log("warn", "Character select: missing character_id from peer %d" % peer_id)
		return

	_log("info", "Character select: peer %d selected character %s" % [peer_id, character_id])

	var ban_why := ban_refusal_for(character_id)
	if ban_why != "":
		_log("warn", "Character select: refusing %s from peer %d (%s)" % [character_id, peer_id, ban_why])
		rpc_id(peer_id, "_receive_seed_receipt_failed", "You are banned: " + ban_why)
		if multiplayer.multiplayer_peer:
			multiplayer.multiplayer_peer.disconnect_peer(peer_id, true)
		return

	if LoginService:
		var receipt: Resource = LoginService.on_character_selected(character_id, peer_id)
		if receipt:
			_send_seed_receipt(peer_id, character_id, receipt)
		else:
			# The refusal carries its CAUSE (LoginService names it), so a peer is
			# told the server has no signing key instead of a bare "failed".
			var why := "the server refused to build a seed receipt"
			if LoginService.seed_receipt_refusal != "":
				why = str(LoginService.seed_receipt_refusal)
			_log("error", "Character select: failed to build seed receipt for %s: %s" % [character_id, why])
			rpc_id(peer_id, "_receive_seed_receipt_failed", "Failed to build seed receipt: " + why)

## True when a peer is still admitted AND its transport can accept an RPC
## right now. A peer closing gracefully stays in connected_peers until its
## peer_disconnected signal arrives, but its ENet packet peer is already in the
## disconnect handshake (PEER_STATE_DISCONNECTING / 0 channels); sending to it
## logs "Unable to send packet on channel 0, max channels: 0". Callers skip
## that peer for the tick and leave its state alone until disconnect cleanup.
func _peer_can_receive(peer_id: int) -> bool:
	if not connected_peers.has(peer_id):
		return false
	var mp: MultiplayerPeer = multiplayer.multiplayer_peer
	if mp is ENetMultiplayerPeer:
		var packet_peer: ENetPacketPeer = (mp as ENetMultiplayerPeer).get_peer(peer_id)
		if packet_peer == null:
			return false
		return packet_peer.get_state() == ENetPacketPeer.STATE_CONNECTED
	return true

## SERVER: Send already-built chunks to one connected peer.
func _send_chunks_to_peer(peer_id: int, chunks: Array, receive_checked: bool = false) -> void:
	if not is_server:
		return
	if not receive_checked and not _peer_can_receive(peer_id):
		return
	for chunk in chunks:
		rpc_id(peer_id, "_receive_chunked_world_state", chunk)

## SERVER: Send chunked world state to a specific peer.
func _send_chunked_to_peer(peer_id: int, diff_payload: Dictionary, chunk_type: int) -> void:
	if not is_server:
		return
	if not _peer_can_receive(peer_id):
		return

	_send_chunks_to_peer(peer_id, _chunk_payload(encode_wire_payload(diff_payload), chunk_type))

## CLIENT: RPC to receive a chunked world state piece.
@rpc("reliable", "call_local")
func _receive_chunked_world_state(chunk: Dictionary) -> void:
	if not is_client:
		return

	var reassembled: Dictionary = _reassemble_chunks(chunk)
	if reassembled == null:
		return  # Still waiting for more chunks

	# Process the fully reassembled payload
	_process_reassembled_world_state(reassembled)


## SERVER FUNCTIONS

func start_server(port: int = DEFAULT_PORT) -> bool:
	if OS.has_feature("web"):
		_log("warn", "Cannot start server in web browser")
		return false
	if connection_state != ConnectionState.DISCONNECTED:
		_log("warn", "Cannot start server: already connected")
		return false
	# Fail fast at the ONE door where this process becomes a server. A server
	# that cannot read a ban is a server that admits banned players, so it
	# refuses to start rather than serve blind (T162-SYN-8KHHK, owner call).
	var ledger_why := ban_ledger_refusal()
	if ledger_why != "":
		_log("error", "Refusing to start the server: %s" % ledger_why)
		push_error("NetworkManager: refusing to start the server: %s" % ledger_why)
		return false

	var peer := _make_server_peer(port)
	if peer == null:
		_log("error", "Failed to start %s server on port %d" % [edge_transport, port])
		return false

	# Synmergia sends every RPC through NetworkManager.rpc_id(peer) (all
	# server<->client; there is no peer-to-peer relay). SceneMultiplayer's
	# server_relay defaults on and broadcasts ADD_PEER system packets to every
	# tracked peer on each join; under churn it writes to ENet peers already in
	# the disconnect handshake and floods "Unable to send packet on channel 0,
	# max channels: 0" engine errors. Direct server/client RPCs do not use the
	# relay, so keep it off for the server.
	multiplayer.server_relay = false
	multiplayer.multiplayer_peer = peer
	connection_state = ConnectionState.SERVER
	is_server = true

	peer.peer_connected.connect(_on_server_peer_connected)
	peer.peer_disconnected.connect(_on_server_peer_disconnected)

	# Connect seed receipt signal for server
	_connect_seed_receipt_signal()

	# TickService drives the authoritative tick loop via its own timer
	# NetworkManager only handles transport

	_log("info", "Server started on port %d (transport=%s)" % [port, edge_transport])
	server_started.emit()
	return true

## The ONE named refusal for a full server; carried by queue timeout and
## queue-full refusals (the scale harness gates on this exact phrase).
func _server_full_reason() -> String:
	return "server full (%d players)" % MAX_PLAYERS

## Waiting-queue position of a peer, 1 = oldest; -1 when not queued.
func get_join_queue_position(peer_id: int) -> int:
	var index: int = _join_queue.find(peer_id)
	if index < 0:
		return -1
	return index + 1

func get_join_queue_size() -> int:
	return _join_queue.size()

## Drop a peer from the waiting queue without admitting it.
func _remove_waiting_peer(id: int) -> void:
	_join_queue.erase(id)
	_waiting_peers.erase(id)

## One admission door for a free seat: used by _on_server_peer_connected and
## by queue promotion (_drain_join_queue), so both take the same path.
func _admit_peer(id: int, ip: String) -> void:
	_log("info", "Client connected: %d" % id)
	connected_peers[id] = {"joined": Time.get_ticks_msec(), "ip": ip}
	_firewall.register_connection("peer_%d" % id, ip)
	_persist_peer_mapping(id, "")
	peer_connected.emit(id)

	# Register client with TickService for diff emission
	if TickService:
		TickService.register_client(id)

## Send the named refusal RPC to a peer that was never admitted, emit the
## refusal signal, and disconnect it after 0.2 s so the RPC can arrive.
func _refuse_queued_peer(id: int, timed_out: bool) -> void:
	var full_reason: String = _server_full_reason()
	if timed_out:
		_log("warn", "Refusing peer %d after join queue timeout (%d ms): %s" % [
			id, join_queue_timeout_ms, full_reason])
	else:
		_log("warn", "Refusing peer %d: %s (join queue full)" % [id, full_reason])
	peer_queue_refused.emit(id, full_reason, timed_out)
	if multiplayer.multiplayer_peer != null:
		rpc_id(id, "_receive_maintenance_disconnect", full_reason)
	var t := Timer.new()
	t.one_shot = true
	t.wait_time = 0.2
	add_child(t)
	t.timeout.connect(_disconnect_overflow_peer.bind(id))
	t.timeout.connect(t.queue_free)
	t.start()

## SERVER: a waiter whose deadline passed gets the named refusal and leaves
## the queue. Runs every server frame from _process.
func _expire_join_queue() -> void:
	if _join_queue.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	for raw in _join_queue.duplicate():
		var id: int = int(raw)
		if not _waiting_peers.has(id):
			_join_queue.erase(id)
			continue
		var wait: Dictionary = _waiting_peers[id]
		if now >= int(wait.get("deadline", 0)):
			_remove_waiting_peer(id)
			_refuse_queued_peer(id, true)

## SERVER: seat reservation. While a seat is free, pop the oldest waiter and
## admit it through _admit_peer; expansion of a freed seat happens in
## _on_server_peer_disconnected. Expired waiters are refused first so a
## timeout is never turned into an admission.
func _drain_join_queue() -> void:
	if _join_queue.is_empty() or connected_peers.size() >= MAX_PLAYERS:
		return
	if _close_all_pending:
		return
	_expire_join_queue()
	while connected_peers.size() < MAX_PLAYERS and not _join_queue.is_empty():
		var id: int = int(_join_queue.pop_front())
		var wait: Dictionary = _waiting_peers.get(id, {})
		_waiting_peers.erase(id)
		if wait.is_empty():
			continue
		_log("info", "Promoting peer %d from join queue (waited %d ms)" % [
			id, Time.get_ticks_msec() - int(wait.get("since", 0))])
		_admit_peer(id, str(wait.get("ip", "unknown")))
		peer_queue_promoted.emit(id)

func _on_server_peer_connected(id: int) -> void:
	# Resolve the peer's remote address when the transport exposes it. The old
	# path used "peer_N" as the IP, so bans and per-IP limits never matched a
	# reconnecting client.
	var ip := _peer_remote_address(id)

	# Check firewall
	var fw_check := _firewall.can_connect(ip)
	if not fw_check.allowed:
		_log("warn", "Firewall blocked connection from %s: %s" % [ip, fw_check.reason])
		multiplayer.multiplayer_peer.disconnect_peer(id, true)
		return

	# THE TRANSPORT CEILING. The refusal slots let this peer reach the handler
	# so it waits in the bounded join queue, or is refused by name when the
	# queue is full; a silent engine drop is what this guard exists to stop.
	if connected_peers.size() >= MAX_PLAYERS:
		if _join_queue.size() < max_join_queue:
			var now: int = Time.get_ticks_msec()
			_join_queue.append(id)
			_waiting_peers[id] = {
				"since": now,
				"deadline": now + join_queue_timeout_ms,
				"ip": ip,
			}
			_log("info", "Queueing peer %d: %s, queue position %d, timeout %d ms" % [
				id, _server_full_reason(), _join_queue.size(), join_queue_timeout_ms])
			peer_queued.emit(id)
			return
		_refuse_queued_peer(id, false)
		return

	_admit_peer(id, ip)

## Finish a named overflow refusal: the peer was never in connected_peers.
## Use SceneMultiplayer.disconnect_peer(), not the raw ENet disconnect_peer(id,
## true): the force path erases the raw peer without emitting peer_disconnected,
## so SceneMultiplayer keeps the id in connected_peers and every later poll
## sends to the dead target ("Invalid target peer" engine errors). The
## SceneMultiplayer door drops the id from its peer set first, then queues a
## graceful ENet DISCONNECT that the next poll completes with the normal
## peer_disconnected signal. Skip when the peer already left on its own so the
## raw transport never gets a disconnect for an unknown id.
func _disconnect_overflow_peer(id: int) -> void:
	if not is_server or multiplayer.multiplayer_peer == null:
		return
	if connected_peers.has(id):
		return
	# SceneMultiplayer.get_peers() lists the ids it still tracks; when a peer
	# closed on its own, the ENet poll already removed it from that set (and
	# from the raw peer map) before this 0.2 s timer can fire. Skipping those
	# avoids a raw disconnect_peer() call for an unknown id.
	if not multiplayer.get_peers().has(id):
		return
	multiplayer.disconnect_peer(id)

func _on_server_peer_disconnected(id: int) -> void:
	# A waiter that closed before admission leaves the queue quietly: it was
	# never admitted, so no peer_disconnected, firewall or TickService cleanup.
	if _waiting_peers.has(id) or _join_queue.has(id):
		_remove_waiting_peer(id)
		_log("info", "Queued peer %d left before admission" % id)
		return
	# A peer refused from the queue (timeout or queue full) is disconnected
	# here by the 0.2 s timer; it was never in connected_peers, so it must not
	# emit peer_disconnected, touch the firewall registry, or free a seat.
	if not connected_peers.has(id):
		_log("info", "Refused peer %d disconnected" % id)
		return
	_log("info", "Client disconnected: %d" % id)
	# Cleanup firewall tracking
	var ip = connected_peers.get(id, {}).get("ip", "unknown")
	_firewall.unregister_connection("peer_%d" % id)
	_persist_peer_mapping(id, "")
	connected_peers.erase(id)
	_aoi_baselines.erase(id)
	peer_disconnected.emit(id)

	# Unregister client from TickService
	if TickService:
		TickService.unregister_client(id)

	# Seat reservation: the freed seat goes to the oldest waiting guest now.
	_drain_join_queue()

## SERVER TRANSPORT METHODS (called by TickService)

## Send a world state diff to a specific peer.
## Called by TickService._phase4_diff_emit() for each client in their AOI.
## Uses chunking to enforce MAX_PACKET_SIZE (64KB) for WASM safety.
func send_to_peer(peer_id: int, diff_payload: Dictionary) -> void:
	if not is_server:
		return
	if not connected_peers.has(peer_id):
		return
	# diff_payload contains: {"tick": int, "root_hash": PackedByteArray, "diff": Array, "lod_level": int}
	# Determine chunk type: full state (empty diff) or differential
	var chunk_type: int = CHUNK_TYPE_DIFF
	if diff_payload.get("diff", []).is_empty():
		chunk_type = CHUNK_TYPE_FULL_STATE
	_send_chunked_to_peer(peer_id, diff_payload, chunk_type)

## Broadcast a world state diff to all connected peers.
## Serializes the payload ONCE per call and fans the SAME chunks (the same
## bytes) out to every connected peer. Per-peer re-serialization inside
## `_chunk_payload` grew with the square of the client count: at 100 clients a
## tick spent most of its 50 ms budget re-encoding 100 copies of one snapshot.
## Returns {peers: int, bytes: int, chunks: int} for a caller that measures.
func broadcast_world_state(diff_payload: Dictionary) -> Dictionary:
	if not is_server:
		return {"peers": 0, "bytes": 0, "chunks": 0}
	var chunk_type: int = CHUNK_TYPE_DIFF
	if diff_payload.get("diff", []).is_empty():
		chunk_type = CHUNK_TYPE_FULL_STATE
	var serialized: PackedByteArray = _serialize_payload(encode_wire_payload(diff_payload))
	var chunks: Array = _chunk_serialized(serialized, chunk_type)
	var sent: int = 0
	for raw in connected_peers.keys():
		if not connected_peers.has(raw):
			continue
		_send_chunks_to_peer(int(raw), chunks)
		sent += 1
	return {"peers": sent, "bytes": serialized.size(), "chunks": chunks.size()}

## Broadcast a world state diff to all connected peers.
## Used for full-state sync on join or critical updates.
## Uses chunking to enforce MAX_PACKET_SIZE (64KB) for WASM safety.
func _broadcast_world_state(diff_payload: Dictionary) -> void:
	broadcast_world_state(diff_payload)

## Accepts a Vector3 or an [x, y, z] Array as a world position; null when the
## value is neither (no position known).
static func _aoi_vec3(raw: Variant) -> Variant:
	if raw is Vector3:
		return raw
	if raw is Array and raw.size() >= 3:
		return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
	return null

## Rows one peer can see in a scoped broadcast, in original payload order.
## A row whose path is not in row_anchors is GLOBAL and always visible. A
## peer_view of null or an aoi_radius <= 0 sees every row. An anchored row is
## visible when its distance to the peer view is <= aoi_radius (own and
## co-located rows are distance 0, so they stay visible).
func scoped_visible_rows(diff_payload: Dictionary, peer_view: Variant, row_anchors: Dictionary, aoi_radius: float) -> Array:
	var rows: Array = diff_payload.get("diff", [])
	var view: Variant = _aoi_vec3(peer_view)
	if view == null or aoi_radius <= 0.0:
		return rows.duplicate()
	var out: Array = []
	var view_v: Vector3 = view
	for row in rows:
		if not (row is Dictionary):
			out.append(row)
			continue
		var path: String = str(row.get("path", ""))
		if path == "" or not row_anchors.has(path):
			out.append(row)
			continue
		var anchor: Variant = _aoi_vec3(row_anchors.get(path))
		if anchor == null:
			out.append(row)
			continue
		if (anchor as Vector3).distance_to(view_v) <= aoi_radius:
			out.append(row)
	return out

## One tick of per-peer delta rows against that peer's baseline.
## prev_baseline is {path: row JSON string}. Returns
## {"diff": Array, "baseline": Dictionary}.
## - A visible row whose JSON differs from the baseline (or is new, or has no
##   path) is sent, in visible order; the baseline keeps its row JSON.
## - A baseline path no longer visible sends {"op": "del", "path": path}
##   (sorted) so the client drops rows that left its view.
## - Rows without a path are always sent and never stored in the baseline.
## Inputs are never mutated. row_json_cache (optional, filled by the caller)
## holds {path: row JSON} so a row shared by many peers is stringified once
## per tick instead of once per peer.
## Shared delta law over row indices. `rows` holds the payload row objects,
## `indices` the visible row indices in payload order, `paths[i]` the cached
## path ("" for pathless rows) and `jsons[i]` the cached JSON of row i.
## Unchanged peers return prev_baseline itself and allocate no Dictionary;
## inputs are never mutated and a changed peer rebuilds its baseline from the
## visible set.
static func _delta_rows_by_indices(prev_baseline: Dictionary, rows: Array, indices: PackedInt32Array, paths: PackedStringArray, jsons: PackedStringArray) -> Dictionary:
	var out: Array = []
	var prev_size: int = prev_baseline.size()
	var seen_paths: int = 0
	var changed: bool = false
	for raw_idx in indices:
		var i: int = int(raw_idx)
		var row: Variant = rows[i]
		var path: String = paths[i] if i < paths.size() else ""
		if not (row is Dictionary) or path == "":
			out.append(row)
			continue
		seen_paths += 1
		var row_json: String = jsons[i] if i < jsons.size() else JSON.stringify(row)
		if not prev_baseline.has(path):
			out.append(row)
			changed = true
		elif str(prev_baseline[path]) != row_json:
			out.append(row)
			changed = true
	# No path row changed or entered the view and the visible path count is
	# unchanged: baseline equals prev_baseline, so no del rows can exist.
	if not changed and prev_size == seen_paths:
		return {"diff": out, "baseline": prev_baseline}
	var baseline: Dictionary = {}
	for raw_idx in indices:
		var i: int = int(raw_idx)
		var path: String = paths[i] if i < paths.size() else ""
		if path != "":
			baseline[path] = jsons[i] if i < jsons.size() else JSON.stringify(rows[i])
	var removed: Array = []
	for raw_path in prev_baseline.keys():
		var path: String = str(raw_path)
		if not baseline.has(path):
			removed.append(path)
	removed.sort()
	for path in removed:
		out.append({"op": "del", "path": path})
	return {"diff": out, "baseline": baseline}


static func scoped_delta_rows(prev_baseline: Dictionary, visible_rows: Array, row_json_cache: Dictionary = {}) -> Dictionary:
	var n: int = visible_rows.size()
	var indices: PackedInt32Array = PackedInt32Array()
	indices.resize(n)
	var paths: PackedStringArray = PackedStringArray()
	paths.resize(n)
	var jsons: PackedStringArray = PackedStringArray()
	jsons.resize(n)
	var cache: Dictionary = row_json_cache
	for i in range(n):
		indices[i] = i
		var row: Variant = visible_rows[i]
		if row is Dictionary:
			var path: String = str(row.get("path", ""))
			paths[i] = path
			if path != "":
				if cache.has(path):
					jsons[i] = str(cache[path])
				else:
					var text: String = JSON.stringify(row)
					jsons[i] = text
					cache[path] = text
	return _delta_rows_by_indices(prev_baseline, visible_rows, indices, paths, jsons)

## JSON text for one scoped row; path rows are cached for the tick so a row
## shared by several peers is encoded once.
static func _scoped_row_json(row: Variant, cache: Dictionary) -> String:
	if row is Dictionary:
		var path: String = str(row.get("path", ""))
		if path != "":
			if cache.has(path):
				return str(cache[path])
			var text: String = JSON.stringify(row)
			cache[path] = text
			return text
	return JSON.stringify(row)

## Build the once-per-tick spatial index used by the scoped broadcast: resolve
## each row's anchor (if any) into flat coordinates and bucket anchored rows
## into square cells of side ~aoi_radius. A row without a path/anchor is global
## and kept in `globals`. cell_size is slightly larger than aoi_radius so a row
## within aoi_radius of any view is always in the view's cell or one of its 8
## neighbours.
## Returns {rows, anchored, ax, ay, az, cells, globals, cell_size}.
func _build_scoped_row_index(diff_rows: Array, row_anchors: Dictionary, aoi_radius: float) -> Dictionary:
	var row_count: int = diff_rows.size()
	var anchored: PackedByteArray = PackedByteArray()
	anchored.resize(row_count)
	var paths: PackedStringArray = PackedStringArray()
	paths.resize(row_count)
	var ax: PackedFloat64Array = PackedFloat64Array()
	var ay: PackedFloat64Array = PackedFloat64Array()
	var az: PackedFloat64Array = PackedFloat64Array()
	ax.resize(row_count)
	ay.resize(row_count)
	az.resize(row_count)
	var globals: PackedInt32Array = PackedInt32Array()
	var cells: Dictionary = {}
	var cell_size: float = maxf(aoi_radius, 0.000001) * 1.000001
	for i in range(row_count):
		var row: Variant = diff_rows[i]
		if row is Dictionary:
			var row_path: String = str(row.get("path", ""))
			paths[i] = row_path
			if row_path != "" and row_anchors.has(row_path):
				var anchor_raw: Variant = _aoi_vec3(row_anchors[row_path])
				if anchor_raw != null:
					var av: Vector3 = anchor_raw
					anchored[i] = 1
					ax[i] = av.x
					ay[i] = av.y
					az[i] = av.z
					if aoi_radius > 0.0:
						var key := Vector2i(int(floor(av.x / cell_size)), int(floor(av.z / cell_size)))
						if cells.has(key):
							var arr: PackedInt32Array = cells[key]
							arr.append(i)
							cells[key] = arr
						else:
							cells[key] = PackedInt32Array([i])
						continue
		# Pathless, unanchored or null-anchor rows are global.
		globals.append(i)
	var all_indices: PackedInt32Array = PackedInt32Array()
	all_indices.resize(row_count)
	for i in range(row_count):
		all_indices[i] = i
	return {
		"rows": diff_rows, "anchored": anchored, "paths": paths,
		"ax": ax, "ay": ay, "az": az,
		"cells": cells, "globals": globals, "all": all_indices,
		"cell_size": cell_size,
	}

## Visible row indices for one peer from a prebuilt spatial index, in payload
## order. A null view or aoi_radius <= 0 returns every row. Anchored rows are
## checked only from the view's 3x3 neighbour cells and then filtered by exact
## squared distance, so the result equals the brute-force scoped_visible_rows.
func _scoped_visible_indices(index: Dictionary, peer_view: Variant, aoi_radius: float) -> PackedInt32Array:
	var view_raw: Variant = _aoi_vec3(peer_view)
	if view_raw == null or aoi_radius <= 0.0:
		return index["all"]
	var anchored: PackedByteArray = index["anchored"]
	var ax: PackedFloat64Array = index["ax"]
	var ay: PackedFloat64Array = index["ay"]
	var az: PackedFloat64Array = index["az"]
	var cells: Dictionary = index["cells"]
	var globals: PackedInt32Array = index["globals"]
	var cell_size: float = float(index["cell_size"])
	var vv: Vector3 = view_raw
	var pcx: int = int(floor(vv.x / cell_size))
	var pcz: int = int(floor(vv.z / cell_size))
	var candidates: PackedInt32Array = PackedInt32Array()
	candidates.append_array(globals)
	for ox in range(-1, 2):
		for oz in range(-1, 2):
			var cell := Vector2i(pcx + ox, pcz + oz)
			if cells.has(cell):
				var arr: PackedInt32Array = cells[cell]
				candidates.append_array(arr)
	candidates.sort()
	var visible: PackedInt32Array = PackedInt32Array()
	var radius_sq: float = aoi_radius * aoi_radius
	for raw_idx in candidates:
		var i: int = int(raw_idx)
		if anchored[i] == 0:
			visible.append(i)
			continue
		var dx: float = ax[i] - vv.x
		var dy: float = ay[i] - vv.y
		var dz: float = az[i] - vv.z
		if dx * dx + dy * dy + dz * dz <= radius_sq:
			visible.append(i)
	return visible

## Visible rows for one peer from a prebuilt spatial index, in payload order.
## Kept for the AOI scope test and external callers; the broadcast loop uses
## _scoped_visible_indices directly to skip the per-peer row Array allocation.
func _scoped_visible_indexed(index: Dictionary, peer_view: Variant, aoi_radius: float) -> Array:
	var diff_rows: Array = index["rows"]
	var ids: PackedInt32Array = _scoped_visible_indices(index, peer_view, aoi_radius)
	var visible: Array = []
	for raw_idx in ids:
		visible.append(diff_rows[int(raw_idx)])
	return visible

## Per-peer AOI/diff scoped broadcast of one world snapshot.
##
## diff_payload has the same shape as broadcast_world_state: {"tick",
## "root_hash", "diff": Array, "lod_level"}. Each row may carry a world
## position through row_anchors[path]; a row without an anchor is global.
## peer_views maps peer_id -> Vector3 or [x, y, z] (a peer missing from
## peer_views falls back to every row, never to a blackout). A peer receives
## only the rows within aoi_radius of its view (plus every global row).
##
## With delta=true each peer's last-sent rows are kept in _aoi_baselines and
## only rows that changed or entered its view are sent, plus {"op": "del",
## "path": path} rows for rows that left its view; a peer with nothing new is
## skipped (no packet). A peer with no baseline yet (a join) gets its whole
## visible set. An is_full_sync payload bypasses delta and clears baselines.
## With delta=false every peer gets its full visible set each tick.
##
## Rows are sent through the existing chunk path (MAX_PACKET_SIZE) and the
## caller's payload and rows are never mutated. Returns
## {peers, bytes, chunks, rows, rows_full, peer_bytes_max, skipped, mode}:
## bytes is the total serialized payload bytes sent to all peers this tick.
## Time-budgeted slicing (scale round 7, T148-SYN-12RGA): optional trailing
## args budget_us and slice_state. budget_us <= 0 keeps the original full-pass
## behavior. With budget_us > 0 the call processes live peers in sorted order
## from slice_state.cursor, stops once budget_us has elapsed after at least
## one visited peer, and saves the next peer id and done flag in slice_state;
## the next call resumes there (if that peer left, it continues from the first
## live peer >= cursor, wrapping to the start). Only processed/skipped peers
## update their baselines; an unvisited peer keeps its old baseline and gets
## its normal delta next time it is visited. The caller's payload/rows are
## never mutated either way.
func broadcast_world_state_scoped(diff_payload: Dictionary, peer_views: Dictionary, row_anchors: Dictionary, aoi_radius: float, delta: bool = true, budget_us: int = 0, slice_state: Dictionary = {}) -> Dictionary:
	var mode: String = "aoi_delta" if delta else "aoi"
	var rows_full: int = (diff_payload.get("diff", []) as Array).size()
	var stats: Dictionary = {
		"peers": 0, "bytes": 0, "chunks": 0, "rows": 0,
		"rows_full": rows_full, "peer_bytes_max": 0, "skipped": 0, "mode": mode,
		"processed": 0, "deferred": 0, "slice_done": true, "cursor": 0
	}
	if not is_server:
		return stats
	# Drop baselines of peers that are gone (disconnect already prunes; this
	# also guards a missed signal and a stopped/restarted server).
	for raw in _aoi_baselines.keys():
		if not connected_peers.has(raw):
			_aoi_baselines.erase(raw)
	var full_sync: bool = bool(diff_payload.get("is_full_sync", false))
	var live: Array = connected_peers.keys()
	live.sort()
	var slice_enabled: bool = budget_us > 0
	var start_idx: int = 0
	var prior_done: bool = true
	if slice_enabled:
		var start_cursor: int = int(slice_state.get("cursor", 0))
		prior_done = bool(slice_state.get("done", true))
		if not prior_done and start_cursor > 0:
			start_idx = -1
			for k in range(live.size()):
				if int(live[k]) >= start_cursor:
					start_idx = k
					break
			if start_idx < 0:
				start_idx = 0
	elif not slice_state.is_empty():
		slice_state["cursor"] = 0
		slice_state["done"] = true
	var processed: int = 0
	var deferred_count: int = 0
	var next_cursor: int = 0
	var slice_done: bool = true
	var slice_t0: int = Time.get_ticks_usec()
	# Build the spatial row index ONCE per tick, then let each peer test only
	# rows in its 3x3 neighbour cells (plus global rows). This keeps the
	# per-tick cost near-linear in seats instead of peers x all rows (~90k
	# distance checks at 300 seats).
	var diff_rows: Array = diff_payload.get("diff", [])
	# A sliced pass keeps one payload snapshot over several ticks. Reuse the
	# spatial index, template string and row JSON caches while the same
	# payload/anchors objects are passed for the rest of that pass; a new pass
	# (prior_done) or a changed payload rebuilds them.
	var prep_cache: Dictionary = {}
	if slice_enabled and not slice_state.is_empty() and not prior_done:
		var stored_prep: Variant = slice_state.get("_prep", null)
		if stored_prep is Dictionary:
			var sc: Dictionary = stored_prep
			if is_same(sc.get("payload"), diff_payload) and is_same(sc.get("anchors"), row_anchors):
				prep_cache = sc
	var row_index: Dictionary
	var row_json_cache: Dictionary
	var del_json_cache: Dictionary
	var template_str: String = ""
	var marker: String = "\"diff\":[]"
	var marker_at: int = -1
	var splice_ok: bool = false
	var prefix: String = ""
	var suffix: String = ""
	if not prep_cache.is_empty():
		row_index = prep_cache["row_index"]
		row_json_cache = prep_cache["row_json_cache"]
		del_json_cache = prep_cache["del_json_cache"]
		template_str = str(prep_cache["template_str"])
		marker_at = int(prep_cache["marker_at"])
		splice_ok = bool(prep_cache["splice_ok"])
		prefix = str(prep_cache["prefix"])
		suffix = str(prep_cache["suffix"])
	else:
		row_index = _build_scoped_row_index(diff_rows, row_anchors, aoi_radius)
		# Encode each row ONCE per pass and splice the per-peer diff into one
		# template serialization: JSON.stringify of the whole dictionary per peer
		# (plus one stringify per row per peer) was the tick-cost bill.
		row_json_cache = {}
		del_json_cache = {}
		var template: Dictionary = diff_payload.duplicate()
		template["diff"] = []
		template_str = JSON.stringify(template)
		marker_at = template_str.find(marker)
		splice_ok = marker_at >= 0
		if splice_ok:
			prefix = template_str.substr(0, marker_at + marker.length() - 1)
			suffix = template_str.substr(marker_at + marker.length() - 1)
		if slice_enabled and not slice_state.is_empty():
			prep_cache = {
				"payload": diff_payload, "anchors": row_anchors,
				"row_index": row_index, "row_json_cache": row_json_cache,
				"del_json_cache": del_json_cache, "template_str": template_str,
				"marker_at": marker_at, "splice_ok": splice_ok,
				"prefix": prefix, "suffix": suffix,
			}
			slice_state["_prep"] = prep_cache
	# Encode each path row once per broadcast pass and keep its path in a flat
	# array: the per-peer delta scan then compares baseline strings directly
	# instead of re-reading row dictionaries and hashing a JSON cache.
	var diff_paths: PackedStringArray = row_index["paths"]
	var row_jsons: PackedStringArray
	if not prep_cache.is_empty() and prep_cache.has("row_jsons"):
		row_jsons = prep_cache["row_jsons"]
	else:
		row_jsons = PackedStringArray()
		row_jsons.resize(diff_rows.size())
		for i in range(diff_rows.size()):
			var row_v: Variant = diff_rows[i]
			if row_v is Dictionary:
				var p: String = diff_paths[i]
				if p != "" and row_json_cache.has(p):
					row_jsons[i] = str(row_json_cache[p])
				else:
					var jt: String = JSON.stringify(row_v)
					row_jsons[i] = jt
					if p != "":
						row_json_cache[p] = jt
			else:
				row_jsons[i] = ""
		if not prep_cache.is_empty():
			prep_cache["row_jsons"] = row_jsons
	# Cache the ENet server peer once; per-peer the receive check is one raw
	# peer lookup + state compare instead of repeated property lookups.
	var enet_server: ENetMultiplayerPeer = null
	var mp_peer: MultiplayerPeer = multiplayer.multiplayer_peer
	if mp_peer is ENetMultiplayerPeer:
		enet_server = mp_peer as ENetMultiplayerPeer
	for li in range(start_idx, live.size()):
		# Check the slice budget between peers (never mid-peer): a peer that
		# continued above (unchanged delta / disconnecting) still advances the
		# cursor and the budget check on the next iteration.
		if slice_enabled and li > start_idx and processed > 0 \
				and Time.get_ticks_usec() - slice_t0 >= budget_us:
			next_cursor = int(live[li])
			deferred_count = live.size() - li
			slice_done = false
			break
		var raw: Variant = live[li]
		if not connected_peers.has(raw):
			continue
		var peer_id: int = int(raw)
		processed += 1
		# Skip a peer whose ENet connection is already in the disconnect
		# handshake: it cannot take packets, and sending would log engine
		# noise. Its baseline stays untouched until peer_disconnected cleanup.
		if enet_server != null:
			var epeer: ENetPacketPeer = enet_server.get_peer(peer_id)
			if epeer == null or epeer.get_state() != ENetPacketPeer.STATE_CONNECTED:
				continue
		elif not _peer_can_receive(peer_id):
			continue
		var view: Variant = null
		if peer_views.has(peer_id):
			view = peer_views[peer_id]
		elif peer_views.has(raw):
			view = peer_views[raw]
		var visible_ids: PackedInt32Array = _scoped_visible_indices(row_index, view, aoi_radius)
		var outgoing: Array = []
		if delta and not full_sync:
			var prev: Dictionary = _aoi_baselines.get(peer_id, {})
			var step: Dictionary = _delta_rows_by_indices(prev, diff_rows, visible_ids, diff_paths, row_jsons)
			outgoing = step["diff"]
			_aoi_baselines[peer_id] = step["baseline"]
			if outgoing.is_empty():
				stats["skipped"] = int(stats["skipped"]) + 1
				continue
		else:
			for raw_vi in visible_ids:
				outgoing.append(diff_rows[int(raw_vi)])
			_aoi_baselines.erase(peer_id)
		var chunk_type: int = CHUNK_TYPE_DIFF if not outgoing.is_empty() else CHUNK_TYPE_FULL_STATE
		var serialized: PackedByteArray
		if splice_ok:
			var pieces: PackedStringArray = PackedStringArray()
			for row in outgoing:
				if row is Dictionary and str(row.get("op", "")) == "del" and row.has("path"):
					var del_path: String = str(row["path"])
					if not del_json_cache.has(del_path):
						del_json_cache[del_path] = JSON.stringify({"op": "del", "path": del_path})
					pieces.append(str(del_json_cache[del_path]))
				else:
					pieces.append(_scoped_row_json(row, row_json_cache))
			serialized = (prefix + ",".join(pieces) + suffix).to_utf8_buffer()
		else:
			var peer_payload: Dictionary = diff_payload.duplicate()
			peer_payload["diff"] = outgoing
			serialized = _serialize_payload(peer_payload)
		var chunks_sent: int = 1
		if serialized.size() <= MAX_CHUNK_PAYLOAD:
			# Single-packet fast path: send the one chunk dict directly instead
			# of allocating a chunks Array and looping _send_chunks_to_peer.
			rpc_id(peer_id, "_receive_chunked_world_state", {
				"type": chunk_type, "message_id": 0, "chunk_id": 0,
				"total_chunks": 1, "is_final": true,
				"payload_bytes": serialized,
			})
		else:
			var chunks: Array = _chunk_serialized(serialized, chunk_type)
			chunks_sent = chunks.size()
			# The ENet receive-state check ran at the top of this loop.
			_send_chunks_to_peer(peer_id, chunks, true)
		var size: int = serialized.size()
		stats["peers"] = int(stats["peers"]) + 1
		stats["bytes"] = int(stats["bytes"]) + size
		stats["chunks"] = int(stats["chunks"]) + chunks_sent
		stats["rows"] = int(stats["rows"]) + outgoing.size()
		if size > int(stats["peer_bytes_max"]):
			stats["peer_bytes_max"] = size
	stats["processed"] = processed
	stats["deferred"] = deferred_count
	stats["slice_done"] = slice_done
	stats["cursor"] = next_cursor
	if slice_enabled and not slice_state.is_empty():
		slice_state["cursor"] = next_cursor
		slice_state["done"] = slice_done
		if slice_done:
			slice_state.erase("_prep")
	return stats

## CLIENT FUNCTIONS

func connect_to_server(ip: String = SERVER_IP, port: int = DEFAULT_PORT) -> bool:
	if connection_state != ConnectionState.DISCONNECTED:
		_log("warn", "Cannot connect: already connected")
		return false

	connection_state = ConnectionState.CONNECTING

	# Web clients cannot open raw UDP sockets; a mesh that fronts shards
	# with an L7 proxy also speaks websocket for native clients. Both
	# route through the websocket client path.
	if OS.has_feature("web") or edge_transport == EDGE_TRANSPORT_WEBSOCKET:
		return _connect_websocket(ip, port)

	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(ip, port)

	if error != OK:
		_log("error", "Failed to create client: %s" % error)
		connection_state = ConnectionState.DISCONNECTED
		return false

	multiplayer.multiplayer_peer = peer
	is_client = true

	# Godot 4: connected_to_server / connection_failed /
	# server_disconnected live on the MultiplayerAPI, NOT on
	# ENetMultiplayerPeer (the old peer.connection_failed.connect here
	# crashed every client join attempt at runtime -- clients could
	# never connect). Guarded so repeated calls do not double-connect.
	if not multiplayer.connected_to_server.is_connected(_on_client_connected):
		multiplayer.connected_to_server.connect(_on_client_connected)
	if not multiplayer.connection_failed.is_connected(_on_client_connection_failed):
		multiplayer.connection_failed.connect(_on_client_connection_failed)
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)

	_log("info", "Connecting to server at %s:%d..." % [ip, port])
	return true

func _on_client_connected() -> void:
	connection_state = ConnectionState.CONNECTED
	peer_id = multiplayer.get_unique_id()
	_init_send_buffer()
	_log("info", "Connected to server! Peer ID: %d" % peer_id)
	connected_to_server.emit()

func _on_client_connection_failed() -> void:
	connection_state = ConnectionState.DISCONNECTED
	is_client = false
	_clear_send_buffer()
	_log("error", "Connection to server failed")
	connection_failed.emit()

func _on_server_disconnected() -> void:
	_log("warn", "Disconnected from server")
	disconnect_from_server()
	connection_failed.emit()

func disconnect_from_server() -> void:
	if is_client and multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null

	connection_state = ConnectionState.DISCONNECTED
	is_client = false
	peer_id = 0
	_clear_send_buffer()
	_log("info", "Disconnected from server")

## WEBSOCKET CLIENT (browser only)

## The page-configured server URL when it is a non-empty String, else the
## ip:port fallback. GDScript's `or` yields a bool, so the old
## "eval result OR fallback" line assigned a bool to the String and
## aborted every browser connect with a type error.
static func resolve_ws_url(configured: Variant, fallback: String) -> String:
	if configured is String and not (configured as String).strip_edges().is_empty():
		return (configured as String).strip_edges()
	return fallback

func _connect_websocket(ip: String, port: int) -> bool:
	var ws_url := "ws://%s:%d" % [ip, port]
	if OS.has_feature("web"):
		ws_url = resolve_ws_url(JavaScriptBridge.eval("window.SynmergiaConfig.serverUrl", true), ws_url)

	var peer := WebSocketMultiplayerPeer.new()
	var error := peer.create_client(ws_url)
	if error != OK:
		_log("error", "Failed to create WebSocket client: %s" % error)
		connection_state = ConnectionState.DISCONNECTED
		return false

	multiplayer.multiplayer_peer = peer
	is_client = true

	# WebSocketMultiplayerPeer uses Godot's high-level multiplayer API
	# Signals are handled by the multiplayer node itself
	multiplayer.connected_to_server.connect(_on_client_connected)
	multiplayer.connection_failed.connect(_on_client_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	_log("info", "Connecting via WebSocket to %s..." % ws_url)
	return true

## COMMON FUNCTIONS

func _check_connection_health() -> void:
	# Godot 4 API: is_server(). The Godot 3 is_network_server() does not
	# exist on SceneMultiplayer, so this raised a script error every frame
	# on every connected client.
	if not multiplayer.is_server():
		return

	# Check for timed out peers
	for peer_id in connected_peers:
		var peer_data = connected_peers[peer_id]
		var timeout_ms := 30000  # 30 seconds
		if Time.get_ticks_msec() - peer_data.get("last_heartbeat", 0) > timeout_ms:
			_log("warn", "Kicking inactive peer: %d" % peer_id)
			multiplayer.multiplayer_peer.disconnect_peer(peer_id, true)

func stop_server() -> void:
	if not is_server:
		return

	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null

	connection_state = ConnectionState.DISCONNECTED
	is_server = false
	connected_peers.clear()
	_aoi_baselines.clear()
	_join_queue.clear()
	_waiting_peers.clear()
	_close_all_pending = false

	_log("info", "Server stopped")
	server_stopped.emit()

## Disconnect all connected peers with a maintenance/reason message
## Called by ServerManager.invalidate_all_sessions() on manifest restore
func disconnect_all_peers(reason: String = "Server maintenance: world state restored") -> void:
	if not is_server:
		_log("warn", "disconnect_all_peers called but not running as server")
		return

	_log("info", "NetworkManager: Disconnecting all peers: %s" % reason)

	# Send maintenance disconnect RPC to all peers before closing (admitted
	# peers and waiting-queue guests alike).
	_close_all_pending = true
	for peer_id in connected_peers:
		if connected_peers.has(peer_id):
			rpc_id(peer_id, "_receive_maintenance_disconnect", reason)
	for peer_id in _join_queue.duplicate():
		rpc_id(int(peer_id), "_receive_maintenance_disconnect", reason)

	# Brief delay to let RPCs deliver, then force close
	var t = Timer.new()
	t.timeout.connect(_force_close_all_peers)
	t.one_shot = true
	t.wait_time = 0.5
	add_child(t)
	t.start()

@rpc("reliable", "call_local")
func _receive_maintenance_disconnect(reason: String) -> void:
	# Client receives this and should handle graceful disconnect
	_log("info", "Received maintenance disconnect: %s" % reason)
	if is_client:
		disconnect_from_server()

func _force_close_all_peers() -> void:
	if not is_server:
		return
	for peer_id in connected_peers:
		if multiplayer.multiplayer_peer:
			multiplayer.multiplayer_peer.disconnect_peer(peer_id, true)
	for peer_id in _join_queue.duplicate():
		if multiplayer.multiplayer_peer:
			multiplayer.multiplayer_peer.disconnect_peer(int(peer_id), true)
	connected_peers.clear()
	_join_queue.clear()
	_waiting_peers.clear()
	_close_all_pending = false
	_log("info", "NetworkManager: All peers force-disconnected")

func is_multiplayer_active() -> bool:
	return connection_state == ConnectionState.CONNECTED or connection_state == ConnectionState.SERVER

func get_connection_info() -> Dictionary:
	return {
		"state": ConnectionState.keys()[connection_state],
		"is_server": is_server,
		"is_client": is_client,
		"peer_id": peer_id,
		"connected_peers": connected_peers.size(),
		"join_queue": _join_queue.size(),
		"edge_transport": edge_transport
	}

## ============================================================================
## FIREWALL HELPERS
## ============================================================================

## Get the firewall instance for external use
func get_firewall() -> AppFirewall:
	return _firewall

## Block a player/IP (admin function)
func block_player(player_id: String, reason: String, duration_seconds: int) -> void:
	if _firewall:
		var ip = _player_ip_from_id(player_id)
		_firewall.block_ip(ip, reason, duration_seconds)
		_log("info", "Blocked %s for %d seconds: %s" % [player_id, duration_seconds, reason])

## Issue a permanent ban (admin function). The ban binds the ACCOUNT and drops
## every live session of it, so a player cannot keep playing until they happen
## to reconnect (the reconnect is refused by the same row at the door).
## Returns how many live sessions the ban dropped (0 when it could not be
## recorded at all), so a caller and a receipt both see the enforcement.
func ban_player(player_id: String, reason: String, banned_by: String = "system") -> int:
	if _firewall == null:
		_log("error", "ban_player: no ban ledger; refusing to pretend %s was banned" % player_id)
		return 0
	var ip = _player_ip_from_id(player_id)
	_firewall.bind_player_ip(player_id, ip)
	_firewall.issue_ban(player_id, reason, banned_by, -1)
	var dropped := enforce_ban(player_id)
	_log("info", "Permanently banned %s: %s (%d live session(s) dropped)" % [player_id, reason, dropped])
	return dropped

## "" when the ban ledger can hold a ban, else the named refusal. ONE reader:
## the server door and the ban doors all ask this, so a missing ledger can
## never be a default-allow anywhere.
func ban_ledger_refusal() -> String:
	if _firewall == null:
		return "no ban ledger (AppFirewall absent), so a ban could not be checked"
	if not _firewall.has_method("ledger_refusal"):
		return "the ban ledger has no readiness door (AppFirewall.ledger_refusal)"
	return str(_firewall.call("ledger_refusal"))


## Issue a TEMPORARY ban (admin function): the same account-keyed row and the
## same session drop a permanent ban gets, with an expiry. Returns how many
## live sessions it dropped (0 when it could not be recorded at all).
func temp_ban_player(player_id: String, duration_seconds: int, reason: String, banned_by: String = "system") -> int:
	if _firewall == null:
		_log("error", "temp_ban_player: no ban ledger; refusing to pretend %s was banned" % player_id)
		return 0
	if duration_seconds <= 0:
		_log("error", "temp_ban_player: %s refused a %ds duration (a temp ban needs a positive one)" % [player_id, duration_seconds])
		return 0
	var ip = _player_ip_from_id(player_id)
	_firewall.bind_player_ip(player_id, ip)
	_firewall.temp_ban_player(player_id, duration_seconds, reason)
	var dropped := enforce_ban(player_id)
	_log("info", "Temp-banned %s for %ds: %s (%d live session(s) dropped)" % [player_id, duration_seconds, reason, dropped])
	return dropped

## Flag an IP for suspicious activity
func flag_ip(ip: String, flag_type: String, count: int = 1) -> void:
	if _firewall:
		_firewall.flag_ip(ip, flag_type, count)

## Track a failed authentication attempt
func track_failed_attempt(ip: String) -> void:
	if _firewall:
		_firewall.track_failed_attempt(ip)

## Kick an existing session for a character (prevents double-join/hijacking)
## Returns true if a peer was found and disconnected
func kick_player_by_character_id(character_id: String, reason: String = "New session started") -> bool:
	if not is_server:
		_log("warn", "kick_player_by_character_id called but not running as server")
		return false

	var peer_id := _find_peer_for_character(character_id)
	if peer_id > 0:
		_log("info", "Kicking existing session for character %s (peer %d): %s" % [character_id, peer_id, reason])
		if multiplayer.multiplayer_peer:
			rpc_id(peer_id, "_receive_maintenance_disconnect", reason)
			# Brief delay to let RPC deliver, then force close
			var t = Timer.new()
			t.timeout.connect(func(): multiplayer.multiplayer_peer.disconnect_peer(peer_id, true))
			t.one_shot = true
			t.wait_time = 0.2
			add_child(t)
			t.start()
		return true
	return false

func _peer_remote_address(id: int) -> String:
	var mp = multiplayer.multiplayer_peer
	if mp and mp.has_method("get_peer"):
		var packet_peer = mp.get_peer(id)
		if packet_peer and packet_peer.has_method("get_remote_address"):
			var addr: String = str(packet_peer.get_remote_address())
			if addr != "":
				return addr
	return "peer_%d" % id

func _player_ip_from_id(player_id: String) -> String:
	# A player_id is a character id in the admin and anticheat ban paths.
	# Resolve the live peer for that character, then fall back to a peer-keyed
	# lookup for legacy callers that pass "peer_N".
	for peer_id in connected_peers:
		var peer_data: Dictionary = connected_peers[peer_id]
		if peer_data.get("player_id", "") == player_id:
			return peer_data.get("ip", "unknown")
	for peer_id in connected_peers:
		if "peer_%d" % peer_id == player_id:
			return connected_peers[peer_id].get("ip", "unknown")
	return "unknown"

func _load_peer_mappings() -> void:
	var peer_ids: Array = _cache.smembers(_kv_index)
	for pid in peer_ids:
		var key := _kv_prefix + str(pid)
		var player_id: String = _cache.get_kv(key)
		if player_id != null and player_id != "":
			connected_peers[pid] = {"player_id": player_id}

func _persist_peer_mapping(peer_id: int, player_id: String) -> void:
	var key := _kv_prefix + str(peer_id)
	if player_id == null or player_id == "":
		_cache.delete(key)
		_cache.srem(_kv_index, str(peer_id))
	else:
		_cache.set_kv(key, player_id)
		_cache.sadd(_kv_index, str(peer_id))

## CLIENT-SIDE STATE SYNC

## RPC called by server to send world state diff to client (legacy, non-chunked).
## Kept for backward compatibility with non-chunked peers.
## Applies the diff to the client's local state tree.
@rpc("reliable", "call_local")
func _receive_world_state(payload: Dictionary) -> void:
	if not is_client:
		return

	# Check if this is a chunked message (has chunk metadata)
	if payload.has("type") and payload.has("message_id"):
		# This is a chunk - delegate to chunked receiver
		_receive_chunked_world_state(payload)
		return

	_process_reassembled_world_state(payload)

## JSON carries a PackedByteArray as the string "[1, 2, 3, 4]", so a payload
## that crossed the JSON chunk wire arrives with the root hash as a String (or
## an Array). Coerce it back to bytes instead of failing the typed assignment.
func _root_hash_from_payload(raw: Variant) -> PackedByteArray:
	if raw is PackedByteArray:
		return raw
	if raw is Array:
		var out := PackedByteArray()
		for value in raw:
			out.append(int(value))
		return out
	if raw is String:
		var body: String = (raw as String).strip_edges()
		if body.begins_with("[") and body.ends_with("]"):
			body = body.substr(1, body.length() - 2)
			var out := PackedByteArray()
			for token in body.split(",", false):
				var piece: String = token.strip_edges()
				if piece.is_valid_int():
					out.append(int(piece))
			return out
		# The wire form is base64; a corrupt one decodes to something, so only
		# the round-trip proves the bytes are the bytes that were sent.
		if body != "":
			var decoded: PackedByteArray = Marshalls.base64_to_raw(body)
			if not decoded.is_empty() and Marshalls.raw_to_base64(decoded) == body:
				return decoded
		return PackedByteArray()
	return PackedByteArray()

## Processes a fully reassembled world state payload (chunked or legacy).
func _process_reassembled_world_state(payload: Dictionary) -> void:
	# The wire carries bytes as base64 (see encode_wire_payload); decode them
	# here, once, so every consumer below sees real PackedByteArrays.
	payload = decode_wire_payload(payload)
	var tick: int = int(payload.get("tick", 0))
	var root_hash: PackedByteArray = _root_hash_from_payload(payload.get("root_hash", PackedByteArray()))
	var diff: Array = payload.get("diff", [])
	var lod_level: int = payload.get("lod_level", 0)
	var is_full_sync: bool = payload.get("is_full_sync", false)

	if diff.is_empty():
		# Full state sync - reset client tree to server root
		_client_root_hash = root_hash
		_client_state_tree = StateTreeScript.new()
		_log("debug", "Client full state sync at tick %d" % tick)
	elif is_full_sync:
		# Server sent full scope snapshot (resync after hash divergence)
		# Rebuild local state tree from the full snapshot
		_client_state_tree.apply_full_snapshot(diff, root_hash)
		_client_root_hash = root_hash
		_log("info", "Client received full scope resync at tick %d (%d entries)" % [tick, diff.size()])
		full_state_sync_received.emit(tick, diff.size())
	else:
		# Apply differential update
		if _client_root_hash.size() > 0 and root_hash.size() > 0:
			var new_root = _client_state_tree.apply_diff(_client_root_hash, diff)
			if new_root.size() > 0:
				_client_root_hash = new_root
				_log("debug", "Client applied diff at tick %d, new root: %s" % [tick, new_root.hex_encode()])
			else:
				# Hash divergence detected - client root doesn't match server's expected old_root
				_log("error", "Client hash divergence at tick %d: local root %s != server expected %s" % [
					tick, _client_root_hash.hex_encode(), root_hash.hex_encode()])
				_request_full_state_sync()
		else:
			_log("warn", "Client missing root hash for diff at tick %d" % tick)

	world_state_received.emit(tick, diff)


## Client requests full state sync from server due to hash divergence.
func _request_full_state_sync() -> void:
	if not is_client:
		return

	_log("info", "Requesting full state sync from server due to hash divergence")
	full_state_sync_requested.emit()

	# Send request to server via RPC
	if multiplayer.is_network_connected() and multiplayer.multiplayer_peer:
		rpc_id(1, "_receive_full_sync_request", peer_id)


## Server RPC: receives client's full sync request.
@rpc("any_peer", "call_local")
func _receive_full_sync_request(requesting_peer_id: int) -> void:
	if not is_server:
		return
	# Use the RPC sender, not the argument a caller can set.
	var sender_peer: int = _rpc_sender_peer_id(requesting_peer_id)
	if not connected_peers.has(sender_peer):
		return

	_log("info", "Server received full sync request from peer %d" % sender_peer)

	# Delegate to TickService to send full scope snapshot
	if TickService:
		TickService.send_full_scope_sync(sender_peer)

## Get the client's local state tree (for reading predicted state)
func get_client_state_tree() -> StateTreeScript:
	return _client_state_tree

## Get the client's current root hash
func get_client_root_hash() -> PackedByteArray:
	return _client_root_hash

## Force full state resync (call after reconnection or manually)
func request_full_state_sync() -> void:
	if is_client:
		_request_full_state_sync()
	elif is_server:
		# Server can push full state to all clients
		if _client_state_tree:
			var full_root = _client_state_tree.root_hash()
			var payload = {
				"tick": 0,
				"root_hash": full_root,
				"diff": [],
				"lod_level": 0
			}
			_broadcast_world_state(payload)


## ============================================================================
## SEED RECEIPT NETWORK HANDLING
## ============================================================================

## Signal emitted when client receives and verifies a SeedReceipt
signal seed_receipt_received(character_id: String, receipt: Resource)

## Signal emitted when client fails to verify a SeedReceipt
signal seed_receipt_failed(reason: String)

## Server: sends the SeedReceipt to a specific peer after character select
func _send_seed_receipt(peer_id: int, character_id: String, receipt: Resource) -> void:
	if not is_server:
		return
	if not connected_peers.has(peer_id):
		return
	var bytes: PackedByteArray = receipt.to_bytes()
	rpc_id(peer_id, "_receive_seed_receipt", character_id, bytes)

## Client: RPC to receive the SeedReceipt from server
@rpc("reliable", "call_local")
func _receive_seed_receipt(character_id: String, receipt_bytes: PackedByteArray) -> void:
	if not is_client:
		return

	var SeedReceiptScript = preload("res://core/schemas/seed_receipt.gd")
	var receipt: Resource = SeedReceiptScript.from_bytes(receipt_bytes)

	# Get the server HMAC key (embedded in client at build time)
	var server_key := _get_client_server_key()
	if server_key.is_empty():
		_log("error", "SeedReceipt: Client server key not configured")
		seed_receipt_failed.emit("Client server key not configured")
		return

	# Verify the receipt
	if not receipt.verify(server_key):
		_log("error", "SeedReceipt: Verification failed for %s" % character_id)
		seed_receipt_failed.emit("Signature verification failed")
		return

	# Store the seeds for later state verification
	_store_client_seeds(character_id, receipt)

	_log("info", "SeedReceipt: Verified and stored for %s" % character_id)
	seed_receipt_received.emit(character_id, receipt)

## Client: RPC to receive seed receipt failure from server
@rpc("reliable", "call_local")
func _receive_seed_receipt_failed(reason: String) -> void:
	if not is_client:
		return
	_log("error", "SeedReceipt failed: %s" % reason)
	seed_receipt_failed.emit(reason)

## Gets the server HMAC key embedded in the client.
## In production, this would be a binary key shipped with the client.
## The key this client verifies a receipt against, or EMPTY when none is
## configured. Same two doors as the server (`Security.SERVER_HMAC_KEY`,
## then the `SYN_SERVER_HMAC_KEY` env secret), and the same rule: NO
## derived fallback. A client that invented a key would verify a receipt
## anyone could have forged with the same public constant.
func _get_client_server_key() -> PackedByteArray:
	var key_str := ""
	if GameConfig and GameConfig.has_method("get_server_hmac_key"):
		key_str = str(GameConfig.get_server_hmac_key())
	if key_str == "":
		key_str = OS.get_environment("SYN_SERVER_HMAC_KEY")
	var trimmed := key_str.strip_edges()
	if trimmed == "" or trimmed.length() % 2 != 0 or not trimmed.is_valid_hex_number():
		return PackedByteArray()
	return trimmed.hex_decode()

## Stores the verified seeds in client-side config for later use.
func _store_client_seeds(character_id: String, receipt: Resource) -> void:
	var config := ConfigFile.new()
	var err := config.load("user://client_seeds.cfg")
	if err != OK:
		config = ConfigFile.new()

	var section := "seeds_%s" % character_id
	config.set_value(section, "world_seed", receipt.world_seed.hex_encode())
	config.set_value(section, "shard_seed", receipt.shard_seed.hex_encode())
	config.set_value(section, "instance_seed", receipt.instance_seed.hex_encode())
	config.set_value(section, "player_seed", receipt.player_seed.hex_encode())
	config.set_value(section, "manifest_hash", receipt.manifest_hash.hex_encode())
	config.set_value(section, "issued_at", receipt.issued_at)
	config.save("user://client_seeds.cfg")

## Server: connects to LoginService seed_receipt_ready signal
func _connect_seed_receipt_signal() -> void:
	if not is_server:
		return
	if LoginService and not LoginService.seed_receipt_ready.is_connected(_on_seed_receipt_ready):
		LoginService.seed_receipt_ready.connect(_on_seed_receipt_ready)

func _on_seed_receipt_ready(character_id: String, receipt: Resource) -> void:
	# Find the peer for this character
	var peer_id := _find_peer_for_character(character_id)
	if peer_id > 0:
		_send_seed_receipt(peer_id, character_id, receipt)
	else:
		_log("warn", "SeedReceipt: No peer found for character %s" % character_id)

## Character associated with a peer ("" when the peer has not selected
## a character yet). Inverse of associate_peer_with_character; consumed
## by TickService's AOI diff emit to map clients onto state-tree owners.
func get_character_for_peer(peer_id: int) -> String:
	var data: Dictionary = connected_peers.get(peer_id, {})
	var player_id: Variant = data.get("player_id", "")
	return str(player_id) if player_id != null else ""

## Finds the peer ID associated with a character
func _find_peer_for_character(character_id: String) -> int:
	for peer_id in connected_peers:
		var peer_data: Dictionary = connected_peers[peer_id]
		if peer_data.has("player_id") and peer_data["player_id"] == character_id:
			return peer_id
	return -1

## Call this when a player's character is fully loaded to associate peer with character
func associate_peer_with_character(peer_id: int, character_id: String) -> void:
	if connected_peers.has(peer_id):
		connected_peers[peer_id]["player_id"] = character_id
		if _firewall:
			_firewall.bind_player_ip(character_id, connected_peers[peer_id].get("ip", "unknown"))
		_persist_peer_mapping(peer_id, character_id)

## Loads stored client seeds for a character (for state verification).
## Returns a Dictionary with seed data or empty dict if not found.
func get_client_seeds(character_id: String) -> Dictionary:
	var config := ConfigFile.new()
	var err := config.load("user://client_seeds.cfg")
	if err != OK:
		return {}

	var section := "seeds_%s" % character_id
	if not config.has_section(section):
		return {}

	return {
		"world_seed": config.get_value(section, "world_seed", "").hex_decode(),
		"shard_seed": config.get_value(section, "shard_seed", "").hex_decode(),
		"instance_seed": config.get_value(section, "instance_seed", "").hex_decode(),
		"player_seed": config.get_value(section, "player_seed", "").hex_decode(),
		"manifest_hash": config.get_value(section, "manifest_hash", "").hex_decode(),
		"issued_at": config.get_value(section, "issued_at", 0)
	}

## Verifies a state tree root hash against the stored world seed.
## Returns true if the hash matches the expected seed.
func verify_state_hash(root_hash: PackedByteArray, character_id: String) -> bool:
	var seeds := get_client_seeds(character_id)
	if seeds.is_empty():
		return false

	var expected_seed: PackedByteArray = seeds.get("world_seed", PackedByteArray())
	if expected_seed.is_empty():
		return false

	# The root hash should match the world seed (or be derived from it)
	# For now, direct comparison; can be extended with derivation logic
	return root_hash == expected_seed
