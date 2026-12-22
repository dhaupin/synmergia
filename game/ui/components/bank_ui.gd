## BankUI - Vault/Bank interface panel
## Provides access to personal, guild, and account vaults
extends "res://ui/components/ui_panel.gd"

class_name BankUI

const UIPanel = preload("res://ui/components/ui_panel.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")
const Item = preload("res://core/schemas/item.gd")
const VaultSvcScript = preload("res://core/services/vault_service.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")

## Runtime autoload lookups (script-mode-safe; bare identifiers fail
## compile when autoloads are absent -- script mode has no autoloads).
func _vault_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("VaultService")) if tree and tree.root else null

func _pm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _guild_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GuildService")) if tree and tree.root else null

func _inv_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null

## Vault tabs
enum VaultTab { PERSONAL, GUILD, ACCOUNT }
var _current_tab: VaultTab = VaultTab.PERSONAL

## Components
var _vault_grid: GridContainer
var _gold_label: Label
var _slot_count_label: Label
var _status_label: Label
var _tab_buttons: Array = []
var _deposit_btn: Button
var _withdraw_btn: Button

## State
var _vault_data: Dictionary = {}
var _selected_slot: int = -1
var _hovered_slot: int = -1
var _slot_data: Dictionary = {}  # slot_index -> {id, quantity, icon_path}

## The NPC-attach law (matches BlacksmithUI / SkillAcademyUI): when the
## vault is opened from a banker's action menu it binds to that banker's
## position and auto-closes past the canonical UIPanel radius. Hotkey/
## main-menu opens at a banker stay unattached, and MenuManager's banker
## gate blocks the anywhere-open.
var _npc_position: Vector3 = Vector3.ZERO
var _proximity_enabled: bool = false

func _process(_delta: float) -> void:
	if not _proximity_enabled or _npc_position == Vector3.ZERO:
		set_process(false)
		return
	if not visible:
		# Shut by any route (X, ESC/hotkey through MenuManager, walk-away):
		# the arm belonged to that visit (see BlacksmithUI._process -- left
		# armed, it re-closed the shut vault every frame).
		_proximity_enabled = false
		set_process(false)
		return
	var pm: Node = _pm()
	if pm == null:
		return
	var player: Node = pm.get_local_player()
	if player == null:
		return
	if not check_interact_distance(player.global_position, _npc_position):
		var ns = get_node_or_null("/root/NotificationService")
		if ns == null:
			return
		var NotifKind = load("res://core/notifications/notification_kind.gd").NotifKind
		ns.notify(NotifKind.CUSTOM, "Moved too far from the banker.",
			"BankUI", "vault_out_of_range", {}, _pm().get_local_player_id())

func set_npc_proximity(pos: Vector3) -> void:
	_npc_position = pos
	_proximity_enabled = true
	set_process(true)

const GRID_COLS: int = 5
const GRID_ROWS: int = 10
## The authored slot floor. The TAP floor outranks it (one law): 48 units is
## 30 px on an 800x450 glass -- under a finger, and half the bag's cell. The
## cell size and the row pitch are ONE number, so the whole-row cut below and
## the drawn gap can never disagree.
const SLOT_MIN: int = 48
const PANEL_W: float = 480.0
const PANEL_H: float = 580.0
const TAB_MIN: float = 36.0
## The grid body's floor before the whole-row cut: two rows stay reachable on
## the shortest frame the board fits in.
const SCROLL_FLOOR: float = 60.0
## The spoken sentences and disabled-gate reasons on the vault's actions.
## A disabled Withdraw or Guild tab says WHY, on hover and to a reader, instead
## of leaving a dead control with no explanation.
const DEPOSIT_DESC: String = "Opens your bag to choose items to store in this vault."
const WITHDRAW_DESC: String = "Takes the selected item out of the vault into your bag."
const WITHDRAW_GATE_REASON: String = "Select a filled vault slot to withdraw."
const EXPAND_DESC: String = "Adds ten slots to this vault for gold."
const GUILD_TAB_DESC: String = "Store items shared with your guild."
const GUILD_TAB_REASON: String = "Join a guild to open the guild vault."

## One cell, measured on the glass (the bag's law).
static func cell_size() -> float:
	return maxf(SLOT_MIN, UIStyles.tap_floor())

## One cell plus the grid's own gap, as ONE number: the gap is the `xs` rung,
## so the drawn gap and the whole-row cut cannot disagree.
static func row_pitch() -> float:
	return cell_size() + float(UIStyles.space("xs"))

func _ready() -> void:
	super._ready()
	set_title("Bank")
	set_panel_size(Vector2(PANEL_W, PANEL_H))
	set_interior_art("res://ui/textures/interiors/interior_vault.webp")
	_connect_signals()
	set_process(false)

## THE ONE SEAT (round 109). The board drew FLUSH at the glass corner: its
## left border on column 0 and its top border on row 0, because a plain
## Control child of `MenuManager`'s CanvasLayer has no box to centre in. The
## seat itself is the base's one implementation (`seat_board`), as on Guild.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))

func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return

	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		return

	# Tab bar
	var tabs := [
		{"id": VaultTab.PERSONAL, "name": "Personal"},
		{"id": VaultTab.GUILD, "name": "Guild"},
		{"id": VaultTab.ACCOUNT, "name": "Account"}
	]

	var tab_bar := UIStyles.create_tab_row(tabs, _on_tab_clicked)
	# A tab is a TAP TARGET: the authored 40 units drew 25 px on an 800x450
	# glass. The floor wins, as it does on Guild's row.
	tab_bar.custom_minimum_size.y = maxf(TAB_MIN, UIStyles.tap_floor())
	main.add_child(tab_bar)
	for child in tab_bar.get_children():
		if child is Button:
			_tab_buttons.append(child)

	# Gold display. The row carries the Expand button, so its height is a tap
	# target like every other button row on the board.
	var row_h: float = maxf(30.0, UIStyles.tap_floor())
	var gold_row := HBoxContainer.new()
	gold_row.name = "GoldRow"
	gold_row.custom_minimum_size.y = row_h
	main.add_child(gold_row)

	var gold_title := Label.new()
	gold_title.text = "Vault gold: "
	gold_title.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	gold_row.add_child(gold_title)

	_gold_label = Label.new()
	_gold_label.text = "0"
	_gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	gold_row.add_child(_gold_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gold_row.add_child(spacer)

	_slot_count_label = Label.new()
	_slot_count_label.text = "0 / 0 slots"
	_slot_count_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	gold_row.add_child(_slot_count_label)

	# One rung of air between the count and the Expand chip: at 1280 the two
	# ran together as "0/100 Expand" and read as one label.
	var expand_gap := Control.new()
	expand_gap.name = "ExpandGap"
	expand_gap.custom_minimum_size.x = float(UIStyles.space("sm"))
	expand_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gold_row.add_child(expand_gap)

	# Expand sits in the gold row: the bottom action row is split left/right so
	# the permanent Back chip (bottom centre) no longer covers a button. It is a
	# ghost chip, not a second filled button: the vault's forward verbs are the
	# green Deposit and the gold Withdraw at the foot of the board.
	var expand_btn := Button.new()
	expand_btn.name = "ExpandButton"
	expand_btn.text = "Expand"
	expand_btn.theme_type_variation = "GhostButton"
	expand_btn.custom_minimum_size.y = UIStyles.tap_floor()
	expand_btn.tooltip_text = EXPAND_DESC
	UIStyles.apply_accessibility(expand_btn, "Expand vault", EXPAND_DESC, expand_btn.focus_mode)
	expand_btn.pressed.connect(_on_expand)
	gold_row.add_child(expand_btn)

	# Vault grid, on a scroll body so a full vault scrolls instead of pushing
	# the action row past the board's own bottom edge. `_scroll` is the MEMBER:
	# a local `var _scroll` shadowed it, so the body was unreachable and could
	# never be dressed or cut to whole rows.
	_scroll = preload("res://ui/components/drag_scroll.gd").new()
	_scroll.name = "VaultScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size.y = SCROLL_FLOOR
	main.add_child(_scroll)

	var grid_container := HBoxContainer.new()
	grid_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The grid is 256 px wide in a 436 px body: hugging the left edge left a
	# ragged hole beside it. Centre it, as the bag centres its own grid.
	grid_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_scroll.add_child(grid_container)

	_vault_grid = GridContainer.new()
	_vault_grid.name = "VaultGrid"
	_vault_grid.columns = GRID_COLS
	# The pitch is cell + THIS gap (one number), so the cut measures what the
	# grid draws. The gap is the `xs` rung, never a literal.
	_vault_grid.add_theme_constant_override("h_separation", int(UIStyles.space("xs")))
	_vault_grid.add_theme_constant_override("v_separation", int(UIStyles.space("xs")))
	grid_container.add_child(_vault_grid)

	# One boardful now; `_ensure_vault_slots` grows it to the vault's own size.
	_ensure_vault_slots(GRID_COLS * GRID_ROWS)

	# The status line: the bag's empty-state law for a slot grid. A wall of
	# numbered empty boxes read as a broken panel, and a picked slot never
	# said which item Withdraw would move. One line under the grid says the
	# empty state, the hint, or the selection.
	_status_label = Label.new()
	_status_label.name = "VaultStatus"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_status_label.custom_minimum_size.y = 20.0
	# The one line under the grid changes with every pick: mark it a polite
	# live region so a screen reader hears the selected item and the empty
	# state instead of only seeing a silent label.
	UIStyles.set_live_region(_status_label, UIStyles.LIVE_POLITE)
	UIStyles.apply_accessibility(_status_label, "Vault status",
		"The vault's state, your picked slot, or what to do next.", Control.FOCUS_NONE)
	main.add_child(_status_label)

	# Action buttons. The row is a row of tap targets: the floor wins.
	var action_row := HBoxContainer.new()
	action_row.name = "Actions"
	action_row.custom_minimum_size.y = maxf(TAB_MIN, UIStyles.tap_floor())
	main.add_child(action_row)

	_deposit_btn = Button.new()
	_deposit_btn.text = "Deposit"
	_deposit_btn.theme_type_variation = "PrimaryButton"
	_deposit_btn.tooltip_text = DEPOSIT_DESC
	UIStyles.apply_accessibility(_deposit_btn, "Deposit", DEPOSIT_DESC, _deposit_btn.focus_mode)
	_deposit_btn.pressed.connect(_on_deposit)
	action_row.add_child(_deposit_btn)

	var action_gap := Control.new()
	action_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(action_gap)

	_withdraw_btn = Button.new()
	_withdraw_btn.text = "Withdraw"
	_withdraw_btn.theme_type_variation = "GoldButton"
	UIStyles.apply_accessibility(_withdraw_btn, "Withdraw", WITHDRAW_DESC, _withdraw_btn.focus_mode)
	_withdraw_btn.pressed.connect(_on_withdraw)
	action_row.add_child(_withdraw_btn)

	# Set initial tab
	_update_tabs(0)
	_refresh_vault()

var _scroll: ScrollContainer

func _connect_signals() -> void:
	if _vault_svc():
		_vault_svc().item_deposited.connect(_on_item_changed)
		_vault_svc().item_withdrawn.connect(_on_item_changed)
		_vault_svc().gold_deposited.connect(_on_gold_changed)
		_vault_svc().gold_withdrawn.connect(_on_gold_changed)

func _on_tab_clicked(tab_id: int) -> void:
	# A slot index belongs to the tab that drew it: kept across a tab switch,
	# Withdraw would act on a guild or account slot the player never looked at.
	_clear_selection()
	_update_tabs(tab_id)
	_refresh_vault()

func _update_tabs(active_index: int) -> void:
	_current_tab = active_index
	for i in range(_tab_buttons.size()):
		var btn: Button = _tab_buttons[i]
		# The group unpresses the others; the TabButton variation paints the
		# active stop, so no colour is overridden here.
		btn.button_pressed = (i == active_index)

	# Update buttons based on vault type
	var can_access_guild := _can_access_guild_vault()
	if _tab_buttons.size() > VaultTab.GUILD:
		var guild_tab: Button = _tab_buttons[VaultTab.GUILD]
		guild_tab.disabled = not can_access_guild
		guild_tab.tooltip_text = "" if can_access_guild else GUILD_TAB_REASON
		UIStyles.apply_accessibility(guild_tab, "Guild",
			GUILD_TAB_DESC if can_access_guild else GUILD_TAB_REASON, guild_tab.focus_mode)

func _can_access_guild_vault() -> bool:
	var player_id := str(_pm().get_local_player_id()) if _pm() else ""
	if player_id.is_empty():
		return false
	if not _guild_svc():
		return false
	if not _guild_svc().has_method("is_in_guild"):
		return false
	return _guild_svc().is_in_guild(player_id)

func _on_open() -> void:
	# A fresh visit starts with nothing selected.
	_clear_selection()
	# Guild membership can change while the pane is shut (create or leave a
	# guild): refresh the tab locks on every open so a guild vault opens, and
	# fall back to Personal if the Guild tab is no longer allowed.
	if _current_tab == VaultTab.GUILD and not _can_access_guild_vault():
		_current_tab = VaultTab.PERSONAL
	_update_tabs(int(_current_tab))
	_seat_in_canvas()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_refresh_floor_sizes()
	_refresh_vault()

## The pane is built while the world boots, often before the window has its
## final size, so the tap floor baked into tabs, action buttons and vault cells
## can be larger than the glass needs. Re-read it on every open and resize.
func _refresh_floor_sizes() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var row_h: float = maxf(TAB_MIN, UIStyles.tap_floor())
	var tab_bar := panel.find_child("TabBar", true, false) as HBoxContainer
	if tab_bar != null:
		tab_bar.custom_minimum_size.y = row_h
	for btn in _tab_buttons:
		if btn is Button:
			btn.custom_minimum_size = Vector2(84.0, row_h)
	var actions := panel.find_child("Actions", true, false) as HBoxContainer
	if actions != null:
		actions.custom_minimum_size.y = row_h
	for btn in [_deposit_btn, _withdraw_btn]:
		if btn != null and is_instance_valid(btn):
			(btn as Control).custom_minimum_size.y = row_h
	var expand_btn := panel.find_child("ExpandButton", true, false) as Button
	if expand_btn != null:
		expand_btn.custom_minimum_size.y = maxf(30.0, UIStyles.tap_floor())
	var gold_row := panel.find_child("GoldRow", true, false) as HBoxContainer
	if gold_row != null:
		gold_row.custom_minimum_size.y = maxf(30.0, UIStyles.tap_floor())
	if _vault_grid != null:
		var cell: float = cell_size()
		for slot in _vault_grid.get_children():
			if slot is Control:
				slot.custom_minimum_size = Vector2(cell, cell)
				var icon := slot.get_node_or_null("ItemIcon") as TextureRect
				if icon != null:
					icon.custom_minimum_size = Vector2(cell - 8.0, cell - 8.0)

func _on_viewport_resized() -> void:
	if not visible:
		return
	_refresh_floor_sizes()
	_snap_grid_body()

func _refresh_vault() -> void:
	var player_id := str(_pm().get_local_player_id()) if _pm() else ""
	if player_id.is_empty():
		return

	var vault_type: int
	match _current_tab:
		VaultTab.PERSONAL:
			vault_type = VaultSvcScript.VaultType.PERSONAL
		VaultTab.GUILD:
			vault_type = VaultSvcScript.VaultType.GUILD
		VaultTab.ACCOUNT:
			vault_type = VaultSvcScript.VaultType.ACCOUNT
		_:
			return

	if _vault_svc() == null:
		_vault_data = {}
		_update_gold_display()
		_update_slot_display()
		_populate_grid()
		return

	_vault_data = _vault_svc().open_vault(player_id, vault_type)

	# Update UI
	_update_gold_display()
	_update_slot_display()
	_populate_grid()
	_snap_grid_body()

func _update_gold_display() -> void:
	var gold: int = _vault_data.get("gold", 0)
	_gold_label.text = str(gold)

func _get_slot_icon(slot_info: Dictionary) -> Texture2D:
	return IconResolver.get_item_icon_from_dict(slot_info)

func _update_slot_display() -> void:
	var size: int = _vault_data.get("size", 0)
	var used: int = 0
	for slot in _vault_data.get("slots", []):
		if not slot.is_empty():
			used += 1
	_slot_count_label.text = "%d / %d slots" % [used, size]

func _populate_grid() -> void:
	var slots: Array = _vault_data.get("slots", [])
	# THE GRID DRAWS THE VAULT'S OWN SIZE. It drew 50 cells while the stamp
	# said 0/100, so half the vault was unreachable; the bag fixed the same
	# class the same way. One number: the record's `size`.
	_ensure_vault_slots(maxi(int(_vault_data.get("size", 0)), GRID_COLS * GRID_ROWS))
	_slot_data.clear()

	for i in range(_vault_grid.get_child_count()):
		var slot: Control = _vault_grid.get_child(i)
		if slot and slot.has_node("ItemIcon"):
			var icon: TextureRect = slot.get_node("ItemIcon")
			if i < slots.size() and not slots[i].is_empty():
				var slot_info: Dictionary = slots[i]
				_slot_data[i] = slot_info

				icon.visible = true
				icon.modulate = Color.WHITE
				icon.texture = _get_slot_icon(slot_info)
				# THE COUNT: the slot carried a Quantity label that nothing ever
				# wrote, so a stack of 20 read exactly like one item. It follows
				# the bag's law: a stack shows its count, a single item says
				# nothing, and no cell ever says 0.
				var qty: int = int(slot_info.get("quantity", 1))
				var qty_label := slot.get_node_or_null("Quantity") as Label
				if qty_label != null:
					qty_label.visible = qty > 1
					qty_label.text = "x%d" % qty if qty > 1 else ""
				UIStyles.apply_accessibility(slot,
					"%s x%d, vault slot %d" % [_slot_item_name(slot_info), maxi(qty, 1), i + 1],
					"Select this slot, then choose Withdraw")
			else:
				icon.visible = false
				icon.texture = null
				var clear_qty := slot.get_node_or_null("Quantity") as Label
				if clear_qty != null:
					clear_qty.visible = false
					clear_qty.text = ""
				UIStyles.apply_accessibility(slot, "Empty vault slot %d" % (i + 1),
					"Select this slot, then choose Withdraw")

	# One highlight pass, then the one status line and the button state.
	_repaint_slot_styles()
	_update_status()
	_update_actions()

## Clear the slot choice, the highlight and the hover. Called on open, on a
## tab switch and after a withdraw.
func _clear_selection() -> void:
	_selected_slot = -1
	_hovered_slot = -1

## One highlight pass: the selected slot wins over the hovered one. The hover
## box `_get_slot_style` already authors is used here (it was dead before).
func _repaint_slot_styles() -> void:
	if _vault_grid == null:
		return
	for i in range(_vault_grid.get_child_count()):
		var slot: Control = _vault_grid.get_child(i) as Control
		if slot == null:
			continue
		var state := "normal"
		if i == _selected_slot:
			state = "selected"
		elif i == _hovered_slot:
			state = "hover"
		slot.add_theme_stylebox_override("panel", _get_slot_style(state))

## Pointer hover on a cell, so the slot under the cursor reads as clickable.
func _on_slot_hover(index: int, entered: bool) -> void:
	if entered:
		_hovered_slot = index
	elif _hovered_slot == index:
		_hovered_slot = -1
	else:
		return
	_repaint_slot_styles()

## The one line under the grid: the empty state, the selection, the empty
## slot the player just tapped, or the hint.
func _update_status() -> void:
	if _status_label == null:
		return
	var text := ""
	if _vault_data.is_empty():
		text = "No vault is open on this tab."
	elif _slot_data.is_empty():
		text = _empty_vault_text()
	elif _selected_slot >= 0:
		if _slot_data.has(_selected_slot):
			var info: Dictionary = _slot_data[_selected_slot]
			var qty: int = maxi(int(info.get("quantity", 1)), 1)
			text = "Selected: %s x%d (slot %d)" % [_slot_item_name(info), qty, _selected_slot + 1]
		else:
			text = "Slot %d is empty." % (_selected_slot + 1)
	else:
		text = "Select a slot, then choose Withdraw."
	_status_label.text = text
	_status_label.tooltip_text = text

## The empty state names the tab it is looking at.
func _empty_vault_text() -> String:
	match _current_tab:
		VaultTab.GUILD:
			return "Guild vault is empty. Use Deposit to store items from your bag."
		VaultTab.ACCOUNT:
			return "Account vault is empty. Use Deposit to store items from your bag."
		_:
			return "Your vault is empty. Use Deposit to store items from your bag."

## Withdraw needs a slot that holds something: a disabled button says so before
## the click, and the status line says what to do instead.
func _update_actions() -> void:
	if _withdraw_btn == null:
		return
	var can_withdraw: bool = _selected_slot >= 0 and _slot_data.has(_selected_slot)
	_withdraw_btn.disabled = not can_withdraw
	# Disabled says WHY on hover and to a reader; enabled gets the action
	# sentence back so a stale reason can never stick to a live button.
	_withdraw_btn.tooltip_text = "" if can_withdraw else WITHDRAW_GATE_REASON
	UIStyles.apply_accessibility(_withdraw_btn, "Withdraw",
		WITHDRAW_DESC if can_withdraw else WITHDRAW_GATE_REASON, _withdraw_btn.focus_mode)

## Grow the grid to the vault's advertised size (never fewer than one
## boardful). The bag's `_ensure_grid_slots` is the same shape.
func _ensure_vault_slots(count: int) -> void:
	if _vault_grid == null:
		return
	var want: int = maxi(count, GRID_COLS * GRID_ROWS)
	while _vault_grid.get_child_count() < want:
		var i: int = _vault_grid.get_child_count()
		_vault_grid.add_child(_create_slot(i))

## THE WHOLE-ROW CUT: the body's visible height is a whole number of slot rows,
## so the last row is never sliced (the 800x450 frame showed row 31..35 cut by
## the action row). The law is `UIStyles.snap_body_height` -- the same one the
## character body and the bag use.
func _snap_grid_body() -> void:
	if _scroll == null or not is_instance_valid(_scroll) or not is_inside_tree():
		return
	var pitch: float = row_pitch()
	if pitch <= 0.0:
		return
	# Regrow first: the snap is a function of the glass, not a ratchet.
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size.y = SCROLL_FLOOR
	await get_tree().process_frame
	if _scroll == null or not is_instance_valid(_scroll):
		return
	var available: float = _scroll.size.y
	var snapped: float = UIStyles.snap_body_height(available, pitch)
	if snapped <= 0.0 or snapped >= available - 0.5:
		return
	_scroll.custom_minimum_size.y = snapped
	# Fill, never expand: an expanding body is stretched back to the sliver the
	# snap just removed.
	_scroll.size_flags_vertical = Control.SIZE_FILL

func _create_slot(index: int) -> Control:
	var slot := PanelContainer.new()
	slot.name = "Slot_%d" % index
	var cell: float = cell_size()
	slot.custom_minimum_size = Vector2(cell, cell)
	# A slot is a TAP TARGET: it selects, and Withdraw acts on the selection.
	slot.mouse_filter = Control.MOUSE_FILTER_STOP
	slot.gui_input.connect(_on_slot_input.bind(index))
	slot.mouse_entered.connect(_on_slot_hover.bind(index, true))
	slot.mouse_exited.connect(_on_slot_hover.bind(index, false))

	var style := _get_slot_style("normal")
	slot.add_theme_stylebox_override("panel", style)

	# Item icon placeholder
	var icon := TextureRect.new()
	icon.name = "ItemIcon"
	icon.visible = false
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(cell - 8.0, cell - 8.0)
	slot.add_child(icon)

	# Quantity label
	var qty := Label.new()
	qty.name = "Quantity"
	qty.visible = false
	qty.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	qty.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	qty.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	# A PanelContainer fits every child to its content box, so the anchors above
	# do not place this label: its ALIGNMENT does. Without these two lines the
	# count drew top-left on top of the slot number.
	qty.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	qty.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	slot.add_child(qty)

	# Slot number
	var num := Label.new()
	num.text = str(index + 1)
	num.set_anchors_preset(Control.PRESET_TOP_LEFT)
	num.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	num.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	slot.add_child(num)

	# Keyboard reach: a slot was mouse-only (a PanelContainer is not focusable
	# by default), so a keyboard player could not choose a slot to withdraw.
	slot.focus_mode = Control.FOCUS_ALL
	slot.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	UIStyles.apply_accessibility(slot, "Empty vault slot %d" % (index + 1),
		"Select this slot, then choose Withdraw")

	return slot

## The spoken/display name of a stored item, from the vault's slot record
## ({"id", "quantity", "data": {"name", ...}}).
func _slot_item_name(slot_info: Dictionary) -> String:
	var nested = slot_info.get("data", {})
	if nested is Dictionary:
		var nested_name: String = str(nested.get("name", "")).strip_edges()
		if nested_name != "":
			return nested_name
	var direct: String = str(slot_info.get("name", "")).strip_edges()
	if direct != "":
		return direct
	return str(slot_info.get("id", "")).strip_edges()

func _get_slot_style(type: String) -> StyleBoxFlat:
	var bg: Color = UIStyles.COLORS.background_dark
	var border: Color = UIStyles.COLORS.border
	match type:
		"hover":
			bg = UIStyles.COLORS.surface_raised
			border = UIStyles.COLORS.border_highlight
		"selected":
			bg = UIStyles.COLORS.surface_raised
			border = UIStyles.COLORS.accent_gold
	return UIStyles.create_panel_style(bg, border, 2, "sm", "xs")

## The slot's own tap. Nothing was connected here, so no slot could ever be
## selected and Withdraw answered "Select a slot to withdraw from" forever.
func _on_slot_input(event: InputEvent, index: int) -> void:
	# The slot has MOUSE_FILTER_STOP, so the tap ends here; no accept_event()
	# from the panel (that would mark it handled one level too high).
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_on_slot_clicked(index)
		return
	# Keyboard: Enter/Space selects the focused slot, arrows walk the grid and
	# move the focus with the selection (the bag's law), so Withdraw answers
	# the slot the player can see highlighted.
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.is_action_pressed("ui_accept"):
			_on_slot_clicked(index)
			get_viewport().set_input_as_handled()
			return
		var step := 0
		if key.is_action_pressed("ui_left"):
			step = -1
		elif key.is_action_pressed("ui_right"):
			step = 1
		elif key.is_action_pressed("ui_up"):
			step = -GRID_COLS
		elif key.is_action_pressed("ui_down"):
			step = GRID_COLS
		if step != 0:
			_step_slot_focus(index, step)
			get_viewport().set_input_as_handled()

func _step_slot_focus(from_index: int, step: int) -> void:
	if _vault_grid == null:
		return
	var count: int = _vault_grid.get_child_count()
	if count <= 0:
		return
	var next_index: int = clampi(from_index + step, 0, count - 1)
	var slot: Control = _vault_grid.get_child(next_index) as Control
	if slot == null or not is_instance_valid(slot):
		return
	slot.grab_focus()
	_on_slot_clicked(next_index)
	if _scroll != null and _scroll.has_method("ensure_control_visible"):
		_scroll.ensure_control_visible(slot)

func _on_slot_clicked(index: int) -> void:
	_selected_slot = index
	_populate_grid()

func _on_deposit() -> void:
	if not _vault_svc():
		show_notification("VaultService unavailable", false)
		return

	var player_id := str(_pm().get_local_player_id()) if _pm() else ""
	if player_id.is_empty():
		return

	var inv_svc: Node = _inv_svc()
	if inv_svc == null:
		show_notification("InventoryService unavailable", false)
		return

	var inv: InventoryComponent = inv_svc.get_inventory(player_id)
	if inv == null:
		show_notification("Could not load inventory", false)
		return

	var items: Array = inv.get_all_items()
	if items.is_empty():
		show_notification("No items to deposit", false)
		return

	_show_deposit_dialog(items)

func _show_deposit_dialog(items: Array) -> void:
	# The rows ARE the dialog: a row deposits that item.
	InteractionModal.show_content(self, "Deposit Item", "",
		func(content: VBoxContainer, modal: Control) -> void:
			var scroll := preload("res://ui/components/drag_scroll.gd").new()
			# Fit the rows: a two-item bag drew a 550 px tall dialog full of
			# empty space. The list still scrolls once it passes 240 px.
			var scroll_h: float = clampf(float(items.size()) * (UIStyles.tap_floor() + float(UIStyles.space("sm"))), 88.0, 240.0)
			scroll.custom_minimum_size = Vector2(300, scroll_h)
			content.add_child(scroll)
			var vbox := VBoxContainer.new()
			vbox.custom_minimum_size.x = 280
			scroll.add_child(vbox)
			for i in range(items.size()):
				var item: Item = items[i]
				if item == null:
					continue
				var btn := Button.new()
				# Item is a typed Resource: read the fields directly. Object.has()
				# reported false for the script's own exports, so every row fell
				# back to "Item #0", "Item #1".
				var shown_name: String = str(item.display_name).strip_edges()
				if shown_name.is_empty():
					shown_name = str(item.id).strip_edges()
				if shown_name.is_empty():
					shown_name = "Item #%d" % i
				btn.text = shown_name
				btn.focus_mode = Control.FOCUS_ALL
				btn.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
				btn.tooltip_text = "Deposit %s" % shown_name
				UIStyles.apply_accessibility(btn, shown_name,
					"Deposit %s into the vault." % shown_name, Control.FOCUS_ALL)
				btn.pressed.connect(func() -> void:
					modal.close_modal()
					_deposit_item(item)
				)
				vbox.add_child(btn),
		"", false)


func _deposit_item(item: Item) -> void:
	if _vault_svc() == null or item == null:
		return

	var player_id := str(_pm().get_local_player_id()) if _pm() else ""
	if player_id.is_empty():
		return

	var vault_type: int
	match _current_tab:
		VaultTab.PERSONAL:
			vault_type = VaultSvcScript.VaultType.PERSONAL
		VaultTab.GUILD:
			vault_type = VaultSvcScript.VaultType.GUILD
		VaultTab.ACCOUNT:
			vault_type = VaultSvcScript.VaultType.ACCOUNT
		_:
			return

	var item_dict: Dictionary = {
		"id": str(item.id),
		"name": str(item.display_name) if str(item.display_name) != "" else str(item.id),
		"icon_path": str(item.icon_path),
		"rarity": int(item.rarity),
		"stack_size": int(item.stack_size),
	}
	var success: bool = _vault_svc().deposit_item(player_id, vault_type, item_dict)
	if not success:
		show_notification("Failed to deposit item", false)
	else:
		var item_name: String = str(item.display_name) if str(item.display_name) != "" else (str(item.id) if str(item.id) != "" else "item")
		show_notification("Deposited: %s" % item_name)
		_refresh_vault()

func _on_withdraw() -> void:
	if _selected_slot < 0:
		show_notification("Select a slot to withdraw from", false)
		return
	if not _slot_data.has(_selected_slot):
		# A selected slot can be empty: say THAT, not "select a slot".
		show_notification("That slot is empty", false)
		return
	if not _vault_svc():
		show_notification("VaultService unavailable", false)
		return

	var player_id := str(_pm().get_local_player_id()) if _pm() else ""
	if player_id.is_empty():
		return

	var vault_type: int
	match _current_tab:
		VaultTab.PERSONAL:
			vault_type = VaultSvcScript.VaultType.PERSONAL
		VaultTab.GUILD:
			vault_type = VaultSvcScript.VaultType.GUILD
		VaultTab.ACCOUNT:
			vault_type = VaultSvcScript.VaultType.ACCOUNT
		_:
			return

	var result: Dictionary = _vault_svc().withdraw_item(player_id, vault_type, _selected_slot)
	if result.is_empty():
		show_notification("Failed to withdraw item", false)
	else:
		var item_name: String = "item"
		var data = result.get("data")
		if data is Dictionary and str(data.get("name", "")) != "":
			item_name = str(data.get("name", ""))
		elif result.has("item_name") and str(result.get("item_name", "")) != "":
			item_name = str(result.get("item_name", ""))
		elif str(result.get("id", "")) != "":
			item_name = str(result.get("id", ""))
		show_notification("Withdrew: %s" % item_name)
		_clear_selection()
		_refresh_vault()

func _on_expand() -> void:
	if not _vault_svc():
		show_notification("VaultService unavailable", false)
		return
	if _vault_data.is_empty():
		show_notification("No vault is open", false)
		return

	var size: int = _vault_data.get("size") if "size" in _vault_data else 0
	var vt: int
	match _current_tab:
		VaultTab.PERSONAL:
			vt = VaultSvcScript.VaultType.PERSONAL
		VaultTab.GUILD:
			vt = VaultSvcScript.VaultType.GUILD
		VaultTab.ACCOUNT:
			vt = VaultSvcScript.VaultType.ACCOUNT
		_:
			vt = VaultSvcScript.VaultType.PERSONAL
	var cost: Dictionary = _vault_svc().get_expansion_cost(vt, size)
	var gold_cost: int = cost.get("gold", 0) if cost is Dictionary else 0
	var next_size: int = int(cost.get("next_size", size)) if cost is Dictionary else size
	# No modal for an expansion that cannot happen: the old code asked
	# "Expand for 0 gold?" on a maxed vault and then blamed the player's gold.
	if bool(cost.get("refused", false)) or gold_cost < 0:
		show_notification("This vault cannot be expanded", false)
		return
	if next_size <= size:
		show_notification("This vault is at its largest size", false)
		return

	InteractionModal.show_modal(self, "Expand Vault",
		"Expand vault by 10 slots for %d gold?" % gold_cost, "Expand", false,
		func(_text: String) -> void: _on_expand_confirmed(gold_cost))

func _on_expand_confirmed(gold_cost: int) -> void:
	var player_id := str(_pm().get_local_player_id()) if _pm() else ""
	if player_id.is_empty():
		return

	var vault_type: int
	match _current_tab:
		VaultTab.PERSONAL:
			vault_type = VaultSvcScript.VaultType.PERSONAL
		VaultTab.GUILD:
			vault_type = VaultSvcScript.VaultType.GUILD
		VaultTab.ACCOUNT:
			vault_type = VaultSvcScript.VaultType.ACCOUNT
		_:
			return

	var result: bool = _vault_svc().expand_vault(player_id, vault_type, 10)
	if result:
		show_notification("Vault expanded by 10 slots!")
		_refresh_vault()
	else:
		show_notification("Could not expand the vault. Check your gold.", false)

func _on_item_changed(player_id: String, vault_type: int, item_id: String, quantity: int) -> void:
	_refresh_vault()

func _on_gold_changed(player_id: String, vault_type: int, amount: int) -> void:
	_refresh_vault()

func close() -> void:
	var player_id := str(_pm().get_local_player_id()) if _pm() else ""
	if not player_id.is_empty() and _vault_svc() != null:
		var vault_type: int
		match _current_tab:
			VaultTab.PERSONAL:
				vault_type = VaultSvcScript.VaultType.PERSONAL
			VaultTab.GUILD:
				vault_type = VaultSvcScript.VaultType.GUILD
			VaultTab.ACCOUNT:
				vault_type = VaultSvcScript.VaultType.ACCOUNT
		_vault_svc().close_vault(player_id, vault_type)

	super.close()
