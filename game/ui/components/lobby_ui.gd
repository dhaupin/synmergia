## LobbyUI - the S11 lobby panel (owner decision: the lobby is
## canonical). One panel, four tabs:
##
##   BOUTS - matchmaking: queue for a bout zone (coliseum/sandpit),
##           consent to fill-to-parity, leave queue, live queue feed.
##   DUELS - the challenge handshake: challenge a player id, accept or
##           decline the pending duel (60 s expiry, one per player).
##   LFG   - looking-for-group / looking-for-more. Open-world play is
##           first class here: grinding crews, horde raids, dungeon
##           delves, hunting parties -- a post is how a party fills
##           before it ever walks out of town.
##   PEOPLE - friends with ambient presence and one-click actions.
##
## Pass 10 (AAA polish): the board seats itself through the base's one seat
## (centred on 1280x720, clamped to the 92% box on 800x450), each tab is ONE
## DragScroll body (the shared drag law) so a long queue, rival book, LFG board
## or friend list scrolls inside the authored plate instead of growing it past
## the viewport clamp, and every action is a themed button family at the tap
## floor (PrimaryButton forward, GhostButton secondary, GoldButton join) with
## words on screen and in the accessibility tree. A list with nothing in it
## says so in a caption line instead of drawing an empty hole.
##
## Bindings are read straight from LobbyService on refresh(); signals
## trigger re-reads while open. Registered in MenuManager as "lobby"
## (L key, HudHotkeys). Built in code, ChronicleUI convention.
extends "res://ui/components/ui_panel.gd"

class_name LobbyUI

const Contract = preload("res://core/schemas/instance_contract.gd")
const DragScroll = preload("res://ui/components/drag_scroll.gd")
const QuantityStepper = preload("res://ui/components/quantity_stepper.gd")

## The authored board: wide enough for a mode row (label + selector) and a
## caption line, tall enough for each tab's list inside its scroll body.
const BOARD_SIZE: Vector2 = Vector2(560.0, 540.0)

## Queuable bout zones: (zone_id, label). All three authored arenas
## are live; the labels carry the mode so the selector is legible.
const BOUT_ZONES: Array = [
	["zone_arena_coliseum", "The Coliseum (Elimination)"],
	["zone_arena_sandpit", "The Sandpit (Team Deathmatch)"],
	["zone_royale_valley", "The Sundered Valley (Royale)"],
]

## The mode contract in one line per zone. The lobby is the gate UI's
## landing page; the blurb is what makes a stone's mode legible there.
const MODE_BLURBS := {
	"zone_arena_coliseum": "Elimination - one life, last team standing. 1v1 to 6v6.",
	"zone_arena_sandpit": "Team Deathmatch - first to 20 kills, 4 s spawn shield. 1v1 to 6v6.",
	"zone_royale_valley": "Royale - sky drop, closing storm, last team standing. 1v1 to 15v15.",
}

## The tabs are the shared TabBar row and one page host, never a stock
## TabContainer: the row paints the TabButton variation, one ButtonGroup owns
## the lit stop, and only one DragScroll page is visible at a time.
var _tab_row: HBoxContainer
var _pages: VBoxContainer
var _tab_pages: Array[Control] = []
var _current_tab: int = 0
var _queue_zone: OptionButton
var _queue_fill: CheckButton
var _mode_blurb: Label
var _queue_status: Label
var _queue_feed: VBoxContainer
var _duel_target: LineEdit
var _duel_zone: OptionButton
var _duel_status: Label
var _duel_pending: VBoxContainer
var _recent_list: VBoxContainer
var _recent_hidden: CheckButton
var _lfg_note: LineEdit
var _lfg_min: QuantityStepper
var _lfg_max: QuantityStepper
var _lfg_status: Label
var _lfg_list: VBoxContainer
var _friends_list: VBoxContainer
var _local_id: String = ""


func _ready() -> void:
	super._ready()
	set_title("The Lobby")
	set_panel_size(BOARD_SIZE)
	# The base seat centres the board in the full canvas box; without it the
	# pane sat at the top-left corner of the HUD layer.
	_seat_in_canvas()
	_setup_bouts_tab()
	_setup_duels_tab()
	_setup_lfg_tab()
	_local_id = _resolve_local_id()
	_hook_signals()
	refresh()
	# Re-pull service truth every time the panel opens (ChronicleUI
	# convention); _player_id is set by MenuManager's open path.
	panel_opened.connect(_on_panel_opened)


## Centre the board in the canvas through the base's one seat.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(BOARD_SIZE)


func _resolve_local_id() -> String:
	var pm := get_node_or_null("/root/PlayerManager")
	if pm == null:
		return ""
	var local = pm.get("local_player")
	if local == null or not is_instance_valid(local):
		return ""
	var eid = local.get("entity_id")
	return String(eid) if eid != null else ""


func _hook_signals() -> void:
	var svc = _lobby_service()
	if svc == null:
		return
	if svc.has_signal("queued"):
		svc.queued.connect(func(_p: String, _z: String): refresh())
		svc.dequeued.connect(func(_p: String, _z: String, _r: String): refresh())
		svc.duel_challenged.connect(func(_c: String, _f: String, _t: String): refresh())
		svc.duel_resolved.connect(func(_c: String, _a: bool): refresh())
		svc.lfg_posted.connect(func(_p: String): refresh())
		svc.lfg_closed.connect(func(_p: String): refresh())


# ---- Tab pages ----------------------------------------------------------

## One tab page: a DragScroll body (the shared drag law) under the tab bar.
## The floor is rung-based, so the board keeps its authored 560x540 on 1280x720
## and the base clamp can shrink it to the 92% box on 800x450: a long queue or
## rival book scrolls inside the page instead of pushing the plate past it.
func _make_tab_page(tab_index: int, page_name: String) -> VBoxContainer:
	var scroll := DragScroll.new()
	scroll.name = "%sScroll" % page_name
	scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 5)
	scroll.visible = tab_index == _current_tab
	_pages.add_child(scroll)
	while _tab_pages.size() <= tab_index:
		_tab_pages.append(null)
	_tab_pages[tab_index] = scroll
	var body := VBoxContainer.new()
	body.name = "%sBody" % page_name
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UIStyles.space("sm"))
	scroll.set_content(body)
	return body


## One page is on screen; the rest keep their state but take no space.
func _show_tab(tab_index: int) -> void:
	_current_tab = clampi(tab_index, 0, maxi(0, _tab_pages.size() - 1))
	for i in range(_tab_pages.size()):
		var page: Control = _tab_pages[i]
		if page != null and is_instance_valid(page):
			page.visible = i == _current_tab
	if _tab_row != null:
		for i in range(_tab_row.get_child_count()):
			var stop := _tab_row.get_child(i) as Button
			if stop != null:
				stop.set_pressed_no_signal(i == _current_tab)


func _on_tab_selected(tab_id: Variant) -> void:
	_show_tab(int(tab_id))


# ---- Tab 1: Bouts -------------------------------------------------------

func _setup_bouts_tab() -> void:
	var panel := get_panel()
	if not panel:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		return
	var tab_specs: Array = [
		{"id": 0, "name": "Bouts"},
		{"id": 1, "name": "Duels"},
		{"id": 2, "name": "LFG"},
		{"id": 3, "name": "People"},
	]
	_tab_row = UIStyles.create_tab_row(tab_specs, _on_tab_selected)
	_tab_row.name = "TabBar"
	main.add_child(_tab_row)
	_pages = VBoxContainer.new()
	_pages.name = "Pages"
	_pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(_pages)

	var bouts := _make_tab_page(0, "Bouts")
	bouts.add_child(_hint_label("Matchmaking -- queue at any stone, the bout teleports you in and back.", "BoutsHint"))

	var row := HBoxContainer.new()
	row.name = "ModeRow"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	bouts.add_child(row)
	row.add_child(_field_label("Mode", "ModeLabel"))
	_queue_zone = OptionButton.new()
	_queue_zone.name = "ZoneSelect"
	_queue_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for entry in BOUT_ZONES:
		_queue_zone.add_item(str(entry[1]))
	UIStyles.apply_accessibility(_queue_zone, "Bout mode", "Choose the arena to queue for")
	row.add_child(_queue_zone)

	_mode_blurb = _wrapped_caption("ModeBlurb", float(UIStyles.space("xl") * 14))
	bouts.add_child(_mode_blurb)
	_queue_zone.item_selected.connect(func(_index: int): _refresh_mode_blurb())

	_queue_fill = CheckButton.new()
	_queue_fill.name = "FillToggle"
	_queue_fill.text = "Allow fill-to-parity"
	_queue_fill.button_pressed = true
	_queue_fill.tooltip_text = "Matchmaking may add solo players to complete even teams."
	_queue_fill.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(_queue_fill, "Allow fill-to-parity",
		"Matchmaking may add solo players to complete even teams.")
	bouts.add_child(_queue_fill)

	var actions := HBoxContainer.new()
	actions.name = "BoutsActions"
	actions.add_theme_constant_override("separation", UIStyles.space("sm"))
	bouts.add_child(actions)
	actions.add_child(_action_button("Queue Up", "QueueButton", "PrimaryButton",
		_on_queue_pressed, "Join the queue for the chosen mode", true))
	actions.add_child(_action_button("Leave Queue", "LeaveQueueButton", "GhostButton",
		_on_leave_queue_pressed, "Leave the matchmaking queue", true))

	_queue_status = _status_label("QueueStatus")
	bouts.add_child(_queue_status)

	bouts.add_child(HSeparator.new())
	bouts.add_child(_section_label("Queued now", "QueuedHeader"))
	_queue_feed = VBoxContainer.new()
	_queue_feed.name = "QueueFeed"
	_queue_feed.add_theme_constant_override("separation", UIStyles.space("xs"))
	bouts.add_child(_queue_feed)


func _on_queue_pressed() -> void:
	var svc = _lobby_service()
	if svc == null or _local_id == "":
		_say(_queue_status, "The lobby hears nothing yet (no local player).", false)
		return
	var zone_entry: Array = BOUT_ZONES[_queue_zone.selected]
	if svc.leave_queue(_local_id):
		pass  # re-queue below with the new settings
	if svc.join_queue(_local_id, _local_level(), str(zone_entry[0]), _queue_fill.button_pressed):
		_say(_queue_status, "Queued for %s. Watch the stone." % str(zone_entry[1]), true)
	else:
		_say(_queue_status, "Already queued -- leave first, then re-queue.", false)


func _on_leave_queue_pressed() -> void:
	var svc = _lobby_service()
	if svc != null and svc.leave_queue(_local_id):
		_say(_queue_status, "Left the queue.", true)
	else:
		_say(_queue_status, "You were not queued.", false)


# ---- Tab 2: Duels -------------------------------------------------------

func _setup_duels_tab() -> void:
	var duels := _make_tab_page(1, "Duels")
	duels.add_child(_hint_label("Challenge one player. Both must accept within 60 s.", "DuelsHint"))

	var row := HBoxContainer.new()
	row.name = "ChallengeRow"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	duels.add_child(row)
	row.add_child(_field_label("Player", "PlayerLabel"))
	_duel_target = LineEdit.new()
	_duel_target.name = "DuelTarget"
	_duel_target.placeholder_text = "player id"
	_duel_target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_duel_target.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 6), 0.0)
	_duel_target.focus_mode = Control.FOCUS_ALL
	_duel_target.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	UIStyles.apply_accessibility(_duel_target, "Duel opponent", "Type the id of the player to challenge")
	row.add_child(_duel_target)
	row.add_child(_field_label("Where", "WhereLabel"))
	_duel_zone = OptionButton.new()
	_duel_zone.name = "DuelZoneSelect"
	_duel_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for entry in BOUT_ZONES:
		_duel_zone.add_item(str(entry[1]))
	UIStyles.apply_accessibility(_duel_zone, "Duel arena", "Choose where the duel takes place")
	row.add_child(_duel_zone)

	duels.add_child(_action_button("Send Challenge", "ChallengeButton", "PrimaryButton",
		_on_challenge_pressed, "Send a duel challenge to that player", true))

	_duel_status = _status_label("DuelStatus")
	duels.add_child(_duel_status)

	duels.add_child(HSeparator.new())
	duels.add_child(_section_label("Incoming challenge", "IncomingHeader"))
	_duel_pending = VBoxContainer.new()
	_duel_pending.name = "DuelPending"
	_duel_pending.add_theme_constant_override("separation", UIStyles.space("sm"))
	duels.add_child(_duel_pending)

	duels.add_child(HSeparator.new())
	duels.add_child(_section_label("Recent rivals", "RivalsHeader"))
	duels.add_child(_hint_label("The rival list remembers who shared your bouts. One click to a rematch.", "RivalsHint"))
	_recent_hidden = CheckButton.new()
	_recent_hidden.name = "HiddenToggle"
	_recent_hidden.text = "Hide me from other players' rival lists"
	_recent_hidden.tooltip_text = "Other players will not see you in their recent-rival book. You still keep your own record."
	_recent_hidden.focus_mode = Control.FOCUS_ALL
	_recent_hidden.toggled.connect(_on_recent_hidden_toggled)
	duels.add_child(_recent_hidden)
	_recent_list = VBoxContainer.new()
	_recent_list.name = "RecentList"
	_recent_list.add_theme_constant_override("separation", UIStyles.space("sm"))
	duels.add_child(_recent_list)


func _on_challenge_pressed() -> void:
	var svc = _lobby_service()
	if svc == null or _local_id == "":
		_say(_duel_status, "The lobby hears nothing yet (no local player).", false)
		return
	var target: String = _duel_target.text.strip_edges()
	if target == "":
		_say(_duel_status, "Name a player first.", false)
		return
	var zone_entry: Array = BOUT_ZONES[_duel_zone.selected]
	var cid: String = svc.challenge_duel(_local_id, target, str(zone_entry[0]))
	if cid != "":
		_say(_duel_status, "Challenge sent.", true)
	else:
		_say(_duel_status, "Challenge blocked (one pending duel per player).", false)


# ---- Tab 3: LFG / LFM ---------------------------------------------------

func _setup_lfg_tab() -> void:
	var lfg := _make_tab_page(2, "Lfg")
	lfg.add_child(_hint_label("Looking for group, looking for more -- open-world crews included: grinding, hordes, dungeons, hunts.", "LfgHint"))

	# The ad owns its row and the two level pickers share the next: the one
	# shared stepper (three tap-floor parts each) would not fit beside a
	# growing LineEdit inside the 560-unit board.
	var row := HBoxContainer.new()
	row.name = "AdRow"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	lfg.add_child(row)
	row.add_child(_field_label("Ad", "AdLabel"))
	_lfg_note = LineEdit.new()
	_lfg_note.name = "AdInput"
	_lfg_note.placeholder_text = "Need 2 for the wolf hollow, lvl 10+"
	_lfg_note.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 6), 0.0)
	_lfg_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lfg_note.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(_lfg_note, "Group ad", "Say who you need and where")
	row.add_child(_lfg_note)

	var level_row := HBoxContainer.new()
	level_row.name = "LevelRow"
	level_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	lfg.add_child(level_row)
	level_row.add_child(_field_label("Lvl", "LfgMinLabel"))
	_lfg_min = QuantityStepper.new()
	_lfg_min.name = "LfgMin"
	_lfg_min.configure_spoken("Minimum level", "Lowest level you will take",
		"Lower minimum level", "Take one level off the minimum",
		"Raise minimum level", "Add one level to the minimum")
	_lfg_min.min_value = 1
	_lfg_min.max_value = 999
	_lfg_min.value = 1
	_lfg_min.value_changed.connect(_on_lfg_min_changed)
	level_row.add_child(_lfg_min)
	level_row.add_child(_field_label("to", "LfgMaxLabel"))
	_lfg_max = QuantityStepper.new()
	_lfg_max.name = "LfgMax"
	_lfg_max.configure_spoken("Maximum level", "Highest level you will take",
		"Lower maximum level", "Take one level off the maximum",
		"Raise maximum level", "Add one level to the maximum")
	_lfg_max.min_value = 1
	_lfg_max.max_value = 999
	_lfg_max.value = 999
	_lfg_max.value_changed.connect(_on_lfg_max_changed)
	level_row.add_child(_lfg_max)

	lfg.add_child(_action_button("Post / Update", "PostButton", "PrimaryButton",
		_on_post_pressed, "Post or update your group ad", true))

	_lfg_status = _status_label("LfgStatus")
	lfg.add_child(_lfg_status)

	lfg.add_child(HSeparator.new())
	lfg.add_child(_section_label("Open posts", "PostsHeader"))
	_lfg_list = VBoxContainer.new()
	_lfg_list.name = "LfgList"
	_lfg_list.add_theme_constant_override("separation", UIStyles.space("sm"))
	lfg.add_child(_lfg_list)

	# People tab (S12 social): friends with ambient presence and
	# one-click actions -- the queue/bout/party books, joined.
	_setup_people_tab()


## Tab 4: People (friends + presence + actions).
func _setup_people_tab() -> void:
	var people := _make_tab_page(3, "People")
	people.add_child(_hint_label("Your people, ambient: queued, in a bout, or out in the party wilds. Actions ride the consent paths.", "PeopleHint"))

	_friends_list = VBoxContainer.new()
	_friends_list.name = "FriendsList"
	_friends_list.add_theme_constant_override("separation", UIStyles.space("sm"))
	people.add_child(_friends_list)


func _on_lfg_min_changed(value: int) -> void:
	# A minimum above the maximum is no range: the ceiling follows it up.
	if _lfg_max != null and _lfg_max.value < value:
		_lfg_max.value = value


func _on_lfg_max_changed(value: int) -> void:
	# A maximum below the minimum is no range: the floor follows it down.
	if _lfg_min != null and _lfg_min.value > value:
		_lfg_min.value = value


func _refresh_people() -> void:
	if _friends_list == null:
		return
	_clear_children(_friends_list)
	var svc = _lobby_service()
	if svc == null or not svc.has_method("get_friend_presence") or _local_id == "":
		_friends_list.add_child(_empty_note("No friends yet -- rivals met in bouts can be found in the Duels tab."))
		return
	var rows: Array = svc.get_friend_presence(_local_id)
	if rows.is_empty():
		_friends_list.add_child(_empty_note("No friends yet -- rivals met in bouts can be found in the Duels tab."))
		return
	for row_data in rows:
		_friends_list.add_child(_build_presence_row(svc, row_data))


func _build_presence_row(_svc, p: Dictionary) -> Control:
	var row := _card_row()
	var lbl := Label.new()
	lbl.name = "PersonLabel"
	lbl.text = "%s%s" % [str(p.get("player_name", "")), _presence_text(p)]
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.custom_minimum_size.x = float(UIStyles.space("xl") * 7)
	if not bool(p.get("online", false)):
		lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	row.add_child(lbl)
	var fid: String = str(p.get("player_id", ""))
	var party_id: String = str(p.get("party_id", ""))
	var queue_zone: String = str(p.get("queue_zone", ""))
	if queue_zone != "":
		row.add_child(_action_button("Join queue", "JoinQueueButton", "GoldButton",
			_on_join_queue_with.bind(fid, queue_zone),
			"Join the same queue as %s" % str(p.get("player_name", ""))))
	elif party_id != "":
		row.add_child(_action_button("Ask to join", "AskJoinButton", "GoldButton",
			_on_petition_party.bind(party_id),
			"Ask to join %s's party" % str(p.get("player_name", ""))))
	elif str(p.get("bout_instance_id", "")) != "":
		var spec := _action_button("Spectate", "SpectateButton", "GhostButton", Callable(),
			"Spectating arrives with the scene swap")
		spec.disabled = true
		spec.tooltip_text = "Spectating arrives with the scene swap."
		row.add_child(spec)
	return row.get_parent() as Control


func _presence_text(p: Dictionary) -> String:
	if not bool(p.get("online", false)):
		return " -- offline"
	if str(p.get("bout_instance_id", "")) != "":
		return " -- in a bout"
	if str(p.get("queue_zone", "")) != "":
		return " -- queued (%s)" % _zone_label(str(p.get("queue_zone")))
	if str(p.get("party_id", "")) != "":
		return " -- party of %d" % int(p.get("party_size", 1))
	if str(p.get("instance_zone_id", "")) != "":
		return " -- in an instance"
	return " -- online"


func _on_join_queue_with(_fid: String, zone_id: String) -> void:
	var svc = _lobby_service()
	if svc != null and _local_id != "":
		svc.leave_queue(_local_id)
		svc.join_queue(_local_id, _local_level(), zone_id, _queue_fill.button_pressed)


func _on_petition_party(party_id: String) -> void:
	var svc = _lobby_service()
	if svc != null and _local_id != "":
		svc.petition_party(party_id, _local_id)


func _on_post_pressed() -> void:
	var svc = _lobby_service()
	if svc == null or _local_id == "":
		_say(_lfg_status, "The lobby hears nothing yet (no local player).", false)
		return
	var party_id: String = _local_party_id()
	var post_id: String = svc.post_lfg(party_id, _local_id, _lfg_note.text.strip_edges(), int(_lfg_min.value), int(_lfg_max.value))
	if post_id != "":
		_say(_lfg_status, "Ad posted (%s)." % post_id, true)
	else:
		_say(_lfg_status, "Post blocked.", false)


# ---- Refresh (rebuild feeds from service truth) --------------------------

func refresh() -> void:
	var svc = _lobby_service()
	if svc == null or _pages == null:
		return
	if _local_id == "":
		_local_id = _resolve_local_id()
	_refresh_bouts(svc)
	_refresh_duels(svc)
	_refresh_lfg(svc)
	_refresh_people()


func _refresh_bouts(svc) -> void:
	var zone_id: String = _selected_zone_id()
	_refresh_mode_blurb()
	var mine: String = svc.queue_for(_local_id)
	if mine != "":
		_say(_queue_status, "Queued (%s)." % _zone_label(mine), true)
	elif _queue_status.text.begins_with("Queued"):
		_queue_status.text = ""
	_clear_children(_queue_feed)
	var entries: Array = svc.queue_snapshot(zone_id)
	if entries.is_empty():
		_queue_feed.add_child(_queue_empty_card())
		return
	for entry in entries:
		var row := _card_row()
		var lbl := Label.new()
		lbl.name = "QueueEntry"
		lbl.text = "%s  (x%d, lvl %d, waited %ds%s)" % [
			_short_id(str(entry.get("leader", ""))),
			int(entry.get("size", 1)),
			int(entry.get("level", 1)),
			int(entry.get("waited_seconds", 0.0)),
			", fill ok" if bool(entry.get("consent_fill", true)) else "",
		]
		lbl.theme_type_variation = "CaptionLabel"
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.custom_minimum_size.x = float(UIStyles.space("xl") * 10)
		row.add_child(lbl)
		_queue_feed.add_child(row.get_parent() as Control)


func _selected_zone_id() -> String:
	if _queue_zone == null:
		return str(BOUT_ZONES[0][0])
	var idx: int = clampi(_queue_zone.selected, 0, BOUT_ZONES.size() - 1)
	return str(BOUT_ZONES[idx][0])


func _refresh_mode_blurb() -> void:
	if _mode_blurb == null or _queue_zone == null:
		return
	var zone_id: String = _selected_zone_id()
	var waiting: int = 0
	var svc = _lobby_service()
	if svc != null and svc.has_method("queue_snapshot"):
		waiting = svc.queue_snapshot(zone_id).size()
	_mode_blurb.text = "%s  Groups in queue: %d." % [str(MODE_BLURBS.get(zone_id, "")), waiting]


## Gate entry: focus the Bouts tab on one stone's zone. Returns false for
## an unknown zone, letting the caller keep the generic lobby panel.
func focus_zone(zone_id: String) -> bool:
	if _tab_row == null or _queue_zone == null:
		return false
	for i in range(BOUT_ZONES.size()):
		if str(BOUT_ZONES[i][0]) == zone_id:
			_queue_zone.select(i)
			_show_tab(0)
			_refresh_mode_blurb()
			refresh()
			return true
	return false


func _refresh_duels(svc) -> void:
	_clear_children(_duel_pending)
	_refresh_recent(svc)
	var pending: Dictionary = svc.pending_duel_for(_local_id) if _local_id != "" else {}
	if pending.is_empty():
		_duel_pending.add_child(_empty_note("No pending duels. Send a challenge above."))
		return
	var incoming: bool = str(pending.get("to_id", "")) == _local_id
	var card := _card_row()
	var info := Label.new()
	info.name = "PendingText"
	info.text = "%s challenges you (%s)!" % [_short_id(str(pending.get("from_id", ""))), _zone_label(str(pending.get("zone_id", "")))] if incoming else "Waiting on %s..." % _short_id(str(pending.get("to_id", "")))
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size.x = float(UIStyles.space("xl") * 8)
	card.add_child(info)
	if incoming:
		var cid: String = str(pending.get("challenge_id", ""))
		card.add_child(_action_button("Accept", "AcceptButton", "PrimaryButton",
			_on_duel_accept.bind(cid), "Accept the duel challenge"))
		card.add_child(_action_button("Decline", "DeclineButton", "GhostButton",
			_on_duel_decline.bind(cid), "Decline the duel challenge"))
	_duel_pending.add_child(card.get_parent() as Control)


## The rival book: who shared your last bouts, one-click rematch.
func _refresh_recent(_svc) -> void:
	if _recent_list == null:
		return
	_clear_children(_recent_list)
	var recent = get_node_or_null("/root/RecentPlayersService")
	if recent == null or _local_id == "":
		if _recent_hidden != null:
			_recent_hidden.disabled = true
		_recent_list.add_child(_empty_note("No rivals yet. Finish a bout and they will be remembered."))
		return
	if _recent_hidden != null:
		_recent_hidden.disabled = false
		_recent_hidden.set_pressed_no_signal(recent.is_recent_hidden(_local_id))
	var entries: Array = recent.list_recent(_local_id, 5)
	if entries.is_empty():
		_recent_list.add_child(_empty_note("No rivals yet. Finish a bout and they will be remembered."))
		return
	for i in range(entries.size()):
		var entry: Dictionary = entries[i]
		var fighters: Array = entry.get("fighters", [])
		if fighters.is_empty():
			continue
		var row := _card_row()
		var lbl := Label.new()
		lbl.name = "RivalLabel"
		lbl.text = "%s -- %s (%s)" % [
			_short_id(str(fighters[0])),
			_zone_label(str(entry.get("zone_id", ""))),
			str(entry.get("result", "loss")),
		]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.custom_minimum_size.x = float(UIStyles.space("xl") * 8)
		row.add_child(lbl)
		row.add_child(_action_button("Rematch", "RematchButton", "GhostButton",
			_on_rematch.bind(i), "Challenge the same rival again"))
		_recent_list.add_child(row.get_parent() as Control)


func _on_rematch(entry_index: int) -> void:
	var recent = get_node_or_null("/root/RecentPlayersService")
	if recent == null or _local_id == "":
		return
	var cid: String = str(recent.rematch_last(_local_id, entry_index))
	if cid != "":
		_say(_duel_status, "Rematch sent.", true)
	else:
		_say(_duel_status, "Rematch blocked (pending duel or throttle).", false)


func _on_recent_hidden_toggled(hidden: bool) -> void:
	var recent = get_node_or_null("/root/RecentPlayersService")
	if recent == null or _local_id == "":
		return
	recent.set_recent_hidden(_local_id, hidden)
	var message: String = "You are hidden from other players' rival lists."
	if not hidden:
		message = "You are visible in other players' rival lists."
	_say(_duel_status, message, true)


func _refresh_lfg(svc) -> void:
	_clear_children(_lfg_list)
	var posts: Array = svc.list_lfg()
	if posts.is_empty():
		_lfg_list.add_child(_empty_note("No open posts. The wilds wait -- post an ad above."))
		return
	for post in posts:
		var row := _card_row()
		var lbl := Label.new()
		lbl.name = "PostLabel"
		lbl.text = "%s -- %s [lvl %d-%d, %d seats]" % [
			_short_id(str(post.get("leader_id", ""))),
			str(post.get("note", "")),
			int(post.get("level_min", 1)),
			int(post.get("level_max", 999)),
			int(post.get("open_seats", 0)),
		]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.custom_minimum_size.x = float(UIStyles.space("xl") * 8)
		row.add_child(lbl)
		var pid: String = str(post.get("post_id", ""))
		row.add_child(_action_button("Ask to Join", "AskJoinButton", "GoldButton",
			_on_petition.bind(pid), "Ask to join this group"))
		_lfg_list.add_child(row.get_parent() as Control)


func _on_panel_opened() -> void:
	_seat_in_canvas()
	_local_id = _player_id if _player_id != "" else _resolve_local_id()
	refresh()


func _on_duel_accept(cid: String) -> void:
	var svc = _lobby_service()
	if svc != null:
		svc.accept_duel(cid)
		refresh()


func _on_duel_decline(cid: String) -> void:
	var svc = _lobby_service()
	if svc != null:
		svc.decline_duel(cid)
		refresh()


func _on_petition(pid: String) -> void:
	var svc = _lobby_service()
	if svc != null and _local_id != "":
		svc.petition_lfg(pid, _local_id)


# ---- Helpers -------------------------------------------------------------

func _lobby_service():
	return get_node_or_null("/root/LobbyService")


func _local_level() -> int:
	var local = _local_player_node()
	if local != null and "level" in local:
		return int(local.level)
	return 1


func _local_party_id() -> String:
	if PartyService == null or _local_id == "":
		return ""
	var party: Dictionary = PartyService.get_player_party(_local_id)
	return str(party.get("id", ""))


func _local_player_node():
	var pm := get_node_or_null("/root/PlayerManager")
	if pm == null:
		return null
	var local = pm.get("local_player")
	if local == null or not is_instance_valid(local):
		return null
	return local


## A wrapped caption with an authored wrap width: a wrapped Label at width 0
## reports one character per line as its minimum height, which would inflate
## the board past the viewport clamp.
func _wrapped_caption(node_name: String, min_width: float) -> Label:
	var lbl := Label.new()
	lbl.name = node_name
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.theme_type_variation = "CaptionLabel"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.custom_minimum_size.x = min_width
	lbl.text = ""
	return lbl


## The one intro line under a tab title: the shared caption variation.
func _hint_label(text: String, node_name: String) -> Label:
	var lbl := Label.new()
	lbl.name = node_name
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.theme_type_variation = "CaptionLabel"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return lbl


func _field_label(text: String, node_name: String) -> Label:
	var lbl := Label.new()
	lbl.name = node_name
	lbl.text = text
	lbl.theme_type_variation = "CaptionLabel"
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return lbl


## One status line per tab: a polite live region. `_say` writes the ink word,
## so a refusal reads in the error colour and a success in the success ink.
func _status_label(node_name: String) -> Label:
	var lbl := _wrapped_caption(node_name, float(UIStyles.space("xl") * 14))
	UIStyles.set_live_region(lbl)
	return lbl


func _say(label: Label, text: String, ok: bool = true) -> void:
	if label == null or not is_instance_valid(label):
		return
	label.text = text
	label.add_theme_color_override("font_color",
		UIStyles.COLORS.success if ok else UIStyles.COLORS.error)


## The Bouts queue's empty state: the shared centred card shape, not a lone
## caption at the top of a blank section.
func _queue_empty_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "QueueEmpty"
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	card.add_child(box)
	var title := Label.new()
	title.name = "QueueEmptyTitle"
	title.text = "No one is queued for this mode"
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(title)
	var hint := Label.new()
	hint.name = "QueueEmptyHint"
	hint.text = "Queue up above to be first in line."
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.clip_text = true
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(hint)
	return card


## A caption line for a list with nothing in it (never an empty hole).
func _empty_note(text: String) -> Label:
	var lbl := Label.new()
	lbl.name = "EmptyNote"
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.theme_type_variation = "CaptionLabel"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.custom_minimum_size.x = float(UIStyles.space("xl") * 12)
	return lbl


## One CardPanel row: an HBox (the card's only child) for a label + actions.
## Callers add children to the returned HBox and mount `row.get_parent()`.
func _card_row() -> HBoxContainer:
	var card := PanelContainer.new()
	card.name = "RowCard"
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.name = "RowBody"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	card.add_child(row)
	return row


## A themed action button at the tap floor: the variation owns the paint, the
## accessible name says what the press does.
func _action_button(text: String, node_name: String, variation: String,
		on_press: Callable, spoken: String = "", expand: bool = false) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.text = text
	btn.theme_type_variation = variation
	btn.focus_mode = Control.FOCUS_ALL
	btn.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if expand else Control.SIZE_SHRINK_END
	UIStyles.apply_accessibility(btn, text, spoken if spoken != "" else text)
	if on_press.is_valid():
		btn.pressed.connect(on_press)
	return btn


func _section_label(text: String, node_name: String = "SectionHeader") -> Label:
	var l := Label.new()
	l.name = node_name
	l.text = text
	UIStyles.apply_font_rung(l, "label")
	l.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	return l


func _mk_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l


func _short_id(pid: String) -> String:
	if pid.length() <= 12:
		return pid
	return pid.substr(0, 9) + "..."


func _zone_label(zone_id: String) -> String:
	for entry in BOUT_ZONES:
		if str(entry[0]) == zone_id:
			return str(entry[1])
	return zone_id


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		# Leave the box NOW, then free: queue_free alone left the old rows in
		# the tree for a frame, so the fresh twin was renamed RowCard2.
		node.remove_child(child)
		child.queue_free()
