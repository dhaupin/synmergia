## test_pane_fallbacks.gd - a pane with no content must say so, never invent it.
##
## Three panes had a fallback that a player reads as content:
##
##   A. DIALOGUE. `DialogUI.show_dialog`'s no-service branch called
##      `_show_node(0)`, which painted `Hello, traveler!` and built two invented
##      replies ("What do you have for me?", "I need to go."). A player, and a
##      screen reader, read words no NPC ever said. The demo tree is deleted;
##      `_show_unavailable(why)` names the failure and offers nothing.
##   B. WORLD MAP. A failed bake installs a flat 32x32 fill and says
##      `Chart unavailable: ...` for FOUR seconds, then hides the label. A flat
##      blue square looks exactly like open sea, so after four seconds the pane
##      was a lie. The label now stays while the map is not a map.
##   C. FOLLOW. The direction cue was drawn and never named, so a screen reader
##      could not say which way the leader stood. The cue row now carries the
##      same words as its text.
##
## Run: godot --headless --path game --script res://tests/test_pane_fallbacks.gd
extends SceneTree

## The sentence the no-service path must speak. Graded on the WORDS a player
## reads, not on a method name, so a reworded lie fails this gate.
const NO_SERVICE := "Dialogue is unavailable: no dialogue service is running."

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("pane_fallbacks: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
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


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _probe_body(body_name: String) -> Node3D:
	var script := GDScript.new()
	script.source_code = "extends Node3D\nvar entity_id: String = \"\"\nvar display_name: String = \"\"\nvar entity_type: int = 0\n"
	script.reload()
	var body := Node3D.new()
	body.set_script(script)
	body.set("display_name", body_name)
	return body


func _run() -> void:
	await _dialogue()
	await _world_map()
	await _follow_cue()


## --- A. the dialogue pane ------------------------------------------------
func _dialogue() -> void:
	var script: GDScript = load("res://ui/components/dialog_ui.gd")
	if script == null:
		_check(false, "the dialogue pane loads")
		return
	var ui = script.new()
	root.add_child(ui)
	await _frames(2)

	# The fabricated tree must be GONE from the class, not merely unused: a
	# dead demo path is a lie waiting for the next caller.
	# COMMENTS may talk about the old lie (they explain it); CODE may not paint
	# it. The law is graded on the code lines, so the explanation stays honest.
	var fabricated_in_code := false
	for line in str((script as Script).source_code).split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		if line.contains("Hello, traveler!"):
			fabricated_in_code = true
	_check(not fabricated_in_code,
		"no fabricated 'Hello, traveler!' line is painted by the dialogue pane's code")
	_check(not ui.has_method("_show_node"),
		"the demo node painter is deleted (it is what invented the line)")
	_check(ui.has_method("_show_unavailable"),
		"the honest no-service painter exists")

	if not ui.has_method("_show_unavailable"):
		return
	ui.call("_show_unavailable", NO_SERVICE)
	await _frames(2)
	var shown: String = str(ui._text_rich_label.get_parsed_text())
	var speaker: String = str(ui._speaker_label.text)
	var choices: int = ui._choice_buttons.get_child_count()
	_check(shown.contains("Dialogue is unavailable"),
		"the pane names the failure a player reads (got '%s')" % shown)
	_check(not shown.contains("Hello, traveler"),
		"the pane paints no invented greeting")
	_check(choices == 0,
		"the pane offers no invented reply (got %d buttons)" % choices)
	_check(speaker == "Dialogue",
		"the speaker is named 'Dialogue', not a fake NPC (got '%s')" % speaker)
	_check(not bool(ui._continue_btn.visible),
		"a pane with nothing to advance offers no Continue button")

	# The other honest refusal: an id the service cannot load is refused BY
	# NAME, and it also paints nothing invented.
	ui.show_dialog("npc_village_elder", "no_such_dialogue_id_at_all")
	await _frames(2)
	var refused: String = str(ui._text_rich_label.get_parsed_text())
	_check(not refused.contains("Hello, traveler"),
		"an unknown dialogue id paints no invented greeting")
	ui.queue_free()
	await _frames(1)


## --- B. the world map placeholder ---------------------------------------
func _world_map() -> void:
	var script: GDScript = load("res://ui/components/world_map.gd")
	if script == null:
		_check(false, "the world map pane loads")
		return
	var wm = script.new()
	root.add_child(wm)
	await _frames(2)
	var label: Label = wm.get("_chart_label")
	_check(label != null, "the map pane builds its chart status label")

	# A failed bake: the fill is a placeholder and the label must say so.
	wm.call("_install_fallback")
	await _frames(2)
	_check(label != null and label.visible and str(label.text).contains("unavailable"),
		"a failed bake says the chart is unavailable (got '%s')" % (str(label.text) if label != null else "<null>"))
	var tex = wm.get("_canvas_texture")
	_check(tex != null and int(tex.get_width()) == 32,
		"the failed bake leaves the flat 32x32 placeholder")

	# THE DEFECT: the label hid after 4 s and left a flat square that reads as
	# open sea. Wait past the old timer and read it again.
	var waited := 0.0
	while waited < 4.6:
		await create_timer(0.2).timeout
		waited += 0.2
	_check(label != null and label.visible,
		"the warning is STILL up 4.6 s later (it used to hide after 4 s)")

	# A real chart replaces the placeholder and says it is ready.
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.5, 0.2))
	wm.call("_install_chart", img)
	await _frames(2)
	var chart_tex = wm.get("_canvas_texture")
	_check(chart_tex != null and int(chart_tex.get_width()) == 64,
		"a finished chart replaces the placeholder (width %s)" % (str(chart_tex.get_width()) if chart_tex != null else "<null>"))
	_check(label != null and not str(label.text).contains("unavailable"),
		"a chart that arrives after a failed bake no longer says it is unavailable (got '%s')" % (str(label.text) if label != null else "<null>"))
	wm.queue_free()
	await _frames(1)


## --- C. the follow cue's spoken name ------------------------------------
func _follow_cue() -> void:
	var script: GDScript = load("res://ui/components/follow_manager.gd")
	var pm := root.get_node_or_null("PlayerManager")
	if script == null or pm == null:
		_check(false, "the follow strip and PlayerManager are live")
		return
	var me := _probe_body("Probe Follower")
	root.add_child(me)
	me.global_position = Vector3.ZERO
	var prev = pm.get("local_player")
	pm.set("local_player", me)
	var strip: Control = script.new()
	root.add_child(strip)
	await _frames(2)
	var cue: Label = strip.get("cue_label")
	_check(cue != null, "the strip builds its cue row")

	# North is -X in the tangent frame under +Y (Spherical's own law, the one
	# test_follow_cue pins), so a leader at -X reads N.
	strip.call("_paint_cue", Vector3(-10, 0, 0))
	await process_frame
	var name_n: String = str(cue.get("accessibility_name")) if cue != null else ""
	_check(cue != null and str(cue.text) == "Direction: N, 10 m",
		"the cue paints the bearing and the gap (got '%s')" % (str(cue.text) if cue != null else "<null>"))
	_check(name_n.contains("N") and name_n.contains("10 m"),
		"the cue is NAMED with the same bearing and gap a screen reader reads (got '%s')" % name_n)
	_check(not name_n.contains("Direction:"),
		"the name is words, not the raw row text (got '%s')" % name_n)

	strip.call("_paint_cue", Vector3(8.485281, 0, 8.485281))
	await process_frame
	var name_se: String = str(cue.get("accessibility_name")) if cue != null else ""
	_check(name_se != name_n and name_se.contains("SE") and name_se.contains("12 m"),
		"a moved leader renames the cue (got '%s')" % name_se)
	pm.set("local_player", prev)
	strip.queue_free()
	me.queue_free()
	await _frames(1)
