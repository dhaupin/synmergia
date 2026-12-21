## NetLobbyUI - the session door's front door (F4).
##
## NetSession was one transport behind a class name: nothing in the local path
## called it, so a player could not host, could not join and could not see who
## was in the session. This panel is the surface for that one door, and it
## invents no session of its own:
##   - Host / Join / Leave call `NetSession.host()`, `join()` and `close()`;
##     their returned reason is shown verbatim (a refusal is never swallowed);
##   - the seat list is `NetSession.roster()` on BOTH sides -- the host answers
##     from its own peer table plus its own seat, a client from the list the host
##     published, so a guest sees the same seats the host does (the host's row
##     is marked, never guessed from a peer id); the panel keeps no copy;
##   - the panel services the wire itself while a session is live (`_process`
##     calls `poll`), because a lobby that needs the caller to drive it is not
##     a lobby;
##   - a port that is not a number, or is outside 1-65535, is refused in the
##     session's own words instead of being clamped to a default.
##
## What it does NOT do: authority over combat or loot, prediction, or a session
## that outlives the process. Offline play is untouched -- nothing here runs
## until Host or Join is pressed.
extends "res://ui/components/ui_panel.gd"

class_name NetLobbyUI

const DEFAULT_ADDRESS: String = "127.0.0.1"
const MIN_PORT: int = 1
const MAX_PORT: int = 65535
## Authored board size. Seated in the canvas so the panel does not stretch to
## the canvas height under a CanvasLayer parent (measured 460x2243 in a probe).
const PANEL_W: float = 460.0
const PANEL_H: float = 460.0

## The one door a local cast asks about its intent band. The lobby owns the
## only live session in the game, so it arms the gate on host/join and
## disarms it wherever the session stops being live.
const SkillIntentGate = preload("res://core/net/skill_intent_gate.gd")
## The seat list scrolls like every other body: the shared drag law.
const DragScroll = preload("res://ui/components/drag_scroll.gd")

var _session: NetSession = null
var _port_edit: LineEdit
var _address_edit: LineEdit
var _seat_scroll: ScrollContainer
var _seat_list: VBoxContainer
var _seat_empty: CenterContainer
var _status: Label
var _host_button: Button
var _join_button: Button
var _leave_button: Button
var _seat_rows: Array = []
## The last refusal or notice the player must read. Cleared by a successful
## press so a stale refusal never outlives the thing that caused it.
var _notice: String = ""


func _init() -> void:
	_session = NetSession.new()
	# A refusal is cleared by the next real session event, so a stale notice
	# never outlives the roster change that made it wrong.
	_session.peer_joined.connect(_on_peer_changed)
	_session.peer_left.connect(_on_peer_changed)
	_session.joined.connect(_on_peer_changed)
	_session.roster_updated.connect(_on_roster_changed)
	_session.refused.connect(_on_session_refused)


func _ready() -> void:
	super._ready()
	set_title("Session")
	set_panel_size(Vector2(PANEL_W, PANEL_H))
	_seat_in_canvas()

func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))


func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if main == null:
		return

	var hint := Label.new()
	hint.name = "LobbyHint"
	hint.text = "Host or join a session on this machine."
	hint.theme_type_variation = "CaptionLabel"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A wrapping Label's own minimum width is 1 px, so a PanelContainer's first
	# min-size pass wrapped this hint into a 1500 px column and stretched the
	# board to 2193 px tall. A real floor keeps the first pass sane; the Label
	# still fills the panel's width once laid out.
	hint.custom_minimum_size.x = float(UIStyles.space("xl") * 10)
	main.add_child(hint)

	var port_row := HBoxContainer.new()
	port_row.name = "PortRow"
	port_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	var port_label := Label.new()
	port_label.name = "PortLabel"
	port_label.text = "Port"
	port_label.theme_type_variation = "CaptionLabel"
	port_label.custom_minimum_size.y = _floor()
	port_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	port_row.add_child(port_label)
	_port_edit = LineEdit.new()
	_port_edit.name = "PortEdit"
	_port_edit.text = str(NetSession.DEFAULT_PORT)
	_port_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_port_edit.custom_minimum_size.y = _floor()
	_port_edit.tooltip_text = "Port number 1-65535 for host or join"
	UIStyles.apply_accessibility(_port_edit, "Session port",
		"Port number 1 to 65535 for host or join", Control.FOCUS_ALL)
	port_row.add_child(_port_edit)
	main.add_child(port_row)

	var address_row := HBoxContainer.new()
	address_row.name = "AddressRow"
	address_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	var address_label := Label.new()
	address_label.name = "AddressLabel"
	address_label.text = "Host"
	address_label.theme_type_variation = "CaptionLabel"
	address_label.custom_minimum_size.y = _floor()
	address_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	address_row.add_child(address_label)
	_address_edit = LineEdit.new()
	_address_edit.name = "AddressEdit"
	_address_edit.text = DEFAULT_ADDRESS
	_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address_edit.custom_minimum_size.y = _floor()
	_address_edit.tooltip_text = "Address of the host to join"
	UIStyles.apply_accessibility(_address_edit, "Host address",
		"Address of the host to join", Control.FOCUS_ALL)
	address_row.add_child(_address_edit)
	main.add_child(address_row)

	var buttons := HBoxContainer.new()
	buttons.name = "LobbyButtons"
	buttons.add_theme_constant_override("separation", UIStyles.space("sm"))
	_host_button = create_accessible_button("Host", "Host a session on the port above")
	_host_button.name = "HostButton"
	_host_button.theme_type_variation = "PrimaryButton"
	_host_button.custom_minimum_size.y = _floor()
	_host_button.pressed.connect(_on_host_pressed)
	buttons.add_child(_host_button)
	_join_button = create_accessible_button("Join", "Join the host at the address and port above")
	_join_button.name = "JoinButton"
	_join_button.theme_type_variation = "GoldButton"
	_join_button.custom_minimum_size.y = _floor()
	_join_button.pressed.connect(_on_join_pressed)
	buttons.add_child(_join_button)
	_leave_button = create_accessible_button("Leave", "Close this session")
	_leave_button.name = "LeaveButton"
	_leave_button.theme_type_variation = "GhostButton"
	_leave_button.custom_minimum_size.y = _floor()
	_leave_button.pressed.connect(_on_leave_pressed)
	buttons.add_child(_leave_button)
	main.add_child(buttons)

	# Separate the setup form from the roster so the section heading does not
	# sit tight under the action row.
	var seat_sep := HSeparator.new()
	seat_sep.name = "SeatSeparator"
	main.add_child(seat_sep)

	var seat_head := Label.new()
	seat_head.name = "SeatHead"
	seat_head.text = "In this session"
	seat_head.theme_type_variation = "CaptionLabel"
	seat_head.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	main.add_child(seat_head)

	_seat_scroll = DragScroll.new()
	_seat_scroll.name = "SeatScroll"
	_seat_scroll.custom_minimum_size = Vector2(0, float(UIStyles.space("xl") * 3))
	_seat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(_seat_scroll)
	_seat_list = VBoxContainer.new()
	_seat_list.name = "SeatList"
	_seat_list.add_theme_constant_override("separation", UIStyles.space("xs"))
	_seat_scroll.set_content(_seat_list)

	# Empty seats get the shared centred card in place of the scroll body, the
	# same shape Agent Roster, Guild and Party use. The card takes the whole open
	# area instead of leaving a lone caption at the bottom of a blank box.
	_seat_empty = CenterContainer.new()
	_seat_empty.name = "SeatEmpty"
	_seat_empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seat_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_seat_empty.visible = false
	main.add_child(_seat_empty)
	var empty_card := PanelContainer.new()
	empty_card.name = "SeatEmptyCard"
	empty_card.theme_type_variation = "CardPanel"
	empty_card.custom_minimum_size.x = 300.0
	_seat_empty.add_child(empty_card)
	var empty_box := VBoxContainer.new()
	empty_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	empty_card.add_child(empty_box)
	var empty_title := Label.new()
	empty_title.name = "SeatEmptyTitle"
	empty_title.text = "No one has joined yet"
	UIStyles.apply_panel_title(empty_title)
	empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_box.add_child(empty_title)
	var empty_hint := Label.new()
	empty_hint.name = "SeatEmptyHint"
	empty_hint.text = "Seats show up here as players join."
	empty_hint.theme_type_variation = "CaptionLabel"
	empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_box.add_child(empty_hint)

	_status = Label.new()
	_status.name = "StatusRow"
	_status.text = "Offline. No session is running."
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = float(UIStyles.space("xl") * 10)
	main.add_child(_status)
	# A refusal or a state change is heard: the status line is the one place
	# the session answers the player.
	UIStyles.set_live_region(_status, UIStyles.LIVE_POLITE)


## The tap floor of the live glass (44 px at 1280x720): fields and actions take it.
func _floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


## A live session is serviced here: the host must keep answering, and a client
## must keep hearing. Offline is a no-op, so nothing runs until a press.
func _process(delta: float) -> void:
	if _session == null or not _session.is_live():
		return
	pump(delta)


## One wire service pass plus a roster read. Public so a caller outside the
## frame loop (a scripted opener) can drive it deliberately.
func pump(delta: float) -> void:
	if _session == null:
		return
	_session.poll(delta)
	refresh()


func _on_open() -> void:
	_seat_in_canvas()
	refresh()


func _on_peer_changed(_peer_id: int) -> void:
	_notice = ""
	refresh()


func _on_roster_changed(_peers: Array) -> void:
	_on_peer_changed(0)


func _on_session_refused(reason: String) -> void:
	SkillIntentGate.clear()
	_notice = reason
	refresh()


func _exit_tree() -> void:
	SkillIntentGate.clear()
	NetDropView.unmount()
	if _session != null and _session.is_live():
		_session.close("lobby closed")


## ---- the presses ----------------------------------------------------------

func _on_host_pressed() -> void:
	press_host()


func press_host() -> void:
	if _session == null:
		return
	var port_check: String = _port_refusal()
	if port_check != "":
		_notice = port_check
		refresh()
		return
	var result: Dictionary = _session.host(_port_value())
	if not bool(result.get("ok", false)):
		_notice = str(result.get("reason", NetSession.REFUSAL_PREFIX + "host refused without a reason"))
		refresh()
		return
	SkillIntentGate.install(_session)
	# The DRAWN half of the drop mirror: a host draws its own ground and this
	# view stays empty for it, so the call is safe on both doors.
	NetDropView.mount(_session)
	_notice = ""
	refresh()


func _on_join_pressed() -> void:
	press_join()


func press_join() -> void:
	if _session == null:
		return
	var port_check: String = _port_refusal()
	if port_check != "":
		_notice = port_check
		refresh()
		return
	var address: String = _address_edit.text.strip_edges() if _address_edit != null else ""
	if address == "":
		_notice = NetSession.REFUSAL_PREFIX + "join needs an address"
		refresh()
		return
	var result: Dictionary = _session.join(address, _port_value())
	if not bool(result.get("ok", false)):
		_notice = str(result.get("reason", NetSession.REFUSAL_PREFIX + "join refused without a reason"))
		refresh()
		return
	SkillIntentGate.install(_session)
	NetDropView.mount(_session)
	_notice = ""
	refresh()


func _on_leave_pressed() -> void:
	press_leave()


func press_leave() -> void:
	if _session == null:
		return
	if not _session.is_live():
		_notice = NetSession.REFUSAL_PREFIX + "there is no session to leave"
		refresh()
		return
	_session.close("left the lobby")
	SkillIntentGate.clear()
	NetDropView.unmount()
	_notice = ""
	refresh()


## ---- the read path a test grades -----------------------------------------

func session() -> NetSession:
	return _session


func state_word() -> String:
	if _session == null:
		return "offline"
	return str(_session.status().get("role", "offline"))


func status_line() -> String:
	return _status.text if _status != null else ""


func seat_rows() -> Array:
	return _seat_rows.duplicate()


func port_text() -> String:
	return _port_edit.text if _port_edit != null else ""


func set_port_text(text: String) -> void:
	if _port_edit != null:
		_port_edit.text = text


func address_text() -> String:
	return _address_edit.text if _address_edit != null else ""


func set_address_text(text: String) -> void:
	if _address_edit != null:
		_address_edit.text = text


## ---- the render ----------------------------------------------------------

## Every visible line is read off the session, not off a second ledger: the
## roster is `peer_ids()` (host) or the reported peer id (client), and the
## notice is either the last refusal or the state's own words.
func refresh() -> void:
	if _session == null:
		return
	var status: Dictionary = _session.status()
	var role: String = str(status.get("role", "offline"))
	if _seat_list != null:
		for child in _seat_list.get_children():
			_seat_list.remove_child(child)
			child.queue_free()
	_seat_rows = []
	# One read for both roles: a host reads its own table, a client reads the
	# list the host published. A client with no copy yet holds no seat -- an
	# invented "you are peer N" row is not a roster.
	if role == "hosting" or role == "joined":
		for row in _session.roster():
			if not (row is Dictionary):
				continue
			var text: String = _seat_row_text(row)
			_seat_rows.append(text)
			_seat_list.add_child(_seat_label(text))
	var empty := _seat_rows.is_empty()
	if _seat_empty != null:
		_seat_empty.visible = empty
	if _seat_scroll != null:
		_seat_scroll.visible = not empty
	# The count is the SEATS on screen, host included: the roster is the session's
	# membership now, so counting the host out of it would undercount the room.
	if _status != null:
		if _notice != "":
			_status.text = _notice
			_status.add_theme_color_override("font_color", UIStyles.COLORS.error)
		else:
			_status.text = _state_line(role, _seat_rows.size())
			_status.remove_theme_color_override("font_color")


func _seat_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = text
	return label


## One row's words. The peer id is always shown; the claimed body is shown
## only when the peer claimed one, so a guest with no body does not read as a
## peer called "". The host's own seat says so: the row's `host` flag decides,
## not the peer id, so a re-ordered list cannot mislabel anyone.
func _seat_row_text(row: Dictionary) -> String:
	var text: String = "Peer %d" % int(row.get("peer_id", 0))
	var body: String = str(row.get("agent", ""))
	if body != "":
		text += " -- %s" % body
	if bool(row.get("host", false)):
		text += " (host)"
	return text


func _state_line(role: String, peer_count: int) -> String:
	match role:
		"hosting":
			return "Hosting on port %d, %d in this session." % [_port_value(), peer_count]
		"joining":
			return "Joining %s:%d..." % [address_text(), _port_value()]
		"joined":
			return "Joined %s:%d." % [address_text(), _port_value()]
		_:
			return "Offline. No session is running."


## ---- port law ------------------------------------------------------------

## The port the player typed, or -1 when it is not a number. Never clamped: a
## wrong port is refused by name in `_port_refusal`, not silently replaced.
func _port_value() -> int:
	if _port_edit == null:
		return -1
	var text: String = _port_edit.text.strip_edges()
	if text == "" or not text.is_valid_int():
		return -1
	return int(text)


func _port_refusal() -> String:
	if _port_edit == null:
		return NetSession.REFUSAL_PREFIX + "no port field to read"
	var text: String = _port_edit.text.strip_edges()
	if text == "":
		return NetSession.REFUSAL_PREFIX + "a port is required (1-65535)"
	if not text.is_valid_int():
		return NetSession.REFUSAL_PREFIX + "port must be a whole number 1-65535 (got '%s')" % text
	var value: int = int(text)
	if value < MIN_PORT or value > MAX_PORT:
		return NetSession.REFUSAL_PREFIX + "port %d is outside 1-65535" % value
	return ""
