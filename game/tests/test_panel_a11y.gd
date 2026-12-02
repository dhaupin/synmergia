## test_panel_a11y - the panel layer is where a blind player does their business.
##
## A11yService._action_label resolves a control's announced label as
## accessibility_name -> Button.text -> LineEdit placeholder -> ctrl.name, and
## _is_actionable admits every BaseButton/Slider. So a glyph ("X", "-", "+") or
## a node name ("ColorPicker") becomes the label by default.
##
## A survey of 26 panel surfaces found 37 such controls. The bulk was one
## shape: every UIPanel close button announced "X" (20 panels), because the X
## is a glyph and nothing named it. The rest were per-panel glyph steppers and
## an unnamed colour picker.
##
## This gate instantiates each surface and rejects a label that is a single
## glyph or the node's own name. The floor (>= 100 controls) keeps a run that
## silently instantiates nothing from reading as green.
##
## Run: cd game && godot --headless --path . --script res://tests/test_panel_a11y.gd
extends SceneTree

const PANELS := [
	"res://ui/components/inventory_ui.gd",
	"res://ui/components/quest_ui.gd",
	"res://ui/components/character_panel.gd",
	"res://ui/components/combat_log.gd",
	"res://ui/components/world_map.gd",
	"res://ui/components/dialog_ui.gd",
	"res://ui/components/bank_ui.gd",
	"res://ui/components/shop_ui.gd",
	"res://ui/components/blacksmith_ui.gd",
	"res://ui/components/mount_ui.gd",
	"res://ui/components/title_ui.gd",
	"res://ui/components/sky_almanac_ui.gd",
	"res://ui/components/chronicle_ui.gd",
	"res://ui/components/workbench_ui.gd",
	"res://ui/components/waypoint_ui.gd",
	"res://ui/components/party_frames.gd",
	"res://ui/components/target_frame.gd",
	"res://ui/components/agent_roster_ui.gd",
	"res://ui/components/premium_shop_ui.gd",
	"res://ui/components/container_ui.gd",
	"res://ui/components/lobby_ui.gd",
	"res://ui/components/skill_academy_ui.gd",
	"res://ui/components/ferry_dock_ui.gd",
	"res://ui/components/channel_settings_ui.gd",
	"res://ui/components/ignore_book_ui.gd",
	"res://ui/components/follow_manager.gd",
]

const MIN_CONTROLS := 100

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("panel_a11y: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	var tail := ("  (" + detail + ")") if detail != "" else ""
	if cond:
		_pass += 1
		print("PASS: %s%s" % [what, tail])
	else:
		_fail += 1
		print("FAIL: %s%s" % [what, tail])


func _run() -> void:
	# The matcher must reject each silent shape before its verdict is trusted.
	_check(_bad_label("X", "CloseButton"), "a single glyph is not a name")
	_check(_bad_label("ColorPicker", "ColorPicker"), "the node name is not a name")
	_check(_bad_label("", "Minus"), "an empty label is not a name")
	_check(not _bad_label("Zoom out", "Button"), "real words are a name")

	var total := 0
	var offenders: Array[String] = []
	for path in PANELS:
		var script = load(path)
		if script == null:
			offenders.append("%s (script did not load)" % path.get_file())
			continue
		var node = script.new()
		if node == null:
			offenders.append("%s (script did not instantiate)" % path.get_file())
			continue
		root.add_child(node)
		await process_frame
		await process_frame
		var acc := {"found": 0, "bad": []}
		_collect(node, acc)
		total += int(acc["found"])
		for entry in acc["bad"]:
			offenders.append("%s: %s" % [path.get_file(), entry])
		node.queue_free()
		await process_frame

	_check(total >= MIN_CONTROLS, "the survey instantiates real panel controls", str(total))
	_check(offenders.is_empty(), "no panel control announces a glyph or its node name",
			", ".join(offenders.slice(0, 8)))


func _bad_label(label: String, node_name: String) -> bool:
	var trimmed := label.strip_edges()
	return trimmed.length() <= 2 or trimmed == node_name or trimmed.begins_with("@")


func _collect(node: Node, acc: Dictionary) -> void:
	for child in node.get_children():
		if child is BaseButton or child is Slider:
			acc["found"] = int(acc["found"]) + 1
			var label := String(child.get("accessibility_name"))
			if label == "" and child is BaseButton:
				label = (child as BaseButton).text
			if label.strip_edges() == "":
				label = String(child.name)
			if _bad_label(label, String(child.name)):
				var bad: Array = acc["bad"]
				bad.append("%s=%s" % [child.name, label.strip_edges()])
		_collect(child, acc)
