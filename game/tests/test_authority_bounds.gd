## test_authority_bounds.gd - the intent judge's bounds are DATA, not constants.
##
## Run: sh ./scripts/godot_test_runner.sh test_authority_bounds -j 1
##
## What it holds:
##   - the reach and damage bound a host judges with comes from
##     `data/balance/intent_bounds.tres` (installed by DataService), one row per
##     reach band, not from a literal remembered in the law;
##   - melee and ranged carry DIFFERENT authored reach, so a bow is never judged
##     with a sword's ceiling;
##   - the record can change a verdict: a copy with a wider melee reach accepts
##     an intent the authored record refuses;
##   - with NO record installed the law fails CLOSED -- it refuses a damage
##     intent by name instead of falling back to a constant;
##   - every refusal code round 23 shipped still fires, in the same order.
##
## What it does NOT hold, and nobody may claim from it: hit resolution, damage
## application, cooldown or mana checks, prediction. This gate proves where the
## BOUND comes from and that it is enforced.
extends SceneTree

const RECORD_PATH: String = "res://data/balance/intent_bounds.tres"
const HERO: String = "hero"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== AUTHORITY BOUNDS ===")

	# --- A. the authored record exists, validates, and is what the law uses ---
	var record = load(RECORD_PATH)
	_assert(record is IntentBoundsData, "the record at %s is an IntentBoundsData" % RECORD_PATH)
	if not (record is IntentBoundsData):
		_finish()
		return
	var problems: Array = record.validate()
	_assert(problems.is_empty(), "the shipped record validates (%s)" % str(problems))
	_assert(IntentBoundsData.DATA_ID == "intent_bounds",
		"the schema names the one id DataService installs ('%s')" % IntentBoundsData.DATA_ID)
	var installed: bool = NetAuthority.install(record)
	_assert(installed, "the law installs the record")
	_assert(NetAuthority.is_installed(), "the law reports the record installed")

	# --- B. one row per band, and the bands are not the same number -----------
	var melee: Dictionary = NetAuthority.bound_for("melee")
	var ranged: Dictionary = NetAuthority.bound_for("ranged")
	_assert(not melee.is_empty(), "the melee band resolves to an authored row")
	_assert(not ranged.is_empty(), "the ranged band resolves to an authored row")
	_assert(float(ranged.get("reach_m", 0.0)) > float(melee.get("reach_m", 0.0)),
		"ranged reaches further than melee (%.1f m > %.1f m)" % [
			float(ranged.get("reach_m", 0.0)), float(melee.get("reach_m", 0.0))])
	_assert(float(melee.get("max_damage", 0.0)) > 0.0,
		"the melee band authors a damage ceiling (%.0f)" % float(melee.get("max_damage", 0.0)))

	# --- C. the authored melee ceiling is what refuses a 20 m swing -----------
	var legal_melee: Dictionary = _intent("melee", 10.0, 2.0)
	_assert(bool(NetAuthority.judge(true, HERO, 0, legal_melee, 10).get("ok", false)),
		"a 2 m melee intent inside the authored ceiling is accepted")
	var long_melee: Dictionary = _intent("melee", 10.0, float(melee.get("reach_m", 6.0)) + 1.0)
	var long_verdict: Dictionary = NetAuthority.judge(true, HERO, 0, long_melee, 10)
	_assert(str(long_verdict.get("code", "")) == NetAuthority.REFUSE_OUT_OF_REACH,
		"a melee intent past the authored reach is out-of-reach ('%s')" % str(long_verdict.get("code", "")))
	var long_ranged: Dictionary = _intent("ranged", 10.0, float(melee.get("reach_m", 6.0)) + 1.0)
	_assert(bool(NetAuthority.judge(true, HERO, 0, long_ranged, 10).get("ok", false)),
		"the same distance is legal for a ranged intent (the band, not the kind, bounds it)")

	# --- D. the record can change the verdict --------------------------------
	var wider: IntentBoundsData = IntentBoundsData.new()
	wider.id = IntentBoundsData.DATA_ID
	wider.rows = [
		{"band": "melee", "reach_m": float(melee.get("reach_m", 6.0)) * 4.0,
			"max_damage": float(melee.get("max_damage", 1.0))},
		{"band": "ranged", "reach_m": float(ranged.get("reach_m", 0.0)),
			"max_damage": float(ranged.get("max_damage", 1.0))},
	]
	_assert(wider.validate().is_empty(), "a test-local copy validates (%s)" % str(wider.validate()))
	_assert(NetAuthority.install(wider), "the test-local copy installs")
	_assert(bool(NetAuthority.judge(true, HERO, 0, long_melee, 10).get("ok", false)),
		"the wider record flips the same melee intent to accepted")
	_assert(NetAuthority.install(record), "the authored record reinstalls")
	_assert(str(NetAuthority.judge(true, HERO, 0, long_melee, 10).get("code", ""))
			== NetAuthority.REFUSE_OUT_OF_REACH,
		"and the authored record flips it back to out-of-reach")

	# --- E. no record installed means NO damage intent is legal ---------------
	NetAuthority.clear_installed()
	_assert(not NetAuthority.is_installed(), "the law can be emptied (the refusal state)")
	var unbacked: Dictionary = NetAuthority.judge(true, HERO, 0, legal_melee, 10)
	_assert(not bool(unbacked.get("ok", true)), "with no record a legal melee intent is refused")
	_assert(str(unbacked.get("code", "")) == NetAuthority.REFUSE_NO_BOUNDS,
		"the empty-law refusal is named ('%s')" % str(unbacked.get("code", "")))
	_assert(str(unbacked.get("detail", "")).contains("intent_bounds"),
		"the refusal names the missing record ('%s')" % str(unbacked.get("detail", "")))
	_assert(NetAuthority.install(record), "the authored record comes back for the rest of the suite")

	# --- F. a malformed record is refused WHOLE, never half-installed ---------
	var broken: IntentBoundsData = IntentBoundsData.new()
	broken.id = IntentBoundsData.DATA_ID
	broken.rows = [{"band": "melee", "reach_m": -2.0, "max_damage": 10.0}]
	var broken_problems: Array = broken.validate()
	_assert(not broken_problems.is_empty(), "a negative reach fails validation (%d problems)" % broken_problems.size())
	_assert(not NetAuthority.install(broken), "a malformed record does not install")
	_assert(NetAuthority.is_installed(), "the previous record survives a refused install")
	var unknown_band: IntentBoundsData = IntentBoundsData.new()
	unknown_band.id = IntentBoundsData.DATA_ID
	unknown_band.rows = [
		{"band": "melee", "reach_m": 6.0, "max_damage": 10.0},
		{"band": "ranged", "reach_m": 40.0, "max_damage": 10.0},
		{"band": "siege", "reach_m": 400.0, "max_damage": 10.0},
	]
	_assert(not unknown_band.validate().is_empty(), "an unauthored band fails validation")

	# --- G. an intent must name a band the record knows ----------------------
	var siege: Dictionary = _intent("siege", 10.0, 2.0)
	_assert(str(NetAuthority.judge(true, HERO, 0, siege, 10).get("code", ""))
			== NetAuthority.REFUSE_UNKNOWN_BAND,
		"an unauthored band is refused by name ('%s')" % str(NetAuthority.judge(true, HERO, 0, siege, 10).get("code", "")))
	var bandless: Dictionary = {"kind": NetAuthority.KIND_DAMAGE, "actor": HERO, "target": "wolf",
		"damage": 10.0, "reach_m": 2.0, "tick": 0}
	_assert(bool(NetAuthority.judge(true, HERO, 0, bandless, 10).get("ok", false)),
		"a band-less intent falls back to the protocol's melee band, never to no bound")

	# --- H. every round-23 refusal still fires, in the same order ------------
	_expect(NetAuthority.judge(false, HERO, 0, legal_melee, 10), NetAuthority.REFUSE_NOT_JOINED,
		"a peer that never joined")
	_expect(NetAuthority.judge(true, HERO, 0, _intent("melee", 10.0, 2.0, "teleport"), 10),
		NetAuthority.REFUSE_UNKNOWN_KIND, "an unauthored intent kind")
	_expect(NetAuthority.judge(true, "", 0, legal_melee, 10), NetAuthority.REFUSE_NO_BODY,
		"a peer with no claimed body")
	_expect(NetAuthority.judge(true, HERO, 0, _intent("melee", 10.0, 2.0, "", "villain"), 10),
		NetAuthority.REFUSE_ACTOR_MISMATCH, "an actor that is not the peer's body")
	_expect(NetAuthority.judge(true, HERO, 0, _intent("melee", 10.0, 2.0, "", HERO, ""), 10),
		NetAuthority.REFUSE_NO_TARGET, "an intent with no target")
	_expect(NetAuthority.judge(true, HERO, 0, _intent("melee", -1.0, 2.0), 10),
		NetAuthority.REFUSE_BAD_DAMAGE, "negative damage")
	_expect(NetAuthority.judge(true, HERO, 0, _intent("melee", NAN, 2.0), 10),
		NetAuthority.REFUSE_BAD_DAMAGE, "NaN damage")
	_expect(NetAuthority.judge(true, HERO, 0, _intent("melee", 10.0, -1.0), 10),
		NetAuthority.REFUSE_BAD_REACH, "negative reach")
	_expect(NetAuthority.judge(true, HERO, 5, legal_melee.merged({"tick": 0}, true), 10),
		NetAuthority.REFUSE_STALE_TICK, "a stale tick")
	_expect(NetAuthority.judge(true, HERO, 0, legal_melee.merged({"tick": 500}, true), 10),
		NetAuthority.REFUSE_FUTURE_TICK, "a tick past the host's clock")
	_assert(NetAuthority.REFUSE_NOT_HOST == "not-host", "the session-level refusal name is untouched")

	_finish()


func _intent(band: String, damage: float, reach_m: float, kind: String = "",
		actor: String = HERO, target: String = "wolf") -> Dictionary:
	var k: String = kind if kind != "" else NetAuthority.KIND_DAMAGE
	return {"kind": k, "band": band, "actor": actor, "target": target,
		"damage": damage, "reach_m": reach_m, "tick": 0}


func _expect(verdict: Dictionary, code: String, label: String) -> void:
	_assert(not bool(verdict.get("ok", true)), "%s is refused" % label)
	_assert(str(verdict.get("code", "")) == code,
		"%s is refused by name (%s, got '%s')" % [label, code, str(verdict.get("code", ""))])


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	print("TestAuthorityBounds: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
