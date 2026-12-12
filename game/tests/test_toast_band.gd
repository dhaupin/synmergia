## test_toast_band.gd - a REAL notification, fired through the real pipeline,
## lays its toast inside the drawn window and below the menu bar.
##
## Why this gate exists (round 62 -> 63). `test_toast_viewport` proves the stack
## LAW (`NotificationToast.solve`) with rect arithmetic and drives the face
## with direct `show_toast` calls. Neither proves the thing the player sees:
## a notification emitted by a service, through
## `NotificationService.notify()` -> `send_event` -> `notification_sent` ->
## `HudIntegrator._on_notification` -> `NotificationToast.show_toast`. The
## compact band's 72 px top (`STACK_TOP_COMPACT`, measured against the menu
## bar's hero card, which stops at canvas y 64) had only ever been compared
## with itself.
##
## Three legs:
##  1. the authored band: on a bare face the stack top IS the authored constant
##     (72 compact / 150 wide), and the compact band clears the hero card.
##  2. the real pipeline: a fired notification is VISIBLE and its card is
##     inside the drawn window at 800x450, 1280x720 and 1920x1080.
##  3. a long message: a 900-character announcement still reaches the player
##     as one card, and that card stays inside the window. A card taller than
##     the band used to re-solve to `max_visible = 0`, i.e. the notice was
##     swallowed into the queue with no visible row at all.
##
## Run: bash scripts/godot_test_runner.sh test_toast_band
## Exit 0 = every leg passed; any FAIL exits 1; zero checks exits 2.
extends SceneTree

const TOAST_SCRIPT := "res://ui/components/notification_toast.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")
const NOTIF_KIND := preload("res://core/notifications/notification_kind.gd")
const SMALL := Vector2(800, 450)
const WIDE := Vector2(1280, 720)
const LARGE := Vector2(1920, 1080)
## The menu bar's own measured height (round 59 receipt: the hero card and its
## star stop at canvas y 64). The compact band is authored to clear it.
const HERO_CARD_H: float = 64.0
## A message far longer than any toast card: what a refusal, a quest reward or
## a loot line with a long item name can hand the toast pipeline.
const LONG_CHARS: int = 900

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	# The real HUD gets its theme from `UITheme.apply_root`; a hosted face must
	# carry the same type scale or it measures a stock font instead of the
	# authored rungs (a 53 px card in a 345 px band, measured before this). One
	# Control is enough: the theme lands on the window, which covers every leg.
	var anchor := Control.new()
	root.add_child(anchor)
	UIStyles.ensure_theme(anchor)
	await process_frame
	anchor.queue_free()
	await process_frame
	await _test_authored_band()
	await _test_real_pipeline()
	await _test_long_message()
	print("TOAST_BAND: %d passed, %d failed" % [_pass, _fail])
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


func _cards(face: Node) -> Array[Control]:
	var out: Array[Control] = []
	var stack := face.get_node_or_null("ToastStack")
	if stack == null:
		return out
	for child in stack.get_children():
		if child is Control and (child as Control).has_meta("toast_data"):
			out.append(child as Control)
	return out


func _stack_rect(face: Node) -> Rect2:
	var stack := face.get_node_or_null("ToastStack") as Control
	if stack == null:
		return Rect2()
	return stack.get_global_rect()


## A bare face: no HUD siblings, so `_keep_out_rects()` is empty and the law's
## answer is the authored band itself.
func _bare_face(size: Vector2) -> Node:
	var host := Control.new()
	host.name = "BandHost_%d" % int(size.x)
	host.size = size
	root.add_child(host)
	# The real HUD gets its theme from `UITheme.apply_root`; a hosted face must
	# carry the same type scale or it measures a stock 12 px font instead of the
	# authored rungs (a 53 px card in a 345 px band, measured before this).
	UIStyles.ensure_theme(host)
	var face: Node = load(TOAST_SCRIPT).new()
	host.add_child(face)
	# The face is a full-rect Control in the real HUD; a hosted face gets the
	# same rect so its cards lay out at the window's width, not a 0 px face.
	(face as Control).size = size
	await process_frame
	await process_frame
	face.apply_viewport_size(size)
	return face


func _clear(face: Node) -> void:
	var active: Array = face.get("_active_toasts")
	if active != null:
		for panel in active:
			if is_instance_valid(panel):
				panel.queue_free()
		active.clear()
	var queued: Array = face.get("_toast_queue")
	if queued != null:
		queued.clear()
	face.call("_reflow")


## Leg 1: the band the face uses is the authored one, and the compact band
## clears the menu bar's hero card. A face that painted at y 8 (the defect the
## round-59 frame showed) fails both checks.
func _test_authored_band() -> void:
	var small: Node = await _bare_face(SMALL)
	var small_rect := _stack_rect(small)
	_check(is_equal_approx(small_rect.position.y, NotificationToast.STACK_TOP_COMPACT),
		"800x450: the compact stack starts at the authored band (%.1f vs %.1f)"
			% [small_rect.position.y, NotificationToast.STACK_TOP_COMPACT])
	_check(small_rect.position.y >= HERO_CARD_H,
		"800x450: the band clears the menu bar's hero card (top %.1f >= %.1f)"
			% [small_rect.position.y, HERO_CARD_H])
	_check(Rect2(Vector2.ZERO, SMALL).encloses(small_rect),
		"800x450: the band is inside the window (%s)" % small_rect)
	small.get_parent().queue_free()
	await process_frame

	var wide: Node = await _bare_face(WIDE)
	var wide_rect := _stack_rect(wide)
	_check(is_equal_approx(wide_rect.position.y, NotificationToast.STACK_TOP_WIDE),
		"1280x720: the wide stack starts at the authored band (%.1f vs %.1f)"
			% [wide_rect.position.y, NotificationToast.STACK_TOP_WIDE])
	_check(wide_rect.position.x >= WIDE.x * 2.0 / 3.0,
		"1280x720: the wide stack sits right of the frame centre (x %.1f)" % wide_rect.position.x)
	wide.get_parent().queue_free()
	await process_frame


## The live HUD wiring: HudLayer installs HudIntegrator, which routes a CORNER
## notification onto the NotificationToast face. Built the same way
## `test_notification_toast` builds it (the scene children come from
## hud_layer.tscn, so a script-instantiated host adds them first).
func _install_hud() -> Node:
	var world := Node.new()
	world.name = "ToastBandWorld"
	root.add_child(world)
	var hud_script: GDScript = load("res://ui/hud/hud_layer.gd")
	if hud_script == null:
		return null
	var hud: Node = hud_script.new()
	hud.name = "HudLayer"
	for spec in [["TooltipManager", "res://ui/components/tooltip_manager.gd"],
			["NotificationToast", TOAST_SCRIPT]]:
		var script: GDScript = load(String(spec[1]))
		if script == null:
			return null
		var child: Control = script.new()
		child.name = String(spec[0])
		hud.add_child(child)
	world.add_child(hud)
	await process_frame
	await process_frame
	var integrator: Node = hud.get_node_or_null("HudIntegrator")
	if integrator != null and integrator.has_method("bind"):
		integrator.call("bind", hud)
	return world


func _fire(face: Node, text: String, key: String) -> bool:
	var ns: Node = root.get_node_or_null("NotificationService")
	if ns == null:
		return false
	# GATEWAY_REFUSED is a NORMAL-priority kind, so `send_event` routes it to
	# DisplayLocation.CORNER -- the toast stack, not the centre billboard.
	var delivered: bool = bool(ns.notify(
		int(NOTIF_KIND.NotifKind.GATEWAY_REFUSED), text, "TestToastBand", key, {}, "toast_band_player"))
	return delivered


## Leg 2: the real pipeline at three window classes. Each fired notice must be
## on screen, inside the window, and clear of the menu bar band.
func _test_real_pipeline() -> void:
	var world: Node = await _install_hud()
	if world == null:
		_check(false, "the headless HudLayer installs (HudIntegrator + toast face)")
		return
	var hud: Node = world.get_node("HudLayer")
	var face: Node = hud.get_node_or_null("NotificationToast")
	_check(face != null, "the HUD carries the NotificationToast face")
	var integrator: Node = hud.get_node_or_null("HudIntegrator")
	_check(integrator != null, "the HUD installs the HudIntegrator that routes notifications")
	if face == null or integrator == null:
		return

	var sizes := [SMALL, WIDE, LARGE]
	for i in sizes.size():
		var size: Vector2 = sizes[i]
		_clear(face)
		(face as Control).size = size
		face.apply_viewport_size(size)
		await process_frame
		var text := "Band probe %dx%d" % [int(size.x), int(size.y)]
		var delivered: bool = _fire(face, text, "band:%d" % i)
		await process_frame
		await process_frame
		# Long enough for the slide-in to settle: the settled rect is the one the
		# player keeps looking at, and the old defect left it there for good.
		await create_timer(0.6).timeout
		_check(delivered, "%dx%d: notify() delivered the notice" % [int(size.x), int(size.y)])
		_check(int(face.call("visible_count")) >= 1,
			"%dx%d: the fired notice is VISIBLE (%d cards)" % [int(size.x), int(size.y), int(face.call("visible_count"))])
		var shown: Array = face.call("shown_messages")
		_check(shown.has(text),
			"%dx%d: the face recorded the fired text" % [int(size.x), int(size.y)])
		var band := _stack_rect(face)
		_check(Rect2(Vector2.ZERO, size).encloses(band),
			"%dx%d: the band is inside the window (%s)" % [int(size.x), int(size.y), band])
		var cards := _cards(face)
		var outside := 0
		for card in cards:
			if not Rect2(Vector2.ZERO, size).encloses(card.get_global_rect()):
				outside += 1
		_check(cards.size() > 0 and outside == 0,
			"%dx%d: every card is inside the window (%d cards, %d off, %s)"
				% [int(size.x), int(size.y), cards.size(), outside,
					cards.map(func(c): return c.get_global_rect())])
		if is_equal_approx(size.x, SMALL.x):
			_check(band.position.y >= HERO_CARD_H,
				"800x450: a fired notice still clears the hero card (top %.1f)" % band.position.y)
	world.queue_free()
	await process_frame


## Leg 3: a very long message. The card must still show and must stay inside
## the window: the full sentence belongs in the tooltip and the a11y text, not
## in a card that runs off the bottom of the frame.
func _test_long_message() -> void:
	var world: Node = await _install_hud()
	if world == null:
		_check(false, "the headless HudLayer installs for the long-message leg")
		return
	var hud: Node = world.get_node("HudLayer")
	var face: Node = hud.get_node_or_null("NotificationToast")
	if face == null:
		_check(false, "the long-message leg found the toast face")
		return
	_clear(face)
	(face as Control).size = SMALL
	face.apply_viewport_size(SMALL)
	await process_frame
	var words: Array[String] = []
	while words.size() < LONG_CHARS / 6:
		words.append("sundered")
	var long_text := "Entered: " + " ".join(words)
	_fire(face, long_text, "long:0")
	await process_frame
	await process_frame
	await create_timer(0.6).timeout
	_check(int(face.call("visible_count")) >= 1,
		"800x450: a %d-character message still reaches the player (%d cards, %d queued)"
			% [long_text.length(), int(face.call("visible_count")), int(face.call("queued_count"))])
	var cards := _cards(face)
	_check(cards.size() >= 1, "the long message built a card (%d)" % cards.size())
	var outside := 0
	var full_text_kept := 0
	for card in cards:
		var rect: Rect2 = card.get_global_rect()
		if not Rect2(Vector2.ZERO, SMALL).encloses(rect):
			outside += 1
		for label in card.find_children("*", "Label", true, false):
			if (label as Label).tooltip_text == long_text:
				full_text_kept += 1
	_check(outside == 0, "the long message's card is inside the window (%d off, cards %s)"
		% [outside, cards.map(func(c): return c.get_global_rect())])
	_check(full_text_kept >= 1, "the full sentence survives in the card's tooltip (%d)" % full_text_kept)
	world.queue_free()
	await process_frame
