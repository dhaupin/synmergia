## LoreService -- read-state for hub lore sources (round 24 world lane).
##
## Owns the catalog load at boot (so every notice board and lore source is
## read through DataService from runtime boot) and which sources a player
## has read. Read state is per player and persisted through DictStore:
##   lore:read -> { player_id: { source_id: true } }
## The Lore shelf UI lists every source as read or unread from this door.
extends Node

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const _KV: String = "lore:"
const _READ_KEY: String = _KV + "read"

var _read: Dictionary = {}
var _loaded: bool = false


func _ready() -> void:
	_load_records()
	_load_state()


## Boot-reachable catalog read: forces DataService to scan the two new
## declared families so their records exist before any UI asks.
func _load_records() -> void:
	var loop = Engine.get_main_loop()
	if not (loop is SceneTree):
		return
	var ds = loop.root.get_node_or_null("DataService")
	if ds == null:
		return
	if ds.has_method("get_all_notice_boards"):
		ds.get_all_notice_boards()
	if ds.has_method("get_all_lore_sources"):
		ds.get_all_lore_sources()


func _store() -> DictStore:
	return DictStore.new()


func _load_state() -> void:
	_read = {}
	var store := _store()
	var raw = store.get_kv(_READ_KEY, {})
	if raw is Dictionary:
		_read = (raw as Dictionary).duplicate(true)
	_loaded = true


func _persist() -> void:
	var store := _store()
	store.set_kv(_READ_KEY, _read.duplicate(true))


## Forget the in-memory copy and re-read the persisted store (the reload
## receipt calls this to prove reading survives a fresh load).
func reload_state() -> void:
	_load_state()


func _player_read(player_id: String) -> Dictionary:
	if not _read.has(player_id) or not (_read[player_id] is Dictionary):
		_read[player_id] = {}
	return _read[player_id]


func is_read(player_id: String, source_id: String) -> bool:
	if player_id == "" or source_id == "":
		return false
	return bool(_player_read(player_id).get(source_id, false))


## Mark one existing lore source read for a player. Idempotent; returns
## true only when the source exists and is now recorded as read.
func mark_read(player_id: String, source_id: String) -> bool:
	if player_id == "" or source_id == "":
		return false
	var ds = _data_service()
	if ds == null or not ds.has_method("get_lore_source"):
		return false
	if ds.get_lore_source(source_id) == null:
		return false
	var seen: Dictionary = _player_read(player_id)
	if not bool(seen.get(source_id, false)):
		seen[source_id] = true
		_persist()
	return true


func read_ids(player_id: String) -> Array:
	var out: Array = []
	for key in _player_read(player_id).keys():
		if bool(_player_read(player_id)[key]):
			out.append(str(key))
	out.sort()
	return out


func read_count(player_id: String) -> int:
	return read_ids(player_id).size()


## Drop one read record (test cleanup only -- gameplay has no unread path).
func clear_read(player_id: String, source_id: String = "") -> void:
	if not _read.has(player_id) or not (_read[player_id] is Dictionary):
		return
	if source_id == "":
		_read.erase(player_id)
	else:
		(_read[player_id] as Dictionary).erase(source_id)
	_persist()


func _data_service() -> Node:
	var loop = Engine.get_main_loop()
	if not (loop is SceneTree):
		return null
	return loop.root.get_node_or_null("DataService")
