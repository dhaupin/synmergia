## test_daily_reset.gd - a daily that never comes back is a screen saver, and a
## daily you can be paid for twice is a mint.
##
## WHAT the wait is lives in the quest record (`QuestData.reset_hours`: 24 h for
## the daily, 168 h for a weekly). WHEN it elapses lives on RespawnClock, the one
## time line every "it comes back" family already reads -- so a test ADVANCES it
## and nothing here waits on a wall clock or a calendar override.
##
## The law this gate enforces:
##   - a completed, turned-in repeatable is erased exactly at its authored
##     cadence, not before, and is offerable again after;
##   - its reward is payable ONCE per cadence (the second turn-in refuses);
##   - a half-done repeatable EXPIRES by name at the same cadence;
##   - abandoning cancels the cadence (nothing fires for a quest you let go);
##   - a DAILY/WEEKLY with no authored cadence is refused BY NAME, because a
##     silent 24 h default would be a made-up law.
##
## Fails-first: freeze the clock (never advance it) and the "offerable again"
## leg reds; strip `reset_hours` from the daily and the accept leg reds naming
## the missing cadence.
extends SceneTree

const DAILY_ID := "quest_watch_the_sky"
const PLAYER := "daily_reset_player"
const ABANDON_PLAYER := "daily_reset_abandoner"

var _qs = null
var _svc = null
var _ds = null
var _clock = null
var _pass: int = 0
var _fail: int = 0
var _done: bool = false
var _rewarded: Array = []
var _failed: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, (" -- " + detail) if detail != "" else "")
	else:
		_fail += 1
		printerr("FAIL  ", label, (" -- " + detail) if detail != "" else "")


func _finish() -> void:
	if _done:
		return
	_done = true
	if _clock != null and _clock.is_controlled():
		_clock.release()
	for pid in [PLAYER, ABANDON_PLAYER]:
		if _qs != null:
			_qs._player_quests.erase(pid)
			_qs._persist_player_quests(pid)
	var receipts = load("res://tests/support/test_receipts.gd")
	receipts.finish(_pass, _fail, "test_daily_reset")


func _run() -> void:
	_ds = root.get_node_or_null("DataService")
	_svc = root.get_node_or_null("SignService")
	_qs = root.get_node_or_null("QuestService")
	_clock = root.get_node_or_null("RespawnClock")
	_check(_ds != null and _svc != null and _qs != null and _clock != null,
		"services mount (Data, Sign, Quest, RespawnClock)")
	if _ds == null or _svc == null or _qs == null or _clock == null:
		_finish()
		return
	if not _ds._loaded:
		_ds.load_all_data()
	if _svc.has_method("ensure_initialized"):
		_svc.ensure_initialized()
	_qs._connect_insight_bridge()
	_qs.quest_rewarded.connect(func(_pid, _qid, rewards): _rewarded.append(rewards))
	_qs.quest_failed.connect(func(pid, qid, reason): _failed.append([pid, qid, reason]))

	# --- A. the cadence comes from the record, and the families exist ---------
	var daily = _ds.get_quest(DAILY_ID)
	_check(daily != null, "the daily '%s' resolves" % DAILY_ID)
	if daily == null:
		_finish()
		return
	_check(is_equal_approx(float(daily.reset_hours), 24.0),
		"the daily authors a 24 h cadence", "reset_hours=%.2f" % float(daily.reset_hours))
	_check(_qs.reset_family_for(daily) == _qs.RESET_FAMILY_DAILY,
		"a DAILY's cadence is scheduled in the quest_daily family",
		_qs.reset_family_for(daily))
	var cadence: float = _qs.reset_cadence_seconds(daily)
	_check(is_equal_approx(cadence, 86400.0), "24 h is 86400 s on the clock", "%.0f s" % cadence)
	_check(_clock.has_family(_qs.RESET_FAMILY_DAILY) and _clock.has_family(_qs.RESET_FAMILY_WEEKLY),
		"both quest families are authored in respawn_families.json",
		", ".join(_clock.families()))
	var weekly = QuestData.new()
	weekly.id = "quest_fixture_weekly"
	weekly.quest_type = QuestData.QuestType.WEEKLY
	weekly.reset_hours = 168.0
	_check(_qs.reset_family_for(weekly) == _qs.RESET_FAMILY_WEEKLY,
		"a WEEKLY's cadence is scheduled in the quest_weekly family")
	_check(is_equal_approx(_qs.reset_cadence_seconds(weekly), 604800.0),
		"a weekly cadence is its own 168 h", "%.0f s" % _qs.reset_cadence_seconds(weekly))

	# --- B. a repeatable with no cadence is refused by name -------------------
	var no_cadence = QuestData.new()
	no_cadence.id = "quest_fixture_no_cadence"
	no_cadence.quest_type = QuestData.QuestType.DAILY
	no_cadence.reset_hours = 0.0
	var refusal: String = _qs.reset_refusal(PLAYER, str(no_cadence.id), no_cadence)
	_check(refusal.contains("authors no cadence"),
		"a DAILY with reset_hours 0 is refused by name, never defaulted", refusal)
	var kept_hours: float = float(daily.reset_hours)
	daily.reset_hours = 0.0
	var accepted_without: bool = bool(_qs.accept_quest(PLAYER, DAILY_ID))
	daily.reset_hours = kept_hours
	_check(not accepted_without, "the accept door refuses a cadence-less daily")
	_check(_qs.last_reset_refusal.contains("authors no cadence"),
		"and says why", _qs.last_reset_refusal)
	_check(not _qs.get_player_quests(PLAYER).has(DAILY_ID),
		"the refused accept left no quest behind")

	# --- C. earn it once -------------------------------------------------------
	_clock.take_control()
	_check(_qs.accept_quest(PLAYER, DAILY_ID), "a fresh hero accepts the daily")
	_check(_clock.pending(_qs.RESET_FAMILY_DAILY) >= 1,
		"accepting schedules the expiry on the one clock",
		"%d pending" % _clock.pending(_qs.RESET_FAMILY_DAILY))
	_svc.record_insight(PLAYER)
	var state: int = int(_qs.get_quest_progress(PLAYER, DAILY_ID).get("state", -1))
	_check(state == QuestData.QuestState.COMPLETE, "one gaze completes it", "state=%d" % state)
	_check(_qs.turn_in_quest(PLAYER, DAILY_ID), "turn-in pays it")
	_check(_rewarded.size() == 1 and int((_rewarded[0] as Dictionary).get("gold", 0)) == 25,
		"exactly one payout lands, with the authored gold",
		str(_rewarded))
	_check(not _qs.turn_in_quest(PLAYER, DAILY_ID), "a second turn-in refuses")
	_check(_rewarded.size() == 1, "and pays nothing the second time", "%d payouts" % _rewarded.size())

	# --- D. half a cadence is not a reset --------------------------------------
	_clock.advance(cadence * 0.5)
	_check(_qs.get_player_quests(PLAYER).has(DAILY_ID),
		"at half its cadence the daily is still held (rewarded)")
	_check(not bool(_qs.check_quest_availability(PLAYER, DAILY_ID).get("available", true)),
		"and still not offerable")

	# --- E. the whole cadence re-opens it --------------------------------------
	_clock.advance(cadence * 0.5 + 1.0)
	_check(not _qs.get_player_quests(PLAYER).has(DAILY_ID),
		"at its cadence the rewarded daily is erased")
	var avail: Dictionary = _qs.check_quest_availability(PLAYER, DAILY_ID)
	_check(bool(avail.get("available", false)), "so availability offers it again",
		str(avail.get("reason", "")))
	_check(_qs.accept_quest(PLAYER, DAILY_ID), "and it can be accepted again")
	# The almanac records one gaze per sky window, so the second earn credits
	# through the objective's own door (the same call the insight bridge makes
	# on a fresh gaze). The first earn above went end to end through
	# record_insight; this one proves the cadence, not the almanac's dedupe.
	_qs.update_quest_progress(PLAYER, QuestData.ObjectiveType.RECORD_INSIGHT, "sky_insight", 1)
	_check(_qs.turn_in_quest(PLAYER, DAILY_ID), "and paid again, once per cadence")
	_check(_rewarded.size() == 2, "a second cadence is a second payout, not a third",
		"%d payouts" % _rewarded.size())
	_check(not _qs.turn_in_quest(PLAYER, DAILY_ID), "the second turn-in of that cadence refuses too")

	# --- F. abandoning cancels the cadence -------------------------------------
	_clock.advance(cadence + 1.0)
	var base_pending: int = _clock.pending(_qs.RESET_FAMILY_DAILY)
	_check(_qs.accept_quest(ABANDON_PLAYER, DAILY_ID), "a second hero accepts the daily")
	_check(_clock.pending(_qs.RESET_FAMILY_DAILY) == base_pending + 1,
		"which adds exactly one pending cadence",
		"%d -> %d" % [base_pending, _clock.pending(_qs.RESET_FAMILY_DAILY)])
	_check(_qs.abandon_quest(ABANDON_PLAYER, DAILY_ID), "the second hero abandons it")
	_check(_clock.pending(_qs.RESET_FAMILY_DAILY) == base_pending,
		"abandoning cancels its cadence", "%d pending" % _clock.pending(_qs.RESET_FAMILY_DAILY))
	var failed_before: int = _failed.size()
	_clock.advance(cadence + 1.0)
	var expired_for_abandoner := false
	for row in _failed:
		if str(row[0]) == ABANDON_PLAYER:
			expired_for_abandoner = true
	_check(not expired_for_abandoner and _failed.size() == failed_before,
		"nothing fires for a quest that was let go", str(_failed))

	# --- G. a half-done repeatable expires by name ------------------------------
	var expiry_player := "daily_reset_expirer"
	_check(_qs.accept_quest(expiry_player, DAILY_ID), "a third hero accepts the daily")
	var failed_rows: int = _failed.size()
	_clock.advance(cadence + 1.0)
	_check(not _qs.get_player_quests(expiry_player).has(DAILY_ID),
		"an in-progress daily expires at its cadence")
	var named := false
	for i in range(failed_rows, _failed.size()):
		if str(_failed[i][0]) == expiry_player and str(_failed[i][1]) == DAILY_ID:
			named = str(_failed[i][2]).contains("cadence")
	_check(named, "and the expiry is announced with a reason", str(_failed))
	_qs._player_quests.erase(expiry_player)
	_qs._persist_player_quests(expiry_player)
	_finish()
