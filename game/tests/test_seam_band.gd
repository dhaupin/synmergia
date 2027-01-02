## test_seam_band.gd - THE SEAM READ RECEIPT (T0G33P-SYN-8ZKNJ).
##
## A client standing on a shard boundary has an AOI box that spans chunks the
## seat shard does not own, and `TickService._compute_aoi_diff` boxes only the
## LOCAL tree -- so the foreign chunks return nothing. That is not a cost, it is
## a hole. The seam read (SeamBand) closes it: the seat asks the coordinator,
## the coordinator forwards to the shard that OWNS the chunks, and the owner
## answers with the rows in the four-slot shape the wire already carries.
##
## The legs pin the whole law in ONE process, with three real bus identities on
## the memory bus (the coordinator, shard_1 and shard_2 -- the bus's documented
## shape for a multi-shard receipt):
##   S1 the seam law: which half of an AOI box is foreign, and that a box that
##      does not cross the seam borrows NOTHING;
##   S2 the read: the owner answers with the rows in its box (and only those),
##      first borrow is a FULL band;
##   S3 the second borrow is a DELTA -- one changed row, not the band again;
##   S4 the coordinator stage: the request is forwarded to the owner and the
##      answer back, and the tick COUNTS rows and bytes;
##   S5 the fails-first door: a ZERO read budget refuses by name
##      (read_budget_spent), the seat holds NO foreign rows, and BOTH sides
##      count the refusal;
##   S6 a refusal DROPS the rows the seat held (a stale band would make S5
##      vacuous);
##   S7 the production caller: TickService._seam_merge puts the borrowed rows
##      into a client's AOI result under their own chunk keys;
##   S8 the pair law: a seam has exactly one partner; a fleet has none.
##
## Run: cd game && godot --headless --path . --script res://tests/test_seam_band.gd
extends SceneTree

const MemoryShardBusScript := preload("res://core/mesh/memory_shard_bus.gd")
const T3Script := preload("res://core/frame/kv/t3.gd")

const CHUNK: int = 100
const SEAM_X: float = 0.0
## Chunks 0..2 east of the seam, 0..2 on z: the box a client at the seam has.
const EAST_BOX: Array = [0, 2, 0, 2]

var _coord: Node
var _tick: Node
var _cbus
var _b1
var _b2
var _tree2
var _passes: int = 0
var _fails: int = 0


func _initialize() -> void:
	await process_frame
	_coord = root.get_node_or_null("CoordinatorService")
	_tick = root.get_node_or_null("TickService")
	if _coord == null:
		push_error("FAIL: CoordinatorService autoload missing")
		quit(1)
		return
	print("--- SEAM BAND ---")
	await _run()
	print("--- RESULT: %d passed, %d failed ---" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)


func _ok(cond: bool, label: String) -> void:
	if cond:
		_passes += 1
		print("PASS: ", label)
	else:
		_fails += 1
		push_error("FAIL: %s" % label)


## One bus identity, subscribed to the topic that identity reads.
func _identity(self_id: String, topic: String):
	var b = MemoryShardBusScript.new()
	b.open({})
	b.set_self_id(self_id)
	if topic != "":
		b.subscribe(topic)
	return b


## A tree whose rows straddle the seam: four east rows (chunks 0..3) and one
## west row (chunk -1), each with the position a spatial row carries.
func _build_owner_tree():
	var tree = T3Script.new()
	tree.insert("world/entities/east_0", {"position_x": 10.0, "position_z": 5.0, "v": 1}, null)
	tree.insert("world/entities/east_1", {"position_x": 150.0, "position_z": 5.0, "v": 1}, null)
	tree.insert("world/entities/east_2", {"position_x": 250.0, "position_z": 5.0, "v": 1}, null)
	tree.insert("world/entities/east_3", {"position_x": 350.0, "position_z": 5.0, "v": 1}, null)
	tree.insert("world/entities/west_0", {"position_x": -50.0, "position_z": 5.0, "v": 1}, null)
	return tree


func _paths(rows: Array) -> Array:
	var out: Array = []
	for row in rows:
		if row is Array and (row as Array).size() >= 4:
			out.append(str(row[0]))
	return out


func _run() -> void:
	# --- S1: the seam law ----------------------------------------------------
	_ok(SeamBand.seam_chunk(CHUNK) == int(floor(SEAM_X / float(CHUNK))),
		"S1 the seam chunk comes from the seam plane")
	_ok(SeamBand.own_west("shard_1", "shard_2"), "S1 the lower id stands west")
	_ok(not SeamBand.own_west("shard_2", "shard_1"), "S1 the higher id stands east")
	var straddle: Array = [-1, 1, 0, 2]
	_ok(SeamBand.foreign_box(straddle, 0, true) == [0, 1, 0, 2],
		"S1 a straddling box borrows the EAST half from a west seat")
	_ok(SeamBand.foreign_box(straddle, 0, false) == [-1, -1, 0, 2],
		"S1 ... and the WEST half from an east seat")
	_ok(SeamBand.foreign_box([-3, -1, 0, 2], 0, true).is_empty(),
		"S1 a box entirely west of the seam borrows NOTHING")

	# --- the three identities on one process-wide store ----------------------
	_cbus = _identity("coordinator", SeamBand.TOPIC_BAND)
	_coord.bus_registry().register(_cbus, true)
	_coord._bus = _cbus
	_b1 = _identity("shard_1", str(_coord.shard_topic("shard_1")))
	_b2 = _identity("shard_2", str(_coord.shard_topic("shard_2")))
	_coord.register_shard("shard_1", {"name": "shard_1", "is_primary": true})
	_coord.register_shard("shard_2", {"name": "shard_2"})
	_coord.update_shard_info("shard_1", 0, "online")
	_coord.update_shard_info("shard_2", 0, "online")
	_ok(_coord.seam_partner("shard_1") == "shard_2",
		"S8 the seam partner is the OTHER shard of a pair")

	_tree2 = _build_owner_tree()
	var owner = SeamBand.Owner.new()
	var reader = SeamBand.Reader.new()

	# --- S2: the read -- owner answers, first borrow is FULL ----------------
	var ask: Dictionary = reader.request(_b1, "shard_1", "shard_2", "", EAST_BOX, "p1")
	_ok(bool(ask.get("ok", false)), "S2 the seat publishes a band request")
	_coord.coordinator_tick()
	var to_owner: Array = _b2.poll(str(_coord.shard_topic("shard_2")))
	_ok(to_owner.size() == 1 and str(to_owner[0].get("kind", "")) == SeamBand.MSG_REQUEST,
		"S4 the coordinator FORWARDS the request to the owner")
	var served: Dictionary = owner.serve(_b2, to_owner[0], _tree2, CHUNK, "shard_2")
	_ok(int(served.get("rows", -1)) == 3,
		"S2 the owner answers with the rows in the box and only those (3, not 5)")
	_ok(not bool(served.get("delta", true)), "S2 the first borrow is a FULL band")
	var reply_rows: Array = SeamBand.decode_rows(served.get("envelope", {}).get("diff", [])).get("rows", [])
	_ok(reply_rows.size() == 3, "S2 the answer decodes to 3 rows through the wire codec")
	var east_paths: Array = _paths(reply_rows)
	_ok("world/entities/east_0" in east_paths and "world/entities/east_3" not in east_paths,
		"S2 the answer carries the box's rows and NOT the chunk past it")
	_ok(not ("world/entities/west_0" in east_paths), "S2 ... and no row from the other side")
	var shape_ok: bool = true
	for row in reply_rows:
		if not (row is Array) or (row as Array).size() != 4 or not ((row as Array)[3] is PackedByteArray):
			shape_ok = false
	_ok(shape_ok, "S2 every row keeps the four-slot wire shape (path, old, new, bytes)")

	_coord.coordinator_tick()
	var back: Array = _b1.poll(str(_coord.shard_topic("shard_1")))
	_ok(back.size() == 1, "S4 the coordinator forwards the answer back to the seat")
	reader.apply(back[0])
	_ok(reader.borrowed_rows("p1").size() == 3, "S2 the seat holds the borrowed band")
	var st: Dictionary = _coord.get_coordinator_stats()
	_ok(int(st.get("band_forwarded", 0)) == 1 and int(st.get("band_replies", 0)) == 1,
		"S4 the tick counts the forwarded request and the answer")
	_ok(int(st.get("band_rows", 0)) == 3 and int(st.get("band_bytes", 0)) > 0,
		"S4 the tick counts the ROWS and BYTES it carried")

	# --- S3: the second borrow is a DELTA -----------------------------------
	_tree2.insert("world/entities/east_1", {"position_x": 150.0, "position_z": 5.0, "v": 2}, null)
	var ask2: Dictionary = reader.request(_b1, "shard_1", "shard_2", "", EAST_BOX, "p1")
	_ok(bool(ask2.get("ok", false)), "S3 a refresh is allowed once the last answer landed")
	_coord.coordinator_tick()
	var to_owner2: Array = _b2.poll(str(_coord.shard_topic("shard_2")))
	var served2: Dictionary = owner.serve(_b2, to_owner2[0], _tree2, CHUNK, "shard_2")
	_ok(bool(served2.get("delta", false)), "S3 the second borrow is a DELTA")
	_ok(int(served2.get("rows", -1)) == 1, "S3 the delta carries the ONE changed row")
	_coord.coordinator_tick()
	var back2: Array = _b1.poll(str(_coord.shard_topic("shard_1")))
	reader.apply(back2[0])

	# --- S5/S6: the fails-first door ----------------------------------------
	_ok(reader.borrowed_rows("p1").size() > 0, "S5 setup: the seat holds a band before the budget goes to zero")
	var saved_cap: int = int(_coord._coord_read_budget_us)
	_coord._coord_read_budget_us = 0
	var refused_before: int = int(reader.refusals)
	var coord_refused_before: int = int(_coord.get_coordinator_stats().get("band_refused", 0))
	reader.request(_b1, "shard_1", "shard_2", "", EAST_BOX, "p1")
	_coord.coordinator_tick()
	var refused_mail: Array = _b1.poll(str(_coord.shard_topic("shard_1")))
	_ok(refused_mail.size() == 1 and str(refused_mail[0].get("kind", "")) == SeamBand.MSG_REFUSED,
		"S5 a zero read budget answers with a REFUSAL, not a band")
	_ok(str(refused_mail[0].get("reason", "")) == SeamBand.REFUSE_BUDGET,
		"S5 the refusal is by name: read_budget_spent")
	reader.apply(refused_mail[0])
	_ok(int(reader.refusals) == refused_before + 1, "S5 the SEAT counts the refusal")
	_ok(int(_coord.get_coordinator_stats().get("band_refused", 0)) == coord_refused_before + 1,
		"S5 the COORDINATOR counts the refusal")
	_ok(reader.borrowed_rows("p1").is_empty(),
		"S6 the refusal DROPS the band the seat held (a stale band would fake a read)")
	_coord._coord_read_budget_us = saved_cap

	# --- S7: the production caller ------------------------------------------
	if _tick != null and _tick.has_method("_seam_merge"):
		_tick._seam_reader = reader
		_tick._seam_partner = "shard_2"
		# Give the tick's peer a band of its own (a full borrow for "p_tick").
		_tree2.insert("world/entities/east_0", {"position_x": 10.0, "position_z": 5.0, "v": 3}, null)
		reader.request(_b1, "shard_1", "shard_2", "", EAST_BOX, "p_tick")
		_coord.coordinator_tick()
		var to_owner3: Array = _b2.poll(str(_coord.shard_topic("shard_2")))
		owner.serve(_b2, to_owner3[0], _tree2, CHUNK, "shard_2")
		_coord.coordinator_tick()
		var back3: Array = _b1.poll(str(_coord.shard_topic("shard_1")))
		reader.apply(back3[0])
		var result: Dictionary = {}
		_tick._seam_merge("p_tick", EAST_BOX, result)
		var merged: int = 0
		for key in result.keys():
			merged += (result[key] as Array).size()
		_ok(merged > 0, "S7 TickService._seam_merge puts the borrowed band into the client's AOI")
		_ok(result.has("0_0"), "S7 the borrowed rows land under their OWN chunk key")
		var empty_result: Dictionary = {}
		_tick._seam_merge("p_tick", [-4, -2, 0, 2], empty_result)
		_ok(empty_result.is_empty(),
			"S7 a box that does not cross the seam merges NOTHING (the control)")
		_tick._seam_reader = null
		_tick._seam_partner = ""
	else:
		_ok(false, "S7 TickService has no _seam_merge (the production caller is missing)")

	# --- S8: a seam is a PAIR ----------------------------------------------
	_coord.register_shard("shard_3", {"name": "shard_3"})
	_ok(_coord.seam_partner("shard_1") == "",
		"S8 with a third shard there is no single partner (a fleet needs routing)")
