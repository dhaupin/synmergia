## test_death_signal_shape.gd - EventHub.player_died has ONE payload shape.
##
## The defect this pins: two emitters fed the same signal with different
## shapes. HealthComponent passed (entity NODE, killer NODE); the entity-bus
## forward passed (entity_id, killer_id) STRINGS AND did so for every death,
## so a wolf dying opened the respawn cycle. Listeners read `.entity_id` off
## the payload (RespawnService parks the body it is given), so the id-shaped
## emit could not drive a respawn at all.
##
## Both emitters now speak nodes, and the bus emits for player bodies only.
## Round 7 deleted the id-shaped twin entirely: `EntityEvents.died` had no
## emitter, and its hub forward re-emitted `entity_died` WITH IDS for every
## death in the game. HealthComponent holds the nodes, so it is the single
## authoritative emitter; this test now pins one death -> one `entity_died`
## with a node payload, and pins the deletion (no signal, no forward method).
## Run headless:
##   scripts/godot_test_runner.sh test_death_signal_shape -j 1
## Exit 0 = all pass.
extends SceneTree

var _checks: int = 0
var _fails: int = 0
var _events: Array = []
var _died_events: Array = []


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _on_died(entity, killer) -> void:
	_events.append({"entity": entity, "killer": killer})


func _on_entity_died_payload(entity, killer, metadata) -> void:
	_died_events.append({"entity": entity, "killer": killer, "metadata": metadata})


func _run() -> void:
	var hub = root.get_node_or_null("EventHub")
	var registry = root.get_node_or_null("EntityService")
	var player_script: GDScript = load("res://entities/player/player_base.gd")
	var health_script: GDScript = load("res://core/components/health_component.gd")
	_check("EventHub present", hub != null)
	_check("EntityService present", registry != null)
	_check("PlayerBase script loads", player_script != null)
	_check("HealthComponent script loads", health_script != null)
	if hub == null or registry == null or player_script == null or health_script == null:
		quit(1)
		return
	hub.player_died.connect(_on_died)

	# A real player body: `player_died` is gated on `is PlayerBase`, so a stub
	# Node3D could not prove the emitter half of this receipt.
	var player = player_script.new()
	player.display_name = "Shape Player"
	root.add_child(player)
	var pid: String = registry.register_entity(player, null, "shape_player_1")
	_check("the player registered under a known id (%s)" % pid, pid == "shape_player_1")
	var killer = player_script.new()
	killer.display_name = "Shape Killer"
	root.add_child(killer)
	registry.register_entity(killer, null, "shape_killer_1")
	_check("the player is a PlayerBase", player is PlayerBase)

	# --- 1. one death, one signal, one node-shaped payload ---------------
	# The id-shaped twin and its forward were deleted rather than fixed into a
	# second copy: HealthComponent holds the nodes, so it is the one emitter.
	var ee_script: GDScript = load("res://core/events/entity_events.gd")
	_check("entity_events.gd loads", ee_script != null)
	if ee_script != null:
		var sig_names: Array = []
		for sig in ee_script.get_script_signal_list():
			sig_names.append(str(sig.get("name", "")))
		_check("EntityEvents declares no id-shaped 'died' twin",
			not sig_names.has("died"))
	_check("EventHub has no id-shaped death forward (the method is gone)",
		not hub.has_method("_on_entity_died"))
	hub.entity_died.connect(_on_entity_died_payload)

	# --- 2. a non-player death never reaches player_died ------------------
	# A real enemy body, not a stub: the leg is only worth anything if the
	# registry RESOLVES this id (an unresolvable id would pass vacuously, and
	# it did on the first cut of this test).
	var enemy_script: GDScript = load("res://entities/enemy.gd")
	_check("Enemy script loads", enemy_script != null)
	var enemy = enemy_script.new() if enemy_script != null else null
	if enemy != null:
		enemy.display_name = "Shape Enemy"
		root.add_child(enemy)
		var eid: String = registry.register_entity(enemy, null, "shape_enemy_1")
		_check("the enemy registered under a known id (%s)" % eid, eid == "shape_enemy_1")
		_check("the enemy id really resolves through the registry",
			registry.get_entity("shape_enemy_1") == enemy)
		_check("the enemy is not a PlayerBase", not (enemy is PlayerBase))
		_events.clear()
		_died_events.clear()
		var ehc = enemy.get("health_component")
		_check("the enemy body carries its health component", ehc != null)
		if ehc != null:
			ehc.die(killer)
			_check("a non-player death does not emit player_died", _events.is_empty())
			_check("a non-player death still emits entity_died exactly once",
				_died_events.size() == 1)
			if _died_events.size() == 1:
				_check("the enemy death payload is the body NODE",
					_died_events[0]["entity"] == enemy)

	# --- 3. the health-component emitter speaks the SAME shape ------------
	var hc = player.get("health_component")
	_check("the player body carries its health component", hc != null)
	if hc != null:
		_events.clear()
		_died_events.clear()
		hc.die(killer)
		_check("the health path emits player_died exactly once", _events.size() == 1)
		_check("the health path emits entity_died exactly once (no double emit)",
			_died_events.size() == 1)
		if _died_events.size() == 1:
			_check("entity_died payload entity is the body NODE",
				_died_events[0]["entity"] == player)
			_check("entity_died payload killer is the killer NODE",
				_died_events[0]["killer"] == killer)
		if _events.size() == 1:
			var p2 = _events[0]["entity"]
			var k2 = _events[0]["killer"]
			_check("health path: payload entity is the body node", p2 == player)
			_check("health path: payload killer is the killer node", k2 == killer)
			_check("health path: entity_id reads off the payload",
				p2 is Node and str(p2.entity_id) == pid)

	print("[test_death_signal_shape] %d checks, %d failed" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)
