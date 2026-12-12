extends SceneTree

## test_world_target_act.gd -- a published `world:` handle must ACT.
##
## Round 62: the coliseum stone published `world:arena_stone_<zone>` with
## `verbs: ["activate"]`, and `/act` on it was REFUSED ("no live body for world
## handle ..."). Two causes, both pinned here:
##
##   1. `A11yService._activate_entry` sent only `kind == "entity"` rows to the
##      world verb table. A schema targetable (kind "target") fell through to
##      the CONTROL resolution of a `world/target:...` path, which can never
##      resolve, so the verb did nothing.
##   2. even on the world path the gateway schema's "enter" action was an echo
##      stub. The stone's own verb is `attempt_queue` (the same surface the
##      pointer's context menu calls), so a stone acted through its row
##      reported success and queued nobody.
##
## The receipt is behavioural: build the REAL stone, publish the snapshot, act
## on the PUBLISHED handle through the driver, and assert LobbyService holds
## the body. Then act by raw id with no row read, and refuse a made-up id.
##
## Run: godot --headless --path . --script res://tests/test_world_target_act.gd
## Exit 0 = the handle acts; a failed leg prints [FAIL] and exits 1.

const ZONE := "zone_arena_coliseum"
const STONE_ID := "arena_stone_" + ZONE
const PLAYER_A := "player_target_act_a"
const PLAYER_B := "player_target_act_b"

## The stone reads `entity_id` and `level` off whatever stands in it; a bare
## Node3D has neither, so the receipt carries a body with the same surface a
## player has (duck-typed, no PlayerBase boot: this is a handle receipt, not a
## movement one).
class BodyStub extends Node3D:
	var entity_id: String = ""
	var level: int = 1
	var display_name: String = "Fighter"

var _pass := 0
var _fail := 0

var _world: Node3D = null
var _stone: Area3D = null
var _body_a: Node3D = null
var _body_b: Node3D = null
var _a11y: Node = null
var _driver: Node = null
var _tm: Node = null
var _lobby: Node = null
var _pm: Node = null


func _initialize() -> void:
	print("=== WORLD TARGET ACT: a schema targetable row must act ===")
	_build.call_deferred()


func _build() -> void:
	_world = Node3D.new()
	_world.name = "TargetActWorld"
	root.add_child(_world)
	current_scene = _world
	_a11y = root.get_node_or_null("A11yService")
	_driver = root.get_node_or_null("AgentDriver")
	_tm = root.get_node_or_null("TargetingManager")
	_lobby = root.get_node_or_null("LobbyService")
	_pm = root.get_node_or_null("PlayerManager")
	_check(_a11y != null and _driver != null and _tm != null and _lobby != null and _pm != null,
		"the services the receipt drives are present")
	if _a11y == null or _driver == null or _tm == null or _lobby == null or _pm == null:
		_finish()
		return

	_body_a = BodyStub.new()
	_body_a.name = "BodyA"
	_body_a.entity_id = PLAYER_A
	_body_a.global_position = Vector3(0, 0, 3)
	_world.add_child(_body_a)
	_body_b = BodyStub.new()
	_body_b.name = "BodyB"
	_body_b.entity_id = PLAYER_B
	_body_b.global_position = Vector3(0, 0, 4)
	_world.add_child(_body_b)

	# The SHIPPED stone script, so registration, the schema lookup and the
	# queue surface are the ones the game uses.
	var stone_script = load("res://scenes/worlds/arena_gateway.gd")
	_stone = stone_script.new()
	_stone.name = "ArenaStone"
	_stone.zone_id = ZONE
	_stone.queue_mode = true
	_world.add_child(_stone)

	_pm.local_player = _body_a
	_driver.set_enabled(true)
	# Registration is deferred by the stone's own `_ready`.
	await process_frame
	await process_frame
	_run()


func _run() -> void:
	var info: Dictionary = _tm.get_targetable(STONE_ID)
	_check(not info.is_empty(), "the stone registers as a targetable (%s)" % STONE_ID)
	if info.is_empty():
		_finish()
		return
	print("  registered: schema=%s name=%s pos=%s" % [
		String(info.get("schema_id", "")), String(info.get("name", "")), str(info.get("position", Vector3.ZERO))])

	var row: Dictionary = _find_row(_body_a, "world:" + STONE_ID)
	_check(not row.is_empty(), "the snapshot publishes the stone's world: handle")
	if row.is_empty():
		_finish()
		return
	var path := String(row.get("path", ""))
	var verbs: Array = row.get("verbs", [])
	print("  row: %s | %s | %s | verbs=%s" % [
		String(row.get("id", "")), String(row.get("action", "")), path, str(verbs)])
	_check(path.begins_with("world/target:"), "the row is a schema targetable, not an entity", path)
	_check(verbs.has("activate"), "the row publishes the activate verb", str(verbs))
	# The cause of the refusal, printed as a fact: the old lane resolved this
	# path as a CONTROL path, and no Control can carry a `world/` path.
	_check(_a11y._resolve(path) == null, "no Control resolves a world path (the lane the old code asked)")

	var wrong: Dictionary = _driver.act(String(row.get("id", "")), {"verb": "set_value"})
	_check(not bool(wrong.get("ok", true)) and String(wrong.get("reason", "")).contains("unknown verb"),
		"a verb the stone cannot take is refused by name", str(wrong))

	var resp: Dictionary = _driver.act(String(row.get("id", "")), {"verb": "activate"})
	print("  act(%s) -> %s" % [String(row.get("id", "")), str(resp)])
	_check(bool(resp.get("ok", false)), "driver.act on the published stone handle answers ok:true", str(resp))
	_check(_lobby.queue_for(PLAYER_A) == ZONE,
		"the act queued the body at the stone (LobbyService holds it)", _lobby.queue_for(PLAYER_A))
	_lobby.leave_queue(PLAYER_A)

	# By raw id, with no row read: a stone that streamed out of a snapshot is
	# still an addressable world handle.
	_pm.local_player = _body_b
	var direct: bool = _a11y.activate_world_id(STONE_ID, _body_b)
	_check(direct, "activate_world_id reaches a registered targetable")
	_check(_lobby.queue_for(PLAYER_B) == ZONE,
		"the by-id act queued the second body", _lobby.queue_for(PLAYER_B))
	_lobby.leave_queue(PLAYER_B)

	var dead: Dictionary = _driver.act("world:no_such_stone", {"verb": "activate"})
	_check(not bool(dead.get("ok", true)) and String(dead.get("reason", "")).contains("no live body"),
		"a made-up world id is refused and names the cause", str(dead))

	_finish()


func _find_row(actor: Node, handle: String) -> Dictionary:
	for r in _a11y.snapshot(actor):
		if String(r.get("id", "")) == handle:
			return r
	return {}


func _finish() -> void:
	if _world != null:
		_world.queue_free()
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _check(ok: bool, what: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("  [PASS] %s" % what)
		return
	_fail += 1
	print("  [FAIL] %s%s" % [what, "" if detail == "" else "  -- " + detail])
