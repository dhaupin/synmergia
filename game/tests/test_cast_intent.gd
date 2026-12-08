## test_cast_intent.gd - a local cast goes through the intent law before it runs.
##
## Run: sh ./scripts/godot_test_runner.sh test_cast_intent -j 1
##
## The band law was proven with tests as its only callers. This receipt pins
## the FIRST production call site: `CombatSystem.execute_skill` asks
## `SkillIntentGate` about a local body's targeted DAMAGE cast on a live
## session, and a refusal stops the cast before `skill.execute` touches
## anything.
##
## What it holds:
##   - the host's own seat (peer 1) is judged synchronously: a real 30 m
##     ranged skill derives the ranged band and is ACCEPTED, and the cast
##     proceeds with the verdict attached;
##   - a claim the band law cannot carry (a 100 m skill) stops the cast by
##     name (`unbounded-skill`) and the skill never executes (its cooldown
##     was never set);
##   - a judge refusal the claim cannot pre-see (a damage claim past the
##     band's ceiling) stops the cast by name (`bad-damage`) for the same
##     reason;
##   - a JOINED client's cast is DERIVED, SENT and pending: the host accepts
##     it as a `damage` intent carrying the skill's band and the guest's
##     claimed actor -- no position, reach or band is typed by the caller;
##   - a joined-but-not-yet-welcomed client refuses locally `not-joined` and
##     puts nothing on the wire;
##   - OFFLINE play is untouched: no intent is built, nothing is judged, and
##     the cast still executes;
##   - a HEAL and a pure CONTROL cast route on their own kinds, derived from
##     the skill: a real 25 m mend and a real 0 m taunt are accepted, a
##     targetless one names its own caster, and a damaging stun stays a damage
##     intent (the damage is the half that can hurt).
##
## What it does NOT hold, and nobody may claim from it: hit resolution, damage
## or heal application, loot authority, prediction rollback, cooldown/mana
## authority, or two machines.
extends SceneTree

const PORT: int = 18150
const SECRET: String = "osprey"
const HERO: String = "hero"
const GUEST: String = "guest"
const RECORD: String = "res://data/balance/intent_bounds.tres"
const MELEE_SKILL: String = "res://data/skills/akkan_attacker/human_attacker_sig.tres"
const RANGED_SKILL: String = "res://data/skills/ranger/human_aimed_shot.tres"
const HEAL_SKILL: String = "res://data/skills/healer/human_holy_light.tres"
const CONTROL_SKILL: String = "res://data/skills/tank/human_taunt.tres"
const DRAIN_SKILL: String = "res://data/skills/healer/synthetic_drain_pulse.tres"
const HYBRID_CONTROL_SKILL: String = "res://data/skills/tank/human_shield_toss.tres"
const SkillScript = preload("res://core/combat/skill.gd")
const SkillIntentGate = preload("res://core/net/skill_intent_gate.gd")
const HostIntentResolver = preload("res://core/net/host_intent_resolver.gd")

var _pass := 0
var _fail := 0
var _host: NetSession = null
var _client: NetSession = null
var _cs = null
var _accepted: Array = []


class Body extends Node3D:
	var entity_id := ""
	var level := 10
	var character_class := ""
	var stats := {}
	func get_attack_power() -> int:
		return 0
	func get_spell_power() -> int:
		return 0
	func get_healing_power() -> int:
		return 0


class Mark extends Node3D:
	var entity_id := "wolf"
	var level := 1
	var stats := {}
	var damage_taken := 0
	func take_damage(amount: int, _source = null, _damage_type: String = "", _crit: bool = false) -> void:
		damage_taken += amount
	func is_alive() -> bool:
		return true
	func apply_status_effect(_effect) -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== CAST INTENT ===")
	var record = load(RECORD)
	_assert(record != null, "the intent bounds record loads")
	if record == null:
		_finish()
		return
	NetAuthority.install(record)
	_assert(NetAuthority.is_installed(), "the intent law has a record installed")
	_cs = root.get_node_or_null("CombatSystem")
	_assert(_cs != null, "CombatSystem autoload present")

	var melee_schema = load(MELEE_SKILL)
	var ranged_schema = load(RANGED_SKILL)
	_assert(melee_schema != null and ranged_schema != null, "the melee and ranged skill records load")
	if melee_schema == null or ranged_schema == null or _cs == null:
		_finish()
		return
	# The record on disk is a SkillSchema; a cast holds the runtime Skill built
	# from it (Skill.from_schema), so the receipt casts the same shape.
	var melee: Skill = SkillScript.from_schema(melee_schema)
	var ranged: Skill = SkillScript.from_schema(ranged_schema)
	_assert(float(ranged.get_damage_range().y) > 0.0,
		"the ranged skill authors a positive damage claim (%.0f)" % float(ranged.get_damage_range().y))

	# --- A. OFFLINE is untouched -------------------------------------------
	SkillIntentGate.clear()
	var solo := NetSession.new()
	SkillIntentGate.install(solo)
	var solo_caster := Body.new()
	solo_caster.entity_id = HERO
	solo_caster.character_class = str(melee.required_class)
	root.add_child(solo_caster)
	var solo_target := Mark.new()
	root.add_child(solo_target)
	await process_frame
	var offline_gate: Dictionary = SkillIntentGate.gate(solo_caster, ranged, solo_target)
	_assert(not bool(offline_gate.get("routed", true)),
		"an offline session routes nothing (%s)" % str(offline_gate.get("skip", "")))
	_assert(bool(offline_gate.get("ok", false)), "an unrouted gate never refuses a cast")
	var offline_skill = melee.duplicate()
	offline_skill.cooldown = 0.0
	var offline_cast: Dictionary = _cs.execute_skill(solo_caster, offline_skill, null)
	_assert(bool(offline_cast.get("success", false)),
		"an offline cast still executes (%s)" % str(offline_cast.get("reason", "")))
	_assert(offline_cast.has("net") and not bool(offline_cast.get("net", {}).get("routed", true)),
		"the offline cast reports it was not routed")

	# --- B. the host's own seat is judged synchronously ---------------------
	_host = NetSession.new()
	_host.agent_id = HERO
	var h: Dictionary = _host.host(PORT, SECRET)
	_assert(bool(h.get("ok", false)), "a host binds %d (%s)" % [PORT, str(h.get("reason", ""))])
	SkillIntentGate.install(_host)
	_assert(SkillIntentGate.is_armed(), "the gate is armed by a live session")
	_host.intent_accepted.connect(func(peer_id: int, intent: Dictionary, tick: int) -> void:
		_accepted.append({"peer_id": peer_id, "intent": intent, "tick": tick}))

	var host_caster := Body.new()
	host_caster.entity_id = HERO
	host_caster.character_class = str(melee.required_class)
	root.add_child(host_caster)
	var host_target := Mark.new()
	root.add_child(host_target)
	await process_frame
	_host.poll(0.05)
	var host_gate: Dictionary = SkillIntentGate.gate(host_caster, ranged, host_target)
	_assert(bool(host_gate.get("routed", false)), "the host's own body routes its cast")
	_assert(bool(host_gate.get("ok", false)),
		"the host's 30 m shot is accepted (%s)" % str(host_gate.get("code", "")))
	_assert(str(host_gate.get("band", "")) == "ranged",
		"the accepted claim names the ranged band ('%s')" % str(host_gate.get("band", "")))
	_assert(is_equal_approx(float(host_gate.get("damage_claim", -1.0)),
		float(ranged.get_damage_range().y)),
		"the damage claim IS the skill's authored ceiling (%.0f)" % float(host_gate.get("damage_claim", -1.0)))
	var accepted_intent: Dictionary = host_gate.get("intent", {})
	_assert(str(accepted_intent.get("band_source", "")) == "skill",
		"the accepted intent says its band came from the skill ('%s')" % str(accepted_intent.get("band_source", "")))
	_assert(str(accepted_intent.get("skill_id", "")) == str(ranged.skill_id),
		"the accepted intent names the runtime skill id ('%s')" % str(accepted_intent.get("skill_id", "")))
	_assert(str(accepted_intent.get("actor", "")) == HERO,
		"the accepted intent names the claimed body ('%s')" % str(accepted_intent.get("actor", "")))
	_assert(_accepted.size() == 1, "the host's own judge accepted exactly one intent (%d)" % _accepted.size())

	# The accepted cast runs: the seam returns success with the verdict.
	var host_skill = melee.duplicate()
	host_skill.damage = 5
	host_skill.damage_min = 5
	host_skill.damage_max = 5
	host_skill.cooldown = 0.0
	var host_cast: Dictionary = _cs.execute_skill(host_caster, host_skill, host_target)
	_assert(bool(host_cast.get("success", false)),
		"an accepted targeted cast still executes (%s)" % str(host_cast.get("reason", "")))
	_assert(host_cast.has("net") and bool(host_cast.get("net", {}).get("routed", false)),
		"the executed cast carries its routed verdict")

	# --- B2. a heal and a control cast route on their own kinds -----------
	# The protocol spoke ONE kind until round 27: a healer's mend and a tank's
	# taunt never reached the judge. Both now derive from the SKILL record,
	# never from the caller, and route through the same door.
	var heal_schema = load(HEAL_SKILL)
	var control_schema = load(CONTROL_SKILL)
	var drain_schema = load(DRAIN_SKILL)
	var hybrid_schema = load(HYBRID_CONTROL_SKILL)
	_assert(heal_schema != null and control_schema != null and drain_schema != null and hybrid_schema != null,
		"the heal, control, drain and hybrid skill records load")
	if heal_schema == null or control_schema == null or drain_schema == null or hybrid_schema == null:
		_finish()
		return
	var heal: Skill = SkillScript.from_schema(heal_schema)
	var control: Skill = SkillScript.from_schema(control_schema)
	var drain: Skill = SkillScript.from_schema(drain_schema)
	var hybrid: Skill = SkillScript.from_schema(hybrid_schema)
	_assert(str(NetAuthority.kind_for_skill(heal)) == "heal",
		"a real mend derives the heal kind ('%s')" % str(NetAuthority.kind_for_skill(heal)))
	_assert(str(NetAuthority.kind_for_skill(control)) == "control",
		"a real taunt derives the control kind ('%s')" % str(NetAuthority.kind_for_skill(control)))
	_assert(str(NetAuthority.kind_for_skill(drain)) == "damage",
		"a drain (damage + heal) stays a damage intent ('%s')" % str(NetAuthority.kind_for_skill(drain)))
	_assert(str(NetAuthority.kind_for_skill(hybrid)) == "damage",
		"a damaging stun stays a damage intent ('%s')" % str(NetAuthority.kind_for_skill(hybrid)))
	# A mend with no target mends its own caster: the intent names the caster.
	var heal_gate: Dictionary = SkillIntentGate.gate(host_caster, heal, null)
	_assert(bool(heal_gate.get("routed", false)), "a mend cast routes")
	_assert(bool(heal_gate.get("ok", false)),
		"the host accepts a 25 m mend (%s)" % str(heal_gate.get("code", "")))
	var heal_intent: Dictionary = heal_gate.get("intent", {})
	_assert(str(heal_intent.get("kind", "")) == "heal",
		"the mend intent names its kind ('%s')" % str(heal_intent.get("kind", "")))
	_assert(str(heal_intent.get("target", "")) == HERO,
		"a targetless mend targets its own caster ('%s')" % str(heal_intent.get("target", "")))
	_assert(str(heal_intent.get("band", "")) == "ranged",
		"a 25 m mend derives the ranged band ('%s')" % str(heal_intent.get("band", "")))
	var heal_skill = heal.duplicate()
	heal_skill.required_class = ""
	heal_skill.cooldown = 0.0
	var heal_cast: Dictionary = _cs.execute_skill(host_caster, heal_skill, null)
	_assert(bool(heal_cast.get("success", false)),
		"an accepted mend still executes (%s)" % str(heal_cast.get("reason", "")))
	# A taunt is a self-centred ring: a targetless control names the caster too.
	var control_gate: Dictionary = SkillIntentGate.gate(host_caster, control, null)
	_assert(bool(control_gate.get("ok", false)),
		"the host accepts a targetless taunt (%s)" % str(control_gate.get("code", "")))
	var control_intent: Dictionary = control_gate.get("intent", {})
	_assert(str(control_intent.get("kind", "")) == "control",
		"the taunt intent names its kind ('%s')" % str(control_intent.get("kind", "")))
	_assert(str(control_intent.get("band", "")) == "melee",
		"a 0 m taunt claims the narrowest band ('%s')" % str(control_intent.get("band", "")))
	_assert(is_zero_approx(float(control_intent.get("damage", -1.0))),
		"a control intent claims no damage (%.1f)" % float(control_intent.get("damage", -1.0)))
	var control_skill = control.duplicate()
	control_skill.required_class = ""
	control_skill.cooldown = 0.0
	var control_cast: Dictionary = _cs.execute_skill(host_caster, control_skill, null)
	_assert(bool(control_cast.get("success", false)),
		"an accepted taunt still executes (%s)" % str(control_cast.get("reason", "")))
	# An ally-targeted mend keeps the named body; a claim the bands cannot
	# carry refuses at the seam before anything executes.
	var ally := Body.new()
	ally.entity_id = "ally"
	root.add_child(ally)
	await process_frame
	var ally_gate: Dictionary = SkillIntentGate.gate(host_caster, heal, ally)
	_assert(str(ally_gate.get("intent", {}).get("target", "")) == "ally",
		"an ally-targeted mend keeps its named target ('%s')" % str(ally_gate.get("intent", {}).get("target", "")))
	var wide_heal = heal.duplicate()
	wide_heal.range = NetAuthority.MAX_REACH_M + 40.0
	wide_heal.required_class = ""
	wide_heal.cooldown = 0.0
	var wide_heal_cast: Dictionary = _cs.execute_skill(host_caster, wide_heal, null)
	_assert(str(wide_heal_cast.get("reason", "")) == NetAuthority.REFUSE_UNBOUNDED_SKILL,
		"a 100 m mend is refused unbounded-skill ('%s')" % str(wide_heal_cast.get("reason", "")))
	_assert(is_zero_approx(wide_heal.remaining_cooldown),
		"the refused mend never executed (cooldown %.3f)" % wide_heal.remaining_cooldown)
	# The judge itself: a control claim past its band, an unknown kind, and a
	# mend that smuggles damage.
	var far_control: Dictionary = NetAuthority.judge(true, HERO, 0, {
		"kind": "control", "actor": HERO, "target": "wolf", "damage": 0.0,
		"reach_m": 45.0, "band": "ranged", "tick": 5}, 5)
	_assert(str(far_control.get("code", "")) == NetAuthority.REFUSE_OUT_OF_REACH,
		"a control claim past its band is out-of-reach ('%s')" % str(far_control.get("code", "")))
	var bad_kind: Dictionary = NetAuthority.judge(true, HERO, 0, {
		"kind": "cast", "actor": HERO, "target": "wolf", "damage": 0.0,
		"reach_m": 0.0, "band": "melee", "tick": 5}, 5)
	_assert(str(bad_kind.get("code", "")) == NetAuthority.REFUSE_UNKNOWN_KIND,
		"an unknown kind is still unknown-intent ('%s')" % str(bad_kind.get("code", "")))
	var lying_heal: Dictionary = NetAuthority.judge(true, HERO, 0, {
		"kind": "heal", "actor": HERO, "target": HERO, "damage": 50.0,
		"reach_m": 0.0, "band": "melee", "tick": 5}, 5)
	_assert(str(lying_heal.get("code", "")) == NetAuthority.REFUSE_BAD_DAMAGE,
		"a mend claiming damage is refused bad-damage ('%s')" % str(lying_heal.get("code", "")))
	# OFFLINE mends do not route either.
	SkillIntentGate.install(solo)
	var offline_heal: Dictionary = SkillIntentGate.gate(solo_caster, heal, null)
	_assert(not bool(offline_heal.get("routed", true)),
		"an offline mend routes nothing (%s)" % str(offline_heal.get("skip", "")))
	SkillIntentGate.install(_host)

	# --- C. a claim the law cannot carry stops the cast --------------------
	var wide = melee.duplicate()
	wide.range = NetAuthority.MAX_REACH_M + 40.0
	wide.damage = 5
	wide.damage_min = 5
	wide.damage_max = 5
	wide.cooldown = 0.0
	var wide_cast: Dictionary = _cs.execute_skill(host_caster, wide, host_target)
	_assert(not bool(wide_cast.get("success", true)), "a 100 m skill is refused at the seam")
	_assert(str(wide_cast.get("reason", "")) == NetAuthority.REFUSE_UNBOUNDED_SKILL,
		"the refusal names unbounded-skill ('%s')" % str(wide_cast.get("reason", "")))
	_assert(is_zero_approx(wide.remaining_cooldown),
		"the refused skill never executed (cooldown %.3f)" % wide.remaining_cooldown)

	# --- D. a judge refusal the claim cannot pre-see stops the cast --------
	var heavy = melee.duplicate()
	heavy.damage_min = NetAuthority.MAX_DAMAGE + 500.0
	heavy.damage_max = NetAuthority.MAX_DAMAGE + 500.0
	heavy.cooldown = 0.0
	var heavy_cast: Dictionary = _cs.execute_skill(host_caster, heavy, host_target)
	_assert(not bool(heavy_cast.get("success", true)),
		"a damage claim past the band ceiling is refused at the seam")
	_assert(str(heavy_cast.get("reason", "")) == NetAuthority.REFUSE_BAD_DAMAGE,
		"the judge's refusal is named bad-damage ('%s')" % str(heavy_cast.get("reason", "")))
	_assert(is_zero_approx(heavy.remaining_cooldown),
		"the judge-refused skill never executed (cooldown %.3f)" % heavy.remaining_cooldown)

	# --- E. a joined client DERIVES, SENDS and is judged -------------------
	_client = NetSession.new()
	_client.agent_id = GUEST
	var c: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(c.get("ok", false)), "a client reaches the host (%s)" % str(c.get("reason", "")))
	var joined_ok := _drive(3000)
	_assert(joined_ok, "the client's handshake completes")
	if not joined_ok:
		_finish()
		return
	# The host resolves an accepted intent against the bodies IT holds. This
	# receipt's host holds the guest's body and the wolf, so the accepted cast
	# has somewhere to land (the authority leg itself is `test_cast_authority`).
	var host_guest := Body.new()
	host_guest.entity_id = GUEST
	host_guest.character_class = str(ranged.required_class)
	root.add_child(host_guest)
	var host_wolf := Mark.new()
	host_wolf.entity_id = "wolf"
	root.add_child(host_wolf)
	HostIntentResolver.install_bodies({GUEST: host_guest, "wolf": host_wolf})
	SkillIntentGate.install(_client)
	var guest_caster := Body.new()
	guest_caster.entity_id = GUEST
	root.add_child(guest_caster)
	var guest_target := Mark.new()
	root.add_child(guest_target)
	await process_frame
	var guest_gate: Dictionary = SkillIntentGate.gate(guest_caster, ranged, guest_target)
	_assert(bool(guest_gate.get("routed", false)), "a joined client routes its cast")
	_assert(bool(guest_gate.get("ok", false)),
		"the client's claim is accepted locally (%s)" % str(guest_gate.get("code", "")))
	_assert(bool(guest_gate.get("sent", false)) and bool(guest_gate.get("pending", true)),
		"the client's intent is on the wire and pending the host's verdict")
	_assert(str(guest_gate.get("band", "")) == "ranged",
		"the client's claim is derived (ranged), never typed")
	var ack_ok := _drive_until(func() -> bool: return not _client.last_intent_ack.is_empty(), 3000)
	_assert(ack_ok, "the host's acceptance reaches the client")
	if ack_ok:
		var ack: Dictionary = _client.last_intent_ack
		var ack_intent: Dictionary = ack.get("intent", {})
		_assert(str(ack_intent.get("actor", "")) == GUEST,
			"the host accepted the guest's claimed body ('%s')" % str(ack_intent.get("actor", "")))
		_assert(str(ack_intent.get("band", "")) == "ranged",
			"the host judged the derived band ('%s')" % str(ack_intent.get("band", "")))
		_assert(int(ack.get("tick", -1)) >= 0, "the acceptance carries a server tick (%d)" % int(ack.get("tick", -1)))
		_assert(_accepted.size() >= 2, "the host's judge saw both casts (%d)" % _accepted.size())

	# --- F. an unwelcomed client refuses locally, nothing on the wire ------
	var early: NetSession = NetSession.new()
	early.agent_id = GUEST
	var e: Dictionary = early.join("127.0.0.1", PORT, SECRET)
	_assert(bool(e.get("ok", false)), "a not-yet-welcomed client still opens a socket")
	SkillIntentGate.install(early)
	var early_gate: Dictionary = SkillIntentGate.gate(guest_caster, ranged, guest_target)
	_assert(not bool(early_gate.get("ok", true)),
		"a not-yet-welcomed client refuses its cast")
	_assert(str(early_gate.get("code", "")) == NetAuthority.REFUSE_NOT_JOINED,
		"the refusal names not-joined ('%s')" % str(early_gate.get("code", "")))
	_assert(not bool(early_gate.get("sent", true)), "nothing was put on the wire")
	early.close("test done")

	# --- G. the seam is the production call site --------------------------
	var src := FileAccess.get_file_as_string("res://core/combat/combat_system.gd")
	_assert(src.contains("skill_intent_gate.gd"), "CombatSystem preloads the gate")
	_assert(src.contains("SkillIntentGate.gate("), "CombatSystem.execute_skill asks the gate")
	_assert(src.find("SkillIntentGate.gate(") < src.find("skill.execute(caster"),
		"the gate runs BEFORE skill.execute")

	HostIntentResolver.clear_bodies()
	SkillIntentGate.clear()
	_client.close("test done")
	_host.close("test done")
	_finish()


# --- driving helpers -------------------------------------------------------

func _accumulate(delta: float) -> void:
	if _host != null:
		_host.poll(delta)
	if _client != null:
		_client.poll(delta)


func _drive(ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(0.02)
		if _client != null and bool(_client.status().get("joined", false)):
			return true
	return _client != null and bool(_client.status().get("joined", false))


func _drive_until(cond: Callable, ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(0.02)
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
	print("TestCastIntent: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
