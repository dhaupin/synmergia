## test_chrome_no_overlap.gd - the HUD's corner furniture must not cover
## itself: no toast over the minimap, no chat bar over the self frame, and a
## card never wider than the band it was placed in.
##
## Why this gate exists (round 65 -> 66). A rendered local frame
## (`artifacts/play/round65/hud_in_world_60s.png`, `toast_attempt_slow.png`)
## showed two collisions that every rect-only gate had passed:
##
##  1. a fired toast whose card hung over the minimap. The band law can narrow
##     the right column to the quest tracker's left edge (284 px at 1920x1080),
##     and the card carried a flat 280 px message minimum -- so a 284 px band
##     held a 332 px card that reached over the minimap.
##  2. the chat dock's bar painted 4 px ABOVE the dock's own rect (its offsets
##     were `-DOCK_HEIGHT - 4`), so the bar covered the self frame's bottom
##     border: the frame's band starts exactly where the dock's rect starts.
##
## The gate builds the REAL `hud_layer.tscn` in a SubViewport sized to each
## window class, mounts the chat dock the way the world does, fires a REAL
## notification through `NotificationService.notify()`, and reads the resulting
## rects. Every leg is a pair of published rects, never a copied literal.
##
## Run: bash scripts/godot_test_runner.sh test_chrome_no_overlap
## Exit 0 = every leg passed; any FAIL exits 1; zero checks exits 2.
extends SceneTree

const HUD_SCENE := "res://ui/hud/hud_layer.tscn"
const CHAT_SCRIPT := "res://ui/components/chat_ui.gd"
const SELF_FRAME_SCRIPT := "res://ui/hud/self_frame.gd"
const ACTION_MENU_SCRIPT := "res://ui/components/action_menu.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")
const NOTIF_KIND := preload("res://core/notifications/notification_kind.gd")
## The three window classes the HUD must survive: the smallest supported
## desktop frame, the shipped 1280x720, and a large window.
const SIZES: Array[Vector2] = [Vector2(800, 450), Vector2(1280, 720), Vector2(1920, 1080)]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	for size in SIZES:
		await _measure_size(size)
	_test_negative_control()
	print("CHROME_NO_OVERLAP: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


## The one collision predicate every pair leg uses. It is a thin alias, and
## that is the point: the negative control below proves the SAME predicate
## reports a 1 px overlap, so a green pair leg means the pair really is apart.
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


## One HUD at one window size. The SubViewport gives the Controls the exact
## rect the window class has; the toast face is told the same size, because
## `_drawn_size()` reads `get_window()` and a headless process has one window.
func _hud_at(size: Vector2) -> Node:
	var vp := SubViewport.new()
	vp.name = "ChromeViewport_%d" % int(size.x)
	vp.size = Vector2i(int(size.x), int(size.y))
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	var hud: Node = load(HUD_SCENE).instantiate()
	hud.name = "HudLayer"
	vp.add_child(hud)
	# The world mounts the chat dock onto the HUD instance (it is not in
	# hud_layer.tscn: `probe_hud_pixels` says so).
	var chat: Control = load(CHAT_SCRIPT).new()
	chat.name = "ChatUI"
	hud.add_child(chat)
	# The real HUD's theme comes from UITheme.apply_root; a hosted HUD must
	# carry it or the type scale measures a stock font.
	UIStyles.ensure_theme(chat)
	return vp


func _wait_frames(count: int) -> void:
	for i in range(count):
		await process_frame


## Wait until every card has finished sliding into its band. The slide is a
## 0.3 s motion (420 px from the right on a wide band), so a rect read mid-
## slide is not the placed rect -- the round-65 frame read 862 px because the
## card was caught part-way in. Two quiet passes, state only, no clock.
func _settle_cards(face: Node) -> void:
	var quiet: int = 0
	for i in range(120):
		await process_frame
		var stack := face.get_node_or_null("ToastStack") as Control
		if stack == null:
			return
		var band: Rect2 = stack.get_global_rect()
		var settled := true
		for child in stack.get_children():
			if child is Control and (child as Control).has_meta("toast_data"):
				var r: Rect2 = (child as Control).get_global_rect()
				if r.position.x < band.position.x - 0.5 or r.end.x > band.end.x + 0.5:
					settled = false
		quiet = quiet + 1 if settled else 0
		if quiet >= 2:
			return


func _measure_size(size: Vector2) -> void:
	var vp: Node = await _hud_at(size)
	await _wait_frames(3)
	var hud: Node = vp.get_node("HudLayer")
	var face: Node = hud.get_node_or_null("NotificationToast")
	_check(face != null, "%s: the HUD carries the NotificationToast face" % str(size))
	if face == null:
		vp.queue_free()
		return
	face.call("apply_viewport_size", size)
	await _wait_frames(2)

	var minimap := hud.get_node_or_null("Minimap") as Control
	var tracker := hud.get_node_or_null("QuestTracker") as Control
	var frame := hud.get_node_or_null("SelfFrame") as Control
	var chat := hud.get_node_or_null("ChatUI") as Control
	_check(minimap != null and frame != null and chat != null,
		"%s: minimap, self frame and chat dock are all mounted" % str(size))
	if minimap == null or frame == null or chat == null:
		vp.queue_free()
		return
	var frame_panel := frame.get_node_or_null("Panel") as Control
	var frame_rect: Rect2 = frame.get_global_rect()
	if frame_panel != null:
		# The DRAWN rect, not the Control's authored one: a panel whose
		# content minimum outgrows its parent draws outside it.
		frame_rect = frame_panel.get_global_rect()

	# --- the dock / self frame pair -------------------------------------
	var bar := chat.get_node_or_null("ChatDock") as Control
	_check(bar != null, "%s: the dock carries its ChatDock bar" % str(size))
	if bar != null:
		var bar_rect: Rect2 = bar.get_global_rect()
		var chat_rect: Rect2 = chat.get_global_rect()
		_check(chat_rect.encloses(bar_rect),
			"%s: the bar paints INSIDE the dock's own rect (bar %s, dock %s)"
				% [str(size), bar_rect, chat_rect])
		_check(not _collides(bar_rect, frame_rect),
			"%s: the chat bar does not cover the self frame (bar %s, frame %s)"
				% [str(size), bar_rect, frame_rect])
		_check(bar_rect.position.y >= frame_rect.end.y,
			"%s: the dock starts at or below the frame's bottom edge (%.1f >= %.1f)"
				% [str(size), bar_rect.position.y, frame_rect.end.y])
		# ONE SOURCE: the frame's band above the dock is the dock's own inset.
		var self_script: GDScript = load(SELF_FRAME_SCRIPT)
		var chat_script: GDScript = load(CHAT_SCRIPT)
		var inset: int = int(chat_script.call("bottom_inset"))
		_check(is_equal_approx(float(inset), float(self_script.get("CHAT_DOCK_H"))),
			"%s: the frame's chat band is the dock's published inset (%d vs %s)"
				% [str(size), inset, self_script.get("CHAT_DOCK_H")])

	# A headless SubViewport is not the window, so the hosted face above
	# resolves COMPACT even at 1280x720 and never exercises the WIDE column the
	# round-65 frame measured. This leg asks the law itself with the drawn size
	# and the HUD's own rects, which is the wide answer a 1280x720 player sees.
	if size.x >= 1280.0:
		var made: Dictionary = face.call("solve", size, 60.0,
			int(face.get("MAX_VISIBLE_TOASTS")), 20.0,
			[minimap.get_global_rect(), frame_rect], size)
		_check(bool(made.get("ok", false)) and not bool(made.get("compact", true)),
			"1280x720: the law answers WIDE for a 1280x720 drawn window")
		var band: Rect2 = made.get("rect", Rect2())
		_check(not _collides(band, minimap.get_global_rect()),
			"1280x720: the wide band is clear of the minimap (%s vs %s)"
				% [band, minimap.get_global_rect()])

	# --- the toast / minimap pair --------------------------------------
	var ns: Node = root.get_node_or_null("NotificationService")
	_check(ns != null, "%s: NotificationService is available" % str(size))
	if ns == null:
		vp.queue_free()
		return
	var delivered: bool = bool(ns.call("notify",
		int(NOTIF_KIND.NotifKind.GATEWAY_REFUSED),
		"Chrome check: the way is shut for now.", "TestChromeNoOverlap",
		"chrome_%d" % int(size.x), {}, "chrome_player"))
	_check(delivered, "%s: the notification reached the pipeline" % str(size))
	await _settle_cards(face)

	var stack := face.get_node_or_null("ToastStack") as Control
	_check(stack != null, "%s: the face carries its ToastStack" % str(size))
	if stack == null:
		vp.queue_free()
		return
	var band: Rect2 = stack.get_global_rect()
	var cards: Array[Rect2] = []
	for child in stack.get_children():
		if child is Control and (child as Control).has_meta("toast_data"):
			cards.append((child as Control).get_global_rect())
	_check(cards.size() > 0, "%s: the fired notification is on screen (%d card(s))"
		% [str(size), cards.size()])
	var window := Rect2(Vector2.ZERO, size)
	_check(window.encloses(band), "%s: the band is inside the window (%s)" % [str(size), band])
	for card in cards:
		_check(window.encloses(card), "%s: the card is inside the window (%s)" % [str(size), card])
		_check(card.size.x <= band.size.x + 1.0,
			"%s: the card is not wider than its band (%.1f <= %.1f)"
				% [str(size), card.size.x, band.size.x])
		# The band law already treats these panels as keep-outs; a card that
		# outgrew its band was the only way it could still land on one.
		_check(not _collides(card, frame_rect),
			"%s: the card does not cover the self frame (card %s, frame %s)"
				% [str(size), card, frame_rect])
		_check(not _collides(card, chat.get_global_rect()),
			"%s: the card does not cover the chat dock (card %s, dock %s)"
				% [str(size), card, chat.get_global_rect()])
		if minimap.visible:
			_check(not _collides(card, minimap.get_global_rect()),
				"%s: the card does not cover the minimap (card %s, map %s)"
					% [str(size), card, minimap.get_global_rect()])
		if tracker != null and tracker.visible:
			_check(not _collides(card, tracker.get_global_rect()),
				"%s: the card does not cover the quest tracker (card %s, tracker %s)"
					% [str(size), card, tracker.get_global_rect()])

	# --- the effects chrome (round 78) ----------------------------------
	# A fresh hero saw a green "Buffs:" and a red "Debuffs:" with no icon under
	# either, plus two filter chips explaining an empty list
	# (artifacts/play/round77/01_hud.png). Nothing to show draws nothing.
	var buffs := hud.get_node_or_null("BuffBar") as Control
	_check(buffs != null, "%s: the effects widget is mounted" % str(size))
	if buffs != null:
		var drawn := 0
		for row_name in ["Buffs Row", "Debuffs Row", "Filter Bar"]:
			var row := buffs.find_child(row_name, true, false) as Control
			if row != null and row.visible:
				drawn += 1
		_check(drawn == 0,
			"%s: an empty effect list draws no header and no filter chip (%d drawn)"
				% [str(size), drawn])

	# --- the layer strip stays in its plaque (round 78) -----------------
	# Thirteen chips in a 34 px plaque: a third row used to paint BELOW the
	# plaque, outside the minimap's own rect.
	var toggles := minimap.find_child("LayerToggles", true, false) as Control
	_check(toggles != null, "%s: the minimap carries its layer strip" % str(size))
	if toggles != null:
		var map_rect: Rect2 = minimap.get_global_rect()
		var strip: Rect2 = toggles.get_global_rect()
		var chips := 0
		var inside := 0
		var spill := ""
		var rows: Array[float] = []
		for child in toggles.get_children():
			if not (child is Control) or not (child as Control).visible:
				continue
			chips += 1
			var chip_rect: Rect2 = (child as Control).get_global_rect()
			if map_rect.encloses(chip_rect):
				inside += 1
			elif spill == "":
				spill = "%s at %s" % [(child as Control).name, chip_rect]
			if not rows.has(chip_rect.position.y):
				rows.append(chip_rect.position.y)
		_check(chips == 12, "%s: the strip holds exactly the 12 layer chips (%d)" % [str(size), chips])
		_check(inside == chips,
			"%s: every layer chip paints inside the minimap (%d/%d, first spill %s)"
				% [str(size), inside, chips, spill])
		_check(rows.size() <= 2,
			"%s: the 12 chips fit in the plaque's two rows (%d rows at y %s)"
				% [str(size), rows.size(), str(rows)])
		_check(map_rect.encloses(strip),
			"%s: the strip itself is inside the minimap (strip %s, map %s)"
				% [str(size), strip, map_rect])
		# The map chip is a different action; it sits by the slider, never in
		# the layer strip (as the 13th chip it spilled onto a third row).
		var map_btn := minimap.find_child("MapButton", true, false) as Control
		_check(map_btn != null and map_btn.visible, "%s: the world-map chip exists" % str(size))
		if map_btn != null:
			_check(map_rect.encloses(map_btn.get_global_rect()),
				"%s: the map chip paints inside the minimap (%s)" % [str(size), map_btn.get_global_rect()])
			_check(not _collides(map_btn.get_global_rect(), strip),
				"%s: the map chip does not sit in the layer strip (%s vs %s)"
					% [str(size), map_btn.get_global_rect(), strip])

	# --- a context menu never covers an open panel (round 79) ------------
	# The bag is a right dock at z 500 and a context menu is z 350, so a menu
	# placed on the bag had its rows UNDER the bag's plate: measured in
	# artifacts/play/round78/bag_after.png, where "Actions: Town Guard" stood on
	# the cells. This leg opens the REAL bag in this HUD, points a REAL
	# ActionMenu at the bag's centre, and reads both published rects.
	var mgr := hud.get_node_or_null("MenuManager")
	_check(mgr != null, "%s: the HUD carries the MenuManager registry" % str(size))
	if mgr != null:
		mgr.call("_open_menu_internal", "inventory", Vector3.ZERO)
		await _wait_frames(3)
		var bag: Control = mgr.call("_get_panel", "inventory")
		_check(bag != null and bag.visible, "%s: the bag is open" % str(size))
		if bag != null and bag.visible:
			var bag_plate := bag.get_node_or_null("Panel") as Control
			var bag_rect: Rect2 = bag_plate.get_global_rect() if bag_plate != null else bag.get_global_rect()
			# --- a panel yields to the disk (round 80) ------------------
			# The bag was a 440 px sheet docked at the RIGHT edge, which is the
			# minimap's own column: artifacts/play/round78/bag_after.png shows
			# the open bag painted over the disk. A context menu may cover the
			# map (it is transient and follows the pointer); a panel stays off it.
			var map_drawn: Rect2 = minimap.get_global_rect()
			_check(not _collides(bag_rect, map_drawn),
				"%s: the open bag does not cover the minimap (bag %s, map %s)"
					% [str(size), bag_rect, map_drawn])
			# The same box must FIT: a sheet whose action row hangs off the
			# bottom edge is clear of the map and still unusable.
			_check(Rect2(Vector2.ZERO, size).encloses(bag_rect),
				"%s: the open bag stays inside the window (bag %s)" % [str(size), bag_rect])
			# The same box must keep off the rest of the HUD furniture on its
			# own edge: the self frame and the chat dock live bottom-left.
			_check(not _collides(bag_rect, frame_rect),
				"%s: the open bag does not cover the self frame (bag %s, frame %s)"
					% [str(size), bag_rect, frame_rect])
			_check(not _collides(bag_rect, chat.get_global_rect()),
				"%s: the open bag does not cover the chat dock (bag %s, dock %s)"
					% [str(size), bag_rect, chat.get_global_rect()])
			# NEGATIVE CONTROL: the pre-fix right dock MUST collide with the map
			# at this size, or the leg above would pass for the wrong reason (a
			# bag too small to reach the column proves nothing about placement).
			var right_dock := Rect2(Vector2(size.x - bag_rect.size.x - 12.0, 12.0), bag_rect.size)
			_check(_collides(right_dock, map_drawn),
				"%s: the old right dock does cover the map (control %s, map %s)"
					% [str(size), right_dock, map_drawn])
			var menu: Control = load(ACTION_MENU_SCRIPT).new()
			hud.add_child(menu)
			await _wait_frames(2)
			# The registry is the keep-out source: if the menu cannot see the bag
			# here, it cannot avoid it anywhere.
			var keep_outs: Array = menu.call("_panel_keep_outs")
			_check(keep_outs.size() > 0,
				"%s: the menu sees the open bag as a keep-out (%d)"
					% [str(size), keep_outs.size()])
			menu.call("show_menu", bag_rect.get_center(), "entity_41", 2)
			# The panel's real box settles one layout pass after the open; the
			# menu re-places itself from the pointer when it does.
			await _wait_frames(3)
			# The DRAWN box is the menu's own Panel child: the ActionMenu Control
			# itself is a zero-size wrapper, and a rect read from it would make
			# every leg below pass for the wrong reason (measured: S (0, 0)).
			var menu_panel := menu.get_node_or_null("Panel") as Control
			var menu_rect: Rect2 = menu_panel.get_global_rect() if menu_panel != null else Rect2()
			_check(menu_panel != null and menu_rect.size.x > 100.0 and menu_rect.size.y > 40.0,
				"%s: the menu published a real box to place (menu %s)"
					% [str(size), menu_rect])
			_check(not _collides(menu_rect, bag_rect),
				"%s: a menu pointed at the bag moves clear of it (menu %s, bag %s)"
					% [str(size), menu_rect, bag_rect])
			_check(Rect2(Vector2.ZERO, size).encloses(menu_rect),
				"%s: the placed menu stays inside the window (menu %s)"
					% [str(size), menu_rect])
			menu.queue_free()
			await _wait_frames(2)
		mgr.call("_close_menu_internal", "inventory")
		await _wait_frames(2)
	vp.queue_free()
	await process_frame
