## RoomBoardUI - the front door for INSTANCE rooms (S12 item 3's missing half).
##
## Instances existed as a service only: `InstanceService.join_*` was called by
## code, a refusal named a door that would work, and the one in-world surface
## listed bouts, duels and LFG posts -- never the dungeons a player can enter.
## A room nobody can see is a room nobody can choose.
##
## This panel invents nothing. Every row is `InstanceService.list_rooms`, which
## is the service's own read (zone name, level, live room state, clear record,
## the join verdict worded by the zone's entry law). A press calls the same
## `join_dungeon`/`join_instance` door code calls; a locked row never calls it
## at all, and shows the service's refusal instead of a button that would fail.
##
## Opening context: `open(player_id)` from the HUD (the `rooms` panel id), or
## `RoomBoardUI.open_board(pid)` for a scripted opener.
extends "res://ui/components/ui_panel.gd"

class_name RoomBoardUI

var _list: VBoxContainer
var _scroll: ScrollContainer
var _status: Label
var _empty_box: VBoxContainer
var _empty: Label
var _empty_hint: Label
var _rows: Array = []
## The peer's OWN room, rendered from `InstanceService.view_for_peer`. The
## section is hidden when the peer stands in no room, so a lobby peer never
## sees a roster it is not in.
var _self_box: VBoxContainer
var _self_head: Label
## The room's LOOT RULE, spoken with PartyService's own label. A rule is a
## property of the room a player stands in, so it lives in the self-room
## section beside the roster -- not in a toast that scrolls away.
var _self_loot: Label
var _loot_line: String = ""
var _self_members: VBoxContainer
var _leave_btn: Button
var _room_ids: Array = []
var _room_header: String = ""
## The BOUT ladder, as one read of BoutHostService.standings(). A rating is
## what makes a bout more than a payout, and the board is where a player looks
## for a fight.
var _standings: Label

## The board is `set_panel_size(Vector2(520, 420))`, so its content column is
## 488 px (16 px padding each side). A wrapped label
## measured at width 0 reports one word per line as its minimum height, so the
## unwrapped top-level labels (hint, standings, self-room head/loot, status)
## used to pin the board to 1961 px tall the first time it opened at 1280x720:
## the seat law then centred that giant box and the top left the frame (panel
## rect measured at P(380, -1241) S(520, 1961), only the last status line on
## screen). Pin their text column to the content width, leaving room for the
## scrollbar, so the minimum height is the real wrapped height.
const WRAP_FLOOR: float = 460.0
## The status line before any room is chosen (and again when the list comes
## back after an empty read).
const STATUS_DEFAULT: String = "Choose a room."
const STATUS_EMPTY_HINT: String = "Start a world session to read the rooms."
const EMPTY_LIST_HINT: String = "The board fills in as dungeons are armed."


## The lane the scroll bar takes on the right of the room list: the bar's
## authored width plus the xs rung. Every row line stops before it, so a
## button or caption never draws under the bar.
func _scroll_lane() -> float:
	return float(UIStyles.SCROLLBAR_WIDTH) + float(UIStyles.space("xs"))

## The measured height a room button takes. The stock theme plate drew 39 px
## at 1280x720, under the 44 px finger floor (the same defect the stable and
## the plot board fixed), and the room verbs were the last ones still raw.
func _verb_height() -> float:
	return maxf(36.0, UIStyles.tap_floor())

## A room verb that cannot be pressed still has to LOOK like a control. The
## disabled plate is the palette's own panel factory over the dim rung, and
## the label takes the disabled ink (the plot board's locked Buy does the same).
func _dress_locked_button(btn: Button) -> void:
	btn.add_theme_stylebox_override("disabled",
		UIStyles.create_panel_style(UIStyles.COLORS.background_dark,
			UIStyles.COLORS.border, 1, "sm", "xs"))
	btn.add_theme_color_override("font_disabled_color", UIStyles.COLORS.text_disabled)


## A spacer of the scroll lane's width, at the end of a row line.
func _lane_spacer(node_name: String, width: float) -> Control:
	var lane := Control.new()
	lane.name = node_name
	lane.custom_minimum_size.x = width
	lane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lane


func _bout_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("BoutHostService")) if tree and tree.root else null


## Runtime autoload lookups (script-mode-safe: a bare identifier fails to
## compile when autoloads are absent, and tests boot the service set by hand).
func _svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InstanceService")) if tree and tree.root else null


func _entity_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EntityService")) if tree and tree.root else null


func _local_player_id() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return ""
	var pm = tree.root.get_node_or_null("PlayerManager")
	if pm != null and pm.has_method("get_local_player_id"):
		return str(pm.get_local_player_id())
	return ""


## A room member's shown name. The local seat shows the hero's name ("Hero"),
## not the raw offline/account id, and falls back to the id when no hero names
## the seat (headless tests). Other members have no name lookup here.
func _member_shown_name(who: String, pid: String) -> String:
	if who != pid:
		return who
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var pm = tree.root.get_node_or_null("PlayerManager")
		if pm != null:
			var shown := str(pm.character_name)
			if shown != "" and shown != "Player":
				return shown
	return who


## The body a row is judged for: the caller's id when it resolves, else the
## local player. No body means the service words the refusal (it needs a
## level), which is honest -- the board does not pretend a hero exists.
func _player_body(player_id: String) -> Node:
	var es := _entity_service()
	if es == null:
		return null
	var pid := player_id if player_id != "" else _local_player_id()
	if pid == "":
		return null
	return es.get_entity(pid) if es.has_method("get_entity") else null


func _ready() -> void:
	super._ready()
	set_title("Rooms")
	set_panel_size(Vector2(520, 420))
	_connect_room_signals()


func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if main == null:
		return
	var hint := Label.new()
	hint.name = "BoardHint"
	hint.text = "A room is opened for whoever walks in. Cleared rooms do not re-arm."
	hint.theme_type_variation = "CaptionLabel"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = WRAP_FLOOR
	main.add_child(hint)

	# The ladder row sits with the hint, above the rooms: the service owns the
	# numbers, this row only words them.
	_standings = Label.new()
	_standings.name = "BoutStandings"
	_standings.theme_type_variation = "CaptionLabel"
	_standings.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_standings.custom_minimum_size.x = WRAP_FLOOR
	main.add_child(_standings)

	# The room the local peer stands in. Above the list because it is about
	# THIS body, and it reads one peer's view -- never another room's roster.
	_self_box = VBoxContainer.new()
	_self_box.name = "SelfRoom"
	_self_box.visible = false
	_self_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	main.add_child(_self_box)
	_self_head = Label.new()
	_self_head.name = "SelfRoomHead"
	_self_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_self_head.custom_minimum_size.x = WRAP_FLOOR
	# A section heading, the same gold and rung as the board's other headings.
	_self_head.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	_self_head.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	_self_box.add_child(_self_head)
	_self_members = VBoxContainer.new()
	_self_members.name = "SelfRoomMembers"
	_self_members.add_theme_constant_override("separation", UIStyles.space("xs"))
	_self_box.add_child(_self_members)
	_self_loot = Label.new()
	_self_loot.name = "SelfRoomLoot"
	_self_loot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_self_loot.theme_type_variation = "CaptionLabel"
	_self_loot.custom_minimum_size.x = WRAP_FLOOR
	_self_loot.visible = false
	_self_box.add_child(_self_loot)
	# Leaving a room is a destructive verb: the theme's DangerButton family,
	# not the neutral default button, and a chip at the section's end rather
	# than a full-width bar.
	_leave_btn = create_accessible_button("Leave room", "Leave the room you are standing in")
	_leave_btn.name = "LeaveRoomButton"
	_leave_btn.theme_type_variation = "DangerButton"
	_leave_btn.custom_minimum_size = Vector2(0.0, _verb_height())
	_leave_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_leave_btn.pressed.connect(_on_leave_room)
	_self_box.add_child(_leave_btn)
	main.add_child(HSeparator.new())

	# The empty state is a centred pair: a title that names it and a muted
	# hint that says what to do next. The board used to draw one body line
	# alone, or an empty 260 px scroll plate with "Choose a room." under it.
	_empty_box = VBoxContainer.new()
	_empty_box.name = "EmptyBox"
	_empty_box.visible = false
	_empty_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_empty_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	main.add_child(_empty_box)

	_empty = Label.new()
	_empty.name = "EmptyRow"
	_empty.text = "No instanced zone is authored in this world."
	UIStyles.apply_panel_title(_empty)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_box.add_child(_empty)

	_empty_hint = Label.new()
	_empty_hint.name = "EmptyHint"
	_empty_hint.theme_type_variation = "CaptionLabel"
	_empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_box.add_child(_empty_hint)

	# The list rides the shared DragScroll body: it dresses the palette
	# scrollbar and answers a mouse drag and a finger, where a bare
	# ScrollContainer drew the stock bar, ignored drags and let rows run
	# under the bar.
	_scroll = preload("res://ui/components/drag_scroll.gd").new()
	_scroll.name = "RoomScroll"
	_scroll.custom_minimum_size = Vector2(0, 260)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.name = "RoomList"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", UIStyles.space("sm"))
	_scroll.add_child(_list)

	_status = Label.new()
	_status.name = "StatusRow"
	_status.theme_type_variation = "CaptionLabel"
	_status.text = STATUS_DEFAULT
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = WRAP_FLOOR
	# A Join or Leave answer lands here, so a blind player hears it when the
	# press returns instead of only on a walk back to the label.
	UIStyles.set_live_region(_status, UIStyles.LIVE_ASSERTIVE)
	main.add_child(_status)


## UIPanel's open funnel calls this after `_is_open`; the board re-reads every
## time, because a room's state is live (armed -> cleared -> torn down).
func _on_open() -> void:
	_connect_room_signals()
	refresh()


## The board is live while the room is: a return or a close changes what it
## must say. The AFK/dwell backstops fire with the panel up (the live finding
## was a stale "In this room" over a body already home), so an open board
## re-reads on the service's own signals.
func _connect_room_signals() -> void:
	var ins := get_node_or_null("/root/InstanceService")
	if ins != null and ins.has_signal("dungeon_return_requested") \
			and not ins.dungeon_return_requested.is_connected(_on_room_changed):
		ins.dungeon_return_requested.connect(_on_room_changed)
	var rooms := get_node_or_null("/root/ArenaRoomService")
	if rooms != null and rooms.has_signal("room_closed") \
			and not rooms.room_closed.is_connected(_on_room_changed):
		rooms.room_closed.connect(_on_room_changed)


func _on_room_changed(_a = null, _b = null) -> void:
	if visible:
		refresh()
		_set_status("Choose a room.")


func open_board(player_id: String) -> void:
	if not _is_open:
		open(player_id)
	else:
		_player_id = player_id
		refresh()


## One read of the service, one row per room. `row_count()` and `status_line()`
## are the test's read path -- they are what the panel renders, not a second
## bookkeeping copy.
func refresh() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		child.queue_free()
		_list.remove_child(child)
	_rows = []
	_refresh_standings()
	var svc := _svc()
	_refresh_self_room(svc)
	if svc == null or not svc.has_method("list_rooms"):
		_show_empty("No instance service, so no rooms can be listed.", STATUS_EMPTY_HINT)
		return
	var body := _player_body(_player_id)
	var rows: Array = svc.list_rooms(body)
	if rows.is_empty():
		_show_empty("No instanced zone is authored in this world.", EMPTY_LIST_HINT)
		return
	_empty_box.visible = false
	if _scroll != null:
		_scroll.visible = true
	# The list is back after an empty read: say the default hint again.
	if _status != null and _status.text == "":
		_status.text = STATUS_DEFAULT
	for row in rows:
		var r: Dictionary = row
		_rows.append(r)
		_list.add_child(_build_row(r))
	# Breathing room under the last row so the scroll edge never cuts it in half
	# when the player reaches the end of the list.
	var tail := Control.new()
	tail.name = "ScrollTail"
	tail.custom_minimum_size.y = float(UIStyles.space("sm"))
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_child(tail)


## The ladder line: one read of the service, the five highest ratings.
func _refresh_standings() -> void:
	if _standings == null:
		return
	var svc := _bout_service()
	if svc == null or not svc.has_method("standings"):
		_standings.text = "Bout ratings: no bout host, so no ladder."
		return
	var rows: Array = svc.standings(5)
	if rows.is_empty():
		_standings.text = "Bout ratings: no rated bout yet."
		return
	var parts: Array = []
	for row in rows:
		parts.append("%s %d" % [str(row.get("player_id", "")), int(row.get("rating", 0))])
	_standings.text = "Bout ratings: " + ", ".join(parts) + "."


func standings_line() -> String:
	return _standings.text if _standings != null else ""


## An empty board says its piece ONCE. It used to print the same sentence in the
## empty row and again in the status row, with a 260 px blank scroll plate
## between them reading as a broken list. The empty row owns the message; the
## scroll plate and the status row make room for it.
func _show_empty(text: String, hint: String = "") -> void:
	_rows = []
	_empty.text = text
	_empty_hint.text = hint
	_empty_hint.visible = hint != ""
	_empty_box.visible = true
	if _scroll != null:
		_scroll.visible = false
	if _status != null:
		_status.text = ""


## One row, and it FITS THE BOARD. A Label's minimum width is its whole text,
## so a name line carrying name + state + action asked for more width than the
## panel has: the box overflowed its seat, the state word was drawn under the
## button and the button's own word ("Locked", "You are here") was cut in two
## at the panel's edge. The fix is a division of who may shrink:
##   - the NAME ellipsises and expands (it is the one part with spare letters),
##   - the STATE gets its own caption line (three items never shared one line),
##   - the BUTTON keeps its natural width and sits at the right edge,
##   - the REFUSAL wraps on its own line under both, so it can never lie over a
##     row or run past the panel.
func _build_row(r: Dictionary) -> Control:
	var zone_id: String = str(r.get("zone_id", ""))
	var box := VBoxContainer.new()
	box.name = "RoomRow_%s" % zone_id
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	var lane: float = _scroll_lane()
	var head := HBoxContainer.new()
	head.name = "RoomHead"
	head.add_theme_constant_override("separation", UIStyles.space("sm"))
	box.add_child(head)

	var name_label := Label.new()
	name_label.name = "RoomName"
	name_label.text = "%s (L%d)" % [str(r.get("name", zone_id)), int(r.get("level_requirement", 1))]
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# clip_text makes the label's minimum width zero, so a long zone name can
	# never push the button out; the ellipsis says the name was shortened.
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(name_label)

	var btn := create_accessible_button("Enter", "Join %s" % str(r.get("name", zone_id)))
	btn.name = "JoinButton"
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	btn.custom_minimum_size = Vector2(0.0, _verb_height())
	var refusal: String = str(r.get("refusal", ""))
	var in_room: bool = bool(r.get("in_room", false))
	if in_room:
		btn.text = "You are here"
		btn.disabled = true
		_dress_locked_button(btn)
		UIStyles.apply_accessibility(btn, "You are here: %s" % str(r.get("name", zone_id)),
			"You are standing in this room", Control.FOCUS_ALL)
	elif refusal != "":
		# A locked row shows no working button: pressing it could only fail,
		# and the law's own words are on screen instead. THE SPOKEN NAME MUST
		# SAY THE SAME WORD: the button was born "Enter", so a screen-reader
		# user heard "Enter, disabled" while the row said "Locked" (measured
		# in a live session). The room name and the refusal go with it.
		btn.text = "Locked"
		btn.disabled = true
		_dress_locked_button(btn)
		UIStyles.apply_accessibility(btn, "Locked: %s" % str(r.get("name", zone_id)),
			refusal, Control.FOCUS_ALL)
	else:
		# The live forward verb wears the theme's PrimaryButton plate, the same
		# one Ride and Buy wear (a raw Button read as a form field beside it).
		btn.theme_type_variation = "PrimaryButton"
		btn.pressed.connect(_on_join.bind(zone_id))
	head.add_child(btn)
	# The lane at the head's end keeps the button clear of the scroll bar.
	head.add_child(_lane_spacer("ScrollLane", lane))

	# The room's own state, on its own caption line: the state and the seat
	# count are what a player weighs before pressing, so they are read here
	# instead of competing with the name for one line's width.
	var state := Label.new()
	state.name = "RoomState"
	state.theme_type_variation = "CaptionLabel"
	# clip_text gives the label a zero minimum width; without it a long state
	# line widened the scroll body past the board instead of ellipsising.
	state.clip_text = true
	state.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var state_text: String = str(r.get("state", "CLOSED"))
	if bool(r.get("cleared", false)):
		state_text += " / cleared"
	var capacity: int = int(r.get("capacity", 0))
	if capacity > 0:
		state_text += " -- %d/%d here" % [int(r.get("occupied", 0)), capacity]
	state.text = state_text
	state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The caption line rides its own row with the scroll lane at the end, so
	# the ellipsis lands before the bar instead of under it.
	var state_row := HBoxContainer.new()
	state_row.name = "RoomStateRow"
	state_row.add_theme_constant_override("separation", UIStyles.space("xs"))
	state_row.add_child(state)
	state_row.add_child(_lane_spacer("ScrollLane", lane))
	box.add_child(state_row)

	if refusal != "" and not in_room:
		var why := Label.new()
		why.name = "RoomRefusal"
		why.text = refusal
		why.theme_type_variation = "CaptionLabel"
		# A refusal is a gate, not a footnote: the warning ink says so.
		why.add_theme_color_override("font_color", UIStyles.COLORS.warning)
		why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		why.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var why_row := HBoxContainer.new()
		why_row.name = "RoomRefusalRow"
		why_row.add_theme_constant_override("separation", UIStyles.space("xs"))
		why_row.add_child(why)
		why_row.add_child(_lane_spacer("ScrollLane", lane))
		box.add_child(why_row)
	return box


## The peer id this section is about: the LOCAL body (PlayerManager owns it),
## falling back to the panel's open context for a board opened for another
## body. The room section is always "where I stand".
func _self_peer_id() -> String:
	var local := _local_player_id()
	if local != "":
		return local
	var opened := _player_id.strip_edges() if _player_id != null else ""
	if opened != "":
		return opened
	var body := _player_body("")
	return str(body.entity_id) if body != null and "entity_id" in body else ""


## Render the peer's own room from ONE read: `InstanceService.view_for_peer`.
## Nothing here is derived locally -- the view already refuses another room's
## roster, so a lobby peer renders no members by construction.
func _refresh_self_room(svc) -> void:
	if _self_members != null:
		for child in _self_members.get_children():
			_self_members.remove_child(child)
			child.queue_free()
	_room_ids = []
	_room_header = ""
	_loot_line = ""
	if _self_loot != null:
		_self_loot.visible = false
	if _self_box == null or _self_head == null:
		return
	var pid := _self_peer_id()
	if svc == null or not svc.has_method("view_for_peer") or pid == "":
		_self_box.visible = false
		return
	var view: Dictionary = svc.view_for_peer(pid)
	var refusal: String = str(view.get("refusal", ""))
	if refusal != "":
		# A refused view is the service's own words, not a blank section that
		# would read as "you are in no room".
		_room_header = refusal
		_self_head.text = refusal
		_self_head.add_theme_color_override("font_color", UIStyles.COLORS.warning)
		_leave_btn.visible = false
		_self_box.visible = true
		return
	if str(view.get("room_id", "")) == "":
		_self_box.visible = false
		return
	var members: Array = view.get("members", [])
	for m in members:
		_room_ids.append(str(m))
	_room_ids.sort()
	var cleared: bool = bool(view.get("cleared", false))
	_room_header = "In this room: %s -- %d/%d here%s" % [
		str(view.get("zone_name", "")), members.size(), int(view.get("capacity", 0)),
		" (cleared)" if cleared else ""]
	_self_head.text = _room_header
	_self_head.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	for m in _room_ids:
		var who: String = str(m)
		var row := Label.new()
		row.name = "SelfMember_%s" % who
		var shown: String = _member_shown_name(who, pid)
		row.text = "%s (you)" % shown if who == pid else shown
		row.add_theme_color_override("font_color",
			UIStyles.COLORS.text_primary if who == pid else UIStyles.COLORS.text_secondary)
		_self_members.add_child(row)
	# The rule the room SETTLED at join, in the party's own words. A solo
	# room has no rule to state, so the line stays hidden -- a blanket
	# "(none)" would read as a missing rule rather than one that never
	# needed to exist.
	_refresh_self_loot(svc, str(view.get("room_id", "")))
	_leave_btn.visible = true
	_self_box.visible = true


## Read the room's rule from the service and word it with PartyService's own
## label. Nothing here re-derives the rule or its words.
func _refresh_self_loot(svc, room_id: String) -> void:
	if _self_loot == null:
		return
	_loot_line = ""
	_self_loot.visible = false
	if svc == null or not svc.has_method("dungeon_loot_rule_for") or room_id == "":
		return
	var settled: Dictionary = svc.dungeon_loot_rule_for(room_id)
	var rule: int = int(settled.get("rule", -1))
	if rule < 0:
		return
	var ps = get_node_or_null("/root/PartyService")
	if ps == null or not ps.has_method("loot_rule_label"):
		return
	_loot_line = "Loot: %s." % str(ps.loot_rule_label(rule))
	_self_loot.text = _loot_line
	_self_loot.visible = true


## The ONE exit door for the view: leave the room this peer stands in, then
## re-read the same panel. A peer already in the lobby just gets its view back.
func _on_leave_room() -> void:
	var svc := _svc()
	if svc == null or not svc.has_method("leave_room"):
		_set_status("No instance service to leave a room.")
		return
	var pid := _self_peer_id()
	var left: Dictionary = svc.leave_room(pid)
	if str(left.get("state", "")) == "LOBBY":
		_set_status("Left the room.")
	else:
		var refusal: String = str(left.get("refusal", ""))
		_set_status("Could not leave: %s" % refusal if refusal != "" else "Could not leave the room.")
	refresh()


func _on_join(zone_id: String) -> void:
	var svc := _svc()
	if svc == null or not svc.has_method("join_refusal_for"):
		_set_status("No instance service to join '%s'." % zone_id)
		return
	var body := _player_body(_player_id)
	# The row's verdict is the service's; ask it again at press time so a room
	# that filled between the read and the press refuses by name.
	var refusal: String = str(svc.join_refusal_for(zone_id, body))
	if refusal != "":
		_set_status(refusal)
		refresh()
		return
	var kind: String = str(svc.zone_kind(zone_id)) if svc.has_method("zone_kind") else "open"
	var result: Dictionary = {}
	if kind == "dungeon":
		result = svc.join_dungeon(body, zone_id)
	elif kind == "bout" and svc.has_method("join_bout"):
		# A bout is a SCENE. `join_instance` only books a roster row, so the
		# board read "in this room" while the hero still stood on the globe.
		# This door hosts the room and MOVES the body onto the arena's seat.
		result = svc.join_bout(body, zone_id)
	else:
		result = svc.join_instance(body, zone_id)
	if bool(result.get("capacity_ok", false)):
		_set_status("Entering %s (instance %s)." % [zone_id, str(result.get("instance_id", ""))])
	else:
		var reason: String = str(result.get("reason", ""))
		_set_status(reason if reason != "" else "'%s' took no one" % zone_id)
	refresh()


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


## ---- the read path a test grades -----------------------------------------
func row_count() -> int:
	return _rows.size()


func row(zone_id: String) -> Dictionary:
	for r in _rows:
		if str(r.get("zone_id", "")) == zone_id:
			return r
	return {}


func status_line() -> String:
	return _status.text if _status != null else ""


## The self-room section's read path (what the panel renders, not a copy).
func room_member_ids() -> Array:
	return _room_ids.duplicate()


func room_line() -> String:
	return _room_header


## The room's stated loot rule, as the panel renders it ("" when the room
## settled none -- a solo run).
func loot_line() -> String:
	return _loot_line


func room_section_visible() -> bool:
	return _self_box != null and _self_box.visible


func empty_line() -> String:
	return _empty.text if _empty != null and _empty.visible else ""
