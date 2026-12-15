## test_self_target_menu.gd -- a body's own menu offers nothing it cannot do to
## itself, and a moderation verb is refused BY NAME to whoever lacks the role.
##
## Found on a live 800x450 frame (round 98): targeting the HERO opened a menu
## offering `Report / Mute / Kick / Look Up / Ban / Restrict Player` over the
## world, and `Ban Player` was among them. Three separate faults made it:
##
##   1. `TargetTooltip` built its chips from `schema.available_actions`, which
##      skipped the permission filter `TargetingManager.get_available_actions_for`
##      already owns.
##   2. Nothing anywhere refused a moderation verb aimed at the reader's OWN
##      body, and an offline host holds ADMIN, so the ladder alone offers it.
##   3. The tooltip's own permission branch was `if _requires_permission(id) and
##      false:` -- a gate that never ran -- and it listed ids that do not exist.
##
## This gate pins the ONE door (`get_available_actions_for`: permission AND the
## self rule), the door's by-name refusal, and the tooltip that reads it.
##
## The holder leg grants the role through `PermissionManager`'s own validation
## cache: the service has no public "set level" door, and a test that cannot
## hold the role cannot prove the admin path still works.
##
## Run: godot --headless --path game --script res://tests/test_self_target_menu.gd

extends SceneTree

const TooltipLib = preload("res://ui/targeting/target_tooltip.gd")

const HERO_ID := "probe_self_hero"
const OTHER_ID := "probe_other_player"
const MODERATION := ["report", "mod_mute", "mod_kick", "mod_lookup", "admin_ban", "admin_restrict"]
const PEER_VERBS := ["whisper", "trade", "follow", "invite_party", "add_friend", "ignore"]

var _pass: int = 0
var _fail: int = 0
var _tm: Node = null
var _pm: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("self_target_menu: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


func _has(actions: Array, id: String) -> bool:
	return actions.has(id)


## Grant a permission level through the manager's own cache (no public setter).
func _grant(player_id: String, level: int) -> void:
	if _pm == null:
		return
	var cache: Dictionary = _pm.get("_validation_cache")
	if cache == null:
		cache = {}
	cache[player_id] = {"time": Time.get_ticks_msec(), "level": level}
	_pm.set("_validation_cache", cache)


func _run() -> void:
	_tm = root.get_node_or_null("TargetingManager")
	_pm = root.get_node_or_null("PermissionManager")
	_check(_tm != null, "TargetingManager is live")
	_check(_pm != null, "PermissionManager is live")
	if _tm == null:
		return

	# --- 1. the ladder the registry really holds ---------------------------
	print("--- 1. the registered ladder ---")
	var registry: Dictionary = _tm.get("_actions")
	var ban = registry.get("admin_ban", null) if registry != null else null
	var mute = registry.get("mod_mute", null) if registry != null else null
	var whisper = registry.get("whisper", null) if registry != null else null
	_check(ban != null and int(ban.min_permission_level) == 100,
		"`admin_ban` is registered at level 100 (got %s)" % (str(ban.min_permission_level) if ban != null else "<none>"))
	_check(mute != null and int(mute.min_permission_level) == 50,
		"`mod_mute` is registered at level 50 (got %s)" % (str(mute.min_permission_level) if mute != null else "<none>"))
	_check(whisper != null and int(whisper.min_permission_level) == 0,
		"`whisper` needs no role (got %s)" % (str(whisper.min_permission_level) if whisper != null else "<none>"))

	# The two probe bodies, registered as the player schema.
	_tm.set("_local_player_id", HERO_ID)
	_tm.register_targetable(HERO_ID, "player")
	_tm.register_targetable(OTHER_ID, "player")
	await process_frame

	# --- 2. the hero's OWN body ---------------------------------------------
	# Level 100 is the worst case: an offline host holds ADMIN, so only the
	# SELF rule can keep the moderation verbs off the reader's own menu.
	print("--- 2. the hero's own menu (host holds ADMIN) ---")
	_grant(HERO_ID, 100)
	var self_actions: Array = Array(_tm.get_available_actions_for(HERO_ID))
	print("  own actions: %s" % str(self_actions))
	var self_leaks: Array = []
	for id in MODERATION:
		if _has(self_actions, id):
			self_leaks.append(id)
	_check(self_leaks.is_empty(),
		"no moderation or admin verb is offered on your own body (leaked=%s)" % str(self_leaks))
	var peer_leaks: Array = []
	for id in PEER_VERBS:
		if _has(self_actions, id):
			peer_leaks.append(id)
	_check(peer_leaks.is_empty(),
		"no verb that needs a SECOND body is offered on yourself (leaked=%s)" % str(peer_leaks))
	_check(_tm.is_self_target(HERO_ID), "the manager knows which body is yours")
	_check(not _tm.is_self_target(OTHER_ID), "another body is not yours")

	# --- 3. the same host, another body: the role still works ---------------
	print("--- 3. the same host on ANOTHER body ---")
	var other_actions: Array = Array(_tm.get_available_actions_for(OTHER_ID))
	print("  other actions: %s" % str(other_actions))
	_check(_has(other_actions, "admin_ban") and _has(other_actions, "mod_mute"),
		"a level-100 reader still gets the moderation verbs on another body")
	_check(_has(other_actions, "whisper"), "and the ordinary social verbs")

	# --- 4. a plain player on another body ----------------------------------
	print("--- 4. a plain player on another body ---")
	_grant(HERO_ID, 0)
	var plain: Array = Array(_tm.get_available_actions_for(OTHER_ID))
	print("  plain actions: %s" % str(plain))
	_check(not _has(plain, "admin_ban") and not _has(plain, "mod_kick"),
		"a level-0 reader is offered no moderation verb")
	_check(_has(plain, "whisper"), "a level-0 reader is still offered the social verbs")

	# --- 5. the DOOR refuses by name ---------------------------------------
	print("--- 5. the door's refusal names the permission ---")
	var denied: Dictionary = _tm.execute_action_on("admin_ban", OTHER_ID, HERO_ID)
	var denied_words: String = str(denied.get("message", ""))
	print("  refusal: %s" % denied_words)
	_check(not bool(denied.get("success", true)), "a level-0 reader cannot ban anyone")
	_check(denied_words.contains("Ban Player") and denied_words.contains("100"),
		"the refusal names the action and the level it needs")
	_check(str(denied.get("code", "")) == "INSUFFICIENT_PERMS",
		"the refusal carries a stable code (%s)" % str(denied.get("code", "")))

	# --- 6. the same verb on YOURSELF is refused at the door ----------------
	print("--- 6. the same verb on yourself ---")
	_grant(HERO_ID, 100)
	var self_hit: Dictionary = _tm.execute_action_on("admin_ban", HERO_ID, HERO_ID)
	var self_words: String = str(self_hit.get("message", ""))
	print("  refusal: %s" % self_words)
	_check(not bool(self_hit.get("success", true)), "even a host cannot ban their own body")
	_check(self_words.contains("yourself"), "the refusal says it is about yourself")
	_check(str(self_hit.get("code", "")) == "self_target",
		"the refusal carries its own code (%s)" % str(self_hit.get("code", "")))

	# --- 7. the TOOLTIP reads the one door ---------------------------------
	# The frame's panel: the chips must not contain a verb the door refuses.
	print("--- 7. the tooltip's chips ---")
	var tip = TooltipLib.new()
	root.add_child(tip)
	await process_frame
	await process_frame
	tip.set("_current_target_id", HERO_ID)
	tip._update_action_buttons_from_schema("player")
	await process_frame
	var chip_texts: Array = []
	for btn in tip.get("_action_buttons"):
		chip_texts.append(str(btn.text))
	print("  own chips: %s" % str(chip_texts))
	var chip_leaks: Array = []
	for words in chip_texts:
		for banned in ["Ban Player", "Mute Player", "Kick Player", "Look Up Player",
				"Restrict Player", "Report Player"]:
			if str(words).contains(banned):
				chip_leaks.append(str(words))
	_check(chip_leaks.is_empty(),
		"the hero's own tooltip draws no moderation chip (leaked=%s)" % str(chip_leaks))

	# The other body, as a host, still gets them -- and the panel stays a panel.
	tip.set("_current_target_id", OTHER_ID)
	tip._update_action_buttons_from_schema("player")
	await process_frame
	var other_chips: Array = []
	for btn in tip.get("_action_buttons"):
		other_chips.append(str(btn.text))
	print("  other chips: %s" % str(other_chips))
	_check(other_chips.size() >= 6 and other_chips.any(func(t): return str(t).contains("Ban Player")),
		"a host's tooltip on another body still offers the moderation chips (%d chips)" % other_chips.size())

	# --- 8. the panel is a PANEL, not a slab over the world ----------------
	# Twelve 90 px chips in one HBox are ~1080 px wide and a PanelContainer
	# sizes to its content, which is how the frame's "full-screen black panel"
	# was drawn. The chips wrap in a two-column grid inside the authored width.
	print("--- 8. the tooltip's layout ---")
	var grid = tip.get("_actions_container")
	_check(grid is GridContainer, "the chip container is a GridContainer (%s)" % str(grid))
	_check(grid != null and int(grid.columns) == 2,
		"the chips wrap in two columns (columns=%s)" % (str(grid.columns) if grid != null else "?"))
	var panel: Control = tip.get("_panel")
	var authored: float = 0.0
	if panel != null:
		authored = abs(panel.offset_right - panel.offset_left)
	_check(panel != null and authored <= 320.0,
		"the panel keeps its authored width (%.0f px)" % authored)
	_check(other_chips.size() <= 2 * 6,
		"and no more than two chips per row (%d chips, %d rows)" % [
			other_chips.size(), int(ceil(float(other_chips.size()) / 2.0))])
	_check(not tip.has_method("_requires_permission"),
		"the disabled permission branch and its wrong id list are gone")

	tip.queue_free()
	if _tm.has_method("unregister_targetable"):
		_tm.unregister_targetable(HERO_ID)
		_tm.unregister_targetable(OTHER_ID)
