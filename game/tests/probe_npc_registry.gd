## probe_npc_registry.gd - dump entity registry state after boot.
extends SceneTree

var _t := 0.0
var _done := false

const Receipts = preload("res://tests/support/test_receipts.gd")
var _passes: int = 0
var _fails: int = 0


## A census is only useful if it says whether what it counted is right, so
## every probe here asserts the invariant it measures and exits non-zero when
## it does not hold. `Receipts.finish` also refuses a run with zero checks.
func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails += 1
		print("FAIL: %s -- %s" % [label, detail])

func _initialize() -> void:
	change_scene_to_file("res://ui/menus/main_menu.tscn")
	# NPC registry content lives in the planar world; pin the shape.
	ProjectSettings.set_setting("synmergia/world/shape", "planar")

var _steps := {
	1.0: false,
	1.6: false,
	2.2: false,
	2.8: false,
	3.4: false,
	3.8: false,
}

func _process(delta: float) -> bool:
	_t += delta
	# Journey: Start -> offline profile -> lobby create -> select -> play. The
	# guest door was retired in favour of the offline profile; this probe kept
	# pressing a button that no longer existed and died on Login.
	# -> play. Each press advances exactly one hop, so fire repeatedly.
	for step_t in [1.0, 1.6, 2.2, 2.8]:
		if _t >= step_t and not _steps[step_t]:
			_steps[step_t] = true
			if current_scene and current_scene.name == "MainMenu":
				var sb: Button = current_scene.get_node_or_null("MenuButtons/StartButton")
				if sb and not sb.disabled:
					sb.pressed.emit()
			elif current_scene and current_scene.name == "Login":
				var gb: Button = current_scene.get_node_or_null("Center/Panel/Form/Buttons/OfflineButton")
				if gb and not gb.disabled:
					gb.pressed.emit()
			elif current_scene and current_scene.name == "Lobby":
				var cb: Button = current_scene.get_node_or_null("Center/Panel/VBox/Buttons/CreateButton")
				if cb and not cb.disabled:
					cb.pressed.emit()
	if _t >= 3.4 and not _steps[3.4]:
		_steps[3.4] = true
		if current_scene and current_scene.name == "CharacterSelect" and current_scene.has_method("_auto_select"):
			current_scene._auto_select()
	if _t >= 3.8 and not _steps[3.8]:
		_steps[3.8] = true
		if current_scene and current_scene.has_method("_auto_play"):
			current_scene._auto_play()
	if _t < 6.0 or _done:
		return false
	_done = true
	var es := root.get_node_or_null("EntityService")
	if es == null:
		print("PROBE: no EntityService")
		quit(1)
		return false
	var all: Array = es.get_all_entities()
	print("PROBE: get_all_entities() count = ", all.size())
	for e in all:
		var valid := is_instance_valid(e)
		var etype := str(e.get("entity_type")) if valid and "entity_type" in e else "n/a"
		var ename := str(e.display_name) if valid and "display_name" in e else "n/a"
		var eid := str(e.entity_id) if valid and "entity_id" in e else "n/a"
		var has_npcdata: bool = valid and "npc_data" in e and e.npc_data != null
		var inside_tree: bool = valid and e.is_inside_tree()
		print("PROBE entity: id=%s name=%s type=%s npc_data=%s in_tree=%s valid=%s" % [eid, ename, etype, str(has_npcdata), str(inside_tree), str(valid)])
	var npcs: Array = es.get_all_npcs() if es.has_method("get_all_npcs") else []
	print("PROBE: get_all_npcs() count = ", npcs.size())
	# The dump's own integrity laws, and the count. The old header said the
	# count could not be asserted because the headless journey "ends on Login
	# with no world bodies" -- that was the retired GuestButton, not a law: the
	# journey walks the offline door now and lands in a world with 19+ bodies,
	# so a zero here is a broken front door, not an expectation.
	var valid_all := true
	var ids := {}
	for e in all:
		if not is_instance_valid(e):
			valid_all = false
			continue
		ids[str(e.get("entity_id"))] = true
	_check("the front door reached a population (entities > 0)", all.size() > 0,
		"count=%d scene=%s" % [all.size(), str(current_scene.name) if current_scene else "<none>"])
	_check("EntityService answered the registry", es != null, "count=%d" % all.size())
	_check("every registered entity is a live instance", valid_all, "count=%d" % all.size())
	_check("entity ids are unique", ids.size() == all.size(),
		"ids=%d count=%d" % [ids.size(), all.size()])
	_check("the NPC list is a subset of the registry", npcs.size() <= all.size(),
		"npcs=%d all=%d" % [npcs.size(), all.size()])
	# Where does the scene tree hold NPCs?
	var world := current_scene
	if world:
		print("PROBE: current_scene = ", world.name)
		for group_name in ["npcs", "entities"]:
			print("PROBE group '%s': %d nodes" % [group_name, world.get_tree().get_nodes_in_group(group_name).size()])
	Receipts.finish(_passes, _fails, "npc registry probe")
	return false
