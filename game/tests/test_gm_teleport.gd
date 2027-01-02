## test_gm_teleport.gd -- the GM door: a Game Master character is an admin,
## and the admin teleport command works through the chat command router.
##
## Measured before this round: chat_ui.gd called PermissionManager.is_gm(local)
## on every boot and hit "Nonexistent function 'is_gm'" (the SCRIPT ERROR on
## every boot), and there was no way for a GM character to run /tp because
## SecurityService always answered PLAYER_LEVEL. The law now:
##   G1  a plain (non-GM) character is not GM, not admin, and gets PLAYER level;
##   G2  a Role.GM character (the class record is the one truth) is GM and
##       carries ADMIN level through PermissionManager (cleared cache re-reads);
##   G3  ChatService /tp <x> <y> <z> and /teleport <x> <y> <z> move a GM body
##       through the ONE AdminCommands teleport handler and report the move;
##   G4  a plain character is refused by /tp and its body does not move;
##   G5  the account book's saved character row is a GM source too (a GM class
##       stored on the character answers true; a warrior false).
## Run: godot --headless --path . --script res://tests/test_gm_teleport.gd
extends SceneTree

class FakeBody extends Node3D:
	var entity_id: String = ""
	var display_name: String = ""
	var character_class: String = "human_warrior"

var _pass: int = 0
var _fail: int = 0

func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("  PASS " + label + (" (" + detail + ")" if detail != "" else ""))
	else:
		_fail += 1
		print("  FAIL " + label + (" (" + detail + ")" if detail != "" else ""))

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var pm: Node = root.get_node_or_null("PermissionManager")
	var pmgr: Node = root.get_node_or_null("PlayerManager")
	var gm: Node = root.get_node_or_null("GameManager")
	var es: Node = root.get_node_or_null("EntityService")
	var cs: Node = root.get_node_or_null("ChatService")
	var acc: Node = root.get_node_or_null("AccountService")
	var ns: Node = root.get_node_or_null("NotificationService")
	var CD = load("res://core/schemas/character_data.gd")
	if pm == null or pmgr == null or gm == null or es == null or cs == null or acc == null or ns == null:
		print("test_gm_teleport: required autoloads missing")
		quit(1)
		return

	var gm_body := FakeBody.new()
	gm_body.entity_id = "gm_test_body"
	gm_body.display_name = "Warden"
	gm_body.character_class = "gm_human"
	var plain_body := FakeBody.new()
	plain_body.entity_id = "plain_test_body"
	plain_body.display_name = "Hero"
	plain_body.character_class = "human_warrior"
	root.add_child(gm_body)
	root.add_child(plain_body)
	es._entities["gm_test_body"] = gm_body
	es._entities["plain_test_body"] = plain_body
	var saved_local = pmgr.local_player
	var saved_selected = gm.selected_character_data
	var fired: Array = []
	var on_note := func(pid, n):
		if str(pid) == "gm_test_body" or str(pid) == "plain_test_body":
			fired.append(str(n.get("message", "")) if n is Dictionary else str(n))
	ns.notification_sent.connect(on_note)

	var cd_gm = CD.new("human", "gm_human", "Warden")
	var cd_plain = CD.new("human", "human_warrior", "Hero")
	# The session book is the BODY key (AdminRank reads it through
	# WardGateService). A live join fills it; this harness must too, or the
	# door refuses every caller for having no privileged body at all.
	gm.notify_player_entered_world("gm_test_body", cd_gm)
	gm.notify_player_entered_world("plain_test_body", cd_plain)

	# --- G1: a plain character is nobody ------------------------------------
	pmgr.local_player = plain_body
	gm.selected_character_data = cd_plain
	pm._validation_cache.clear()
	_check("G1 plain character is not GM", not pm.is_gm("plain_test_body"))
	_check("G1 plain character is not admin", not pm.is_admin("plain_test_body"))
	_check("G1 plain character level is PLAYER", int(pm.get_player_level("plain_test_body")) == 0,
		"level=%d" % int(pm.get_player_level("plain_test_body")))

	# --- G2: a GM class is GM and admin -------------------------------------
	pmgr.local_player = gm_body
	gm.selected_character_data = cd_gm
	pm._validation_cache.clear()
	_check("G2 GM class is GM (selected character)", pm.is_gm("gm_test_body"))
	_check("G2 GM class carries ADMIN level", int(pm.get_player_level("gm_test_body")) >= 100,
		"level=%d" % int(pm.get_player_level("gm_test_body")))
	_check("G2 GM class passes is_admin", pm.is_admin("gm_test_body"))
	_check("G2 GM class is not OWNER", not pm.is_owner("gm_test_body"))

	# --- G3: /tp and /teleport move the GM body ------------------------------
	fired.clear()
	var handled_tp: bool = cs._handle_command("gm_test_body", 0, "tp 12.5 34.0 -7.0", "")
	await process_frame
	_check("G3 /tp is handled by ChatService", handled_tp)
	_check("G3 /tp moved the GM body to the coordinates",
		gm_body.global_position.is_equal_approx(Vector3(12.5, 34.0, -7.0)),
		str(gm_body.global_position))
	var said_tp := false
	for line in fired:
		if line.find("Teleported") != -1:
			said_tp = true
	_check("G3 /tp reports the teleport to the caller", said_tp, str(fired))
	fired.clear()
	var handled_alias: bool = cs._handle_command("gm_test_body", 0, "teleport 3.0 -4.0 5.5", "")
	await process_frame
	_check("G3 /teleport alias is handled", handled_alias)
	_check("G3 /teleport moved the GM body",
		gm_body.global_position.is_equal_approx(Vector3(3.0, -4.0, 5.5)),
		str(gm_body.global_position))

	# --- G4: a plain player is refused and does not move ---------------------
	pmgr.local_player = plain_body
	gm.selected_character_data = cd_plain
	pm._validation_cache.clear()
	fired.clear()
	plain_body.global_position = Vector3(1.0, 2.0, 3.0)
	var handled_plain: bool = cs._handle_command("plain_test_body", 0, "tp 50 60 70", "")
	await process_frame
	_check("G4 /tp for a plain player is handled as a refusal", handled_plain)
	_check("G4 plain body did not move", plain_body.global_position.is_equal_approx(Vector3(1.0, 2.0, 3.0)),
		str(plain_body.global_position))
	var refused := false
	for line in fired:
		if line.find("Admin permission required") != -1:
			refused = true
	_check("G4 plain player is told admin permission is required", refused, str(fired))

	# --- G5: the account book's saved row is a GM source ---------------------
	acc._characters["gm_book_char"] = {"class_id": "gm_human", "account_id": "x"}
	acc._characters["plain_book_char"] = {"class_id": "human_warrior", "account_id": "x"}
	_check("G5 saved GM-class row reads as GM", pm.is_gm("gm_book_char"))
	_check("G5 saved warrior row is not GM", not pm.is_gm("plain_book_char"))
	_check("G5 unknown id is not GM", not pm.is_gm("nobody_at_all"))
	acc._characters.erase("gm_book_char")
	acc._characters.erase("plain_book_char")

	ns.notification_sent.disconnect(on_note)
	pmgr.local_player = saved_local
	gm.selected_character_data = saved_selected
	es._entities.erase("gm_test_body")
	es._entities.erase("plain_test_body")
	gm_body.queue_free()
	plain_body.queue_free()
	pm._validation_cache.clear()
	print("test_gm_teleport: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
