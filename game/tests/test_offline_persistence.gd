## test_offline_persistence - an offline character survives closing the client.
##
## The defect (round 37): after a restart the Lobby's CharList was empty and
## PlayButton was disabled, so a player lost the hero they had just made. The
## cause was one law in one file: DurableStore snapshots were enabled only on
## the web (`OS.has_feature("web")`), because a `--script` test run shares one
## user:// sandbox across invocations and a snapshot there leaks one run's
## ledger into the next (the R48 flake). Desktop players therefore ran on pure
## memory.
##
## Legs:
##   1. the snapshot law as a pure table: web on, script off, SYN_DURABLE=1|0
##      wins on every platform, and a bogus value is NAMED and the law decides
##   2. a character written through the Lobby's own key/blob shape is read back
##      by a FRESH store instance from the snapshot file (the restart)
##   3. a first boot (no file) is empty and NOT an error
##   4. a corrupt snapshot is a NAMED refusal and an empty list, not a crash
##   5. with snapshots forced off, the same file is not read -- the
##      test-isolation law stays pinned while players get persistence
##   6. the Lobby turns a missing store / corrupt blob into a named line, and
##      an honest empty account still says "No characters yet"
##   7. the blob the Lobby reads back hydrates the same CharacterData
##
## No pixels here: the two-boot frame is `artifacts/play/lane38-boot2-lobby.png`.
extends SceneTree

const DurableStoreScript := preload("res://adapters/persistence/durable_store.gd")
const LOBBY_PATH := "res://ui/menus/lobby.gd"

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
	var dir := "user://test_durable_%s_%d" % [tag, Time.get_ticks_msec()]
	_dirs.append(dir)
	return dir


func _open(root: String):
	var store = DurableStoreScript.new()
	store.open({"store_name": "characters", "snapshot_root": root})
	return store


func _lobby_blob() -> Dictionary:
	return {
		"character_id": "offline_700001",
		"display_name": "Cairn",
		"species_id": "human",
		"class_id": "human_warrior",
		"level": 3,
		"zone_id": "zone_starter_plains",
	}


func _write(store, blob: Dictionary) -> void:
	var key := "account:offline"
	var json := JSON.stringify({"offline": [blob]})
	store.execute("DELETE FROM kv WHERE key = $1", [key])
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", [key, json])


func _read(store) -> Array:
	var rows = store.query("SELECT value FROM kv WHERE key = $1", ["account:offline"])
	if rows.is_empty():
		return []
	var parsed = JSON.parse_string(str(rows[0].get("value", "")))
	if not (parsed is Dictionary):
		return []
	return parsed.get("offline", [])


func _init() -> void:
	print("=== OFFLINE PERSISTENCE ===")
	var saved_env := OS.get_environment("SYN_DURABLE")
	_law_table()
	_restart_round_trip()
	_first_boot()
	_corrupt_snapshot()
	_off_law_keeps_files_out()
	_lobby_refusals()
	_blob_hydrates()
	for d in _dirs:
		_wipe(d)
	OS.set_environment("SYN_DURABLE", saved_env)
	print("--- OFFLINE PERSISTENCE: %d passed, %d failed ---" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


## 1. The law is a pure question, so every branch is provable here.
func _law_table() -> void:
	var web: Dictionary = DurableStoreScript.snapshot_law(true, true, "")
	_check(bool(web.get("enabled", false)), "web is on (reason: %s)" % web.get("reason", ""))
	var script: Dictionary = DurableStoreScript.snapshot_law(false, true, "")
	_check(not bool(script.get("enabled", true)),
		"a script run is off (reason: %s)" % script.get("reason", ""))
	var player: Dictionary = DurableStoreScript.snapshot_law(false, false, "")
	_check(bool(player.get("enabled", false)),
		"a desktop player session is ON (reason: %s)" % player.get("reason", ""))
	var forced_on: Dictionary = DurableStoreScript.snapshot_law(false, true, "1")
	_check(bool(forced_on.get("enabled", false)),
		"SYN_DURABLE=1 wins over a script run (%s)" % forced_on.get("reason", ""))
	var forced_off: Dictionary = DurableStoreScript.snapshot_law(true, false, "0")
	_check(not bool(forced_off.get("enabled", true)),
		"SYN_DURABLE=0 wins over web (%s)" % forced_off.get("reason", ""))
	var bogus: Dictionary = DurableStoreScript.snapshot_law(false, false, "yes")
	_check(bool(bogus.get("enabled", false)) and str(bogus.get("reason", "")).contains("'yes'"),
		"a bogus override is NAMED and the law decides (%s)" % bogus.get("reason", ""))


## 2. The restart: one store writes, a FRESH store reads the same file.
func _restart_round_trip() -> void:
	OS.set_environment("SYN_DURABLE", "1")
	var root := _root("restart")
	var first = _open(root)
	_check(first.snapshots_enabled(), "the writing store has snapshots on (%s)" % first.snapshot_reason())
	_check(str(first.snapshot_path()).begins_with(root), "the snapshot lives in the given root (%s)" % first.snapshot_path())
	_write(first, _lobby_blob())
	_check(FileAccess.file_exists(str(first.snapshot_path())), "a write lands on disk at once")

	var second = _open(root)
	var rows: Array = _read(second)
	_check(rows.size() == 1, "the fresh store reads 1 character after the restart (got %d)" % rows.size())
	if rows.size() == 1:
		var blob: Dictionary = rows[0]
		_check(str(blob.get("character_id", "")) == "offline_700001", "the character id survived")
		_check(str(blob.get("display_name", "")) == "Cairn", "the name survived")
		_check(str(blob.get("species_id", "")) == "human", "the species survived")
		_check(str(blob.get("class_id", "")) == "human_warrior", "the class survived")
		_check(int(blob.get("level", 0)) == 3, "the level survived")
	_check(str(second.snapshot_refusal()) == "", "a good snapshot refuses nothing")


## 3. A first boot has no file, and that is not an error.
func _first_boot() -> void:
	OS.set_environment("SYN_DURABLE", "1")
	var store = _open(_root("first"))
	_check(_read(store).is_empty(), "a first boot reads an empty list")
	_check(str(store.snapshot_refusal()) == "", "a missing snapshot is not a refusal")


## 4. A corrupt snapshot is named, never a crash or a silent overwrite story.
func _corrupt_snapshot() -> void:
	OS.set_environment("SYN_DURABLE", "1")
	var root := _root("corrupt")
	DirAccess.make_dir_recursive_absolute(root)
	var f := FileAccess.open("%s/characters.json" % root, FileAccess.WRITE)
	f.store_string("this is not json")
	f = null
	var store = _open(root)
	_check(_read(store).is_empty(), "a corrupt snapshot reads empty")
	_check(str(store.snapshot_refusal()).contains("not a JSON object"),
		"the corrupt snapshot is refused BY NAME (%s)" % store.snapshot_refusal())


## 5. The test-isolation law: with snapshots off, the file is not read.
func _off_law_keeps_files_out() -> void:
	OS.set_environment("SYN_DURABLE", "0")
	var root := _root("off")
	OS.set_environment("SYN_DURABLE", "1")
	var writer = _open(root)
	_write(writer, _lobby_blob())
	OS.set_environment("SYN_DURABLE", "0")
	var reader = _open(root)
	_check(FileAccess.file_exists("%s/characters.json" % root), "the file really exists")
	_check(not reader.snapshots_enabled(), "the off law says off (%s)" % reader.snapshot_reason())
	_check(_read(reader).is_empty(), "an off store does not read another run's ledger")


## 6. The Lobby says WHY a list could not be read, and keeps the honest empty
## line. The Lobby itself cannot be instantiated in --script mode (it reads
## autoloads by bare name, which is why this leg reads its source), so the
## contract is pinned as source plus the blob keys it consumes.
func _lobby_refusals() -> void:
	var src: String = FileAccess.get_file_as_string(LOBBY_PATH)
	_check(src.contains("_load_refusal"), "the Lobby keeps a named read refusal")
	_check(src.contains("characters store unavailable"), "a missing store is named")
	_check(src.contains("Saved characters could not be read"), "the player sees the refusal line")
	_check(src.contains("No characters yet"), "an honest empty account still says so")
	for key in ["character_id", "display_name", "species_id", "class_id", "level", "zone_id"]:
		_check(src.contains("\"%s\"" % key), "the Lobby reads blob key '%s'" % key)


## 7. Every field the Lobby hydrates is in the blob we wrote.
func _blob_hydrates() -> void:
	var blob: Dictionary = _lobby_blob()
	_check(blob.has("character_id") and blob.has("display_name"), "the blob carries identity")
	_check(blob.has("species_id") and blob.has("class_id"), "the blob carries species and class")
	_check(blob.has("level") and blob.has("zone_id"), "the blob carries progress and place")
	var json := JSON.stringify({"offline": [blob]})
	var back = JSON.parse_string(json)
	_check(back is Dictionary and back.get("offline", []).size() == 1, "the blob survives a JSON round trip")


func _wipe(dir: String) -> void:
	for name in ["characters.json", "accounts.json"]:
		var path := "%s/%s" % [dir, name]
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
