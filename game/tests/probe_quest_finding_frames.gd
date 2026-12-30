## probe_quest_finding_frames.gd -- rendered receipt for Round 23 quest finding.
##
## Mounts the REAL QuestUI journal, WorldMap, FactionUI and the production
## QuestGiverMarker Label3D, and saves the frames a player sees:
##   round23_journal_active_icons.png    ACTIVE tab with a quest row icon and the
##                                       detail header QuestIcon + Where line
##   round23_journal_complete_icons.png  COMPLETE tab with icons on finished
##                                       chain rows and the detail header
##   round23_giver_marker_on.png         3D NPC with the gold "!" badge while
##                                       the giver offers the Sea chain
##   round23_giver_marker_off.png        the same NPC after accepting the chain
##                                       (badge hidden)
##   round23_map_active_marker.png       full map with the active quest pin
##   round23_faction_before.png          FactionUI Human Alliance at 0 rep
##   round23_faction_after.png           FactionUI after the Gull chain pays +25
## Needs a real renderer (Mesa lavapipe under Xvfb); --headless draws nothing,
## so this is a pixel receipt pinned in [untriaged], not a set member.
##
## Run:
##   SYN_QUEST_FRAME_DIR=.../round23_frames \
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_quest_finding_frames.gd
extends SceneTree

const QuestData = preload("res://core/schemas/quest_data.gd")
const PID := "round23_frame_player"
var _out_dir := ""
var _pass: int = 0
var _fail: int = 0
var _qs: Node = null
var _pm: Node = null
var _ds: Node = null
var _fsvc: Node = null
var _ui = null
var _fake = null
var _prev_local = null
var _theme_before: Theme = null
var _size_before := Vector2i.ZERO
var _saved_factions: Dictionary = {}
var _saved_reps: Dictionary = {}
var _saved_wars: Dictionary = {}
var _saved_cooldowns: Dictionary = {}
var _world: Node3D = null
var _marker_host: Node3D = null
var _marker_label: Label3D = null
var _overlay_layer: CanvasLayer = null
var _overlay_caption: Label = null

func _initialize() -> void:
	call_deferred("_run")

func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % msg)
	else:
		_fail += 1
		print("  [FAIL] %s" % msg)

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func _save(img: Image, file_name: String) -> void:
	var path: String = _out_dir.path_join(file_name)
	_assert(img.save_png(path) == OK, "saved %s (%dx%d)" % [file_name, img.get_width(), img.get_height()])

func _texts(node: Node, out: Array) -> Array:
	if node == null:
		return out
	if node is Label:
		out.append(str((node as Label).text))
	elif node is RichTextLabel:
		out.append(str((node as RichTextLabel).text))
	for c in node.get_children():
		_texts(c, out)
	return out

func _any_contains(lines: Array, needle: String) -> bool:
	for line in lines:
		if str(line).find(needle) >= 0:
			return true
	return false

func _setup_theme_and_backdrop() -> CanvasLayer:
	var UITheme = load("res://ui/core/ui_theme.gd")
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame
	var layer := CanvasLayer.new()
	layer.name = "FindingBackdrop"
	layer.layer = -5
	root.add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.09, 0.11, 0.15)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(backdrop)
	return layer

func _build_world() -> void:
	_world = Node3D.new()
	_world.name = "FindingWorld"
	root.add_child(_world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.08, 0.12, 0.18)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.7)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	_world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 35, 0)
	sun.light_energy = 1.2
	_world.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 2.5, 3.4)
	_world.add_child(cam)
	cam.look_at(Vector3(0.0, 2.3, 0.0))
	cam.current = true
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12, 12)
	ground.mesh = plane
	ground.position = Vector3(0, 0, 0)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.16, 0.22, 0.2)
	ground.material_override = gmat
	_world.add_child(ground)
	var script := GDScript.new()
	script.source_code = "extends Node3D\nvar npc_data = null\nvar entity_id: String = ''\n"
	script.reload()
	_marker_host = script.new()
	_marker_host.name = "CorwinFindingFrameHost"
	_marker_host.npc_data = _ds.get_npc("npc_sundered_wreck_diver")
	_marker_host.entity_id = "npc_sundered_wreck_diver"
	_world.add_child(_marker_host)
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.45
	capsule.height = 1.9
	body.mesh = capsule
	body.position = Vector3(0, 0.95, 0)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.35, 0.42, 0.5)
	body.material_override = bmat
	_marker_host.add_child(body)
	var name_label := Label3D.new()
	name_label.name = "NameLabel"
	name_label.text = str(_marker_host.npc_data.display_name)
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.font_size = 28
	name_label.outline_size = 8
	name_label.pixel_size = 0.008
	name_label.position = Vector3(0, 2.4, 0)
	name_label.modulate = Color(0.9, 0.95, 1.0)
	_marker_host.add_child(name_label)
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.name = "FindingCaptionLayer"
	_overlay_layer.layer = 5
	root.add_child(_overlay_layer)
	_overlay_caption = Label.new()
	_overlay_caption.name = "FindingCaption"
	_overlay_caption.position = Vector2(28, 24)
	_overlay_caption.add_theme_font_size_override("font_size", 24)
	_overlay_caption.add_theme_color_override("font_color", Color(1, 0.86, 0.4))
	_overlay_caption.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_overlay_caption.add_theme_constant_override("outline_size", 6)
	_overlay_layer.add_child(_overlay_caption)

func _run() -> void:
	_out_dir = OS.get_environment("SYN_QUEST_FRAME_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/round23_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await process_frame
	await process_frame
	_qs = root.get_node_or_null("QuestService")
	_pm = root.get_node_or_null("PlayerManager")
	_ds = root.get_node_or_null("DataService")
	_fsvc = root.get_node_or_null("FactionManager")
	_assert(_qs != null and _pm != null and _ds != null and _fsvc != null,
		"QuestService, PlayerManager, DataService and FactionManager are present")
	if _qs == null or _pm == null or _ds == null or _fsvc == null:
		_finish()
		return
	var marker_script: GDScript = load("res://core/world/quest_giver_marker.gd")
	var pins_script: GDScript = load("res://core/world/quest_map_pins.gd")
	_assert(marker_script != null and pins_script != null, "quest giver marker and map pin scripts load")

	# Save/restore FactionManager and load the four real factions for FactionUI.
	_saved_factions = _fsvc._factions.duplicate()
	_saved_reps = _fsvc._player_reputations.duplicate(true)
	_saved_wars = _fsvc._active_wars.duplicate(true)
	_saved_cooldowns = _fsvc._war_cooldowns.duplicate()
	_fsvc._factions.clear()
	_fsvc._player_reputations.clear()
	_fsvc._active_wars.clear()
	_fsvc._war_cooldowns.clear()
	for path in ["res://data/factions/faction_human.tres", "res://data/factions/faction_akkan.tres", "res://data/factions/faction_neutral.tres", "res://data/factions/faction_synthetic.tres"]:
		var fres = load(path)
		if fres != null:
			_fsvc.register_faction(fres)

	_qs._player_quests.erase(PID)
	_qs._persist_player_quests(PID)
	_fake = load("res://core/entities/entity.gd").new()
	_fake.entity_id = PID
	if "level" in _fake:
		_fake.level = 10
	_prev_local = _pm.local_player
	_pm.local_player = _fake

	var backdrop_layer: CanvasLayer = await _setup_theme_and_backdrop()

	# --- Journal frames -------------------------------------------------------
	var layer := CanvasLayer.new()
	layer.name = "QuestFindingJournalLayer"
	root.add_child(layer)
	var script: Script = load("res://ui/components/quest_ui.gd")
	_ui = script.new()
	_ui.name = "QuestFindingJournal"
	layer.add_child(_ui)
	await _frames(2)

	_assert(bool(_qs.accept_quest(PID, "quest_gull_cliff_count", "npc_gull_cairn_watcher")), "Gull step 1 accepts")
	_qs.update_quest_progress(PID, QuestData.ObjectiveType.KILL, "coast_pecker", 1)
	_ui.open(PID)
	await _frames(4)
	_ui._on_tab_clicked(0)
	await _frames(1)
	_ui._on_quest_selected("quest_gull_cliff_count")
	await _frames(6)
	var active_icon: TextureRect = _ui._quest_detail.get_node_or_null("QuestIcon") as TextureRect
	var active_place: Label = _ui._quest_detail.get_node_or_null("QuestPlace") as Label
	_assert(active_icon != null and active_icon.texture != null, "ACTIVE detail header draws QuestIcon")
	_assert(active_place != null and active_place.text.find("Gull Island") >= 0,
		"ACTIVE detail names the place in plain language (%s)" % (active_place.text if active_place != null else "<none>"))
	var row_icons := 0
	for child in _ui._quest_list.get_children():
		if child is Button and (child as Button).icon != null:
			row_icons += 1
	_assert(row_icons >= 1, "ACTIVE list rows carry quest icons (%d)" % row_icons)
	var active_texts: Array = _texts(_ui._quest_detail, [])
	_assert(_any_contains(active_texts, "Gulls on the Cliff Face"), "ACTIVE detail draws the Gull quest name")
	var active_img: Image = await _grab()
	await _save(active_img, "round23_journal_active_icons.png")

	# Finish Gull steps 1 and 2, complete step 3 without turning in yet.
	_qs.update_quest_progress(PID, QuestData.ObjectiveType.KILL, "coast_pecker", 2)
	_assert(bool(_qs.turn_in_quest(PID, "quest_gull_cliff_count", "npc_gull_cairn_watcher")), "Gull step 1 turns in")
	_assert(bool(_qs.accept_quest(PID, "quest_gull_kelp_catch", "npc_gull_cairn_watcher")), "Gull step 2 accepts")
	_qs.update_quest_progress(PID, QuestData.ObjectiveType.COLLECT, "res_kelp_fiber", 3)
	_assert(bool(_qs.turn_in_quest(PID, "quest_gull_kelp_catch", "npc_gull_cairn_watcher")), "Gull step 2 turns in")
	_assert(bool(_qs.accept_quest(PID, "quest_gull_nest_break", "npc_gull_cairn_watcher")), "Gull step 3 accepts")
	_qs.update_quest_progress(PID, QuestData.ObjectiveType.KILL, "gull_nestmaw", 1)
	_ui._on_tab_clicked(1)
	await _frames(1)
	_ui._on_quest_selected("quest_gull_nest_break")
	await _frames(6)
	var done_icon: TextureRect = _ui._quest_detail.get_node_or_null("QuestIcon") as TextureRect
	var done_place: Label = _ui._quest_detail.get_node_or_null("QuestPlace") as Label
	_assert(done_icon != null and done_icon.texture != null, "COMPLETE detail header draws QuestIcon")
	_assert(done_place != null and done_place.text.find("Gull Island") >= 0, "COMPLETE detail names Gull Island")
	var complete_row_icons := 0
	for child in _ui._quest_list.get_children():
		if child is Button and (child as Button).icon != null:
			complete_row_icons += 1
	_assert(complete_row_icons >= 2, "COMPLETE list rows carry quest icons (%d)" % complete_row_icons)
	var done_img: Image = await _grab()
	await _save(done_img, "round23_journal_complete_icons.png")

	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
	if layer != null and is_instance_valid(layer):
		layer.queue_free()
	await _frames(2)

	# --- 3D giver marker on/off frames --------------------------------------
	await _build_world()
	await _frames(4)
	_overlay_caption.text = "Giver marker ON - Corwin offers the Sea chain"
	_marker_label = marker_script.refresh(_marker_host, PID)
	await _frames(4)
	_assert(_marker_label != null and _marker_label.visible and _marker_label.text == "!",
		"3D host shows the gold ! badge while the Sea chain is available")
	var on_img: Image = await _grab()
	await _save(on_img, "round23_giver_marker_on.png")

	_assert(bool(_qs.accept_quest(PID, "quest_sea_wreck_word", "npc_sundered_wreck_diver")), "Sea chain step 1 accepts")
	_marker_label = marker_script.refresh(_marker_host, PID)
	_overlay_caption.text = "Giver marker OFF - Sea chain accepted"
	await _frames(4)
	_assert(_marker_label == null or not _marker_label.visible, "3D host badge hides after the chain is accepted")
	var off_img: Image = await _grab()
	await _save(off_img, "round23_giver_marker_off.png")

	if _world != null and is_instance_valid(_world):
		_world.queue_free()
		_world = null
	if _overlay_layer != null and is_instance_valid(_overlay_layer):
		_overlay_layer.queue_free()
		_overlay_layer = null
	await _frames(2)

	# --- Map frame with an active Gull collect pin ---------------------------
	# A fresh probe book holds Gull step 2 (collect kelp at Nessa, Gull Island),
	# whose pin sits at a visible zone on the full map. The map draws held-quest
	# pins only so the active objective marker and its label are unmistakable.
	var map_pid := "round23_frame_map_player"
	_qs._player_quests.erase(map_pid)
	_qs._persist_player_quests(map_pid)
	var map_fake = load("res://core/entities/entity.gd").new()
	map_fake.entity_id = map_pid
	if "level" in map_fake:
		map_fake.level = 10
	_pm.local_player = map_fake
	_assert(bool(_qs.accept_quest(map_pid, "quest_gull_cliff_count", "npc_gull_cairn_watcher")), "map probe accepts Gull step 1")
	_qs.update_quest_progress(map_pid, QuestData.ObjectiveType.KILL, "coast_pecker", 3)
	_assert(bool(_qs.turn_in_quest(map_pid, "quest_gull_cliff_count", "npc_gull_cairn_watcher")), "map probe turns in Gull step 1")
	_assert(bool(_qs.accept_quest(map_pid, "quest_gull_kelp_catch", "npc_gull_cairn_watcher")), "map probe accepts Gull step 2")
	var map = load("res://ui/components/world_map.gd").new()
	map.name = "QuestFindingWorldMap"
	root.add_child(map)
	map.size = Vector2(1280, 720)
	await process_frame
	map.expand_to_fullscreen()
	var waited := 0
	while map != null and (bool(map.get("_generating")) or bool(map.get("_globe_generating"))) and waited < 900:
		await process_frame
		waited += 1
	map.show_map()
	await _frames(4)
	# Gull Island sits on the globe's far side at the default orientation; the
	# map's own Flat view (the player's Globe/Flat toggle) shows the whole atlas.
	map._toggle_globe_mode()
	await _frames(4)
	var pins: Array = pins_script.pins_for(map_pid)
	var active_pins: Array = []
	var has_active_pin := false
	for p in pins:
		if str(p.get("kind", "")) == "objective" or str(p.get("kind", "")) == "turn_in":
			active_pins.append(p)
		if str(p.get("quest_id", "")) == "quest_gull_kelp_catch" and str(p.get("kind", "")) == "objective":
			has_active_pin = true
	_assert(has_active_pin, "the real quest book yields an active objective pin for Gull step 2")
	map.set_quest_pins(active_pins)
	await _frames(8)
	var map_img: Image = await _grab()
	await _save(map_img, "round23_map_active_marker.png")
	map.queue_free()
	_qs._player_quests.erase(map_pid)
	_qs._persist_player_quests(map_pid)
	_pm.local_player = _fake
	await _frames(2)

	# --- Faction standing before/after final Gull turn-in --------------------
	var faction_layer := CanvasLayer.new()
	faction_layer.name = "QuestFindingFactionLayer"
	root.add_child(faction_layer)
	var faction_ui = load("res://ui/social/faction_ui.gd").new()
	faction_layer.add_child(faction_ui)
	await _frames(2)
	faction_ui.open(PID)
	await _frames(4)
	var rep_before_text := _row_text(faction_ui, "Human Alliance", "RowRep")
	_assert(rep_before_text == "0 reputation", "FactionUI before shows Human Alliance 0 reputation (%s)" % rep_before_text)
	var before_img: Image = await _grab()
	await _save(before_img, "round23_faction_before.png")
	_assert(bool(_qs.turn_in_quest(PID, "quest_gull_nest_break", "npc_gull_cairn_watcher")),
		"final Gull step turns in and pays Human Alliance reputation")
	await _frames(4)
	var rep_after_text := _row_text(faction_ui, "Human Alliance", "RowRep")
	_assert(rep_after_text == "25 reputation", "FactionUI after updates live to 25 reputation (%s)" % rep_after_text)
	var after_img: Image = await _grab()
	await _save(after_img, "round23_faction_after.png")

	# --- Cleanup --------------------------------------------------------------
	if faction_ui != null and is_instance_valid(faction_ui):
		faction_ui.queue_free()
	if faction_layer != null and is_instance_valid(faction_layer):
		faction_layer.queue_free()
	if backdrop_layer != null and is_instance_valid(backdrop_layer):
		backdrop_layer.queue_free()
	_qs._player_quests.erase(PID)
	_qs._persist_player_quests(PID)
	if "_factions" in _fsvc:
		_fsvc._factions = _saved_factions
	_fsvc._player_reputations = _saved_reps
	if "_active_wars" in _fsvc:
		_fsvc._active_wars = _saved_wars
	if "_war_cooldowns" in _fsvc:
		_fsvc._war_cooldowns = _saved_cooldowns
	_pm.local_player = _prev_local
	root.theme = _theme_before
	root.size = _size_before
	await _frames(2)
	_finish()

func _row_text(ui: Node, faction_name: String, node_name: String) -> String:
	for row in ui.find_children("FactionRow", "PanelContainer", true, false):
		var nm := row.find_child("RowName", true, false) as Label
		if nm != null and nm.text == faction_name:
			var lbl := row.find_child(node_name, true, false) as Label
			return lbl.text if lbl != null else "<no label>"
	return "<no row>"

func _finish() -> void:
	print("QuestFindingFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
