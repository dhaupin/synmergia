## FactionUI - faction standing, allegiance and the faction roster.
##
## Pass 9 (AAA polish): each faction is ONE CardPanel card that says its state
## in words -- the name with the standing word (Neutral .. Exalted) beside it,
## the reputation count and the war state on the caption line below, then the
## faction's own description and any perks. Before this, a row was a raw
## stylebox with a bare "Rep: 0" and a " [AT WAR]" label whose spaces pushed
## it off the row, and the standing was told by ink colour alone.
##
## The roster rides ONE DragScroll body (the shared drag law), so the board
## keeps its authored size on 1280x720 and the base viewport clamp can shrink
## it on 800x450 without the last card spilling past the plate. The service's
## own signals refresh the pane live: a reputation change for this player or
## a war declaration/ending shows without closing and reopening it.
extends "res://ui/components/ui_panel.gd"
class_name FactionUI

const DragScroll = preload("res://ui/components/drag_scroll.gd")

## The authored board: wide enough for a faction name and its standing word on
## one line, with the caption lines below.
const BOARD_SIZE: Vector2 = Vector2(500.0, 440.0)

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _factionmanager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FactionManager")) if tree and tree.root else null

var _factions: Array = []
var _selected_faction: Dictionary = {}
var _summary_label: Label = null
var _signals_bound: bool = false

func _ready() -> void:
	super._ready()
	set_title("Factions")
	set_panel_size(BOARD_SIZE)
	_seat_in_canvas()

## Centre the board in the canvas through the base's one seat. Without this
## the pane sat flush in the top-left corner over the HUD.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(BOARD_SIZE)

func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return

	var main := add_content_to_panel(panel)
	main.add_theme_constant_override("separation", UIStyles.space("sm"))

	# The standing summary: ONE caption line that says in words what the list
	# below holds. A polite live region, so a standing change is spoken.
	_summary_label = Label.new()
	_summary_label.name = "Summary"
	_summary_label.theme_type_variation = "CaptionLabel"
	_summary_label.text = ""
	_summary_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_summary_label.clip_text = true
	_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.set_live_region(_summary_label)
	main.add_child(_summary_label)

	# Faction roster (one drag-scroll body; the floor is rung-based, never a
	# raw pixel gap, and keeps the board well inside the 800x450 clamp).
	var scroll := DragScroll.new()
	scroll.name = "FactionScroll"
	scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 6)
	main.add_child(scroll)

	var list := VBoxContainer.new()
	list.name = "FactionList"
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", UIStyles.space("sm"))
	scroll.set_content(list)
	UIStyles.apply_accessibility(scroll, "Faction list",
		"Each faction is one card: your standing, your reputation and any war.",
		Control.FOCUS_NONE)

func _on_open() -> void:
	_seat_in_canvas()
	_bind_service_signals()
	_refresh_factions()

## The service's own signals refresh the roster live: a reputation change for
## THIS player, or a war declared or ended, must show on an open pane.
func _bind_service_signals() -> void:
	if _signals_bound:
		return
	var svc := _factionmanager()
	if svc == null:
		return
	if svc.has_signal("reputation_changed") \
			and not svc.reputation_changed.is_connected(_on_reputation_changed):
		svc.reputation_changed.connect(_on_reputation_changed)
	if svc.has_signal("war_declared") and not svc.war_declared.is_connected(_on_war_changed):
		svc.war_declared.connect(_on_war_changed)
	if svc.has_signal("war_ended") and not svc.war_ended.is_connected(_on_war_changed):
		svc.war_ended.connect(_on_war_changed)
	_signals_bound = true

func _on_reputation_changed(player_id: String, _faction_id: String, _old_rep: int,
		_new_rep: int) -> void:
	if not visible or player_id != _player_id:
		return
	_refresh_factions()

func _on_war_changed(_first, _second) -> void:
	if visible:
		_refresh_factions()

func _refresh_factions() -> void:
	var list: VBoxContainer = find_child("FactionList", true, false) as VBoxContainer
	if list == null:
		return

	# Leave the box NOW, then free: queue_free alone left the old rows in the
	# tree for a frame, so the fresh twin was renamed Row_2 and the
	# accessibility tree saw every faction twice.
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()

	var svc := _factionmanager()
	if svc == null:
		_set_summary("")
		list.add_child(_empty_state("Factions unavailable",
			"Faction records cannot be read right now."))
		return

	# Load all factions
	_factions = svc.get_all_factions()

	if _factions.is_empty():
		_set_summary("")
		list.add_child(_empty_state("No factions yet",
			"Faction standing will appear here once records load."))
		return

	var at_war: int = 0
	for faction in _factions:
		if svc.get_faction_wars(str(_field(faction, "id", ""))).size() > 0:
			at_war += 1
	var faction_word := "faction" if _factions.size() == 1 else "factions"
	var summary := "Your standing with %d %s." % [_factions.size(), faction_word]
	if at_war == 1:
		summary += " 1 at war."
	elif at_war > 1:
		summary += " %d at war." % at_war
	_set_summary(summary)

	for faction in _factions:
		list.add_child(_create_faction_row(faction))

func _set_summary(text: String) -> void:
	if _summary_label == null or not is_instance_valid(_summary_label):
		return
	_summary_label.text = text
	_summary_label.visible = text != ""

## An empty roster says so in a titled card instead of leaving a blank dark
## body: the same shape Market, Container, Party and Guild use.
func _empty_state(title_text: String, hint_text: String) -> Control:
	var center := CenterContainer.new()
	center.name = "EmptyStateView"
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyState"
	card.theme_type_variation = "CardPanel"
	# Pin the wrap width inside the 500-wide board: a wrapped Label with no
	# authored width reports one character per line as its minimum height.
	card.custom_minimum_size.x = float(UIStyles.space("xl") * 12)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.name = "EmptyBody"
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	card.add_child(box)
	var title := Label.new()
	title.name = "EmptyTitle"
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var hint := Label.new()
	hint.name = "EmptyHint"
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	return center

## One faction card. `faction` may be a Faction resource or a plain Dictionary
## (the service hands out resources; probes hand out dictionaries).
##
## The card is a PanelContainer whose ONE direct child is the HBoxContainer
## holding the NAME label first (the round-12 law pins the row's first label
## as the faction name, read as a direct Label child of the row's HBox).
## The left cell is the name; the right cell stacks the standing word, the war
## state, the reputation count, the faction's description and any perks.
func _create_faction_row(faction) -> Control:
	var fid: String = str(_field(faction, "id", ""))
	var panel := PanelContainer.new()
	panel.name = "FactionRow"
	panel.theme_type_variation = "CardPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var head := HBoxContainer.new()
	head.name = "RowTop"
	head.add_theme_constant_override("separation", UIStyles.space("md"))
	panel.add_child(head)

	# Faction name. The Faction schema field is display_name (reading
	# "name" rendered a column of "?" -- round-12 screenshot). Fall
	# back hard so a row can never be anonymous again.
	var faction_name: String = _faction_display_name(faction)

	var player_rep: int = 0
	if _player_id != "" and _factionmanager():
		player_rep = _factionmanager().get_reputation(_player_id, fid)

	var name_lbl := Label.new()
	name_lbl.name = "RowName"
	name_lbl.text = faction_name
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.clip_text = true
	name_lbl.tooltip_text = faction_name
	UIStyles.apply_font_rung(name_lbl, "label")
	head.add_child(name_lbl)

	var detail := VBoxContainer.new()
	detail.name = "RowDetail"
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", UIStyles.space("xs"))
	head.add_child(detail)

	# First detail line: the standing WORD on the left (Neutral .. Exalted) in
	# the standing's ink, the war state on the right. The word carries the
	# meaning; colour only supports it.
	var standing := HBoxContainer.new()
	standing.name = "RowStanding"
	standing.add_theme_constant_override("separation", UIStyles.space("sm"))
	detail.add_child(standing)

	var rank_lbl := Label.new()
	rank_lbl.name = "RowRank"
	rank_lbl.text = _rank_word(player_rep, fid)
	rank_lbl.theme_type_variation = "CaptionLabel"
	rank_lbl.add_theme_color_override("font_color", _get_rep_color(player_rep))
	rank_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	standing.add_child(rank_lbl)

	var enemies: Array = []
	if _factionmanager():
		for enemy in _factionmanager().get_faction_wars(fid):
			enemies.append(_faction_display_name(enemy))

	var war_lbl := Label.new()
	war_lbl.name = "RowWar"
	war_lbl.theme_type_variation = "CaptionLabel"
	if enemies.is_empty():
		war_lbl.text = "At peace"
	else:
		if enemies.size() == 1:
			war_lbl.text = "At war with %s" % str(enemies[0])
		else:
			war_lbl.text = "At war with %s" % ", ".join(enemies)
		war_lbl.add_theme_color_override("font_color", UIStyles.COLORS.error)
	war_lbl.tooltip_text = war_lbl.text
	standing.add_child(war_lbl)

	var rep_lbl := Label.new()
	rep_lbl.name = "RowRep"
	rep_lbl.text = "%s reputation" % _fmt_int(player_rep)
	rep_lbl.theme_type_variation = "CaptionLabel"
	rep_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_child(rep_lbl)

	# Rank progress in plain words (round 25): current rank name lives in
	# RowRank above; this line names the next rung and what is left to reach
	# it, or says the top rank is reached.
	var progress := _rank_progress(fid, player_rep)
	var prog_lbl := Label.new()
	prog_lbl.name = "RowProgress"
	if bool(progress.get("is_top", true)):
		var top_name := str(progress.get("name", ""))
		prog_lbl.text = "Top rank reached (%s)." % top_name if top_name != "" else "Top rank reached."
	else:
		prog_lbl.text = "Next rank: %s at %s reputation (%s more)." % [
			str(progress.get("next_name", "")),
			_fmt_int(int(progress.get("next_threshold", 0))),
			_fmt_int(int(progress.get("remaining", 0))),
		]
	prog_lbl.theme_type_variation = "CaptionLabel"
	prog_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prog_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_child(prog_lbl)

	var description: String = str(_field(faction, "description", ""))
	if description != "":
		var desc_lbl := Label.new()
		desc_lbl.name = "RowDescription"
		desc_lbl.text = description
		desc_lbl.theme_type_variation = "CaptionLabel"
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail.add_child(desc_lbl)

	# Perks only when the faction grants one: an empty "Perks:" line is noise.
	var perks: Array = []
	var discount: float = float(_field(faction, "shop_discount", 0.0))
	var bonus: float = float(_field(faction, "quest_rewards_bonus", 0.0))
	if discount > 0.0:
		# Round 25: the discount is a top-rank quartermaster benefit, so the
		# perks line names the rank that grants it.
		var rs: Array = _field(faction, "ranks", [])
		var top_name := ""
		if rs.size() > 0 and rs[rs.size() - 1] is Dictionary:
			top_name = str(rs[rs.size() - 1].get("name", ""))
		if top_name != "":
			perks.append("%d%% quartermaster discount at %s rank" % [int(round(discount * 100.0)), top_name])
		else:
			perks.append("%d%% quartermaster discount at top rank" % int(round(discount * 100.0)))
	if bonus > 0.0:
		perks.append("%d%% more quest rewards" % int(round(bonus * 100.0)))
	if not perks.is_empty():
		var perk_lbl := Label.new()
		perk_lbl.name = "RowPerks"
		perk_lbl.text = "Perks: %s." % ", ".join(perks)
		perk_lbl.theme_type_variation = "CaptionLabel"
		perk_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		perk_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail.add_child(perk_lbl)

	# Rival standing in plain words (round 26): the rule, the floor and the
	# exact loss of every turn-in in reach, shown BEFORE the player commits.
	var rival_text: String = ""
	var svc := _factionmanager()
	if _player_id != "" and svc != null and svc.has_method("rival_line"):
		rival_text = str(svc.rival_line(fid, _player_id))
	if rival_text != "":
		var rival_lbl := Label.new()
		rival_lbl.name = "RowRival"
		rival_lbl.text = rival_text
		rival_lbl.theme_type_variation = "CaptionLabel"
		rival_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rival_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rival_lbl.tooltip_text = rival_text
		detail.add_child(rival_lbl)

	return panel

## The standing word from the service's own ladder (Neutral .. Exalted), so
## the pane never re-derives the rank thresholds.
func _rank_word(rep: int, faction_id: String = "") -> String:
	var svc := _factionmanager()
	if svc != null and svc.has_method("get_reputation_rank"):
		return str(svc.get_reputation_rank(rep, faction_id))
	return "Neutral" if rep >= 0 else "Unfriendly"

## Authored rank progress for this faction at this reputation. Falls back to
## a one-rung ladder so the pane never crashes on a malformed record.
func _rank_progress(faction_id: String, rep: int) -> Dictionary:
	var svc := _factionmanager()
	if svc != null and svc.has_method("get_rank_progress"):
		return svc.get_rank_progress(faction_id, rep)
	return {"is_top": true, "name": "Neutral"}

## A faction's display name with the hard fallback chain (never "?" and never
## blank). Accepts a Faction resource or a Dictionary.
func _faction_display_name(faction) -> String:
	var nm: String = str(_field(faction, "display_name", ""))
	if nm == "":
		nm = str(_field(faction, "name", ""))
	if nm == "":
		nm = str(_field(faction, "id", ""))
	if nm == "":
		nm = "Unknown faction"
	return nm

## 1500 -> "1,500", -250 -> "-250": a reputation count is read at a glance.
static func _fmt_int(value: int) -> String:
	var digits := str(absi(value))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	out = digits + out
	return ("-" + out) if value < 0 else out

func _get_rep_color(rep: int) -> Color:
	if rep >= 10000:
		return UIStyles.COLORS.accent_gold
	elif rep >= 5000:
		return UIStyles.COLORS.success
	elif rep >= 1000:
		return UIStyles.COLORS.info
	elif rep >= 0:
		return UIStyles.COLORS.text_primary
	else:
		return UIStyles.COLORS.warning

func set_player_id(player_id: String) -> void:
	_player_id = player_id
	if visible:
		_refresh_factions()


## Resource.get(key, default) lost its default arg in 4.7.2; factions may
## arrive as Dictionary or Resource, so read defensively through either.
func _field(obj, key: String, default_val) -> Variant:
	if obj is Dictionary:
		return obj.get(key, default_val)
	if obj != null and key in obj:
		var v = obj.get(key)
		if v != null:
			return v
	return default_val
