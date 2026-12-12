## test_character_save_load - leave the world, come back, the hero is the same.
##
## The durable character save is `PlayerProgress` -> `DurableStore` (a
## MemoryPersistenceStore that snapshot-serializes itself to one user:// JSON
## file per store name). Round 76 measured two gaps in that path:
##
##   1. The snapshot was written into the LIVE file after truncating it, so a
##      crash or a full disk between the truncate and the last byte left a torn
##      file. The next boot read a corrupt snapshot, started empty, and the
##      hero was gone.
##   2. A failed write answered only through push_error, so a caller could not
##      tell "saved" from "did not save".
##
## Legs:
##   1. the round trip: xp, gold, level and position survive into a FRESH store
##      and a FRESH player body (the restart)
##   2. the write is atomic: no `.tmp` is left behind, a stray `.tmp` does not
##      break the next save, and the file is always valid JSON
##   3. a torn main file recovers the last good copy (`<path>.bak`) and leaves
##      the bad file on disk instead of deleting it
##   4. a corrupt file with no copy is refused BY NAME and reads empty
##   5. two characters: the second save never touches the first
##   6. a write that cannot land is refused BY NAME (no silent "saved")
##   7. the honest scope: the snapshot carries xp/gold/level/position and no
##      more -- the bag and the equipment are InventoryService's own store
##
## No pixels: this is a store receipt, not a frame.
extends SceneTree

# Runtime `load`, never `preload`: a `--script` run has no autoloads at parse
# time, so a preloaded service that names one (PlayerProgress -> GameLog) fails
# to compile. Same reason test_progress_persistence loads its scripts at run time.
const STORE_PATH := "res://adapters/persistence/durable_store.gd"
const PROGRESS_PATH := "res://core/services/player_progress.gd"
const PLAYER_PATH := "res://entities/player/player_base.gd"

var _passed := 0
var _failed := 0
var _dirs: Array[String] = []


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _root(tag: String) -> String:
	var dir := "user://test_char_save_%s_%d" % [tag, Time.get_ticks_msec()]
	_dirs.append(dir)
	return dir


func _open(root: String):
	var store = load(STORE_PATH).new()
	store.open({"store_name": "characters", "snapshot_root": root})
	return store


func _progress_on(store) -> Node:
	var progress = load(PROGRESS_PATH).new()
	get_root().add_child(progress)
	progress.set_store(store)
	return progress


func _hero(character_id: String) -> Node:
	var player: Node = load(PLAYER_PATH).new()
	player.display_name = character_id
	player.entity_id = character_id
	get_root().add_child(player)
	return player


func _initialize() -> void:
	print("=== CHARACTER SAVE LOAD ===")
	var saved_env := OS.get_environment("SYN_DURABLE")
	OS.set_environment("SYN_DURABLE", "1")
	await process_frame
	await _round_trip()
	await _atomic_write()
	await _backup_recovery()
	_corrupt_no_copy()
	await _two_characters()
	_write_refusal()
	_scope()
	for d in _dirs:
		_wipe(d)
	OS.set_environment("SYN_DURABLE", saved_env)
	print("--- CHARACTER SAVE LOAD: %d passed, %d failed ---" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


## 1. The restart: write through one store, read through another.
func _round_trip() -> void:
	var root := _root("round")
	var store = _open(root)
	var progress := _progress_on(store)
	var hero := _hero("char_round")
	await process_frame

	hero.add_experience(1200)
	hero.add_gold(250)
	hero.global_position = Vector3(12.5, 3.25, -8.0)
	var saved: bool = progress.save_player(hero, "test")
	_check(saved, "the save wrote a snapshot")
	var snap: Dictionary = progress.last_saved_snapshot("char_round")
	_check(int(snap.get("level", 0)) == 2, "the snapshot carries the level after 1200 xp (%d)" % int(snap.get("level", 0)))
	_check(int(snap.get("experience", -1)) == 200, "the snapshot carries the leftover xp (%d)" % int(snap.get("experience", 0)))
	_check(int(snap.get("gold", -1)) == 250, "the snapshot carries the gold (%d)" % int(snap.get("gold", 0)))
	_check(str(store.snapshot_write_refusal()) == "", "a landed write refuses nothing")
	_check(store.snapshot_bytes() > 0, "the write measured %d bytes" % store.snapshot_bytes())
	var file_json = JSON.parse_string(FileAccess.get_file_as_string(str(store.snapshot_path())))
	_check(file_json is Dictionary and not (file_json as Dictionary).is_empty(), "the file on disk is a JSON object")

	# The restart: a new store instance, a new progress service, a new body.
	var store2 = _open(root)
	var progress2 := _progress_on(store2)
	var fresh := _hero("char_round")
	await process_frame
	_check(fresh.global_position.distance_to(Vector3.ZERO) < 0.01, "the fresh body starts at the origin")
	var restored: bool = progress2.restore_player(fresh)
	_check(restored, "the fresh store and body restored the save")
	_check(int(fresh.level) == 2, "level survived the restart (%d)" % int(fresh.level))
	_check(int(fresh.experience) == 200, "xp survived the restart (%d)" % int(fresh.experience))
	_check(int(fresh.gold) == 250, "gold survived the restart (%d)" % int(fresh.gold))
	_check(fresh.global_position.distance_to(Vector3(12.5, 3.25, -8.0)) < 0.01,
			"position survived the restart (%s)" % str(fresh.global_position))

	# A body with no save keeps its defaults.
	var unknown := _hero("char_never_saved")
	await process_frame
	_check(not progress2.restore_player(unknown), "a character that was never saved is not restored")

	hero.queue_free()
	fresh.queue_free()
	unknown.queue_free()
	progress.queue_free()
	progress2.queue_free()
	await process_frame


## 2. The write is atomic: no temp file survives, and a stray one is harmless.
func _atomic_write() -> void:
	var root := _root("atomic")
	var store = _open(root)
	var path := str(store.snapshot_path())
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", ["k1", "v1"])
	_check(FileAccess.file_exists(path), "the snapshot file exists after a write")
	_check(not FileAccess.file_exists(path + ".tmp"), "a landed write leaves no .tmp behind")

	# A crash mid-write leaves a partial temp file. It must never become live.
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	f.store_string("{\"kv\": [{\"key\": ")
	f.close()
	var before := FileAccess.get_file_as_string(path)
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", ["k2", "v2"])
	var after := FileAccess.get_file_as_string(path)
	_check(after != before, "the next write replaced the live file")
	_check(JSON.parse_string(after) is Dictionary, "the live file is valid JSON after a stray .tmp")
	_check(not FileAccess.file_exists(path + ".tmp"), "the stray .tmp was consumed, not left live")

	# The fresh reader sees both rows.
	var store2 = _open(root)
	var rows: Array = store2.query("SELECT value FROM kv ORDER BY key", [])
	_check(rows.size() == 2, "the reader sees both rows after the restart (got %d)" % rows.size())
	_check(str(store2.snapshot_refusal()) == "", "a whole file refuses nothing")


## 3. A torn main file recovers the last good copy and keeps the bad file.
func _backup_recovery() -> void:
	var root := _root("backup")
	var store = _open(root)
	var path := str(store.snapshot_path())
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", ["k1", "first"])
	var first_text := FileAccess.get_file_as_string(path)
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", ["k2", "second"])
	_check(FileAccess.file_exists(path + ".bak"), "the second write kept the previous file as .bak")

	# Tear the live file the way a truncating write would have.
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(first_text.substr(0, maxi(1, first_text.length() / 2)))
	f.close()
	var torn := FileAccess.get_file_as_string(path)

	var store2 = _open(root)
	var rows: Array = store2.query("SELECT value FROM kv ORDER BY key", [])
	_check(rows.size() == 1, "the torn file did not destroy the hero (rows=%d)" % rows.size())
	if rows.size() == 1:
		_check(str(rows[0].get("value", "")) == "first", "the recovered row is the last good copy")
	_check(str(store2.snapshot_refusal()).contains("recovered the last good copy"),
			"the recovery is NAMED (%s)" % store2.snapshot_refusal())
	_check(FileAccess.get_file_as_string(path) == torn, "the torn file is left on disk for a human")


## 4. A corrupt file with no copy is refused by name and reads empty.
func _corrupt_no_copy() -> void:
	var root := _root("corrupt")
	DirAccess.make_dir_recursive_absolute(root)
	var f := FileAccess.open("%s/characters.json" % root, FileAccess.WRITE)
	f.store_string("this is not json")
	f.close()
	var store = _open(root)
	var rows: Array = store.query("SELECT value FROM kv", [])
	_check(rows.is_empty(), "a corrupt snapshot with no copy reads empty")
	_check(str(store.snapshot_refusal()).contains("not a JSON object"),
			"the corrupt snapshot is refused BY NAME (%s)" % store.snapshot_refusal())


## 5. Two characters: the second save never touches the first.
func _two_characters() -> void:
	var root := _root("two")
	var store = _open(root)
	var progress := _progress_on(store)
	var a := _hero("char_a")
	var b := _hero("char_b")
	await process_frame
	a.add_experience(500)
	a.add_gold(11)
	progress.save_player(a, "test")
	b.add_experience(70)
	b.add_gold(3)
	progress.save_player(b, "test")

	var reader = _open(root)
	var progress2 := _progress_on(reader)
	var a2 := _hero("char_a")
	var b2 := _hero("char_b")
	await process_frame
	_check(progress2.restore_player(a2), "character A restored after B was saved")
	_check(progress2.restore_player(b2), "character B restored")
	_check(int(a2.gold) == 11, "A keeps its gold (%d)" % int(a2.gold))
	_check(int(b2.gold) == 3, "B keeps its gold (%d)" % int(b2.gold))
	_check(int(a2.experience) == 500, "A keeps its xp (%d)" % int(a2.experience))
	a.queue_free()
	b.queue_free()
	a2.queue_free()
	b2.queue_free()
	progress.queue_free()
	progress2.queue_free()
	await process_frame


## 6. A write that cannot land is refused by name.
func _write_refusal() -> void:
	var root := _root("blocked")
	# A FILE where the snapshot directory should be: every open under it fails.
	var f := FileAccess.open(root, FileAccess.WRITE)
	f.store_string("not a directory")
	f.close()
	var store = _open(root)
	_check(not store.snapshots_enabled() or str(store.snapshot_write_refusal()) == "",
			"opening over a blocking file writes nothing")
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", ["k", "v"])
	_check(str(store.snapshot_write_refusal()) != "",
			"a write that cannot land is refused BY NAME (%s)" % store.snapshot_write_refusal())


## 7. The honest scope of the character snapshot.
func _scope() -> void:
	var root := _root("scope")
	var store = _open(root)
	var progress := _progress_on(store)
	var hero := _hero("char_scope")
	hero.add_experience(10)
	progress.save_player(hero, "test")
	var snap: Dictionary = progress.last_saved_snapshot("char_scope")
	for key in ["experience", "gold", "level", "position", "saved_at", "reason"]:
		_check(snap.has(key), "the snapshot carries '%s'" % key)
	for key in ["inventory", "equipment", "quests"]:
		_check(not snap.has(key),
				"'%s' is NOT in the character snapshot (InventoryService / QuestService own their stores)" % key)


func _wipe(dir: String) -> void:
	for suffix in [".json", ".json.tmp", ".json.bak"]:
		var path := ProjectSettings.globalize_path(dir + "/characters" + suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
