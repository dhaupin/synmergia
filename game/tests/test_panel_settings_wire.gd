## test_panel_settings_wire - a settings toggle reaches the panel it names.
##
## Two doors were dead, and both had the same shape: a method that existed,
## took the call, and did nothing.
##
## 1. FIVE PANELS SWALLOWED THE ACCESSIBILITY CALL. `guild_ui`, `party_ui`,
##    `friends_list`, `skill_academy_ui` and `shop_ui` each declared
##    `update_accessibility_settings(high_contrast, text_scale, reduce_motion)`
##    with a body of `pass`. That OVERRIDES `UIPanel`'s body, which sets the
##    three flags and calls `_apply_visual_settings()`. The override threw all
##    three away, so a player who turned high contrast on or moved the text
##    scale slider saw those five screens unchanged -- while the manager's own
##    broadcast law counted them as told (they DO have the method).
##
## 2. AN UNREGISTERED PANEL ID WAS SILENT. `_get_panel` answers null for an id
##    the manager does not build -- `reforge`, `enchant` and `tavern` are NPC
##    menu legs in exactly that state today -- and both `_toggle_menu_internal`
##    and `_open_menu_internal` returned on null without a word. A key or a row
##    bound to nothing must refuse by name, through the same funnel the banker
##    and service gates already use.
##
## The manager's `_setup_accessibility()` was also a `pass` loop (no `Control`
## branch body) that ran BEFORE `_initialize_panels()`, so it could not have
## applied anything even if it tried. It was deleted; the one broadcast law
## (`broadcast_accessibility`) is graded here on the live HUD's manager.
##
## Run: godot --headless --path . --script res://tests/test_panel_settings_wire.gd
## Exit 0 = every leg passed; a failed leg prints FAIL and exits 1.
extends SceneTree

## The five surfaces that swallowed the call. Panel paths, not class names:
## each is a UIPanel subclass, so the inherited body is the law under test.
const SWALLOWING_PANELS := [
	"res://ui/social/guild_ui.gd",
	"res://ui/social/party_ui.gd",
	"res://ui/social/friends_list.gd",
	"res://ui/components/skill_academy_ui.gd",
	"res://ui/components/shop_ui.gd",
]

## An id MenuManager does not build, taken from a real caller
## (`core/entities/npc_entity.gd` asks for it from an NPC service offering).
const UNREGISTERED_ID := "reforge"

var _pass: int = 0
var _fail: int = 0
var _notified: Array = []
var _mm: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("panel_settings_wire: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> bool:
	if cond:
		_pass += 1
		print("PASS: %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	return cond


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _on_notification(_entity_id: String, notification: Dictionary) -> void:
	_notified.append(notification)


func _run() -> void:
	await _leg_panels_take_the_settings()
	await _stage_manager()
	# AWAITED, not fired and forgotten: the leg yields on frames, and the next
	# leg clears the same notification buffer -- the first version raced itself
	# and read an empty list.
	await _leg_unregistered_id_is_refused()
	await _leg_registered_id_still_opens()
	await _leg_broadcast_reaches_a_panel()


## THE FIVE PANELS. Each is built the way a player's HUD builds it (script
## instance, into the tree, one frame so `_ready` ran), then told the settings.
## The law is the BASE body: the three flags take, and the visual pass really
## ran -- high contrast leaves its own meta on the panel it painted. A `pass`
## override fails both halves, which is what this leg is for.
func _leg_panels_take_the_settings() -> void:
	for path in SWALLOWING_PANELS:
		var script = load(path)
		if not _check(script != null, "%s: the panel script loads" % path):
			continue
		var panel: Control = script.new()
		root.add_child(panel)
		await _frames(2)
		panel.update_accessibility_settings(true, 1.5, true)
		await process_frame
		var hc: bool = bool(panel.get("_high_contrast"))
		var scale: float = float(panel.get("_text_scale"))
		var rm: bool = bool(panel.get("_reduce_motion"))
		_check(hc and is_equal_approx(scale, 1.5) and rm,
			"%s: the three settings reach the panel (high contrast, scale, reduce motion)" % path,
			"hc=%s scale=%.2f rm=%s" % [str(hc), scale, str(rm)])
		var box: Node = panel.get_node_or_null("Panel")
		_check(box != null and box.has_meta("hc_style"),
			"%s: the inherited visual pass really painted the panel" % path,
			"panel_node=%s meta=%s" % [str(box != null),
				str(box.has_meta("hc_style") if box != null else false)])
		panel.update_accessibility_settings(false, 1.0, false)
		await process_frame
		var off: bool = not bool(panel.get("_high_contrast"))
		var back: bool = is_equal_approx(float(panel.get("_text_scale")), 1.0)
		_check(off and back,
			"%s: turning them off reaches the panel too (the door is live both ways)" % path,
			"hc=%s scale=%.2f" % [str(panel.get("_high_contrast")), float(panel.get("_text_scale"))])
		panel.queue_free()
		await _frames(2)


## The manager a player has: the HUD's own, so the registry, the stack and the
## notification door are the shipped ones.
func _stage_manager() -> void:
	var hud: Node = load("res://ui/hud/hud_layer.tscn").instantiate()
	root.add_child(hud)
	await _frames(4)
	_mm = hud.get_node_or_null("MenuManager")
	_check(_mm != null, "the HUD carries a MenuManager")
	var ns := root.get_node_or_null("NotificationService")
	# BOTH EDGES OF THE ONE DOOR. `notify()` takes the per-player path when a
	# local player id resolves and the broadcast path otherwise, and the two
	# edges are `notification_sent` and `notification_received`. This lane
	# grades the SENTENCE, not which edge carried it, so it listens to both.
	if ns != null and ns.has_signal("notification_sent"):
		ns.notification_sent.connect(_on_notification)
	if ns != null and ns.has_signal("notification_received"):
		ns.notification_received.connect(_on_notification)


## THE SILENT ID. A press bound to an id the manager never builds must say so,
## name it, and change no panel state.
func _leg_unregistered_id_is_refused() -> void:
	if _mm == null:
		return
	_check(_mm._get_panel(UNREGISTERED_ID) == null,
		"the test id really is unregistered (the law needs a null panel)",
		UNREGISTERED_ID)
	var open_before: Array = _mm.get_open_panels().duplicate()
	_notified.clear()
	_mm.toggle_menu(UNREGISTERED_ID)
	await _frames(2)
	_mm.open_menu(UNREGISTERED_ID)
	await _frames(2)
	var said := ""
	for row in _notified:
		if str(row).contains(UNREGISTERED_ID):
			said = str(row)
			break
	_check(said != "", "a press on an unregistered id REFUSES BY NAME", said)
	_check(_mm.get_open_panels() == open_before,
		"the refused id opens nothing", str(_mm.get_open_panels()))


## The control: a registered id still opens, and says nothing about a refusal.
func _leg_registered_id_still_opens() -> void:
	if _mm == null:
		return
	_notified.clear()
	_mm.open_menu("settings")
	await _frames(2)
	_check(_mm.get_open_panels().has("settings"), "a registered id still opens",
		str(_mm.get_open_panels()))
	var complained := false
	for row in _notified:
		if str(row).contains("No panel named"):
			complained = true
	_check(not complained, "a registered id draws no refusal", str(_notified))
	_mm.close_menu("settings")
	await _frames(2)


## THE BROADCAST LAW, measured on the manager the player has: one call names
## how many children took it, and one of them really changed its scale.
func _leg_broadcast_reaches_a_panel() -> void:
	if _mm == null:
		return
	var told: int = _mm.broadcast_accessibility(_mm, 1.25)
	await _frames(2)
	var reached := 0
	var sample := ""
	for id in ["settings", "inventory", "quests", "character"]:
		var panel: Control = _mm.get_panel_node(id)
		if panel == null:
			continue
		var scale := float(panel.get("_text_scale"))
		if is_equal_approx(scale, 1.25):
			reached += 1
			sample = "%s scale=%.2f" % [id, scale]
	_check(told > 0, "the manager's broadcast tells its children (a non-zero count)",
		str(told))
	_check(reached > 0, "a panel under the manager really took the broadcast scale",
		sample)
	_mm.broadcast_accessibility(_mm, 1.0)
