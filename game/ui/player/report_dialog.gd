## ReportDialog - the player report form opened from the targeting action.
extends "res://ui/components/ui_panel.gd"
class_name ReportDialog

const ReportKind = preload("res://core/admin/player_reporter.gd")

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
var _type_options: OptionButton
var _submit_btn: Button
var _cancel_btn: Button
var _cooldown_label: Label
var _help_label: Label
var _target_label: Label
## A success notice must stay on screen until the dialog closes: the cooldown
## countdown used to overwrite "Report submitted" in the very next frame.
var _notice_showing: bool = false

signal report_submitted(type: int, data: Dictionary)
signal closed()  # Alias of panel_closed for back-compat.
signal rate_limited(remaining_seconds: float)

func _ready() -> void:
	super._ready()
	panel_closed.connect(func() -> void: closed.emit())

func _setup_panel() -> void:
	set_title("Submit Report")
	set_panel_size(Vector2(450, 400))

## A red-bordered sheet marks a report; re-style the base box rather than
## building a second one.
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background, UIStyles.COLORS.error, 3))
	return panel

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var type_label := Label.new()
	type_label.text = "Report Type:"
	type_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(type_label)

	_type_options = OptionButton.new()
	# The picker IS the taxonomy: labels and ids come from the reporter's
	# records, so a seventh type ships as one table entry and appears here.
	for report_type in ReportKind.types():
		_type_options.add_item(ReportKind.label(report_type), report_type)
	_type_options.item_selected.connect(_on_type_changed)
	main.add_child(_type_options)

	_target_label = Label.new()
	_target_label.name = "TargetLabel"
	_target_label.text = "Player Name:"
	_target_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(_target_label)

	_target_field = LineEdit.new()
	_target_field.placeholder_text = "Enter player name..."
	_target_field.custom_minimum_size.y = 35
	main.add_child(_target_field)

	var desc_label := Label.new()
	desc_label.text = "Description:"
	desc_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(desc_label)

	_description_field = TextEdit.new()
	_description_field.custom_minimum_size.y = 150
	_description_field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_description_field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_description_field.placeholder_text = "Describe the issue in detail..."
	main.add_child(_description_field)

	_help_label = Label.new()
	_help_label.name = "HelpLabel"
	_help_label.text = "Include any evidence, witnesses, or steps to reproduce."
	# text_disabled read as dim as an unavailable row; help text is readable.
	_help_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.custom_minimum_size.x = 0
	_help_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(_help_label)

	# The picker, the target field and the help line all describe ONE type; the
	# record paints them together so the initial state cannot disagree.
	_apply_type_record()

	var btn_container := HBoxContainer.new()
	btn_container.alignment = BoxContainer.ALIGNMENT_END
	main.add_child(btn_container)

	var btn_spacer := Control.new()
	btn_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_container.add_child(btn_spacer)

	_cancel_btn = Button.new()
	_cancel_btn.text = "Cancel"
	_cancel_btn.theme_type_variation = "GhostButton"
	_cancel_btn.pressed.connect(close)
	btn_container.add_child(_cancel_btn)

	_submit_btn = Button.new()
	_submit_btn.text = "Submit Report"
	_submit_btn.theme_type_variation = "PrimaryButton"
	_submit_btn.pressed.connect(_on_submit)
	btn_container.add_child(_submit_btn)

	_cooldown_label = Label.new()
	_cooldown_label.text = ""
	_cooldown_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	_cooldown_label.name = "CooldownLabel"
	# A refusal or cooldown sentence is longer than the board; wrap it instead
	# of letting it run past the right edge, and hide the row when it is empty.
	_cooldown_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cooldown_label.custom_minimum_size.x = 0
	_cooldown_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cooldown_label.visible = false
	main.add_child(_cooldown_label)


## The title IS a panel heading and changes with the report type, so this keeps
## a handle on the row the base built and _on_type_changed rewrites it.
func _setup_standard_header() -> void:
	super._setup_standard_header()
	_title_label = get_panel().get_node_or_null("Main/Header/Title") as Label

func _on_type_changed(index: int) -> void:
	_report_type = _type_options.get_item_id(index)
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


## The picker row for a type, or -1 when the taxonomy has no such item.
func _index_of_type(type: int) -> int:
	if _type_options == null:
		return -1
	for i in range(_type_options.item_count):
		if _type_options.get_item_id(i) == type:
			return i
	return -1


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

func _update_cooldown_display() -> void:
	if _submit_cooldown > 0:
		if _cooldown_label and not _notice_showing:
			_cooldown_label.text = "Cooldown: %ds" % int(_submit_cooldown)
			_cooldown_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
			_cooldown_label.visible = true
		if _submit_btn:
			_submit_btn.disabled = true
	else:
		if _cooldown_label and not _notice_showing:
			_cooldown_label.text = ""
			_cooldown_label.visible = false
		if _submit_btn: _submit_btn.disabled = false

func _process(delta: float) -> void:
	if _submit_cooldown > 0:
		_submit_cooldown = max(0.0, _submit_cooldown - delta)
		_update_cooldown_display()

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

	var index := _index_of_type(default_type)
	if _type_options and index >= 0:
		_type_options.selected = index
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
