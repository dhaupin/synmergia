## AutoResponse observes ALWAYS, enforces only when switched on.
##
## The defect this pins: `GameConfig.AutoResponse.ENABLED` defaults to false,
## and the handler returned on its first line -- so a confirmed speed hack
## incremented no counter, wrote no row, alerted no moderator and logged
## nothing. Detection with no trace is worse than no detection, because it
## reads as "nothing happened". Observation (count + ledger row + moderator
## alert) now runs regardless; the switch gates only the destructive response.
##
## Run: godot --headless --path game --script res://tests/test_auto_response_observes.gd
extends SceneTree

const DictStore = preload("res://adapters/persistence/dict_store.gd")

var _ars: Node = null
var _notif: Node = null
var _firewall: Node = null
var _passed := 0
var _failed := 0

var _alerts: Array = []
var _actions: Array = []

func _initialize() -> void:
	print("--- AUTO RESPONSE OBSERVES TEST ---")
	await process_frame

	_ars = root.get_node_or_null("AutoResponseService")
	_notif = root.get_node_or_null("NotificationService")
	_firewall = root.get_node_or_null("AppFirewall")
	if _ars == null or _notif == null or _firewall == null:
		_fail("autoloads missing (AutoResponseService=%s NotificationService=%s AppFirewall=%s)" % [_ars, _notif, _firewall])
		_finish()
		return
	_ok("autoloads present")

	_notif.notification_received.connect(_on_notification)
	_ars.action_taken.connect(_on_action)

	_leg_default_is_enforcement_off()
	_leg_detection_is_counted_while_off()
	_leg_detection_reaches_a_moderator()
	_leg_detection_lands_in_the_named_ledger()
	_leg_nothing_destructive_while_off()
	_leg_confirmation_escalates_once()
	_leg_burst_collapses_to_one_alert()
	_leg_first_spam_warns_the_player()
	_leg_enforcement_on_still_mutes()
	_leg_store_is_declared_durable()

	_finish()

func _leg_default_is_enforcement_off() -> void:
	_ars.disable()
	if _ars.is_enabled():
		_fail("the enforcement switch should start off in this leg")
		return
	_ok("enforcement is OFF (the shipped default) and observation still has to run")

func _leg_detection_is_counted_while_off() -> void:
	var pid := "p_obs_count"
	_ars.reset_player_count(pid)
	_ars._on_exploit_detected(pid, "speed_hack", {"speed": 42.0})
	var counts: Dictionary = _ars.get_player_counts(pid)
	if int(counts.get("speed_hack", 0)) != 1:
		_fail("a detection with enforcement off must still be COUNTED (got %s)" % str(counts))
		return
	_ok("a detection with enforcement off is counted (1)")

func _leg_detection_reaches_a_moderator() -> void:
	var pid := "p_obs_alert"
	_ars.reset_player_count(pid)
	_notif.reset_dedupe()
	_alerts.clear()
	_ars._on_exploit_detected(pid, "teleport_hack", {"from": "a", "to": "b"})
	var found := _alerts_for(pid)
	if found.is_empty():
		_fail("a detection with enforcement off must ALERT a moderator (got %d AutoResponse broadcasts)" % _alerts.size())
		return
	if not str(found[0].get("message", "")).contains("teleport_hack"):
		_fail("the alert should name the exploit, got '%s'" % found[0].get("message", ""))
		return
	_ok("a detection with enforcement off alerts a moderator and names the exploit")

func _leg_detection_lands_in_the_named_ledger() -> void:
	var pid := "p_obs_ledger"
	_ars.reset_player_count(pid)
	_ars._on_exploit_detected(pid, "item_duplication", {})
	var named := DictStore.new("auto_responses").load_prefix("auto_response:")
	if not named.has("auto_response:" + pid):
		_fail("the ledger row must be written to the NAMED store 'auto_responses' (rows: %s)" % str(named.keys()))
		return
	var unnamed := DictStore.new().load_prefix("auto_response:")
	if unnamed.has("auto_response:" + pid):
		_fail("the ledger row must NOT be in the unnamed 'default' store (it is memory-only)")
		return
	_ok("the ledger row lands in the named store and not in the unnamed one")

func _leg_nothing_destructive_while_off() -> void:
	var pid := "p_obs_quiet"
	_ars.reset_player_count(pid)
	_actions.clear()
	for i in 5:
		_ars._on_exploit_detected(pid, "speed_hack", {})
	var destructive := _destructive_actions()
	if not destructive.is_empty():
		_fail("enforcement off must not mute/kick/ban (got %s)" % str(destructive))
		return
	if _firewall.is_banned(pid):
		_fail("enforcement off must not ban (%s is banned)" % pid)
		return
	_ok("enforcement off: five detections, zero destructive actions, zero bans")

func _leg_confirmation_escalates_once() -> void:
	var pid := "p_obs_confirm"
	_ars.reset_player_count(pid)
	_notif.reset_dedupe()
	_alerts.clear()
	var required: int = GameConfig.AutoResponse.SPEEDHACK_CONFIRMATIONS_REQUIRED
	for i in required:
		_ars._on_exploit_detected(pid, "speed_hack", {})
	var confirmed := 0
	for n in _alerts_for(pid):
		if str(n.get("message", "")).contains("confirmed"):
			confirmed += 1
	if confirmed != 1:
		_fail("exactly one 'confirmed ... Manual review needed' alert at the threshold, got %d" % confirmed)
		return
	_ok("the confirmation threshold escalates once, with enforcement off")

func _leg_burst_collapses_to_one_alert() -> void:
	var pid := "p_obs_burst"
	_ars.reset_player_count(pid)
	_notif.reset_dedupe()
	_alerts.clear()
	_ars._last_alert_msec.clear()
	for i in 5:
		_ars._on_exploit_detected(pid, "spam", {})
	var detected := 0
	for n in _alerts_for(pid):
		if str(n.get("message", "")).contains("detected"):
			detected += 1
	var counted := int(_ars.get_player_counts(pid).get("spam", 0))
	if counted != 5:
		_fail("a five-event burst must be counted five times, got %d" % counted)
		return
	if detected != 1:
		_fail("a burst inside the alert window collapses to ONE 'detected' alert, got %d" % detected)
		return
	_ok("a burst collapses to one alert (the first is never dropped, all five counted)")

func _leg_first_spam_warns_the_player() -> void:
	var pid := "p_obs_warn"
	_ars.reset_player_count(pid)
	var warned: Array = []
	var cb := func(p: String, kind: String, msg: String) -> void:
		if p == pid:
			warned.append({"kind": kind, "message": msg})
	_ars.player_warned.connect(cb)
	_ars._on_exploit_detected(pid, "spam", {})
	_ars.player_warned.disconnect(cb)
	if warned.size() != 1:
		_fail("a first spam offense warns the player even with enforcement off, got %d" % warned.size())
		return
	_ok("a first spam offense warns the player (a warning is information, not a restriction)")

func _leg_enforcement_on_still_mutes() -> void:
	var pid := "p_obs_mute"
	_ars.reset_player_count(pid)
	_actions.clear()
	_ars.enable()
	_ars._on_exploit_detected(pid, "spam", {})
	_ars._on_exploit_detected(pid, "spam", {})
	_ars.disable()
	var muted := false
	for a in _actions:
		if int(a["action"]) == int(_ars.ActionType.MUTE):
			muted = true
	if not muted:
		_fail("with enforcement ON, the second spam offense must still MUTE (actions: %s)" % str(_actions))
		return
	_ok("enforcement ON still mutes on the second spam offense")

func _leg_store_is_declared_durable() -> void:
	var bf := root.get_node_or_null("BackendFactory")
	if bf == null:
		_fail("BackendFactory autoload missing")
		return
	var names: Array = bf.DURABLE_STORES
	if not names.has("auto_responses"):
		_fail("'auto_responses' must be in BackendFactory.DURABLE_STORES (the ledger must outlive the process)")
		return
	_ok("the ledger store is declared durable")

func _on_notification(entity_id: String, n: Dictionary) -> void:
	if entity_id == "" and str(n.get("source_service", "")) == "AutoResponseService":
		_alerts.append(n)

func _on_action(player_id: String, action: int, exploit_type: String, reason: String) -> void:
	_actions.append({"player_id": player_id, "action": action, "exploit_type": exploit_type, "reason": reason})

func _alerts_for(player_id: String) -> Array:
	var out: Array = []
	for n in _alerts:
		if str(n.get("message", "")).contains(player_id):
			out.append(n)
	return out

func _destructive_actions() -> Array:
	var out: Array = []
	for a in _actions:
		var k := int(a["action"])
		if k == int(_ars.ActionType.MUTE) or k == int(_ars.ActionType.KICK) or k == int(_ars.ActionType.BAN):
			out.append(a)
	return out

func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] %s" % msg)

func _fail(msg: String) -> void:
	_failed += 1
	printerr("  [FAIL] %s" % msg)

func _finish() -> void:
	print("--- AUTO RESPONSE OBSERVES: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
