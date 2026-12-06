## test_net_roster.gd - the host's roster reaches its clients.
##
## Round 23 gave the session a lobby, but a guest could only ever see ITSELF:
## `peer_ids()` is the host's table and a joined client has no copy of it. This
## gate pins the one published list:
##   1 THE HOST'S LIST. A joined peer appears in `roster()` with the body it
##     claimed at its handshake.
##   2 THE GUEST SEES THE SAME LIST, BY VALUE. Not "a list that happens to hold
##     one row": the guest's rows equal the host's rows, and its row carries
##     the body the HOST recorded. (ENet gives a client's unique id the same
##     number the host lists, so the id alone proves nothing -- the proof that
##     it is a published copy is leg 3: an established guest learns a
##     newcomer it has never met.)
##   3 A LATE JOINER CATCHES UP. A second client that joins after the first
##     receives the roster it missed, including a peer that claimed no body
##     (that row's agent is empty, never a guessed handle).
##   4 IT SHRINKS ON BOTH SIDES. When a peer leaves, the host's list and every
##     remaining client's copy lose exactly that row.
##   5 OFFLINE HOLDS NOTHING. A session nobody opened answers an empty list.
##   6 A READER CANNOT MUTATE THE LIST. `roster()` hands out copies.
##
## What this does NOT hold: authority over combat or loot, prediction, two
## machines, or a roster that survives its host.
##
## Run:
##   sh ./scripts/godot_test_runner.sh test_net_roster -j 1
##
## Exit 0 = every leg passed. Any FAIL exits 1.
extends SceneTree

const PORT: int = 18115
const SECRET: String = "roster"
const HERO: String = "hero"

var _pass: int = 0
var _fail: int = 0
var _host: NetSession = null
var _guest: NetSession = null
var _late: NetSession = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== NET ROSTER ===")

	# --- 5. offline holds nothing (measured before any session exists) ------
	var idle: NetSession = NetSession.new()
	_check(idle.roster().is_empty(), "an offline session holds no roster", str(idle.roster()))

	# --- A. a host and one guest who claims a body -------------------------
	_host = NetSession.new()
	var h: Dictionary = _host.host(PORT, SECRET)
	_check(bool(h.get("ok", false)), "a host binds %d" % PORT, str(h.get("reason", "")))
	_guest = NetSession.new()
	_guest.agent_id = HERO
	var g: Dictionary = _guest.join("127.0.0.1", PORT, SECRET)
	_check(bool(g.get("ok", false)), "a guest reaches the host", str(g.get("reason", "")))
	_check(_drive(4000), "the guest's handshake completes")

	# --- 1. the host's list ------------------------------------------------
	var host_rows: Array = _host.roster()
	_check(host_rows.size() == 1, "the host lists the one joined peer", str(host_rows))
	var host_peer: int = int(_host.peer_ids()[0]) if not _host.peer_ids().is_empty() else 0
	_check(_row_for(host_rows, host_peer) != null,
		"and the row names the peer id the session reports", "%d / %s" % [host_peer, str(host_rows)])
	_check(_agent_for(host_rows, host_peer) == HERO,
		"the row carries the body the peer claimed at its handshake",
		_agent_for(host_rows, host_peer))

	# --- 2. the guest sees the same list, by value --------------------------
	var guest_rows: Array = _guest.roster()
	_check(guest_rows.size() == host_rows.size(),
		"the guest's list holds as many rows as the host's",
		"guest=%s host=%s" % [str(guest_rows), str(host_rows)])
	_check(var_to_str(guest_rows) == var_to_str(host_rows),
		"the guest's rows equal the host's rows by value",
		"guest=%s host=%s" % [str(guest_rows), str(host_rows)])
	var guest_id: int = int(_guest.status().get("peer_id", 0))
	_check(_row_for(guest_rows, guest_id) != null,
		"the row's peer id is the one the host assigned this client",
		"guest_id=%d rows=%s" % [guest_id, str(guest_rows)])
	_check(_agent_for(guest_rows, guest_id) == HERO,
		"and its body is the host's record of the handshake claim",
		_agent_for(guest_rows, guest_id))

	# --- 6. a reader cannot mutate the list --------------------------------
	guest_rows.clear()
	_check(not _guest.roster().is_empty(),
		"clearing the array a reader was handed does not empty the session",
		str(_guest.roster()))

	# --- 3. a late joiner catches up --------------------------------------
	_late = NetSession.new()
	var l: Dictionary = _late.join("127.0.0.1", PORT, SECRET)
	_check(bool(l.get("ok", false)), "a late guest reaches the host", str(l.get("reason", "")))
	_check(_drive(4000), "the late guest's handshake completes")
	_check(_host.roster().size() == 2, "the host now lists two peers", str(_host.roster()))
	var late_rows: Array = _late.roster()
	_check(late_rows.size() == 2, "the late guest received the roster it missed", str(late_rows))
	_check(_guest.roster().size() == 2,
		"the established guest learned the newcomer it never met", str(_guest.roster()))
	_check(_row_for(late_rows, host_peer) != null,
		"including the peer that joined before it", str(late_rows))
	var late_id: int = _peer_id_of(_late)
	_check(_agent_for(late_rows, late_id) == "",
		"a peer that claimed no body has an empty handle, not a guessed one",
		_agent_for(late_rows, late_id))
	_check(var_to_str(_guest.roster()) == var_to_str(late_rows),
		"both guests hold the same rows once the second arrives",
		"guest=%s late=%s" % [str(_guest.roster()), str(late_rows)])

	# --- 4. it shrinks on both sides --------------------------------------
	_guest.close("left the session")
	_drive_until(func() -> bool: return _host.roster().size() == 1, 4000)
	_check(_host.roster().size() == 1, "the host's list lost the peer that left", str(_host.roster()))
	_check(_row_for(_host.roster(), host_peer) == null, "and lost exactly that row", str(_host.roster()))
	_drive_until(func() -> bool: return _late.roster().size() == 1, 4000)
	_check(_late.roster().size() == 1,
		"the remaining guest's copy lost the same row", str(_late.roster()))
	_check(_row_for(_late.roster(), late_id) != null,
		"and keeps its own", str(_late.roster()))

	_host.close("test done")
	_late.close("test done")
	_finish()


# --- helpers ---------------------------------------------------------------

func _row_for(rows: Array, peer_id: int) -> Variant:
	for row in rows:
		if row is Dictionary and int(row.get("peer_id", -1)) == peer_id:
			return row
	return null


func _agent_for(rows: Array, peer_id: int) -> String:
	var row: Variant = _row_for(rows, peer_id)
	if row is Dictionary:
		return str(row.get("agent", ""))
	return ""


func _peer_id_of(session: NetSession) -> int:
	return int(session.status().get("peer_id", 0))


func _drive(ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if _guest != null and bool(_guest.status().get("joined", false)):
			if _late == null or bool(_late.status().get("joined", false)):
				return true
	return false


func _drive_until(cond: Callable, ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if cond.call():
			return


func _accumulate(steps: int, delta: float) -> void:
	for i in steps:
		if _host != null:
			_host.poll(delta)
		if _guest != null:
			_guest.poll(delta)
		if _late != null:
			_late.poll(delta)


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
		print("=== NET ROSTER: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== NET ROSTER: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
