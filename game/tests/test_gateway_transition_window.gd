## test_gateway_transition_window.gd - the gateway proximity scan must survive
## a body that is BETWEEN scenes.
##
## THE LIVE BUG. `WorldService._check_gateway_proximity` fed EntityService's
## player list straight into `get_nearby_gateway`, which read
## `entity.global_position`. During login -> lobby -> world a body is registered
## but is NOT in the tree, so every frame printed
##
##   ERROR: Condition "!is_inside_tree()" is true. Returning: Transform3D()
##     at: get_global_transform (scene/3d/node_3d.cpp)
##     [0] get_nearby_gateway (res://core/services/world_service.gd:387)
##
## `is_instance_valid` is the wrong test for "is it in the world": a node that
## is between scenes is perfectly valid. The spam was also what buried
## play_full_flow's real transition bug (it asserted the previous screen).
##
## The law pinned here: proximity is a question about the WORLD, so a body with
## no world transform is near nothing -- refused BEFORE any transform read. The
## last leg asserts that ORDER in the source, because the two runtime legs above
## it cannot see an engine error from GDScript; if a future edit moves the guard
## back below the distance check, that leg fails.
##
## Run headless:
##   cd game && godot --headless --path . --script res://tests/test_gateway_transition_window.gd
##
## Exit 0 = all pass.
extends SceneTree

var _pass := 0
var _fail := 0

const ENTITY_PATH: String = "res://core/entities/entity.gd"

func _initialize() -> void:
	await process_frame
	await _run()
	quit(0 if _fail == 0 else 1)

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])

func _run() -> void:
	var ws = root.get_node_or_null("WorldService")
	var es = root.get_node_or_null("EntityService")
	var zm = root.get_node_or_null("ZoneManager")
	_ok("WorldService present", ws != null)
	_ok("EntityService present", es != null)
	_ok("ZoneManager present", zm != null)
	if ws == null:
		print("=== GATEWAY TRANSITION: %d passed, %d failed ===" % [_pass, _fail])
		return

	# --- 1. the predicate exists and tells the truth about the three shapes ---
	_ok("the service owns the world-position predicate",
		ws.has_method("_has_world_position"))
	if not ws.has_method("_has_world_position"):
		print("=== GATEWAY TRANSITION: %d passed, %d failed ===" % [_pass, _fail])
		return

	var body = load(ENTITY_PATH).new()
	body.name = "TransitionProbeBody"
	body.entity_id = "probe_transition_body"
	body.display_name = "Transition Probe"
	body.entity_type = body.EntityType.PLAYER
	root.add_child(body)
	await process_frame
	_ok("an in-tree body HAS a world position (the predicate is not constant false)",
		ws._has_world_position(body) == true)

	# Park the body in a zone that actually owns a gateway, so the distance
	# check is reachable: without a zone there is nothing to measure against and
	# the old code would not have read the transform either.
	var gateways: Dictionary = ws.get("_gateways") if ws.get("_gateways") is Dictionary else {}
	var gw_zone := ""
	if not gateways.is_empty():
		var first_id: String = str(gateways.keys()[0])
		var gw = ws.get_gateway(first_id)
		if gw != null:
			gw_zone = str(gw.from_zone_id)
	_ok("there is at least one authored gateway to measure against",
		gw_zone != "", "(zone %s)" % gw_zone)
	if gw_zone != "" and zm != null:
		# Test-only: claim the zone for this probe body the way
		# ZoneManager.entity_enter_zone would, without moving a real player.
		var zones: Dictionary = zm.get("_entity_zones")
		zones[body.entity_id] = gw_zone
		_ok("the probe body is registered in a gateway zone",
			str(zm.get_entity_zone_id(body)) == gw_zone)

	# --- 2. a body between scenes: refused, not read ---
	root.remove_child(body)
	_ok("a body between scenes has no world position",
		ws._has_world_position(body) == false)
	_ok("proximity refuses an out-of-tree body",
		ws.get_nearby_gateway(body) == null)
	_ok("the body is still valid (which is why is_instance_valid was not enough)",
		is_instance_valid(body))

	# --- 3. the per-frame sweep skips it instead of erroring ---
	var fired := [0]
	ws.gateway_activated.connect(func(_id, _entity): fired[0] += 1)
	var before: int = fired[0]
	if es != null:
		es.register_entity(body, null, "probe_transition_body")
	ws._check_gateway_proximity()
	_ok("the proximity sweep runs with a body between scenes and emits nothing",
		fired[0] == before)

	# --- 4. the other two shapes a scan can be handed ---
	var not_a_body := RefCounted.new()
	_ok("a non-body is refused", ws._has_world_position(not_a_body) == false)
	_ok("proximity refuses a non-body", ws.get_nearby_gateway(not_a_body) == null)
	var freed = load(ENTITY_PATH).new()
	freed.entity_id = "probe_freed_body"
	freed.free()
	_ok("a freed body is refused", ws._has_world_position(freed) == false)
	_ok("proximity refuses a null body", ws.get_nearby_gateway(null) == null)

	# --- 5. the ORDER, which is what the runtime legs cannot observe ---
	# An engine error is invisible to GDScript, so the regression this gate
	# exists for (guard moved back below the distance read) is pinned in source.
	var src: String = FileAccess.get_file_as_string("res://core/services/world_service.gd")
	var fn_at: int = src.find("func get_nearby_gateway")
	_ok("get_nearby_gateway is in the file", fn_at != -1)
	if fn_at != -1:
		var guard_at: int = src.find("_has_world_position(entity)", fn_at)
		var read_at: int = src.find("entity.global_position", fn_at)
		_ok("the guard is called inside get_nearby_gateway", guard_at != -1)
		_ok("the guard runs BEFORE the distance read", guard_at != -1 and read_at != -1 and guard_at < read_at)
		var loop_at: int = src.find("var players = entity_service.get_all_players()")
		if loop_at != -1:
			var loop_guard: int = src.find("_has_world_position(player)", loop_at)
			var loop_read: int = src.find("get_nearby_gateway(player)", loop_at)
			_ok("the proximity loop skips a body with no world position",
				loop_guard != -1 and loop_guard < loop_read)

	# cleanup: do not leave a probe body registered for the next test
	if es != null:
		es.unregister_entity("probe_transition_body")
	if is_instance_valid(body):
		body.free()

	print("=== GATEWAY TRANSITION: %d passed, %d failed ===" % [_pass, _fail])
