## probe_quest_flake.gd - the round-6 journey, then a real quest cycle.
##
## This began as a one-shot diagnostic for a quests-panel flake and had been
## red in CI for months: it pressed the GUEST button, which login.gd retired
## ("every account is email-bound; there is no guest door"), so it stopped at
## scene=Login with no player and exited 1 -- a setup failure masquerading as a
## quest bug. The journey is the same path play_full_flow takes now: register
## through the form (the email gate included), create a character, play.
##
## What it proves once it reaches the world:
##   1. the starter zone has offering NPCs, and at least one offers quests;
##   2. every quest id those NPCs advertise RESOLVES to a QuestData record
##      (a dangling offering is a dead hook, not a visible bug);
##   3. the player's own target law resolves the NPC's data by entity id --
##      this is the identity the old flake was about;
##   4. a starter-zone quest can be ACCEPTED, its objectives PROGRESS, and it
##      can be turned IN, each step asserted on the service's own state.
##
## Exit 0 = every leg passed. Exit 1 = a real failure, printed by name.
extends SceneTree

var _pass := 0
var _fail := 0

## character_select.gd's @onready reads $SpeciesScroll/List/SpeciesContainer;
## the old bare "SpeciesContainer" path matched nothing.
const SPECIES_CONTAINER_PATH: String = "SpeciesScroll/List/SpeciesContainer"

func _initialize() -> void:
	print("=== QUEST FLOW PROBE ===")
	# The classic starter beats live in the planar scene; pin the shape so the
	# shipped spherical default does not change the walk under this probe.
	ProjectSettings.set_setting("synmergia/world/shape", "planar")
	var err := change_scene_to_file("res://ui/menus/main_menu.tscn")
	if err != OK:
		print("  FAIL: could not open main_menu.tscn (err %d)" % err)
		quit(1)
		return
	await _run()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	if _fail > 0:
		print("QUEST PROBE FAILED")
		quit(1)
	else:
		print("QUEST PROBE OK")
		quit(0)

## ------------------------------------------------------------- framework

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])

func _scene() -> Node:
	return current_scene

func _scene_name() -> String:
	return current_scene.name if current_scene != null else "null"

func _press(node_path: String) -> void:
	var s := _scene()
	var btn: Button = s.get_node_or_null(node_path) if s != null else null
	if btn != null and not btn.disabled:
		btn.pressed.emit()

## Frame-poll for a scene by name. A transition is asynchronous (threaded load
## + a minimum on-screen time), so waiting for the NAME beats a sleep tuned to
## one machine's speed.
func _await_scene(scene_name: String, timeout_s: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if _scene_name() == scene_name:
			await process_frame
			return true
		await process_frame
	return _scene_name() == scene_name

func _player() -> Node:
	var es := root.get_node_or_null("EntityService")
	if es != null and es.has_method("get_all_entities"):
		for e in es.get_all_entities():
			if is_instance_valid(e) and "is_local_player" in e and e.is_local_player:
				return e
	if current_scene == null:
		return null
	return current_scene.get_node_or_null("Player")

## ------------------------------------------------------------- the journey

func _run() -> void:
	await _await_scene("MainMenu", 20.0)
	_ok("main menu is current scene", _scene_name() == "MainMenu", "(scene %s)" % _scene_name())

	_press("MenuButtons/StartButton")
	await _await_scene("Login", 25.0)
	_ok("login reached via Start", _scene_name() == "Login", "(scene %s)" % _scene_name())
	if _scene_name() != "Login":
		return
	await _register_through_the_form()
	await _await_scene("Lobby", 40.0)
	_ok("lobby reached after registering", _scene_name() == "Lobby", "(scene %s)" % _scene_name())
	if _scene_name() != "Lobby":
		return
	_press("Center/Panel/VBox/Buttons/CreateButton")
	await _await_scene("CharacterSelect", 25.0)
	_ok("character select reached", _scene_name() == "CharacterSelect", "(scene %s)" % _scene_name())
	if _scene_name() != "CharacterSelect":
		return
	await _pick_species_and_class()
	var s := _scene()
	var play: Button = s.get_node_or_null("PlayButton") if s != null else null
	_ok("play button enabled after class pick", play != null and not play.disabled)
	if play != null and not play.disabled:
		play.pressed.emit()
	await _await_scene("GlobeWorld", 150.0)
	_ok("world loaded via character select", _scene_name() == "GlobeWorld", "(scene %s)" % _scene_name())
	if _scene_name() != "GlobeWorld":
		return
	await process_frame
	await quest_legs()

## Guest play is retired, so the only door is a real account: flip the form to
## REGISTER, fill every field (register() has required an email since accounts
## became email-bound), submit.
func _register_through_the_form() -> void:
	var s := _scene()
	var mode: Button = s.get_node_or_null("Center/Panel/Form/Buttons/RegisterButton") if s != null else null
	if mode != null:
		mode.pressed.emit()
		await process_frame
	s = _scene()
	var uname: LineEdit = s.get_node_or_null("Center/Panel/Form/UsernameField") if s != null else null
	var passwd: LineEdit = s.get_node_or_null("Center/Panel/Form/PasswordField") if s != null else null
	var dname: LineEdit = s.get_node_or_null("Center/Panel/Form/DisplayNameField") if s != null else null
	var email: LineEdit = s.get_node_or_null("Center/Panel/Form/EmailField") if s != null else null
	_ok("register form present", uname != null and passwd != null and email != null)
	if uname == null or passwd == null or email == null:
		return
	var acc := "questprobe_%d" % (int(Time.get_unix_time_from_system()) % 1000000)
	uname.text = acc
	passwd.text = "hunter2hunter2"
	if dname != null:
		dname.text = "Questline"
	email.text = "%s@example.com" % acc
	print("  [journey] registering '%s' through the form" % acc)
	_press("Center/Panel/Form/Buttons/LoginButton")

func _pick_species_and_class() -> void:
	var s := _scene()
	var container: Node = s.get_node_or_null(SPECIES_CONTAINER_PATH) if s != null else null
	_ok("species cards rendered", container != null and container.get_child_count() > 0,
		"(%d card(s))" % (container.get_child_count() if container != null else 0))
	if container == null or container.get_child_count() == 0:
		return
	var card: Node = container.get_child(0)
	var btn: Button = card.get_node_or_null("Margin/VBox/SelectBtn")
	if btn != null:
		btn.pressed.emit()
	await process_frame
	await process_frame
	s = _scene()
	container = s.get_node_or_null(SPECIES_CONTAINER_PATH) if s != null else null
	_ok("class cards rendered after species pick", container != null and container.get_child_count() > 0,
		"(%d card(s))" % (container.get_child_count() if container != null else 0))
	if container == null:
		return
	for ch in container.get_children():
		if ch.get_script() != null and ch.has_node("Margin/VBox/SelectBtn"):
			var cbtn: Button = ch.get_node("Margin/VBox/SelectBtn")
			cbtn.pressed.emit()
			return
	await process_frame

## ------------------------------------------------------------- the quests

## The quest ids an NPC advertises, from BOTH shapes the data uses: an inline
## {"type": "quest", "quest_ids": [...]} and an {"type": "offering",
## "ref_id": ...} pointing at a data/npc_offerings record.
## Frame-poll for the offering NPCs. The world places them during its own
## boot, which can land a few frames after the scene name changes.
func _await_offering_npcs(timeout_s: float) -> Array:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while true:
		var live: Array = []
		for n in get_nodes_in_group("offering_npcs"):
			if is_instance_valid(n) and "npc_data" in n and n.npc_data != null:
				live.append(n)
		if not live.is_empty() or Time.get_ticks_msec() >= deadline:
			return live
		await process_frame
	return []

func _quest_ids_of(npc_data) -> Array:
	var out: Array = []
	var includes: Array = npc_data.get("includes") if "includes" in npc_data else []
	for inc in includes:
		if not inc is Dictionary:
			continue
		var kind := str(inc.get("type", ""))
		if kind == "quest":
			for qid in inc.get("quest_ids", []):
				out.append(str(qid))
		elif kind == "offering":
			var res := load("res://data/npc_offerings/%s.tres" % str(inc.get("ref_id", "")))
			if res != null and str(res.get("type")) == "quest":
				for qid in res.get("quest_ids"):
					out.append(str(qid))
	return out

func quest_legs() -> void:
	var p := _player()
	_ok("player present after the journey", p != null)
	if p == null:
		return
	var qs := root.get_node_or_null("QuestService")
	var ds := root.get_node_or_null("DataService")
	_ok("QuestService present", qs != null)
	_ok("DataService present", ds != null)
	if qs == null or ds == null:
		return

	# 1. The starter zone actually places NPCs that offer quests.
	var npcs := await _await_offering_npcs(8.0)
	_ok("the world placed its own offering NPCs", not npcs.is_empty(), "(%d NPC(s))" % npcs.size())
	if npcs.is_empty():
		# DIAGNOSTIC ONLY. If re-running the shared spawn path fills the world,
		# the boot order is the bug (spawn_all_offering_npcs can run before the
		# login scene change frees the NPCs parented to the old scene). The leg
		# above already failed, so this cannot hide it -- it only tells you why.
		var sp = root.get_node_or_null("SpawnService")
		if sp != null and sp.has_method("spawn_all_offering_npcs"):
			sp.call("spawn_all_offering_npcs")
			var again := await _await_offering_npcs(10.0)
			print("  [quests] world boot placed 0 offering NPCs; re-running the shared spawn path placed %d" % again.size())
			npcs = again
	_ok("starter zone has offering NPCs", not npcs.is_empty(), "(%d NPC(s))" % npcs.size())
	var quest_npcs: Array = []
	for n in npcs:
		if n.npc_data.has_method("has_offering") and n.npc_data.has_offering("quest"):
			quest_npcs.append(n)
	_ok("at least one NPC offers quests", not quest_npcs.is_empty(),
		"(%d of %d)" % [quest_npcs.size(), npcs.size()])
	if quest_npcs.is_empty():
		return
	var npc: Node = quest_npcs[0]
	print("  [quests] first quest NPC: entity_id=%s data=%s" % [str(npc.entity_id), str(npc.npc_data.id)])

	# 2. Every advertised quest id resolves -- a dangling offering is a dead
	# hook that no player can ever see fail.
	var ids: Array = []
	for n in quest_npcs:
		for qid in _quest_ids_of(n.npc_data):
			if not ids.has(qid):
				ids.append(qid)
	var dangling: Array = []
	for qid in ids:
		if ds.get_quest(qid) == null:
			dangling.append(qid)
	_ok("every offered quest id resolves to a record", dangling.is_empty(),
		"(%d id(s), dangling: %s)" % [ids.size(), ", ".join(dangling) if not dangling.is_empty() else "none"])
	_ok("the starter zone offers at least one quest", not ids.is_empty())

	# 3. The player's own target law resolves the NPC's data by entity id. This
	# is the identity the original flake was chasing (a stale entity id looked
	# like "the NPC has no quests").
	if p.has_method("_npc_data_for_target"):
		var resolved = p.call("_npc_data_for_target", str(npc.entity_id))
		_ok("player target law resolves the quest NPC", resolved != null and str(resolved.id) == str(npc.npc_data.id),
			"(got %s, expected %s)" % [str(resolved.id) if resolved != null else "null", str(npc.npc_data.id)])
	else:
		_ok("player exposes the target law (_npc_data_for_target)", false)

	# 4. Accept -> progress -> turn in, asserted on the service's own state.
	var pid := str(p.entity_id)
	var accepted := ""
	for qid in ids:
		if qs.accept_quest(pid, qid):
			accepted = qid
			break
	_ok("a starter-zone quest can be accepted at this level", accepted != "",
		"(tried: %s)" % ", ".join(ids))
	if accepted == "":
		return
	var active: Array = qs.get_active_quests(pid)
	_ok("accepted quest is active", active.has(accepted), "(%s)" % accepted)

	var rec: Dictionary = qs.get_player_quests(pid).get(accepted, {})
	var objectives: Array = rec.get("objectives", [])
	_ok("accepted quest carries objectives", not objectives.is_empty(), "(%d)" % objectives.size())
	for obj in objectives:
		if not obj is Dictionary:
			continue
		qs.update_quest_progress(pid, int(obj.get("type", 0)), str(obj.get("target", "")),
			int(obj.get("required", 1)))
	var progress: Dictionary = qs.get_quest_progress(pid, accepted)
	var objs_after: Array = progress.get("objectives", [])
	var incomplete: Array = []
	for obj in objs_after:
		if not obj is Dictionary:
			continue
		if not bool(obj.get("completed", false)) and not bool(obj.get("optional", false)):
			incomplete.append(str(obj.get("id", "?")))
	_ok("every required objective reaches its target", incomplete.is_empty(),
		"(incomplete: %s)" % (", ".join(incomplete) if not incomplete.is_empty() else "none"))
	_ok("a completed quest leaves the active list", not qs.get_active_quests(pid).has(accepted))

	var turned_in: bool = qs.turn_in_quest(pid, accepted)
	_ok("a completed quest can be turned in", turned_in, "(%s)" % accepted)
