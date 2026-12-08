## test_cast_authority.gd - a judged intent becomes ONE host-side effect.
##
## Run: sh ./scripts/godot_test_runner.sh test_cast_authority -j 1
##
## Round 27 routed a joined cast's intent to the host's judge and stopped
## there: the verdict arrived, nothing was applied, and a late refusal left the
## client's prediction standing. This receipt pins the authority leg:
##   - the host RESOLVES an accepted damage intent against its OWN world: the
##     authored skill record, the actor body and the target body it holds, and
##     the shared `CombatSystem.apply_authoritative` door (execute_skill minus
##     the net gate). The client's damage number is never what lands;
##   - the host's landed amount is echoed and the client's prediction SETTLES
##     to it: the client's target ends on the host's health, not the client's
##     roll, and a whiff (0 landed) undoes the prediction whole;
##   - a host that cannot resolve the intent refuses it by name
##     (target-not-live here) and the client restores the predicted amount;
##   - the host's OWN cast is applied exactly once by the local path and never
##     re-applied by its own judge;
##   - the resolver refuses a nameless skill record, a body the host does not
##     hold, and a target with no damage door.
##
## Two sessions in ONE process on loopback, with probe bodies, is the harness.
## What this does NOT hold: two machines, loot authority, heal/control
## application, mana or cooldown authority.
extends SceneTree

const PORT: int = 18160
const SECRET: String = "heron"
const HERO: String = "hero"
const GUEST: String = "guest"
const WOLF: String = "wolf"
const WOLF2: String = "wolf2"
const WOLF3: String = "wolf3"
const HEALTH: int = 500
const RECORD: String = "res://data/balance/intent_bounds.tres"
const RANGED_SKILL: String = "res://data/skills/ranger/human_aimed_shot.tres"
const MELEE_SKILL: String = "res://data/skills/akkan_attacker/human_attacker_sig.tres"
const SkillScript = preload("res://core/combat/skill.gd")
const SkillIntentGate = preload("res://core/net/skill_intent_gate.gd")
const HostIntentResolver = preload("res://core/net/host_intent_resolver.gd")

var _pass := 0
var _fail := 0
var _host: NetSession = null
var _client: NetSession = null
var _cs = null
var _host_applied: Array = []
var _reconciled: Array = []
var _rolled_back: Array = []


class Body extends Node3D:
	var entity_id := ""
	var level := 10
	var character_class := ""
	# A rating high enough that the single hit roll cannot miss: the authority
	# legs must not be flaky on a 10% miss.
	var stats := {"hit_rating": 100000.0}
	func get_attack_power() -> int:
		return 40
	func get_spell_power() -> int:
		return 0
	func get_healing_power() -> int:
		return 0


class Mark extends Node3D:
	var entity_id := "wolf"
	var level := 1
	# Negative defence ratings clamp every avoidance chance to 0, so the
	# measured number is the damage the door applied, not a dodge.
	var stats := {"dodge_rating": -100000.0, "parry_rating": -100000.0, "block_rating": -100000.0}
	var health := HEALTH
	func take_damage(amount: int, _source = null, _damage_type: String = "", _crit: bool = false) -> void:
		health -= amount
	func heal(amount: int) -> void:
		health += amount
	func is_alive() -> bool:
		return health > 0
	func apply_status_effect(_effect) -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== CAST AUTHORITY ===")
	var record = load(RECORD)
	_assert(record != null, "the intent bounds record loads")
	if record == null:
		_finish()
		return
	NetAuthority.install(record)
	_cs = root.get_node_or_null("CombatSystem")
	_assert(_cs != null and _cs.has_method("apply_authoritative"),
		"CombatSystem carries the authority door")
	var ranged_schema = load(RANGED_SKILL)
	var melee_schema = load(MELEE_SKILL)
	_assert(ranged_schema != null and melee_schema != null, "the ranged and melee skill records load")
	if ranged_schema == null or melee_schema == null or _cs == null:
		_finish()
		return
	var ranged: Skill = SkillScript.from_schema(ranged_schema)
	var melee: Skill = SkillScript.from_schema(melee_schema)
	var ds = root.get_node_or_null("DataService")
	_assert(ds != null and ds.get_skill(str(ranged.skill_id)) != null,
		"the host can resolve the cast's skill id from data ('%s')" % str(ranged.skill_id))

	# --- A. a host, and the bodies IT holds --------------------------------
	HostIntentResolver.clear_bodies()
	_host = NetSession.new()
	_host.agent_id = HERO
	var h: Dictionary = _host.host(PORT, SECRET)
	_assert(bool(h.get("ok", false)), "a host binds %d (%s)" % [PORT, str(h.get("reason", ""))])
	_host.intent_applied.connect(func(peer_id: int, intent: Dictionary, applied: float) -> void:
		_host_applied.append({"peer_id": peer_id, "intent": intent, "applied": applied}))
	# The host's world: the guest's body (the actor it resolves) and the wolf.
	var host_actor := Body.new()
	host_actor.entity_id = GUEST
	host_actor.character_class = str(ranged.required_class)
	root.add_child(host_actor)
	var host_wolf := Mark.new()
	host_wolf.entity_id = WOLF
	root.add_child(host_wolf)
	var host_wolf3 := Mark.new()
	host_wolf3.entity_id = WOLF3
	root.add_child(host_wolf3)
	HostIntentResolver.install_bodies({GUEST: host_actor, WOLF: host_wolf, WOLF3: host_wolf3})
	await process_frame

	# --- B. a joined client predicts ---------------------------------------
	_client = NetSession.new()
	_client.agent_id = GUEST
	var c: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(c.get("ok", false)), "a client reaches the host (%s)" % str(c.get("reason", "")))
	var joined := _drive(3000)
	_assert(joined, "the client's handshake completes")
	if not joined:
		_finish()
		return
	_client.prediction_reconciled.connect(func(predicted: float, applied: float) -> void:
		_reconciled.append({"predicted": predicted, "applied": applied}))
	_client.prediction_rolled_back.connect(func(amount: float, code: String) -> void:
		_rolled_back.append({"amount": amount, "code": code}))
	SkillIntentGate.install(_client)
	var guest_caster := Body.new()
	guest_caster.entity_id = GUEST
	guest_caster.character_class = str(ranged.required_class)
	root.add_child(guest_caster)
	var guest_wolf := Mark.new()
	guest_wolf.entity_id = WOLF
	root.add_child(guest_wolf)
	await process_frame
	var cast_skill = ranged.duplicate()
	cast_skill.cooldown = 0.0
	var cast: Dictionary = _cs.execute_skill(guest_caster, cast_skill, guest_wolf)
	_assert(bool(cast.get("success", false)),
		"the joined cast runs as prediction (%s)" % str(cast.get("reason", "")))
	_assert(bool(cast.get("net", {}).get("pending", false)),
		"the cast reports it is pending the host's verdict")
	var predicted: int = HEALTH - guest_wolf.health
	_assert(predicted > 0, "the client predicted a hit (%d damage)" % predicted)

	# --- C. the host applies it once, the client settles -------------------
	var ack_ok := _drive_until(func() -> bool: return not _client.last_intent_ack.is_empty(), 3000)
	_assert(ack_ok, "the host's verdict reaches the client")
	if not ack_ok:
		_finish()
		return
	var applied: float = float(_client.last_intent_ack.get("applied", -1.0))
	_assert(applied > 0.0, "the host landed an authoritative hit (%.0f damage)" % applied)
	_assert(_host_applied.size() == 1,
		"the host applied the peer's cast exactly once (%d)" % _host_applied.size())
	_assert(host_wolf.health == HEALTH - int(round(applied)),
		"the host's wolf lost exactly the applied amount (%d of %d)" % [HEALTH - host_wolf.health, int(applied)])
	_assert(guest_wolf.health == host_wolf.health,
		"the client's wolf settles on the host's number (%d vs %d)" % [guest_wolf.health, host_wolf.health])
	if predicted != int(round(applied)):
		_assert(_reconciled.size() == 1,
			"a differing roll settles through one reconciliation (%d)" % _reconciled.size())
		if not _reconciled.is_empty():
			_assert(is_equal_approx(float(_reconciled[0].get("applied", -1.0)), applied),
				"the reconciliation names the host's amount (%.0f)" % float(_reconciled[0].get("applied", -1.0)))
	var ack_intent: Dictionary = _client.last_intent_ack.get("intent", {})
	_assert(str(ack_intent.get("actor", "")) == GUEST,
		"the host applied the intents of the guest's claimed body ('%s')" % str(ack_intent.get("actor", "")))

	# --- C2. a DIFFERING roll settles to the host's number -----------------
	# The client's copy of the skill is pinned to 30 damage while the host
	# resolves the authored record, so the two numbers cannot agree by luck: the
	# reconciliation leg is the difference, not an equal roll.
	var guest_wolf3 := Mark.new()
	guest_wolf3.entity_id = WOLF3
	root.add_child(guest_wolf3)
	await process_frame
	var before_settles: int = _reconciled.size()
	var pinned = ranged.duplicate()
	pinned.damage = 30
	pinned.damage_min = 30
	pinned.damage_max = 30
	pinned.cooldown = 0.0
	var pinned_cast: Dictionary = _cs.execute_skill(guest_caster, pinned, guest_wolf3)
	_assert(bool(pinned_cast.get("success", false)), "a pinned-damage cast predicts")
	var pinned_predicted: int = HEALTH - guest_wolf3.health
	_assert(pinned_predicted > 0,
		"the client predicted its own copy's roll (%d damage)" % pinned_predicted)
	var settled_ok := _drive_until(func() -> bool: return _reconciled.size() > before_settles, 3000)
	_assert(settled_ok, "the host's amount settles the differing prediction")
	var applied3: float = float(_client.last_intent_ack.get("applied", -1.0))
	_assert(int(round(applied3)) != pinned_predicted,
		"the host rolled a different number than the client (%.0f vs %d)" % [applied3, pinned_predicted])
	_assert(guest_wolf3.health == HEALTH - int(round(applied3)),
		"the client's wolf3 moved to the host's number (%d of %d)" % [guest_wolf3.health,
			HEALTH - int(round(applied3))])
	_assert(host_wolf3.health == HEALTH - int(round(applied3)),
		"the host's wolf3 lost the authoritative amount (%d)" % (HEALTH - host_wolf3.health))
	_assert(_reconciled.size() == before_settles + 1,
		"exactly one reconciliation settled it (%d new)" % (_reconciled.size() - before_settles))

	# --- D. a host that cannot resolve refuses, the client undoes ----------
	var guest_wolf2 := Mark.new()
	guest_wolf2.entity_id = WOLF2
	root.add_child(guest_wolf2)
	await process_frame
	var second = ranged.duplicate()
	second.cooldown = 0.0
	var second_cast: Dictionary = _cs.execute_skill(guest_caster, second, guest_wolf2)
	_assert(bool(second_cast.get("success", false)), "a second joined cast predicts")
	var predicted2: int = HEALTH - guest_wolf2.health
	_assert(predicted2 > 0, "the second prediction landed on the client (%d damage)" % predicted2)
	var refused_ok := _drive_until(func() -> bool: return _client.last_intent_error != "", 3000)
	_assert(refused_ok, "the host's late refusal reaches the client")
	_assert(str(_client.last_intent_error).contains(NetAuthority.REFUSE_TARGET_NOT_LIVE),
		"the refusal names target-not-live ('%s')" % str(_client.last_intent_error))
	_assert(guest_wolf2.health == HEALTH,
		"the client restored the predicted amount (%d of %d)" % [guest_wolf2.health, HEALTH])
	_assert(_rolled_back.size() == 1,
		"the rollback is reported once (%d)" % _rolled_back.size())
	if not _rolled_back.is_empty():
		_assert(int(_rolled_back[0].get("amount", 0)) == predicted2,
			"the rollback names the predicted amount (%d)" % int(_rolled_back[0].get("amount", 0)))
		_assert(str(_rolled_back[0].get("code", "")) == NetAuthority.REFUSE_TARGET_NOT_LIVE,
			"the rollback carries the host's code ('%s')" % str(_rolled_back[0].get("code", "")))

	# --- E. the host's own cast applies once, never twice ------------------
	SkillIntentGate.install(_host)
	var host_caster := Body.new()
	host_caster.entity_id = HERO
	host_caster.character_class = str(melee.required_class)
	root.add_child(host_caster)
	await process_frame
	_host.poll(0.05)
	var before: int = host_wolf.health
	var own_skill = melee.duplicate()
	own_skill.damage = 7
	own_skill.damage_min = 7
	own_skill.damage_max = 7
	own_skill.cooldown = 0.0
	var own: Dictionary = _cs.execute_skill(host_caster, own_skill, host_wolf)
	_assert(bool(own.get("success", false)),
		"the host's own cast executes (%s)" % str(own.get("reason", "")))
	var own_delta: int = before - host_wolf.health
	_assert(own_delta == int(own.get("damage_dealt", -1)),
		"the host's own cast applied its damage once (%d)" % own_delta)
	var applied_after_own: int = _host_applied.size()
	_accumulate(20, 0.02)
	_assert(_host_applied.size() == applied_after_own,
		"the host's own judge did not re-apply its cast (%d)" % _host_applied.size())
	_assert(host_wolf.health == before - own_delta,
		"the host's wolf did not lose a second hit (%d)" % host_wolf.health)

	# --- F. the resolver's named refusals ---------------------------------
	var no_skill: Dictionary = HostIntentResolver.apply({
		"kind": "damage", "actor": GUEST, "target": WOLF, "skill_id": "skill_nope", "damage": 1.0})
	_assert(not bool(no_skill.get("ok", true)) and
		str(no_skill.get("code", "")) == NetAuthority.REFUSE_NO_SKILL_RECORD,
		"an unauthorized skill id refuses no-skill-record ('%s')" % str(no_skill.get("code", "")))
	var no_actor: Dictionary = HostIntentResolver.apply({
		"kind": "damage", "actor": "nobody", "target": WOLF,
		"skill_id": str(ranged.skill_id), "damage": 1.0})
	_assert(str(no_actor.get("code", "")) == NetAuthority.REFUSE_ACTOR_NOT_LIVE,
		"a body the host does not hold refuses actor-not-live ('%s')" % str(no_actor.get("code", "")))
	var no_target: Dictionary = HostIntentResolver.apply({
		"kind": "damage", "actor": GUEST, "target": "nobody",
		"skill_id": str(ranged.skill_id), "damage": 1.0})
	_assert(str(no_target.get("code", "")) == NetAuthority.REFUSE_TARGET_NOT_LIVE,
		"a target the host does not hold refuses target-not-live ('%s')" % str(no_target.get("code", "")))
	_assert(is_zero_approx(float(no_target.get("applied", -1.0))),
		"a refused intent applied nothing (%.1f)" % float(no_target.get("applied", -1.0)))

	HostIntentResolver.clear_bodies()
	SkillIntentGate.clear()
	_client.close("test done")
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
	print("TestCastAuthority: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
