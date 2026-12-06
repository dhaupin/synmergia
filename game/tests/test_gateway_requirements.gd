## Receipt: a locked door has a lock -- the authored gateway requirements
## (level, party, key item) are honoured at the door that actually travels.
##
## The defect this pins: `GatewayData` authored 13 requirement fields and its
## own `check_requirements()` was the single verdict on them, but the travel
## path (`WorldService.use_gateway`) consulted a DIFFERENT record
## (`GatewayRecord.can_use`, which only knew is_locked/level/faction) built
## from the same .tres. So a key-gated door opened for a player carrying no
## key, a party door opened solo, and the walk-up prompt appeared for doors
## the player could not enter. `GatewayRecord.requirement_refusal()` is now
## the one verdict, read by both the prompt and the door.
extends SceneTree

const GATEWAY_SCRIPT := "res://core/schemas/gateway_data.gd"
const WORLD_SCRIPT := "res://core/services/world_service.gd"

var _checks: int = 0
var _fails: int = 0
var _refusals: Array = []


class FakeBag extends Node:
	var items: Array = []

	func has_item(item_id: String) -> bool:
		return items.has(item_id)

	func get_gold() -> int:
		return 0


class FakePlayer extends Node3D:
	var entity_id: String = "gw_fake"
	var display_name: String = "Gateway Walker"
	var level: int = 1
	var is_in_combat: bool = false
	var party_id: String = ""
	var party_role: String = ""
	var faction_id: String = ""
	var inventory_component = null


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _authored() -> GatewayData:
	return load(GATEWAY_SCRIPT).new()


func _record(ws, authored: GatewayData, gid: String):
	var rec = load(WORLD_SCRIPT).GatewayRecord.new()
	rec.id = gid
	rec.display_name = gid
	rec.authored = authored
	ws._gateways[gid] = rec
	return rec


func _run() -> void:
	var ws = root.get_node_or_null("WorldService")
	_check("WorldService autoload present", ws != null)
	if ws == null:
		quit(1)
		return

	var player := FakePlayer.new()
	player.inventory_component = FakeBag.new()
	root.add_child(player)
	ws.gateway_refused.connect(func(gid: String, _e, reason: String) -> void:
		_refusals.append([gid, reason]))

	# --- the authored level gate refuses AT THE DOOR, by name -------------
	var level_gate := _authored()
	level_gate.id = "gw_test_level"
	level_gate.min_level = 50
	_record(ws, level_gate, "gw_test_level")
	player.level = 1
	var start: Vector3 = player.global_position
	var verdict: Dictionary = ws.use_gateway("gw_test_level", player)
	_check("a level-gated door refuses at use_gateway",
		bool(verdict.get("refused", false)))
	_check("the refusal names the authored requirement (Level 50 required): %s"
		% str(verdict.get("reason", "")), str(verdict.get("reason", "")) == "Level 50 required")
	_check("the refused body did not move", player.global_position == start)
	_check("gateway_refused carried the reason to a listener: %s" % str(_refusals),
		_refusals.size() == 1 and str(_refusals[0][1]) == "Level 50 required")

	# --- key gate: the field with no reader is now the door's lock --------
	var key_gate := _authored()
	key_gate.id = "gw_test_key"
	key_gate.min_level = 1
	key_gate.requires_key = true
	key_gate.key_item_id = "key_test_vault"
	_record(ws, key_gate, "gw_test_key")
	player.level = 60
	var no_key: Dictionary = ws.use_gateway("gw_test_key", player)
	_check("a key door refuses a player with no key",
		str(no_key.get("reason", "")) == "Requires key item")
	player.inventory_component.items = ["key_test_vault"]
	_check("the same door stops refusing once the key is carried",
		ws._gateways["gw_test_key"].requirement_refusal(player) == "")

	# --- party gate ------------------------------------------------------
	var party_gate := _authored()
	party_gate.id = "gw_test_party"
	party_gate.min_level = 1
	party_gate.party_required = true
	party_gate.party_leader_only = true
	_record(ws, party_gate, "gw_test_party")
	player.party_id = ""
	_check("a party door refuses a solo player",
		ws._gateways["gw_test_party"].requirement_refusal(player) == "Must be in a party")
	player.party_id = "party_1"
	player.party_role = "member"
	_check("it refuses a non-leader when the door is leader-only",
		ws._gateways["gw_test_party"].requirement_refusal(player) == "Only party leader can use")
	player.party_role = "leader"
	_check("it opens for the leader", ws._gateways["gw_test_party"].requirement_refusal(player) == "")

	# --- an ad-hoc registration keeps the legacy law ----------------------
	var adhoc = load(WORLD_SCRIPT).GatewayRecord.new()
	adhoc.id = "gw_test_adhoc"
	adhoc.required_level = 1
	_check("a record with no authored source refuses nothing (legacy law intact)",
		adhoc.requirement_refusal(player) == "")

	# --- the wiring attaches to the SHIPPED data --------------------------
	var attached := 0
	for gid in ws._gateways.keys():
		if str(gid).begins_with("gw_test"):
			continue
		if ws._gateways[gid].authored != null:
			attached += 1
	_check("shipped gateways carry their authored requirements (%d attached)" % attached,
		attached > 0)

	print("[test_gateway_requirements] %d checks, %d failed" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)
