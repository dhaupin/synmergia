## test_sky_almanac_panel.gd - the Sky Almanac panel's AAA dress.
##
## A review at 1280x720 found the almanac outside the shared UI law:
##   - the four pages carried three heading styles ("-- The Moon Page --" and
##     "-- The Sailing Page --" in muted body text, the Chronicle in gold);
##   - the window, moon and sailing rows were unwrapped Labels, so the longest
##     sign row ran from the hours column to the panel edge and drew over the
##     scroll bar (measured at x 507 against the bar at x 505..519);
##   - the current-window marker sat at the end of that sentence, so the
##     ellipsis or the bar was always the first thing to eat it;
##   - the three actions were three bare stock Buttons stacked full-width, the
##     refresh button called itself "Watch the sky again" while it only
##     re-read the page, and none carried an accessible name or tooltip;
##   - the lore block had an 84 px height floor that left a blank gap under a
##     one-line "The sky is quiet.";
##   - the act list rode a second scroll box nested inside the page scroll.
##
## Each leg below pins one of those fixes. The page scroll is DragScroll (the
## shared body with the dressed palette bar and mouse/finger drag).
##
## Run: godot --headless --path game --script res://tests/test_sky_almanac_panel.gd
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const ALMANAC := "res://ui/components/sky_almanac_ui.gd"
const DRAG_SCROLL := "res://ui/components/drag_scroll.gd"
const UIStyles = preload("res://ui/components/ui_styles.gd")

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


## Every ScrollContainer anywhere under a node (the page must be the only one).
func _scrolls_under(node: Node) -> int:
	var n: int = 0
	for c in node.get_children():
		if c is ScrollContainer:
			n += 1
		n += _scrolls_under(c)
	return n


func _run() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	await process_frame
	var sign_svc = root.get_node_or_null("SignService")
	_check(sign_svc != null, "SignService is up")
	if sign_svc == null:
		_finish()
		return
	var script = load(ALMANAC)
	_check(script != null, "sky_almanac_ui.gd loads")
	if script == null:
		_finish()
		return
	var panel = script.new()
	root.add_child(panel)
	for i in range(4):
		await process_frame

	var body: Node = panel.get_node_or_null("Panel/Main/AlmanacScroll/AlmanacGutter/AlmanacBody")
	_check(body != null, "the almanac page mounts in the panel", "body=%s" % str(body))
	if body == null:
		_finish()
		return

	# --- 1. the page rides the shared drag-scroll body ----------------------
	var page: ScrollContainer = panel.get_node_or_null("Panel/Main/AlmanacScroll")
	_check(page != null and page.get_script() == load(DRAG_SCROLL),
		"the almanac page rides the shared DragScroll body")
	if page != null:
		var bar: VScrollBar = page.get_v_scroll_bar()
		_check(bar != null and bar.has_theme_stylebox_override("grabber")
			and bar.custom_minimum_size.x >= float(UIStyles.SCROLLBAR_WIDTH),
			"with the dressed palette bar", "width=%s" % (str(bar.custom_minimum_size.x) if bar != null else "no bar"))

	# --- 2. one section heading style for the four pages --------------------
	for nm in ["WindowsHeading", "MoonHeading", "SailingHeading", "ChronicleHeading"]:
		var h: Label = body.get_node_or_null(nm)
		var ok: bool = h != null and not h.text.begins_with("--") \
			and h.get_theme_font_size("font_size") == UIStyles.font_rung("label") \
			and h.get_theme_color("font_color") == UIStyles.COLORS.accent_gold
		_check(ok, "the %s heading wears the one gold section style" % nm,
			("\"%s\" size=%s" % [h.text, str(h.get_theme_font_size("font_size"))]) if h != null else "missing")

	# --- 3. the four window rows: caption hours, wrapping sentence, Now chip -
	var rows: VBoxContainer = body.get_node_or_null("WindowRows")
	_check(rows != null and rows.get_child_count() == 4,
		"four window rows", "rows=%d" % (rows.get_child_count() if rows != null else -1))
	var now_count: int = 0
	var wrapped_all: bool = true
	var hours_all: bool = true
	if rows != null:
		for row in rows.get_children():
			var glyph: Label = row.get_node_or_null("WindowGlyph")
			var hours: Label = row.get_node_or_null("WindowHours")
			if glyph == null or glyph.autowrap_mode == TextServer.AUTOWRAP_OFF \
					or (glyph.size_flags_horizontal & Control.SIZE_EXPAND_FILL) == 0:
				wrapped_all = false
			if hours == null or hours.theme_type_variation != "CaptionLabel" \
					or hours.custom_minimum_size.x <= 0.0:
				hours_all = false
			if row.get_node_or_null("NowMarker") != null:
				now_count += 1
	_check(wrapped_all, "every window sentence wraps inside its own column")
	_check(hours_all, "every hour range is a fixed-width caption column")
	_check(now_count == 1, "exactly one row carries the Now marker", "count=%d" % now_count)
	var cur: Dictionary = sign_svc.get_current_window()
	var cur_win: int = int(cur.get("window_index", 0))
	var now_row: Node = rows.get_child(cur_win) if rows != null and rows.get_child_count() > cur_win else null
	var now_marker: Label = now_row.get_node_or_null("NowMarker") if now_row != null else null
	_check(now_marker != null and now_marker.text == "Now"
		and now_marker.theme_type_variation == "CaptionLabel"
		and now_marker.get_theme_color("font_color") == UIStyles.COLORS.accent_gold,
		"the Now marker is a gold caption at the current row's end",
		"\"" + (now_marker.text if now_marker != null else "none") + "\"")
	var cur_glyph: Label = now_row.get_node_or_null("WindowGlyph") if now_row != null else null
	_check(cur_glyph != null and not cur_glyph.text.contains("<- now"),
		"the marker no longer sits inside the sentence text",
		"\"" + (cur_glyph.text if cur_glyph != null else "none") + "\"")

	# --- 4. nothing draws past the page column ------------------------------
	# The old unwrapped row measured ~507 px in a ~466 px column: the sentence
	# drew over the scroll bar at the panel's right edge.
	var body_w: float = body.size.x
	_check(body_w > 0.0, "the page body has a laid-out width", "w=%.1f" % body_w)
	var overflow: Array = []
	if rows != null:
		for row in rows.get_children():
			var glyph: Label = row.get_node_or_null("WindowGlyph")
			if row.size.x > body_w + 1.0:
				overflow.append("%s row %.1f" % [str(row.name), row.size.x])
			if glyph != null and glyph.position.x + glyph.size.x > body_w + 1.0:
				overflow.append("%s glyph %.1f" % [str(row.name), glyph.position.x + glyph.size.x])
	_check(overflow.is_empty(), "no window row or sentence draws past the page column",
		"body=%.1f overflow=%s" % [body_w, str(overflow)])
	var all_wrap: bool = true
	var unwrapped: Array = []
	for box in [panel._moon_rows, panel._sail_rows, panel._acts_rows]:
		if box == null:
			all_wrap = false
			unwrapped.append("null box")
			continue
		for c in box.get_children():
			if c is Label and (c as Label).autowrap_mode == TextServer.AUTOWRAP_OFF:
				all_wrap = false
				unwrapped.append((c as Label).text.substr(0, 24))
	_check(all_wrap, "every moon, sailing and act line wraps to the page column", str(unwrapped))

	# --- 5. the lore takes only the height it needs -------------------------
	var lore: Label = body.find_child("LoreLabel", true, false) as Label
	_check(lore != null and lore.custom_minimum_size.y <= 0.0
		and lore.autowrap_mode != TextServer.AUTOWRAP_OFF,
		"the lore has no fixed height floor and wraps",
		"min_h=%.1f" % (lore.custom_minimum_size.y if lore != null else -1.0))

	# --- 5b. the lore block leads with the current Sign's icon and name -----
	# SignProfile.icon_path (icons/signs/<name>.png) had no UI caller: the
	# block now rides a LoreRow with the SignIcon beside the SignName.
	var lore_row: Node = body.get_node_or_null("LoreRow")
	var sign_icon: TextureRect = body.find_child("SignIcon", true, false) as TextureRect
	var sign_name: Label = body.find_child("SignName", true, false) as Label
	var cur_sign = sign_svc._signs.get(str(cur.get("sign_id", "")))
	var want_sign_tex: Texture2D = null
	if cur_sign != null and str(cur_sign.icon_path) != "":
		want_sign_tex = load(str(cur_sign.icon_path))
	_check(lore_row != null and sign_icon != null and sign_icon.get_parent() == lore_row
			and cur_sign != null and want_sign_tex != null and sign_icon.visible
			and sign_icon.texture == want_sign_tex
			and sign_icon.custom_minimum_size == Vector2(48, 48)
			and sign_icon.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and sign_name != null and sign_name.visible
			and sign_name.text == str(cur_sign.display_name),
		"the lore block leads with the current Sign's painted icon and name",
		"tex=%s name='%s'" % [
			str(sign_icon.texture.resource_path) if sign_icon != null and sign_icon.texture != null else "<none>",
			sign_name.text if sign_name != null else "<none>"])
	var cur_sid: String = str(cur.get("sign_id", ""))
	if cur_sid != "" and cur_sign != null:
		# A Sign with an empty icon_path: the icon hides; name and lore remain.
		var SignProfileScript = load("res://core/schemas/sign_profile.gd")
		var bare = SignProfileScript.new()
		bare.display_name = "Quiet Sign"
		bare.id = cur_sid
		bare.description = "No icon is painted for this Sign."
		sign_svc._signs[cur_sid] = bare
		panel.refresh()
		await process_frame
		var bare_icon: TextureRect = body.find_child("SignIcon", true, false) as TextureRect
		var bare_name: Label = body.find_child("SignName", true, false) as Label
		var bare_lore: Label = body.find_child("LoreLabel", true, false) as Label
		_check(bare_icon != null and not bare_icon.visible and bare_icon.texture == null
				and bare_name != null and bare_name.visible and bare_name.text == "Quiet Sign"
				and bare_lore != null and bare_lore.text == "No icon is painted for this Sign.",
			"a Sign with an empty icon_path hides SignIcon and keeps the name and lore",
			"icon_visible=%s name='%s'" % [
				str(bare_icon.visible) if bare_icon != null else "?",
				bare_name.text if bare_name != null else "<none>"])
		sign_svc._signs[cur_sid] = cur_sign
		panel.refresh()
		await process_frame

	# --- 6. the three actions share one footer row in the button families ---
	var actions: Node = body.get_node_or_null("AlmanacActions")
	_check(actions != null and actions.get_child_count() == 3,
		"the three actions share one footer row",
		"children=%d" % (actions.get_child_count() if actions != null else -1))
	if actions != null:
		var need: float = (actions as Control).get_combined_minimum_size().x
		_check(need <= body_w + 1.0,
			"and the footer row fits the page column",
			"need=%.1f column=%.1f" % [need, body_w])
	var watch: Button = panel._watch_btn
	_check(watch != null and watch.theme_type_variation == "PrimaryButton"
		and watch.get_parent() == actions and watch.pressed.is_connected(panel._on_watch_pressed)
		and str(watch.accessibility_name) == "Watch the sky" and watch.tooltip_text != "",
		"Watch the sky is the green primary verb, named and wired",
		"%s / %s" % [str(watch.theme_type_variation) if watch != null else "none",
			str(watch.accessibility_name) if watch != null else ""])
	var chron: Button = panel._chronicle_btn
	_check(chron != null and chron.theme_type_variation == "GoldButton"
		and chron.get_parent() == actions and chron.pressed.is_connected(panel._on_chronicle_pressed)
		and str(chron.accessibility_name) == "Open the Chronicle" and chron.tooltip_text != "",
		"Open the Chronicle is the gold secondary action, named and wired",
		"%s / %s" % [str(chron.theme_type_variation) if chron != null else "none",
			str(chron.accessibility_name) if chron != null else ""])
	var refresh: Button = panel._refresh_btn
	_check(refresh != null and refresh.theme_type_variation == "GhostButton"
		and refresh.get_parent() == actions and refresh.pressed.is_connected(panel.refresh)
		and refresh.text == "Refresh" and refresh.tooltip_text != "",
		"Refresh is a quiet ghost chip that says Refresh, not 'Watch the sky again'",
		"\"" + (refresh.text if refresh != null else "none") + "\" / " + (str(refresh.theme_type_variation) if refresh != null else "none"))

	# --- 7. one scroll law on the page --------------------------------------
	_check(panel._acts_rows != null and panel._acts_rows.get_parent() == body,
		"the Concord Chronicle list sits straight in the scrolling page")
	var nested: int = _scrolls_under(body)
	_check(nested == 0, "no second scroll box is nested inside the page", "nested=%d" % nested)

	root.remove_child(panel)
	panel.free()
	_finish()


func _finish() -> void:
	print("")
	if _fail == 0:
		print("=== SKY ALMANAC PANEL: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== SKY ALMANAC PANEL: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
