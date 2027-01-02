extends SceneTree

## The MODERATION CHAIN (T172-SYN-G1C90).
##
## The chain was wired end to end and switched off: `AntiCheatService` raised
## `cheat_detected`, `SecurityService.report_anticheat_finding` folded it into
## `exploit_detected`, and `AutoResponseService` listened -- but
## `GameConfig.AutoResponse.ENABLED` was FALSE, so `_on_exploit_detected`
## returned on its first line. A cheater got a "you were flagged" toast, no
## counter moved, no moderator ever heard, and no ban leg could run.
##
## Every leg below is a receipt for one link, and each is driven through the
## REAL seam (a movement violation through `validate_movement`), not a synthetic
## signal, so a break in any link fails the suite:
##
##   L0  the switch is on, and a ban is still not the default
##   L1  a real movement violation climbs the counter (AntiCheat -> Security ->
##       AutoResponse)
##   L2  a confirmed cheat reaches an ADMIN alert (the observability half)
##   L3  at the threshold the ban leg writes the ledger, and character select
##       refuses the character (the door, not just the row)
##   L4  a single detection can NEVER ban, even when the config asks for one
##   L5  the negative control: with the service disabled nothing counts, alerts
##       or bans -- which is what the shipped tree did before this round
##   L6  the counter is written through the store `_load_state` reads
##
## Run:
##   godot --headless --path . --script res://tests/test_anticheat_escalation.gd

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

const PID := "acct_escalation_speedhack"
const PID_BAN := "acct_escalation_ban"
const PID_FLOOR := "acct_escalation_floor"
const PID_OFF := "acct_escalation_disabled"

## 30 frames is AntiCheatService.SUSTAINED_FRAME_LIMIT: one sustained violation
## reports once, and every further 30 frames reports again (which is what lets a
## confirmation count accumulate at all).
const FRAMES_PER_REPORT := 30
const FRAME_DELTA := 1.0 / 60.0

var _acs = null
var _security = null
var _ars = null
var _net = null
var _fw = null
var _notify = null
var _login = null

var _failures: Array = []
var _alerts: Array = []
var _admin_alerts: Array = []
var _actions: Array = []
var _receipts: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_acs = root.get_node_or_null("AntiCheatService")
	_security = root.get_node_or_null("SecurityService")
	_ars = root.get_node_or_null("AutoResponseService")
	_net = root.get_node_or_null("NetworkManager")
	_fw = root.get_node_or_null("AppFirewall")
	_notify = root.get_node_or_null("NotificationService")
	_login = root.get_node_or_null("LoginService")
	if _acs == null or _security == null or _ars == null or _net == null \
			or _fw == null or _notify == null or _login == null:
		_fail("AntiCheatService / SecurityService / AutoResponseService / NetworkManager / AppFirewall / NotificationService / LoginService are not reachable")
		_finish()
		return

	# The ban door needs its ledger wired; _init_firewall is call_deferred from
	# NetworkManager._ready and this suite may run before it lands.
	if _net._firewall == null:
		_net._init_firewall()
	if _net._firewall == null:
		_fail("NetworkManager has no ban ledger to consult")
		_finish()
		return

	_notify.notification_sent.connect(_on_notification)
	# An admin alert is a BROADCAST (recipient ""), and send_event routes a
	# broadcast to `notification_received`, not `notification_sent` -- so the
	# admin half of the pipeline has its own listener or the leg would look for
	# the alert on a signal it never travels on.
	_notify.notification_received.connect(_on_broadcast)
	_ars.action_taken.connect(_on_action)
	_login.seed_receipt_ready.connect(_on_receipt)

	_leg_switch_is_honest()
	_leg_a_real_violation_counts()
	_leg_a_confirmed_cheat_reaches_an_admin()
	_leg_the_threshold_bans_and_the_door_refuses()
	_leg_one_detection_can_never_ban()
	_leg_disabled_is_the_old_behaviour()
	_leg_the_counter_is_written()
	_finish()


func _on_notification(entity_id: String, notification: Dictionary) -> void:
	_alerts.append(str(notification.get("message", "")))


func _on_broadcast(entity_id: String, notification: Dictionary) -> void:
	if int(notification.get("kind", -1)) == NotifKind.ADMIN_ALERT:
		_admin_alerts.append(str(notification.get("message", "")))


func _on_action(player_id: String, action: int, exploit_type: String, reason: String) -> void:
	_actions.append({"player": player_id, "action": action, "type": exploit_type, "reason": reason})


func _on_receipt(character_id: String, _receipt: Resource) -> void:
	_receipts.append(character_id)


## One sustained movement violation: an over-limit velocity held for the
## streak limit, through the REAL door the server uses.
func _violate(player_id: String, frames: int = FRAMES_PER_REPORT) -> int:
	_acs.set_movement_limits(player_id, 7.0, 3.0, 30.0)
	var reports := 0
	for i in frames:
		if _acs.validate_movement(player_id, Vector3(i, 0, 0), Vector3(50.0, 0.0, 0.0), FRAME_DELTA):
			reports += 1
	return reports


# ============================================================================
# LEGS
# ============================================================================

## L0 -- the switch this round flipped, and the one it deliberately did not.
func _leg_switch_is_honest() -> void:
	_check(GameConfig.AutoResponse.ENABLED,
		"L0 AutoResponse.ENABLED is true, so a finding is not dropped on the first line",
		"L0 AutoResponse.ENABLED is false: the whole moderation chain is dead code again")
	_check(_ars.is_enabled(),
		"L0 the service booted enabled (the flag reached _ready, not just the const)",
		"L0 the service booted disabled although the flag is true")
	_check(not GameConfig.AutoResponse.AUTO_BAN_SPEEDHACK,
		"L0 a speed-hack ban is NOT the default (a confirmed cheat alerts a human)",
		"L0 AUTO_BAN_SPEEDHACK is on by default: a false positive could ban an honest player")
	_check(_ars.MIN_BAN_CONFIRMATIONS >= 2,
		"L0 the ban floor is at least two confirmations",
		"L0 the ban floor is below two: one false positive could ban")


## L1 -- the count climbs through the real seam, so no link is stubbed.
func _leg_a_real_violation_counts() -> void:
	var before: Dictionary = _ars.get_player_counts(PID)
	var reports := _violate(PID)
	_check(reports >= 1,
		"L1 a sustained 50 m/s violation reports through validate_movement (%d report(s))" % reports,
		"L1 validate_movement never reported the violation: the seam is not driving the chain")
	var after: Dictionary = _ars.get_player_counts(PID)
	_check(int(after.get("speed_hack", 0)) > int(before.get("speed_hack", 0)),
		"L1 the finding reached AutoResponseService and the counter climbed to %d" % int(after.get("speed_hack", 0)),
		"L1 the counter did not move (before %s, after %s): AntiCheatService -> SecurityService -> AutoResponseService is broken" % [str(before), str(after)])


## L2 -- the observability half: a confirmed cheat reaches a human.
func _leg_a_confirmed_cheat_reaches_an_admin() -> void:
	var required: int = GameConfig.AutoResponse.SPEEDHACK_CONFIRMATIONS_REQUIRED
	var have := int(_ars.get_player_counts(PID).get("speed_hack", 0))
	while have < required:
		_violate(PID)
		have = int(_ars.get_player_counts(PID).get("speed_hack", 0))
		if have == 0:
			break
	var admin_saw := false
	for message in _admin_alerts:
		if str(message).contains("Speed hack confirmed"):
			admin_saw = true
	_check(admin_saw,
		"L2 at %d confirmations an ADMIN alert reached NotificationService" % required,
		"L2 no admin alert was sent after %d confirmations (admin alerts seen: %s)" % [required, str(_admin_alerts)])
	var warned := false
	for a in _actions:
		if str(a.get("type", "")) == "speed_hack" and int(a.get("action", -1)) == 0:
			warned = true
	_check(warned,
		"L2 action_taken carried a WARN for speed_hack (an admin UI can render it)",
		"L2 action_taken never carried the WARN (actions: %s)" % str(_actions))


## L3 -- the punitive half at the threshold, through the door a player meets.
##
## The ban leg is driven with the context `_on_exploit_detected` would build,
## because the shipped `AUTO_BAN_SPEEDHACK` is false on purpose: a ban must be a
## decision, not a default. Everything below the context (the ledger write, the
## kick, the alert, the character-select refusal) is the real code.
func _leg_the_threshold_bans_and_the_door_refuses() -> void:
	_check(not _fw.is_banned(PID_BAN), "L3 the ban target starts clean", "L3 the ban target was already banned")
	_ars._handle_speed_hack(PID_BAN, 2, {"auto_ban": true, "required_confirmations": 2})
	_check(_fw.is_banned(PID_BAN),
		"L3 two confirmations wrote the ban row to the ledger",
		"L3 the threshold was reached and no ban row was written")
	var why := str(_net.ban_refusal_for(PID_BAN))
	_check(why != "",
		"L3 the join door's refusal helper answers a reason for the banned character (%s)" % why,
		"L3 ban_refusal_for answered nothing for a banned character: the door would admit them")
	# The identity door, not just the row. `on_character_selected` is the door a
	# caller reaches when it skips the join RPC, and it reads the SAME ledger --
	# so the ban this chain wrote refuses there too. `is_server` is the seam
	# test_ban_source uses: headless has no transport, and the door checks it
	# before the ledger.
	_net.is_server = true
	_login.seed_receipt_refusal = ""
	var admitted: Resource = _login.on_character_selected(PID_BAN, 77)
	var refusal := str(_login.seed_receipt_refusal)
	_check(admitted == null and refusal.begins_with("banned:"),
		"L3 character select refused the banned character by name (%s)" % refusal,
		"L3 character select admitted a character this chain banned (receipt %s, refusal '%s')" % [str(admitted), refusal])
	# Control: the same door with an unbanned id does NOT answer "banned", so the
	# refusal above is about this ban and not a blanket refusal.
	_login.seed_receipt_refusal = ""
	_login.on_character_selected("char_escalation_unbanned", 78)
	_check(not str(_login.seed_receipt_refusal).begins_with("banned:"),
		"L3 control: an unbanned character is not refused as banned",
		"L3 control failed: an unbanned character was refused as banned, so the refusal above proves nothing")
	_login.seed_receipt_refusal = ""
	_net.is_server = false
	_fw.lift_ban(PID_BAN)


## L4 -- the floor: a config that asks to ban on ONE detection is refused.
func _leg_one_detection_can_never_ban() -> void:
	_check(not _fw.is_banned(PID_FLOOR), "L4 the floor target starts clean", "L4 the floor target was already banned")
	_ars._handle_speed_hack(PID_FLOOR, 1, {"auto_ban": true, "required_confirmations": 1})
	_check(not _fw.is_banned(PID_FLOOR),
		"L4 a single detection did NOT ban, even with required_confirmations = 1",
		"L4 ONE detection banned a player: the floor does not hold")
	_ars._handle_speed_hack(PID_FLOOR, 2, {"auto_ban": true, "required_confirmations": 1})
	_check(_fw.is_banned(PID_FLOOR),
		"L4 the second confirmation did ban (the floor delays a ban, it does not block one)",
		"L4 the second confirmation still did not ban: the floor blocks every ban")
	_fw.lift_ban(PID_FLOOR)


## L5 -- the negative control: the shipped behaviour before this round.
func _leg_disabled_is_the_old_behaviour() -> void:
	_ars.disable()
	var admin_before := _admin_alerts.size()
	var actions_before := _actions.size()
	var reports := _violate(PID_OFF, FRAMES_PER_REPORT * 3)
	_check(reports >= 1,
		"L5 control: the violation still reports at the AntiCheatService layer while the brain is off",
		"L5 control failed: the violation did not report at all, so the leg below proves nothing")
	_check(_ars.get_player_counts(PID_OFF).is_empty(),
		"L5 disabled: no counter moved (findings are dropped, as they were in the shipped tree)",
		"L5 disabled: the counter still moved (%s)" % str(_ars.get_player_counts(PID_OFF)))
	# The receipt is the MODERATION pipeline's own alert (a broadcast) and its
	# action. SecurityService emits a SECURITY ALERT for every finding whether
	# the brain is on or off, so counting every notification would let this leg
	# pass for the wrong reason.
	_check(_admin_alerts.size() == admin_before and _actions.size() == actions_before,
		"L5 disabled: no moderation alert and no action fired",
		"L5 disabled: a moderation alert or action fired anyway (%d new admin alert(s), %d new action(s))" % [
			_admin_alerts.size() - admin_before, _actions.size() - actions_before])
	_check(not _fw.is_banned(PID_OFF), "L5 disabled: nothing banned", "L5 disabled: a ban was written")
	_ars.enable()
	_check(_ars.is_enabled(), "L5 re-enabled for the remaining legs", "L5 could not re-enable the service")


## L6 -- the counter is written through the store `_load_state` reads, so a
## later boot in this process finds it. (A cross-PROCESS receipt for this row
## would be wrong: the row is pinned AUTHORITY_UNNAMED on purpose -- its home is
## the server's RAM, not a user:// file.)
func _leg_the_counter_is_written() -> void:
	var store := DictStore.new()
	var rows: Dictionary = store.load_prefix("auto_response:")
	_check(rows.has("auto_response:" + PID),
		"L6 the counter row is written to the store _load_state reads",
		"L6 nothing was written for the counter: _load_state is a dead reader")
	var saved: Dictionary = _ars.get_player_counts(PID).duplicate(true)
	# Drop the in-memory copy WITHOUT touching the store, so the leg below proves
	# `_load_state` reads what `_persist_exploit_counts` wrote.
	_ars._player_exploit_counts.clear()
	_ars._load_state()
	_check(int(_ars.get_player_counts(PID).get("speed_hack", 0)) == int(saved.get("speed_hack", 0)),
		"L6 a fresh _load_state reads the count back (%d)" % int(saved.get("speed_hack", 0)),
		"L6 _load_state lost the count (had %s, read %s)" % [str(saved), str(_ars.get_player_counts(PID))])


# ============================================================================
# HARNESS
# ============================================================================

func _check(cond: bool, ok_msg: String, fail_msg: String) -> void:
	if cond:
		print("[OK] " + ok_msg)
	else:
		_fail(fail_msg)


func _fail(msg: String) -> void:
	_failures.append(msg)
	push_error("FAIL: " + msg)


func _finish() -> void:
	if _failures.is_empty():
		print("PASS test_anticheat_escalation (7 legs)")
		quit(0)
	else:
		print("FAIL test_anticheat_escalation (%d failure(s))" % _failures.size())
		for f in _failures:
			print("  - " + str(f))
		quit(1)
