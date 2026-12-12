## test_tooltip_placement - a tooltip is a panel the player can READ, so it
## has to stay on the frame at every size the client runs at.
##
## Measured before round 73: `_update_position` flipped a pointer-following
## panel at the right and bottom edge and then wrote the flipped position with
## NO clamp (a flip could leave the frame by the panel's whole size), placed
## the panel with `get_combined_minimum_size()` -- the size from BEFORE the
## content sorted, so the first show used the previous content's size -- and
## `_update_size` summed the UNWRAPPED minimum of every child, so a long
## description made a panel wider and taller than the screen (a wrapping Label
## only reports one word of minimum width).
##
## This gate holds the law:
##   1. the panel is inside the frame at each corner, at 1280x720, 800x450 and
##      640x360 (the canvas is 1280x720 in all three -- the window decides
##      compact);
##   2. a long description WRAPS to the frame's width share and gives up the
##      tail of its last line instead of growing off the bottom;
##   3. a compact window gets a smaller share than a wide one (the window, not
##      the canvas, is the input);
##   4. `place()` clamps every flip, for an owner and for a pointer;
##   5. the placement reads the canvas through ONE door (`_canvas_size`).
extends SceneTree

var _passed := 0
var _failed := 0

const EDGE := 8.0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_placement()
	print("test_tooltip_placement: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])


func _place_law() -> Object:
	return load("res://ui/components/tooltip_manager.gd")


func _inside(pos: Vector2, size: Vector2, canvas: Vector2) -> bool:
	return pos.x >= EDGE - 0.5 and pos.y >= EDGE - 0.5 \
		and pos.x + size.x <= canvas.x - EDGE + 0.5 and pos.y + size.y <= canvas.y - EDGE + 0.5


func _test_placement() -> void:
	var script := _place_law()
	var tm = script.new()
	root.add_child(tm)
	await process_frame

	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)

	# One slot per corner of the CANVAS (offsets live there).
	var corners := [
		Vector2(0, 0),
		Vector2(1216, 0),
		Vector2(0, 656),
		Vector2(1216, 656),
	]
	var slots: Array = []
	for c in corners:
		var slot := Control.new()
		slot.position = c
		slot.size = Vector2(64, 64)
		slot.mouse_filter = Control.MOUSE_FILTER_STOP
		host.add_child(slot)
		slots.append(slot)
	await process_frame

	var canvas := Vector2(1280, 720)
	var short_item := {"name": "Iron Sword", "rarity": "rare", "type": "Weapon",
		"description": "A plain blade.", "stats": [{"name": "Strength", "value": 4}]}
	var long_item := {"name": "Iron Sword", "rarity": "rare", "type": "Weapon",
		"description": "A plain blade that has seen a thousand fights and still holds an edge. "
			+ "The grip is worn smooth where hands have closed on it. ".repeat(70)}

	# --- 1. Every corner, three frames -------------------------------------
	var frames := [
		{"canvas": Vector2(1280, 720), "drawn": Vector2(1280, 720), "label": "1280x720"},
		{"canvas": Vector2(1280, 720), "drawn": Vector2(800, 450), "label": "800x450"},
		{"canvas": Vector2(1280, 720), "drawn": Vector2(640, 360), "label": "640x360"},
	]
	for frame in frames:
		tm.apply_frame_size(frame["canvas"], frame["drawn"])
		var worst_x := 1e9
		var worst_y := 1e9
		var worst_w := 0.0
		var worst_h := 0.0
		for slot in slots:
			tm.show_item(short_item, slot)
			await process_frame
			var panel: Control = tm.get("_panel")
			var size: Vector2 = tm.get("_panel_size")
			var pos: Vector2 = panel.global_position
			_check("inside the frame at %s, slot at %s" % [frame["label"], slot.position],
				_inside(pos, size, frame["canvas"]),
				"pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [pos.x, pos.y, size.x, size.y])
			worst_x = minf(worst_x, pos.x)
			worst_y = minf(worst_y, pos.y)
			worst_w = maxf(worst_w, pos.x + size.x)
			worst_h = maxf(worst_h, pos.y + size.y)
		_check("no corner leaves a negative seat at %s" % frame["label"],
			worst_x >= 0.0 and worst_y >= 0.0, "min=(%.1f,%.1f)" % [worst_x, worst_y])
		_check("no corner crosses the far edge at %s" % frame["label"],
			worst_w <= frame["canvas"].x and worst_h <= frame["canvas"].y,
			"max=(%.1f,%.1f) canvas=%s" % [worst_w, worst_h, str(frame["canvas"])])

		# --- 2. A long description, on this frame --------------------------
		tm.show_item(long_item, slots[0])
		await process_frame
		var plan: Dictionary = script.solve_size(Vector2(4000, 0), frame["canvas"], frame["drawn"])
		var share_w: float = float(plan["width"])
		var max_h: float = float(plan["max_height"])
		var long_size: Vector2 = tm.get("_panel_size")
		var long_pos: Vector2 = (tm.get("_panel") as Control).global_position
		_check("a long description wraps to the frame's width share at %s" % frame["label"],
			long_size.x <= share_w + 0.5, "panel=%.0f share=%.0f" % [long_size.x, share_w])
		_check("a long description stops at the frame's height share at %s" % frame["label"],
			long_size.y <= max_h + 0.5, "panel=%.0f max=%.0f" % [long_size.y, max_h])
		_check("the tall panel is still on the frame at %s" % frame["label"],
			_inside(long_pos, long_size, frame["canvas"]),
			"pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [long_pos.x, long_pos.y, long_size.x, long_size.y])
		var tail := _last_wrapping_label(tm)
		_check("the last long line gives up its tail (never the whole line) at %s" % frame["label"],
			tail != null and int(tail.max_lines_visible) > 0,
			"max_lines=%d" % (int(tail.max_lines_visible) if tail != null else -1))
		if tail != null:
			var fs: int = tail.get_theme_font_size("font_size")
			_check("the clamp still shows readable lines at %s" % frame["label"],
				int(tail.max_lines_visible) >= 3,
				"shown=%d at %d px" % [int(tail.max_lines_visible), fs])

	# --- 3. The WINDOW decides compact, not the canvas --------------------
	var wide: Dictionary = script.solve_size(Vector2(4000, 0), canvas, canvas)
	var compact: Dictionary = script.solve_size(Vector2(4000, 0), canvas, Vector2(640, 360))
	_check("a compact window gets a narrower tooltip than a wide one",
		float(compact["width"]) < float(wide["width"]) - 1.0,
		"wide=%.1f compact=%.1f" % [float(wide["width"]), float(compact["width"])])
	_check("a compact window gets a shorter tooltip than a wide one",
		float(compact["max_height"]) < float(wide["max_height"]) - 1.0,
		"wide=%.1f compact=%.1f" % [float(wide["max_height"]), float(compact["max_height"])])
	_check("the compact split is exactly the toast face's rule",
		script.is_compact_frame(Vector2(800, 450)) and not script.is_compact_frame(canvas),
		"800x450 compact, 1280x720 wide")
	# Negative control: a canvas-only reader (the old law's input) answers the
	# WIDE cap on a compact window -- so leg 3's failure is provable.
	var canvas_only: Dictionary = script.solve_size(Vector2(4000, 0), canvas, canvas)
	_check("a canvas-only reader would answer the wide cap on a compact window",
		absf(float(canvas_only["width"]) - float(wide["width"])) < 0.01
			and float(canvas_only["width"]) > float(compact["width"]) + 1.0,
		"canvas-only=%.1f compact=%.1f" % [float(canvas_only["width"]), float(compact["width"])])

	# --- 4. `place` clamps EVERY flip -------------------------------------
	var bounds := Rect2(EDGE, EDGE, canvas.x - 2.0 * EDGE, canvas.y - 2.0 * EDGE)
	var panel_size := Vector2(300, 200)
	var pointer_cases := [
		{"p": Vector2(1276, 716), "label": "bottom-right pointer"},
		{"p": Vector2(5, 5), "label": "top-left pointer"},
		{"p": Vector2(640, 360), "label": "centre pointer"},
		{"p": Vector2(0, 0), "label": "origin pointer"},
	]
	for case in pointer_cases:
		var p: Vector2 = script.place(panel_size, Rect2(), case["p"], bounds, 10.0)
		_check("%s answers a clamped seat" % case["label"],
			p.x >= bounds.position.x - 0.01 and p.y >= bounds.position.y - 0.01
				and p.x + panel_size.x <= bounds.end.x + 0.01
				and p.y + panel_size.y <= bounds.end.y + 0.01,
			"pos=(%.1f,%.1f)" % [p.x, p.y])
	var owner_cases := [
		{"r": Rect2(0, 0, 64, 64), "label": "owner at the origin"},
		{"r": Rect2(1216, 656, 64, 64), "label": "owner bottom-right"},
		{"r": Rect2(600, 0, 64, 64), "label": "owner top-centre"},
		{"r": Rect2(600, 300, 64, 64), "label": "owner centre"},
	]
	for case in owner_cases:
		var r: Rect2 = case["r"]
		var p: Vector2 = script.place(panel_size, r, Vector2.ZERO, bounds, 10.0)
		_check("%s answers a clamped seat" % case["label"],
			p.x >= bounds.position.x - 0.01 and p.y >= bounds.position.y - 0.01
				and p.x + panel_size.x <= bounds.end.x + 0.01
				and p.y + panel_size.y <= bounds.end.y + 0.01,
			"pos=(%.1f,%.1f)" % [p.x, p.y])
	# A panel taller than the space above the owner goes BELOW it.
	var below: Vector2 = script.place(Vector2(300, 400), Rect2(600, 100, 64, 64), Vector2.ZERO, bounds, 10.0)
	_check("a taller panel flips below its owner", below.y >= 164.0,
		"y=%.1f" % below.y)
	# A negative-control reader (the old law: flip, no clamp) leaves the frame
	# as soon as the panel is WIDER than the canvas -- which is exactly what an
	# unbounded long description produced. This proves the clamp is the term
	# that holds legs 4 together.
	var wide_panel := Vector2(1400, 200)
	var old_flip := Vector2(710, 110)
	if old_flip.x + wide_panel.x > canvas.x:
		old_flip.x = 700.0 - wide_panel.x - 10.0
	_check("a flip without a clamp leaves the frame (negative control)",
		old_flip.x < 0.0, "x=%.1f" % old_flip.x)
	var clamped: Vector2 = script.place(wide_panel, Rect2(), Vector2(700, 100), bounds, 10.0)
	_check("the law clamps that same wide panel back on the frame",
		clamped.x >= bounds.position.x - 0.01, "x=%.1f" % clamped.x)

	# --- 5. ONE door to the canvas ----------------------------------------
	var src := FileAccess.get_file_as_string("res://ui/components/tooltip_manager.gd")
	var reads := 0
	for line in src.split("\n"):
		if line.contains("get_visible_rect"):
			reads += 1
	_check("the canvas is read through one door (get_visible_rect appears once)", reads == 1,
		"reads=%d" % reads)
	_check("placement delegates to the pure law", src.contains("place(size, owner_rect, pointer, bounds"),
		"place( call present")
	_check("size delegates to the pure law", src.contains("solve_size(Vector2(_natural_width(), 0.0)"),
		"solve_size call present")

	# --- 6. Hover-out still hides it --------------------------------------
	# A real attach (not a bare show_item): the hover legs must ride the
	# gesture wiring, or they prove nothing about a mouse leaving.
	tm.hide_tooltip()
	tm._pointer_override = true
	var hover_slot := Control.new()
	hover_slot.position = Vector2(600, 300)
	hover_slot.size = Vector2(64, 64)
	hover_slot.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(hover_slot)
	await process_frame
	script.attach(hover_slot, func() -> Dictionary: return short_item, "item")
	hover_slot.mouse_entered.emit()
	await process_frame
	_check("a hover shows the tooltip", tm.visible and tm.is_visible_for(hover_slot))
	hover_slot.mouse_exited.emit()
	await process_frame
	_check("a hover-out hides it", not tm.visible)


func _last_wrapping_label(tm) -> Label:
	var content = tm.get("_content")
	if content == null:
		return null
	for i in range(content.get_child_count() - 1, -1, -1):
		var c = content.get_child(i)
		if c is Label and (c as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
			return c
	return null
