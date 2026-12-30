## test_aoi_scale_index -- T109: the Phase 4 AOI diff routes from a per-tick
## index instead of rescanning + re-decoding the whole diff per client.
##
## Before T109 `_compute_aoi_diff` walked every entry of the tick diff for
## EVERY client and called `bytes_to_var` on every non-zone entry inside that
## loop. Measured on cairn: 50 clients x 5,200 diff entries = 7.85 ms/client
## (2,000 clients ~15.7 s per tick). The index classifies the diff ONCE per
## tick (zone lists + boxes, instance lists, spatial entries bucketed by
## chunk key with the payload decoded once, non-spatial list) and keeps the
## delivery law identical.
##
## Legs:
##   A1  the indexed routing equals a verbatim copy of the pre-T109 routing
##       (exact Dictionary equality, including chunk keys and entry order)
##       on a mixed diff: near zone, far zone, spatial in/out of AOI, a
##       non-spatial entry, an instance entry (not pinned), an empty payload
##       and a malformed entry;
##   A2  the same equality holds on a 5,200-entry synthetic diff (the scale
##       shape the speed receipt used);
##   A3  the index is built ONCE per tick: two calls reuse the same index
##       dictionary (`is_same`) and key; reassigning `_last_tick_diff` bumps
##       the epoch, rebuilds the index and the new entry appears;
##   A4  the hash-pair fallback (no Phase 3 stash) indexes the recomputed diff
##       once and routes from it;
##   A5  source pins: `_compute_aoi_diff` routes through `_build_aoi_index`
##       and never calls `bytes_to_var` itself; `_phase4_diff_emit` resolves
##       the LOD tier once per client and passes it to `_apply_lod`;
##   A6  timing info (wall clock, info only): ms/client on the 5,200-entry
##       diff over 30 calls.
##
## Run: godot --headless --path game --script res://tests/test_aoi_scale_index.gd
extends SceneTree

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _info(label: String, value: String) -> void:
	print("  [info] %s: %s" % [label, value])


## Verbatim copy of the pre-T109 delivery law (reference, not used in prod).
func _ref_aoi(tick, pos: Vector3, player_zone: String, diff: Array) -> Dictionary:
	var min_cx: int = int(floor((pos.x - tick.DEFAULT_AOI_RADIUS) / float(tick.CHUNK_SIZE)))
	var max_cx: int = int(floor((pos.x + tick.DEFAULT_AOI_RADIUS) / float(tick.CHUNK_SIZE)))
	var min_cz: int = int(floor((pos.z - tick.DEFAULT_AOI_RADIUS) / float(tick.CHUNK_SIZE)))
	var max_cz: int = int(floor((pos.z + tick.DEFAULT_AOI_RADIUS) / float(tick.CHUNK_SIZE)))
	var aoi_box: Array = [min_cx, max_cx, min_cz, max_cz]
	var center_key: String = "%d_%d" % [int(floor(pos.x / float(tick.CHUNK_SIZE))), int(floor(pos.z / float(tick.CHUNK_SIZE)))]
	var result: Dictionary = {}
	for cx in range(min_cx, max_cx + 1):
		for cz in range(min_cz, max_cz + 1):
			result["%d_%d" % [cx, cz]] = []
	var zone_boxes: Dictionary = {}
	for entry in diff:
		if not entry is Array or entry.size() < 4:
			continue
		var path: String = str(entry[0])
		if not path.begins_with("/"):
			path = "/" + path
		if path.begins_with("/world/zones/"):
			var zone_id: String = tick._zone_id_from_path(path)
			if zone_id == "":
				continue
			if not zone_boxes.has(zone_id):
				zone_boxes[zone_id] = tick._zone_chunk_box(zone_id)
			var box: Array = zone_boxes[zone_id]
			var include: bool = zone_id == player_zone
			if not include and not box.is_empty() and tick._chunk_boxes_overlap(box, aoi_box):
				include = true
			if include:
				if not result.has(center_key):
					result[center_key] = []
				result[center_key].append(entry)
			continue
		if path.begins_with("/world/instances/"):
			# No WorldStateProjection override in this probe host: excluded.
			continue
		var value_bytes: PackedByteArray = entry[3]
		if value_bytes == null or value_bytes.size() == 0:
			continue
		var value: Variant = bytes_to_var(value_bytes)
		if value is Dictionary and value.has("position_x"):
			var ex: float = float(value.get("position_x", 0.0))
			var ez: float = float(value.get("position_z", 0.0))
			var cx2 := int(floor(ex / float(tick.CHUNK_SIZE)))
			var cz2 := int(floor(ez / float(tick.CHUNK_SIZE)))
			if cx2 >= min_cx and cx2 <= max_cx and cz2 >= min_cz and cz2 <= max_cz:
				var key: String = "%d_%d" % [cx2, cz2]
				if not result.has(key):
					result[key] = []
				result[key].append(entry)
		else:
			if not result.has(center_key):
				result[center_key] = []
			result[center_key].append(entry)
	return result


func _run() -> void:
	await process_frame
	var tick = root.get_node_or_null("TickService")
	var zm = root.get_node_or_null("ZoneManager")
	var es = root.get_node_or_null("EntityService")
	var pm = root.get_node_or_null("PlayerManager")
	_check("services present (TickService, ZoneManager, EntityService, PlayerManager)",
		tick != null and zm != null and es != null and pm != null)
	if tick == null or zm == null or es == null or pm == null:
		_finish()
		return
	if tick._tick_timer != null:
		tick._tick_timer.stop()
	var PlayerScript = load("res://entities/player/player_base.gd")
	var player: Node = PlayerScript.new()
	player.display_name = "AoiScaleHero"
	player.entity_id = "aoi_scale_char"
	root.add_child(player)
	await process_frame
	player.global_position = Vector3(10.0, 0.0, 10.0)
	es.register_entity(player, null, "aoi_scale_char")
	pm.set_local_player(player)
	await process_frame
	_check("peer 1 resolves to the local player", tick._get_player_id_from_peer(1) == "aoi_scale_char")

	var ZoneDataScript = load("res://core/schemas/zone_data.gd")
	var zn = ZoneDataScript.new()
	zn.id = "scale_near_zone"
	zn.zone_center = Vector3(0.0, 0.0, 0.0)
	zn.zone_radius = 100.0
	zm.register_zone(zn)
	var zf = ZoneDataScript.new()
	zf.id = "scale_far_zone"
	zf.zone_center = Vector3(5000.0, 0.0, 5000.0)
	zf.zone_radius = 100.0
	zm.register_zone(zf)

	# -- A1: mixed diff, indexed routing == pre-T109 reference --------------
	var mixed: Array = [
		["world/zones/scale_near_zone/entities/horde_1/health", "a", "b", var_to_bytes({"current": 10})],
		["world/zones/scale_far_zone/entities/mob_x/health", "a", "b", var_to_bytes({"current": 5})],
		["world/entities/e_in/state", "a", "b", var_to_bytes({"position_x": 50.0, "position_z": 50.0})],
		["world/entities/e_out/state", "a", "b", var_to_bytes({"position_x": 900.0, "position_z": 900.0})],
		["player/aoi_scale_char/progress", "a", "b", var_to_bytes({"current": 100})],
		["world/instances/scope_1/entities/x", "a", "b", var_to_bytes({"position_x": 10.0, "position_z": 10.0})],
		["world/empty/state", "a", "b", PackedByteArray()],
		"not-an-entry",
	]
	tick._last_tick_diff = mixed
	var got1: Dictionary = tick._compute_aoi_diff(1)
	var ref1: Dictionary = _ref_aoi(tick, Vector3(10.0, 0.0, 10.0), "scale_near_zone", mixed)
	_check("A1 indexed routing equals the pre-T109 routing on a mixed diff (exact dict equality)",
		got1 == ref1, "%d chunk keys, %d entries total" % [_count_items(got1), _count_items(ref1)])
	var seen1: Array = _paths(got1)
	_check("A1 near-zone + in-AOI spatial + non-spatial reach the client; far zone, out-of-box spatial and instance do not",
		seen1.has("world/zones/scale_near_zone/entities/horde_1/health")
			and seen1.has("world/entities/e_in/state") and seen1.has("player/aoi_scale_char/progress")
			and not seen1.has("world/zones/scale_far_zone/entities/mob_x/health")
			and not seen1.has("world/entities/e_out/state")
			and not seen1.has("world/instances/scope_1/entities/x"))

	# -- A3: index built once per tick, rebuilt when the stash changes ------
	var key_a: String = tick._aoi_index_key
	var idx_a: Dictionary = tick._aoi_index
	tick._compute_aoi_diff(1)
	_check("A3 two calls in one tick reuse the SAME index dictionary and key (is_same)",
		tick._aoi_index_key == key_a and is_same(tick._aoi_index, idx_a), "key=%s" % key_a)
	var mixed2: Array = mixed.duplicate()
	mixed2.append(["world/entities/e_new/state", "c", "d", var_to_bytes({"position_x": 20.0, "position_z": 20.0})])
	tick._last_tick_diff = mixed2
	var got2: Dictionary = tick._compute_aoi_diff(1)
	_check("A3 reassigning _last_tick_diff bumps the epoch, rebuilds the index and routes the new entry",
		tick._aoi_index_key != key_a and not is_same(tick._aoi_index, idx_a)
			and _paths(got2).has("world/entities/e_new/state"),
		"key %s -> %s" % [key_a, tick._aoi_index_key])
	_check("A3 rebuilt index still equals the pre-T109 routing", got2 == _ref_aoi(tick, Vector3(10.0, 0.0, 10.0), "scale_near_zone", mixed2))

	# -- A2: scale-shape diff (5,200 entries) equality + reuse --------------
	var big: Array = []
	for i in range(2000):
		big.append(["world/entities/e_%d" % i, "h", "n", var_to_bytes({"position_x": float((i * 53) % 2000), "position_z": float((i * 29) % 2000)})])
	for i in range(2000):
		big.append(["world/characters/c_%d" % i, "h", "n", var_to_bytes({"hp": i})])
	for i in range(1000):
		big.append(["world/zones/zone_%d/entities/e_%d" % [i % 30, i], "h", "n", var_to_bytes({"position_x": float(i % 2000)})])
	for i in range(200):
		big.append(["world/instances/scope_%d/entities/e_%d" % [i % 20, i], "h", "n", var_to_bytes({"position_x": float(i)})])
	tick._last_tick_diff = big
	var got_big: Dictionary = tick._compute_aoi_diff(1)
	var ref_big: Dictionary = _ref_aoi(tick, Vector3(10.0, 0.0, 10.0), "scale_near_zone", big)
	_check("A2 indexed routing equals the pre-T109 routing on a 5,200-entry diff",
		got_big == ref_big, "%d entries delivered" % _count_items(got_big))

	# -- A4: hash-pair fallback indexes the recomputed diff once ------------
	var fs = root.get_node_or_null("FrameService")
	var tree = fs.get_world_state_tree() if fs != null and fs.has_method("get_world_state_tree") else null
	if tree != null:
		var prev: PackedByteArray = tree.root_hash()
		tree.insert_state("/world/zones/scale_near_zone/entities/horde_pair/health", "horde_pair", "health", {"current": 7})
		var cur: PackedByteArray = tree.root_hash()
		tick._last_tick_diff = []
		tick._previous_root_hash = prev
		tick._current_root_hash = cur
		var p1: Dictionary = tick._compute_aoi_diff(1)
		var pair_key: String = tick._aoi_index_key
		var pair_idx: Dictionary = tick._aoi_index
		var p2: Dictionary = tick._compute_aoi_diff(1)
		_check("A4 hash-pair fallback indexes the recomputed diff once and reuses it",
			pair_key.begins_with("pair:") and is_same(tick._aoi_index, pair_idx) and p1 == p2
				and _paths(p1).has("world/zones/scale_near_zone/entities/horde_pair/health"))
		tick._last_tick_diff = []
		tick._previous_root_hash = PackedByteArray()
		tick._current_root_hash = PackedByteArray()
	else:
		_check("A4 world state tree available for the hash-pair fallback leg", false)

	# -- A5: source pins ------------------------------------------------------
	var src: String = FileAccess.get_file_as_string("res://core/services/tick_service.gd")
	var aoi_start: int = src.find("func _compute_aoi_diff(")
	var aoi_body: String = src.substr(aoi_start, src.find("\nfunc ", aoi_start + 10) - aoi_start)
	var idx_start: int = src.find("func _build_aoi_index(")
	var idx_body: String = src.substr(idx_start, src.find("\nfunc ", idx_start + 10) - idx_start)
	_check("A5 _compute_aoi_diff routes through _build_aoi_index and never calls bytes_to_var itself",
		aoi_body.contains("_build_aoi_index(full_diff)") and not aoi_body.contains("bytes_to_var(")
			and idx_body.contains("bytes_to_var("))
	_check("A5 _phase4_diff_emit resolves the LOD tier once per client and passes it to _apply_lod",
		src.contains("var lod_level: int = _get_client_lod_level(client_id)")
			and src.contains("var lod_diff = _apply_lod(client_id, client_diff, lod_level)")
			and src.contains("\"lod_level\": lod_level")
			and src.contains("func _apply_lod(client_id: int, diff: Dictionary, lod_level: int = -1) -> Dictionary:"))

	# -- A6: timing info (info only) ----------------------------------------
	tick._last_tick_diff = big
	var n_calls: int = 30
	var t0: int = Time.get_ticks_usec()
	for i in range(n_calls):
		tick._compute_aoi_diff(1)
	var per_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / float(n_calls)
	_info("A6 _compute_aoi_diff on the 5,200-entry diff", "%.3f ms/client (warm index; pre-T109 measured 7.85 ms/client)" % per_ms)

	tick._last_tick_diff = []
	_finish()


func _paths(aoi: Dictionary) -> Array:
	var out: Array = []
	for k in aoi:
		for e in aoi[k]:
			if e is Array and e.size() > 0:
				out.append(str(e[0]))
	return out


func _count_items(aoi: Dictionary) -> int:
	var n: int = 0
	for k in aoi:
		n += (aoi[k] as Array).size()
	return n


func _finish() -> void:
	print("\\n[test_aoi_scale_index] %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _init() -> void:
	call_deferred("_run")
