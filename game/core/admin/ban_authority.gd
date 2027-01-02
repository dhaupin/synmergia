## BanAuthority - who may ban, and on what terms (T162-SYN-8KHHK).
##
## A ban is a privileged action, so it wears the SAME layered gate as the
## ward gates (WardGateService): every leg must hold and a missing leg is a
## refusal, never a default-allow.
##
##   1. the caller plays a GM-class character (CharacterData.is_gm_class --
##      the repo's one class-truth path, resolved server-side)
##   2. the caller's permission level meets the action's rung
##   3. the caller is not themselves banned (a banned GM cannot unban
##      themselves, nor anyone else)
##   4. the target is not the caller's own account (a self-unban is refused
##      even for an unbanned admin, so an account cannot lift its own ban by
##      promoting a second character)
##
## The three admin roles map onto the EXISTING level ladder -- no new rung,
## because a second ladder is the drift this repo keeps paying for:
##
##   admin  >= ADMIN_LEVEL (100)  permanent ban, temporary ban, unban
##   gm     >= MOD_LEVEL   ( 50)  temporary ban only
##   guide  >= VIP_LEVEL   ( 10)  a SHORT temporary ban, no unban
##
## Below guide there is no ban power at all.
##
## The pure decision is `refusal_for` (no tree, no autoloads) so every leg is
## testable in script mode; `refusal` resolves the four inputs from the live
## tree and calls it. A caller that reads only the level (the old
## `execute_command` gate) can still be a plain player with an admin level.
extends RefCounted

const ADMIN_RUNG: int = 100   # GameConfig.Security.ADMIN_LEVEL
const GM_RUNG: int = 50       # GameConfig.Security.MOD_LEVEL
const GUIDE_RUNG: int = 10    # GameConfig.Security.VIP_LEVEL

## The longest temporary ban a guide may hand out (1 hour).
const GUIDE_MAX_TEMP_SECONDS: int = 3600

const ACTION_PERMANENT_BAN: String = "ban"
const ACTION_TEMP_BAN: String = "temp_ban"
const ACTION_UNBAN: String = "unban"


## The role a permission level names, for reports and receipts.
static func role_for(level: int) -> String:
	if level >= ADMIN_RUNG:
		return "admin"
	if level >= GM_RUNG:
		return "gm"
	if level >= GUIDE_RUNG:
		return "guide"
	return "none"


## The rung an action needs, or -1 for an unknown action (always refused).
static func rung_for(action: String) -> int:
	match action:
		ACTION_PERMANENT_BAN:
			return ADMIN_RUNG
		ACTION_TEMP_BAN:
			# The guide rung IS the temp-ban rung; what separates guide from gm
			# is the DURATION ceiling below, not admission. Reading the rung as
			# GM here refused a guide outright (leg 9 caught it).
			return GUIDE_RUNG
		ACTION_UNBAN:
			return ADMIN_RUNG
	return -1


## The longest temporary ban this level may issue (0 = no temp ban at all).
static func max_temp_seconds(level: int) -> int:
	if level >= GM_RUNG:
		return -1   # unbounded
	if level >= GUIDE_RUNG:
		return GUIDE_MAX_TEMP_SECONDS
	return 0


## THE LAW. "" admits; anything else is the refusal a door shows.
static func refusal_for(
		action: String,
		level: int,
		is_gm_class: bool,
		caller_banned: bool,
		same_account: bool,
		duration_seconds: int = -1
) -> String:
	var rung := rung_for(action)
	if rung < 0:
		return "unknown ban action '%s'" % action
	# Leg 1: the class key. An admin level on a non-GM character is not staff.
	if not is_gm_class:
		return "only a GM-class character may %s" % action
	# Leg 3: a ban outranks its holder's badge.
	if caller_banned:
		return "a banned character may not %s (ask another administrator)" % action
	# Leg 2: the rung.
	if level < rung:
		return "%s needs the %s role (level %d); caller is %s (level %d)" % [
			action, role_for(rung), rung, role_for(level), level
		]
	# Leg 4: nobody lifts or places a ban on their own account.
	if same_account:
		return "you may not %s your own account" % action
	# The guide's ceiling: a short temp ban, never a permanent one.
	if action == ACTION_TEMP_BAN:
		var ceiling := max_temp_seconds(level)
		if ceiling == 0:
			return "%s needs the %s role (level %d)" % [action, role_for(rung), rung]
		if ceiling > 0 and duration_seconds > ceiling:
			return "a %s may not ban for longer than %d seconds" % [role_for(level), ceiling]
	if action == ACTION_PERMANENT_BAN and level < ADMIN_RUNG:
		return "%s needs the admin role (level %d)" % [action, ADMIN_RUNG]
	return ""


## The four inputs, resolved from the live tree. A missing service resolves to
## the REFUSING value (unknown caller = no level, no class truth, and the
## ledger treated as unavailable), so a broken boot cannot grant ban power.
static func refusal(caller_id: String, action: String, target_id: String, duration_seconds: int = -1) -> String:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null:
		return "no scene tree to resolve the caller"
	var root := loop.root
	if caller_id == "":
		return "no caller"

	# The rung comes from PermissionManager -- the SAME source the command
	# dispatcher gates on -- not from the live roster row. A roster read
	# answers 0 for an administrator whose body is not spawned (a console
	# session, a headless server, an admin acting from the account book),
	# so a real GM could not ban from anywhere but a spawned body. The
	# role -> level map this reads is GameConfig.Security: ADMIN 100,
	# GM 50, GUIDE (VIP) 10, PLAYER 0.
	var level := 0
	var perms = root.get_node_or_null(NodePath("PermissionManager"))
	if perms != null and perms.has_method("get_player_level"):
		level = int(perms.call("get_player_level", caller_id))

	var acct = root.get_node_or_null(NodePath("AccountService"))
	var caller_account := ""
	var target_account := ""
	if acct != null and acct.has_method("get_account_by_character"):
		var a: Variant = acct.call("get_account_by_character", caller_id)
		if a is Dictionary:
			caller_account = str((a as Dictionary).get("id", ""))
		var t: Variant = acct.call("get_account_by_character", target_id)
		if t is Dictionary:
			target_account = str((t as Dictionary).get("id", ""))

	var is_gm := false
	if acct != null and acct.has_method("get_character"):
		var cd: Variant = acct.call("get_character", caller_id)
		if cd is Dictionary:
			var cls := str((cd as Dictionary).get("class_id", ""))
			var cds = root.get_node_or_null(NodePath("DataService"))
			if cds != null and cds.has_method("get_character_class") and cls != "":
				var c: Variant = cds.call("get_character_class", cls)
				if c != null:
					is_gm = int(c.get("role")) == 0

	var fw = root.get_node_or_null(NodePath("AppFirewall"))
	var caller_banned := false
	if fw != null and fw.has_method("is_banned"):
		caller_banned = bool(fw.call("is_banned", caller_id))

	var same := caller_account != "" and caller_account == target_account
	return refusal_for(action, level, is_gm, caller_banned, same, duration_seconds)
