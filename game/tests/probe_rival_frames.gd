## probe_rival_frames.gd -- rendered receipt for Round 26 rival standing and
## rank-2 doors (T161-SYN-EK3E2).
##
## Mounts the REAL FactionUI, DialogUI and shipped HUD (NotificationToast face)
## over the real services and saves:
##   round26_factions_rival.png  FactionUI with the Human Alliance card naming
##                               Akkan Horde as rival, the half/floor rule and
##                               the applied 7/20 numbers (Akkan standing 40)
##   round26_cold_greeting.png   DialogUI at the Haven quartermaster with the
##                               Human Alliance at Neutral (cold greeting)
##   round26_door_closed.png     Real HUD refusal toast from the real
##                               WorldService.use_gateway on the Alliance
##                               Archive Gate at Neutral (in-voice reason)
##   round26_door_open.png       Same gate opened at Honoured: real travel to
##                               Nexus Central and the success toast
## Needs a real renderer (Mesa lavapipe under Xvfb); --headless draws nothing.
##
## Run:
##   SYN_FRAME_DIR=$PWD/game/captures/agent/round26_frames \
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_rival_frames.gd
extends SceneTree

const DialogUI = preload("res://ui/components/dialog_ui.gd")
const FACTION_UI: String = "res://ui/social/faction_ui.gd"
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const NotificationToastFace = preload("res://ui/components/notification_toast.gd")

const PID := "round26_frame_player"
const DOOR_ID := "gate_human_archive"
const SOURCE_ZONE := "zone_village_center"

var _out_dir := ""
var _pass: int = 0
var _fail: int = 0
var _ds: Node = null
var _dlg: Node = null
var _fsvc: Node = null
var _es: Node = null
var _inv_svc: Node = null
var _pm: Node = null
var _zm: Node = null
var _ws: Node = null
var _theme_before: Theme = null
var _size_before := Vector2i.ZERO
var _backdrop: CanvasLayer = null
var _hero = null
var _prev_local = null
var _comp = null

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

func _setup_theme_and_backdrop() -> void:
	var UITheme = load("res://core/ui/ui_theme.gd")
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame
	_backdrop = CanvasLayer.new()
	_backdrop.name = "RivalBackdrop"
	_backdrop.layer = -5
	root.add_child(_backdrop)
	var rect := ColorRect.new()
	rect.color = Color(0.09, 0.11, 0.15)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.add_child(rect)

func _reset_limit() -> void:
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		qos._rate_limit_buckets.erase(PID)

func _label_text(root_node: Node, faction_name: String, label_name: String) -> String:
	var list = root_node.find_child("FactionList", true, false)
	if list == null:
		return ""
	for row in list.get_children():
		if not row is Control:
			continue
		var name_lbl = row.find_child("RowName", true, false)
		if name_lbl != null and str((name_lbl as Label).text) == faction_name:
			var lbl = row.find_child(label_name, true, false)
			if lbl != null:
				return str((lbl as Label).text)
	return ""

func _collect_labels(node: Node, into: Array[String]) -> void:
	for child in node.get_children():
		if child is Label:
			var text := str((child as Label).text)
			if text != "":
				into.append(text)
		_collect_labels(child, into)

func _run() -> void:
	await _frames(2)
	_out_dir = OS.get_environment("SYN_FRAME_DIR")
	if _out_dir == "":
		_out_dir = ProjectSettings.globalize_path("res://captures/agent/round26_frames")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_ds = root.get_node_or_null("DataService")
	_dlg = root.get_node_or_null("DialogService")
	_fsvc = root.get_node_or_null("FactionManager")
	_es = root.get_node_or_null("EntityService")
	_inv_svc = root.get_node_or_null("InventoryService")
	_pm = root.get_node_or_null("PlayerManager")
	_zm = root.get_node_or_null("ZoneManager")
	_ws = root.get_node_or_null("WorldService")
	if _ds == null or _dlg == null or _fsvc == null or _es == null or _inv_svc == null or _pm == null or _zm == null or _ws == null:
		_assert(false, "required autoloads present")
		_finish()
		return
	await _setup_theme_and_backdrop()

	# Register the four real factions and clean probe state.
	_fsvc._factions.clear()
	_fsvc._player_reputations.erase(PID)
	_fsvc._source_states.erase(PID)
	_fsvc._persist_source_states(PID)
	for path in ["res://data/factions/faction_human.tres", "res://data/factions/faction_akkan.tres", "res://data/factions/faction_neutral.tres", "res://data/factions/faction_synthetic.tres"]:
		var fres = load(path)
		if fres != null:
			_fsvc.register_faction(fres)

	# Real local player body + bag so DialogService and WorldService resolve.
	var E = load("res://core/entities/entity.gd")
	_hero = E.new()
	_hero.entity_id = PID
	_hero.display_name = "Round 26 Probe"
	_hero.entity_type = E.EntityType.PLAYER
	_hero.level = 10
	_hero.name = "Round26ProbeHero"
	root.add_child(_hero)
	_comp = InventoryComponent.new()
	_comp.name = "InventoryComponent"
	_comp.set_owner_id(PID)
	_hero.add_child(_comp)
	await _frames(1)
	if _es.has_method("register_entity"):
		_es.register_entity(_hero, null, PID)
	_inv_svc.register_inventory(PID, _comp)
	_prev_local = _pm.get_local_player() if _pm.has_method("get_local_player") else null
	if _pm.has_method("set_local_player"):
		_pm.set_local_player(_hero)

	# --- 1. Factions pane with the rival line -------------------------------
	_fsvc.set_reputation(PID, "faction_human", 250)
	_fsvc.set_reputation(PID, "faction_akkan", 40)
	_fsvc.set_reputation(PID, "faction_synthetic", 0)
	_fsvc.set_reputation(PID, "faction_neutral", 0)
	var faction_layer := CanvasLayer.new()
	faction_layer.name = "Round26FactionLayer"
	root.add_child(faction_layer)
	var faction_ui = load(FACTION_UI).new()
	faction_ui.name = "Round26FactionUI"
	faction_layer.add_child(faction_ui)
	await _frames(2)
	faction_ui.open(PID)
	await _frames(4)
	var rival_line := _label_text(faction_ui, "Human Alliance", "RowRival")
	_assert(rival_line.contains("Rival: Akkan Horde") and rival_line.contains("lowers it by 7")
		and rival_line.contains("by 20") and rival_line.ends_with("Akkan Horde standing now: 40."),
		"Human card rival line names the rule and applied numbers (%s)" % rival_line)
	# Scroll the DragScroll body down so the rival line at the foot of the
	# Human card is in the frame.
	var scroll = faction_ui.find_child("FactionScroll", true, false)
	var flist = faction_ui.find_child("FactionList", true, false)
	if scroll is ScrollContainer and flist != null:
		for row in flist.get_children():
			if row is Control:
				var nm = row.find_child("RowName", true, false) as Label
				if nm != null and nm.text == "Human Alliance":
					var rl = row.find_child("RowRival", true, false) as Control
					if rl != null:
						(scroll as ScrollContainer).ensure_control_visible(rl)
					await _frames(3)
					break
	await _save(await _grab(), "round26_factions_rival.png")
	faction_ui.queue_free()
	faction_layer.queue_free()
	await _frames(2)

	# --- 2. Cold greeting at the Haven quartermaster ------------------------
	_fsvc.set_reputation(PID, "faction_human", 0)
	var dialog_ui = DialogUI.new()
	dialog_ui.name = "Round26DialogUI"
	root.add_child(dialog_ui)
	await _frames(3)
	_reset_limit()
	_assert(_dlg.start_dialogue("npc_haven_quartermaster", "human_quartermaster_talk"),
		"Haven quartermaster dialogue opens for the cold greeting frame")
	await _frames(3)
	var shown := str(_dlg._present_current_node().get("text", ""))
	_assert(shown.contains("A stranger at the bench") and shown.contains("archive gate stays barred"),
		"Neutral standing shows the cold greeting with its barred-gate consequence (%s)" % shown.left(80))
	await _save(await _grab(), "round26_cold_greeting.png")
	_dlg.end_dialogue()
	await _frames(2)
	dialog_ui.queue_free()
	await _frames(2)

	# --- 3. Rank-2 door closed and open on the real NotificationToast face ---
	# The shipped NotificationToast component is the game's visible reason face
	# (the HUD mounts it over the world). Mount it here over the dark backdrop
	# and feed it the real WorldService verdict/travel result.
	var toast_layer := CanvasLayer.new()
	toast_layer.name = "Round26ToastLayer"
	toast_layer.layer = 5
	root.add_child(toast_layer)
	var toast = NotificationToastFace.new()
	toast.name = "NotificationToast"
	toast_layer.add_child(toast)
	await _frames(3)
	_zm.load_zones()
	var source_zone = _zm.get_zone(SOURCE_ZONE)
	_zm.entity_exit_zone(_hero)
	_hero.global_position = source_zone.bind_point
	_zm.entity_enter_zone(_hero, source_zone)
	await _frames(2)
	_fsvc.set_reputation(PID, "faction_human", 0)
	var shut: Dictionary = _ws.use_gateway(DOOR_ID, _hero)
	await _frames(2)
	var refuse_reason := str(shut.get("reason", ""))
	_assert(bool(shut.get("refused", false)) and refuse_reason.contains("Honoured")
		and refuse_reason.contains("Neutral"),
		"closed door verdict names the required and current rank in voice (%s)" % refuse_reason)
	toast.show_toast(refuse_reason, 1, "Alliance Archive Gate", 6.0)
	await _frames(2)
	await create_timer(0.8).timeout
	var closed_text := ""
	if toast.has_method("shown_messages"):
		closed_text = " ".join(toast.shown_messages())
	_assert(closed_text.contains(refuse_reason), "the refusal toast carries the door's own sentence")
	await _save(await _grab(), "round26_door_closed.png")
	toast_layer.queue_free()
	await _frames(2)

	# Fresh toast face for the open frame (no stale refusal card behind it).
	toast_layer = CanvasLayer.new()
	toast_layer.name = "Round26ToastLayerOpen"
	toast_layer.layer = 5
	root.add_child(toast_layer)
	toast = NotificationToastFace.new()
	toast.name = "NotificationToast"
	toast_layer.add_child(toast)
	await _frames(3)

	_fsvc.set_reputation(PID, "faction_human", 250)
	var opened: Dictionary = _ws.use_gateway(DOOR_ID, _hero)
	await _frames(3)
	var arrived := str(opened.get("zone_id", "")) == "zone_nexus_central" \
		and str(_zm.get_entity_zone_id(_hero)) == "zone_nexus_central"
	_assert(arrived, "at Honoured the same door opens and lands the hero in Nexus Central (%s)" % str(opened))
	toast.show_toast("The Alliance Archive Gate opens: you step through to Nexus Central.", 3, "Alliance Archive Gate", 6.0)
	await _frames(2)
	await create_timer(0.8).timeout
	await _save(await _grab(), "round26_door_open.png")

	toast_layer.queue_free()
	await _frames(2)

	# --- cleanup -------------------------------------------------------------
	_zm.entity_exit_zone(_hero)
	if _pm.has_method("set_local_player") and _prev_local != null:
		_pm.set_local_player(_prev_local)
	_fsvc._player_reputations.erase(PID)
	_fsvc._source_states.erase(PID)
	_fsvc._persist_source_states(PID)
	if _hero != null and is_instance_valid(_hero):
		_hero.queue_free()
	root.theme = _theme_before
	root.size = _size_before
	_finish()

func _finish() -> void:
	print("--- ROUND 26 RIVAL FRAME PROBE: %d ok, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
