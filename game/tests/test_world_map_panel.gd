## test_world_map_panel.gd - AAA pass 10 chrome gate for the full world map.
##
## The map's drawing (chart bake, globe fold, pins) has its own receipts
## (test_world_map_globe_controls, probe_world_map_globe, test_world_map,
## test_sky_road_pins). This gate covers the CHROME around it:
##
##   A. title, helper line, chart status and close stop wear the shared
##      variations and the palette (no raw colour literal on the backdrop).
##   B. the bottom bar's eight chips are at the finger floor, spoken by name,
##      inside the authored 540 px bar, and the bar sits inside the frame.
##   C. the waypoint panel rides the shared DragScroll body, its title/hint
##      use the theme variations, its empty state is a caption, and its rows
##      (name, distance, Track, X) are readable and at the finger floor.
##   D. on an 800x450 canvas the waypoint panel clamps above the bottom bar
##      and everything stays inside the frame.
##
## Run: godot --headless --path game --script res://tests/test_world_map_panel.gd
extends SceneTree

const UI_STYLES = preload("res://ui/components/ui_styles.gd")
const DRAG_SCROLL = preload("res://ui/components/drag_scroll.gd")

class StubHero extends Node:
	var entity_id: String = "probe_map_hero"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _settle(map, limit: int = 900) -> void:
	var waited: int = 0
	while (bool(map.get("_generating")) or bool(map.get("_globe_generating"))) and waited < limit:
		await process_frame
		waited += 1


func _buttons_under(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child is Button:
			out.append(child)
		out.append_array(_buttons_under(child))
	return out


func _run() -> void:
	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	await _frames(2)
	# Autoload-lag law: world_map.gd reads the autoload singletons, so it is
	# LOADED inside the run, never preloaded at parse time.
	var script: GDScript = load("res://ui/components/world_map.gd")
	if script == null:
		_check(false, "the world map script loads")
		_finish()
		return
	var map: Control = script.new()
	root.add_child(map)
	await _frames(2)
	map.call("expand_to_fullscreen")
	await _frames(3)
	await _settle(map)
	if not map.visible or bool(map.call("is_minimap")):
		_check(false, "expand_to_fullscreen opens the full map")
		map.queue_free()
		_finish()
		return

	_leg_chrome(map)
	_leg_bar(map)
	await _leg_waypoint_panel(map)
	# The small-glass leg reparents the map under a host box and frees that
	# host, so the map goes with it.
	await _leg_small_canvas(map)
	if is_instance_valid(map):
		map.queue_free()
	await _frames(1)
	_finish()


func _finish() -> void:
	print("world_map_panel: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


# --- A. chrome ------------------------------------------------------------
func _leg_chrome(map: Control) -> void:
	var canvas := Rect2(Vector2(0, 0), Vector2(1280, 720))
	var floor_h: float = maxf(36.0, UI_STYLES.tap_floor())

	var backdrop := map.find_child("MapBackdrop", true, false) as ColorRect
	_check(backdrop != null and backdrop.color == UI_STYLES.COLORS.background_dark,
		"the map backdrop wears the palette (no raw colour literal)",
		str(backdrop.color) if backdrop != null else "<none>")

	var title := map.find_child("MapTitle", true, false) as Label
	_check(title != null and title.text == "World Map"
			and String(title.theme_type_variation) == "TitleLabel",
		"the map title is the World Map TitleLabel",
		String(title.theme_type_variation) if title != null else "<none>")

	var hint := map.find_child("MapHint", true, false) as Label
	_check(hint != null and String(hint.theme_type_variation) == "CaptionLabel",
		"the helper line is a CaptionLabel (not a raw font override)",
		String(hint.theme_type_variation) if hint != null else "<none>")
	_check(hint != null and hint.text.contains("waypoint") and hint.text.contains("Esc"),
		"the helper line still names the waypoint click and the close key",
		hint.text if hint != null else "<none>")

	var chart := map.find_child("ChartStatus", true, false) as Label
	_check(chart != null and String(chart.theme_type_variation) == "CaptionLabel",
		"the chart status line is a CaptionLabel",
		String(chart.theme_type_variation) if chart != null else "<none>")

	var close_btn := map.find_child("CloseButton", true, false) as Button
	_check(close_btn != null, "the close stop exists")
	if close_btn != null:
		_check(close_btn.focus_mode == Control.FOCUS_ALL,
			"the close stop is keyboard focusable")
		_check(str(close_btn.get("accessibility_name")).length() >= 3,
			"the close stop announces itself", str(close_btn.get("accessibility_name")))
		_check(close_btn.has_theme_stylebox_override("normal"),
			"the close stop wears the overlay chip style (not the stock button box)")
		var crect: Rect2 = close_btn.get_global_rect()
		_check(crect.size.y + 0.5 >= floor_h and crect.size.x + 0.5 >= floor_h,
			"the close stop meets the finger floor (%.0f px)" % floor_h, str(crect.size))
		_check(canvas.encloses(crect),
			"the close stop sits inside the 1280x720 frame", str(crect))


# --- B. the bottom bar ----------------------------------------------------
func _leg_bar(map: Control) -> void:
	var canvas := Rect2(Vector2(0, 0), Vector2(1280, 720))
	var floor_h: float = maxf(36.0, UI_STYLES.tap_floor())
	var bar := map.get_node_or_null("Container/Controls/MapBar") as HBoxContainer
	_check(bar != null, "the bottom bar exists at Container/Controls/MapBar")
	if bar == null:
		return
	var chips: Array = []
	for child in bar.get_children():
		if child is Button:
			chips.append(child)
	# Seven chips plus the zoom readout between - and + make the eight stops.
	_check(chips.size() == 7, "the bar carries its seven chips beside the zoom readout",
		"chips=%d" % chips.size())
	var zoom_lbl := bar.get_node_or_null("ZoomLabel") as Label
	_check(zoom_lbl != null and String(zoom_lbl.theme_type_variation) != "",
		"the zoom readout is a named label between - and +",
		zoom_lbl.text if zoom_lbl != null else "<none>")
	var short: Array = []
	var unspoken: Array = []
	var unfocusable: Array = []
	var outside: Array = []
	var bar_rect: Rect2 = bar.get_global_rect()
	for c in chips:
		var b := c as Button
		var r: Rect2 = b.get_global_rect()
		if r.size.y + 0.5 < floor_h:
			short.append("%s=%.0f" % [b.text, r.size.y])
		if str(b.get("accessibility_name")).length() < 3:
			unspoken.append(b.text)
		if b.focus_mode != Control.FOCUS_ALL:
			unfocusable.append(b.text)
		if not bar_rect.encloses(r):
			outside.append("%s %s" % [b.text, str(r)])
	_check(short.is_empty(), "every chip meets the finger floor (%.0f px)" % floor_h,
		", ".join(short))
	_check(unspoken.is_empty(), "every chip has a spoken name, not a glyph",
		", ".join(unspoken))
	_check(unfocusable.is_empty(), "every chip is keyboard focusable",
		", ".join(unfocusable))
	_check(outside.is_empty(), "every chip sits inside the bar rect", ", ".join(outside))
	_check(bar.get_combined_minimum_size().x <= bar.size.x + 0.5,
		"the eight-stop bar fits its authored width",
		"%.0f min in %.0f" % [bar.get_combined_minimum_size().x, bar.size.x])
	_check(bar.size.x <= 540.0, "the bar stays on its authored 540 px", "%.0f" % bar.size.x)
	_check(canvas.encloses(bar_rect), "the bar sits inside the 1280x720 frame", str(bar_rect))


# --- C. the waypoint panel ------------------------------------------------
func _leg_waypoint_panel(map: Control) -> void:
	var floor_h: float = maxf(36.0, UI_STYLES.tap_floor())
	var panel := map.get("_waypoint_panel") as PanelContainer
	var list := map.get("_waypoint_list") as VBoxContainer
	_check(panel != null and list != null, "the waypoint panel and list exist")
	if panel == null or list == null:
		return

	var scroll := map.get_node_or_null("Container/Controls/WaypointPanel/Body/Scroll")
	_check(scroll != null and scroll is ScrollContainer and scroll.get_script() == DRAG_SCROLL,
		"the waypoint list rides the shared DragScroll body",
		"script=%s" % (str(scroll.get_script()) if scroll != null else "<none>"))
	_check(scroll != null and scroll.is_ancestor_of(list),
		"WaypointList sits inside the drag-scroll body")

	var title := map.find_child("WaypointTitle", true, false) as Label
	_check(title != null and String(title.theme_type_variation) == "TitleLabel",
		"the waypoint heading is a TitleLabel",
		String(title.theme_type_variation) if title != null else "<none>")
	var hint := map.find_child("WaypointHint", true, false) as Label
	_check(hint != null and String(hint.theme_type_variation) == "CaptionLabel"
			and hint.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART,
		"the waypoint hint is a wrapping CaptionLabel",
		String(hint.theme_type_variation) if hint != null else "<none>")

	# Empty state: with a local hero and no waypoints the real service answers
	# zero rows, and the panel shows one caption line instead of a blank body.
	var pm: Node = root.get_node_or_null("PlayerManager")
	var svc: Node = root.get_node_or_null("WaypointService")
	var hero := StubHero.new()
	root.add_child(hero)
	var old_local: Variant = null
	if pm != null:
		old_local = pm.get("local_player")
		pm.set("local_player", hero)
	if svc != null:
		map.call("_refresh_waypoint_list")
		await _frames(1)
		var empty := map.find_child("WaypointEmpty", true, false) as Label
		_check(empty != null and empty.text == "No waypoints yet."
				and String(empty.theme_type_variation) == "CaptionLabel",
			"an empty waypoint book says so in one CaptionLabel",
			empty.text if empty != null else "<no empty label>")
		_check(title != null and title.text == "Waypoints (0)",
			"the heading counts the empty book", title.text if title != null else "<none>")
	else:
		_check(false, "the WaypointService autoload is live in script mode")

	# A long non-quest row and a quest row, built by the real row builder.
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var long_row: Control = map.call("_waypoint_row", {
		"id": "probe_long", "name": "Ancient Sky Launcher Spire", "color": 4,
		"position_x": 20000.0, "position_y": 0.0, "position_z": 3000.0
	}, "", Vector3(20000.0, 0.0, 0.0))
	list.add_child(long_row)
	var quest_row: Control = map.call("_waypoint_row", {
		"id": "probe_quest", "name": "Quest marker", "color": 2, "is_quest_waypoint": true,
		"position_x": 1000.0, "position_y": 0.0, "position_z": 0.0
	}, "probe_quest", Vector3(20000.0, 0.0, 0.0))
	list.add_child(quest_row)
	await _frames(3)

	var prow: Rect2 = panel.get_global_rect()
	_check(prow.encloses(long_row.get_global_rect()),
		"a long waypoint row sits inside the panel",
		"row %.0f in panel %.0f" % [long_row.get_global_rect().end.x, prow.end.x])
	var row_btns := _buttons_under(long_row)
	var names: Array = []
	for b in row_btns:
		names.append(str((b as Button).get("accessibility_name")))
	_check(names.has("Track waypoint") and names.has("Delete waypoint"),
		"the row carries its Track and Delete stops", ", ".join(names))
	var low: Array = []
	var narrow: Array = []
	for b in row_btns:
		var btn := b as Button
		var r: Rect2 = btn.get_global_rect()
		if r.size.y + 0.5 < floor_h:
			low.append("%s=%.0f" % [str(btn.get("accessibility_name")), r.size.y])
		if btn.text == "X" and r.size.x + 0.5 < floor_h:
			narrow.append("X=%.0f" % r.size.x)
	_check(low.is_empty(), "every waypoint row stop meets the finger floor", ", ".join(low))
	_check(narrow.is_empty(), "the delete glyph chip is a full finger target wide", ", ".join(narrow))

	var dist_lbl := long_row.find_child("WaypointDistance", true, false) as Label
	_check(dist_lbl != null and String(dist_lbl.theme_type_variation) == "CaptionLabel"
			and dist_lbl.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT,
		"the distance is a right-aligned CaptionLabel",
		String(dist_lbl.theme_type_variation) if dist_lbl != null else "<none>")
	var quest_names: Array = []
	for b in _buttons_under(quest_row):
		quest_names.append(str((b as Button).get("accessibility_name")))
	_check(not quest_names.has("Delete waypoint"),
		"a quest waypoint row has no Delete stop", ", ".join(quest_names))

	# The authored board: the panel clears the bottom bar at 1280x720.
	var bar := map.get_node_or_null("Container/Controls/MapBar") as Control
	if bar != null:
		_check(prow.end.y <= bar.get_global_rect().position.y + 0.5,
			"the waypoint panel ends above the bottom bar at 1280x720",
			"panel bottom %.0f, bar top %.0f" % [prow.end.y, bar.get_global_rect().position.y])

	if pm != null:
		pm.set("local_player", old_local)
	if is_instance_valid(hero):
		hero.queue_free()
	await _frames(1)


# --- D. the 800x450 canvas ------------------------------------------------
func _leg_small_canvas(map: Control) -> void:
	var small := Rect2(Vector2(0, 0), Vector2(800, 450))
	var host := Control.new()
	host.name = "SmallGlass"
	host.position = Vector2.ZERO
	host.size = Vector2(800, 450)
	root.add_child(host)
	map.reparent(host, false)
	map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(4)

	var map_rect: Rect2 = map.get_global_rect()
	_check(small.encloses(map_rect), "the map fills the 800x450 host glass", str(map_rect))
	var panel := map.get("_waypoint_panel") as PanelContainer
	var bar := map.get_node_or_null("Container/Controls/MapBar") as Control
	var close_btn := map.find_child("CloseButton", true, false) as Button
	_check(panel != null and bar != null and close_btn != null,
		"the chrome exists on the small glass")
	if panel != null and bar != null:
		var prow: Rect2 = panel.get_global_rect()
		var brect: Rect2 = bar.get_global_rect()
		_check(prow.end.y <= brect.position.y + 0.5,
			"the waypoint panel clamps above the bottom bar at 800x450",
			"panel bottom %.0f, bar top %.0f" % [prow.end.y, brect.position.y])
		_check(prow.size.y >= 100.0,
			"the clamped panel keeps room for its rows", "%.0f tall" % prow.size.y)
		_check(small.encloses(prow), "the waypoint panel fits the 800x450 frame", str(prow))
		_check(small.encloses(brect), "the bottom bar fits the 800x450 frame", str(brect))
		_check(brect.size.x <= 540.0, "the bar keeps its authored width on the small glass",
			"%.0f" % brect.size.x)
	if close_btn != null:
		_check(small.encloses(close_btn.get_global_rect()),
			"the close stop fits the 800x450 frame", str(close_btn.get_global_rect()))

	host.queue_free()
	await _frames(1)
