## LobbyUI - Per-account character list and selection
##
## Shown after a successful login. Lists characters linked to the
## current account (via AccountService), with Play / Create / Delete
## / Logout actions. Backed by AdapterRegistry (characters store).
extends Control
const UIStyles = preload("res://ui/components/ui_styles.gd")
const PersistenceStore = preload("res://adapters/persistence/persistence_store.gd")


const CharacterData := preload("res://core/schemas/character_data.gd")

@onready var _account_label: Label = $Center/Panel/VBox/Header/AccountLabel
@onready var _char_list: ItemList = $Center/Panel/VBox/CharList
@onready var _play_btn: Button = $Center/Panel/VBox/Buttons/PlayButton
@onready var _create_btn: Button = $Center/Panel/VBox/Buttons/CreateButton
@onready var _delete_btn: Button = $Center/Panel/VBox/Buttons/DeleteButton
@onready var _logout_btn: Button = $Center/Panel/VBox/Buttons/LogoutButton
## The whole card toggles with the empty state, so a hidden list leaves no
## glowing plate behind it.
@onready var _empty_state: Control = $Center/Panel/VBox/EmptyCard
@onready var _empty_title: Label = $Center/Panel/VBox/EmptyCard/EmptyState/EmptyTitle
@onready var _empty_hint: Label = $Center/Panel/VBox/EmptyCard/EmptyState/EmptyHint
@onready var _info_label: Label = $Center/Panel/VBox/InfoLabel

var _characters: Array = []   # Array of CharacterData
var _selected_index: int = -1
## Why the saved-character read came back empty, BY NAME; "" when it was
## empty for the honest reason (this account has no characters yet). A
## missing store or a corrupt blob used to look exactly like a new account
## -- the player saw "No characters yet" and their hero was gone.
var _load_refusal: String = ""


## Public read path for the gate: the named refusal of the last refresh.
func list_refusal() -> String:
	return _load_refusal

func _ready() -> void:
	_apply_styles()
	if not LoginService or not LoginService.is_logged_in():
		if GameManager:
			GameManager.change_state(GameManager.GameState.LOGIN)
		return

	_play_btn.pressed.connect(_on_play_pressed)
	_create_btn.pressed.connect(_on_create_pressed)
	_delete_btn.pressed.connect(_on_delete_pressed)
	_logout_btn.pressed.connect(_on_logout_pressed)
	_char_list.item_selected.connect(_on_item_selected)
	_char_list.item_activated.connect(_on_item_activated)
	if LoginService:
		LoginService.logged_out.connect(_on_logged_out)

	_refresh_account_header()
	_refresh_character_list()

	# Auto-play a freshly created character -- the character_select scene stores
	# the id in GameManager meta before returning here so the signal is lost.
	var last_id: String = GameManager.get_meta("last_character_id", "") if GameManager else ""
	if last_id != "":
		GameManager.set_meta("last_character_id", "")
		for i in range(_characters.size()):
			if _characters[i].character_id == last_id:
				_char_list.select(i)
				_on_item_selected(i)
				await get_tree().process_frame
				_on_play_pressed()
				break

func _apply_styles() -> void:
	if not UIStyles:
		return
	for b in [_play_btn, _create_btn, _delete_btn, _logout_btn]:
		UIStyles.ensure_theme(b)
	# The screen fill is a palette token, never a literal in the scene file.
	var background := get_node_or_null("Background") as ColorRect
	if background != null:
		background.color = UIStyles.COLORS.background_dark
	# Play is the green forward action; Create New is the gold alternate door;
	# Logout is quiet; Delete is the one destructive action.
	UIStyles.apply_cta_button(_play_btn)
	_create_btn.theme_type_variation = "GoldButton"
	_delete_btn.theme_type_variation = "DangerButton"
	_logout_btn.theme_type_variation = "GhostButton"
	# Accessibility & Agent-Action layer annotations (prd-accessibility.md):
	# action = what the user wants; detail = the consequence.
	UIStyles.apply_accessibility(_play_btn, "Play selected character", "Enters the world with the highlighted character")
	UIStyles.apply_accessibility(_create_btn, "Create New", "Opens character creation; a fresh character enters the world automatically")
	UIStyles.apply_accessibility(_delete_btn, "Delete", "Removes the highlighted character from this account")
	UIStyles.apply_accessibility(_logout_btn, "Logout", "Signs out and returns to the login screen")
	UIStyles.apply_accessibility(_char_list, "Characters",
		"Choose a saved character to play or delete")

func _refresh_account_header() -> void:
	if not LoginService or not _account_label:
		return
	var acc := LoginService.get_current_account_id()
	_account_label.text = "Account: %s" % acc

func _refresh_character_list() -> void:
	_characters.clear()
	_char_list.clear()
	_selected_index = -1
	_load_refusal = ""
	_update_button_states()
	_info_label.text = ""

	if not LoginService:
		_char_list.visible = false
		_empty_state.visible = true
		_empty_title.text = "Lobby unavailable"
		_empty_hint.text = "LoginService is not available."
		return

	var acc_id := LoginService.get_current_account_id()
	# Load any saved character blobs for this account
	var saved := _load_saved_characters(acc_id)
	for blob in saved:
		var cd := _blob_to_character_data(blob)
		if cd:
			_characters.append(cd)
	# A legacy roster can hold several "Hero" saves. The first keeps the name;
	# the rest get " 2", " 3", ... and the cleaned roster is saved once, so the
	# lobby list (and the N30 duplicate audit) is unique. A clean roster saves
	# nothing (idempotent).
	var seen_names: Array = []
	var renamed := false
	for cd in _characters:
		var unique := CharacterData.unique_display_name(cd.display_name, seen_names)
		if unique != cd.display_name:
			cd.display_name = unique
			renamed = true
		seen_names.append(unique)
	if renamed:
		_save_all_characters()
	for cd in _characters:
		# A player reads NAMES, never ids: round 59's fold heard
		# "Hero Lv 1 human human_warrior". Every name resolves from the
		# hydrated record's own display_name, never a prefix trim.
		var label := "%s   ·   Lv %d   ·   %s %s" % [
			cd.display_name, cd.level,
			_species_name(cd), _class_name(cd)
		]
		_char_list.add_item(label)

	if _characters.is_empty():
		_char_list.visible = false
		_empty_state.visible = true
		if _load_refusal != "":
			_empty_title.text = "Characters could not be read"
			_empty_hint.text = "Saved characters could not be read: %s" % _load_refusal
			_info_label.text = _load_refusal
		else:
			_empty_title.text = "No heroes yet"
			_empty_hint.text = "Create your first character to enter the world."
	else:
		_empty_state.visible = false
		_char_list.visible = true
		_char_list.select(0)
		_on_item_selected(0)

func _update_button_states() -> void:
	var has_selection := _selected_index >= 0 and _selected_index < _characters.size()
	_play_btn.disabled = not has_selection
	_delete_btn.disabled = not has_selection

func _on_item_selected(idx: int) -> void:
	_selected_index = idx
	_update_button_states()
	if idx >= 0 and idx < _characters.size():
		var cd: CharacterData = _characters[idx]
		_info_label.text = "%s   ·   %s %s   ·   Zone: %s" % [
			cd.display_name, _species_name(cd), _class_name(cd), _zone_name(cd.zone_id)
		]


## The three name resolvers below are the ONE place a saved id becomes speech.
## A record that failed to hydrate falls back to its id BY NAME (the player
## still needs to see which character broke), never to an empty string.
func _species_name(cd: CharacterData) -> String:
	if cd.species_data != null and String(cd.species_data.display_name) != "":
		return String(cd.species_data.display_name)
	var record = DataService.get_species(cd.species_id) if DataService != null and DataService.has_method("get_species") else null
	if record != null and String(record.display_name) != "":
		return String(record.display_name)
	return cd.species_id


func _class_name(cd: CharacterData) -> String:
	if cd.class_data != null and String(cd.class_data.display_name) != "":
		return String(cd.class_data.display_name)
	if cd.class_data == null:
		cd.class_data = CharacterData.load_class(cd.class_id)
	if cd.class_data != null and String(cd.class_data.display_name) != "":
		return String(cd.class_data.display_name)
	return cd.class_id


func _zone_name(zone_id: String) -> String:
	if DataService != null and DataService.has_method("get_zone"):
		var zone = DataService.get_zone(zone_id)
		if zone != null and String(zone.display_name) != "":
			return String(zone.display_name)
	return zone_id

func _on_item_activated(idx: int) -> void:
	_selected_index = idx
	_on_play_pressed()

func _on_play_pressed() -> void:
	if _selected_index < 0 or _selected_index >= _characters.size():
		return
	var cd: CharacterData = _characters[_selected_index]
	GameManager.selected_character_data = cd
	GameManager.change_state(GameManager.GameState.PLAYING)

func _on_create_pressed() -> void:
	# Mark that we're coming from lobby so CharacterSelect links the
	# created character to the current account.
	GameManager.set_meta("creating_for_account", LoginService.get_current_account_id())
	GameManager.change_state(GameManager.GameState.CHARACTER_SELECT)

func _on_delete_pressed() -> void:
	if _selected_index < 0 or _selected_index >= _characters.size():
		return
	var cd: CharacterData = _characters[_selected_index]
	# Soft confirm via notification (pop dialogs are out-of-scope for now)
	if not cd:
		return
	_remove_character_blob(LoginService.get_current_account_id(), cd.character_id)
	if AccountService:
		AccountService.unlink_character(cd.character_id)
	GameLog.info("Lobby: Deleted character %s" % cd.character_id)
	_refresh_character_list()

func _on_logout_pressed() -> void:
	if LoginService:
		LoginService.logout()

# TAB = focus navigation (accessibility). Former F5/F6 debug hotkeys
# removed (see login.gd note); headless tests drive the buttons.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_TAB:
			# Focus cycling lives on A11yService (one implementation for
			# every menu; prd-accessibility.md sec 8 disposition).
			# `shift_pressed`, and a step the service made is consumed so
			# the engine does not move again; the character list's row
			# handles resolve to the list itself, so a step that lands
			# back on it falls through to the engine (see main_menu.gd).
			var vp := get_viewport()
			var before := vp.gui_get_focus_owner()
			if event.shift_pressed:
				A11yService.focus_prev()
			else:
				A11yService.focus_next()
			if vp.gui_get_focus_owner() != before:
				vp.set_input_as_handled()

func _on_logged_out() -> void:
	if GameManager:
		GameManager.change_state(GameManager.GameState.LOGIN)


# == Persistence ========================================================

func _get_registry() -> Node:
	if get_tree() == null:
		return null
	return get_tree().root.get_node_or_null("AdapterRegistry")

func _get_store() -> PersistenceStore:
	var reg := _get_registry()
	if reg == null:
		GameLog.warn("Lobby: AdapterRegistry not found")
		return null
	var store: PersistenceStore = reg.get_persistence("characters")
	if store == null:
		GameLog.warn("Lobby: characters store not registered")
	return store

func _load_saved_characters(account_id: String) -> Array:
	var store := _get_store()
	if store == null:
		_load_refusal = "characters store unavailable (AdapterRegistry has no 'characters' store)"
		return []
	var key := "account:%s" % account_id
	var rows = store.query("SELECT value FROM kv WHERE key = $1", [key])
	if rows.is_empty():
		return []
	var raw = rows[0].get("value", "")
	if raw == "":
		return []
	var parsed = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		_load_refusal = "saved character list is not a JSON object (key %s)" % key
		return []
	var by_account: Dictionary = parsed
	return by_account.get(account_id, [])

func _save_all_characters() -> void:
	var store := _get_store()
	if store == null:
		return
	var acc_id := LoginService.get_current_account_id() if LoginService else "default"
	var key := "account:%s" % acc_id

	# Load existing to preserve other accounts
	var rows = store.query("SELECT value FROM kv WHERE key = $1", [key])
	var by_account: Dictionary = {}
	if not rows.is_empty():
		var raw = rows[0].get("value", "")
		if raw != "":
			var parsed = JSON.parse_string(raw)
			if parsed is Dictionary:
				by_account = parsed

	var serialized: Array = []
	for cd in _characters:
		serialized.append(cd.to_dict())
	by_account[acc_id] = serialized

	var json = JSON.stringify(by_account)
	store.execute("DELETE FROM kv WHERE key = $1", [key])
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", [key, json])

func _remove_character_blob(account_id: String, character_id: String) -> void:
	var store := _get_store()
	if store == null:
		return
	var key := "account:%s" % account_id

	var rows = store.query("SELECT value FROM kv WHERE key = $1", [key])
	var by_account: Dictionary = {}
	if not rows.is_empty():
		var raw = rows[0].get("value", "")
		if raw != "":
			var parsed = JSON.parse_string(raw)
			if parsed is Dictionary:
				by_account = parsed
	var list: Array = by_account.get(account_id, [])
	list = list.filter(func(blob): return blob.get("character_id", "") != character_id)
	by_account[account_id] = list

	var json = JSON.stringify(by_account)
	store.execute("DELETE FROM kv WHERE key = $1", [key])
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", [key, json])

func _blob_to_character_data(blob: Dictionary) -> CharacterData:
	var cd := CharacterData.new(
		blob.get("species_id", "human"),
		blob.get("class_id", "human_warrior"),
		blob.get("display_name", "Hero")
	)
	cd.character_id = blob.get("character_id", "")
	cd.level = int(blob.get("level", 1))
	cd.zone_id = blob.get("zone_id", "zone_starter_plains")
	# Hydrate schema refs like character_select does (lines ~94-95):
	# get_stats() self-heals class_data lazily, but species stat
	# modifiers are skipped when species_data is null, and panels
	# that read class_data directly would see nothing.
	cd.species_data = CharacterData.load_species(cd.species_id)
	cd.class_data = CharacterData.load_class(cd.class_id)
	return cd
