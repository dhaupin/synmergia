## test_follow_cue -- a follower can see WHICH WAY the leader stands.
##
## `FollowManager._on_target_moved` used to be a `pass` under a "Could add
## visual indicator here" comment, so the strip named who you followed and how
## far away they were, and never which direction: a player walking after a
## leader steered blind. The strip now paints a cue from the follower body to
## the leader -- the compass point and the whole-metre gap -- through the SAME
## tangent frame the compass tape and the minimap arrow read
## (`Spherical.tangent_east_north`), so the strip and the instrument cannot
## disagree about which way is north.
##
## Two more defects in the same file, graded here:
##   - the state readout fell through to `Status: Unknown` for every rung the
##     service can answer (IDLE / CATCHING_UP / DISABLED), and
##   - the row colours were five private `Color()` literals against the one
##     palette law.
##
## The frame law under up = +Y (Spherical's own): east = +Z, north = -X.
##
## Run: godot --headless --path game --script res://tests/test_follow_cue.gd
extends SceneTree

## Loaded at RUN time, not preloaded: the panel names autoloads (FollowService,
## PlayerManager) in its own source, and a preload would compile it before the
## autoloads are registered as identifiers. The live game loads it the same
## way (hud_layer.tscn instantiates it), so this test compiles it the same way.
var _fm: GDScript
var _ui: GDScript
const ME := "cue_probe_me"
const LEADER := "cue_probe_leader"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("follow_cue: %d passed, %d failed" % [_pass, _fail])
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


## A body shaped like the registry expects: an id, a name and a position.
func _probe_body(body_name: String) -> Node3D:
	var script := GDScript.new()
	script.source_code = "extends Node3D\nvar entity_id: String = \"\"\nvar display_name: String = \"\"\nvar entity_type: int = 0\n"
	script.reload()
	var body := Node3D.new()
	body.set_script(script)
	body.set("display_name", body_name)
	return body


func _run() -> void:
	_fm = load("res://ui/components/follow_manager.gd")
	_ui = load("res://ui/components/ui_styles.gd")
	if _fm == null or _ui == null:
		_check(false, "the follow strip and the palette load")
		return

	# --- 1. THE FRAME AND THE WORDS ---------------------------------------
	# Known answers on the tangent plane under +Y: east = +Z, north = -X.
	var origin := Vector3.ZERO
	_check(_fm.cue_words(origin, Vector3(-10, 0, 0)) == "N, 10 m",
		"a leader due north reads N, 10 m (got '%s')" % _fm.cue_words(origin, Vector3(-10, 0, 0)))
	_check(_fm.cue_words(origin, Vector3(0, 0, 10)) == "E, 10 m",
		"a leader due east reads E, 10 m (got '%s')" % _fm.cue_words(origin, Vector3(0, 0, 10)))
	# SE = south + east = (+X, +Z) on this frame, 12 m diagonal.
	_check(_fm.cue_words(origin, Vector3(8.485281, 0, 8.485281)) == "SE, 12 m",
		"a leader south-east reads SE, 12 m (got '%s')" % _fm.cue_words(origin, Vector3(8.485281, 0, 8.485281)))
	# NE = north + east = (-X, +Z).
	_check(_fm.cue_words(origin, Vector3(-7.071068, 0, 7.071068)) == "NE, 10 m",
		"a leader north-east reads NE, 10 m (got '%s')" % _fm.cue_words(origin, Vector3(-7.071068, 0, 7.071068)))
	_check(_fm.cue_words(origin, Vector3(0, 0, -10)) == "W, 10 m",
		"a leader due west reads W, 10 m (got '%s')" % _fm.cue_words(origin, Vector3(0, 0, -10)))
	_check(_fm.compass_point(22.4) == "N" and _fm.compass_point(22.6) == "NE",
		"the sector boundary sits at 22.5 degrees (22.4 -> %s, 22.6 -> %s)" % [
			_fm.compass_point(22.4), _fm.compass_point(22.6)])
	# A leader standing on the follower has no bearing; the cue still answers
	# something a player can read instead of an empty row.
	_check(_fm.cue_words(origin, origin) == "N, 0 m",
		"a leader at your own feet reads N, 0 m (got '%s')" % _fm.cue_words(origin, origin))

	# --- 2. THE LIVE STRIP ------------------------------------------------
	var pm := root.get_node_or_null("PlayerManager")
	var fs := root.get_node_or_null("FollowService")
	var es := root.get_node_or_null("EntityService")
	_check(pm != null and fs != null and es != null,
		"PlayerManager, FollowService and EntityService are live")
	if pm == null or fs == null or es == null:
		return
	var me := _probe_body("Probe Follower")
	var leader := _probe_body("Probe Leader")
	root.add_child(me)
	root.add_child(leader)
	leader.global_position = Vector3(-10, 0, 0)
	es.call("register_entity", me, null, ME)
	es.call("register_entity", leader, null, LEADER)
	var prev_local = pm.get("local_player")
	pm.set("local_player", me)

	# Scene-placed exactly like hud_layer.tscn: the script, no children.
	var strip: Control = _fm.new()
	root.add_child(strip)
	await _frames(2)
	var cue: Label = strip.get("cue_label")
	_check(cue != null, "the strip builds a direction cue row")

	fs._active_follows[ME] = {"target_id": LEADER, "range": 10.0, "state": 0,
		"last_target_position": Vector3.INF}
	fs.follow_started.emit(ME, LEADER)
	await _frames(2)
	_check(strip.visible and cue != null and cue.text == "Direction: N, 10 m",
		"a started follow reads the leader's bearing and gap (got '%s')" % (cue.text if cue != null else "<null>"))

	leader.global_position = Vector3(8.485281, 0, 8.485281)
	fs.follow_target_moved.emit(ME, leader.global_position)
	await process_frame
	_check(cue != null and cue.text == "Direction: SE, 12 m",
		"a moved leader repaints the cue (got '%s')" % (cue.text if cue != null else "<null>"))
	# The per-frame read must agree with the signal, not clobber it with a
	# placeholder: a leader the service can still place keeps the cue.
	await _frames(3)
	_check(cue != null and cue.text == "Direction: SE, 12 m",
		"the per-frame read keeps the cue the signal painted (got '%s')" % (cue.text if cue != null else "<null>"))

	# --- 3. EVERY STATE THE SERVICE CAN ANSWER ----------------------------
	var state_label: Label = strip.get("state_label")
	var idle: int = int(fs.FollowState.IDLE)
	var catching: int = int(fs.FollowState.CATCHING_UP)
	var disabled: int = int(fs.FollowState.DISABLED)
	_check(idle == 0 and catching == 1 and disabled == 2,
		"the service's three rungs are the ones graded (%d, %d, %d)" % [idle, catching, disabled])
	fs.follow_state_changed.emit(ME, catching, idle)
	await process_frame
	_check(state_label != null and state_label.text == "Status: Following",
		"IDLE reads 'Status: Following' (got '%s')" % (state_label.text if state_label != null else "<null>"))
	_check(state_label != null and state_label.get_theme_color("font_color") == _ui.COLORS.success,
		"IDLE is the palette's success colour")
	fs.follow_state_changed.emit(ME, idle, catching)
	await process_frame
	_check(state_label != null and state_label.text == "Status: Catching up...",
		"CATCHING_UP reads 'Status: Catching up...' (got '%s')" % (state_label.text if state_label != null else "<null>"))
	_check(state_label != null and state_label.get_theme_color("font_color") == _ui.COLORS.warning,
		"CATCHING_UP is the palette's warning colour")
	fs.follow_state_changed.emit(ME, catching, disabled)
	await process_frame
	_check(state_label != null and state_label.text == "Status: Not following"
		and not state_label.text.contains("Unknown"),
		"DISABLED is named, never 'Unknown' (got '%s')" % (state_label.text if state_label != null else "<null>"))
	# A rung this build has never met still quotes the service; it is not a
	# silent placeholder. 7 is past the enum's three entries.
	fs.follow_state_changed.emit(ME, 2, 7)
	await process_frame
	_check(state_label != null and not state_label.text.contains("Unknown")
		and state_label.text.contains("state 7"),
		"an unmatched state quotes the service's own value, never 'Unknown' (got '%s')" % (state_label.text if state_label != null else "<null>"))

	# --- 4. ONE PALETTE ---------------------------------------------------
	var source := FileAccess.get_file_as_string("res://ui/components/follow_manager.gd")
	_check(not source.is_empty() and not source.contains("Color("),
		"the strip paints from UIStyles.COLORS, with no private Color() literal")

	# --- cleanup ----------------------------------------------------------
	fs._active_follows.erase(ME)
	es.call("unregister_entity", leader)
	es.call("unregister_entity", me)
	strip.queue_free()
	pm.set("local_player", prev_local)
	me.queue_free()
	leader.queue_free()
	await _frames(2)
