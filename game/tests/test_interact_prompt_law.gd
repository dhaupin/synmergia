## test_interact_prompt_law - THE FIRST INSTRUCTION THE WORLD GIVES ANSWERS HOW.
##
## A brand-new player's first in-world instruction is the quest tracker's
## "Talk to Village Elder" (quest_main_awakening). Before this law the HUD's
## E-prompt only asked the Concord PROP groups, so standing two metres from the
## elder the bottom-centre prompt stayed hidden: the one thing the game told the
## player to do had no on-screen how, and the elder's own
## get_interaction_prompt() -- which had existed all along -- had no reader on
## the globe. Worse, that read only understood the `offering` ref shape, so the
## canonical INLINE record a NPC ships (`{"type": "dialogue", ...}`) answered
## the generic "[E] Interact".
##
## The legs:
##   1. WORDS: a real elder record answers "[E] Talk to Village Elder" (inline
##      dialogue), a vendor keeps its venue verb, an `offering` ref still
##      resolves, and an include-less body names itself.
##   2. THE GLOBE BODY: out of reach the prompt is "", in reach it is the
##      elder's own words, and the press opens the menu for the SAME body the
##      prompt named (one resolver, so the prompt and the key cannot disagree).
##   3. THE HUD: the InteractPrompt label shows those words, and the accessible
##      name a screen reader hears is the same sentence.
##   4. ONE SHAPE: every body that answers a prompt speaks the key hint and a
##      name -- a guard answered a bare "Talk" in the plaza, so the HUD named
##      neither the key nor the body standing in front of the player.
##
## Classes are loaded at RUNTIME: a parse-time reference to the NPC entity
## compiles that script before the autoloads exist, and the bare `DataService`
## inside it fails the whole test ("Identifier not found: DataService").
##
## Run: godot --headless --path game --script res://tests/test_interact_prompt_law.gd
extends SceneTree

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const NPC_SCRIPT := "res://core/entities/npc_entity.gd"
const NPC_DATA_SCRIPT := "res://core/schemas/npc_data.gd"
const ENTITY_SCRIPT := "res://core/entities/entity.gd"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const ELDER_ID: String = "npc_village_elder"
const ELDER_WORDS: String = "[E] Talk to Village Elder"

var _passed := 0
var _failed := 0
var _npc_type: int = 0


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_ok(msg)
	else:
		_fail(msg)
	return cond


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("--- INTERACT PROMPT LAW RECEIPT ---")
	await process_frame
	_npc_type = int(load(ENTITY_SCRIPT).EntityType.NPC)

	_leg_words()
	_leg_one_shape()
	await _leg_globe_body()

	print("=== INTERACT PROMPT LAW RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)



## Every prompt answers the same shape the press answers: the key hint ("[E] ")
## and, wherever the verb is generic, the body's own name. A source scan over
## every implementer is the only way to see a body this receipt never spawns --
## guard.gd is the defect that proved it, standing six metres from the plaza.
func _leg_one_shape() -> void:
	print("- one shape")
	var seen := 0
	for dir_path in ["res://core/entities", "res://entities"]:
		var dir := DirAccess.open(dir_path)
		if dir == null:
			continue
		for file_name in dir.get_files():
			if not file_name.ends_with(".gd"):
				continue
			var src := FileAccess.get_file_as_string(dir_path.path_join(file_name))
			if src.find("func get_interaction_prompt") < 0:
				continue
			seen += 1
			var body := _function_body(src, "func get_interaction_prompt")
			_check(body.find("\"[E] ") >= 0, "%s's prompt speaks the key hint" % file_name)
	_check(seen >= 10, "the scan sees every prompt owner (got %d files)" % seen)
	var guard = load("res://entities/guard.gd").new()
	guard.display_name = "Town Guard"
	var guard_words := str(guard.get_interaction_prompt())
	_check(guard_words == "[E] Talk to Town Guard", "a guard names the body and the key (got '%s')" % guard_words)
	guard.free()


## The lines under `header` whose indentation is deeper than the header's own.
func _function_body(src: String, header: String) -> String:
	var lines := src.split("\n")
	var start := -1
	for i in lines.size():
		if lines[i].strip_edges().begins_with(header):
			start = i
			break
	if start < 0:
		return ""
	var base := _lead(lines[start])
	var body := ""
	for i in range(start + 1, lines.size()):
		var line: String = lines[i]
		if line.strip_edges() == "":
			body += line + "\n"
			continue
		if _lead(line).length() <= base.length():
			break
		body += line + "\n"
	return body


func _lead(line: String) -> String:
	var i := 0
	while i < line.length() and (line[i] == "\t" or line[i] == " "):
		i += 1
	return line.substr(0, i)


func _data_service() -> Node:
	return root.get_node_or_null("DataService")


func _npc_data(npc_id: String):
	var ds := _data_service()
	if ds == null or not ds.has_method("get_npc"):
		return null
	return ds.get_npc(npc_id)


## A real NPC body carrying a real NPCData record -- the same configuration
## SpawnService.spawn_npc_entity writes -- with no tree and no scene, because
## the words read the record alone.
func _body_for(npc_id: String):
	var data = _npc_data(npc_id)
	if data == null:
		return null
	var entity = load(NPC_SCRIPT).new()
	entity.npc_data = data
	entity.entity_id = str(data.id)
	entity.display_name = str(data.display_name)
	entity.entity_type = _npc_type
	return entity


func _leg_words() -> void:
	print("- words")
	var elder = _body_for(ELDER_ID)
	if _check(elder != null, "the elder record loads"):
		var words := str(elder.get_interaction_prompt())
		_check(words == ELDER_WORDS,
				"the elder's inline dialogue record answers '%s' (got '%s')" % [ELDER_WORDS, words])
		elder.free()

	# A vendor keeps its authored venue verb: the press opens the shop, not a
	# conversation, so naming the body there would be the wrong sentence. No NPC
	# record in the catalog authors a vendor as its FIRST include (vendors reach
	# the prompt through an `offering` ref), so the shape is authored here.
	var vendor = load(NPC_SCRIPT).new()
	vendor.npc_data = load(NPC_DATA_SCRIPT).new()
	var vendor_includes: Array[Dictionary] = [{"type": "vendor"}]
	vendor.npc_data.includes = vendor_includes
	vendor.display_name = "Receipt Vendor"
	vendor.entity_type = _npc_type
	var vendor_words := str(vendor.get_interaction_prompt())
	_check(vendor_words == "[E] Open Shop", "a vendor keeps its venue verb (got '%s')" % vendor_words)
	vendor.free()

	# The ref shape still resolves through the same door.
	var ref_id: String = _first_npc_of_kind("offering")
	if ref_id != "":
		var offered = _body_for(ref_id)
		if _check(offered != null, "an offering-ref record loads (%s)" % ref_id):
			var words := str(offered.get_interaction_prompt())
			_check(words.begins_with("[E] ") and words != "[E] Interact",
					"an offering ref still resolves to its own verb (got '%s')" % words)
			offered.free()
	else:
		_fail("no offering-ref NPC in the catalog to prove the ref shape")

	# A body with no includes at all still says something a player can act on,
	# and it names the body rather than a bare verb.
	var bare = load(NPC_SCRIPT).new()
	bare.npc_data = load(NPC_DATA_SCRIPT).new()
	bare.display_name = "Receipt Peddler"
	bare.entity_type = _npc_type
	var bare_words := str(bare.get_interaction_prompt())
	_check(bare_words == "[E] Talk to Receipt Peddler",
			"an include-less body names itself (got '%s')" % bare_words)
	bare.free()

	# NEGATIVE CONTROL for the words leg: the name is the body's own, not a
	# literal the test is holding.
	var renamed = _body_for(ELDER_ID)
	if renamed != null:
		renamed.display_name = "Receipt Stranger"
		var renamed_words := str(renamed.get_interaction_prompt())
		_check(renamed_words == "[E] Talk to Receipt Stranger",
				"the words follow the body's own name (got '%s')" % renamed_words)
		renamed.free()


## The first NPC id in the catalog whose authored primary include has `kind`.
func _first_npc_of_kind(kind: String) -> String:
	var ds := _data_service()
	if ds == null or not ds.has_method("get_all_npcs"):
		return ""
	for data in ds.get_all_npcs():
		if data == null or not ("includes" in data) or data.includes.is_empty():
			continue
		var first: Dictionary = data.includes[0]
		if str(first.get("type", "")) == kind:
			return str(data.id)
	return ""


func _leg_globe_body() -> void:
	print("- globe body")
	ProjectSettings.set_setting(RADIUS_SETTING, 100.0)
	var packed: PackedScene = load(GLOBE_SCENE)
	if not _check(packed != null and packed.can_instantiate(), "globe scene loads"):
		return
	var globe = packed.instantiate()
	root.add_child(globe)
	# The HUD reads the hero off `current_scene`, which is what a real scene
	# change sets; a bare add_child leaves it null and the prompt label blind.
	current_scene = globe
	var deadline: int = Time.get_ticks_msec() + 60000
	while not globe.has_meta("boot_waves_done_ms") and Time.get_ticks_msec() < deadline:
		await process_frame
	if not _check(globe.has_meta("boot_waves_done_ms"), "the boot waves finish (the world dresses)"):
		globe.queue_free()
		return
	var clipmap = globe.get("clipmap")
	var drain_deadline: int = Time.get_ticks_msec() + 60000
	while clipmap != null and clipmap.mesh_pending() > 0 and Time.get_ticks_msec() < drain_deadline:
		await process_frame
	await process_frame

	var player = globe.get("player")
	if not _check(player != null and player is Node3D, "the globe boots a local body"):
		globe.queue_free()
		return
	var elder = _live_elder()
	if not _check(elder != null, "the world spawns the Village Elder body"):
		globe.queue_free()
		return
	var tm = root.get_node_or_null("TargetingManager")
	if not _check(tm != null, "TargetingManager is mounted"):
		globe.queue_free()
		return
	tm.clear_target()

	var body: Node3D = player
	var saved: Vector3 = body.global_position

	# NEGATIVE CONTROL FIRST: far from every body the prompt is empty. The
	# spawn plaza itself can sit beside a Concord prop, so park the body well
	# clear of the town (the prop legs are distance-only too).
	body.global_position = elder.global_position + Vector3(0.0, 0.0, 90.0)
	var far_prompt := str(player.call("nearest_interact_prompt"))
	_check(far_prompt == "", "no body in reach = no prompt (got '%s')" % far_prompt)

	# IN REACH: the elder's own words -- the same sentence the tracker's
	# instruction needs a key for.
	body.global_position = elder.global_position + Vector3(0.0, 1.0, 2.5)
	var prompt := str(player.call("nearest_interact_prompt"))
	_check(prompt == ELDER_WORDS, "in reach the prompt names the elder (got '%s')" % prompt)

	# ONE RESOLVER: the press opens the menu for the body the prompt named.
	var opened: bool = bool(player.call("_try_target_context_interact"))
	_check(opened, "a press in reach opens the context menu")
	var cur = tm.get_current_target()
	var target_name: String = str(cur.display_name) if cur != null else "none"
	_check(cur != null and target_name == "Village Elder",
			"the menu's target is the body the prompt named (got '%s')" % target_name)

	# THE HUD shows it: one label, the same words, and a screen reader hears the
	# sentence rather than the label's job description.
	var hud = globe.get_node_or_null("HudLayer")
	if _check(hud != null, "the globe mounts the HUD layer"):
		# A HUD in play is visible (GameManager hides it outside play) and the
		# body stands still beside the elder; both are fixture state a real
		# session has, so the read below measures the prompt law.
		hud.visible = true
		body.set_physics_process(false)
		body.global_position = elder.global_position + Vector3(0.0, 1.0, 2.5)
		await process_frame
		await process_frame
		var label = hud.get_node_or_null("InteractPrompt")
		if _check(label != null, "the HUD mounts the InteractPrompt label"):
			await process_frame
			_check(bool(label.visible) and str(label.text) == ELDER_WORDS,
					"the prompt is drawn with the elder's words (visible=%s text='%s')" % [
							str(label.visible), str(label.text)])
			_check(str(label.get("accessibility_name")) == ELDER_WORDS,
					"a screen reader hears the prompt itself (got '%s')" % str(label.get("accessibility_name")))
		body.set_physics_process(true)

	body.global_position = saved
	globe.queue_free()
	await process_frame


## The live elder body the world spawned (by record id, then by name) -- found
## by the record it carries, so no class is referenced at parse time.
func _live_elder():
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if "npc_data" in n and n.npc_data != null:
			if str(n.npc_data.id) == ELDER_ID or str(n.display_name) == "Village Elder":
				return n
		for child in n.get_children():
			stack.append(child)
	return null
