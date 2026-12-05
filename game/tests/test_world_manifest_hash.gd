## test_world_manifest_hash.gd - the seed receipt's manifest hash folds the ZONE SET.
##
## `LoginService._compute_manifest_hash()` builds the hash the seed receipt signs,
## so a client can prove it is playing the same world the server signed. It read
## `ZoneManager.get_loaded_zones()` -- a method no ZoneManager ever had -- behind a
## `has_method` guard. The guard kept the call from raising, which is exactly why
## nobody noticed: the loop iterated an empty array and the hash folded NOTHING
## about the zone set. Two servers with different worlds signed the same hash.
##
## These legs pin the law, not the implementation: a hash over a different zone
## set must differ, the same set must be stable, and the ids must be SORTED so the
## registration order cannot leak into the hash.
extends SceneTree

const LOGIN_SCRIPT := "res://core/services/login_service.gd"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await process_frame
	_run()
	print("world_manifest_hash: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	var tail := ("  (" + detail + ")") if detail != "" else ""
	if cond:
		_pass += 1
		print("PASS: %s%s" % [what, tail])
	else:
		_fail += 1
		print("FAIL: %s%s" % [what, tail])


func _run() -> void:
	var zone_manager := root.get_node_or_null("ZoneManager")
	_check(zone_manager != null, "ZoneManager is live")
	if zone_manager == null:
		return

	var ids: Array = zone_manager.call("get_zone_ids")
	var sorted_ids := ids.duplicate()
	sorted_ids.sort()
	_check(ids == sorted_ids, "the zone ids come back sorted (order cannot leak into the hash)",
		", ".join(ids.slice(0, 4)))

	var login = load(LOGIN_SCRIPT).new()
	_check(login.has_method("_compute_manifest_hash"), "the manifest hash is computable")
	if not login.has_method("_compute_manifest_hash"):
		login.free()
		return

	var before: PackedByteArray = login.call("_compute_manifest_hash")
	var again: PackedByteArray = login.call("_compute_manifest_hash")
	_check(before.size() == 32, "the manifest hash is a SHA-256", str(before.size()))
	_check(before == again, "the same zone set hashes the same twice")

	# Register a zone the manager does not already hold. The id must move the hash.
	var fresh = _unregistered_zone(zone_manager)
	if fresh != null:
		var added_id := str(fresh.get("id"))
		zone_manager.call("register_zone", fresh)
		var grown: Array = zone_manager.call("get_zone_ids")
		var grown_sorted := grown.duplicate()
		grown_sorted.sort()
		_check(grown.size() == ids.size() + 1 and grown.has(added_id) and grown == grown_sorted,
			"a registered zone joins the sorted id list", added_id)
		var after: PackedByteArray = login.call("_compute_manifest_hash")
		_check(after != before, "a new zone CHANGES the manifest hash", added_id)
	else:
		_check(false, "a zone to register was found", "every data zone is already loaded")

	login.free()


func _unregistered_zone(zone_manager: Node):
	var dir := DirAccess.open("res://data/zones")
	if dir == null:
		return null
	var known: Dictionary = {}
	for zone_id in zone_manager.call("get_zone_ids"):
		known[str(zone_id)] = true
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.ends_with(".tres"):
			var zone = load("res://data/zones/%s" % entry)
			if zone != null and not known.has(str(zone.get("id"))):
				dir.list_dir_end()
				return zone
		entry = dir.get_next()
	dir.list_dir_end()
	return null
