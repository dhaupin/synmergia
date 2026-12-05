## test_kill_reward_balance.gd - the kill reward curve is AUTHORED, and a
## missing curve refuses the reward (#180).
##
## `kill_rewards.gd` called itself "one tunable table" and carried the rates,
## the grey floor, the farming cap and the level spread. The NUMBERS are
## `data/balance/kill_reward_balance.tres` now; credit resolution, the
## level-gap formula, the party split and the grant path stay in the service.
##
## Receipts (the issue's three):
##   1. the service resolves the record and carries no literal table;
##   2. the payout at representative level gaps (even, deep red, mid-grey)
##      is UNCHANGED -- compared against the formula the code used to run;
##   3. a missing record REFUSES (no XP, no gold, no kill_rewarded event)
##      instead of paying zero or guessing.
extends SceneTree

const KillRewards = preload("res://core/services/kill_rewards.gd")
## The event catalog as the reward path sees it: a preloaded script (there is
## no EventService autoload), so a bare `EventService.x` does not compile here.
const EventServiceScript = preload("res://core/services/event_service.gd")
const KillRewardBalanceData = preload("res://core/schemas/kill_reward_balance_data.gd")
const EventService = preload("res://core/services/event_service.gd")

## The payout legs compare against the old formula, i.e. AUTHORED numbers.
## The shipped Double XP Weekend recurs every weekend, so the clock is
## pinned to a Tuesday or this suite goes red on Saturdays and Sundays.
const WEEKDAY_STAMP: String = "2026-09-01T12:00:00"

const RECORD_PATH: String = "res://data/balance/kill_reward_balance.tres"
## The curve the code carried before this extraction.
const OLD_XP_PER_LEVEL: int = 12
const OLD_GOLD_PER_LEVEL: int = 3
const OLD_FLOOR: float = 0.1
const OLD_SPREAD: int = 8

var _pass: int = 0
var _fail: int = 0
var _captured: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


## The level-gap formula the service ran before the extraction, inlined.
func _old_scale(enemy_level: int, killer_level: int) -> float:
	var spread := killer_level - enemy_level
	if spread <= 0:
		return 1.0
	if spread >= OLD_SPREAD:
		return OLD_FLOOR
	var t := float(spread) / float(OLD_SPREAD)
	return maxf(OLD_FLOOR, 1.0 - t * (1.0 - OLD_FLOOR))


func _mk_entity(id: String, level: int):
	var s = load("res://tests/support/reward_enemy_stub.gd")
	var e = s.new()
	e.entity_id = id
	e.display_name = id
	e.level = level
	root.add_child(e)
	return e


func _mk_player(id: String, level: int):
	var s = load("res://core/entities/entity.gd")
	var p = s.new()
	p.entity_id = id
	p.display_name = id
	p.set_script(load("res://tests/support/reward_player_stub.gd"))
	root.add_child(p)
	p.level = level
	return p


func _run() -> void:
	await process_frame
	EventService.pin_clock(WEEKDAY_STAMP)

	var record = load(RECORD_PATH)
	_check(record is KillRewardBalanceData, "kill reward record loads")
	if not (record is KillRewardBalanceData):
		_finish()
		return
	_check(record.is_valid(), "record passes the structural gate")
	_check(record.id == "kill_reward_balance", "record id is kill_reward_balance")
	_check(record.xp_per_enemy_level == OLD_XP_PER_LEVEL, "xp per enemy level is 12")
	_check(record.gold_per_enemy_level == OLD_GOLD_PER_LEVEL, "gold per enemy level is 3")
	_check(is_equal_approx(record.min_reward_scale, OLD_FLOOR), "grey floor is 0.1")
	_check(record.grey_level_spread == OLD_SPREAD, "the floor is 8 levels up")

	# --- 1. no literal table left in the service --------------------------
	var src := FileAccess.get_file_as_string("res://core/services/kill_rewards.gd")
	var literals: Array = []
	for name in ["XP_PER_ENEMY_LEVEL", "GOLD_PER_ENEMY_LEVEL", "MIN_REWARD_SCALE",
			"MAX_REWARD_SCALE", "GREY_LEVEL_SPREAD"]:
		if src.find(name) != -1:
			literals.append(name)
	_check(literals.is_empty(), "kill_rewards.gd carries no reward literal (%s)" % str(literals))
	_check(src.find("KillRewardBalanceData") != -1, "the service resolves the record")

	# --- 2. the payout at representative gaps is unchanged ----------------
	var cases := [
		{"label": "even", "enemy": 10, "killer": 10},
		{"label": "deep red", "enemy": 5, "killer": 13},
		{"label": "mid grey", "enemy": 10, "killer": 14},
		{"label": "underleveled", "enemy": 10, "killer": 5},
	]
	for c in cases:
		var enemy = _mk_entity("krb_enemy_%s" % c["label"].replace(" ", "_"), int(c["enemy"]))
		var player = _mk_player("krb_player_%s" % c["label"].replace(" ", "_"), int(c["killer"]))
		var scale: float = _old_scale(int(c["enemy"]), int(c["killer"]))
		var got: Dictionary = KillRewards.award_kill_detailed(enemy, player)
		# The kill curve is BASE reward; a live world event multiplies it (the
		# weekly double-XP weekend is genuinely open on a Saturday). The test
		# used to bake the base number in, so it went red every weekend. Assert
		# the law instead: base x the multiplier the result reports, and the
		# reported multiplier must be the one EventService actually returns.
		var live_xp := float(got.get("event_xp_multiplier", 1.0))
		var live_gold := float(got.get("event_gold_multiplier", 1.0))
		var svc_xp := float(EventServiceScript.xp_multiplier(int(c["enemy"])))
		var svc_gold := float(EventServiceScript.gold_multiplier(int(c["enemy"])))
		var want_xp: int = int(float(OLD_XP_PER_LEVEL * int(c["enemy"])) * scale * live_xp)
		var want_gold: int = int(float(OLD_GOLD_PER_LEVEL * int(c["enemy"])) * scale * live_gold)
		_check(is_equal_approx(live_xp, svc_xp),
			"%s: the reported xp multiplier is the live one (%.2f vs %.2f)" % [c["label"], live_xp, svc_xp])
		_check(int(got.get("xp", -1)) == want_xp,
			"%s: xp unchanged (%d, want %d = base x %.2f)" % [c["label"], int(got.get("xp", -1)), want_xp, live_xp])
		_check(int(got.get("gold", -1)) == want_gold,
			"%s: gold unchanged (%d, want %d = base x %.2f)" % [c["label"], int(got.get("gold", -1)), want_gold, live_gold])
		_check(is_equal_approx(float(got.get("scaling", -1.0)), scale),
			"%s: scale unchanged (%.3f)" % [c["label"], float(got.get("scaling", -1.0))])
		enemy.free()
		player.free()

	# --- the numbers are read, not carried --------------------------------
	var tuned = load(RECORD_PATH).duplicate(true)
	tuned.xp_per_enemy_level = 24
	KillRewardBalanceData.install(tuned)
	var e2 = _mk_entity("krb_enemy_tuned", 10)
	var p2 = _mk_player("krb_player_tuned", 10)
	var doubled: Dictionary = KillRewards.award_kill_detailed(e2, p2)
	# 120 -> 240 is the CURVE doubling; a live event multiplies on top.
	var dbl_mult := float(doubled.get("event_xp_multiplier", 1.0))
	_check(int(doubled.get("xp", -1)) == int(240.0 * dbl_mult),
		"a retuned xp rate (24) doubles the payout (%d, want %d = 240 x %.2f)"
			% [int(doubled.get("xp", -1)), int(240.0 * dbl_mult), dbl_mult])
	e2.free()
	p2.free()
	tuned.grey_level_spread = 4
	KillRewardBalanceData.install(tuned)
	_check(is_equal_approx(KillRewards._level_scale({"level": 10}, {"level": 14}), float(tuned.min_reward_scale)),
		"a retuned spread (4) reaches the floor sooner")
	KillRewardBalanceData.install(record)

	# --- 3. a missing record REFUSES --------------------------------------
	var hub := root.get_node_or_null("EventHub")
	_check(hub != null, "EventHub present for the refusal leg")
	if hub != null and hub.has_signal("kill_rewarded"):
		hub.kill_rewarded.connect(func(entity, killer, rewards): _captured.append(rewards))
	KillRewardBalanceData._current = null
	_check(KillRewards._level_scale({"level": 1}, {"level": 2}) < 0.0,
		"with no record the level scale is a refusal (-1.0), never 1.0")
	KillRewards.award_kill(null, null)
	_check(_captured.is_empty(), "with no record no kill_rewarded event is emitted")
	var e3 = _mk_entity("krb_enemy_refused", 10)
	var p3 = _mk_player("krb_player_refused", 10)
	var refused: Dictionary = KillRewards.award_kill_detailed(e3, p3)
	_check(bool(refused.get("refused", false)), "the detailed result is a refusal")
	_check(str(refused.get("credit_source", "")) == "refused_no_record", "the refusal names itself")
	_check(int(refused.get("xp", -1)) == 0 and int(refused.get("gold", -1)) == 0,
		"a refusal pays zero, and says so")
	_check(p3.experience == 0 and p3.gold == 0, "a refusal grants nothing to the killer")
	KillRewards.award_kill(e3, p3)
	_check(_captured.is_empty(), "a refused kill is not a reward event")
	e3.free()
	p3.free()
	KillRewardBalanceData.install(record)

	# --- the structural gate ----------------------------------------------
	var blank = KillRewardBalanceData.new()
	_check(not blank.is_valid(), "an empty record is invalid")
	_check(not KillRewardBalanceData.install(blank), "install() refuses it")
	_check(KillRewardBalanceData.current() != null, "a refused install keeps the previous record")
	var inverted = load(RECORD_PATH).duplicate(true)
	inverted.min_reward_scale = 6.0
	_check(not inverted.is_valid(), "a floor above the cap is invalid")
	var no_spread = load(RECORD_PATH).duplicate(true)
	no_spread.grey_level_spread = 0
	_check(not no_spread.is_valid(), "a spread of zero is invalid")

	_finish()


func _finish() -> void:
	EventService.pin_clock("")
	print("KillRewardBalance: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)