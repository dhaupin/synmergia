## test_world_hud_a11y - the in-world HUD is the layer a blind player lives in.
##
## A11yService._action_label resolves a control's announced label as
## accessibility_name -> Button.text -> LineEdit placeholder -> ctrl.name, and
## _is_actionable admits every BaseButton/Slider. So a glyph ("P", "=", "M") or
## a node name ("ZoomSlider", "avatar_button") becomes the label by default.
## The world HUD was built that way: 22 of 37 controls announced a glyph, a
## node name, or nothing (#140).
##
## This gate asks the SERVICE for both halves -- A11yService._action_label and
## A11yService._is_actionable -- so there is one owner of that rule and the
## gate cannot pass while the service disagrees with it (#171). It then rejects
## a label that is a single glyph or the node's own name.
##
## Run: cd game && godot --headless --path . --script res://tests/test_world_hud_a11y.gd
extends SceneTree

# load(), not preload(): the components read autoload identifiers
# (PlayerManager, GameManager), which only resolve once the tree is up.
const MINIMAP_PATH := "res://ui/components/minimap.gd"
const MENU_BAR_PATH := "res://ui/components/main_menu_bar.gd"
const BUFF_BAR_PATH := "res://ui/components/buff_bar.gd"
const CHAT_PATH := "res://ui/components/chat_ui.gd"

var _pass := 0
var _fail := 0
# The autoload is resolved by path, not by identifier: a SceneTree script
# compiles before autoload identifiers exist, so `A11yService.x` here is a
# compile error in a headless --script run.
var _a11y: Node = null

func _initialize() -> void:
	await process_frame
	_check(_a11y_service() != null, "A11yService autoload is up (the label oracle)")
	await _run()
	await _test_accessibility_propagation()
	print("world_hud_a11y: %d passed, %d failed" % [_pass, _fail])
	# A run that asserts nothing proves nothing: a compile failure must not
	# read as a green gate.
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)

func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)

## A label is announced well when it is not a lone glyph and not the node's
## internal name leaking through the fallback. The label itself is the
## service's: A11yService._action_label is the one owner of that resolution
## (this test carried a copy of it until #171).
func _is_speakable(ctrl: Control, label: String) -> bool:
	var n := label.strip_edges()
	if n == "":
		return false
	if n == String(ctrl.name):
		return false
	# A single character (P, =, *, $, M) is a keyboard hint, not a name.
	if n.length() < 2:
		return false
	return true

func _a11y_service() -> Node:
	if _a11y == null or not is_instance_valid(_a11y):
		_a11y = root.get_node_or_null("A11yService")
	return _a11y

## The service's own resolution, never a copy of it. With no service the label
## comes back empty and nothing is actionable, so the gate FAILS loudly instead
## of quietly passing on a rule this file made up.
func _action_label(ctrl: Control) -> String:
	var svc := _a11y_service()
	return "" if svc == null else String(svc._action_label(ctrl))

func _is_actionable(ctrl: Control) -> bool:
	var svc := _a11y_service()
	return false if svc == null else bool(svc._is_actionable(ctrl))

## Which controls are announced is the service's call, not this test's: the
## same A11yService._is_actionable the snapshot uses decides. A copy of that
## rule lived here until #171, so the gate could pass while the service
## disagreed with it.
func _actionable_under(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child is Control and _is_actionable(child as Control):
			out.append(child)
		out.append_array(_actionable_under(child))
	return out

func _audit(label: String, root_node: Node) -> void:
	var controls := _actionable_under(root_node)
	_check(controls.size() > 0, "%s exposes actionable controls (%d)" % [label, controls.size()])
	var bad: Array = []
	for c in controls:
		var ctrl := c as Control
		var text := _action_label(ctrl)
		if not _is_speakable(ctrl, text):
			bad.append("%s -> '%s'" % [String(ctrl.name), text])
	for b in bad:
		print("   unnamed: %s" % b)
	_check(bad.size() == 0, "%s: every control announces real words (%d unnamed)" % [label, bad.size()])

func _spawn(path: String) -> Node:
	var script = load(path)
	if script == null:
		return null
	var node = script.new()
	root.add_child(node)
	await process_frame
	await process_frame
	return node

## THE BROADCAST: text scale, high contrast and reduce motion reach the
## widgets, and the widgets are told all three.
##
## Every implementer declares
## update_accessibility_settings(high_contrast, text_scale, reduce_motion),
## but three of the five call sites used to pass NOTHING -- a runtime "too
## few arguments" error -- so a settings toggle reached no panel at all. The
## legs below record what a REAL UIPanel was told, so restoring a zero-arg
## call cannot pass: the call throws and the panel keeps its old trio. The
## handler leg walks MenuManager's own built panels, not the static alone.
func _test_accessibility_propagation() -> void:
	var mm_script = load("res://ui/components/menu_manager.gd")
	_check(mm_script != null, "menu_manager.gd loads")
	var panel_script = load("res://ui/components/ui_panel.gd")
	_check(panel_script != null, "ui_panel.gd loads")
	var pc = root.get_node_or_null("PlayerConfig")
	_check(pc != null, "PlayerConfig autoload present for the broadcast")
	if mm_script == null or panel_script == null or pc == null:
		return
	var was_hc: bool = bool(pc.get_account_setting("high_contrast", false))
	var was_rm: bool = bool(pc.get_account_setting("reduce_motion", false))

	# A real panel is the recorder: UIPanel stores exactly the trio it is told.
	var host := Node.new()
	host.name = "BroadcastHost"
	root.add_child(host)
	var panel = panel_script.new()
	panel.name = "Recorder"
	host.add_child(panel)
	await process_frame
	_check(absf(float(panel.get("_text_scale")) - 1.0) < 0.001,
		"a fresh panel starts at scale 1.0 (%.2f)" % float(panel.get("_text_scale")))
	_check(not bool(panel.get("_high_contrast")), "a fresh panel starts without high contrast")

	pc.set_account_setting("high_contrast", true, false)
	pc.set_account_setting("reduce_motion", true, false)
	var told: int = mm_script.broadcast_accessibility(host, 1.35)
	_check(told == 1, "the broadcast reached the panel (%d child took it)" % told)
	_check(absf(float(panel.get("_text_scale")) - 1.35) < 0.001,
		"the panel took the text scale (%.2f)" % float(panel.get("_text_scale")))
	_check(bool(panel.get("_high_contrast")), "the panel took high contrast")
	_check(bool(panel.get("_reduce_motion")), "the panel took reduce motion")

	# The other direction: both off, and the scale signal carries no value, so
	# the trio must come from the saved settings rather than a stale argument.
	pc.set_account_setting("high_contrast", false, false)
	pc.set_account_setting("reduce_motion", false, false)
	pc.set_account_setting("ui_text_scale", 1.2, false)
	mm_script.broadcast_accessibility(host)
	var saved_scale: float = float(load("res://ui/components/ui_styles.gd").get_text_scale())
	_check(absf(float(panel.get("_text_scale")) - saved_scale) < 0.001,
		"a scale-less broadcast reads the saved scale (%.2f)" % saved_scale)
	_check(not bool(panel.get("_high_contrast")), "turning high contrast off reaches the panel")
	_check(not bool(panel.get("_reduce_motion")), "turning reduce motion off reaches the panel")
	panel.queue_free()
	host.queue_free()
	await process_frame

	# The handler leg: MenuManager's own signal handler must walk its panels.
	var mm = mm_script.new()
	mm.name = "MenuManagerProbe"
	root.add_child(mm)
	await process_frame
	await process_frame
	var carriers := 0
	for child in mm.get_children():
		if child.has_method("update_accessibility_settings"):
			carriers += 1
	_check(carriers > 0, "the manager built panels that take the settings (%d)" % carriers)
	pc.set_account_setting("high_contrast", true, false)
	mm._on_high_contrast_changed(true)
	var reached := 0
	for child in mm.get_children():
		if not child.has_method("update_accessibility_settings"):
			continue
		if "_high_contrast" in child and bool(child.get("_high_contrast")):
			reached += 1
	_check(reached > 0, "high contrast reached the manager's panels through its handler (%d of %d)" % [reached, carriers])
	mm.queue_free()
	await process_frame

	pc.set_account_setting("high_contrast", was_hc, false)
	pc.set_account_setting("reduce_motion", was_rm, false)
	pc.set_account_setting("ui_text_scale", 1.0, false)

func _run() -> void:
	# --- the service's own walk must agree with the audit ---
	var svc = load("res://core/services/a11y_service.gd")
	_check(svc != null, "a11y_service.gd loads")

	# --- minimap: 11 layer glyphs + "M" + "ZoomSlider" ---
	var minimap := await _spawn(MINIMAP_PATH)
	_check(minimap != null, "minimap.gd loads")
	if minimap != null:
		_audit("Minimap", minimap)
		var toggles := minimap.get_node_or_null("Panel/MapContainer/LayerToggles")
		_check(toggles != null, "Minimap exposes its layer toggle row")
		if toggles != null:
			var named := 0
			var total := 0
			for child in toggles.get_children():
				if child is Button:
					total += 1
					if _is_speakable(child as Control, _action_label(child as Control)):
						named += 1
			_check(total >= 11, "layer row holds the toggles + map button (%d)" % total)
			_check(named == total, "every minimap toggle is named (%d/%d)" % [named, total])
		minimap.queue_free()
		await process_frame

	# --- main menu bar: "=", "*", avatar_button ---
	var bar := await _spawn(MENU_BAR_PATH)
	_check(bar != null, "main_menu_bar.gd loads")
	if bar != null:
		_audit("MainMenuBar", bar)
		bar.queue_free()
		await process_frame

	# --- buff bar: "Mine" / "All" ---
	var buffs := await _spawn(BUFF_BAR_PATH)
	_check(buffs != null, "buff_bar.gd loads")
	if buffs != null:
		_audit("BuffBar", buffs)
		buffs.queue_free()
		await process_frame

	# --- chat: the selector and the "Say" tab are different jobs ---
	var chat := await _spawn(CHAT_PATH)
	_check(chat != null, "chat_ui.gd loads")
	if chat != null:
		_audit("ChatUI", chat)
		chat.queue_free()
		await process_frame

	# --- the rule itself: a glyph and a node name are both rejected ---
	var glyph := Button.new()
	glyph.name = "Toggle_party"
	glyph.text = "P"
	root.add_child(glyph)
	_check(not _is_speakable(glyph, "P"), "a single glyph is not a name")
	glyph.text = ""
	_check(not _is_speakable(glyph, _action_label(glyph)), "the node name is not a name")
	_check(not _is_speakable(glyph, ""), "an empty label is not a name")
	glyph.text = "Party Members"
	_check(_is_speakable(glyph, _action_label(glyph)), "real words are a name")
	glyph.queue_free()
	await process_frame
