## test_touch_hud_gate - the touch HUD is built only where it can be used.
##
## The defect this pins (real pixels, 2026-12-08): an 800x450 desktop window
## with a mouse and a keyboard drew ELEVEN touch buttons plus the joystick over
## the world and over the character panel, and `observe().rows` listed every one
## of them. The cause was not the layout: the authored account default for
## `touch_controls` is TRUE, so `_on_gameplay_state_changed` always answered
## "yes" and the platform question was never asked.
##
## The law now: capability decides the mount (the same question
## UIStyles.get_text_scale and TooltipManager.pointer_is_mouse already ask -- a
## touchscreen AND a web/mobile OS), the preference only narrows it among
## capable devices, and SYN_TOUCH_HUD names an override whose bad values are
## refused BY NAME.
##
## Run: godot --headless --path game --script res://tests/test_touch_hud_gate.gd
extends SceneTree

const VJ := "res://ui/components/virtual_joystick.gd"
## The cluster's actions, plus the EDIT chip, plus the two editor stops (DONE,
## RESET). The counts are READ from the HUD's own `DEFAULT_BUTTONS`, not typed
## here: these were literals (10/11/13) and round 104's TARGET button made them
## wrong, so this gate failed on a correct HUD. A count that follows the data
## cannot rot.
const CLUSTER_ACTIONS := 10

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await _run()
	print("touch_hud_gate: %d passed, %d failed" % [_pass, _fail])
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


func _im() -> Node:
	return root.get_node_or_null("InputManager")


func _hud() -> Node:
	var im := _im()
	if im == null:
		return null
	return im.get("_virtual_joystick") if "_virtual_joystick" in im else null


## The walk `observe().rows` reads: the same A11yService surface, filtered to
## the touch HUD's own subtree. Counting rows rather than nodes is the point --
## a blind agent sees what a screen reader sees.
func _touch_rows() -> int:
	var a11y := root.get_node_or_null("A11yService")
	if a11y == null or not a11y.has_method("surface_rows"):
		return -1
	var n := 0
	for row in a11y.surface_rows():
		var id := String(row.get("id", ""))
		if id.contains("InputManager/") or id.contains("CanvasLayer"):
			n += 1
	return n


func _run() -> void:
	var script = load(VJ)
	_check(script != null, "the touch HUD script loads")
	if script == null:
		return

	# -- the recorded `--script` error: a walk with no tree ------------------
	# Round 33 saw `Invalid access to property or key 'root'` once per script
	# run: surface_rows() asked get_tree().root before the SceneTree had seated
	# its root, and the null dereference printed an engine error too. A service
	# outside a tree now answers no rows AND names why, so an empty answer is
	# never mistaken for an empty screen.
	var A11yScript = load("res://core/services/a11y_service.gd")
	_check(A11yScript != null, "the a11y service script loads in script mode")
	if A11yScript != null:
		var orphan = A11yScript.new()
		var orphan_rows: Array = orphan.surface_rows()
		_check(orphan_rows.is_empty(), "a service outside a tree answers no rows (%d)" % orphan_rows.size())
		var orphan_reason := String(orphan.root_refusal())
		_check(orphan_reason.contains("no scene tree"),
			"and names the reason ('%s')" % orphan_reason)
		orphan.free()
	var im := _im()
	_check(im != null, "InputManager autoload is live")
	if im == null:
		return

	# -- the override's parse, read through the gate itself -------------------
	# The autoload script cannot be preloaded from script mode (it names the
	# GameLog autoload), so the parse is proved through the public gate.
	OS.set_environment("SYN_TOUCH_HUD", "")
	_check(int(im.touch_hud_gate().get("override", 99)) == -1, "unset means 'the capability decides' (-1)")
	OS.set_environment("SYN_TOUCH_HUD", "1")
	_check(int(im.touch_hud_gate().get("override", 99)) == 1, "'1' forces the mount")
	_check(bool(im.should_mount_touch_hud()), "'1' answers the mount question with yes")
	OS.set_environment("SYN_TOUCH_HUD", "0")
	_check(int(im.touch_hud_gate().get("override", 99)) == 0, "'0' refuses the mount")
	_check(not bool(im.should_mount_touch_hud()), "'0' answers the mount question with no")
	OS.set_environment("SYN_TOUCH_HUD", "TRUE")
	_check(int(im.touch_hud_gate().get("override", 99)) == 1, "'TRUE' reads as 1 (case-insensitive)")
	OS.set_environment("SYN_TOUCH_HUD", "maybe")
	var bad: Dictionary = im.touch_hud_gate()
	_check(int(bad.get("override", 99)) == -2, "'maybe' is refused by name (-2), not read as either")
	_check(String(bad.get("reason", "")).contains("not 1|0"),
		"the refusal names the bad value ('%s')" % bad.get("reason"))
	OS.set_environment("SYN_TOUCH_HUD", "")

	# -- the boot answer on this host ---------------------------------------
	var gate: Dictionary = im.touch_hud_gate()
	_check(gate.has("capable") and gate.has("override") and gate.has("mounted") and gate.has("reason"),
		"the gate reports capable/override/mounted/reason")
	var override := int(gate.get("override", -1))
	if override == -1:
		_check(bool(gate.get("mounted")) == bool(gate.get("capable")),
			"no override: mounting follows capability (mounted=%s capable=%s)" % [gate.get("mounted"), gate.get("capable")])
		if not bool(gate.get("capable")):
			_check(_hud() == null, "not touch-capable: the HUD was never built")
			# The walk needs a LIVE tree: at _initialize the autoloads are
			# children of a root the SceneTree has not seated yet, so the walk
			# refuses by name. Wait for the first frames, then the 0-row answer
			# is a measurement instead of a walk that could not run.
			await process_frame
			await process_frame
			var rows := _touch_rows()
			_check(rows == 0, "not touch-capable: observe().rows lists no touch controls (%d)" % rows)
			var a11y := root.get_node_or_null("A11yService")
			var walk_reason := String(a11y.root_refusal()) if a11y != null else "no A11yService"
			_check(a11y != null and walk_reason.is_empty(),
				"the walk ran on a live tree (refusal '%s')" % walk_reason)
			_check(not String(gate.get("reason", "")).is_empty(), "the gate names its reason ('%s')" % gate.get("reason"))
	else:
		_check(bool(gate.get("mounted")) == (override == 1),
			"an override decided the mount (%d)" % override)

	# -- the opt-in builds it, all eleven buttons, with spoken names --------
	im.set_touch_ui_visible(true)
	await process_frame
	await process_frame
	var hud := _hud()
	_check(hud != null, "set_touch_ui_visible(true) builds the HUD on demand")
	if hud == null:
		return
	var buttons: Dictionary = hud.get("_buttons")
	var authored := int(hud.get_script().get_script_constant_map()["DEFAULT_BUTTONS"].size())
	_check(authored >= CLUSTER_ACTIONS,
		"the authored cluster still carries at least %d actions (%d)" % [CLUSTER_ACTIONS, authored])
	_check(buttons.size() == authored + 1,
		"the HUD carries %d buttons: %d cluster + EDIT (%d)" % [authored + 1, authored, buttons.size()])
	var drawn: Array = hud.find_children("*", "Button", true, false)
	_check(drawn.size() == authored + 3,
		"the HUD draws %d buttons: %d + DONE + RESET (%d)" % [authored + 3, authored + 1, drawn.size()])
	var unnamed := 0
	for b in drawn:
		var spoken = (b as Button).get("accessibility_name")
		if spoken == null or String(spoken).strip_edges().length() < 2:
			unnamed += 1
	_check(unnamed == 0, "every drawn touch button has a spoken name (%d unnamed)" % unnamed)
	# Visibility belongs to the gameplay gate, not to this script run (a bare
	# --script boot is never PLAYING), so the rows leg shows the HUD through its
	# own API and then reads what a screen reader would.
	hud.show_joystick()
	await process_frame
	await process_frame
	_check(bool(hud.visible), "show_joystick makes it visible")
	var rows_on := _touch_rows()
	_check(rows_on >= CLUSTER_ACTIONS,
		"a visible touch HUD is listed in observe().rows (%d rows, need >= %d)" % [rows_on, CLUSTER_ACTIONS])
	_check(bool(im.touch_hud_gate().get("visible", false)), "the gate reports it visible")

	# -- turning it off removes it from the reader's tree -------------------
	im.set_touch_ui_visible(false)
	await process_frame
	await process_frame
	_check(hud != null and not bool(hud.visible), "set_touch_ui_visible(false) hides it")
	var rows_off := _touch_rows()
	_check(rows_off == 0, "a hidden touch HUD lists no rows (%d)" % rows_off)
	_check(not bool(im.touch_hud_gate().get("visible", true)), "the gate reports it hidden")
