## test_zone_call_sites.gd - the 43 `get_zone(` call sites, judged and checked.
##
## `get_zone(id)` answers null for a room id, and that null has shipped two
## bugs: a duplicate boss at the world origin (a room id reaching a zone lookup)
## and a body tracked by a zone nothing owned. A regex sweep judged the sites it
## could recognise; the rest needed a human reading each one, and a comment
## cannot fail a build.
##
## This gate freezes the human judgement in `scripts/zone_call_sites.txt`:
##
##     path <TAB> function <TAB> argument <TAB> class <TAB> why
##
## and fails when
##   - a NEW call site exists that the list does not name,
##   - a listed site is gone, or its argument changed (a STALE judgement),
##   - a site is classed something outside the vocabulary, or
##   - an `instance-aware` site does not route through a room-aware door
##     (`resolve_zone_or_room`, `boot_zone_id` or `spawn_anchor`).
##
## The key is path + enclosing function + argument, never a line number: a line
## shift must not force a re-judgement, while an argument change must, because
## that is exactly where a room id can appear.
##
## Regenerate the rows for unjudged sites (then judge them by hand):
##   SYN_ZONE_SITES_WRITE=1 sh ./scripts/godot_test_runner.sh test_zone_call_sites -j 1
##
## Run: sh ./scripts/godot_test_runner.sh test_zone_call_sites -j 1
extends SceneTree

const Sites = preload("res://core/services/zone_call_sites.gd")

const ALLOWLIST_REL: String = "scripts/zone_call_sites.txt"
const ROOM_ZONE: String = "zone_dungeon_forest_depths"

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_failed += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _finish() -> void:
	print("--- RESULTS: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _repo_root() -> String:
	return ProjectSettings.globalize_path("res://").path_join("..").simplify_path()


## Rows as `key -> {"class", "why"}`. A row without five tab-separated fields is
## a malformed judgement, so it is reported rather than skipped.
func _load_allowlist() -> Dictionary:
	var path := _repo_root().path_join(ALLOWLIST_REL).simplify_path()
	var rows := {}
	if not FileAccess.file_exists(path):
		return rows
	var text := FileAccess.get_file_as_string(path)
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		var parts := line.split("\t")
		if parts.size() < 4:
			_check(false, "every judgement row has five fields", "malformed: " + line)
			continue
		var key := "%s\t%s\t%s" % [parts[0].strip_edges(), parts[1].strip_edges(), parts[2].strip_edges()]
		rows[key] = {
			"class": parts[3].strip_edges(),
			"why": parts[4].strip_edges() if parts.size() > 4 else "",
		}
	return rows


func _run() -> void:
	await process_frame
	var sites: Array = Sites.scan("res://")
	_check(sites.size() >= 30, "the scanner finds the zone call sites", "%d sites" % sites.size())

	var allow := _load_allowlist()
	_check(not allow.is_empty(), "the judgement list is readable", "%d rows" % allow.size())

	# --- A. a new site is a failure --------------------------------------
	var by_key := {}
	for site in sites:
		by_key[Sites.key(site)] = site
	var unjudged: Array[String] = []
	for site in sites:
		var k := Sites.key(site)
		if not allow.has(k):
			unjudged.append("%s:%d %s(%s)" % [site["path"], site["line"], site["func"], site["arg"]])
	if OS.get_environment("SYN_ZONE_SITES_WRITE") == "1" and not unjudged.is_empty():
		var extra := Sites.render_rows(sites)
		var path := _repo_root().path_join(ALLOWLIST_REL).simplify_path()
		var f := FileAccess.open(path, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end()
			f.store_string(extra)
			f.close()
			print("wrote unjudged rows to ", path)
	_check(unjudged.is_empty(), "every get_zone call site has a judgement",
		"" if unjudged.is_empty() else "unjudged: " + ", ".join(unjudged))

	# --- B. a stale judgement is a failure -------------------------------
	var stale: Array[String] = []
	for k in allow.keys():
		if not by_key.has(k):
			stale.append(str(k).replace("\t", " "))
	_check(stale.is_empty(), "no judgement outlives its site",
		"" if stale.is_empty() else "stale: " + ", ".join(stale))

	# --- C. one vocabulary, no silent default ----------------------------
	var unknown: Array[String] = []
	for k in allow.keys():
		var cls := str((allow[k] as Dictionary).get("class", ""))
		if not Sites.VOCABULARY.has(cls):
			unknown.append("%s -> '%s'" % [str(k).replace("\t", " "), cls])
	_check(unknown.is_empty(), "every class is in the vocabulary",
		"" if unknown.is_empty() else "unknown: " + ", ".join(unknown))

	# --- D. an instance-aware judgement names its door -------------------
	var undoor: Array[String] = []
	for k in allow.keys():
		if str((allow[k] as Dictionary).get("class", "")) != "instance-aware":
			continue
		var site: Dictionary = by_key.get(k, {})
		var call := str(site.get("call", ""))
		var uses := false
		for door in Sites.ROOM_DOORS:
			if call.contains(door):
				uses = true
		if not uses:
			undoor.append("%s (%s)" % [str(k).replace("\t", " "), call])
	_check(undoor.is_empty(), "instance-aware sites go through a room-aware door",
		"" if undoor.is_empty() else "no door: " + ", ".join(undoor))

	# --- E. a new site in a fixture tree is visible as unjudged ----------
	var fixture := "user://zone_sites_fixture"
	DirAccess.make_dir_recursive_absolute(fixture)
	var sample := FileAccess.open(fixture.path_join("fixture_site.gd"), FileAccess.WRITE)
	sample.store_string("extends Node\n\n\nfunc teleport_home(src) -> void:\n\tsrc.get_zone(\"made_up_zone\")\n")
	sample.close()
	var fixture_sites: Array = Sites.scan(fixture)
	var caught := false
	for site in fixture_sites:
		if str(site["func"]) == "teleport_home" and str(site["arg"]) == "\"made_up_zone\"":
			caught = not allow.has(Sites.key(site))
	_check(fixture_sites.size() == 1 and caught,
		"a brand-new call site is unjudged by construction", "%d site(s)" % fixture_sites.size())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(fixture.path_join("fixture_site.gd")))

	# --- F. the doors the judgements depend on actually answer -----------
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var ss = root.get_node_or_null("SpawnService")
	_check(zm != null and ds != null and ss != null,
		"the zone, data and spawn services are up",
		"%s %s %s" % [zm != null, ds != null, ss != null])
	if zm == null or ds == null or ss == null:
		_finish()
		return
	if zm.has_method("load_zones"):
		zm.load_zones()
	await process_frame

	var iid: String = str(zm.create_instance(ROOM_ZONE, "zone_call_site_owner"))
	await process_frame
	_check(iid != "", "a room opens for the room-aware legs", "room=%s" % iid)

	var room: Dictionary = zm.resolve_zone_or_room(iid)
	_check(str(room.get("kind", "")) == "room" and str(room.get("base_zone_id", "")) == ROOM_ZONE,
		"a room id resolves to its base zone through the room-aware door",
		"kind=%s base=%s refusal=%s" % [str(room.get("kind", "")), str(room.get("base_zone_id", "")), str(room.get("refusal", ""))])
	var seat: Vector3 = room.get("seat", Vector3.ZERO)
	_check(not seat.is_zero_approx() or str(room.get("refusal", "")) != "",
		"a room answers a seat or a named reason, never a silent origin",
		"seat=%s refusal=%s" % [str(seat), str(room.get("refusal", ""))])

	# A LIVE room registers its own ZoneData, so get_zone DOES answer it -- with
	# the room's record. The null the judgements worry about is (a) the zone
	# CATALOG, which never holds a room, and (b) a room id after teardown.
	var room_rec = zm.get_zone(iid)
	_check(room_rec != null and str(room_rec.id) == iid and bool(room_rec.is_instanced),
		"a live room answers get_zone with its own record (id + is_instanced)",
		"id=%s instanced=%s" % [str(room_rec.id) if room_rec != null else "<null>",
			str(room_rec.is_instanced) if room_rec != null else "-"])
	_check(ds.get_zone(iid) == null,
		"the zone CATALOG cannot answer a room id -- DataService sites are the ones that go null",
		"DataService.get_zone('%s')=<null>" % iid)
	var nested: String = str(zm.create_instance(iid, "nested_owner"))
	_check(nested == "",
		"a room is not a base for another room (named refusal, not a nested copy)",
		"created='%s'" % nested)

	_check(str(zm.boot_zone_id(iid)) == ROOM_ZONE,
		"a character saved in a room boots into its base zone", str(zm.boot_zone_id(iid)))
	_check(str(zm.boot_zone_id(ROOM_ZONE)) == ROOM_ZONE,
		"a zone id boots into itself", str(zm.boot_zone_id(ROOM_ZONE)))
	_check(str(zm.boot_zone_id("instance_nope")) == "",
		"an unknown id answers no boot zone instead of a phantom")

	var bogus: Dictionary = zm.resolve_zone_or_room("instance_nope")
	_check(str(bogus.get("refusal", "")).contains("instance_nope"),
		"an unknown id is refused by name", str(bogus.get("refusal", "")))

	var anchor: Dictionary = ss.spawn_anchor(iid)
	_check(str(anchor.get("refusal", "")) == "" and str(anchor.get("zone_id", "")) == ROOM_ZONE,
		"an operator anchor in a room names the BASE zone that tracks the body",
		"zone=%s refusal=%s" % [str(anchor.get("zone_id", "")), str(anchor.get("refusal", ""))])
	_check(not (anchor.get("position", Vector3.ZERO) as Vector3).is_zero_approx() or str(room.get("refusal", "")) != "",
		"an operator anchor in a room is the room's seat, not the world origin",
		"position=%s" % str(anchor.get("position", Vector3.ZERO)))
	var ghost: Dictionary = ss.spawn_anchor("zone_does_not_exist")
	_check(str(ghost.get("refusal", "")).contains("zone_does_not_exist"),
		"an operator anchor at an unknown name is refused by name", str(ghost.get("refusal", "")))
	var zone_anchor: Dictionary = ss.spawn_anchor(ROOM_ZONE)
	var zone_rec = ds.get_zone(ROOM_ZONE)
	var zone_seat: Vector3 = zm.zone_seat(zone_rec)
	_check(str(zone_anchor.get("refusal", "")) == "" and (zone_anchor.get("position", Vector3.ZERO) as Vector3).is_equal_approx(zone_seat),
		"an operator anchor in a zone is the zone's SEAT, not its centre (every centre is the origin)",
		"position=%s seat=%s centre=%s" % [str(zone_anchor.get("position", Vector3.ZERO)), str(zone_seat),
			str(zone_rec.zone_center) if zone_rec != null else "<null>"])

	# Teardown: a room id that no longer exists is exactly the null the list
	# exists for, and every door must answer by name.
	zm.destroy_instance(iid)
	await process_frame
	_check(zm.get_zone(iid) == null,
		"a torn-down room id answers null from get_zone -- the silent case",
		"get_zone('%s')=<null>" % iid)
	_check(str(zm.boot_zone_id(iid)) == "",
		"a torn-down room id has no boot zone instead of a phantom")
	var gone: Dictionary = ss.spawn_anchor(iid)
	_check(str(gone.get("refusal", "")).contains(iid),
		"an operator anchor at a torn-down room is refused by name", str(gone.get("refusal", "")))

	_finish()
