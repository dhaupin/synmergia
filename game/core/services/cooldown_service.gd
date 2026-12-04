## CooldownService - Unified cooldown management for player-to-player actions
## Prevents spam of requests (trade, party, guild, friend, etc)
extends Node

const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
const CacheWrapper = preload("res://adapters/cache/cache_wrapper.gd")

## The cooldown LADDER is authored: the nine rows that used to sit here as
## `COOLDOWNS` and the `DEFAULT_COOLDOWN` fallback live in
## `data/balance/cooldown_balance.tres` and are read through `CooldownBalanceData`.
## This service keeps the behaviour -- the cache key, the started/ended/tick
## signals, the notification and the in-memory book.
##
## A missing record is a REFUSAL, not a 30-second guess: `get_cooldown_duration`
## answers -1.0 and `start_cooldown` refuses to start, so a data mistake costs the
## rate limit instead of inventing a duration.
var _cache: CacheWrapper
var _cooldowns: Dictionary = {}  # In-memory tracking for iteration
var _missing_record_warned := false

signal cooldown_started(player_id: String, action_type: String, duration: float)
signal cooldown_ended(player_id: String, action_type: String)
signal cooldown_tick(player_id: String, action_type: String, remaining: float)

func _ready() -> void:
	_cache = CacheWrapper.new()
	GameLog.info("CooldownService: Ready")

## Check if action is on cooldown
func is_on_cooldown(player_id: String, action_type: String) -> bool:
	var key := "cooldown:%s:%s" % [player_id, action_type]
	# Untyped: a cache miss returns null, and assigning null to a
	# typed float is a runtime error in 4.7.2.
	var ts = _cache.get_value(key)
	if ts == null or ts == 0:
		return false
	var elapsed: float = Time.get_unix_time_from_system() - ts
	var duration := get_cooldown_duration(action_type)
	return elapsed < duration

## Get remaining cooldown time
func get_remaining(player_id: String, action_type: String) -> float:
	if not is_on_cooldown(player_id, action_type):
		return 0.0
	var key := "cooldown:%s:%s" % [player_id, action_type]
	var ts: float = _cache.get_value(key)
	var elapsed: float = Time.get_unix_time_from_system() - ts
	var duration := get_cooldown_duration(action_type)
	return max(0.0, duration - elapsed)

## Start a cooldown
func start_cooldown(player_id: String, action_type: String, duration: float = -1.0) -> void:
	if duration < 0:
		duration = get_cooldown_duration(action_type)
	if duration < 0:
		# No authored record: refuse by name rather than start a guessed cooldown.
		return

	var key := "cooldown:%s:%s" % [player_id, action_type]
	_cache.set_value(key, Time.get_unix_time_from_system(), int(duration) + 1)

	# Track in memory for iteration
	if not _cooldowns.has(player_id):
		_cooldowns[player_id] = {}
	_cooldowns[player_id][action_type] = true

	cooldown_started.emit(player_id, action_type, duration)

	GameLog.debug("CooldownService: %s started cooldown for %s (%.1fs)" % [player_id, action_type, duration])

## Check and start cooldown (returns true if started, false if on cooldown)
func try_start(player_id: String, action_type: String, show_notification: bool = true) -> bool:
	if is_on_cooldown(player_id, action_type):
		if show_notification:
			var remaining := get_remaining(player_id, action_type)
			_show_cooldown_notification(player_id, action_type, remaining)
		return false

	start_cooldown(player_id, action_type)
	return true

## Get cooldown duration for action type. -1.0 means "no authored cooldown
## record" -- not a duration, and never a code default.
func get_cooldown_duration(action_type: String) -> float:
	var seconds := CooldownBalanceData.seconds_or_refusal(action_type)
	if seconds < 0.0 and not _missing_record_warned:
		_missing_record_warned = true
		GameLog.warn("CooldownService: no cooldown record; starting a cooldown REFUSES")
	return seconds

## Cancel a cooldown early
func cancel_cooldown(player_id: String, action_type: String) -> void:
	var key := "cooldown:%s:%s" % [player_id, action_type]
	_cache.remove(key)
	if _cooldowns.has(player_id) and _cooldowns[player_id].has(action_type):
		_cooldowns[player_id].erase(action_type)
		if _cooldowns[player_id].is_empty():
			_cooldowns.erase(player_id)
		cooldown_ended.emit(player_id, action_type)
		GameLog.debug("CooldownService: %s cancelled cooldown for %s" % [player_id, action_type])

## Cancel all cooldowns for a player
func cancel_all(player_id: String) -> void:
	if _cooldowns.has(player_id):
		for action_type in _cooldowns[player_id].keys():
			var key := "cooldown:%s:%s" % [player_id, action_type]
			_cache.remove(key)
			cooldown_ended.emit(player_id, action_type)
		_cooldowns.erase(player_id)

## Get all active cooldowns for a player
func get_active_cooldowns(player_id: String) -> Dictionary:
	if not _cooldowns.has(player_id):
		return {}

	var active := {}
	for action_type in _cooldowns[player_id].keys():
		var remaining := get_remaining(player_id, action_type)
		if remaining > 0:
			active[action_type] = remaining
	return active

## Process: Clean up expired cooldowns.
## cooldown_tick now fires on the LIVE sweep (per active cooldown, the
## service's own remaining read): the HUD's CooldownIndicator was
## built for tick-driven bars and previously had to reverse-engineer
## the world from RATE_LIMITED toasts -- the namespace wheel without
## the spoke. The indicator drives its fill off THIS signal now.
func _process(delta: float) -> void:
	for player_id in _cooldowns.keys():
		var player_actions: Dictionary = _cooldowns[player_id]
		for action_type in player_actions.keys():
			var remaining := get_remaining(player_id, action_type)
			if remaining > 0.0:
				cooldown_tick.emit(player_id, action_type, remaining)
		_cleanup_player_cooldowns(player_id)

func _cleanup_player_cooldowns(player_id: String) -> void:
	if not _cooldowns.has(player_id):
		return

	var to_remove := []
	for action_type in _cooldowns[player_id].keys():
		if not is_on_cooldown(player_id, action_type):
			to_remove.append(action_type)
			cooldown_ended.emit(player_id, action_type)

	for action_type in to_remove:
		_cooldowns[player_id].erase(action_type)

	if _cooldowns[player_id].is_empty():
		_cooldowns.erase(player_id)

func _show_cooldown_notification(player_id: String, action_type: String, remaining: float) -> void:
	var action_name := _get_action_name(action_type)
	var message := "Wait %.0f seconds before %s again." % [remaining, action_name]

	if NotificationService:
		NotificationService.notify(
			NotifKind.TRADE_COOLDOWN,
			message,
			"CooldownService",
			"cooldown:%s:%s" % [player_id, action_type],
			{"action": action_type, "remaining": remaining},
			player_id
		)

func _get_action_name(action_type: String) -> String:
	match action_type:
		"trade", "trade_request": return "trading"
		"party_invite", "party_join_request": return "sending party invites"
		"guild_invite": return "sending guild invites"
		"friend_request": return "sending friend requests"
		"whisper": return "whispering"
		"duel": return "challenging to duel"
		"follow_request": return "following"
	return "performing that action"
