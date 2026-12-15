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
# The queue is rate limited (0.33/s per body), so each leg that really
# queues asks as a body of its own; a second queue from one body is
# refused "Already queued", which is honest but is not what a leg tests.
const PLAYER_C := "player_target_act_c"

## The stone reads `entity_id` and `level` off whatever stands in it; a bare
## Node3D has neither, so the receipt carries a body with the same surface a
## player has (duck-typed, no PlayerBase boot: this is a handle receipt, not a
## movement one).
class BodyStub extends Node3D:
	var entity_id: String = ""
	var level: int = 1
	var display_name: String = "Fighter"
	# EntityService reads `entity_type` when it registers a body; a stub
	# without it raises inside register_entity and the id never lands.
	var entity_type: int = 1

var _pass := 0
var _fail := 0

var _world: Node3D = null
var _stone: Area3D = null
var _body_a: Node3D = null
var _body_b: Node3D = null
var _body_c: Node3D = null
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
	_body_c = BodyStub.new()
	_body_c.name = "BodyC"
	_body_c.entity_id = PLAYER_C
	_body_c.global_position = Vector3(0, 0, 5)
	_world.add_child(_body_c)

	# The SHIPPED stone script, so registration, the schema lookup and the
	# queue surface are the ones the game uses.
	var stone_script = load("res://scenes/worlds/arena_gateway.gd")
	_stone = stone_script.new()
	_stone.name = "ArenaStone"
	_stone.zone_id = ZONE
	_stone.queue_mode = true
	_world.add_child(_stone)

	# Both bodies register with EntityService, so the queue verb resolves the
	# body that ASKED (the agent path) and not only the local seat.
	var es = root.get_node_or_null("EntityService")
	if es != null and es.has_method("register_entity"):
		es.register_entity(_body_a, null, PLAYER_A)
		es.register_entity(_body_b, null, PLAYER_B)
		es.register_entity(_body_c, null, PLAYER_C)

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

	# --- The published verb is the verb the stone DOES ---------------------
	# Round 68: the stone carried the GATEWAY schema, so its row read
	# "Enter <stone>" while every act queued the body. The verb is a schema
	# fact: a queue stone publishes the queue, a gateway publishes the enter.
	_check(String(row.get("schema_id", "")) == "bout_stone",
		"the stone's row carries the bout_stone schema", String(row.get("schema_id", "")))
	_check(String(row.get("target_action", "")) == "queue_bout",
		"the row's action id is the queue verb", String(row.get("target_action", "")))
	var row_action := String(row.get("action", ""))
	_check(row_action.begins_with("Queue for "),
		"the row reads 'Queue for <stone>' in words", row_action)
	_check(not row_action.to_lower().contains("enter"),
		"the row does not promise an entry the stone cannot make", row_action)
	var stone_schema = _tm.get_schema("bout_stone")
	var gate_schema = _tm.get_schema("gateway")
	_check(stone_schema != null and stone_schema.available_actions.has("queue_bout")
		and not stone_schema.available_actions.has("enter"),
		"the bout_stone schema offers the queue and not the enter")
	_check(gate_schema != null and gate_schema.available_actions.has("enter")
		and not gate_schema.available_actions.has("queue_bout"),
		"a gateway schema still offers enter and not the queue")
	# Both schemas are TELEPORT (32). The type map answers the same id
	# whatever order the schema files load in.
	var by_type = _tm.get_schema_for_entity_type(32)
	_check(by_type != null and String(by_type.id) == "gateway",
		"the TELEPORT type default is still the gateway schema",
		"" if by_type == null else String(by_type.id))
	var acts: Array = _tm.get_available_actions_for(STONE_ID)
	_check(acts.size() == 1 and String(acts[0]) == "queue_bout",
		"the action table offers exactly the queue for the stone", str(acts))

	# The table path (what the context menu and a screen reader call), with
	# the local seat set to the OTHER body: the asking body queues, not the
	# seat -- `enter` already followed that law, the queue did not.
	_pm.local_player = _body_b
	var queued: Dictionary = _tm.execute_action_on("queue_bout", STONE_ID, PLAYER_C)
	print("  queue_bout(%s) as %s -> %s" % [STONE_ID, PLAYER_C, str(queued)])
	_check(bool(queued.get("success", false)) and String(queued.get("action", "")) == "queue_bout",
		"execute_action_on(queue_bout) answers the queue", str(queued))
	_check(_lobby.queue_for(PLAYER_C) == ZONE,
		"the table path queued the ASKING body", _lobby.queue_for(PLAYER_C))
	_check(_lobby.queue_for(PLAYER_B) != ZONE,
		"the local seat was not queued in its place", _lobby.queue_for(PLAYER_B))
	_lobby.leave_queue(PLAYER_C)
	_pm.local_player = _body_a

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
