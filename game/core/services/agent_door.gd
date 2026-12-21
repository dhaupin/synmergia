## AgentDoor - the one local door agents and companion apps knock on.
##
## The vant "door" pattern (one listener that is simultaneously the MCP
## surface, the headless API, and the companion-app API), applied to
## Synmergia. It binds 127.0.0.1 only and is OFF unless AgentDriver is
## enabled (SYN_AGENT=1), so a shipped server never exposes it by default.
##
## Routes (JSON in, JSON out) -- the gamestruct four-primitive wire:
##   GET  /health          -> {ok, frame, event_frame, paused, in_world}
##                            (`frame` is the RENDER clock: it moves every frame
##                            the world advances, freezes only on a real stop,
##                            and `paused` says a paused tree is why;
##                            `event_frame` is the ring cursor /events uses)
##   GET  /observe         -> AgentDriver.observe()
##   POST /act             -> {"id": "...", "verb": "...", "value": {...}}
##                            -> AgentDriver.act(id, args)
##   POST /wait_for        -> {"predicate": {...}, "timeoutMs": N}
##   GET  /events?since=N  -> the event ring
##   GET|POST /see         -> {"label": "..."} -> capture the frame to a PNG
##                            ({ok, path, url, bytes, width, height}); the
##                            agent reads the pixels with its own vision
##   POST /coord           -> {"op": "...", ...} (Synmergia's multi-agent
##                            extension, beyond the four primitives)
##
## The generic projections (MCP JSON-RPC, the tool catalog) are NOT here:
## they live in gamestruct (bindings/mcp.mjs + profiles/agent.mjs), so the
## door stays primitive-transport and the protocol layer has ONE owner.
##
## Status posture (SPEC N16/N21/N26): /health is tokenless liveness; every
## other route fails closed with 401 when a token is configured. SYN_AGENT_TOKENS
## (JSON {"<token>": "<principal>"}) binds each token to a principal, and a body
## that claims a different one is refused with 403 -- that is the per-principal
## posture; SYN_AGENT_TOKEN alone is the shared-secret, trusted-peer mode. Refusals
## cross the wire as a status, never a throw -- a refused /act is 409, an
## honest /wait_for timeout is 408, a driver timeout 504, an unknown route
## 404 -- each carrying {ok:false, reason} so DoorClient reads it as data.
##
## Threading law: this runs on its OWN thread and never touches the scene
## tree. Every request is submit()'d to AgentDriver and the response is
## poll()'d here -- the main thread stays the only mutator. That is also
## why a companion app (2D helper on the website) and an LLM agent speak the
## exact same protocol at different distances.
extends Node

const DEFAULT_PORT := 3789
const POLL_MS := 2
## One connection is served at a time, so a client that opens a socket and
## then says nothing (a browser's keep-alive pool, a killed curl) must not be
## able to wedge the door. Silence for this long closes it.
const IDLE_CLOSE_MS := 15000
const MAX_CONNECTIONS := 8

var _server: TCPServer = null
var _thread: Thread = null
var _port: int = 0
var _stop: bool = false
var _running: bool = false
var _driver_ref: Node = null  # resolved on the MAIN thread only

func _ready() -> void:
	_driver_ref = get_node_or_null("/root/AgentDriver")
	if _driver_ref == null:
		return
	if not _driver_ref.is_enabled():
		GameLog.info("AgentDoor: agent driver disabled (SYN_AGENT unset); door stays closed.")
		return
	if OS.has_feature("web"):
		# A browser has no TCP listener. The in-page wire (window.SynmergiaAgent
		# -> WebInputBridge -> AgentDriver) is the transport there, so the door
		# must not try to bind -- wasm would log a bare ERR_CANT_CREATE on every
		# boot and an agent would read it as a broken lane.
		GameLog.info("AgentDoor: web build - the in-page wire is the transport; no TCP listener.")
		return
	var want: String = ""
	if OS.has_environment("SYN_AGENT_DOOR_PORT"):
		want = OS.get_environment("SYN_AGENT_DOOR_PORT").strip_edges()
	var port: int = int(want) if want != "" else DEFAULT_PORT
	start(port)

## The driver node, cached on the main thread. The transport thread must NEVER
## call get_node_or_null() (Godot forbids scene-tree reads off the main thread);
## it reads this reference instead. submit()/poll() are the only thread-safe legs.
func _driver() -> Node:
	return _driver_ref

## Bind and serve (idempotent). Returns the bound port, or 0 on failure.
## Binds loopback by default. A non-loopback bind (SYN_AGENT_DOOR_BIND) is
## REFUSED unless SYN_AGENT_TOKEN is set -- fail closed, no open remote door.
func start(port: int = DEFAULT_PORT) -> int:
	if _running:
		return _port
	var bind_addr: String = "127.0.0.1"
	if OS.has_environment("SYN_AGENT_DOOR_BIND"):
		bind_addr = OS.get_environment("SYN_AGENT_DOOR_BIND").strip_edges()
	if bind_addr == "":
		bind_addr = "127.0.0.1"
	var loopback: bool = bind_addr == "127.0.0.1" or bind_addr == "localhost" or bind_addr == "::1"
	if not loopback and not _has_token():
		GameLog.error("AgentDoor: refusing non-loopback bind '%s' without SYN_AGENT_TOKEN (fail closed)." % bind_addr)
		return 0
	_server = TCPServer.new()
	var err: int = _server.listen(port, bind_addr)
	if err != OK:
		GameLog.error("AgentDoor: could not bind %s:%d (err %d)" % [bind_addr, port, err])
		_server = null
		return 0
	_port = _server.get_local_port()
	_stop = false
	_running = true
	_thread = Thread.new()
	_thread.start(_serve_loop)
	GameLog.info("AgentDoor: listening on %s:%d (agent + companion door)" % [bind_addr, _port])
	return _port

func get_port() -> int:
	return _port

func is_running() -> bool:
	return _running

func stop() -> void:
	if not _running:
		return
	_stop = true
	# Nudge the accept loop so it notices _stop promptly.
	var wake := StreamPeerTCP.new()
	wake.connect_to_host("127.0.0.1", _port)
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
	if _server != null:
		_server.stop()
		_server = null
	_running = false

func _exit_tree() -> void:
	stop()

# -- The door thread -------------------------------------------------------

func _serve_loop() -> void:
	# A small connection table, not one blocking serve: a watcher surface and a
	# brain share the door, and an idle socket must never hold the only slot.
	var slots: Array = []
	while not _stop:
		if _server != null and _server.is_connection_available():
			var fresh: StreamPeerTCP = _server.take_connection()
			if fresh != null:
				if slots.size() < MAX_CONNECTIONS:
					slots.append({"conn": fresh, "buffer": PackedByteArray(), "last": Time.get_ticks_msec()})
				else:
					fresh.disconnect_from_host()
		var keep: Array = []
		for slot in slots:
			if not _service_slot(slot):
				keep.append(slot)
		slots = keep
		OS.delay_msec(POLL_MS)

## Read whatever arrived on one connection and answer it once. Returns true
## when the slot is finished (answered, closed, or gone idle).
func _service_slot(slot: Dictionary) -> bool:
	var conn: StreamPeerTCP = slot["conn"]
	conn.poll()
	if conn.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return true
	var avail: int = conn.get_available_bytes()
	if avail > 0:
		slot["last"] = Time.get_ticks_msec()
		var chunk: Array = conn.get_partial_data(avail)
		if chunk[0] != OK:
			conn.disconnect_from_host()
			return true
		var buffer: PackedByteArray = slot["buffer"]
		buffer.append_array(chunk[1])
		slot["buffer"] = buffer
	elif Time.get_ticks_msec() - int(slot["last"]) > IDLE_CLOSE_MS:
		conn.disconnect_from_host()
		return true
	var parsed: Dictionary = _try_parse(slot["buffer"])
	if parsed.is_empty():
		return false
	# One request per connection: a keep-alive socket would sit in the table
	# doing nothing, and every client here reconnects anyway.
	_send(conn, parsed["method"], parsed["path"], parsed["body"], parsed.get("headers", {}))
	conn.disconnect_from_host()
	return true

func _send(conn: StreamPeerTCP, method: String, path: String, body: String, headers: Dictionary) -> void:
	var result: Dictionary = _route(method, path, body, headers)
	var status: int = int(result.get("__status", 200))
	result.erase("__status")
	var data: PackedByteArray = JSON.stringify(result).to_utf8_buffer()
	var head: String = (
		"HTTP/1.1 %d %s\r\n"
		+ "Content-Type: application/json\r\n"
		+ "Access-Control-Allow-Origin: *\r\n"
		+ "Access-Control-Allow-Headers: Content-Type, Authorization, x-api-key\r\n"
		+ "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
		+ "Content-Length: %d\r\n"
		+ "Connection: close\r\n\r\n"
	) % [status, _status_text(status), data.size()]
	conn.put_data(head.to_utf8_buffer())
	conn.put_data(data)

func _status_text(code: int) -> String:
	match code:
		200: return "OK"
		204: return "No Content"
		401: return "Unauthorized"
		403: return "Forbidden"
		404: return "Not Found"
		408: return "Request Timeout"
		409: return "Conflict"
		502: return "Bad Gateway"
		503: return "Service Unavailable"
		504: return "Gateway Timeout"
	return "OK"

## Return {method, path, body, rest} once a full request is buffered, else {}.
func _try_parse(buffer: PackedByteArray) -> Dictionary:
	var text: String = buffer.get_string_from_utf8()
	var header_end: int = text.find("\r\n\r\n")
	if header_end < 0:
		return {}
	var head: String = text.substr(0, header_end)
	var lines: Array = head.split("\r\n")
	if lines.is_empty():
		return {}
	var parts: Array = String(lines[0]).split(" ")
	if parts.size() < 2:
		return {}
	var method: String = String(parts[0]).to_upper()
	var path: String = String(parts[1])
	var content_length: int = 0
	var headers: Dictionary = {}
	for i in range(1, lines.size()):
		var ln: String = String(lines[i])
		var idx: int = ln.find(":")
		if idx <= 0:
			continue
		var hname: String = ln.substr(0, idx).strip_edges().to_lower()
		var hval: String = ln.substr(idx + 1).strip_edges()
		headers[hname] = hval
		if hname == "content-length":
			content_length = int(hval)
	var body_start: int = header_end + 4
	var total: int = buffer.size()
	if total - body_start < content_length:
		return {}  # body not fully arrived yet
	var body: String = buffer.slice(body_start, body_start + content_length).get_string_from_utf8()
	var rest: PackedByteArray = buffer.slice(body_start + content_length, total)
	return {"method": method, "path": path, "body": body, "headers": headers, "rest": rest}

# -- Routing (all agent work goes through AgentDriver.submit/poll) ---------

func _route(method: String, path: String, body: String, headers: Dictionary = {}) -> Dictionary:
	var path_only: String = path
	var query: Dictionary = {}
	var qidx: int = path.find("?")
	if qidx >= 0:
		path_only = path.substr(0, qidx)
		query = _parse_query(path.substr(qidx + 1))
	if method == "OPTIONS":
		return {"__status": 204, "ok": true}
	var driver := _driver()
	# N16: /health is liveness and MUST NOT require the token. Every other route
	# fails closed with 401 when a token is configured.
	if path_only == "/health":
		if driver == null:
			return {"__status": 503, "ok": false, "reason": "agent driver unavailable"}
		var health_reply: Dictionary = _reply(_call(driver, "ping", {}), 200)
		# R0 PerfReceipt (labs/OPTIMIZATION_NIGHT.md): /health carries the live
		# frame economics so every optimization round has a number.
		health_reply["perf"] = _perf_block()
		return health_reply
	var who: Dictionary = _auth(headers)
	if not bool(who.get("ok", false)):
		return {"__status": 401, "ok": false, "reason": "unauthorized"}
	var token_principal: String = String(who.get("principal", ""))
	if driver == null:
		return {"__status": 503, "ok": false, "reason": "agent driver unavailable"}
	match path_only:
		"/observe":
			var seen_claim: String = String(query.get("principal", ""))
			var seen_bad: Dictionary = _claim_refused(seen_claim, who)
			if not seen_bad.is_empty():
				return seen_bad
			return _reply(_call(driver, "observe", {"principal": token_principal if bool(who.get("bound", false)) else seen_claim}), 200)
		"/events":
			return _reply(_call(driver, "events", {"since": int(query.get("since", -1))}), 200)
		"/act":
			var act_args: Dictionary = _act_args(_parse_body(body))
			# fold_act_body nests the per-body principal inside `args`.
			var act_fold: Dictionary = act_args.get("args", {})
			var act_bad: Dictionary = _claim_refused(String(act_fold.get("principal", "")), who)
			if not act_bad.is_empty():
				return act_bad
			if bool(who.get("bound", false)):
				act_fold["principal"] = token_principal
			# N26: a refused act crosses the wire under 409; a success under 200.
			var a: Dictionary = _call(driver, "act", act_args)
			return _reply(a, 200 if bool(a.get("ok", false)) else 409)
		"/wait_for":
			var w: Dictionary = _parse_body(body)
			var w_bad: Dictionary = _claim_refused(String(w.get("principal", "")), who)
			if not w_bad.is_empty():
				return w_bad
			# The client owns the timeout: the driver is told exactly how long to
			# wait, and the transport allows that plus a frame or two to notice it.
			# A shorter cap here would answer 504 for a wait the client still wanted.
			var w_timeout: int = int(w.get("timeout_ms", w.get("timeoutMs", 8000)))
			var wr: Dictionary = _call(driver, "wait_for", {
				"predicate": w.get("predicate", {}),
				"timeout_ms": w_timeout,
				"principal": token_principal if bool(who.get("bound", false)) else String(w.get("principal", "")),
			}, w_timeout + 5000)
			# N3/N26: an honest timeout crosses as 408, a resolve as 200, and a
			# refused predicate (an unknown key, N34) is a client error: 400. A
			# transport that gave up is a 504 and says so in its own words.
			var wait_status: int = 200
			if not bool(wr.get("ok", false)):
				var why: String = String(wr.get("reason", ""))
				if String(wr.get("kind", "")) == "bad_request" or why.begins_with("unknown predicate") or why.begins_with("predicate must be"):
					wait_status = 400
				elif why == "timeout":
					wait_status = 408
				elif why.begins_with("door gave up"):
					wait_status = 504
				else:
					wait_status = 503
			return _reply(wr, wait_status)
		"/see":
			# The eyes primitive: capture the current frame to a PNG and answer
			# its path + file:// url. {label} is optional. POST body or GET query.
			var s: Dictionary = _parse_body(body)
			if s.is_empty():
				s = query
			var sr: Dictionary = _call(driver, "see", {"label": String(s.get("label", ""))})
			# A capture that did not produce an image is an honest failure (502),
			# matching gamestruct's own binding; the body still carries the reason.
			return _reply(sr, 200 if bool(sr.get("ok", false)) else 502)
		"/coord":
			var c: Dictionary = _parse_body(body)
			var c_bad: Dictionary = _coord_bound_refusal(c, who)
			if not c_bad.is_empty():
				return c_bad
			return _reply(_call(driver, "coord", c), 200)
	return {"__status": 404, "ok": false, "reason": "unknown route '%s'" % path_only}

## Stamp a reply with its HTTP status. The transport reads __status, then strips
## it before the body goes on the wire. A leg that already set a status (e.g. a
## driver timeout -> 504) keeps it.
func _reply(payload: Dictionary, status: int) -> Dictionary:
	if not payload.has("__status"):
		payload["__status"] = status
	return payload

## The gamestruct /act body is {id, verb, value}; the driver's act(id, args)
## takes an id plus a verb-specific args object. The fold lives on AgentDriver
## (fold_act_body) so the in-page hook and this door share ONE implementation --
## a private copy per transport is how in-page set_value silently degraded to
## an activate (flat {id,verb,value} read by a {id,args} parser).
func _act_args(body: Dictionary) -> Dictionary:
	return AgentDriver.fold_act_body(body)

## Submit to AgentDriver (main thread does the work), then poll this thread
## until the response lands. Never touches the scene tree here.
func _call(driver: Node, verb: String, args: Dictionary, budget_ms: int = 30000) -> Dictionary:
	var rid: int = driver.submit(verb, args)
	var deadline: int = Time.get_ticks_msec() + maxi(budget_ms, 1000)
	while Time.get_ticks_msec() < deadline:
		var resp: Dictionary = driver.poll(rid)
		if not resp.is_empty():
			return resp
		OS.delay_msec(POLL_MS)
	# The transport's own deadline. Say the DOOR gave up -- "driver timeout"
	# would blame a driver that is still waiting honestly -- and drop the id so
	# a late answer cannot sit in the driver's outbox forever.
	if driver.has_method("drop"):
		driver.drop(rid)
	return {"ok": false, "reason": "door gave up waiting for '%s' after %d ms" % [verb, budget_ms], "__status": 504}

## Bearer auth, fail-closed when a token is configured. Loopback-only by
## default (no token) is the dev posture; a non-loopback bind without a token
## is refused by start(). See labs/prd-agent-play.md sec 9.
func _expected_token() -> String:
	if OS.has_environment("SYN_AGENT_TOKEN"):
		return OS.get_environment("SYN_AGENT_TOKEN").strip_edges()
	return ""

## Per-principal tokens: SYN_AGENT_TOKENS is a JSON object {"<token>": "<principal>"}.
## When it is set, the token IS the principal -- a request that claims a different
## one is refused by name, so a brain cannot borrow another seat's identity.
## SYN_AGENT_TOKEN (one shared secret) stays the simple mode and keeps the body's
## principal: that is a trusted peer, and the docs say so.
func _token_map() -> Dictionary:
	var raw: String = OS.get_environment("SYN_AGENT_TOKENS").strip_edges() if OS.has_environment("SYN_AGENT_TOKENS") else ""
	if raw == "":
		return {}
	var parsed = JSON.parse_string(raw)
	return parsed if parsed is Dictionary else {}

func _has_token() -> bool:
	return _expected_token() != "" or not _token_map().is_empty()

func _authorized(headers: Dictionary) -> bool:
	return bool(_auth(headers).get("ok", false))

## -> {ok, principal, bound}. `bound` is true only when the presented token was
## found in SYN_AGENT_TOKENS, which is what makes its principal authoritative.
func _auth(headers: Dictionary) -> Dictionary:
	var map: Dictionary = _token_map()
	var want: String = _expected_token()
	if map.is_empty() and want == "":
		return {"ok": true, "principal": "", "bound": false}
	var presented: String = _presented_token(headers)
	if map.has(presented):
		return {"ok": true, "principal": String(map[presented]), "bound": true}
	if want != "" and presented == want:
		return {"ok": true, "principal": "", "bound": false}
	return {"ok": false, "principal": "", "bound": false}

func _presented_token(headers: Dictionary) -> String:
	var auth: String = String(headers.get("authorization", ""))
	if auth.begins_with("Bearer "):
		return auth.substr(7).strip_edges()
	if auth.begins_with("bearer "):
		return auth.substr(7).strip_edges()
	return String(headers.get("x-api-key", "")).strip_edges()

## N21: a claim that disagrees with the token is refused by name, never
## silently replaced -- the brain that asked to be beta should learn it is not.
func _claim_refused(claimed: String, who: Dictionary) -> Dictionary:
	if not bool(who.get("bound", false)):
		return {}
	var bound_principal: String = String(who.get("principal", ""))
	if claimed == "" or claimed == bound_principal:
		return {}
	return {
		"__status": 403,
		"ok": false,
		"reason": "principal '%s' does not match the token's principal '%s'" % [claimed, bound_principal],
	}

## A bound token may only act as its own principal: it cannot register another
## seat, and it cannot sign work as somebody else. The coordinator's
## self-approval refusal only fires when `by` is set, so the door sets it --
## otherwise a brain could approve its own work by omitting the field.
func _coord_bound_refusal(c: Dictionary, who: Dictionary) -> Dictionary:
	if not bool(who.get("bound", false)):
		return {}
	var me: String = String(who.get("principal", ""))
	var op: String = String(c.get("op", ""))
	if op == "register" and String(c.get("handle", "")) != me:
		return {
			"__status": 403,
			"ok": false,
			"reason": "a bound token may only register its own handle '%s'" % me,
		}
	if op == "approve" or op == "reject":
		var by: String = String(c.get("by", ""))
		if by != "" and by != me:
			return {"__status": 403, "ok": false, "reason": "principal '%s' cannot sign as '%s'" % [me, by]}
		c["by"] = me
	return {}


func _parse_body(body: String) -> Dictionary:
	if body.strip_edges() == "":
		return {}
	var parsed = JSON.parse_string(body)
	return parsed if parsed is Dictionary else {}

func _parse_query(qs: String) -> Dictionary:
	var out: Dictionary = {}
	for pair in qs.split("&"):
		if pair == "":
			continue
		var kv: Array = pair.split("=")
		out[kv[0]] = kv[1] if kv.size() > 1 else ""
	return out


func _perf_block() -> Dictionary:
	var fps: float = Performance.get_monitor(Performance.TIME_FPS)
	return {
		"fps": int(fps),
		"frame_ms": snapped(1000.0 / fps, 0.01) if fps > 0.0 else 0.0,
		"memory_mb": snapped(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.01),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_mb": snapped(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.01),
	}
