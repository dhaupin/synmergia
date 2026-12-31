## test_faction_panel - the Factions pane tells the truth in words.
##
## Pass 9's AAA sweep of the Factions pane found:
##   * a row was a raw stylebox with a bare "Rep: 0" label and a " [AT WAR]"
##     label whose leading spaces pushed it off the row; the standing was told
##     by ink colour alone, and the faction's description and perks never
##     showed at all;
##   * the list was cleared with queue_free alone, so two refreshes in one
##     frame left twin rows in the tree for a frame;
##   * nothing refreshed an open pane when reputation changed or a war was
##     declared: the player had to close and reopen it;
##   * the board was a flat 500x400 with no scroll floor law, and the empty
##     card's caption painted a second muted ink over CaptionLabel.
##
## The gate builds the REAL pane over the REAL FactionManager autoload,
## registers the four real faction resources, and reads the labels, the
## variations and the live refresh a player gets.
## Run: bash scripts/godot_test_runner.sh test_faction_panel
extends SceneTree

const FACTION_UI := "res://ui/social/faction_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

const PLAYER := "faction_panel_probe"
const FACTIONS := [
	"res://data/factions/faction_human.tres",
	"res://data/factions/faction_akkan.tres",
	"res://data/factions/faction_neutral.tres",
	"res://data/factions/faction_synthetic.tres",
]

var _pass: int = 0
var _fail: int = 0
var _fm: Node = null
var _ui: Node = null
var _layer: CanvasLayer = null
var _saved_factions: Dictionary = {}
var _saved_reps: Dictionary = {}
var _saved_wars: Dictionary = {}
var _saved_cooldowns: Dictionary = {}


func _initialize() -> void:
	await process_frame
	await _run()
	print("FACTION_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _check(what: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _frames(2)
	_fm = root.get_node_or_null("FactionManager")
	_check("the FactionManager autoload is present", _fm != null)
	if _fm == null:
		return
	_saved_factions = _fm._factions.duplicate()
	_saved_reps = _fm._player_reputations.duplicate(true)
	_saved_wars = _fm._active_wars.duplicate(true)
	_saved_cooldowns = _fm._war_cooldowns.duplicate()

	# A clean, authored world: the four real faction resources, one player at
	# Allied (top) standing with the Human Alliance, and one declared war.
	_fm._factions.clear()
	_fm._player_reputations.clear()
	_fm._active_wars.clear()
	_fm._war_cooldowns.clear()
	for path in FACTIONS:
		var res = load(path)
		if res != null:
			_fm.register_faction(res)
	_fm.modify_reputation(PLAYER, "faction_human", 1500)
	_fm.declare_war("faction_human", "faction_akkan", PLAYER)
	await _frames(1)

	var script: Script = load(FACTION_UI)
	_check("the Factions pane script loads", script != null)
	if script == null:
		_restore()
		return
	# MenuManager is a CanvasLayer and hosts every panel; mount the same way
	# so the pane's own full-rect seat law runs.
	_layer = CanvasLayer.new()
	_layer.name = "FactionProbeLayer"
	root.add_child(_layer)
	_ui = script.new()
	_layer.add_child(_ui)
	await _frames(2)
	var panel := _ui.get_node_or_null("Panel") as PanelContainer
	_check("the pane builds its standard Panel shell", panel != null)
	if panel == null:
		_ui.queue_free()
		_restore()
		return
	_ui.open(PLAYER)
	await _frames(4)

	_leg_chrome(panel)
	_leg_fit(panel)
	_leg_summary_and_rows()
	_leg_row_shapes()
	await _leg_rival_line()
	await _leg_live_refresh()
	await _leg_empty_states()
	await _leg_small_glass()

	_ui.queue_free()
	await process_frame
	_layer.queue_free()
	await process_frame
	_restore()


func _restore() -> void:
	if _fm == null:
		return
	_fm._factions = _saved_factions
	_fm._player_reputations = _saved_reps
	_fm._active_wars = _saved_wars
	_fm._war_cooldowns = _saved_cooldowns


func _list() -> VBoxContainer:
	if _ui == null or not is_instance_valid(_ui):
		return null
	return _ui.find_child("FactionList", true, false) as VBoxContainer


func _rows() -> Array:
	var out: Array = []
	var list := _list()
	if list == null:
		return out
	for child in list.get_children():
		if child is PanelContainer:
			out.append(child)
	return out


func _row_named(name_text: String) -> PanelContainer:
	for row in _rows():
		var nm := row.find_child("RowName", true, false) as Label
		if nm != null and nm.text == name_text:
			return row
	return null


func _label(row: Node, node_name: String) -> Label:
	return row.find_child(node_name, true, false) as Label if row != null else null


func _leg_chrome(panel: PanelContainer) -> void:
	var canvas: Rect2 = root.get_visible_rect()
	var rect: Rect2 = panel.get_global_rect()
	_check("the board sits inside the 1280x720 canvas", canvas.encloses(rect), "rect=%s" % str(rect))
	_check("the board is centred in the canvas",
		absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"centre=%s rect=%s" % [str(rect.get_center()), str(rect)])
	var title := _ui.get_node_or_null("Panel/Main/Header/Title") as Label
	_check("the header reads 'Factions' in the TitleLabel variation",
		title != null and title.text == "Factions" and String(title.theme_type_variation) == "TitleLabel",
		title.text if title != null else "<no title>")
	_check("the header carries the close (X) chip",
		_ui.get_node_or_null("Panel/Main/Header/CloseButton") != null)
	var spoken: String = str(panel.get("accessibility_name"))
	_check("the board speaks its own title", spoken == "Factions", spoken)


func _leg_fit(panel: PanelContainer) -> void:
	var scroll := _ui.find_child("FactionScroll", true, false)
	_check("the roster rides a DragScroll body",
		scroll is ScrollContainer and scroll.get_script() != null
			and String(scroll.get_script().resource_path).ends_with("drag_scroll.gd"),
		str(scroll.get_script().resource_path) if scroll != null and scroll.get_script() != null else "none")
	var main := _ui.get_node_or_null("Panel/Main") as Control
	_check("the pane builds its standard Main column", main != null)
	if main != null and panel != null:
		var style := panel.get_theme_stylebox("panel")
		var need_h: float = main.get_combined_minimum_size().y + style.get_minimum_size().y
		_check("the content's own minimum height fits the 800x450 92% clamp (414 px)",
			need_h <= 414.0, "need=%.1f" % need_h)
	var summary := _ui.find_child("Summary", true, false) as Label
	_check("the standing summary is a caption live region",
		summary != null and String(summary.theme_type_variation) == "CaptionLabel",
		String(summary.theme_type_variation) if summary != null else "<no summary>")


func _leg_summary_and_rows() -> void:
	var summary := _ui.find_child("Summary", true, false) as Label
	_check("the summary counts the factions and the wars in words",
		summary != null and summary.visible
			and summary.text == "Your standing with 4 factions. 2 at war.",
		summary.text if summary != null else "<no summary>")
	var rows := _rows()
	_check("every registered faction is one card", rows.size() == 4, "rows=%d" % rows.size())

	var human := _row_named("Human Alliance")
	_check("the Human Alliance card exists and names the faction", human != null)
	if human != null:
		_check("a faction card is a CardPanel",
			String(human.theme_type_variation) == "CardPanel", String(human.theme_type_variation))
		var rank := _label(human, "RowRank")
		_check("the standing shows as the authored rank name (Allied at 1,500)",
			rank != null and rank.text == "Allied", rank.text if rank != null else "<no rank>")
		_check("the standing word is a caption",
			rank != null and String(rank.theme_type_variation) == "CaptionLabel")
		var rep := _label(human, "RowRep")
		_check("the reputation count is grouped and in words",
			rep != null and rep.text == "1,500 reputation", rep.text if rep != null else "<no rep>")
		var war := _label(human, "RowWar")
		_check("the war names its enemy in words",
			war != null and war.text == "At war with Akkan Horde", war.text if war != null else "<no war>")
		_check("an at-war line takes the error ink",
			war != null and war.has_theme_color_override("font_color")
				and war.get_theme_color("font_color") == UIStyles.COLORS.error)
		_check("the war line carries the full sentence as its tooltip",
			war != null and war.tooltip_text == war.text)
		var desc := _label(human, "RowDescription")
		_check("the faction description is shown and wraps",
			desc != null and desc.text.begins_with("Survivors of the eastern plains")
				and desc.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART
				and String(desc.theme_type_variation) == "CaptionLabel",
			desc.text if desc != null else "<no desc>")
		var prog_h := _label(human, "RowProgress")
		_check("top rank says so in plain words",
			prog_h != null and prog_h.text == "Top rank reached (Allied).",
			prog_h.text if prog_h != null else "<no progress>")
		var perks_h := _label(human, "RowPerks")
		_check("the top-rank quartermaster discount is named with its rank",
			perks_h != null and perks_h.text == "Perks: 5% quartermaster discount at Allied rank.",
			perks_h.text if perks_h != null else "<no perks>")
		var rival_h := _label(human, "RowRival")
		_check("the Human card names its rival, the half-loss rule and the floor in words",
			rival_h != null and rival_h.text.begins_with("Rival: Akkan Horde.")
				and rival_h.text.contains("half, rounded down, never below 0")
				and rival_h.text.contains("lowers it by 7")
				and rival_h.text.contains("by 20") and rival_h.text.ends_with("Akkan Horde standing now: 0."),
			rival_h.text if rival_h != null else "<no rival>")
		_check("the rival line is a wrapping caption with its sentence as tooltip",
			rival_h != null and String(rival_h.theme_type_variation) == "CaptionLabel"
				and rival_h.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART
				and rival_h.tooltip_text == rival_h.text)

	var akkan := _row_named("Akkan Horde")
	if akkan != null:
		var war_a := _label(akkan, "RowWar")
		_check("the other side of the war also says so",
			war_a != null and war_a.text == "At war with Human Alliance",
			war_a.text if war_a != null else "<no war>")
		var rank_a := _label(akkan, "RowRank")
		_check("zero reputation is Neutral in the faction's own ladder",
			rank_a != null and rank_a.text == "Neutral", rank_a.text if rank_a != null else "<no rank>")
		var rival_a := _label(akkan, "RowRival")
		_check("the Akkan card names the Human Alliance as its rival and their standing",
			rival_a != null and rival_a.text.begins_with("Rival: Human Alliance.")
				and rival_a.text.ends_with("Human Alliance standing now: 1500."),
			rival_a.text if rival_a != null else "<no rival>")
		var prog_a := _label(akkan, "RowProgress")
		_check("the next rank and what is left are plain words",
			prog_a != null and prog_a.text == "Next rank: Cairn-Sworn at 100 reputation (100 more).",
			prog_a.text if prog_a != null else "<no progress>")

	var neutral := _row_named("Neutral")
	if neutral != null:
		var war_n := _label(neutral, "RowWar")
		_check("a faction with no war says At peace in words",
			war_n != null and war_n.text == "At peace", war_n.text if war_n != null else "<no war>")
		_check("At peace paints no error ink",
			war_n != null and not war_n.has_theme_color_override("font_color"))


func _leg_row_shapes() -> void:
	# The row builder takes a Faction resource or a Dictionary (probes hand out
	# dictionaries), shows the faction's perks when it grants any, and never
	# leaves a card anonymous.
	var perk_row: Control = _ui._create_faction_row({
		"id": "faction_probe_perks",
		"display_name": "Harbour Guild",
		"description": "Keeps the docks.",
		"shop_discount": 0.1,
		"quest_rewards_bonus": 0.25,
		"ranks": [{"name": "Friendly", "threshold": 0}, {"name": "Partner", "threshold": 500}],
	})
	var pk := _label(perk_row, "RowPerks")
	_check("perks are named as percentages when the faction grants them",
		pk != null and pk.text == "Perks: 10% quartermaster discount at Partner rank, 25% more quest rewards.",
		pk.text if pk != null else "<no perks>")
	_check("perks line is a wrapping caption",
		pk != null and String(pk.theme_type_variation) == "CaptionLabel"
			and pk.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART)
	var first := _label(perk_row, "RowName")
	_check("a dictionary faction shows its display_name", first != null and first.text == "Harbour Guild",
		first.text if first != null else "<no name>")
	var name_shape := perk_row.find_child("RowName", true, false) as Label
	var name_size_ok := false
	if name_shape != null:
		var want: int = UIStyles.font_rung("label")
		name_size_ok = name_shape.get_theme_font_size("font_size") == want
	_check("the faction name is read at the label rung", name_size_ok,
		str(name_shape.get_theme_font_size("font_size")) if name_shape != null else "<no name>")

	var anon: Control = _ui._create_faction_row({})
	var anon_name := _label(anon, "RowName")
	_check("an empty faction never renders '?' or blank",
		anon_name != null and anon_name.text != "?" and anon_name.text != "",
		anon_name.text if anon_name != null else "<no name>")
	perk_row.free()
	anon.free()


func _leg_rival_line() -> void:
	# The pane's rival wording is the applied rule, not a separate story: seed
	# Akkan at 40, read the row, apply +15 Human, and check the drop is the 7
	# the row promised; then check the floor at 0.
	_fm.set_reputation(PLAYER, "faction_human", 100)
	_fm.set_reputation(PLAYER, "faction_akkan", 40)
	_ui._refresh_factions()
	await _frames(2)
	var human := _row_named("Human Alliance")
	var rival_h := _label(human, "RowRival")
	var line := rival_h.text if rival_h != null else ""
	var loss15: int = _fm.rival_loss("faction_human", 15)
	var loss40: int = _fm.rival_loss("faction_human", 40)
	_check("the pane states the applied numbers for the 15 and 40 point turn-ins",
		loss15 == 7 and loss40 == 20 and line.contains("a 15-point hand-in lowers it by 7")
			and line.contains("a 40-point deed by 20") and line.contains("Akkan Horde standing now: 40."), line)
	_fm.modify_reputation(PLAYER, "faction_human", 15)
	await _frames(2)
	var akkan_after: int = _fm.get_reputation(PLAYER, "faction_akkan")
	_check("applying +15 Human lowers Akkan by exactly the 7 the pane named",
		akkan_after == 40 - loss15 and akkan_after == 33, "akkan=%d" % akkan_after)
	human = _row_named("Human Alliance")
	rival_h = _label(human, "RowRival")
	_check("the open pane refreshes the rival's standing after the gain",
		rival_h != null and rival_h.text.ends_with("Akkan Horde standing now: 33."),
		rival_h.text if rival_h != null else "<no rival>")
	_fm.set_reputation(PLAYER, "faction_akkan", 3)
	_ui._refresh_factions()
	await _frames(2)
	_fm.modify_reputation(PLAYER, "faction_human", 40)
	await _frames(2)
	human = _row_named("Human Alliance")
	rival_h = _label(human, "RowRival")
	_check("the floor is 0 on the pane and in the applied standing",
		_fm.get_reputation(PLAYER, "faction_akkan") == 0 and rival_h != null
			and rival_h.text.contains("never below 0") and rival_h.text.ends_with("Akkan Horde standing now: 0."),
		rival_h.text if rival_h != null else "<no rival>")
	# Restore the standing the rest of the panel receipt reads.
	_fm.set_reputation(PLAYER, "faction_human", 1500)
	_fm.set_reputation(PLAYER, "faction_akkan", 0)
	_ui._refresh_factions()
	await _frames(2)


func _leg_live_refresh() -> void:
	# The service's own reputation_changed signal refreshes the open pane.
	var before := _rows().size()
	_fm.modify_reputation(PLAYER, "faction_human", 8500)
	await _frames(3)
	var human := _row_named("Human Alliance")
	var rank := _label(human, "RowRank")
	var rep := _label(human, "RowRep")
	_check("a reputation change refreshes the open pane (top rank Allied)",
		rank != null and rank.text == "Allied", rank.text if rank != null else "<no rank>")
	_check("and the count follows the clamped total (10,000)",
		rep != null and rep.text == "10,000 reputation", rep.text if rep != null else "<no rep>")
	_check("the refresh leaves no twin rows behind", _rows().size() == before,
		"rows=%d" % _rows().size())


func _leg_empty_states() -> void:
	_fm._factions.clear()
	_ui._refresh_factions()
	await _frames(2)
	var list := _list()
	_check("with no factions the list holds ONE empty card",
		list != null and list.get_child_count() == 1, "children=%d" % (list.get_child_count() if list != null else -1))
	var card := _ui.find_child("EmptyState", true, false) as PanelContainer
	_check("the empty card is the shared CardPanel shape",
		card != null and String(card.theme_type_variation) == "CardPanel")
	var title := _ui.find_child("EmptyTitle", true, false) as Label
	_check("the empty card titles itself",
		title != null and title.text == "No factions yet"
			and String(title.theme_type_variation) == "TitleLabel",
		title.text if title != null else "<no title>")
	var hint := _ui.find_child("EmptyHint", true, false) as Label
	_check("the empty hint wears the caption rung and paints no second ink",
		hint != null and String(hint.theme_type_variation) == "CaptionLabel"
			and not hint.has_theme_color_override("font_color"))
	var summary := _ui.find_child("Summary", true, false) as Label
	_check("the summary hides itself when there is nothing to count",
		summary != null and not summary.visible)

	for path in FACTIONS:
		var res = load(path)
		if res != null:
			_fm.register_faction(res)
	_ui._refresh_factions()
	await _frames(3)
	_check("the roster comes back with one row per faction and no twins",
		_rows().size() == 4, "rows=%d" % _rows().size())


func _leg_small_glass() -> void:
	# Headless cannot give the root window an 800x450 canvas (the project's
	# stretch mode keeps the 1280x720 canvas), so the pane is mounted in a real
	# 800x450 parent box, the way a small host lays it out, and seated again.
	var host := Control.new()
	host.name = "SmallGlass"
	host.position = Vector2.ZERO
	host.size = Vector2(800, 450)
	root.add_child(host)
	_ui.reparent(host)
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(3)
	_ui._seat_in_canvas()
	await _frames(3)
	var panel := _ui.get_node_or_null("Panel") as PanelContainer
	var rect: Rect2 = panel.get_global_rect() if panel != null else Rect2()
	var canvas := Rect2(host.global_position, host.size)
	_check("in an 800x450 box the board fits inside the box", canvas.encloses(rect),
		"rect=%s box=%s" % [str(rect), str(canvas)])
	_check("in an 800x450 box the board height is clamped to the 92% box (414 px)",
		panel != null and panel.get_combined_minimum_size().y <= 414.0 and rect.size.y <= 414.0,
		"min=%s rect=%s" % [str(panel.get_combined_minimum_size()) if panel != null else "?",
			str(rect.size)])
	_check("in an 800x450 box the faction rows are still built", _rows().size() == 4,
		"rows=%d" % _rows().size())
	_ui.reparent(_layer)
	await _frames(2)
	root.remove_child(host)
	host.free()
