## CharacterTransferUI - transfer items and currency to another character on the same account.
extends "res://ui/components/ui_panel.gd"
class_name CharacterTransferUI

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _sameaccounttransferservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("SameAccountTransferService")) if tree and tree.root else null

## CharacterTransferUI - Quick transfer between own characters
## Migrated onto UIPanel base class.
var _targets_list: ItemList
var _targets_empty: CenterContainer
var _gold_input: SpinBox
var _transfer_btn: Button
var _cooldown_label: Label
var _limits_label: Label

signal closed()  # Alias of panel_closed for back-compat.

func _ready() -> void:
	super._ready()
	_seat_in_canvas()
	panel_closed.connect(func() -> void: closed.emit())
	_bind_service_signals()

## Centre the board in the canvas through the base's one seat. Without this
## the pane sat flush in the top-left corner over the HUD.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(350, 400))


func _bind_service_signals() -> void:
	if not _sameaccounttransferservice():
		return
	if _sameaccounttransferservice().has_signal("transfer_completed"):
		if not _sameaccounttransferservice().transfer_completed.is_connected(_on_transfer_completed):
			_sameaccounttransferservice().transfer_completed.connect(_on_transfer_completed)
	if _sameaccounttransferservice().has_signal("transfer_cancelled"):
		if not _sameaccounttransferservice().transfer_cancelled.is_connected(_on_transfer_cancelled):
			_sameaccounttransferservice().transfer_cancelled.connect(_on_transfer_cancelled)
	if _sameaccounttransferservice().has_signal("transfer_limit_reached"):
		if not _sameaccounttransferservice().transfer_limit_reached.is_connected(_on_transfer_limit_reached):
			_sameaccounttransferservice().transfer_limit_reached.connect(_on_transfer_limit_reached)
	if _sameaccounttransferservice().has_signal("cooldown_active"):
		if not _sameaccounttransferservice().cooldown_active.is_connected(_on_cooldown_active):
			_sameaccounttransferservice().cooldown_active.connect(_on_cooldown_active)


func _on_transfer_completed(_from: String, _to: String, _gold: int, _items: Array) -> void:
	close()


func _on_transfer_cancelled(_from: String, _to: String, _reason: String) -> void:
	if is_open():
		_refresh_targets()


func _on_transfer_limit_reached(_account_id: String, _limit_type: String) -> void:
	if is_open():
		_update_limits()


func _on_cooldown_active(_account_id: String, _seconds_remaining: int) -> void:
	if is_open():
		_update_cooldown()

func _setup_panel() -> void:
	set_title("Transfer to Alt")
	set_panel_size(Vector2(350, 400))

## The sheet is one shade darker than the base; re-style the base box
## rather than building a second one.
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background_dark))
	return panel

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())

	var desc := Label.new()
	desc.text = "Quick transfer items/gold to your other characters"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Width 0 on a wrapped label measures one line per word; pin the text
	# column so the 350x400 panel keeps its box.
	desc.custom_minimum_size.x = 290.0
	desc.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(desc)

	var select_label := Label.new()
	select_label.text = "Select Target Character:"
	select_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(select_label)

	_targets_empty = _make_empty_state("No other characters",
		"Create another character on this account to send items or gold.")
	main.add_child(_targets_empty)

	_targets_list = ItemList.new()
	_targets_list.custom_minimum_size.y = 150
	_targets_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_targets_list.select_mode = ItemList.SELECT_SINGLE
	main.add_child(_targets_list)

	var gold_row := HBoxContainer.new()
	main.add_child(gold_row)

	var gold_label := Label.new()
	gold_label.text = "Gold:"
	gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	gold_row.add_child(gold_label)

	_gold_input = SpinBox.new()
	_gold_input.min_value = 0
	_gold_input.max_value = 999999999
	_gold_input.step = 100
	_gold_input.value = 0
	# Fill the rest of the row: at its natural width the field showed about
	# four digits of a nine-digit allowance.
	_gold_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gold_row.add_child(_gold_input)

	_cooldown_label = Label.new()
	_cooldown_label.text = ""
	_cooldown_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cooldown_label.custom_minimum_size.x = 290.0
	_cooldown_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	main.add_child(_cooldown_label)

	_transfer_btn = Button.new()
	_transfer_btn.text = "Transfer"
	_transfer_btn.theme_type_variation = "PrimaryButton"
	_transfer_btn.pressed.connect(_on_transfer)
	main.add_child(_transfer_btn)

	_limits_label = Label.new()
	_limits_label.name = "LimitsLabel"
	_limits_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_limits_label.custom_minimum_size.x = 290.0
	# Readable ink: the remaining allowance is information, not a disabled control.
	_limits_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(_limits_label)

## A titled card that takes the target list's place when there is nobody to
## send to, the same shape Market, Container, Party and Guild use.
func _make_empty_state(title_text: String, hint_text: String) -> CenterContainer:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyState"
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 260.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	box.add_child(hint)
	center.visible = false
	return center

## Either the rows or the empty card: never a list holding one placeholder row.
func _show_targets_empty(is_empty: bool) -> void:
	if _targets_list != null:
		_targets_list.visible = not is_empty
	if _targets_empty != null:
		_targets_empty.visible = is_empty


func _on_open() -> void:
	_seat_in_canvas()
	_refresh_targets()
	_update_cooldown()
	_update_limits()

func refresh() -> void:
	_refresh_targets()

func _refresh_targets() -> void:
	if not _targets_list:
		return
	_targets_list.clear()

	if not _sameaccounttransferservice():
		_show_targets_empty(true)
		return

	var targets: Array = _sameaccounttransferservice().get_transfer_targets(_player_id)
	if targets.is_empty():
		_show_targets_empty(true)
		return
	_show_targets_empty(false)

	for target in targets:
		var target_data: Dictionary = target
		var tname: String = target_data.get("name", "?")
		var level: int = target_data.get("level", 1)
		var online: bool = target_data.get("online", false)
		var status: String = "[Online] " if online else "[Offline] "
		_targets_list.add_item("%s%s (Lv.%d)" % [status, tname, level])

func _update_cooldown() -> void:
	if not _sameaccounttransferservice() or not _cooldown_label:
		return

	var cooldown: int = _sameaccounttransferservice().get_cooldown_remaining(_player_id)
	if cooldown > 0:
		_cooldown_label.text = "Cooldown: %d seconds" % cooldown
		_transfer_btn.disabled = true
	else:
		_cooldown_label.text = ""
		_transfer_btn.disabled = false

func _update_limits() -> void:
	if not _limits_label:
		return

	if not _sameaccounttransferservice():
		_limits_label.text = ""
		return

	var remaining: Dictionary = _sameaccounttransferservice().get_remaining_limits(_player_id)
	_limits_label.text = "Daily: %d gold, %d items remaining" % [
		remaining.get("gold_remaining", 0),
		remaining.get("items_remaining", 0)
	]

func _on_transfer() -> void:
	if not _sameaccounttransferservice():
		return
	var selected: PackedInt32Array = _targets_list.get_selected_items()
	if selected.is_empty():
		show_notification("Please select a target character", false)
		return

	var targets: Array = _sameaccounttransferservice().get_transfer_targets(_player_id)
	var idx: int = selected[0]
	if idx >= targets.size():
		show_notification("Invalid target selection", false)
		return

	var target: Dictionary = targets[idx]
	var target_id: String = target.get("id", "")
	var gold: int = int(_gold_input.value)

	var result: Dictionary = _sameaccounttransferservice().transfer(_player_id, target_id, gold, [])

	if result.get("success", false):
		show_notification("Transfer complete!", true)
		_update_cooldown()
		_update_limits()
	else:
		show_notification("Transfer failed: " + result.get("message", ""), false)
