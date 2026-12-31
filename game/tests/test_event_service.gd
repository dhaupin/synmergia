## EventService tests — the calendar-to-reward seam.
##
## Drives the REAL path: the live DataService catalog, the shipped
## EventData resource, the recurring-window law, and the two reward
## consumers (KillRewards XP/gold, LootTable drop chance). Time is
## INJECTED so the window logic is deterministic and machine-independent.
##
## Run:
##   godot --headless --path . --script res://tests/test_event_service.gd
extends SceneTree

const EventService = preload("res://core/services/event_service.gd")
const KillRewards = preload("res://core/services/kill_rewards.gd")
const LootTableScript = preload("res://core/schemas/loot_table.gd")
const EVENT_PATH := "res://data/events/event_double_xp_weekend.tres"

var _passed := 0
var _failed := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("EventService tests: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _run() -> void:
	_test_catalog_loaded()
	_test_window_law()
	_test_recurring_law()
	_test_real_event_window()
	_test_monthly_weekend_law()
	_test_biome_events()
	_test_kill_rewards_multiplier()
	_test_loot_drop_multiplier()


## The catalog must be loaded and carry the shipped weekend event.
func _test_catalog_loaded() -> void:
	var ds := root.get_node_or_null("DataService")
	_assert(ds != null, "DataService autoload present")
	if ds == null:
		return
	var evs: Array = ds.get_all_events()
	_assert(evs.size() >= 1, "event catalog loaded from data/events")
	# The shipped event is the middle-of-the-month weekend: Aug 2026's is
	# the 15th/16th (the 15th is a Saturday).
	var ids := EventService.active_event_ids("2026-08-15T12:00:00")
	_assert(ids.has("event_double_xp_weekend"),
		"shipped weekend event is open on its month's weekend")
	var off := EventService.active_event_ids("2026-08-22T12:00:00")
	_assert(not off.has("event_double_xp_weekend"),
		"shipped weekend event is closed the following weekend")


## Non-recurring window law: inside / before / after.
func _test_window_law() -> void:
	var ev := _stub_event("2026-01-01T00:00:00", "2026-01-02T00:00:00", false, "weekly")
	_assert(EventService._is_open(ev, EventService._unix("2026-01-01T12:00:00")),
		"one-shot open inside window")
	_assert(not EventService._is_open(ev, EventService._unix("2025-12-31T23:00:00")),
		"one-shot closed before window")
	_assert(not EventService._is_open(ev, EventService._unix("2026-01-02T01:00:00")),
		"one-shot closed after window")
	var open_ended := _stub_event("2026-01-01T00:00:00", "", false, "weekly")
	_assert(EventService._is_open(open_ended, EventService._unix("2030-01-01T00:00:00")),
		"no end_date stays open from start onward")
	var always := _stub_event("", "", false, "")
	_assert(EventService._is_open(always, EventService._unix("2030-01-01T00:00:00")),
		"no start/end is always open")


## Recurring window law: the span repeats every period.
func _test_recurring_law() -> void:
	# A two-day weekend starting Sat 2026-08-29, recurring weekly.
	var ev := _stub_event("2026-08-29T00:00:00", "2026-08-31T00:00:00", true, "weekly")
	_assert(EventService._is_open(ev, EventService._unix("2026-08-29T12:00:00")),
		"recurring open in its first occurrence")
	_assert(not EventService._is_open(ev, EventService._unix("2026-09-02T12:00:00")),
		"recurring closed mid-week (phase past the span)")
	_assert(EventService._is_open(ev, EventService._unix("2026-09-05T12:00:00")),
		"recurring reopens one week later (the 'every weekend' law)")
	_assert(not EventService._is_open(ev, EventService._unix("2026-08-20T12:00:00")),
		"recurring closed before its first occurrence")


## The shipped event's real multiplier, at injected times.
func _test_real_event_window() -> void:
	var inside := EventService.xp_multiplier(1, "", "2026-08-15T12:00:00")
	_assert(absf(inside - 2.0) < 0.001,
		"weekend event doubles XP on the mid-month weekend (got %.2f)" % inside)
	var outside := EventService.xp_multiplier(1, "", "2026-08-19T12:00:00")
	_assert(absf(outside - 1.0) < 0.001,
		"weekend event is inert mid-week (got %.2f)" % outside)


## The calendar-anchored monthly law: ONE weekend per month, the one nearest
## the middle. A fixed 30-day period drifts ~5 days a year, so the legs below
## are a year of months, not one.
func _test_monthly_weekend_law() -> void:
	var ev = load(EVENT_PATH)
	if ev == null:
		_fail("could not load the shipped event resource")
		return
	_assert(str(ev.recurrence_pattern) == "monthly" and int(ev.recurrence_day_of_month) == 15,
		"shipped event is monthly, anchored on the 15th")
	# Jan 2026: the 15th is a Thursday -> the 17th/18th. Feb: the 15th is a
	# Sunday -> the 14th/15th (a Sunday belongs to the week that began the day
	# before). Nov: the 15th is a Sunday -> the 14th/15th.
	var weeks := [
		["2026-01-17T00:00:00", "2026-01-18T23:59:59", "2026-01-20T12:00:00"],
		["2026-02-14T12:00:00", "2026-02-15T23:59:59", "2026-02-16T00:30:00"],
		["2026-08-15T00:00:00", "2026-08-16T23:59:59", "2026-08-10T12:00:00"],
		["2026-11-14T00:00:00", "2026-11-15T23:59:59", "2026-11-01T12:00:00"],
		["2026-12-19T00:00:00", "2026-12-20T23:59:59", "2026-12-24T12:00:00"],
	]
	for w in weeks:
		var a: int = EventService._unix(w[0])
		var b: int = EventService._unix(w[1])
		var c: int = EventService._unix(w[2])
		_assert(EventService._is_open(ev, a), "open at the weekend start (%s)" % w[0])
		_assert(EventService._is_open(ev, b), "open at the weekend end (%s)" % w[1])
		_assert(not EventService._is_open(ev, c), "closed outside the weekend (%s)" % w[2])
	# Exactly ONE open weekend per month, every month of 2026.
	var one_per_month := true
	var wrong: Array[String] = []
	for m in range(1, 13):
		var open_days := 0
		for d in range(1, 29):
			var stamp := "2026-%02d-%02dT12:00:00" % [m, d]
			if EventService._is_open(ev, EventService._unix(stamp)):
				open_days += 1
		if open_days != 2:
			one_per_month = false
			wrong.append("m%d:%d" % [m, open_days])
	_assert(one_per_month, "every month of 2026 has exactly one 2-day weekend (%s)" % str(wrong))
	# A stub with no anchor keeps the old fixed-period rule.
	var weekly := _stub_event("2026-08-29T00:00:00", "2026-08-31T00:00:00", true, "weekly")
	_assert(EventService._is_open(weekly, EventService._unix("2026-09-05T12:00:00")),
		"an event with no day-of-month anchor still uses the period rule")


## One small ambient event per biome hub zone: always open, scoped to its own
## zone, and never leaking into an unscoped query or another zone.
func _test_biome_events() -> void:
	var ds := root.get_node_or_null("DataService")
	if ds == null:
		return
	var expected := {
		"event_emberreach_emberdrift": ["zone_biome_badlands_arch", "drop_rate_multiplier"],
		"event_verdant_shrine_bloom": ["zone_biome_jungle_shrine", "xp_multiplier"],
		"event_golden_veldt_harvest": ["zone_biome_savanna_totem", "gold_multiplier"],
		"event_drowned_causeway_mist": ["zone_biome_swamp_causeway", "drop_rate_multiplier"],
		"event_frostpine_stela_quiet": ["zone_biome_taiga_stela", "xp_multiplier"],
		"event_pale_cairn_thaw": ["zone_biome_tundra_cairn", "gold_multiplier"],
	}
	var by_id: Dictionary = {}
	for ev in ds.get_all_events():
		if ev != null:
			by_id[str(ev.id)] = ev
	var bad: Array = []
	var stamp := "2026-08-19T12:00:00"
	for eid in expected:
		var row: Array = expected[eid]
		var ev = by_id.get(eid)
		if ev == null:
			bad.append("%s missing" % eid)
			continue
		if not (ev.affected_zones as Array).has(str(row[0])) or (ev.affected_zones as Array).size() != 1:
			bad.append("%s zones %s" % [eid, str(ev.affected_zones)])
		if not EventService._is_open(ev, EventService._unix(stamp)):
			bad.append("%s not open" % eid)
		var field := str(row[1])
		if float(ev.get(field)) <= 1.0:
			bad.append("%s %s not boosted" % [eid, field])
		if absf(EventService.xp_multiplier(1, "", stamp) - 1.0) > 0.001 \
				or absf(EventService.gold_multiplier(1, "", stamp) - 1.0) > 0.001 \
				or absf(EventService.drop_multiplier(1, "", stamp) - 1.0) > 0.001:
			bad.append("unscoped query leaks a biome event")
		for mult in [EventService.xp_multiplier(1, str(row[0]), stamp),
				EventService.gold_multiplier(1, str(row[0]), stamp),
				EventService.drop_multiplier(1, str(row[0]), stamp)]:
			if float(mult) < 1.0 or float(mult) > 1.2:
				bad.append("%s own-zone multiplier %.2f out of range" % [eid, float(mult)])
		if absf(EventService.xp_multiplier(1, "zone_village_center", stamp) - 1.0) > 0.001 \
				or absf(EventService.gold_multiplier(1, "zone_village_center", stamp) - 1.0) > 0.001 \
				or absf(EventService.drop_multiplier(1, "zone_village_center", stamp) - 1.0) > 0.001:
			bad.append("%s leaks outside its zone" % eid)
	_assert(bad.is_empty(), "six biome-scoped ambient events are open, live in their zone and never leak (%s)" % str(bad))


## KillRewards applies the event XP/gold multiplier. We open the shipped
## event around NOW (the loader cache hands us the same instance the
## catalog holds), then restore it.
func _test_kill_rewards_multiplier() -> void:
	var ev = load(EVENT_PATH)
	if ev == null:
		_fail("could not load the shipped event resource")
		return
	var saved_start: String = ev.start_date
	var saved_end: String = ev.end_date
	var saved_rec: bool = ev.is_recurring
	var saved_xp: float = ev.xp_multiplier
	var saved_gold: float = ev.gold_multiplier

	var now_unix := int(Time.get_unix_time_from_system())
	ev.start_date = Time.get_datetime_string_from_unix_time(now_unix - 3600)
	ev.end_date = Time.get_datetime_string_from_unix_time(now_unix + 3600)
	ev.is_recurring = false
	ev.xp_multiplier = 2.0
	ev.gold_multiplier = 2.0

	var player = _mk_player("ev_player")
	var enemy = _mk_entity("ev_enemy")
	enemy.level = 4
	# Baseline: same kill with the event closed.
	ev.start_date = Time.get_datetime_string_from_unix_time(now_unix + 7200)
	ev.end_date = Time.get_datetime_string_from_unix_time(now_unix + 10800)
	KillRewards.award_kill(enemy, player)
	var base_xp: int = player.experience
	var base_gold: int = player.gold

	# Now open the event and kill an identical enemy.
	player.experience = 0
	player.gold = 0
	ev.start_date = Time.get_datetime_string_from_unix_time(now_unix - 3600)
	ev.end_date = Time.get_datetime_string_from_unix_time(now_unix + 3600)
	KillRewards.award_kill(enemy, player)

	_assert(base_xp > 0, "baseline kill pays XP")
	_assert(player.experience == base_xp * 2,
		"open event doubles kill XP (%d -> %d)" % [base_xp, player.experience])
	_assert(player.gold == base_gold * 2,
		"open event doubles kill gold (%d -> %d)" % [base_gold, player.gold])

	ev.start_date = saved_start
	ev.end_date = saved_end
	ev.is_recurring = saved_rec
	ev.xp_multiplier = saved_xp
	ev.gold_multiplier = saved_gold
	player.free()
	enemy.free()


## LootTable.roll_drop scales its base chance by the drop multiplier and
## clamps at certainty.
func _test_loot_drop_multiplier() -> void:
	var table = LootTableScript.new()
	table.base_drop_chance = 0.5
	var n := 400
	var rolled_1x := 0
	var rolled_2x := 0
	var rng1 := RandomNumberGenerator.new()
	rng1.seed = 12345
	for i in range(n):
		if table.roll_drop(rng1, 1.0).get("rolled", false):
			rolled_1x += 1
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 12345
	for i in range(n):
		if table.roll_drop(rng2, 2.0).get("rolled", false):
			rolled_2x += 1
	_assert(rolled_1x > 0 and rolled_1x < n, "1x drop chance is probabilistic")
	_assert(rolled_2x == n, "2x drop multiplier clamps to certainty (%d/%d)" % [rolled_2x, n])


# --- helpers ---------------------------------------------------------------

## A real EventData instance, so get()/getter semantics match the live
## catalog exactly.
func _stub_event(start: String, end: String, recurring: bool, pattern: String) -> Resource:
	var s = load("res://core/schemas/event_data.gd")
	var ev = s.new()
	ev.id = "test_event"
	ev.start_date = start
	ev.end_date = end
	ev.is_recurring = recurring
	ev.recurrence_pattern = pattern
	return ev


func _mk_entity(id: String):
	var s = load("res://tests/support/reward_enemy_stub.gd")
	var e = s.new()
	e.entity_id = id
	e.display_name = id
	root.add_child(e)
	return e


func _mk_player(id: String):
	var s = load("res://core/entities/entity.gd")
	var p = s.new()
	p.entity_id = id
	p.display_name = id
	p.set_script(load("res://tests/support/reward_player_stub.gd"))
	root.add_child(p)
	return p


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + msg)


func _fail(msg: String) -> void:
	_failed += 1
	push_error("FAIL: " + msg)
