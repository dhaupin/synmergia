## test_menu_bar_fit - a menu row never clips its own words.
##
## Round 77's engine frame (`artifacts/play/round77/02_menu_bar.png`) showed the
## expanded menu's bottom edge cutting a row (the label under `Bank/Vault [B]`
## was half a glyph) and a row whose WIDTH was a guessed 200 px floor. The two
## causes were arithmetic, so the law is arithmetic a test can ask with no
## renderer:
##
##   1 a row is at least as wide as its own label plus the stylebox padding
##     (`row_fit_width`), and the panel is the widest row plus the scrollbar
##     (`panel_width_for`);
##   2 the list's height is the canvas share AND the frame's own bottom edge
##     (`menu_cap`), snapped DOWN to whole rows (`list_height`) so the cut
##     lands in a gap, never in a letter.
##
## The gate also proves the two things a fit could break: the avatar chip keeps
## its class ICON (never a keycap glyph), and a bigger text rung re-sizes the
## rows instead of clipping them (and does not compound on a second pass).
##
## Run: bash scripts/godot_test_runner.sh test_menu_bar_fit
extends SceneTree

const BAR_SCRIPT := "res://ui/components/main_menu_bar.gd"
const WARRIOR_ICON := "res://ui/icons/classes/human_warrior.png"
## The four frame sizes a player really has (canvas units).
const SIZES: Array = [Vector2(1920, 1080), Vector2(1280, 720), Vector2(1024, 600), Vector2(800, 450)]
## The width floor the old builder hard-coded. A longer label than this is the
## negative control: the row must grow past it, not clip.
const OLD_ROW_W: float = 200.0
const KEYCAP := "^\\[[A-Za-z][A-Za-z0-9]?\\]$"

var _pass := 0
var _fail := 0
var _bar: Control = null
var _stage: Control = null


func _initialize() -> void:
	await process_frame
	await _leg_row_fit()
	await _leg_panel_width()
	await _leg_list_height()
	await _leg_mounted_rows()
	await _leg_text_scale()
	await _leg_avatar_icon()
	await _leg_visible_rect()
	print("MENU_BAR_FIT: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


func _mount() -> void:
	if _bar != null:
		return
	var script: Script = load(BAR_SCRIPT)
	_bar = script.new()
	_stage = Control.new()
	_stage.name = "Stage"
	_stage.size = Vector2(1280, 720)
	root.add_child(_stage)
	_stage.add_child(_bar)
	await process_frame
	await process_frame


func _rows() -> Array:
	var out: Array = []
	if _bar == null:
		return out
	var items: Node = _bar.get("_menu_items")
	if items == null:
		return out
	for child in items.get_children():
		if child is Button:
			out.append(child)
	return out


## 1. A row's own width floor is its label plus padding, never a constant.
func _leg_row_fit() -> void:
	var script: Script = load(BAR_SCRIPT)
	_check(script != null, "the menu bar script loads")
	if script == null:
		return
	# A row is an instance method on the bar, so this leg asks a real bar.
	var bar: Control = script.new()
	var short: Button = bar._create_menu_item("short", "Party", "P", "[P]")
	var long: Button = bar._create_menu_item("long", "Exit to Character Select", "", "[<<]")
	var short_w: float = script.row_fit_width(short)
	var long_w: float = script.row_fit_width(long)
	print("measured: 'Party [P]' needs %.1f px, '[<<] Exit to Character Select' needs %.1f px"
		% [short_w, long_w])
	_check(short_w > 0.0, "a row's fit width is positive (%.1f px)" % short_w)
	_check(long_w > short_w, "a longer label needs a wider row (%.1f > %.1f)" % [long_w, short_w])
	# Honest measurement: NO shipped label is wider than the old 200 px floor
	# (the widest is 194 px), so the frame's cut row was VERTICAL -- the
	# scroll viewport's bottom edge, fixed by the whole-row snap. The width
	# floor was still a guess, and the negative control below is the label
	# that breaks it.
	_check(long_w <= OLD_ROW_W, "no shipped label exceeds the old %.0f px floor (widest %.1f)"
		% [OLD_ROW_W, long_w])
	var huge: Button = bar._create_menu_item("huge", "Exit to Character Select And Save The World", "", "[<<]")
	var huge_w: float = script.row_fit_width(huge)
	_check(huge_w > OLD_ROW_W, "a label longer than the old floor grows its row (%.1f > %.0f)"
		% [huge_w, OLD_ROW_W])
	_check(huge.custom_minimum_size.x == huge_w, "the long row's minimum follows its label (%.1f)" % huge.custom_minimum_size.x)
	_check(not huge.clip_text, "the long row does not clip its text")
	huge.free()
	_check(short.custom_minimum_size.x == short_w, "the row's own minimum follows its label (%.1f)" % short.custom_minimum_size.x)
	_check(not long.clip_text, "a row does not clip its text")
	short.free()
	long.free()
	bar.free()


## 2. The panel is as wide as its widest row, plus the scrollbar allowance.
func _leg_panel_width() -> void:
	var script: Script = load(BAR_SCRIPT)
	if script == null:
		return
	var bar: Control = script.new()
	var a: Button = bar._create_menu_item("a", "Inventory", "I", "[I]")
	var b: Button = bar._create_menu_item("b", "Exit to Character Select", "", "[<<]")
	var w: float = script.panel_width_for([a, b])
	var widest: float = maxf(script.row_fit_width(a), script.row_fit_width(b))
	print("measured: panel %.1f px for the widest row %.1f px" % [w, widest])
	_check(w >= widest, "the panel is at least as wide as its widest row (%.1f >= %.1f)" % [w, widest])
	_check(w > widest, "the panel leaves the scrollbar room (%.1f > %.1f)" % [w, widest])
	_check(script.panel_width_for([]) >= 220.0, "an empty panel keeps its floor width")
	a.free()
	b.free()
	bar.free()


## 3. The list's height: the cap never leaves the frame, and a scrolling list
##    ends on a whole row.
func _leg_list_height() -> void:
	var script: Script = load(BAR_SCRIPT)
	if script == null:
		return
	for size in SIZES:
		var top := 76.0
		var cap: float = script.menu_cap(size.y, top)
		var h: float = script.list_height(1000.0, 48.0, cap)
		var bottom: float = top + h
		print("measured: %dx%d -> cap %.1f px, list %.1f px, bottom edge %.1f"
			% [int(size.x), int(size.y), cap, h, bottom])
		_check(bottom <= size.y, "the list fits inside %dx%d (bottom %.1f <= %.1f)"
			% [int(size.x), int(size.y), bottom, size.y])
		_check(fmod(h, 48.0) < 0.01, "the scrolling list ends on a whole row (%.1f px)" % h)
	# The old floor: maxf(300, ...) claimed 300 px under a bar at 76 on a 360 px
	# canvas, i.e. 16 px off the frame. The law must refuse that.
	var short_cap: float = script.menu_cap(360.0, 76.0)
	_check(short_cap <= 360.0 - 76.0, "a 360 px canvas leaves room under the bar (cap %.1f <= %.1f)"
		% [short_cap, 360.0 - 76.0])
	_check(short_cap < 300.0, "the old 300 px floor is refused on a 360 px canvas (%.1f < 300)" % short_cap)
	# A list shorter than the cap keeps its own height: no invented gap.
	_check(is_equal_approx(script.list_height(120.0, 48.0, 518.0), 120.0), "a short list keeps its own height")
	_check(is_equal_approx(script.list_height(1000.0, 0.0, 518.0), 518.0), "a zero row height falls back to the cap")


## 4. The mounted bar: every built row really fits its own label.
func _leg_mounted_rows() -> void:
	await _mount()
	var script: Script = load(BAR_SCRIPT)
	var rows: Array = _rows()
	_check(rows.size() >= 18, "the bar built its rows (%d)" % rows.size())
	var widest := 0.0
	var clipped := 0
	for row in rows:
		var fit: float = script.row_fit_width(row)
		if row.custom_minimum_size.x + 0.5 < fit:
			clipped += 1
			print("FAIL detail: %s wants %.1f px, has %.1f" % [row.name, fit, row.custom_minimum_size.x])
		widest = maxf(widest, fit)
	_check(clipped == 0, "every row is at least as wide as its label (%d short)" % clipped)
	var panel: Control = _bar.get("_expanded_panel")
	_check(panel != null, "the expanded panel exists")
	if panel != null:
		print("measured: widest row %.1f px, panel %.1f px" % [widest, panel.custom_minimum_size.x])
		_check(panel.custom_minimum_size.x + 0.5 >= widest,
			"the panel holds its widest row (%.1f >= %.1f)" % [panel.custom_minimum_size.x, widest])
		_check(panel.custom_minimum_size.x > OLD_ROW_W,
			"the panel is wider than the old 200 px floor (%.1f)" % panel.custom_minimum_size.x)


## 5. A bigger rung widens the rows, and a SECOND pass does not compound.
func _leg_text_scale() -> void:
	await _mount()
	if _bar == null:
		return
	var rows: Array = _rows()
	if rows.is_empty():
		return
	var before: float = rows[0].custom_minimum_size.x
	var before_px: int = rows[0].get_theme_font_size("font_size")
	var config := root.get_node_or_null("PlayerConfig")
	_check(config != null, "the settings service is reachable")
	if config == null:
		return
	var previous = config.call("get_account_setting", "ui_text_scale", 1.0)
	config.call("set_account_setting", "ui_text_scale", 1.5)
	_bar.update_accessibility_settings(false, 1.5, false)
	var once: int = rows[0].get_theme_font_size("font_size")
	_bar.update_accessibility_settings(false, 1.5, false)
	var twice: int = rows[0].get_theme_font_size("font_size")
	var after: float = rows[0].custom_minimum_size.x
	print("measured: row %.1f px at %d px font -> %.1f px at %d px (second pass %d)"
		% [before, before_px, after, once, twice])
	_check(once > before_px, "a 1.5x text scale raises the row's font (%d > %d)" % [once, before_px])
	_check(twice == once, "a second pass does not compound the scale (%d == %d)" % [twice, once])
	_check(after > before, "the row widened with its label (%.1f > %.1f)" % [after, before])
	config.call("set_account_setting", "ui_text_scale", previous)
	_bar.update_accessibility_settings(false, float(previous), false)


## 6. The avatar chip keeps the class ICON: a keycap glyph is not a badge.
func _leg_avatar_icon() -> void:
	await _mount()
	if _bar == null:
		return
	_bar.update_character_info("Hero", 1, WARRIOR_ICON, "Warrior")
	await process_frame
	var icon := _bar.find_child("class_icon", true, false) as TextureRect
	_check(icon != null, "the avatar chip carries a class badge")
	if icon != null:
		_check(icon.visible and icon.texture != null, "the badge draws the class's own icon")
		_check(icon.custom_minimum_size == Vector2(32, 32), "the badge keeps its 32 px seat")
	var re := RegEx.new()
	re.compile(KEYCAP)
	var keycaps := 0
	for child in _bar.find_children("*", "", true, false):
		if child is Label or child is Button:
			var text: String = str(child.get("text"))
			if text != "" and re.search(text) != null:
				keycaps += 1
				print("FAIL detail: bare keycap text %s on %s" % [text, child.name])
	_check(keycaps == 0, "the bar publishes no bare keycap (%d)" % keycaps)


## 7. The built panel is inside the visible frame, and its rows are inside the
##    panel's rect.
func _leg_visible_rect() -> void:
	await _mount()
	if _bar == null:
		return
	_bar.show_expanded()
	await process_frame
	await process_frame
	var view: Vector2 = _bar.get_viewport_rect().size
	var panel: Control = _bar.get("_expanded_panel")
	var scroll: Control = _bar.get("_expanded_scroll")
	_check(panel != null and scroll != null, "the panel and its scroll frame exist")
	if panel == null or scroll == null:
		return
	var bottom: float = panel.offset_top + scroll.custom_minimum_size.y
	var right: float = panel.offset_left + panel.custom_minimum_size.x
	print("measured: panel right %.1f / view %.1f, list bottom %.1f / view %.1f"
		% [right, view.x, bottom, view.y])
	_check(bottom <= view.y, "the list ends inside the frame (%.1f <= %.1f)" % [bottom, view.y])
	_check(right <= view.x, "the panel ends inside the frame (%.1f <= %.1f)" % [right, view.x])
	var rows: Array = _rows()
	var inside := 0
	for row in rows:
		var r: Rect2 = Rect2(Vector2(panel.offset_left, panel.offset_top), scroll.custom_minimum_size)
		if r.position.x <= row.global_position.x and row.global_position.x + row.size.x <= r.position.x + r.size.x + 0.5:
			inside += 1
	_check(inside == rows.size() or rows.is_empty(),
		"every row sits inside the panel's width (%d of %d)" % [inside, rows.size()])
