## test_net_aoi_scope.gd - per-peer AOI/diff scoped broadcast, pinned.
##
## Round 4 of the network scale work (T142-SYN-2MWMJ): one serialized snapshot
## broadcast to every peer each tick grows with the square of the client count.
## NetworkManager.broadcast_world_state_scoped sends each peer only the rows
## within aoi_radius of its view (plus every global row), and with delta=true
## only the rows that changed since that peer's previous tick, plus removal
## rows for rows that left its view.
##
## What this holds:
##   - scoped_visible_rows: radius cut, own/global rows kept, unknown view
##     gets every row, exact-radius boundary included, just-outside excluded,
##     Vector3 and [x, y, z] anchors both accepted, order preserved;
##   - scoped_delta_rows: first tick sends all, unchanged tick sends nothing,
##     changed row sends only itself, removed rows emit {"op":"del"}, row
##     without path always sent, inputs never mutated;
##   - real ENet wire receipt: near peer bytes > far peer bytes, scoped bytes
##     < full broadcast bytes, a second unchanged delta tick sends no packets,
##     a changed near row reaches only the near peers, is_full_sync bypasses
##     delta, and a peer disconnect prunes its baseline.
##
##   - time-budgeted slicing (T148-SYN-12RGA): a tiny budget visits one peer
##     per call, saves the cursor, covers all peers across calls with no lost
##     rows, skips unchanged peers on the next sliced pass, survives a peer
##     disconnect between slices, and a full call still reports every live
##     peer processed with no deferral.
##
## What it does NOT hold: real gameplay state-tree diffs -- the harness rows
## are the flat {"op","path","state"} snapshot shape the scale harness sends.
## Run: sh ./scripts/godot_test_runner.sh test_net_aoi_scope -j 1
extends SceneTree

const PORT: int = 18147
const SLICE_PORT: int = 18148
const RADIUS: float = 25.0

const StateTreeScript = preload("res://core/frame/kv/state_tree.gd")

var _pass: int = 0
var _fail: int = 0
var _nm
var _fw


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== NET AOI SCOPE ===")
	_nm = root.get_node_or_null("NetworkManager")
	_assert(_nm != null, "NetworkManager autoload present")
	if _nm == null:
		_finish()
		return
	_test_visibility()
	_test_spatial_index()
	_test_delta()
	_test_row_bytes()
	_test_wire_bytes()
	_test_wire_coverage()
	await _test_wire()
	await _test_sliced_wire()
	_finish()


## ---- pure visibility -------------------------------------------------------

func _row(path: String, x: float) -> Dictionary:
	return {"op": "set", "path": path, "state": {"p": [x, 0.0, 0.0], "hp": 100}}


func _fields_payload() -> Dictionary:
	return {
		"tick": 7,
		"root_hash": PackedByteArray(),
		"diff": [
			{"op": "set", "path": "world/host", "state": {"p": [0.0, 0.0, 40.0], "hp": 100}},
			_row("agent/p0", 0.0),
			_row("agent/p1", 10.0),
			_row("agent/p2", 20.0),
			_row("agent/p3", 30.0),
			_row("agent/p4", 40.0),
		],
		"lod_level": 0,
	}


func _field_anchors() -> Dictionary:
	return {
		"agent/p0": Vector3(0.0, 0.0, 0.0),
		"agent/p1": Vector3(10.0, 0.0, 0.0),
		"agent/p2": Vector3(20.0, 0.0, 0.0),
		"agent/p3": Vector3(30.0, 0.0, 0.0),
		"agent/p4": Vector3(40.0, 0.0, 0.0),
	}


func _paths(rows: Array) -> Array:
	var out: Array = []
	for r in rows:
		out.append(str((r as Dictionary).get("path", "")))
	return out


func _test_visibility() -> void:
	var payload: Dictionary = _fields_payload()
	var anchors: Dictionary = _field_anchors()
	var all_paths: Array = ["world/host", "agent/p0", "agent/p1", "agent/p2", "agent/p3", "agent/p4"]

	var near: Array = _nm.scoped_visible_rows(payload, Vector3(0.0, 0.0, 0.0), anchors, RADIUS)
	_assert(_paths(near) == ["world/host", "agent/p0", "agent/p1", "agent/p2"],
		"view (0,0,0) r=25 sees the global row and p0..p2, not p3/p4: %s" % str(_paths(near)))

	var mid: Array = _nm.scoped_visible_rows(payload, Vector3(12.0, 0.0, 0.0), anchors, 10.0)
	_assert(_paths(mid) == ["world/host", "agent/p1", "agent/p2"],
		"view (12,0,0) r=10 sees p1 (2 m) and p2 (8 m), not p0 (12 m): %s" % str(_paths(mid)))

	var edge_in: Array = _nm.scoped_visible_rows(payload, Vector3(15.0, 0.0, 0.0), anchors, 15.0)
	_assert(_paths(edge_in) == ["world/host", "agent/p0", "agent/p1", "agent/p2", "agent/p3"],
		"exact-radius boundary (15 m, r=15) is included: %s" % str(_paths(edge_in)))

	var edge_out: Array = _nm.scoped_visible_rows(payload, Vector3(15.0, 0.0, 0.0), anchors, 14.99)
	_assert(_paths(edge_out) == ["world/host", "agent/p1", "agent/p2"],
		"just outside the radius (15 m, r=14.99) is excluded: %s" % str(_paths(edge_out)))

	var zero_r: Array = _nm.scoped_visible_rows(payload, Vector3(0.0, 0.0, 0.0), anchors, 0.0)
	_assert(_paths(zero_r) == all_paths, "radius 0 sends every row (%d)" % zero_r.size())
	var neg_r: Array = _nm.scoped_visible_rows(payload, Vector3(0.0, 0.0, 0.0), anchors, -3.0)
	_assert(_paths(neg_r) == all_paths, "negative radius sends every row (%d)" % neg_r.size())

	var null_view: Array = _nm.scoped_visible_rows(payload, null, anchors, RADIUS)
	_assert(_paths(null_view) == all_paths, "a peer with no view gets every row (%d)" % null_view.size())

	var arr_view: Array = _nm.scoped_visible_rows(payload, [0.0, 0.0, 0.0], anchors, RADIUS)
	_assert(_paths(arr_view) == _paths(near), "[x, y, z] view equals the Vector3 view")

	var arr_anchors: Dictionary = _field_anchors()
	arr_anchors["agent/p1"] = [10.0, 0.0, 0.0]
	arr_anchors["agent/p2"] = [20.0, 0.0, 0.0]
	var arr_anchor_rows: Array = _nm.scoped_visible_rows(payload, Vector3(0.0, 0.0, 0.0), arr_anchors, RADIUS)
	_assert(_paths(arr_anchor_rows) == _paths(near), "[x, y, z] row anchor equals the Vector3 anchor")

	# Rows without a path, and anchored rows missing from the anchor map, are
	# global; order stays the payload order.
	var mixed: Dictionary = {
		"tick": 1, "root_hash": PackedByteArray(), "diff": [
			{"op": "set", "state": {"anonymous": true}},
			_row("agent/far", 500.0),
			_row("agent/unanchored", 900.0),
			_row("agent/me", 1.0),
		], "lod_level": 0,
	}
	var mixed_anchors: Dictionary = {"agent/far": Vector3(500.0, 0.0, 0.0), "agent/me": Vector3(0.0, 0.0, 0.0)}
	var mixed_seen: Array = _nm.scoped_visible_rows(mixed, Vector3(0.0, 0.0, 0.0), mixed_anchors, RADIUS)
	_assert(mixed_seen.size() == 3 and str((mixed_seen[0] as Dictionary).get("path", "")) == ""
			and str((mixed_seen[1] as Dictionary).get("path", "")) == "agent/unanchored"
			and str((mixed_seen[2] as Dictionary).get("path", "")) == "agent/me",
		"pathless and unanchored rows are global and original order is kept")


## ---- spatial index equivalence (T147-SYN-FJ4ZX) ----------------------------

func _test_spatial_index() -> void:
	# 300-seat grid (18x18, 12 m apart) with global/pathless/unanchored rows
	# mixed in: the spatial index must return the exact same rows in the same
	# order as the brute-force scoped_visible_rows at every view and radius.
	var rows: Array = []
	var anchors: Dictionary = {}
	rows.append({"op": "set", "path": "world/host", "state": {"p": [0.0, 0.0, 0.0], "hp": 100}})
	for i in range(300):
		var col: int = i % 18
		var row_i: int = int(i / 18)
		var x: float = float(col) * 12.0
		var z: float = float(row_i) * 12.0
		var path: String = "agent/p%d" % i
		rows.append({"op": "set", "path": path, "state": {"p": [x, 0.0, z], "hp": 100}})
		anchors[path] = Vector3(x, 0.0, z)
		if i == 150:
			rows.append({"op": "set", "state": {"anonymous": true}})
			rows.append({"op": "set", "path": "agent/no_anchor", "state": {"hp": 1}})
	var payload: Dictionary = {"tick": 1, "root_hash": PackedByteArray(), "diff": rows, "lod_level": 0}
	var views: Array = [Vector3(0.0, 0.0, 0.0), Vector3(150.0, 0.0, 150.0),
		Vector3(96.0, 0.0, 108.0), Vector3(-20.0, 0.0, 300.0), null]
	for radius in [RADIUS, 10.0, 1.0]:
		var index: Dictionary = _nm._build_scoped_row_index(rows, anchors, radius)
		for view in views:
			var fast: Array = _nm._scoped_visible_indexed(index, view, radius)
			var slow: Array = _nm.scoped_visible_rows(payload, view, anchors, radius)
			_assert(_paths(fast) == _paths(slow),
				"spatial visibility equals brute force at radius %s view %s (%d rows)" % [
					str(radius), str(view), fast.size()])


## ---- pure delta ------------------------------------------------------------

func _test_delta() -> void:
	var visible: Array = [
		{"op": "set", "path": "world/host", "state": {"hp": 100}},
		_row("agent/a", 0.0),
		_row("agent/b", 5.0),
		_row("agent/c", 10.0),
	]
	var first: Dictionary = _nm.scoped_delta_rows({}, visible)
	_assert((first["diff"] as Array).size() == 4, "empty baseline sends all 4 visible rows")
	_assert((first["baseline"] as Dictionary).size() == 4,
		"baseline stores the 4 path-bearing rows (%d)" % (first["baseline"] as Dictionary).size())

	var second: Dictionary = _nm.scoped_delta_rows(first["baseline"], visible)
	_assert((second["diff"] as Array).is_empty(), "unchanged tick sends zero rows")
	_assert(second["baseline"] == first["baseline"], "unchanged tick keeps the baseline")

	# One changed row -> exactly that row.
	var changed: Array = visible.duplicate(true)
	changed[2]["state"]["hp"] = 41
	var third: Dictionary = _nm.scoped_delta_rows(second["baseline"], changed)
	var third_paths: Array = _paths(third["diff"])
	_assert(third_paths == ["agent/b"], "one changed row sends only that row: %s" % str(third_paths))

	# A row that left the view -> one del row, sorted.
	var shrunk: Array = [visible[0], visible[1], visible[3]]
	var fourth: Dictionary = _nm.scoped_delta_rows(third["baseline"], shrunk)
	var del_rows: Array = []
	for r in fourth["diff"]:
		if (r as Dictionary).get("op", "") == "del":
			del_rows.append(r)
	_assert(del_rows.size() == 1 and del_rows[0] == {"op": "del", "path": "agent/b"},
		"a row leaving view emits {op:del, path:agent/b}: %s" % str(del_rows))
	_assert(not (fourth["baseline"] as Dictionary).has("agent/b"),
		"the removed row is dropped from the baseline")

	# A new row enters view.
	var grown: Array = shrunk.duplicate()
	grown.append(_row("agent/d", 20.0))
	var fifth: Dictionary = _nm.scoped_delta_rows(fourth["baseline"], grown)
	_assert(_paths(fifth["diff"]) == ["agent/d"], "a new row is sent: %s" % str(_paths(fifth["diff"])))

	# Two removals sort deterministically.
	var sorted_prev: Dictionary = {"agent/z": "{}", "agent/a": "{}"}
	var sorted_step: Dictionary = _nm.scoped_delta_rows(sorted_prev, [])
	_assert(sorted_step["diff"] == [{"op": "del", "path": "agent/a"}, {"op": "del", "path": "agent/z"}],
		"multiple removals are emitted sorted by path: %s" % str(sorted_step["diff"]))

	# Rows without a path are always sent and never stored.
	var pathless: Array = visible.duplicate()
	pathless.append({"op": "set", "state": {"anonymous": 1}})
	var pathless_a: Dictionary = _nm.scoped_delta_rows({}, pathless)
	var pathless_b: Dictionary = _nm.scoped_delta_rows(pathless_a["baseline"], pathless)
	_assert((pathless_a["diff"] as Array).size() == 5 and (pathless_b["diff"] as Array).size() == 1,
		"a pathless row is sent every tick (first %d, second %d)" % [
			(pathless_a["diff"] as Array).size(), (pathless_b["diff"] as Array).size()])
	_assert((pathless_b["baseline"] as Dictionary).size() == 4,
		"a pathless row is not stored in the baseline (%d)" % (pathless_b["baseline"] as Dictionary).size())

	# Inputs are not mutated (the pure call above used copies; pin it directly).
	var keep_visible: Array = [visible[0], _row("agent/x", 1.0)]
	var keep_visible_before: String = JSON.stringify(keep_visible)
	var keep_prev: Dictionary = {"agent/old": "{}"}
	var keep_prev_before: String = JSON.stringify(keep_prev)
	_nm.scoped_delta_rows(keep_prev, keep_visible)
	_assert(JSON.stringify(keep_visible) == keep_visible_before
			and JSON.stringify(keep_prev) == keep_prev_before,
		"scoped_delta_rows never mutates its inputs")



## ---- the wire cost of one row ---------------------------------------------
##
## The tick pays per ROW per PEER, so a row's bytes are the unit the whole AOI
## budget is built from: the 100-peer flat broadcast measured 936,343 B/tick
## for 10,069 rows = 93 B/row (T0G2W3-SYN-SES4E). Pin the shape so it cannot
## grow silently, with a fatter row as the negative control.
func _test_row_bytes() -> void:
	var row: Dictionary = _row("agent/peer_7", 73.25)
	var per_row: int = JSON.stringify(row).length()
	_assert(per_row <= 100,
		"a wire row costs under 100 bytes (measured %d B: 936 KB/tick at 100 peers)" % per_row)
	var fat: Dictionary = row.duplicate(true)
	fat["state"]["padding"] = "x".repeat(64)
	_assert(JSON.stringify(fat).length() > 100,
		"a fatter row exceeds the ceiling (negative control: %d B)" % JSON.stringify(fat).length())

## ---- the tick's wire form: bytes, not decimal numbers ----------------------

## The production tick rows are [path, old_hash, new_hash, value_bytes] and the
## wire is JSON, which types a byte as a decimal NUMBER: 32 bytes cost ~120
## chars, the value blob ~3.5 chars per byte. The wire form carries them as
## base64 (4 chars per 3 bytes) and the client decodes them back. Without that
## decode T3.apply_diff refused the JSON number arrays, so a diff that crossed
## the wire never moved the client's tree -- the first leg below is that defect.
func _test_wire_bytes() -> void:
	var paths: Array = []
	var server = StateTreeScript.new()
	var client = StateTreeScript.new()
	for i in range(4):
		var p: String = "world/entity:%d" % (1000 + i)
		paths.append(p)
		server.insert_state(p, "e%d" % i, "entity", {"hp": 10 + i, "pos": [float(i), 0.0, 0.0]})
		client.insert_state(p, "e%d" % i, "entity", {"hp": 10 + i, "pos": [float(i), 0.0, 0.0]})
	var root_a: PackedByteArray = server.root_hash()
	var client_root: PackedByteArray = client.root_hash()
	_assert(root_a == client_root, "the client starts on the server's root")
	for p in paths:
		server.update_state(p, "e", "entity", {"hp": 99, "pos": [9.0, 9.0, 9.0]})
	var root_b: PackedByteArray = server.root_hash()
	var rows: Array = server.diff_states(root_a, root_b)
	_assert(rows.size() == 4, "the tick produced one row per changed entity (%d)" % rows.size())
	var payload: Dictionary = {"tick": 1, "root_hash": root_b, "diff": rows, "lod_level": 0}
	var plain_bytes: int = JSON.stringify(payload).to_utf8_buffer().size()
	var wire_text: String = JSON.stringify(_nm.encode_wire_payload(payload))
	var wire_bytes: int = wire_text.to_utf8_buffer().size()
	print("WIRE BYTES plain=%d encoded=%d (%d%% of plain)" % [plain_bytes, wire_bytes, (wire_bytes * 100) / plain_bytes])
	_assert(wire_bytes * 100 / plain_bytes <= 60,
		"a tick's bytes cost under 60%% of the decimal-number form (measured %d B vs %d B)" % [wire_bytes, plain_bytes])
	# The receiver gets TEXT, so decode from the parsed form exactly as a client does.
	var received: Dictionary = JSON.parse_string(wire_text)
	_nm._client_state_tree = client
	_nm._client_root_hash = client_root
	_nm._process_reassembled_world_state(received)
	_assert(_nm._client_root_hash == root_b,
		"the client leg applies a wire diff (root matches the server's)")
	# A row whose bytes will not decode is REFUSED, never applied.
	var corrupt: Dictionary = JSON.parse_string(wire_text)
	corrupt["diff"][0][3] = "not-base64!!"
	var before_refusals: int = _nm.wire_rows_refused()
	_nm._client_state_tree = client
	_nm._client_root_hash = client_root
	_nm._process_reassembled_world_state(corrupt)
	_assert(_nm.wire_rows_refused() == before_refusals + 1,
		"a corrupt row is refused by name (negative control)")
	print("WIRE REFUSAL refused_total=%d refused_by_this_payload=%d rows_offered=%d" % [
		_nm.wire_rows_refused(), _nm.wire_rows_refused() - before_refusals,
		(corrupt["diff"] as Array).size()])
	_assert(_nm._client_root_hash != root_b,
		"a refused row is never applied (the root cannot reach the server's)")
	# An old sender's JSON number array still lands.
	var legacy: Dictionary = _nm.wire_to_bytes([1, 2, 3])
	_assert(bool(legacy["ok"]) and (legacy["bytes"] as PackedByteArray).size() == 3,
		"the legacy decimal-number form still decodes")
	_nm._client_state_tree = null
	_nm._client_root_hash = PackedByteArray()


## Every byte field a tick carries is in WIRE FORM after encode and back as
## bytes after decode -- the "100% of the bytes" leg. The denominator is counted
## off the payload itself, so a NEW byte field added to the tick without the
## codec fails here instead of silently costing ~3.5 chars per byte on the wire.
func _test_wire_coverage() -> void:
	var server = StateTreeScript.new()
	var client = StateTreeScript.new()
	var paths: Array = []
	for i in range(4):
		var p: String = "world/entity:%d" % (2000 + i)
		paths.append(p)
		server.insert_state(p, "e%d" % i, "entity", {"hp": 20 + i})
		client.insert_state(p, "e%d" % i, "entity", {"hp": 20 + i})
	var root_a: PackedByteArray = server.root_hash()
	for p in paths:
		server.update_state(p, "e", "entity", {"hp": 77})
	var root_b: PackedByteArray = server.root_hash()
	var rows: Array = server.diff_states(root_a, root_b)
	var payload: Dictionary = {"tick": 2, "root_hash": root_b, "diff": rows, "lod_level": 0}
	var plain_fields: int = _count_byte_arrays(payload)
	var wire: Dictionary = _nm.encode_wire_payload(payload)
	var wire_fields: int = _count_byte_arrays(wire)
	print("WIRE COVERAGE rows=%d plain_byte_fields=%d encoded_byte_arrays=%d" % [
		rows.size(), plain_fields, wire_fields])
	_assert(plain_fields == 1 + 3 * rows.size(),
		"a tick carries one root hash plus three byte slots per row (%d)" % plain_fields)
	_assert(wire_fields == 0,
		"no byte field survives the wire form (found %d)" % wire_fields)
	var received: Dictionary = JSON.parse_string(JSON.stringify(wire))
	var decoded: Dictionary = _nm.decode_wire_payload(received)
	_assert(_count_byte_arrays(decoded) == plain_fields,
		"every byte field is back as bytes after the client decode")
	_assert(decoded["root_hash"] == root_b, "the decoded root hash is the server's")
	var identity_ok: bool = true
	for i in range(rows.size()):
		var sent: Array = rows[i]
		var got: Array = (decoded["diff"] as Array)[i]
		if got[0] != sent[0] or got[1] != sent[1] or got[2] != sent[2] or got[3] != sent[3]:
			identity_ok = false
	_assert(identity_ok, "every decoded row is byte-identical to the row the server sent")


## Counts byte arrays anywhere inside a payload (dictionary values, array
## entries, recursively): the denominator of the coverage leg.
func _count_byte_arrays(value: Variant) -> int:
	if value is PackedByteArray:
		return 1
	if value is Array:
		var n: int = 0
		for v in value:
			n += _count_byte_arrays(v)
		return n
	if value is Dictionary:
		var n: int = 0
		for k in (value as Dictionary).keys():
			n += _count_byte_arrays(value[k])
		return n
	return 0


## ---- real ENet wire receipt ------------------------------------------------

func _drain(peers: Array, min_frames: int = 12) -> Array:
	var totals: Array = []
	for _p in peers:
		totals.append(0)
	var quiet: int = 0
	for frame in range(90):
		await process_frame
		var any: bool = false
		for i in range(peers.size()):
			var p: ENetMultiplayerPeer = peers[i]
			p.poll()
			while p.get_available_packet_count() > 0:
				var pkt: PackedByteArray = p.get_packet()
				totals[i] = int(totals[i]) + pkt.size()
				any = true
		if any:
			quiet = 0
		else:
			quiet += 1
		if frame >= min_frames and quiet >= 10:
			break
	return totals


func _sum(values: Array) -> int:
	var n: int = 0
	for v in values:
		n += int(v)
	return n


func _find_min_index(values: Array) -> int:
	var best: int = 0
	for i in range(1, values.size()):
		if int(values[i]) < int(values[best]):
			best = i
	return best


func _test_wire() -> void:
	if not _nm.start_server(PORT):
		_assert(false, "NetworkManager.start_server(%d) for the AOI wire receipt" % PORT)
		return
	_fw = root.get_node_or_null("AppFirewall")
	var prior_cap: int = int(_fw._max_connections_per_ip) if _fw != null else -1
	if _fw != null:
		_fw.configure(-1, -1, 30)

	var peers: Array = []
	for i in range(3):
		var p := ENetMultiplayerPeer.new()
		if p.create_client("127.0.0.1", PORT) == OK:
			peers.append(p)
	_assert(peers.size() == 3, "all 3 probe clients opened (%d)" % peers.size())

	var frames: int = 0
	while frames < 900 and _nm.connected_peers.size() < 3:
		await process_frame
		for p in peers:
			(p as ENetMultiplayerPeer).poll()
		frames += 1
	_assert(_nm.connected_peers.size() == 3,
		"server admitted all 3 probe clients (%d in %d frames)" % [_nm.connected_peers.size(), frames])
	if _nm.connected_peers.size() != 3:
		_cleanup_wire(peers, prior_cap)
		return

	var ids: Array = _nm.connected_peers.keys()
	ids.sort()
	var near_id: int = int(ids[0])
	var far_id: int = int(ids[1])
	var near2_id: int = int(ids[2])

	var rows: Array = [
		{"op": "set", "path": "world/host", "state": {"p": [0.0, 0.0, 40.0], "hp": 100}},
		_row("agent/near_a", 0.0),
		_row("agent/near_b", 5.0),
		_row("agent/near_c", 10.0),
		_row("agent/near_d", 15.0),
		_row("agent/mid", 40.0),
		_row("agent/far", 100.0),
	]
	var anchors: Dictionary = {
		"agent/near_a": Vector3(0.0, 0.0, 0.0),
		"agent/near_b": Vector3(5.0, 0.0, 0.0),
		"agent/near_c": Vector3(10.0, 0.0, 0.0),
		"agent/near_d": Vector3(15.0, 0.0, 0.0),
		"agent/mid": Vector3(40.0, 0.0, 0.0),
		"agent/far": Vector3(100.0, 0.0, 0.0),
	}
	var views: Dictionary = {
		near_id: Vector3(0.0, 0.0, 0.0),
		far_id: Vector3(100.0, 0.0, 0.0),
		near2_id: Vector3(0.0, 0.0, 0.0),
	}
	var payload: Dictionary = {"tick": 1, "root_hash": PackedByteArray(), "diff": rows, "lod_level": 0}

	# 1) Scoped, no delta: near peers see 5 rows (global + 4 near), far sees 2
	# (global + its own).
	var res_aoi: Dictionary = _nm.broadcast_world_state_scoped(payload, views, anchors, RADIUS, false)
	var recv_aoi: Array = await _drain(peers)
	# Identify the far socket by the byte count, not by socket order: the far
	# view gets 2 rows, each near view gets 5.
	var far_index: int = _find_min_index(recv_aoi)
	var near_index: int = 0 if far_index != 0 else 1
	var near_bytes: int = int(recv_aoi[near_index])
	var far_bytes: int = int(recv_aoi[far_index])
	_assert(res_aoi.get("mode", "") == "aoi" and int(res_aoi.get("peers", 0)) == 3
			and int(res_aoi.get("rows", 0)) == 12 and int(res_aoi.get("rows_full", 0)) == 7,
		"aoi-only stats: mode=%s peers=%s rows=%s rows_full=%s skipped=%s" % [
			str(res_aoi.get("mode")), str(res_aoi.get("peers")), str(res_aoi.get("rows")),
			str(res_aoi.get("rows_full")), str(res_aoi.get("skipped"))])
	_assert(res_aoi.get("skipped", -1) == 0, "aoi-only skips no peer")
	# The scoped door splices pre-encoded rows into one template serialization;
	# its byte total must equal JSON.stringify of each peer's own payload.
	var near_rows: Array = _nm.scoped_visible_rows(payload, Vector3(0.0, 0.0, 0.0), anchors, RADIUS)
	var far_rows: Array = _nm.scoped_visible_rows(payload, Vector3(100.0, 0.0, 0.0), anchors, RADIUS)
	var near_payload: Dictionary = payload.duplicate()
	near_payload["diff"] = near_rows
	var far_payload: Dictionary = payload.duplicate()
	far_payload["diff"] = far_rows
	var expected_bytes: int = _nm._serialize_payload(near_payload).size() * 2 + _nm._serialize_payload(far_payload).size()
	_assert(int(res_aoi.get("bytes", -1)) == expected_bytes,
		"scoped bytes equal the JSON serialization of each peer's own visible payload (%s == %d)" % [
			str(res_aoi.get("bytes")), expected_bytes])
	_assert(near_bytes > 0 and far_bytes > 0, "both near and far sockets received the scoped snapshot (%d / %d bytes)" % [
		near_bytes, far_bytes])
	_assert(far_bytes < near_bytes, "the far peer receives fewer bytes than a near peer (%d < %d)" % [
		far_bytes, near_bytes])
	_assert(_sum(recv_aoi) >= int(res_aoi.get("bytes", 0)) and int(res_aoi.get("bytes", 0)) > 0,
		"host bytes %d matches guest-wire bytes >= it (%d, ENet framing on top)" % [
			int(res_aoi.get("bytes", 0)), _sum(recv_aoi)])

	# 2) Full broadcast reference: every socket receives the same snapshot, and
	# a near scoped payload is smaller than it.
	var res_full: Dictionary = _nm.broadcast_world_state(payload)
	var recv_full: Array = await _drain(peers)
	_assert(int(res_full.get("peers", 0)) == 3, "full broadcast reaches the 3 probe clients")
	_assert(int(recv_full[0]) == int(recv_full[1]) and int(recv_full[1]) == int(recv_full[2]),
		"full broadcast sends identical bytes to every socket (%s)" % str(recv_full))
	_assert(near_bytes < int(recv_full[0]) and far_bytes < int(recv_full[0]),
		"scoped payloads are smaller than the full broadcast (%d/%d < %d)" % [
			near_bytes, far_bytes, int(recv_full[0])])
	_assert(_sum(recv_aoi) < _sum(recv_full),
		"scoped wire total is smaller than one full broadcast fan-out (%d < %d)" % [
			_sum(recv_aoi), _sum(recv_full)])

	# 3) Delta: first tick sends each peer its visible set; an unchanged second
	# tick sends nothing; a changed near row reaches only the near peers.
	var res_d1: Dictionary = _nm.broadcast_world_state_scoped(payload, views, anchors, RADIUS, true)
	var recv_d1: Array = await _drain(peers)
	_assert(res_d1.get("mode", "") == "aoi_delta" and int(res_d1.get("peers", 0)) == 3
			and int(res_d1.get("skipped", -1)) == 0 and int(res_d1.get("rows", 0)) == 12,
		"first delta tick sends every visible row (peers=%s rows=%s bytes=%s)" % [
			str(res_d1.get("peers")), str(res_d1.get("rows")), str(res_d1.get("bytes"))])
	_assert(int(recv_d1[far_index]) < int(recv_d1[near_index]),
		"first delta tick keeps the AOI split (far %d < near %d)" % [
			int(recv_d1[far_index]), int(recv_d1[near_index])])
	_assert(_nm._aoi_baselines.size() == 3, "delta keeps one baseline per peer (%d)" % _nm._aoi_baselines.size())

	var res_d2: Dictionary = _nm.broadcast_world_state_scoped(payload, views, anchors, RADIUS, true)
	var recv_d2: Array = await _drain(peers)
	_assert(int(res_d2.get("skipped", -1)) == 3 and int(res_d2.get("peers", 0)) == 0
			and int(res_d2.get("bytes", -1)) == 0,
		"unchanged delta tick skips all 3 peers and sends 0 bytes (skipped=%s bytes=%s)" % [
			str(res_d2.get("skipped")), str(res_d2.get("bytes"))])
	_assert(_sum(recv_d2) == 0, "unchanged delta tick delivers 0 wire bytes (%s)" % str(recv_d2))

	var changed_payload: Dictionary = payload.duplicate(true)
	changed_payload["tick"] = 2
	changed_payload["diff"][1]["state"]["hp"] = 41
	var res_d3: Dictionary = _nm.broadcast_world_state_scoped(changed_payload, views, anchors, RADIUS, true)
	var recv_d3: Array = await _drain(peers)
	_assert(int(res_d3.get("peers", 0)) == 2 and int(res_d3.get("skipped", -1)) == 1
			and int(res_d3.get("rows", 0)) == 2,
		"one changed near row is sent to the 2 near peers only (peers=%s skipped=%s rows=%s)" % [
			str(res_d3.get("peers")), str(res_d3.get("skipped")), str(res_d3.get("rows"))])
	_assert(int(recv_d3[far_index]) == 0 and int(recv_d3[near_index]) > 0,
		"the far socket receives nothing on the changed-row tick (far %d, near %d)" % [
			int(recv_d3[far_index]), int(recv_d3[near_index])])
	_assert(int(recv_d3[near_index]) < near_bytes,
		"the near delta packet is smaller than its first full visible set (%d < %d)" % [
			int(recv_d3[near_index]), near_bytes])
	_assert(_nm._aoi_baselines.has(far_id), "a skipped peer keeps its baseline")

	# 4) Disconnect prunes that peer's baseline (no broadcast in between).
	var far_peer: ENetMultiplayerPeer = peers[far_index]
	far_peer.close()
	var wait_frames: int = 0
	while wait_frames < 300 and _nm.connected_peers.size() > 2:
		await process_frame
		for i in range(peers.size()):
			if i != far_index:
				(peers[i] as ENetMultiplayerPeer).poll()
		wait_frames += 1
	_assert(_nm.connected_peers.size() == 2, "closing one socket leaves 2 peers (%d)" % _nm.connected_peers.size())
	_assert(_nm._aoi_baselines.size() == 2 and not _nm._aoi_baselines.has(far_id),
		"disconnect prunes the departed peer's baseline (size %d, far key present %s)" % [
			_nm._aoi_baselines.size(), str(_nm._aoi_baselines.has(far_id))])
	peers.remove_at(far_index)

	# 5) is_full_sync bypasses delta and clears baselines.
	var full_payload: Dictionary = payload.duplicate(true)
	full_payload["is_full_sync"] = true
	var res_fs: Dictionary = _nm.broadcast_world_state_scoped(full_payload, views, anchors, RADIUS, true)
	var recv_fs: Array = await _drain(peers)
	_assert(int(res_fs.get("peers", 0)) == 2 and int(res_fs.get("skipped", -1)) == 0
			and int(res_fs.get("rows", 0)) == 10,
		"is_full_sync sends the full visible set to both remaining peers (peers=%s skipped=%s rows=%s)" % [
			str(res_fs.get("peers")), str(res_fs.get("skipped")), str(res_fs.get("rows"))])
	_assert(_nm._aoi_baselines.is_empty(), "is_full_sync clears the delta baselines (%d)" % _nm._aoi_baselines.size())
	_assert(int(recv_fs[0]) > 0 and int(recv_fs[1]) > 0, "both remaining sockets received the full-sync rows")

	# 6) The caller's payload and rows were never mutated by scoped sends.
	_assert(int(payload["diff"].size()) == 7 and not payload.has("is_full_sync")
			and int(payload["diff"][1]["state"]["hp"]) == 100,
		"scoped broadcast never mutates the caller's payload or rows")

	await _cleanup_wire(peers, prior_cap)


## ---- time-budgeted slicing (T148-SYN-12RGA) -------------------------------

func _nonzero_count(values: Array) -> int:
	var n: int = 0
	for v in values:
		if int(v) > 0:
			n += 1
	return n


func _first_nonzero_index(values: Array) -> int:
	for i in range(values.size()):
		if int(values[i]) > 0:
			return i
	return -1


func _test_sliced_wire() -> void:
	if not _nm.start_server(SLICE_PORT):
		_assert(false, "NetworkManager.start_server(%d) for the sliced broadcast receipt" % SLICE_PORT)
		return
	var fw2 = root.get_node_or_null("AppFirewall")
	var prior_cap2: int = int(fw2._max_connections_per_ip) if fw2 != null else -1
	if fw2 != null:
		fw2.configure(-1, -1, 30)
	var peers: Array = []
	for i in range(3):
		var p := ENetMultiplayerPeer.new()
		if p.create_client("127.0.0.1", SLICE_PORT) == OK:
			peers.append(p)
	var frames: int = 0
	while frames < 900 and _nm.connected_peers.size() < 3:
		await process_frame
		for p in peers:
			(p as ENetMultiplayerPeer).poll()
		frames += 1
	_assert(peers.size() == 3 and _nm.connected_peers.size() == 3,
		"sliced probe: 3 clients admitted (%d connected / %d sockets)" % [_nm.connected_peers.size(), peers.size()])
	if _nm.connected_peers.size() != 3 or peers.size() != 3:
		await _cleanup_wire(peers, prior_cap2)
		return
	var ids: Array = _nm.connected_peers.keys()
	ids.sort()
	var near_id: int = int(ids[0])
	var far_id: int = int(ids[1])
	var near2_id: int = int(ids[2])
	var rows: Array = [
		{"op": "set", "path": "world/host", "state": {"p": [0.0, 0.0, 40.0], "hp": 100}},
		_row("agent/near_a", 0.0),
		_row("agent/near_b", 5.0),
		_row("agent/near_c", 10.0),
		_row("agent/near_d", 15.0),
		_row("agent/mid", 40.0),
		_row("agent/far", 100.0),
	]
	var anchors: Dictionary = {
		"agent/near_a": Vector3(0.0, 0.0, 0.0),
		"agent/near_b": Vector3(5.0, 0.0, 0.0),
		"agent/near_c": Vector3(10.0, 0.0, 0.0),
		"agent/near_d": Vector3(15.0, 0.0, 0.0),
		"agent/mid": Vector3(40.0, 0.0, 0.0),
		"agent/far": Vector3(100.0, 0.0, 0.0),
	}
	var views: Dictionary = {
		near_id: Vector3(0.0, 0.0, 0.0),
		far_id: Vector3(100.0, 0.0, 0.0),
		near2_id: Vector3(0.0, 0.0, 0.0),
	}
	var payload: Dictionary = {"tick": 1, "root_hash": PackedByteArray(), "diff": rows, "lod_level": 0}
	var state: Dictionary = {"cursor": 0, "done": true}
	var received: Array = [0, 0, 0]
	# 1us budget: one visited peer per call, 3 calls cover all 3 peers.
	var s1: Dictionary = _nm.broadcast_world_state_scoped(payload, views, anchors, RADIUS, true, 1, state)
	var r1: Array = await _drain(peers)
	var near_sock: int = _first_nonzero_index(r1)
	for i in range(3):
		received[i] = int(received[i]) + int(r1[i])
	_assert(int(s1.get("processed", -1)) == 1 and int(s1.get("deferred", -1)) == 2
			and s1.get("slice_done", true) == false and int(s1.get("cursor", 0)) == far_id,
		"slice 1 visits 1 peer, defers 2, cursor advances to peer %d (processed=%s deferred=%s done=%s cursor=%s)" % [
			far_id, str(s1.get("processed")), str(s1.get("deferred")), str(s1.get("slice_done")), str(s1.get("cursor"))])
	_assert(_nm._aoi_baselines.size() == 1 and _nm._aoi_baselines.has(near_id),
		"slice 1 updates only the visited peer's baseline (%d)" % _nm._aoi_baselines.size())
	_assert(_nonzero_count(r1) == 1, "slice 1 sends rows to exactly one socket (%s)" % str(r1))
	var s2: Dictionary = _nm.broadcast_world_state_scoped(payload, views, anchors, RADIUS, true, 1, state)
	var r2: Array = await _drain(peers)
	var far_sock: int = _first_nonzero_index(r2)
	for i in range(3):
		received[i] = int(received[i]) + int(r2[i])
	_assert(int(s2.get("processed", -1)) == 1 and int(s2.get("deferred", -1)) == 1
			and s2.get("slice_done", true) == false and int(s2.get("cursor", 0)) == near2_id,
		"slice 2 visits 1 peer, defers 1, cursor advances to peer %d" % near2_id)
	_assert(_nm._aoi_baselines.size() == 2 and _nm._aoi_baselines.has(far_id),
		"slice 2 adds the second peer's baseline (%d)" % _nm._aoi_baselines.size())
	_assert(_nonzero_count(r2) == 1, "slice 2 sends rows to exactly one socket (%s)" % str(r2))
	var s3: Dictionary = _nm.broadcast_world_state_scoped(payload, views, anchors, RADIUS, true, 1, state)
	var r3: Array = await _drain(peers)
	var near2_sock: int = _first_nonzero_index(r3)
	for i in range(3):
		received[i] = int(received[i]) + int(r3[i])
	_assert(int(s3.get("processed", -1)) == 1 and int(s3.get("deferred", -1)) == 0
			and s3.get("slice_done", true) == true and int(s3.get("cursor", 0)) == 0,
		"slice 3 finishes the pass: processed=1 deferred=0 done=true cursor=0")
	_assert(_nm._aoi_baselines.size() == 3 and _nm._aoi_baselines.has(near2_id),
		"slice 3 adds the last baseline, all 3 peers covered (%d)" % _nm._aoi_baselines.size())
	_assert(_nonzero_count(r3) == 1 and _nonzero_count(received) == 3
			and near_sock >= 0 and far_sock >= 0 and near2_sock >= 0
			and near_sock != far_sock and far_sock != near2_sock and near_sock != near2_sock,
		"every one of the 3 peers got its rows across the slices on distinct sockets (%s, sockets %d/%d/%d)" % [
			str(received), near_sock, far_sock, near2_sock])

	# Unchanged second sliced pass (3 calls): every peer is visited and skipped.
	var unchanged_ok: bool = true
	for k in range(3):
		var sk: Dictionary = _nm.broadcast_world_state_scoped(payload, views, anchors, RADIUS, true, 1, state)
		var rk: Array = await _drain(peers, 4)
		unchanged_ok = unchanged_ok and int(sk.get("processed", 0)) == 1 \
			and int(sk.get("skipped", 0)) == 1 and int(sk.get("peers", -1)) == 0 \
			and int(sk.get("bytes", -1)) == 0 and _sum(rk) == 0
	_assert(unchanged_ok and bool(state.get("done", false)) and int(state.get("cursor", -1)) == 0,
		"unchanged sliced pass visits all 3 peers, skips all, sends 0 bytes, state done (cursor=%s)" % str(state.get("cursor")))

	# Disconnect between slices: cursor pointed at far_id; after far leaves, the
	# next call resumes at near2_id (first live >= cursor) and does not wedge.
	var changed: Dictionary = payload.duplicate(true)
	changed["tick"] = 2
	changed["diff"][1]["state"]["hp"] = 41
	_nm._aoi_baselines.clear()
	state = {"cursor": 0, "done": true}
	var d1: Dictionary = _nm.broadcast_world_state_scoped(changed, views, anchors, RADIUS, true, 1, state)
	_assert(int(d1.get("processed", -1)) == 1 and int(d1.get("cursor", -1)) == far_id,
		"disconnect case: first slice leaves cursor on peer %d" % far_id)
	(peers[far_sock] as ENetMultiplayerPeer).close()
	var wait_frames: int = 0
	while wait_frames < 300 and _nm.connected_peers.size() > 2:
		await process_frame
		for i in range(peers.size()):
			if i != far_sock:
				(peers[i] as ENetMultiplayerPeer).poll()
		wait_frames += 1
	_assert(_nm.connected_peers.size() == 2 and not _nm.connected_peers.has(far_id),
		"disconnect case: far peer %d left (%d remaining)" % [far_id, _nm.connected_peers.size()])
	peers.remove_at(far_sock)
	var d2: Dictionary = _nm.broadcast_world_state_scoped(changed, views, anchors, RADIUS, true, 1, state)
	_assert(int(d2.get("processed", -1)) == 1 and int(d2.get("deferred", -1)) == 0
			and bool(d2.get("slice_done", false)) and int(d2.get("cursor", -1)) == 0,
		"cursor past a departed peer resumes at the next live peer and finishes (processed=%s done=%s cursor=%s)" % [
			str(d2.get("processed")), str(d2.get("slice_done")), str(d2.get("cursor"))])
	var d3: Dictionary = _nm.broadcast_world_state_scoped(changed, views, anchors, RADIUS, true, 1, state)
	_assert(int(d3.get("processed", -1)) == 1 and int(d3.get("deferred", -1)) == 1 \
			and int(d3.get("cursor", -1)) == near2_id and not bool(d3.get("slice_done", true)),
		"next slice wraps to the first remaining peer and defers the last (cursor=%s deferred=%s)" % [
			str(d3.get("cursor")), str(d3.get("deferred"))])
	var d4: Dictionary = _nm.broadcast_world_state_scoped(changed, views, anchors, RADIUS, true, 1, state)
	_assert(int(d4.get("processed", -1)) == 1 and int(d4.get("deferred", -1)) == 0 \
			and bool(d4.get("slice_done", false)) and int(d4.get("cursor", -1)) == 0,
		"final slice visits the last remaining peer and finishes the pass")
	var d_rest: Array = await _drain(peers)
	_assert(_sum(d_rest) > 0, "remaining sockets received state after the disconnect slice (%s)" % str(d_rest))

	# Full (non-sliced) call reports all live peers processed, 0 deferred.
	var full: Dictionary = _nm.broadcast_world_state_scoped(changed, views, anchors, RADIUS, true)
	_assert(int(full.get("processed", -1)) == 2 and int(full.get("deferred", -1)) == 0
			and bool(full.get("slice_done", false)) and int(full.get("cursor", -1)) == 0,
		"full call reports processed=2 deferred=0 done=true cursor=0")
	await _cleanup_wire(peers, prior_cap2)


func _cleanup_wire(peers: Array, prior_cap: int) -> void:
	for p in peers:
		if p != null:
			(p as ENetMultiplayerPeer).close()
	for i in range(180):
		await process_frame
		if _nm.connected_peers.is_empty():
			break
	_nm.stop_server()
	_assert(_nm._aoi_baselines.is_empty(), "stop_server clears the delta baselines")
	if _fw != null and prior_cap > 0:
		_fw.configure(-1, -1, prior_cap)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	print("=== NET AOI SCOPE: %d passed / %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
