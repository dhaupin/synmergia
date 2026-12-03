## playthrough_harness - the shared body of every playthrough slice.
##
## WHY A NODE HARNESS: the world boot's suspended signal handler
## (StarterKitService's deferred grant timer) strands SceneTree-script awaits in
## Godot 4.7.2, so each slice is a Node runner spawned by a thin SceneTree entry
## (support/playthrough_entry.gd). See globe_driver.gd for the same pattern.
##
## WHAT IT OWNS: the boot and the common receipts (player, services, inventory,
## the deep health pool) plus the play helpers every slice drives input through.
## A slice implements title() and _stages(ctx) and nothing else.
extends Node

var _pass: int = 0
var _fail: int = 0
var _fail_flags: String = ""

func _ready() -> void:
	run()

## The verdict prefix; a slice overrides it so CI logs name the slice.
func title() -> String:
	return "PLAYTHROUGH"

## Boot the globe and return the context every slice needs. {} = boot failed.
func boot() -> Dictionary:
	var boot = load("res://tests/support/globe_boot.gd")
	var inst = await boot.boot(get_tree())
	_ok("globe_world.tscn loaded", inst != null)
	if inst == null:
		return {}
	get_tree().current_scene = inst
	await _settle(0.5)

	var player = boot.player(inst)
	_ok("world booted with a Player", player != null)
	if player == null:
		return {}
	var pid := str(player.get("entity_id"))
	_ok("player has an entity id", pid != "", "(%s)" % pid)
	await _shot("playthrough_1_spawn")

	var es := get_tree().root.get_node_or_null("EntityService")
	var loot := get_tree().root.get_node_or_null("GroundLootService")
	var isvc := get_tree().root.get_node_or_null("InventoryService")
	_ok("EntityService up", es != null)
	_ok("GroundLootService up", loot != null)
	_ok("InventoryService up", isvc != null)
	var inv = player.get("inventory_component")
	_ok("player has an inventory component", inv != null)
	if es == null or loot == null or inv == null:
		return {}
	_ok("inventory registered under the player id", isvc.get_inventory(pid) == inv)

	# A level-1 body can be killed by the scene-placed wildlife mid-fight, and a
	# DEAD player legitimately earns no kill credit (kill_rewards rejects dead
	# nodes), which made the XP assertion nondeterministic under real-time
	# render. Deep pool for the whole slice; the laws under test are unaffected.
	if player.get("health_component") != null:
		player.health_component.max_health = 99999
		player.health_component.current_health = 99999

	return {"inst": inst, "player": player, "pid": pid, "inv": inv, "es": es,
		"loot": loot, "ds": get_tree().root.get_node_or_null("DataService")}

func run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	DirAccess.make_dir_recursive_absolute("/tmp/play")
	var ctx: Dictionary = await boot()
	if not ctx.is_empty():
		await _stages(ctx)
	await _finish()

## The slice. Overridden by every runner.
func _stages(_ctx: Dictionary) -> void:
	pass

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		_fail_flags += label + "; "
		print("  FAIL: %s %s" % [label, detail])

## Spawn a real wolf with the shipped wolf data, in front of the player.
func _spawn_wolf(inst: Node, player, es: Node):
	var wolf = load("res://entities/enemy.gd").new()
	wolf.enemy_data = load("res://data/enemies/enemy_wolf.tres")
	wolf.display_name = "Wolf"
	wolf.global_position = player.global_position + _forward(player) * 1.2
	inst.add_child(wolf)
	await get_tree().process_frame
	es.register_entity(wolf)
	var ai = load("res://core/ai/enemy_ai.gd").new()
	if wolf.has_method("attach_ai"):
		wolf.attach_ai(ai)
	return wolf

## Swing the real attack action until the wolf dies (bounded). True on death.
## The attack edge is HELD for a physics frame: action_press+release in the same
## frame can miss the state machine's just_pressed edge, which made the kill
## flaky. The player is also turned to face the wolf each swing so the frontal
## hitbox cone always covers it.
func _kill(wolf, player) -> bool:
	var killed := [false]
	wolf.died.connect(func(_k): killed[0] = true)
	for i in range(150):
		if killed[0] or not is_instance_valid(wolf):
			break
		if is_instance_valid(wolf):
			_face(player, wolf.global_position)
			wolf.global_position = player.global_position + _forward(player) * 1.2
		Input.action_press("attack")
		await get_tree().physics_frame
		Input.action_release("attack")
		await get_tree().process_frame
	return killed[0]

## Turn the player's yaw so -Z (the forward the hitbox cone reads) points at
## `pos` on the XZ plane.
func _face(player, pos: Vector3) -> void:
	var to: Vector3 = pos - player.global_position
	to.y = 0.0
	if to.length() < 0.001:
		return
	player.rotation.y = atan2(-to.x, -to.z)

## Walk onto each live drop and press E; true if anything entered the bag.
func _collect_any_drop(player, loot, inv) -> bool:
	var drops: Dictionary = loot.get("_drops")
	if drops == null or drops.is_empty():
		return false
	for drop_id in drops.keys():
		var drop: Dictionary = drops.get(drop_id, {})
		var pos: Vector3 = drop.get("position", Vector3.ZERO)
		player.global_position = pos
		await get_tree().physics_frame
		var slots_before: int = inv.get_inventory_count()
		var gold_before: int = inv.get_gold()
		_key(KEY_E)
		await _settle(0.4)
		if inv.get_inventory_count() > slots_before or inv.get_gold() > gold_before:
			return true
	return false

## Retire the spawn-plaza positional props (ankh / door / stone / moon gate)
## and ground loot so an interact press resolves the NPC/gate menu leg under
## test. Ported from test_globe_input_parity's own isolation.
func _retire_positional_props() -> void:
	var gls := get_tree().root.get_node_or_null("GroundLootService")
	if gls != null and gls.has_method("clear_all"):
		gls.clear_all()
	for grp in ["ankhs", "ancient_doors", "concord_stones", "moon_gates"]:
		for n in get_tree().get_nodes_in_group(grp):
			n.remove_from_group(grp)

## DataService item lookup without the local `ds` binding (used by stages that
## do not receive it).
func ds_get_item(item_id: String):
	var ds := get_tree().root.get_node_or_null("DataService")
	return ds.get_item(item_id) if ds != null and ds.has_method("get_item") else null

func _local_pid() -> String:
	var pm := get_tree().root.get_node_or_null("PlayerManager")
	return str(pm.get_local_player_id()) if pm != null else ""

## The HUD Compass: under the HUD's WaypointUI, or found by name anywhere.
func _find_compass():
	var hud = get_tree().current_scene.get_node_or_null("HudLayer") if get_tree().current_scene else null
	if hud != null:
		var direct = hud.get_node_or_null("Compass")
		if direct != null:
			return direct
	return get_tree().root.find_child("Compass", true, false)

func _finish() -> void:
	print("%s %d passed, %d failed%s" % [title(), _pass, _fail, _fail_flags if _fail_flags else ""])
	await get_tree().process_frame
	get_tree().quit(0 if _fail == 0 else 1)

## The player's forward direction on the XZ plane (stable regardless of pitch).
func _forward(player) -> Vector3:
	var f: Vector3 = -player.global_transform.basis.z
	f.y = 0.0
	return f.normalized() if f.length() > 0.001 else Vector3.FORWARD

func _key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := InputEventKey.new()
	up.keycode = code
	up.physical_keycode = code
	up.pressed = false
	Input.parse_input_event(up)

## Wall-clock settle: under xvfb + llvmpipe the world renders at ~1-2 fps, so a
## frame-counted settle is time dilation (see globe_driver_runner.gd).
func _settle(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _shot(stage_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("/tmp/play/%s.png" % stage_name)
		print("  shot: /tmp/play/%s.png" % stage_name)
