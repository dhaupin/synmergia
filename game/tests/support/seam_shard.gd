## seam_shard.gd -- ONE SHARD PROCESS of the two-process seam read receipt
## (T0G33P-SYN-8ZKNJ).
##
## This is a REAL shard process on the REAL mesh: the TCP bus through the
## Python broker, a real registration on the coordinator, and its own T3 tree.
## Two of these plus one coordinator process is the whole receipt:
##
##   shard_1 (seat)  -- a client stands just west of the seam at x=-2 m with a
##                      250 m AOI, so its box spans chunks -3..2 and HALF of it
##                      is shard_2's. It asks for the foreign band and merges
##                      whatever comes back (SeamBand.Reader).
##   shard_2 (owner) -- holds rows east of the seam and answers a band request
##                      from its own tree (SeamBand.Owner), as a full band the
##                      first time and a DELTA after that.
##
## Both halves are the SAME code the game runs (core/services/seam_band.gd);
## this file only stands a process up and writes the receipt.
##
## Args:
##   --shard=shard_1 --partner=shard_2 --role=seat|owner --hold=10
##   --rows=4 --out=/path/receipt.json
##
## Prints:
##   SEAM SHARD READY shard=<id> role=<role> bus=<bus>
##   SEAM RESULT role=<role> shard=<id> best_foreign=<n> rows_foreign=<n>
##               requests=<n> replies=<n> refusals=<n> last_refusal=<name>
##               served=<n> rows_served=<n> bytes_served=<n> deltas=<n> fulls=<n>
extends SceneTree

const AOI_RADIUS_M: float = 250.0
const CHUNK_SIZE_M: int = 100
## The client stands just WEST of the seam, on the seat's side.
const CLIENT_X: float = -2.0
const CLIENT_Z: float = 5.0
const PEER_KEY: String = "peer_seam"
const LOOP_MS: int = 20
const T3Script = preload("res://core/frame/kv/t3.gd")

var _coord
var _bus
var _shard_id: String = "shard_1"
var _partner: String = "shard_2"
var _role: String = "seat"
var _hold_sec: int = 10
var _rows: int = 4
var _out_path: String = ""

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


func _aoi_box() -> Array:
	var min_cx: int = int(floor((CLIENT_X - AOI_RADIUS_M) / float(CHUNK_SIZE_M)))
	var max_cx: int = int(floor((CLIENT_X + AOI_RADIUS_M) / float(CHUNK_SIZE_M)))
	var min_cz: int = int(floor((CLIENT_Z - AOI_RADIUS_M) / float(CHUNK_SIZE_M)))
	var max_cz: int = int(floor((CLIENT_Z + AOI_RADIUS_M) / float(CHUNK_SIZE_M)))
	return [min_cx, max_cx, min_cz, max_cz]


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
			var foreign: Array = SeamBand.foreign_box(_aoi_box(), SeamBand.seam_chunk(CHUNK_SIZE_M),
				SeamBand.own_west(_shard_id, _partner))
			if not foreign.is_empty():
				_reader.request(_bus, _shard_id, _partner, "", foreign, PEER_KEY)
			var held: int = _reader.borrowed_rows(PEER_KEY).size()
			if held > _best_foreign:
				_best_foreign = held
		await create_timer(float(LOOP_MS) / 1000.0).timeout


func _write_receipt() -> void:
	var r: Dictionary = _reader.counters()
	var o: Dictionary = _owner.counters()
	var line := "SEAM RESULT role=%s shard=%s best_foreign=%d rows_foreign=%d requests=%d replies=%d refusals=%d last_refusal=%s served=%d rows_served=%d bytes_served=%d deltas=%d fulls=%d local_rows=%d ticks=%d" % [
		_role, _shard_id, _best_foreign, _reader.borrowed_rows(PEER_KEY).size(),
		int(r.get("requests", 0)), int(r.get("replies", 0)), int(r.get("refusals", 0)),
		str(r.get("last_refusal", "")), int(o.get("served", 0)), int(o.get("rows_served", 0)),
		int(o.get("bytes_served", 0)), int(o.get("deltas", 0)), int(o.get("fulls", 0)),
		_local_rows, _ticks,
	]
	print(line)
	if _out_path.is_empty():
		return
	var receipt := {
		"role": _role,
		"shard": _shard_id,
		"partner": _partner,
		"best_foreign": _best_foreign,
		"rows_foreign": _reader.borrowed_rows(PEER_KEY).size(),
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

