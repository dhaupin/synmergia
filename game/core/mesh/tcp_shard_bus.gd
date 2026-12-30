## TcpShardBus - cross-process shard transport over the mesh-broker TCP sidecar.
##
## The mailbox protocol is a line-delimited JSON TCP session with the broker
## (srv/mesh-broker/main.py):
##   hello / sub / unsub / pub, one JSON object per line.
## The broker fans a publish out to every OTHER connection subscribed to the
## topic; incoming lines are {"topic": t, "message": m} and land in per-topic
## inbox arrays until poll(topic) drains them.
##
## Env: MESH_BROKER_HOST (default 127.0.0.1), MESH_BROKER_PORT (default 8095).
## open() connects and fails honestly (non-zero, unhealthy) when no broker
## answers. publish() returns 1 when the line was written to the socket and 0
## on transport failure (the broker protocol has no per-publish ack).
extends "res://core/mesh/shard_bus.gd"

const CONNECT_TIMEOUT_MS: int = 2000
const RX_BUFFER_MAX_BYTES: int = 8 * 1024 * 1024
## Round 11 (T157-SYN-ZPJ83): writes use a user-space FIFO flushed with
## non-blocking put_partial_data. StreamPeer.put_data() can spin/wait when a
## full TCP send buffer meets a busy broker (40-110 ms publish stalls in the
## 30 min soak); queueing the line here keeps the publish phase a memcpy.
const TX_BUFFER_MAX_BYTES: int = 8 * 1024 * 1024
## Stop starting new coordinator publish batches above this much queued TX
## so the FIFO never overflows into dropped messages (lossless backpressure).
const TX_BACKPRESSURE_BYTES: int = TX_BUFFER_MAX_BYTES / 2

var _peer: StreamPeerTCP = null
var _healthy: bool = false
var _rx_buf: PackedByteArray = PackedByteArray()
var _tx_buf: PackedByteArray = PackedByteArray()
var _tx_offset: int = 0
var _tx_pending_max: int = 0
var _inbox: Dictionary = {}  # topic -> Array of messages
## Debug timings of the last _read_available() call (T146-SYN-EZ9TX): split
## socket I/O from line parsing so a slow coordinator tick can be attributed.
var _poll_io_last_us: int = 0
var _poll_parse_last_us: int = 0
var _poll_lines_last: int = 0
var _poll_bytes_last: int = 0
var _poll_io_max_us: int = 0
var _poll_parse_max_us: int = 0
var _poll_lines_max: int = 0
var _poll_bytes_max: int = 0
## T151-SYN-16B6T round 10: budgeted poll telemetry. When poll(topic,
## budget_us) stops with complete lines still in _rx_buf, deferred_bytes is
## the unparsed suffix kept for the next poll. deferred_bytes_max is the high
## water mark over the connection.
var _poll_budget_stopped_last: bool = false
var _poll_deferred_bytes_last: int = 0
var _poll_deferred_bytes_max: int = 0

func get_poll_debug() -> Dictionary:
	return {
		"io_us": _poll_io_last_us,
		"parse_us": _poll_parse_last_us,
		"lines": _poll_lines_last,
		"bytes": _poll_bytes_last,
		"io_max_us": _poll_io_max_us,
		"parse_max_us": _poll_parse_max_us,
		"lines_max": _poll_lines_max,
		"bytes_max": _poll_bytes_max,
		"budget_stopped": _poll_budget_stopped_last,
		"deferred_bytes": _poll_deferred_bytes_last,
		"deferred_bytes_max": _poll_deferred_bytes_max,
		"tx_pending_bytes": _tx_buf.size() - _tx_offset,
		"tx_pending_max": _tx_pending_max,
	}

func get_id() -> String:
	return "tcp"

func get_display_name() -> String:
	return "TCP mesh broker bus"

func open(config: Dictionary) -> int:
	var host: String = str(config.get("host", OS.get_environment("MESH_BROKER_HOST"))).strip_edges()
	if host.is_empty():
		host = "127.0.0.1"
	var port_raw: String = str(config.get("port", OS.get_environment("MESH_BROKER_PORT"))).strip_edges()
	var port: int = int(port_raw) if port_raw != "" else 8095
	_rx_buf = PackedByteArray()
	_inbox = {}
	_healthy = false
	_tx_buf = PackedByteArray()
	_tx_offset = 0
	_peer = StreamPeerTCP.new()
	if _peer.connect_to_host(host, port) != OK:
		_peer = null
		return 1
	var deadline: int = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		_peer.poll()
		var status: int = _peer.get_status()
		if status == StreamPeerTCP.STATUS_CONNECTED:
			_peer.set_no_delay(true)
			_healthy = true
			break
		if status == StreamPeerTCP.STATUS_ERROR or status == StreamPeerTCP.STATUS_NONE:
			break
		OS.delay_msec(1)
	if not _healthy:
		_peer = null
		return 1
	if not _self_id.is_empty():
		_send_line({"op": "hello", "id": _self_id})
	return 0

func tx_backpressure() -> bool:
	return _tx_buf.size() - _tx_offset >= TX_BACKPRESSURE_BYTES

func tx_pending_bytes() -> int:
	return _tx_buf.size() - _tx_offset

## Flush queued TX until it falls to low_water_bytes or max_ms elapses.
## Used for lossless exit flush / backpressure waits, never in a tick body.
func wait_tx_drain(max_ms: int = 1000, low_water_bytes: int = 0) -> int:
	var deadline: int = Time.get_ticks_msec() + maxi(1, max_ms)
	while _peer != null and _peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		_peer.poll()
		_flush_tx()
		var pending: int = _tx_buf.size() - _tx_offset
		if pending <= low_water_bytes:
			return pending
		if Time.get_ticks_msec() >= deadline:
			return pending
		OS.delay_msec(1)
	return _tx_buf.size() - _tx_offset

func close() -> void:
	if _peer != null:
		if _peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if _tx_buf.size() - _tx_offset > 0:
				wait_tx_drain(2000, 0)
			_peer.disconnect_from_host()
		_peer = null
	_healthy = false
	_rx_buf = PackedByteArray()
	_tx_buf = PackedByteArray()
	_tx_offset = 0
	_inbox = {}

func healthy() -> bool:
	if _peer == null:
		return false
	if _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_healthy = false
		return false
	return _healthy

func set_self_id(id: String) -> void:
	_self_id = id
	if healthy():
		_send_line({"op": "hello", "id": _self_id})

func subscribe(topic: String) -> void:
	if healthy():
		_send_line({"op": "sub", "topic": topic})

func unsubscribe(topic: String) -> void:
	if healthy():
		_send_line({"op": "unsub", "topic": topic})

func publish(topic: String, message: Variant) -> int:
	if not healthy():
		return 0
	if not _send_line({"op": "pub", "topic": topic, "message": message}):
		return 0
	_peer.poll()
	return 1

func poll(topic: String, budget_us: int = 0) -> Array:
	if _peer == null:
		return []
	_flush_tx()
	_read_available(budget_us)
	return _take_inbox(topic)

## Drain several topics after ONE socket read/parse budget. The coordinator
## uses this for mesh mail plus route traffic so one tick pays one poll/syscall
## and one line-parser pass instead of two. Topics are drained independently
## in FIFO order; a topic larger than MAX_DRAIN keeps its tail for the next
## call. Returns {topic: Array}.
func poll_many(topics: Array, budget_us: int = 0) -> Dictionary:
	var out: Dictionary = {}
	if _peer == null:
		for topic in topics:
			out[str(topic)] = []
		return out
	_flush_tx()
	_read_available(budget_us)
	for topic in topics:
		out[str(topic)] = _take_inbox(str(topic))
	return out

func _take_inbox(topic: String) -> Array:
	var box: Array = _inbox.get(topic, [])
	var take: int = mini(box.size(), MAX_DRAIN)
	if take <= 0:
		return []
	var out: Array
	if take == box.size():
		out = box
		_inbox.erase(topic)
	else:
		out = box.slice(0, take)
		_inbox[topic] = box.slice(take)
	return out

func _flush_tx() -> int:
	if _peer == null or _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return 0
	var total_sent: int = 0
	var guard: int = 0
	while _tx_offset < _tx_buf.size() and guard < 64:
		guard += 1
		var chunk: PackedByteArray = _tx_buf.slice(_tx_offset) if _tx_offset > 0 else _tx_buf
		var res: Array = _peer.put_partial_data(chunk)
		var err: int = int(res[0]) if res.size() > 0 else FAILED
		var sent: int = int(res[1]) if res.size() > 1 else 0
		if sent > 0:
			_tx_offset += sent
			total_sent += sent
		if err != OK or sent <= 0:
			break
	if _tx_offset >= _tx_buf.size():
		_tx_buf = PackedByteArray()
		_tx_offset = 0
	elif _tx_offset > 65536:
		_tx_buf = _tx_buf.slice(_tx_offset)
		_tx_offset = 0
	var pending: int = _tx_buf.size() - _tx_offset
	if pending > _tx_pending_max:
		_tx_pending_max = pending
	return total_sent

func _queue_line(data: PackedByteArray) -> bool:
	if _peer == null or _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	if _tx_buf.size() - _tx_offset + data.size() > TX_BUFFER_MAX_BYTES:
		_flush_tx()
		if _tx_buf.size() - _tx_offset + data.size() > TX_BUFFER_MAX_BYTES:
			return false
	_tx_buf.append_array(data)
	_flush_tx()
	return true

func _send_line(obj: Dictionary) -> bool:
	var data: PackedByteArray = (JSON.stringify(obj) + "\n").to_utf8_buffer()
	return _queue_line(data)

## Publish several (topic, message) entries with ONE socket write and ONE
## peer poll. entries = [[topic, message], ...]. Returns one int per entry
## (1 = line queued on the connected socket, 0 = transport failure). The
## coordinator uses this to avoid one syscall per target shard per tick.
func publish_many(entries: Array) -> Array:
	var results: Array = []
	results.resize(entries.size())
	results.fill(0)
	if entries.is_empty():
		return results
	if _peer == null or _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return results
	var data: PackedByteArray = PackedByteArray()
	var valid_indices: Array = []
	for i in range(entries.size()):
		var entry: Variant = entries[i]
		if not (entry is Array) or (entry as Array).size() < 2:
			continue
		var e: Array = entry
		var line: PackedByteArray = (JSON.stringify({
			"op": "pub", "topic": str(e[0]), "message": e[1],
		}) + "\n").to_utf8_buffer()
		data.append_array(line)
		valid_indices.append(i)
	if data.is_empty() or not _queue_line(data):
		return results
	for idx in valid_indices:
		results[int(idx)] = 1
	return results

## Non-blocking socket drain: append available bytes, split complete lines,
## parse {"topic": t, "message": m} envelopes into per-topic inboxes.
## With budget_us > 0 (T151-SYN-16B6T round 10) the read loop and line parser
## stop at the deadline after making progress; complete lines left unparsed
## stay in _rx_buf at a line boundary for the next poll, so no line is split
## and no message is lost. budget_us <= 0 keeps the old unbounded behavior.
func _read_available(budget_us: int = 0) -> void:
	if _peer == null:
		return
	var t0: int = Time.get_ticks_usec()
	var deadline: int = t0 + budget_us if budget_us > 0 else 0
	_poll_budget_stopped_last = false
	_poll_deferred_bytes_last = 0
	_peer.poll()
	if _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_healthy = false
		return
	var avail: int = _peer.get_available_bytes()
	var bytes_read: int = 0
	var read_chunks: int = 0
	var budget_stopped: bool = false
	# Read in bounded chunks. A huge available-byte burst is split so the
	# deadline can stop the next chunk and defer the rest on the socket; the
	# unread bytes stay in the kernel/broker buffer, never split or dropped.
	while avail > 0:
		if budget_us > 0 and read_chunks > 0 and Time.get_ticks_usec() >= deadline:
			budget_stopped = true
			break
		if budget_us > 0 and read_chunks == 0 and Time.get_ticks_usec() >= deadline:
			budget_stopped = true
			break
		var want: int = mini(avail, 65536)
		var chunk: Array = _peer.get_partial_data(want)
		if int(chunk[0]) != OK:
			break
		var bytes: PackedByteArray = chunk[1]
		if bytes.is_empty():
			break
		_rx_buf.append_array(bytes)
		bytes_read += bytes.size()
		read_chunks += 1
		if _rx_buf.size() > RX_BUFFER_MAX_BYTES:
			_rx_buf = PackedByteArray()
			return
		avail = _peer.get_available_bytes()
	var t1: int = Time.get_ticks_usec()
	var lines: int = 0
	# Scan with an offset and slice the consumed prefix ONCE at the end.
	# The old loop did _rx_buf.slice(nl + 1) per line: O(n^2) copies on a
	# churn-wave burst of hundreds of broker lines in one poll.
	var start: int = 0
	var nl: int = _rx_buf.find(10)
	while nl >= 0:
		if budget_us > 0 and Time.get_ticks_usec() >= deadline:
			budget_stopped = true
			break
		var line_bytes: PackedByteArray = _rx_buf.slice(start, nl)
		start = nl + 1
		lines += 1
		var line: String = line_bytes.get_string_from_utf8().strip_edges()
		if not line.is_empty():
			var parsed: Variant = JSON.parse_string(line)
			if parsed is Dictionary and parsed.has("topic") and parsed.has("message"):
				var t: String = str(parsed.get("topic", ""))
				if not _inbox.has(t):
					_inbox[t] = []
				_inbox[t].append(parsed.get("message"))
		nl = _rx_buf.find(10, start)
	if start > 0:
		_rx_buf = _rx_buf.slice(start) if start < _rx_buf.size() else PackedByteArray()
	var deferred_bytes: int = _rx_buf.size() if budget_stopped else 0
	if deferred_bytes > _poll_deferred_bytes_max:
		_poll_deferred_bytes_max = deferred_bytes
	_poll_budget_stopped_last = budget_stopped
	_poll_deferred_bytes_last = deferred_bytes
	var t2: int = Time.get_ticks_usec()
	_poll_io_last_us = t1 - t0
	_poll_parse_last_us = t2 - t1
	_poll_lines_last = lines
	_poll_bytes_last = bytes_read
	if _poll_io_last_us > _poll_io_max_us:
		_poll_io_max_us = _poll_io_last_us
	if _poll_parse_last_us > _poll_parse_max_us:
		_poll_parse_max_us = _poll_parse_last_us
	if lines > _poll_lines_max:
		_poll_lines_max = lines
	if bytes_read > _poll_bytes_max:
		_poll_bytes_max = bytes_read
