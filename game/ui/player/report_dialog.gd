## ReportDialog - the player report form opened from the targeting action.
extends "res://ui/components/ui_panel.gd"
class_name ReportDialog

const ReportKind = preload("res://core/admin/player_reporter.gd")
const DragScroll = preload("res://ui/components/drag_scroll.gd")

## The authored board. Wide enough for one type label with its padding at the
## label rung; the seat law shrinks it to the 92% box on a smaller viewport and
## the one scroll body absorbs the form.
const PANEL_W: float = 560.0
const PANEL_H: float = 480.0
## Authored minimum width for wrapping text inside the form: a wrapped Label
## measured at width 0 reports a one-character column's height (the old
## description grew this plate to 1799 px), so the help and status lines name
## the column they really live in before the first layout pass. Six lg rungs
## (96 px) less than the board is the body column after the panel padding,
## the scrollbar lane and a word of slack.
const FORM_TEXT_MIN_W: float = PANEL_W - 96.0

func _reporter() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerReporter")) if tree and tree.root else null

func _securityservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("SecurityService")) if tree and tree.root else null

## ReportDialog - Modal dialog for submitting player reports
## Migrated onto UIPanel base class.

# _securityservice() is an autoload singleton. It is accessed bare so
# the singleton instance is used -- preloading it here would shadow
# the singleton and make _securityservice().validate_message(...) resolve
# to the class (non-static method), which the parser rejects.
#
# UIPanel is also preloaded here because the base class is referenced
# by name in this file's body; the string-path extends above already
# loads it at parse time, so this const is redundant but harmless.
const UIPanel = preload("res://ui/components/ui_panel.gd")
const MAX_TARGET_LENGTH: int = 32
const MAX_DESCRIPTION_LENGTH: int = 2000

var _reporter_id: String = ""
var _target_player: String = ""
var _report_type: int = ReportKind.ReportType.ABUSE
var _submit_cooldown: float = 0.0
var _cooldown_duration: float = 60.0
var _max_reports_per_hour: int = 10

var _title_label: Label
var _target_field: LineEdit
var _description_field: TextEdit
## The selectable report-type group (one TabButton stop per taxonomy entry in
## one ButtonGroup) and its stop map: type value -> Button.
var _type_options: GridContainer
var _type_buttons: Dictionary = {}
var _type_group: ButtonGroup
var _form_scroll: ScrollContainer
var _submit_btn: Button
var _cancel_btn: Button
var _cooldown_label: Label
var _help_label: Label
var _target_label: Label
## A success notice must stay on screen until the dialog closes: the cooldown
## countdown used to overwrite "Report submitted" in the very next frame.
var _notice_showing: bool = false
## The cooldown second the status line last painted. The countdown runs only
## while a cooldown is live, and a frame inside the same second writes nothing.
var _cooldown_shown_sec: int = -1

signal report_submitted(type: int, data: Dictionary)
signal closed()  # Alias of panel_closed for back-compat.
signal rate_limited(remaining_seconds: float)

func _ready() -> void:
	super._ready()
	panel_closed.connect(func() -> void: closed.emit())
	set_process(false)

func _setup_panel() -> void:
	set_title("Submit Report")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

## THE ONE SEAT: the pane takes a full-canvas box so the base seat law can
## centre the board in it. Without this the bare Control under the CanvasLayer
## was 0x0, the centred board hung from the glass corner, the Overlay scrim had
## nothing to dim, and the wrapped description grew the plate to 1799 px tall.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))

func _on_open() -> void:
	_seat_in_canvas()
	if _form_scroll != null:
		_form_scroll.scroll_vertical = 0

## A red-bordered sheet marks a report; re-style the base box rather than
## building a second one.
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background, UIStyles.COLORS.error, 3))
	return panel

## One heading style for the form's three groups ("Report Type", "Player Name",
## "Description"): the gold label rung the other boards use for a section.
func _section_heading(text: String, node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	return label

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# The form is ONE drag-scroll body, so the board keeps its authored height
	# on 1280x720 and still fits the 92% viewport clamp on 800x450. The status
	# line and the two verbs stay pinned under the scroll, always reachable.
	var scroll := DragScroll.new()
	scroll.name = "FormScroll"
	scroll.custom_minimum_size = Vector2(0.0, float(UIStyles.space("xl") * 5))
	main.add_child(scroll)
	_form_scroll = scroll
	# Reserve the scrollbar's lane so long lines do not clip under the bar.
	var gutter := MarginContainer.new()
	gutter.name = "FormGutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	scroll.add_child(gutter)
	var body := VBoxContainer.new()
	body.name = "FormBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", int(UIStyles.space("sm")))
	gutter.add_child(body)

	# --- Report type: one stop per taxonomy entry (the reporter's own table),
	# in ONE ButtonGroup. The TabButton variation paints the pressed stop with
	# the surface and gold rule, so the current pick is the lit row.
	body.add_child(_section_heading("Report Type", "TypeHeading"))
	_type_group = ButtonGroup.new()
	# Two columns keep all six type stops, the player name field and the top of
	# the description on screen at 1280x720 without scrolling. A single column
	# pushed both text fields below the fold and started on a clipped heading.
	_type_options = GridContainer.new()
	_type_options.name = "TypeOptions"
	_type_options.columns = 2
	_type_options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type_options.add_theme_constant_override("h_separation", int(UIStyles.space("xs")))
	_type_options.add_theme_constant_override("v_separation", int(UIStyles.space("xs")))
	body.add_child(_type_options)
	for report_type in ReportKind.types():
		var picked_label: String = ReportKind.label(report_type)
		var stop := UIStyles.create_tab_button(picked_label)
		stop.name = "TypeOption%d" % int(report_type)
		stop.button_group = _type_group
		stop.button_pressed = int(report_type) == _report_type
		stop.alignment = HORIZONTAL_ALIGNMENT_LEFT
		stop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stop.custom_minimum_size = Vector2(0.0, UIStyles.tap_floor())
		# The labels are long: an ellipsis keeps the board at its authored
		# width at every text scale, while the full words stay in the tooltip
		# and the spoken name.
		stop.clip_text = true
		stop.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		stop.tooltip_text = picked_label
		UIStyles.apply_accessibility(stop, picked_label, "Select this report type.")
		stop.pressed.connect(_on_type_option_pressed.bind(int(report_type)))
		_type_options.add_child(stop)
		_type_buttons[int(report_type)] = stop

	# --- Target player (shown only for the types that need one).
	_target_label = _section_heading("Player Name", "TargetLabel")
	body.add_child(_target_label)

	_target_field = LineEdit.new()
	_target_field.name = "TargetField"
	_target_field.placeholder_text = "Enter player name..."
	_target_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_target_field.custom_minimum_size.y = UIStyles.tap_floor()
	UIStyles.apply_accessibility(_target_field, "Player Name",
		"The player this report is about.")
	body.add_child(_target_field)

	# --- Description.
	body.add_child(_section_heading("Description", "DescriptionHeading"))

	_description_field = TextEdit.new()
	_description_field.name = "DescriptionField"
	_description_field.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 10), float(UIStyles.space("xl") * 6))
	_description_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# FILL, not EXPAND: inside a scroll body an expanding TextEdit grows the
	# content instead of the viewport, and its wrapped minimum height fed the
	# old 1799 px plate.
	_description_field.size_flags_vertical = Control.SIZE_FILL
	_description_field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_description_field.placeholder_text = "Describe the issue in detail..."
	UIStyles.apply_accessibility(_description_field, "Report description",
		"Describe the issue in detail. Ten characters or more.")
	body.add_child(_description_field)

	_help_label = Label.new()
	_help_label.name = "HelpLabel"
	_help_label.text = "Include any evidence, witnesses, or steps to reproduce."
	# The theme's caption variation owns the muted ink; the help line wraps
	# inside the card instead of running past the right edge.
	_help_label.theme_type_variation = "CaptionLabel"
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.custom_minimum_size.x = FORM_TEXT_MIN_W
	_help_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_help_label)

	# The picker, the target field and the help line all describe ONE type; the
	# record paints them together so the initial state cannot disagree.
	_apply_type_record()

	# --- Status line (refusal, cooldown, success), pinned under the scroll so
	# a message never pushes the verbs out of the board.
	_cooldown_label = Label.new()
	_cooldown_label.name = "CooldownLabel"
	_cooldown_label.text = ""
	_cooldown_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	# A refusal or cooldown sentence is longer than the board; wrap it instead
	# of letting it run past the right edge, and hide the row when it is empty.
	_cooldown_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cooldown_label.custom_minimum_size.x = FORM_TEXT_MIN_W
	_cooldown_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cooldown_label.visible = false
	UIStyles.set_live_region(_cooldown_label, UIStyles.LIVE_ASSERTIVE)
	main.add_child(_cooldown_label)

	var btn_container := HBoxContainer.new()
	btn_container.name = "Actions"
	btn_container.alignment = BoxContainer.ALIGNMENT_END
	btn_container.add_theme_constant_override("separation", int(UIStyles.space("sm")))
	main.add_child(btn_container)

	_cancel_btn = Button.new()
	_cancel_btn.name = "CancelButton"
	_cancel_btn.text = "Cancel"
	_cancel_btn.theme_type_variation = "GhostButton"
	_cancel_btn.custom_minimum_size = Vector2(0.0, UIStyles.tap_floor())
	UIStyles.apply_accessibility(_cancel_btn, "Cancel report",
		"Close this dialog without sending the report.")
	_cancel_btn.pressed.connect(close)
	btn_container.add_child(_cancel_btn)

	_submit_btn = Button.new()
	_submit_btn.name = "SubmitButton"
	_submit_btn.text = "Submit Report"
	_submit_btn.theme_type_variation = "PrimaryButton"
	_submit_btn.custom_minimum_size = Vector2(0.0, UIStyles.tap_floor())
	UIStyles.apply_accessibility(_submit_btn, "Submit Report",
		"Send this report to the moderators.")
	_submit_btn.pressed.connect(_on_submit)
	btn_container.add_child(_submit_btn)


## The title IS a panel heading and changes with the report type, so this keeps
## a handle on the row the base built and _apply_type_record rewrites it.
func _setup_standard_header() -> void:
	super._setup_standard_header()
	_title_label = get_panel().get_node_or_null("Main/Header/Title") as Label


## A type stop was picked: the group owns the lit row, this owns the state.
## A script-driven press (a11y activate) does not toggle the button itself, so
## the pressed flag is set here too -- pointer and script land on one pick.
func _on_type_option_pressed(type: int) -> void:
	_report_type = type
	var stop: Button = _type_buttons.get(type)
	if stop != null and is_instance_valid(stop):
		stop.button_pressed = true
	_apply_type_record()


## The one place a type's record reaches the widgets. The dialog used to carry
## a six-branch match doing exactly this, and a type outside the match (OTHER)
## left the previous type's title and target field in place.
func _apply_type_record() -> void:
	var rec := ReportKind.record(_report_type)
	var title := str(rec.get("title", "Submit Report"))
	var needs_target := bool(rec.get("needs_target", false))
	var help := str(rec.get("help", ""))
	if _title_label:
		_title_label.text = title
	if _target_field:
		_target_field.visible = needs_target
	if _target_label:
		_target_label.visible = needs_target
	if _description_field:
		_description_field.placeholder_text = str(rec.get("placeholder", "Describe the issue in detail..."))
	if _help_label:
		_help_label.text = help
		_help_label.visible = help != ""
	# One lit stop: the ButtonGroup unpresses every other stop when the chosen
	# one is pressed, so two rows can never both read as picked.
	for report_type in _type_buttons.keys():
		var stop: Button = _type_buttons[report_type]
		if stop != null and is_instance_valid(stop):
			stop.set_pressed_no_signal(int(report_type) == _report_type)


func _on_submit() -> void:
	if not _check_rate_limit():
		return

	var description: String = _description_field.text.strip_edges()

	if description == "":
		_show_error("Please enter a description")
		return

	if description.length() < 10:
		_show_error("Description too short. Please provide more detail.")
		return

	# Security: Validate description length
	if description.length() > MAX_DESCRIPTION_LENGTH:
		_show_error("Description too long (max %d characters)" % MAX_DESCRIPTION_LENGTH)
		return

	# Security: Validate via _securityservice() if available
	if _securityservice():
		var validation = _securityservice().validate_message(description, _reporter_id)
		if not validation.valid:
			_show_error("Invalid input: " + validation.reason)
			return

	var target: String = _target_field.text.strip_edges()

	if _report_type == ReportKind.ReportType.ABUSE or _report_type == ReportKind.ReportType.EXPLOIT:
		if target == "":
			_show_error("Please enter a player name")
			return

		# Security: Validate target name length
		if target.length() > MAX_TARGET_LENGTH:
			_show_error("Player name too long")
			return

		# Security: Validate target name via _securityservice()
		if _securityservice():
			var target_validation = _securityservice().validate_player_name(target)
			if not target_validation.valid:
				_show_error("Invalid player name: " + target_validation.reason)
				return

	var data: Dictionary = {
		"description": description,
		"target": target,
	}

	if _reporter():
		# _report_type IS the service's enum value: the dialog used to keep a
		# private copy and translate it through a match here, which is how the
		# two spellings (PLAYER_ABUSE vs ABUSE) could drift apart.
		var result: Dictionary = _reporter().submit_report(_reporter_id, _report_type, data)

		if result.get("success", false):
			_start_cooldown()
			_show_success("Report submitted successfully. Thank you!")
			report_submitted.emit(_report_type, data)
			await get_tree().create_timer(1.5).timeout
			close()
		else:
			_show_error(result.get("message", "Failed to submit report"))
	else:
		_show_error("Report system not available")
		report_submitted.emit(_report_type, data)
		close()

func _check_rate_limit() -> bool:
	if _submit_cooldown > 0:
		_show_error("Please wait %d seconds before submitting another report" % int(_submit_cooldown))
		rate_limited.emit(_submit_cooldown)
		return false
	return true

func _start_cooldown() -> void:
	_submit_cooldown = _cooldown_duration
	_cooldown_shown_sec = -1
	set_process(true)

func _update_cooldown_display() -> void:
	if _submit_cooldown > 0:
		var secs: int = int(_submit_cooldown)
		if _cooldown_label and not _notice_showing and _cooldown_shown_sec != secs:
			_cooldown_shown_sec = secs
			_cooldown_label.text = "Cooldown: %ds" % secs
			_cooldown_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
			_cooldown_label.visible = true
		if _submit_btn:
			_submit_btn.disabled = true
	else:
		_cooldown_shown_sec = -1
		if _cooldown_label and not _notice_showing:
			_cooldown_label.text = ""
			_cooldown_label.visible = false
		if _submit_btn: _submit_btn.disabled = false

func _process(delta: float) -> void:
	if _submit_cooldown <= 0.0:
		set_process(false)
		return
	_submit_cooldown = max(0.0, _submit_cooldown - delta)
	_update_cooldown_display()
	if _submit_cooldown <= 0.0:
		set_process(false)

## The status line is a plain Label, not BBCode: the old text wrapped the
## sentence in a [color] tag, so the player read the markup on screen.
func _show_error(message: String) -> void:
	if _cooldown_label:
		_cooldown_label.text = message
		_cooldown_label.add_theme_color_override("font_color", UIStyles.COLORS.error)
		_cooldown_label.visible = true

func _show_success(message: String) -> void:
	if _cooldown_label:
		_cooldown_label.text = message
		_cooldown_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
		_cooldown_label.visible = true
		_notice_showing = true

## Open the dialog for a specific reporter. UIPanel.open only takes a
## player_id, so we capture the full state here and forward the reporter
## id as the panel's player_id.
func open(reporter_id: String, default_type: int = ReportKind.ReportType.ABUSE,
		target_player: String = "") -> void:
	_reporter_id = reporter_id
	_target_player = target_player
	_report_type = default_type

	if _description_field:
		_description_field.text = ""
	if _target_field:
		_target_field.text = target_player
	_notice_showing = false
	if _cooldown_label:
		_cooldown_label.text = ""
		_cooldown_label.visible = false
	if _submit_btn and _submit_cooldown <= 0.0:
		_submit_btn.disabled = false
	if _submit_cooldown > 0.0:
		_cooldown_shown_sec = -1
	set_process(_submit_cooldown > 0.0)

	_apply_type_record()

	super(reporter_id)

func open_player_report(reporter_id: String, target_player: String) -> void:
	open(reporter_id, ReportKind.ReportType.ABUSE, target_player)

func open_bug_report(reporter_id: String) -> void:
	open(reporter_id, ReportKind.ReportType.BUG, "")

func open_feedback(reporter_id: String) -> void:
	open(reporter_id, ReportKind.ReportType.FEEDBACK, "")


func open_suggestion(reporter_id: String) -> void:
	open(reporter_id, ReportKind.ReportType.SUGGESTION, "")
