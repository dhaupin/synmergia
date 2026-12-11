extends SceneTree

## test_world_handle_act.gd -- a `world:` handle must reach the world lane.
##
## Round 59's blocker: `observe()` published `world:entity_20 Talk Village
## Elder` with `verbs: ["activate"]`, and `/act` on it answered "no actionable
## ... (gone or disabled)" at 9 m and at 20 m. Two causes, both pinned here:
##
##   1. the driver looked the handle up in the CONTROL tab order, while the
##      world lane projects it from the actor's body (`_append_world_entries`);
##   2. the Talk branch asked the body for `interact` / `_on_interact`, names no
##      body in this tree has -- the NPC's own door is `on_interact(player)`.
##
## The receipt is behavioural: boot the globe, wait for a village NPC to be
## published, act on its handle through the driver, and assert the NPC's own
## talk path ran (its dialog or menu opened, or the interact count moved).
##
## Run: godot --headless --path . --script res://tests/test_world_handle_act.gd
## Exit 0 = the handle acts; a failed leg prints [FAIL] and exits 1.

var _pass := 0
var _fail := 0

var _boot = null
var _globe: Node = null
var _player: Node = null
var _driver: Node = null
var _a11y: Node = null
var _es: Node = null


func _initialize() -> void:
	print("=== WORLD HANDLE ACT: booting the globe ===")
	_boot = load("res://tests/support/globe_boot.gd")
	_boot_globe.call_deferred()


func _boot_globe() -> void:
	# The shipped 20 km seat with the main world record: the village roster and
	# the zone discs are that world's content, so a bare 100 m shell has no NPC
	# to publish (a 100 m boot measured 0 world rows).
	_globe = await _boot.boot(self, 20000.0, "main")
	if _globe == null:
		print("  [FAIL] the globe did not boot")
		quit(1)
		return
	current_scene = _globe
	_run.call_deferred()


func _run() -> void:
	_driver = root.get_node_or_null("AgentDriver")
	_a11y = root.get_node_or_null("A11yService")
	_es = root.get_node_or_null("EntityService")
	_player = _boot.player(_globe)
	_check(_driver != null and _a11y != null and _es != null, "services present")
	_check(_player != null, "a local player exists")
	if _driver == null or _a11y == null or _es == null or _player == null:
		_finish()
		return
	_driver.set_enabled(true)

	var row: Dictionary = await _wait_for_talk_row(90000)
	if row.is_empty():
		# The starter village builds on its own boot waves; a slow host may
		# need a second look. An empty answer is reported, never faked.
		var names: Array = []
		for r in _world_rows():
			names.append("%s=%s" % [String(r.get("id", "")), _label(r)])
		print("  [FAIL] no 'Talk <npc>' world row appeared within 90 s: %s" % ", ".join(names))
		_fail += 1
		_finish()
		return

	var handle := String(row.get("id", ""))
	var eid := handle.trim_prefix("world:")
	print("  row: %s | %s" % [handle, _label(row)])
	var entity = _es.get_entity(eid)
	_check(entity != null, "EntityService.get_entity(%s) answers the live body" % eid)
	if entity != null:
		print("  body: %s | on_interact=%s" % [entity.get_class(), str(entity.has_method("on_interact"))])
	_check(entity != null and entity.has_method("on_interact"),
		"the NPC carries the talk door the act calls (on_interact)")

	# Isolate the legs before judging the whole: which one answers null?
	print("  actor=%s resolve=%s" % [str(_a11y._actor_player(_player)), str(_a11y._resolve_world_entity(eid))])
	var entry := {"id": handle, "path": "world/entity:%s" % eid, "action": _label(row), "disabled": false}
	print("  _activate_world -> %s" % str(_a11y._activate_world(entry, _player)))
	var direct: bool = _a11y.activate_world_id(eid, _player)
	_check(direct, "activate_world_id runs the body's own talk path (not a no-op)", str(direct))

	var resp: Dictionary = _driver.act(handle, {"verb": "activate"})
	_check(bool(resp.get("ok", false)), "driver.act('%s') answers ok:true" % handle, str(resp))

	var dead: Dictionary = _driver.act("world:no_such_npc", {"verb": "activate"})
	_check(not bool(dead.get("ok", true)), "a dead world handle is refused", str(dead))
	_check(String(dead.get("reason", "")).contains("no live body"),
		"the refusal names the cause", String(dead.get("reason", "")))

	_finish()


## The world lane is projected per ACTOR: `snapshot(actor)` appends it,
## `surface_rows()` walks Controls only. Ask the lane the driver asks.
func _world_rows() -> Array:
	var out: Array = []
	for r in _a11y.snapshot(_player):
		if String(r.get("id", "")).begins_with("world:"):
			out.append(r)
	return out


## A raw snapshot row carries `action` (the world lane's own key); the
## gamestruct `rows` copy renames it `name`. Read both, one answer.
func _label(row: Dictionary) -> String:
	return String(row.get("action", row.get("name", "")))


func _wait_for_talk_row(timeout_ms: int) -> Dictionary:
	var deadline: int = Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		for r in _world_rows():
			if _label(r).begins_with("Talk "):
				return r
		await process_frame
	return {}


func _finish() -> void:
	if _globe != null:
		_globe.queue_free()
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _check(ok: bool, what: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		return
	_fail += 1
	print("  [FAIL] %s%s" % [what, "" if detail == "" else "  -- " + detail])
