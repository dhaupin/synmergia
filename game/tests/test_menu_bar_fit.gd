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
## Round 104 adds two laws this file did not have:
##
##   3 a row is a 44 PHYSICAL px target. The bar's own 48 is CANVAS units, and
##     the canvas is stretched into the window, so the same row is 48 px at
##     1280x720 and 24 px at 800x360. `row_height_for`/`chip_size_for` take the
##     window explicitly, so a phone is measured without owning one;
##   4 the bar is inset by the display's safe area (a notch, a home bar), and a
##     zero inset answers EXACTLY the strip and panel seat the bar shipped with,
##     so a desktop run cannot move.
##
## Run: bash scripts/godot_test_runner.sh test_menu_bar_fit
extends SceneTree

const BAR_SCRIPT := "res://ui/components/main_menu_bar.gd"
const UIStyles = preload("res://ui/components/ui_styles.gd")
## THE GLASS LAW (round 107). The floor must be fed the size the renderer
## draws, not the size an OS call reports.
const PointerLaw = preload("res://core/input/pointer_law.gd")
## The authored canvas the project stretches into every window.
const CANVAS := Vector2(1280, 720)
## The floor a finger needs, in physical pixels (the project's own law).
const TAP_FLOOR_PX: float = 44.0
const WARRIOR_ICON := "res://ui/icons/classes/human_warrior.png"
## The four frame sizes a player really has (canvas units).
const SIZES: Array = [Vector2(1920, 1080), Vector2(1280, 720), Vector2(1024, 600), Vector2(800, 450)]
## The width floor the old builder hard-coded. A longer label than this is the
## negative control: the row must grow past it, not clip.
const OLD_ROW_W: float = 200.0
const KEYCAP := "^\\[[A-Za-z][A-Za-z0-9]?\\]$"

## The gate's own floor. A `--script` test can die on a nonexistent function
## and STILL exit 0 (the repo's oldest trap: `Cannot find member` aborts the leg,
## not the run), which is exactly what happened when this file's four round-104
## legs were first run against the old bar: they errored, printed no FAIL, and
## the run said `46 passed, 0 failed`. The floor makes that silence a failure.
const MIN_CHECKS: int = 120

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
	await _leg_quiet_closed_start()
	await _leg_visible_rect()
	await _leg_tap_floor()
	await _leg_safe_area()
	await _leg_row_seat()
	await _leg_seat_animation()
	await _leg_hidden_rows()
	await _leg_live_rows()
	await _leg_last_row_reachable()
	await _leg_live_glass()
	print("MENU_BAR_FIT: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(2)
		return
	if _pass < MIN_CHECKS and _fail == 0:
		print("FAIL: only %d checks ran, the gate needs at least %d (a leg died silently)"
			% [_pass, MIN_CHECKS])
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


## The heights of the children the list really draws, in order.
func _visible_heights(items: Node) -> Array:
	var out: Array = []
	for child in items.get_children():
		if child is Control and (child as Control).visible:
			out.append((child as Control).get_combined_minimum_size().y)
	return out


## The index of the child a cut at `cut` slices through, or -1 when the cut
## lands in a gap or on a child's own edge.
func _cut_child(heights: Array, gap: float, cut: float) -> int:
	var y := 0.0
	for i in heights.size():
		if i > 0:
			y += gap
		var bottom: float = y + float(heights[i])
		if cut > y + 0.001 and cut < bottom - 0.001:
			return i
		y = bottom
	return -1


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
##    ends on the bottom edge of a whole child -- never inside a row, even with
##    the rows' xs separation and a separator in the list.
func _leg_list_height() -> void:
	var script: Script = load(BAR_SCRIPT)
	if script == null:
		return
	var gap: float = UIStyles.space("xs")
	var heights: Array = []
	for i in 40:
		heights.append(48.0)
	for size in SIZES:
		var top := 76.0
		var cap: float = script.menu_cap(size.y, top)
		var h: float = script.list_height_for(heights, gap, cap)
		var bottom: float = top + h
		print("measured: %dx%d -> cap %.1f px, list %.1f px, bottom edge %.1f"
			% [int(size.x), int(size.y), cap, h, bottom])
		_check(bottom <= size.y, "the list fits inside %dx%d (bottom %.1f <= %.1f)"
			% [int(size.x), int(size.y), bottom, size.y])
		_check(h <= cap + 0.01, "%dx%d: the list never exceeds the cap (%.1f <= %.1f)"
			% [int(size.x), int(size.y), h, cap])
		_check(_cut_child(heights, gap, h) == -1,
			"%dx%d: the cut lands in a gap or on a child's edge (cut %.1f, sliced child %d)"
				% [int(size.x), int(size.y), h, _cut_child(heights, gap, h)])
	# THE RED PROOF: the old whole-48 snap ignored the 4 px separation. On the
	# 1024x600 cap of 512 it answered 480, which cuts 12 px into row 9 (rows
	# start every 52 px: row 9 spans 468..516).
	var old_h: float = minf(float(int(floor(512.0 / 48.0))) * 48.0, 512.0)
	_check(old_h == 480.0, "the old whole-48 snap answered 480 px on a 512 px cap (%.1f)" % old_h)
	_check(_cut_child(heights, gap, old_h) == 9,
		"the old snap sliced row 9 (sliced child %d)" % _cut_child(heights, gap, old_h))
	# The old floor: maxf(300, ...) claimed 300 px under a bar at 76 on a 360 px
	# canvas, i.e. 16 px off the frame. The law must refuse that.
	var short_cap: float = script.menu_cap(360.0, 76.0)
	_check(short_cap <= 360.0 - 76.0, "a 360 px canvas leaves room under the bar (cap %.1f <= %.1f)"
		% [short_cap, 360.0 - 76.0])
	_check(short_cap < 300.0, "the old 300 px floor is refused on a 360 px canvas (%.1f < 300)" % short_cap)
	# A list shorter than the cap keeps its own height: no invented gap.
	_check(is_equal_approx(script.list_height_for([48.0, 48.0, 48.0], gap, 518.0), 152.0),
		"a short list keeps its own height (152 px)")
	# A separator is a child too: the walk uses its real height.
	var with_sep: Array = [48.0, 48.0, 8.0, 48.0]
	var sep_h: float = script.list_height_for(with_sep, gap, 100.0)
	_check(is_equal_approx(sep_h, 100.0), "a separator under the cap is shown whole (%.1f)" % sep_h)
	_check(_cut_child(with_sep, gap, sep_h) == -1, "the cut beside the separator lands in a gap")
	# A first child taller than the cap is clipped to the cap, never zero.
	_check(is_equal_approx(script.list_height_for([700.0], gap, 518.0), 518.0),
		"a first child taller than the cap is clipped to it (518 px)")
	_check(is_equal_approx(script.list_height_for([], gap, 518.0), 0.0), "an empty list answers zero")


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


## 14. BOOT IS QUIET. The panel is born closed and transparent, and a closed
##     menu ignores a second close: no 0.1 s flash of the whole list and no
##     deferred focus grab on the menu button at world entry.
func _leg_quiet_closed_start() -> void:
	await _mount()
	if _bar == null:
		return
	var panel: Control = _bar.get("_expanded_panel")
	_check(panel != null, "the expanded panel exists at boot")
	if panel == null:
		return
	_check(not panel.visible, "the expanded panel starts hidden")
	_check(is_equal_approx(panel.modulate.a, 0.0),
		"the expanded panel starts transparent (alpha %.2f)" % panel.modulate.a)
	_check(not bool(_bar.get("_is_expanded")), "the menu starts closed")
	var menu_btn := _bar.find_child("menu_button", true, false) as Button
	_check(menu_btn != null and menu_btn.text == "Menu", "the menu chip starts reading 'Menu'")
	_bar.hide_expanded()
	await process_frame
	_check(not panel.visible and is_equal_approx(panel.modulate.a, 0.0),
		"closing an already closed menu changes nothing (alpha %.2f)" % panel.modulate.a)
	_check(menu_btn != null and menu_btn.text == "Menu", "the chip still reads 'Menu'")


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
	# THE PANEL'S OWN RECT, in ONE space: its global box is what a player sees.
	# The old rect mixed the panel's LOCAL offset with the scroll's MINIMUM width,
	# so it started 4 px early and ended 4 px short while every row really sat
	# inside the drawn panel.
	var r: Rect2 = panel.get_global_rect()
	print("measured: panel %s, scroll %s, scroll min %s" % [
		str(r), str(scroll.get_global_rect()), str(scroll.custom_minimum_size)])
	for row in rows:
		var fits: bool = r.position.x <= row.global_position.x \
			and row.global_position.x + row.size.x <= r.position.x + r.size.x + 0.5
		if fits:
			inside += 1
		else:
			print("FAIL detail: row %s at x %.1f w %.1f, right %.1f > panel right %.1f" % [
				row.name, row.global_position.x, row.size.x,
				row.global_position.x + row.size.x, r.position.x + r.size.x])
	_check(inside == rows.size() or rows.is_empty(),
		"every row sits inside the panel's width (%d of %d)" % [inside, rows.size()])


## 8. THE TAP FLOOR. A row is 44 PHYSICAL px on a phone, and the authored
##    canvas does not grow at all (a desktop sees today's bar).
func _leg_tap_floor() -> void:
	var script: Script = load(BAR_SCRIPT)
	if script == null:
		return
	var probe: Control = script.new()
	var has_law: bool = probe != null and probe.has_method("row_height")
	if probe != null:
		probe.free()
	_check(has_law, "the bar publishes the tap-floor law (row_height / row_height_for)")
	if not has_law:
		return
	for size in [Vector2(800, 360), Vector2(1024, 600), Vector2(1280, 720), Vector2(1920, 1080)]:
		var win: Vector2 = size
		var row_h: float = script.row_height_for(win, CANVAS)
		var chip: float = script.chip_size_for(win, CANVAS)
		var scale: float = win.x / CANVAS.x
		var row_px: float = row_h * scale
		var chip_px: float = chip * scale
		print("measured: %dx%d -> row %.1f units = %.1f physical px, chip %.1f units = %.1f px"
			% [int(win.x), int(win.y), row_h, row_px, chip, chip_px])
		_check(row_px >= TAP_FLOOR_PX - 0.01,
			"a row is at least %.0f physical px at %dx%d (%.1f px)"
				% [TAP_FLOOR_PX, int(win.x), int(win.y), row_px])
		_check(chip_px >= TAP_FLOOR_PX - 0.01,
			"a bar chip is at least %.0f physical px at %dx%d (%.1f px)"
				% [TAP_FLOOR_PX, int(win.x), int(win.y), chip_px])
	# A desktop must not grow: at the authored canvas the law answers the bar's
	# own authored numbers, which is what keeps today's look.
	_check(is_equal_approx(script.row_height_for(CANVAS, CANVAS), 48.0),
		"at the authored 1280x720 canvas a row keeps its 48 units")
	_check(is_equal_approx(script.chip_size_for(CANVAS, CANVAS), 48.0),
		"at the authored canvas a chip keeps its 48 units")
	# The phone really does grow it: the negative control for a law that never
	# fires (a 48-unit row is only 24 px there).
	var phone_row: float = script.row_height_for(Vector2(800, 360), CANVAS)
	_check(phone_row > 48.0 and absf(phone_row - 70.4) < 0.1,
		"an 800x360 window raises a row to 70.4 units (%.1f)" % phone_row)
	_check(48.0 * (800.0 / 1280.0) < TAP_FLOOR_PX,
		"the old 48-unit row really was under the floor on that window (30.0 px)")


## 9. THE SAFE AREA. A notch moves the bar by exactly its inset; a zero inset
##    is today's bar, and a BOTTOM inset alone moves nothing up top.
func _leg_safe_area() -> void:
	var script: Script = load(BAR_SCRIPT)
	if script == null:
		return
	var probe: Control = script.new()
	var has_law: bool = probe != null and probe.has_method("chip_size")
	if probe != null:
		probe.free()
	_check(has_law, "the bar publishes the safe-area seat law (bar_offsets / panel_seat)")
	if not has_law:
		return
	var zero := Vector4.ZERO
	var off: Vector4 = script.bar_offsets(zero, 48.0)
	_check(is_equal_approx(off.x, 0.0) and is_equal_approx(off.y, 8.0)
			and is_equal_approx(off.z, 0.0) and is_equal_approx(off.w, 68.0),
		"a zero inset keeps today's strip offsets (0, 8, 0, 68)")
	var seat: Vector2 = script.panel_seat(zero, 48.0)
	_check(is_equal_approx(seat.x, 8.0) and is_equal_approx(seat.y, 76.0),
		"a zero inset keeps today's panel seat (8, 76)")
	# A 40 px notch on a 800x360 window is 64 CANVAS units (40 / 0.625).
	var notch: Vector4 = UIStyles.safe_insets_px(
		Rect2(0.0, 40.0, 800.0, 320.0), Vector2(800, 360), CANVAS)
	print("measured: a 40 px notch inset = L%.1f T%.1f R%.1f B%.1f canvas units"
		% [notch.x, notch.y, notch.z, notch.w])
	_check(absf(notch.y - 64.0) < 0.01, "the notch answers 64 canvas units on the top (%.1f)" % notch.y)
	var moved: Vector4 = script.bar_offsets(notch, 70.4)
	_check(absf((moved.y - 8.0) - notch.y) < 0.01,
		"the strip moves down by exactly the top inset (%.1f)" % (moved.y - 8.0))
	_check(absf((moved.w - moved.y) - (70.4 + 12.0)) < 0.01,
		"the strip keeps one chip plus its air after the move (%.1f)" % (moved.w - moved.y))
	_check(is_equal_approx(moved.x, notch.x) and is_equal_approx(moved.z, -notch.z),
		"the strip takes the side insets (left %.1f, right %.1f)" % [moved.x, -moved.z])
	var bottom_only := Vector4(0.0, 0.0, 0.0, 20.0)
	var b_off: Vector4 = script.bar_offsets(bottom_only, 48.0)
	_check(is_equal_approx(b_off.y, 8.0) and is_equal_approx(b_off.w, 68.0),
		"a bottom-only inset does not move the strip's top edge")
	var phone_seat: Vector2 = script.panel_seat(notch, 70.4)
	_check(absf(phone_seat.x - (8.0 + notch.x)) < 0.01
			and absf(phone_seat.y - (moved.w + 8.0)) < 0.01,
		"the panel sits under the moved strip, inset on the left (%.1f, %.1f)"
			% [phone_seat.x, phone_seat.y])


## 13. THE ROW SEAT. The inner row is inset on BOTH sides by the safe area; the
##     old width expression added the right inset and pushed Setup past the
##     safe edge on a landscape notch.
func _leg_row_seat() -> void:
	var script: Script = load(BAR_SCRIPT)
	if script == null:
		return
	var zero: Rect2 = script.row_seat(Vector4.ZERO, CANVAS.x, 48.0)
	_check(is_equal_approx(zero.position.x, 8.0) and is_equal_approx(zero.size.x, CANVAS.x - 16.0),
		"a zero inset keeps the row's old seat (x %.1f, w %.1f)" % [zero.position.x, zero.size.x])
	var side := Vector4(10.0, 0.0, 10.0, 0.0)
	var box: Rect2 = script.row_seat(side, 800.0, 70.4)
	print("measured: 10 px side insets on an 800 px canvas -> row %s, right edge %.1f" % [str(box), box.end.x])
	_check(is_equal_approx(box.position.x, 8.0 + 10.0), "the row starts at the inset (x %.1f)" % box.position.x)
	_check(box.end.x <= 800.0 - 10.0 - 8.0 + 0.01,
		"the row stops inside the right safe edge (%.1f <= 782.0)" % box.end.x)
	var old_right: float = 8.0 + (800.0 - 10.0 + 10.0 - 16.0)
	_check(old_right > 800.0 - 10.0 - 8.0,
		"the old row seat really crossed the safe edge (%.1f > 782.0)" % old_right)
	var src: String = FileAccess.get_file_as_string(BAR_SCRIPT)
	_check(src.contains("row_seat(") and not src.contains("- inset.x + inset.z"),
		"the bar seats its row through the law, not the crossed-side expression")


## 15. THE SEAT TWEEN. Open and close slide to the SEAT law's y, not the old
##     hard-coded 76/68 (which pulled a notched panel up over the notch). At
##     the headless zero inset the numbers still answer 76 and 68.
func _leg_seat_animation() -> void:
	await _mount()
	if _bar == null:
		return
	var script: Script = load(BAR_SCRIPT)
	var panel: Control = _bar.get("_expanded_panel")
	if panel == null:
		return
	var want_seat: float = script.panel_seat(UIStyles.safe_insets(), _bar.chip_size()).y
	_check(is_equal_approx(float(_bar.call("_panel_seat_y")), want_seat),
		"the bar's cap top is the seat law's y (%.1f == %.1f)" % [float(_bar.call("_panel_seat_y")), want_seat])
	_bar.hide_expanded()
	await create_timer(0.4).timeout
	_check(not panel.visible, "the menu closes")
	_check(is_equal_approx(panel.offset_top, want_seat - 8.0),
		"the closed panel rests one gap above its seat (%.1f == %.1f)" % [panel.offset_top, want_seat - 8.0])
	_bar.show_expanded()
	await create_timer(0.45).timeout
	_check(panel.visible and is_equal_approx(panel.modulate.a, 1.0),
		"the menu opens fully visible (alpha %.2f)" % panel.modulate.a)
	_check(is_equal_approx(panel.offset_top, want_seat),
		"the opened panel rests on the seat law's y (%.1f == %.1f)" % [panel.offset_top, want_seat])
	_bar.hide_expanded()
	await create_timer(0.45).timeout
	_check(not panel.visible and is_equal_approx(panel.modulate.a, 0.0)
			and is_equal_approx(panel.offset_top, want_seat - 8.0),
		"closing returns the panel to the closed seat (%.1f)" % panel.offset_top)
	# A close inside the 0.15 s open animation: the stale open tween must not
	# keep writing offset_top after the close.
	_bar.show_expanded()
	await process_frame
	_bar.hide_expanded()
	await create_timer(0.45).timeout
	_check(not panel.visible and is_equal_approx(panel.offset_top, want_seat - 8.0),
		"closing mid-open still lands on the closed seat (%.1f)" % panel.offset_top)
	var src: String = FileAccess.get_file_as_string(BAR_SCRIPT)
	_check(src.contains("_panel_seat_y()") and not src.contains("\"offset_top\", 76")
			and not src.contains("\"offset_top\", 68"),
		"the open/close tweens slide to the seat law, not a literal 76/68")
	_check(not src.contains("menu_cap(get_viewport_rect().size.y, _expanded_panel.offset_top"),
		"the list cap no longer reads the animated offset_top")
	# The notched case the literal broke: a 40 px notch on an 800x360 window is
	# 64 canvas units; the seat moves to 162.4 and the cap follows it.
	var notch: Vector4 = UIStyles.safe_insets_px(Rect2(0.0, 40.0, 800.0, 320.0), Vector2(800, 360), CANVAS)
	var notched_seat: float = script.panel_seat(notch, 70.4).y
	_check(absf(notched_seat - 162.4) < 0.05, "a 64-unit top notch seats the panel at 162.4 (%.1f)" % notched_seat)
	_check(notched_seat > 76.0 + 64.0, "the old literal 76 put the panel under the notch (seated at %.1f)" % notched_seat)
	var notched_cap: float = script.menu_cap(720.0, notched_seat, 70.4)
	var heights: Array = []
	for i in 20:
		heights.append(70.4)
	var list_h: float = script.list_height_for(heights, UIStyles.space("xs"), notched_cap)
	_check(notched_seat + list_h <= 720.0,
		"the notched list still ends inside the frame (%.1f <= 720)" % (notched_seat + list_h))
	_check(notched_cap < script.menu_cap(720.0, 76.0, 70.4),
		"the seat lowers the cap (%.1f < %.1f)" % [notched_cap, script.menu_cap(720.0, 76.0, 70.4)])


## 16. HIDDEN ROWS ARE NOT LISTED. Admin/Debug are hidden for a normal player:
##     a hidden row is not laid out by the container, so it must not count in
##     the list height, must not widen the panel, and showing it again must
##     re-fit both.
func _leg_hidden_rows() -> void:
	await _mount()
	if _bar == null:
		return
	var script: Script = load(BAR_SCRIPT)
	var items: Node = _bar.get("_menu_items")
	var frame: Control = _bar.get("_expanded_scroll")
	var panel: Control = _bar.get("_expanded_panel")
	_check(items != null and frame != null and panel != null, "the mounted menu exposes its list, frame and panel")
	if items == null or frame == null or panel == null:
		return
	_bar.update_admin_debug_visibility(false, false)
	await process_frame
	var gap: float = UIStyles.space("xs")
	var admin: Button = items.get_node_or_null("menu_item_admin_panel") as Button
	var debug: Button = items.get_node_or_null("menu_item_debug_panel") as Button
	_check(admin != null and debug != null, "the Admin and Debug rows exist")
	if admin == null or debug == null:
		return
	_check(not admin.visible and not debug.visible, "a normal player sees neither Admin nor Debug")
	var visible_sum := 0.0
	var visible_count := 0
	var all_sum := 0.0
	var all_count := 0
	for child in items.get_children():
		if not (child is Control):
			continue
		var h: float = (child as Control).get_combined_minimum_size().y
		all_sum += h
		all_count += 1
		if (child as Control).visible:
			visible_sum += h
			visible_count += 1
	var want_content: float = visible_sum + maxf(0.0, visible_count - 1) * gap
	var all_content: float = all_sum + maxf(0.0, all_count - 1) * gap
	var got_content: float = float(_bar.call("_list_content_height"))
	print("measured: visible content %.1f px (%d children), with hidden rows %.1f px"
		% [got_content, visible_count, all_content])
	_check(is_equal_approx(got_content, want_content),
		"the list height counts only the drawn children (%.1f == %.1f)" % [got_content, want_content])
	_check(got_content < all_content,
		"the hidden rows are really excluded (%.1f < %.1f)" % [got_content, all_content])
	var cap: float = script.menu_cap(_bar.get_viewport_rect().size.y, _bar.call("_panel_seat_y"), _bar.row_height())
	var want_list: float = script.list_height_for(_visible_heights(items), gap, cap)
	_check(is_equal_approx(frame.custom_minimum_size.y, want_list),
		"the scroll frame follows the visible list (%.1f == %.1f)" % [frame.custom_minimum_size.y, want_list])
	var before: float = frame.custom_minimum_size.y
	var before_w: float = panel.custom_minimum_size.x
	_bar.update_admin_debug_visibility(true, true)
	await process_frame
	_check(admin.visible and debug.visible, "a moderator sees the Admin and Debug rows")
	var grown: float = float(_bar.call("_list_content_height")) - got_content
	var want_grow: float = 2.0 * (48.0 + gap)
	_check(absf(grown - want_grow) < 0.5,
		"showing both rows grows the content by two rows and two gaps (%.1f == %.1f)" % [grown, want_grow])
	var cap2: float = script.menu_cap(_bar.get_viewport_rect().size.y, _bar.call("_panel_seat_y"), _bar.row_height())
	_check(is_equal_approx(frame.custom_minimum_size.y, script.list_height_for(_visible_heights(items), gap, cap2)),
		"the scroll frame re-solves after the rows appear (%.1f)" % frame.custom_minimum_size.y)
	# A hidden row must not widen the panel either; the same row shown does.
	_bar.update_admin_debug_visibility(false, false)
	await process_frame
	admin.text = "Admin Panel With A Very Long Label That Nobody Should See"
	_bar.call("_refit_rows")
	_check(not admin.visible and is_equal_approx(panel.custom_minimum_size.x, before_w),
		"a long HIDDEN row does not widen the panel (%.1f == %.1f)" % [panel.custom_minimum_size.x, before_w])
	_bar.update_admin_debug_visibility(true, false)
	await process_frame
	var wide_w: float = panel.custom_minimum_size.x
	_check(wide_w > before_w, "the same row shown widens the panel (%.1f > %.1f)" % [wide_w, before_w])
	_check(wide_w >= script.row_fit_width(admin),
		"the widened panel holds the long row (%.1f >= %.1f)" % [wide_w, script.row_fit_width(admin)])
	# Restore the authored row and the normal-player visibility.
	admin.text = "Admin Panel"
	_bar.update_admin_debug_visibility(false, false)
	await process_frame
	_check(not admin.visible and not debug.visible, "the rows hide again")
	_check(is_equal_approx(panel.custom_minimum_size.x, before_w),
		"the panel returns to its normal width (%.1f == %.1f)" % [panel.custom_minimum_size.x, before_w])
	_check(is_equal_approx(frame.custom_minimum_size.y, before),
		"the list returns to its normal height (%.1f == %.1f)" % [frame.custom_minimum_size.y, before])


## 10. THE MOUNTED BAR uses the live law: every row is the live height, and the
##     live height is the floor for the window this run really has.
func _leg_live_rows() -> void:
	await _mount()
	if _bar == null:
		return
	var script: Script = load(BAR_SCRIPT)
	var rows: Array = _rows()
	_check(rows.size() >= 20, "the bar built its rows (%d)" % rows.size())
	# ROUND 107 RESTATEMENT: this leg used to compare the live row against
	# `row_height_for(viewport, BASE_CANVAS)`, which ENCODED the defect -- the
	# viewport rect is a CANVAS, not a window, so on a real 800x450 rig the
	# answer was 29.3 units while the finger's true floor was 70.4. The live
	# law is now fed the glass pair, so the comparison is against that pair.
	var want: float = _bar.row_height()
	var glass: Array = PointerLaw.glass_sizes()
	var law: float = script.row_height_for(glass[0], glass[1])
	print("measured: live row %.1f units, law for a %dx%d glass on a %dx%d canvas %.1f units"
		% [want, int(glass[0].x), int(glass[0].y), int(glass[1].x), int(glass[1].y), law])
	_check(absf(want - law) < 0.01, "the live row height is the glass law's answer (%.1f)" % want)
	var wrong := 0
	for row in rows:
		if absf(row.custom_minimum_size.y - want) > 0.5:
			wrong += 1
			print("FAIL detail: %s is %.1f units, want %.1f" % [row.name, row.custom_minimum_size.y, want])
	_check(wrong == 0, "every built row is the live row height (%d wrong)" % wrong)
	# The chips follow the same law, so a phone cannot get a 24 px hamburger.
	var menu_btn := _bar.find_child("menu_button", true, false) as Button
	_check(menu_btn != null, "the hamburger chip exists")
	if menu_btn != null:
		_check(absf(menu_btn.custom_minimum_size.y - _bar.chip_size()) < 0.5,
			"the hamburger is the live chip size (%.1f)" % menu_btn.custom_minimum_size.y)


## 11. THE LAST ROW IS REACHABLE at the end of the scroll, at a window where
##     the 24-row list really overflows (the floor makes it taller, not shorter).
## 12. THE GLASS. The floor is measured on what the renderer draws, and the
##     OS-size pair that shipped it is refused by name.
func _leg_live_glass() -> void:
	var script: Script = load(BAR_SCRIPT)
	if script == null:
		return
	# A 1280x720 canvas drawn at 0.625 IS an 800x450 glass; the floor there is
	# 44 / 0.625 = 70.4 units, and 70.4 x 0.625 is exactly 44 physical px.
	var phone: Vector2 = PointerLaw.glass_size_for(CANVAS, 0.625)
	_check(is_equal_approx(phone.x, 800.0) and is_equal_approx(phone.y, 450.0),
		"a 1280x720 canvas at 0.625 is an 800x450 glass (%s)" % str(phone))
	var row_phone: float = script.row_height_for_glass(CANVAS, 0.625)
	_check(absf(row_phone - 70.4) < 0.05,
		"an 800x450 glass raises a row to 70.4 units (%.2f)" % row_phone)
	_check(row_phone * 0.625 >= TAP_FLOOR_PX - 0.01,
		"and that row is 44 PHYSICAL px (%.2f)" % (row_phone * 0.625))
	# The same law at a 800x360 phone: `aspect=expand` gives a 1600x720 canvas
	# at 0.5, so the honest floor is 88 units.
	var row_tall: float = script.row_height_for_glass(Vector2(1600, 720), 0.5)
	_check(absf(row_tall - 88.0) < 0.05,
		"an 800x360 phone raises a row to 88 units (%.2f)" % row_tall)
	_check(row_tall * 0.5 >= TAP_FLOOR_PX - 0.01,
		"and that row is 44 PHYSICAL px too (%.2f)" % (row_tall * 0.5))
	# THE RED PROOF: the pair the bar used to be fed -- the OS screen size
	# (1920x1080) against the canvas -- answers a 29.3-unit floor for the SAME
	# glass, so `max(48, floor)` stayed 48 units and drew 30 px.
	var os_pair: float = script.row_height_for(Vector2(1920, 1080), CANVAS)
	print("measured: the OS-size pair (1920x1080 / 1280x720) answers %.2f units; the glass pair answers %.2f"
		% [os_pair, row_phone])
	_check(os_pair * 0.625 < TAP_FLOOR_PX,
		"the OS-size pair really was under the floor on the same glass (%.1f px)" % (os_pair * 0.625))
	_check(row_phone > os_pair + 20.0,
		"the glass law grows the row where the OS pair did not (%.1f > %.1f)" % [row_phone, os_pair])
	# LIVE: the pair this run is on is canvas x the renderer's own scale, and the
	# bar's live row is that pair's answer.
	var glass: Array = PointerLaw.glass_sizes()
	var scale: float = PointerLaw.drawable_scale()
	_check(absf(glass[0].x - glass[1].x * scale) < 0.01,
		"the live glass is the canvas times the renderer's scale (%.1f = %.1f x %.3f)"
			% [glass[0].x, glass[1].x, scale])
	var bar: Control = script.new()
	if bar != null:
		_check(absf(bar.row_height() - maxf(48.0, script.row_height_for(glass[0], glass[1]))) < 0.01,
			"the live row height is the live glass's answer (%.2f)" % bar.row_height())
		bar.free()
	# The law must not go back to the screen: a source leg, because a headless
	# run reports no screen and would agree by accident.
	var src: String = FileAccess.get_file_as_string(BAR_SCRIPT)
	_check(not src.contains("UIStyles.tap_floor()"),
		"the bar does not read the OS-size tap floor any more")
	_check(src.contains("PointerLaw.glass_sizes()"),
		"it reads the glass pair from the one law")


func _leg_last_row_reachable() -> void:
	await _mount()
	if _bar == null:
		return
	_bar.show_expanded()
	await process_frame
	await process_frame
	var rows: Array = _rows()
	var frame: Control = _bar.get("_expanded_scroll")
	_check(frame != null, "the scroll frame exists")
	if frame == null or rows.is_empty():
		return
	var scroll := frame.find_child("Scroll", true, false) as ScrollContainer
	_check(scroll != null, "the scroll body exists")
	if scroll == null:
		return
	var content_h: float = 0.0
	for row in rows:
		content_h += row.custom_minimum_size.y + UIStyles.space("xs")
	print("measured: %d rows need %.1f units, the visible list is %.1f"
		% [rows.size(), content_h, scroll.size.y])
	_check(content_h > scroll.size.y, "the 24-row list overflows the visible list (it scrolls)")
	var last: Control = rows[rows.size() - 1]
	scroll.scroll_vertical = 1000000
	await process_frame
	await process_frame
	var view_rect := Rect2(scroll.global_position, scroll.size)
	var row_rect := Rect2(last.global_position, last.size)
	print("measured: scroll rect %s, last row %s" % [str(view_rect), str(row_rect)])
	_check(row_rect.position.y >= view_rect.position.y - 1.0
			and row_rect.end.y <= view_rect.end.y + 1.0,
		"the last row is reachable inside the scroll at the end")
	scroll.scroll_vertical = 0
