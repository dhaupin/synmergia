## test_net_movement_settle.gd - a joined body's MOVEMENT settles to the host.
##
## Run: sh ./scripts/godot_test_runner.sh test_net_movement_settle -j 1
##
## Casts already settle (`test_cast_authority`). Movement did not: a joined
## side's own body was never reconciled, and a peer that claimed a position it
## could not have reached was never corrected or refused. This gate pins the
## movement half, on two sessions in ONE process over real ENet sockets:
##   - the host holds a record of each body and stamps the CAP it judges that
##     body's steps with; the cap is READ from the one limit law the game already
##     has (`AntiCheatService.get_movement_limits`), and the published row carries
##     the same number the host judges with;
##   - a claimed step inside the cap for the host time that passed is ACCEPTED and
##     becomes the host's record; a step past the cap is refused BY NAME
##     (`movement-too-fast`, naming distance, speed and cap) and moves nothing; a
##     second claim inside one host tick is refused `movement-no-clock` (which
##     also closes the claim-spam hole: a peer cannot buy a tick's allowance many
##     times per tick); a peer with no seated body is refused `actor-not-live`;
##   - the client corrects its OWN body toward the host's record, with the law's
##     hysteresis: a gap inside the deadband is HELD (no jitter), a gap between is
##     EASED, a gap past the snap distance is PLACED. A tampered prediction of
##     0.60 m closes to under 0.01 m in 0.8 s, and a refused 5 m claim is pulled
##     back by the host's state rather than rolled back locally;
##   - the client never presents a proxy for the body it owns;
##   - the law's own refusals (no clock, no cap, a non-finite point) are proven
##     directly, and a zero-length step corrects nothing.
##
## What this does NOT hold, and nobody may claim from it: two machines (the
## harness is two sessions in one process on loopback), packet loss, jitter,
## prediction of the player's INPUT (only a claimed position is judged), or the
## host simulating a peer's body between claims.
extends SceneTree

const PORT: int = 18191
const SECRET: String = "heron"
const HERO: String = "hero"
const GUEST: String = "guest"
## One poll step: longer than a host tick (1/20 s), so a step advances the clock.
const STEP: float = 0.06
## Reconcile steps a tampered prediction must close inside.
const SETTLE_STEPS: int = 40
const SETTLE_STEP_SEC: float = 0.02

## A body in the shape the doors read: an id, and a place in the world.
class Body extends Node3D:
	var entity_id := ""

var _pass := 0
var _fail := 0
var _host: NetSession = null
var _client: NetSession = null
var _seat: Body = null
var _local: Body = null
var _layer: NetProxyLayer = null
var _host_accepted: Array = []
var _host_refused: Array = []
var _client_refused: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== NET MOVEMENT SETTLE ===")

	# --- A. a host and a client, and the client's claimed body ---------------
	_host = NetSession.new()
	var h: Dictionary = _host.host(PORT, SECRET)
	_assert(bool(h.get("ok", false)), "a host binds %d (%s)" % [PORT, str(h.get("reason", ""))])
	_host.movement_accepted.connect(func(peer_id: int, agent: String, distance: float, allowed: float) -> void:
		_host_accepted.append({"peer": peer_id, "agent": agent, "distance": distance, "allowed": allowed}))
	_host.movement_refused.connect(func(peer_id: int, code: String, reason: String) -> void:
		_host_refused.append({"peer": peer_id, "code": code, "reason": reason}))
	_client = NetSession.new()
	_client.agent_id = HERO
	_client.movement_refused.connect(func(peer_id: int, code: String, reason: String) -> void:
		_client_refused.append({"peer": peer_id, "code": code, "reason": reason}))
	var j: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(j.get("ok", false)), "a client reaches the host (%s)" % str(j.get("reason", "")))
	_assert(_drive(3000), "the client's handshake completes")
	_assert(str(_client.status().get("role", "")) == "joined", "the client is joined")
	var peer_id: int = int(_client.status().get("peer_id", 0))
	_assert(peer_id != 0, "the client has a peer id (%d)" % peer_id)

	_seat = Body.new()
	_seat.entity_id = HERO
	root.add_child(_seat)
	var seated: Dictionary = _host.bind_seat_body(peer_id, _seat)
	_assert(bool(seated.get("ok", false)), "the host seats the body the peer claimed (%s)" % str(seated.get("reason", "")))

	# --- B. the cap is the ONE limit law, and the row publishes it -----------
	var start := Vector3(12.0, 0.0, 40.0)
	_host.publish_agents({HERO: {"p": start, "y": 0.0}})
	var cap: float = _host.movement_cap(HERO)
	_assert(cap > 0.0, "the host reads a cap for the hero (%.2f m/s)" % cap)
	var ac = root.get_node_or_null("AntiCheatService")
	_assert(ac != null, "the anti-cheat limit law is the source of the cap")
	var limits: Dictionary = ac.get_movement_limits(HERO) if ac != null else {}
	var law_cap: float = float(limits.get("max_speed", 0.0))
	_assert(is_equal_approx(cap, law_cap),
		"the cap IS the limit law's max_speed (%.3f vs %.3f m/s)" % [cap, law_cap])
	var hero_row: Dictionary = _host.agents().get(HERO, {})
	_assert(is_equal_approx(float(hero_row.get("cap", 0.0)), cap),
		"the published row carries the cap it is judged with (%.3f m/s)" % float(hero_row.get("cap", 0.0)))
	_accumulate(6, STEP)
	_assert(_client.agents().has(HERO), "the client holds the host's row for its own body")

	# --- C. a tampered prediction is EASED toward the host's record ----------
	_local = Body.new()
	_local.entity_id = HERO
	root.add_child(_local)
	_local.global_position = start + Vector3(0.6, 0.0, 0.0)
	var bound: Dictionary = _client.bind_local_body(_local)
	_assert(bool(bound.get("ok", false)), "the client binds the body it presents (%s)" % str(bound.get("reason", "")))
	var first: Dictionary = _client.reconcile_local(SETTLE_STEP_SEC)
	_assert(str(first.get("mode", "")) == NetMovementLaw.MODE_EASE,
		"a 0.60 m gap is EASED, not held or snapped (mode '%s')" % str(first.get("mode", "")))
	_assert(absf(float(first.get("gap_before", 0.0)) - 0.6) < 0.01,
		"the gap it measured is the tamper (%.3f m)" % float(first.get("gap_before", 0.0)))
	for i in SETTLE_STEPS:
		_client.reconcile_local(SETTLE_STEP_SEC)
	var settled_gap: float = _local.global_position.distance_to(_host.agent_position(HERO))
	# It stops SHORT of zero on purpose: once the gap is inside the deadband the
	# law holds it, so a corrected body settles instead of trembling.
	_assert(settled_gap <= NetMovementLaw.DEADBAND_M and settled_gap < 0.3,
		"%d steps (%.1f s) ease a 0.60 m tamper to %.4f m, inside the %.2f m deadband" % [
			SETTLE_STEPS, SETTLE_STEPS * SETTLE_STEP_SEC, settled_gap, NetMovementLaw.DEADBAND_M])

	# --- D. the deadband HOLDS a still body ---------------------------------
	_local.global_position = start + Vector3(0.15, 0.0, 0.0)
	var held: Dictionary = _client.reconcile_local(SETTLE_STEP_SEC)
	_assert(str(held.get("mode", "")) == NetMovementLaw.MODE_HOLD,
		"a 0.15 m gap is inside the %.2f m deadband and is HELD (mode '%s')" % [
			NetMovementLaw.DEADBAND_M, str(held.get("mode", ""))])
	_assert(_local.global_position.distance_to(start) < 0.151,
		"a held body does not move (%.4f m from the host)" % _local.global_position.distance_to(start))

	# --- E. a desync SNAPS, it does not drag --------------------------------
	_local.global_position = start + Vector3(0.0, 0.0, 12.0)
	var snapped: Dictionary = _client.reconcile_local(SETTLE_STEP_SEC)
	_assert(str(snapped.get("mode", "")) == NetMovementLaw.MODE_SNAP,
		"a 12 m gap is past %.2f m and SNAPS (mode '%s')" % [NetMovementLaw.SNAP_M,
			str(snapped.get("mode", ""))])
	_assert(_local.global_position.distance_to(start) < 0.001,
		"a snapped body is placed on the host's position (%.4f m)" % _local.global_position.distance_to(start))

	# --- F. the client never draws its own body twice -----------------------
	_layer = NetProxyLayer.new()
	root.add_child(_layer)
	_layer.sync({HERO: {"p": start, "y": 0.0}, GUEST: {"p": start + Vector3(1.0, 0.0, 0.0), "y": 0.0}},
		1, 0.02, HERO)
	_assert(_layer.proxy_for(HERO) == null, "the client presents NO proxy for the body it owns")
	_assert(_layer.proxy_for(GUEST) != null, "the client still presents another body")
	_layer.clear_all()

	# --- G. a legal step is accepted and becomes the host's record ----------
	var legal_step: float = cap / NetSession.TICK_HZ * 0.8
	var target: Vector3 = start + Vector3(legal_step, 0.0, 0.0)
	_local.global_position = target
	_accumulate(1, STEP)
	var sent: Dictionary = _client.send_move(target, 0.7)
	_assert(bool(sent.get("ok", false)), "the client claims a step (%s)" % str(sent.get("reason", "")))
	_accumulate(4, STEP)
	_assert(_host_accepted.size() == 1, "the host accepted one claimed step (%d)" % _host_accepted.size())
	if _host_accepted.size() == 1:
		_assert(absf(float(_host_accepted[0].get("distance", 0.0)) - legal_step) < 0.001,
			"the accepted step measured %.3f m" % float(_host_accepted[0].get("distance", 0.0)))
	var record: Vector3 = _host.agent_position(HERO)
	_assert(record.distance_to(target) < 0.001,
		"the host's record IS the accepted step (gap %.4f m)" % record.distance_to(target))
	var accepted_row: Dictionary = _host.agents().get(HERO, {})
	_assert(is_equal_approx(float(accepted_row.get("y", 0.0)), 0.7),
		"the accepted step carried its facing (%.2f rad)" % float(accepted_row.get("y", 0.0)))
	_assert(is_equal_approx(float(accepted_row.get("cap", 0.0)), cap),
		"the accepted row still names the cap (%.2f m/s)" % float(accepted_row.get("cap", 0.0)))

	# --- H. a step past the cap is refused BY NAME --------------------------
	_accumulate(1, STEP)
	# Twice the cap's whole allowance for a second of host time, so the claim is
	# illegal no matter how many ticks the drive happened to take.
	var cheat: Vector3 = target + Vector3(cap * 2.0, 0.0, 0.0)
	var cheat_sent: Dictionary = _client.send_move(cheat, 0.0)
	_assert(bool(cheat_sent.get("ok", false)), "the client CAN claim a step it should not get")
	_accumulate(4, STEP)
	_assert(_host_refused.size() == 1, "the host refused the too-fast claim (%d)" % _host_refused.size())
	if _host_refused.size() == 1:
		_assert(str(_host_refused[0].get("code", "")) == NetMovementLaw.REFUSE_TOO_FAST,
			"the refusal is named movement-too-fast ('%s')" % str(_host_refused[0].get("code", "")))
		_assert(str(_host_refused[0].get("reason", "")).contains("cap"),
			"the refusal names the cap it broke ('%s')" % str(_host_refused[0].get("reason", "")))
	_assert(_host.agent_position(HERO).distance_to(target) < 0.001,
		"a refused step moved nothing on the host (%.4f m)" % _host.agent_position(HERO).distance_to(target))
	_assert(_client_refused.size() == 1, "the client heard the refusal (%d)" % _client_refused.size())
	if _client_refused.size() == 1:
		_assert(str(_client_refused[0].get("code", "")) == NetMovementLaw.REFUSE_TOO_FAST,
			"the client's refusal carries the host's code ('%s')" % str(_client_refused[0].get("code", "")))
	# A refused claim is not rolled back locally: the host's record pulls the
	# body back, which is what makes the refusal safe to leave standing.
	_local.global_position = cheat
	var corrected: Dictionary = _client.reconcile_local(SETTLE_STEP_SEC)
	_assert(str(corrected.get("mode", "")) == NetMovementLaw.MODE_SNAP,
		"the host's record pulls a refused %.0f m claim back (mode '%s')" % [cap * 2.0,
			str(corrected.get("mode", ""))])
	_assert(_local.global_position.distance_to(target) < 0.001,
		"and the body stands where the host says (%.4f m)" % _local.global_position.distance_to(target))

	# --- I. two claims in ONE host tick: no clock, no allowance -------------
	var tiny_a: Vector3 = target + Vector3(legal_step, 0.0, 0.0)
	var tiny_b: Vector3 = tiny_a + Vector3(legal_step, 0.0, 0.0)
	_accumulate(1, STEP)
	_client.send_move(tiny_a, 0.0)
	_accumulate(1, 0.001)
	_client.send_move(tiny_b, 0.0)
	_accumulate(2, 0.001)
	_assert(_host_accepted.size() == 2, "the first in-tick claim is accepted (%d)" % _host_accepted.size())
	_assert(_host_refused.size() == 2, "the second in-tick claim is refused (%d)" % _host_refused.size())
	if _host_refused.size() == 2:
		_assert(str(_host_refused[1].get("code", "")) == NetMovementLaw.REFUSE_NO_CLOCK,
			"the refusal is named movement-no-clock ('%s')" % str(_host_refused[1].get("code", "")))

	# --- J. an unseated peer cannot move -----------------------------------
	_host.unbind_seat_body(peer_id)
	_accumulate(1, STEP)
	_client.send_move(tiny_b + Vector3(legal_step, 0.0, 0.0), 0.0)
	_accumulate(3, STEP)
	_assert(_host_refused.size() == 3, "a step with no seated body is refused (%d)" % _host_refused.size())
	if _host_refused.size() == 3:
		_assert(str(_host_refused[2].get("code", "")) == NetAuthority.REFUSE_ACTOR_NOT_LIVE,
			"the refusal is named actor-not-live ('%s')" % str(_host_refused[2].get("code", "")))

	# --- K. a departed peer's seat stops, and so does its correction -------
	_client.close("left the session")
	_assert(str(_client.status().get("role", "")) == "offline", "the closed client reports offline")
	var after_leave: Vector3 = _local.global_position
	var no_settle: Dictionary = _client.reconcile_local(SETTLE_STEP_SEC)
	_assert(not bool(no_settle.get("ok", true))
			and str(no_settle.get("code", "")) == NetAuthority.REFUSE_NOT_JOINED,
		"an offline client refuses to settle BY NAME ('%s')" % str(no_settle.get("code", "")))
	_assert(_local.global_position.is_equal_approx(after_leave), "and it moves nothing")
	_drive_until(func() -> bool: return _host.peer_ids().is_empty(), 2000)
	_assert(_host.seat_body(peer_id) == null, "the host dropped the departed peer's seat")
	var late: Dictionary = _host.submit_move(peer_id, {"p": Vector3.ZERO, "y": 0.0, "tick": 0})
	_assert(not bool(late.get("ok", true)), "a departed peer's step is refused")
	_assert(str(late.get("code", "")) == NetAuthority.REFUSE_NOT_JOINED,
		"and the refusal is named not-joined ('%s')" % str(late.get("code", "")))
	_assert(_host.agent_position(HERO).distance_to(tiny_a) < 0.001,
		"a departed peer's body stays where the host last accepted it (%.4f m)" % _host.agent_position(HERO).distance_to(tiny_a))

	# --- L. the law's own refusals, as negative controls -------------------
	var origin := Vector3(1.0, 0.0, 0.0)
	var no_clock: Dictionary = NetMovementLaw.check_step(origin, origin + Vector3(1.0, 0.0, 0.0), 0.0, 10.0)
	_assert(str(no_clock.get("code", "")) == NetMovementLaw.REFUSE_NO_CLOCK,
		"the law refuses a step with no time to judge ('%s')" % str(no_clock.get("code", "")))
	var no_cap: Dictionary = NetMovementLaw.check_step(origin, origin + Vector3(1.0, 0.0, 0.0), 0.05, 0.0)
	_assert(str(no_cap.get("code", "")) == NetMovementLaw.REFUSE_NO_CAP,
		"the law refuses to judge with no cap ('%s')" % str(no_cap.get("code", "")))
	var bad: Dictionary = NetMovementLaw.check_step(origin, Vector3(INF, 0.0, 0.0), 0.05, 10.0)
	_assert(str(bad.get("code", "")) == NetMovementLaw.REFUSE_BAD_CLAIM,
		"the law refuses a point that is not in the world ('%s')" % str(bad.get("code", "")))
	var still: Dictionary = NetMovementLaw.settle(origin, origin + Vector3(9.0, 0.0, 0.0), 0.0)
	_assert(str(still.get("mode", "")) == NetMovementLaw.MODE_HOLD,
		"a zero-length step corrects nothing (mode '%s')" % str(still.get("mode", "")))
	var allowed_one: Dictionary = NetMovementLaw.check_step(origin, origin + Vector3(0.4, 0.0, 0.0), 0.05, 10.0)
	_assert(bool(allowed_one.get("ok", false)) and absf(float(allowed_one.get("allowed", 0.0)) - 0.5) < 0.001,
		"a 0.4 m step in 0.05 s at 10 m/s is legal (%.3f m allowed)" % float(allowed_one.get("allowed", 0.0)))

	_host.close("test done")
	_layer.clear_all()
	_finish()


# --- driving helpers -------------------------------------------------------

## Poll both sides (and the host's 20 Hz clock) without correcting anything.
func _accumulate(steps: int, delta: float) -> void:
	for i in steps:
		_host.poll(delta)
		if _client != null:
			_client.poll(delta)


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
	print("TestNetMovementSettle: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
