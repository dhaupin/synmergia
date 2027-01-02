## test_seam_band.gd - THE SEAM READ RECEIPT (T0G33P-SYN-8ZKNJ, box list by
## T0G3AM-SYN-C347A).
##
## A client standing on a shard boundary has an AOI box that spans chunks the
## seat shard does not own, and `TickService._compute_aoi_diff` boxes only the
## LOCAL tree -- so the foreign chunks return nothing. The seam read (SeamBand)
## closes it: the seat asks the coordinator, the coordinator forwards to the
## shard that OWNS the chunks, and the owner answers with the rows in the
## four-slot shape the wire already carries.
##
## The legs pin the whole law in ONE process, with three real bus identities on
## the memory bus (the coordinator, shard_1 and shard_2):
##   S1 the seam law: which half of an AOI box is foreign, and that a box that
##      does not cross the seam borrows NOTHING;
##   B7 the box list: an entry is [client_id, box], a bare box reads the same,
##      and the UNION is what the owner is asked for;
##   B1 ONE message per pair per tick carries EVERY crossing client's box;
##   B2 the owner answers ONE band for the UNION and the seat SPLITS it per
##      client box (a per-box answer would re-send the shared rows);
##   B3 a DELTA merges into the held band by path (a tombstone leaves it) --
##      replacing on a delta made the band vanish on the first unchanged tick;
##   B4 the CONTROL: one request PER CLIENT in a tick steals the same baseline,
##      so only the first client gets a full band -- the defect the batch removes;
##   B5 the fails-first door: a ZERO read budget refuses BY NAME
##      (read_budget_spent), the seat holds NO foreign rows, and BOTH sides
##      count it;
##   B6 the production caller: TickService collects three crossing clients into
##      ONE box list, sends ONE request for it, and puts each client's OWN rows
##      into its AOI result;
##   S8 the pair law: a seam has exactly one partner; a fleet has none.
##
## Run: cd game && godot --headless --path . --script res://tests/test_seam_band.gd
extends SceneTree

const MemoryShardBusScript := preload("res://core/mesh/memory_shard_bus.gd")
const T3Script := preload("res://core/frame/kv/t3.gd")

const CHUNK: int = 100
const SEAM_X: float = 0.0
## Three boundary clients standing at different x, so their boxes DIFFER and the
## union is strictly bigger than any one of them.
const CLIENT_A: Array = [0, 2, 0, 2]
const CLIENT_B: Array = [0, 3, 0, 2]
const CLIENT_C: Array = [0, 1, 0, 2]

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


func _straddle_box(client_x: float) -> Array:
	var min_cx: int = int(floor((client_x - 250.0) / float(CHUNK)))
	var max_cx: int = int(floor((client_x + 250.0) / float(CHUNK)))
	return [min_cx, max_cx, 0, 2]


func _count(result: Dictionary) -> int:
	var n: int = 0
	for key in result.keys():
		n += (result[key] as Array).size()
	return n


func _drain(topic: String) -> void:
	while not _b1.poll(topic).is_empty():
		pass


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

	# --- B7: the box list reads one way --------------------------------------
	_ok(SeamBand.box_of(["p1", [0, 2, 0, 2]]) == [0, 2, 0, 2],
		"B7 an entry is [client_id, box]")
	_ok(SeamBand.box_of([0, 2, 0, 2]) == [0, 2, 0, 2], "B7 a bare box reads the same")
	_ok(SeamBand.client_of(["p1", [0, 2, 0, 2]]) == "p1", "B7 the client id is the entry's")
	_ok(SeamBand.client_of([0, 2, 0, 2]) == "", "B7 a bare box names no client")
	_ok(SeamBand.box_of(["bad", 7]).is_empty(), "B7 an entry with no box carries none")
	var many: Array = [["a", CLIENT_A], ["b", CLIENT_B], ["c", CLIENT_C]]
	_ok(SeamBand.union_boxes(many) == [0, 3, 0, 2],
		"B7 the UNION spans every client's box (0..3, not any one of them)")
	_ok(SeamBand.union_boxes([["a", [5, 6, 0, 0]], ["b", [2, 3, 4, 6]]]) == [2, 6, 0, 6],
		"B7 the union takes the min/max of both axes")
	_ok(SeamBand.union_boxes([]).is_empty(), "B7 an empty list has no union")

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

	# --- B1: ONE message carries THREE clients -------------------------------
	var fwd_before: int = int(_coord.get_coordinator_stats().get("band_forwarded", 0))
	var boxes_before: int = int(_coord.get_coordinator_stats().get("band_boxes", 0))
	var ask_many: Dictionary = reader.request(_b1, "shard_1", "shard_2", "", many, "shard_2")
	_ok(bool(ask_many.get("ok", false)) and int(ask_many.get("boxes", 0)) == 3,
		"B1 the seat asks for ALL THREE clients in ONE request")
	_ok(ask_many.get("chunk_box", []) == [0, 3, 0, 2], "B1 ... carrying the union box")
	_ok(int(reader.requests) == 1, "B1 one message, not three")
	_ok(int(reader.boxes_carried) == 3, "B1 the receipt counts the three client boxes")
	_coord.coordinator_tick()
	var to_owner: Array = _b2.poll(str(_coord.shard_topic("shard_2")))
	_ok(to_owner.size() == 1 and str(to_owner[0].get("kind", "")) == SeamBand.MSG_REQUEST,
		"B1 the coordinator FORWARDS one request to the owner")
	_ok((to_owner[0].get("boxes", []) as Array).size() == 3,
		"B1 ... and the box list reaches the owner")
	var st1: Dictionary = _coord.get_coordinator_stats()
	_ok(int(st1.get("band_forwarded", 0)) == fwd_before + 1,
		"B1 the tick paid for ONE forwarded request")
	_ok(int(st1.get("band_boxes", 0)) == boxes_before + 3
		and int(st1.get("band_boxes_max", 0)) == 3,
		"B1 ... which carried THREE client boxes (the ratio this hop raises)")

	# --- B2: ONE band for the UNION, split per client ------------------------
	var served: Dictionary = owner.serve(_b2, to_owner[0], _tree2, CHUNK, "shard_2")
	_ok(int(served.get("rows", -1)) == 4, "B2 the owner answers ONE band for the union (4 rows)")
	_ok(int(served.get("boxes", 0)) == 3, "B2 ... for the three clients it was asked about")
	_ok(int(served.get("bytes_per_box", 0)) > int(served.get("bytes", 0)),
		"B2 a per-box answer would re-send the shared rows (more bytes than the union)")
	_ok(not bool(served.get("delta", true)), "B2 the first borrow is a FULL band")
	var reply_rows: Array = SeamBand.decode_rows(served.get("envelope", {}).get("diff", [])).get("rows", [])
	_ok(reply_rows.size() == 4, "B2 the union band decodes to 4 rows through the wire codec")
	var union_paths: Array = _paths(reply_rows)
	_ok("world/entities/east_0" in union_paths and "world/entities/east_3" in union_paths,
		"B2 the union carries every client's rows")
	_ok(not ("world/entities/west_0" in union_paths), "B2 ... and no row from the other side")
	var shape_ok: bool = true
	for row in reply_rows:
		if not (row is Array) or (row as Array).size() != 4 or not ((row as Array)[3] is PackedByteArray):
			shape_ok = false
	_ok(shape_ok, "B2 every row keeps the four-slot wire shape (path, old, new, bytes)")
	_coord.coordinator_tick()
	var back: Array = _b1.poll(str(_coord.shard_topic("shard_1")))
	_ok(back.size() == 1, "B2 the coordinator forwards the ONE answer back to the seat")
	reader.apply(back[0])
	_ok(reader.held_count("shard_2") == 4, "B2 the seat holds the union band")
	_ok(reader.rows_for_box("shard_2", CLIENT_A, CHUNK).size() == 3,
		"B2 client A's box splits to ITS 3 rows")
	_ok(reader.rows_for_box("shard_2", CLIENT_B, CHUNK).size() == 4,
		"B2 client B's wider box splits to 4")
	_ok(reader.rows_for_box("shard_2", CLIENT_C, CHUNK).size() == 2,
		"B2 client C's narrow box splits to 2")
	_ok(_paths(reader.rows_for_box("shard_2", CLIENT_C, CHUNK)) == ["world/entities/east_0", "world/entities/east_1"],
		"B2 ... and they are C's own chunks, not A's")
	var st2: Dictionary = _coord.get_coordinator_stats()
	_ok(int(st2.get("band_replies", 0)) == 1 and int(st2.get("band_rows", 0)) == 4,
		"B2 the tick counts ONE answer carrying the union's 4 rows")

	# --- B3: a DELTA merges into the held band -------------------------------
	_tree2.insert("world/entities/east_1", {"position_x": 150.0, "position_z": 5.0, "v": 2}, null)
	var ask2: Dictionary = reader.request(_b1, "shard_1", "shard_2", "", many, "shard_2")
	_ok(bool(ask2.get("ok", false)), "B3 a refresh is allowed once the last answer landed")
	_coord.coordinator_tick()
	var to_owner2: Array = _b2.poll(str(_coord.shard_topic("shard_2")))
	var served2: Dictionary = owner.serve(_b2, to_owner2[0], _tree2, CHUNK, "shard_2")
	_ok(bool(served2.get("delta", false)), "B3 the second borrow is a DELTA")
	_ok(int(served2.get("rows", -1)) == 1, "B3 the delta carries the ONE changed row")
	_coord.coordinator_tick()
	var back2: Array = _b1.poll(str(_coord.shard_topic("shard_1")))
	reader.apply(back2[0])
	_ok(reader.held_count("shard_2") == 4,
		"B3 the delta MERGES: the seat still holds all 4 (replacing would leave 1)")
	_ok(int(reader.deltas_applied) == 1, "B3 the seat counts the delta")
	var changed: Array = reader.rows_for_box("shard_2", [1, 1, 0, 2], CHUNK)
	var changed_ok: bool = false
	for row in changed:
		if str((row as Array)[0]) == "world/entities/east_1":
			changed_ok = bytes_to_var(row[3]).get("v", 0) == 2
	_ok(changed_ok, "B3 ... and the changed row is the NEW one")
	_tree2.delete("world/entities/east_2")
	reader.request(_b1, "shard_1", "shard_2", "", many, "shard_2")
	_coord.coordinator_tick()
	var to_owner3: Array = _b2.poll(str(_coord.shard_topic("shard_2")))
	owner.serve(_b2, to_owner3[0], _tree2, CHUNK, "shard_2")
	_coord.coordinator_tick()
	var back3: Array = _b1.poll(str(_coord.shard_topic("shard_1")))
	reader.apply(back3[0])
	_ok(reader.held_count("shard_2") == 3,
		"B3 a TOMBSTONE in the delta removes its row (4 -> 3)")

	# --- B4: the CONTROL -- one request per client steals the baseline --------
	var ctrl_owner = SeamBand.Owner.new()
	var ctrl_tree = _build_owner_tree()
	var ctrl = SeamBand.Reader.new()
	ctrl.request(_b1, "shard_1", "shard_2", "", [["a", CLIENT_A]], "a")
	ctrl.request(_b1, "shard_1", "shard_2", "", [["b", CLIENT_B]], "b")
	_coord.coordinator_tick()
	var ctrl_mail: Array = _b2.poll(str(_coord.shard_topic("shard_2")))
	_ok(ctrl_mail.size() == 2, "B4 control: one request PER CLIENT costs two messages")
	ctrl_owner.serve(_b2, ctrl_mail[0], ctrl_tree, CHUNK, "shard_2")
	var second: Dictionary = ctrl_owner.serve(_b2, ctrl_mail[1], ctrl_tree, CHUNK, "shard_2")
	_ok(bool(second.get("delta", false)),
		"B4 control: the SECOND client is answered as a DELTA against the first's baseline")
	_ok(int(second.get("rows", -1)) == 0,
		"B4 control: ... so its band is EMPTY on an unchanged world (the defect)")
	_coord.coordinator_tick()
	var ctrl_back: Array = _b1.poll(str(_coord.shard_topic("shard_1")))
	_ok(ctrl_back.size() == 2, "B4 control: two answers come back, one per client")

	# --- B5: the fails-first door, with a box list ---------------------------
	_ok(reader.held_count("shard_2") > 0,
		"B5 setup: the seat holds a band before the budget goes to zero")
	_drain(str(_coord.shard_topic("shard_1")))
	var saved_cap: int = int(_coord._coord_read_budget_us)
	_coord._coord_read_budget_us = 0
	var refused_before: int = int(reader.refusals)
	var coord_refused_before: int = int(_coord.get_coordinator_stats().get("band_refused", 0))
	var dropped_before: int = int(reader.dropped)
	reader.request(_b1, "shard_1", "shard_2", "", many, "shard_2")
	_coord.coordinator_tick()
	var refused_mail: Array = _b1.poll(str(_coord.shard_topic("shard_1")))
	_ok(refused_mail.size() == 1 and str(refused_mail[0].get("kind", "")) == SeamBand.MSG_REFUSED,
		"B5 a zero read budget answers with a REFUSAL, not a band")
	_ok(str(refused_mail[0].get("reason", "")) == SeamBand.REFUSE_BUDGET,
		"B5 the refusal is by name: read_budget_spent")
	reader.apply(refused_mail[0])
	_ok(int(reader.refusals) == refused_before + 1, "B5 the SEAT counts the refusal")
	_ok(int(_coord.get_coordinator_stats().get("band_refused", 0)) == coord_refused_before + 1,
		"B5 the COORDINATOR counts the refusal")
	_ok(reader.held_count("shard_2") == 0,
		"B5 the refusal DROPS the band the seat held (a stale band would fake a read)")
	_ok(int(reader.dropped) == dropped_before + 3,
		"B5 ... and the rows it dropped are COUNTED (3), not silently forgotten")
	_coord._coord_read_budget_us = saved_cap

	# --- B6: the production caller -- ONE batch per tick ---------------------
	if _tick != null and _tick.has_method("_seam_merge") and _tick.has_method("_seam_pump"):
		var prod_owner = SeamBand.Owner.new()
		var prod_tree = _build_owner_tree()
		_tick._seam_reader = null
		_tick._seam_partner = ""
		_tick._seam_boxes.clear()
		# The shard's own bus is its identity (the production shape), so the pump's
		# request is published by shard_1, not by the coordinator.
		_coord._bus = _b1
		_drain(str(_coord.shard_topic("shard_1")))
		_tick._seam_pump()
		_ok(_tick._seam_reader != null and _tick._seam_partner == "shard_2",
			"B6 the pump builds the reader and resolves the partner")
		var batches_before: int = int(_tick.get_seam_stats().get("batches", 0))
		var fwd_before2: int = int(_coord.get_coordinator_stats().get("band_forwarded", 0))
		var res_a: Dictionary = {}
		var res_b: Dictionary = {}
		var res_c: Dictionary = {}
		_tick._seam_merge("p_a", _straddle_box(-2.0), res_a)
		_tick._seam_merge("p_b", _straddle_box(60.0), res_b)
		_tick._seam_merge("p_c", _straddle_box(-120.0), res_c)
		_ok(_tick._seam_boxes.size() == 3, "B6 three crossing clients land in ONE box list")
		_ok(int(_tick._seam_reader.requests) == 0,
			"B6 the AOI pass sends NO message (the request is the pump's job)")
		_coord._bus = _cbus
		_coord.coordinator_tick()
		_ok(_b2.poll(str(_coord.shard_topic("shard_2"))).is_empty(),
			"B6 ... three merges, still no message on the wire")
		_coord._bus = _b1
		_tick._seam_pump()
		_coord._bus = _cbus
		_coord.coordinator_tick()
		var prod_mail: Array = _b2.poll(str(_coord.shard_topic("shard_2")))
		_ok(prod_mail.size() == 1, "B6 the pump sends ONE request for all three clients")
		_ok((prod_mail[0].get("boxes", []) as Array).size() == 3,
			"B6 ... carrying all three boxes")
		_ok(int(_tick.get_seam_stats().get("batches", 0)) == batches_before + 1,
			"B6 the tick counts ONE batch")
		_ok(int(_tick.get_seam_stats().get("boxes_sent", 0)) == 3,
			"B6 ... and the three boxes it carried")
		_ok(int(_coord.get_coordinator_stats().get("band_forwarded", 0)) == fwd_before2 + 1,
			"B6 the coordinator paid for ONE forwarded request, not three")
		prod_owner.serve(_b2, prod_mail[0], prod_tree, CHUNK, "shard_2")
		_coord.coordinator_tick()
		_coord._bus = _b1
		_tick._seam_pump()
		_coord._bus = _cbus
		_ok(int(_tick._seam_reader.replies) == 1,
			"B6 the answer reaches the seat in ONE message")
		_ok(_tick._seam_reader.held_count("shard_2") == 4,
			"B6 ... and the seat holds the union band the owner answered")
		var again_a: Dictionary = {}
		var again_b: Dictionary = {}
		var again_c: Dictionary = {}
		_tick._seam_merge("p_a", _straddle_box(-2.0), again_a)
		_tick._seam_merge("p_b", _straddle_box(60.0), again_b)
		_tick._seam_merge("p_c", _straddle_box(-120.0), again_c)
		_ok(_count(again_a) == 3, "B6 client A's AOI result carries ITS 3 rows")
		_ok(_count(again_b) == 4, "B6 client B's AOI result carries ITS 4 rows")
		_ok(_count(again_c) == 2, "B6 client C's AOI result carries ITS 2 rows")
		_ok(again_c.has("0_0") and not again_c.has("3_0"),
			"B6 ... under their OWN chunk keys, not the union's")
		var empty_result: Dictionary = {}
		_tick._seam_merge("p_d", [-4, -2, 0, 2], empty_result)
		_ok(empty_result.is_empty(),
			"B6 a box that does not cross the seam merges NOTHING (the control)")
		_tick._seam_reader = null
		_tick._seam_partner = ""
		_tick._seam_boxes.clear()
	else:
		_ok(false, "B6 TickService has no _seam_merge/_seam_pump (the production caller is missing)")

	# --- S8: a seam is a PAIR ------------------------------------------------
	_coord.register_shard("shard_3", {"name": "shard_3"})
	_ok(_coord.seam_partner("shard_1") == "",
		"S8 with a third shard there is no single partner (a fleet needs routing)")
