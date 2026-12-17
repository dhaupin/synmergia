## test_toast_viewport.gd - a toast stack is bounded by the window, and the
## world's centre is never covered by announcements.
##
## The defect it carries (round 33's one real 800x450 frame, 2026-12-08): five
## spawn toasts were stacked from y 150 down through the middle of the frame,
## because `MAX_VISIBLE_TOASTS = 5` is a COUNT and a card is 50-70 px tall
## whatever the window is. A 450 px window therefore ran out of column and
## painted the announcements over the world the player was walking in.
##
## The law (`NotificationToast.solve`) answers a rect and a visible count for
## a window size and a MEASURED card height. This gate asks the law at both
## window classes, then drives a real toast face at 800x450 and at 1280x720
## and checks the cards the player would see.
##
## Round 36 added the second defect the round-35 frame showed: the project
## stretches a 1280x720 canvas into the window, so the law read 1280x720 on an
## 800x450 boot, called it WIDE, and put the column at canvas x 925..1270 --
## frame x 578..794, over the minimap and the tracker. The law now takes the
## canvas (geometry) and the drawn window (compact vs wide) separately, and
## takes the HUD panels' own rects as keep-outs. The legs below prove both.
##
## Round 38 added the third: on a 1280x720 window (the live case, where the
## canvas and the window agree) the keep-out walk moved the 345 px column left
## of the minimap and the tracker and landed it at canvas x 587..932 = frame
## x 367..583 -- four to five `Entered: ...` cards in the middle of the world.
## The centre band is now its own keep-out and the law walks a ladder (wide
## column, column right of the centre, left band, top band) until a band is
## clear. The legs below pin the defect and the ladder.
##
## Run: godot --headless --path game --script res://tests/test_toast_viewport.gd
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const TOAST_SCRIPT := "res://ui/components/notification_toast.gd"
const SMALL := Vector2(800, 450)
const WIDE := Vector2(1280, 720)

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	_test_law()
	_test_window_classes()
	_test_refusal()
	_test_keep_out()
	_test_stretched_canvas()
	await _test_burst(SMALL, 3, 17)
	await _test_burst(WIDE, 5, 15)
	await _test_resize()
	await _test_long_line()
	await _test_room_for_five()
	await _test_hud_siblings()
	await _test_lifetime_bar()
	await _test_compass_keep_out()
	_test_centre_band()
	await _test_centre_on_face()
	_test_wiring()
	print("TOAST_VIEWPORT: %d passed, %d failed" % [_pass, _fail])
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


## The middle third of the frame, both axes: the world the player looks at.
func _centre(size: Vector2) -> Rect2:
	return Rect2(Vector2(size.x / 3.0, size.y / 3.0), Vector2(size.x / 3.0, size.y / 3.0))


func _cards(toast: Node) -> Array[Control]:
	var out: Array[Control] = []
	var stack := toast.get_node_or_null("ToastStack")
	if stack == null:
		return out
	for child in stack.get_children():
		if child is Control and (child as Control).has_meta("toast_data"):
			out.append(child as Control)
	return out


func _spawn() -> Node:
	var script: GDScript = load(TOAST_SCRIPT)
	if script == null:
		_check(false, "the toast script loads")
		return null
	var toast: Node = script.new()
	root.add_child(toast)
	await process_frame
	await process_frame
	return toast


func _test_law() -> void:
	var small: Dictionary = NotificationToast.solve(SMALL, 64.0)
	_check(bool(small.get("ok", false)), "the law answers a sized window")
	_check(bool(small.get("compact", false)), "800x450 is a COMPACT window")
	var small_rect: Rect2 = small["rect"]
	_check(small_rect.position.x + small_rect.size.x <= SMALL.x / 3.0,
		"the compact stack sits left of the middle third (right edge %.1f <= %.1f)"
			% [small_rect.position.x + small_rect.size.x, SMALL.x / 3.0])
	_check(not small_rect.intersects(_centre(SMALL)),
		"the compact stack rect is clear of the frame centre (%s)" % small_rect)
	_check(int(small["max_visible"]) == NotificationToast.COMPACT_VISIBLE_MAX,
		"a compact window shows at most %d cards (got %d)"
			% [NotificationToast.COMPACT_VISIBLE_MAX, int(small["max_visible"])])
	var wide: Dictionary = NotificationToast.solve(WIDE, 64.0)
	_check(bool(wide.get("ok", false)) and not bool(wide.get("compact", true)),
		"1280x720 is a WIDE window")
	var wide_rect: Rect2 = wide["rect"]
	_check(wide_rect.position.x >= WIDE.x * 2.0 / 3.0,
		"the wide stack starts right of the middle third (x %.1f >= %.1f)"
			% [wide_rect.position.x, WIDE.x * 2.0 / 3.0])
	_check(int(wide["max_visible"]) == NotificationToast.MAX_VISIBLE_TOASTS,
		"a wide window still shows %d cards (got %d)"
			% [NotificationToast.MAX_VISIBLE_TOASTS, int(wide["max_visible"])])


func _test_window_classes() -> void:
	# The count is DERIVED from the band and the measured card height, not a
	# constant: a tall window with a short band shows fewer than a tall band.
	var tall_band: Dictionary = NotificationToast.solve(Vector2(1600, 500), 64.0)
	var roomy: Dictionary = NotificationToast.solve(Vector2(1600, 1200), 64.0)
	_check(int(roomy["max_visible"]) >= int(tall_band["max_visible"]),
		"a taller window never shows fewer cards (%d >= %d)"
			% [int(roomy["max_visible"]), int(tall_band["max_visible"])])
	_check(int(tall_band["max_visible"]) <= NotificationToast.MAX_VISIBLE_TOASTS,
		"no window shows more than the hard cap")


## The HUD panels' rects at a canvas size. The POSITIONS come from HudLayout,
## the one owner of the top-right column; the authored SIZES are the ones
## hud_layer.tscn sets (minimap 190x276, tracker 330 wide, target 360x80).
func _hud_keep_out(size: Vector2) -> Array:
	var minimap := Rect2(Vector2(size.x - 200.0, 12.0), Vector2(190.0, 276.0))
	var tracker := Rect2(Vector2(size.x - 340.0, 12.0), Vector2(330.0, 298.0))
	var buff := Rect2(Vector2(size.x - 380.0, 82.0), Vector2(180.0, 60.0))
	var target := Rect2(Vector2(size.x * 0.5 - 180.0, 40.0), Vector2(360.0, 80.0))
	var solved: Dictionary = HudLayout.solve(size, minimap, tracker, buff, target, true)
	return [solved["minimap"], solved["tracker"], target]


func _overlaps_any(rect: Rect2, keep_out: Array) -> int:
	var hits := 0
	for k in keep_out:
		if rect.intersects(k):
			hits += 1
	return hits


## The stack never covers the minimap, the tracker or the target frame, at all
## three window classes, with the panels' real rects.
func _test_keep_out() -> void:
	for size in [SMALL, WIDE, Vector2(1920, 1080)]:
		var keep_out: Array = _hud_keep_out(size)
		var plan: Dictionary = NotificationToast.solve(size, 64.0,
			NotificationToast.MAX_VISIBLE_TOASTS, 0.0, keep_out, size)
		var rect: Rect2 = plan["rect"]
		_check(bool(plan.get("ok", false)), "%dx%d: the law answers" % [int(size.x), int(size.y)])
		_check(_overlaps_any(rect, keep_out) == 0,
			"%dx%d: the stack covers no HUD panel (%s vs %s)"
				% [int(size.x), int(size.y), rect, keep_out])
		_check(Rect2(Vector2.ZERO, size).encloses(rect),
			"%dx%d: the stack is inside the canvas (%s)" % [int(size.x), int(size.y), rect])
		_check(int(plan["max_visible"]) >= 1,
			"%dx%d: the stack still shows at least one card (%d)"
				% [int(size.x), int(size.y), int(plan["max_visible"])])


## The live defect: a 1280x720 canvas drawn into an 800x450 window. The law
## must call that COMPACT (the player's screen is small) and keep the band in
## the canvas's left third, which is clear of the panels in the drawn frame.
func _test_stretched_canvas() -> void:
	var canvas := Vector2(1280, 720)
	var drawn := Vector2(800, 450)
	var keep_out: Array = _hud_keep_out(canvas)
	var plan: Dictionary = NotificationToast.solve(canvas, 64.0,
		NotificationToast.MAX_VISIBLE_TOASTS, 0.0, keep_out, drawn)
	_check(bool(plan.get("compact", false)),
		"a 1280x720 canvas drawn into 800x450 is COMPACT (the window decides)")
	var rect: Rect2 = plan["rect"]
	_check(rect.position.x + rect.size.x <= canvas.x / 3.0,
		"the stretched stack sits in the canvas's left third (right %.1f <= %.1f)"
			% [rect.position.x + rect.size.x, canvas.x / 3.0])
	_check(_overlaps_any(rect, keep_out) == 0,
		"the stretched stack covers no HUD panel (%s)" % rect)
	# Negative control: the OLD call (canvas only, no keep-outs) called this
	# window WIDE and put the column at the right edge, over the minimap.
	var old: Dictionary = NotificationToast.solve(canvas, 64.0)
	_check(not bool(old.get("compact", true)),
		"the canvas-only reading is WIDE -- the defect this leg pins")
	_check(_overlaps_any(old["rect"], keep_out) > 0,
		"the canvas-only column would cover a HUD panel (%s)" % old["rect"])


func _test_refusal() -> void:
	var refused: Dictionary = NotificationToast.solve(Vector2.ZERO, 64.0)
	_check(not bool(refused.get("ok", true)), "a window with no size is refused")
	_check(String(refused.get("reason", "")).contains("cannot be measured"),
		"the refusal names the reason (%s)" % String(refused.get("reason", "")))
	_check(int(refused.get("max_visible", -1)) == 0, "a refusal shows nothing")


func _test_burst(size: Vector2, expect_visible: int, expect_queue: int) -> void:
	var toast: Node = await _spawn()
	if toast == null:
		return
	toast.apply_viewport_size(size)
	for i in 20:
		toast.show_toast("Entered: Haven %d" % i, 0, "", 30.0)
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
	var cards := _cards(toast)
	_check(cards.size() == expect_visible,
		"%dx%d: %d cards visible (got %d)" % [int(size.x), int(size.y), expect_visible, cards.size()])
	_check(toast.visible_count() == expect_visible, "%dx%d: the face agrees" % [int(size.x), int(size.y)])
	_check(toast.queued_count() == expect_queue,
		"%dx%d: %d cards wait in the queue (got %d)"
			% [int(size.x), int(size.y), expect_queue, toast.queued_count()])
	var outside := 0
	var covering := 0
	for card in cards:
		var rect := card.get_global_rect()
		if not Rect2(Vector2.ZERO, size).encloses(rect):
			outside += 1
		if rect.intersects(_centre(size)):
			covering += 1
	_check(outside == 0, "%dx%d: every visible card is on screen (%d off)" % [int(size.x), int(size.y), outside])
	_check(covering == 0, "%dx%d: no visible card covers the frame centre (%d do)" % [int(size.x), int(size.y), covering])
	_check(toast.waiting_text().contains(str(expect_queue)),
		"the crowded stack says how many wait (%s)" % toast.waiting_text())
	var row := toast.get_node_or_null("ToastStack/MoreRow") as Control
	_check(row != null and row.visible, "the waiting row is shown")
	_check(row == null or not row.visible or not row.get_global_rect().intersects(_centre(size)),
		"%dx%d: the waiting row is clear of the frame centre (%s)"
			% [int(size.x), int(size.y), row.get_global_rect() if row != null else Rect2()])
	if row != null and "accessibility_name" in row:
		_check(String(row.get("accessibility_name")).contains(str(expect_queue)),
			"the waiting row speaks the count (%s)" % String(row.get("accessibility_name")))
	toast.queue_free()
	await process_frame


func _test_resize() -> void:
	var toast: Node = await _spawn()
	if toast == null:
		return
	toast.apply_viewport_size(SMALL)
	for i in 20:
		toast.show_toast("Entered: Haven %d" % i, 0, "", 30.0)
	await process_frame
	await process_frame
	var small_visible: int = toast.visible_count()
	toast.apply_viewport_size(WIDE)
	await process_frame
	var wide_visible: int = toast.visible_count()
	_check(wide_visible > small_visible,
		"growing the window admits queued cards (%d -> %d)" % [small_visible, wide_visible])
	_check(wide_visible + toast.queued_count() == 20,
		"growing moves cards, it loses none (%d + %d)"
			% [wide_visible, toast.queued_count()])
	toast.apply_viewport_size(SMALL)
	await process_frame
	_check(toast.visible_count() == small_visible and toast.visible_count() + toast.queued_count() == 20,
		"shrinking hides the extra cards and keeps them queued (%d + %d)"
			% [toast.visible_count(), toast.queued_count()])
	toast.queue_free()
	await process_frame


func _test_long_line() -> void:
	var toast: Node = await _spawn()
	if toast == null:
		return
	var long_line := "Entered: The Sundered Sea, the long way around the eastern reef"
	toast.apply_viewport_size(SMALL)
	toast.show_toast(long_line, 0, "", 30.0)
	await process_frame
	await process_frame
	var trimmed := 0
	var spoken := 0
	var total := 0
	for card in _cards(toast):
		for label in card.find_children("*", "Label", true, false):
			if (label as Label).text == long_line:
				total += 1
				if (label as Label).text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS:
					trimmed += 1
				if (label as Label).tooltip_text == long_line:
					spoken += 1
	_check(total > 0, "the long announcement built a card")
	_check(trimmed == total, "a compact card trims its line instead of overrunning (%d/%d)" % [trimmed, total])
	_check(spoken == total, "the trimmed line keeps the full sentence in its tooltip (%d/%d)" % [spoken, total])
	toast.queue_free()
	await process_frame


func _test_room_for_five() -> void:
	var toast: Node = await _spawn()
	if toast == null:
		return
	toast.apply_viewport_size(WIDE)
	for i in 5:
		toast.show_toast("Entered: Haven %d" % i, 0, "", 30.0)
	await process_frame
	await process_frame
	_check(toast.visible_count() == 5, "a window with room still shows five cards (got %d)" % toast.visible_count())
	_check(toast.queued_count() == 0 and toast.waiting_text() == "",
		"nothing waits, so the waiting row is silent")
	toast.queue_free()
	await process_frame


## The face reads its HUD siblings' rects (hud_layer.tscn puts Minimap,
## QuestTracker and TargetFrame beside it) and never covers them. A hidden
## panel is not a keep-out: a hidden map must not push announcements down.
func _test_hud_siblings() -> void:
	var host := Control.new()
	host.name = "HudHost"
	host.size = SMALL
	root.add_child(host)
	var rects := {
		"Minimap": Rect2(Vector2(600, 12), Vector2(190, 276)),
		"QuestTracker": Rect2(Vector2(460, 296), Vector2(330, 146)),
		"TargetFrame": Rect2(Vector2(220, 40), Vector2(360, 80)),
	}
	for panel_name in rects:
		var panel := Control.new()
		panel.name = panel_name
		panel.position = rects[panel_name].position
		panel.size = rects[panel_name].size
		host.add_child(panel)
	var script: GDScript = load(TOAST_SCRIPT)
	var toast: Node = script.new()
	host.add_child(toast)
	await process_frame
	await process_frame
	toast.apply_viewport_size(SMALL)
	for i in 20:
		toast.show_toast("Entered: Haven %d" % i, 0, "", 30.0)
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
	var covering := 0
	for card in _cards(toast):
		if _overlaps_any((card as Control).get_global_rect(), rects.values()) > 0:
			covering += 1
	_check(covering == 0, "no card covers a live HUD sibling (%d do)" % covering)
	# A hidden panel is not a keep-out.
	(host.get_node("Minimap") as Control).visible = false
	toast.apply_viewport_size(SMALL)
	await process_frame
	_check(toast.visible_count() >= 1, "a hidden panel does not empty the stack")
	host.queue_free()
	await process_frame


## The lifetime bar is an unlabelled readout. Godot draws a percentage inside
## a ProgressBar by default, so every card printed "58%" over its own timer
## (artifacts/uiq/native_hud_buffs.png). Also pins the live-size path: the
## face must not store the viewport as its drawn size before a gate overrides
## it, or a small window on a stretched canvas reads as wide.
func _test_lifetime_bar() -> void:
	var toast: Node = await _spawn()
	if toast == null:
		return
	_check(toast.get("_size_override") == Vector2.ZERO,
		"the face reads live viewport and window sizes until a gate overrides them")
	toast.apply_viewport_size(WIDE)
	toast.show_toast("Lifetime bar check", 0, "", 30.0)
	await process_frame
	await process_frame
	var bars := 0
	var labeled := 0
	for card in _cards(toast):
		for node in card.find_children("*", "ProgressBar", true, false):
			bars += 1
			if (node as ProgressBar).show_percentage:
				labeled += 1
	_check(bars > 0, "a toast card carries its lifetime bar (%d)" % bars)
	_check(labeled == 0, "the lifetime bar prints no percentage label (%d do)" % labeled)
	toast.queue_free()
	await process_frame


## The compass strip is a full-width band at the top (hud_layer.tscn:
## y 60..100). With the right column blocked by the minimap and tracker, the
## stack falls back to the left band -- which used to start at y 72 and paint
## the cards over the compass. The compass is a keep-out now, so the band
## drops below it.
func _test_compass_keep_out() -> void:
	var host := Control.new()
	host.name = "HudHostCompass"
	host.size = WIDE
	root.add_child(host)
	var solved: Array = _hud_keep_out(WIDE)
	var names := ["Minimap", "QuestTracker", "TargetFrame"]
	for i in names.size():
		var panel := Control.new()
		panel.name = names[i]
		panel.position = (solved[i] as Rect2).position
		panel.size = (solved[i] as Rect2).size
		host.add_child(panel)
	var buffs := Control.new()
	buffs.name = "BuffBar"
	buffs.position = Vector2(WIDE.x - 380.0, 108.0)
	buffs.size = Vector2(180.0, 128.0)
	host.add_child(buffs)
	var compass_rect := Rect2(0.0, 60.0, WIDE.x, 40.0)
	var compass := Control.new()
	compass.name = "Compass"
	compass.position = compass_rect.position
	compass.size = compass_rect.size
	host.add_child(compass)
	var script: GDScript = load(TOAST_SCRIPT)
	var toast: Node = script.new()
	host.add_child(toast)
	await process_frame
	await process_frame
	toast.apply_viewport_size(WIDE)
	toast.show_toast("Entered: Haven", 0, "", 30.0)
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
	var covering := 0
	for card in _cards(toast):
		if (card as Control).get_global_rect().intersects(compass_rect):
			covering += 1
	_check(covering == 0, "no toast card covers the compass strip (%d do)" % covering)
	_check(toast.visible_count() >= 1, "the stack still shows the card (%d)" % toast.visible_count())
	host.queue_free()
	await process_frame


## ROUND 38: the middle third of the frame is never covered, at every window
## class and with the real HUD panels. The negative control is the exact rect
## the round-36 walk produced on a 1280x720 window.
func _test_centre_band() -> void:
	for size in [SMALL, WIDE, Vector2(1920, 1080)]:
		var keep_out: Array = _hud_keep_out(size)
		var plan: Dictionary = NotificationToast.solve(size, 64.0,
			NotificationToast.MAX_VISIBLE_TOASTS, NotificationToast.MORE_ROW_H, keep_out, size)
		var centre: Rect2 = NotificationToast.centre_band(size)
		var rect: Rect2 = plan["rect"]
		_check(not rect.intersects(centre),
			"%dx%d: the stack band is clear of the centre (%s vs %s)"
				% [int(size.x), int(size.y), rect, centre])
		_check(_overlaps_any(rect, keep_out) == 0,
			"%dx%d: the centre-clear band also covers no HUD panel (%s)"
				% [int(size.x), int(size.y), rect])
		_check(int(plan["max_visible"]) >= 1,
			"%dx%d: a clear band still shows at least one card (%d)"
				% [int(size.x), int(size.y), int(plan["max_visible"])])
	# The live case: a 1280x720 window where canvas and window compete, WITH the
	# panels. Round 36's walk landed at x 587, inside the centre third.
	var canvas: Vector2 = WIDE
	var live: Dictionary = NotificationToast.solve(canvas, 64.0,
		NotificationToast.MAX_VISIBLE_TOASTS, 0.0, _hud_keep_out(canvas), canvas)
	var live_rect: Rect2 = live["rect"]
	var live_centre: Rect2 = NotificationToast.centre_band(canvas)
	_check(not live_rect.intersects(live_centre),
		"1280x720 with the panels: the stack is clear of the centre (%s)" % live_rect)
	var old_walk := Rect2(587.0, 150.0, 345.0, 330.0)
	_check(old_walk.intersects(live_centre),
		"the round-36 walked column would land in the centre (%s) -- the defect this pins" % old_walk)
	# A window too narrow for any column beside the centre uses the top band.
	var narrow_size := Vector2(360, 300)
	var narrow: Dictionary = NotificationToast.solve(narrow_size, 64.0)
	var narrow_rect: Rect2 = narrow["rect"]
	_check(not narrow_rect.intersects(NotificationToast.centre_band(narrow_size)),
		"a narrow window still keeps the centre clear (%s)" % narrow_rect)
	_check(int(narrow["max_visible"]) >= 1,
		"a narrow window still shows one card (%d)" % int(narrow["max_visible"]))


## The face itself: on a 1280x720 canvas with the real HUD panels beside it, no
## visible card and no waiting row touches the centre band.
func _test_centre_on_face() -> void:
	var host := Control.new()
	host.name = "HudHostCentre"
	host.size = WIDE
	root.add_child(host)
	var keep_out: Array = _hud_keep_out(WIDE)
	var names := ["Minimap", "QuestTracker", "TargetFrame"]
	for i in names.size():
		var panel := Control.new()
		panel.name = names[i]
		panel.position = (keep_out[i] as Rect2).position
		panel.size = (keep_out[i] as Rect2).size
		host.add_child(panel)
	var script: GDScript = load(TOAST_SCRIPT)
	var toast: Node = script.new()
	host.add_child(toast)
	await process_frame
	await process_frame
	toast.apply_viewport_size(WIDE)
	for i in 20:
		toast.show_toast("Entered: Haven %d" % i, 0, "", 30.0)
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
	var centre: Rect2 = NotificationToast.centre_band(WIDE)
	var covering := 0
	var covering_row := 0
	for card in _cards(toast):
		if (card as Control).get_global_rect().intersects(centre):
			covering += 1
	var row := toast.get_node_or_null("ToastStack/MoreRow") as Control
	if row != null and row.visible and row.get_global_rect().intersects(centre):
		covering_row += 1
	_check(covering == 0, "no card covers the centre band on a live 1280x720 face (%d do)" % covering)
	_check(covering_row == 0, "the waiting row is clear of the centre band (%d do)" % covering_row)
	_check(toast.visible_count() >= 1, "the face still shows cards (%d)" % toast.visible_count())
	host.queue_free()
	await process_frame


## One owner: the face re-solves on the viewport's own resize signal, and the
## overflow goes to the queue with a spoken count, not to a taller stack.
func _test_wiring() -> void:
	var src := FileAccess.get_file_as_string(TOAST_SCRIPT)
	_check(src.contains("size_changed.connect(_on_viewport_resized)"),
		"the face re-solves on viewport resize")
	_check(src.contains("static func solve("), "the stack law is a static door a gate can ask")
	_check(src.contains("COMPACT_VISIBLE_MAX"), "the compact bound is named")
	_check(src.contains("_keep_out_rects()"), "the face reads the HUD panels' own rects")
	_check(src.contains("_drawn_size()"), "the face asks the window, not only the canvas")
	_check(src.contains("static func centre_band("),
		"the centre band is a public law a gate can ask (round 38)")
	_check(src.contains("_wide_column(") and src.contains("_left_column(") and src.contains("_top_band("),
		"the placement ladder names its bands (round 38)")
