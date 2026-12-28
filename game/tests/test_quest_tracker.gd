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
##   7 PLACED BY THE LAW. The readout's panel starts at the top-left of the box
##     HudLayout solves, is never wider or taller than that box, trims extra
##     objectives into ONE counted line (the journal keeps the full list), and
##     never tells a screen reader about a close the tracker does not have.
##   8 PLAIN AND SELF-HEALING. A BBCode tag authored for the rich journal is
##     stripped from the plain readout (a real frame printed
##     "[color=ffffffff]Talk to Village Elder[/color]"), and one render heals a
##     panel left CENTER-anchored at the column's height by an earlier state.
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
	# MenuManager v2 (T096) builds the journal on first ask, so at boot the HUD
	# holds the always-on tracker and ZERO or ONE journal -- never the old twin.
	# Section 5 opens the door and requires exactly ONE journal, visible.
	_check("tracker -- the HUD holds ONE tracker and at most ONE journal at boot, never two journals",
		trackers.size() == 1 and journals.size() <= 1,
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
	# Re-scan through the live tree: the journal is a lazy MenuManager panel and
	# only now exists. Exactly one journal-mode QuestUI may be built.
	var door_surfaces: Array = []
	_surface_scripts(hud, door_surfaces)
	var built_journals: Array = []
	for s in door_surfaces:
		if int(s.get("mode")) != TRACKER_MODE:
			built_journals.append(s)
	_check("tracker -- opening the door builds exactly ONE journal (lazy panel, no twin)",
		built_journals.size() == 1,
		"journals=%d names=%s" % [built_journals.size(),
			str(door_surfaces.map(func(n): return n.name))])
	var journal: Node = built_journals[0] if not built_journals.is_empty() else null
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

	# --- 7. the readout sits where the law puts it -------------------------
	# Round 33's frame was read again this round at 800x450 (a real native
	# frame, /see on the door): the tracker line was NOT clipped at the right
	# edge -- "The Awakening" and "- Talk to Village Elder" both render inside
	# their panel. The real defect is the panel's PLACEMENT inside the box
	# HudLayout solves: it was a PRESET_CENTER child with a 320x88 minimum in a
	# 330 px box, so it started 96 px below the box top (measured) and came out
	# 2 px wider than the box. These legs pin the placement law.
	_enter("fit")
	await process_frame
	await process_frame
	var vp: Vector2 = root.get_visible_rect().size
	var track_rect: Rect2 = (tracker as Control).get_global_rect()
	var panel: Control = tracker.get_panel() if tracker.has_method("get_panel") else null
	var body_label: Control = tracker.find_child("TrackerObjectives", true, false) as Control
	var panel_rect: Rect2 = panel.get_global_rect() if panel != null else Rect2()
	var panel_min: Vector2 = panel.get_combined_minimum_size() if panel != null else Vector2.ZERO
	print("[measure] viewport=%s tracker=%s panel=%s panel_min=%s body=%s" % [
		str(vp), str(track_rect), str(panel_rect), str(panel_min),
		str(body_label.get_global_rect()) if body_label != null else "(none)"])
	_check("readout -- the panel starts at its box's top-left corner",
		panel != null and panel_rect.position.distance_to(track_rect.position) <= 0.5,
		"panel_pos=%s box_pos=%s" % [str(panel_rect.position), str(track_rect.position)])
	_check("readout -- the panel is as wide as its box and never wider",
		panel != null and absf(panel_rect.size.x - track_rect.size.x) <= 0.5,
		"panel_w=%.1f box_w=%.1f panel_min_w=%.1f" % [panel_rect.size.x, track_rect.size.x, panel_min.x])
	_check("readout -- the panel never grows past the box's height",
		panel != null and panel_rect.end.y <= track_rect.end.y + 0.5,
		"panel_end_y=%.1f box_end_y=%.1f" % [panel_rect.end.y, track_rect.end.y])

	# A quest with more objectives than the box can show is TRIMMED, counted,
	# and still fully spoken -- the journal keeps the full list.
	_enter("trim")
	var many: Array[String] = []
	for i in range(6):
		many.append("- Kill Wolf: %d/10" % i)
	# A SHORT box, the case a small window produces: the same six lines that
	# fit a 298 px box must be trimmed and counted here.
	var authored_size: Vector2 = (tracker as Control).size
	(tracker as Control).size = Vector2(330, 120)
	await process_frame
	tracker._tracker_lines = many
	tracker._render_tracker_body()
	await process_frame
	await process_frame
	var trimmed := str(body_label.text) if body_label != null and "text" in body_label else ""
	var spoken := str(panel.accessibility_description) if panel != null else ""
	panel_rect = panel.get_global_rect() if panel != null else Rect2()
	_check("readout -- six objectives are counted, not spilled past the box",
		trimmed.contains("more - open the journal") and panel_rect.end.y <= track_rect.end.y + 0.5,
		"text='%s' panel_end_y=%.1f box_end_y=%.1f" % [trimmed.replace("\n", " | "), panel_rect.end.y, track_rect.end.y])
	_check("readout -- the spoken text carries EVERY objective, trimmed or not",
		spoken.contains("6 objectives") and spoken.contains("- Kill Wolf: 5/10"),
		"spoken='%s'" % spoken.substr(0, 160))
	_check("readout -- the readout never promises a close it does not have",
		not spoken.contains("Escape to close") and not spoken.contains("Tab to navigate"),
		"spoken='%s'" % spoken.substr(0, 120))
	(tracker as Control).size = authored_size
	tracker._refresh_tracker()
	await process_frame

	# --- 8. the readout is PLAIN text, and its height heals from a bad state --
	# A real 800x450 frame read "[color=ffffffff]Talk to Village Elder[/color]" on
	# the tracker: the service colours the objective for the RICH journal and
	# the readout is a plain Label, so the tag was printed as text.
	_enter("plain")
	# Typed: assigning a bare Array through a Control-typed variable raises
	# "Invalid assignment of property '_tracker_lines'" and aborts the script
	# while Godot still exits 0 (the runner's known trap).
	var plain_lines: Array[String] = ["- [color=ffffffff]Talk to Village Elder[/color]"]
	tracker._tracker_lines = plain_lines
	tracker._render_tracker_body()
	await process_frame
	await process_frame
	var plain_text := str(body_label.text) if body_label != null else ""
	_check("readout -- a BBCode colour tag never reaches the plain label",
		plain_text.contains("Talk to Village Elder") and not plain_text.contains("[color"),
		"text='%s'" % plain_text)
	var spoken_plain := str(panel.accessibility_description) if panel != null else ""
	_check("readout -- the spoken line is plain too",
		not spoken_plain.contains("[color") and spoken_plain.contains("Talk to Village Elder"),
		"spoken='%s'" % spoken_plain.substr(0, 140))
	_check("markup -- an authored bracket is not markup",
		QuestUI.strip_markup("[Daily] Talk to the elder") == "[Daily] Talk to the elder"
			and QuestUI.strip_markup("[b]bold[/b] and [color=#ff0000]red[/color]") == "bold and red",
		"strip='%s'" % QuestUI.strip_markup("[b]bold[/b] and [color=#ff0000]red[/color]"))

	# Round 36's frame put the panel from y ~120 to the bottom edge with two
	# lines in it, 104 px ABOVE its box: a CENTER-anchored, column-tall panel
	# that survived until the next refresh. One render must heal it, and a tall
	# BOX must not become a tall panel.
	_enter("heal")
	var healthy_box: Vector2 = (tracker as Control).size
	panel.custom_minimum_size = Vector2(400, 500)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.size = Vector2(400, 500)
	(tracker as Control).size = Vector2(healthy_box.x, healthy_box.y + 230.0)
	await process_frame
	tracker._render_tracker_body()
	await process_frame
	await process_frame
	var healed: Rect2 = panel.get_global_rect()
	var content_h: float = tracker._panel_min_height()
	# The panel's own combined minimum is the floor a Control clamps to (the
	# wrapped body can need one more line than `_panel_min_height` bills for).
	var clamp_h: float = panel.get_combined_minimum_size().y
	_check("readout -- one render heals a panel stretched to the column",
		is_equal_approx(panel.anchor_left, 0.0) and is_equal_approx(panel.anchor_right, 1.0)
			and healed.size.y <= maxf(content_h, clamp_h) + 2.0 and healed.size.y < 200.0,
		"anchors=%.1f..%.1f height=%.1f content=%.1f clamp=%.1f" % [panel.anchor_left, panel.anchor_right, healed.size.y, content_h, clamp_h])
	_check("readout -- a tall box does not make a tall panel",
		healed.size.y < (tracker as Control).size.y - 100.0,
		"panel_h=%.1f box_h=%.1f" % [healed.size.y, (tracker as Control).size.y])
	(tracker as Control).size = healthy_box
	tracker._refresh_tracker()
	await process_frame

	# The law at 800x450: the panel's OWN minimum width must fit the solved
	# box, so a wider title or body can never push the readout off the edge.
	_enter("800x450")
	var solved: Dictionary = HudLayout.solve(Vector2(800, 450),
		Rect2(Vector2(600, 12), Vector2(190, 276)), track_rect,
		Rect2(Vector2(400, 82), Vector2(180, 60)), Rect2(Vector2(310, 40), Vector2(180, 80)), true)
	var box: Rect2 = solved["tracker"]
	_check("readout -- at 800x450 the solved box holds the panel's own minimum width",
		HudLayout.inside(box, Vector2(800, 450)) and panel != null and panel_min.x <= box.size.x + 0.5,
		"box=%s panel_min_w=%.1f inside=%s" % [str(box), panel_min.x, str(HudLayout.inside(box, Vector2(800, 450)))])
