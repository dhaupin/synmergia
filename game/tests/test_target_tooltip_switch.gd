extends SceneTree

## test_target_tooltip_switch - switching targets keeps the tooltip up.
##
## TargetingManager.set_target emits target_cleared(previous) and then
## target_acquired(new) in the same call when the player moves from one target
## to another (Tab cycling, clicking a second body). TargetTooltip answers the
## clear with a fade-out and a 0.2 s timer that ends in hide() -- and that timer
## was never cancelled by the acquire that followed, so 0.2 s after every switch
## the tooltip for the NEW target vanished. A plain clear must still hide it.
##
## The waits are scene-tree timers created AFTER the tooltip's own, on the same
## clock, so they always expire after it (no wall-clock race).
##
## Run: godot --headless --path . --script res://tests/test_target_tooltip_switch.gd

const Entity = preload("res://core/entities/entity.gd")
const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")

var _pass := 0
var _fail := 0

func _initialize() -> void:
	await process_frame
	await _run()
	print("target_tooltip_switch: %d passed, %d failed" % [_pass, _fail])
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

func _body(id: String) -> Node3D:
	var n := Node3D.new()
	n.name = id
	root.add_child(n)
	return n

## Outlast the tooltip's 0.2 s hide timer (same clock, created later).
func _past_hide_timer() -> void:
	await create_timer(0.35).timeout
	await process_frame

func _run() -> void:
	var tm := root.get_node_or_null("TargetingManager")
	_check(tm != null, "TargetingManager is live")
	if tm == null:
		return
	tm.clear_target()
	var tip: Control = load("res://ui/player/player_target_tooltip.tscn").instantiate()
	root.add_child(tip)
	await process_frame
	await process_frame

	var a := _body("tooltip_probe_a")
	var b := _body("tooltip_probe_b")
	var npc: int = Entity.EntityType.NPC

	tm.set_target("tooltip_probe_a", "npc", "Probe A", Vector3.ZERO, a, npc)
	await _past_hide_timer()
	_check(tip.visible, "first target: the tooltip shows")

	# Switch straight to a second target (clear + acquire in one call).
	tm.set_target("tooltip_probe_b", "npc", "Probe B", Vector3(3, 0, 0), b, npc)
	await _past_hide_timer()
	_check(tip.visible, "switching targets keeps the tooltip up for the new target")
	_check(String(tip.get("_current_target_id")) == "tooltip_probe_b",
		"the tooltip tracks the new target (%s)" % String(tip.get("_current_target_id")))

	# A real clear still hides it.
	tm.clear_target()
	await _past_hide_timer()
	_check(not tip.visible, "clearing the target hides the tooltip")

	# --- the action vocabulary is one table, and it names every schema verb ---
	# A schema action with no words used to render as a capitalised id (a bout
	# stone's chip read "Queue_bout"). Round 73 put the words in ONE table that
	# the context menu reads too; a new action with no row must fail here.
	var wordless: Array = []
	var schemas_seen: int = 0
	for path in ResourceScan.list_resources("res://data/targets"):
		var schema: Resource = load(path)
		if schema == null:
			continue
		schemas_seen += 1
		for action_id in schema.available_actions:
			if String(tip.call("_get_action_name", str(action_id))) == "":
				wordless.append("%s:%s" % [schema.id, action_id])
	_check(schemas_seen > 0, "the target records were walked (%d)" % schemas_seen)
	_check(wordless.is_empty(), "every schema action has words (wordless=%s)" % str(wordless))
	_check(String(tip.call("_get_action_name", "queue_bout")) == "Queue for Bout",
		"the bout verb's words (%s)" % String(tip.call("_get_action_name", "queue_bout")))
	_check(String(tip.call("_get_action_name", "bogus_verb")) == "",
		"an action with no row is refused, not capitalised (%s)" % String(tip.call("_get_action_name", "bogus_verb")))
	_check(String(tip.call("_get_action_name", "enter")) == "Enter",
		"a gateway verb keeps its one word (%s)" % String(tip.call("_get_action_name", "enter")))

	tip.queue_free()
	a.queue_free()
	b.queue_free()
	await process_frame
