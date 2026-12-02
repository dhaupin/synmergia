## test_agent_wire_verbs.gd - the wire's verb contract, both directions.
##
## Two defects a live play-test caught on the DEPLOYED world:
##   1. observe() advertised NO verbs, so a client had to guess set_value vs
##      activate from the class name (`kind`);
##   2. act() folded ANY unknown verb into activation, so
##      act(id, {verb:"nonsense"}) answered {ok:true} -- a silent success, the
##      class gamestruct N21 forbids (a refusal is {ok:false, reason}).
##
## This test pins both: every handle publishes the verbs it accepts, and a
## NAMED verb the handle cannot satisfy is refused BY NAME. A bare act(id)
## (no verb) stays activation, because that is the in-page client's shape.
##
## Run: cd game && godot --headless --path . --script res://tests/test_agent_wire_verbs.gd
extends SceneTree

var _fails: int = 0

func _init() -> void:
	call_deferred("_run")

func _check(cond: bool, label: String) -> void:
	if cond:
		print("PASS  ", label)
	else:
		printerr("FAIL  ", label)
		_fails += 1

func _run() -> void:
	var root := get_root()
	var driver = root.get_node_or_null("AgentDriver")
	if driver == null:
		printerr("FAIL  AgentDriver autoload missing")
		quit(1)
		return
	driver.set_enabled(true)

	var host := Control.new()
	host.name = "VerbProbe"
	root.add_child(host)
	var button := Button.new()
	button.name = "GoButton"
	button.text = "Go"
	button.accessibility_name = "Go"
	host.add_child(button)
	var field := LineEdit.new()
	field.name = "NameField"
	field.accessibility_name = "Name"
	host.add_child(field)
	await process_frame

	var snap: Dictionary = driver.observe()
	var by_id := {}
	for r in snap.get("actions", []):
		by_id[String(r.get("id", ""))] = r
	var b: Dictionary = by_id.get("ui:VerbProbe/GoButton", {})
	var f: Dictionary = by_id.get("ui:VerbProbe/NameField", {})
	_check(not b.is_empty(), "observe publishes the button")
	_check(not f.is_empty(), "observe publishes the text field")
	_check(b.get("verbs", []) == ["activate"], "a button advertises exactly [activate]")
	_check(f.get("verbs", []) == ["set_value"], "a text field advertises exactly [set_value]")

	var bare: Dictionary = driver.act("ui:VerbProbe/GoButton", {})
	_check(bool(bare.get("ok", false)), "a bare act(id) still activates")

	var bogus: Dictionary = driver.act("ui:VerbProbe/GoButton", {"verb": "nonsense"})
	_check(not bool(bogus.get("ok", true)), "an unknown verb is refused")
	_check(String(bogus.get("reason", "")).contains("unknown verb"), "the refusal names the verb")

	var wrong: Dictionary = driver.act("ui:VerbProbe/GoButton", {"verb": "set_value", "value": "x"})
	_check(not bool(wrong.get("ok", true)), "set_value on a button is refused")
	var act_field: Dictionary = driver.act("ui:VerbProbe/NameField", {"verb": "activate"})
	_check(not bool(act_field.get("ok", true)), "activate on a text field is refused")
	var no_verb: Dictionary = driver.act("ui:VerbProbe/NameField", {})
	_check(not bool(no_verb.get("ok", true)), "a bare act on a write-only handle is refused")
	_check(String(no_verb.get("reason", "")).contains("set_value"), "the refusal names the legal verb")

	var write: Dictionary = driver.act("ui:VerbProbe/NameField", {"verb": "set_value", "value": "Aria"})
	_check(bool(write.get("ok", false)), "set_value on the field succeeds")
	_check(field.text == "Aria", "the value landed")

	var gone: Dictionary = driver.act("ui:VerbProbe/Nope", {})
	_check(not bool(gone.get("ok", true)), "a missing handle is refused")

	driver.set_enabled(false)
	host.queue_free()
	print("")
	print("--- AGENT WIRE VERBS: %d failed ---" % _fails)
	quit(1 if _fails > 0 else 0)
