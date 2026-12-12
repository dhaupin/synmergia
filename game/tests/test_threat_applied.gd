## test_threat_applied -- a threat table weighs what the body LOST, not the ask.
##
## The enemy receiver built threat from the REQUEST: `Enemy.take_damage` handed
## `aggro_component.add_damage_threat(source, amount)` the number the attacker
## asked for, after the world level law, and never the number the health bar
## gave up. Armor, a shield and the level law all trim between those two, so a
## level-3 wolf asking for 100 against a level-10 thistle boar (armor 12) earned
## threat for the ask while the body lost a fraction of it. That is the same
## family as round 90: the table is told the request, not the effect.
##
## The law now:
##   - threat for a hit is the health delta, after the attack's type modifier;
##   - a lethal blow records only what was left, never the overkill;
##   - a hit that took NOTHING (a barrier soaked it) adds no threat, cannot flip
##     the target, and still pulls the body into the fight -- it was hit.
##
## Legs:
##   1. a mitigated hit records the delta, and the delta is really below the ask
##   2. a lethal overkill records the health that was left
##   3. a zero-damage hit records no threat and enters combat anyway
##   4. the damage-type modifier multiplies the LANDED number
##   5. round 93: a barrier-soaked hit on an ENEMY records none AND starts the
##      fight (the receiver's own early return used to skip threat entirely)
##   6. round 93: the AI's own attack records the health the target lost, not
##      the pre-mitigation hit it computed (`enemy_ai._perform_attack` and the
##      kit-cast path both handed over the ask)
##
## The fixture is a spawned thistle boar: it authors armor 12 and a level above
## the attacker, it is not a training dummy (a dummy carries NO aggro component
## by design -- `enemy.gd` gives every other enemy one), and every read happens
## in the same frame as the blow so nothing decays under the measurement.
extends SceneTree

const ZONE: String = "zone_starter_plains"
const AggroComponent = preload("res://core/components/aggro_component.gd")

## A barrier at the component level: it eats the whole blow and answers 0
## leftover. `status_effects` is an untyped Array on Entity, so a stub with the
## one method the receiver asks for is enough to reach the early return.
class ShieldStub:
	func absorb_damage(_amount: int) -> int:
		return 0
## Above the boar's armor and level gap, so the trimmed hit is still a hit.
const REQUEST: int = 100

var _pass: int = 0
var _fail: int = 0
var _bodies: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> bool:
	if cond:
		_pass += 1
		print("PASS  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		printerr("FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	return cond


func _finish() -> void:
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	print("ThreatApplied: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _spawn(svc, id: String, x: float):
	var body = svc.spawn_enemy_direct(id, Vector3(x, 0.0, 0.0), ZONE, 1, -1, false)
	if body != null:
		_bodies.append(body)
	return body


func _hp(body) -> int:
	if body.health_component != null:
		return int(body.health_component.current_health)
	return int(body.current_health)


func _run() -> void:
	await process_frame
	var svc = root.get_node_or_null("SpawnService")
	if not _check(svc != null, "SpawnService is up"):
		_finish()
		return

	var attacker = _spawn(svc, "wolf", 1.0)
	var boar = _spawn(svc, "thistle_boar", 3.0)
	if not _check(attacker != null and boar != null, "an attacker and a thistle boar are spawned"):
		_finish()
		return
	await process_frame
	var aggro = boar.get("aggro_component")
	if not _check(aggro != null,
			"the boar carries a threat table (a training dummy deliberately does not)"):
		_finish()
		return

	# -- 1. the recorded threat is the health the boar gave up ----------------
	var hp_before: int = _hp(boar)
	var returned: int = int(boar.take_damage(REQUEST, attacker))
	var hp_after: int = _hp(boar)
	var delta: int = hp_before - hp_after
	var threat: int = int(aggro.get_threat(attacker))
	print("  request %d -> return %d, health %d -> %d (delta %d), threat %d" % [
		REQUEST, returned, hp_before, hp_after, delta, threat])
	_check(delta > 0 and returned == delta,
		"the blow really landed on the boar", "delta=%d returned=%d" % [delta, returned])
	_check(delta < REQUEST,
		"armor and the level law trimmed the ask, so the leg can tell them apart",
		"delta=%d request=%d" % [delta, REQUEST])
	_check(threat == delta,
		"threat is the health the boar lost, not the request",
		"threat=%d delta=%d request=%d" % [threat, delta, REQUEST])

	# -- 2. a lethal overkill records only what was left ----------------------
	var dying = _spawn(svc, "thistle_boar", 6.0)
	if _check(dying != null, "a second boar is spawned for the killing blow"):
		await process_frame
		if dying.health_component != null:
			dying.health_component.current_health = 3
		dying.current_health = 3
		var killing: int = int(dying.take_damage(999999, attacker))
		var left_threat: int = int(dying.aggro_component.get_threat(attacker))
		print("  3 HP, request 999999 -> return %d, threat %d" % [killing, left_threat])
		_check(killing == 3,
			"the killing blow returns the 3 HP that were left", "returned=%d" % killing)
		_check(left_threat == 3,
			"the overkill never reaches the threat table",
			"threat=%d (request was 999999)" % left_threat)

	# -- 3. a hit that took nothing enters the fight with no threat ----------
	var bare = AggroComponent.new()
	root.add_child(bare)
	var recorded: int = int(bare.add_damage_threat(attacker, 0))
	var info: Dictionary = bare.get_threat_info()
	print("  zero-damage hit -> recorded %d, threat %d, in_combat %s" % [
		recorded, int(bare.get_threat(attacker)), str(info.get("in_combat", false))])
	_check(recorded == 0 and int(bare.get_threat(attacker)) == 0,
		"an absorbed hit adds no threat",
		"recorded=%d threat=%d" % [recorded, int(bare.get_threat(attacker))])
	_check(bool(info.get("in_combat", false)),
		"an absorbed hit still pulls the body into the fight",
		"in_combat=%s" % str(info.get("in_combat", false)))
	bare.queue_free()

	# -- 4. the type modifier multiplies the LANDED number -------------------
	var wary = _spawn(svc, "thistle_boar", 9.0)
	if _check(wary != null, "a third boar is spawned for the type-modifier leg"):
		await process_frame
		# A tank kit halves physical threat. Assign the live component only: the
		# resource record stays untouched for every other body.
		wary.aggro_component.threat_modifiers = {"physical": 0.5}
		var w_before: int = _hp(wary)
		wary.take_damage(REQUEST, attacker)
		var w_delta: int = w_before - _hp(wary)
		var w_threat: int = int(wary.aggro_component.get_threat(attacker))
		var expected: int = int(round(float(w_delta) * 0.5))
		print("  half-threat kit: delta %d -> threat %d (expected %d)" % [w_delta, w_threat, expected])
		_check(w_delta > 0 and w_threat == expected,
			"the modifier applies to the delta, not to the request",
			"delta=%d threat=%d expected=%d request*0.5=%d" % [
				w_delta, w_threat, expected, int(round(float(REQUEST) * 0.5))])

	# -- 5. a barrier-soaked hit on an enemy: no threat, but a fight ----------
	var warded = _spawn(svc, "thistle_boar", 12.0)
	if _check(warded != null, "a fourth boar is spawned for the barrier leg"):
		await process_frame
		warded.status_effects.append(ShieldStub.new())
		var warded_hp: int = _hp(warded)
		var soak_return: int = int(warded.take_damage(REQUEST, attacker))
		var soak_threat: int = int(warded.aggro_component.get_threat(attacker))
		var soak_info: Dictionary = warded.aggro_component.get_threat_info()
		print("  barrier: request %d -> return %d, health %d -> %d, threat %d, in_combat %s" % [
			REQUEST, soak_return, warded_hp, _hp(warded), soak_threat,
			str(soak_info.get("in_combat", false))])
		_check(soak_return == 0 and _hp(warded) == warded_hp,
			"the barrier took the whole blow, so nothing is reported",
			"return=%d health %d -> %d" % [soak_return, warded_hp, _hp(warded)])
		_check(soak_threat == 0,
			"a barrier-soaked hit records no threat on the receiver's table",
			"threat=%d (request was %d)" % [soak_threat, REQUEST])
		_check(bool(soak_info.get("in_combat", false)),
			"a barrier-soaked hit still starts the fight",
			"in_combat=%s" % str(soak_info.get("in_combat", false)))

	# -- 6. the AI's own attack weighs the LANDED hit -------------------------
	var hunter = _spawn(svc, "wolf", 15.0)
	var prey = _spawn(svc, "thistle_boar", 16.4)
	if _check(hunter != null and prey != null,
			"a wolf and a prey boar are spawned for the AI leg"):
		await process_frame
		var ai = hunter.get("_ai")
		if _check(ai != null, "the spawned wolf carries its AI node"):
			ai.set("_target", prey)
			var prey_hp: int = _hp(prey)
			ai.call("_perform_attack")
			await process_frame
			var prey_delta: int = prey_hp - _hp(prey)
			var prey_threat: int = int(prey.aggro_component.get_threat(hunter))
			var wolf_threat: int = int(hunter.aggro_component.get_threat(prey))
			print("  AI attack: prey health %d -> %d (delta %d), wolf table %d, prey table %d" % [
				prey_hp, _hp(prey), prey_delta, wolf_threat, prey_threat])
			_check(prey_delta > 0,
				"the wolf's own attack landed on the boar", "delta=%d" % prey_delta)
			# The wolf's table is written only by the AI's own threat call, so it
			# is the clean read of the law.
			_check(wolf_threat == prey_delta,
				"the AI's table weighs the health the target lost, not the hit it computed",
				"threat=%d delta=%d" % [wolf_threat, prey_delta])
			# The prey's table is written TWICE (its own take_damage records the
			# attacker, and the AI mirrors the same number onto it), so the law
			# reads as the double. That double count is pre-existing and is logged
			# for its own lane; it is still a delta, never an ask.
			_check(prey_threat == prey_delta * 2,
				"the target's table holds the same landed number twice, never the ask",
				"threat=%d delta*2=%d" % [prey_threat, prey_delta * 2])

	_finish()
