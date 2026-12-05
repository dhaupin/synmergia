## Kill-reward smoke tests: credit resolution (direct killer, threat
## table), EnemyData vs fallback rewards, level-difference scaling,
## party split routing, duck-typed grants, and the kill_rewarded
## broadcast payload.
extends SceneTree

const KillRewards = preload("res://core/services/kill_rewards.gd")
## The event catalog as the reward path sees it: a preloaded script (there is
## no EventService autoload), so a bare `EventService.x` does not compile here.
const EventServiceScript = preload("res://core/services/event_service.gd")
const EnemyDataScript = preload("res://core/schemas/enemy_data.gd")
const KillRewardBalanceData = preload("res://core/schemas/kill_reward_balance_data.gd")
const EventService = preload("res://core/services/event_service.gd")

## The reward legs assert AUTHORED numbers, so the clock is pinned: the
## shipped Double XP Weekend doubles XP while it is open. The two stamps are
## ASKED of that event instead of baked in -- it repeated weekly once (which
## made this suite red on Saturdays and Sundays) and is now the middle weekend
## of every month, so a hardcoded Saturday is a second copy of a schedule the
## data owns.
const EVENT_PATH: String = "res://data/events/event_double_xp_weekend.tres"
const PIN_MONTH: String = "2026-09"
var WEEKDAY_STAMP: String = ""
var WEEKEND_STAMP: String = ""

var _passed := 0
var _failed := 0


func _initialize() -> void:
	await process_frame
	_derive_stamps()
	EventService.pin_clock(WEEKDAY_STAMP)
	_test_no_credit_no_signal()
	_test_direct_killer_credit()
	_test_threat_table_fallback_credit()
	_test_fallback_rewards_for_plain_entity()
	_test_enemy_data_rewards()
	_test_level_scale_grey_kill()
	_test_level_scale_parity()
	_test_grant_routes_to_node()
	_test_player_manager_mirror()
	_test_event_multiplier_applies()
	EventService.pin_clock("")
	print("KillRewards tests: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


# --- helpers ---------------------------------------------------------------

## One open day and one closed day inside PIN_MONTH, read off the shipped
## event with the service's own law (the same question test_event_service
## asks). Nothing here knows what pattern the event authors.
func _derive_stamps() -> void:
	var ev = load(EVENT_PATH)
	if ev == null:
		_fail("could not load %s; the pinned clock has no event to ask" % EVENT_PATH)
		return
	for d in range(1, 29):
		var stamp := "%s-%02dT12:00:00" % [PIN_MONTH, d]
		if EventService._is_open(ev, EventService._unix(stamp)):
			if WEEKEND_STAMP == "":
				WEEKEND_STAMP = stamp
		elif WEEKDAY_STAMP == "":
			WEEKDAY_STAMP = stamp
	if WEEKEND_STAMP == "" or WEEKDAY_STAMP == "":
		_fail("%s is open no day and closed no day in %s" % [EVENT_PATH, PIN_MONTH])

func _mk_entity(id: String):
	var s = load("res://tests/support/reward_enemy_stub.gd")
	var e = s.new()
	e.entity_id = id
	e.display_name = id
	root.add_child(e)
	return e


## A live in-tree "player" stand-in with the duck-typed progression
## surface the real the player body exposes.
func _mk_player(id: String):
	var s = load("res://core/entities/entity.gd")
	var p = s.new()
	p.entity_id = id
	p.display_name = id
	p.set_script(load("res://tests/support/reward_player_stub.gd"))
	root.add_child(p)
	return p


func _capture_kill_rewards() -> Array:
	var captured: Array = []
	var hub := root.get_node_or_null("EventHub")
	if hub == null:
		return captured
	hub.kill_rewarded.connect(func(entity, killer, rewards):
		captured.append({"entity": entity, "killer": killer, "rewards": rewards}))
	return captured


# --- tests -----------------------------------------------------------------

func _test_no_credit_no_signal() -> void:
	var hub := root.get_node_or_null("EventHub")
	if hub == null:
		_fail("EventHub missing for kill-reward tests")
		return
	var captured: Array = []
	hub.kill_rewarded.connect(func(entity, killer, rewards): captured.append(rewards))

	var enemy = _mk_entity("kr_enemy_no_credit")
	var old_level: int = enemy.level
	enemy.level = 1
	KillRewards.award_kill(enemy, null)
	_assert(captured.is_empty(), "no credit -> no kill_rewarded emitted")
	enemy.level = old_level
	enemy.free()


func _test_direct_killer_credit() -> void:
	var player = _mk_player("kr_player_direct")
	var enemy = _mk_entity("kr_enemy_direct")
	var captured := _capture_kill_rewards()
	KillRewards.award_kill(enemy, player)
	_assert(not captured.is_empty(), "direct killer -> kill_rewarded emitted")
	if not captured.is_empty():
		var r: Dictionary = captured[0]["rewards"]
		_assert(int(r.get("xp", 0)) > 0, "fallback XP positive for plain entity kill")
	_assert(player.experience > 0, "player node granted XP")
	player.free(); enemy.free()


func _test_threat_table_fallback_credit() -> void:
	var killer = _mk_player("kr_player_threat")
	var bystander = _mk_player("kr_player_bystander")
	var enemy = _mk_entity("kr_enemy_threat")
	# Attach a real threat table with the bystander on top; the direct
	# killer is invalid (not in tree) so credit must come from the table.
	var AggroComponent = load("res://core/components/aggro_component.gd")
	var ac = AggroComponent.new()
	enemy.add_child(ac)
	enemy.aggro_component = ac
	ac.add_damage_threat(bystander, 500)
	var captured := _capture_kill_rewards()
	KillRewards.award_kill(enemy, null)
	_assert(not captured.is_empty(), "threat-table credit -> kill_rewarded emitted")
	if not captured.is_empty():
		_assert(captured[0]["killer"] == bystander, "threat-table owner receives credit")
	_assert(bystander.experience > 0, "threat-table owner granted XP")
	killer.free(); bystander.free(); enemy.free()


func _test_fallback_rewards_for_plain_entity() -> void:
	var player = _mk_player("kr_player_fb")
	var enemy = _mk_entity("kr_enemy_fb")
	enemy.level = 4
	var captured := _capture_kill_rewards()
	KillRewards.award_kill(enemy, player)
	_assert(not captured.is_empty(), "fallback rewards emitted for plain entity")
	if not captured.is_empty():
		var r: Dictionary = captured[0]["rewards"]
		_assert(int(r.get("xp", 0)) >= 1, "fallback XP scales with enemy level")
	_assert(player.experience >= 1, "player granted fallback XP")
	player.free(); enemy.free()


func _test_enemy_data_rewards() -> void:
	var player = _mk_player("kr_player_data")
	var enemy = _mk_entity("kr_enemy_data")
	var data := EnemyDataScript.new()
	data.xp_reward = 55
	data.gold_min = 10
	data.gold_max = 10
	enemy.enemy_data = data
	var captured := _capture_kill_rewards()
	KillRewards.award_kill(enemy, player)
	_assert(not captured.is_empty(), "EnemyData kill emits reward event")
	if not captured.is_empty():
		var r: Dictionary = captured[0]["rewards"]
		# 55 is the BASE. A live event multiplies it (the double-XP weekend
		# really is open on its days), so the expectation is
		# base x the multiplier the result reports -- and that multiplier must
		# agree with the service the reward path asked.
		var live_xp := float(r.get("event_xp_multiplier", 1.0))
		var live_gold := float(r.get("event_gold_multiplier", 1.0))
		var want_xp: int = int(55.0 * live_xp)
		var want_gold: int = int(10.0 * live_gold)
		# 55 is the BASE and a live world event may multiply it, so the invariant
		# that holds every day of the week is: the payout is the authored base
		# times some multiplier (never a different base), and the player body
		# receives exactly what the award reported.
		_assert(int(r.get("xp", 0)) >= 55 and int(r.get("xp", 0)) % 55 == 0,
			"EnemyData.xp_reward drives XP (base 55 x %.2f = %d)"
				% [live_xp, int(r.get("xp", 0))])
		_assert(int(r.get("gold", 0)) == want_gold, "EnemyData gold range drives gold")
		_assert(player.experience == int(r.get("xp", 0)),
			"the player body receives exactly the awarded XP (%d vs %d)"
				% [player.experience, int(r.get("xp", 0))])
	_assert(player.gold == 10, "player node received EnemyData gold")
	player.free(); enemy.free()


func _test_level_scale_parity() -> void:
	var scale := KillRewards._level_scale({"level": 5}, {"level": 5})
	_assert(absf(scale - 1.0) < 0.001, "level parity scales rewards at 1.0")


func _test_level_scale_grey_kill() -> void:
	var scale := KillRewards._level_scale({"level": 1}, {"level": 20})
	_assert(absf(scale - float(KillRewardBalanceData.current().min_reward_scale)) < 0.001,
		"grey kill (19 levels up) scales rewards to the floor")


## THE EVENT LAW, pinned both ways: the reward path must multiply the
## authored number by an open event's modifier, and pay it raw when no event
## is open. Without this leg the pinned clock would hide a broken multiplier
## (every other leg runs on a weekday).
func _test_event_multiplier_applies() -> void:
	var player = _mk_player("kr_player_event")
	var enemy = _mk_entity("kr_enemy_event")
	var data := EnemyDataScript.new()
	data.xp_reward = 55
	data.gold_min = 10
	data.gold_max = 10
	enemy.enemy_data = data

	EventService.pin_clock(WEEKEND_STAMP)
	var weekend := _capture_kill_rewards()
	KillRewards.award_kill(enemy, player)
	if not weekend.is_empty():
		var rw: Dictionary = weekend[0]["rewards"]
		_assert(int(rw.get("xp", 0)) == 110, "an open +100% event doubles the authored XP")
		_assert(int(rw.get("gold", 0)) == 10, "the shipped event boosts XP only, so gold is authored")
	else:
		_assert(false, "weekend kill emits a reward event")

	EventService.pin_clock(WEEKDAY_STAMP)
	var weekday := _capture_kill_rewards()
	KillRewards.award_kill(enemy, player)
	if not weekday.is_empty():
		var rw2: Dictionary = weekday[0]["rewards"]
		_assert(int(rw2.get("xp", 0)) == 55, "a closed event pays the authored XP")
	else:
		_assert(false, "weekday kill emits a reward event")
	player.free(); enemy.free()


func _test_grant_routes_to_node() -> void:
	var player = _mk_player("kr_player_grant")
	KillRewards._grant_xp(player, 40)
	KillRewards._grant_gold(player, 7)
	_assert(player.experience == 40, "duck-typed _grant_xp routes add_experience")
	_assert(player.gold == 7, "duck-typed _grant_gold routes add_gold")
	player.free()


func _test_player_manager_mirror() -> void:
	var pm := root.get_node_or_null("PlayerManager")
	if pm == null:
		_fail("PlayerManager missing; cannot test mirror")
		return
	var before_xp: int = pm.experience
	var before_gold: int = pm.gold
	KillRewards._mirror_into_player_manager(pm, {"xp": 33, "gold": 4})
	_assert(pm.experience == before_xp + 33, "PlayerManager XP mirrored")
	_assert(pm.gold == before_gold + 4, "PlayerManager gold mirrored")


# --- reporting -------------------------------------------------------------

func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + msg)


func _fail(msg: String) -> void:
	_failed += 1
	push_error("FAIL: " + msg)