## seam_shard.gd -- ONE SHARD PROCESS of the two-process seam read receipt
## (T0G33P-SYN-8ZKNJ).
##
## This is a REAL shard process on the REAL mesh: the TCP bus through the
## Python broker, a real registration on the coordinator, and its own T3 tree.
## Two of these plus one coordinator process is the whole receipt:
##
##   shard_1 (seat)  -- `--clients N` clients stand just west of the seam with a
##                      250 m AOI, so each box spans chunks -3..2 and HALF of it
##                      is shard_2's. In BATCH mode all N boxes ride ONE request
##                      per tick (the box list, T0G3AM-SYN-C347A); with
##                      `--per-client` the seat sends one request per client
##                      instead -- the OLD protocol, kept as the control that
##                      shows what the batch removes.
##   shard_2 (owner) -- holds rows east of the seam and answers a band request
##                      from its own tree (SeamBand.Owner): ONE band for the
##                      UNION of the box list, full the first time and a DELTA
##                      after that.
##
## Both halves are the SAME code the game runs (core/services/seam_band.gd);
## this file only stands a process up and writes the receipt.
##
## Args:
##   --shard=shard_1 --partner=shard_2 --role=seat|owner --hold=10
##   --rows=4 --clients=1 --per-client=0 --out=/path/receipt.json
##
## Prints:
##   SEAM SHARD READY shard=<id> role=<role> bus=<bus>
##   SEAM RESULT role=<role> shard=<id> clients=<n> crossing=<n>
##               clients_with_band=<n> boxes_carried=<n> rows_held=<n>
##               best_foreign=<n> rows_foreign=<n> requests=<n> replies=<n>
##               refusals=<n> last_refusal=<name> served=<n> rows_served=<n>
##               bytes_served=<n> bytes_per_box=<n> deltas=<n> fulls=<n>
extends SceneTree

const AOI_RADIUS_M: float = 250.0
const CHUNK_SIZE_M: int = 100
## The client stands just WEST of the seam, on the seat's side.
const CLIENT_X: float = -2.0
const CLIENT_Z: float = 5.0
## The batch's pair key: ONE band per pair, split per client box on the seat.
const PAIR_KEY: String = "shard_2"
const LOOP_MS: int = 20
const T3Script = preload("res://core/frame/kv/t3.gd")

var _coord
var _bus
var _shard_id: String = "shard_1"
var _partner: String = "shard_2"
var _role: String = "seat"
var _hold_sec: int = 10
var _rows: int = 4
var _clients: int = 1
var _per_client: bool = false
var _out_path: String = ""
var _crossing: int = 0

var _tree = null
var _reader = null
var _owner = null
var _topic: String = ""
var _best_foreign: int = 0
var _local_rows: int = 0
var _ticks: int = 0


func _initialize() -> void:
	await process_frame
	var args: Dictionary = _parse_args()
	_shard_id = str(args.get("shard", "shard_1"))
	_partner = str(args.get("partner", "shard_2"))
	_role = str(args.get("role", "seat"))
	_hold_sec = maxi(2, int(args.get("hold", "10")))
	_rows = maxi(1, int(args.get("rows", "4")))
	_clients = maxi(1, int(args.get("clients", "1")))
	_per_client = str(args.get("per-client", "0")) == "1"
	_out_path = str(args.get("out", ""))

	_coord = root.get_node_or_null("CoordinatorService")
	if _coord == null:
		print("SEAM SHARD REFUSED: no CoordinatorService autoload")
		quit(1)
		return
	_bus = _coord.bus()
	var bus_id: String = str(_bus.get_id()) if _bus != null else "none"
	if _bus == null or bus_id != "tcp":
		print("SEAM SHARD REFUSED: bus is '%s', expected 'tcp'" % bus_id)
		quit(1)
		return

	var info: Dictionary = {"name": _shard_id, "is_primary": false, "world_name": "Synmergia", "max_players": 100}
	if _coord.has_method("register_shard"):
		_coord.register_shard(_shard_id, info)
	if _coord.has_method("announce_self_to_mesh"):
		_coord.announce_self_to_mesh(_shard_id, info)
	_topic = str(_coord.shard_topic(_shard_id))
	_bus.subscribe(_topic)

	_tree = _build_tree()
	_local_rows = _tree.get_full_scope_snapshot("").size()
	_reader = SeamBand.Reader.new()
	_owner = SeamBand.Owner.new()
	print("SEAM SHARD READY shard=%s role=%s bus=%s rows=%d topic=%s" % [_shard_id, _role, bus_id, _local_rows, _topic])
	await _loop()
	_write_receipt()
	quit(0)


func _parse_args() -> Dictionary:
	var out: Dictionary = {}
	for raw in OS.get_cmdline_user_args():
		var text := str(raw)
		if not text.begins_with("--"):
			continue
		var body := text.substr(2)
		var eq := body.find("=")
		if eq <= 0:
			out[body] = "1"
			continue
		out[body.substr(0, eq)] = body.substr(eq + 1)
	return out


## The shard's own rows. The seat keeps its half (west); the owner keeps the
## far half (east) -- and the owner's east rows are the band the seat borrows.
func _build_tree():
	var tree = T3Script.new()
	var start: float = 10.0 if _role == "owner" else -310.0
	for i in range(_rows):
		var x: float = start + float(i) * 100.0
		tree.insert("world/entities/%s_%d" % [_role, i],
			{"position_x": x, "position_z": CLIENT_Z, "v": 1}, null)
	return tree


func _aoi_box_at(x: float, z: float) -> Array:
	var min_cx: int = int(floor((x - AOI_RADIUS_M) / float(CHUNK_SIZE_M)))
	var max_cx: int = int(floor((x + AOI_RADIUS_M) / float(CHUNK_SIZE_M)))
	var min_cz: int = int(floor((z - AOI_RADIUS_M) / float(CHUNK_SIZE_M)))
	var max_cz: int = int(floor((z + AOI_RADIUS_M) / float(CHUNK_SIZE_M)))
	return [min_cx, max_cx, min_cz, max_cz]


## The client line: a group standing ON the seam. Each client keeps its own box
## (a few metres of x, a few dozen of z apart), so the boxes OVERLAP heavily --
## which is the case the union answer exists for.
func _client_spot(i: int) -> Array:
	return [CLIENT_X - float(i % 4) * 4.0, CLIENT_Z + float(i % 12) * 8.0]


func _client_id(i: int) -> String:
	return "client_%d" % i


## The box list for this tick: `[[client_id, foreign_box], ...]` for every
## client whose box crosses the seam.
func _box_list() -> Array:
	var out: Array = []
	_crossing = 0
	for i in range(_clients):
		var spot: Array = _client_spot(i)
		var foreign: Array = SeamBand.foreign_box(_aoi_box_at(spot[0], spot[1]),
			SeamBand.seam_chunk(CHUNK_SIZE_M), SeamBand.own_west(_shard_id, _partner))
		if foreign.is_empty():
			continue
		_crossing += 1
		out.append([_client_id(i), foreign])
	return out


func _loop() -> void:
	var deadline_ms: int = Time.get_ticks_msec() + _hold_sec * 1000
	while Time.get_ticks_msec() < deadline_ms:
		_ticks += 1
		for raw in _bus.poll(_topic):
			if not (raw is Dictionary):
				continue
			var msg: Dictionary = raw
			match str(msg.get("kind", "")):
				SeamBand.MSG_REQUEST:
					_owner.serve(_bus, msg, _tree, CHUNK_SIZE_M, _shard_id)
				SeamBand.MSG_REPLY:
					_reader.apply(msg)
				SeamBand.MSG_REFUSED:
					_reader.apply(msg)
		if _role == "seat":
			var boxes: Array = _box_list()
			if not boxes.is_empty():
				if _per_client:
					# THE CONTROL: the old protocol -- one request per client.
					for entry in boxes:
						_reader.request(_bus, _shard_id, _partner, "", [entry], str(entry[0]))
				else:
					# THE BATCH: one request per pair per tick, carrying the whole list.
					_reader.request(_bus, _shard_id, _partner, "", boxes, PAIR_KEY)
			var held: int = _reader.held_count(PAIR_KEY)
			if held > _best_foreign:
				_best_foreign = held
		await create_timer(float(LOOP_MS) / 1000.0).timeout


## Clients whose OWN box holds at least one borrowed row: the number that says
## every client in the list was actually served.
func _clients_with_band() -> int:
	var n: int = 0
	for i in range(_clients):
		var spot: Array = _client_spot(i)
		var foreign: Array = SeamBand.foreign_box(_aoi_box_at(spot[0], spot[1]),
			SeamBand.seam_chunk(CHUNK_SIZE_M), SeamBand.own_west(_shard_id, _partner))
		if foreign.is_empty():
			continue
		var key: String = _client_id(i) if _per_client else PAIR_KEY
		if not _reader.rows_for_box(key, foreign, CHUNK_SIZE_M).is_empty():
			n += 1
	return n


func _write_receipt() -> void:
	var r: Dictionary = _reader.counters()
	var o: Dictionary = _owner.counters()
	var with_band: int = _clients_with_band()
	var line := "SEAM RESULT role=%s shard=%s clients=%d crossing=%d clients_with_band=%d boxes_carried=%d rows_held=%d best_foreign=%d rows_foreign=%d requests=%d replies=%d refusals=%d last_refusal=%s served=%d rows_served=%d bytes_served=%d bytes_per_box=%d deltas=%d fulls=%d tombstones=%d local_rows=%d ticks=%d" % [
		_role, _shard_id, _clients, _crossing, with_band,
		int(r.get("boxes_carried", 0)), _reader.held_count(PAIR_KEY),
		_best_foreign, _reader.borrowed_rows(PAIR_KEY).size(),
		int(r.get("requests", 0)), int(r.get("replies", 0)), int(r.get("refusals", 0)),
		str(r.get("last_refusal", "")), int(o.get("served", 0)), int(o.get("rows_served", 0)),
		int(o.get("bytes_served", 0)), int(o.get("bytes_per_box", 0)),
		int(o.get("deltas", 0)), int(o.get("fulls", 0)), int(o.get("tombstone_rows", 0)),
		_local_rows, _ticks,
	]
	print(line)
	if _out_path.is_empty():
		return
	var receipt := {
		"role": _role,
		"shard": _shard_id,
		"partner": _partner,
		"clients": _clients,
		"crossing": _crossing,
		"clients_with_band": with_band,
		"per_client_mode": _per_client,
		"boxes_carried": int(r.get("boxes_carried", 0)),
		"rows_held": _reader.held_count(PAIR_KEY),
		"best_foreign": _best_foreign,
		"rows_foreign": _reader.borrowed_rows(PAIR_KEY).size(),
		"reader": r,
		"owner": o,
		"local_rows": _local_rows,
		"ticks": _ticks,
		"hold_s": _hold_sec,
	}
	var f := FileAccess.open(_out_path, FileAccess.WRITE)
	if f == null:
		print("SEAM SHARD: could not write receipt at %s" % _out_path)
		return
	f.store_string(JSON.stringify(receipt))
	f.close()
