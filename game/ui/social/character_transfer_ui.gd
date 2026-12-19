## CharacterTransferUI - transfer gold to another character on the same account.
##
## Pass 9 (AAA polish): the sheet is ONE DragScroll body, so on 1280x720 the
## board takes its authored size and on 800x450 the base viewport clamp can
## shrink it while the body scrolls -- the Transfer button and the daily
## limit line stay inside the plate. Every state is in words:
##   * the empty card names the reason (no other characters / service down);
##   * the cooldown line says "Ready to send." when nothing blocks a transfer
##     and "Cooldown: N seconds left." in warning ink while it does;
##   * the limit line names what is left AND the ceiling it is left of;
##   * the primary action is disabled when there is nobody to send to, with
##     the reason on its tooltip, instead of answering a click with a refusal;
##   * targets may arrive as character IDs (the service's contract) or as
##     Dictionaries (older probes): both shapes render.
extends "res://ui/components/ui_panel.gd"
class_name CharacterTransferUI

const DragScroll = preload("res://ui/components/drag_scroll.gd")
const QuantityStepper = preload("res://ui/components/quantity_stepper.gd")

## The authored board: wide enough for the gold field and the daily limit line.
const BOARD_SIZE: Vector2 = Vector2(380.0, 460.0)
## One tap target for the primary action: the finger floor or the authored
## 44 px, whichever is taller.
const CTA_MIN_H: float = 44.0

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _sameaccounttransferservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("SameAccountTransferService")) if tree and tree.root else null

func _accountservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("AccountService")) if tree and tree.root else null

## CharacterTransferUI - Quick transfer between own characters
## Migrated onto UIPanel base class.
var _body_scroll: ScrollContainer
var _targets_list: ItemList
var _targets_empty: CenterContainer
var _empty_title: Label
var _empty_hint: Label
var _gold_input: QuantityStepper
var _transfer_btn: Button
var _cooldown_label: Label
var _limits_label: Label
## True while the service names at least one other character to send to. The
## Transfer button is disabled when it is false or a cooldown is running.
var _has_targets: bool = false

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
	seat_board(BOARD_SIZE)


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
		_update_cooldown()


func _on_transfer_limit_reached(_account_id: String, _limit_type: String) -> void:
	if is_open():
		_update_limits()
		_update_cooldown()


func _on_cooldown_active(_account_id: String, _seconds_remaining: int) -> void:
	if is_open():
		_update_cooldown()

func _setup_panel() -> void:
	set_title("Transfer to Alt")
	set_panel_size(BOARD_SIZE)

## The sheet is one shade darker than the base; re-style the base box
## rather than building a second one.
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background_dark))
	return panel

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	main.add_theme_constant_override("separation", UIStyles.space("sm"))

	# A wrapped Label with no authored width measures one line per character
	# before layout (min height 1299 px at _ready, so the first seat could not
	# shrink the board below that). Pin the text column from the rung ladder.
	var text_col: float = float(UIStyles.space("xl") * 10)

	# One caption line that says what this sheet does. The old copy promised
	# "items/gold" while the sheet only sends gold.
	var desc := Label.new()
	desc.name = "Description"
	desc.text = "Send gold to another character on this account."
	desc.theme_type_variation = "CaptionLabel"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size.x = text_col
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(desc)

	# ONE drag-scroll body: the whole form scrolls on a small canvas, so the
	# clamp at 800x450 never pushes the Transfer button off the plate. The
	# floor is rung-based (never a raw pixel gap).
	_body_scroll = DragScroll.new()
	_body_scroll.name = "BodyScroll"
	_body_scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 6)
	main.add_child(_body_scroll)

	var body := VBoxContainer.new()
	body.name = "Body"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UIStyles.space("sm"))
	_body_scroll.set_content(body)

	var select_label := Label.new()
	select_label.name = "TargetHeading"
	select_label.text = "Target character"
	select_label.theme_type_variation = "CaptionLabel"
	body.add_child(select_label)

	var row_floor: float = float(UIStyles.space("xl") * 5)
	_targets_empty = _make_empty_state("No other characters",
		"Create another character on this account to send gold.")
	_targets_empty.custom_minimum_size.y = row_floor
	body.add_child(_targets_empty)

	_targets_list = ItemList.new()
	_targets_list.name = "TargetsList"
	_targets_list.custom_minimum_size.y = row_floor
	_targets_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_targets_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_targets_list.select_mode = ItemList.SELECT_SINGLE
	_targets_list.add_theme_constant_override("v_separation", UIStyles.space("xs"))
	UIStyles.apply_accessibility(_targets_list, "Target characters",
		"Pick the character who receives the gold.", Control.FOCUS_ALL)
	body.add_child(_targets_list)

	var gold_row := HBoxContainer.new()
	gold_row.name = "GoldRow"
	gold_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	body.add_child(gold_row)

	var gold_label := Label.new()
	gold_label.name = "GoldLabel"
	gold_label.text = "Gold"
	gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	gold_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gold_row.add_child(gold_label)

	_gold_input = QuantityStepper.new()
	_gold_input.name = "GoldInput"
	_gold_input.min_value = 0
	_gold_input.max_value = 999999999
	_gold_input.step = 100
	_gold_input.configure_spoken("Gold to send",
		"Amount of gold the target character receives.",
		"Less gold", "Send 100 fewer gold",
		"More gold", "Send 100 more gold")
	_gold_input.value = 0
	# Fill the rest of the row: the sheet's one number takes the spare width.
	_gold_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.apply_accessibility(_gold_input, "Gold to send",
		"Amount of gold the target character receives.")
	gold_row.add_child(_gold_input)

	_cooldown_label = Label.new()
	_cooldown_label.name = "CooldownLabel"
	_cooldown_label.theme_type_variation = "CaptionLabel"
	_cooldown_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cooldown_label.custom_minimum_size.x = text_col
	_cooldown_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.set_live_region(_cooldown_label)
	body.add_child(_cooldown_label)

	_transfer_btn = Button.new()
	_transfer_btn.name = "TransferButton"
	_transfer_btn.text = "Transfer"
	_transfer_btn.theme_type_variation = "PrimaryButton"
	_transfer_btn.custom_minimum_size.y = maxf(CTA_MIN_H, UIStyles.tap_floor())
	_transfer_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_transfer_btn.tooltip_text = "Send the gold to the selected character."
	_transfer_btn.pressed.connect(_on_transfer)
	body.add_child(_transfer_btn)

	_limits_label = Label.new()
	_limits_label.name = "LimitsLabel"
	_limits_label.theme_type_variation = "CaptionLabel"
	_limits_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_limits_label.custom_minimum_size.x = text_col
	_limits_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_limits_label)

## A titled card that takes the target list's place when there is nobody to
## send to, the same shape Market, Container, Party and Guild use.
func _make_empty_state(title_text: String, hint_text: String) -> CenterContainer:
	var center := CenterContainer.new()
	center.name = "EmptyStateView"
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyState"
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = float(UIStyles.space("xl") * 11)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.name = "EmptyBody"
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	card.add_child(box)
	_empty_title = Label.new()
	_empty_title.name = "EmptyTitle"
	_empty_title.text = title_text
	UIStyles.apply_panel_title(_empty_title)
	_empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_empty_title)
	_empty_hint = Label.new()
	_empty_hint.name = "EmptyHint"
	_empty_hint.text = hint_text
	_empty_hint.theme_type_variation = "CaptionLabel"
	_empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_empty_hint)
	center.visible = false
	return center

func _set_empty_copy(title_text: String, hint_text: String) -> void:
	if _empty_title != null and is_instance_valid(_empty_title):
		_empty_title.text = title_text
	if _empty_hint != null and is_instance_valid(_empty_hint):
		_empty_hint.text = hint_text

## Either the rows or the empty card: never a list holding one placeholder row.
## The primary action follows the same truth: with nobody to send to (or no
## service) it is disabled and its tooltip names the reason.
func _show_targets_empty(is_empty: bool) -> void:
	if _targets_list != null:
		_targets_list.visible = not is_empty
	if _targets_empty != null:
		_targets_empty.visible = is_empty
	_has_targets = not is_empty
	if _transfer_btn != null:
		if is_empty:
			_transfer_btn.tooltip_text = "No other character on this account yet."
		else:
			_transfer_btn.tooltip_text = "Send the gold to the selected character."
	_update_cooldown()


func _on_open() -> void:
	_seat_in_canvas()
	_bind_service_signals()
	if _body_scroll != null:
		_body_scroll.scroll_vertical = 0
	_refresh_targets()
	_update_cooldown()
	_update_limits()

func refresh() -> void:
	_refresh_targets()
	_update_cooldown()
	_update_limits()

## One target row: the service answers character IDs, while older callers
## hand Dictionaries. Both shapes are accepted; an ID resolves to the
## account record written by AccountService.link_character.
func _target_fields(target) -> Dictionary:
	var tname: String = "?"
	var level: int = 1
	var online: bool = true
	var tid: String = ""
	if target is Dictionary:
		var target_data: Dictionary = target
		tid = str(target_data.get("id", ""))
		tname = str(target_data.get("name", target_data.get("display_name", "?")))
		level = int(target_data.get("level", 1))
		online = bool(target_data.get("online", false))
	else:
		tid = str(target)
		var acc := _accountservice()
		var rec: Dictionary = {}
		if acc != null and acc.has_method("get_character"):
			rec = acc.get_character(tid)
		if not rec.is_empty():
			tname = str(rec.get("name", rec.get("display_name", tid)))
			level = int(rec.get("level", 1))
		else:
			tname = tid
	return {"id": tid, "name": tname, "level": level, "online": online}

func _refresh_targets() -> void:
	if not _targets_list:
		return
	_targets_list.clear()

	var svc := _sameaccounttransferservice()
	if svc == null:
		_set_empty_copy("Transfers unavailable",
			"The transfer service is not running right now.")
		_show_targets_empty(true)
		return

	var targets: Array = svc.get_transfer_targets(_player_id)
	if targets.is_empty():
		_set_empty_copy("No other characters",
			"Create another character on this account to send gold.")
		_show_targets_empty(true)
		return
	_show_targets_empty(false)

	for target in targets:
		var fields: Dictionary = _target_fields(target)
		var online: bool = bool(fields.get("online", false))
		var status: String = "[Online] " if online else "[Offline] "
		_targets_list.add_item("%s%s (Lv.%d)" % [status, str(fields.get("name", "?")),
			int(fields.get("level", 1))])
		var row: int = _targets_list.item_count - 1
		_targets_list.set_item_tooltip(row, "%s Online - can receive gold now." % str(fields.get("name", "?"))
			if online else "%s Offline - cannot receive gold until they log in." % str(fields.get("name", "?")))
	# A selection index points into the list, and the list was rebuilt: clear
	# any stale pick so Transfer cannot send to the wrong row.
	_targets_list.deselect_all()

func _update_cooldown() -> void:
	var svc := _sameaccounttransferservice()
	var cooldown: int = 0
	if svc != null and _cooldown_label != null:
		cooldown = int(svc.get_cooldown_remaining(_player_id))
		if cooldown > 0:
			var unit := "second" if cooldown == 1 else "seconds"
			_cooldown_label.text = "Cooldown: %d %s left." % [cooldown, unit]
			_cooldown_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
		else:
			# Say the ready state in words: a blank line looked like missing
			# data and let the layout jump when a cooldown started.
			_cooldown_label.text = "Ready to send." if _has_targets else ""
			_cooldown_label.remove_theme_color_override("font_color")
	if _transfer_btn != null:
		_transfer_btn.disabled = cooldown > 0 or not _has_targets

func _update_limits() -> void:
	if not _limits_label:
		return

	var svc := _sameaccounttransferservice()
	if svc == null:
		_limits_label.text = ""
		return

	var remaining: Dictionary = svc.get_remaining_limits(_player_id)
	var gold_left: int = int(remaining.get("gold_remaining", 0))
	var gold_max: int = int(remaining.get("gold_max", gold_left))
	var items_left: int = int(remaining.get("items_remaining", 0))
	var items_max: int = int(remaining.get("items_max", items_left))
	_limits_label.text = "Daily limit left: %s of %s gold, %d of %d %s." % [
		_fmt_int(gold_left), _fmt_int(gold_max),
		items_left, items_max, "item" if items_max == 1 else "items"
	]

## 100000 -> "100,000": a gold allowance is read at a glance.
static func _fmt_int(value: int) -> String:
	var digits := str(absi(value))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	out = digits + out
	return ("-" + out) if value < 0 else out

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

	var target = targets[idx]
	var target_id: String = str(target.get("id", "")) if target is Dictionary else str(target)
	var gold: int = _gold_input.value

	var result: Dictionary = _sameaccounttransferservice().transfer(_player_id, target_id, gold, [])

	if result.get("success", false):
		show_notification("Transfer complete!", true)
		_update_cooldown()
		_update_limits()
	else:
		show_notification("Transfer failed: " + str(result.get("message", result.get("reason", ""))), false)
