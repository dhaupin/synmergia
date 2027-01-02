## test_admin_rank.gd - the admin ladder: Admin > GM > Guide, three keys.
##
## The law this pins (core/admin/admin_rank.gd):
##   Guide  -- a logged-in GM-class BODY (role 0).
##   GM     -- that body AND the keyring's token mounts (the Skywarden).
##   Admin  -- that body, the keyring, AND an OWNER-level account.
##
## What it covers:
##   1. The ladder itself: order, labels, and `at_least` (a NONE demand passes).
##   2. `required_for_level`: PLAYER/MOD/ADMIN/OWNER -> NONE/GUIDE/GM/ADMIN,
##      and the level constants agree with PermissionManager.Level (the enum
##      claimed to "match GameConfig.Security" while OWNER had no constant).
##   3. The pure rule `rank_from_keys` in every combination, INCLUDING the two
##      failures that matter: no body is NONE at any account level, and a body
##      without the keyring mount is Guide even at OWNER.
##   4. The live rung through the REAL session book (GameManager ->
##      WardGateService) and the REAL mount ledger (RideService): a plain body
##      at OWNER is NONE, a GM body is keyed to GM at entry, an OWNER account
##      makes it Admin, and REVOKING the mount drops it back to Guide (the key
##      is live, not a flag -- that is the suspension the rung exists for).
##   5. The door law `AdminCommands.admit`: every command's level AND body rung,
##      with the top rung owning the server-level acts (shutdown,
##      invalidate_sessions), so an Admin-only power has a real door.
##   6. The consumer: the keyring's `opens` list names "admin_shell", the gate
##      resolves a DOOR by that list, and the admin toolbar asks
##      `can_enter(..., "admin_shell")` before it builds the dashboard -- the
##      gate had no caller in the game before this.
##
## Script mode: autoloads are resolved at runtime, the documented trap that
## makes a preload of those scripts fail to parse.
## Exit 0 = all pass.

extends SceneTree

const AdminRankScript = preload("res://core/admin/admin_rank.gd")
const CDS = preload("res://core/schemas/character_data.gd")
const GameConfigScript = preload("res://core/autoload/game_config.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("  AdminRank: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _ok(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  [PASS] %s %s" % [label, detail])
	else:
		_fail += 1
		print("  [FAIL] %s %s" % [label, detail])


func _cd(class_id: String, name: String) -> Resource:
	return CDS.new("human", class_id, name)


func _run() -> void:
	var R = AdminRankScript.Rank
	var Levels = GameConfigScript.Security

	# -- 1. The ladder ---------------------------------------------------
	_ok(AdminRankScript.label(R.GUIDE) == "Guide", "Guide is spelled Guide")
	_ok(AdminRankScript.label(R.GM) == "Game Master", "GM is spelled Game Master")
	_ok(AdminRankScript.label(R.ADMIN) == "Admin", "Admin is spelled Admin")
	_ok(AdminRankScript.label(999) == "none", "an unknown rank reads as none, never as a rung")
	_ok(int(R.ADMIN) > int(R.GM) and int(R.GM) > int(R.GUIDE) and int(R.GUIDE) > int(R.NONE),
		"the ladder climbs NONE < Guide < GM < Admin")
	_ok(AdminRankScript.at_least(R.GM, R.GUIDE), "a GM reaches a Guide demand")
	_ok(not AdminRankScript.at_least(R.GM, R.ADMIN), "a GM does not reach an Admin demand")
	_ok(AdminRankScript.at_least(R.NONE, R.NONE), "a NONE demand is satisfied by nobody (ungated)")

	# -- 2. Level -> rung, and the level constants -----------------------
	_ok(AdminRankScript.required_for_level(int(Levels.PLAYER_LEVEL)) == R.NONE, "PLAYER needs no body")
	_ok(AdminRankScript.required_for_level(int(Levels.MOD_LEVEL)) == R.GUIDE, "MOD needs a Guide")
	_ok(AdminRankScript.required_for_level(int(Levels.ADMIN_LEVEL)) == R.GM, "ADMIN needs a GM")
	_ok(AdminRankScript.required_for_level(int(Levels.OWNER_LEVEL)) == R.ADMIN, "OWNER needs an Admin")
	var pm = root.get_node_or_null("PermissionManager")
	if pm != null:
		var lv = pm.Level
		_ok(int(lv.PLAYER) == int(Levels.PLAYER_LEVEL) and int(lv.MOD) == int(Levels.MOD_LEVEL)
			and int(lv.ADMIN) == int(Levels.ADMIN_LEVEL) and int(lv.OWNER) == int(Levels.OWNER_LEVEL),
			"PermissionManager.Level matches GameConfig.Security (OWNER included)")
	else:
		_ok(false, "PermissionManager present (the level parity leg)")

	# -- 3. The pure rule, every combination -----------------------------
	var owner := int(Levels.OWNER_LEVEL)
	var player := int(Levels.PLAYER_LEVEL)
	_ok(AdminRankScript.rank_from_keys({}, owner) == R.NONE, "no keys at all is NONE")
	_ok(AdminRankScript.rank_from_keys({"role": true, "mounts": true, "items": true}, player) == R.GM,
		"the full keyring at a PLAYER account is a GM, not an Admin")
	_ok(AdminRankScript.rank_from_keys({"role": true, "mounts": true, "items": true}, owner) == R.ADMIN,
		"the full keyring at an OWNER account is an Admin")
	_ok(AdminRankScript.rank_from_keys({"role": false, "mounts": true, "items": true}, owner) == R.NONE,
		"an OWNER account without a GM-class body is NONE (the body is the first key)")
	_ok(AdminRankScript.rank_from_keys({"role": true, "mounts": false, "items": true}, owner) == R.GUIDE,
		"a body without the keyring mount is a Guide even at OWNER")
	_ok(AdminRankScript.rank_from_keys({"role": true, "mounts": true, "items": false}, owner) == R.GUIDE,
		"a missing token item keeps the rung at Guide")

	# -- 4. The live rung, through the real book and the real ledger -----
	var gate_svc = root.get_node_or_null("WardGateService")
	var rides = root.get_node_or_null("RideService")
	var ds = root.get_node_or_null("DataService")
	var gm = root.get_node_or_null("GameManager")
	_ok(gate_svc != null and rides != null and ds != null and gm != null,
		"the live seams are present (WardGateService, RideService, DataService, GameManager)")
	if gate_svc == null or rides == null or ds == null or gm == null:
		return
	var keyring = ds.get_gate("gate_warden_keys")
	_ok(keyring != null, "the keyring registry loads")
	if keyring == null:
		return

	gm.notify_player_entered_world("ar_plain", _cd("human_warrior", "Plain Owner"))
	gm.notify_player_entered_world("ar_gm", _cd("gm_human", "Warden"))
	_ok(AdminRankScript.of_player("ar_plain", owner) == R.NONE,
		"a normal body is NONE even at the OWNER level")
	_ok(AdminRankScript.of_player("ar_nobody", owner) == R.NONE, "an unknown rider is NONE")
	_ok(AdminRankScript.of_player("", owner) == R.NONE, "an empty rider id is NONE")

	# A GM-class body is keyed at entry (RideService grants the Skywarden to a
	# warden), so the live floor is GM and the Guide rung is what a revoked
	# keyring leaves.
	_ok(rides.owns_mount("ar_gm", "mount_gm_skywarden"),
		"a GM-class body is keyed with the Skywarden at entry")
	_ok(AdminRankScript.of_player("ar_gm", player) == R.GM,
		"body + Skywarden at a PLAYER account is a GM")
	_ok(AdminRankScript.of_player("ar_gm", owner) == R.ADMIN,
		"body + Skywarden at an OWNER account is an Admin")

	var guide_rank: int = R.GUIDE
	if rides.has_method("revoke_mount"):
		rides.revoke_mount("ar_gm", "mount_gm_skywarden")
		guide_rank = AdminRankScript.of_player("ar_gm", owner)
		_ok(guide_rank == R.GUIDE,
			"revoking the Skywarden drops an OWNER warden to Guide (the key is live)")
		rides.grant_mount("ar_gm", "mount_gm_skywarden")
		_ok(AdminRankScript.of_player("ar_gm", player) == R.GM,
			"granting the Skywarden back restores the GM rung")
	else:
		_ok(false, "RideService.revoke_mount exists (the suspension leg)")

	# -- 5. The door law: both keys, in one place ------------------------
	var cmds = root.get_node_or_null("AdminCommands")
	_ok(cmds != null, "AdminCommands present (the door law)")
	if cmds == null:
		return
	var unknown: Dictionary = cmds.admit("no_such_command", owner, R.ADMIN)
	_ok(not bool(unknown.get("ok", true)) and str(unknown.get("reason", "")) == "unknown",
		"an unknown command is refused by name")
	var low_level: Dictionary = cmds.admit("ban", player, R.ADMIN)
	_ok(not bool(low_level.get("ok", true)) and str(low_level.get("reason", "")) == "level",
		"/ban at a PLAYER level is refused on the level key (a body cannot outrank the account)")
	var mod_no_body: Dictionary = cmds.admit("ban", int(Levels.MOD_LEVEL), R.NONE)
	_ok(not bool(mod_no_body.get("ok", true)) and str(mod_no_body.get("reason", "")) == "no_admin_body",
		"/ban at MOD with no GM-class body is refused on the body key")
	_ok(bool(cmds.admit("ban", int(Levels.MOD_LEVEL), R.GUIDE).get("ok", false)),
		"/ban at MOD with a Guide body is admitted")
	var admin_guide: Dictionary = cmds.admit("godmode", int(Levels.ADMIN_LEVEL), guide_rank)
	_ok(not bool(admin_guide.get("ok", true)) and str(admin_guide.get("reason", "")) == "no_admin_body",
		"/godmode at ADMIN with a revoked (Guide) keyring is refused (it needs a Game Master)")
	_ok(bool(cmds.admit("godmode", int(Levels.ADMIN_LEVEL), R.GM).get("ok", false)),
		"/godmode at ADMIN with a GM body is admitted")
	_ok(bool(cmds.admit("teleport", int(Levels.MOD_LEVEL), R.GUIDE).get("ok", false)),
		"/teleport is a Guide power (moderation reach), so a revoked warden keeps it")
	var owner_gm: Dictionary = cmds.admit("shutdown", owner, R.GM)
	_ok(not bool(owner_gm.get("ok", true)) and str(owner_gm.get("reason", "")) == "no_admin_body",
		"/shutdown at OWNER with a GM body is refused (the top rung owns the server acts)")
	_ok(bool(cmds.admit("shutdown", owner, R.ADMIN).get("ok", false)),
		"/shutdown at OWNER with an Admin body is admitted")
	_ok(bool(cmds.admit("invalidate_sessions", owner, R.ADMIN).get("ok", false)),
		"/invalidate_sessions is an Admin act, not a GM one")

	# -- 6. The keyring finally has a consumer ---------------------------
	_ok(keyring.opens.has("admin_shell"), "the keyring names the admin_shell door")
	_ok(not gate_svc.can_enter("ar_plain", "admin_shell"),
		"the admin_shell is sealed for a normal body")
	_ok(gate_svc.can_enter("ar_gm", "admin_shell"),
		"the admin_shell opens for a GM-class body holding the Skywarden")
	_ok(not gate_svc.can_enter("ar_gm", "no_such_door"),
		"a door no gate opens is closed, never defaulted open")
	var src := FileAccess.get_file_as_string("res://ui/admin/admin_toolbar.gd")
	_ok(src.contains("can_enter(admin_id, \"admin_shell\")"),
		"the admin toolbar asks the keyring before it builds the dashboard")
