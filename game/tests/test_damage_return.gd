## test_damage_return -- a body answers with the health it actually lost.
##
## Measured before this round (round 88's pixel lane, the one place the value
## was ever read): `Enemy.take_damage(20, ...)` on the training dummy applied
## **14** after armor -- the float and the health bar both said 14 -- and the
## call returned **20**. The base Entity answers the damage its mitigation
## produced and the player body answers `dealt`, so the enemy family was the
## only one that answered the REQUEST. That is the same defect family as round
## 88's cast door: the caller is told the request, not the effect.
##
## A request is not a debt. A 20-point blow on a 3-HP body removes 3, and a
## caller that credits lifesteal, quest progress or a kill must not be told 20.
##
## Legs:
##   1. a mitigated hit returns the health delta and the float agrees with it
##   2. a lethal blow returns the health that was left, never the overkill
##   3. a blowing-up blow on a body that is already dead returns 0 and moves nothing
##   4. a zero request returns 0
##   5. a negative request returns 0
##   6. the BASE Entity door answers the same law (overkill clamps at what was left)
##   7. the PLAYER body answers the same law, through its health component
##
## The dummy is the fixture for three reasons: it has authored armor (25) so a
## mitigation really happens, it has no AI brain (nothing else swings), and it
## regenerates, so a leg that read health a frame late would read the regen --
## every read here happens in the same frame as the blow.
extends SceneTree

const ZONE: String = "zone_starter_plains"
## The training dummy's authored armor, so the mitigated number is the body's
## own law and this file does not hardcode a tuning value.
const REQUEST: int = 20

var _pass: int = 0
var _fail: int = 0
var _hub_amount: int = -1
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


func _on_hub_damage(_source, _target, amount: int, _type: String = "physical", _crit: bool = false) -> void:
	_hub_amount = amount


func _spawn(svc, x: float):
	var body = svc.spawn_enemy_direct("training_dummy", Vector3(x, 0.0, 0.0), ZONE, 1, -1, false)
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
	var hub = root.get_node_or_null("EventHub")
	if not _check(svc != null and hub != null, "SpawnService and EventHub are up"):
		_finish()
		return
	hub.damage_dealt.connect(_on_hub_damage)

	# -- 1. a mitigated hit answers the delta, not the request ----------------
	var body = _spawn(svc, 2.0)
	if not _check(body != null, "a real enemy body is spawned"):
		_finish()
		return
	var hp_before: int = _hp(body)
	_hub_amount = -1
	var returned: int = int(body.take_damage(REQUEST, null))
	var hp_after: int = _hp(body)
	var delta: int = hp_before - hp_after
	print("  request %d -> return %d, health %d -> %d (delta %d), hub said %d" % [
		REQUEST, returned, hp_before, hp_after, delta, _hub_amount])
	_check(returned == delta,
		"the return is the health the blow removed", "returned=%d delta=%d" % [returned, delta])
	_check(returned < REQUEST,
		"the return is NOT the request once armor mitigates", "returned=%d request=%d" % [returned, REQUEST])
	_check(returned > 0, "a landed blow returns more than zero", "returned=%d" % returned)
	_check(_hub_amount == returned,
		"the float carries the same number the health lost", "hub=%d returned=%d" % [_hub_amount, returned])

	# -- 2. a lethal blow answers the health that was LEFT --------------------
	# 3 HP against a hit that applies far more: the overkill is not a debt.
	var dying = _spawn(svc, 4.0)
	if _check(dying != null, "a second body is spawned for the killing blow"):
		if dying.health_component != null:
			dying.health_component.current_health = 3
		dying.current_health = 3
		var left: int = _hp(dying)
		var lethal: int = int(dying.take_damage(REQUEST, null))
		var after: int = _hp(dying)
		print("  killing blow: %d HP, request %d -> return %d, HP left %d" % [
			left, REQUEST, lethal, after])
		_check(lethal == left,
			"a killing blow returns the health that was left", "returned=%d left=%d" % [lethal, left])
		_check(lethal < REQUEST,
			"a killing blow never returns the overkill", "returned=%d request=%d" % [lethal, REQUEST])
		_check(after == 0, "the killing blow really emptied the body", "HP=%d" % after)

	# -- 3. nothing happens to a body that is already dead --------------------
	# The enemy receiver pokes the health component directly, so a corpse used to
	# pay the attacker a full hit that removed nothing at all.
	var corpse = _spawn(svc, 6.0)
	if _check(corpse != null, "a third body is spawned for the corpse leg"):
		if corpse.health_component != null:
			corpse.health_component.current_health = 0
			corpse.health_component._is_dead = true
		corpse.current_health = 0
		corpse.is_dead = true
		_hub_amount = -1
		var corpse_hit: int = int(corpse.take_damage(REQUEST, null))
		print("  corpse: request %d -> return %d, hub said %d" % [REQUEST, corpse_hit, _hub_amount])
		_check(corpse_hit == 0,
			"a blow on a dead body returns 0, not the request", "returned=%d" % corpse_hit)
		_check(_hp(corpse) == 0, "a blow on a dead body moves no health", "HP=%d" % _hp(corpse))
		# The float is the other half of "nothing happened": the corpse used to
		# report a full hit to the hub, so the HUD drew a damage number over a
		# body that had already died.
		_check(_hub_amount == -1,
			"a blow on a dead body reports nothing to the HUD", "hub said %d" % _hub_amount)

	# -- 4. nothing for nothing -----------------------------------------------
	var quiet = _spawn(svc, 8.0)
	if _check(quiet != null, "a fourth body is spawned for the zero legs"):
		var zero: int = int(quiet.take_damage(0, null))
		_check(zero == 0, "a zero request returns 0", "returned=%d" % zero)
		# -- 5. a negative request is not a heal ------------------------------
		var before_neg: int = _hp(quiet)
		var neg: int = int(quiet.take_damage(-25, null))
		_check(neg == 0, "a negative request returns 0", "returned=%d" % neg)
		_check(_hp(quiet) == before_neg, "a negative request moves no health",
			"HP %d -> %d" % [before_neg, _hp(quiet)])

	# -- 6. the BASE Entity door answers the same law --------------------------
	# Entity.take_damage is the door a boss spawned as a bare Entity, an NPC and
	# a destructible take. It answered `damage` -- what the mitigation curve
	# produced -- so a blow for 5000 on a 20-HP body answered 5000 while the bar
	# lost 20. Round 90 fixed only the Enemy door.
	var bare = Entity.new()
	bare.entity_id = "damage_return_bare"
	bare.display_name = "Bare Body"
	bare.level = 1
	root.add_child(bare)
	await process_frame
	# Set AFTER the tree has run _ready, so the fixture's numbers are the ones
	# the blows meet.
	bare.max_health = 20
	bare.current_health = 20
	var bare_left: int = int(bare.current_health)
	var bare_hit: int = int(bare.take_damage(5000, null))
	var bare_now: int = int(bare.current_health)
	print("  base Entity: %d HP, request 5000 -> return %d, HP left %d" % [bare_left, bare_hit, bare_now])
	_check(bare_hit == bare_left - bare_now,
		"the base Entity door returns the health the blow removed",
		"returned=%d delta=%d" % [bare_hit, bare_left - bare_now])
	_check(bare_hit == bare_left,
		"a blow past the body's health answers only what was left",
		"returned=%d left=%d request=5000" % [bare_hit, bare_left])
	_check(bare_now == 0, "the overkill really emptied the base body", "HP=%d" % bare_now)
	var bare_corpse: int = int(bare.take_damage(5000, null))
	_check(bare_corpse == 0, "a second blow on the base body's corpse returns 0",
		"returned=%d" % bare_corpse)

	# -- 7. the PLAYER body answers the same law ------------------------------
	# PlayerBase.take_damage returns whatever HealthComponent.take_damage
	# answers, so a player hit for more than their health used to report the
	# whole request while the health bar stopped at zero.
	var PB: GDScript = load("res://entities/player/player_base.gd")
	var hero = PB.new() if PB != null else null
	if _check(hero != null, "a bare PlayerBase instantiates"):
		hero.entity_id = "damage_return_hero"
		hero.display_name = "Slice Hero"
		root.add_child(hero)
		await process_frame
		var hc = hero.health_component
		if _check(hc != null, "the player body carries a health component"):
			# A non-lethal hit first: the return must equal the health the
			# component really removed, not the request.
			hc.max_health = 100
			hc.current_health = 100
			var hero_before: int = int(hc.current_health)
			var hero_hit: int = int(hero.take_damage(10, null))
			var hero_after: int = int(hc.current_health)
			print("  player body: %d HP, request 10 -> return %d, HP left %d" % [
				hero_before, hero_hit, hero_after])
			_check(hero_hit == hero_before - hero_after and hero_hit > 0,
				"the player body returns the health the blow removed",
				"returned=%d delta=%d" % [hero_hit, hero_before - hero_after])
			# Then the overkill: the same clamp every other body now obeys.
			hc.max_health = 20
			hc.current_health = 20
			var left_hero: int = int(hc.current_health)
			var lethal_hero: int = int(hero.take_damage(5000, null))
			var after_hero: int = int(hc.current_health)
			print("  player overkill: %d HP, request 5000 -> return %d, HP left %d" % [
				left_hero, lethal_hero, after_hero])
			_check(lethal_hero == left_hero and after_hero == 0,
				"a killing blow on the player body answers only what was left",
				"returned=%d left=%d HP=%d" % [lethal_hero, left_hero, after_hero])
			var hero_corpse: int = int(hero.take_damage(50, null))
			_check(hero_corpse == 0, "a blow on the player body's corpse returns 0",
				"returned=%d" % hero_corpse)

	_finish()


func _finish() -> void:
	var hub = root.get_node_or_null("EventHub")
	if hub != null and hub.damage_dealt.is_connected(_on_hub_damage):
		hub.damage_dealt.disconnect(_on_hub_damage)
	print("test_damage_return: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
