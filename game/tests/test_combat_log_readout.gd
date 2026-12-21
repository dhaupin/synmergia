## test_combat_log_readout - a fight can be READ, not just logged.
##
## Four measured defects in `ui/components/combat_log.gd`, each with the leg
## that fails if it comes back:
##
##   1. A FILTER DROPPED HISTORY. log_damage/log_heal/log_loot/log_system
##      returned BEFORE _add_entry when their kind was filtered off, so a
##      player who fought with Damage hidden had nothing to turn back on --
##      while log_quest/log_guild/log_trade stored and hid. One law now: store
##      always, decide at draw (leg A, both directions).
##   2. BOTH DAMAGE DIRECTIONS WERE THE SAME RED. `error` served "you hit the
##      wolf" and "the wolf hit you", so the log could not answer the one
##      question a fight is read for. row_key()/row_color() is the single
##      colour law: dealt is text_primary, taken is error, a critical is
##      caution (leg B). Every key is checked against the palette, because a
##      missing Dictionary key is a runtime error, not a null.
##   3. EIGHT 80 px CHIPS IN A 440 px PANEL. The last three filter buttons drew
##      outside the log's own rect, over the HUD. An HFlowContainer wraps them
##      (leg D).
##   4. THE TEXT SCALE COMPOUNDED. update_accessibility_settings scaled the
##      CURRENT size, so a second 2x pass drew 4x text and a pass at 1x could
##      not walk it back. The base is captured once (leg E). The `text_scale`
##      argument was also ignored -- it now wins over the global setting.
##
## Plus the empty state (a blank panel reads as broken) and the follow law (the
## newest line must be the line on screen).
##
## Run: bash scripts/godot_test_runner.sh test_combat_log_readout
extends SceneTree

const LOG_PATH := "res://ui/components/combat_log.gd"

var _pass := 0
var _fail := 0

func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	await process_frame
	await _run()
	print("combat_log_readout: %d passed, %d failed" % [_pass, _fail])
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

func _note(what: String) -> void:
	print("NOTE: %s" % what)

func _mounted_log(script: GDScript) -> Control:
	var log: Control = script.new()
	log.size = Vector2(440, 340)
	log.position = Vector2(10, 360)
	root.add_child(log)
	# The panel boots hidden; this gate grades the open log's readout and follow law.
	log.set_open(true)
	return log

func _rtl(log: Control) -> RichTextLabel:
	return log.get("_rich_label") as RichTextLabel

## A local player the log can name. `/root/PlayerManager` is absent in a
## `--script` run, so the leg installs a stub of the same shape and says so.
func _install_local_player(display_name: String) -> Node:
	var src := GDScript.new()
	src.source_code = "extends Node\nvar body := {\"display_name\": \"%s\"}\nfunc get_local_player():\n\treturn body\n" % display_name
	src.reload()
	var node: Node = src.new()
	node.name = "PlayerManager"
	root.add_child(node)
	return node

func _run() -> void:
	var script: GDScript = load(LOG_PATH)
	var E = script.EntryType
	var UIStyles = load("res://ui/components/ui_styles.gd")

	var log := _mounted_log(script)
	await process_frame
	var rtl := _rtl(log)
	_check(rtl != null, "the log builds its RichTextLabel")

	# ---- A1. the empty state ------------------------------------------------
	var placeholder: String = script.get_script_constant_map()["PLACEHOLDER_TEXT"]
	_check(log.has_placeholder(), "a fresh log draws the empty-state line")
	_check(rtl.get_parsed_text().contains(placeholder),
		"the empty-state line is DRAWN: %s" % rtl.get_parsed_text().strip_edges())
	_check(log.get_message_count() == 0, "the empty-state line is not an entry")

	log.log_damage("Wolf", 5, "Physical", "Hero")
	await process_frame
	_check(not log.has_placeholder(), "the first real line removes the empty state")
	_check(rtl.get_parsed_text().contains("Hero hits Wolf for 5 Physical damage"),
		"the dealt row is drawn with its numbers")
	_check(log.get_message_count() == 1, "the real line is one entry")

	# ---- A2. a filter hides, it never drops ---------------------------------
	log.clear()
	await process_frame
	_check(log.has_placeholder(), "Clear returns the empty state")
	log.set_show_damage(false)
	await process_frame
	log.log_damage("Wolf", 7, "Physical", "Hero")
	log.log_heal("you", 9, "Potion")
	log.log_loot("Iron Ore")
	log.log_system("a note")
	await process_frame
	_check(log.get_message_count() == 4, "all four rows are STORED while Damage is hidden")
	_check(log.get_entry_count_of(E.DAMAGE) == 1, "the hidden Damage row is still in the history")
	var hidden_text := rtl.get_parsed_text()
	_check(not hidden_text.contains("Hero hits Wolf for 7"), "the hidden Damage row is not drawn")
	_check(hidden_text.contains("Looted: Iron Ore"), "an unfiltered row is still drawn")
	log.set_show_damage(true)
	await process_frame
	_check(rtl.get_parsed_text().contains("Hero hits Wolf for 7"),
		"turning the filter back on RECOVERS the row (it was never dropped)")
	for fn in ["set_show_damage", "set_show_healing", "set_show_loot", "set_show_system"]:
		log.call(fn, false)
	await process_frame
	_check(log.has_placeholder(), "hiding every kind returns the empty state, not a blank box")
	for fn in ["set_show_damage", "set_show_healing", "set_show_loot", "set_show_system"]:
		log.call(fn, true)
	await process_frame
	_check(rtl.get_parsed_text().contains("Hero hits Wolf for 7"),
		"the rows come back when every filter returns")

	# ---- B. one colour per row kind, from the one palette -------------------
	var out: Color = script.row_color(E.DAMAGE, false, false)
	var taken: Color = script.row_color(E.DAMAGE, true, false)
	var crit: Color = script.row_color(E.DAMAGE, false, true)
	_check(out != taken, "damage DEALT and damage TAKEN are different colours (%s vs %s)"
		% [out.to_html(false), taken.to_html(false)])
	_check(crit != out and crit != taken, "a critical is a third colour")
	var fight_colours := {
		"dealt": out, "taken": taken, "crit": crit,
		"heal": script.row_color(E.HEAL), "system": script.row_color(E.SYSTEM),
		"loot": script.row_color(E.LOOT), "quest": script.row_color(E.QUEST),	}
	var seen := {}
	var clashes := []
	for k in fight_colours:
		var key: String = str(fight_colours[k].to_html(false))
		if seen.has(key):
			clashes.append("%s == %s" % [k, seen[key]])
		seen[key] = k
	_check(clashes.is_empty(), "the seven fight row kinds are pairwise distinct (%s)" % str(clashes))

	# Every key row_key() hands out resolves. A missing key THROWS, so this is
	# the leg that makes that class of defect a red test instead of a crash.
	var missing := []
	for t in [E.DAMAGE, E.HEAL, E.SYSTEM, E.LOOT, E.QUEST, E.GUILD, E.TRADE]:
		for inbound in [false, true]:
			for critical in [false, true]:
				var key: String = script.row_key(t, inbound, critical)
				if not UIStyles.COLORS.has(key):
					missing.append("%s/%s" % [t, key])
	_check(missing.is_empty(), "every row colour key exists in the palette (%s)" % str(missing))
	# The negative control, stated as the reason the law exists: the raw
	# palette picks COLLIDE (`warning` and `accent_gold` are the same colour),
	# which is how a critical, a quest and a loot row all read as one gold.
	_check(UIStyles.COLORS["warning"] == UIStyles.COLORS["accent_gold"],
		"the palette still holds the colliding pair the old raw picks used")
	_check(script.row_color(E.DAMAGE, false, true) != UIStyles.COLORS["warning"],
		"a critical no longer uses that colliding gold")

	# ---- C. direction, resolved from the local player -----------------------
	# The real owner of "who plays here" seats a local player; the log then names
	# it without a second source. `--script` runs load PlayerManager but nobody
	# is seated, so the leg seats one and takes it back out.
	var pm := root.get_node_or_null("PlayerManager")
	var installed := false
	if pm == null:
		pm = _install_local_player("Aria")
		installed = true
		await process_frame
	var seated := pm != null and pm.has_method("set_local_player")
	var local_body: Node = null
	if seated:
		var src := GDScript.new()
		src.source_code = "extends Node\nvar display_name := \"Aria\"\nvar entity_id := \"probe_local\"\nvar health := 100\nvar max_health := 100\nvar mana := 100\nvar max_mana := 100\n"
		src.reload()
		local_body = src.new()
		local_body.name = "ProbeLocalBody"
		root.add_child(local_body)
		pm.set_local_player(local_body)
		await process_frame
		log.clear()
		log.log_damage("Aria", 11, "Fire", "Pyromancer")
		log.log_damage("Wolf", 4, "Physical", "Aria")
		await process_frame
		var text := rtl.get_parsed_text()
		_check(text.contains("You take 11 Fire damage from Pyromancer"),
			"a blow on the local player reads as TAKEN (%s)" % text.strip_edges())
		_check(text.contains("Aria hits Wolf for 4 Physical damage"),
			"a blow the local player deals reads as DEALT")
		# get_parsed_text() strips BBCode, so the tags cannot be counted here; the
		# drawn line count is what proves a rebuild is not duplicating rows.
		_check(text.count("You take 11 Fire damage from Pyromancer") == 1
			and text.count("Aria hits Wolf for 4 Physical damage") == 1,
			"two rows are drawn once each, not duplicated")
		_check(rtl.get_paragraph_count() == 3,
			"two lines are three paragraphs (each row ends in a newline): %d" % rtl.get_paragraph_count())
		pm.set_local_player(null)
		await process_frame
		_check(not log._is_local_name("Aria"), "with no local player seated, nothing is local")
	else:
		_note("no PlayerManager with set_local_player here; the name leg is skipped")
	log.clear()
	log.log_damage_taken("Pyromancer", 3, "Fire")
	await process_frame
	_check(rtl.get_parsed_text().contains("You take 3 Fire damage from Pyromancer"),
		"log_damage_taken names the direction without a target name")

	# ---- D. the chips fit the panel ----------------------------------------
	var widths := []
	var outside := []
	var bar: Control = log.get("_filter_bar")
	for entry_type in log.get("_filter_buttons"):
		var btn: Control = log.get("_filter_buttons")[entry_type]
		widths.append(int(btn.size.x))
		if btn.position.x + btn.size.x > int(log.size.x) + 1:
			outside.append("%s to %d of %d" % [btn.text, int(btn.position.x + btn.size.x), int(log.size.x)])
	_check(bar is HFlowContainer, "the filter bar wraps instead of overflowing")
	_check(outside.is_empty(), "every filter chip sits inside the log's rect (%s)" % str(outside))
	_check(widths.size() == 8, "eight filter chips are built (%d)" % widths.size())

	# ---- E. the follow law --------------------------------------------------
	log.clear()
	for i in range(60):
		log.log_system("line %02d" % i)
	for i in range(4):
		await process_frame
	var scroll: ScrollContainer = log.get("_scroll")
	var bar_v := scroll.get_v_scroll_bar()
	var lowest := int(bar_v.max_value - bar_v.page)
	_check(log._at_bottom(), "after 60 lines the log rests at the newest line")
	if lowest > 0:
		_check(scroll.scroll_vertical >= lowest - 2,
			"the container is scrolled to the bottom (%d of %d)" % [scroll.scroll_vertical, lowest])
		# A player reading history is never yanked back to the newest line.
		scroll.scroll_vertical = 0
		log.log_system("a line while reading")
		for i in range(4):
			await process_frame
		_check(scroll.scroll_vertical == 0, "a new line does not scroll a player who is reading (%d)"
			% scroll.scroll_vertical)
		# Recompute: the reading leg added a line, so the old bottom is stale.
		lowest = int(bar_v.max_value - bar_v.page)
		scroll.scroll_vertical = lowest
		log.log_system("a line while at the bottom")
		for i in range(4):
			await process_frame
		_check(log._at_bottom(), "a new line follows when the player is at the bottom")
	else:
		_note("the scroll bar has no range in this headless layout (%d of %d); follow not measured"
			% [scroll.scroll_vertical, lowest])
	_check(rtl.fit_content and not rtl.scroll_active,
		"the label fits its content and does not scroll itself (one scroller)")

	# ---- F. the text scale does not compound --------------------------------
	var log2 := _mounted_log(script)
	await process_frame
	var btn2: Control = log2.get("_filter_buttons")[E.SYSTEM]
	var base := btn2.get_theme_font_size("font_size")
	log2.update_accessibility_settings(false, 2.0, false)
	var first := btn2.get_theme_font_size("font_size")
	log2.update_accessibility_settings(false, 2.0, false)
	var second := btn2.get_theme_font_size("font_size")
	_check(base > 0, "the chip has a base font size (%d)" % base)
	_check(first == int(round(float(base) * 2.0)),
		"the first 2x pass scales the BASE (%d -> %d)" % [base, first])
	_check(second == first, "a second 2x pass does not compound (%d -> %d)" % [first, second])
	log2.update_accessibility_settings(false, 1.0, false)
	_check(btn2.get_theme_font_size("font_size") == base,
		"a pass at 1x walks the size back to the base (%d)" % btn2.get_theme_font_size("font_size"))

	log.queue_free()
	log2.queue_free()
	if local_body != null and is_instance_valid(local_body):
		local_body.queue_free()
	if installed and is_instance_valid(pm):
		pm.queue_free()
	await process_frame
