## test_gateway_source_law.gd - a door knows where you are standing.
## Run headless:
##
##   cd game && godot --headless --path . --script res://tests/test_gateway_source_law.gd
##
## The measured defect this gate pins: `waypoint_sun_pans` authors source
## `zone_starter_plains`, but it was opened from `zone_gull_island` and still
## moved the hero -- `source_zone_id` was read by nothing. Four records are
## also self-loops (source == destination), which is only honest for a record
## that BINDS a place (a respawn ankh, a ferry berth) rather than leading to
## one, so the schema grew `is_anchor` and those four now say so.
##
## Covers:
##   1. The four shipped anchors declare it; the six shipped doors name a
##      source and lead somewhere else (data lint over the whole catalog).
##   2. Wrong-source travel refuses BY NAME (both zones), moves nobody,
##      changes no zone, and says so on `gateway_refused`.
##   3. Right-source travel still works through the same door.
##   4. An anchor refuses a walk-through instead of teleporting you onto it.
##   5. A door whose destination is its own zone refuses (a synthetic
##      self-loop cannot ship unnoticed).
##   6. A record with NO authored source keeps the legacy law (ad-hoc
##      registrations) -- the pinned meaning, asserted rather than assumed.
##   7. A body standing in no zone refuses instead of guessing.
##
## Exit 0 = all pass.
extends SceneTree

const ZONE_A := "zone_law_test_a"
const ZONE_B := "zone_law_test_b"
const ZONE_C := "zone_law_test_c"

var _pass := 0
var _fail := 0
var _refusals: Array = []

func _initialize() -> void:
	await process_frame
	await _run()
	quit(0 if _fail == 0 else 1)

func _run() -> void:
	var ws = root.get_node_or_null("WorldService")
	var zm = root.get_node_or_null("ZoneManager")
	var pm = root.get_node_or_null("PlayerManager")
	var ds = root.get_node_or_null("DataService")
	_assert(ws != null and zm != null and pm != null and ds != null, "core services present")
	if ws == null or zm == null or pm == null or ds == null:
		return _finish()

	ws.gateway_refused.connect(_on_refused)

	# --- 1. The shipped catalog answers honestly -----------------------------
	# Read the records from the ONE catalog directory, the same way
	# WorldService._register_authored_gateways does. (Asking DataService
	# here is a boot-order trap: its gateway table is loaded later, and a
	# null record reads as "is_anchor not set" -- a false pass of the
	# data half of this law, which is exactly what the first run of this
	# test did.)
	var shipped: Array = []
	for p in _gateway_paths():
		var g = load(p)
		if g != null and "id" in g:
			shipped.append(g)
	_assert(shipped.size() >= 10, "the shipped gateway catalog loads (%d records)" % shipped.size())

	var anchors := ["ankh_village_shrine", "waypoint_capitol_pier",
		"waypoint_strait_moor", "waypoint_strait_seaward"]
	var anchor_ok := 0
	var anchor_seen := []
	for g in shipped:
		if bool(g.is_anchor):
			anchor_seen.append(str(g.id))
			if anchors.has(str(g.id)):
				anchor_ok += 1
	_assert(anchor_ok == anchors.size(),
		"the four shipped place-binders declare is_anchor (%d/%d, saw %s)" % [
			anchor_ok, anchors.size(), str(anchor_seen)])

	var door_bad := []
	var door_count := 0
	for g in shipped:
		var src := str(g.source_zone_id)
		var dst := str(g.destination_zone_id)
		if bool(g.is_anchor):
			continue
		door_count += 1
		if src == "" or dst == "" or src == dst:
			door_bad.append("%s: '%s' -> '%s'" % [str(g.id), src, dst])
	_assert(door_count >= 6, "the catalog still holds the doors (%d)" % door_count)
	_assert(door_bad.is_empty(),
		"every shipped DOOR names a source and leads out of it %s" % str(door_bad))

	# --- Harness: three zones and one hero -----------------------------------
	var ZoneDataScript = load("res://core/schemas/zone_data.gd")
	for row in [[ZONE_A, Vector3(600, 0, 600)], [ZONE_B, Vector3(-600, 0, 600)], [ZONE_C, Vector3(600, 0, -600)]]:
		var z = ZoneDataScript.new()
		z.id = str(row[0])
		z.zone_center = row[1]
		z.zone_radius = 80.0
		zm.register_zone(z)
	var PlayerScript = load("res://entities/player/player_base.gd")
	var player: Node = PlayerScript.new()
	player.display_name = "LawHero"
	player.entity_id = "law_char"
	player.level = 12
	root.add_child(player)
	await process_frame
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(player, null, "law_char")
	pm.set_local_player(player)
	await process_frame

	# --- 2. Wrong source refuses by name and moves nobody --------------------
	var door: String = ws.register_gateway({
		"display_name": "Law Door",
		"position": Vector3(600, 0, 600),
		"from_zone": ZONE_A,
		"to_zone": ZONE_B,
		"to_position": Vector3(-600, 0, 600),
		"radius": 5.0,
		"activation_radius": 6.0,
	})
	_assert(door != "", "a door registers through WorldService.register_gateway")
	zm.entity_enter_zone(player, zm.get_zone(ZONE_C))
	await process_frame
	player.global_position = Vector3(600, 0, -600)
	var before_pos: Vector3 = player.global_position
	var before_zone := str(zm.get_entity_zone_id(player))
	_refusals.clear()
	var wrong: Dictionary = ws.use_gateway(door, player)
	await process_frame
	var after_zone := str(zm.get_entity_zone_id(player))
	_assert(bool(wrong.get("refused", false)), "travel from the wrong zone is refused")
	var why := str(wrong.get("reason", ""))
	_assert(why.contains(ZONE_A) and why.contains(ZONE_C),
		"the refusal names BOTH zones (got '%s')" % why)
	_assert(player.global_position == before_pos and after_zone == before_zone,
		"a refused travel moves nobody (zone '%s' -> '%s')" % [before_zone, after_zone])
	_assert(_refusals.size() == 1 and str(_refusals[0]) == why,
		"the refusal is announced once on gateway_refused")
	_assert(not wrong.has("zone_id"), "a refusal carries no destination")

	# --- 3. Right source still travels ---------------------------------------
	# entity_enter_zone refuses to re-home a body it still holds, so stand
	# the hero down first and let the law read the zone it actually has.
	# Stand the hero AT the door first: the seamless zone detector claims a
	# body by position, so entering a zone while standing in another zone's
	# circle bounces the body straight back (the same trap the dungeon
	# portal test documents).
	player.global_position = Vector3(600, 0, 600)
	zm.entity_exit_zone(player)
	await process_frame
	zm.entity_enter_zone(player, zm.get_zone(ZONE_A))
	await process_frame
	_assert(str(zm.get_entity_zone_id(player)) == ZONE_A,
		"the harness can stand the hero in its own zone (got '%s')" % str(zm.get_entity_zone_id(player)))
	var right: Dictionary = ws.use_gateway(door, player)
	await process_frame
	_assert(str(right.get("zone_id", "")) == ZONE_B,
		"the same door travels from its own zone (got '%s')" % str(right.get("zone_id", "")))
	_assert(str(zm.get_entity_zone_id(player)) == ZONE_B,
		"the hero is in the destination zone after travel")

	# --- 4. An anchor is not a door ------------------------------------------
	var anchor: String = ws.register_gateway({
		"display_name": "Law Anchor",
		"position": Vector3(-600, 0, 600),
		"from_zone": ZONE_B,
		"to_zone": ZONE_B,
		"to_position": Vector3(-600, 0, 600),
		"radius": 5.0,
		"is_anchor": true,
	})
	var anchored: Dictionary = ws.use_gateway(anchor, player)
	_assert(bool(anchored.get("refused", false)), "an anchor refuses a walk-through")
	_assert(str(anchored.get("reason", "")).contains("anchor"),
		"the anchor refusal says what it is (got '%s')" % str(anchored.get("reason", "")))

	# --- 5. A synthetic self-loop door is refused ----------------------------
	var loop: String = ws.register_gateway({
		"display_name": "Law Loop",
		"position": Vector3(-600, 0, 600),
		"from_zone": ZONE_B,
		"to_zone": ZONE_B,
		"to_position": Vector3(-590, 0, 600),
	})
	var looped: Dictionary = ws.use_gateway(loop, player)
	_assert(bool(looped.get("refused", false)), "a door that leads to its own zone refuses")
	_assert(str(looped.get("reason", "")).contains("zone it is in"),
		"the self-loop refusal says why (got '%s')" % str(looped.get("reason", "")))

	# --- 6. No authored source keeps the legacy law (pinned) -----------------
	var adhoc: String = ws.register_gateway({
		"display_name": "Law Ad-hoc Door",
		"position": Vector3(-600, 0, 600),
		"to_zone": ZONE_C,
		"to_position": Vector3(600, 0, -600),
	})
	var adhoc_move: Dictionary = ws.use_gateway(adhoc, player)
	_assert(str(adhoc_move.get("zone_id", "")) == ZONE_C,
		"a record with no authored source travels from anywhere (the ad-hoc law, pinned)")

	# --- 7. A body standing in no zone refuses -------------------------------
	zm.entity_exit_zone(player)
	await process_frame
	var unzoned: Dictionary = ws.use_gateway(door, player)
	_assert(bool(unzoned.get("refused", false)), "a body in no zone is refused")
	# The refusal must NAME both sides: the door's own zone, and where the body
	# stands. `entity_exit_zone` no longer leaves a live body zoneless for long
	# -- the entry detector's registry fallback claims any body standing inside
	# a disc (a fix: returning early there left an untracked body untracked
	# forever) -- so the live path answers with the two-zone wording.
	# `door` is the id string the registration returned, so the record is asked
	# for by id (one source: the law lives on the record).
	var door_record = ws.get_gateway(str(door))
	_assert(door_record != null, "the authored door resolves to its record ('%s')" % str(door))
	if door_record != null:
		_assert(str(unzoned.get("reason", "")).contains(str(door_record.from_zone_id)),
			"the refusal names the door's own zone (got '%s')" % str(unzoned.get("reason", "")))
		# The zoneless WORDING is the pure law, so ask it directly rather than
		# wait for a world where the body is genuinely outside every disc.
		_assert(str(door_record.place_refusal("")).contains("stands in no zone"),
			"the zoneless wording says the body stands in no zone (got '%s')" % str(door_record.place_refusal("")))

	return _finish()

func _on_refused(_gateway_id: String, _entity, reason: String) -> void:
	_refusals.append(reason)

func _gateway_paths() -> Array:
	var scan = preload("res://core/frame/srv/resource_scan.gd")
	return scan.list_resources("res://data/gateways")

func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  ok   %s" % label)
	else:
		_fail += 1
		print("  FAIL %s" % label)

func _finish() -> void:
	print("gateway place law: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
