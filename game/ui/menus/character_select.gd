## CharacterSelect - Species and class selection screen
## Uses UIStyles for consistent theming
extends Control
const UIStyles = preload("res://ui/components/ui_styles.gd")
const PersistenceStore = preload("res://adapters/persistence/persistence_store.gd")


const SpeciesCard := preload("res://ui/menus/species_card.tscn")
const ClassCard := preload("res://ui/menus/class_card.tscn")
const CharacterData := preload("res://core/schemas/character_data.gd")
const Responsive := preload("res://ui/components/responsive.gd")
const BodyProfile := preload("res://core/schemas/body_profile.gd")

var selected_species_id: String = ""
var selected_class_id: String = ""
var selected_class: CharacterClass
var selected_species: Species
var player_name: String = "Hero"
## The picked BODY presentation. "male" is the species default (see
## BodyProfile.for_body); the picker always writes a named one into the
## character, so a save reloads the body the player chose.
var selected_body_type: String = "male"
var _presentation_row: Control = null

@onready var species_container: FlowContainer = $SpeciesScroll/List/SpeciesContainer
@onready var list_container: VBoxContainer = $SpeciesScroll/List
@onready var play_button: Button = $PlayButton
@onready var back_button: Button = $BackButton

var _class_header: Label = null
## The visible confirmation of the CHOICE. Round 59: picking a class changed
## nothing on screen except the far-away Enter World button, so a player (and a
## reviewer reading a frame) could not tell what was selected.
var _selection_summary: Label = null

signal character_confirmed(data: CharacterData)


func _ready() -> void:
	# print removed: print("[CHAR_SELECT] _ready called")
	# The class strip only scrolls (a card cannot shrink below its own text), so
	# a resize has to re-announce what fell below the fold.
	if not species_container.resized.is_connected(_announce_class_overflow):
		species_container.resized.connect(_announce_class_overflow)
	back_button.pressed.connect(_on_back_pressed)
	play_button.pressed.connect(_on_play_pressed)
	play_button.disabled = true
	_apply_button_styles()
	# Accessibility & Agent-Action layer (prd-accessibility.md).
	if UIStyles:
		UIStyles.apply_accessibility(back_button, "Back to lobby", "Returns to the character lobby without creating")
		UIStyles.apply_accessibility(play_button, "Enter World", "Creates the chosen character and enters the world immediately")
	_ensure_selection_summary()
	_load_species()


## One line in the bottom bar between Back and Enter World: the exact
## species + class the button would send, in display names, or what is still
## missing. Created here, named here, so a frame can point at it.
func _ensure_selection_summary() -> void:
	if _selection_summary != null and is_instance_valid(_selection_summary):
		return
	var label := Label.new()
	label.name = "SelectionSummary"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	label.anchor_left = 0.5
	label.anchor_right = 0.5
	label.anchor_top = 1.0
	label.anchor_bottom = 1.0
	label.offset_left = -220.0
	label.offset_right = 220.0
	label.offset_top = -112.0
	label.offset_bottom = -84.0
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	_selection_summary = label
	_refresh_selection_summary()


## The summary reads the SELECTION state, never a second copy of it.
func _refresh_selection_summary() -> void:
	if _selection_summary == null or not is_instance_valid(_selection_summary):
		return
	var species_name: String = String(selected_species.display_name) if selected_species else ""
	# NOT `class_name`: that word is reserved.
	var picked_class: String = String(selected_class.display_name) if selected_class else ""
	if picked_class == "":
		if species_name != "":
			_selection_summary.text = "Choose a class for your %s" % species_name
		else:
			_selection_summary.text = "Choose a species"
		_selection_summary.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		UIStyles.apply_accessibility(_selection_summary, _selection_summary.text, "Nothing selected yet")
		return
	_selection_summary.text = "Selected: %s %s" % [species_name, picked_class]
	_selection_summary.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	UIStyles.apply_accessibility(_selection_summary, _selection_summary.text, "The character Enter World will create")


func _load_species() -> void:
	for child in species_container.get_children():
		child.queue_free()
	# The static SPECIES header belongs to this view only.
	if _class_header != null and is_instance_valid(_class_header):
		_class_header.visible = false
	if has_node("SpeciesLabel"):
		$SpeciesLabel.visible = true

	var all_species := CharacterData.get_all_species()
	for sp in all_species:
		var card := SpeciesCard.instantiate()
		# STABLE AGENT HANDLE: a dynamically-added node gets an auto name
		# (@PanelContainer@NNN) that changes with layout, so an agent's
		# ui: handle would not survive a rebuild. Name the card from its
		# DATA id instead -- the handle becomes
		# ui:CharacterSelect/.../SpeciesContainer/species_human/Margin/VBox/SelectBtn.
		card.name = "species_%s" % sp.id
		# RESPONSIVE (round 9): card mins adapt to the viewport class
		# (two-up on portrait phones, base size on wide screens).
		card.custom_minimum_size = Responsive.card_size(Vector2(300, 340))
		species_container.add_child(card)
		card.species_selected.connect(_on_species_card_selected)
		card.setup(sp)


func _on_species_card_selected(species_id: String) -> void:
	selected_species_id = species_id
	selected_species = CharacterData.load_species(species_id)
	# A new species resets the presentation: every species authors male, and
	# the picker refuses any presentation without an authored body.
	selected_body_type = "male"
	# A species change also drops the chosen CLASS: classes belong to a
	# species, and keeping the old id let Enter World create an elf with a
	# human class (and left the button enabled for a choice no longer shown).
	selected_class_id = ""
	selected_class = null
	play_button.disabled = true
	_refresh_selection_summary()
	_show_class_selection()


func _show_class_selection() -> void:
	for child in species_container.get_children():
		child.queue_free()
	# Round 9: the static SPECIES header overlapped the CLASSES header
	# (both visible at once on the portrait screenshot). One header at
	# a time.
	if has_node("SpeciesLabel"):
		$SpeciesLabel.visible = false
	# The class header is a ROW ABOVE the card strip (the List VBox),
	# not an inline sibling of the cards.
	if _class_header != null and is_instance_valid(_class_header):
		_class_header.queue_free()

	var label := Label.new()
	label.text = "CLASSES -- " + selected_species.display_name.to_upper()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("display"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_class_header = label
	list_container.add_child(label)
	list_container.move_child(label, 0)
	_build_presentation_row()

	var all_classes := CharacterData.get_available_classes_for_species(selected_species_id)
	for cls in all_classes:
		var card := ClassCard.instantiate()
		# STABLE AGENT HANDLE: name the class card from its data id (see the
		# species leg above) so the ui: handle survives a rebuild.
		card.name = "class_%s" % cls.id
		# RESPONSIVE (round 9): the class strip was a hard HBox that
		# clipped at both edges on portrait phones; the container is now
		# an HFlowContainer (wraps like flex) and card mins shrink so
		# two cards share a narrow row.
		card.custom_minimum_size = Responsive.card_size(Vector2(260, 380), 2.4)
		# A card wider than the strip is clipped with no way to reach it, so the
		# strip's own width is the ceiling and the card's labels wrap inside it.
		var strip_w: float = species_container.size.x
		if strip_w <= 0.0:
			strip_w = Responsive.viewport().x
		card.custom_minimum_size.x = minf(card.custom_minimum_size.x, strip_w)
		species_container.add_child(card)
		card.class_selected.connect(_on_class_selected)
		card.setup(cls, selected_species)

	_announce_class_overflow.call_deferred()


## --- The body presentation (male / female) -------------------------------
## A playable identity is a species x class WORN BY A BODY. The six bodies are
## the species' canon rig at male/female proportions, and gear is ONE authored
## asset scaled to whichever is worn (GearMount), so the presentation belongs
## in creation, not in a cosmetic menu. A presentation the species has no
## authored body for is visibly unavailable: the same named door the rest of
## the game uses (BodyProfile.for_body) decides, and the picker never offers a
## choice the world cannot dress.
func _build_presentation_row() -> void:
	if _presentation_row != null and is_instance_valid(_presentation_row):
		_presentation_row.queue_free()
	_presentation_row = null
	var wrap := HBoxContainer.new()
	wrap.name = "BodyTypeRow"
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.add_theme_constant_override("separation", UIStyles.space("sm"))
	var cap := Label.new()
	cap.text = "BODY"
	cap.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	cap.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	wrap.add_child(cap)
	var tabs: Array = [
		{"id": "male", "name": "Male"},
		{"id": "female", "name": "Female"},
	]
	var row := UIStyles.create_tab_row(tabs, _on_body_type_selected)
	row.name = "Tabs"
	wrap.add_child(row)
	var i := 0
	for tab in tabs:
		var ptype := str(tab.get("id", ""))
		var btn := row.get_child(i) as Button
		i += 1
		if BodyProfile.for_body(selected_species_id, ptype) == null:
			btn.disabled = true
			btn.tooltip_text = "no %s body authored for %s" % [ptype, selected_species_id]
			UIStyles.apply_accessibility(btn, "%s body (unavailable)" % ptype.capitalize(),
				"no %s body is authored for %s" % [ptype, selected_species_id])
		else:
			UIStyles.apply_accessibility(btn, "%s body" % ptype.capitalize(),
				"wear the %s %s body" % [ptype, selected_species.display_name if selected_species else selected_species_id])
		btn.button_pressed = ptype == selected_body_type and not btn.disabled
	list_container.add_child(wrap)
	list_container.move_child(wrap, 1)
	_presentation_row = wrap


## A class strip taller than its window must SAY so. The 2026-12-08 play frame
## showed six human classes with four drawn, the rest below the fold, and no
## sign that anything was missing: the cards cannot shrink below their text, so
## scrolling is the only way through and this notice is its visible affordance.
## It names how many classes are off screen and the first few by name.
func _announce_class_overflow() -> void:
	var scroll := get_node_or_null("SpeciesScroll") as Control
	if scroll == null or species_container == null:
		return
	var hint := get_node_or_null("ClassOverflowHint") as Label
	if hint == null:
		hint = Label.new()
		hint.name = "ClassOverflowHint"
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
		hint.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		hint.offset_left = -340
		hint.offset_right = 340
		hint.offset_top = -104
		hint.offset_bottom = -80
		add_child(hint)

	# What can be READ is what the scroll actually shows: a card counts only
	# when its whole rect is inside the scroll's visible rect. Round 59's hint
	# named Cleric (a fully drawn card) and missed one below it, because the
	# old test compared only the bottom edge with a 24 px slack.
	var visible_ids: Dictionary = {}
	var view: Rect2 = scroll.get_global_rect().grow(-1.0)
	for child in species_container.get_children():
		var card := child as Control
		if card == null or not card.visible:
			continue
		if not view.encloses(card.get_global_rect()):
			continue
		var shown = card.get("cls")
		if shown != null:
			visible_ids[String(shown.id)] = true
	# The list is the CLASS CATALOG minus what is fully drawn, so a name can
	# neither repeat nor go missing: the data is the one source.
	var hidden_names: Array = []
	for cls in CharacterData.get_available_classes_for_species(selected_species_id):
		if not visible_ids.has(String(cls.id)):
			hidden_names.append(String(cls.display_name))

	hint.visible = not hidden_names.is_empty()
	if not hint.visible:
		return
	var named: Array = hidden_names.slice(0, 3)
	var suffix := "" if hidden_names.size() <= 3 else " and %d more" % (hidden_names.size() - 3)
	hint.text = "%d %s below the fold - scroll to see: %s%s" % [
		hidden_names.size(),
		"class" if hidden_names.size() == 1 else "classes",
		", ".join(named),
		suffix,
	]

## The tab row's handler. A presentation the species has no body for is
## refused by name and the previous choice stands -- never a silent default.
func _on_body_type_selected(body_type) -> void:
	var ptype := str(body_type).strip_edges()
	if ptype.is_empty():
		return
	if BodyProfile.for_body(selected_species_id, ptype) == null:
		GameLog.warn("CharacterSelect: no %s body authored for %s" % [ptype, selected_species_id])
		return
	selected_body_type = ptype


## The identity creation hands to the world. ONE builder, so a probe reads the
## same data Enter World would send without starting a session.
func _build_character_data() -> CharacterData:
	var data := CharacterData.new(selected_species_id, selected_class_id, player_name)
	data.species_data = selected_species
	data.class_data = selected_class
	data.body_type = selected_body_type
	# The home zone must NAME a real zone: a species may point at a zone that
	# is not authored, and a phantom zone_id on a live character is a dead end.
	# Resolve it against the zone catalog and fall back to the spawn zone.
	# (The data is now gated by the naming lint home_zone leg, so an unauthored
	# home zone is a lint failure, not a silent fallback.)
	var home_zone: String = selected_species.home_zone if selected_species else ""
	var boot_zone := _boot_zone(home_zone)
	data.zone_id = boot_zone if boot_zone != "" else "zone_starter_plains"
	return data


func _on_class_selected(class_id: String) -> void:
	selected_class_id = class_id
	selected_class = CharacterData.load_class(class_id)
	play_button.disabled = false
	# The picked CARD says so, and every other card says its own name again:
	# one visible answer to "what did I just tap", on the card tapped.
	for child in species_container.get_children():
		var card := child as Control
		if card == null:
			continue
		var cls = card.get("cls")
		var btn = card.get_node_or_null("Margin/VBox/SelectBtn")
		if cls == null or btn == null or not (btn is Button):
			continue
		var chosen: bool = String(cls.id) == class_id
		(btn as Button).text = "Selected" if chosen else "Select"
	_refresh_selection_summary()


func _on_play_pressed() -> void:
	if selected_class_id == "" or selected_species_id == "":
		return

	# GM classes are filtered out by get_available_classes_for_species()
	# so non-admins can never select them. Server should still validate.

	var data := _build_character_data()

	# The confirmed-selection announce (cheap-pair loop): BOTH legs here
	# are creation paths (a fresh CharacterData either way), so Enter
	# World emits the declared signal. StarterKitService's tree relay
	# listens on it to mark the character fresh, which is how the
	# starting kit starts firing once per character instead of once per
	# boot (returning characters were collecting the kit again).
	character_confirmed.emit(data)

	# If we got here from the lobby "Create New" button, link the new
	# character to the current account and persist it; then go back to
	# the lobby. If we got here from the main menu path, go directly
	# to playing.
	var creating_for: String = GameManager.get_meta("creating_for_account", "") if GameManager else ""
	if creating_for != "" and AccountService:
		data.character_id = "%s_%d" % [creating_for, Time.get_ticks_msec()]
		AccountService.link_character(data.character_id, creating_for, {
			"name": data.display_name,
			"species_id": data.species_id,
			"class_id": data.class_id,
			"zone_id": data.zone_id,
		})
		GameLog.info("CharacterSelect: Linked new character %s to account %s" % [data.character_id, creating_for])
		# Save to local characters.json
		_lobby_save_character(data, creating_for)
		# Signal Lobby._ready() to auto-select and play this character
		GameManager.set_meta("last_character_id", data.character_id)
		GameManager.set_meta("creating_for_account", "")
		GameManager.change_state(GameManager.GameState.LOBBY)
		return

	# Direct play from main menu (offline/single-player flow)
	GameManager.selected_character_data = data
	GameManager.change_state(GameManager.GameState.PLAYING)

# TAB = focus navigation (accessibility). _auto_select/_auto_play
# remain as methods for headless tests, but no longer bound to keys.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_TAB:
			# Focus cycling lives on A11yService (one implementation for
			# every menu; prd-accessibility.md sec 8 disposition).
			# `shift_pressed`, and a step the service made is consumed so
			# the engine does not move again (see main_menu.gd).
			var vp := get_viewport()
			var before := vp.gui_get_focus_owner()
			if event.shift_pressed:
				A11yService.focus_prev()
			else:
				A11yService.focus_next()
			if vp.gui_get_focus_owner() != before:
				vp.set_input_as_handled()


func _auto_select() -> void:
	# print removed: print("[CHAR_SELECT] _auto_select called, selected_species_id=", selected_species_id)
	if selected_species_id == "":
		# Select first species
		var all_species = CharacterData.get_all_species()
	# print removed: print("[CHAR_SELECT] all_species count=", all_species.size() if all_species else 0)
		if all_species and not all_species.is_empty():
			var first = all_species[0]
	# print removed: print("[CHAR_SELECT] first species id=", first.id)
			_on_species_card_selected(first.id)
			# Select first class after species
			await get_tree().process_frame
			await get_tree().process_frame
			var all_classes = CharacterData.get_available_classes_for_species(selected_species_id)
	# print removed: print("[CHAR_SELECT] all_classes count=", all_classes.size() if all_classes else 0)
			if all_classes and not all_classes.is_empty():
				var first_class = all_classes[0]
	# print removed: print("[CHAR_SELECT] first class id=", first_class.id)
				_on_class_selected(first_class.id)

func _auto_play() -> void:
	if not play_button.disabled:
		_on_play_pressed()


func _get_registry() -> Node:
	if get_tree() == null:
		return null
	return get_tree().root.get_node_or_null("AdapterRegistry")

func _get_store() -> PersistenceStore:
	var reg := _get_registry()
	if reg == null:
		GameLog.warn("CharacterSelect: AdapterRegistry not found")
		return null
	var store: PersistenceStore = reg.get_persistence("characters")
	if store == null:
		GameLog.warn("CharacterSelect: characters store not registered")
	return store

func _lobby_save_character(data: CharacterData, _account_id: String) -> void:
	# Save character blob to AdapterRegistry characters store
	var store := _get_store()
	if store == null:
		return

	# Load existing characters for this account
	var key := "account:%s" % _account_id
	var rows = store.query("SELECT value FROM kv WHERE key = $1", [key])
	var by_account: Dictionary = {}
	if not rows.is_empty():
		var raw = rows[0].get("value", "")
		if raw != "":
			var parsed = JSON.parse_string(raw)
			if parsed is Dictionary:
				by_account = parsed

	var list: Array = by_account.get(_account_id, [])
	list.append(data.to_dict())
	by_account[_account_id] = list

	var json = JSON.stringify(by_account)
	store.execute("DELETE FROM kv WHERE key = $1", [key])
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", [key, json])


func _apply_button_styles() -> void:
	# CTA hierarchy (play-test round 8, item 7): Enter World is THE
	# forward action -- Synmergia green, large, unmistakable. Back is a
	# neutral secondary. Card buttons say "Select" (a selection, not a
	# jump into the world); Enter World is what enters the world.
	play_button.custom_minimum_size = Vector2(340, 64)
	UIStyles.apply_cta_button(play_button)
	back_button.custom_minimum_size = Vector2(180, 64)
	UIStyles.ensure_theme(back_button)
	back_button.add_theme_font_size_override("font_size", UIStyles.font_rung("display"))

func _on_back_pressed() -> void:
	# If we were routed here from the lobby "Create New" flow, return
	# to the lobby. Otherwise, fall back to the main menu (legacy path).
	var creating_for: String = GameManager.get_meta("creating_for_account", "") if GameManager else ""
	if creating_for != "" and GameManager:
		GameManager.set_meta("creating_for_account", "")
		GameManager.change_state(GameManager.GameState.LOBBY)
		return
	get_tree().change_scene_to_file("res://ui/menus/main_menu.tscn")


## The ZONE a character boots into for `zone_id`, or "" when the name is
## neither a zone nor a live room. A character saved inside a dungeon carries
## `instance_1`, which no zone catalog can answer -- `ZoneManager.boot_zone_id`
## resolves it to the room's base zone, and the filesystem fallback keeps the
## menu usable when DataService is absent (the CharacterData pattern).
func _boot_zone(zone_id: String) -> String:
	var id := str(zone_id).strip_edges()
	if id == "":
		return ""
	var zm := get_node_or_null(NodePath("/root/ZoneManager"))
	if zm != null and zm.has_method("boot_zone_id"):
		var boot := str(zm.boot_zone_id(id))
		if boot != "":
			return boot
	if DataService != null:
		return id if DataService.get_zone(id) != null else ""
	return id if ResourceLoader.exists("res://data/zones/%s.tres" % id) else ""
