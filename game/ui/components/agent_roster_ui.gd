## AgentRosterUI - the agent roster panel (MenuManager "agents").
##
## The human-facing surface for their agents' BODIES (labs/prd-agent-play.md
## sec 12, 17.2). An agent is a real player with its own body now; this panel
## is where the human sees that body's live state and re-enables an agent
## that left play (agents do NOT auto-respawn -- the human brings them back).
##
## Rows read AgentRoster.board(account): one row per attached agent, the
## handle, the seat state (seated / away / no body), and a "Re-enable"
## button that calls AgentRoster.re_enable. Refresh rides the roster's OWN
## signals -- no private polling re-read.
##
## Shell law: builds inside UIPanel's standard "Panel/Main" content box with
## an idempotent synchronous build (the ContainerUI lesson), the same shell
## the IgnoreBookUI / PremiumShopUI ride. The panel is SELF-CONTAINED on the
## visibility edge: the static MenuManager.open_menu() facade only flips
## visible (it never calls open()), so a lazily-built panel must build when
## it becomes visible -- _notification handles that, and _on_open covers the
## toggle/open() path.
##
## Round 10 polish: the pane seats and centres its board, wears live caption
## variants for the count line and the hint, the rows sit in ONE DragScroll
## body as CardPanel cards (handle, state word, one tap-floor Re-enable verb
## with its own spoken name), the empty state is the shared centred card, and
## Re-enable all is a themed GoldButton that disables when there is nothing
## to bring back.

extends "res://ui/components/ui_panel.gd"

class_name AgentRosterUI

const NotifKindScript = preload("res://core/notifications/notification_kind.gd")
const DragScroll = preload("res://ui/components/drag_scroll.gd")

## Fires whenever the panel re-renders its rows (receipt/HUD logging).
signal roster_shown(count: int)

## One authored board: wide enough for the longest handle beside its state
## word and verb, tall enough for a short list at the 1280x720 clamp. The
## rows ride a DragScroll, so the base viewport clamp shrinks the board to the
## 92% box on 800x450 while the rows scroll.
const PANEL_W: float = 440.0
const PANEL_H: float = 500.0
## One verb column: every Re-enable button shares this width.
const _ROW_VERB_MIN_X: float = 104.0
const EMPTY_TITLE: String = "No agents attached"
const EMPTY_HINT: String = "Attach an agent to this account\nto bring its body into the world."
const UNAVAILABLE_TITLE: String = "Roster unavailable"
const UNAVAILABLE_HINT: String = "No agent service is running."
## Two authored lines (not autowrap): the full hint reads on the board, with the
## same sentence on one line in the tooltip.
const HINT_TEXT: String = "Agents do not respawn on their own.\nRe-enable one to send its body back into the world."

## Build-once content refs (inside the base Panel/Main shell).
var _status_label: Label
var _rows_box: VBoxContainer
var _rows_scroll: ScrollContainer
var _hint_label: Label
var _all_button: Button
var _empty_card: CenterContainer
var _empty_title: Label
var _empty_hint: Label

## Guard against double-connections (the shell can re-_ready the same
## instance when the funnel re-opens it).
var _signals_bound: bool = false

func _setup_panel() -> void:
	set_title("Agent Roster")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

## THE ONE SEAT: the pane takes a full-canvas box so the base seat law can
## centre the board in it (the ChannelSettingsUI / IgnoreBookUI law).
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))

## The static MenuManager.open_menu() facade only flips visible; it never
## calls open(). Build + refresh the moment the panel becomes visible so a
## panel opened through that path is never an empty shell.
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and visible:
		_on_open()

## Content builds lazily here (the ContainerUI law): the base shell is
## deferred behind _ready, so a synchronous open right after add_child would
## hit a half-built panel. That is why no hook is overridden with `pass`.
func _ensure_content() -> void:
	if _rows_box != null:
		return
	if not has_node("Panel/Main"):
		_setup_base_panel()
	var main := get_node("Panel/Main") as VBoxContainer
	# Find by NAME: the rows ride inside the DragScroll body, so their path is
	# Panel/Main/RowsScroll/AgentRows, not a direct child of Main.
	var existing := main.find_child("AgentRows", true, false) as VBoxContainer
	if existing == null:
		_build_ui(main)
	else:
		_rows_box = existing
		_rows_scroll = main.find_child("RowsScroll", true, false) as ScrollContainer
		_status_label = main.find_child("Status", true, false) as Label
		_hint_label = main.find_child("Hint", true, false) as Label
		_all_button = main.find_child("ReEnableAllButton", true, false) as Button
		_empty_card = main.find_child("EmptyState", true, false) as CenterContainer
		_empty_title = main.find_child("EmptyTitle", true, false) as Label
		_empty_hint = main.find_child("EmptyHint", true, false) as Label
	_bind_roster_signals()

func _build_ui(shell: VBoxContainer) -> void:
	shell.add_theme_constant_override("separation", UIStyles.space("sm"))

	# The count line: one neutral caption sentence, a polite live region so a
	# change of the roster is spoken.
	_status_label = Label.new()
	_status_label.name = "Status"
	_status_label.theme_type_variation = "CaptionLabel"
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UIStyles.set_live_region(_status_label)
	shell.add_child(_status_label)

	# The rows ride ONE drag-scroll body (the shared law), so a small canvas
	# scrolls them instead of growing the board past the viewport clamp.
	_rows_scroll = DragScroll.new()
	_rows_scroll.name = "RowsScroll"
	_rows_scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 3)
	shell.add_child(_rows_scroll)

	_rows_box = VBoxContainer.new()
	_rows_box.name = "AgentRows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	_rows_scroll.set_content(_rows_box)

	# Empty state: the shared centred card (gold title, caption hint). Two
	# authored hint lines (not autowrap): a wrapped label measures one word
	# per line at width 0 and that minimum size grew the board before layout.
	_empty_card = CenterContainer.new()
	_empty_card.name = "EmptyState"
	_empty_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyCard"
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 300.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_card.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	card.add_child(box)
	_empty_title = Label.new()
	_empty_title.name = "EmptyTitle"
	_empty_title.text = EMPTY_TITLE
	_empty_title.tooltip_text = EMPTY_TITLE
	UIStyles.apply_panel_title(_empty_title)
	_empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(_empty_title)
	_empty_hint = Label.new()
	_empty_hint.name = "EmptyHint"
	_empty_hint.text = EMPTY_HINT
	_empty_hint.tooltip_text = "Attach an agent to this account to bring its body into the world."
	_empty_hint.theme_type_variation = "CaptionLabel"
	_empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_empty_hint)
	_empty_card.visible = false
	shell.add_child(_empty_card)

	# Footer verb row: the bulk action sits at the trailing edge as the themed
	# forward verb (GoldButton), named for the screen reader.
	var all_row := HBoxContainer.new()
	all_row.name = "AllRow"
	all_row.add_theme_constant_override("separation", UIStyles.space("xs"))
	shell.add_child(all_row)
	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	all_row.add_child(spacer)
	_all_button = create_accessible_button("Re-enable all",
		"Bring every attached agent's body back into the world.")
	_all_button.name = "ReEnableAllButton"
	_all_button.theme_type_variation = "GoldButton"
	_all_button.custom_minimum_size = Vector2(
		_ROW_VERB_MIN_X + float(UIStyles.space("lg")),
		maxf(36.0, UIStyles.tap_floor()))
	_all_button.pressed.connect(_on_re_enable_all_pressed)
	all_row.add_child(_all_button)

	# The hint is metadata: the CaptionLabel variation owns its size and muted
	# ink. Two authored lines show the whole sentence on the board (a wrapped
	# label measured one word per line at width 0 and grew the plate past the
	# clamp); the tooltip carries the same sentence as one line.
	_hint_label = Label.new()
	_hint_label.name = "Hint"
	_hint_label.text = HINT_TEXT
	_hint_label.theme_type_variation = "CaptionLabel"
	_hint_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint_label.tooltip_text = HINT_TEXT.replace("\n", " ")
	shell.add_child(_hint_label)

## Refresh rides the roster's own state signals (no private polling re-read).
func _bind_roster_signals() -> void:
	if _signals_bound:
		return
	var roster := _roster()
	if roster == null:
		return
	for sig in ["agent_attached", "agent_detached", "agent_seated", "agent_unseated",
			"agent_despawned", "agent_despawn_refused"]:
		if roster.has_signal(sig) and not roster.is_connected(sig, _on_roster_changed):
			roster.connect(sig, _on_roster_changed)
	_signals_bound = true

func _on_roster_changed(_a = null, _b = null, _c = null) -> void:
	_refresh()

## UIPanel open path (menu_manager's _open_panel calls open(pid)).
func _on_open() -> void:
	_ensure_content()
	_seat_in_canvas()
	_refresh()

func _refresh() -> void:
	if _rows_box == null:
		return
	# Remove synchronously (queue_free alone is deferred): two refreshes in
	# one frame would otherwise leave a stale row holding the "Row_<handle>"
	# name, and Godot would auto-rename the fresh row -- the receipt then
	# reads the wrong node. remove_child clears the name immediately; the
	# node still frees safely behind queue_free.
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()

	var roster := _roster()
	if roster == null or not roster.has_method("board"):
		if _status_label:
			_status_label.text = "The roster is closed (service unavailable)."
		_show_empty(true, UNAVAILABLE_TITLE, UNAVAILABLE_HINT)
		if _all_button != null:
			_all_button.disabled = true
		return

	var account := _account_id()
	var board: Dictionary = roster.board(account)
	var agents: Array = board.get("agents", [])
	if _status_label:
		_status_label.text = "Agents: %d / %d slots  -  %d free" % [
			int(board.get("used_slots", 0)),
			int(board.get("effective_slots", 0)),
			int(board.get("available_slots", 0)),
		]
	if _all_button != null:
		_all_button.disabled = agents.is_empty()
	if agents.is_empty():
		# A centered empty card, the same shape Guild and Party use, instead
		# of a lone line at the top of a blank panel.
		_show_empty(true, EMPTY_TITLE, EMPTY_HINT)
		roster_shown.emit(0)
		return
	_show_empty(false, EMPTY_TITLE, EMPTY_HINT)
	if _rows_scroll != null and is_instance_valid(_rows_scroll):
		_rows_scroll.scroll_vertical = 0
	for handle in agents:
		_add_row(String(handle))
	roster_shown.emit(agents.size())

## One face at a time: the empty card takes the scroll body's place when there
## is nothing to list.
func _show_empty(empty: bool, title: String, hint: String) -> void:
	if _rows_scroll != null and is_instance_valid(_rows_scroll):
		_rows_scroll.visible = not empty
	if _empty_card != null and is_instance_valid(_empty_card):
		_empty_card.visible = empty
	if _empty_title != null:
		_empty_title.text = title
		_empty_title.tooltip_text = title
	if _empty_hint != null:
		_empty_hint.text = hint
		_empty_hint.tooltip_text = hint.replace("\n", " ")

## One attached agent as a row card: the handle (one line, ellipsized, full
## name on hover), its live state word in the semantic ink, and one tap-floor
## GhostButton verb with its own spoken name.
func _add_row(handle: String) -> void:
	var state := _row_state(handle)
	var state_text := String(state.get("label", "no body"))
	var card := PanelContainer.new()
	card.name = "Row_%s" % handle
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_child(card)

	var row := HBoxContainer.new()
	row.name = "RowBody"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	card.add_child(row)

	var name_label := Label.new()
	name_label.name = "RowHandle"
	name_label.text = handle
	name_label.tooltip_text = handle
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	name_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	row.add_child(name_label)

	var state_label := Label.new()
	state_label.name = "RowState"
	state_label.text = state_text
	state_label.theme_type_variation = "CaptionLabel"
	state_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state_label.add_theme_color_override("font_color", _state_color(state_text))
	row.add_child(state_label)

	var re_btn := create_accessible_button("Re-enable",
		"Send this agent's body back into the world.")
	re_btn.name = "RowButton"
	re_btn.theme_type_variation = "GhostButton"
	re_btn.custom_minimum_size = Vector2(_ROW_VERB_MIN_X, maxf(36.0, UIStyles.tap_floor()))
	UIStyles.apply_accessibility(re_btn, "Re-enable %s" % handle,
		"Sends this agent's body back into the world.")
	re_btn.pressed.connect(_on_re_enable_pressed.bind(handle))
	row.add_child(re_btn)

## The live state of one attached agent, read from the world's own truth:
##   seated  - a live body AND in the human's party
##   away    - a live body, but not in the party
##   no body - attached, but no live body (needs a re-enable)
func _row_state(handle: String) -> Dictionary:
	var bodies := _svc("AgentBodyService")
	var has_body: bool = bodies != null and bodies.has_method("body_for") and bodies.body_for(handle) != null
	var seated := false
	if has_body:
		var eid := _agent_entity(handle)
		var ps := _svc("PartyService")
		if eid != "" and ps != null and ps.has_method("get_player_party"):
			seated = not (ps.get_player_party(eid) as Dictionary).is_empty()
	var label := "no body"
	if has_body and seated:
		label = "seated"
	elif has_body:
		label = "away"
	return {"has_body": has_body, "seated": seated, "label": label}

func _state_color(label: String) -> Color:
	match label:
		"seated":
			return UIStyles.COLORS.success
		"away":
			return UIStyles.COLORS.warning
		_:
			return UIStyles.COLORS.text_secondary

## Receipt convenience: is a row present for this handle? Old rows linger a
## frame (queue_free is deferred), so read the LAST matching row -- the
## freshest one.
func shows_entry(handle: String) -> bool:
	return row_state_for(handle) != ""

## Receipt convenience: the freshest row's state text for a handle, or "".
func row_state_for(handle: String) -> String:
	var row := _freshest_row(handle)
	if row == null:
		return ""
	var st := row.find_child("RowState", true, false) as Label
	return str(st.text) if st != null else ""

## Receipt convenience: the freshest row's Re-enable button for a handle.
func button_for(handle: String) -> Button:
	var row := _freshest_row(handle)
	if row == null:
		return null
	return row.find_child("RowButton", true, false) as Button

## The freshest row whose node name is Row_<handle> (the row card).
func _freshest_row(handle: String) -> Node:
	if _rows_box == null:
		return null
	var children := _rows_box.get_children()
	var want := "Row_%s" % handle
	for i in range(children.size() - 1, -1, -1):
		if str(children[i].name) == want:
			return children[i]
	return null

func _on_re_enable_pressed(handle: String) -> void:
	var roster := _roster()
	if roster == null or not roster.has_method("re_enable"):
		return
	var result: Dictionary = roster.re_enable(_account_id(), handle)
	_notify_re_enable(handle, result)
	_refresh()

func _on_re_enable_all_pressed() -> void:
	var roster := _roster()
	if roster == null or not roster.has_method("re_enable_all"):
		return
	var result: Dictionary = roster.re_enable_all(_account_id())
	var back: int = (result.get("re_enabled", []) as Array).size()
	var refused: int = (result.get("refused", []) as Array).size()
	_toast("Brought %d agent(s) back into the world (%d refused)." % [back, refused])
	_refresh()

func _notify_re_enable(handle: String, result: Dictionary) -> void:
	if bool(result.get("ok", false)):
		if bool(result.get("already", false)):
			_toast("%s is already in the world." % handle)
		else:
			_toast("%s is back in the world." % handle)
	else:
		_toast("%s: %s" % [handle, str(result.get("reason", "could not re-enable"))])

func _toast(message: String) -> void:
	var ns := _svc("NotificationService")
	if ns == null or not ns.has_method("notify"):
		return
	# The dedupe key carries the MESSAGE, not a fixed name: a fixed key lets
	# the 5s window swallow the next honest answer.
	ns.notify(
		NotifKindScript.NotifKind.CUSTOM,
		message,
		"AgentRosterUI",
		"agent_roster_%s" % message.hash(),
		{},
		_account_id()
	)

func _agent_entity(handle: String) -> String:
	var coord := _svc("AgentCoordinator")
	if coord == null or not coord.has_method("get_agent"):
		return ""
	var rec: Dictionary = coord.get_agent(handle)
	return String(rec.get("entity_id", ""))

## The human's account (the panel's owner). "" degrades to an empty roster.
func _account_id() -> String:
	var ls := _svc("LoginService")
	if ls != null and ls.has_method("get_current_account_id"):
		return str(ls.call("get_current_account_id"))
	return ""

func _roster() -> Node:
	return _svc("AgentRoster")

## Runtime service resolution (the parse-law: a parse-time preload of a game
## script fights the autoload registration order in script-mode receipts).
func _svc(name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(name))
