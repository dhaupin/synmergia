## test_quest_tracker.gd - the objective line a player reads WHILE playing.
##
## The defect: `hud_layer.tscn` mounted a QuestUI and `menu_manager.gd`
## instantiated a second one. UIPanel._ready sets `visible = false`, so the HUD
## copy was permanently hidden -- its tab row never rendered, a player never saw
## an objective tick without pressing J, and every quest broadcast made the
## journal re-list quests in a panel nobody could see.
##
## What is pinned now:
##   1 ONE TRACKER, ONE JOURNAL. The HUD subtree holds exactly one tracker-mode
##     quest surface and exactly one journal-mode one -- the twin is gone.
##   2 ALWAYS ON. The tracker is visible at boot with no keypress, and shows the
##     tracked quest's objectives as a line (`- Kill Wolf: 0/10`).
##   3 LIVE. The readout follows the main quest, falls to the next one when it
##     closes, and a real kill moves the visible line to 1/10 with no keypress.
##   4 NO CLOSE. The tracker has no header and no close X, and no scrim over the
##     world: it cannot be dismissed into a state with no door back.
##   5 THE DOOR. J's panel still opens and closes the full journal, and closing
##     it leaves the tracker on screen.
##   6 EMPTY NAMES ITSELF. A hero with no quests reads "No quest tracked", not a
##     blank box.
##
## Run:
##   godot --headless --path game --script res://tests/test_quest_tracker.gd
##
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends "res://tests/support/slice_harness.gd"

const HUD_SCENE := "res://ui/hud/hud_layer.tscn"
const HUD_SCRIPT := "res://ui/hud/hud_layer.gd"
const QUEST_UI_SCRIPT := "res://ui/components/quest_ui.gd"
const MENU_MANAGER := "res://ui/components/menu_manager.gd"
const QuestData = preload("res://core/schemas/quest_data.gd")
const HUNT := "quest_wolves_hunt"
const PREY := "wolf"
const TRACKER_MODE := 1  # QuestUI.Mode.TRACKER


## A stall guard, not a target: one globe boot, one HUD instantiation and one
## kill; measured at ~30 s on a loaded box.
func watchdog_seconds() -> float:
	return 90.0


func title() -> String:
	return "QUEST TRACKER"


func _surface_scripts(node: Node, out: Array) -> void:
	if node.get_script() != null and str(node.get_script().resource_path) == QUEST_UI_SCRIPT:
		out.append(node)
	for child in node.get_children():
		_surface_scripts(child, out)


func stages() -> void:
	# --- 1. one tracker, one journal -------------------------------------
	_enter("mount")
	# The HUD is a SINGLETON: hud_layer.gd frees any second instance in its
	# _ready. The playable surface is therefore the live one -- grade it.
	var hud_script = load(HUD_SCRIPT)
	var hud: Node = hud_script.instance if hud_script != null and "instance" in hud_script else null
	var adopted := hud != null
	if hud == null:
		var packed: PackedScene = load(HUD_SCENE)
		hud = packed.instantiate() if packed != null else null
		if hud != null:
			root.add_child(hud)
	await process_frame
	await process_frame
	_check("tracker -- the live HUD mounts one", hud != null and is_instance_valid(hud),
		"adopted_live=%s node=%s" % [str(adopted), str(hud)])
	if hud == null or not is_instance_valid(hud):
		return

	var surfaces: Array = []
	_surface_scripts(hud, surfaces)
	var trackers: Array = []
	var journals: Array = []
	for s in surfaces:
		if int(s.get("mode")) == TRACKER_MODE:
			trackers.append(s)
		else:
			journals.append(s)
	_check("tracker -- the HUD holds ONE tracker and ONE journal, not two journals",
		trackers.size() == 1 and journals.size() == 1,
		"surfaces=%d trackers=%d journals=%d names=%s" % [surfaces.size(),
			trackers.size(), journals.size(), str(surfaces.map(func(n): return n.name))])
	if trackers.is_empty():
		return
	var tracker: Node = trackers[0]

	# --- 2. always on ----------------------------------------------------
	_enter("visible")
	var tracker_on := tracker is Control and (tracker as Control).visible
	var journal_off := journals.is_empty() or not (journals[0] as Control).visible
	_check("tracker -- it is on screen at boot with no keypress, and the journal is not",
		tracker_on and journal_off,
		"tracker_visible=%s journal_hidden=%s" % [str(tracker_on), str(journal_off)])

	var boot_text := _detail_text(tracker)
	_check("tracker -- it names the quest the hero holds (no keypress)",
		boot_text.strip_edges() != "" and not boot_text.contains("No quest tracked"),
		"text='%s'" % boot_text.strip_edges())

	# --- 4. nothing to dismiss -------------------------------------------
	_enter("no close")
	var close_btn: Node = tracker.find_child("CloseButton", true, false)
	var scrim: Node = tracker.get_node_or_null("Overlay")
	_check("tracker -- it has no close button and no click-catching scrim",
		close_btn == null and scrim == null,
		"close=%s overlay=%s" % [str(close_btn), str(scrim)])

	# --- 3. live objectives ----------------------------------------------
	_enter("accept + kill")
	var pid := str(_player.entity_id)
	# WHICH quest it follows: the boot state holds the main Awakening and the
	# daily, and the Awakening outranks both. A tracker that showed whichever
	# quest the service happened to list first showed the daily while the hero
	# was ten wolves into the hunt.
	_check("tracker -- it follows the MAIN quest over the daily it booted with",
		boot_text.contains("The Awakening"), "text='%s'" % boot_text.strip_edges())
	var accepted: bool = _qs.accept_quest(pid, HUNT)
	await process_frame
	await process_frame
	var held_text := _detail_text(tracker)
	_check("tracker -- a side hunt does not displace the main quest on the readout",
		accepted and held_text.contains("The Awakening"),
		"accepted=%s text='%s'" % [str(accepted), held_text.strip_edges()])

	# Finish the Awakening through the SAME door a TALK credits, and the readout
	# must fall to the next quest in progress -- with its objective on screen.
	_qs.update_quest_progress(pid, QuestData.ObjectiveType.TALK, "npc_village_elder", 1)
	await process_frame
	await process_frame
	var before_text := _detail_text(tracker)
	_check("tracker -- when the main quest closes, 'Kill Wolf: 0/10' is on the readout",
		before_text.contains("Kill Wolf: 0/10"),
		"text='%s'" % before_text.strip_edges())

	var zone_id := str(_zm.get_entity_zone_id(_player))
	var kill: Dictionary = await _kill_one(PREY, zone_id)
	await process_frame
	var after_text := _detail_text(tracker)
	_check("tracker -- a real kill moves the visible line to 1/10",
		bool(kill.get("ok", false)) and after_text.contains("Kill Wolf: 1/10"),
		"kill=%s text='%s'" % [str(kill), after_text.strip_edges()])

	# --- 5. the journal door ---------------------------------------------
	_enter("door")
	var mm = load(MENU_MANAGER)
	if mm != null:
		mm.open_menu("quests")
	await process_frame
	await process_frame
	var journal: Node = journals[0] if not journals.is_empty() else null
	var opened := journal != null and (journal as Control).visible
	_check("tracker -- the journal opens through its door (J) beside the tracker",
		opened and (tracker as Control).visible,
		"journal_visible=%s tracker_visible=%s" % [str(opened), str((tracker as Control).visible)])
	if mm != null:
		mm.close_menu("quests")
	await process_frame
	await process_frame
	var closed := journal == null or not (journal as Control).visible
	_check("tracker -- closing the journal leaves the tracker on screen",
		closed and (tracker as Control).visible,
		"journal_hidden=%s tracker_visible=%s" % [str(closed), str((tracker as Control).visible)])

	# --- 6. an empty tracker names itself ---------------------------------
	_enter("empty")
	var empty_view: Dictionary = tracker.tracker_view("nobody_at_all")
	_check("tracker -- a hero with no quests reads a named reason, not a blank box",
		str(empty_view.get("body", "")) == "No quest tracked",
		"body='%s'" % str(empty_view.get("body", "")))
