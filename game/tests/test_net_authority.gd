## test_net_authority.gd - the host judges a client intent before it lands.
##
## Run: sh ./scripts/godot_test_runner.sh test_net_authority -j 1
##
## What it holds:
##   - the host owns one judgement over every intent a peer sends: the peer
##     must be in the roster, the actor must be the body that peer claimed at
##     the handshake, the damage and reach must be finite and inside the law,
##     and the tick must not be older than the last intent the host accepted
##     from that peer (nor absurdly in the future);
##   - every refusal is NAMED (a code on the wire, a "net refused:" reason),
##     and a refused intent never boots the sender -- it stays joined;
##   - an accepted intent is stamped with the SERVER tick and echoed back, so
##     the client learns the host's clock, not its own;
##   - an OFFLINE session has no gate at all: offline play is never judged
##     and never refused (the whole single-player game runs there).
##
## What it does NOT hold, and nobody may claim from it: hit resolution, damage
## application, loot authority, prediction or reconciliation. This gate proves
## the JUDGEMENT, not a fight.
extends SceneTree

const PORT: int = 18133
const SECRET: String = "otter"
const HERO: String = "hero"

var _pass := 0
var _fail := 0
var _host: NetSession = null
var _client: NetSession = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== NET AUTHORITY ===")

	# --- A. the law exists on its own, and it is not a session -----------------
	_assert(NetAuthority.KINDS.has(NetAuthority.KIND_DAMAGE), "the law names the damage intent kind")
	_assert(NetAuthority.MAX_REACH_M > 0.0, "the law states a reach ceiling (%.1f m)" % NetAuthority.MAX_REACH_M)
	var alone: Dictionary = NetAuthority.judge(false, "", 0, {"kind": NetAuthority.KIND_DAMAGE}, 10)
	_assert(not bool(alone.get("ok", true)), "the law refuses a peer that never joined")
	_assert(str(alone.get("code", "")) == NetAuthority.REFUSE_NOT_JOINED,
		"the law's own refusal is named (%s)" % str(alone.get("code", "")))

	# --- B. offline has no gate -------------------------------------------------
	var solo: NetSession = NetSession.new()
	_assert(solo.status().get("role", "") == "offline", "a fresh session is offline")
	var local: Dictionary = solo.send_intent({"kind": "damage", "actor": HERO, "target": "wolf",
		"damage": 12.0, "reach_m": 2.0, "tick": 0})
	_assert(bool(local.get("ok", false)), "offline play is never refused (ok=%s)" % str(local.get("ok", false)))
	_assert(bool(local.get("local", false)), "offline play takes the local path, not the gate")
	_assert(str(solo.last_error) == "", "offline play sets no session error ('%s')" % str(solo.last_error))
	_assert(str(solo.last_intent_error) == "", "offline play sets no intent error")
	solo.close("test done")

	# --- C. a host and a client, with a claimed body --------------------------
	_host = NetSession.new()
	var h: Dictionary = _host.host(PORT, SECRET)
	_assert(bool(h.get("ok", false)), "a host binds %d (%s)" % [PORT, str(h.get("reason", ""))])
	_client = NetSession.new()
	_client.agent_id = HERO
	var c: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(c.get("ok", false)), "a client reaches the host (%s)" % str(c.get("reason", "")))
	_assert(_drive(3000), "the client's handshake completes")
	var peer_id: int = int(_client.status().get("peer_id", 0))
	_assert(peer_id != 0, "the client has a peer id (%d)" % peer_id)
	_assert(str(_host.peer_agent(peer_id)) == HERO,
		"the host recorded the body the peer claimed (%s)" % str(_host.peer_agent(peer_id)))

	# --- D. every refusal, by name --------------------------------------------
	var legal := _intent(HERO, "wolf", 12.0, 2.0, 0)

	var unknown: Dictionary = _host.submit_intent(9999, legal)
	_refused_by(unknown, NetAuthority.REFUSE_NOT_JOINED, "an unknown peer")

	var wrong_actor := legal.duplicate(true)
	wrong_actor["actor"] = "villain"
	_refused_by(_host.submit_intent(peer_id, wrong_actor), NetAuthority.REFUSE_ACTOR_MISMATCH,
		"an actor that is not the peer's claimed body")

	var wrong_kind := legal.duplicate(true)
	wrong_kind["kind"] = "teleport"
	_refused_by(_host.submit_intent(peer_id, wrong_kind), NetAuthority.REFUSE_UNKNOWN_KIND,
		"an intent kind the protocol does not speak")

	var empty_kind := legal.duplicate(true)
	empty_kind["kind"] = ""
	_refused_by(_host.submit_intent(peer_id, empty_kind), NetAuthority.REFUSE_UNKNOWN_KIND,
		"an intent with no kind")

	var negative := legal.duplicate(true)
	negative["damage"] = -5.0
	_refused_by(_host.submit_intent(peer_id, negative), NetAuthority.REFUSE_BAD_DAMAGE,
		"negative damage")

	var not_a_number := legal.duplicate(true)
	not_a_number["damage"] = "lots"
	_refused_by(_host.submit_intent(peer_id, not_a_number), NetAuthority.REFUSE_BAD_DAMAGE,
		"damage that is not a number")

	var nan := legal.duplicate(true)
	nan["damage"] = NAN
	_refused_by(_host.submit_intent(peer_id, nan), NetAuthority.REFUSE_BAD_DAMAGE,
		"NaN damage")

	var infinite := legal.duplicate(true)
	infinite["damage"] = INF
	_refused_by(_host.submit_intent(peer_id, infinite), NetAuthority.REFUSE_BAD_DAMAGE,
		"infinite damage")

	var huge := legal.duplicate(true)
	huge["damage"] = NetAuthority.MAX_DAMAGE * 10.0
	_refused_by(_host.submit_intent(peer_id, huge), NetAuthority.REFUSE_BAD_DAMAGE,
		"damage past the law's ceiling")

	var negative_reach := legal.duplicate(true)
	negative_reach["reach_m"] = -1.0
	_refused_by(_host.submit_intent(peer_id, negative_reach), NetAuthority.REFUSE_BAD_REACH,
		"negative reach")

	var long_reach := legal.duplicate(true)
	long_reach["reach_m"] = NetAuthority.MAX_REACH_M + 5.0
	_refused_by(_host.submit_intent(peer_id, long_reach), NetAuthority.REFUSE_OUT_OF_REACH,
		"reach past the law's ceiling")

	var no_target := legal.duplicate(true)
	no_target["target"] = ""
	_refused_by(_host.submit_intent(peer_id, no_target), NetAuthority.REFUSE_NO_TARGET,
		"a damage intent with no target")

	var future := legal.duplicate(true)
	future["tick"] = int(_host.status().get("tick", 0)) + NetAuthority.MAX_FUTURE_TICKS + 100
	_refused_by(_host.submit_intent(peer_id, future), NetAuthority.REFUSE_FUTURE_TICK,
		"a tick far past the host's clock")

	# --- E. a legal intent is accepted and stamped with the SERVER tick --------
	var accepted: Dictionary = _host.submit_intent(peer_id, legal)
	_assert(bool(accepted.get("ok", false)),
		"a legal intent is accepted (%s)" % str(accepted.get("code", "")))
	var stamped: int = int(accepted.get("tick", -1))
	_assert(stamped > 0, "the accepted intent carries the host's tick (%d)" % stamped)
	_assert(stamped == int(_host.status().get("tick", -2)),
		"the stamp IS the host's clock, not the client's (%d)" % stamped)
	var stale := legal.duplicate(true)
	stale["tick"] = stamped - 5
	_refused_by(_host.submit_intent(peer_id, stale), NetAuthority.REFUSE_STALE_TICK,
		"an intent older than the last accepted tick")

	# --- F. the same judgement over the wire ----------------------------------
	_drive(200)
	var before_tick: int = int(_host.status().get("tick", 0))
	var wired: Dictionary = _client.send_intent(_intent(HERO, "wolf", 9.0, 2.0,
		int(_host.status().get("tick", 0))))
	_assert(bool(wired.get("ok", false)), "the client can send an intent (%s)" % str(wired.get("reason", "")))
	_drive(600)
	_assert(not _client.last_intent_ack.is_empty(), "the host echoed the accepted intent")
	_assert(int(_client.last_intent_ack.get("tick", -1)) >= before_tick,
		"the echo carries the host's tick (%d >= %d)" % [int(_client.last_intent_ack.get("tick", -1)), before_tick])
	_assert(str(_client.last_intent_error) == "", "a good intent leaves no error on the client")

	var bad_wire := _client.send_intent(_intent(HERO, "wolf", -3.0, 2.0, int(_host.status().get("tick", 0))))
	_assert(bool(bad_wire.get("ok", false)), "a bad intent still reaches the host (the host judges it)")
	_drive(600)
	_assert(str(_client.last_intent_error).contains(NetAuthority.REFUSE_BAD_DAMAGE),
		"the wire refusal names bad damage ('%s')" % str(_client.last_intent_error))
	_assert(str(_client.last_intent_error).begins_with(NetSession.REFUSAL_PREFIX),
		"the wire refusal wears the session prefix ('%s')" % str(_client.last_intent_error))
	_assert(_host.peer_ids().size() == 1,
		"a refused intent never boots the peer (%d peers)" % _host.peer_ids().size())
	_assert(bool(_client.status().get("joined", false)), "the refused client is still joined")

	# --- G. the host's own play is local, never gated ------------------------
	var own: Dictionary = _host.send_intent(_intent(HERO, "wolf", 5.0, 1.0, 0))
	_assert(bool(own.get("ok", false)), "the host's own intent is accepted locally")
	_assert(bool(own.get("local", false)), "the host's own intent takes the local path")

	_host.close("test done")
	_client.close("test done")
	_finish()


func _intent(actor: String, target: String, damage: float, reach_m: float, tick: int) -> Dictionary:
	return {"kind": NetAuthority.KIND_DAMAGE, "actor": actor, "target": target,
		"damage": damage, "reach_m": reach_m, "tick": tick}


func _refused_by(result: Dictionary, code: String, label: String) -> void:
	_assert(not bool(result.get("ok", true)), "%s is refused" % label)
	_assert(str(result.get("code", "")) == code,
		"%s is refused by name (%s, got '%s')" % [label, code, str(result.get("code", ""))])
	var reason: String = str(result.get("reason", ""))
	_assert(reason.begins_with(NetSession.REFUSAL_PREFIX) and reason.contains(code),
		"the refusal reads as a named session refusal ('%s')" % reason)


func _drive(ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_host.poll(0.02)
		_client.poll(0.02)
		if bool(_client.status().get("joined", false)) and ms >= 3000:
			return true
	return bool(_client.status().get("joined", false))


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	print("TestNetAuthority: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
