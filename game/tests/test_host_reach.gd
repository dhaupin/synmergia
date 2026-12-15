## test_host_reach.gd - the host judges a cast's reach from ITS OWN bodies.
##
## Run: sh ./scripts/godot_test_runner.sh test_host_reach -j 1
##
## Round 84 measured the hole: the judge accepted a peer's cast and the shared
## door then declined it on range, so the echo carried `applied 0` with no code
## and the client could not tell a lie from a bug. The wire carries NO distance
## -- an intent names the skill, not how far apart the bodies were -- so the
## judge can only compare the claimed reach against its band's ceiling. The HOST
## is the only side that holds both bodies.
##
## Round 85 makes the host ask the SAME law its door asks
## (`Skill.reach_refusal`, the one `cast_refusal` calls) before it executes:
##   - an HONEST cast (the host's bodies are where the client says they are)
##     still lands and still settles -- no over-refusal;
##   - a cast the host's own bodies put out of reach is REFUSED BY NAME
##     (`reach-mismatch`), the refusal's words carry the measured distance, and
##     the client's prediction ROLLS BACK;
##   - the host's target keeps every point of health: nothing was applied.
##
## A client 2 m from its mark while the host holds that mark 40 m away is the
## shape the old law could not see. Two sessions in ONE process on loopback is
## the harness; a lying client is not simulated, because the protocol has no
## field to lie in -- the client simply stands where it stands and the host's
## copy is the authority.
extends SceneTree

const PORT: int = 18171
const SECRET: String = "heron85"
const GUEST: String = "guest"
const WOLF_NEAR: String = "wolf_near"
const WOLF_FAR: String = "wolf_far"
const HEALTH: int = 500
const RECORD: String = "res://data/balance/intent_bounds.tres"
## A 30 m bow: the honest pair sits 2 m apart, the disagreeing pair 40 m.
const RANGED_SKILL: String = "res://data/skills/ranger/human_aimed_shot.tres"
const SkillScript = preload("res://core/combat/skill.gd")
const SkillIntentGate = preload("res://core/net/skill_intent_gate.gd")
const HostIntentResolver = preload("res://core/net/host_intent_resolver.gd")

## A refused cast must be reported, and a short run must not pass as a green
## one: the footers below are pinned to the legs this file really runs.
const MIN_LEGS: int = 12

var _pass := 0
var _fail := 0
var _host: NetSession = null
var _client: NetSession = null
var _cs = null
var _acks: Array = []
var _reconciled: Array = []
var _rolled_back: Array = []
var _readback_rollbacks: Array = []


class Body extends Node3D:
	var entity_id := ""
	var level := 10
	var character_class := ""
	var team_id := 0
	var current_mana := 1000
	var max_mana := 1000
	var health := 500
	var max_health := 500
	var stats := {"hit_rating": 100000.0, "crit_chance": -100000.0}
	func heal(amount: int) -> void:
		health = min(max_health, health + amount)

	func get_attack_power() -> int:
		return 40

	func get_spell_power() -> int:
		return 0

	func get_healing_power() -> int:
		return 0

	func take_damage(_amount: int, _source = null, _damage_type: String = "", _crit: bool = false) -> void:
		pass

	func is_alive() -> bool:
		return true

	func apply_status_effect(_effect) -> void:
		pass


class Mark extends Node3D:
	var entity_id := ""
	var level := 1
	var team_id := 0
	var stats := {"dodge_rating": -100000.0, "parry_rating": -100000.0, "block_rating": -100000.0}
	var health := HEALTH
	var max_health := HEALTH
	func take_damage(amount: int, _source = null, _damage_type: String = "", _crit: bool = false) -> void:
		health -= amount

	func heal(amount: int) -> void:
		health = min(max_health, health + amount)

	func is_alive() -> bool:
		return health > 0

	func apply_status_effect(_effect) -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== HOST REACH ===")
	var record = load(RECORD)
	_assert(record != null, "the intent bounds record loads")
	var schema = load(RANGED_SKILL)
	_assert(schema != null, "the 30 m bow record loads")
	if record == null or schema == null:
		_finish()
		return
	NetAuthority.install(record)
	_cs = root.get_node_or_null("CombatSystem")
	_assert(_cs != null and _cs.has_method("apply_authoritative"),
		"CombatSystem carries the authority door")
	if _cs == null:
		_finish()
		return
	var ranged: Skill = SkillScript.from_schema(schema)
	_assert(is_equal_approx(ranged.range, 30.0),
		"the bow authors a %.1f m reach (the legs stand 2 m and 40 m)" % ranged.range)

	# --- A. the host, and the two bodies IT holds --------------------------
	HostIntentResolver.clear_bodies()
	_host = NetSession.new()
	_host.agent_id = "hero"
	var h: Dictionary = _host.host(PORT, SECRET)
	_assert(bool(h.get("ok", false)), "a host binds %d (%s)" % [PORT, str(h.get("reason", ""))])
	# The host's copy of the guest's body, and two marks: one the client agrees
	# about (2 m) and one it does not (40 m).
	var host_actor := Body.new()
	host_actor.entity_id = GUEST
	host_actor.character_class = "human_marksman"
	root.add_child(host_actor)
	var host_near := Mark.new()
	host_near.entity_id = WOLF_NEAR
	host_near.position = Vector3(2.0, 0.0, 0.0)
	root.add_child(host_near)
	var host_far := Mark.new()
	host_far.entity_id = WOLF_FAR
	host_far.position = Vector3(40.0, 0.0, 0.0)
	root.add_child(host_far)
	HostIntentResolver.install_bodies({WOLF_NEAR: host_near, WOLF_FAR: host_far})
	await process_frame
	_assert(host_near.global_position.distance_to(host_actor.global_position) < 3.0,
		"the host holds the near mark inside the bow's reach")
	_assert(host_far.global_position.distance_to(host_actor.global_position) > ranged.range,
		"the host holds the far mark past the bow's reach")

	# --- B. a joined client on the same wire -------------------------------
	_client = NetSession.new()
	_client.agent_id = GUEST
	var c: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(c.get("ok", false)), "a client reaches the host (%s)" % str(c.get("reason", "")))
	var joined := _drive(3000)
	_assert(joined, "the client's handshake completes")
	if not joined:
		_finish()
		return
	_client.intent_acknowledged.connect(func(tick: int) -> void:
		_acks.append(tick))
	_client.prediction_reconciled.connect(func(predicted: float, applied: float) -> void:
		_reconciled.append({"predicted": predicted, "applied": applied}))
	_client.prediction_rolled_back.connect(func(amount: float, code: String) -> void:
		_rolled_back.append({"amount": amount, "code": code}))
	_client.readback_rolled_back.connect(func(mana: int, cooldown: float) -> void:
		_readback_rollbacks.append({"mana": mana, "cooldown": cooldown}))
	SkillIntentGate.install(_client)
	# The client's own world: its body and a mark 2 m away, for BOTH legs. It is
	# honest about what it can see; the host's copy of the far mark is the
	# authority, and that is exactly what the old law could not judge.
	var guest_caster := Body.new()
	guest_caster.entity_id = GUEST
	guest_caster.character_class = "human_marksman"
	root.add_child(guest_caster)
	var guest_near := Mark.new()
	guest_near.entity_id = WOLF_NEAR
	guest_near.position = Vector3(2.0, 0.0, 0.0)
	root.add_child(guest_near)
	var guest_far := Mark.new()
	guest_far.entity_id = WOLF_FAR
	guest_far.position = Vector3(2.0, 0.0, 0.0)
	root.add_child(guest_far)
	await process_frame
	var peers: Array = _host.peer_ids()
	var guest_peer: int = int(peers[0]) if not peers.is_empty() else 0
	_assert(guest_peer != 0, "the host's roster names the guest peer (%d)" % guest_peer)
	var seat: Dictionary = _host.bind_seat_body(guest_peer, host_actor)
	_assert(bool(seat.get("ok", false)),
		"the host seats the guest's own body (%s)" % str(seat.get("reason", "")))

	# --- C. an HONEST cast still lands and still settles -------------------
	var honest = ranged.duplicate()
	honest.cooldown = 0.0
	var honest_cast: Dictionary = _cs.execute_skill(guest_caster, honest, guest_near)
	_assert(bool(honest_cast.get("success", false)),
		"the honest cast runs as prediction (%s)" % str(honest_cast.get("reason", "")))
	var verdict_in := func() -> bool:
		return not _client.last_intent_ack.is_empty() or _client.last_intent_error != ""
	var honest_ok := _drive_until(verdict_in, 3000)
	_assert(honest_ok, "the host's verdict reaches the client")
	if not honest_ok:
		_finish()
		return
	_assert(str(_client.last_intent_error) == "",
		"an honest in-reach cast is NOT refused ('%s')" % str(_client.last_intent_error))
	var honest_applied: float = float(_client.last_intent_ack.get("applied", -1.0))
	_assert(honest_applied > 0.0, "the host landed the honest cast (%.0f damage)" % honest_applied)
	_assert(host_near.health == HEALTH - int(round(honest_applied)),
		"the host's near mark lost exactly the applied amount (%d of %d)" % [
			HEALTH - host_near.health, int(honest_applied)])

	# --- D. a cast the HOST's bodies put out of reach is refused by name ---
	# The accepted echo is a SIGNAL, not a stale read: `last_intent_ack` still
	# holds section C's honest cast, so the leg counts acknowledgements.
	var acks_before: int = _acks.size()
	var far = ranged.duplicate()
	far.cooldown = 0.0
	var far_cast: Dictionary = _cs.execute_skill(guest_caster, far, guest_far)
	_assert(bool(far_cast.get("success", false)),
		"the far cast runs as prediction on the client (%s)" % str(far_cast.get("reason", "")))
	var predicted_far: int = HEALTH - guest_far.health
	_assert(predicted_far > 0, "the client predicted a hit on its 2 m mark (%d damage)" % predicted_far)
	var refused_ok := _drive_until(func() -> bool: return _client.last_intent_error != "", 3000)
	_assert(refused_ok, "the host's refusal reaches the client")
	_assert(str(_client.last_intent_error).contains(HostIntentResolver.REFUSE_REACH_MISMATCH),
		"the refusal names reach-mismatch ('%s')" % str(_client.last_intent_error))
	_assert(str(_client.last_intent_error).contains("40.0"),
		"the refusal names the measured distance ('%s')" % str(_client.last_intent_error))
	_assert(_acks.size() == acks_before,
		"no accepted echo follows a reach-mismatch (%d acks, was %d; the old law echoed applied 0)" % [
			_acks.size(), acks_before])
	_assert(guest_far.health == HEALTH,
		"the client restored its predicted amount (%d of %d)" % [guest_far.health, HEALTH])
	_assert(host_far.health == HEALTH,
		"the host's far mark kept every point of health (%d of %d)" % [host_far.health, HEALTH])
	_assert(_rolled_back.size() == 1, "the rollback is reported once (%d)" % _rolled_back.size())
	if not _rolled_back.is_empty():
		_assert(str(_rolled_back[0].get("code", "")) == HostIntentResolver.REFUSE_REACH_MISMATCH,
			"the rollback carries the host's code ('%s')" % str(_rolled_back[0].get("code", "")))
		_assert(int(_rolled_back[0].get("amount", 0)) == predicted_far,
			"the rollback names the predicted amount (%d)" % int(_rolled_back[0].get("amount", 0)))

	# --- E. the law itself answers both ways (no session needed) -----------
	var built: Skill = SkillScript.from_schema(schema)
	_assert(built.reach_refusal(host_actor, host_near) == "",
		"the reach law allows the 2 m pair")
	_assert(built.reach_refusal(host_actor, host_far).contains("40.0"),
		"the reach law refuses the 40 m pair and says the distance (%s)" % built.reach_refusal(host_actor, host_far))
	_assert(built.cast_refusal(host_actor, host_far) == built.reach_refusal(host_actor, host_far),
		"cast_refusal speaks the reach law's own words (one formula)")
	var direct: Dictionary = HostIntentResolver.apply({
		"kind": "damage", "actor": GUEST, "target": WOLF_FAR,
		"skill_id": str(ranged.skill_id), "damage": 1.0}, _host)
	_assert(not bool(direct.get("ok", true)) and
		str(direct.get("code", "")) == HostIntentResolver.REFUSE_REACH_MISMATCH,
		"a direct far intent refuses reach-mismatch ('%s')" % str(direct.get("code", "")))
	_assert(is_zero_approx(float(direct.get("applied", -1.0))),
		"a refused intent applied nothing (%.1f)" % float(direct.get("applied", -1.0)))
	# FAILS-FIRST RECEIPT, without editing shared code mid-round: the door's own
	# answer to the far pair is what the resolver used to hand back as an
	# ACCEPTED intent with `applied 0`. It still declines the cast -- the
	# difference is that the host now names it BEFORE the door runs.
	var door_far: Dictionary = _cs.apply_authoritative(host_actor, SkillScript.from_schema(schema), host_far)
	_assert(not bool(door_far.get("success", true)),
		"the shared door declines the far pair (success=%s)" % str(door_far.get("success", true)))
	_assert(str(door_far.get("refusal", "")).contains("Out of range"),
		"the door's own words name the range ('%s') -- the old echo threw them away" % str(door_far.get("refusal", "")))

	_client.close("test done")
	_accumulate(40, 0.02)
	HostIntentResolver.clear_bodies()
	SkillIntentGate.clear()
	_host.close("test done")
	_finish()


# --- driving helpers -------------------------------------------------------

func _accumulate(frames: int, delta: float) -> void:
	for i in range(frames):
		if _host != null:
			_host.poll(delta)
		if _client != null:
			_client.poll(delta)
		OS.delay_msec(1)


func _drive(ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if _client != null and bool(_client.status().get("joined", false)):
			return true
	return _client != null and bool(_client.status().get("joined", false))


func _drive_until(cond: Callable, ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if cond.call():
			return true
	return bool(cond.call())


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	var ran: int = _pass + _fail
	if ran < MIN_LEGS:
		_fail += 1
		print("FAIL: the suite ran %d of at least %d legs (a SCRIPT ERROR aborts a leg without failing the process)" % [ran, MIN_LEGS])
	print("HOST_REACH: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
