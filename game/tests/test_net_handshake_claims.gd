## test_net_handshake_claims.gd - one body id belongs to one peer.
##
## Red-team finding #407. The handshake used to store whatever body id a peer
## sent. A peer that joined earlier could claim a later player's body id and be
## seated under it (`bind_seat_for_body`), and a peer could claim the host's own
## body id. The fix refuses such a hello by name, and refuses a second seat on
## a body another peer already holds.
##
## Legs:
##   A  a guest who claims a free body id joins and its claim lands in the roster.
##   B  a second guest who claims the same body id is refused by name and never
##      joins; the first claimant keeps its row.
##   C  a guest who claims the host's own body id is refused by name.
##   D  a claim longer than the cap is refused by name.
##   E  a peer that claims no body id still joins (a roster row with an empty
##      agent), as the roster gate already expects.
##   F  bind_seat_body refuses a body already seated to another peer.
##
## Run: sh ./scripts/godot_test_runner.sh test_net_handshake_claims -j 1
## Exit 0 = every leg passed. Any FAIL exits 1.
extends SceneTree

const PORT: int = 18167
const SECRET: String = "claims"
const HOST_HERO: String = "claims_host"
const HERO: String = "claims_hero"
const OTHER: String = "claims_other"
const HANDSHAKE_MS: int = 15000

var _pass: int = 0
var _fail: int = 0
var _host: NetSession = null
var _guest: NetSession = null
var _dupe: NetSession = null
var _host_claim: NetSession = null
var _long: NetSession = null
var _nameless: NetSession = null
var _other: NetSession = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== NET HANDSHAKE CLAIMS ===")

	_host = NetSession.new()
	_host.agent_id = HOST_HERO
	var h: Dictionary = _host.host(PORT, SECRET)
	_check(bool(h.get("ok", false)), "a host binds %d" % PORT, str(h.get("reason", "")))

	# --- A. a free body id is accepted -------------------------------------
	_guest = NetSession.new()
	_guest.agent_id = HERO
	_guest.join("127.0.0.1", PORT, SECRET)
	var joined: bool = _drive_until(func() -> bool: return bool(_guest.status().get("joined", false)), HANDSHAKE_MS)
	_check(joined, "a guest with a free body id joins")
	_check(_host.peer_ids().size() == 1, "the host lists the one accepted peer", str(_host.peer_ids()))
	var guest_peer: int = _peer_id_of(_guest)
	_check(_agent_for(_host.roster(), guest_peer) == HERO,
		"the host recorded the guest's claimed body id", _agent_for(_host.roster(), guest_peer))

	# --- B. a duplicate claim is refused -----------------------------------
	_dupe = NetSession.new()
	_dupe.agent_id = HERO
	_dupe.join("127.0.0.1", PORT, SECRET)
	var dupe_refused: bool = _drive_until(func() -> bool: return not bool(_dupe.status().get("joined", false)) \
		and str(_dupe.status().get("last_error", "")) != "", HANDSHAKE_MS)
	var dupe_reason: String = str(_dupe.status().get("last_error", ""))
	_check(dupe_refused, "a second guest claiming the same body id is refused", dupe_reason)
	_check(dupe_reason.contains("already claimed by peer"),
		"the refusal names the duplicate claim", dupe_reason)
	_check(not _host.peer_ids().has(_peer_id_of(_dupe)) or _peer_id_of(_dupe) == 0,
		"the refused duplicate never enters the host roster", str(_host.peer_ids()))
	_check(_host.peer_ids().size() == 1, "the first claimant keeps its roster row", str(_host.peer_ids()))
	_check(_agent_for(_host.roster(), guest_peer) == HERO,
		"the first claimant still owns the body id", _agent_for(_host.roster(), guest_peer))

	# --- C. the host's own body id is refused ------------------------------
	_host_claim = NetSession.new()
	_host_claim.agent_id = HOST_HERO
	_host_claim.join("127.0.0.1", PORT, SECRET)
	var host_refused: bool = _drive_until(func() -> bool: return not bool(_host_claim.status().get("joined", false)) \
		and str(_host_claim.status().get("last_error", "")) != "", HANDSHAKE_MS)
	var host_reason: String = str(_host_claim.status().get("last_error", ""))
	_check(host_refused, "a guest claiming the host's body id is refused", host_reason)
	_check(host_reason.contains("host's own body id"),
		"the refusal names the host's body id", host_reason)

	# --- D. an over-long claim is refused ----------------------------------
	_long = NetSession.new()
	_long.agent_id = "a".repeat(NetSession.MAX_AGENT_ID_CHARS + 1)
	_long.join("127.0.0.1", PORT, SECRET)
	var long_refused: bool = _drive_until(func() -> bool: return not bool(_long.status().get("joined", false)) \
		and str(_long.status().get("last_error", "")) != "", HANDSHAKE_MS)
	var long_reason: String = str(_long.status().get("last_error", ""))
	_check(long_refused, "a body id past the length cap is refused", long_reason)
	_check(long_reason.contains("longer than %d" % NetSession.MAX_AGENT_ID_CHARS),
		"the refusal names the length cap", long_reason)

	# --- E. an empty claim still joins as a roster row ---------------------
	_nameless = NetSession.new()
	_nameless.agent_id = ""
	_nameless.join("127.0.0.1", PORT, SECRET)
	var nameless_joined: bool = _drive_until(func() -> bool: return bool(_nameless.status().get("joined", false)), HANDSHAKE_MS)
	_check(nameless_joined, "a guest with no body claim still joins")
	var nameless_peer: int = _peer_id_of(_nameless)
	_check(_agent_for(_host.roster(), nameless_peer) == "",
		"its roster row carries an empty agent", _agent_for(_host.roster(), nameless_peer))

	# --- F. one body cannot be seated to two peers -------------------------
	_other = NetSession.new()
	_other.agent_id = OTHER
	_other.join("127.0.0.1", PORT, SECRET)
	var other_joined: bool = _drive_until(func() -> bool: return bool(_other.status().get("joined", false)), HANDSHAKE_MS)
	_check(other_joined, "a second guest with a different free body id joins")
	var other_peer: int = _peer_id_of(_other)
	var body := Node3D.new()
	var first: Dictionary = _host.bind_seat_body(guest_peer, body)
	_check(bool(first.get("ok", false)), "a body seats to its claimed peer", str(first.get("reason", "")))
	var second: Dictionary = _host.bind_seat_body(other_peer, body)
	_check(not bool(second.get("ok", true)),
		"a body already seated cannot seat to a second peer", str(second.get("reason", "")))
	_check(str(second.get("reason", "")).contains("already seated by peer %d" % guest_peer),
		"the second seat is refused by name", str(second.get("reason", "")))
	_check(_host.seat_body(guest_peer) == body, "the first peer keeps its seat")
	body.free()

	_finish()


# --- helpers ---------------------------------------------------------------

func _agent_for(rows: Array, peer_id: int) -> String:
	for row in rows:
		if row is Dictionary and int(row.get("peer_id", -1)) == peer_id:
			return str(row.get("agent", ""))
	return ""


func _peer_id_of(session: NetSession) -> int:
	return int(session.status().get("peer_id", 0))


func _drive_until(cond: Callable, ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if cond.call():
			return true
	return false


func _accumulate(steps: int, delta: float) -> void:
	for i in steps:
		for session in [_host, _guest, _dupe, _host_claim, _long, _nameless, _other]:
			if session != null:
				session.poll(delta)


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _finish() -> void:
	print("")
	if _fail == 0:
		print("=== NET HANDSHAKE CLAIMS: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== NET HANDSHAKE CLAIMS: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
