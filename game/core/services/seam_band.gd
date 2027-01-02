## SeamBand - the SEAM READ law for two shards (the first hop of the
## 50 shards x 100 design, T0G33P-SYN-8ZKNJ).
##
## A client standing on a shard boundary has an AOI box that spans chunks the
## seat shard does not own, and `TickService._compute_aoi_diff` boxes only the
## LOCAL tree -- so those chunks return nothing. That is not a cost, it is a
## hole: the client sees a hard edge at the seam.
##
## This file owns the whole read, in one place:
##   * the SEAM LAW -- which chunks are foreign, which side this shard stands
##     on, and who the partner is (a PAIR: two shards, one seam; a fleet needs
##     routing and this is not it);
##   * the ROW SELECTION -- a T3 subtree filtered to a chunk box, in the
##     four-slot row shape the transport already carries
##     (`[path, old_hash, new_hash, value_bytes]`, T3 diff rows);
##   * the two MESH DOORS and their counters -- `Reader` (the seat asks and
##     holds what came back) and `Owner` (the neighbour answers, as a DELTA
##     after the first borrow).
##
## It is a HELPER, not a service: no autoload, no _ready, no tree dependency.
## Statics plus two inner classes, so a script-mode harness process builds the
## same objects the game does.
##
## The BUDGET is not here. A band request is charged to the coordinator's
## `coordinator_tick` (COORD_ROUTE_READ_MAX_US); a zero budget refuses every
## request BY NAME (REFUSE_BUDGET) and the refusal is counted on BOTH sides, so
## the foreign half is absent AND counted -- the fails-first door.
extends RefCounted
class_name SeamBand

const MSG_REQUEST := "band_request"
const MSG_REPLY := "band_reply"
const MSG_REFUSED := "band_refused"

const REFUSE_BUDGET := "read_budget_spent"
const REFUSE_NO_OWNER := "no_owner"
const REFUSE_NO_TREE := "no_tree"
const REFUSE_BAD_BOX := "bad_box"
const REFUSE_NO_CODEC := "no_codec"
const REFUSE_SELF := "self_read"

## Requests ride ONE coordinator topic; the coordinator resolves the owner and
## forwards to the owner's shard topic. Replies come back the same way, so the
## read is charged where the budget lives.
const TOPIC_BAND := "coordinator:band"

## A refresh issued before the last one answered only queues mail the seat
## cannot use yet, so one request is in flight per peer.
const INFLIGHT_MS: int = 250
## The seam defaults to the origin plane; SHARD_SEAM_X moves it (metres).
const SEAM_ENV := "SHARD_SEAM_X"

## The seam plane in metres (data, not code: an env knob for the harness).
static func seam_x() -> float:
	var raw := OS.get_environment(SEAM_ENV).strip_edges()
	if raw.is_empty() or not raw.is_valid_float():
		return 0.0
	return float(raw)


## The chunk that starts on the seam's east side. West owns `cx < seam_cx`,
## east owns `cx >= seam_cx`, so a seam at x=0 splits chunk -1 from chunk 0.
static func seam_chunk(chunk_size: int) -> int:
	return int(floor(seam_x() / float(maxi(1, chunk_size))))


## Which side of the seam a shard stands on. The pair's ids decide it (the
## lower id is west), so both shards derive the same answer from the same two
## strings with no extra message.
static func own_west(shard_id: String, partner_id: String) -> bool:
	return shard_id < partner_id


## The FOREIGN half of an AOI box, or [] when the box does not cross the seam.
## `aoi_box` is `[min_cx, max_cx, min_cz, max_cz]`.
static func foreign_box(aoi_box: Array, seam_cx: int, is_west: bool) -> Array:
	if aoi_box.size() < 4:
		return []
	var min_cx: int = int(aoi_box[0])
	var max_cx: int = int(aoi_box[1])
	var min_cz: int = int(aoi_box[2])
	var max_cz: int = int(aoi_box[3])
	if is_west:
		if max_cx < seam_cx:
			return []
		return [maxi(seam_cx, min_cx), max_cx, min_cz, max_cz]
	if min_cx > seam_cx - 1:
		return []
	return [min_cx, mini(seam_cx - 1, max_cx), min_cz, max_cz]


## The chunk key a row rides, or "" when the row carries no position. ONE
## reader of the spatial convention `_build_aoi_index` already uses.
static func chunk_key_of_row(entry: Variant, chunk_size: int) -> String:
	if not (entry is Array) or (entry as Array).size() < 4:
		return ""
	var value_bytes: Variant = (entry as Array)[3]
	if not (value_bytes is PackedByteArray) or (value_bytes as PackedByteArray).is_empty():
		return ""
	var value: Variant = bytes_to_var(value_bytes)
	if not (value is Dictionary) or not (value as Dictionary).has("position_x"):
		return ""
	var d: Dictionary = value
	var cx: int = int(floor(float(d.get("position_x", 0.0)) / float(chunk_size)))
	var cz: int = int(floor(float(d.get("position_z", 0.0)) / float(chunk_size)))
	return "%d_%d" % [cx, cz]


## A row rides the box when its OWN chunk falls inside it. Non-spatial rows are
## never borrowed: they already reach the client from its own shard.
static func row_in_box(entry: Variant, chunk_box: Array, chunk_size: int) -> bool:
	var key := chunk_key_of_row(entry, chunk_size)
	if key.is_empty():
		return false
	var parts: PackedStringArray = key.split("_")
	if parts.size() != 2:
		return false
	var cx: int = int(parts[0])
	var cz: int = int(parts[1])
	return cx >= int(chunk_box[0]) and cx <= int(chunk_box[1]) \
		and cz >= int(chunk_box[2]) and cz <= int(chunk_box[3])


static func rows_in_box(rows: Array, chunk_box: Array, chunk_size: int) -> Array:
	var out: Array = []
	for entry in rows:
		if row_in_box(entry, chunk_box, chunk_size):
			out.append(entry)
	return out


## The bytes a row set costs on the wire, counted on the same three byte fields
## the codec encodes.
static func rows_bytes(rows: Array) -> int:
	var total: int = 0
	for entry in rows:
		if not (entry is Array):
			continue
		var row: Array = entry
		for i in range(1, mini(4, row.size())):
			var field: Variant = row[i]
			if field is PackedByteArray:
				total += (field as PackedByteArray).size()
	return total


## The transport's ONE byte codec (NetworkManager), resolved at runtime so a
## script-mode process can call it too. A band row and a tick row go over the
## wire through the same function or the two shapes drift.
static func _codec() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if not (loop is SceneTree):
		return null
	var root: Window = (loop as SceneTree).root
	if root == null:
		return null
	return root.get_node_or_null("NetworkManager")


static func encode_rows(rows: Array) -> Array:
	if rows.is_empty():
		return []
	var codec := _codec()
	if codec == null:
		return []
	var wrapped: Dictionary = codec.encode_wire_payload({"diff": rows})
	var out: Variant = wrapped.get("diff", [])
	return out if out is Array else []


static func decode_rows(rows: Array) -> Dictionary:
	if rows.is_empty():
		return {"ok": true, "rows": []}
	var codec := _codec()
	if codec == null:
		return {"ok": false, "rows": []}
	var wrapped: Dictionary = codec.decode_wire_payload({"diff": rows})
	var out: Variant = wrapped.get("diff", [])
	return {"ok": true, "rows": out if out is Array else []}


## === The seat's half: ask, and hold what came back ===
class Reader:
	var requests: int = 0
	var coalesced: int = 0
	var replies: int = 0
	var refusals: int = 0
	var last_refusal: String = ""
	var rows_borrowed: int = 0
	var bytes_borrowed: int = 0
	## Rows dropped because the answer was a refusal (or undecodable): a seat
	## that kept the last foreign band through a refused read would make the
	## fails-first leg vacuous.
	var dropped: int = 0
	var _rows_by_peer: Dictionary = {}
	var _inflight: Dictionary = {}
	var _seq: int = 0

	## Ask the partner for the foreign band. Returns `{ok, req_id, coalesced}`;
	## a coalesced ask is a no-op, not a failure.
	func request(bus, from_shard: String, owner_shard: String, scope: String, chunk_box: Array, peer: String) -> Dictionary:
		if bus == null:
			return {"ok": false, "reason": SeamBand.REFUSE_NO_OWNER}
		if owner_shard.is_empty():
			return {"ok": false, "reason": SeamBand.REFUSE_NO_OWNER}
		if owner_shard == from_shard:
			return {"ok": false, "reason": SeamBand.REFUSE_SELF}
		if chunk_box.size() < 4:
			return {"ok": false, "reason": SeamBand.REFUSE_BAD_BOX}
		var now: int = Time.get_ticks_msec()
		var pending: Variant = _inflight.get(peer)
		if pending is Dictionary:
			var p: Dictionary = pending
			if now - int(p.get("at_ms", 0)) < SeamBand.INFLIGHT_MS:
				coalesced += 1
				return {"ok": true, "coalesced": true}
		_seq += 1
		var req_id := "%s:%d" % [from_shard, _seq]
		_inflight[peer] = {"req_id": req_id, "at_ms": now}
		var sent: int = bus.publish(SeamBand.TOPIC_BAND, {
			"kind": SeamBand.MSG_REQUEST,
			"req_id": req_id,
			"from_shard": from_shard,
			"owner_shard": owner_shard,
			"scope": scope,
			"chunk_box": chunk_box,
			"peer": peer,
		})
		requests += 1
		return {"ok": sent > 0, "req_id": req_id, "sent": sent}

	## Apply one inbound message (a reply or a refusal) for this shard.
	func apply(msg: Dictionary) -> bool:
		var peer := str(msg.get("peer", ""))
		match str(msg.get("kind", "")):
			SeamBand.MSG_REPLY:
				var decoded: Dictionary = SeamBand.decode_rows(msg.get("diff", []))
				if not bool(decoded.get("ok", false)):
					refusals += 1
					last_refusal = SeamBand.REFUSE_NO_CODEC
					if _rows_by_peer.erase(peer):
						dropped += 1
					_inflight.erase(peer)
					return false
				var rows: Array = decoded.get("rows", [])
				_rows_by_peer[peer] = rows
				rows_borrowed += rows.size()
				bytes_borrowed += int(msg.get("bytes", 0))
				replies += 1
				_inflight.erase(peer)
				return true
			SeamBand.MSG_REFUSED:
				refusals += 1
				last_refusal = str(msg.get("reason", ""))
				if _rows_by_peer.erase(peer):
					dropped += 1
				_inflight.erase(peer)
				return false
		return false

	func borrowed_rows(peer: String) -> Array:
		var rows: Variant = _rows_by_peer.get(peer, [])
		return rows if rows is Array else []

	func in_flight() -> int:
		return _inflight.size()

	func counters() -> Dictionary:
		return {
			"requests": requests,
			"coalesced": coalesced,
			"replies": replies,
			"refusals": refusals,
			"last_refusal": last_refusal,
			"rows_borrowed": rows_borrowed,
			"bytes_borrowed": bytes_borrowed,
			"dropped": dropped,
			"in_flight": _inflight.size(),
		}


## === The neighbour's half: answer, as a DELTA after the first borrow ===
class Owner:
	var served: int = 0
	var rows_served: int = 0
	var bytes_served: int = 0
	var refusals: int = 0
	var last_refusal: String = ""
	var deltas: int = 0
	var fulls: int = 0
	## requester shard -> the root it was last answered at, so the next answer
	## is the rows that CHANGED, not the band again.
	var _last_root: Dictionary = {}

	## Answer one request. `tree` is the local T3, `owner_shard` this shard's id.
	func serve(bus, msg: Dictionary, tree, chunk_size: int, owner_shard: String) -> Dictionary:
		var from_shard := str(msg.get("from_shard", ""))
		var req_id := str(msg.get("req_id", ""))
		var box: Variant = msg.get("chunk_box", [])
		var chunk_box: Array = box if box is Array else []
		var scope := str(msg.get("scope", ""))
		var refuse := ""
		if tree == null:
			refuse = SeamBand.REFUSE_NO_TREE
		elif chunk_box.size() < 4:
			refuse = SeamBand.REFUSE_BAD_BOX
		if refuse != "":
			refusals += 1
			last_refusal = refuse
			_refuse(bus, from_shard, req_id, refuse, str(msg.get("peer", "")))
			return {"ok": false, "reason": refuse}

		var current: PackedByteArray = tree.hash_subtree("")
		var delta: bool = _last_root.has(from_shard)
		var source: Array = []
		if delta:
			source = tree.diff(_last_root[from_shard], current)
			deltas += 1
		else:
			source = tree.get_full_scope_snapshot(scope)
			fulls += 1
		_last_root[from_shard] = current

		var picked: Array = SeamBand.rows_in_box(source, chunk_box, chunk_size)
		var encoded: Array = SeamBand.encode_rows(picked)
		var nbytes: int = SeamBand.rows_bytes(picked)
		served += 1
		rows_served += picked.size()
		bytes_served += nbytes
		var envelope := {
			"kind": SeamBand.MSG_REPLY,
			"req_id": req_id,
			"from_shard": owner_shard,
			"to_shard": from_shard,
			"peer": str(msg.get("peer", "")),
			"rows": picked.size(),
			"bytes": nbytes,
			"delta": delta,
			"diff": encoded,
		}
		if bus != null:
			bus.publish(SeamBand.TOPIC_BAND, envelope)
		return {"ok": true, "rows": picked.size(), "bytes": nbytes, "delta": delta, "envelope": envelope}

	## Forget a requester's root (it restarted, or the pair changed): the next
	## borrow is a full band instead of a delta against a tree it no longer has.
	func forget(requester: String) -> void:
		_last_root.erase(requester)

	func _refuse(bus, to_shard: String, req_id: String, reason: String, peer: String) -> void:
		if bus == null:
			return
		bus.publish(SeamBand.TOPIC_BAND, {
			"kind": SeamBand.MSG_REFUSED,
			"req_id": req_id,
			"to_shard": to_shard,
			"peer": peer,
			"reason": reason,
		})

	func counters() -> Dictionary:
		return {
			"served": served,
			"rows_served": rows_served,
			"bytes_served": bytes_served,
			"refusals": refusals,
			"last_refusal": last_refusal,
			"deltas": deltas,
			"fulls": fulls,
		}
