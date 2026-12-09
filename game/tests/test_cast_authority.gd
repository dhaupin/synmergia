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
## Round 29 extends the same receipt to the other two kinds, and to the cost:
##   - a joined MEND is applied on the host's ally through the shared door, and
##     `applied` is the SIGNED health delta (negative), so a client's 10-point
##     prediction settles to the host's authored 40 by healing only the gap;
##   - a mend on a full-health ally reports 0 and DAMAGES NOBODY, while the
##     host's caster still pays its 25 mana exactly once;
##   - a joined CONTROL lands its authored status on the host's target and
##     reports a 0 health delta;
##   - a mend whose caster the host does not hold refuses `actor-not-live`, and
##     a mend the host's body cannot pay is legal but NOT executed (applied 0).
## Round 30 removes the probe table from the joined path: the host SEATS the
## body it holds for a peer (`NetSession.bind_seat_body`, keyed by the peer's
## claimed body id) and `HostIntentResolver` reads that seat before any probe
## or registry entry, so a joined cast resolves through the session's peer ->
## body mapping. A world that seats the wrong body is refused by name, a peer
## that names ANOTHER peer's body is refused `actor-mismatch`, an unseated peer
## refuses `actor-not-live`, re-seating recovers, and a departing peer's seat
## body is dropped.
## Round 39 adds the COST readback:
##   - an accepted echo carries the caster's post-cast mana and the skill's
##     remaining cooldown, and the client settles its own body and runtime skill
##     to them (its own prediction is discarded, not blended);
##   - a refused cast puts the mana and cooldown back with the health delta;
##   - the host's own cast sends no echo, so its readout is untouched.
## Two sessions in ONE process on loopback is the harness. What this does NOT
## hold: two machines or loot authority.
extends SceneTree

const PORT: int = 18160
const SECRET: String = "heron"
const HERO: String = "hero"
const GUEST: String = "guest"
const WOLF: String = "wolf"
const WOLF2: String = "wolf2"
const WOLF3: String = "wolf3"
const ALLY: String = "ally"
const HEALTH: int = 500
const RECORD: String = "res://data/balance/intent_bounds.tres"
const RANGED_SKILL: String = "res://data/skills/ranger/human_aimed_shot.tres"
const MELEE_SKILL: String = "res://data/skills/akkan_attacker/human_attacker_sig.tres"
const HEAL_SKILL: String = "res://data/skills/healer/human_holy_light.tres"
## A pure control with its debuff applied at cast (no band fan-out), so the
## probe's target -- held only in the resolver's body table -- is the body the
## status must land on.
const CONTROL_SKILL: String = "res://data/skills/mage/human_arcane_slow.tres"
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
var _acks: Array = []
var _readbacks: Array = []
var _readback_rollbacks: Array = []


class Body extends Node3D:
	var entity_id := ""
	var level := 10
	var character_class := ""
	# The hitbox sweep reads a body's team when it decides who a ring may hit.
	var team_id := 0
	# Mana is a real cost the host pays when its door executes, so the probe
	# body carries it and the receipt reads the number before/after.
	var current_mana := 1000
	var max_mana := 1000
	# A real health pool so a mend on the SEAT body is measurable.
	var health := 400
	var max_health := 500
	func heal(amount: int) -> void:
		health = min(max_health, health + amount)
	# A rating high enough that the single hit roll cannot miss (and a crit
	# chance low enough that a heal cannot double-roll): the authority legs
	# must not be flaky on a 10% miss or a lucky crit.
	var stats := {"hit_rating": 100000.0, "crit_chance": -100000.0}
	func get_attack_power() -> int:
		return 40
	func get_spell_power() -> int:
		return 0
	func get_healing_power() -> int:
		return 0
	# The hitbox sweep may also touch the caster body; a probe stays answerable.
	func take_damage(_amount: int, _source = null, _damage_type: String = "", _crit: bool = false) -> void:
		pass
	func is_alive() -> bool:
		return true
	func apply_status_effect(_effect) -> void:
		pass


class Mark extends Node3D:
	var entity_id := "wolf"
	var level := 1
	var team_id := 0
	# Negative defence ratings clamp every avoidance chance to 0, so the
	# measured number is the damage the door applied, not a dodge.
	var stats := {"dodge_rating": -100000.0, "parry_rating": -100000.0, "block_rating": -100000.0}
	var health := HEALTH
	var max_health := HEALTH
	# Every effect the shared door seats on this body, so a control leg can
	# assert the authored status landed on the HOST's target.
	var statuses: Array = []
	func take_damage(amount: int, _source = null, _damage_type: String = "", _crit: bool = false) -> void:
		health -= amount
	func heal(amount: int) -> void:
		health = min(max_health, health + amount)
	func is_alive() -> bool:
		return health > 0
	func apply_status_effect(effect) -> void:
		statuses.append(effect)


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
	# The guest's body is NOT in the probe table: a joined caster must resolve
	# through the session's seat mapping (round 30). Only the host's enemies
	# are probes here.
	HostIntentResolver.install_bodies({WOLF: host_wolf, WOLF3: host_wolf3})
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

	# --- B0. the host SEATS the body it holds for that peer -----------------
	var peers: Array = _host.peer_ids()
	var guest_peer: int = int(peers[0]) if not peers.is_empty() else 0
	_assert(guest_peer != 0, "the host's roster names the guest peer (%d)" % guest_peer)
	var wrong_seat: Dictionary = _host.bind_seat_body(guest_peer, host_wolf)
	_assert(not bool(wrong_seat.get("ok", true)) and
		str(wrong_seat.get("reason", "")).contains("claimed"),
		"seating a body the peer did not claim is refused by name ('%s')" % str(wrong_seat.get("reason", "")))
	_assert(_host.seat_body_for_agent(GUEST) == null,
		"a refused seat leaves no body behind for that claim")
	var seat: Dictionary = _host.bind_seat_body(guest_peer, host_actor)
	_assert(bool(seat.get("ok", false)),
		"the host seats the guest's own body (%s)" % str(seat.get("reason", "")))
	_assert(_host.seat_body_for_agent(GUEST) == host_actor,
		"the seat answers for the body id the peer claimed")
	_client.intent_acknowledged.connect(func(tick: int) -> void:
		_acks.append(tick))
	_client.prediction_reconciled.connect(func(predicted: float, applied: float) -> void:
		_reconciled.append({"predicted": predicted, "applied": applied}))
	_client.prediction_rolled_back.connect(func(amount: float, code: String) -> void:
		_rolled_back.append({"amount": amount, "code": code}))
	_client.readback_settled.connect(func(mana: int, cooldown: float) -> void:
		_readbacks.append({"mana": mana, "cooldown": cooldown}))
	_client.readback_rolled_back.connect(func(mana: int, cooldown: float) -> void:
		_readback_rollbacks.append({"mana": mana, "cooldown": cooldown}))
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
	_assert(_host.last_intent_ack.is_empty(),
		"the host's own cast sends no readback echo (it needs none)")

	# --- G. a joined HEAL is applied on the host and settles ---------------
	var heal_schema = load(HEAL_SKILL)
	var control_schema = load(CONTROL_SKILL)
	_assert(heal_schema != null and control_schema != null,
		"the heal and control records load")
	var host_ally: Mark = null
	if heal_schema != null:
		# Section E armed the gate with the host's session for its own cast;
		# the mend legs are the JOINED side's, so re-arm it here.
		SkillIntentGate.install(_client)
		host_actor.character_class = "human_cleric"
		host_actor.current_mana = 1000
		host_ally = Mark.new()
		host_ally.entity_id = ALLY
		host_ally.health = 460
		root.add_child(host_ally)
		# Still no GUEST entry: the caster comes from the seat binding above.
		HostIntentResolver.install_bodies({WOLF: host_wolf, WOLF3: host_wolf3, ALLY: host_ally})
		var guest_healer := Body.new()
		guest_healer.entity_id = GUEST
		guest_healer.character_class = "human_cleric"
		root.add_child(guest_healer)
		var guest_ally := Mark.new()
		guest_ally.entity_id = ALLY
		guest_ally.health = 460
		root.add_child(guest_ally)
		await process_frame
		var heal: Skill = SkillScript.from_schema(heal_schema)
		heal.cooldown = 0.0
		var acks_before: int = _acks.size()
		var heal_cast: Dictionary = _cs.execute_skill(guest_healer, heal, guest_ally)
		_assert(bool(heal_cast.get("success", false)),
			"a joined mend runs as prediction (%s)" % str(heal_cast.get("reason", "")))
		_assert(bool(heal_cast.get("net", {}).get("pending", false)),
			"the mend is pending the host's verdict")
		var predicted_heal: float = -float(heal_cast.get("heal_applied", 0))
		_assert(predicted_heal < 0.0,
			"the client predicted a mend (%.0f health)" % predicted_heal)
		var heal_ack := _drive_until(func() -> bool: return _acks.size() > acks_before, 3000)
		_assert(heal_ack, "the host's verdict on the mend reaches the client")
		var applied_heal: float = float(_client.last_intent_ack.get("applied", 1.0))
		_assert(is_equal_approx(applied_heal, -40.0),
			"the host applied the authored 40-point mend as a negative delta (%.0f)" % applied_heal)
		_assert(host_ally.health == 500,
			"the host's ally was mended to full (%d of %d)" % [host_ally.health, HEALTH])
		_assert(guest_ally.health == host_ally.health,
			"the client's ally settles on the host's number (%d vs %d)" % [guest_ally.health, host_ally.health])
		_assert(host_actor.current_mana == 975,
			"the host's caster paid the mend's 25 mana once (%d)" % host_actor.current_mana)

		# G2. a pinned client mend settles to the host's authored amount.
		host_ally.health = 460
		guest_ally.health = 460
		var reconciles_before: int = _reconciled.size()
		var acks2: int = _acks.size()
		var pinned_heal: Skill = SkillScript.from_schema(heal_schema)
		pinned_heal.heal_amount = 10
		pinned_heal.cooldown = 0.0
		var pinned_heal_cast: Dictionary = _cs.execute_skill(guest_healer, pinned_heal, guest_ally)
		_assert(bool(pinned_heal_cast.get("success", false)), "a pinned 10-point mend predicts")
		var mend_predicted: float = -float(pinned_heal_cast.get("heal_applied", 0))
		_assert(is_equal_approx(mend_predicted, -10.0),
			"the client predicted its own copy's mend (%.0f)" % mend_predicted)
		var pinned_ack := _drive_until(func() -> bool: return _acks.size() > acks2, 3000)
		_assert(pinned_ack, "the host's mend verdict reaches the client")
		var applied2: float = float(_client.last_intent_ack.get("applied", 0.0))
		_assert(is_equal_approx(applied2, -40.0),
			"the host healed its own authored amount (%.0f)" % applied2)
		_assert(guest_ally.health == 500 and host_ally.health == 500,
			"both allies settle to full (%d / %d)" % [guest_ally.health, host_ally.health])
		_assert(_reconciled.size() == reconciles_before + 1,
			"exactly one reconciliation settled the mend (%d new)" % (_reconciled.size() - reconciles_before))
		if _reconciled.size() > reconciles_before:
			var rec: Dictionary = _reconciled[reconciles_before]
			_assert(is_equal_approx(float(rec.get("predicted", 0.0)), mend_predicted),
				"the reconciliation names the predicted mend (%.0f)" % float(rec.get("predicted", 0.0)))
			_assert(is_equal_approx(float(rec.get("applied", 0.0)), -40.0),
				"the reconciliation names the host's mend (%.0f)" % float(rec.get("applied", 0.0)))

		# G3. a full-health mend restores 0 and must not damage; mana still paid.
		var acks3: int = _acks.size()
		var mana_before: int = host_actor.current_mana
		var full_heal: Skill = SkillScript.from_schema(heal_schema)
		full_heal.cooldown = 0.0
		var full_cast: Dictionary = _cs.execute_skill(guest_healer, full_heal, guest_ally)
		_assert(bool(full_cast.get("success", false)), "a mend on a full ally still casts")
		var full_ack := _drive_until(func() -> bool: return _acks.size() > acks3, 3000)
		_assert(full_ack, "the host's verdict on the full-health mend arrives")
		_assert(is_zero_approx(float(_client.last_intent_ack.get("applied", 1.0))),
			"a mend on a full-health ally reports a 0 delta (%.1f)" % float(_client.last_intent_ack.get("applied", 1.0)))
		_assert(host_ally.health == HEALTH and guest_ally.health == HEALTH,
			"a full-health mend damaged nobody (%d / %d)" % [host_ally.health, guest_ally.health])
		_assert(host_actor.current_mana == mana_before - 25,
			"the host still paid the mend's mana (%d -> %d)" % [mana_before, host_actor.current_mana])

		# --- G4. the client's READOUT settles to the host's numbers ---------
		# A joined cast is a prediction, so the client's mana and cooldown are
		# its own arithmetic. The host's echo carries what it actually spent,
		# and the client settles to that -- never to its own copy.
		var readbacks_before: int = _readbacks.size()
		host_actor.current_mana = 1000
		guest_healer.current_mana = 900
		host_ally.health = 460
		guest_ally.health = 460
		var readback_skill: Skill = SkillScript.from_schema(heal_schema)
		# The client's copy claims a 2 s cooldown while the authored record
		# owns 3 s: the two numbers cannot agree by luck.
		readback_skill.cooldown = 2.0
		var acks6: int = _acks.size()
		var rb_cast: Dictionary = _cs.execute_skill(guest_healer, readback_skill, guest_ally)
		_assert(bool(rb_cast.get("success", false)),
			"a joined mend with a readout predicts (%s)" % str(rb_cast.get("reason", "")))
		var client_mana_predicted: int = guest_healer.current_mana
		_assert(client_mana_predicted == 875,
			"the client's own prediction spent its 25 mana (%d of 900)" % client_mana_predicted)
		# A runtime skill's cooldown ticks, so the numbers are compared inside a
		# tick of the value each side started from.
		_assert(float(readback_skill.get_cooldown_remaining()) > 1.5
				and float(readback_skill.get_cooldown_remaining()) <= 2.01,
			"the client's copy started its own ~2 s cooldown (%.2f)" % float(readback_skill.get_cooldown_remaining()))
		var rb_ok := _drive_until(func() -> bool: return _acks.size() > acks6, 3000)
		_assert(rb_ok, "the host's echo reaches the client")
		var ack_mana: int = int(_client.last_intent_ack.get("mana", -9999))
		var ack_cooldown: float = float(_client.last_intent_ack.get("cooldown", -1.0))
		_assert(ack_mana == 975,
			"the echo carries the host's post-cast mana (%d of 1000)" % ack_mana)
		_assert(ack_cooldown > 2.5 and ack_cooldown <= 3.01,
			"the echo carries the authored ~3 s cooldown (%.2f)" % ack_cooldown)
		_assert(guest_healer.current_mana == host_actor.current_mana,
			"the client's mana settles on the host's number (%d vs %d)" % [
				guest_healer.current_mana, host_actor.current_mana])
		_assert(guest_healer.current_mana != client_mana_predicted,
			"the readout did NOT keep the client's prediction (%d)" % client_mana_predicted)
		_assert(absf(float(readback_skill.get_cooldown_remaining()) - ack_cooldown) <= 0.3,
			"the client's skill settles to the host's cooldown (%.2f vs %.2f)" % [
				float(readback_skill.get_cooldown_remaining()), ack_cooldown])
		_assert(_readbacks.size() == readbacks_before + 1,
			"the settlement is reported once (%d new)" % (_readbacks.size() - readbacks_before))
		if _readbacks.size() > readbacks_before:
			_assert(int(_readbacks[readbacks_before].get("mana", -1)) == ack_mana,
				"the settlement names the host's mana (%d)" % int(_readbacks[readbacks_before].get("mana", -1)))

		# --- G5. a refusal puts the readout back ----------------------------
		# The host does not hold this ally, so the mend is refused after it was
		# predicted; the mana and the cooldown the client spent must come back.
		SkillIntentGate.install(_client)
		var guest_orphan := Mark.new()
		guest_orphan.entity_id = "ally_orphan"
		root.add_child(guest_orphan)
		await process_frame
		var orphan_heal: Skill = SkillScript.from_schema(heal_schema)
		orphan_heal.cooldown = 2.0
		var mana_before_cast: int = guest_healer.current_mana
		var cooldown_before_cast: float = float(orphan_heal.get_cooldown_remaining())
		var rolled_before: int = _rolled_back.size()
		var roll_readback_before: int = _readback_rollbacks.size()
		var err_before: String = _client.last_intent_error
		var orphan_cast: Dictionary = _cs.execute_skill(guest_healer, orphan_heal, guest_orphan)
		_assert(bool(orphan_cast.get("success", false)),
			"the orphaned mend predicts (%s)" % str(orphan_cast.get("reason", "")))
		_assert(guest_healer.current_mana == mana_before_cast - 25,
			"the prediction spent its mana (%d -> %d)" % [mana_before_cast, guest_healer.current_mana])
		var refuse_ok := _drive_until(
			func() -> bool: return _client.last_intent_error != "" and _client.last_intent_error != err_before, 3000)
		_assert(refuse_ok, "the host's late refusal reaches the client")
		_assert(str(_client.last_intent_error).contains(NetAuthority.REFUSE_TARGET_NOT_LIVE),
			"the refusal names target-not-live ('%s')" % str(_client.last_intent_error))
		_assert(guest_healer.current_mana == mana_before_cast,
			"the refusal puts the client's mana back (%d of %d)" % [guest_healer.current_mana, mana_before_cast])
		_assert(is_equal_approx(float(orphan_heal.get_cooldown_remaining()), cooldown_before_cast),
			"the refusal puts the client's cooldown back (%.1f)" % float(orphan_heal.get_cooldown_remaining()))
		_assert(_readback_rollbacks.size() == roll_readback_before + 1,
			"the readout rollback is reported once (%d new)" % (_readback_rollbacks.size() - roll_readback_before))
		_assert(_rolled_back.size() == rolled_before + 1,
			"the health rollback is still reported once (%d new)" % (_rolled_back.size() - rolled_before))

	# --- H. a joined CONTROL lands its status on the host ------------------
	if control_schema != null and host_ally != null:
		host_actor.character_class = "human_sorcerer"
		var slow: Skill = SkillScript.from_schema(control_schema)
		slow.cooldown = 0.0
		var built: Dictionary = NetAuthority.intent_for_skill(slow, GUEST, WOLF, 0.0,
			int(_client.status().get("tick", 0)))
		_assert(bool(built.get("ok", false)),
			"the slow derives an intent (%s)" % str(built.get("code", "")))
		var control_intent: Dictionary = built.get("intent", {})
		_assert(str(control_intent.get("kind", "")) == NetAuthority.KIND_CONTROL,
			"the slow claims the control kind ('%s')" % str(control_intent.get("kind", "")))
		var statuses_before: int = host_wolf.statuses.size()
		var wolf_health_before: int = host_wolf.health
		var acks4: int = _acks.size()
		var send: Dictionary = _client.send_intent(control_intent)
		_assert(bool(send.get("ok", false)),
			"the control intent reaches the wire (%s)" % str(send.get("code", "")))
		var status_ok := _drive_until(
			func() -> bool: return host_wolf.statuses.size() > statuses_before, 3000)
		_assert(status_ok, "the host's target received the authored status")
		_assert(host_wolf.statuses.size() == statuses_before + 1,
			"exactly one status landed on the host's target (%d new)" % (host_wolf.statuses.size() - statuses_before))
		_assert(host_wolf.health == wolf_health_before,
			"control deals no health (%d -> %d)" % [wolf_health_before, host_wolf.health])
		_drive_until(func() -> bool: return _acks.size() > acks4, 3000)
		_assert(is_zero_approx(float(_client.last_intent_ack.get("applied", 1.0))),
			"control reports a 0 health delta (%.1f)" % float(_client.last_intent_ack.get("applied", 1.0)))

	# --- F. the resolver's named refusals ---------------------------------
	# --- I. the caster resolves through the PEER MAPPING -------------------
	# (a) a mend that names the caster heals the SEAT body on the host, and the
	# intent has no probe entry for that body.
	if heal_schema != null:
		SkillIntentGate.install(_client)
		host_actor.character_class = "human_cleric"
		host_actor.current_mana = 1000
		host_actor.health = 400
		var self_heal: Skill = SkillScript.from_schema(heal_schema)
		self_heal.cooldown = 0.0
		var acks5: int = _acks.size()
		var mana_self: int = host_actor.current_mana
		var self_built: Dictionary = NetAuthority.intent_for_skill(self_heal, GUEST, GUEST, 0.0,
			int(_client.status().get("tick", 0)))
		_assert(bool(self_built.get("ok", false)),
			"a self-mend intent derives (%s)" % str(self_built.get("code", "")))
		var self_sent: Dictionary = _client.send_intent(self_built.get("intent", {}))
		_assert(bool(self_sent.get("ok", false)), "the self-mend reaches the wire")
		var self_ok := _drive_until(func() -> bool: return _acks.size() > acks5, 3000)
		_assert(self_ok, "the host settles the self-mend")
		_assert(host_actor.health == 440,
			"the seat body was mended by the authored 40 (%d of 500)" % host_actor.health)
		_assert(host_actor.current_mana == mana_self - 25,
			"the seated caster paid its mana (%d -> %d)" % [mana_self, host_actor.current_mana])

		# (b) a targetless mend falls back to the seat body at the resolver.
		host_actor.health = 400
		var direct: Dictionary = HostIntentResolver.apply({
			"kind": "heal", "actor": GUEST, "target": "",
			"skill_id": "human_holy_light", "damage": 0.0}, _host)
		_assert(bool(direct.get("ok", false)) and is_equal_approx(float(direct.get("applied", 0.0)), -40.0),
			"a targetless mend seats on the caster body (%.0f)" % float(direct.get("applied", 0.0)))
		_assert(host_actor.health == 440,
			"the targetless mend healed the seat body (%d of 500)" % host_actor.health)

	# (c) a client naming another peer's body is refused by name.
	SkillIntentGate.install(_client)
	var wolf_before_mismatch: int = host_wolf.health
	var mismatch_intent: Dictionary = (NetAuthority.intent_for_skill(
		ranged, HERO, WOLF, 10.0, int(_client.status().get("tick", 0)))).get("intent", {})
	var mismatch_send: Dictionary = _client.send_intent(mismatch_intent)
	_assert(bool(mismatch_send.get("ok", false)), "a mismatched actor intent reaches the wire")
	var mismatch_ok := _drive_until(
		func() -> bool: return str(_client.last_intent_error).contains(NetAuthority.REFUSE_ACTOR_MISMATCH), 3000)
	_assert(mismatch_ok, "the host refuses an actor that is not this peer's body ('%s')" % str(_client.last_intent_error))
	_assert(host_wolf.health == wolf_before_mismatch,
		"the refused mismatch applied nothing (%d)" % host_wolf.health)

	# (d) a peer whose seat body is gone refuses actor-not-live, by name.
	_host.unbind_seat_body(guest_peer)
	_assert(_host.seat_body_for_agent(GUEST) == null, "unbinding removes the seat body")
	var orphan_intent: Dictionary = (NetAuthority.intent_for_skill(
		ranged, GUEST, WOLF, 10.0, int(_client.status().get("tick", 0)))).get("intent", {})
	var orphan_send: Dictionary = _client.send_intent(orphan_intent)
	_assert(bool(orphan_send.get("ok", false)), "the orphaned cast reaches the wire")
	var orphan_ok := _drive_until(
		func() -> bool: return str(_client.last_intent_error).contains(NetAuthority.REFUSE_ACTOR_NOT_LIVE), 3000)
	_assert(orphan_ok, "a peer with no seat body refuses actor-not-live ('%s')" % str(_client.last_intent_error))
	_assert(host_wolf.health == wolf_before_mismatch,
		"the orphaned cast applied nothing (%d)" % host_wolf.health)

	# (e) re-seating recovers: the very next cast applies again. The seat body
	# carries the mend's class from (a), so it wears the ranger identity the
	# damage skill requires before the door will execute it.
	host_actor.character_class = str(ranged.required_class)
	_host.bind_seat_body(guest_peer, host_actor)
	var reseat_intent: Dictionary = (NetAuthority.intent_for_skill(
		ranged, GUEST, WOLF, 10.0, int(_client.status().get("tick", 0)))).get("intent", {})
	var before_reseat: int = host_wolf.health
	_client.send_intent(reseat_intent)
	var reseat_ok := _drive_until(func() -> bool: return host_wolf.health < before_reseat, 3000)
	_assert(reseat_ok, "a re-seated body applies the next cast (%d of %d)" % [host_wolf.health, before_reseat])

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
		"skill_id": str(ranged.skill_id), "damage": 1.0}, _host)
	_assert(str(no_target.get("code", "")) == NetAuthority.REFUSE_TARGET_NOT_LIVE,
		"a target the host does not hold refuses target-not-live ('%s')" % str(no_target.get("code", "")))
	_assert(is_zero_approx(float(no_target.get("applied", -1.0))),
		"a refused intent applied nothing (%.1f)" % float(no_target.get("applied", -1.0)))
	var no_heal_actor: Dictionary = HostIntentResolver.apply({
		"kind": "heal", "actor": "nobody", "target": ALLY,
		"skill_id": "human_holy_light", "damage": 0.0})
	_assert(str(no_heal_actor.get("code", "")) == NetAuthority.REFUSE_ACTOR_NOT_LIVE,
		"a mend whose caster has no body refuses actor-not-live ('%s')" % str(no_heal_actor.get("code", "")))
	var mana_left: int = host_actor.current_mana
	host_actor.current_mana = 0
	var broke: Dictionary = HostIntentResolver.apply({
		"kind": "heal", "actor": GUEST, "target": ALLY,
		"skill_id": "human_holy_light", "damage": 0.0}, _host)
	_assert(bool(broke.get("ok", false)) and not bool(broke.get("executed", true)),
		"a mend its caster cannot pay is legal but NOT executed (executed=%s)" % str(broke.get("executed", true)))
	_assert(is_zero_approx(float(broke.get("applied", -1.0))),
		"the unaffordable mend applied nothing (%.1f)" % float(broke.get("applied", -1.0)))
	_assert(host_ally.health == HEALTH,
		"the unaffordable mend left the ally at %d" % host_ally.health)
	host_actor.current_mana = mana_left

	# (f) a peer that leaves takes its seat body with it.
	_client.close("test done")
	_accumulate(80, 0.02)
	_assert(_host.seat_body_for_agent(GUEST) == null,
		"a departed peer's seat body is dropped")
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
	print("TestCastAuthority: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
