## test_shop_pane.gd - the vendor pane's seat, its tap targets and its rows.
##
## A fresh 800x450 frame (round 109) of the real vendor pane proved three
## things this gate pins on the built panel, not on a picture:
##
##   A. THE BOARD HAS A RECT AND A MARGIN. It was a bare Control whose Panel
##      centred on 0x0, so the frame read the content CLIPPED at the left edge:
##      the subtitle drew as `TARTER PLAINS` (the S off-screen), prices as
##      `749`, and the first item column was sliced. Every content child must
##      now lie INSIDE the board, and the board inside the frame.
##   B. EVERY TAP TARGET TAKES THE FLOOR. The frame read 35 px cells, 25 px
##      tabs and a 24 px footer; the floor is `UIStyles.tap_floor()`.
##   C. THE SCROLL BODY IS A WHOLE NUMBER OF ROWS. The frame read the last
##      item row as a slice under `Select an item`; the body now wears the one
##      whole-row law (`UIStyles.snap_body_height`) on this pane's own pitch.
##
## Run: sh ./scripts/godot_test_runner.sh test_shop_pane
## Exit 0 = every leg passed.
extends SceneTree

const ShopScript = preload("res://ui/components/shop_ui.gd")
const UIStyles = preload("res://ui/components/ui_styles.gd")

## A short run must not pass as a green one.
const MIN_LEGS: int = 7

var _pass: int = 0
var _fail: int = 0
var _ui: Control = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== SHOP PANE ===")
	_ui = ShopScript.new()
	root.add_child(_ui)
	# Two frames: the panel builds in _ready, and the deferred standard header
	# pass lands after it.
	await process_frame
	await process_frame
	_check("the shop builds its Panel", _ui.get_panel() != null)
	if _ui.get_panel() == null:
		_finish()
		return

	# Open the way the vendor does (open() -> _on_open -> the seat).
	_ui.open("")
	await process_frame
	await process_frame
	await process_frame

	var panel: PanelContainer = _ui.get_panel()
	var board: Rect2 = panel.get_global_rect()
	var frame: Rect2 = root.get_visible_rect()
	print("  board=%s frame=%s floor=%.1f" % [str(board), str(frame), UIStyles.tap_floor()])

	# --- A. the board has a rect with a margin on all four sides -----------
	_check("A the board is not full-bleed (it has a margin on the left and right)",
		board.position.x >= 1.0 and board.end.x <= frame.size.x - 1.0,
		"board x %.1f..%.1f of %.1f" % [board.position.x, board.end.x, frame.size.x])
	_check("A the board is not full-bleed (it has a margin on the top and bottom)",
		board.position.y >= 1.0 and board.end.y <= frame.size.y - 1.0,
		"board y %.1f..%.1f of %.1f" % [board.position.y, board.end.y, frame.size.y])

	var main: Node = panel.get_node_or_null("Main")
	_check("A the panel has its one content box", main != null)
	if main == null:
		_finish()
		return
	var outside: Array = []
	for child in main.get_children():
		var c: Control = child as Control
		if c == null or not c.visible:
			continue
		if not board.encloses(c.get_global_rect()):
			outside.append("%s %s" % [c.name, str(c.get_global_rect())])
	_check("A every content child lies INSIDE the board (this is what the frame clipped)",
		outside.is_empty(), "outside: %s" % str(outside))

	# --- B. every tap target takes the floor ------------------------------
	var floor_units: float = UIStyles.tap_floor()
	var grid: GridContainer = _ui.get("_item_grid")
	_check("B the item cells take the tap floor", grid != null and grid.get_child_count() > 0
		and (grid.get_child(0) as Control).size.x >= floor_units - 0.5
		and (grid.get_child(0) as Control).size.y >= floor_units - 0.5,
		"cell=%s floor=%.1f" % [str((grid.get_child(0) as Control).size) if grid and grid.get_child_count() > 0 else "none", floor_units])
	var tab_bar: Control = _ui.get("_tab_buy").get_parent() as Control if _ui.get("_tab_buy") != null else null
	_check("B the tab row takes the tap floor",
		tab_bar != null and tab_bar.size.y >= floor_units - 0.5,
		"tab row=%.1f floor=%.1f" % [tab_bar.size.y if tab_bar != null else -1.0, floor_units])
	var footer: Control = main.get_node_or_null("Footer") as Control
	_check("B the footer row takes the tap floor",
		footer != null and footer.size.y >= floor_units - 0.5,
		"footer=%.1f floor=%.1f" % [footer.size.y if footer != null else -1.0, floor_units])

	# --- C. the scroll body is a whole number of rows ---------------------
	var scroll: ScrollContainer = _ui.get("_scroll")
	var pitch: float = float(_ui.call("_row_pitch"))
	var body_h: float = scroll.size.y if scroll != null else 0.0
	var rows: float = body_h / pitch if pitch > 0.0 else -1.0
	_check("C the scroll body is a whole number of rows (no sliced row at the end)",
		scroll != null and pitch > 0.0 and body_h > 0.0 and absf(rows - roundf(rows)) < 0.02,
		"body=%.1f pitch=%.1f rows=%.3f" % [body_h, pitch, rows])

	await process_frame
	_ui.queue_free()
	await process_frame
	_finish()


# --- helpers ---------------------------------------------------------------

func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS: %s%s" % [label, ("  [%s]" % detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, ("  [%s]" % detail) if detail != "" else ""])


func _finish() -> void:
	var ran: int = _pass + _fail
	if ran < MIN_LEGS:
		_fail += 1
		print("FAIL: the suite ran %d of at least %d legs" % [ran, MIN_LEGS])
	print("SHOP_PANE: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
