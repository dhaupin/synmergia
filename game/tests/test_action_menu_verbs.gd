extends SceneTree

## test_action_menu_verbs.gd -- the TARGET SCHEMA is the one source of a
## context menu's verbs, and one vocabulary names them.
##
## Round 68 gave the bout stone its own schema (`bout_stone`, action
## `queue_bout`) because a stone that queues had been labelled "Enter". Round 73
## found the other half: `ui/components/action_menu.gd` still chose a TELEPORT
## target's rows by reading a NODE TRAIT (`queue_mode`, the "ankhs" group), so a
## second source sat next to the schema and could drift. This gate pins:
##
##   1. Every shipped record's menu is its schema's actions (plus the DECLARED
##      world verbs no schema publishes yet -- the ledger in the menu).
##   2. The ledger never re-lists an id the schema already publishes.
##   3. The bout stone offers `queue_bout` and NOT `enter`; a gateway is the
##      other way round; an ankh is `use` + its two world verbs.
##   4. Every row has words from ONE table (`TargetTooltip.action_label`), and
##      (5) every action the manager registers has a row there -- a new verb
##      with no words fails instead of rendering "Queue_bout".
##   6. Negative control: an id the table cannot name is REFUSED by name
##      (an empty row), never capitalised.
##
## Run: godot --headless --path . --script res://tests/test_action_menu_verbs.gd

const TooltipLib = preload("res://ui/targeting/target_tooltip.gd")
const MenuLib = preload("res://ui/components/action_menu.gd")
const Entity = preload("res://core/entities/entity.gd")

const RECORDS := ["player", "enemy", "npc", "ankh", "gateway", "loot", "dwelling", "bout_stone"]

var _pass := 0
var _fail := 0
var _tm: Node = null
var _menu: Node = null
var _probe_n: int = 0

func _initialize() -> void:
	await process_frame
	await _run()
	print("action_menu_verbs: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)

func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)

func _run() -> void:
	_tm = root.get_node_or_null("TargetingManager")
	_check(_tm != null, "TargetingManager is live")
	if _tm == null:
		return

	_menu = MenuLib.new()
	root.add_child(_menu)
	await process_frame

	var vocabulary: Dictionary = MenuLib.WORLD_EXTRA_VERBS
	for schema_id in RECORDS:
		_probe_record(schema_id, vocabulary)

	_expect_exact("bout_stone", ["queue_bout"], "the bout stone queues and does not enter")
	_expect_exact("gateway", ["enter"], "a plain gateway enters and does not queue")
	_expect_exact("ankh", ["use", "ankh_set", "ankh_info"], "an ankh is use plus its two world verbs")
	_expect_exact("loot", ["loot", "pass"], "a drop is loot plus pass")
	_expect_exact("enemy", ["attack", "spell"], "an enemy is attack plus spell (no schema verbs yet)")
	_expect_exact("dwelling", ["use"], "an object is use")

	print("--- the vocabulary covers the registry ---")
	var registry: Dictionary = _tm.get("_actions")
	_check(registry != null and registry.size() > 0, "the manager registers actions (%d)" % (registry.size() if registry else 0))
	var unlabelled: Array = []
	for action_id in (registry.keys() if registry else []):
		if TooltipLib.action_label(str(action_id)) == "":
			unlabelled.append(str(action_id))
	_check(unlabelled.is_empty(), "every registered action has words (unlabelled=%s)" % str(unlabelled))
	_check(TooltipLib.action_label("queue_bout") == "Queue for Bout",
		"the bout verb's words (%s)" % TooltipLib.action_label("queue_bout"))

	print("--- a name the table does not hold is refused ---")
	var bogus: Dictionary = _menu.row_for_action("bogus_verb")
	_check(bogus.is_empty(), "an unknown action id is refused (row=%s)" % str(bogus))
	_check(TooltipLib.action_label("bogus_verb") == "", "an unknown action has no words")
	_check(TooltipLib.action_label("queue_bout") != "", "a known action still has words")
	_check(bogus.is_empty() and TooltipLib.action_label("bogus_verb") == "",
		"the refusal is a NAME refusal, not a capitalised id")

	print("--- the menu reads no node trait ---")
	var src: String = FileAccess.get_file_as_string("res://ui/components/action_menu.gd")
	_check(not src.contains("\"queue_mode\" in "), "action_menu.gd reads no `queue_mode` trait")
	_check(not src.contains("is_in_group(\"ankhs\")"), "action_menu.gd reads no ankh node group")
	_check(not src.contains("func _get_actions_for_type"), "the per-type verb list is gone")
	_check(src.contains("get_available_actions_for"), "the menu asks the manager for the schema's actions")

	print("--- the tooltip builds a chip per published action ---")
	var tip: Control = load("res://ui/player/player_target_tooltip.tscn").instantiate()
	root.add_child(tip)
	await process_frame
	var stone: Node3D = _stub("verb_probe_stone")
	_tm.set_target("verb_probe_stone", "bout_stone", "Bout Stone", Vector3.ZERO, stone, Entity.EntityType.TELEPORT)
	await process_frame
	tip.call("_refresh_tooltip")
	await process_frame
	var chips: Array = tip.get("_action_buttons")
	_check(chips != null and chips.size() == 1, "the stone draws one chip (%d)" % (chips.size() if chips else -1))
	if chips != null and chips.size() == 1:
		var label: String = str(chips[0].text)
		_check(label.contains("Queue for Bout"), "the chip says the queue words (%s)" % label.strip_edges())
	_check(not FileAccess.get_file_as_string("res://ui/targeting/target_tooltip.gd").contains("get_action_definition"),
		"the tooltip reads the one table, not an absent manager accessor")
	_tm.clear_target()
	tip.queue_free()

	print("--- one menu at a time, at the pointer, named in words (round 78) ---")
	# The pixel pass saw TWO context boxes on screen, one of them with a close
	# button standing over the HUD's menu chip, and both drawn at the canvas
	# ORIGIN instead of where the player pointed: the rows sit in a Container,
	# which sorts its child, so the old write to the row box's position was
	# overridden. These legs pin the three laws.
	var stray: Node3D = _stub("stray_ankh")
	_tm.register_targetable("stray_ankh", "ankh", stray, "Village Ankh", Vector3.ZERO, Entity.EntityType.OBJECT)
	var first: Control = MenuLib.new()
	root.add_child(first)
	await process_frame
	first.show_menu(Vector2(120, 90), "stray_ankh", Entity.EntityType.OBJECT)
	await process_frame
	var second: Control = MenuLib.new()
	root.add_child(second)
	await process_frame
	second.show_menu(Vector2(300, 200), "entity_41", Entity.EntityType.ENEMY)
	await process_frame
	_check(not first.visible, "opening a second menu closes the first")
	_check(MenuLib.visible_menu_count() == 1,
		"exactly one context menu is visible (%d)" % MenuLib.visible_menu_count())
	var panel2: Control = second.get_node_or_null("Panel")
	_check(panel2 != null and panel2.position.distance_to(Vector2(300, 200)) < 1.0,
		"the menu draws at the pointer, not the canvas origin (%s)" % str(panel2.position if panel2 != null else Vector2.ZERO))

	# An id-only target is NAMED in no words at all -- never `entity_41`.
	var title2: Label = second.get_node_or_null("Panel/Main/Header/Title")
	_check(title2 != null and title2.text == "Actions",
		"an internal id is not read aloud (%s)" % (title2.text if title2 != null else "<none>"))
	var panel_a11y: String = str(panel2.accessibility_name) if panel2 != null else ""
	_check(not panel_a11y.contains("entity_") and panel_a11y.contains("Actions"),
		"the spoken name carries no internal id (%s)" % panel_a11y)

	# The registry's own name is the one the player reads, on the title AND on
	# the X, which is a glyph: its NAME is what says what it closes.
	second.show_menu(Vector2(40, 40), "stray_ankh", Entity.EntityType.OBJECT)
	await process_frame
	title2 = second.get_node_or_null("Panel/Main/Header/Title")
	_check(title2 != null and title2.text == "Actions: Village Ankh",
		"the title reads the target's name (%s)" % (title2.text if title2 != null else "<none>"))
	var x: Button = second.get_node_or_null("Panel/Main/Header/CloseButton")
	_check(x != null and x.accessibility_name == "Close actions for Village Ankh",
		"the close control names what it closes (%s)" % (x.accessibility_name if x != null else "<none>"))
	_check(x == null or not x.accessibility_name.contains("stray_ankh"),
		"the close control carries no internal id")

	print("--- a menu never covers an open panel (round 79) ---")
	# The pixel pass read "Actions: Town Guard" drawn on the bag's cells
	# (artifacts/play/round78/bag_after.png): the bag is z 500 and a menu is
	# z 350, so the rows under it were dead. The law is a pure answer, so it is
	# proven here without a HUD.
	var canvas := Vector2(1280, 720)
	# A STAND-IN panel box, not the bag's docking. This leg proves the keep-out
	# LAW, so its input must not track any panel's layout: the bag's old literal
	# `(828,12) 440x572` went stale the moment round 80 docked it at
	# `(12,12) 440x520`, and a copied rect reads as a measurement while matching
	# nothing on screen. The box is deliberately off the pointer and inside the
	# frame, which is all the law needs.
	var stand_in_panel := Rect2(Vector2(828, 12), Vector2(440, 572))
	var menu_size := Vector2(200, 300)
	var placed: Vector2 = MenuLib.place_beside(Vector2(900, 40), menu_size, canvas, [stand_in_panel])
	_check(not Rect2(placed, menu_size).intersects(stand_in_panel),
		"a menu pointed at an open panel moves off it (%s)" % str(placed))
	_check(Rect2(Vector2.ZERO, canvas).encloses(Rect2(placed, menu_size)),
		"and stays inside the frame (%s)" % str(placed))
	var free_at: Vector2 = MenuLib.place_beside(Vector2(120, 90), menu_size, canvas, [stand_in_panel])
	_check(free_at.distance_to(Vector2(120, 90)) < 1.0,
		"with no panel in the way the pointer wins (%s)" % str(free_at))
	# A keep-out covering the whole frame leaves nowhere to stand: the pointer
	# still wins, so the menu is never pushed off screen.
	var everywhere := Rect2(Vector2.ZERO, canvas)
	var stuck: Vector2 = MenuLib.place_beside(Vector2(40, 40), menu_size, canvas, [everywhere])
	_check(Rect2(Vector2.ZERO, canvas).encloses(Rect2(stuck, menu_size)),
		"a panel covering the frame leaves the menu inside it (%s)" % str(stuck))

	print("--- a menu stays inside the canvas when the frame resizes ---")
	# The browser frame at 1280x720 showed a Town Guard menu cut at the bottom:
	# it opened while the canvas was tall (a portrait window) and the canvas
	# shrank back with no re-place. The menu listens to the viewport's own
	# size_changed and places again from the pointer.
	var prev_size: Vector2i = root.size
	root.size = Vector2i(1280, 1400)
	await process_frame
	var frame_menu: Control = MenuLib.new()
	root.add_child(frame_menu)
	await process_frame
	frame_menu.show_menu(Vector2(748, 1240), "stray_ankh", Entity.EntityType.OBJECT)
	await process_frame
	var frame_items: VBoxContainer = frame_menu.get("_menu_items")
	for i in range(8):
		var row := Button.new()
		row.text = "Option %d" % (i + 1)
		row.custom_minimum_size = Vector2(260, 44)
		frame_items.add_child(row)
	var frame_panel: Control = frame_menu.get_node_or_null("Panel")
	await process_frame
	await process_frame
	root.size = Vector2i(1280, 720)
	for i in range(4):
		await process_frame
	var frame_rect: Rect2 = frame_panel.get_global_rect() if frame_panel != null else Rect2()
	_check(frame_panel != null and frame_rect.end.y <= 720.5,
		"after the canvas shrinks the menu stays inside it (%s)" % str(frame_rect))
	_check(frame_panel != null and frame_rect.end.y >= 700.0,
		"and it sits at the bottom edge, not off the top (%s)" % str(frame_rect))
	frame_menu.queue_free()
	root.size = prev_size
	await process_frame

	# The menu is not always a child of a CanvasLayer: the target frame's own
	# menu is its child, so a LOCAL write landed at frame origin + answer
	# (measured (628, 298) drawn at (1068, 406), i.e. under the bag).
	var host := Control.new()
	host.name = "NestedHost"
	host.position = Vector2(440, 108)
	root.add_child(host)
	await process_frame
	var nested: Control = MenuLib.new()
	host.add_child(nested)
	await process_frame
	nested.show_menu(Vector2(300, 200), "stray_ankh", Entity.EntityType.OBJECT)
	await process_frame
	var nested_panel: Control = nested.get_node_or_null("Panel")
	_check(nested_panel != null and nested_panel.global_position.distance_to(Vector2(300, 200)) < 1.0,
		"a menu inside a parent still opens at the POINT (%s)"
			% str(nested_panel.global_position if nested_panel != null else Vector2.ZERO))
	nested.queue_free()
	host.queue_free()
	await process_frame

	print("--- the id -> words fallback, and its refusal ---")
	_check(MenuLib.readable_target_name("village_ankh_VillageAnkh") == "Village Ankh",
		"a camel segment is read as words (%s)" % MenuLib.readable_target_name("village_ankh_VillageAnkh"))
	_check(MenuLib.readable_target_name("npc_village_elder") == "Village elder",
		"a kind prefix is dropped (%s)" % MenuLib.readable_target_name("npc_village_elder"))
	_check(MenuLib.readable_target_name("entity_41") == "", "a numeric handle has no words")
	_check(MenuLib.readable_target_name("drop_1700000000_12") == "", "a drop handle has no words")
	_check(MenuLib.readable_target_name("", "") == "", "an empty id has no words")
	_check(MenuLib.readable_target_name("entity_41", "Village Ankh") == "Village Ankh",
		"a registered name wins over an unreadable id")
	_check(MenuLib.is_internal_id("@Control@63"), "an engine auto-name is internal")
	second.close()
	first.queue_free()
	second.queue_free()
	await process_frame

	_menu.queue_free()
	await process_frame

## A camel segment is read as words: the menu's rows are the schema's actions, plus
## the declared world verbs, and the two sets never overlap.
func _probe_record(schema_id: String, ledger: Dictionary) -> void:
	var schema: Resource = _tm.get_schema(schema_id)
	_check(schema != null, "record '%s' resolves" % schema_id)
	if schema == null:
		return
	var published: Array = Array(schema.available_actions)
	var extras: Array = ledger.get(schema_id, [])
	var overlap: Array = []
	for extra in extras:
		if published.has(extra):
			overlap.append(extra)
	_check(overlap.is_empty(),
		"'%s': the world-verb ledger re-lists no published id (overlap=%s)" % [schema_id, str(overlap)])

	var rows: Dictionary = _open_for(schema_id, int(schema.entity_type))
	var ids: Array = rows["ids"]
	var texts: Array = rows["texts"]
	_check(ids.size() == MenuLib.world_extra_verbs(schema_id).size() + _permitted_published(schema_id, published).size(),
		"'%s': one row per permitted action (%s)" % [schema_id, str(ids)])

	var duplicates: Array = []
	var stray: Array = []
	for action_id in ids:
		if ids.count(action_id) > 1 and not duplicates.has(action_id):
			duplicates.append(action_id)
		if not published.has(action_id) and not extras.has(action_id):
			stray.append(action_id)
	_check(duplicates.is_empty(), "'%s': no action is listed twice (dup=%s)" % [schema_id, str(duplicates)])
	_check(stray.is_empty(), "'%s': every row is a schema action or a declared world verb (stray=%s)" % [schema_id, str(stray)])
	var wordless: Array = []
	for t in texts:
		if str(t).strip_edges() == "":
			wordless.append(t)
	_check(wordless.is_empty(), "'%s': every row has words" % schema_id)

## The ids a schema publishes that the manager may offer: a registered action
## the caller is permitted to use. Moderation verbs are permission-gated, so a
## plain boot may legitimately drop them.
func _permitted_published(schema_id: String, published: Array) -> Array:
	var allowed: Array = []
	for action_id in published:
		var live: Array = _tm.get_available_actions_for(_probe_id(schema_id))
		if live.has(action_id):
			allowed.append(action_id)
	return allowed

func _probe_id(schema_id: String) -> String:
	return "verb_probe_%s" % schema_id

## Register a stub target for the record, open the menu for it, return the ids
## and texts of the rows it built.
func _open_for(schema_id: String, entity_type: int) -> Dictionary:
	var id := _probe_id(schema_id)
	var node: Node3D = _stub(id)
	_tm.register_targetable(id, schema_id, node, "Probe %s" % schema_id, Vector3.ZERO, entity_type)
	_menu.show_menu(Vector2(100, 100), id, entity_type, null)
	var ids: Array = _menu.menu_action_ids()
	_check(ids.size() == _menu.get("_item_buttons").size(),
		"'%s': menu_action_ids matches the drawn rows" % schema_id)
	var texts: Array = []
	for btn in _menu.get("_item_buttons"):
		texts.append(str(btn.text))
	_menu.close()
	return {"ids": ids, "texts": texts}

func _expect_exact(schema_id: String, expected: Array, what: String) -> void:
	var schema: Resource = _tm.get_schema(schema_id)
	if schema == null:
		_check(false, "%s (record missing)" % what)
		return
	var rows: Dictionary = _open_for(schema_id, int(schema.entity_type))
	var ids: Array = rows["ids"]
	_check(ids == expected, "%s (got %s)" % [what, str(ids)])

func _stub(id: String) -> Node3D:
	_probe_n += 1
	var n := Node3D.new()
	n.name = id + "_%d" % _probe_n
	n.set_meta("probe_id", id)
	root.add_child(n)
	return n
