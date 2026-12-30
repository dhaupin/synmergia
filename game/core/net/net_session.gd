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
##     the host at `TICK_HZ`. A client keeps the last snapshot it heard;
##   - one published roster: the host's seats ({peer_id, agent, host}), sent on
##     every change, so a CLIENT reads the host's list instead of inventing one
##     from its own connection id. `roster()` is the one read on both sides; the
##     host answers from `_peers` plus its own seat, a client from its copy. The
##     host is a row of its own roster, so every row has one shape and a guest's
##     list shows the player it is talking to;
##   - one roster revision: `roster_revision` is the CONTENT version of the seat
##     list (it bumps only when the rows differ from the last ones sent), and
##     the host re-sends the list on its own clock (`ROSTER_RESEND_SEC`)
##     carrying the revision it already has -- a dropped roster message heals on
##     the next resend, without a delta protocol and without a revision gap.
##
## What EXISTS one step further: the host JUDGES a peer's intent through
## `NetAuthority`, then RESOLVES the accepted intent -- damage, heal or control
## -- against its own world (`HostIntentResolver`: the authored skill, the
## bodies it holds, the shared `CombatSystem.apply_authoritative` door) and
## echoes the signed health delta it actually produced (damage positive, a mend
## negative, control 0). A peer must be in the roster, its actor must be the body it
## claimed at the handshake, damage and reach must be finite and inside the
## law, and its tick may not be older than the last intent that peer got
## accepted (nor far past the host's clock). A refusal is NAMED and never boots
## the peer. Offline play never routes through the gate.
##
## A JOINED cast is still PREDICTION: it runs locally at once and records the
## amount it applied (`begin_prediction`). When the host's verdict arrives the
## prediction SETTLES: an acceptance applies the difference between the
## predicted and the authoritative number, and a refusal restores the predicted
## amount. A refusal or a landing therefore never leaves the client's body at a
## number the host did not produce.
##
## A client also learns what the cast COST. An accepted echo carries the
## caster's post-cast mana and the skill's remaining cooldown, and this session
## settles its own readout to those numbers (`_settle_readback`) -- never its
## own arithmetic -- while a refusal puts the readout back to what it was before
## the local prediction ran.
##
## A joined side's MOVEMENT settles the same way a cast does. The host holds a
## record of where each body is (`_agents`), stamps the cap it will judge that
## body's steps with, and judges every claimed step (`submit_move`): a step
## farther than the cap allows for the host time that passed is refused by name
## (`movement-too-fast`), a step inside one host tick is refused
## (`movement-no-clock`, which also closes the claim-spam hole), and a peer with
## no seated body is refused `actor-not-live`. An accepted step IS the host's
## record, so the client's own body is corrected toward it
## (`reconcile_local`): the law (`NetMovementLaw`) holds inside a deadband,
## eases between, and snaps past it. The cap is read from the one limit law the
## game already has, never from a constant in this file.
##
## What does NOT exist, and must not be claimed: two machines, and a drawn drop
## VISUAL on a client. Loot authority is the host's (round 83), and a client's
## drop mirror carries the id, the position and the item row count -- not a pile
## anybody has looked at.
## The gate drives two sessions in ONE process on loopback, which is the
## honest headless way to prove a transport and a proxy body.
##
## Nothing in the local path calls this class yet; `test_net_two_clients` does.
extends RefCounted
class_name NetSession

## A message shape change bumps this. The handshake compares it exactly.
## 2: MSG_INTENT_OK carries `mana` and `cooldown` (round 39 readback).
## 3: MSG_MOVE / MSG_MOVE_REFUSED (a claimed step), and a state row carries
##    the `cap` the host judges that step with.
## 4: the handshake is a CHALLENGE-RESPONSE. The host greets each peer with
##    a fresh single-use nonce and the guest answers it with
##    HMAC(secret, nonce); the shared secret itself never crosses the wire.
##    (Version 3 sent the secret in the hello in cleartext.)
const PROTOCOL_VERSION: int = 4
## Transform publishes per host second. A client interpolates between them.
const TICK_HZ: float = 20.0
## Roster resends per host second of the same clock. Slow on purpose: a seat
## list changes a handful of times a session, so this is a heal for a lost
## packet, not a stream.
const ROSTER_RESEND_SEC: float = 1.0
## THE SESSION ROOM CAP: one host + up to MAX_CLIENTS joined guests (8 seats).
## The host listens with REFUSAL_SLOTS on top of this cap so a guest past the
## cap is accepted at the socket and REFUSED BY NAME at its hello
## ("net refused: session full (7 clients)"), never dropped silently. It must
## stay below GameConfig.Network.MAX_PLAYERS (the per-process ENet ceiling).
const MAX_CLIENTS: int = 7
## Extra ENet listen slots past the cap: each lets one over-cap guest reach
## the hello handler and hear its named refusal.
const REFUSAL_SLOTS: int = 8
const DEFAULT_PORT: int = 10555
## Longest body id a peer may claim at its handshake. A real agent id is a
## record name, far below this; the cap keeps a bad hello from carrying an
## unbounded string into the roster and the published state.
const MAX_AGENT_ID_CHARS: int = 64
## Refusals all start with this, so a caller can tell a wire refusal from a
## local error without matching on prose.
const REFUSAL_PREFIX: String = "net refused: "

const MSG_HELLO: String = "hello"
## The host's nonce, sent the moment a peer connects. A guest answers it in
## its hello with HMAC(secret, nonce), so the shared secret itself never
## crosses the wire (a sniffed hello is useless on the next connection: the
## nonce is fresh per peer and single-use).
const MSG_CHALLENGE: String = "challenge"
const MSG_WELCOME: String = "welcome"
const MSG_REFUSED: String = "refused"
const MSG_STATE: String = "state"
## The host's seats ({peers, revision}): sent on every change and re-sent on
## the host's clock, so a client that missed one catches up from the next.
const MSG_ROSTER: String = "roster"
## A client's intent, the host's verdict on it, and the accepted echo.
const MSG_INTENT: String = "intent"
const MSG_INTENT_OK: String = "intent_ok"
const MSG_INTENT_REFUSED: String = "intent_refused"
## A client's loot pickup request, and the host's verdict on it. The drop and
## the credit are the host's: a joined side asks and moves nothing itself.
const MSG_LOOT: String = "loot"
const MSG_LOOT_OK: String = "loot_ok"
const MSG_LOOT_REFUSED: String = "loot_refused"
## A client's claimed step (p, y, tick), and the host's verdict when the step is
## not one its cap allows. An ACCEPTED step needs no echo of its own: the
## accepted position becomes the host's `_agents` row, which rides MSG_STATE.
const MSG_MOVE: String = "move"
const MSG_MOVE_REFUSED: String = "move_refused"
## How far from a seat body the host publishes a ground drop. This is the
## pickup conversation's own scale (a drop 60 m away is not one anyone is about
## to press), and it keeps one state packet small.
const DROP_REPLICATE_RADIUS_M: float = 60.0
## Most drop rows one state packet carries. The cap is named, never guessed: a
## world with more live drops than this still publishes the nearest ones first.
const DROP_ROWS_MAX: int = 64

## The host's authority half: resolve an accepted intent against its world.
const HostIntentResolver = preload("res://core/net/host_intent_resolver.gd")
## The host's loot half: resolve a peer's pickup against the body it seats.
const HostLootResolver = preload("res://core/net/host_loot_resolver.gd")
## The one movement law: how far a correction is, and whether a claimed step is
## legal for the host time that passed.
const MovementLaw = preload("res://core/net/net_movement_law.gd")

enum Role { OFFLINE, HOSTING, JOINED }

signal joined(peer_id: int)
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal agents_updated(agents: Dictionary, tick: int)
## The roster this side holds: the host's rows, or a client's published copy.
signal roster_updated(peers: Array)
signal refused(reason: String)
## The host accepted a peer's intent, stamped with the server tick.
signal intent_accepted(peer_id: int, intent: Dictionary, tick: int)
## The host refused a peer's intent. The peer stays joined.
signal intent_refused(peer_id: int, code: String, reason: String)
## This side's intent was accepted by the host at `tick`.
signal intent_acknowledged(tick: int)
## The host APPLIED a peer's accepted intent through the shared combat door.
## `applied` is a signed health delta: damage positive, a mend negative by the
## amount actually restored (0 on a whiff or a full-health mend), control 0.
signal intent_applied(peer_id: int, intent: Dictionary, applied: float)
## This side's prediction settled to the host's number (both are signed health
## deltas -- negative for a mend -- so one rule settles both kinds).
signal prediction_reconciled(predicted: float, applied: float)
## The host refused this side's intent after it had been predicted locally;
## the predicted amount was restored.
signal prediction_rolled_back(amount: float, code: String)
## This side's readout settled to the host's numbers: the caster's post-cast
## mana and the skill's remaining cooldown seconds from the accepted echo.
signal readback_settled(mana: int, cooldown: float)
## The host refused this side's cast: mana and cooldown are back to what they
## were before the local prediction ran.
signal readback_rolled_back(mana: int, cooldown: float)
## The host lifted a peer's drop and credited that peer (items are wire rows).
signal loot_applied(peer_id: int, drop_id: String, items: Array)
## This side's pickup was resolved by the host: the rows it credited.
signal loot_acknowledged(drop_id: String, items: Array)
## The host refused this side's pickup, by name. Nothing moved.
signal loot_refused(peer_id: int, drop_id: String, code: String, reason: String)
## The host's ground drops as this side last heard them: id -> {position,
## items}. A client REBUILDS this from every state, so a lifted drop leaves the
## mirror with no second message and no stale row to press.
signal drops_updated(drops: Dictionary, tick: int)
## The host accepted a peer's claimed step and stamped it into its own record of
## that body. `distance` and `allowed` are the numbers it judged it with.
signal movement_accepted(peer_id: int, agent: String, distance: float, allowed: float)
## The host refused a peer's claimed step, by name. The peer stays joined and the
## host's record of its body is untouched.
signal movement_refused(peer_id: int, code: String, reason: String)
## This side corrected its own body toward the host's position. `mode` is the
## law's word for what it did: hold, ease or snap.
signal movement_settled(gap_before: float, gap_after: float, mode: String)

## What THIS side speaks. A test (or a future client build) may set it lower
## or higher to prove the handshake refuses rather than guessing.
var protocol_version: int = PROTOCOL_VERSION
var role: Role = Role.OFFLINE
## The last named refusal, or "" when the session has not been refused.
var last_error: String = ""
## Why the session went offline ("" while it lives).
var close_reason: String = ""
## The body THIS side claims at its handshake. The host records the claim and
## judges every intent's actor against it -- a client never names an actor the
## host did not hear it claim.
var agent_id: String = ""
## The CONTENT revision of the seat list: 0 until this side has ever published
## one (host) or received one (client), then bumped once per publish whose
## rows differ from the last ones sent. A resend of unchanged rows keeps it.
var roster_revision: int = 0
## Roster messages this side has published (host) or applied (client). A guest
## sees this climb every `ROSTER_RESEND_SEC` even when the seats are still.
var roster_messages: int = 0
## The last intent refusal this side heard ("" once one is accepted).
var last_intent_error: String = ""
## The host's last accepted echo for this side: {tick, intent} ({} before one).
var last_intent_ack: Dictionary = {}
## The prediction this side's last joined cast applied, until the host's
## verdict settles it: {target, amount, intent, caster, skill, mana_before,
## cooldown_before}. The last four are the READOUT half: a refusal puts them
## back, an acceptance settles them to the host's echo.
var _prediction: Dictionary = {}
## The host's last loot verdict for this side: {drop_id, items} ({} before one).
var last_loot_ack: Dictionary = {}
## The last loot refusal this side heard ("" once one is accepted).
var last_loot_error: String = ""
## This side's MIRROR of the host's ground drops: drop id -> {position,
## items}. Empty on the host (it reads its own GroundLootService) and on an
## offline session. A client's own pickup never writes it; only a state does.
var _drops: Dictionary = {}
## The state tick this side last rebuilt its drop mirror from (0 before one).
var last_drops_tick: int = 0
## The last movement refusal this side heard, or the last one the host issued
## ("" once a step is accepted).
var last_move_error: String = ""
## The last correction this side made to its own body:
## {mode, gap_before, gap_after, at} ({} before one, and after a refusal).
var last_settle: Dictionary = {}

## Named refusals this host has sent over the wire (hello cap, secret,
## version, bad packet). A soak reads this to separate a refusal from a drop.
var refusals_sent: int = 0

var _peer: ENetMultiplayerPeer = null
## Peer ids ENet reported gone since the last reap. The transport emits
## `peer_disconnected` during poll; reading `get_peer(id)` for a peer that has
## already gone logs an engine error (ENet's own `!peers.has(p_id)` guard), so
## the signal is the one honest source of truth for a leave.
var _gone_peers: Array = []
var _secret: String = ""
## Host side: peer_id -> the single-use nonce its handshake was greeted
## with. Consumed by the hello that answers it.
var _challenges: Dictionary = {}
var _tick: int = 0
## The host's own last accepted intent tick. The host is a row of its own
## roster, so its own casts are judged too -- and they must NOT enter `_peers`
## (that would add a second host row to the roster).
var _self_tick: int = 0
var _accum: float = 0.0
var _agents: Dictionary = {}
var _peers: Dictionary = {}
## The host's SEAT bodies: peer_id -> the host-side body it holds for that
## player's claimed body id. The world binds one when it spawns or attaches the
## player's body (`bind_seat_body`); `HostIntentResolver` reads it so a joined
## cast resolves its caster through the session's peer -> body mapping instead
## of a probe table. Emptied on leave, refusal and close.
var _seat_bodies: Dictionary = {}
## A client's copy of the host's roster. Empty on the host, which reads
## `_peers` -- there is one peer table, never two.
var _roster: Array = []
## The host's last accepted step per peer: peer_id -> {p: Vector3, tick: int}.
## The next step is judged from it, so a peer's steps chain instead of each one
## being judged alone.
var _last_move: Dictionary = {}
## The one body a JOINED side presents for the id it claimed: the body its own
## correction may move. Weak on purpose -- a freed body is not kept alive.
var _local_body: Node3D = null
## The rows of the last roster this host sent, so a revision bumps on a real
## change and a periodic resend does not invent one.
var _roster_signature: String = ""
var _roster_resend_accum: float = 0.0
var _joined_ok: bool = false
var _awaiting_welcome: bool = false
var _rtt_ms: int = -1
var _handshake_started_ms: int = 0


func is_live() -> bool:
	return role != Role.OFFLINE and _peer != null


## True only on the side that hosts and judges (a joined client is not).
func is_hosting() -> bool:
	return role == Role.HOSTING


## Host a session. Returns {ok: bool, reason: String}; the reason is named.
func host(port: int = DEFAULT_PORT, secret: String = "") -> Dictionary:
	if is_live():
		return {"ok": false, "reason": "net refused: this session is already live"}
	var peer := ENetMultiplayerPeer.new()
	var err: int = peer.create_server(port, MAX_CLIENTS + REFUSAL_SLOTS)
	if err != OK:
		return {"ok": false, "reason": "net refused: cannot bind port %d (%s)" % [port, error_string(err)]}
	_peer = peer
	_gone_peers.clear()
	peer.peer_disconnected.connect(_on_enet_peer_disconnected)
	peer.peer_connected.connect(_on_enet_peer_connected)
	_secret = secret
	_challenges.clear()
	role = Role.HOSTING
	_tick = 0
	_self_tick = 0
	_accum = 0.0
	_peers.clear()
	_agents.clear()
	_roster_signature = ""
	_roster_resend_accum = 0.0
	roster_revision = 0
	roster_messages = 0
	refusals_sent = 0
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
	# The host stamps the cap it will JUDGE each body's step with, so the number
	# a client reads is the number it is held to. A body with no cap carries 0.0
	# and its steps are refused `movement-no-cap`, never judged against a
	# remembered constant.
	for raw_id in _agents.keys():
		var row: Variant = _agents[raw_id]
		if not (row is Dictionary):
			continue
		var rec: Dictionary = row
		if not rec.has("cap"):
			rec["cap"] = movement_cap(str(raw_id))
		_agents[raw_id] = rec


## Drive the wire. `delta` advances the host's publish clock; a caller that
## only wants to service sockets may pass 0.
func poll(delta: float = 0.0) -> void:
	if _peer == null:
		return
	_peer.poll()
	_drain()
	# The hello leaves ONLY after the host's challenge arrives: the answer it
	# carries is bound to the host's fresh nonce, so a guest never has to put
	# the shared secret on the wire.
	if role == Role.HOSTING:
		_reap_peers()
		_accum += delta
		var step: float = 1.0 / TICK_HZ
		while _accum >= step:
			_accum -= step
			_tick += 1
			_broadcast_state()
			# The seat list rides the same clock the transforms do: a client
			# that missed a change hears the list again within a second.
			_roster_resend_accum += step
			if _roster_resend_accum >= ROSTER_RESEND_SEC:
				_roster_resend_accum -= ROSTER_RESEND_SEC
				_send_roster()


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


## This side's own peer id: the host's own seat while hosting, the id learned
## at the welcome while joined, 0 while offline or still handshaking. The
## intent gate uses it to submit the host's own cast to the same judge a
## client's intent reaches.
func self_peer_id() -> int:
	if _peer == null:
		return 0
	if role == Role.JOINED:
		return int(_peer.get_unique_id()) if _joined_ok else 0
	return int(_peer.get_unique_id())


## The host's roster (client ids), for a caller that needs the count or names.
func peer_ids() -> Array:
	var ids: Array = _peers.keys()
	ids.sort()
	return ids


## The roster as rows: [{peer_id: int, agent: String, host: bool}], the host's
## own seat first, then the accepted peers by id. The host answers from its one
## peer table plus its own seat; a joined client answers from the copy the host
## published. Always a copy -- a caller cannot mutate the roster by editing the
## array it was handed.
func roster() -> Array:
	if role == Role.HOSTING:
		return _host_roster()
	return _roster.duplicate(true)


func _host_roster() -> Array:
	var rows: Array = []
	# The host is a row of its own roster: a guest's seat list must show the
	# player it is talking to, and one shape for every row means a consumer
	# never has to guess which seat is the host.
	if _peer != null:
		rows.append({"peer_id": int(_peer.get_unique_id()), "agent": agent_id, "host": true})
	var ids: Array = _peers.keys()
	ids.sort()
	for id in ids:
		rows.append({"peer_id": int(id), "agent": peer_agent(int(id)), "host": false})
	return rows


## Tell every accepted peer what the roster is now. A client that hears this
## replaces its copy whole -- a delta protocol would need a revision, and a
## list of at most MAX_CLIENTS rows does not.
##
## `roster_revision` is the CONTENT version: it bumps only when the rows differ
## from the last ones sent, so a join, a leave and a claimed-body change each
## bump it once and a periodic resend bumps nothing. A resend is wire-only:
## `roster_updated` is a CHANGE signal, so a still seat list never reaches the
## UI. The revision travels with every message, a resend included, which is
## what lets a client that missed a change resync from the next one.
func _send_roster() -> void:
	if role != Role.HOSTING or _peer == null:
		return
	var rows: Array = _host_roster()
	var signature: String = var_to_str(rows)
	var changed: bool = signature != _roster_signature
	if changed:
		_roster_signature = signature
		roster_revision += 1
	var payload := {"type": MSG_ROSTER, "peers": rows, "revision": roster_revision}
	for id in _peers.keys():
		_send_to(int(id), payload)
	roster_messages += 1
	if changed:
		roster_updated.emit(rows.duplicate(true))


## The last snapshot this side holds: the host's published one, or the
## client's last received one.
func agents() -> Dictionary:
	return _agents


## The host's ground drops as this side last heard them (a joined side's
## mirror; empty on a host, which reads its own GroundLootService). Keys are the
## host's drop ids.
func known_drops() -> Dictionary:
	return _drops.duplicate(true)


## True when this side heard of that drop id in the last state it applied.
func has_drop(drop_id: String) -> bool:
	return _drops.has(drop_id)


## The published position of one mirrored drop, or Vector3.ZERO when this side
## never heard of it.
func drop_position(drop_id: String) -> Vector3:
	var row: Variant = _drops.get(drop_id, null)
	if not (row is Dictionary):
		return Vector3.ZERO
	return (row as Dictionary).get("position", Vector3.ZERO)


## The nearest mirrored drop to `from`, with its distance: {id, position,
## distance}, or {} when this side heard of no drop. THIS is the row a joined
## client presses -- the id is the host's, and the ask still goes through the
## host's door.
func nearest_drop(from: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = 0.0
	for id in _drops:
		var row: Variant = _drops[id]
		if not (row is Dictionary):
			continue
		var at: Vector3 = (row as Dictionary).get("position", Vector3.ZERO)
		var d: float = from.distance_to(at)
		if best.is_empty() or d < best_d:
			best = {"id": String(id), "position": at, "distance": d}
			best_d = d
	return best


func agent_position(entity_id: String) -> Vector3:
	var rec: Variant = _agents.get(entity_id)
	if rec is Dictionary:
		return rec.get("p", Vector3.ZERO)
	return Vector3.ZERO


## The cap the host holds for a body, in metres per second. It is READ from the
## one limit law the game already has -- the stamped MovementProfile maximum with
## its anti-cheat multiplier (`AntiCheatService.get_movement_limits`) -- never a
## number of this file's own. 0.0 means the host could not answer, and every step
## for that body is then refused `movement-no-cap`.
func movement_cap(entity_id: String) -> float:
	var wanted: String = entity_id.strip_edges()
	if wanted.is_empty():
		return 0.0
	var law = _anticheat()
	if law == null or not law.has_method("get_movement_limits"):
		return 0.0
	var limits: Variant = law.get_movement_limits(wanted)
	if not (limits is Dictionary):
		return 0.0
	var cap: float = float((limits as Dictionary).get("max_speed", 0.0))
	if not is_finite(cap) or cap <= 0.0:
		return 0.0
	return cap


## The one limit law, or null in a context that has no such autoload.
func _anticheat():
	var tree := Engine.get_main_loop()
	if not (tree is SceneTree):
		return null
	return (tree as SceneTree).root.get_node_or_null("AntiCheatService")


## The body a peer claimed at its handshake ("" when it claimed none). The
## host's own id answers the body the host claims (`agent_id`): the host has no
## handshake, and its seat has to read the same as everyone else's.
func peer_agent(peer_id: int) -> String:
	if role == Role.HOSTING and _peer != null and peer_id == int(_peer.get_unique_id()):
		return agent_id
	var rec: Variant = _peers.get(peer_id)
	if rec is Dictionary:
		return str(rec.get("agent", ""))
	return ""


## Seat the host-side body it holds for a joined peer's claimed body id. Only
## the host seats a body, the peer must already be in the roster, the body must
## be live, and its `entity_id` (when it carries one) must be the body the peer
## claimed at its handshake -- a world that seats the wrong body is refused by
## name instead of becoming the effect's target.
## Returns {ok, reason}. The reason is named, in the wire refusal vocabulary.
func bind_seat_body(peer_id: int, body) -> Dictionary:
	if role != Role.HOSTING:
		return {"ok": false, "reason": REFUSAL_PREFIX + "only the host seats a peer's body"}
	if not _peers.has(peer_id):
		return {"ok": false, "reason": REFUSAL_PREFIX + "peer %d is not in the roster" % peer_id}
	if body == null or not is_instance_valid(body):
		return {"ok": false, "reason": REFUSAL_PREFIX + "peer %d was handed no live body" % peer_id}
	var claimed: String = peer_agent(peer_id)
	if claimed.strip_edges().is_empty():
		return {"ok": false, "reason": REFUSAL_PREFIX + "peer %d claimed no body at its handshake" % peer_id}
	if "entity_id" in body:
		var body_id: String = str(body.get("entity_id"))
		if not body_id.strip_edges().is_empty() and body_id != claimed:
			return {"ok": false, "reason": REFUSAL_PREFIX + "seat body '%s' is not the body peer %d claimed ('%s')" % [body_id, peer_id, claimed]}
	# One body, one peer. A body already seated to another peer is refused by
	# name, so a later seat can never take a body another peer holds.
	var seated_peers: Array = _seat_bodies.keys()
	seated_peers.sort()
	for raw in seated_peers:
		var other := int(raw)
		if other == peer_id:
			continue
		if _seat_bodies.get(raw) == body:
			return {"ok": false,
				"reason": REFUSAL_PREFIX + "seat body '%s' is already seated by peer %d" % [claimed, other]}
		if peer_agent(other) == claimed:
			return {"ok": false,
				"reason": REFUSAL_PREFIX + "body id '%s' is already seated by peer %d" % [claimed, other]}
	_seat_bodies[peer_id] = body
	return {"ok": true, "reason": ""}


## Drop a peer's seat body (leave, kick, or a world that freed the body).
func unbind_seat_body(peer_id: int) -> void:
	_seat_bodies.erase(peer_id)


## Seat the host-side body it holds for whichever joined peer CLAIMED that
## body id. This is the door the WORLD's body spawn/attach calls: production
## never has to know a peer id, because the body's own `entity_id` is matched
## against the claims this host heard at handshake. Returns
## {ok, reason, peer_id}; a body no connected peer claimed is refused by name
## rather than seated as somebody's caster.
func bind_seat_for_body(body) -> Dictionary:
	if role != Role.HOSTING:
		return {"ok": false, "reason": REFUSAL_PREFIX + "only the host seats a peer's body",
			"peer_id": 0}
	if body == null or not is_instance_valid(body):
		return {"ok": false, "reason": REFUSAL_PREFIX + "no live body to seat", "peer_id": 0}
	var body_id: String = ""
	if "entity_id" in body:
		body_id = str(body.get("entity_id")).strip_edges()
	if body_id.is_empty():
		return {"ok": false,
			"reason": REFUSAL_PREFIX + "a body without an entity id cannot be seated", "peer_id": 0}
	var peers: Array = _peers.keys()
	peers.sort()
	for raw in peers:
		var peer_id := int(raw)
		if peer_agent(peer_id) != body_id:
			continue
		var seated: Dictionary = bind_seat_body(peer_id, body)
		if not bool(seated.get("ok", false)):
			return {"ok": false, "reason": str(seated.get("reason", "")), "peer_id": peer_id}
		return {"ok": true, "reason": "", "peer_id": peer_id}
	return {"ok": false,
		"reason": REFUSAL_PREFIX + "no connected peer claims body '%s'" % body_id,
		"peer_id": 0}


## Drop every seat that points at `body` -- a world that freed or replaced it.
## Returns the number of seats dropped (0 is not an error: most bodies are
## never seated).
func unbind_seat_for_body(body) -> int:
	var dropped: int = 0
	var peers: Array = _seat_bodies.keys()
	peers.sort()
	for raw in peers:
		var peer_id := int(raw)
		if _seat_bodies.get(peer_id) == body:
			_seat_bodies.erase(peer_id)
			dropped += 1
	return dropped


## The body seated for a peer, or null. A freed body is dropped, never handed
## back as a live one.
func seat_body(peer_id: int):
	var body: Variant = _seat_bodies.get(peer_id)
	if body == null:
		return null
	if not is_instance_valid(body):
		_seat_bodies.erase(peer_id)
		return null
	return body


## The body seated for a claimed body id (the resolver's read). The host's own
## seat answers too: `agent_id` is the body the host claims, and it is the same
## actor a client sees on the roster.
func seat_body_for_agent(entity_id: String) -> Node:
	var wanted: String = entity_id.strip_edges()
	if wanted.is_empty():
		return null
	var ids: Array = _seat_bodies.keys()
	ids.sort()
	for id in ids:
		if peer_agent(int(id)) != wanted:
			continue
		var body = seat_body(int(id))
		if body != null:
			return body
	return null


## The host's judgement over one intent. Returns
## {ok, code, reason, tick, local}. A refusal carries a NAMED code and never
## removes the peer: the session survives a bad intent.
##
## The host's OWN seat is judged through this same door (it is a row of the
## roster it publishes), but it is tracked on `_self_tick` rather than in
## `_peers`: a host is not a connected peer, and writing it into the peer table
## would duplicate its roster row. Its verdict is returned to the caller
## directly, so no echo packet is sent.
func submit_intent(peer_id: int, intent: Dictionary) -> Dictionary:
	if role == Role.OFFLINE:
		# The whole single-player game lives here; nothing is judged.
		return {"ok": true, "local": true, "code": "", "reason": "", "tick": 0}
	if role != Role.HOSTING:
		var not_host: String = REFUSAL_PREFIX + "intent %s: this side is not the host" % NetAuthority.REFUSE_NOT_HOST
		last_intent_error = not_host
		return {"ok": false, "local": false, "code": NetAuthority.REFUSE_NOT_HOST,
			"reason": not_host, "tick": -1}
	# The wire NAMES the band it judges: a caller that derived one (through
	# `NetAuthority.intent_for_skill`) is judged on its skill's band; an
	# unlabelled intent is judged as the conservative band and labelled
	# `band_source = "default"`, so the host never sees an omission.
	var declared: Dictionary = NetAuthority.declare_band(intent)
	var rec: Dictionary = _peers.get(peer_id, {})
	var own: int = self_peer_id()
	var is_self: bool = own != 0 and peer_id == own
	var last_tick: int = _self_tick if is_self else int(rec.get("tick", 0))
	var verdict: Dictionary = NetAuthority.judge(_peers.has(peer_id) or is_self, peer_agent(peer_id),
		last_tick, declared, _tick)
	if not bool(verdict.get("ok", false)):
		var code: String = str(verdict.get("code", ""))
		var reason: String = REFUSAL_PREFIX + "intent '%s' from peer %d: %s" % [
			code, peer_id, str(verdict.get("detail", ""))]
		last_intent_error = reason
		intent_refused.emit(peer_id, code, reason)
		if not is_self:
			_send_to(peer_id, {"type": MSG_INTENT_REFUSED, "code": code, "reason": reason})
		return {"ok": false, "local": false, "code": code, "reason": reason, "tick": -1}
	# A peer's accepted intent is RESOLVED here -- EVERY kind -- against the
	# host's own world, through the shared combat door. The host's own seat is
	# skipped: its cast is about to execute locally, and applying it again would
	# double it.
	var applied: float = 0.0
	# What the cast COST, read off the host's own world after the door ran:
	# the caster's mana and the skill's remaining cooldown. -1 means "this body
	# or skill cannot answer, leave the client's value alone".
	var mana_readback: int = -1
	var cooldown_readback: float = -1.0
	# Only an intent that NAMES a skill is resolved: a real cast always does
	# (`intent_for_skill`), and a nameless intent is the law's own fixture -- it
	# is judged and echoed with `applied 0`, never given an effect it did not
	# describe. Naming a skill the host cannot resolve is a refusal below.
	if not is_self and NetAuthority.KINDS.has(str(declared.get("kind", ""))) \
			and not str(declared.get("skill_id", "")).strip_edges().is_empty():
		# The session is handed in: the resolver reads the host's SEAT bodies
		# (peer -> claimed body id) before the entity registry, so a joined
		# caster resolves through the peer mapping rather than a probe table.
		var application: Dictionary = HostIntentResolver.apply(declared, self)
		if not bool(application.get("ok", true)):
			var apply_code: String = str(application.get("code", ""))
			var apply_reason: String = REFUSAL_PREFIX + "intent '%s' from peer %d: %s" % [
				apply_code, peer_id, str(application.get("detail", ""))]
			last_intent_error = apply_reason
			intent_refused.emit(peer_id, apply_code, apply_reason)
			_send_to(peer_id, {"type": MSG_INTENT_REFUSED, "code": apply_code, "reason": apply_reason})
			return {"ok": false, "local": false, "code": apply_code, "reason": apply_reason, "tick": -1}
		applied = float(application.get("applied", 0.0))
		mana_readback = int(application.get("mana", -1))
		cooldown_readback = float(application.get("cooldown", -1.0))
	var stamp: int = int(verdict.get("tick", _tick))
	if is_self:
		_self_tick = stamp
	else:
		rec["tick"] = stamp
		_peers[peer_id] = rec
	intent_accepted.emit(peer_id, declared, stamp)
	if not is_self:
		intent_applied.emit(peer_id, declared, applied)
		_send_to(peer_id, {"type": MSG_INTENT_OK, "tick": stamp, "intent": declared,
			"applied": applied, "mana": mana_readback, "cooldown": cooldown_readback})
	return {"ok": true, "local": false, "code": "", "reason": "", "tick": stamp,
		"applied": applied, "mana": mana_readback, "cooldown": cooldown_readback}


## This side's path onto the gate. An offline session and the host's own body
## play locally and are never judged; a joined client sends its intent and
## hears the verdict later through `last_intent_ack` / `last_intent_error`.
func send_intent(intent: Dictionary) -> Dictionary:
	if role == Role.OFFLINE or role == Role.HOSTING:
		return {"ok": true, "local": true, "sent": false, "code": "", "reason": "", "tick": _tick}
	if _peer == null:
		var no_wire: String = REFUSAL_PREFIX + "intent %s: this session has no wire" % NetAuthority.REFUSE_NOT_JOINED
		last_intent_error = no_wire
		return {"ok": false, "local": false, "sent": false,
			"code": NetAuthority.REFUSE_NOT_JOINED, "reason": no_wire, "tick": -1}
	# The intent that leaves this side always names its band (see
	# `NetAuthority.declare_band`): the host should never have to guess.
	_send_to(1, {"type": MSG_INTENT, "intent": NetAuthority.declare_band(intent)})
	return {"ok": true, "local": false, "sent": true, "code": "", "reason": "", "tick": _tick}


## The host's judgement over one peer's pickup. Returns
## {ok, drop_id, items, code, reason}. The host resolves the peer's SEAT body
## and runs the one pickup door on it, so the credit is that player's inventory
## -- never a client-supplied id. A refusal names its code and the peer stays
## joined.
func submit_loot(peer_id: int, drop_id: String) -> Dictionary:
	if role == Role.OFFLINE:
		return {"ok": true, "local": true, "drop_id": drop_id, "items": [],
			"code": "", "reason": ""}
	if role != Role.HOSTING:
		var not_host: String = REFUSAL_PREFIX + "loot: this side is not the host"
		last_loot_error = not_host
		return {"ok": false, "local": false, "drop_id": drop_id, "items": [],
			"code": NetAuthority.REFUSE_NOT_HOST, "reason": not_host}
	var result: Dictionary = HostLootResolver.apply(peer_id, drop_id, self)
	if not bool(result.get("ok", false)):
		var code: String = str(result.get("code", ""))
		var reason: String = REFUSAL_PREFIX + "loot '%s' from peer %d: %s" % [
			code, peer_id, str(result.get("reason", ""))]
		last_loot_error = reason
		loot_refused.emit(peer_id, drop_id, code, reason)
		_send_to(peer_id, {"type": MSG_LOOT_REFUSED, "drop_id": drop_id,
			"code": code, "reason": reason})
		return {"ok": false, "local": false, "drop_id": drop_id, "items": [],
			"code": code, "reason": reason}
	var rows: Variant = result.get("items", [])
	var items: Array = rows if rows is Array else []
	loot_applied.emit(peer_id, drop_id, items)
	_send_to(peer_id, {"type": MSG_LOOT_OK, "drop_id": drop_id, "items": items})
	return {"ok": true, "local": false, "drop_id": drop_id, "items": items,
		"code": "", "reason": str(result.get("reason", ""))}


## The host's judgement over one peer's claimed step. Returns
## {ok, local, code, reason, distance, allowed, speed, cap}.
##
## The step is judged from the last position the host accepted for that peer; a
## FIRST claim is judged as one tick's travel from the host's own record of the
## body, so a peer cannot open a session with a teleport. An accepted step is
## stamped into `_agents` -- the host's record of where that body is, which is
## what the client's own correction settles to. A refusal names its code and
## never removes the peer.
func submit_move(peer_id: int, claim: Dictionary) -> Dictionary:
	if role == Role.OFFLINE:
		return {"ok": true, "local": true, "code": "", "reason": "",
			"distance": 0.0, "allowed": 0.0, "speed": 0.0, "cap": 0.0}
	if role != Role.HOSTING:
		var not_host: String = REFUSAL_PREFIX + "movement: this side is not the host"
		last_move_error = not_host
		return {"ok": false, "local": false, "code": NetAuthority.REFUSE_NOT_HOST,
			"reason": not_host, "distance": 0.0, "allowed": 0.0, "speed": 0.0, "cap": 0.0}
	if not _peers.has(peer_id):
		return _refuse_move(peer_id, NetAuthority.REFUSE_NOT_JOINED,
			"peer %d is not in the session roster" % peer_id, 0.0, 0.0, 0.0, 0.0)
	var agent: String = peer_agent(peer_id)
	var body = seat_body(peer_id)
	if body == null or agent.strip_edges().is_empty():
		return _refuse_move(peer_id, NetAuthority.REFUSE_ACTOR_NOT_LIVE,
			"peer %d has no seated body to move" % peer_id, 0.0, 0.0, 0.0, 0.0)
	var point: Variant = claim.get("p", null)
	if not (point is Vector3):
		return _refuse_move(peer_id, MovementLaw.REFUSE_BAD_CLAIM,
			"the claim carries no position", 0.0, 0.0, 0.0, 0.0)
	var yaw_value: Variant = claim.get("y", 0.0)
	if not (yaw_value is int or yaw_value is float):
		return _refuse_move(peer_id, MovementLaw.REFUSE_BAD_CLAIM,
			"the claim's facing is not a number", 0.0, 0.0, 0.0, 0.0)
	var yaw: float = float(yaw_value)
	if not is_finite(yaw):
		return _refuse_move(peer_id, MovementLaw.REFUSE_BAD_CLAIM,
			"the claim's facing is not a number", 0.0, 0.0, 0.0, 0.0)
	var cap: float = movement_cap(agent)
	var last: Dictionary = _last_move.get(peer_id, {})
	var from := Vector3.ZERO
	var elapsed: float = 0.0
	if last.is_empty():
		var held: Variant = _agents.get(agent, null)
		if not (held is Dictionary):
			return _refuse_move(peer_id, MovementLaw.REFUSE_NO_AUTHORITY,
				"the host holds no record of body '%s' to judge a first step from" % agent,
				0.0, 0.0, 0.0, cap)
		from = (held as Dictionary).get("p", Vector3.ZERO)
		elapsed = 1.0 / TICK_HZ
	else:
		from = last.get("p", Vector3.ZERO)
		elapsed = float(_tick - int(last.get("tick", _tick))) / TICK_HZ
	var verdict: Dictionary = MovementLaw.check_step(from, point, elapsed, cap)
	if not bool(verdict.get("ok", false)):
		return _refuse_move(peer_id, str(verdict.get("code", "")),
			str(verdict.get("detail", "")), float(verdict.get("distance", 0.0)),
			float(verdict.get("allowed", 0.0)), float(verdict.get("speed", 0.0)), cap)
	_last_move[peer_id] = {"p": point, "tick": _tick}
	var row: Dictionary = {}
	var published: Variant = _agents.get(agent, null)
	if published is Dictionary:
		row = (published as Dictionary).duplicate(true)
	row["p"] = point
	row["y"] = yaw
	row["cap"] = cap
	_agents[agent] = row
	last_move_error = ""
	movement_accepted.emit(peer_id, agent, float(verdict.get("distance", 0.0)),
		float(verdict.get("allowed", 0.0)))
	return {"ok": true, "local": false, "code": "", "reason": "",
		"distance": float(verdict.get("distance", 0.0)),
		"allowed": float(verdict.get("allowed", 0.0)),
		"speed": float(verdict.get("speed", 0.0)), "cap": cap}


func _refuse_move(peer_id: int, code: String, detail: String, distance: float,
		allowed: float, speed: float, cap: float) -> Dictionary:
	var reason: String = REFUSAL_PREFIX + "movement '%s' from peer %d: %s" % [code, peer_id, detail]
	last_move_error = reason
	movement_refused.emit(peer_id, code, reason)
	_send_to(peer_id, {"type": MSG_MOVE_REFUSED, "code": code, "reason": reason})
	return {"ok": false, "local": false, "code": code, "reason": reason,
		"distance": distance, "allowed": allowed, "speed": speed, "cap": cap}


## This side's path to the host's judgement: claim a step. Offline play and the
## host itself move locally and claim nothing. A joined client hears a refusal
## through `movement_refused` and `last_move_error`; an ACCEPTED step needs no
## echo -- the host's next published state carries the accepted position, and
## `reconcile_local` settles to it.
func send_move(position: Vector3, yaw: float = 0.0) -> Dictionary:
	if role == Role.OFFLINE or role == Role.HOSTING:
		return {"ok": true, "local": true, "sent": false, "code": "", "reason": ""}
	if _peer == null or not _joined_ok:
		var no_wire: String = REFUSAL_PREFIX + "movement: the handshake has not completed"
		last_move_error = no_wire
		return {"ok": false, "local": false, "sent": false,
			"code": NetAuthority.REFUSE_NOT_JOINED, "reason": no_wire}
	_send_to(1, {"type": MSG_MOVE, "p": position, "y": yaw, "tick": _tick})
	return {"ok": true, "local": false, "sent": true, "code": "", "reason": ""}


## Bind the one body this side presents for the id it claimed at its handshake.
## Only a joined side corrects one: a host and an offline session own their
## bodies outright.
func bind_local_body(body: Node3D) -> Dictionary:
	if body == null or not is_instance_valid(body):
		return {"ok": false, "reason": REFUSAL_PREFIX + "movement: no live body to correct"}
	_local_body = body
	return {"ok": true, "reason": ""}


func unbind_local_body() -> void:
	_local_body = null


## Correct this side's own body toward the host's published position, one step.
## Returns {ok, mode, gap_before, gap_after, code, reason}. Only a joined side
## has an authority to settle to; a joined side with no bound body, or with no
## published row for the id it claimed, is refused BY NAME rather than left to
## guess.
func reconcile_local(delta: float = 0.0) -> Dictionary:
	if role != Role.JOINED:
		# Only a joined side has an authority to settle to. A host and an
		# offline session own their bodies, so asking them to correct one is a
		# named refusal, not a silent no-op.
		return _refuse_settle(NetAuthority.REFUSE_NOT_JOINED,
			"this side is not joined, so it has no authority to settle to")
	if _local_body == null or not is_instance_valid(_local_body):
		return _refuse_settle(MovementLaw.REFUSE_NO_BODY,
			"no local body is bound to correct")
	var agent: String = agent_id.strip_edges()
	var held: Variant = _agents.get(agent, null) if not agent.is_empty() else null
	if not (held is Dictionary):
		return _refuse_settle(MovementLaw.REFUSE_NO_AUTHORITY,
			"the host has published nothing for body '%s'" % agent)
	var rec: Dictionary = held
	var target: Vector3 = rec.get("p", Vector3.ZERO)
	var target_yaw: float = float(rec.get("y", 0.0))
	var current: Vector3 = _local_body.global_position
	var decision: Dictionary = MovementLaw.settle(current, target, delta)
	var mode: String = str(decision.get("mode", MovementLaw.MODE_HOLD))
	var k: float = float(decision.get("k", 0.0))
	if mode != MovementLaw.MODE_HOLD:
		_local_body.global_position = decision.get("position", current)
		_local_body.rotation.y = lerp_angle(_local_body.rotation.y, target_yaw, k)
	var gap_before: float = float(decision.get("gap", 0.0))
	var gap_after: float = _local_body.global_position.distance_to(target)
	last_settle = {"mode": mode, "gap_before": gap_before, "gap_after": gap_after,
		"at": Time.get_ticks_msec()}
	movement_settled.emit(gap_before, gap_after, mode)
	return {"ok": true, "mode": mode, "gap_before": gap_before,
		"gap_after": gap_after, "code": "", "reason": ""}


func _refuse_settle(code: String, detail: String) -> Dictionary:
	var reason: String = REFUSAL_PREFIX + "movement '%s': %s" % [code, detail]
	last_move_error = reason
	last_settle = {}
	return {"ok": false, "mode": "", "gap_before": 0.0, "gap_after": 0.0,
		"code": code, "reason": reason}


## This side's path to the host's loot door. Offline and the host's own seat
## pick up locally; a joined client sends the request and hears the verdict
## through `loot_acknowledged` / `loot_refused`.
func request_loot(drop_id: String) -> Dictionary:
	if role == Role.OFFLINE or role == Role.HOSTING:
		return {"ok": true, "local": true, "sent": false, "drop_id": drop_id,
			"code": "", "reason": ""}
	if _peer == null or not _joined_ok:
		var no_wire: String = REFUSAL_PREFIX + "loot: the handshake has not completed"
		last_loot_error = no_wire
		return {"ok": false, "local": false, "sent": false, "drop_id": drop_id,
			"code": NetAuthority.REFUSE_NOT_JOINED, "reason": no_wire}
	_send_to(1, {"type": MSG_LOOT, "drop_id": drop_id})
	return {"ok": true, "local": false, "sent": true, "drop_id": drop_id,
		"code": "", "reason": ""}


func close(reason: String = "closed by caller") -> void:
	if _peer != null:
		_peer.close()
		_peer = null
	_gone_peers.clear()
	role = Role.OFFLINE
	_joined_ok = false
	_awaiting_welcome = false
	_self_tick = 0
	_peers.clear()
	_seat_bodies.clear()
	_last_move.clear()
	_drops.clear()
	last_drops_tick = 0
	_local_body = null
	last_move_error = ""
	last_settle = {}
	_roster = []
	_prediction = {}
	last_loot_ack = {}
	last_loot_error = ""
	_roster_signature = ""
	_roster_resend_accum = 0.0
	roster_revision = 0
	roster_messages = 0
	close_reason = reason


## Record what a joined cast applied locally, so the host's verdict can settle
## it. Only a joined side predicts; the host and an offline session record
## nothing. `caster`, `skill`, `mana_before` and `cooldown_before` are the
## readout half: the kinds of value the ack cannot be compared against unless
## the client remembers what its own prediction did.
func begin_prediction(target, applied: float, intent: Dictionary,
		caster = null, skill = null, mana_before: int = -1,
		cooldown_before: float = -1.0) -> void:
	if role != Role.JOINED:
		return
	_prediction = {"target": target, "amount": float(applied),
		"intent": intent.duplicate(true) if intent is Dictionary else {},
		"caster": caster, "skill": skill, "mana_before": int(mana_before),
		"cooldown_before": float(cooldown_before)}


## The host confirmed the cast: move the predicted target to the authoritative
## number by applying only the difference. Both numbers are signed health
## deltas, so a mend (negative) settles by healing the gap the host did not.
## A whiff or a full-health mend (applied 0) undoes the whole prediction, which
## is exactly what "the host saw nothing change" means.
func _settle_prediction(applied: float) -> void:
	if _prediction.is_empty():
		return
	var predicted := float(_prediction.get("amount", 0.0))
	var target = _prediction.get("target", null)
	_prediction = {}
	if not is_instance_valid(target):
		return
	var delta := applied - predicted
	if absf(delta) < 0.001:
		return
	_apply_health_delta(target, delta)
	prediction_reconciled.emit(predicted, applied)


## The host refused the intent after it was predicted: put the predicted
## amount back, and put the READOUT back with it. A refusal that arrives with
## nothing predicted (a gate refusal, which never ran a cast) restores nothing
## and says so through the code alone.
##
## A mend's prediction is NEGATIVE, so the health leg asks the SIZE of the
## delta, not its sign: a refused mend used to leave its heal standing because
## `predicted <= 0` read as "nothing happened".
func _rollback_prediction(code: String) -> void:
	if _prediction.is_empty():
		return
	var predicted := float(_prediction.get("amount", 0.0))
	var target = _prediction.get("target", null)
	var caster = _prediction.get("caster", null)
	var skill = _prediction.get("skill", null)
	var mana_before: int = int(_prediction.get("mana_before", -1))
	var cooldown_before: float = float(_prediction.get("cooldown_before", -1.0))
	_prediction = {}
	var restored := false
	if absf(predicted) > 0.001 and is_instance_valid(target):
		_apply_health_delta(target, -predicted)
		restored = true
	if _restore_readout(caster, skill, mana_before, cooldown_before):
		restored = true
	readback_rolled_back.emit(mana_before, cooldown_before)
	if restored:
		prediction_rolled_back.emit(predicted, code)


## Settle this side's readout to the host's numbers. Called BEFORE
## `_settle_prediction` clears the record, because the body and the skill the
## readout applies to live in it. A `-1` (or less) means the host could not
## answer for that term, so the client's own value stands -- a refusal to guess
## is always better than writing a zero the host never produced.
func _settle_readback(mana: int, cooldown: float) -> void:
	if _prediction.is_empty():
		return
	var caster = _prediction.get("caster", null)
	var skill = _prediction.get("skill", null)
	var touched := false
	if is_instance_valid(caster) and "current_mana" in caster and mana >= 0:
		if int(caster.current_mana) != mana:
			caster.current_mana = mana
			if caster.has_signal("mana_changed"):
				caster.mana_changed.emit(caster.current_mana, caster.max_mana)
		touched = true
	if skill != null and is_instance_valid(skill) and cooldown >= 0.0 \
			and skill.has_method("get_cooldown_remaining"):
		skill.remaining_cooldown = cooldown
		touched = true
	if touched:
		readback_settled.emit(mana, cooldown)


## Put a body's mana and a skill's cooldown back to the recorded values. Only
## a term the gate could read (>= 0) is written; nothing else is touched.
func _restore_readout(caster, skill, mana_before: int, cooldown_before: float) -> bool:
	var touched := false
	if is_instance_valid(caster) and "current_mana" in caster and mana_before >= 0:
		caster.current_mana = mana_before
		if caster.has_signal("mana_changed"):
			caster.mana_changed.emit(caster.current_mana, caster.max_mana)
		touched = true
	if skill != null and is_instance_valid(skill) and cooldown_before >= 0.0 \
			and skill.has_method("get_cooldown_remaining"):
		skill.remaining_cooldown = cooldown_before
		touched = true
	return touched


## Positive delta damages, negative heals, through the body's own doors.
func _apply_health_delta(target, delta: float) -> void:
	var amount := int(round(absf(delta)))
	if amount <= 0:
		return
	if delta > 0.0:
		if target.has_method("take_damage"):
			target.take_damage(amount, null, "", false)
		return
	if "health_component" in target and target.health_component != null \
			and target.health_component.has_method("heal"):
		target.health_component.heal(amount)
	elif target.has_method("heal"):
		target.heal(amount)


# --- the wire ------------------------------------------------------------

## HMAC-SHA256 of `text` under the session secret, lowercase hex. The
## handshake answer is this digest, so the secret itself never travels.
func _hmac_hex(secret: String, text: String) -> String:
	# HMACContext REFUSES an empty key (ERR_INVALID_PARAMETER, and an engine
	# ERROR line), so an open session's answer is empty by construction rather
	# than by an error nobody reads. The host skips the check for the same
	# session kind (see _handle_host_message).
	if secret.is_empty():
		return ""
	var hmac := HMACContext.new()
	hmac.start(HashingContext.HASH_SHA256, secret.to_utf8_buffer())
	hmac.update(text.to_utf8_buffer())
	return hmac.finish().hex_encode()


## `byte_count` cryptographically random bytes as lowercase hex. The nonce
## must not be predictable: a repeated nonce would let one captured answer
## be replayed on a later connection that was handed the same one.
func _random_hex(byte_count: int) -> String:
	return Crypto.new().generate_random_bytes(byte_count).hex_encode()


func _send_to(peer_id: int, message: Dictionary) -> void:
	if _peer == null:
		return
	_peer.set_target_peer(peer_id)
	_peer.put_packet(var_to_bytes(message))


## Log a refusal through GameLog when this session runs inside a tree with the
## autoload; a bare RefCounted probe has none, so the refusal still goes out on
## the wire and is counted in `refusals_sent`.
func _refusal_log(level: String, message: String) -> void:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return
	var gl = (ml as SceneTree).root.get_node_or_null("GameLog")
	if gl != null:
		gl.call(level, message)


## Host: greet a newly connected peer with a fresh nonce. The peer answers
## it in its hello; the nonce is single-use and never reused across peers.
func _on_enet_peer_connected(peer_id: int) -> void:
	var nonce := _random_hex(16)
	_challenges[peer_id] = nonce
	_send_to(peer_id, {"type": MSG_CHALLENGE, "nonce": nonce})


func _on_enet_peer_disconnected(peer_id: int) -> void:
	if not _gone_peers.has(peer_id):
		_gone_peers.append(peer_id)


func _reap_peers() -> void:
	if _peer == null:
		return
	var lost: bool = false
	for raw_id in _gone_peers:
		var id: int = int(raw_id)
		if _peers.has(id):
			_peers.erase(id)
			_last_move.erase(id)
			lost = true
			peer_left.emit(id)
	_gone_peers.clear()
	if lost:
		_send_roster()
	# A peer that is gone cannot keep a body the host resolves effects on.
	for id in _seat_bodies.keys():
		if not _peers.has(int(id)):
			_seat_bodies.erase(int(id))


## The drop rows a joined side may see: every drop within
## DROP_REPLICATE_RADIUS_M of a body this host SEATS, capped at DROP_ROWS_MAX.
## The host's own ground is its own; a peer needs the drops around the body it
## plays, which is exactly what a seat body is.
func _drop_rows() -> Array:
	var gls = _loot_service()
	if gls == null or not gls.has_method("get_drops_in_radius"):
		return []
	var rows: Array = []
	var seen: Dictionary = {}
	for peer_id in _seat_bodies.keys():
		var body = _seat_bodies[peer_id]
		if body == null or not is_instance_valid(body) or not (body is Node3D):
			continue
		var at: Vector3 = (body as Node3D).global_position
		for raw in gls.get_drops_in_radius(at, DROP_REPLICATE_RADIUS_M):
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			var id := str(row.get("id", ""))
			if id == "" or seen.has(id):
				continue
			seen[id] = true
			var items: Variant = row.get("items", [])
			rows.append({"id": id, "position": row.get("position", Vector3.ZERO),
				"items": (items as Array).size() if items is Array else 0})
			if rows.size() >= DROP_ROWS_MAX:
				return rows
	return rows


## Rebuild this side's mirror from a state's drop rows. A row missing from the
## packet is GONE -- lifted, expired, or out of the published radius -- so no
## removal message has to exist, and a client cannot press a drop the host no
## longer holds.
func _apply_drop_rows(rows: Array) -> void:
	var next: Dictionary = {}
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var id := str(row.get("id", ""))
		if id == "":
			continue
		next[id] = {"position": row.get("position", Vector3.ZERO),
			"items": int(row.get("items", 0))}
	_drops = next
	last_drops_tick = _tick
	drops_updated.emit(_drops.duplicate(true), _tick)


## The ground-loot service on this side, or null (a bare --script test may have
## none). Read from the tree every time: the service is an autoload, and a
## NetSession is not in the tree.
func _loot_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	var tree := ml as SceneTree
	if tree.root == null:
		return null
	return tree.root.get_node_or_null("GroundLootService")


func _broadcast_state() -> void:
	if _peer == null or _peers.is_empty():
		return
	# The ground drops ride this message, not a stream of their own: a drop is
	# world state, it changes rarely, and a peer's mirror should be exactly as
	# fresh as the transforms beside it. The key is optional on the wire (an
	# older reader ignores it), so the protocol version stays where it is: the
	# agent and roster shapes did not move.
	var payload := {"type": MSG_STATE, "tick": _tick, "agents": _agents,
		"drops": _drop_rows()}
	# One packet per accepted peer. The engine's broadcast target is a
	# SceneMultiplayer convention; on a raw packet peer the id is explicit, and
	# naming each recipient also keeps a refused peer from ever hearing state.
	for id in _peers.keys():
		_send_to(int(id), payload)


func _drain() -> void:
	if _peer == null:
		return
	# A handler may CLOSE this side: a refusal from the host nulls `_peer` while
	# this loop still holds packets. Read the peer once, stop the loop when it is
	# gone, and never call a method on the null it left behind.
	var peer: ENetMultiplayerPeer = _peer
	while peer != null and peer.get_available_packet_count() > 0:
		var from: int = peer.get_packet_peer()
		var bytes: PackedByteArray = peer.get_packet()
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
		if _peer == null:
			break


func _handle_message(from: int, message: Dictionary) -> void:
	var kind: String = str(message.get("type", ""))
	if role == Role.HOSTING:
		_handle_host_message(from, kind, message)
	elif role == Role.JOINED:
		_handle_client_message(kind, message)
	else:
		return


func _handle_host_message(from: int, kind: String, message: Dictionary) -> void:
	if kind == MSG_INTENT:
		var wire_intent: Variant = message.get("intent", {})
		submit_intent(from, wire_intent if wire_intent is Dictionary else {})
		return
	if kind == MSG_LOOT:
		submit_loot(from, str(message.get("drop_id", "")))
		return
	if kind == MSG_MOVE:
		# The claim is judged against the host's record and clock, never against
		# anything the packet says about time passing.
		submit_move(from, {"p": message.get("p", null),
			"y": message.get("y", 0.0), "tick": message.get("tick", -1)})
		return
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
	# THE CHALLENGE ANSWER. The hello carries HMAC(secret, nonce), never the
	# secret; a missing nonce means the peer skipped the challenge, and a
	# mismatched digest is a wrong secret. The nonce is consumed here, so the
	# same answer cannot be replayed on this connection.
	var nonce := str(_challenges.get(from, ""))
	_challenges.erase(from)
	if nonce.is_empty():
		_refuse(from, "expected a challenge from this session first")
		return
	# AN OPEN SESSION has no secret, so it has nothing to prove: a lobby with
	# no password is a LAN session, and HMAC under an empty key is an engine
	# error rather than an answer. The challenge still costs the round trip and
	# the nonce is still consumed; the moment a secret is set, the answer is
	# required. (A secret-less session that DEMANDED an answer refused every
	# guest -- test_net_lobby's seat leg caught it.)
	if not _secret.is_empty():
		var answer := str(message.get("response", "")).to_lower()
		var expected_answer := _hmac_hex(_secret, nonce)
		if answer.is_empty() or expected_answer != answer:
			_refuse(from, "wrong secret")
			return
	# THE ROOM CAP. A guest past MAX_CLIENTS is refused by name; it never
	# enters the roster and the host logs the refusal.
	if _peers.size() >= MAX_CLIENTS:
		_refuse(from, "session full (%d clients)" % MAX_CLIENTS)
		return
	var claimed_agent: String = str(message.get("agent", "")).strip_edges()
	var claim_refusal: String = _hello_refusal(from, claimed_agent)
	if not claim_refusal.is_empty():
		_refuse(from, claim_refusal)
		return
	_peers[from] = {"agent": claimed_agent, "tick": 0}
	_send_to(from, {"type": MSG_WELCOME, "peer_id": from, "tick": _tick,
		"version": protocol_version})
	peer_joined.emit(from)
	# The welcome is one peer's business; the roster is everyone's, and it is
	# what makes a guest's seat list equal to the host's.
	_send_roster()


## Why the host refuses a peer's claimed body id at its handshake, or "" when
## the claim is accepted. One body id belongs to one peer and never to the
## host's own body: a duplicate claim would let an early peer be seated under a
## later player's id (`bind_seat_for_body`) and cast as that player. An empty
## claim is accepted: it seats no body at all and is only a roster row.
func _hello_refusal(from: int, claimed_agent: String) -> String:
	if claimed_agent.length() > MAX_AGENT_ID_CHARS:
		return "body id claimed by peer %d is longer than %d characters" % [from, MAX_AGENT_ID_CHARS]
	if claimed_agent.is_empty():
		return ""
	if claimed_agent == str(agent_id).strip_edges():
		return "peer %d claimed the host's own body id '%s'" % [from, claimed_agent]
	var peers: Array = _peers.keys()
	peers.sort()
	for raw in peers:
		var other := int(raw)
		if other == from:
			continue
		if str((_peers[raw] as Dictionary).get("agent", "")) == claimed_agent:
			return "body id '%s' claimed by peer %d is already claimed by peer %d" % [claimed_agent, from, other]
	return ""


func _refuse(peer_id: int, why: String) -> void:
	var reason: String = REFUSAL_PREFIX + why
	_send_to(peer_id, {"type": MSG_REFUSED, "reason": reason})
	last_error = reason
	refusals_sent += 1
	_refusal_log("warn", "NetSession: refused peer %d: %s" % [peer_id, reason])
	# The host keeps its own world; it only stops speaking to this peer.
	_peers.erase(peer_id)
	_seat_bodies.erase(peer_id)
	peer_left.emit(peer_id)
	# A refusal at the handshake took no seat, so this publish changes nothing
	# and the revision stays where it was.
	_send_roster()


## The guest's hello for one challenge nonce. It carries the ANSWER, never
## the secret itself: the whole point of the challenge is that a sniffed
## hello is useless on the next connection.
func _hello_message(nonce: String) -> Dictionary:
	return {"type": MSG_HELLO, "version": protocol_version,
		"response": _hmac_hex(_secret, nonce), "agent": agent_id}


func _handle_client_message(kind: String, message: Dictionary) -> void:
	if kind == MSG_CHALLENGE:
		if _awaiting_welcome:
			return
		var nonce := str(message.get("nonce", ""))
		if nonce.is_empty():
			return
		_awaiting_welcome = true
		_handshake_started_ms = Time.get_ticks_msec()
		_send_to(1, _hello_message(nonce))
		return
	if kind == MSG_REFUSED:
		last_error = str(message.get("reason", REFUSAL_PREFIX + "refused without a reason"))
		role = Role.OFFLINE
		_joined_ok = false
		_awaiting_welcome = false
		_roster = []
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
	if kind == MSG_INTENT_OK:
		var accepted_intent: Variant = message.get("intent", {})
		last_intent_ack = {"tick": int(message.get("tick", -1)),
			"intent": accepted_intent.duplicate(true) if accepted_intent is Dictionary else {},
			"applied": float(message.get("applied", 0.0)),
			"mana": int(message.get("mana", -1)),
			"cooldown": float(message.get("cooldown", -1.0))}
		# Readout first: `_settle_prediction` clears the record the readout
		# applies to (the caster body and the runtime skill).
		_settle_readback(int(last_intent_ack.get("mana", -1)),
			float(last_intent_ack.get("cooldown", -1.0)))
		_settle_prediction(float(last_intent_ack.get("applied", 0.0)))
		last_intent_error = ""
		intent_acknowledged.emit(int(last_intent_ack.get("tick", -1)))
		return
	if kind == MSG_INTENT_REFUSED:
		# A refused intent is not a refused session: the peer stays joined.
		var refused_code: String = str(message.get("code", ""))
		last_intent_error = str(message.get("reason", REFUSAL_PREFIX + "intent %s" %
			str(message.get("code", "?"))))
		_rollback_prediction(refused_code)
		intent_refused.emit(_peer.get_unique_id() if _peer != null else 0,
			refused_code, last_intent_error)
		return
	if kind == MSG_LOOT_OK:
		var drop_name: String = str(message.get("drop_id", ""))
		var rows: Variant = message.get("items", [])
		var credited: Array = rows if rows is Array else []
		last_loot_ack = {"drop_id": drop_name, "items": credited.duplicate(true)}
		last_loot_error = ""
		loot_acknowledged.emit(drop_name, credited)
		return
	if kind == MSG_LOOT_REFUSED:
		# A refused pickup is not a refused session: the peer stays joined and
		# nothing moved on this side.
		var refused_drop: String = str(message.get("drop_id", ""))
		var loot_code: String = str(message.get("code", ""))
		last_loot_error = str(message.get("reason", REFUSAL_PREFIX + "loot %s" % loot_code))
		loot_refused.emit(_peer.get_unique_id() if _peer != null else 0,
			refused_drop, loot_code, last_loot_error)
		return
	if kind == MSG_MOVE_REFUSED:
		# A refused STEP is not a refused session: the peer stays joined, and the
		# host's next published position is what pulls the body back. Nothing is
		# rolled back here -- the position was the client's own prediction, and
		# the authority for it is the next state.
		var move_code: String = str(message.get("code", ""))
		last_move_error = str(message.get("reason", REFUSAL_PREFIX + "movement %s" % move_code))
		last_settle = {}
		movement_refused.emit(_peer.get_unique_id() if _peer != null else 0,
			move_code, last_move_error)
		return
	if kind == MSG_STATE:
		_tick = int(message.get("tick", 0))
		var incoming: Variant = message.get("agents", {})
		_agents = incoming.duplicate(true) if incoming is Dictionary else {}
		# The host's ground drops ride the same state, so a peer's mirror is
		# exactly as fresh as the transforms it plays with. A state that names
		# no drop rows is a host with nothing on its ground -- the mirror is
		# rebuilt, never merged, so nothing stale survives.
		var drop_rows: Variant = message.get("drops", null)
		if drop_rows is Array:
			_apply_drop_rows(drop_rows)
		agents_updated.emit(_agents, _tick)
		return
	if kind == MSG_ROSTER:
		# Take the list whole, resend or not: a client holds no history, so the
		# message that arrives is the truth, and its revision says which truth.
		var peers: Variant = message.get("peers", [])
		_roster = peers.duplicate(true) if peers is Array else []
		roster_revision = int(message.get("revision", 0))
		roster_messages += 1
		roster_updated.emit(_roster.duplicate(true))
