## test_bank_pane - the Bank pane's own layout law, measured on the real pane.
##
## Round 109's 800x450 frame of the real vault (reached by walking to the
## village banker with the door's `walk_to`) proved six defects at once:
##
##   * the board was FLUSH at the glass corner (its left border on column 0 and
##     its top border on row 0), because a plain Control child of MenuManager's
##     CanvasLayer has no box to centre in;
##   * a slot cell was 48 units (30 px) -- under the 44 px tap floor and half
##     the bag's cell;
##   * the tab row and the action row were 40 units (25 px), under the floor;
##   * the last grid row was SLICED by the action row (a half row);
##   * the grid drew 50 cells while the stamp said 0/100, so half the vault was
##     unreachable;
##   * and `_scroll` was a LOCAL that shadowed the member, so the body could
##     never be dressed or cut.
##
## This gate pins the fixes on the laws they now read (seat_board, tap_floor,
## snap_body_height) instead of on the numbers, so a retune cannot pass it by
## accident. Run: bash scripts/godot_test_runner.sh test_bank_pane
extends SceneTree

const BANK_UI := "res://ui/components/bank_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

## The vault the frame showed: 100 slots advertised, four rows visible.
const VAULT_SIZE: int = 100

var _pass: int = 0
var _fail: int = 0
var _bank: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("BANK_PANE: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	var script: Script = load(BANK_UI)
	if script == null:
		_check("the Bank pane script loads", false)
		return
	_bank = script.new()
	root.add_child(_bank)
	await process_frame
	_bank.open("bank_probe")
	await process_frame
	await process_frame
	# A real vault payload: the pane's own refresh is gated on a live player,
	# so the gate states the record directly and drives the same private pass
	# the refresh runs.
	_bank._vault_data = {"size": VAULT_SIZE, "slots": []}
	_bank._populate_grid()
	_bank._update_slot_display()
	_bank._snap_grid_body()
	await process_frame
	await process_frame
	await process_frame

	var panel: PanelContainer = _bank.get_panel()
	_check("the pane built its board", panel != null)
	if panel == null:
		return
	var rect: Rect2 = panel.get_global_rect()
	var glass: Vector2 = _bank.get_viewport_rect().size
	var floor_units: float = UIStyles.tap_floor()
	print("  glass=%.1fx%.1f board=%.1f,%.1f %.1fx%.1f floor=%.1f"
		% [glass.x, glass.y, rect.position.x, rect.position.y, rect.size.x, rect.size.y, floor_units])

	# --- THE SEAT: a margin on all four sides, centred -------------------
	_check("the board is NOT flush: it has a margin from the left and the top edge",
		rect.position.x > 1.0 and rect.position.y > 1.0,
		"board at %.1f,%.1f" % [rect.position.x, rect.position.y])
	_check("the board ends inside the right and the bottom edge",
		rect.end.x < glass.x - 1.0 and rect.end.y < glass.y - 1.0,
		"board ends %.1f,%.1f of %.1f,%.1f" % [rect.end.x, rect.end.y, glass.x, glass.y])
	_check("the board is centred in the glass",
		absf(rect.position.x - (glass.x - rect.size.x) * 0.5) <= 1.5
		and absf(rect.position.y - (glass.y - rect.size.y) * 0.5) <= 1.5,
		"offset %.1f,%.1f" % [rect.position.x - (glass.x - rect.size.x) * 0.5,
			rect.position.y - (glass.y - rect.size.y) * 0.5])

	# --- THE TAP FLOOR: cells, tabs and the action row -------------------
	var cell: float = script.cell_size()
	_check("a cell is at least the tap floor (it drew 30 px on an 800x450 glass)",
		cell >= floor_units - 0.01, "cell=%.1f floor=%.1f" % [cell, floor_units])
	var first_slot := _bank._vault_grid.get_child(0) as Control
	_check("the DRAWN slot takes the cell size",
		first_slot != null and first_slot.size.y >= floor_units - 0.01,
		"slot=%.1f" % (first_slot.size.y if first_slot != null else -1.0))
	var tab_row := _find_child(_bank.get_content(), "TabBar")
	_check("the tab row is at least the tap floor",
		tab_row != null and tab_row.size.y >= floor_units - 0.01,
		"tab row=%.1f" % (tab_row.size.y if tab_row != null else -1.0))
	var actions := _find_child(_bank.get_content(), "Actions")
	_check("the action row is at least the tap floor",
		actions != null and actions.size.y >= floor_units - 0.01,
		"action row=%.1f" % (actions.size.y if actions != null else -1.0))
	var deposit: Button = _bank._deposit_btn
	_check("a drawn action button is at least the tap floor tall",
		deposit != null and deposit.size.y >= floor_units - 0.01,
		"deposit=%.1f" % (deposit.size.y if deposit != null else -1.0))

	# --- THE WHOLE-ROW CUT ----------------------------------------------
	var pitch: float = script.row_pitch()
	var body: ScrollContainer = _bank._scroll
	_check("the vault grid rides a scroll body the pane can reach (not a shadowed local)",
		body != null and is_instance_valid(body), "body=%s" % str(body != null))
	if body != null:
		var shown: float = body.size.y
		var rows: float = shown / pitch if pitch > 0.0 else 0.0
		_check("the visible body is a whole number of slot rows (the frame sliced row 31..35)",
			pitch > 0.0 and shown >= pitch - 0.5 and absf(rows - roundf(rows)) * pitch <= 0.6,
			"body=%.1f pitch=%.1f rows=%.3f" % [shown, pitch, rows])
		_check("the grid's own gap is the pitch's gap (one number, not two)",
			int(_bank._vault_grid.get_theme_constant("h_separation")) == int(UIStyles.space("xs")),
			"gap=%d rung=%d" % [int(_bank._vault_grid.get_theme_constant("h_separation")), int(UIStyles.space("xs"))])

	# --- THE ONE SNAP LAW, on the law itself ----------------------------
	var three: float = pitch * 3.0
	_check("a body ONE unit taller than three rows snaps DOWN to three rows",
		absf(UIStyles.snap_body_height(three + 1.0, pitch) - three) <= 0.01,
		"snap(%.1f, %.1f)=%.1f" % [three + 1.0, pitch, UIStyles.snap_body_height(three + 1.0, pitch)])

	# --- THE GRID DRAWS THE VAULT'S OWN SIZE ----------------------------
	_check("the grid draws the vault's advertised size (it drew 50 cells against 0/100)",
		_bank._vault_grid.get_child_count() == VAULT_SIZE,
		"cells=%d size=%d" % [_bank._vault_grid.get_child_count(), VAULT_SIZE])
	_check("the stamp and the grid read the same number",
		_bank._slot_count_label.text == "0 / %d slots" % VAULT_SIZE,
		"stamp='%s'" % _bank._slot_count_label.text)

	await _test_states()
	_bank.close()
	_bank.queue_free()
	await process_frame


## The states the empty vault never showed: what the numbers mean, the empty
## line, a picked slot, the hover box, Withdraw's disabled state, and the
## honest refusals (empty slot, no vault, a vault already at its ceiling).
func _test_states() -> void:
	# --- THE GOLD ROW SAYS WHAT IT COUNTS ------------------------------
	var gold_title: Label = null
	var gold_row := _find_child(_bank.get_content(), "GoldRow")
	if gold_row != null:
		for c in gold_row.get_children():
			if c is Label and String((c as Label).text).begins_with("Vault gold"):
				gold_title = c as Label
	_check("the gold row names the vault's purse, not the player's ('Vault gold: ')",
		gold_title != null, "title=%s" % (str(gold_title.text) if gold_title != null else "missing"))

	# --- THE EMPTY STATE -------------------------------------------------
	var status: Label = _bank._status_label
	_check("the pane carries one status line under the grid", status != null)
	if status == null:
		return
	_check("an empty Personal vault says so instead of a bare wall of boxes",
		status.text == "Your vault is empty. Use Deposit to store items from your bag.",
		"status='%s'" % status.text)
	_check("Withdraw is disabled while no slot with an item is selected",
		_bank._withdraw_btn.disabled, "disabled=%s" % str(_bank._withdraw_btn.disabled))
	_check("Deposit stays enabled on an empty vault", not _bank._deposit_btn.disabled)

	# --- THE GRID IS CENTRED IN THE BODY ---------------------------------
	await process_frame
	var body: ScrollContainer = _bank._scroll
	if body != null:
		var grid_rect: Rect2 = _bank._vault_grid.get_global_rect()
		var body_rect: Rect2 = body.get_global_rect()
		var grid_mid: float = grid_rect.position.x + grid_rect.size.x * 0.5
		var body_mid: float = body_rect.position.x + body_rect.size.x * 0.5
		var bar: VScrollBar = body.get_v_scroll_bar()
		var bar_w: float = bar.custom_minimum_size.x if bar != null else 0.0
		_check("the vault grid is centred in the scroll body (it hugged the left edge)",
			absf(grid_mid - body_mid) <= 1.5 and grid_rect.end.x <= body_rect.end.x - bar_w,
			"grid mid=%.1f body mid=%.1f (grid %.1f..%.1f body %.1f..%.1f bar=%.1f)"
				% [grid_mid, body_mid, grid_rect.position.x, grid_rect.end.x,
					body_rect.position.x, body_rect.end.x, bar_w])

	# --- A STORED STACK: STATUS, SELECTION, HOVER, BUTTON STATE ---------
	_bank._vault_data = {"size": VAULT_SIZE, "gold": 25, "slots": [
		{},
		{"id": "item_probe_sword", "quantity": 2, "data": {"name": "Iron Sword"}},
	]}
	_bank._populate_grid()
	_bank._update_gold_display()
	_bank._update_slot_display()
	_check("a vault with items shows the hint before a pick",
		status.text == "Select a slot, then choose Withdraw.", "status='%s'" % status.text)
	_check("the count stamp follows the stored item",
		_bank._slot_count_label.text == "1 / %d slots" % VAULT_SIZE,
		"count='%s'" % _bank._slot_count_label.text)
	_check("the gold read-out shows the vault's own gold", _bank._gold_label.text == "25",
		"gold='%s'" % _bank._gold_label.text)
	_bank._on_slot_clicked(1)
	_check("picking a filled slot lights Withdraw", not _bank._withdraw_btn.disabled)
	_check("the status line names the picked item, its count and its slot",
		status.text == "Selected: Iron Sword x2 (slot 2)", "status='%s'" % status.text)
	_bank._on_slot_clicked(0)
	_check("picking an EMPTY slot disables Withdraw again", _bank._withdraw_btn.disabled)
	_check("the status line says the picked slot is empty, not 'select a slot'",
		status.text == "Slot 1 is empty.", "status='%s'" % status.text)

	# Hover: the authored hover box is drawn, and selection wins over hover.
	var slot0: Control = _bank._vault_grid.get_child(0) as Control
	var slot1: Control = _bank._vault_grid.get_child(1) as Control
	var selected_style: StyleBoxFlat = _bank._get_slot_style("selected")
	var hover_style: StyleBoxFlat = _bank._get_slot_style("hover")
	_bank._on_slot_hover(1, true)
	var s1_box := slot1.get_theme_stylebox("panel") as StyleBoxFlat
	_check("hover paints the pointer slot with the authored hover box",
		s1_box != null and s1_box.border_color == hover_style.border_color,
		"slot1 border=%s hover=%s" % [str(s1_box.border_color) if s1_box != null else "none", str(hover_style.border_color)])
	_bank._on_slot_hover(1, false)
	var s1_back := slot1.get_theme_stylebox("panel") as StyleBoxFlat
	_check("leaving a slot restores its plain box",
		s1_back != null and s1_back.border_color == _bank._get_slot_style("normal").border_color)
	_bank._on_slot_hover(0, true)
	var s0_box := slot0.get_theme_stylebox("panel") as StyleBoxFlat
	_check("the selected slot keeps its selected box while hovered",
		s0_box != null and s0_box.border_color == selected_style.border_color,
		"slot0 border=%s selected=%s" % [str(s0_box.border_color) if s0_box != null else "none", str(selected_style.border_color)])
	_bank._on_slot_hover(0, false)

	# --- A SLOT INDEX NEVER LEAVES ITS TAB -------------------------------
	_bank._selected_slot = 1
	_bank._on_tab_clicked(BankUI.VaultTab.ACCOUNT)
	_check("switching tabs drops the slot picked on the old tab",
		_bank._selected_slot == -1 and _bank._hovered_slot == -1,
		"selected=%d hovered=%d" % [_bank._selected_slot, _bank._hovered_slot])

	# --- HONEST REFUSALS, THROUGH THE ONE NOTIFICATION DOOR --------------
	var spy := ToastSpy.new()
	spy.name = "NotificationToast"
	root.add_child(spy)
	_bank._selected_slot = 0
	_bank._on_withdraw()
	_check("Withdraw on an empty picked slot says the slot is empty",
		spy.messages.has("That slot is empty"), "messages=%s" % str(spy.messages))
	spy.messages.clear()
	_bank._selected_slot = -1
	_bank._on_withdraw()
	_check("Withdraw with nothing picked asks for a slot",
		spy.messages.has("Select a slot to withdraw from"), "messages=%s" % str(spy.messages))
	spy.messages.clear()
	_bank._current_tab = BankUI.VaultTab.PERSONAL
	_bank._vault_data = {}
	_bank._on_expand()
	_check("Expand with no vault open says so instead of opening a modal",
		spy.messages.has("No vault is open"), "messages=%s" % str(spy.messages))
	spy.messages.clear()
	_bank._vault_data = {"size": 200, "slots": []}
	_bank._on_expand()
	_check("Expand on a vault at its ceiling refuses by name instead of a '0 gold?' modal",
		spy.messages.has("This vault is at its largest size"), "messages=%s" % str(spy.messages))
	spy.messages.clear()
	spy.queue_free()
	await process_frame


## A stand-in toast face: UIPanel.show_notification routes to a HUD
## NotificationToast when one is mounted, so the gate mounts this stub under
## that name and reads the messages the pane really sent.
class ToastSpy extends Node:
	var messages: Array = []

	func show_toast(message: String, _type: int = 0, _title: String = "", _duration: float = 0.0, _action: String = "", _action_data: Dictionary = {}) -> void:
		messages.append(message)


func _find_child(box: Node, child_name: String) -> Control:
	if box == null:
		return null
	for c in box.get_children():
		if String(c.name) == child_name:
			return c as Control
	return null


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok   %s%s" % [label, (" (%s)" % detail) if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL %s%s" % [label, (" (%s)" % detail) if detail != "" else ""])
