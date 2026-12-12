## ActionMenu - Context/right-click action menu for entities
## Uses UIStyles for consistent theming
## Supports both mouse (right-click) and touch (long-press)
extends "res://ui/components/ui_panel.gd"
class_name ActionMenu

const NPCData = preload("res://core/schemas/npc_data.gd")
# Entity is not an autoload (class_name only). ActionMenu uses
# Entity.EntityType.X for menu item classification, which requires
# Entity's class_name registered at parse time. Preload it here.
const Entity = preload("res://core/entities/entity.gd")
# Per-target menu routing reads the TARGET SCHEMA off the targeting
# manager (round 73: a node trait is a second source and drifts). The
# manager is an autoload; the script const + hard-guarded static instance
# access keeps script-mode test boots alive.
const TargetingScript = preload("res://core/targeting/targeting_manager.gd")
# The ONE action vocabulary (id -> words/icon/tint group). The tooltip chips
# and this menu read the same table; an id with no row refuses by name.
const TooltipLib = preload("res://ui/targeting/target_tooltip.gd")

## Verbs the WORLD dispatch handles that no target schema publishes YET.
## This is a declared gap, not a second source: a row here is only offered when
## that schema does not publish the same id (the gate fails on the overlap), and
## `test_action_menu_verbs` prints the list so a schema can adopt them.
## The NPC service rows are additionally filtered by the NPC's own offerings.
const WORLD_EXTRA_VERBS := {
	"npc": ["quest", "trade", "bank", "skill_academy", "blacksmith", "premium", "craft"],
	"ankh": ["ankh_set", "ankh_info"],
	"loot": ["pass"],
	"enemy": ["attack", "spell"],
	"player": ["follow", "view_character"],
}

## The declared world verbs for a schema id (empty when the schema is complete).
static func world_extra_verbs(schema_id: String) -> Array:
	return (WORLD_EXTRA_VERBS.get(schema_id, []) as Array).duplicate()


## The live context menus (round 78). THREE doors build one -- the HUD's own,
## `target_frame` and `party_frames` -- and each of those called
## `ActionMenu.new()` per click without closing the last, so two boxes could
## stand on screen together (measured: 2 visible, one close button over the
## HUD's menu chip). Opening a menu now closes every other one.
static var _live: Array = []

## Menu items
var _menu_panel: PanelContainer
var _menu_items: VBoxContainer
var _target_id: String = ""
var _target_type: int = 0
var _npc_data: NPCData = null
var _item_buttons: Array = []
## The ids of the rows built by the last open (the gate reads this).
var _last_action_ids: Array = []

signal action_selected(action_id: String, target_id: String)
signal menu_closed()

func _ready() -> void:
	super._ready()
	_setup_ui()
	hide()
	visible = false


## Build the base "Panel" node. UIPanel's default _setup_panel() is a
## no-op stub -- subclasses must create the named Panel themselves
## (see dialog_ui.gd). Without this, get_panel() returned null, so
## _setup_ui() bailed and the menu rendered empty (no Talk/Trade items
## for NPC targets).
func _setup_panel() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(200, 80)
	var style := UIStyles.create_panel_style(UIStyles.COLORS.background, UIStyles.COLORS.border, 2, "lg", "sm")
	panel.add_theme_stylebox_override("panel", style)
	panel.name = "Panel"
	panel.focus_mode = Control.FOCUS_ALL
	add_child(panel)


func _setup_ui() -> void:
	var panel := get_panel()
	if not panel:
		return
	var main: VBoxContainer = add_content_to_panel(panel)

	_menu_panel = PanelContainer.new()
	_menu_panel.custom_minimum_size = Vector2(180, 0)

	var style := UIStyles.create_panel_style(UIStyles.COLORS.background,
			UIStyles.COLORS.border_highlight,
			2,
			"md",
			"sm")
	style.bg_color = Color(0.12, 0.12, 0.18, 0.98)
	style.border_color = Color(0.4, 0.35, 0.3)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	_menu_panel.add_theme_stylebox_override("panel", style)
	_menu_panel.z_index = 2000
	main.add_child(_menu_panel)

	_menu_items = VBoxContainer.new()
	_menu_items.name = "MenuItems"
	_menu_panel.add_child(_menu_items)
	# The menu used to announce its NODE name ("ActionMenu") to a screen
	# reader: it never set a title, and the target is the one thing that tells
	# one open from the next. show_menu() refines this per target.
	set_panel_title("Actions")

## Show the action menu for an NPC, with NPC-specific action filtering.
func show_menu_for_npc(position: Vector2, target_id: String, npc_data: NPCData) -> void:
	show_menu(position, target_id, Entity.EntityType.NPC, npc_data)

func open_for_npc(target_id: String, npc_data: Dictionary = {}) -> void:
	# Open menu at screen center for now
	var screen_pos := get_viewport_rect().size / 2
	show_menu(screen_pos, target_id, Entity.EntityType.NPC, null)

func show_menu(position: Vector2, target_id: String, target_type: int, npc_data: NPCData = null) -> void:
	_close_other_menus()
	_target_id = target_id
	_target_type = target_type
	_npc_data = npc_data
	# The title names the target in WORDS. It used to print the raw id
	# ("Actions: village_ankh_VillageAnkh", "Actions: entity_41"), and the close
	# button beside it carried the previous title for ever.
	var who := _target_words()
	_apply_menu_title("Actions: %s" % who if who != "" else "Actions")

	# Lazy build: _menu_panel is created in _ready(), which only runs once
	# the node enters the tree. Guard so a programmatic open on a node not
	# yet in the tree does not crash on get_minimum_size() below.
	if _menu_panel == null:
		_setup_ui()
	if _menu_panel == null:
		push_warning("ActionMenu: panel not built, cannot open menu")
		return

	_populate_menu()
	# Place the PANEL, not its row box: `_menu_items` sits in a Container, which
	# sorts its child every layout pass, so the old write to
	# `_menu_panel.global_position` was overridden and every menu drew at the
	# canvas origin (measured: panel rect (0,0 200x148) for a click at 300,200).
	_place_panel_at(position)
	if not _live.has(self):
		_live.append(self)

	open("")

func _on_open() -> void:
	pass

func _on_close() -> void:
	_target_id = ""
	_target_type = 0


## ============================================================================
## ONE MENU AT A TIME, NAMED IN WORDS, PLACED AT THE POINTER
## ============================================================================

## Close every other live menu. Prunes menues whose node was freed, so the
## registry cannot grow stale across a session or a test boot.
func _close_other_menus() -> void:
	var keep: Array = []
	for m in _live:
		if not is_instance_valid(m):
			continue
		if m == self:
			keep.append(m)
			continue
		if (m as Control).visible:
			m.close()
			m.menu_closed.emit()
		keep.append(m)
	_live.assign(keep)

## How many context menus are visible right now (a gate reads this).
static func visible_menu_count() -> int:
	var n := 0
	for m in _live:
		if is_instance_valid(m) and (m as Control).visible:
			n += 1
	return n

## The target's playable name, in words. The registry's own name wins; the id
## is only read when it can be read as a name, and an INTERNAL shape
## (`entity_41`, `drop_..._12`, an auto-name) answers "" -- no id is ever shown.
func _target_words() -> String:
	var registered := ""
	if _npc_data != null and "display_name" in _npc_data:
		registered = str(_npc_data.display_name)
	if registered.strip_edges() == "":
		var tm = TargetingScript.instance
		if tm != null and _target_id != "" and tm.has_method("get_targetable"):
			var info: Dictionary = tm.get_targetable(_target_id)
			var name_key := str(info.get("name", ""))
			if name_key != "" and name_key != _target_id:
				registered = name_key
	return readable_target_name(_target_id, registered)

## A readable name for a target id. `registered` is the name the registry
## already holds ("Village Ankh"); an empty answer means "show no name".
static func readable_target_name(target_id: String, registered: String = "") -> String:
	var given := registered.strip_edges()
	if given != "" and not is_internal_id(given):
		return given
	if is_internal_id(target_id):
		return ""
	return humanize_target_id(target_id)

## True for an id shape a player must never read: an engine auto-name, a path,
## a numeric handle, or a bare kind+number (`entity_41`).
static func is_internal_id(value: String) -> bool:
	var raw := value.strip_edges()
	if raw == "":
		return true
	if raw.begins_with("@") or raw.contains(":") or raw.begins_with("res://"):
		return true
	var parts := raw.split("_", false)
	var digits := 0
	for p in parts:
		if _is_digits(str(p)):
			digits += 1
	return digits > 0 and digits >= parts.size() - 1

## The words hidden in an id: a camel segment wins ("village_ankh_VillageAnkh"
## -> "Village Ankh"); otherwise the kind prefix is dropped and the rest read.
static func humanize_target_id(target_id: String) -> String:
	var parts := target_id.strip_edges().split("_", false)
	for i in range(parts.size() - 1, -1, -1):
		if _has_upper(str(parts[i])):
			return _camel_words(str(parts[i]))
	const KIND_PREFIX := ["entity", "npc", "enemy", "player", "drop", "node", "object", "gateway", "ankh", "prop"]
	var kept: Array = []
	for i in range(parts.size()):
		var p := str(parts[i])
		if KIND_PREFIX.has(p.to_lower()):
			continue
		kept.append(p)
	if kept.is_empty():
		return ""
	var text := " ".join(kept)
	return text.substr(0, 1).to_upper() + text.substr(1)

static func _has_upper(text: String) -> bool:
	for c in text:
		if c == c.to_upper() and c != c.to_lower():
			return true
	return false

static func _is_digits(text: String) -> bool:
	if text == "":
		return false
	for c in text:
		if not (c >= "0" and c <= "9"):
			return false
	return true

## Split a camel word into words: "VillageAnkh" -> "Village Ankh".
static func _camel_words(text: String) -> String:
	var out := ""
	for i in range(text.length()):
		var c := text.substr(i, 1)
		if i > 0 and c == c.to_upper() and c != c.to_lower():
			out += " "
		out += c
	return out

## The title is the LABEL and the spoken name; the X beside it says what it
## closes. UIPanel.set_panel_title only writes the spoken name, so a menu whose
## title changed kept painting the default words.
func _apply_menu_title(title: String) -> void:
	set_panel_title(title)
	var label := get_node_or_null("Panel/Main/Header/Title") as Label
	if label != null:
		label.text = title
	var x := get_node_or_null("Panel/Main/Header/CloseButton") as Button
	if x != null:
		UIStyles.apply_accessibility(x, _close_label(), "Closes this menu. Escape does the same.")

## The X is a glyph; its NAME says what it closes, and never an id.
func _close_label() -> String:
	var who := _target_words()
	return "Close Actions" if who == "" else "Close actions for %s" % who

## Put the menu where the player pointed, kept inside the canvas.
func _place_panel_at(at: Vector2) -> void:
	var panel := get_panel()
	if panel == null:
		return
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var canvas := get_viewport_rect().size
	var size := panel.get_combined_minimum_size()
	var pos := at
	pos.x = clampf(pos.x, 0.0, maxf(0.0, canvas.x - size.x))
	pos.y = clampf(pos.y, 0.0, maxf(0.0, canvas.y - size.y))
	panel.position = pos

func _filter_npc_actions(actions: Array, npc_data: NPCData) -> Array:
	var filtered := []
	for action in actions:
		var id: String = action.get("id", "")
		match id:
			"skill_academy":
				if _npc_has_offering_type(npc_data, "service", "skill_academy"):
					filtered.append(action)
			"blacksmith":
				if _npc_has_offering_type(npc_data, "service", "blacksmith"):
					filtered.append(action)
			"premium":
				if _npc_has_offering_type(npc_data, "service", "PremiumShopService"):
					filtered.append(action)
			"craft":
				if npc_data.get_crafting_station() >= 0:
					filtered.append(action)
			"bank":
				if _npc_has_offering_type(npc_data, "bank", "") or _npc_has_offering_type(npc_data, "service", "bank"):
					filtered.append(action)
			"trade":
				if _npc_has_offering_type(npc_data, "vendor", ""):
					filtered.append(action)
			"quest":
				if _npc_has_offering_type(npc_data, "quest", ""):
					filtered.append(action)
			"talk":
				if _npc_has_offering_type(npc_data, "dialogue", ""):
					filtered.append(action)
			_:
				filtered.append(action)
	return filtered


func _npc_has_offering_type(npc_data: NPCData, offering_type: String, service_id: String) -> bool:
	if npc_data == null:
		return false
	if npc_data.includes.is_empty():
		return false
	# Inline includes (the data/npc/*.tres shape: {type: "dialogue",
	# "vendor", "quest", "bank"}) resolve through the NPCData helper,
	# which understands both inline and ref-based entries. Previously
	# this filter only recognized ref-based "offering" includes, so the
	# world's actual NPCs filtered down to an empty menu.
	if service_id.is_empty():
		return npc_data.has_offering(offering_type)
	# Service-id match: ref-based offerings carry service_id on the
	# resource; inline "service" includes carry it on the dictionary.
	for inc: Dictionary in npc_data.includes:
		if inc.get("type", "") == "offering":
			var ref_id: String = inc.get("ref_id", "")
			if not ref_id.is_empty():
				var offering := _load_offering(ref_id)
				if offering and offering.type == offering_type \
						and str(offering.service_id) == service_id:
					return true
		elif inc.get("type", "") == "service" and offering_type == "service":
			if str(inc.get("service_id", "")) == service_id:
				return true
	return false


func _load_offering(ref_id: String) -> Resource:
	if ref_id.is_empty():
		return null
	var path := "res://data/npc_offerings/%s.tres" % ref_id
	return load(path)

func _populate_menu() -> void:
	# Clear existing items
	for btn in _item_buttons:
		if is_instance_valid(btn):
			btn.queue_free()
	_item_buttons.clear()
	_last_action_ids.clear()

	var actions := _get_menu_actions()

	# Filter NPC actions by offerings (or fall back to NPCType)
	if _target_type == Entity.EntityType.NPC and _npc_data != null:
		actions = _filter_npc_actions(actions, _npc_data)

	for action in actions:
		var btn := _create_menu_item(action)
		_menu_items.add_child(btn)
		_item_buttons.append(btn)
		_last_action_ids.append(str(action.get("id", "")))

## The ids of the rows the last open built (in order). A gate reads this.
func menu_action_ids() -> Array:
	return _last_action_ids.duplicate()

## One menu row for an action id, or an EMPTY dictionary when the interface
## cannot name that id. Callers skip an empty row; the name is refused, never
## invented from the id.
func row_for_action(action_id: String) -> Dictionary:
	var label: String = TooltipLib.action_label(action_id)
	if label == "":
		push_warning("ActionMenu: no label for action '%s' -- row refused" % action_id)
		return {}
	return {
		"id": action_id,
		"text": label,
		"icon": TooltipLib.action_icon(action_id),
		"danger": is_danger_action(action_id),
	}

## A moderation or admin verb is a danger colour, not a second stylebox.
static func is_danger_action(action_id: String) -> bool:
	return action_id.begins_with("mod_") or action_id.begins_with("admin_")

## The rows for the current target. The TARGET SCHEMA is the one source: the
## manager answers the actions this schema publishes, filtered by the verb
## registry and the caller's permission. The menu no longer reads node traits
## (`queue_mode`, the ankh group) -- a bout stone and a gateway are told apart by
## their own schema id, so two sources cannot drift.
func _get_menu_actions() -> Array:
	var schema_id := schema_id_for_target()
	var published := _published_action_ids(schema_id)
	var rows: Array = []
	for action_id in published:
		var row := row_for_action(str(action_id))
		if not row.is_empty():
			rows.append(row)
	for extra in world_extra_verbs(schema_id):
		if published.has(extra):
			# The schema adopted a verb the ledger still lists: the gate fails on
			# this overlap, and the row is added once (by the schema loop above).
			continue
		var row_e := row_for_action(str(extra))
		if not row_e.is_empty():
			rows.append(row_e)
	return rows

## The schema id for the current target: its own registration first, else the
## default schema of its entity type.
func schema_id_for_target() -> String:
	var tm = TargetingScript.instance
	if tm == null:
		return ""
	if _target_id != "":
		var data: Dictionary = tm.get_targetable(_target_id)
		var id := str(data.get("schema_id", ""))
		if id != "":
			return id
	var schema = tm.get_schema_for_entity_type(_target_type)
	return str(schema.id) if schema != null else ""

## The actions a schema publishes that the interface may offer: the target's
## registered actions (schema AND permission, answered by the manager) when the
## target is registered, else the schema's own list.
func _published_action_ids(schema_id: String) -> Array:
	var tm = TargetingScript.instance
	if tm == null:
		return []
	if _target_id != "" and tm.has_method("get_targetable") \
			and not (tm.get_targetable(_target_id) as Dictionary).is_empty():
		return Array(tm.get_available_actions_for(_target_id))
	var schema = tm.get_schema(schema_id) if schema_id != "" else null
	if schema == null:
		return []
	return Array(schema.available_actions)

func _create_menu_item(action: Dictionary) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size.y = 36

	var icon := str(action.get("icon", ""))
	var words := str(action.get("text", ""))
	btn.text = (icon + " " + words) if icon != "" else words

	# A context row is a secondary action: GhostButton owns flat / filled /
	# focus. Danger is a COLOUR, not a second stylebox.
	btn.theme_type_variation = "GhostButton"
	if action.get("danger", false):
		btn.add_theme_color_override("font_color", UIStyles.COLORS.error)

	btn.pressed.connect(func(): _on_action_selected(action.get("id", "")))

	return btn

func _on_action_selected(action_id: String) -> void:
	action_selected.emit(action_id, _target_id)
	close()
	menu_closed.emit()

## Dismiss only. The long press that OPENS a menu belongs to the control that
## owns the affordance (SecondaryGesture, armed by party_frames/target_frame),
## not to the menu: a menu-local timer would reopen itself on any held touch.
func _input(event: InputEvent) -> void:
	if not is_visible():
		return
	# Escape dismisses the menu like any other panel does, and it does not
	# climb to the "Leave the world?" question.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close()
		menu_closed.emit()
		get_viewport().set_input_as_handled()
		return
	# Mouse click outside the box closes it.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var box: Control = _menu_panel if _menu_panel != null and is_instance_valid(_menu_panel) else get_panel()
		if box != null and not box.get_global_rect().has_point(event.position):
			close()
			menu_closed.emit()

