## test_notification_settings - the Social tab's six alert toggles, gated.
##
## The defect class: the settings panel authored six `notify_*` switches and
## nothing read them, so each one saved a bool and changed nothing (the same
## dead write `reduce_motion` and `ui_text_scale` were before their readers).
##
## The reader is NotificationService, at the ONE delivery door: send_event()
## resolves the alert's CLASS from the kind (or an explicit payload tag) and
## asks the player's account setting; a muted class is still RECORDED in the
## queue, the per-entity book and the persisted history, it just never emits
## notification_sent -- so no toast, no combat-log line.
##
## Six legs:
##   1. TABLE -- the six classes map to the six authored keys, and every one
##      of those keys is in the settings shape (a key outside it is refused by
##      the validator, i.e. the write lands nowhere).
##   2. KIND MAP -- achievement / quest-complete kinds resolve to their class,
##      and a kind with no preference resolves to "" (allowlist, not mute-all).
##   3. MUTE -- a muted achievement is recorded and NOT announced.
##   4. UNMUTE -- flipping the switch back on delivers the next one (the read
##      is at delivery time, not once at boot).
##   5. ISOLATION -- muting achievement does not touch quest complete.
##   6. CONTROL -- all six off leaves an unrelated kind (ITEM_ADDED) delivering.
##
##   sh ./scripts/godot_test_runner.sh test_notification_settings -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
const SettingsShape = preload("res://core/schemas/account_settings_data.gd")

## The six authored keys, one per class. Order is the panel's Social order.
const EXPECTED_KEYS := {
	"friend_online": "notify_friend_online",
	"guild_online": "notify_guild_online",
	"party_invite": "notify_party_invite",
	"trade_request": "notify_trade_request",
	"quest_complete": "notify_quest_complete",
	"achievement": "notify_achievement",
}

var _pass := 0
var _fail := 0
var _pc: Node = null
var _ns: Node = null
## Every notification_sent emission seen this run: [entity_id, notification].
var _sent: Array = []
var _seq: int = 0


func _initialize() -> void:
	print("=== NOTIFICATION SETTINGS ===")
	await process_frame
	_pc = root.get_node_or_null("PlayerConfig")
	_ns = root.get_node_or_null("NotificationService")
	_ok("PlayerConfig autoload present", _pc != null)
	_ok("NotificationService autoload present", _ns != null)
	if _pc == null or _ns == null:
		_finish()
		return
	if not _ns.notification_sent.is_connected(_on_sent):
		_ns.notification_sent.connect(_on_sent)
	_test_table()
	_test_kind_map()
	_test_mute()
	_test_unmute()
	_test_isolation()
	_test_negative_control()
	_test_event_helpers()
	_test_bridges()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _on_sent(entity_id: String, notification: Dictionary) -> void:
	_sent.append([entity_id, notification])


func _write(key: String, value: Variant) -> void:
	_pc.set_account_setting(key, value, false)


## A unique recipient per leg, so the persisted history of one leg can never
## colour another (send_event loads it back before dedupe).
func _new_player(tag: String) -> String:
	_seq += 1
	return "notif_settings_%s_%d" % [tag, _seq]


func _dedupe(tag: String) -> String:
	_seq += 1
	return "notif_settings_key_%s_%d" % [tag, _seq]


func _sent_to(player_id: String) -> int:
	var n := 0
	for row in _sent:
		if str(row[0]) == player_id:
			n += 1
	return n


func _history(player_id: String) -> Array:
	return _ns.get_history(player_id, 50)


## --- 1. the table is the panel's keys, and the shape carries them -----------
func _test_table() -> void:
	print("--- the preference table names the authored keys ---")
	var table: Dictionary = _ns.NOTIFY_PREFERENCE_KEYS
	for alert_class in EXPECTED_KEYS:
		_ok("class '%s' is in the table" % alert_class, table.has(alert_class),
			"key=%s" % str(table.get(alert_class, "<none>")))
		_ok("class '%s' keeps its authored key" % alert_class,
			str(table.get(alert_class, "")) == str(EXPECTED_KEYS[alert_class]))
	var outside_shape: Array = []
	for alert_class in table:
		var key := str(table[alert_class])
		if not SettingsShape.KEYS.has(key):
			outside_shape.append(key)
	_ok("every gated key is in AccountSettingsData.KEYS", outside_shape.is_empty(),
		"outside the shape: %s" % ", ".join(outside_shape))
	_ok("the table has exactly the six classes", table.size() == EXPECTED_KEYS.size(),
		"%d row(s)" % table.size())


## --- 2. kind -> class, and the allowlist's negative case --------------------
func _test_kind_map() -> void:
	print("--- kind -> alert class ---")
	_ok("ACHIEVEMENT_UNLOCKED -> achievement",
		_ns.notify_class_for(NotifKind.ACHIEVEMENT_UNLOCKED, {}) == "achievement")
	_ok("ACHIEVEMENT_PROGRESSED -> achievement",
		_ns.notify_class_for(NotifKind.ACHIEVEMENT_PROGRESSED, {}) == "achievement")
	_ok("QUEST_COMPLETED -> quest_complete",
		_ns.notify_class_for(NotifKind.QUEST_COMPLETED, {}) == "quest_complete")
	_ok("ITEM_ADDED has no class (never muted)",
		_ns.notify_class_for(NotifKind.ITEM_ADDED, {}) == "",
		"got '%s'" % _ns.notify_class_for(NotifKind.ITEM_ADDED, {}))
	_ok("an explicit payload tag wins over the kind",
		_ns.notify_class_for(NotifKind.CUSTOM, {"notify_class": "trade_request"}) == "trade_request")
	_ok("an unknown class is enabled (absence is not a mute)",
		bool(_ns.notification_class_enabled("no_such_class")))


## --- 3. a muted class is recorded, not announced ----------------------------
func _test_mute() -> void:
	print("--- muted achievement is recorded and not announced ---")
	var me := _new_player("mute")
	_write("notify_achievement", false)
	var before := _sent_to(me)
	var delivered: bool = _ns.notify(
		NotifKind.ACHIEVEMENT_UNLOCKED, "Achievement Unlocked: Test",
		"AchievementService", _dedupe("mute"), {"achievement_id": "test_ach"}, me)
	_ok("the call is accepted", delivered, "notify() returned %s" % str(delivered))
	_ok("no notification_sent for the muted player", _sent_to(me) == before,
		"%d emission(s)" % (_sent_to(me) - before))
	var hist := _history(me)
	_ok("the alert is still in the history book", hist.size() == 1, "%d row(s)" % hist.size())
	if hist.size() == 1:
		var row: Dictionary = hist[0]
		var data: Dictionary = row.get("data", {})
		_ok("the recorded row carries its class", str(data.get("notify_class", "")) == "achievement",
			"class=%s" % str(data.get("notify_class", "<none>")))
		_ok("the recorded row is marked muted", bool(data.get("notify_suppressed", false)))
		_ok("the recorded row keeps its message",
			str(row.get("message", "")) == "Achievement Unlocked: Test")


## --- 4. the switch is read at delivery time ---------------------------------
func _test_unmute() -> void:
	print("--- flipping the switch back on delivers the next one ---")
	var me := _new_player("unmute")
	_write("notify_achievement", false)
	_ns.notify(NotifKind.ACHIEVEMENT_UNLOCKED, "first", "AchievementService", _dedupe("u1"), {}, me)
	var muted := _sent_to(me)
	_write("notify_achievement", true)
	_ns.notify(NotifKind.ACHIEVEMENT_UNLOCKED, "second", "AchievementService", _dedupe("u2"), {}, me)
	_ok("muted while off", muted == 0, "%d emission(s)" % muted)
	_ok("delivered while on", _sent_to(me) == 1, "%d emission(s)" % _sent_to(me))
	_ok("both rows are in the history", _history(me).size() == 2, "%d row(s)" % _history(me).size())


## --- 5. one class's switch does not touch another ---------------------------
func _test_isolation() -> void:
	print("--- achievement off does not mute quest complete ---")
	var me := _new_player("isolation")
	_write("notify_achievement", false)
	_write("notify_quest_complete", true)
	_ns.notify(NotifKind.QUEST_COMPLETED, "Quest Complete: Test", "QuestService", _dedupe("q1"), {}, me)
	_ok("quest complete still reaches the player", _sent_to(me) == 1, "%d emission(s)" % _sent_to(me))
	_ns.notify(NotifKind.ACHIEVEMENT_UNLOCKED, "Achievement Unlocked: Test", "AchievementService", _dedupe("a1"), {}, me)
	_ok("the achievement stays muted", _sent_to(me) == 1, "%d emission(s)" % _sent_to(me))
	_ok("both events are recorded", _history(me).size() == 2, "%d row(s)" % _history(me).size())


## --- 6. negative control ----------------------------------------------------
func _test_negative_control() -> void:
	print("--- all six off leaves an unrelated kind alone ---")
	var me := _new_player("control")
	for alert_class in EXPECTED_KEYS:
		_write(str(EXPECTED_KEYS[alert_class]), false)
	_ns.notify(NotifKind.ITEM_ADDED, "You received: Test Blade", "InventoryService", _dedupe("i1"), {}, me)
	_ok("ITEM_ADDED still delivers with every alert class off", _sent_to(me) == 1,
		"%d emission(s)" % _sent_to(me))
	for alert_class in EXPECTED_KEYS:
		_write(str(EXPECTED_KEYS[alert_class]), true)


## --- the four events with no dedicated kind, through the same door ----------
func _test_event_helpers() -> void:
	print("--- party / trade / online helpers honour their own switch ---")
	var cases := [
		["notify_party_invite", "notify_party_invite", "party_invite"],
		["notify_trade_request", "notify_trade_request", "trade_request"],
		["notify_friend_online", "notify_friend_online", "friend_online"],
		["notify_guild_member_online", "notify_guild_online", "guild_online"],
	]
	for row in cases:
		var method := str(row[0])
		var key := str(row[1])
		var alert_class := str(row[2])
		var me := _new_player("helper_" + alert_class)
		_write(key, false)
		_ns.call(method, me, "Testwalker")
		var muted := _sent_to(me)
		_write(key, true)
		# The helper's dedupe key is (player, sender) on purpose -- a repeat
		# invite from the same person inside 5 s must collapse. Clearing the
		# window is what a real 5 s gap does, so the retry is a fresh alert.
		_ns.reset_dedupe()
		_ns.call(method, me, "Testwalker")
		var loud := _sent_to(me) - muted
		_ok("%s is muted by %s" % [alert_class, key], muted == 0, "%d emission(s)" % muted)
		_ok("%s is delivered with %s on" % [alert_class, key], loud == 1, "%d emission(s)" % loud)
		var hist := _history(me)
		_ok("%s recorded both attempts" % alert_class, hist.size() == 2, "%d row(s)" % hist.size())
		if hist.size() == 2:
			var data: Dictionary = hist[0].get("data", {})
			_ok("%s row is tagged with its class" % alert_class,
				str(data.get("notify_class", "")) == alert_class,
				"class=%s" % str(data.get("notify_class", "<none>")))


## --- the emitters are actually bridged to the door --------------------------
func _test_bridges() -> void:
	print("--- the event emitters are bridged ---")
	var party: Node = root.get_node_or_null("PartyService")
	if party != null and party.has_signal("party_invite_sent"):
		_ok("party_invite_sent is bridged", party.party_invite_sent.is_connected(
			Callable(_ns, "_on_party_invite_sent")))
	else:
		_ok("PartyService bridge (host has no autoload)", true, "skipped")
	var trade: Node = root.get_node_or_null("TradeService")
	if trade != null and trade.has_signal("trade_requested"):
		_ok("trade_requested is bridged", trade.trade_requested.is_connected(
			Callable(_ns, "_on_trade_requested")))
	else:
		_ok("TradeService bridge (host has no autoload)", true, "skipped")
	var friends: Node = root.get_node_or_null("FriendsService")
	if friends != null and friends.has_signal("player_status_changed"):
		_ok("player_status_changed is bridged", friends.player_status_changed.is_connected(
			Callable(_ns, "_on_friend_status_changed")))
	else:
		_ok("FriendsService bridge (host has no autoload)", true, "skipped")
	# GuildService has no member-online signal yet; the helper is the contract
	# the guild lane calls once it grows one. Named here so the gap is visible.
	_ok("notify_guild_member_online exists for a future guild-online emitter",
		_ns.has_method("notify_guild_member_online"))


func _finish() -> void:
	# Leave the account store clean for whatever runs next.
	if _pc != null:
		for alert_class in EXPECTED_KEYS:
			_write(str(EXPECTED_KEYS[alert_class]), true)
	print("=== NOTIFICATION SETTINGS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
