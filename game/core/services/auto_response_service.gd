## AutoResponseService - Automated responses to exploit detection
## Takes actions based on configured thresholds using RulesEngine for policy evaluation
extends Node

const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
const RulesEngineScript = preload("res://core/frame/srv/rules_engine.gd")
const ScopeScript = preload("res://core/frame/srv/scope.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")

## ============================================================================
## SIGNALS
## ============================================================================

## Emitted whenever the service takes an automated action against a player.
## action is one of ActionType. Listeners (admin UI, QoS dashboards) can route
## this into the notification pipeline or audit log.
signal action_taken(player_id: String, action: int, exploit_type: String, reason: String)

## Emitted when a player receives a non-punitive warning (e.g. first spam
## offense). Separate from action_taken so UIs can render a softer style.
signal player_warned(player_id: String, exploit_type: String, message: String)

## Action types for the action_taken signal
enum ActionType {
	WARN,        ## First offense warning (no restriction)
	MUTE,        ## Chat restriction applied
	RESTRICT,    ## Generic restriction (e.g. chat)
	KICK,        ## Disconnected from server
	BAN,         ## Permanent ban issued
}

## ============================================================================
## STATE
## ============================================================================

## Track exploit confirmations per player
var _player_exploit_counts: Dictionary = {}  # player_id -> {exploit_type: count}

## DictStore key prefix
const _kv_prefix := "auto_response:"

## The store the exploit ledger rides. NAMED, because the unnamed "default"
## store is plain memory on a memory backend: a count written through it died
## with the process, so no moderation record could be produced after an
## incident. Declared beside the other durable names in BackendFactory.
const STORE_NAME := "auto_responses"

## ENFORCEMENT switch. It gates the DESTRUCTIVE responses only (mute, kick,
## ban). Observation -- the count, the ledger row and the moderator alert --
## runs whether this is on or off: a detection that leaves no trace is exactly
## the defect this flag used to hide behind.
var _enabled: bool = false

## Last moderator alert per "player:exploit", so a burst collapses to one alert
## without ever dropping the first. ADMIN_ALERT has a zero dedupe window in the
## dispatcher on purpose (a moderator must not miss one), so the collapse lives
## here and the running count rides the message.
var _last_alert_msec: Dictionary = {}

const ALERT_WINDOW_MS := 5000

## RulesEngine instance for policy evaluation
var _rules_engine: Object = null

## Scope stack for RulesEngine evaluation (innermost to outermost)
var _scope_stack: Array = []

## ============================================================================
## LIFECYCLE
## ============================================================================

func _ready() -> void:
	_enabled = GameConfig.AutoResponse.ENABLED
	_init_rules_engine()
	_connect_signals()
	_load_state()
	GameLog.info("AutoResponseService: %s" % ("Enabled" if _enabled else "Disabled"))

func _init_rules_engine() -> void:
	_rules_engine = RulesEngineScript.new()

	# Create scope hierarchy: PlayerScope (innermost) -> InstanceScope -> ShardScope -> WorldScope (outermost)
	var world_scope = ScopeScript.new("WorldScope", null, "", {})
	var shard_scope = ScopeScript.new("ShardScope", world_scope, "", {})
	var instance_scope = ScopeScript.new("InstanceScope", shard_scope, "", {})
	var player_scope = ScopeScript.new("PlayerScope", instance_scope, "", {})

	# Stack order: innermost first (PlayerScope) to outermost last (WorldScope)
	_scope_stack = [player_scope, instance_scope, shard_scope, world_scope]

	# Register rules with their resolution strategies
	_rules_engine.register_rule("spam_response", RulesEngineScript.ALL_WINS_WITH_EFFECT, true)
	_rules_engine.register_rule("speedhack_response", RulesEngineScript.TOP_WINS, false)
	_rules_engine.register_rule("teleport_hack_response", RulesEngineScript.TOP_WINS, false)
	_rules_engine.register_rule("item_duplication_response", RulesEngineScript.TOP_WINS, false)
	_rules_engine.register_rule("auto_kick_threshold", RulesEngineScript.TOP_WINS, false)

func _connect_signals() -> void:
	if SecurityService:
		SecurityService.exploit_detected.connect(_on_exploit_detected)

## ============================================================================
## EXPLOIT HANDLER
## ============================================================================

## Count a detection, write the ledger row and tell a moderator -- ALWAYS.
## Returns this (player, exploit) pair's count.
func _observe(player_id: String, exploit_type: String, details: Dictionary) -> int:
	if not _player_exploit_counts.has(player_id):
		_player_exploit_counts[player_id] = {}
	var counts: Dictionary = _player_exploit_counts[player_id]
	counts[exploit_type] = int(counts.get(exploit_type, 0)) + 1
	var count := int(counts[exploit_type])

	GameLog.info("AutoResponse: %s detected %s (count: %d)" % [player_id, exploit_type, count])
	_persist_exploit_counts(player_id)
	_alert_moderators(player_id, exploit_type, count, details)
	return count

## One alert per (player, exploit) per ALERT_WINDOW_MS, plus one unthrottled
## escalation the moment the exploit reaches its confirmation threshold. A
## collapsed burst still names how big it was, because the count is the message.
func _alert_moderators(player_id: String, exploit_type: String, count: int, details: Dictionary) -> void:
	var required := _confirmations_required(exploit_type)
	if required > 0 and count == required:
		_notify_admins("%s confirmed for %s (count: %d). Manual review needed." % [exploit_type, player_id, count])
		action_taken.emit(player_id, ActionType.WARN, exploit_type,
			"%s confirmed (count: %d), manual review needed" % [exploit_type, count])
		return
	var key := "%s:%s" % [player_id, exploit_type]
	var now := Time.get_ticks_msec()
	if now - int(_last_alert_msec.get(key, -ALERT_WINDOW_MS)) < ALERT_WINDOW_MS:
		return
	_last_alert_msec[key] = now
	var detail := ""
	if not details.is_empty():
		detail = " " + str(details)
	_notify_admins("%s detected for %s (count: %d)%s" % [exploit_type, player_id, count, detail])

## The confirmations each exploit needs before it is called CONFIRMED -- the
## same config the enforcement thresholds read, so the alert and the action
## can never disagree about when a detection is real.
func _confirmations_required(exploit_type: String) -> int:
	match exploit_type:
		"speed_hack": return GameConfig.AutoResponse.SPEEDHACK_CONFIRMATIONS_REQUIRED
		"teleport_hack": return GameConfig.AutoResponse.TELEPORTHACK_CONFIRMATIONS_REQUIRED
		"item_duplication": return GameConfig.AutoResponse.ITEM_DUP_CONFIRMATIONS_REQUIRED
		"spam": return 2
		_: return 0

func _on_exploit_detected(player_id: String, exploit_type: String, details: Dictionary) -> void:
	var count := _observe(player_id, exploit_type, details)
	var counts: Dictionary = _player_exploit_counts.get(player_id, {})

	# Enforcement off is NOT observation off: the ledger row and the moderator
	# alert already happened. The only thing the switch withholds is the
	# destructive response. A first spam offense still warns the player, because
	# a warning is information, not a restriction.
	if not _enabled:
		if exploit_type == "spam" and count == 1:
			_warn_spam(player_id)
		return

	# Build base context
	var base_context = {
		"player_id": player_id,
		"exploit_type": exploit_type,
		"count": count
	}

	# Evaluate appropriate rule based on exploit type
	match exploit_type:
		"spam":
			var context = base_context.duplicate(true)
			context.warn_threshold = 1
			context.mute_threshold = 2
			context.mute_duration = GameConfig.AutoResponse.SPAM_MUTE_DURATION
			var result = _rules_engine.evaluate("spam_response", context, _scope_stack)
			if result.allow:
				_handle_spam(player_id, count, context)
		"speed_hack":
			var context = base_context.duplicate(true)
			context.required_confirmations = GameConfig.AutoResponse.SPEEDHACK_CONFIRMATIONS_REQUIRED
			context.auto_ban = GameConfig.AutoResponse.AUTO_BAN_SPEEDHACK
			var result = _rules_engine.evaluate("speedhack_response", context, _scope_stack)
			if result.allow:
				_handle_speed_hack(player_id, count, context)
		"teleport_hack":
			var context = base_context.duplicate(true)
			context.required_confirmations = GameConfig.AutoResponse.TELEPORTHACK_CONFIRMATIONS_REQUIRED
			context.auto_ban = GameConfig.AutoResponse.AUTO_BAN_TELEPORTHACK
			var result = _rules_engine.evaluate("teleport_hack_response", context, _scope_stack)
			if result.allow:
				_handle_teleport_hack(player_id, count, context)
		"item_duplication":
			var context = base_context.duplicate(true)
			context.required_confirmations = GameConfig.AutoResponse.ITEM_DUP_CONFIRMATIONS_REQUIRED
			context.auto_ban = GameConfig.AutoResponse.AUTO_BAN_ITEM_DUPLICATION
			var result = _rules_engine.evaluate("item_duplication_response", context, _scope_stack)
			if result.allow:
				_handle_item_duplication(player_id, count, context)

	# Check total exploit count for auto-kick
	var total = counts.values().reduce(func(a, b): return a + b, 0)
	var kick_context = {
		"player_id": player_id,
		"total_exploits": total,
		"threshold": GameConfig.AutoResponse.AUTO_KICK_THRESHOLD
	}
	var kick_result = _rules_engine.evaluate("auto_kick_threshold", kick_context, _scope_stack)
	if kick_result.allow and total >= GameConfig.AutoResponse.AUTO_KICK_THRESHOLD:
		_auto_kick(player_id, "Too many exploit detections", exploit_type)

## ============================================================================
## HANDLER FUNCTIONS
## ============================================================================

func _handle_spam(player_id: String, count: int, context: Dictionary = {}) -> void:
	# First offense: just warn
	if count == 1:
		_warn_spam(player_id)
		return

	# Subsequent: mute
	if count >= 2:
		var duration = context.get("mute_duration", GameConfig.AutoResponse.SPAM_MUTE_DURATION)
		# SecurityService.restrict_player emits the player-facing mute
		# toast (with the right units: "5 minutes" instead of "300
		# seconds"). Don't add a second one here -- clarity means one
		# message, not two.
		SecurityService.restrict_player(player_id, "chat", duration)
		_notify_admins("Auto-muted %s for %d seconds (spam count: %d)" % [player_id, duration, count])
		action_taken.emit(player_id, ActionType.MUTE, "spam",
			"Auto-muted for %d seconds (count: %d)" % [duration, count])

## A warning is information, not a restriction, so it survives enforcement
## being off: the player is told once, and the ledger keeps counting.
func _warn_spam(player_id: String) -> void:
	var msg := "Warning: Spam detected. Continued spam will result in mute."
	_notify_player(player_id, msg)
	player_warned.emit(player_id, "spam", msg)

func _handle_speed_hack(player_id: String, count: int, context: Dictionary = {}) -> void:
	var required = context.get("required_confirmations", GameConfig.AutoResponse.SPEEDHACK_CONFIRMATIONS_REQUIRED)
	var auto_ban = context.get("auto_ban", GameConfig.AutoResponse.AUTO_BAN_SPEEDHACK)

	# The confirmation alert belongs to _observe (it fires whether enforcement is
	# on or off); this handler only acts when the action is configured.
	if not auto_ban:
		return

	# Auto-ban if configured
	if count >= required:
		_auto_ban(player_id, "Speed hack (auto-banned after %d confirmations)" % required, "speed_hack")

func _handle_teleport_hack(player_id: String, count: int, context: Dictionary = {}) -> void:
	var required = context.get("required_confirmations", GameConfig.AutoResponse.TELEPORTHACK_CONFIRMATIONS_REQUIRED)
	var auto_ban = context.get("auto_ban", GameConfig.AutoResponse.AUTO_BAN_TELEPORTHACK)

	# The confirmation alert belongs to _observe (it fires whether enforcement is
	# on or off); this handler only acts when the action is configured.
	if not auto_ban:
		return

	if count >= required:
		_auto_ban(player_id, "Teleport hack (auto-banned after %d confirmations)" % required, "teleport_hack")

func _handle_item_duplication(player_id: String, count: int, context: Dictionary = {}) -> void:
	var required = context.get("required_confirmations", GameConfig.AutoResponse.ITEM_DUP_CONFIRMATIONS_REQUIRED)
	var auto_ban = context.get("auto_ban", GameConfig.AutoResponse.AUTO_BAN_ITEM_DUPLICATION)

	# The confirmation alert belongs to _observe (it fires whether enforcement is
	# on or off); this handler only acts when the action is configured.
	if not auto_ban:
		return

	if count >= required:
		_auto_ban(player_id, "Item duplication (auto-banned after %d confirmations)" % required, "item_duplication")

## ============================================================================
## AUTO ACTIONS
## ============================================================================

func _auto_kick(player_id: String, reason: String, exploit_type: String = "exploit_threshold") -> void:
	GameLog.warn("AutoResponse: Kicking %s: %s" % [player_id, reason])

	# Player-facing toast BEFORE the disconnect; the player needs a moment to
	# see WHY. The AppFirewall ban/lift path is the precedent for this.
	_notify_player(player_id, "You have been kicked: %s" % reason, NotifKind.AUTO_ACTION, "kick:" + exploit_type)

	# NetworkManager has no kick_player(peer_id, ...); the real disconnect
	# seam is kick_player_by_character_id(character_id, reason). The old call
	# raised 'Nonexistent function' and the kick never happened.
	NetworkManager.kick_player_by_character_id(player_id, reason)

	_notify_admins("Auto-kicked %s: %s" % [player_id, reason])
	action_taken.emit(player_id, ActionType.KICK, exploit_type, reason)

func _auto_ban(player_id: String, reason: String, exploit_type: String = "exploit_threshold") -> void:
	GameLog.warn("AutoResponse: Banning %s: %s" % [player_id, reason])

	# Issue permanent ban
	NetworkManager.ban_player(player_id, reason, "auto_response")

	# Kick if still connected (same real seam as _auto_kick).
	NetworkManager.kick_player_by_character_id(player_id, "Banned: " + reason)

	_notify_admins("Auto-banned %s: %s" % [player_id, reason])
	action_taken.emit(player_id, ActionType.BAN, exploit_type, reason)

## ============================================================================
## HELPERS
## ============================================================================

func _get_peer_for_player(player_id: String) -> int:
	# Defensive: PlayerManager may not expose the lookup methods we expect
	# in every environment (fresh autoloads in tests, headless mode, etc.).
	# We try a few known method names and return -1 if any step fails so
	# callers can still proceed with the action (e.g. the ban path doesn't
	# strictly need a peer id, since NetworkManager routes via firewall).
	if PlayerManager == null:
		return -1
	for method_name in ["get_player_info", "get_player", "find_player"]:
		if PlayerManager.has_method(method_name):
			var result = PlayerManager.call(method_name, player_id)
			if result is Dictionary:
				var info: Dictionary = result
				var peer_id = info.get("peer_id", -1)
				if peer_id is int and peer_id > 0:
					return peer_id
			elif result is int and result > 0:
				return result
	# Fallback: scan NetworkManager.connected_peers by player_id key.
	if NetworkManager and NetworkManager.has_method("get"):
		var connected = NetworkManager.get("connected_peers")
		if connected is Dictionary:
			var connected_dict: Dictionary = connected
			for peer_id in connected_dict.keys():
				if "peer_%d" % peer_id == player_id:
					return int(peer_id)
	return -1

func _notify_player(player_id: String, message: String, kind: int = NotifKind.PLAYER_WARNED, dedupe_suffix: String = "") -> void:
	# Frame-level notify(). The dispatcher applies the per-kind window
	# (PLAYER_WARNED = 2s, AUTO_ACTION = 0 -> never dedupe), so callers
	# don't need to manage dedupe state. dedupe_suffix lets callers
	# collapse multiple identical toasts for the same (player, exploit).
	if is_instance_valid(NotificationService):
		var key := "ars:%s:%s" % [_action_key_for_kind(kind), player_id]
		if dedupe_suffix != "":
			key += ":" + dedupe_suffix
		NotificationService.notify(kind, message, "AutoResponseService", key, {}, player_id)

func _action_key_for_kind(kind: int) -> String:
	# Short tag for the dedupe key. Keeps the key readable in the
	# dispatcher's tracked map.
	match kind:
		NotifKind.PLAYER_WARNED: return "warn"
		NotifKind.AUTO_ACTION: return "action"
		NotifKind.SECURITY_BLOCKED: return "block"
		NotifKind.SECURITY_WARNING: return "secwarn"
		_: return "x"

func _notify_admins(message: String) -> void:
	# Log for admin review
	GameLog.warn("ADMIN: " + message)

	# Frame-level admin alert. ADMIN_ALERT kind has a 0 window in the
	# dispatcher -- admins never want a dropped alert, even if the same
	# auto-action fires twice in 5s.
	if GameConfig.AutoResponse.NOTIFY_ADMINS and is_instance_valid(NotificationService):
		NotificationService.notify(
			NotifKind.ADMIN_ALERT,
			message,
			"AutoResponseService",
			"ars_admin:%s:%d" % [message, Time.get_ticks_msec()],
			{}
		)

## ============================================================================
## CONFIGURATION
## ============================================================================

func enable() -> void:
	_enabled = true
	GameLog.info("AutoResponseService: Enabled")

func disable() -> void:
	_enabled = false
	GameLog.info("AutoResponseService: Disabled")

func is_enabled() -> bool:
	return _enabled

func reset_player_count(player_id: String) -> void:
	_player_exploit_counts.erase(player_id)

func get_player_counts(player_id: String) -> Dictionary:
	return _player_exploit_counts.get(player_id, {})

## == Persistence ============================================================

func _load_state() -> void:
	var store := DictStore.new(STORE_NAME)
	_player_exploit_counts = {}
	var loaded: Dictionary = store.load_prefix(_kv_prefix)
	for key in loaded:
		var player_id = key.substr(_kv_prefix.length())
		_player_exploit_counts[player_id] = loaded[key]

func _persist_exploit_counts(player_id: String) -> void:
	var store := DictStore.new(STORE_NAME)
	if _player_exploit_counts.has(player_id):
		store.set_value(_kv_prefix + player_id, _player_exploit_counts[player_id])
	else:
		store.erase(_kv_prefix + player_id)
