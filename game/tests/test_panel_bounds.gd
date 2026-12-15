## test_panel_bounds.gd - the quest journal and the character panel must draw
## inside the frame they are given, and must not sit on the HUD's right column
## when the column and the panel both fit.
##
## Why this gate exists (round 80). `test_chrome_no_overlap` judges the HUD's
## corner furniture (toast, chat dock, minimap, tracker) and `test_action_menu_verbs`
## judges a context menu. The two MENU panels a player opens most were never
## measured against either: `UIPanel._clamp_panel_to_viewport()` clamps a
## panel's MINIMUM size to 92 % of the viewport and shifts the laid-out rect
## back inside it, but a PanelContainer's real size is its CONTENT's minimum,
## not its `custom_minimum_size` -- so a panel whose body is taller than the
## clamp keeps that height and can still end off the frame.
##
## The gate builds the REAL `hud_layer.tscn` in a SubViewport at each window
## class, opens each panel through the REAL MenuManager registry, and reads the
## DRAWN plate (`Panel`), its `Main` box and its visible rows. Every leg is a
## pair of published rects, never a copied literal.
##
## Two laws, and the second is conditional on purpose:
##  1. CANVAS -- the drawn plate and every visible content row sit inside the
##     canvas. A panel that leaves the frame loses its own close button.
##  2. COLUMN -- the HUD's top-right column (minimap, then the quest tracker
##     under it) is where the readout a player acts on lives. A panel keeps
##     clear of it WHENEVER the panel's own minimum width fits left of the
##     column with one gap to spare. A canvas too small to hold both (800x450
##     against a 600 px panel and a 330 px column) is not a panel defect, and
##     the leg says so instead of pretending: on that canvas the panel may
##     cover the column, and only law 1 is judged.
##
## Run: bash scripts/godot_test_runner.sh test_panel_bounds
## Exit 0 = every leg passed; any FAIL exits 1; zero checks exits 2.
extends SceneTree

const HUD_SCENE := "res://ui/hud/hud_layer.tscn"
const SIZES: Array[Vector2] = [Vector2(800, 450), Vector2(1280, 720), Vector2(1920, 1080)]
## The space a placed panel leaves between itself and the HUD column.
const GAP: float = 8.0
## Reading a rect one layout pass early is the standard trap in this tree, so
## every leg waits two quiet passes after a size change before it reads.
const SETTLE_FRAMES: int = 4

## The two panels this gate owns: the registry name, and the human name the
## leg prints.
const PANELS: Array = [
	{"id": "quests", "name": "quest journal", "script": "res://ui/components/quest_ui.gd"},
	{"id": "character", "name": "character panel", "script": "res://ui/components/character_panel.gd"},
]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	for size in SIZES:
		await _measure_size(size)
	_test_negative_control()
	await _test_stack_order()
	print("PANEL_BOUNDS: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


## LAW 3 (round 81): TWO OPEN PANELS DRAW IN STACK ORDER.
##
## Two panels at once is a designed stack -- `test_menu_back_stack` pins the
## Back chip one level down and ESC peeling the topmost only. But every panel
## is a centred modal at z 500, so which one a player SEES was decided by
## CHILD order, which is fixed at build time. Measured at 1280x720 before the
## fix: opening the journal (child 9) then the character panel (child 6) drew
## the character panel UNDER the journal, so the stack called character the
## newest while the screen showed the journal, and ESC closed a panel nobody
## could see. `MenuManager._restack_panels()` now sets z by stack depth.
##
## Both open orders are measured, because only one of them used to fail: the
## journal and the bag sit on opposite sides of the character panel in the
## build order.
func _test_stack_order() -> void:
	var size := Vector2(1280, 720)
	var vp: Node = await _hud_at(size)
	await _wait_frames(SETTLE_FRAMES)
	var hud: Node = vp.get_node("HudLayer")
	var mgr := hud.get_node_or_null("MenuManager")
	_check(mgr != null, "stack: the HUD carries the MenuManager registry")
	if mgr == null:
		vp.queue_free()
		return
	# Pair 1: the journal FIRST, the character panel second. The character
	# panel is the OLDER child of the two, so a z law that ignores the stack
	# hides the newest panel behind the older one.
	await _open_panel(mgr, "quests")
	await _open_panel(mgr, "character")
	var older: Control = mgr.call("_get_panel", "quests")
	var newest: Control = mgr.call("_get_panel", "character")
	_check(mgr.get("_open_panels") == ["quests", "character"],
		"stack: both panels stay on the stack, newest last (%s)" % str(mgr.get("_open_panels")))
	_check(older != null and newest != null and older.visible and newest.visible,
		"stack: both panels are visible")
	_check(_draws_above(newest, older),
		"stack: the newest panel draws above the older one (z %d vs %d, child %d vs %d)"
			% [newest.z_index, older.z_index, newest.get_index(), older.get_index()])
	# The predicate can fail: this is the pre-fix answer, and it must read false.
	_check(not _draws_above(older, newest),
		"stack: the predicate refuses the wrong order (negative control)")
	# The plate the player sees IS the newest one: the older plate is covered.
	_check(_plate_rect(newest).intersects(_plate_rect(older)),
		"stack: the two plates really overlap, so the order decides what is seen")
	# One back gesture peels the panel the player is looking at.
	mgr.call("request_back_internal")
	await _wait_frames(2)
	_check(not newest.visible and older.visible,
		"stack: the back gesture closes the panel the player sees, not the hidden one")
	await _close_panel(mgr, "quests")
	# Pair 2: the bag FIRST, the character panel second. The bag is the EARLIER
	# child, so this order used to pass -- it is here so the law is pinned in
	# both directions rather than in the one that happened to be broken.
	await _open_panel(mgr, "inventory")
	await _open_panel(mgr, "character")
	var bag: Control = mgr.call("_get_panel", "inventory")
	var stats: Control = mgr.call("_get_panel", "character")
	_check(_draws_above(stats, bag),
		"stack: the newest panel draws above the bag (z %d vs %d)"
			% [stats.z_index, bag.z_index])
	await _close_panel(mgr, "character")
	await _close_panel(mgr, "inventory")
	_check(Array(mgr.get("_open_panels")).is_empty(),
		"stack: closing both leaves the stack empty (%s)" % str(mgr.get("_open_panels")))
	vp.queue_free()
	await process_frame


## Which of two Controls draws on top: the z index first, then the child order
## for a tie (that tie IS the defect this leg pins).
static func _draws_above(top: Control, under: Control) -> bool:
	if top == null or under == null:
		return false
	if top.z_index != under.z_index:
		return top.z_index > under.z_index
	return top.get_index() > under.get_index()


## The one collision predicate every pair leg uses, with a negative control
## below that proves it reports a 1 px overlap.
static func _collides(a: Rect2, b: Rect2) -> bool:
	return a.intersects(b)


func _test_negative_control() -> void:
	var a := Rect2(10.0, 10.0, 100.0, 40.0)
	_check(_collides(a, Rect2(109.0, 20.0, 100.0, 40.0)),
		"the predicate detects a 1 px overlap (negative control)")
	_check(not _collides(a, Rect2(110.0, 20.0, 100.0, 40.0)),
		"the predicate reports a 1 px gap as no collision (negative control)")


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


## One HUD at one window size, with the theme the real root carries.
func _hud_at(size: Vector2) -> Node:
	var vp := SubViewport.new()
	vp.name = "BoundsViewport_%d" % int(size.x)
	vp.size = Vector2i(int(size.x), int(size.y))
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	var hud: Node = load(HUD_SCENE).instantiate()
	hud.name = "HudLayer"
	vp.add_child(hud)
	return vp


func _wait_frames(count: int) -> void:
	for i in range(count):
		await process_frame


## The rect a panel DRAWS: its own `Panel` plate. Reading the wrapper Control
## instead would answer a zero-size rect at the parent origin and every leg
## below would pass for the wrong reason (measured in round 79 for ActionMenu).
func _plate_rect(node: Control) -> Rect2:
	var plate := node.get_node_or_null("Panel") as Control
	return plate.get_global_rect() if plate != null else node.get_global_rect()


func _measure_size(size: Vector2) -> void:
	var vp: Node = await _hud_at(size)
	await _wait_frames(SETTLE_FRAMES)
	var hud: Node = vp.get_node("HudLayer")
	var mgr := hud.get_node_or_null("MenuManager")
	_check(mgr != null, "%s: the HUD carries the MenuManager registry" % str(size))
	if mgr == null:
		vp.queue_free()
		return

	# The HUD's right column, as the HUD itself publishes it: the minimap's
	# drawn plaque and the tracker's solved box.
	var minimap := hud.get_node_or_null("Minimap") as Control
	var tracker := hud.get_node_or_null("QuestTracker") as Control
	_check(minimap != null and tracker != null,
		"%s: the minimap and the quest tracker are both mounted" % str(size))
	var column := Rect2()
	if minimap != null and tracker != null and minimap.visible and tracker.visible:
		column = minimap.get_global_rect().merge(tracker.get_global_rect())

	for entry in PANELS:
		await _open_panel(mgr, str(entry.id))
		var panel: Control = mgr.call("_get_panel", str(entry.id))
		var label := "%s: the %s opens" % [str(size), str(entry.name)]
		_check(panel != null and panel.visible, label)
		if panel == null or not panel.visible:
			continue
		var plate: Rect2 = _plate_rect(panel)
		var canvas := Rect2(Vector2.ZERO, size)
		_check(plate.size.x > 0.0 and plate.size.y > 0.0,
			"%s: the %s draws a real plate (%s)" % [str(size), str(entry.name), plate])
		# --- law 1: the plate sits inside the canvas ---------------------
		_check(canvas.encloses(plate),
			"%s: the %s plate is inside the canvas (plate %s, canvas %s)"
				% [str(size), str(entry.name), plate, canvas])
		# --- law 1a: it is CENTRED, not parked in the corner -------------
		# A Control under a CanvasLayer has no parent rect, so an anchor preset
		# resolves against a zero box and every panel drew at (0,0) -- over the
		# menu bar -- at all three window classes (measured, round 80).
		var centre: Vector2 = plate.get_center()
		_check(absf(centre.x - size.x * 0.5) <= 1.0 and absf(centre.y - size.y * 0.5) <= 1.0,
			"%s: the %s is centred in the canvas (centre %s, canvas centre %s)"
				% [str(size), str(entry.name), centre, size * 0.5])
		# --- law 1b: its own rows sit inside its own plate ---------------
		_check(_rows_inside(panel, plate, str(size), str(entry.name)),
			"%s: every visible row of the %s sits inside its plate"
				% [str(size), str(entry.name)])
		# --- law 2: the column keep-out, when the canvas can hold both ----
		var min_w: float = _min_width(panel)
		var room_left: float = column.position.x - GAP
		_check(min_w > 0.0,
			"%s: the %s publishes its own minimum width (%.1f)" % [str(size), str(entry.name), min_w])
		if column.size.x > 0.0 and min_w + GAP <= room_left:
			_check(not _collides(plate, column),
				"%s: the %s keeps clear of the HUD column (plate %s, column %s)"
					% [str(size), str(entry.name), plate, column])
			_check(canvas.encloses(column) and _plate_rect(tracker).size.x > 0.0,
				"%s: the column is real and inside the canvas (%s)" % [str(size), column])
		else:
			print("NOTE: %s: the canvas cannot hold the %s (%.1f + %.1f > %.1f) -- law 2 not asked"
				% [str(size), str(entry.name), min_w, GAP, room_left])
		await _close_panel(mgr, str(entry.id))
	vp.queue_free()
	await process_frame


## Every visible Control that is a DIRECT row of the panel's `Main` box, plus
## the `Main` box itself, must sit inside the plate. Rows inside a scroll body
## are the scroll's business (they may be scrolled out of view on purpose).
func _rows_inside(panel: Control, plate: Rect2, size: String, name: String) -> bool:
	var main := panel.get_node_or_null("Panel/Main") as Control
	if main == null:
		return true
	var rows: Array[Rect2] = [main.get_global_rect()]
	for child in main.get_children():
		var c := child as Control
		if c == null or not c.visible:
			continue
		rows.append(c.get_global_rect())
	for row in rows:
		if not plate.encloses(row):
			print("SPILL: %s: the %s draws %s outside its plate %s"
				% [size, name, row, plate])
			return false
	return true


## The width the panel needs: its own minimum, which is the larger of the
## requested size and the content's requirement.
func _min_width(panel: Control) -> float:
	var plate := panel.get_node_or_null("Panel") as Control
	if plate == null:
		return 0.0
	return plate.get_combined_minimum_size().x


func _open_panel(mgr: Node, id: String) -> void:
	mgr.call("_open_menu_internal", id, Vector3.ZERO)
	await _wait_frames(SETTLE_FRAMES)


func _close_panel(mgr: Node, id: String) -> void:
	mgr.call("_close_menu_internal", id)
	await _wait_frames(2)
