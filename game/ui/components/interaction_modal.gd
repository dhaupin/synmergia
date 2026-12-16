## InteractionModal - an in-canvas modal dialog (play-test round 9)
##
## Replaces native AcceptDialog / ConfirmationDialog popups, whose
## close buttons never receive touches in the embedded web canvas
## (round 9: the Add Friend dialog's X was dead and the dialog was
## unclosable -- the user had to exit the whole game). Everything here
## is plain Control nodes in the opener's CanvasLayer, so touch input
## behaves like every other panel.
##
## Modals self-register with MenuManager's INTERACTION STACK: the back
## gesture (ESC / Android back / web back / the on-screen Back button)
## closes the topmost interaction before touching panels, and the
## permanent Back button appears while any interaction is live.
##
## Two more laws, both learned from the exit question (which used to be a
## hand-built copy of this dialog inside MenuManager):
##   * the VEIL is the SCREEN. The modal joins the host's CanvasLayer, never
##     the host Control, so a 300 px panel cannot leave the world undimmed and
##     clickable around an "are you sure" question;
##   * the DOOR is a themed button. OK is `PrimaryButton` (`DangerButton` when
##     the verb destroys something), Cancel is `GhostButton`. A plain Button
##     here made "Remove Friend" and "Exit" look like every other action.
##
## No UTF-8, tabs only.
## class_name is REQUIRED here: the static factory annotates its
## return type, and callers invoke the global class directly.
extends Control
class_name InteractionModal

const UIStyles = preload("res://ui/components/ui_styles.gd")
## NOTE: menu_manager.gd is resolved with RUNTIME load(), never
## preload(): menu_manager load-time-preloads the social panels, so a
## preload here would close a menu_manager -> friends_list -> here ->
## menu_manager cycle (parse error in all three files).

signal closed

var _on_confirm: Callable = Callable()
var _input_field: LineEdit = null
var _registered_with: Node = null
var _confirm_btn: Button = null
var _title_text: String = ""
var _body_text: String = ""
## Where focus was before the modal opened, so it can go back there.
var _focus_return: Control = null
## A content dialog focuses its first row, not its OK: the rows ARE the dialog.
var _has_content := false
## close_modal can be reached twice (OK then a queued back gesture); one door.
var _closing := false


## Show a modal. host = the node whose CanvasLayer the modal joins
## (pass a MenuManager child like a panel, or any node inside one).
## on_confirm receives the trimmed input text ("" when show_input is
## false). Returns the modal so callers can await `closed`.
## NOTE the absence of any self-name reference (no "-> InteractionModal"
## return annotation, no InteractionModal.new()): in --script mode the
## global class cache can be stale for a brand-new class_name and the
## self-identifier would not resolve. new() inside a static resolves
## to this script in every mode.
static func show_modal(host: Node, title_text: String, body_text: String,
		confirm_text: String = "OK", show_input: bool = false,
		on_confirm: Callable = Callable(), destructive: bool = false):
	return show_content(host, title_text, body_text, Callable(), confirm_text,
			true, show_input, on_confirm, destructive)


## The general door. `body_builder(content, modal)` fills a VBoxContainer with
## the rows the dialog is FOR -- a picker, a set of actions -- so a content
## dialog is a modal too instead of a native popup. An empty `confirm_text`
## hides OK and `with_cancel = false` hides Cancel; the X always closes, so a
## modal is never a dead end.
## The builder runs while the modal is still off-tree; it must only create
## nodes and connect signals (a handler that needs the modal uses its second
## argument).
static func show_content(host: Node, title_text: String, body_text: String,
		body_builder: Callable = Callable(), confirm_text: String = "OK",
		with_cancel: bool = true, show_input: bool = false,
		on_confirm: Callable = Callable(), destructive: bool = false):
	var modal = new()
	modal._on_confirm = on_confirm
	modal._build(title_text, body_text, confirm_text, show_input, body_builder,
			with_cancel, destructive)
	_layer_for(host).add_child(modal)
	modal._register()
	return modal


## The node the veil must cover: the nearest CanvasLayer above the host. A
## panel is a rectangle in that layer, and a modal opened from a 300 px panel
## used to inherit the panel's rect -- the world stayed bright around the
## question, and a tap outside the panel reached the game behind the veil.
## Falls back to the host itself (a modal opened from a bare Control).
static func _layer_for(host: Node) -> Node:
	var node := host
	while node != null:
		if node is CanvasLayer:
			return node
		node = node.get_parent()
	return host


func _build(title_text: String, body_text: String, confirm_text: String,
		show_input: bool, body_builder: Callable = Callable(),
		with_cancel: bool = true, destructive: bool = false) -> void:
	_title_text = title_text
	_body_text = body_text
	# Panels in the MenuManager layer sit at z 500+ (stacked panels push each
	# other up), so a modal at z 0 drew and took input UNDER the panel that
	# opened it (the Bank deposit picker was invisible behind the vault). The
	# modal stays above every panel and below toasts (z 1000).
	z_index = 900
	# A CanvasLayer does not carry the window theme down. Without this the
	# modal rendered on Godot's stock theme: the dialog plate was transparent
	# and its controls were unstyled. Take the one root theme OBJECT, as every
	# UIPanel does.
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null and tree.root.theme != null:
		theme = tree.root.theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = UIStyles.scrim()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dim.grow_vertical = Control.GROW_DIRECTION_BOTH
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	# CenterContainer does the centering -- never hand-place a
	# center-anchored box (the round-7 frozen-offsets trap).
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center.grow_vertical = Control.GROW_DIRECTION_BOTH
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)

	var box := PanelContainer.new()
	box.name = "DialogBox"
	box.custom_minimum_size = Vector2(520, 0)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", UIStyles.space("xl"))
	margin.add_theme_constant_override("margin_top", UIStyles.space("lg"))
	margin.add_theme_constant_override("margin_right", UIStyles.space("xl"))
	margin.add_theme_constant_override("margin_bottom", UIStyles.space("xl"))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", UIStyles.space("lg"))

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A long title wraps inside its column instead of squeezing the X off.
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size.x = 0
	title.add_theme_font_size_override("font_size", UIStyles.font_rung("display"))
	title.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	var x_btn := Button.new()
	x_btn.name = "CloseButton"
	x_btn.text = "X"
	x_btn.custom_minimum_size = Vector2(56, 48)
	x_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))
	# Focusable, not decorative: round 9 made the X touchable, and leaving it
	# FOCUS_NONE made the ONLY way out of the dialog unreachable by keyboard.
	# Its name is spelled out because a reader would say "ex".
	UIStyles.apply_accessibility(x_btn, "Close dialog", "Closes this dialog without making a change")
	x_btn.pressed.connect(close_modal)
	header.add_child(title)
	header.add_child(x_btn)

	var body := Label.new()
	body.text = body_text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(440, 0)
	body.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))

	v.add_child(header)
	# An info dialog's text IS the body; a menu's body may be empty (its rows
	# say it), and an empty Label is still a gap in the layout.
	body.visible = body_text.strip_edges() != ""
	v.add_child(body)

	_has_content = body_builder.is_valid()
	if _has_content:
		var content := VBoxContainer.new()
		content.name = "Content"
		content.add_theme_constant_override("separation", UIStyles.space("sm"))
		v.add_child(content)
		body_builder.call(content, self)

	if show_input:
		_input_field = LineEdit.new()
		_input_field.placeholder_text = "player name"
		_input_field.custom_minimum_size = Vector2(0, 52)
		_input_field.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))
		# A placeholder is a hint, not a label: it disappears on the first
		# keystroke, so the field carries its own name.
		UIStyles.apply_accessibility(_input_field, "Player name")
		# Enter performs the modal's own action: a single-field dialog that
		# ignored Return made the player reach for the mouse.
		_input_field.text_submitted.connect(func(_text: String) -> void: _confirm())
		v.add_child(_input_field)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", UIStyles.space("lg"))
	if with_cancel:
		var cancel := Button.new()
		# A secondary verb: the ghost variation, not a plain Button.
		cancel.theme_type_variation = "GhostButton"
		cancel.text = "Cancel"
		cancel.custom_minimum_size = Vector2(140, 54)
		cancel.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))
		UIStyles.apply_accessibility(cancel, "Cancel")
		cancel.pressed.connect(close_modal)
		buttons.add_child(cancel)
	if confirm_text != "":
		var ok := Button.new()
		# The door says what the verb does: destroying is the danger variation.
		ok.theme_type_variation = "DangerButton" if destructive else "PrimaryButton"
		ok.text = confirm_text
		ok.custom_minimum_size = Vector2(140, 54)
		ok.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))
		UIStyles.apply_accessibility(ok, confirm_text)
		ok.pressed.connect(_confirm)
		_confirm_btn = ok
		buttons.add_child(ok)
	if buttons.get_child_count() > 0:
		v.add_child(buttons)

	margin.add_child(v)
	box.add_child(margin)
	center.add_child(box)


func _register() -> void:
	var mm = _menu_manager()
	if mm != null and mm.has_method("push_interaction"):
		mm.push_interaction(self)
		_registered_with = mm
	# A modal is put over whatever the user was reading: it is never navigated
	# to, so it is never read. Announce it, then take focus (the field when
	# there is one, else the first row of the content, else the primary
	# action), and give focus back on close.
	_announce_open()
	var vp := get_viewport()
	if vp != null:
		_focus_return = vp.gui_get_focus_owner()
	var target: Control = _input_field
	if target == null and _has_content:
		target = _first_focusable(self)
	if target == null:
		target = _confirm_btn
	if target != null:
		target.call_deferred("grab_focus")


## Depth-first first focus stop, skipping this modal's own X (it is reachable
## by Tab; the thing the dialog is FOR should be first).
func _first_focusable(from: Node) -> Control:
	for child in from.get_children():
		if not (child is Control):
			continue
		var c: Control = child
		if not c.visible:
			continue
		if c.name == "CloseButton":
			continue
		if c.focus_mode != Control.FOCUS_NONE:
			return c
		var deep := _first_focusable(c)
		if deep != null:
			return deep
	return null


func _announce_open() -> void:
	var text := _title_text
	if _body_text.strip_edges() != "":
		text = "%s. %s" % [_title_text, _body_text]
	var svc := get_node_or_null("/root/A11yService")
	if svc != null and svc.has_method("announce"):
		svc.announce(text, UIStyles.LIVE_ASSERTIVE, "modal")



func _menu_manager() -> Node:
	# Same resolution the settings panel uses (the script's instance
	# singleton -- MenuManager is a HUD-scoped CanvasLayer, not an
	# autoload), but through runtime load() to break the preload cycle
	# (see the NOTE at the top).
	var script = load("res://ui/components/menu_manager.gd")
	if script == null:
		return null
	var mm = script.instance
	return mm if is_instance_valid(mm) else null


func close_modal() -> void:
	if _closing:
		return
	_closing = true
	if _registered_with != null and is_instance_valid(_registered_with):
		if _registered_with.has_method("pop_interaction"):
			_registered_with.pop_interaction(self)
	# Focus goes back where it came from: closing a dialog must not dump a
	# keyboard user at the top of the screen.
	if _focus_return != null and is_instance_valid(_focus_return) and _focus_return.is_inside_tree():
		_focus_return.call_deferred("grab_focus")
	closed.emit()
	queue_free()


func _confirm() -> void:
	var text := ""
	if _input_field != null:
		text = _input_field.text.strip_edges()
	if _on_confirm.is_valid():
		_on_confirm.call(text)
	close_modal()
