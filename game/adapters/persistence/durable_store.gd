extends "res://adapters/persistence/memory_persistence_store.gd"
class_name MemoryPersistenceStoreDurable

# A MemoryPersistenceStore that SNAPSHOT-SERIALIZES itself to a
# user:// JSON file on every write and reloads that file on open.
#
# Why: the web export's default persistence backend is
# MemoryPersistenceStore -- pure in-process RAM. The wasm heap dies on
# a page reload, so every guest account, character, wallet, and mount
# the probe bought evaporated on F5 (the R48 reload leg failed with
# "no old character listed": the account blob itself was memory).
#
# user:// in a web build is Godot's IndexedDB mount: ConfigFile /
# FileAccess writes there survive reloads. The snapshot is small (the
# game's own state, JSON), so a full-file rewrite per write is cheap
# and keeps one serialization law (prd-db.md sec 3: memory and
# Postgres stores persist JSON strings natively -- so does this).
#
# Scope law: registered ONLY for the store names that must survive a
# browser reload ("accounts", "characters", "inventories",
# "vaults", "player_settings", "sessions", "durable_mounts", and the
# progress ledger "player_quests" / "player_achievements" /
# "player_waypoints" / "player_skills" / "factions"). Heavy session
# stores (chat, loot, votes) stay on the plain memory backend. And
# snapshotting itself is web-only: on desktop/headless the wasm-heap death
# does not exist, and snapshots
# would make --script tests leak state across invocations.

var _snapshot_path: String = ""
## The snapshot law, in one place. Snapshots are ON in the browser (the
## wasm heap dies on a reload) and in a PLAYER session anywhere (an
## offline character must survive closing the client). They are OFF for
## a `--script` run: those share one user:// sandbox across invocations,
## so a snapshot there would leak one run's ledger into the next (the
## R48 QC flake: probe_riding's purchase chain failed on a mount the
## PREVIOUS run had bought).
##
## `SYN_DURABLE=1|0` names an operator override. Any other value is
## refused by NAME (the law decides) instead of being read as false.
const ENV_TOGGLE := "SYN_DURABLE"
const DEFAULT_SNAPSHOT_ROOT := "user://durable"
var _snapshots_enabled: bool = false
## Why the law answered as it did, and why the last snapshot could not
## be read. Public readers are `snapshots_enabled()` / `snapshot_reason()`
## / `snapshot_refusal()` -- a silent pure-memory store is the bug this
## store exists to prevent.
var _snapshot_reason: String = ""
var _snapshot_refusal: String = ""
## Why the LAST WRITE could not land, BY NAME; "" after a good write. The
## old law reported a failed write only through push_error, so a caller
## had no way to know the save did not happen (round 76).
var _write_refusal: String = ""
## Bytes written by the last good snapshot (diagnostics; 0 before the first).
var _snapshot_bytes: int = 0


## The law as a pure question, so every branch can be gated without a
## browser, a script run or a filesystem.
static func snapshot_law(is_web: bool, is_script: bool, override: String) -> Dictionary:
	if override == "1":
		return {"enabled": true, "reason": "forced on by %s=1" % ENV_TOGGLE}
	if override == "0":
		return {"enabled": false, "reason": "forced off by %s=0" % ENV_TOGGLE}
	var note := ""
	if override != "":
		note = " (%s='%s' is not 1 or 0, so the law decides)" % [ENV_TOGGLE, override]
	if is_web:
		return {"enabled": true, "reason": "web: user:// is IndexedDB and the heap dies on reload%s" % note}
	if is_script:
		return {"enabled": false, "reason": "script run: snapshots would leak across invocations%s" % note}
	return {"enabled": true, "reason": "player session: an offline character survives a restart%s" % note}


static func is_script_run() -> bool:
	for a in OS.get_cmdline_args():
		if a == "--script" or a.begins_with("--script="):
			return true
	return false


func open(config: Dictionary) -> int:
	var law: Dictionary = snapshot_law(OS.has_feature("web"), is_script_run(),
		OS.get_environment(ENV_TOGGLE))
	_snapshots_enabled = bool(law.get("enabled", false))
	_snapshot_reason = str(law.get("reason", ""))
	var name := str(config.get("store_name", "default"))
	var root := str(config.get("snapshot_root", DEFAULT_SNAPSHOT_ROOT)).rstrip("/")
	_snapshot_path = "%s/%s.json" % [root, name]
	DirAccess.make_dir_recursive_absolute(root)
	_load_snapshot()
	return 0


func snapshots_enabled() -> bool:
	return _snapshots_enabled


func snapshot_reason() -> String:
	return _snapshot_reason


func snapshot_path() -> String:
	return _snapshot_path


## Why the last snapshot could not be read, BY NAME; "" when it was read
## or when there was simply nothing to read yet (a first boot is not an
## error).
func snapshot_refusal() -> String:
	return _snapshot_refusal


## Why the last snapshot write failed, BY NAME; "" when it landed.
func snapshot_write_refusal() -> String:
	return _write_refusal


## Bytes in the last good snapshot (0 before the first write).
func snapshot_bytes() -> int:
	return _snapshot_bytes


## Parse one snapshot file into a table dictionary. Returns {} on a miss or
## a payload that is not a JSON object, and says so in `out_refusal`.
func _read_snapshot_file(path: String, out_refusal: Array) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		out_refusal.append("%s is not a JSON object" % path)
		return {}
	var tables := {}
	for table in parsed.keys():
		var rows = parsed[table]
		if rows is Array:
			tables[table] = rows.duplicate(true)
	return tables


## Load the snapshot. A torn or corrupt main file falls back to the last good
## copy (`<path>.bak`) instead of starting empty: a save must never cost a
## player the hero (round 76). The refusal names both files when neither
## parses, and the bad file is left on disk for a human to read.
func _load_snapshot() -> void:
	_snapshot_refusal = ""
	if not _snapshots_enabled:
		return
	var why: Array = []
	var tables := _read_snapshot_file(_snapshot_path, why)
	if not tables.is_empty() or why.is_empty():
		_tables = tables
		if not why.is_empty():
			_snapshot_refusal = "; ".join(why)
			push_warning("DurableStore: %s; starting empty" % _snapshot_refusal)
		return
	# The main file did not parse. Try the copy the previous write left behind
	# -- but only a copy that EXISTS and parses is a recovery. A missing .bak
	# is not a rescue (the first version said "recovered" for a file it never
	# read; the round-76 gate caught it).
	var bak := _snapshot_path + ".bak"
	var why_bak: Array = []
	if FileAccess.file_exists(bak):
		var backup := _read_snapshot_file(bak, why_bak)
		if why_bak.is_empty():
			_tables = backup
			_snapshot_refusal = "%s; recovered the last good copy %s" % ["; ".join(why), bak]
			push_warning("DurableStore: %s" % _snapshot_refusal)
			return
		why.append_array(why_bak)
	_snapshot_refusal = "; ".join(why + why_bak) + "; starting empty"
	push_warning("DurableStore: %s" % _snapshot_refusal)


## Write the snapshot ATOMICALLY. The old law opened the live file WRITE
## (which truncates it first) and then streamed the JSON: a crash or a full
## disk between those two moments left a half-written file, and the next boot
## read a corrupt snapshot and started empty -- the hero was gone. Now the
## bytes land in `<path>.tmp`, the previous good file is copied to
## `<path>.bak`, and only then does the tmp file take the live name. A
## filesystem that refuses a rename (the browser's IndexedDB mount) gets the
## direct write, so the law holds on every platform.
func _save_snapshot() -> void:
	if not _snapshots_enabled:
		return
	var text := JSON.stringify(_tables)
	var tmp := _snapshot_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		_write_refusal = "cannot write temp snapshot %s (%s)" % [tmp, error_string(FileAccess.get_open_error())]
		push_error("DurableStore: %s" % _write_refusal)
		return
	f.store_string(text)
	f.close()
	if FileAccess.file_exists(_snapshot_path):
		# The last GOOD file becomes the fallback before it is replaced.
		DirAccess.copy_absolute(_snapshot_path, _snapshot_path + ".bak")
	var rc := DirAccess.rename_absolute(tmp, _snapshot_path)
	if rc != OK:
		var g := FileAccess.open(_snapshot_path, FileAccess.WRITE)
		if g == null:
			_write_refusal = "cannot write snapshot %s (%s)" % [_snapshot_path, error_string(FileAccess.get_open_error())]
			push_error("DurableStore: %s" % _write_refusal)
			return
		g.store_string(text)
		g.close()
		DirAccess.remove_absolute(tmp)
	_write_refusal = ""
	_snapshot_bytes = text.length()


func execute(sql: String, params: Array = []) -> int:
	var rc := super.execute(sql, params)
	if rc >= 0:
		_save_snapshot()
	return rc


func set_many(entries: Dictionary) -> int:
	var rc := super.set_many(entries)
	if rc == 0:
		_save_snapshot()
	return rc


func delete_many(keys: Array) -> int:
	var rc := super.delete_many(keys)
	if rc >= 0:
		_save_snapshot()
	return rc


func insert_many(table: String, rows: Array, columns: Array) -> int:
	var rc := super.insert_many(table, rows, columns)
	if rc >= 0:
		_save_snapshot()
	return rc


func reset() -> void:
	super.reset()
	if _snapshot_path != "":
		_save_snapshot()
