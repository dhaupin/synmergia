## test_hud_layout.gd - the top-right HUD column is one law, and every bar
## in it has a name.
##
## Two defects, both seen in a real 800x450 frame on 2026-12-08:
##
##   1 OVERLAP. `hud_layer.tscn` authored the quest tracker at x -340..-10,
##     y 12..310 and the minimap at x -200..-10, y 12..288, so the tracker was
##     painted on top of the disk (the tracker panel and its title covered the
##     map). At 800 px the buff chips (x -380..-200, y 82..142) sat on the
##     target frame (x -180..180 about the centre, y 40..120). Neither panel
##     was wrong on its own; no one owned the column.
##
##   2 AN UNNAMED BAR. `observe().rows` listed a `progressbar` with `name: ""`.
##     Its owner is the toast's lifetime bar (`notification_toast.gd`), which
##     was never annotated, and a11y_service._bar_row leaves an unannotated bar
##     unnamed by design (N32). A screen reader heard a bar and no words.
##
## The gate asks HudLayout (the law) at three window sizes and requires zero
## intersections AND no panel pushed off screen, then checks the live tree the
## HUD builds, then checks a real toast's bar is named. Numbers, not looks.
##
## Run: godot --headless --path game --script res://tests/test_hud_layout.gd
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const HUD_SCENE := "res://ui/hud/hud_layer.tscn"
const HUD_SCRIPT := "res://ui/hud/hud_layer.gd"
const TOAST_SCRIPT := "res://ui/components/notification_toast.gd"

const SIZES: Array = [Vector2(800, 450), Vector2(1280, 720), Vector2(1920, 1080)]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	var hud := await _spawn(HUD_SCENE)
	_check(hud != null, "the HUD scene instantiates")
	if hud != null:
		await _leg_law(hud)
		await _leg_live_tree(hud)
	_leg_portrait_stack()
	await _leg_toast_bar()
	await _leg_one_owner()
	print("HUD_LAYOUT: %d passed, %d failed" % [_pass, _fail])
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


func _spawn(path: String) -> Node:
	var packed: PackedScene = load(path)
	if packed == null:
		return null
	var node: Node = packed.instantiate()
	root.add_child(node)
	await process_frame
	await process_frame
	return node


## The authored rects, rebuilt for a given window width the way the scene's
## anchors rebuild them: a right-anchored panel follows the right edge, a
## centred one follows the centre. Sizes are the scene's own.
func _authored(base: Rect2, base_w: float, w: float, centred: bool) -> Rect2:
	var dx := (w - base_w) * (0.5 if centred else 1.0)
	return Rect2(base.position + Vector2(dx, 0.0), base.size)


func _leg_law(hud: Node) -> void:
	var minimap := hud.get_node_or_null("Minimap") as Control
	var tracker := hud.get_node_or_null("QuestTracker") as Control
	var buff := hud.get_node_or_null("BuffBar") as Control
	var target := hud.get_node_or_null("TargetFrame") as Control
	_check(minimap != null and tracker != null and buff != null and target != null,
		"the four panels the law owns exist")
	if minimap == null or tracker == null or buff == null or target == null:
		return
	var base_w := hud.get_viewport().get_visible_rect().size.x
	var mm := minimap.get_global_rect()
	var tr := tracker.get_global_rect()
	var bf := buff.get_global_rect()
	var tf := target.get_global_rect()
	for size in SIZES:
		var label := "%dx%d" % [int(size.x), int(size.y)]
		var out: Dictionary = HudLayout.solve(size,
			_authored(mm, base_w, size.x, false),
			_authored(tr, base_w, size.x, false),
			_authored(bf, base_w, size.x, false),
			_authored(tf, base_w, size.x, true), true)
		var disk: Rect2 = out["minimap"]
		var track: Rect2 = out["tracker"]
		var row: Rect2 = out["buff"]
		_check(not track.intersects(disk), "%s: the quest tracker is clear of the minimap (%s vs %s)" % [label, track, disk])
		_check(not row.intersects(disk), "%s: the buff row is clear of the minimap (%s vs %s)" % [label, row, disk])
		_check(not row.intersects(_authored(tf, base_w, size.x, true)),
			"%s: the buff row is clear of the target frame (%s)" % [label, row])
		_check(HudLayout.inside(track, size) and HudLayout.inside(row, size),
			"%s: both panels stay on screen (tracker %s, buff %s)" % [label, track, row])
		_check(is_equal_approx(track.size.x, tr.size.x) and row.size == bf.size,
			"%s: the law moves panels, it does not resize them" % label)
	# A hidden map leaves no hole: the tracker takes the top slot.
	var blind: Dictionary = HudLayout.solve(Vector2(800, 450),
		_authored(mm, base_w, 800.0, false), _authored(tr, base_w, 800.0, false),
		_authored(bf, base_w, 800.0, false), _authored(tf, base_w, 800.0, true), false)
	_check(is_equal_approx((blind["tracker"] as Rect2).position.y, (blind["minimap"] as Rect2).position.y),
		"with the minimap hidden the tracker takes the top slot")


## Portrait: `expand` stretch gives a 368x648 phone a 1280x2253 canvas, so
## widths never shrink; the tap-floor top bar instead grows over the compass.
## The stack law seats compass -> target/log under the bar and keeps the log
## in its compact composition. Pure math, asked at portrait and landscape.
func _leg_portrait_stack() -> void:
	var tall := Vector2(1280, 2253)
	var wide := Vector2(1280, 720)
	_check(HudLayout.is_portrait(tall), "a 1280x2253 canvas is portrait")
	_check(not HudLayout.is_portrait(wide), "a 1280x720 canvas is not portrait")
	var stack: Dictionary = HudLayout.solve_portrait_stack(tall, 96.0, 60.0, 40.0,
		Rect2(440.0, 40.0, 360.0, 200.0), Rect2(10.0, 108.0, 340.0, 340.0),
		Rect2(892.0, 108.0, 180.0, 128.0))
	var c_top: float = float(stack["compass_top"])
	var c_bottom: float = float(stack["compass_bottom"])
	var log_rect: Rect2 = stack["log"]
	var target_rect: Rect2 = stack["target"]
	_check(c_top >= 96.0 + HudLayout.PORTRAIT_GAP,
		"portrait: the compass sits clear below the top bar (top %.1f)" % c_top)
	_check(is_equal_approx(c_bottom - c_top, 40.0),
		"portrait: the compass keeps its 40 px strip height")
	_check(log_rect.position.y >= c_bottom + HudLayout.PORTRAIT_GAP,
		"portrait: the combat log sits under the compass (top %.1f)" % log_rect.position.y)
	_check(is_equal_approx(log_rect.size.y, HudLayout.PORTRAIT_LOG_H)
		and log_rect.size.y < 240.0,
		"portrait: the combat log takes the compact 220 px composition")
	_check(target_rect.position.y >= c_bottom + HudLayout.PORTRAIT_GAP,
		"portrait: the target frame sits under the compass (top %.1f)" % target_rect.position.y)
	_check(not log_rect.intersects(target_rect),
		"portrait: the combat log and target frame do not collide")
	_check(float(stack["buff_top"]) >= 96.0 + HudLayout.PORTRAIT_GAP,
		"portrait: the buff row starts below the top bar (top %.1f)" % float(stack["buff_top"]))
	_check(log_rect.end.y <= tall.y - HudLayout.PORTRAIT_GAP,
		"portrait: the compact log stays inside the canvas")
	# Landscape keeps the authored strip and the mono bar bottom is below it.
	var short: Dictionary = HudLayout.solve_portrait_stack(wide, 68.0, 60.0, 40.0,
		Rect2(440.0, 40.0, 360.0, 200.0), Rect2(10.0, 108.0, 340.0, 340.0),
		Rect2(892.0, 108.0, 180.0, 128.0))
	_check(is_equal_approx(float(short["compass_top"]), 60.0),
		"landscape: the stack law leaves the compass at y 60")
	_check(is_equal_approx((short["log"] as Rect2).size.y, 340.0),
		"landscape: the stack law leaves the authored log height")
	# The interact prompt clears the bottom stack in both shapes: above the
	# hotbar (top 620) in landscape and above the horde bar (top 1772) in the
	# 1280x2028 portrait canvas the web panel gets, centred on the canvas.
	var land_prompt: Rect2 = HudLayout.interact_prompt_rect(wide, 620.0)
	var tall_prompt: Rect2 = HudLayout.interact_prompt_rect(tall, 1772.0)
	_check(is_equal_approx(land_prompt.end.y, 620.0 - HudLayout.PROMPT_GAP)
		and is_equal_approx(land_prompt.position.x + land_prompt.size.x * 0.5, wide.x * 0.5),
		"the interact prompt sits just above the hotbar, centred (landscape %s)" % str(land_prompt))
	_check(is_equal_approx(tall_prompt.end.y, 1772.0 - HudLayout.PROMPT_GAP)
		and tall_prompt.position.y > 0.0,
		"portrait: the interact prompt clears the horde bar and hotbar (rect %s)" % str(tall_prompt))
	var open_prompt: Rect2 = HudLayout.interact_prompt_rect(wide, 0.0)
	_check(open_prompt.end.y <= wide.y and open_prompt.position.y > wide.y * 0.5,
		"with no bottom widgets the prompt sits at the canvas foot (%s)" % str(open_prompt))


func _leg_live_tree(hud: Node) -> void:
	var minimap := hud.get_node_or_null("Minimap") as Control
	var tracker := hud.get_node_or_null("QuestTracker") as Control
	if minimap == null or tracker == null:
		_check(false, "live tree: the panels exist")
		return
	hud._apply_hud_layout()
	await process_frame
	_check(not tracker.get_global_rect().intersects(minimap.get_global_rect()),
		"live tree: the built HUD applies the law (tracker %s, minimap %s)"
			% [tracker.get_global_rect(), minimap.get_global_rect()])


## The unnamed row: a real toast's lifetime bar must announce what it is.
func _leg_toast_bar() -> void:
	var script: GDScript = load(TOAST_SCRIPT)
	_check(script != null, "the toast script loads")
	if script == null:
		return
	var toast: Node = script.new()
	root.add_child(toast)
	await process_frame
	toast.show_toast("Entered: Haven", 0, "", 5.0)
	await process_frame
	await process_frame
	var bar := _find_range(toast)
	_check(bar != null, "a shown toast builds its lifetime bar")
	if bar == null:
		return
	var spoken := ""
	if "accessibility_name" in bar:
		spoken = String(bar.get("accessibility_name"))
	_check(spoken != "", "the toast lifetime bar has a name, so no row is unnamed")
	var svc := root.get_node_or_null("A11yService")
	if svc != null and svc.has_method("_spoken_text"):
		_check(String(svc._spoken_text(bar)) != "", "the a11y service speaks the toast bar")
	toast.queue_free()


func _find_range(node: Node) -> Control:
	if node is Range:
		return node as Control
	for child in node.get_children():
		var hit := _find_range(child)
		if hit != null:
			return hit
	return null


## One owner: the HUD applies the law at ready AND on resize, and the law is
## not re-implemented in the layer.
func _leg_one_owner() -> void:
	var src := FileAccess.get_file_as_string(HUD_SCRIPT)
	_check(src.contains("HudLayout.solve("), "hud_layer.gd asks HudLayout for the rects")
	_check(src.contains("size_changed.connect(_apply_hud_layout)"),
		"hud_layer.gd re-applies the law on every resize")
	_check(src.contains("_place(minimap") and src.contains("_place(tracker") and src.contains("_place(buff"),
		"the law's answer is applied to all three panels")
