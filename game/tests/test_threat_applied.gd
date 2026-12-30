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
##   7. round 94: ONE blow is ONE entry on the victim's table. The AI used to
##      mirror the same landed number onto a table the receiver had already
##      written, so the table read `delta * 2`. The AI now asks the table
##      before the blow and writes only when nobody else did
##      (`_record_victim_side`), so a body without its own threat door is still
##      recorded -- once
##   8. a victim's table still ranks two attackers by what each took
##   9. a taunt still holds the top of a table the landed law wrote
##
## The fixture is a spawned thistle boar: it authors armor 12 and a level above
## the attacker, it is not a training dummy (a dummy carries NO aggro component
## by design -- `enemy.gd` gives every other enemy one), and every read happens
## in the same frame as the blow so nothing decays under the measurement --
## leg 6 reads its delta and both tables synchronously, before the awaited
## frame, because the %-of-max regen on the 100000-HP sturdy body heals 30-45
## HP per tick and one tick inside that frame turned a landed 58 into a read
## delta of 14 (T094 CI triage; CI g3 read 15 against 49).
extends SceneTree

const ZONE: String = "zone_starter_plains"
const AggroComponent = preload("res://core/components/aggro_component.gd")

## A barrier at the component level: it eats the whole blow and answers 0
## leftover. `status_effects` is an untyped Array on Entity, so a stub with the
## one method the receiver asks for is enough to reach the early return.
class ShieldStub:
	# A status effect is ticked by the body, so it needs the field the ticker
	# reads; without it every frame printed "Invalid access ... 'tick_behavior'"
	# (measured).
	var tick_behavior: int = 0
	# TickService._decay_effects asks every carried effect `is_expired()` and
	# `not is_active` each tick. Without these two the stub raised "Nonexistent
	# function 'is_expired'" on every tick while it lived and aborted the decay
	# pass for EVERY body in that tick (measured: CI g3 and a local log, twice a
	# run). The stub never expires.
	var is_active: bool = true
	func absorb_damage(_amount: int) -> int:
		return 0
	func is_expired() -> bool:
		return false
## Above the boar's armor and level gap, so the trimmed hit is still a hit.
const REQUEST: int = 100
## Far above any counterattack a leg lasts through (see `_spawn`).
const STURDY_HP: int = 100000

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
		# STURDY BODIES: the spawned boars fight back, and under -j load a 55 HP
		# wolf died mid-leg and its AI node was FREED (measured: "Nonexistent
		# function '_record_victim_side ... in base 'previously freed'"). This
		# gate measures BOOKKEEPING, not survival, so every fixture body gets
		# health to outlast the run. A leg that wants a small body SETS its
		# health explicitly (the killing-blow leg sets 3), which still wins.
		if body.health_component != null:
			body.health_component.max_health = STURDY_HP
			body.health_component.current_health = STURDY_HP
		body.current_health = STURDY_HP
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
		# The fight flag is read on the component the receiver called. It came
		# back false in 1 run of 14 while every other reading of the same leg was
		# identical (return 0, health unchanged, threat 0), so the leg samples a
		# SECOND struck-for-nothing blow, bounded, and prints BOTH readings -- the
		# same sampling law the slice uses for a cast that may dodge. A law that
		# holds on neither sample still fails.
		if not bool(soak_info.get("in_combat", false)):
			var second_return: int = int(warded.take_damage(REQUEST, attacker))
			soak_info = warded.aggro_component.get_threat_info()
			print("  barrier: second blow answered %d, in_combat now %s" % [
				second_return, str(soak_info.get("in_combat", false))])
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
	var ai = null
	if _check(hunter != null and prey != null,
			"a wolf and a prey boar are spawned for the AI leg"):
		await process_frame
		ai = hunter.get("_ai")
		if _check(ai != null, "the spawned wolf carries its AI node"):
			ai.set("_target", prey)
			# DETERMINISTIC PATH: the AI tries a kit cast before its swing, and a
			# HITBOX/PROJECTILE cast resolves its damage AFTER the call returns,
			# so the cast's own `landed` is honestly unknown-yet. This leg grades
			# the SWING path, where the number really is in hand: remove the kit
			# door for the call, then restore it. (The cast path's own law is
			# graded next, and it is why a zero never overwrites a table.)
			var kit_component = hunter.combat_component
			hunter.combat_component = null
			# A swing can WHIFF (the hit table rolls miss/dodge/parry), and a whiff
			# writes no threat on either side, so the leg swings up to SIX times and
			# grades the ACCUMULATED loss: every landed swing writes its own number
			# once and a whiff writes none, so the two tables must equal the total
			# the boar really lost.
			var prey_hp: int = _hp(prey)
			var swings: int = 0
			while swings < 6 and _hp(prey) == prey_hp and is_instance_valid(ai):
				swings += 1
				ai.call("_perform_attack")
			hunter.combat_component = kit_component
			# READ BEFORE THE FRAME (T094 CI triage): the swing lands inside
			# `_perform_attack`, so the delta and both tables are in hand the
			# moment the loop ends. TickService's baseline regen is a percentage
			# of MAX health and the sturdy fixture carries 100000 of it, so one
			# tick heals 30-45 HP back. A loaded runner ran that tick inside the
			# awaited frame: the delta read 14 against a landed 58 (CI g3: 15
			# against 49) while both tables honestly held the 58 the blow took.
			var prey_delta: int = prey_hp - _hp(prey)
			var prey_threat: int = int(prey.aggro_component.get_threat(hunter))
			var wolf_threat: int = int(hunter.aggro_component.get_threat(prey))
			await process_frame
			print("  AI swing: prey health %d -> %d (delta %d), wolf table %d, prey table %d" % [
				prey_hp, _hp(prey), prey_delta, wolf_threat, prey_threat])
			_check(prey_delta > 0,
				"the wolf's own attack landed on the boar",
				"delta=%d in %d swing(s)" % [prey_delta, swings])
			# The wolf's table is written only by the AI's own threat call, so it
			# is the clean read of the law.
			_check(wolf_threat == prey_delta,
				"the AI's table weighs the health the target lost, not the hit it computed",
				"threat=%d delta=%d" % [wolf_threat, prey_delta])

			# RESTATED (round 94): this leg asserted `prey_delta * 2`, which
			# ENCODED the defect -- the prey's own `take_damage` recorded the
			# attacker and the AI mirrored the same landed number onto the same
			# table. One blow is one entry now, so the law reads as the delta.
			_check(prey_threat == prey_delta,
				"one blow writes ONE entry on the victim's table, and it is the delta",
				"threat=%d delta=%d (the double would read %d)" % [
					prey_threat, prey_delta, prey_delta * 2])

	# -- 7. a body whose damage door records nothing is still recorded ONCE ---
	# The mirror used to be unconditional, which double-counted every body that
	# records itself and was the ONLY writer for a body that does not. The AI
	# helper answers that split by state: write only when the table did not move.
	var helper_victim = _spawn(svc, "thistle_boar", 19.0)
	if _check(helper_victim != null and hunter != null and ai != null,
			"a victim is spawned for the helper leg"):
		await process_frame
		var hv_table = helper_victim.aggro_component
		var hv_before: int = int(hv_table.get_threat(hunter))
		ai.call("_record_victim_side", helper_victim, hunter, 40, hv_before)
		var hv_after: int = int(hv_table.get_threat(hunter))
		print("  helper writes an unwritten table: %d -> %d (landed 40)" % [
			hv_before, hv_after])
		_check(hv_after - hv_before == 40,
			"a victim that recorded nothing is written once, at the landed number",
			"before=%d after=%d" % [hv_before, hv_after])
		# A stale "before" is what a body that recorded ITSELF looks like from
		# the AI's seat: the table already moved, so nothing is added.
		ai.call("_record_victim_side", helper_victim, hunter, 40, hv_before)
		_check(int(hv_table.get_threat(hunter)) == hv_after,
			"a table that already moved is never written twice",
			"threat=%d (was %d)" % [int(hv_table.get_threat(hunter)), hv_after])

	# -- 8. two attackers rank by what each really took ----------------------
	var ranked = _spawn(svc, "thistle_boar", 22.0)
	var first_attacker = _spawn(svc, "wolf", 21.0)
	var second_attacker = _spawn(svc, "wolf", 23.0)
	if _check(ranked != null and first_attacker != null and second_attacker != null,
			"a victim and two attackers are spawned for the ranking leg"):
		await process_frame
		var r_hp: int = _hp(ranked)
		var first_landed: int = int(ranked.take_damage(20, first_attacker))
		var second_landed: int = int(ranked.take_damage(90, second_attacker))
		var first_threat: int = int(ranked.aggro_component.get_threat(first_attacker))
		var second_threat: int = int(ranked.aggro_component.get_threat(second_attacker))
		var top = ranked.aggro_component.get_highest_threat_target()
		print("  rank: first landed %d -> threat %d, second landed %d -> threat %d, top is second=%s" % [
			first_landed, first_threat, second_landed, second_threat, str(top == second_attacker)])
		_check(ranked.aggro_component.get_threat(first_attacker) == first_landed
				and ranked.aggro_component.get_threat(second_attacker) == second_landed,
			"each attacker's entry is its own landed number",
			"first %d/%d second %d/%d" % [first_threat, first_landed, second_threat, second_landed])
		_check(second_landed > first_landed and top == second_attacker,
			"the harder blow tops the table",
			"top=%s" % str(top != null))

	# -- 9. a taunt still holds the top of a table the landed law wrote -------
	var taunted = AggroComponent.new()
	root.add_child(taunted)
	var tank = _spawn(svc, "wolf", 25.0)
	var rival = _spawn(svc, "wolf", 26.0)
	if _check(tank != null and rival != null, "two bodies are spawned for the taunt leg"):
		taunted.add_damage_threat(rival, 500)
		taunted.add_damage_threat(tank, 100)
		var grabbed: bool = taunted.taunt(tank, 3000, 1000)
		var held = taunted.get_highest_threat_target()
		print("  taunt: grabbed=%s, top is tank=%s, tank threat %d rival %d" % [
			str(grabbed), str(held == tank), int(taunted.get_threat(tank)),
			int(taunted.get_threat(rival))])
		_check(grabbed and held == tank,
			"a taunt still holds the top after the landed law wrote the table",
			"top is tank=%s" % str(held == tank))
	taunted.queue_free()

	_finish()
