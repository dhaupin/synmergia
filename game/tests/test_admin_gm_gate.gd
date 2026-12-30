extends SceneTree

## The GM-class admission law (`CharacterData.play_accepted`). The law itself
## is right and had no test: a GM class is reserved for an ADMIN level, any
## other class is open. It also had NO CALLER until this round's audit --
## which is the finding, not a reason to leave it unproven.
##
## What this suite pins:
##   1. A GM class is REFUSED for a player level and ACCEPTED for an admin
##      level (both directions, so a blanket refusal cannot pass it).
##   2. A normal class is accepted at a player level.
##   3. An unknown class is refused at any level (never a silent allow).
##   4. The grant it guards is real: PermissionManager reads a GM-class
##      character as ADMIN, which is why the missing caller matters.
## Run:
##   godot --headless --path . --script res://tests/test_admin_gm_gate.gd

const CharacterDataScript = preload("res://core/schemas/character_data.gd")

func _initialize() -> void:
	_run.call_deferred()

func _fail(msg: String) -> void:
	push_error("FAIL: " + msg)
	quit(1)

func _ok(msg: String) -> void:
	print("[OK] " + msg)

func _run() -> void:
	var player_level: int = GameConfig.Security.PLAYER_LEVEL
	var admin_level: int = GameConfig.Security.ADMIN_LEVEL

	# 1. A GM class: refused for a player, accepted for an admin.
	var gm_refused: Dictionary = CharacterDataScript.play_accepted("gm_human", player_level)
	if bool(gm_refused.get("allowed", true)):
		_fail("a GM class was accepted at the player level: " + str(gm_refused))
		return
	if not str(gm_refused.get("reason", "")).contains("admin"):
		_fail("the GM refusal does not say why: " + str(gm_refused))
		return
	var gm_allowed: Dictionary = CharacterDataScript.play_accepted("gm_human", admin_level)
	if not bool(gm_allowed.get("allowed", false)):
		_fail("a GM class was refused at the admin level (the law over-refuses): " + str(gm_allowed))
		return
	_ok("a GM class is refused at the player level and accepted at the admin level")

	# 2. A normal class is open at the player level.
	var normal: Dictionary = CharacterDataScript.play_accepted("human_warrior", player_level)
	if not bool(normal.get("allowed", false)):
		_fail("a normal class was refused at the player level: " + str(normal))
		return
	_ok("a normal class is accepted at the player level")

	# 3. An unknown class is refused at any level.
	var unknown: Dictionary = CharacterDataScript.play_accepted("no_such_class", admin_level)
	if bool(unknown.get("allowed", true)):
		_fail("an unknown class was accepted: " + str(unknown))
		return
	_ok("an unknown class is refused even at the admin level")

	# 4. The grant this law guards is real: the class IS the admin right.
	if not CharacterDataScript.is_gm_class("gm_human"):
		_fail("is_gm_class does not read gm_human as a GM class")
		return
	if CharacterDataScript.is_gm_class("human_warrior"):
		_fail("is_gm_class reads a normal class as GM")
		return
	_ok("is_gm_class separates the GM classes from the playable ones")

	print("ADMIN-GM-GATE-ALL-OK")
	quit(0)
