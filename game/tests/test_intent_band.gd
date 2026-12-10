## test_intent_band.gd - an intent is built FROM a skill, and the wire names its band.
##
## Run: sh ./scripts/godot_test_runner.sh test_intent_band -j 1
##
## What it holds:
##   - a damage intent is DERIVED from a skill record: its band is the narrowest
##     authored band whose reach covers the skill's own `range`, and its claimed
##     reach IS that authored range -- no caller hand-writes either;
##   - a skill with no authored range (0.0) derives the conservative band and
##     SAYS so (`range_authored = false`), so the claim is visible, not silent;
##   - a bound is always DATA: the installed table is compared against the
##     record's own rows, never against a literal in this file;
##   - the judge's refusals stay split by name: `bad-reach` is "not a distance",
##     `out-of-reach` is "past the band's authored reach" (the existing code
##     already distinguishes the two cases, so no new code was needed for it);
##   - an intent whose skill no authored band covers is refused `unbounded-skill`
##     rather than clamped to the widest band, and a claim made before any record
##     is installed refuses `no-bounds`;
##   - THE WIRE NAMES A BAND: a hand-built intent that names none arrives at the
##     host with an explicit band and `band_source = "default"`; a skill-built
##     intent arrives with the skill's band and `band_source = "skill"`.
##
## What it does NOT hold, and nobody may claim from it: hit resolution, damage
## application, a damage roll derived from the skill (the caller still owns the
## roll -- the law owns the band and the reach), cooldown or mana checks, loot
## authority, prediction. Offline play is still never judged.
extends SceneTree

const PORT: int = 18134
const SECRET: String = "heron"
const HERO: String = "hero"
const RECORD: String = "res://data/balance/intent_bounds.tres"
const MELEE_SKILL: String = "res://data/skills/akkan_attacker/human_attacker_sig.tres"
const RANGED_SKILL: String = "res://data/skills/ranger/human_aimed_shot.tres"
const NO_RANGE_SKILL: String = "res://data/skills/akkan_attacker/akkan_void_onslaught.tres"
## The host resolves an accepted intent that names a skill; this receipt's
## subject is the BAND, so the bodies exist only to let the resolved echo
## arrive (the authority leg itself is `test_cast_authority`).
const HostIntentResolver = preload("res://core/net/host_intent_resolver.gd")

var _pass := 0
var _fail := 0
var _host: NetSession = null
var _client: NetSession = null


class BandActor extends Node3D:
	var entity_id := "hero"
	var level := 10
	var character_class := ""
	var stats := {"hit_rating": 100000.0}
	func get_attack_power() -> int:
		return 30
	func get_spell_power() -> int:
		return 0
	func get_healing_power() -> int:
		return 0


class BandMark extends Node3D:
	var entity_id := "wolf"
	var level := 1
	var stats := {"dodge_rating": -100000.0, "parry_rating": -100000.0, "block_rating": -100000.0}
	var health := 500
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
	print("=== INTENT BAND ===")

	# --- A. the installed bounds ARE the record ------------------------------
	var record = load(RECORD)
	_assert(record != null and record.has_method("row_for"), "the intent bounds record loads (%s)" % RECORD)
	_assert(NetAuthority.install(record), "the authored record installs")
	var authored_melee: Dictionary = record.row_for("melee")
	var authored_ranged: Dictionary = record.row_for("ranged")
	var bound_melee: Dictionary = NetAuthority.bound_for("melee")
	var bound_ranged: Dictionary = NetAuthority.bound_for("ranged")
	_assert(not bound_melee.is_empty() and not bound_ranged.is_empty(), "both bands resolve after install")
	_assert(is_equal_approx(float(bound_melee.get("reach_m", -1.0)), float(authored_melee.get("reach_m", -2.0))),
		"the melee bound IS the record's row (%.2f m)" % float(bound_melee.get("reach_m", -1.0)))
	_assert(is_equal_approx(float(bound_ranged.get("reach_m", -1.0)), float(authored_ranged.get("reach_m", -2.0))),
		"the ranged bound IS the record's row (%.2f m)" % float(bound_ranged.get("reach_m", -1.0)))
	_assert(float(bound_ranged.get("reach_m", 0.0)) > float(bound_melee.get("reach_m", 0.0)),
		"a bow reaches further than a sword (%.2f > %.2f)" % [
			float(bound_ranged.get("reach_m", 0.0)), float(bound_melee.get("reach_m", 0.0))])
	_assert(NetAuthority.bound_for("bogus").is_empty(), "an unauthored band has no bound")

	# a handed-out row is a COPY: mutating it cannot poison the law
	var scratched: Dictionary = NetAuthority.bound_for("melee")
	scratched["reach_m"] = 9999.0
	_assert(is_equal_approx(float(NetAuthority.bound_for("melee").get("reach_m", 0.0)),
		float(authored_melee.get("reach_m", 0.0))), "mutating a handed-out bound row changes nothing")

	# --- B. a claim is DERIVED from the skill --------------------------------
	var melee_skill = load(MELEE_SKILL)
	var ranged_skill = load(RANGED_SKILL)
	var flat_skill = load(NO_RANGE_SKILL)
	_assert(melee_skill != null and ranged_skill != null and flat_skill != null,
		"the three skill records load")

	var melee_claim: Dictionary = NetAuthority.claim_for_skill(melee_skill)
	_assert(bool(melee_claim.get("ok", false)), "a melee skill yields a claim (%s)" % str(melee_claim.get("code", "")))
	_assert(str(melee_claim.get("band", "")) == "melee",
		"a %.1f m skill derives the melee band (got '%s')" % [float(melee_skill.range), str(melee_claim.get("band", ""))])
	_assert(is_equal_approx(float(melee_claim.get("reach_m", -1.0)), float(melee_skill.range)),
		"the claim's reach IS the skill's authored range (%.2f m)" % float(melee_claim.get("reach_m", -1.0)))
	_assert(bool(melee_claim.get("range_authored", false)), "an authored range is reported as authored")
	_assert(str(melee_claim.get("skill_id", "")) == str(melee_skill.id),
		"the claim names the skill it was derived from ('%s')" % str(melee_claim.get("skill_id", "")))

	var ranged_claim: Dictionary = NetAuthority.claim_for_skill(ranged_skill)
	_assert(bool(ranged_claim.get("ok", false)), "a ranged skill yields a claim (%s)" % str(ranged_claim.get("code", "")))
	_assert(str(ranged_claim.get("band", "")) == "ranged",
		"a %.1f m skill derives the ranged band (got '%s')" % [float(ranged_skill.range), str(ranged_claim.get("band", ""))])
	_assert(is_equal_approx(float(ranged_claim.get("reach_m", -1.0)), float(ranged_skill.range)),
		"the ranged claim's reach is the authored range (%.2f m)" % float(ranged_claim.get("reach_m", -1.0)))
	_assert(float(ranged_claim.get("reach_m", 0.0)) > float(bound_melee.get("reach_m", 0.0)),
		"the ranged claim is past the melee bound (so the band is what lets it through)")

	var flat_claim: Dictionary = NetAuthority.claim_for_skill(flat_skill)
	_assert(bool(flat_claim.get("ok", false)),
		"a skill with no authored range still yields a claim (%s)" % str(flat_claim.get("code", "")))
	_assert(str(flat_claim.get("band", "")) == NetAuthority.DEFAULT_BAND,
		"no authored range derives the conservative band ('%s')" % str(flat_claim.get("band", "")))
	_assert(not bool(flat_claim.get("range_authored", true)),
		"the claim SAYS the range was not authored (reach %.2f m, not silent)" % float(flat_claim.get("reach_m", 0.0)))

	var no_skill: Dictionary = NetAuthority.claim_for_skill(null)
	_assert(not bool(no_skill.get("ok", true)), "a missing skill record is refused")
	_assert(str(no_skill.get("code", "")) == NetAuthority.REFUSE_NO_SKILL,
		"a missing skill is refused by name (%s)" % str(no_skill.get("code", "")))

	var wide = load(MELEE_SKILL).duplicate()
	wide.range = NetAuthority.MAX_REACH_M + 40.0
	var unbounded: Dictionary = NetAuthority.claim_for_skill(wide)
	_assert(not bool(unbounded.get("ok", true)), "a skill past every authored band is refused")
	_assert(str(unbounded.get("code", "")) == NetAuthority.REFUSE_UNBOUNDED_SKILL,
		"an unboundable skill is refused by name (%s)" % str(unbounded.get("code", "")))
	_assert(str(unbounded.get("detail", "")).contains("ranged"),
		"the refusal names the widest authored band ('%s')" % str(unbounded.get("detail", "")))

	NetAuthority.clear_installed()
	var uninstalled: Dictionary = NetAuthority.claim_for_skill(melee_skill)
	_assert(str(uninstalled.get("code", "")) == NetAuthority.REFUSE_NO_BOUNDS,
		"a claim made with no record installed refuses no-bounds (%s)" % str(uninstalled.get("code", "")))
	_assert(NetAuthority.install(record), "the record reinstalls")

	# --- C. the built intent, judged ----------------------------------------
	var built: Dictionary = NetAuthority.intent_for_skill(ranged_skill, HERO, "wolf", 9.0, 0)
	_assert(bool(built.get("ok", false)), "a skill builds an intent (%s)" % str(built.get("code", "")))
	var intent: Dictionary = built.get("intent", {})
	_assert(str(intent.get("kind", "")) == NetAuthority.KIND_DAMAGE, "the built intent is a damage intent")
	_assert(str(intent.get("band", "")) == "ranged", "the built intent carries the derived band")
	_assert(str(intent.get("band_source", "")) == "skill",
		"the built intent says its band came from the skill ('%s')" % str(intent.get("band_source", "")))
	_assert(is_equal_approx(float(intent.get("reach_m", -1.0)), float(ranged_skill.range)),
		"the built intent carries the derived reach (%.2f m)" % float(intent.get("reach_m", -1.0)))
	_assert(str(intent.get("actor", "")) == HERO and str(intent.get("target", "")) == "wolf",
		"the built intent carries the caller's actor and target")
	_assert(float(intent.get("damage", -1.0)) == 9.0, "the built intent carries the caller's damage roll")

	var verdict: Dictionary = NetAuthority.judge(true, HERO, 0, intent, 10)
	_assert(bool(verdict.get("ok", false)),
		"the host accepts the ranged claim at the derived reach (%s)" % str(verdict.get("code", "")))

	var as_melee: Dictionary = intent.duplicate(true)
	as_melee["band"] = "melee"
	var melee_verdict: Dictionary = NetAuthority.judge(true, HERO, 0, as_melee, 10)
	_assert(str(melee_verdict.get("code", "")) == NetAuthority.REFUSE_OUT_OF_REACH,
		"the same reach judged melee is out-of-reach ('%s')" % str(melee_verdict.get("code", "")))

	var bogus: Dictionary = intent.duplicate(true)
	bogus["band"] = "bogus"
	var bogus_verdict: Dictionary = NetAuthority.judge(true, HERO, 0, bogus, 10)
	_assert(str(bogus_verdict.get("code", "")) == NetAuthority.REFUSE_UNKNOWN_BAND,
		"an unauthored band is refused unknown-band ('%s')" % str(bogus_verdict.get("code", "")))

	var past: Dictionary = intent.duplicate(true)
	past["reach_m"] = float(bound_ranged.get("reach_m", 0.0)) + 5.0
	var past_verdict: Dictionary = NetAuthority.judge(true, HERO, 0, past, 10)
	_assert(str(past_verdict.get("code", "")) == NetAuthority.REFUSE_OUT_OF_REACH,
		"a reach past the band's bound is out-of-reach ('%s')" % str(past_verdict.get("code", "")))

	var not_a_distance: Dictionary = intent.duplicate(true)
	not_a_distance["reach_m"] = "far"
	var distance_verdict: Dictionary = NetAuthority.judge(true, HERO, 0, not_a_distance, 10)
	_assert(str(distance_verdict.get("code", "")) == NetAuthority.REFUSE_BAD_REACH,
		"a reach that is not a distance stays bad-reach ('%s')" % str(distance_verdict.get("code", "")))

	# a caller mutating its dict after the verdict does not rewrite the verdict
	as_melee["band"] = "ranged"
	_assert(str(melee_verdict.get("code", "")) == NetAuthority.REFUSE_OUT_OF_REACH,
		"the verdict handed back is a copy, not a live view")
	var rejudged: Dictionary = NetAuthority.judge(true, HERO, 0, as_melee, 10)
	_assert(bool(rejudged.get("ok", false)), "the mutated dict is re-judged on its new band")

	# --- D. the wire names a band -------------------------------------------
	_host = NetSession.new()
	var h: Dictionary = _host.host(PORT, SECRET)
	_assert(bool(h.get("ok", false)), "a host binds %d (%s)" % [PORT, str(h.get("reason", ""))])
	var band_actor := BandActor.new()
	var band_mark := BandMark.new()
	root.add_child(band_actor)
	root.add_child(band_mark)
	HostIntentResolver.install_bodies({HERO: band_actor, "wolf": band_mark})
	_client = NetSession.new()
	_client.agent_id = HERO
	var c: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(c.get("ok", false)), "a client reaches the host (%s)" % str(c.get("reason", "")))
	_assert(_drive(3000), "the client's handshake completes")

	_drive(120)
	var hand_built: Dictionary = {"kind": NetAuthority.KIND_DAMAGE, "actor": HERO, "target": "wolf",
		"damage": 4.0, "reach_m": 2.0, "tick": int(_host.status().get("tick", 0))}
	_assert(bool(_client.send_intent(hand_built).get("ok", false)), "a bandless hand-built intent sends")
	_drive(600)
	var defaulted: Dictionary = _client.last_intent_ack.get("intent", {})
	_assert(str(defaulted.get("band", "")) == NetAuthority.DEFAULT_BAND,
		"the wire carried an explicit band, not an omission ('%s')" % str(defaulted.get("band", "")))
	_assert(str(defaulted.get("band_source", "")) == "default",
		"the transported intent SAYS the band was defaulted ('%s')" % str(defaulted.get("band_source", "")))
	_assert(not hand_built.has("band"), "the caller's own dict was not mutated by the transport")

	_drive(120)
	var carried: Dictionary = NetAuthority.intent_for_skill(ranged_skill, HERO, "wolf", 11.0,
		int(_host.status().get("tick", 0))).get("intent", {})
	_assert(bool(_client.send_intent(carried).get("ok", false)), "a skill-built intent sends")
	_drive(600)
	var echoed: Dictionary = _client.last_intent_ack.get("intent", {})
	_assert(str(echoed.get("band", "")) == "ranged",
		"the host echoed the skill's band ('%s')" % str(echoed.get("band", "")))
	_assert(str(echoed.get("band_source", "")) == "skill",
		"the host echoed that the band came from the skill ('%s')" % str(echoed.get("band_source", "")))
	_assert(is_equal_approx(float(echoed.get("reach_m", -1.0)), float(ranged_skill.range)),
		"the host echoed the derived reach (%.2f m)" % float(echoed.get("reach_m", -1.0)))
	_assert(str(_client.last_intent_error) == "",
		"a skill-built intent leaves no error ('%s')" % str(_client.last_intent_error))

	# the melee claim over the SAME wire is still judged at 30 m and refused
	_drive(120)
	var too_far: Dictionary = carried.duplicate(true)
	too_far["band"] = "melee"
	too_far["tick"] = int(_host.status().get("tick", 0))
	_client.send_intent(too_far)
	_drive(600)
	_assert(str(_client.last_intent_error).contains(NetAuthority.REFUSE_OUT_OF_REACH),
		"the host refuses the melee claim over the wire ('%s')" % str(_client.last_intent_error))
	_assert(bool(_client.status().get("joined", false)), "a refused band leaves the client joined")

	# --- E. offline is still never judged ------------------------------------
	var solo: NetSession = NetSession.new()
	var local: Dictionary = solo.send_intent({"kind": NetAuthority.KIND_DAMAGE, "actor": HERO,
		"target": "wolf", "damage": 5.0, "reach_m": 2.0, "tick": 0})
	_assert(bool(local.get("ok", false)) and bool(local.get("local", false)),
		"offline play still takes the local path with no gate")
	solo.close("test done")

	_client.close("test done")
	_host.close("test done")
	_finish()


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
	HostIntentResolver.clear_bodies()
	print("TestIntentBand: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
