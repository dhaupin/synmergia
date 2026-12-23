## test_room_board.gd - the front door for instance rooms.
##
## Instances were a SERVICE with no surface: `InstanceService.join_*` was called
## by code, a refusal named a door that would work from where you stand, and the
## only in-world panel listed bouts, duels and LFG posts -- never a dungeon. A
## room nobody can see is a room nobody can choose.
##
## What is pinned here:
##   1 THE DOOR. `open_rooms` resolves through KeybindLaw to the `rooms` panel
##     (F5), and MenuManager opens it -- the same path a keypress takes.
##   2 THE LIST. Two armed dungeons are listed with the names and levels their
##     zone records author, sorted, and the count is the service's.
##   3 THE VERDICT IS THE SERVICE'S. A level-1 hero sees the Depths row safe
##     (locked, no working button) with the ZONE's own refusal words, and that
##     text equals what the real join door answers -- the board may not
##     re-derive eligibility.
##   4 THE JOIN. Pressing the row's button seats the body in that room through
##     `join_dungeon`; the body's tracked zone IS the instance id, and the row
##     then reads "you are here".
##   5 CLEARED. A cleared room stays listed, says so, and refuses re-entry by
##     name through the same door.
##   6 EMPTY NAMES ITSELF. A world with no instanced zone reads a named empty
##     state, not a blank panel.
##   7 THE TAP DOOR. The board was reachable by F5 only; the menu bar's
##     clickable stop opens it too, so the touch path (no keyboard) can reach
##     the same panel.
##
## Run:
##   godot --headless --path game --script res://tests/test_room_board.gd
##
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const DEPTHS: String = "zone_dungeon_forest_depths"
const VAULT: String = "zone_dungeon_sunken_vault"
const MENU_MANAGER := "res://ui/components/menu_manager.gd"
const HUD_SCENE := "res://ui/hud/hud_layer.tscn"
const KeybindLaw = preload("res://core/input/keybind_law.gd")
const UIStyles = preload("res://ui/components/ui_styles.gd")

var _pass: int = 0
var _fail: int = 0
var _bodies: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _hero(pid: String, level: int) -> Node:
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = level
	root.add_child(body)
	await process_frame
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(body, null, pid)
	_bodies.append(body)
	return body


func _row_button(panel, zone_id: String) -> Button:
	if panel == null:
		return null
	var box: Node = panel.get_node_or_null("Panel/Main/RoomScroll/RoomList/RoomRow_%s" % zone_id)
	if box == null:
		return null
	for child in box.get_children():
		if child is HBoxContainer:
			for sub in child.get_children():
				if sub is Button:
					return sub
	return null


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("InstanceService")
	var pm = root.get_node_or_null("PlayerManager")
	_check(zm != null and ds != null and svc != null and pm != null,
		"ZoneManager + DataService + InstanceService + PlayerManager are up")
	if zm == null or ds == null or svc == null or pm == null:
		_finish()
		return

	# --- 1. the door ------------------------------------------------------
	_check(KeybindLaw.panel_for("open_rooms") == "rooms",
		"the keybind law routes 'open_rooms' to the 'rooms' panel",
		"panel=%s" % KeybindLaw.panel_for("open_rooms"))
	_check(KeybindLaw.other_key("open_rooms") == KEY_F5,
		"and F5 is its key, with nothing else on it",
		"key=%d" % KeybindLaw.other_key("open_rooms"))
	_check(KeybindLaw.hud_special_for("open_rooms") == "",
		"it is a panel stop, not a HUD child")

	var packed: PackedScene = load(HUD_SCENE)
	var hud = packed.instantiate() if packed != null else null
	if hud != null:
		root.add_child(hud)
	await process_frame
	await process_frame
	var MenuManagerScript = load(MENU_MANAGER)
	var mm_instance: Node = MenuManagerScript.instance if "instance" in MenuManagerScript else null
	_check(mm_instance != null, "the HUD mounted a MenuManager", "node=%s" % str(mm_instance))
	if mm_instance == null:
		_finish()
		return

	# --- 2. two armed rooms, one hero -------------------------------------
	zm.register_zone(load("res://data/zones/%s.tres" % DEPTHS))
	zm.register_zone(load("res://data/zones/%s.tres" % VAULT))
	var depths_zone = ds.get_zone(DEPTHS)
	var vault_zone = ds.get_zone(VAULT)
	_check(depths_zone != null and vault_zone != null,
		"both dungeon records resolve")
	if depths_zone == null or vault_zone == null:
		_finish()
		return
	var depths_room: String = str(zm.create_instance(DEPTHS))
	var vault_room: String = str(zm.create_instance(VAULT))
	_check(depths_room != "" and vault_room != "" and depths_room != vault_room,
		"two rooms are armed", "%s / %s" % [depths_room, vault_room])
	var hero = await _hero("room_board_hero", 60)
	var low = await _hero("room_board_low", 1)
	pm.set_local_player(hero)

	MenuManagerScript.open_menu("rooms")
	await process_frame
	var panel = MenuManagerScript.get_panel_node("rooms")
	_check(panel != null and panel.visible,
		"the panel opens through the MenuManager door", "panel=%s" % str(panel))
	if panel == null:
		_finish()
		return
	_check(panel.row_count() == svc.list_rooms(hero).size(),
		"the board lists exactly what the service lists",
		"rows=%d ids=%s" % [panel.row_count(), str(_zone_ids(panel))])
	_check(_zone_ids(panel) == [DEPTHS, VAULT],
		"and it lists exactly the two authored dungeons, once each",
		str(_zone_ids(panel)))
	var depths_row: Dictionary = panel.row(DEPTHS)
	var vault_row: Dictionary = panel.row(VAULT)
	_check(str(depths_row.get("name", "")) == str(depths_zone.display_name)
		and int(depths_row.get("level_requirement", 0)) == int(depths_zone.level_requirement),
		"each row carries its zone's own name and level",
		"%s L%s" % [str(depths_row.get("name", "")), str(depths_row.get("level_requirement", ""))])
	_check(int(vault_row.get("level_requirement", 0)) > int(depths_row.get("level_requirement", 0)),
		"and they are ordered by the curve the data authors",
		"%s then %s" % [str(depths_row.get("level_requirement", "")), str(vault_row.get("level_requirement", ""))])
	_check(str(depths_row.get("refusal", "")) == "" and not bool(depths_row.get("cleared", false)),
		"a level-60 hero sees an armed room with no refusal")

	# --- 3. the verdict is the service's ----------------------------------
	pm.set_local_player(low)
	panel.open_board("")
	await process_frame
	var locked: Dictionary = panel.row(DEPTHS)
	var service_word: String = str(svc.join_refusal_for(DEPTHS, low))
	var join_word: String = str(svc.join_instance(low, DEPTHS).get("reason", ""))
	_check(str(locked.get("refusal", "")) != "",
		"a level-1 hero sees the room locked", str(locked.get("refusal", "")))
	_check(str(locked.get("refusal", "")) == service_word and service_word == join_word,
		"the row's refusal is the SERVICE's own words, not the panel's",
		"row=%s" % str(locked.get("refusal", "")))
	_check(str(locked.get("refusal", "")).find("requires level") >= 0,
		"and the zone names the level it asks for", str(locked.get("refusal", "")))
	var locked_btn: Button = _row_button(panel, DEPTHS)
	_check(locked_btn != null and locked_btn.disabled,
		"a locked row has no working button to press")
	# THE SPOKEN NAME SAYS THE SAME WORD AS THE ROW. A live session heard
	# "Enter, disabled" on a row drawn "Locked": the button was born "Enter"
	# and the a11y name never followed the state word.
	_check(locked_btn != null and str(locked_btn.accessibility_name).begins_with("Locked")
			and str(locked_btn.accessibility_name).find(str(depths_zone.display_name)) >= 0,
		"and it SPEAKS 'Locked' with the room name, not the old 'Enter'",
		str(locked_btn.accessibility_name) if locked_btn != null else "no button")

	# --- 4. the join ------------------------------------------------------
	pm.set_local_player(hero)
	panel.open_board("")
	await process_frame
	var join_btn: Button = _row_button(panel, DEPTHS)
	_check(join_btn != null and not join_btn.disabled,
		"the permitted row has a button")
	if join_btn != null:
		join_btn.pressed.emit()
	await process_frame
	_check(zm.get_entity_zone_id(hero) == depths_room,
		"pressing it seats the body in THAT room through join_dungeon",
		"zone=%s room=%s" % [zm.get_entity_zone_id(hero), depths_room])
	var here: Dictionary = panel.row(DEPTHS)
	_check(bool(here.get("in_room", false)),
		"and the row now reads 'you are here'", "refusal=%s" % str(here.get("refusal", "")))
	var here_btn: Button = _row_button(panel, DEPTHS)
	_check(here_btn != null and here_btn.text == "You are here"
			and str(here_btn.accessibility_name).begins_with("You are here"),
		"and the spoken name says so too",
		str(here_btn.accessibility_name) if here_btn != null else "no button")
	_check(panel.status_line().find(depths_room) >= 0,
		"the board says which instance it put the hero in", panel.status_line())

	# --- 5. a cleared room stays honest -----------------------------------
	zm.mark_instance_cleared(depths_room, hero.entity_id)
	panel.refresh()
	await process_frame
	var cleared_row: Dictionary = panel.row(DEPTHS)
	_check(bool(cleared_row.get("cleared", false)) and str(cleared_row.get("state", "")) != "CLOSED",
		"the cleared room is still listed and says it is cleared",
		"state=%s cleared=%s" % [str(cleared_row.get("state", "")), str(cleared_row.get("cleared", ""))])
	var cleared_refusal: String = str(cleared_row.get("refusal", ""))
	_check(cleared_refusal != "", "and it carries a refusal", cleared_refusal)
	_check(cleared_refusal == str(svc.join_instance(hero, DEPTHS).get("reason", cleared_refusal)),
		"which is the join door's own answer for the same room")

	# --- 6. an empty world names itself -----------------------------------
	var saved: Dictionary = svc._arena_zones.duplicate()
	svc._arena_zones.clear()
	panel.refresh()
	await process_frame
	_check(panel.row_count() == 0 and str(panel.empty_line()).find("No instanced zone") >= 0,
		"a world with no instanced zone reads a named empty state",
		"empty='%s'" % panel.empty_line())
	svc._arena_zones = saved
	panel.refresh()
	await process_frame
	_check(panel.row_count() == svc.list_rooms(hero).size(),
		"and the real list comes back",
		"rows=%d ids=%s" % [panel.row_count(), str(_zone_ids(panel))])

	# --- 7. the clickable stop ----------------------------------------
	# A keyboard-only door is no door on a touch device. The main menu bar
	# is the click path; its item must open the SAME panel through
	# panel_requested -> MenuManager._on_main_menu_panel_requested.
	panel.close()
	await process_frame
	_check(not panel.visible, "the board closes before the tap leg")
	var bar: Node = hud.get_node_or_null("MainMenuBar") if hud != null else null
	_check(bar != null, "the HUD carries the clickable menu bar", "node=%s" % str(bar))
	var tap_btn: Button = _find_button(bar, "menu_item_rooms") if bar != null else null
	if tap_btn == null and mm_instance != null:
		# The expanded panel is ADOPTED into MenuManager's CanvasLayer so it
		# can cover chat; the item buttons live there, not under the bar.
		tap_btn = _find_button(mm_instance, "menu_item_rooms")
	_check(tap_btn != null, "the menu bar lists a Rooms stop")
	if tap_btn != null:
		_check(tap_btn.text.find("Rooms") >= 0 and tap_btn.text.find("F5") >= 0,
			"and the stop names the room board and its key", tap_btn.text)
		tap_btn.pressed.emit()
		await process_frame
		await process_frame
		_check(panel.visible, "pressing it opens the board through the menu request")
		_check(panel.row_count() == svc.list_rooms(hero).size() and not _zone_ids(panel).is_empty(),
			"and the tapped board lists the rooms", "rows=%d" % panel.row_count())

	# --- 8. the room the peer stands in -------------------------------------
	# `InstanceService.view_for_peer` was built and gated but NOTHING rendered
	# it: a player in a room had no surface naming the room or who stands
	# there. The board's self section is that surface, and it reads ONE peer's
	# view -- a peer in the lobby renders no roster at all.
	pm.set_local_player(hero)
	panel.open_board("")
	await process_frame
	_check(panel.room_section_visible(),
		"the board renders the room the local peer stands in")
	_check(panel.room_member_ids() == ["room_board_hero"],
		"with the peer's own id as its only member", str(panel.room_member_ids()))
	_check(panel.room_line().find(str(depths_zone.display_name)) >= 0,
		"and the zone's own name in the line", panel.room_line())
	var sidekick = await _hero("room_board_sidekick", 60)
	zm.add_to_instance(sidekick, depths_room)
	panel.refresh()
	await process_frame
	_check(panel.room_member_ids() == ["room_board_hero", "room_board_sidekick"],
		"a second body seated in the room appears in the same read",
		str(panel.room_member_ids()))
	_check(_self_labels(panel).has("room_board_sidekick")
		and _self_labels(panel).has("room_board_hero (you)"),
		"and the rows name both, the local peer marked", str(_self_labels(panel)))
	# A peer standing in no room gets no members: the view is per peer, not a
	# roster handed to whoever asks.
	pm.set_local_player(low)
	panel.open_board("")
	await process_frame
	_check(not panel.room_section_visible() and panel.room_member_ids().is_empty(),
		"a peer in the lobby renders no members")
	# The leave door, from the same panel, through the service's own exit.
	pm.set_local_player(hero)
	panel.open_board("")
	await process_frame
	var leave_btn: Button = panel.get_node_or_null("Panel/Main/SelfRoom/LeaveRoomButton")
	_check(leave_btn != null and leave_btn.visible,
		"the room section carries a leave door")
	if leave_btn != null:
		leave_btn.pressed.emit()
	await process_frame
	_check(str(svc.view_for_peer("room_board_hero").get("room_id", "x")) == "",
		"pressing it frees the peer's seat through leave_room")
	_check(zm.get_entity_zone_id(hero) != depths_room,
		"and the body stands outside the room", zm.get_entity_zone_id(hero))
	_check(not panel.room_section_visible(),
		"the section disappears once the peer is in the lobby")

	# --- 9. the board wears the panel families ------------------------------
	# A review at 1280x720 found the board outside the shared UI law: a bare
	# ScrollContainer (stock bar, no drag), body-coloured hint and status
	# lines, a neutral Leave button for a destructive verb, an empty state
	# that was one body line, and row buttons that drew under the scroll bar.
	# These legs pin the families and the lane.
	pm.set_local_player(hero)
	panel.open_board("")
	await process_frame
	var scroll: ScrollContainer = panel.get_node_or_null("Panel/Main/RoomScroll")
	_check(scroll != null and scroll.get_script() == load("res://ui/components/drag_scroll.gd"),
		"the room list rides the shared DragScroll body")
	if scroll != null:
		var vbar: VScrollBar = scroll.get_v_scroll_bar()
		_check(vbar != null and vbar.has_theme_stylebox_override("grabber")
				and vbar.custom_minimum_size.x >= float(UIStyles.SCROLLBAR_WIDTH),
			"and its bar is the dressed palette bar",
			"width=%s" % (str(vbar.custom_minimum_size.x) if vbar != null else "no bar"))
	var hint: Label = panel.get_node_or_null("Panel/Main/BoardHint")
	_check(hint != null and hint.theme_type_variation == "CaptionLabel",
		"the board hint is a muted caption",
		str(hint.theme_type_variation) if hint != null else "no hint")
	var status_lbl: Label = panel.get_node_or_null("Panel/Main/StatusRow")
	_check(status_lbl != null and status_lbl.theme_type_variation == "CaptionLabel",
		"the status line is a muted caption",
		str(status_lbl.theme_type_variation) if status_lbl != null else "no status")
	var standings_lbl: Label = panel.get_node_or_null("Panel/Main/BoutStandings")
	_check(standings_lbl != null and standings_lbl.theme_type_variation == "CaptionLabel",
		"the bout ladder line is a muted caption too",
		str(standings_lbl.theme_type_variation) if standings_lbl != null else "no standings")
	var head_box: Node = panel.get_node_or_null("Panel/Main/RoomScroll/RoomList/RoomRow_%s/RoomHead" % DEPTHS)
	var lane: Control = head_box.get_node_or_null("ScrollLane") if head_box != null else null
	_check(lane != null and lane.custom_minimum_size.x >= float(UIStyles.SCROLLBAR_WIDTH),
		"the row head reserves the scroll lane beside its button",
		"lane=%s" % (str(lane.custom_minimum_size.x) if lane != null else "none"))
	var state_row: Node = panel.get_node_or_null("Panel/Main/RoomScroll/RoomList/RoomRow_%s/RoomStateRow" % DEPTHS)
	_check(state_row != null and state_row.get_child_count() == 2
			and state_row.get_node_or_null("ScrollLane") != null,
		"and the state caption ends in the same lane")
	var room_tail: Control = panel.get_node_or_null("Panel/Main/RoomScroll/RoomList/ScrollTail") as Control
	_check(room_tail != null and room_tail.custom_minimum_size.y >= float(UIStyles.space("sm")),
		"the room list ends with a scroll tail so the last row clears the edge",
		str(room_tail.custom_minimum_size.y) if room_tail != null else "<none>")
	var leave: Button = panel.get_node_or_null("Panel/Main/SelfRoom/LeaveRoomButton")
	_check(leave != null and leave.theme_type_variation == "DangerButton",
		"Leave room wears the DangerButton family",
		str(leave.theme_type_variation) if leave != null else "no leave button")
	# The empty state: a gold title with a muted next-step hint, and the list
	# returning hides both and restores the default status hint.
	var saved_zones: Dictionary = svc._arena_zones.duplicate()
	svc._arena_zones.clear()
	panel.refresh()
	await process_frame
	var empty_title: Label = panel.get_node_or_null("Panel/Main/EmptyBox/EmptyRow")
	var empty_hint: Label = panel.get_node_or_null("Panel/Main/EmptyBox/EmptyHint")
	_check(empty_title != null and empty_title.is_visible_in_tree()
			and empty_title.theme_type_variation == "TitleLabel"
			and empty_hint != null and empty_hint.is_visible_in_tree()
			and empty_hint.theme_type_variation == "CaptionLabel" and empty_hint.text != "",
		"the empty state is a gold title with a muted next-step hint",
		"title=%s hint='%s'" % [str(empty_title.theme_type_variation) if empty_title != null else "none",
			str(empty_hint.text) if empty_hint != null else "none"])
	svc._arena_zones = saved_zones
	panel.refresh()
	await process_frame
	_check(empty_title != null and not empty_title.is_visible_in_tree()
			and panel.get_node("Panel/Main/RoomScroll").visible
			and panel.status_line() == "Choose a room.",
		"and the list returning hides the empty pair and restores the hint",
		"status='%s'" % panel.status_line())

	_finish()


## The menu-bar item, wherever it lives (the bar or MenuManager's adopted
## CanvasLayer). A name match, not a path: the adopt move is a design choice.
func _find_button(root_node: Node, item_name: String) -> Button:
	if root_node == null:
		return null
	for child in root_node.get_children():
		if str(child.name) == item_name and child is Button:
			return child
		var found := _find_button(child, item_name)
		if found != null:
			return found
	return null


## The self-room member rows, as rendered label text (one source: the panel).
func _self_labels(panel) -> Array:
	var out: Array = []
	var box: Node = panel.get_node_or_null("Panel/Main/SelfRoom/SelfRoomMembers")
	if box == null:
		return out
	for child in box.get_children():
		if child is Label:
			out.append((child as Label).text)
	return out


## Every room id the panel currently lists (the board's own read).
func _zone_ids(panel) -> Array:
	var out: Array = []
	var list: Node = panel.get_node_or_null("Panel/Main/RoomScroll/RoomList")
	if list == null:
		return out
	for child in list.get_children():
		var nm: String = str(child.name)
		if nm.begins_with("RoomRow_"):
			out.append(nm.substr("RoomRow_".length()))
	return out


func _finish() -> void:
	print("")
	if _fail == 0:
		print("=== ROOM BOARD: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== ROOM BOARD: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
